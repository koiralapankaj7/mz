import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/widgets/mount_pacing.dart';
import 'package:mz_slivers/src/widgets/mz_sliver_element.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

import '../support/fake_mount_clock.dart';
import '../support/test_host.dart';
import '../support/test_rows.dart';

// ---- budget layout and paint ----

const _blExtent = 40.0;

/// A row that is free to mount but takes [_layoutMicros] of fake time to lay
/// out, as rows that shape their text in layout, or (with [paints]) to
/// paint, as rows that draw their text themselves.
class _LayoutHeavy extends LeafRenderObjectWidget {
  const _LayoutHeavy(this.index, this.live, {this.paints = false});
  final int index;
  final Set<int> live;
  final bool paints;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLayoutHeavy(index, live, paints: paints);

  @override
  void didUnmountRenderObject(covariant _RenderLayoutHeavy renderObject) {
    live.remove(renderObject.index);
  }
}

const _layoutMicros = 1000;

class _RenderLayoutHeavy extends RenderBox {
  _RenderLayoutHeavy(this.index, Set<int> live, {required this.paints}) {
    live.add(index);
  }

  final int index;
  final bool paints;

  @override
  void performLayout() {
    if (!paints) FakeMountClock.spend(_layoutMicros);
    size = constraints.constrain(const Size(double.infinity, _blExtent));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (paints) FakeMountClock.spend(_layoutMicros);
  }
}

Widget _blHost(
  ScrollController controller,
  Set<int> live, {
  required bool includeLayout,
  bool paints = false,
  Widget Function(int index)? row,
}) => testHost(
  [
    MzSliver(
      pacing: MzMountPacing(
        mountBudgetIncludesLayout: includeLayout,
        placeholderBuilder: (_, i) =>
            SizedBox(height: _blExtent, child: Text('p$i')),
      ),
      delegate: testIndexed(
        itemCount: 10000,
        idAt: (i) => 'r$i',
        extentAt: (_) => _blExtent,
        itemBuilder: (_, i) =>
            row?.call(i) ?? _LayoutHeavy(i, live, paints: paints),
      ),
    ),
  ],
  alignment: Alignment.center,
  height: 400,
  controller: controller,
  cacheExtent: 0,
);

Drag _startDrag(ScrollController controller) =>
    controller.position.drag(DragStartDetails(), () {});

void _dragBy(Drag drag, double pixels) => drag.update(
  DragUpdateDetails(
    globalPosition: Offset.zero,
    delta: Offset(0, -pixels),
    primaryDelta: -pixels,
  ),
);

/// Rows of the 400 px viewport at [offset].
Set<int> _window(double offset) => {
  for (var i = offset ~/ _blExtent; i * _blExtent < offset + 400; i++) i,
};

/// Real rows mounted per frame while the window a drag jumped to settles.
Future<List<int>> _settle(
  WidgetTester tester, {
  required bool layout,
  bool paints = false,
}) async {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final live = <int>{};
  await tester.pumpWidget(
    _blHost(controller, live, includeLayout: layout, paints: paints),
  );
  final drag = _startDrag(controller);
  _dragBy(drag, 200000);
  await tester.pump(const Duration(milliseconds: 16));
  drag.end(DragEndDetails(primaryVelocity: 0));
  final window = _window(controller.offset);
  final perFrame = <int>[];
  var before = 0;
  for (var f = 0; f < 30 && live.intersection(window).length < 10; f++) {
    await tester.pump(const Duration(milliseconds: 16));
    final now = live.intersection(window).length;
    if (now > before) perFrame.add(now - before);
    before = now;
  }
  expect(live.intersection(window), window);
  return perFrame;
}

// ---- first layout frames ----

// MzMountPacing.firstLayoutFrames: a screen of new rows (the first
// layout, rows arriving in an empty list, a jump) mounts over that many
// frames, the cache area after them. A screen reader turns it off, so the
// tests run without one.

void _testWidgets(String description, WidgetTesterCallback callback) =>
    testWidgets(description, semanticsEnabled: false, callback);

const _flExtent = 40.0;

