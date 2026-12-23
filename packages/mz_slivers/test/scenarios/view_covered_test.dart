// Every item whose place reaches into the view or its cache area is built, in
// the frame that puts it there: whatever moved the items in that layout (rows
// that measured, a new estimate of the others, a header that pins now), and
// also when the scroll offset cannot follow.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/test_host.dart';

const _viewport = 600.0;

enum _Headers { none, scrolling, pinned }

void main() {
  for (final columns in [1, 3]) {
    for (final headers in _Headers.values) {
      testWidgets('$columns columns, ${headers.name} headers: no item is '
          'missing after a jump, an edit, a resize or a reveal', (
        tester,
      ) async {
        final missing = <String>[];
        for (final seed in fuzzSeeds(40)) {
          final run = _Run(tester, seed, columns, headers);
          if (await run.firstMissing() case final found?) missing.add(found);
        }
        expect(missing, isEmpty, reason: '${missing.length} seeds');
      });
    }
  }

  testWidgets('a jump whose tiles raise the estimate leaves no column blank at '
      'the top', (tester) async {
    // The first view measures tiles 0 to 6, which estimates the others at 221:
    // tile 8 then ends at 1043, right above the view jumped to. The tiles there
    // raise the estimate to 254, which moves that end into the view, but not
    // tile 9 in the other column.
    double height(int i) => i == 1 ? 950 : (i < 9 ? 100 : 300);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testHost(
        [
          MzSliver.builder(
            itemCount: 60,
            layout: MzMasonryLayout.count(
              crossAxisCount: 2,
              estimatedItemExtent: _viewport,
            ),
            itemBuilder: (_, i) =>
                SizedBox(height: height(i), child: Text('$i')),
          ),
        ],
        controller: controller,
        height: _viewport,
        cacheExtent: 0,
      ),
    );
    controller.jumpTo(1043);
    await tester.pump();

    final tops = <double, double>{};
    for (final element in find.byType(Text).evaluate()) {
      final Offset(:dx, :dy) = (element.renderObject! as RenderBox)
          .localToGlobal(Offset.zero);
      tops[dx] = math.min(dy, tops[dx] ?? dy);
    }
    expect(tops, hasLength(2));
    expect(tops.values, everyElement(lessThanOrEqualTo(0)));
  });

  testWidgets('a list that keeps its place as its end shrinks builds the rows '
      'of that place', (tester) async {
    final run = _Run(tester, 1094, 3, _Headers.none);
    expect(await run.firstMissing(), isNull);
  });

  testWidgets('a jump past pinned headers of other heights lays the masonry '
      'out again once', (tester) async {
    final random = math.Random(3);
    final heights = [
      for (var i = 0; i < 20000; i++) 20.0 + random.nextInt(300),
    ];
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testHost(
        [
          MzSliver.builder(
            itemCount: heights.length,
            layout: MzMasonryLayout.count(crossAxisCount: 3),
            itemKindBuilder: (i) => i % 40 == 0
                ? const MzSliverItemKind.header(level: 0)
                : MzSliverItemKind.item,
            itemBuilder: (_, i) => SizedBox(height: heights[i]),
          ),
        ],
        controller: controller,
        height: _viewport,
      ),
    );
    final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
    final before = render.debugFullLayouts;
    controller.jumpTo(400000);
    await tester.pump();
    expect(render.debugFullLayouts - before, lessThanOrEqualTo(1));
  });

  testWidgets('rows without a height do not lay the list out again and again', (
    tester,
  ) async {
    await tester.pumpWidget(
      testHost([
        MzSliver.builder(
          itemCount: 4000,
          layout: MzMasonryLayout.count(crossAxisCount: 3),
          itemBuilder: (_, i) => SizedBox(height: i < 3000 ? 0 : 50),
        ),
      ], height: _viewport),
    );
    final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
    expect(render.debugFullLayouts, lessThanOrEqualTo(3));
  });
}

/// The items placed in the view of [render] or its cache area that are not
/// built, or built elsewhere. A jump while the position scrolls (a ballistic
/// one, back into the range) leaves the cache area for the next frame.
List<int> _missing(RenderMzSliver render) {
  final items = render.items;
  final constraints = render.constraints;
  final viewOnly = render.jumpedLastLayout;
  final start =
      constraints.scrollOffset + (viewOnly ? 0 : constraints.cacheOrigin);
  final end =
      start +
      (viewOnly
          ? constraints.remainingPaintExtent
          : constraints.remainingCacheExtent);
  bool shows(int i) {
    final child = render.itemChildren[i];
    return child != null &&
        !render.isKeptAliveOffstage(child) &&
        child.size.height == items.extentAt(i) &&
        (render.isPinnedItem(i) ||
            render.childMainAxisPosition(child) ==
                items.offsetAt(i) - constraints.scrollOffset);
  }

  return [
    for (var i = 0; i < items.placedBefore; i++)
      if (items.offsetAt(i) < end &&
          items.offsetAt(i) + items.extentAt(i) > start &&
          !shows(i))
        i,
  ];
}

