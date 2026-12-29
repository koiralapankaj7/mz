import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/reorder/reorderable_item.dart';

import '../support/test_host.dart';
import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';
import '../support/test_widgets.dart';

void main() {
  group('keep alive', _keepAliveTests);
  group('lifecycle', _lifecycleTests);
  group('row identity', _rowIdentityTests);
  group('swap', _swapTests);
  group('find child null', _findChildNullTests);
  group('parent data & parked child coverage', _parentDataAndParkedTests);
}

void _parentDataAndParkedTests() {
  test('MzSliverParentData.toString formats displacement', () {
    final pd = MzSliverParentData()
      ..itemIndex = 3
      ..displacementDx = 12.5
      ..displacementDy = -4.25;
    expect(pd.toString(), contains('displacement=(12.5, -4.3)'));
  });

  testWidgets(
    'adoptItemChild parked slot, dropItemChild fallback, and parked diagnostics',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 300,
            height: 200,
            child: CustomScrollView(
              controller: controller,
              slivers: [
                MzSliver(
                  pacing: const MzMountPacing(
                    chunkedMountBudget: 10,
                    progressiveMounting: true,
                  ),
                  delegate: testIndexed(
                    itemCount: 40,
                    idAt: (i) => 'p$i',
                    extentAt: (_) => 40,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 40, child: Text('p$i')),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      // Adopt directly into a negative parked slot, inspect diagnostics, drop.
      final parkedBox = RenderConstrainedBox(
        additionalConstraints: const BoxConstraints.tightFor(
          width: 40,
          height: 40,
        ),
      );
      addTearDown(parkedBox.dispose);
      render.adoptItemChild(-77, parkedBox);
      expect(
        render.debugDescribeChildren().any((n) => n.name == 'parked child'),
        isTrue,
      );
      render.dropItemChild(-77, expectedChild: parkedBox);
      // Drop via map lookup (expectedChild omitted).
      final extraBox = RenderConstrainedBox(
        additionalConstraints: const BoxConstraints.tightFor(
          width: 40,
          height: 40,
        ),
      );
      addTearDown(extraBox.dispose);
      render
        ..adoptItemChild(999, extraBox)
        ..dropItemChild(999);
      expect(render.itemChildren.containsKey(999), isFalse);
    },
  );

  testWidgets(
    'paintsChild returns false for offstage kept-alive, parked, and foreign '
    'children and true for live visible rows',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final keep = ValueNotifier<Set<int>>({0});
      addTearDown(keep.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 300,
            height: 200,
            child: CustomScrollView(
              controller: controller,
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                MzSliver(
                  itemReuse: const MzSliverItemReuse(maxPooled: 4),
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 11,
                    itemExtentBuilder: (_) => 50,
                    builder: (_, i) => _Row(index: i, keep: keep),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 400)),
              ],
            ),
          ),
        ),
      );

      final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      final child0 = render.itemChildren[0]!;
      expect(render.paintsChild(child0), isTrue);

      // Scroll to 500 (only row 10 is visible in the sliver): row 0 enters
      // _keptAlive, one leaving row is reused for row 10, and the remaining
      // leaving rows stay parked in _parked.
      controller.jumpTo(500);
      await tester.pump();

      expect(render.keptAliveChildren, contains(child0));
      expect(render.isKeptAliveOffstage(child0), isTrue);
      expect(render.paintsChild(child0), isFalse);

      // Even if a kept-alive child's stale mainAxisOffset overlaps the visible
      // viewport, paintsChild must still return false because keptAlive is true.
      final pd0 = child0.parentData! as MzSliverParentData;
      final savedOffset = pd0.mainAxisOffset;
      pd0.mainAxisOffset = render.constraints.scrollOffset;
      expect(render.paintsChild(child0), isFalse);
      pd0.mainAxisOffset = savedOffset;

      // Parked pooled children (itemIndex < 0) must return false from
      // paintsChild, even if their stale mainAxisOffset lies in view.
      final parked = <RenderBox>[];
      render.visitChildren((child) {
        final pd = child.parentData;
        if (child is RenderBox &&
            pd is MzSliverParentData &&
            pd.itemIndex < 0) {
          parked.add(child);
        }
      });
      expect(parked, isNotEmpty);
      for (final p in parked) {
        final ppd = p.parentData! as MzSliverParentData;
        final saved = ppd.mainAxisOffset;
        ppd.mainAxisOffset = render.constraints.scrollOffset;
        expect(render.paintsChild(p), isFalse);
        ppd.mainAxisOffset = saved;
      }

      // Live visible mounted children still return true.
      final visibleChild = render.itemChildren[10]!;
      expect(render.paintsChild(visibleChild), isTrue);

      // Foreign/detached RenderBox with MzSliverParentData returns false.
      final foreign = RenderConstrainedBox(
        additionalConstraints: const BoxConstraints.tightFor(
          width: 300,
          height: 50,
        ),
      )..parentData = (MzSliverParentData()..itemIndex = 0);
      addTearDown(foreign.dispose);
      expect(render.paintsChild(foreign), isFalse);

      // Scrolling back unbuckets item 0 so paintsChild returns true again.
      controller.jumpTo(0);
      await tester.pump();
      expect(render.isKeptAliveOffstage(child0), isFalse);
      expect(render.paintsChild(child0), isTrue);
    },
  );

  testWidgets('active pinned header recovers from keep-alive bucket', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final keep = ValueNotifier<Set<int>>({0});
    addTearDown(keep.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 300,
          height: 200,
          child: CustomScrollView(
            controller: controller,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            slivers: [
              MzSliver(
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 40,
                  itemKindBuilder: (i) => i == 0 || i == 20
                      ? const MzSliverItemKind.header(level: 0)
                      : MzSliverItemKind.item,
                  itemExtentBuilder: (_) => 40,
                  builder: (_, i) => _Row(index: i, keep: keep),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // Scroll into section 20 so header 0 leaves active pins & enters _keptAlive.
    controller.jumpTo(920);
    await tester.pump();
    final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
    expect(render.keptAliveChildren, hasLength(1));
    // Jump back into middle of section 0 (outside cache of item 0): header 0
    // is active again and recovered directly from _keptAlive!
    controller.jumpTo(360);
    await tester.pump();
    expect(render.pinnedHeaders, contains(0));
    expect(render.keptAliveChildren, isEmpty);

    // Phase-4 _recoverActivePins recovery from _keptAlive (lines 3011-3012):
    // Keep footer 15 alive, scroll to section 15 so footer 15 mounts, jump to
    // top so footer 15 enters _keptAlive while items 0..4 are unmeasured
    // (estimated 120px so section 15 starts below the 200px viewport -> Phase 1
    // omits footer 15). Phase 2 measures items 0..4 at 20px -> section 15 pulls
    // into view -> Phase 4 _recoverActivePins recovers footer 15 from bucket!
    final ctrl2 = ScrollController();
    addTearDown(ctrl2.dispose);
    final keepFooter = ValueNotifier<Set<int>>({15});
    addTearDown(keepFooter.dispose);
    var rebuild = 0;
    Widget buildFooterCase() => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          height: 200,
          child: CustomScrollView(
            controller: ctrl2,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            slivers: [
              MzSliver(
                layout: const MzListLayout(estimatedItemExtent: 120),
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 20,
                  dataVersion: rebuild,
                  itemKindBuilder: (i) => switch (i) {
                    6 => const MzSliverItemKind.header(level: 0),
                    15 => const MzSliverItemKind.footer(level: 0),
                    _ => MzSliverItemKind.item,
                  },
                  itemExtentBuilder: (i) => i >= 6 ? 40 : null,
                  builder: (_, i) => SizedBox(
                    key: ValueKey('kf-$i'),
                    height: i < 6 ? 20 : 40,
                    child: _Row(index: i, keep: keepFooter),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(buildFooterCase());
    // Scroll down so footer 15 mounts and becomes keptAlive.
    ctrl2.jumpTo(400);
    await tester.pump();
    // Jump back to 0 and bump dataVersion so items 0..5 reset to 120px
    // estimate while footer 15 stays in _keptAlive (outside cache at 6*120=720).
    ctrl2.jumpTo(0);
    rebuild++;
    await tester.pumpWidget(buildFooterCase());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}

// ---- keep alive ----

// Rows kept alive outside the cache area wait in the list's keep-alive
// bucket, as in Flutter's slivers: a frame lays out, paints and hit-tests
// the rows of the cache area, however many rows a form keeps alive.

/// Kept alive while [keep] holds its index.
class _Row extends StatefulWidget {
  const _Row({
    required this.index,
    required this.keep,
    this.item = -1,
    super.key,
  });
  final int index;

  /// The item it was built for.
  final int item;
  final ValueNotifier<Set<int>> keep;

  @override
  State<_Row> createState() => _RowState();
}

final List<_RowState> _states = [];

class _RowState extends State<_Row> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.keep.value.contains(widget.index);

  @override
  void initState() {
    super.initState();
    _states.add(this);
    widget.keep.addListener(updateKeepAlive);
  }

  @override
  void dispose() {
    widget.keep.removeListener(updateKeepAlive);
    _states.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(height: 40, child: Text('r${widget.index}'));
  }
}

/// Keeps [child] alive wherever it is.
class _Kept extends StatefulWidget {
  const _Kept({required this.child, super.key});
  final Widget child;

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

RenderMzSliver _render(WidgetTester tester) =>
    tester.renderObject<RenderMzSliver>(find.byType(MzSliver));

void _keepAliveTests() {
  late ValueNotifier<Set<int>> keep;
  late ScrollController controller;

  setUp(() {
    keep = ValueNotifier<Set<int>>({for (var i = 0; i < 400; i++) i});
    controller = ScrollController();
  });
  tearDown(() {
    keep.dispose();
    controller.dispose();
  });

  Widget host({int count = 2000, int offset = 0}) => MaterialApp(
    home: SizedBox(
      height: 600,
      child: CustomScrollView(
        controller: controller,
        slivers: [
          MzSliver(
            delegate: testIndexed(
              itemCount: count,
              idAt: (i) => 'r${i - offset}',
              extentAt: (_) => 40,
              itemBuilder: (_, i) => _Row(
                key: ValueKey(i - offset),
                index: i - offset,
                item: i,
                keep: keep,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> scrollTo(WidgetTester tester, double offset) async {
    // In steps, so every row on the way mounts.
    while ((controller.offset - offset).abs() > 1) {
      final step = (offset - controller.offset).clamp(-500.0, 500.0);
      controller.jumpTo(controller.offset + step);
      await tester.pump();
    }
  }

  testWidgets('rows kept alive outside the cache area leave the frame', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await scrollTo(tester, 30000);
    final render = _render(tester);
    expect(render.keptAliveChildren, hasLength(greaterThan(350)));
    // The frame's loops walk the cache area only.
    expect(render.mountedChildren.length, lessThan(60));
    for (final child in render.keptAliveChildren) {
      final pd = child.parentData! as MzSliverParentData;
      expect(pd.keptAlive, isTrue);
      expect(pd.itemIndex, lessThan(400));
      expect(render.isKeptAliveOffstage(child), isTrue);
    }
    // Still alive, and not on stage.
    expect(find.text('r5', skipOffstage: false), findsOneWidget);
    expect(find.text('r5'), findsNothing);
  });

  testWidgets('a row the cache area reaches again comes back alive', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    final first = _states.firstWhere((s) => s.widget.index == 3);
    await scrollTo(tester, 30000);
    await scrollTo(tester, 0);
    final render = _render(tester);
    expect(
      identical(_states.firstWhere((s) => s.widget.index == 3), first),
      isTrue,
    );
    expect(find.text('r3'), findsOneWidget);
    expect(tester.getTopLeft(find.text('r3')).dy, 120);
    final child = render.mountedChildren.firstWhere(
      (c) => (c.parentData! as MzSliverParentData).itemIndex == 3,
    );
    expect((child.parentData! as MzSliverParentData).keptAlive, isFalse);
  });

  testWidgets('a row that lets go of its keep-alive unmounts', (tester) async {
    await tester.pumpWidget(host());
    await scrollTo(tester, 30000);
    final render = _render(tester);
    final kept = render.keptAliveChildren.length;
    keep.value = {for (var i = 100; i < 400; i++) i};
    await tester.pump();
    await tester.pump();
    expect(render.keptAliveChildren.length, kept - 100);
    expect(find.text('r5', skipOffstage: false), findsNothing);
    expect(find.text('r150', skipOffstage: false), findsOneWidget);
  });

  testWidgets('kept-alive rows follow a data edit to their new items', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await scrollTo(tester, 30000);
    final state = _states.firstWhere((s) => s.widget.index == 7);
    // Two rows inserted at the top: row 7 moves to item 9.
    await tester.pumpWidget(host(count: 2002, offset: 2));
    final render = _render(tester);
    expect(render.keptAliveChildren, hasLength(greaterThan(350)));
    await scrollTo(tester, 0);
    expect(
      identical(_states.firstWhere((s) => s.widget.index == 7), state),
      isTrue,
    );
    expect(tester.getTopLeft(find.text('r7')).dy, 9 * 40);
  });

  // hx3 F1: a mounted row kept alive (a focused editor's) that a data update
  // moves past the cache area builds at its new item at once, as
  // SliverMultiBoxAdaptorElement rebuilds kept-alive children: it never
  // keeps its old item's build while another row shows that item.
  testWidgets('a kept-alive row a data update moves past the cache area '
      'builds at its new item', (tester) async {
    keep.value = {5};
    await tester.pumpWidget(host());
    expect(find.text('r5'), findsOneWidget);
    final state = _states.firstWhere((s) => s.widget.index == 5);
    // Forty rows inserted at the top: row 5 moves to item 45.
    await tester.pumpWidget(host(count: 2040, offset: 40));
    expect(find.text('r5'), findsNothing, reason: 'kept alive, offstage');
    expect(_states.firstWhere((s) => s.widget.index == 5), same(state));
    expect(state.widget.item, 45);
    final items = [
      for (final s in _states)
        if (s.mounted) s.widget.item,
    ];
    expect(items.toSet(), hasLength(items.length), reason: '$items');
  });

  testWidgets('a kept-alive row a data update moves past the cache area lays '
      'out with the values of its own item', (tester) async {
    var ids = [for (var i = 0; i < 100; i++) i];
    final read = <(int, int)>[];
    Widget list() => MaterialApp(
      home: CustomScrollView(
        slivers: [
          MzSliver(
            delegate: testIndexed(
              itemCount: ids.length,
              idAt: (i) => ids[i].toString(),
              extentAt: (_) => 40,
              itemBuilder: (_, i) {
                final id = ids[i];
                return _Kept(
                  key: ValueKey(id),
                  // As a table row's cells do, it reads its values by index as
                  // it lays out.
                  child: LayoutBuilder(
                    builder: (_, _) {
                      read.add((id, ids[i]));
                      return Text('$id');
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(list());
    ids = [for (var i = -60; i < 100; i++) i];
    await tester.pumpWidget(list());
    expect(find.text('-60'), findsOneWidget);
    expect(find.text('5', skipOffstage: false), findsOneWidget);
    expect(read.where((e) => e.$1 != e.$2), isEmpty);
  });
}

// ---- lifecycle ----

const _red = Color(0xffff0000);
typedef _Item = (String, TestRowKind, String?, double);
const _blue = Color(0xff0000ff);

/// Rows with no declared extent, so the renderer measures them.
MzSliverChildDelegate _measuredRows(
  List<String> ids,
  double Function(int) height,
) => testIndexed(
  itemCount: ids.length,
  idAt: (i) => ids[i],
  itemBuilder: (_, i) => SizedBox(height: height(i), child: Text(ids[i])),
  dataVersion: Object(),
);

Widget _scroll(
  List<Widget> slivers, {
  ScrollController? controller,
  double height = 600,
  double? cacheExtent,
}) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 800,
        height: height,
        child: CustomScrollView(
          controller: controller,
          scrollCacheExtent: cacheExtent == null
              ? null
              : ScrollCacheExtent.pixels(cacheExtent),
          slivers: slivers,
        ),
      ),
    ),
  ),
);

ScrollController _controller() {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  return controller;
}

Finder _inList(String text) => find.descendant(
  of: find.byWidgetPredicate((w) => w is MzItemRow),
  matching: find.text(text),
);

/// Item height toggled by tapping it.
class _Toggle extends StatefulWidget {
  const _Toggle(this.label, this.small, this.large);
  final String label;
  final double small;
  final double large;
  @override
  State<_Toggle> createState() => _ToggleState();
}

class _ToggleState extends State<_Toggle> {
  bool _large = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => setState(() => _large = !_large),
    child: SizedBox(
      height: _large ? widget.large : widget.small,
      child: Text(widget.label),
    ),
  );
}

class _Log {
  final created = <String>[];
  final disposed = <String>[];
}

class _LifecycleRow extends StatefulWidget {
  const _LifecycleRow(this.id, this.log, {this.focusNode});
  final String id;
  final _Log log;
  final FocusNode? focusNode;
  @override
  State<_LifecycleRow> createState() => _LifecycleRowState();
}

class _LifecycleRowState extends State<_LifecycleRow> {
  @override
  void initState() {
    super.initState();
    widget.log.created.add(widget.id);
  }

  @override
  void dispose() {
    widget.log.disposed.add(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: widget.focusNode == null
        ? Text(widget.id)
        : TextField(focusNode: widget.focusNode),
  );
}

MzSliverChildDelegate _parkingData(
  List<String> ids,
  _Log log, {
  Map<String, FocusNode> focus = const {},
}) => testIndexed(
  itemCount: ids.length,
  idAt: (i) => ids[i],
  extentAt: (_) => 40,
  itemBuilder: (_, i) => _LifecycleRow(ids[i], log, focusNode: focus[ids[i]]),
  dataVersion: Object(),
);

Widget _placeholder(BuildContext _, int _) => const SizedBox(height: 40);

/// The pacing of the [_parkingData] lists, with their placeholders.
const _parkingPacing = MzMountPacing(
  chunkedMountBudget: 3,
  placeholderBuilder: _placeholder,
);

/// Pumps until [done] holds, failing after [maxFrames].
Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  int maxFrames = 40,
}) async {
  var frames = 0;
  while (!done()) {
    await tester.pump();
    expect(++frames, lessThan(maxFrames));
  }
}

void _lifecycleTests() {
  group('measurement caches', () {
    testWidgets('stale measurements are dropped when far fewer items remain', (
      tester,
    ) async {
      final controller = _controller();
      // 300 short rows. The first (measured up front) seeds a 10 px
      // estimate; every other row measures 20, so each is recorded when it
      // is first laid out while scrolling through them.
      final old = [for (var i = 0; i < 300; i++) 'old$i'];
      await tester.pumpWidget(
        _scroll([
          MzSliver(delegate: _measuredRows(old, (i) => i == 0 ? 10 : 20)),
        ], controller: controller),
      );
      for (var frame = 0; frame < 40; frame++) {
        final max = controller.position.maxScrollExtent;
        if (controller.offset >= max) break;
        controller.jumpTo((controller.offset + 500).clamp(0, max));
        await tester.pump();
      }
      expect(controller.position.maxScrollExtent, 10 + 299 * 20 - 600);
      expect(tester.getBottomLeft(find.text('old299')).dy, 600);
      controller.jumpTo(0);
      await tester.pump();

      // 100 tall rows with new ids: 300 stale entries exceed 2 x 100, so
      // the cache is collected. Unmeasured rows are then estimated from
      // live rows only (100 each), not from the stale ~20 px average.
      final fresh = [for (var i = 0; i < 100; i++) 'new$i'];
      await tester.pumpWidget(
        _scroll([
          MzSliver(delegate: _measuredRows(fresh, (_) => 100)),
        ], controller: controller),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(controller.position.maxScrollExtent, 10000 - 600);

      // Unmeasured rows far down sit where their real extents put them.
      controller.jumpTo(5000);
      await tester.pump();
      expect(tester.getTopLeft(find.text('new50')).dy, 0);
      expect(tester.getTopLeft(find.text('new52')).dy, 200);
      expect(controller.position.maxScrollExtent, 10000 - 600);
    });

    Widget toggleHost(ScrollController controller, Object version) {
      final ids = [for (var i = 0; i < 30; i++) 'r$i'];
      return _scroll(
        [
          MzSliver(
            delegate: testIndexed(
              itemCount: ids.length,
              idAt: (i) => ids[i],
              itemBuilder: (_, i) => _Toggle(ids[i], 40, 140),
              dataVersion: version,
            ),
          ),
        ],
        controller: controller,
        height: 400,
        cacheExtent: 0,
      );
    }

    testWidgets('a re-measured row moves its siblings, then moves back', (
      tester,
    ) async {
      final controller = _controller();
      await tester.pumpWidget(toggleHost(controller, 0));
      expect(controller.position.maxScrollExtent, 1200 - 400);
      expect(tester.getTopLeft(find.text('r4')).dy, 160);

      await tester.tap(find.text('r3'));
      await tester.pump();
      expect(tester.getSize(find.text('r3')).height, 140);
      expect(tester.getTopLeft(find.text('r4')).dy, 260);
      expect(controller.position.maxScrollExtent, 1300 - 400);

      // Shrinking again updates the existing measurement.
      await tester.tap(find.text('r3'));
      await tester.pump();
      expect(tester.getSize(find.text('r3')).height, 40);
      expect(tester.getTopLeft(find.text('r4')).dy, 160);
      expect(controller.position.maxScrollExtent, 1200 - 400);
    });

    testWidgets('rows smaller than the estimate fill the viewport at once', (
      tester,
    ) async {
      // The first row seeds the estimate at 300 px; the rest measure 20 px.
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              height: 400,
              child: CustomScrollView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver(
                    delegate: testIndexed(
                      itemCount: 100,
                      idAt: (i) => 'r$i',
                      itemBuilder: (_, i) => SizedBox(
                        height: i == 0 ? 300 : 20,
                        child: Text('r$i'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final top = tester.getTopLeft(find.byType(CustomScrollView)).dy;
      expect(tester.getTopLeft(find.text('r5')).dy - top, 380);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a full relayout after a re-measure keeps the viewport filled',
      (tester) async {
        // After r3 grows, a full relayout estimates unmeasured rows from the
        // running average; rows that measure smaller must not leave the
        // end of the viewport empty.
        final controller = _controller();
        await tester.pumpWidget(toggleHost(controller, 0));
        await tester.tap(find.text('r3'));
        await tester.pump();
        await tester.pumpWidget(toggleHost(controller, 1));
        await tester.pump();
        expect(tester.getTopLeft(find.text('r4')).dy, 260);
        expect(tester.getTopLeft(find.text('r5')).dy, 300);
        expect(tester.getTopLeft(find.text('r7')).dy, 380);
      },
    );

    testWidgets('a re-measured header moves the items after it', (
      tester,
    ) async {
      final controller = _controller();
      await tester.pumpWidget(
        _scroll([
          MzSliver(
            delegate: testIndexed(
              itemCount: 31,
              idAt: (i) => i == 0 ? 'h' : 'r$i',
              kindAt: (i) => i == 0 ? TestRowKind.header : TestRowKind.item,
              sectionIdAt: (i) => i == 0 ? null : 'h',
              extentAt: (i) => i == 0 ? null : 40,
              itemBuilder: (_, i) => i == 0
                  ? const _Toggle('h', 30, 80)
                  : SizedBox(height: 40, child: Text('r$i')),
            ),
          ),
        ], controller: controller),
      );
      expect(tester.getTopLeft(find.text('r1')).dy, 30);
      expect(controller.position.maxScrollExtent, 30 + 1200 - 600);

      await tester.tap(find.text('h'));
      await tester.pump();
      expect(tester.getSize(find.text('h')).height, 80);
      expect(tester.getTopLeft(find.text('r1')).dy, 80);
      expect(controller.position.maxScrollExtent, 80 + 1200 - 600);

      // Pinned at the top while scrolled, at its new height.
      controller.jumpTo(400);
      await tester.pump();
      expect(
        tester.getRect(find.text('h')),
        const Rect.fromLTWH(0, 0, 800, 80),
      );
      expect(tester.getTopLeft(find.text('r10')).dy, 80 + 360 - 400);
    });
  });

  group('parked children', () {
    final all = [for (var i = 0; i < 100; i++) 'r$i'];

    testWidgets('survive reparenting and are released afterwards', (
      tester,
    ) async {
      final log = _Log();
      final key = GlobalKey();
      Widget host(List<String> ids, {required bool wrapped}) {
        Widget list = KeyedSubtree(
          key: key,
          child: CustomScrollView(
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            slivers: [
              MzSliver(
                delegate: _parkingData(ids, log),
                pacing: _parkingPacing,
              ),
            ],
          ),
        );
        if (wrapped) {
          // Extra render objects deepen the subtree, forcing a redepth.
          list = Padding(
            padding: const EdgeInsets.only(top: 20),
            child: ColoredBox(color: _blue, child: list),
          );
        }
        return MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(height: 400, child: list),
          ),
        );
      }

      await tester.pumpWidget(host(all, wrapped: false));
      await tester.pumpAndSettle();
      final mountedBefore = log.created.length;
      expect(mountedBefore, 10);

      // Drop ten rows: they are parked, not disposed.
      await tester.pumpWidget(host(all.sublist(10), wrapped: false));
      expect(log.disposed, isEmpty);

      // Move the whole list under a new, deeper parent while parked.
      await tester.pumpWidget(host(all.sublist(10), wrapped: true));
      expect(tester.takeException(), isNull);
      expect(log.disposed.length, lessThan(10));
      expect(find.text('r0'), findsNothing);
      expect(tester.getTopLeft(find.text('r10')).dy, 20);

      await _pumpUntil(tester, () => log.disposed.length >= 10);
      expect(log.disposed.toSet(), {for (var i = 0; i < 10; i++) 'r$i'});
      expect(tester.getTopLeft(find.text('r10')).dy, 20);
      expect(tester.getTopLeft(find.text('r18')).dy, 20 + 8 * 40);

      // And back out again: parked rows from a second drop also release.
      await tester.pumpWidget(host(all.sublist(20), wrapped: true));
      await tester.pumpWidget(host(all.sublist(20), wrapped: false));
      expect(tester.takeException(), isNull);
      await _pumpUntil(tester, () => log.disposed.length >= 20);
      expect(log.disposed.toSet(), {for (var i = 0; i < 20; i++) 'r$i'});
      expect(tester.getTopLeft(find.text('r20')).dy, 0);
      expect(log.created.toSet().difference(log.disposed.toSet()), {
        for (var i = 20; i < 30; i++) 'r$i',
      });
    });

    testWidgets('a parked row that held focus releases it at once', (
      tester,
    ) async {
      final log = _Log();
      final node = FocusNode();
      addTearDown(node.dispose);
      final controller = _controller();
      await tester.pumpWidget(
        _scroll(
          [
            MzSliver(
              delegate: _parkingData(all, log, focus: {'r0': node}),
              pacing: _parkingPacing,
              addAutomaticKeepAlives: false,
            ),
          ],
          controller: controller,
          height: 400,
          cacheExtent: 0,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(node.hasFocus, isTrue);

      controller.jumpTo(2000);
      await tester.pump();
      // r0 left the list: parked (state alive) but no longer focused.
      expect(find.byType(TextField), findsNothing);
      expect(log.disposed, isNot(contains('r0')));
      expect(node.hasFocus, isFalse);
      expect(FocusManager.instance.primaryFocus, isNot(node));

      await _pumpUntil(tester, () => log.disposed.contains('r0'));
      expect(node.hasFocus, isFalse);
      expect(tester.getTopLeft(find.text('r50')).dy, 0);
    });

    testWidgets('a focused field elsewhere keeps focus when rows park', (
      tester,
    ) async {
      final log = _Log();
      final node = FocusNode();
      addTearDown(node.dispose);
      Widget host(List<String> ids) => MaterialApp(
        home: Material(
          child: Column(
            children: [
              TextField(focusNode: node),
              Expanded(
                child: CustomScrollView(
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver(
                      delegate: _parkingData(ids, log),
                      pacing: _parkingPacing,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(host(all));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(node.hasFocus, isTrue);
      await tester.pumpWidget(host(all.sublist(10)));
      expect(log.disposed, isEmpty);
      expect(node.hasFocus, isTrue);
      await _pumpUntil(tester, () => log.disposed.length >= 10);
      expect(log.disposed.toSet(), {for (var i = 0; i < 10; i++) 'r$i'});
      expect(node.hasFocus, isTrue);
    });

    testWidgets('rows park in the frame that removes the focused field', (
      tester,
    ) async {
      // The focused field leaves the tree in the build of the frame whose
      // layout parks rows (a jump): the field's element is deactivated
      // but still holds the primary focus while the list parks.
      final log = _Log();
      final controller = _controller();
      Widget host({required int field}) => MaterialApp(
        home: Material(
          child: Column(
            children: [
              TextField(key: ValueKey(field)),
              Expanded(
                child: CustomScrollView(
                  controller: controller,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                  slivers: [
                    MzSliver(
                      delegate: _parkingData(all, log),
                      pacing: _parkingPacing,
                      addAutomaticKeepAlives: false,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(host(field: 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.context, isNotNull);

      controller.jumpTo(1200);
      await tester.pumpWidget(host(field: 1));
      expect(tester.takeException(), isNull);
      await _pumpUntil(tester, () => log.disposed.contains('r0'));
      expect(tester.takeException(), isNull);
      expect(find.text('r30'), findsOneWidget);
    });
  });

  testWidgets('shrinking the item count drops rows mounted near the end', (
    tester,
  ) async {
    final log = _Log();
    final controller = _controller();
    final all = [for (var i = 0; i < 50; i++) 'r$i'];
    Widget host(List<String> ids) => _scroll(
      [MzSliver(delegate: _parkingData(ids, log))],
      controller: controller,
      height: 400,
      cacheExtent: 0,
    );
    await tester.pumpWidget(host(all));
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    expect(tester.getBottomLeft(find.text('r49')).dy, 400);

    await tester.pumpWidget(host(all.sublist(0, 20)));
    await tester.pump();
    expect(tester.takeException(), isNull);
    for (var i = 20; i < 50; i++) {
      expect(find.text('r$i'), findsNothing);
    }
    expect(log.disposed.toSet(), containsAll(['r40', 'r45', 'r49']));
    expect(controller.position.maxScrollExtent, 800 - 400);
    expect(tester.getBottomLeft(find.text('r19')).dy, 400);
  });

  group('scroll anchoring fallback', () {
    MzSliverChildDelegate data(List<String> ids, int version) => testIndexed(
      itemCount: ids.length,
      idAt: (i) => ids[i],
      extentAt: (_) => 40,
      itemBuilder: (_, i) => SizedBox(height: 40, child: Text(ids[i])),
      dataVersion: version,
    );

    testWidgets('removing the anchor and later candidates', (tester) async {
      final controller = _controller();
      var ids = [for (var i = 0; i < 100; i++) 'i$i'];
      Widget host(int version) => _scroll([
        MzSliver(delegate: data(ids, version), scrollAnchoring: true),
      ], controller: controller);
      await tester.pumpWidget(host(0));
      controller.jumpTo(2000);
      await tester.pump();
      final before = tester.getTopLeft(find.text('i56')).dy;
      // The anchor i50 and the next five candidates i51..i55 go away.
      ids = [...ids.sublist(0, 50), ...ids.sublist(56)];
      await tester.pumpWidget(host(1));
      await tester.pump();
      expect(find.text('i50'), findsNothing);
      expect(tester.getTopLeft(find.text('i56')).dy, before);
      // i56 moved up six items; the offset follows it.
      expect(controller.offset, 2000 - 240);
    });

    testWidgets('every candidate removed: the next survivor takes its place', (
      tester,
    ) async {
      final controller = _controller();
      var ids = [for (var i = 0; i < 100; i++) 'i$i'];
      Widget host(int version) => _scroll([
        MzSliver(delegate: data(ids, version), scrollAnchoring: true),
      ], controller: controller);
      await tester.pumpWidget(host(0));
      controller.jumpTo(2000);
      await tester.pump();
      final anchorTop = tester.getTopLeft(find.text('i50')).dy;
      // i45..i64 removed: all eight candidates (i50..i57) are gone.
      ids = [...ids.sublist(0, 45), ...ids.sublist(65)];
      await tester.pumpWidget(host(1));
      await tester.pump();
      expect(tester.getTopLeft(find.text('i65')).dy, anchorTop);
      expect(controller.offset, 1800);
    });
  });

  group('reveal below nested pinned headers', () {
    // outer 0-30, inner 30-60, then 200 rows of 40 from 60.
    MzSliverChildDelegate data() => testIndexed(
      itemCount: 202,
      idAt: (i) => switch (i) {
        0 => 'outer',
        1 => 'inner',
        _ => 'r${i - 2}',
      },
      kindAt: (i) => i < 2 ? TestRowKind.header : TestRowKind.item,
      sectionIdAt: (i) => switch (i) {
        0 => null,
        1 => 'outer',
        _ => 'inner',
      },
      extentAt: (i) => i < 2 ? 30 : 40,
      itemBuilder: (_, i) => SizedBox(
        height: i < 2 ? 30 : 40,
        child: Text(switch (i) {
          0 => 'outer',
          1 => 'inner',
          _ => 'r${i - 2}',
        }),
      ),
    );

    Future<ScrollController> pump(WidgetTester tester, {GlobalKey? key}) async {
      final controller = _controller();
      await tester.pumpWidget(
        _scroll([MzSliver(key: key, delegate: data())], controller: controller),
      );
      // r24 (natural 1020) sits under the pinned chain (0..60) at 20.
      controller.jumpTo(1000);
      await tester.pump();
      expect(tester.getTopLeft(find.text('outer')).dy, 0);
      expect(tester.getTopLeft(find.text('inner')).dy, 30);
      expect(tester.getTopLeft(find.text('r24')).dy, 20);
      return controller;
    }

    testWidgets('Scrollable.ensureVisible lands below both headers', (
      tester,
    ) async {
      final controller = await pump(tester);
      await Scrollable.ensureVisible(tester.element(find.text('r24')));
      await tester.pump();
      expect(tester.getTopLeft(find.text('r24')).dy, 60);
      expect(controller.offset, 1020 - 60);
    });

    testWidgets('showOnScreen reveals above and below the band', (
      tester,
    ) async {
      final controller = await pump(tester);
      tester.renderObject(find.text('r24')).showOnScreen();
      await tester.pump();
      expect(tester.getTopLeft(find.text('r24')).dy, 60);
      expect(controller.offset, 960);

      // r38 natural 1580..1620 is partly below the viewport (960 + 600).
      tester.renderObject(find.text('r38')).showOnScreen();
      await tester.pump();
      expect(tester.getBottomLeft(find.text('r38')).dy, 600);
      expect(controller.offset, 1020);

      // A pinned header is already on screen: no scroll.
      tester.renderObject(find.text('inner')).showOnScreen();
      await tester.pump();
      expect(controller.offset, 1020);
    });

    testWidgets('MzSliverState.ensureVisible lands below both headers', (
      tester,
    ) async {
      final controller = await pump(tester);
      final row = tester.element(find.text('r24'));
      unawaited(MzSliver.of(row).ensureVisible(row));
      await tester.pump();
      expect(tester.getTopLeft(find.text('r24')).dy, 60);
      expect(controller.offset, 960);
    });
  });

  group('revealIndex while busy', () {
    MzSliverChildDelegate data(int count) => testIndexed(
      itemCount: count,
      idAt: (i) => 's$i',
      kindAt: (i) => i == 0 ? TestRowKind.header : TestRowKind.item,
      sectionIdAt: (i) => i == 0 ? null : 's0',
      extentAt: (_) => 40,
      itemBuilder: (_, i) => SizedBox(height: 40, child: Text('s$i')),
    );

    void expectRevealed(WidgetTester tester, String text) {
      final top = tester.getTopLeft(find.text(text)).dy;
      expect(top, greaterThanOrEqualTo(40));
      expect(top + 40, lessThanOrEqualTo(600));
    }

    testWidgets('a reveal during a scroll animation waits for it to end', (
      tester,
    ) async {
      final list = GlobalKey<MzSliverState>();
      final controller = _controller();
      await tester.pumpWidget(
        _scroll([
          MzSliver(key: list, delegate: data(1001)),
        ], controller: controller),
      );

      controller.animateTo(
        2000,
        duration: const Duration(milliseconds: 300),
        curve: Curves.linear,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(controller.position.isScrollingNotifier.value, isTrue);
      unawaited(list.currentState!.revealIndex(700));
      await tester.pumpAndSettle();
      expectRevealed(tester, 's700');
    });

    // Reveals from a sliver built after the list, so the list's renderer
    // already holds the new data but has not laid it out yet.
    Widget host(GlobalKey<MzSliverState> list, int count, {int? revealAt}) =>
        _scroll([
          MzSliver(key: list, delegate: data(count)),
          SliverToBoxAdapter(
            child: Builder(
              builder: (_) {
                if (revealAt != null) {
                  unawaited(list.currentState!.revealIndex(revealAt));
                }
                return const SizedBox.shrink();
              },
            ),
          ),
        ]);

    testWidgets('a reveal between a data change and its layout', (
      tester,
    ) async {
      final list = GlobalKey<MzSliverState>();
      await tester.pumpWidget(host(list, 1001));
      await tester.pumpWidget(host(list, 1001, revealAt: 700));
      expect(tester.takeException(), isNull);
      await tester.pump();
      expectRevealed(tester, 's700');
    });

    testWidgets('a reveal into items added by a data change not yet laid out', (
      tester,
    ) async {
      // The range check passes against the new item count while the
      // layout arrays still describe the previous 101 items.
      final list = GlobalKey<MzSliverState>();
      await tester.pumpWidget(host(list, 101));
      await tester.pumpWidget(host(list, 1001, revealAt: 700));
      expect(tester.takeException(), isNull);
      await tester.pump();
      expectRevealed(tester, 's700');
    });
  });

  group('drag source modes', () {
    final ids = ['a', 'b', 'c', 'd', 'e'];

    Future<TestGesture> startDrag(
      WidgetTester tester,
      MzDragSourceMode mode, {
      double opacity = 0.4,
    }) async {
      await tester.pumpWidget(
        _scroll([
          MzSliver(
            delegate: testIndexed(
              itemCount: ids.length,
              idAt: (i) => ids[i],
              extentAt: (_) => 50,
              itemBuilder: (_, i) => SizedBox(height: 50, child: Text(ids[i])),
            ),
            reorder: MzReorderConfig(
              onReorder: (_) {},
              dragSourceMode: mode,
              dragSourceOpacity: opacity,
            ),
          ),
        ]),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('b')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, 110));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 300));
      return gesture;
    }

    Iterable<OpacityLayer> sourceOpacity(WidgetTester tester, int alpha) =>
        tester.layers.whereType<OpacityLayer>().where((l) => l.alpha == alpha);

    Future<void> drop(WidgetTester tester, TestGesture gesture) async {
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('ghost paints the source through an opacity layer', (
      tester,
    ) async {
      final gesture = await startDrag(tester, MzDragSourceMode.ghost);
      expect(tester.takeException(), isNull);
      expect(_inList('b'), findsOneWidget);
      expect(sourceOpacity(tester, 102), hasLength(1));
      await drop(tester, gesture);
      expect(sourceOpacity(tester, 102), isEmpty);
    });

    testWidgets('ghost at zero opacity skips painting the source', (
      tester,
    ) async {
      final gesture = await startDrag(
        tester,
        MzDragSourceMode.ghost,
        opacity: 0,
      );
      expect(tester.takeException(), isNull);
      expect(_inList('b'), findsOneWidget);
      // Each row paints into its own repaint boundary; the skipped source's
      // layer is left out of the sliver's composited tree.
      Layer? rowLayer(String id) => tester
          .renderObject<RenderRepaintBoundary>(rowBoundary(_inList(id)))
          .debugLayer;
      expect(rowLayer('a')?.parent, isNotNull);
      expect(rowLayer('b')?.parent, isNull);
      await drop(tester, gesture);
    });

    testWidgets('hidden keeps the source mounted while skipping paint', (
      tester,
    ) async {
      final gesture = await startDrag(tester, MzDragSourceMode.hidden);
      expect(tester.takeException(), isNull);
      expect(_inList('b'), findsOneWidget);
      expect(sourceOpacity(tester, 102), isEmpty);
      Layer? rowLayer(String id) => tester
          .renderObject<RenderRepaintBoundary>(rowBoundary(_inList(id)))
          .debugLayer;
      expect(rowLayer('a')?.parent, isNotNull);
      expect(rowLayer('b')?.parent, isNull);
      // The remaining rows keep their items around the hole.
      expect(tester.getTopLeft(_inList('a')).dy, 0);
      await drop(tester, gesture);
      expect(_inList('b'), findsOneWidget);
      expect(rowLayer('b')?.parent, isNotNull);
    });

    testWidgets('original paints the source unchanged', (tester) async {
      final gesture = await startDrag(tester, MzDragSourceMode.original);
      expect(tester.takeException(), isNull);
      expect(_inList('b'), findsOneWidget);
      expect(sourceOpacity(tester, 102), isEmpty);
      await drop(tester, gesture);
    });
  });

  group('decorations in reversed axes', () {
    // outer 0-30, inner 30-60, a 60-100, b 104-144, next 144-174, c to 214.
    final items = <_Item>[
      ('outer', TestRowKind.header, null, 30),
      ('inner', TestRowKind.header, 'outer', 30),
      ('a', TestRowKind.item, 'inner', 40),
      ('b', TestRowKind.item, 'inner', 40),
      ('next', TestRowKind.header, null, 30),
      ('c', TestRowKind.item, 'next', 40),
    ];
    const total = 214.0;

    Widget host({
      Axis axis = Axis.vertical,
      bool reverse = false,
      TextDirection direction = TextDirection.ltr,
    }) => MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: CustomScrollView(
          scrollDirection: axis,
          reverse: reverse,
          slivers: [
            MzSliver(
              delegate: testIndexed(
                itemCount: items.length,
                idAt: (i) => items[i].$1,
                kindAt: (i) => items[i].$2,
                sectionIdAt: (i) => items[i].$3,
                extentAt: (i) => items[i].$4,
                itemBuilder: (_, i) => SizedBox(
                  height: items[i].$4,
                  width: items[i].$4,
                  child: Text(items[i].$1),
                ),
              ),
              layout: const MzListLayout(
                spacing: 4,
                divider: MzSliverDivider(color: _red, thickness: 2, indent: 16),
              ),
              sectionDecoration: MzSectionDecoration.builder(
                (section) => items[section.headerIndex].$1 == 'outer'
                    ? const MzSectionDecoration(
                        decoration: BoxDecoration(color: _blue),
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );

    RenderObject sliver(WidgetTester tester) =>
        tester.renderObject(find.byType(MzSliver));

    testWidgets('a reversed vertical list paints from the bottom', (
      tester,
    ) async {
      await tester.pumpWidget(host(reverse: true));
      expect(tester.takeException(), isNull);
      // Spans mirror within the 214 px paint extent.
      expect(
        sliver(tester),
        paints
          ..rect(
            rect: const Rect.fromLTRB(0, total - 144, 800, total),
            color: _blue,
          )
          ..rect(
            rect: const Rect.fromLTRB(16, total - 103, 800, total - 101),
            color: _red,
          ),
      );
      // Children agree: the sliver sits at the viewport bottom.
      const top = 600 - total;
      expect(tester.getRect(find.text('a')).top, top + total - 100);
      expect(tester.getRect(find.text('outer')).bottom, 600);
    });

    testWidgets('a right-to-left horizontal list paints from the right', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(axis: Axis.horizontal, direction: TextDirection.rtl),
      );
      expect(tester.takeException(), isNull);
      expect(
        sliver(tester),
        paints
          ..rect(
            rect: const Rect.fromLTRB(total - 144, 0, total, 600),
            color: _blue,
          )
          ..rect(
            rect: const Rect.fromLTRB(total - 103, 16, total - 101, 600),
            color: _red,
          ),
      );
      const left = 800 - total;
      expect(tester.getRect(find.text('a')).left, left + total - 100);
      expect(tester.getRect(find.text('outer')).right, 800);
    });
  });
}

// ---- row identity ----

// Row identity (slivers wave 2a): like RenderSliverMultiBoxAdaptor, the list
// knows a row's key only from its mounted element. It keeps no key of a row
// that is not mounted, and no measured extent of one through a new data
// version.

const _n = 400;

double _heightOf(int id) => 20 + (id % 5).toDouble();

/// Rows of [order], keyed by id, of self-measured heights, at [version],
/// counting the key lookups in [lookups].
MzSliverChildDelegate _data(
  List<int> order, {
  required Object version,
  List<int>? lookups,
}) {
  Map<String, int>? positions;
  return MzSliverChildBuilderDelegate(
    childCount: order.length,
    findChildIndexCallback: lookups == null
        ? null
        : (key) {
            lookups.add(0);
            return (positions ??= {
              for (var i = 0; i < order.length; i++) 'row-${order[i]}': i,
            })[(key as ValueKey<String>).value];
          },
    dataVersion: version,
    builder: (_, i) => SizedBox(
      key: ValueKey<String>('row-${order[i]}'),
      height: _heightOf(order[i]),
    ),
  );
}

Widget _host(MzSliverChildDelegate data, ScrollController controller) =>
    testHost([MzSliver(delegate: data)], controller: controller);

/// Pumps [data] and scrolls it end to end, so that every row is measured,
/// then back to the top.
Future<ScrollController> _measureAll(
  WidgetTester tester,
  MzSliverChildDelegate data,
) async {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(_host(data, controller));
  while (controller.offset < controller.position.maxScrollExtent) {
    controller.jumpTo(
      (controller.offset + 300).clamp(0, controller.position.maxScrollExtent),
    );
    await tester.pump();
  }
  controller.jumpTo(0);
  await tester.pump();
  return controller;
}

RenderMzSliver _renderer(WidgetTester tester) =>
    tester.renderObject<RenderMzSliver>(find.byType(MzSliver));

int _measuredCount(RenderMzSliver renderer) {
  var count = 0;
  for (var i = 0; i < renderer.items.rowLength; i++) {
    if (!renderer.items.measuredAt(i).isNaN) count++;
  }
  return count;
}

void _rowIdentityTests() {
  final forward = List<int>.generate(_n, (i) => i);
  final reversed = forward.reversed.toList(growable: false);

  testWidgets('a new data version looks up each measured row once', (
    tester,
  ) async {
    final lookups = <int>[];
    final controller = await _measureAll(
      tester,
      _data(forward, version: 0, lookups: lookups),
    );
    final renderer = _renderer(tester);
    expect(_measuredCount(renderer), _n, reason: 'every row was measured');
    lookups.clear();
    await tester.pumpWidget(
      _host(_data(reversed, version: 1, lookups: lookups), controller),
    );
    // The element takes the answers of the mounted rows from there.
    expect(lookups.length, _n);
    lookups.clear();
    controller.jumpTo(600);
    await tester.pump();
    expect(lookups, isEmpty, reason: 'none to scroll');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new data version keeps the measured extent of every row by '
      'its key', (tester) async {
    final controller = await _measureAll(
      tester,
      _data(forward, version: 0, lookups: []),
    );
    final renderer = _renderer(tester);
    final total = renderer.items.totalExtent;
    await tester.pumpWidget(
      _host(_data(reversed, version: 1, lookups: []), controller),
    );
    for (var i = 0; i < _n; i++) {
      expect(renderer.items.measuredAt(_n - 1 - i), _heightOf(i));
    }
    expect(renderer.items.totalExtent, total);
    // The rows on screen show their own heights, the new order's.
    for (var i = 0; i < 5; i++) {
      expect(
        tester.getSize(find.byKey(ValueKey<String>('row-${reversed[i]}'))),
        Size(800, _heightOf(reversed[i])),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new data version without a key lookup keeps the measured '
      'extents by index', (tester) async {
    final controller = await _measureAll(tester, _data(forward, version: 0));
    final renderer = _renderer(tester);
    await tester.pumpWidget(_host(_data(forward, version: 1), controller));
    expect(_measuredCount(renderer), _n);
    expect(tester.takeException(), isNull);
  });
}

// ---- swap ----

// ignore_for_file: lines_longer_than_80_chars, tables of cases

// RenderMzSliver behaviour: layout and delegate hot-swaps that keep item State. Split from the former
// render_internals_test.dart; runs against the public surface
// (`MzPinnedSectionListView` from the test fixture).

void _swapTests() {
  // Regression: when a consumer hot-swaps from a list-style layout to a
  // grid-style layout (or vice versa) without re-keying the widget tree,
  // the renderer's `set sliverLayout` calls
  // `newLayout.shouldRelayout(oldLayout)` to detect the change.
  // `shouldRelayout` overrides used to narrow the parameter type via
  // `covariant`, so the cross-class call threw a runtime `TypeError`.
  // Now they accept the base [MzSliverLayout] and type-check
  // internally — this test guards the contract.
  group('layout cross-class hot-swap', () {
    final items = [
      TestRow.header(
        id: 'h',
        builder: (_) => const TestHeader(label: 'Section'),
      ),
      for (var i = 0; i < 6; i++)
        TestRow.item(
          id: 'i$i',
          extent: 40,
          builder: (_) => TestFixedItem(label: 'Item $i'),
        ),
    ];

    testWidgets('list → grid swap does not throw', (tester) async {
      var isGrid = false;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return MzPinnedSectionListView(
                    items: items,
                    gridDelegate: isGrid
                        ? const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            childAspectRatio: 4,
                          )
                        : null,
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(find.text('Item 0'), findsOneWidget);

      rebuild(() => isGrid = true);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Item 0'), findsOneWidget);
    });

    testWidgets('grid → list swap does not throw', (tester) async {
      var isGrid = true;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return MzPinnedSectionListView(
                    items: items,
                    gridDelegate: isGrid
                        ? const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            childAspectRatio: 4,
                          )
                        : null,
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(find.text('Item 0'), findsOneWidget);

      rebuild(() => isGrid = false);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Item 0'), findsOneWidget);
    });
  });

  // Regression: toggling `reorder:` from null → non-null (or back)
  // should NOT remount item subtrees. The `MzReorderableItem` wrapper
  // is always present in the element tree; only its `controller`
  // field changes on toggle. Without that, every mounted cell's
  // `State` (including any `TextEditingController` / `FocusNode`)
  // would be disposed and re-created on every toggle — visible as a
  // perceptible pause when enabling reorder on a long list.
  group('reorder toggle preserves item State', () {
    testWidgets('enabling reorder does not remount item state', (tester) async {
      // Stateful cell that increments a counter on every initState.
      // If the State is disposed + remounted, the counter goes back
      // to 0 — that's the regression we're guarding against.
      var initCallCount = 0;
      Widget cellBuilder(BuildContext _) =>
          CountInitsCell(onInit: () => initCallCount++);
      final items = [
        for (var i = 0; i < 4; i++)
          TestRow.item(id: 'i$i', extent: 40, builder: cellBuilder),
      ];

      var reorderEnabled = false;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return MzPinnedSectionListView(
                    items: items,
                    reorder: MzReorderConfig(
                      enabled: reorderEnabled,
                      onReorder: (_) {},
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      // Four cells mounted; each ran initState once.
      expect(initCallCount, 4);

      // Toggle reorder on — items must NOT be re-initialised.
      rebuild(() => reorderEnabled = true);
      await tester.pump();
      expect(
        initCallCount,
        4,
        reason: 'enabling reorder must not remount item State',
      );

      // Toggle back off — still no extra inits.
      rebuild(() => reorderEnabled = false);
      await tester.pump();
      expect(
        initCallCount,
        4,
        reason: 'disabling reorder must not remount item State',
      );
    });
  });

  // Regression: when the consumer swaps in a new delegate that has
  // the same item list but different layout config (e.g. flipping
  // between two grid configurations), the renderer should treat it
  // as a pure relayout — no item widget remount, no re-running of
  // _indexPinnedItems. Item cell `State` survives the swap.
  group('delegate-only swap preserves item State', () {
    testWidgets('grid → grid swap with same items does not remount cells', (
      tester,
    ) async {
      var initCallCount = 0;
      Widget cellBuilder(BuildContext _) =>
          CountInitsCell(onInit: () => initCallCount++);
      final items = [
        for (var i = 0; i < 4; i++)
          TestRow.item(
            id: 'i$i',
            // Grid mode is rigid-extent — declared height becomes
            // a hint; the gridDelegate's own aspect drives the height.
            builder: cellBuilder,
          ),
      ];

      var crossAxisCount = 2;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return MzPinnedSectionListView(
                    items: items,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      childAspectRatio: 2,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(initCallCount, 4);

      // Same items, different grid config — should be a delegate-only
      // swap. No re-initialisation of cell State expected.
      rebuild(() => crossAxisCount = 4);
      await tester.pump();
      expect(
        initCallCount,
        4,
        reason:
            'grid → grid swap with identical items must NOT remount '
            'cell State (no fresh _PersonRowState / TextEditingControllers)',
      );

      // Spacing-only swap is also a delegate-only swap.
      rebuild(() => crossAxisCount = 2);
      await tester.pump();
      expect(
        initCallCount,
        4,
        reason: 'swapping back must still not remount cells',
      );
    });
  });
}

// ---- find child null ----

// A key lookup (findChildIndexCallback) that answers null keeps the row at
// its index, as Flutter's SliverMultiBoxAdaptorElement.performRebuild does
// (`findIndexByKey(key) ?? index`); the widget built there then decides, as
// `updateChild` does with Widget.canUpdate: the same key keeps the element
// and its state, another key means the row left.

class _FindNullRow extends StatefulWidget {
  const _FindNullRow({super.key, required this.label});

  final String label;

  @override
  State<_FindNullRow> createState() => _FindNullRowState();
}

class _FindNullRowState extends State<_FindNullRow> {
  /// Opened by a tap: the row shows its detail line.
  bool open = false;

  final FocusNode node = FocusNode();

  @override
  void dispose() {
    node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: node,
    child: GestureDetector(
      onTap: () => setState(() => open = true),
      child: SizedBox(
        height: 20,
        child: Text(open ? '${widget.label} (open)' : widget.label),
      ),
    ),
  );
}

void _findChildNullTests() {
  /// A list of 50 rows keyed `r<id>`, where [ids] gives each index's id,
  /// with a key lookup that answers null for every key.
  Widget list({
    required Object version,
    required String suffix,
    bool grouped = false,
    List<int>? ids,
    void Function()? onLookup,
    bool lookup = true,
  }) => Directionality(
    textDirection: TextDirection.ltr,
    child: CustomScrollView(
      slivers: [
        MzSliver(
          delegate: MzSliverChildBuilderDelegate(
            childCount: 50,
            dataVersion: version,
            itemKindBuilder: grouped
                ? (i) => i % 10 == 0
                      ? const MzSliverItemKind.header(level: 0)
                      : MzSliverItemKind.item
                : null,
            findChildIndexCallback: lookup
                ? (key) {
                    onLookup?.call();
                    return null;
                  }
                : null,
            builder: (context, i) {
              final id = ids?[i] ?? i;
              return _FindNullRow(key: ValueKey('r$id'), label: 'r$id$suffix');
            },
          ),
        ),
      ],
    ),
  );

  for (final grouped in [false, true]) {
    testWidgets('a null key lookup keeps the row state: grouped $grouped', (
      tester,
    ) async {
      var lookups = 0;
      await tester.pumpWidget(
        list(
          version: 1,
          suffix: '',
          grouped: grouped,
          onLookup: () => lookups++,
        ),
      );
      final before = {
        for (var i = 0; i < 5; i++)
          i: tester.state<_FindNullRowState>(find.byKey(ValueKey('r$i'))),
      };
      // A new version: every mounted row's key is looked up, and none is
      // found.
      await tester.pumpWidget(
        list(
          version: 2,
          suffix: '!',
          grouped: grouped,
          onLookup: () => lookups++,
        ),
      );
      expect(lookups, greaterThan(0));
      for (final MapEntry(key: i, value: state) in before.entries) {
        expect(
          tester.state<_FindNullRowState>(find.byKey(ValueKey('r$i'))),
          same(state),
          reason: 'row $i keeps its element',
        );
        expect(find.text('r$i!'), findsOneWidget);
      }
    });
  }

  testWidgets(
    'an open row keeps its State and focus through a null key lookup when '
    'its index builds the same key, at one build per mounted row',
    (tester) async {
      await tester.pumpWidget(list(version: 1, suffix: ''));
      await tester.tap(find.text('r3'));
      await tester.pump();
      final state = tester.state<_FindNullRowState>(
        find.byKey(const ValueKey('r3')),
      );
      state.node.requestFocus();
      await tester.pump();
      expect(find.text('r3 (open)'), findsOneWidget);
      expect(state.node.hasFocus, isTrue);
      final mounted = find.byType(_FindNullRow).evaluate().length;

      final counters = debugMzSliverCounters = MzSliverCounters();
      addTearDown(() => debugMzSliverCounters = null);
      await tester.pumpWidget(list(version: 2, suffix: '!'));
      // The key check's build is the row's build: no row builds twice,
      // and none mounts again.
      expect(counters.rowsBuilt, mounted);
      expect(counters.rowsMounted, 0);
      debugMzSliverCounters = null;

      expect(
        tester.state<_FindNullRowState>(find.byKey(const ValueKey('r3'))),
        same(state),
      );
      expect(state.open, isTrue);
      expect(find.text('r3! (open)'), findsOneWidget);
      expect(state.node.hasFocus, isTrue);
    },
  );

  testWidgets('a null key lookup at an index that builds another key: the '
      'row left, and a new one mounts there', (tester) async {
    await tester.pumpWidget(list(version: 1, suffix: ''));
    await tester.tap(find.text('r3'));
    await tester.pump();
    final old = tester.state<_FindNullRowState>(
      find.byKey(const ValueKey('r3')),
    );
    final mounted = find.byType(_FindNullRow).evaluate().length;

    // Row 3 is replaced by a new id at its index; the others keep theirs.
    final ids = [
      for (var i = 0; i < 50; i++)
        if (i == 3) 100 else i,
    ];
    final counters = debugMzSliverCounters = MzSliverCounters();
    addTearDown(() => debugMzSliverCounters = null);
    await tester.pumpWidget(list(version: 2, suffix: '', ids: ids));
    // One build per mounted row, plus the new row's (Flutter pays it too:
    // the build that told the key apart is not the new row's element).
    expect(counters.rowsBuilt, mounted + 1);
    expect(counters.rowsMounted, 1);
    debugMzSliverCounters = null;

    expect(find.byKey(const ValueKey('r3')), findsNothing);
    final fresh = tester.state<_FindNullRowState>(
      find.byKey(const ValueKey('r100')),
    );
    expect(fresh, isNot(same(old)));
    expect(fresh.open, isFalse);
    expect(old.mounted, isFalse);
  });

  testWidgets('without a key lookup a keyed row stays at its index: the '
      'same key keeps its State, another key mounts its content again', (
    tester,
  ) async {
    await tester.pumpWidget(list(version: 1, suffix: '', lookup: false));
    final kept = tester.state<_FindNullRowState>(
      find.byKey(const ValueKey('r2')),
    );
    final replaced = tester.state<_FindNullRowState>(
      find.byKey(const ValueKey('r3')),
    );
    final ids = [
      for (var i = 0; i < 50; i++)
        if (i == 3) 100 else i,
    ];
    await tester.pumpWidget(
      list(version: 2, suffix: '!', ids: ids, lookup: false),
    );
    expect(
      tester.state<_FindNullRowState>(find.byKey(const ValueKey('r2'))),
      same(kept),
    );
    expect(find.text('r2!'), findsOneWidget);
    expect(replaced.mounted, isFalse);
    expect(find.text('r100!'), findsOneWidget);
  });
}