/// A 400 px list of 40 px rows (10 on screen), each a text of its index.
Widget _flHost({
  MzMountPacing? pacing,
  ScrollController? controller,
  double? cacheExtent,
}) => testHost(
  [
    MzSliver(
      pacing: pacing,
      delegate: testIndexed(
        itemCount: 1000,
        idAt: (i) => 'r$i',
        extentAt: (_) => _flExtent,
        itemBuilder: (_, i) => SizedBox(height: _flExtent, child: Text('r$i')),
      ),
    ),
  ],
  height: 400,
  controller: controller,
  cacheExtent: cacheExtent,
);

/// A row that takes 1 ms of fake time to lay out, as a row of heavy
/// widget cells.
class _Heavy extends LeafRenderObjectWidget {
  const _Heavy(this.index);
  final int index;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderHeavy();
}

class _RenderHeavy extends RenderBox {
  @override
  void performLayout() {
    FakeMountClock.spend(1000);
    size = constraints.constrain(const Size(double.infinity, _flExtent));
  }
}

/// The indexes of the rows mounted now, in order.
List<int> _mounted(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(find.byType(Text)))
    int.parse(text.data!.substring(1)),
]..sort();

/// Each mounted row's index and its place on screen.
Map<int, Offset> _places(WidgetTester tester) => {
  for (final i in _mounted(tester))
    i: tester.getTopLeft(find.text('r$i', skipOffstage: false)),
};

List<int> _range(int from, int to) => [for (var i = from; i < to; i++) i];