class _Run {
  _Run(this.tester, this.seed, this.columns, this.headers)
    : random = math.Random(seed) {
    cacheExtent = random.nextBool() ? 0 : null;
    reverse = random.nextBool();
    declared = random.nextInt(3);
    corrects = random.nextInt(3) > 0;
    anchoring = random.nextInt(3) == 0;
    easing = random.nextInt(3) == 0;
  }

  final WidgetTester tester;
  final int seed;
  final int columns;
  final _Headers headers;
  final math.Random random;
  final controller = ScrollController();
  final _list = GlobalKey<MzSliverState>();
  late final double? cacheExtent;
  late final bool reverse;
  late final bool anchoring;
  late final bool easing;

  /// Of three items, how many declare their extent.
  late final int declared;

  /// Whether the parent of the list takes its scroll corrections.
  late final bool corrects;

  late List<({int id, bool header, double height})> rows;
  int _nextId = 0;
  int _version = 0;

  ({int id, bool header, double height}) _row() => (
    id: _nextId++,
    header: headers != .none && random.nextInt(10) == 0,
    height: 12.0 + random.nextInt(random.nextInt(6) == 0 ? 600 : 60),
  );

  Future<String?> firstMissing() async {
    rows = [for (var i = 60 + random.nextInt(200); i > 0; i--) _row()];
    var log = 'mount';
    await _show();
    var missing = _found();
    for (var step = 0; step < 25 && missing.isEmpty; step++) {
      final at = random.nextInt(rows.length);
      final end = controller.position.maxScrollExtent;
      switch (random.nextInt(7)) {
        case 0:
          controller.jumpTo(random.nextDouble() * end);
          log = 'jump';
        case 1:
          controller.jumpTo(end);
          log = 'jump to the end';
        case 2:
          final (:id, :header, height: _) = rows[at];
          rows = [...rows]
            ..[at] = (id: id, header: header, height: _row().height);
          log = 'resize $at';
        case 3:
          rows = [...rows]..insert(at, _row());
          log = 'insert at $at';
        case 4:
          unawaited(_list.currentState!.revealIndex(at));
          log = 'reveal $at';
        default:
          controller.jumpTo(
            (controller.offset + random.nextInt(500) - 250).clamp(0, end),
          );
          log = 'scroll';
      }
      await _show();
      missing = _found();
      log = 'step $step ($log)';
    }
    final offset = controller.offset;
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    return missing.isEmpty
        ? null
        : 'seed $seed: $missing missing at $offset after $log, cache '
              '$cacheExtent, reverse $reverse, declared $declared, '
              'corrects $corrects, anchoring $anchoring, easing $easing';
  }

  List<int> _found() =>
      _missing(tester.renderObject(find.byType(MzSliver, skipOffstage: false)));

  Future<void> _show() {
    final shown = rows;
    _version++;
    final list = MzSliver.builder(
      key: _list,
      itemCount: shown.length,
      dataVersion: _version,
      scrollAnchoring: anchoring,
      extentEasing: easing ? const MzExtentEasing() : null,
      layout: columns == 1
          ? const MzListLayout()
          : MzMasonryLayout.count(crossAxisCount: columns),
      itemKindBuilder: headers == .none
          ? null
          : (i) => shown[i].header
                ? MzSliverItemKind.header(level: 0, pinned: headers == .pinned)
                : MzSliverItemKind.item,
      itemExtentBuilder: declared == 0
          ? null
          : (i) => shown[i].id % 3 < declared ? shown[i].height : null,
      itemBuilder: (_, i) =>
          SizedBox(key: ValueKey(shown[i].id), height: shown[i].height),
    );
    return tester.pumpWidget(
      testHost(
        [
          if (corrects) list else SliverCrossAxisGroup(slivers: [list]),
        ],
        controller: controller,
        height: _viewport,
        cacheExtent: cacheExtent,
        reverse: reverse,
      ),
    );
  }
}