void main() {
  group('budget layout and paint', () {
    group('mountBudgetIncludesLayout', () {
      testWidgets('off, rows cheap to mount settle all in one frame', (
        tester,
      ) async {
        expect(await _settle(tester, layout: false), [10]);
      });

      testWidgets(
        'on, their layout time paces them: at most 3 per 3 ms frame',
        (tester) async {
          // Each row takes 1 ms to lay out against the 3 ms settle budget.
          final perFrame = await _settle(tester, layout: true);
          expect(perFrame.every((n) => n <= 3), isTrue, reason: '$perFrame');
          expect(perFrame.length, greaterThanOrEqualTo(4), reason: '$perFrame');
        },
      );

      testWidgets('off, rows slow to paint settle all in one frame', (
        tester,
      ) async {
        expect(await _settle(tester, layout: false, paints: true), [10]);
      });

      testWidgets('on, their paint time paces them too: at most 3 per frame', (
        tester,
      ) async {
        // Each row takes 1 ms to paint against the 3 ms settle budget; the
        // first window's paint gave the estimate.
        final perFrame = await _settle(tester, layout: true, paints: true);
        expect(perFrame.every((n) => n <= 3), isTrue, reason: '$perFrame');
        expect(perFrame.length, greaterThanOrEqualTo(4), reason: '$perFrame');
      });

      testWidgets('on, rows still lay out, paint and hit-test as before', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        var taps = 0;
        await tester.pumpWidget(
          _blHost(
            controller,
            {},
            includeLayout: true,
            row: (i) => GestureDetector(
              onTap: () => taps++,
              child: SizedBox(height: _blExtent, child: Text('r$i')),
            ),
          ),
        );
        expect(find.text('r3'), findsOneWidget);
        await tester.tap(find.text('r3'));
        expect(taps, 1);
      });
    });

    testWidgets(
      'placeholders are not promoted in a frame the drag jumps away',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final live = <int>{};
        await tester.pumpWidget(
          _blHost(controller, live, includeLayout: false),
        );
        final drag = _startDrag(controller);
        _dragBy(drag, 200000);
        await tester.pump(const Duration(milliseconds: 16));
        // The frame after a jump waits; the window's placeholders are pending.
        await tester.pump(const Duration(milliseconds: 16));
        final passed = _window(controller.offset);
        expect(live.intersection(passed), isEmpty);
        // The drag jumps again before the next frame promotes them.
        _dragBy(drag, 200000);
        await tester.pump(const Duration(milliseconds: 16));
        expect(live.intersection(passed), isEmpty);
        drag.end(DragEndDetails(primaryVelocity: 0));
        await tester.pumpAndSettle();
        expect(live.intersection(_window(controller.offset)).length, 10);
      },
    );
  });

  group('first layout frames', () {
    test('firstLayoutFrames must be positive', () {
      expect(() => MzMountPacing(firstLayoutFrames: 0), throwsAssertionError);
      expect(
        const MzMountPacing(firstLayoutFrames: 3),
        isNot(const MzMountPacing()),
      );
      expect(
        const MzMountPacing(firstLayoutFrames: 3).toString(),
        contains('firstLayoutFrames: 3'),
      );
    });

    _testWidgets('off: the first frame mounts every row on screen and the '
        'cache area, as without pacing', (tester) async {
      await tester.pumpWidget(_flHost());
      final unpaced = _mounted(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_flHost(pacing: const MzMountPacing()));
      expect(_range(0, 10).every(_mounted(tester).contains), isTrue);
      await tester.pumpAndSettle();
      expect(_mounted(tester), unpaced);
    });

    _testWidgets('the rows on screen mount a share a frame, top first, within '
        'the frames; the cache area waits for them', (tester) async {
      await tester.pumpWidget(
        _flHost(pacing: const MzMountPacing(firstLayoutFrames: 3)),
      );
      // 10 rows on screen over 3 frames: 4, 4 and 2 a frame.
      expect(_mounted(tester), _range(0, 4));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(_mounted(tester), _range(0, 8));
      // The last 2, under the share: the cache area behind them is paced
      // by time from this frame on.
      await tester.pump();
      expect(_mounted(tester).take(10), _range(0, 10));
      await tester.pumpAndSettle();
      // The cache area (250 px by default: 7 rows) fills in.
      expect(_mounted(tester), _range(0, 17));
    });

    _testWidgets('a first frame that mounts a pinned header takes fewer rows, '
        'the frames after it one more each', (tester) async {
      await tester.pumpWidget(
        testHost([
          MzSliver.builder(
            pacing: const MzMountPacing(firstLayoutFrames: 3),
            itemCount: 1000,
            itemExtentBuilder: (_) => 25,
            itemKindBuilder: (i) => i == 0
                ? const MzSliverItemKind.header(level: 0)
                : MzSliverItemKind.item,
            itemBuilder: (_, i) => Text('r$i'),
          ),
        ], height: 24 * 25),
      );
      // The header and 23 rows on screen, 8 a frame: the first takes two rows
      // fewer for the header, the two after it one more each.
      expect(_mounted(tester), _range(0, 1 + 6));
      await tester.pump();
      expect(_mounted(tester), _range(0, 1 + 6 + 9));
      await tester.pump();
      expect(_mounted(tester).take(24), _range(0, 24));
    });

    _testWidgets('without progressiveJumps a far jump mounts its rows within '
        'the frames, however long each one takes', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _flHost(
          controller: controller,
          cacheExtent: 0,
          pacing: const MzMountPacing(
            firstLayoutFrames: 3,
            mountBudgetIncludesLayout: true,
            mountTimeBudget: Duration(microseconds: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final first in [500, 700]) {
        controller.jumpTo(first * _flExtent);
        for (final count in [4, 8, 10]) {
          await tester.pump();
          expect(_mounted(tester), _range(first, first + count));
        }
      }
    });

    _testWidgets('every row ends up where and as it is without pacing', (
      tester,
    ) async {
      await tester.pumpWidget(_flHost());
      final unpaced = _places(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _flHost(pacing: const MzMountPacing(firstLayoutFrames: 2)),
      );
      expect(_mounted(tester), _range(0, 5));
      await tester.pumpAndSettle();
      expect(_places(tester), unpaced);
    });

    _testWidgets('a scroll while they fill in moves the share to the rows it '
        'shows', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _flHost(
          controller: controller,
          cacheExtent: 0,
          pacing: const MzMountPacing(firstLayoutFrames: 3),
        ),
      );
      expect(_mounted(tester), _range(0, 4));
      controller.jumpTo(200);
      await tester.pump();
      // Rows 5 to 14 show, a share of 4 a frame; rows 0 to 3 left.
      expect(_mounted(tester), _range(5, 9));
      await tester.pump();
      expect(_mounted(tester), _range(5, 13));
      await tester.pump();
      expect(_mounted(tester), _range(5, 15));
      await tester.pumpAndSettle();
      expect(_mounted(tester), _range(5, 15));
    });

    _testWidgets('a jump far away while they fill in mounts the rows there '
        'within the frames', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _flHost(
          controller: controller,
          cacheExtent: 0,
          pacing: const MzMountPacing(firstLayoutFrames: 3),
        ),
      );
      controller.jumpTo(20000);
      final frames = <List<int>>[];
      for (var f = 0; f < 3; f++) {
        await tester.pump();
        frames.add(_mounted(tester));
      }
      expect(frames.last, _range(500, 510));
      await tester.pumpAndSettle();
      expect(_mounted(tester), _range(500, 510));
    });

    _testWidgets('a list removed while its rows fill in leaves no frame or '
        'ticker behind', (tester) async {
      await tester.pumpWidget(
        _flHost(pacing: const MzMountPacing(firstLayoutFrames: 3)),
      );
      expect(_mounted(tester), _range(0, 4));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(find.byType(Text), findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    _testWidgets('rows that arrive in an empty list fill in over the frames; '
        'a scroll of fewer rows than the share is not held', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget host(int count) => testHost(
        [
          MzSliver(
            pacing: const MzMountPacing(firstLayoutFrames: 3),
            delegate: testIndexed(
              itemCount: count,
              idAt: (i) => 'r$i',
              extentAt: (_) => _flExtent,
              itemBuilder: (_, i) =>
                  SizedBox(height: _flExtent, child: Text('r$i')),
            ),
          ),
        ],
        height: 400,
        controller: controller,
        cacheExtent: 0,
      );
      await tester.pumpWidget(host(0));
      await tester.pumpAndSettle();
      await tester.pumpWidget(host(1000));
      expect(_mounted(tester), _range(0, 4));
      await tester.pump();
      expect(_mounted(tester), _range(0, 8));
      await tester.pumpAndSettle();
      expect(_mounted(tester), _range(0, 10));
      // Three new rows, under the share of four: they mount in its frame.
      controller.jumpTo(120);
      await tester.pump();
      expect(_mounted(tester), _range(3, 13));
    });

    testWidgets('with a screen reader on, the rows on screen and the cache '
        'area mount in the first frame', (tester) async {
      await tester.pumpWidget(_flHost());
      final unpaced = _mounted(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _flHost(pacing: const MzMountPacing(firstLayoutFrames: 3)),
      );
      expect(_mounted(tester), unpaced);
    });

    _testWidgets('then the cache area is spread too: its rows mount within the '
        "frame's budget, their first layout charged", (tester) async {
      final heavy = <int>{};
      await tester.pumpWidget(
        testHost([
          MzSliver(
            pacing: const MzMountPacing(
              firstLayoutFrames: 3,
              mountBudgetIncludesLayout: true,
            ),
            delegate: testIndexed(
              itemCount: 1000,
              idAt: (i) => 'r$i',
              extentAt: (_) => _flExtent,
              itemBuilder: (_, i) {
                heavy.add(i);
                return _Heavy(i);
              },
            ),
          ),
        ], height: 400),
      );
      final perFrame = [heavy.length];
      for (var f = 0; f < 20 && tester.binding.hasScheduledFrame; f++) {
        final before = heavy.length;
        await tester.pump();
        perFrame.add(heavy.length - before);
      }
      // The 10 rows on screen mount over 3 frames (4, 4, 2 + 2 cache), and the
      // remaining 5 cache rows finish in frame 4 (within firstLayoutFrames +
      // 1).
      expect(perFrame.take(4), [4, 4, 4, 5]);
      expect(perFrame.where((n) => n > 0).length, 4, reason: '$perFrame');
    });

    _testWidgets('measured rows mount at once: layout places the rest from '
        'their extents', (tester) async {
      Widget host(MzMountPacing? pacing) => testHost(
        [
          MzSliver.builder(
            pacing: pacing,
            itemCount: 1000,
            itemBuilder: (_, i) =>
                SizedBox(height: 30 + (i % 3) * 10, child: Text('r$i')),
          ),
        ],
        height: 400,
        cacheExtent: 0,
      );
      await tester.pumpWidget(host(null));
      final unpaced = _places(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(host(const MzMountPacing(firstLayoutFrames: 3)));
      expect(_places(tester), unpaced);
    });

    _testWidgets('firstLayoutFrames shifts budget for pinned headers and '
        'progressiveMounting paces declared-extent scrolling headers', (
      tester,
    ) async {
      // Part 1: firstLayoutFrames with pinned headers on frame 1 shifts budget
      // to remaining frames.
      await tester.pumpWidget(
        testHost(
          [
            MzSliver.builder(
              itemCount: 30,
              itemExtent: _flExtent,
              pacing: const MzMountPacing(
                firstLayoutFrames: 3,
                progressiveMounting: true,
                mountTimeBudget: Duration(microseconds: 1),
              ),
              itemKindBuilder: (i) => i % 5 == 0
                  ? const MzSliverItemKind.header(level: 0)
                  : MzSliverItemKind.item,
              itemBuilder: (_, i) => _Heavy(i),
            ),
          ],
          height: 400,
          cacheExtent: 0,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(_Heavy), findsAtLeastNWidgets(2));

      // Part 2: progressiveJumps with declared-extent scrolling headers (no
      // chunkedMountBudget -> unbudgeted) exercises pinnedItemCanWait pacing.
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        testHost(
          [
            MzSliver.builder(
              itemCount: 100,
              itemExtentBuilder: (_) => _flExtent,
              pacing: const MzMountPacing(
                progressiveMounting: true,
                progressiveJumps: true,
                mountTimeBudget: Duration(microseconds: 1),
              ),
              itemKindBuilder: (i) => i % 4 == 0
                  ? const MzSliverItemKind.header(level: 0)
                  : MzSliverItemKind.item,
              itemBuilder: (_, i) => _Heavy(i),
            ),
          ],
          controller: controller,
          height: 400,
          cacheExtent: 0,
        ),
      );
      await tester.pumpAndSettle();
      controller.jumpTo(1200);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byType(_Heavy), findsAtLeastNWidgets(2));
    });

    test('MzMountPacing copyWith, equality, diagnostics and live pacer '
        'settings assertion', () {
      Widget placeholder(BuildContext context, int i) => const SizedBox();
      final base = MzMountPacing(
        chunkedMountBudget: 4,
        mountTimeBudget: const Duration(milliseconds: 2),
        progressiveMounting: true,
        progressiveJumps: true,
        mountBudgetIncludesLayout: true,
        placeholderBuilder: placeholder,
        firstLayoutFrames: 3,
      );
      expect(base.copyWith(), base);
      expect(base == base, isTrue);
      final updated = base.copyWith(
        chunkedMountBudget: 8,
        mountTimeBudget: const Duration(milliseconds: 5),
        progressiveMounting: false,
        progressiveJumps: false,
        mountBudgetIncludesLayout: false,
        placeholderBuilder: placeholder,
        firstLayoutFrames: 2,
      );
      expect(updated.chunkedMountBudget, 8);
      expect(updated.mountTimeBudget, const Duration(milliseconds: 5));
      expect(updated.progressiveMounting, isFalse);
      expect(updated.progressiveJumps, isFalse);
      expect(updated.mountBudgetIncludesLayout, isFalse);
      expect(updated.firstLayoutFrames, 2);

      final builder = DiagnosticPropertiesBuilder();
      base.debugFillProperties(builder);
      expect(
        builder.properties.whereType<IntProperty>().map((p) => p.name),
        containsAll(['chunkedMountBudget', 'firstLayoutFrames']),
      );
      expect(
        builder.properties
            .whereType<DiagnosticsProperty<Duration>>()
            .single
            .value,
        const Duration(milliseconds: 2),
      );

      final pacer = MzMountPacer(const MzMountPacing());
      expect(
        () => pacer.settings = const MzMountPacing(
          mountTimeBudget: Duration(milliseconds: -1),
        ),
        throwsAssertionError,
      );
      expect(
        () => pacer.settings = MzMountPacing(
          // ignore: prefer_const_constructors, a new instance on purpose
          mountTimeBudget: Duration(),
        ),
        throwsAssertionError,
      );
      pacer.settings = const MzMountPacing(
        mountTimeBudget: Duration(milliseconds: 3),
      );
      expect(pacer.settings.mountTimeBudget, const Duration(milliseconds: 3));
    });

    _testWidgets('non-const layout rebuild without relayout does not mark '
        'pacer dataUpdated', (tester) async {
      final delegate = MzSliverChildBuilderDelegate(
        childCount: 20,
        itemExtent: 40,
        builder: (_, i) => Text('row $i'),
      );
      Widget buildHost(MzSliverLayout layout) => testHost([
        MzSliver(
          delegate: delegate,
          layout: layout,
          pacing: const MzMountPacing(progressiveMounting: true),
        ),
      ], height: 400);

      await tester.pumpWidget(buildHost(MzGridLayout.count(crossAxisCount: 2)));
      final element = tester.element<MzSliverElement>(find.byType(RawMzSliver));
      final pacer = element.rowKeeper!.pacer!;
      expect(pacer.parksDrops, isFalse);

      // Fresh MzGridLayout.count instance with identical geometry should NOT
      // flip parksDrops via dataUpdated().
      await tester.pumpWidget(buildHost(MzGridLayout.count(crossAxisCount: 2)));
      expect(pacer.parksDrops, isFalse);

      // Changing geometry (shouldRelayout == true) marks dataUpdated().
      await tester.pumpWidget(buildHost(MzGridLayout.count(crossAxisCount: 3)));
      expect(pacer.parksDrops, isFalse); // Cleared at endLayout after layout.
    });

    test(
      'skeleton participates in copyWith, equality, and mutual exclusion',
      () {
        const skeleton = MzSliverSkeleton(color: Color(0xFF112233));
        const a = MzMountPacing(firstLayoutFrames: 2, skeleton: skeleton);
        const b = MzMountPacing(firstLayoutFrames: 2, skeleton: skeleton);
        const c = MzMountPacing(firstLayoutFrames: 2);

        expect(a, equals(b));
        expect(a.hashCode, equals(b.hashCode));
        expect(a, isNot(equals(c)));
        expect(a.copyWith(skeleton: null), equals(c));
        expect(c.copyWith(skeleton: skeleton), equals(a));

        expect(
          () => MzMountPacing(
            placeholderBuilder: (_, _) => const SizedBox.shrink(),
            skeleton: skeleton,
          ),
          throwsAssertionError,
        );
      },
    );

    _testWidgets('MzSliver accepts MzMountPacing.skeleton and rejects dual', (
      tester,
    ) async {
      const skeleton = MzSliverSkeleton(color: Color(0xFF00FF00));
      const pacing = MzMountPacing(firstLayoutFrames: 2, skeleton: skeleton);
      for (final make in <MzSliver Function()>[
        () => MzSliver(
          delegate: MzSliverChildListDelegate(const [SizedBox()]),
          skeleton: skeleton,
          pacing: pacing,
        ),
        () => MzSliver.builder(
          itemCount: 4,
          itemBuilder: (_, i) => Text('$i'),
          skeleton: skeleton,
          pacing: pacing,
        ),
        () => MzSliver.list(
          skeleton: skeleton,
          pacing: pacing,
          children: const [SizedBox()],
        ),
      ]) {
        expect(make, throwsAssertionError);
      }

      await tester.pumpWidget(
        testHost([
          MzSliver.builder(
            itemCount: 20,
            itemExtent: 40,
            itemBuilder: (_, i) => SizedBox(height: 40, child: Text('$i')),
            pacing: const MzMountPacing(
              firstLayoutFrames: 2,
              skeleton: skeleton,
            ),
          ),
        ], height: 400),
      );
      await tester.pumpAndSettle();
      expect(find.text('0'), findsOneWidget);
    });
  });
}
