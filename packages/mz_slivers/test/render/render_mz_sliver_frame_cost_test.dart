import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/widgets/sliver.dart';

import '../support/layout_harness.dart';
import '../support/test_host.dart';
import '../support/test_pinned_section_list_view.dart';
import '../support/test_rows.dart';
import '../support/test_widgets.dart';

void main() {
  group('frame cost', _frameCostTests);
  group('read walk cost', _readWalkCostTests);
  group('correction cap', _correctionCapTests);
  group('estimates', _estimatesTests);
  group('lazy default', _lazyDefaultTests);
  group('lazy index', _lazyIndexTests);
  group('lazy shrink end', _lazyShrinkEndTests);
  group('splice', _spliceTests);
  group('stale relayout', _staleRelayoutTests);
  group('visible range', _visibleRangeTests);
  group('grid resize', _gridResizeTests);
  group('grid spacing', _gridSpacingTests);
  group('render edge coverage', _renderEdgeCoverageTests);
}

void _renderEdgeCoverageTests() {
  testWidgets(
    'getters, itemHasFixedExtent, SliverPadding trailing, and pacing pinned',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      const spacing = MzSectionSpacing(before: 12, after: 8);
      const easing = MzExtentEasing();
      var textDir = TextDirection.ltr;
      Widget buildEdge() => MaterialApp(
        home: Directionality(
          textDirection: textDir,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 240,
              child: CustomScrollView(
                controller: controller,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.all(4),
                    sliver: MzSliver(
                      layout: const MzListLayout(
                        padding: EdgeInsetsDirectional.only(start: 8),
                      ),
                      sectionSpacing: spacing,
                      extentEasing: easing,
                      pinning: const MzSliverPinning(
                        release: MzPinRelease.slide,
                      ),
                      pacing: const MzMountPacing(
                        chunkedMountBudget: 2,
                        progressiveMounting: true,
                        progressiveJumps: true,
                      ),
                      delegate: MzSliverChildBuilderDelegate(
                        childCount: 40,
                        itemKindBuilder: (i) => switch (i) {
                          0 ||
                          4 ||
                          20 => const MzSliverItemKind.header(level: 0),
                          19 || 39 => const MzSliverItemKind.footer(level: 0),
                          _ => MzSliverItemKind.item,
                        },
                        itemExtentBuilder: (i) =>
                            i == 0 || i == 4 || i == 19 ? 40 : 44,
                        builder: (_, i) =>
                            SizedBox(height: 40, child: Text('e$i')),
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 200)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(buildEdge());
      final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      // Direct getter & helper coverage (lines 282, 664, 755, 781, 858, 889).
      expect(render.sectionSpacing, spacing);
      expect(render.extentEasing, easing);
      expect(render.itemHasFixedExtent(0), isTrue);
      expect(render.spacingForSection(20), isNotNull);
      expect(render.pinnedItemCanWait(999), isFalse);
      expect(render.pinnedItemCanWait(0), isTrue);
      expect(render.pinnedItemCanWait(19), isFalse);
      // Backward walk in fillFromVisibleItemNear (line 858): ask near last
      // visible item (index 4 = header) so `after` is out of visible range and
      // `before = 3` wins!
      expect(render.fillFromVisibleItemNear(4), 3);
      // Flip textDirection with directional padding -> hits lines 591-592!
      textDir = TextDirection.rtl;
      await tester.pumpWidget(buildEdge());
      // Scroll so SliverPadding ancestor loop in _hasTrailingSliver (2581) and
      // pacing pinnedItemCanWait (889-896) run.
      controller.jumpTo(320);
      await tester.pump();
      expect(render.pinnedItemCanWait(0), isFalse);
      // Jump near end where forward items are built so fillAnchor walks back.
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(render.pinnedHeaders, isNotEmpty);
    },
  );

  testWidgets(
    'rigid grid with declared loose headers/footers exhausts _itemProbe',
    (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 300,
            height: 240,
            child: CustomScrollView(
              slivers: [
                MzSliver(
                  layout: const MzGridLayout(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisExtent: 40,
                    ),
                  ),
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 10,
                    itemKindBuilder: (i) => switch (i) {
                      0 => const MzSliverItemKind.header(
                        level: 0,
                        pinned: false,
                      ),
                      9 => const MzSliverItemKind.footer(
                        level: 0,
                        pinned: false,
                      ),
                      _ => MzSliverItemKind.item,
                    },
                    itemExtentBuilder: (i) => i == 0 || i == 9 ? 36 : null,
                    builder: (_, i) => SizedBox(height: 36, child: Text('g$i')),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('g0'), findsOneWidget);
    },
  );

  testWidgets(
    'lazy delegate: declared pinned estimate, rebin, and stale spacing drop',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget build() => Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 300,
          height: 200,
          child: CustomScrollView(
            controller: controller,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            slivers: [
              MzSliver(
                sectionSpacing: MzSectionSpacing.builder(
                  (_) => const MzSectionSpacing(before: 8),
                ),
                delegate: MzSliverChildBuilderDelegate(
                  childCount: 80,
                  itemKindBuilder: (i) {
                    if (i == 0 || i == 10 || i == 40) {
                      return const MzSliverItemKind.header(level: 0);
                    }
                    return MzSliverItemKind.item;
                  },
                  // Header 0 has declared extent 50, header 10 is undeclared ->
                  // _readPinnedDeclared > 0 estimates header 10 before measure!
                  itemExtentBuilder: (i) => i == 0 ? 50 : null,
                  itemSectionBuilder: (i) => i == 0 || i == 10 || i == 40
                      ? null
                      : (i < 10 ? 0 : (i < 40 ? 10 : 40)),
                  itemSectionEndBuilder: (h) =>
                      h == 0 ? 10 : (h == 10 ? 40 : 80),
                  builder: (_, i) => SizedBox(height: 44, child: Text('lz$i')),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(build());
      final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      // First read section 10 so it's in compiledIndex.sectionIndices and
      // cached in _spacingOf[10] (uncached call -> hits line 664!).
      render.readItems(0, 15);
      expect(render.spacingForSection(10), isNotNull);
      // Swap sectionSpacing builder returning SAME value for visible section 0
      // so _respaceShown keeps _spacingOf[10] stale (_staleSpacingCount == 1).
      // Then readItems(10, 45) drops section 10 from _spacingOf via
      // _invalidateSpacingForRead -> hits lines 1706-1707, 1716!
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 200,
              child: CustomScrollView(
                controller: controller,
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MzSliver(
                    sectionSpacing: MzSectionSpacing.builder(
                      (_) => const MzSectionSpacing(before: 8),
                    ),
                    delegate: MzSliverChildBuilderDelegate(
                      childCount: 80,
                      itemKindBuilder: (i) => i == 0 || i == 10 || i == 40
                          ? const MzSliverItemKind.header(level: 0)
                          : MzSliverItemKind.item,
                      itemExtentBuilder: (i) => i == 0 ? 50 : null,
                      itemSectionBuilder: (i) => i == 0 || i == 10 || i == 40
                          ? null
                          : (i < 10 ? 0 : (i < 40 ? 10 : 40)),
                      itemSectionEndBuilder: (h) =>
                          h == 0 ? 10 : (h == 10 ? 40 : 80),
                      builder: (_, i) =>
                          SizedBox(height: 44, child: Text('lz$i')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      // Directly record a measurement on unread item 40 before readItems(10, 45)
      // discovers item 40 is a header -> hits _takeRead unbin/bin (1670-1672)!
      render.items.record(40, 44);
      render.readItems(10, 45);
      expect(render.spacingForSection(40), isNotNull);
      // Also cover _readPinnedDeclared fallback in _itemEstimateNow (1269):
      // lazy delegate with declared header 0 (50px) and 0-height plain items.
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 300,
            height: 200,
            child: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                MzSliver(
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 20,
                    itemKindBuilder: (i) => i == 0
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    itemExtentBuilder: (i) => i == 0 ? 50 : null,
                    itemSectionBuilder: (i) => i == 0 ? null : 0,
                    itemSectionEndBuilder: (_) => 20,
                    builder: (_, i) => i == 0
                        ? const SizedBox(height: 50)
                        : const SizedBox.shrink(),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('bottom-clamped recovery uses endCorrection', (tester) async {
    // Scrolled to bottom with MzExtentEasing + unmeasured pinned header
    // recovered during _recoverActivePins -> hits endCorrection?.call() (2562).
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 200,
            child: CustomScrollView(
              controller: controller,
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                MzSliver(
                  extentEasing: const MzExtentEasing(),
                  delegate: MzSliverChildBuilderDelegate(
                    childCount: 40,
                    itemKindBuilder: (i) => i == 0 || i == 25
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    builder: (_, i) =>
                        SizedBox(height: i == 25 ? 70 : 40, child: Text('b$i')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}

// ---- frame cost ----

// Per-frame layout, paint and hit-test costs of RenderMzSliver, pinned
// with counters: the work of a frame must follow what is on screen, not the
// item count.

Widget _host(Widget sliver, {ScrollController? controller, double? width}) =>
    testHost(
      [sliver],
      width: width ?? 400,
      height: 600,
      controller: controller,
    );

/// The extents [items] hold, as an extent source of items.
class _StoredExtents extends MzItemExtentSource {
  _StoredExtents(this.items);
  final List<(double, double, double, double)> items;

  @override
  double extentOf(int index) => items[index].$2;

  @override
  MzSliverItemKind kindOf(int index) => MzSliverItemKind.item;
}

RenderMzSliver _render(WidgetTester tester) =>
    tester.renderObject<RenderMzSliver>(find.byType(MzSliver));

void _frameCostTests() {
  group('active pin chain', () {
    // One group of [count] subgroups, each a header and two rows.
    MzSliverChildDelegate nested(int count) => testIndexed(
      itemCount: 1 + count * 3,
      idAt: (i) => 's$i',
      kindAt: (i) =>
          i == 0 || (i - 1) % 3 == 0 ? TestRowKind.header : TestRowKind.item,
      sectionIdAt: (i) {
        if (i == 0) return null;
        if ((i - 1) % 3 == 0) return 's0';
        return 's${i - (i - 1) % 3}';
      },
      extentAt: (_) => 40,
      itemBuilder: (_, i) => SizedBox(height: 40, child: Text('s$i')),
    );

    testWidgets('looks only at the headers near the pin line', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(MzSliver(delegate: nested(20000)), controller: controller),
      );
      final render = _render(tester);
      for (final offset in [1e5, 1.2e6, 2.39e6]) {
        controller.jumpTo(offset);
        await tester.pump();
        expect(render.debugChainHeadersVisited, lessThanOrEqualTo(4));
        // Still the group's header and the subgroup at the top.
        final (leading, _) = render.debugActiveChains;
        expect(leading[0], 0);
        expect(
          render.debugItemLayout(leading[1]).$1,
          lessThanOrEqualTo(offset + 40),
        );
      }
    });
  });
  group('cross-axis extent change', () {
    // Headers every 50 items; rows of [extent] (declared through extentAt
    // when [declared]), else as tall as their text wraps.
    MzSliverChildDelegate rows(
      int count, {
      bool declared = false,
      bool wraps = false,
    }) => testIndexed(
      itemCount: count,
      idAt: (i) => 'r$i',
      kindAt: (i) => i % 50 == 0 ? TestRowKind.header : TestRowKind.item,
      sectionIdAt: (i) => i % 50 == 0 ? null : 'r${i - i % 50}',
      extentAt: declared ? (i) => i % 50 == 0 ? 30 : 40 : null,
      itemBuilder: (_, i) => i % 50 == 0
          ? SizedBox(height: 30, child: Text('h$i'))
          : wraps
          ? Text('row $i ' * 8)
          : SizedBox(height: 40, child: Text('r$i')),
    );

    Future<void> resize(
      WidgetTester tester,
      Widget Function(double width) host, {
      String row = 'r1',
      List<double> widths = const [380, 350, 420],
    }) async {
      for (final width in widths) {
        await tester.pumpWidget(host(width));
        expect(tester.getSize(find.text(row)).width, width);
      }
    }

    for (final (name, layout, declared) in [
      ('itemExtent', const MzListLayout(), false),
      ('declared extents', const MzListLayout(), true),
    ]) {
      testWidgets('lays out no item again with $name', (tester) async {
        final data = rows(100000, declared: declared);
        Widget host(double width) => _host(
          MzSliver(delegate: data, layout: layout),
          width: width,
        );
        await tester.pumpWidget(host(400));
        final render = _render(tester);
        final full = render.debugFullLayouts;
        final allocated = render.debugItemArraysAllocated;
        final extent = render.debugTotalExtent;
        await resize(tester, host);
        expect(render.debugFullLayouts, full);
        expect(render.debugItemArraysAllocated, allocated);
        expect(render.debugTotalExtent, extent);
      });
    }

    testWidgets('a list takes wrapping rows without a full layout or arrays', (
      tester,
    ) async {
      final data = rows(2000, wraps: true);
      Widget host(double width) =>
          _host(MzSliver(delegate: data), width: width);
      await tester.pumpWidget(host(400));
      final render = _render(tester);
      // None: a list computes its places from its index (no offsets or
      // extents per item) and keeps one cross-axis placement.
      expect(render.debugItemArraysAllocated, 0);
      final full = render.debugFullLayouts;
      // Rows wrap to more lines at each width: their new extents move the
      // estimate, which the places read as they place (no full layout).
      await resize(tester, host, row: 'row 1 ' * 8, widths: [300, 200, 150]);
      expect(render.debugFullLayouts, full);
      expect(render.debugItemArraysAllocated, 0);
    });
  });

  group('rows measured while scrolling', () {
    // [count] rows not declaring an extent, of three heights, so each one
    // measured moves the rows after it.
    MzSliverChildDelegate rows(int count) => testIndexed(
      itemCount: count,
      idAt: (i) => 'r$i',
      itemBuilder: (_, i) =>
          SizedBox(height: 40.0 + (i % 3) * 8, child: Text('r$i')),
    );

    /// The first of [render]'s [count] items that does not start where the
    /// one before it ends (the list's start for the first), or -1.
    int firstGap(RenderMzSliver render, int count) {
      var end = 0.0;
      for (var i = 0; i < count; i++) {
        final (offset, extent, _, _) = render.debugItemLayout(i);
        if (offset != end) return i;
        end = offset + extent;
      }
      return -1;
    }

    // Each frame scrolls by the next of the moves, in turn.
    for (final (name, start, moves) in [
      ('down from the top', 0.0, [37.0, -11.0]),
      ('down from mid-list', 2e7, [37.0, -11.0]),
      ('up from mid-list', 2e7, [-200.0, 11.0]),
    ]) {
      testWidgets('moves no more items than it measures, $name', (
        tester,
      ) async {
        const count = 1000000;
        final controller = ScrollController(initialScrollOffset: start);
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _host(MzSliver(delegate: rows(count)), controller: controller),
        );
        final render = _render(tester);
        for (var frame = 0; frame < 60; frame++) {
          final before = render.debugOffsetsShifted;
          controller.jumpTo(controller.offset + moves[frame % moves.length]);
          await tester.pump();
          expect(
            render.debugOffsetsShifted - before,
            lessThanOrEqualTo(64),
            reason: 'frame $frame',
          );
        }
        // Read back in full, the offsets are those of an eager shift.
        expect(firstGap(render, count), -1);
        final (lastOffset, lastExtent, _, _) = render.debugItemLayout(
          count - 1,
        );
        expect(render.debugTotalExtent, lastOffset + lastExtent);
      });
    }

    // Masonry places the items past the view only when they are read: a
    // frame that measures rows places the rows of the view, not the 100k
    // after them. Down from the top, the items read back in full are a full
    // layout's. Up from mid-list, rows measured above the view settle in
    // the estimates above them in their column, so the shown tiles do not
    // move: each column's tiles still follow one another.
    for (final (name, start, moves, settlesAbove) in [
      ('down from the top', 0.0, [97.0, -11.0], false),
      ('up from mid-list', 2e6, [-200.0, 11.0], true),
    ]) {
      testWidgets('masonry places no more items than it shows, $name', (
        tester,
      ) async {
        const count = 100000;
        final controller = ScrollController(initialScrollOffset: start);
        addTearDown(controller.dispose);
        const layout = MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
          ),
        );
        await tester.pumpWidget(
          _host(
            MzSliver(delegate: rows(count), layout: layout),
            controller: controller,
          ),
        );
        final render = _render(tester);
        for (var frame = 0; frame < 40; frame++) {
          final before = render.debugOffsetsShifted;
          controller.jumpTo(controller.offset + moves[frame % moves.length]);
          await tester.pump();
          expect(
            render.debugOffsetsShifted - before,
            lessThanOrEqualTo(400),
            reason: 'frame $frame',
          );
        }
        // Read back in full, the items are where a full layout of their
        // extents puts them.
        final placed = [
          for (var i = 0; i < count; i++) render.debugItemLayout(i),
        ];
        if (settlesAbove) {
          final bottoms = <double, double>{};
          for (var i = 0; i < count; i++) {
            final (offset, extent, cross, _) = placed[i];
            expect(offset, closeTo(bottoms[cross] ?? 0, 1e-6), reason: '$i');
            bottoms[cross] = offset + extent;
          }
          expect(bottoms, hasLength(3));
          final end = bottoms.values.reduce(math.max);
          expect(render.debugTotalExtent, closeTo(end, 1e-6));
          return;
        }
        final full = RecordingSink();
        full.totalExtent = layout.computeLayout(
          constraints: render.constraints,
          textDirection: TextDirection.ltr,
          itemCount: count,
          items: _StoredExtents(placed),
          sink: full,
        );
        for (var i = 0; i < count; i++) {
          expect(placed[i].$1, full.naturalOffsets[i], reason: 'item $i');
          expect(placed[i].$3, full.crossOffsets[i], reason: 'item $i');
        }
        expect(render.debugTotalExtent, full.totalExtent);
      });
    }

    testWidgets('a jump towards the end moves the items after it', (
      tester,
    ) async {
      const count = 1000000;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(MzSliver(delegate: rows(count)), controller: controller),
      );
      final render = _render(tester);
      // Rows measured at the top leave the items after them to move.
      for (var frame = 0; frame < 20; frame++) {
        controller.jumpTo(controller.offset + 37);
        await tester.pump();
      }
      final before = render.debugOffsetsShifted;
      controller.jumpTo(controller.position.maxScrollExtent - 2000);
      await tester.pump();
      expect(render.debugOffsetsShifted - before, lessThanOrEqualTo(200));
      expect(firstGap(render, count), -1);
    });
  });

  group('expanding a group', () {
    // The frame gate's expandTop / expandMid scenes (example/lib/
    // frame_gate.dart, H9-7): headers every 1,000 and 50 rows, declared
    // extents, rows keyed by item with a key lookup, an item section
    // builder (the list reads the rows it shows), and every frame
    // collapses or expands one section of 49 rows with a new data
    // version. The work of each frame, counted, is the same at 100k and
    // 1M rows.
    MzSliverItemKind kind(int item) => item % 1000 == 0
        ? const MzSliverItemKind.header(level: 0)
        : item % 50 == 0
        ? const MzSliverItemKind.header(level: 1)
        : MzSliverItemKind.item;

    Future<List<(int, int, int)>> expand(
      WidgetTester tester,
      int rows, {
      required bool mid,
    }) async {
      final section = mid ? rows ~/ 2 + 50 : 50;
      var collapsed = false;
      int itemAt(int i) => collapsed && i > section ? i + 49 : i;
      int indexOf(int item) => collapsed && item > section ? item - 49 : item;
      final controller = ScrollController(
        initialScrollOffset: (section - 3) * 48.0,
      );
      addTearDown(controller.dispose);
      Widget host(int version) => _host(
        MzSliver(
          delegate: MzSliverChildBuilderDelegate(
            childCount: collapsed ? rows - 49 : rows,
            itemKindBuilder: (i) => kind(itemAt(i)),
            itemExtentBuilder: (_) => 48,
            itemSectionBuilder: (i) {
              final item = itemAt(i);
              if (kind(item) case MzSliverItemKind(isHeader: true, level: 0)) {
                return null;
              }
              return indexOf(
                kind(item).isHeader ? item - item % 1000 : item - item % 50,
              );
            },
            dataVersion: version,
            findChildIndexCallback: (key) {
              final item = (key as ValueKey<int>).value;
              if (!collapsed || item <= section) return item;
              return item < section + 50 ? null : item - 49;
            },
            builder: (_, i) => SizedBox(
              key: ValueKey(itemAt(i)),
              height: 48,
              child: Text('r${itemAt(i)}'),
            ),
          ),
        ),
        controller: controller,
      );
      // A list of its own, not the previous size's.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(host(0));
      final render = _render(tester);
      final work = <(int, int, int)>[];
      for (var frame = 1; frame <= 6; frame++) {
        collapsed = !collapsed;
        final laidOut = render.debugItemsLaidOut;
        final allocated = render.debugItemArraysAllocated;
        final moved = render.debugOffsetsShifted;
        await tester.pumpWidget(host(frame));
        expect(find.text('r${section + (collapsed ? 50 : 1)}'), findsOne);
        work.add((
          render.debugItemsLaidOut - laidOut,
          render.debugItemArraysAllocated - allocated,
          render.debugOffsetsShifted - moved,
        ));
      }
      return work;
    }

    for (final mid in [false, true]) {
      testWidgets('lays out the rows it shows, ${mid ? 'mid-list' : 'top'}', (
        tester,
      ) async {
        final small = await expand(tester, 100000, mid: mid);
        final large = await expand(tester, 1000000, mid: mid);
        expect(large, small);
        for (final (laidOut, allocated, moved) in large) {
          expect(laidOut, lessThanOrEqualTo(64));
          expect(allocated, 0);
          expect(moved, lessThanOrEqualTo(64));
        }
      });
    }
  });

  group('hit testing', () {
    testWidgets('places only the rows under the pointer', (tester) async {
      await tester.pumpWidget(
        _host(
          MzSliver(
            delegate: testIndexed(
              itemCount: 1000,
              idAt: (i) => 'r$i',
              extentAt: (_) => 40,
              itemBuilder: (_, i) => SizedBox(height: 40, child: Text('r$i')),
            ),
          ),
        ),
      );
      final render = _render(tester);
      // Rows hit-test from the last one painted: every row mounted below
      // r2, the cache area's included, comes first.
      final target = tester.renderObject(find.text('r2'));
      final before = render.debugHitTestRowsPlaced;
      final result = tester.hitTestOnBinding(tester.getCenter(find.text('r2')));
      expect(result.path.map((entry) => entry.target), contains(target));
      expect(render.debugHitTestRowsPlaced - before, 1);
    });
  });

  group('rows kept alive', () {
    testWidgets('a scroll frame builds no constraints per row', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          MzSliver(
            delegate: testIndexed(
              extentAt: (_) => 40,
              itemCount: 2000,
              idAt: (i) => 'r$i',
              itemBuilder: (_, i) => _KeptRow(label: 'r$i'),
            ),
          ),
          controller: controller,
        ),
      );
      // Rows scrolled past stay mounted: every frame lays them out again,
      // a no-op that keeps their size and place current.
      for (var frame = 0; frame < 20; frame++) {
        controller.jumpTo(controller.offset + 300);
        await tester.pump();
      }
      final render = _render(tester);
      expect(find.text('r0', skipOffstage: false), findsOneWidget);
      final before = render.debugItemConstraintsBuilt;
      for (var frame = 0; frame < 10; frame++) {
        controller.jumpTo(controller.offset + (frame.isEven ? 7 : -7));
        await tester.pump();
      }
      expect(render.debugItemConstraintsBuilt - before, 0);
    });
  });
}

class _KeptRow extends StatefulWidget {
  const _KeptRow({required this.label});

  final String label;

  @override
  State<_KeptRow> createState() => _KeptRowState();
}

class _KeptRowState extends State<_KeptRow> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Text(widget.label);
  }
}

// ---- read walk cost ----

// New data on a list whose rows are all in the section of a pinned header
// at item 0 (a table's header slot): the read of the rows shown starts at
// that header, so it spans every item above them. Taking the read walks
// only the items read, not that span: O(rows shown) at any scroll offset
// and item count, as a table's filter report or new row count must cost.

const _rowH = 32.0;

MzSliverChildBuilderDelegate _rows(int count, int version) =>
    MzSliverChildBuilderDelegate(
      childCount: count,
      dataVersion: version,
      itemKindBuilder: (i) => i == 0
          ? const MzSliverItemKind.header(level: 0)
          : MzSliverItemKind.item,
      itemSectionBuilder: (i) => i == 0 ? -1 : 0,
      itemExtent: _rowH,
      builder: (context, i) => SizedBox(height: _rowH, child: Text('$i')),
    );

void _readWalkCostTests() {
  testWidgets('new data deep in a header section walks the rows shown', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    Widget list(int count, int version) => Directionality(
      textDirection: TextDirection.ltr,
      child: CustomScrollView(
        controller: scroll,
        slivers: [MzSliver(delegate: _rows(count, version))],
      ),
    );
    await tester.pumpWidget(list(1000001, 0));
    scroll.jumpTo(500000 * _rowH);
    await tester.pump();
    final sliver = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
    final shown = sliver.itemChildren.length;
    for (final (count, version) in [(500001, 1), (333334, 2), (1000001, 3)]) {
      final walked = sliver.debugItemsReadWalked;
      await tester.pumpWidget(list(count, version));
      expect(find.text('0'), findsOneWidget, reason: 'the header pins');
      expect(
        sliver.debugItemsReadWalked - walked,
        lessThanOrEqualTo(2 * shown + 2),
        reason: 'the read of $count items walked more than the rows shown',
      );
    }
  });
}

// ---- correction cap ----

// Scroll corrections a list asks for between two reported geometries end
// on their own, well within the layout cycles the viewport allows
// (RenderViewportBase: ten per sliver; past them a debug build throws).
// The list has no cap of its own: each correction comes from rows the pass
// measured, so a chain ends once the rows in range are measured.

/// Rows of unknown extent, far from the estimate the first rows give.
double _height(String id) => 16.0 + (id.hashCode % 9) * 23;

class _Rows {
  final controller = ScrollController();
  final list = GlobalKey<MzSliverState>();
  List<String> ids = [for (var i = 0; i < 400; i++) 'r$i'];
  int version = 0;
  double textScale = 1;

  Widget build() => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: CustomScrollView(
        controller: controller,
        slivers: [
          MzSliver(
            key: list,
            scrollAnchoring: true,
            delegate: testIndexed(
              itemCount: ids.length,
              idAt: (i) => ids[i],
              dataVersion: version,
              itemBuilder: (_, i) => Padding(
                padding: EdgeInsets.only(bottom: _height(ids[i])),
                child: Text(ids[i]),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

RenderMzSliver _capRender(WidgetTester tester) => tester
    .renderObject<RenderMzSliver>(find.byType(MzSliver, skipOffstage: false));

/// The chains stay as short as they were under the list's former cap of
/// five (three at most in these cases), far from the viewport's ten.
void _expectWithinCap(WidgetTester tester) {
  // The viewport did not run out of layout cycles (a debug build throws).
  expect(tester.takeException(), isNull);
  final render = _capRender(tester);
  // ignore: avoid_print
  print('most corrections in a chain: ${render.debugMostCorrections}');
  expect(render.debugMostCorrections, inInclusiveRange(1, 5));
  expect(render.geometry!.scrollOffsetCorrection, isNull);
}

void _correctionCapTests() {
  testWidgets(
    'expanding every section above the view ends in the viewport cycles',
    (tester) async {
      final rows = _Rows();
      addTearDown(rows.controller.dispose);
      await tester.pumpWidget(rows.build());
      rows.controller.jumpTo(6000);
      await tester.pump();
      // Every row above the view opens three rows of unknown extent below it.
      rows.ids = [
        for (final id in rows.ids)
          if (int.parse(id.substring(1)) < 120) ...[
            id,
            for (var k = 0; k < 3; k++) '$id.$k',
          ] else
            id,
      ];
      rows.version++;
      await tester.pumpWidget(rows.build());
      _expectWithinCap(tester);
    },
  );

  testWidgets('a text scale jump while scrolled ends in the viewport cycles', (
    tester,
  ) async {
    final rows = _Rows();
    addTearDown(rows.controller.dispose);
    await tester.pumpWidget(rows.build());
    rows.controller.jumpTo(8000);
    await tester.pump();
    rows.textScale = 3;
    await tester.pumpWidget(rows.build());
    _expectWithinCap(tester);
    rows.textScale = 0.5;
    await tester.pumpWidget(rows.build());
    _expectWithinCap(tester);
  });

  testWidgets('a far reveal asked with new data ends in the viewport cycles', (
    tester,
  ) async {
    final rows = _Rows();
    addTearDown(rows.controller.dispose);
    await tester.pumpWidget(rows.build());
    rows.controller.jumpTo(3000);
    await tester.pump();
    // New data, measured in the reveal's own layout, and the reveal's
    // corrections from the rows it scrolls past.
    rows.ids = [for (var i = 0; i < 2000; i++) 'n$i'];
    rows.version++;
    await tester.pumpWidget(rows.build());
    final reveal = rows.list.currentState!.revealIndex(1700);
    rows.textScale = 2;
    await tester.pumpWidget(rows.build());
    await tester.pumpAndSettle();
    await reveal;
    _expectWithinCap(tester);
    expect(find.text('n1700'), findsOneWidget);
  });
}

// ---- estimates ----

// Regression tests for `lib/src/render/render_mz_sliver.dart`
// (`RenderMzSliver`): the first layout's sample measurements and the
// extents estimated for items not laid out yet.

RenderMzSliver _estRender(WidgetTester tester) =>
    tester.renderObject(find.byType(RawMzSliver));

/// A header [header] px tall over `heights.length` rows, none declared.
MzSliverChildDelegate _section(
  double header,
  List<double> heights, {
  Set<int>? built,
}) => testIndexed(
  itemCount: heights.length + 1,
  idAt: (i) => i == 0 ? 'h' : 'r${i - 1}',
  kindAt: (i) => i == 0 ? TestRowKind.header : TestRowKind.item,
  sectionIdAt: (i) => i == 0 ? null : 'h',
  itemBuilder: (_, i) {
    built?.add(i);
    return SizedBox(
      height: i == 0 ? header : heights[i - 1],
      child: Text(i == 0 ? 'h' : 'r${i - 1}'),
    );
  },
);

Widget _scroll(Widget sliver, {ScrollController? controller}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: SizedBox(
      width: 300,
      height: 600,
      child: CustomScrollView(controller: controller, slivers: [sliver]),
    ),
  ),
);

void _estimatesTests() {
  group('fixed item extent', () {
    testWidgets('rows that fill their extent lay out on the first frame', (
      tester,
    ) async {
      await tester.pumpWidget(
        _scroll(
          MzSliver(
            delegate: testIndexed(
              extentAt: (_) => 50,
              itemCount: 50,
              idAt: (i) => 'i$i',
              // Needs a bounded main axis, like any row filling its extent.
              itemBuilder: (_, i) =>
                  Column(children: [Expanded(child: Text('$i'))]),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.text('0')).height, lessThanOrEqualTo(50));
      expect(find.text('11'), findsOneWidget);
    });

    testWidgets('a list opened far down builds no row near its start', (
      tester,
    ) async {
      final controller = ScrollController(initialScrollOffset: 5000);
      addTearDown(controller.dispose);
      final built = <int>{};
      await tester.pumpWidget(
        _scroll(
          MzSliver(
            delegate: testIndexed(
              extentAt: (_) => 50,
              itemCount: 500,
              idAt: (i) => 'i$i',
              itemBuilder: (_, i) {
                built.add(i);
                return Text('$i');
              },
            ),
          ),
          controller: controller,
        ),
      );
      expect(find.text('100'), findsOneWidget);
      expect(built.reduce((a, b) => a < b ? a : b), greaterThanOrEqualTo(90));
    });
  });

  group('estimates', () {
    testWidgets('a short header is no estimate for its rows', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _scroll(
          MzSliver(delegate: _section(30, List<double>.filled(1000, 80))),
          controller: controller,
        ),
      );
      expect(_estRender(tester).debugTotalExtent, 30 + 1000 * 80);
      final max = controller.position.maxScrollExtent;
      expect(max, 30 + 1000 * 80 - 600);
      // The scrollbar's end is the list's end.
      controller.jumpTo(max);
      await tester.pump();
      expect(controller.offset, max);
      expect(tester.getBottomLeft(find.text('r999')).dy, 600);
    });

    testWidgets('unmeasured rows follow the measured average', (tester) async {
      // The first row is half as tall as the rest.
      final heights = <double>[40, ...List.filled(999, 80)];
      await tester.pumpWidget(
        _scroll(MzSliver(delegate: _section(30, heights))),
      );
      const actual = 30.0 + 40 + 999 * 80;
      expect(
        _estRender(tester).debugTotalExtent,
        moreOrLessEquals(actual, epsilon: actual * 0.1),
      );
    });

    testWidgets('a first row with no extent is no estimate for the rest', (
      tester,
    ) async {
      // The sampled row builds nothing (a row of a kind its table shows
      // empty); at 0 every row not measured would fit in the view.
      final built = <int>{};
      final heights = <double>[0, ...List.filled(99999, 40)];
      await tester.pumpWidget(
        _scroll(MzSliver(delegate: _section(30, heights, built: built))),
      );
      expect(find.text('r10'), findsOneWidget);
      // The rows in view and the cache extent, not the 100k.
      expect(built.length, lessThan(60));
    });

    testWidgets('a layout estimate builds no far row to sample', (
      tester,
    ) async {
      final controller = ScrollController(initialScrollOffset: 20000);
      addTearDown(controller.dispose);
      final built = <int>{};
      await tester.pumpWidget(
        _scroll(
          MzSliver(
            delegate: _section(30, List<double>.filled(1000, 80), built: built),
            layout: const MzMasonryLayout(
              gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
              ),
              estimatedItemExtent: 80,
            ),
          ),
          controller: controller,
        ),
      );
      expect(controller.offset, 20000);
      expect(find.text('r500'), findsOneWidget);
      // The pinned header and the rows around the offset only.
      expect(built.where((i) => i > 0 && i < 400), isEmpty);
    });
  });

  // Combination seed 593: a page appended after the rows in view lays the
  // list out in full; rows measured since the last full layout moved the
  // average a little (under the re-estimate drift), and the rows above
  // that were never measured must not take the new average then, or the
  // rows in view move without a scroll.
  testWidgets('[D2] [L4] rows appended below keep the rows in view in '
      'place while the average moved', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    // Rows from 40 on are a little taller than the first ones.
    double height(int i) => i < 40 ? 60 : 64;
    MzSliverChildDelegate rows(int count) => testIndexed(
      itemCount: count,
      idAt: (i) => 'r$i',
      itemBuilder: (_, i) => SizedBox(height: height(i), child: Text('r$i')),
    );
    await tester.pumpWidget(
      _scroll(MzSliver(delegate: rows(150)), controller: controller),
    );
    // A jump far down (as End's reveal makes) measures the rows there only.
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    await tester.pump();
    final offset = controller.offset;
    final top = tester.getTopLeft(find.text('r140')).dy;
    await tester.pumpWidget(
      _scroll(MzSliver(delegate: rows(250)), controller: controller),
    );
    await tester.pump();
    expect(tester.getTopLeft(find.text('r140')).dy, top);
    expect(controller.offset, offset);
  });
}

// ---- lazy default ----

// Lazy reads are the default (slivers wave 3, D1/D2): a list without a
// precompiled index reads its items' kinds, extents and section starts
// from the delegate as it shows them, as Flutter's SliverList reads only
// the children it lays out. Guards: a new data version reads at most 4
// values per shown row; expanding a 50k group reads O(visible); a jump to
// the end of a grouped 2 x 50k list lands exactly once corrected; footers
// that pin work with the delegate's section ends (D3), also when a read
// starts at their section's header, and without them the list reads
// every item once (no feature lost).

const _lazyDefaultRowH = 20.0;
const _headerH = 50.0;
const _viewport = 600.0;

/// Two groups of [perGroup] rows each, every group led by a header; the
/// second group's rows hidden while [collapsed].
final class _Groups {
  _Groups(this.perGroup, {this.collapsed = false, this.footers = false});

  final int perGroup;
  bool collapsed;

  /// Whether each group ends with a footer that pins.
  final bool footers;

  int get _block => perGroup + (footers ? 2 : 1);
  int get count => collapsed ? _block + 1 : 2 * _block;

  int groupOf(int i) => i < _block ? 0 : 1;
  int startOf(int group) => group * _block;
  int? footerOf(int group) => footers && !(collapsed && group == 1)
      ? startOf(group) + _block - 1
      : null;

  MzSliverItemKind kindAt(int i) {
    final g = groupOf(i);
    if (i == startOf(g)) return const MzSliverItemKind.header(level: 0);
    if (i == footerOf(g)) return const MzSliverItemKind.footer(level: 0);
    return MzSliverItemKind.item;
  }

  double extentAt(int i) => kindAt(i).isItem ? _lazyDefaultRowH : _headerH;

  int sectionAt(int i) =>
      kindAt(i).isHeader && kindAt(i).level == 0 ? -1 : startOf(groupOf(i));

  int sectionEndAt(int i) {
    final section = sectionAt(i);
    return section < 0 ? -1 : footerOf(groupOf(section)) ?? -1;
  }

  String label(int i) {
    final g = groupOf(i);
    if (i == startOf(g)) return 'G$g';
    if (i == footerOf(g)) return 'F$g';
    return 'r$g.${i - startOf(g) - 1}';
  }
}

void _lazyDefaultTests() {
  late List<String> reads;
  late ScrollController scroll;
  late GlobalKey<MzSliverState> sliver;

  setUp(() {
    reads = [];
  });

  Widget list(
    _Groups groups, {
    required Object version,
    bool sections = true,
    bool sectionEnds = true,
  }) {
    final count = groups.count;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          height: _viewport,
          child: CustomScrollView(
            controller: scroll,
            slivers: [
              MzSliver(
                key: sliver,
                delegate: MzSliverChildBuilderDelegate(
                  childCount: count,
                  dataVersion: version,
                  itemKindBuilder: (i) {
                    reads.add('kind');
                    return groups.kindAt(i);
                  },
                  itemExtentBuilder: (i) {
                    reads.add('extent');
                    return groups.extentAt(i);
                  },
                  itemSectionBuilder: sections
                      ? (i) {
                          reads.add('section');
                          return groups.sectionAt(i);
                        }
                      : null,
                  itemSectionEndBuilder: sections && sectionEnds
                      ? (i) {
                          reads.add('end');
                          return groups.sectionEndAt(i);
                        }
                      : null,
                  builder: (context, i) => Text(groups.label(i)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(child);
  }

  void controllers() {
    scroll = ScrollController();
    sliver = GlobalKey<MzSliverState>();
    addTearDown(scroll.dispose);
  }

  /// The rows the list keeps mounted: shown and in the cache area.
  int mounted(WidgetTester tester) => find.byType(Text).evaluate().length;

  testWidgets('a mount reads only the rows it shows', (tester) async {
    controllers();
    final groups = _Groups(50000);
    await pump(tester, list(groups, version: 0));
    final shown = mounted(tester);
    expect(shown, lessThan(60));
    expect(reads.length, lessThanOrEqualTo(4 * shown), reason: '$shown');
  });

  testWidgets('a new data version reads at most 4 values per shown row', (
    tester,
  ) async {
    controllers();
    final groups = _Groups(50000);
    await pump(tester, list(groups, version: 0));
    scroll.jumpTo(30000 * _lazyDefaultRowH);
    await tester.pump();
    reads.clear();
    await pump(tester, list(groups, version: 1));
    final shown = mounted(tester);
    // Kind, extent, section start and section end per row, the headers
    // above them once.
    expect(reads.length, lessThanOrEqualTo(4 * shown + 4), reason: '$shown');
    expect(find.text('G0'), findsOneWidget, reason: 'the header pins');
  });

  testWidgets('expanding a 50k group reads O(visible)', (tester) async {
    controllers();
    final groups = _Groups(50000, collapsed: true);
    await pump(tester, list(groups, version: 0));
    // Scrolled to the end of group 0: group 1's header shows.
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(find.text('G1'), findsOneWidget);
    reads.clear();
    groups.collapsed = false;
    await pump(tester, list(groups, version: 1));
    final shown = mounted(tester);
    expect(groups.count, 100002);
    expect(reads.length, lessThanOrEqualTo(4 * shown + 4), reason: '$shown');
    // Group 1's header stays where it was; its rows come in below it.
    expect(find.text('G1'), findsOneWidget);
    reads.clear();
    scroll.jumpTo(scroll.offset + 200);
    await tester.pump();
    expect(find.text('r1.0'), findsOneWidget);
    expect(reads.length, lessThanOrEqualTo(4 * 12), reason: 'ten rows');
  });

  testWidgets('a jump to the end of a grouped 2 x 50k list lands exactly', (
    tester,
  ) async {
    controllers();
    final groups = _Groups(50000);
    await pump(tester, list(groups, version: 0));
    // Group 1's header (50 px, read as it shows, estimated at 20 before)
    // moves the end once read: the reveal lands there after the
    // correction (Ctrl+End).
    final last = groups.count - 1;
    final done = sliver.currentState!.revealIndex(last, alignment: 1);
    await tester.pumpAndSettle();
    await done;
    // At the end of the scroll range, the last row's bottom at the
    // viewport's: the rows between, never read, keep their estimate.
    expect(scroll.offset, scroll.position.maxScrollExtent);
    final viewTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
    expect(tester.getBottomLeft(find.text('r1.49999')).dy - viewTop, _viewport);
    expect(find.text('G1'), findsOneWidget, reason: 'group 1 pins');
    expect(reads.length, lessThan(400), reason: '${reads.length}');
  });

  testWidgets('footers that pin, with section ends, pin as their section '
      'shows (D3)', (tester) async {
    controllers();
    final groups = _Groups(50000, footers: true);
    await pump(tester, list(groups, version: 0));
    // The middle of group 0: its footer, 50k rows below, pins at the
    // bottom.
    scroll.jumpTo(25000 * _lazyDefaultRowH);
    await tester.pump();
    final viewTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
    expect(find.text('F0'), findsOneWidget);
    expect(tester.getBottomLeft(find.text('F0')).dy - viewTop, _viewport);
    expect(find.text('G0'), findsOneWidget);
    expect(tester.getTopLeft(find.text('G0')).dy - viewTop, 0);
    expect(reads.length, lessThan(800), reason: '${reads.length}');
  });

  testWidgets('a new data version read from a section start still pins its '
      "section's footer", (tester) async {
    controllers();
    final groups = _Groups(50000, footers: true);
    await pump(tester, list(groups, version: 0));
    final viewTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
    expect(find.text('F0'), findsOneWidget);
    // At the top, the rows read again start at group 0's header: the
    // footer that closes its section is read with them, and pins.
    await pump(tester, list(groups, version: 1));
    expect(find.text('F0'), findsOneWidget);
    expect(tester.getBottomLeft(find.text('F0')).dy - viewTop, _viewport);
  });

  testWidgets('footers that pin, without section ends, make the list read '
      'every item once', (tester) async {
    controllers();
    final groups = _Groups(500, footers: true);
    await pump(tester, list(groups, version: 0, sectionEnds: false));
    // Scrolled to group 0's footer: it is read, and with it every item.
    final shown = sliver.currentState!.revealIndex(501, alignment: 1);
    await tester.pumpAndSettle();
    await shown;
    expect(find.text('F0'), findsOneWidget);
    reads.clear();
    // The middle of group 1: its footer pins at the bottom.
    scroll.jumpTo(750 * _lazyDefaultRowH);
    await tester.pump();
    final viewTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
    // Group 1's footer pins far below.
    expect(find.text('F1'), findsOneWidget);
    expect(tester.getBottomLeft(find.text('F1')).dy - viewTop, _viewport);
    expect(reads, isEmpty, reason: 'every item was read before');
  });

  testWidgets('plain items of one extent are read without a call', (
    tester,
  ) async {
    controllers();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: CustomScrollView(
          controller: scroll,
          slivers: [
            MzSliver.builder(
              itemCount: 1000000,
              itemExtent: _lazyDefaultRowH,
              itemBuilder: (context, i) => Text('$i'),
            ),
          ],
        ),
      ),
    );
    scroll.jumpTo(500000 * _lazyDefaultRowH);
    await tester.pump();
    expect(find.text('500000'), findsOneWidget);
    // Exact at once: every row is read, with no call.
    expect(scroll.position.maxScrollExtent, 1000000 * _lazyDefaultRowH - 600);
  });

  test('a list delegate tells its sections and their footers', () {
    final delegate = MzSliverChildListDelegate([
      const Text('a'),
      const MzSliverGroup(
        header: MzSliverHeader(child: Text('h')),
        footer: MzSliverFooter(child: Text('f')),
        children: [
          Text('b'),
          MzSliverGroup(
            header: MzSliverHeader(child: Text('h2')),
            children: [Text('c')],
          ),
          Text('d'),
        ],
      ),
      const Text('e'),
    ]);
    // a, h, b, h2, c, d, f, e
    expect(
      [for (var i = 0; i < delegate.childCount; i++) delegate.sectionOf(i)],
      [-1, -1, 1, 1, 3, 1, 1, -1],
    );
    expect(
      [for (var i = 0; i < delegate.childCount; i++) delegate.sectionEndOf(i)],
      [-1, -1, 6, 6, -1, 6, 6, -1],
    );
  });
}

// ---- lazy index ----

// A list that reads its items as they show (an item section builder): the
// rows a layout shows are read, with their group's start so that the
// group's header pins; a jump, a scroll and a reveal read the
// rows they show, and every row shows as its kind says.

const _lazyIndexRowH = 40.0;
const _groups = 1000;
const _perGroup = 100;
const _count = 1 + _groups * (_perGroup + 1) + 1;

/// Item 0 is the list's header, then groups of a header and its rows,
/// then the list's footer.
MzSliverItemKind _kind(int i) {
  if (i == 0) return const MzSliverItemKind.header(level: 0);
  if (i == _count - 1) return const MzSliverItemKind.footer(level: 0);
  return (i - 1) % (_perGroup + 1) == 0
      ? const MzSliverItemKind.header(level: 1)
      : MzSliverItemKind.item;
}

/// The section start of item [i] (see `MzSliverChildDelegate.sectionOf`).
int _sectionOf(int i) {
  if (i == 0) return -1;
  if (i == _count - 1) return 0;
  final r = (i - 1) % (_perGroup + 1);
  return r == 0 ? 0 : i - r;
}

/// The footer of item [i]'s section (see `sectionEndOf`): only the list's
/// own section has one.
int _sectionEndOf(int i) => _sectionOf(i) == 0 ? _count - 1 : -1;

String _label(int i) {
  if (i == 0) return 'top';
  if (i == _count - 1) return 'bottom';
  final g = (i - 1) ~/ (_perGroup + 1);
  final r = (i - 1) % (_perGroup + 1);
  return r == 0 ? 'G$g' : 'r$g.$r';
}

void _lazyIndexTests() {
  late List<int> reads;
  late ScrollController scroll;
  late GlobalKey<MzSliverState> sliver;

  Future<void> pump(WidgetTester tester) async {
    reads = [];
    scroll = ScrollController();
    sliver = GlobalKey<MzSliverState>();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: CustomScrollView(
          controller: scroll,
          slivers: [
            MzSliver(
              key: sliver,
              delegate: MzSliverChildBuilderDelegate(
                childCount: _count,
                itemSectionBuilder: _sectionOf,
                itemSectionEndBuilder: _sectionEndOf,
                itemKindBuilder: (i) {
                  reads.add(i);
                  return _kind(i);
                },
                builder: (context, i) =>
                    SizedBox(height: _lazyIndexRowH, child: Text(_label(i))),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The label shown at the top of the rows, under the list's header.
  String pinnedUnderTop(WidgetTester tester) {
    final texts = find
        .byType(Text)
        .evaluate()
        .map(
          (e) => (
            (e.widget as Text).data!,
            tester.getTopLeft(find.byWidget(e.widget)).dy,
          ),
        );
    return texts.firstWhere((t) => (t.$2 - _lazyIndexRowH).abs() < 0.5).$1;
  }

  testWidgets('a mount reads the rows it shows', (tester) async {
    await pump(tester);
    // 600 px of rows and 250 px of cache: about 22 rows, the pinned
    // footer apart.
    expect(reads.length, lessThan(40));
    expect(reads, isNot(contains(5000)));
    expect(pinnedUnderTop(tester), 'G0');
  });

  testWidgets('a jump reads the rows it shows and their group start', (
    tester,
  ) async {
    await pump(tester);
    reads.clear();
    // Row 60 of group 500.
    scroll.jumpTo((1 + 500 * (_perGroup + 1) + 60) * _lazyIndexRowH);
    await tester.pump();
    expect(reads.length, lessThan(_perGroup), reason: '${reads.length}');
    expect(reads.reduce((a, b) => a < b ? a : b), 1 + 500 * (_perGroup + 1));
    // The group's header pins under the list's header.
    expect(pinnedUnderTop(tester), 'G500');
    expect(find.text('top'), findsOneWidget);
  });

  testWidgets('a scroll reads the rows it brings', (tester) async {
    await pump(tester);
    scroll.jumpTo(50 * (_perGroup + 1) * _lazyIndexRowH);
    await tester.pump();
    for (var step = 0; step < 40; step++) {
      reads.clear();
      scroll.jumpTo(scroll.offset + 3 * _lazyIndexRowH);
      await tester.pump();
      expect(reads.length, lessThanOrEqualTo(_perGroup + 3), reason: '$step');
    }
    // Into group 51 (its header at 51 * 101 + 1): it pins once it reaches
    // the top.
    final g = (scroll.offset / _lazyIndexRowH - 1) ~/ (_perGroup + 1);
    expect(pinnedUnderTop(tester), 'G$g');
  });

  testWidgets('a scroll up reads the group above and keeps the rows still', (
    tester,
  ) async {
    await pump(tester);
    // The first row of group 300 at the top.
    const start = (1 + 300 * (_perGroup + 1) + 1) * _lazyIndexRowH;
    scroll.jumpTo(start);
    await tester.pump();
    final shown = tester.getTopLeft(find.text('r300.5')).dy;
    reads.clear();
    scroll.jumpTo(start - 4 * _lazyIndexRowH);
    await tester.pump();
    expect(reads.length, lessThanOrEqualTo(_perGroup + 4));
    expect(
      tester.getTopLeft(find.text('r300.5')).dy,
      shown + 4 * _lazyIndexRowH,
    );
    expect(pinnedUnderTop(tester), 'G299');
  });

  testWidgets('a reveal reads its item and the headers above it', (
    tester,
  ) async {
    await pump(tester);
    reads.clear();
    const item = 1 + 700 * (_perGroup + 1) + 40;
    final done = sliver.currentState!.revealIndex(item, alignment: 0);
    await tester.pumpAndSettle();
    await done;
    expect(reads.length, lessThan(2 * _perGroup));
    expect(find.text('r700.40'), findsOneWidget);
    // Below the list's header and the pinned group header.
    expect(tester.getTopLeft(find.text('r700.40')).dy, 2 * _lazyIndexRowH);
    expect(pinnedUnderTop(tester), 'G700');
  });
}

// ---- lazy shrink end ----

// Fewer rows while scrolled to the end land at the new end, with the
// lazy reads (mz_sliver wave 3): the pass that starts past the new end
// lays out the rows at the end with their real extents, as
// `RenderSliverList` takes its end from its trailing children, and leaves
// no estimate between the last row and the viewport's end. With the
// delegate's section starts (`itemSectionBuilder`, as mz_table gives
// them) the read gave the last row its extent, no row measured
// differently, and the view ended about 126 px short (mz_table's
// "fewer rows at the end land at the new end").

void _lazyShrinkEndTests() {
  late ScrollController scroll;
  setUp(() => scroll = ScrollController());
  tearDown(() => scroll.dispose());

  /// The last rows are one line, the others up to four, as in mz_table's test.
  double heightOf(int item) => item >= 1960 ? 30 : 30.0 + 18 * (item % 4);

  Widget list(List<int> items, {bool sections = true, bool footer = false}) {
    final count = items.length + (footer ? 1 : 0);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 300,
          child: CustomScrollView(
            controller: scroll,
            slivers: [
              MzSliver(
                delegate: MzSliverChildBuilderDelegate(
                  builder: (context, i) => i == items.length
                      ? const SizedBox(height: 16, child: Text('footer'))
                      : SizedBox(
                          key: ValueKey(items[i]),
                          height: heightOf(items[i]),
                          child: Text('r${items[i]}'),
                        ),
                  childCount: count,
                  dataVersion: items.length,
                  itemKindBuilder: (i) => i == items.length
                      ? const MzSliverItemKind.footer(level: 0)
                      : MzSliverItemKind.item,
                  itemSectionBuilder: sections ? (_) => -1 : null,
                  itemSectionEndBuilder: footer ? (_) => items.length : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  for (final sections in [true, false]) {
    for (final footer in [false, true]) {
      testWidgets('fewer rows at the end land at the new end '
          '(sections: $sections, footer: $footer)', (tester) async {
        await tester.pumpWidget(
          list(
            [for (var i = 0; i < 20000; i++) i],
            sections: sections,
            footer: footer,
          ),
        );
        for (var i = 0; i < 3; i++) {
          scroll.jumpTo(scroll.position.maxScrollExtent);
          await tester.pump();
        }
        expect(
          scroll.position.pixels,
          closeTo(scroll.position.maxScrollExtent, 0.01),
        );
        await tester.pumpWidget(
          list(
            [for (var i = 0; i < 2000; i += 9) i],
            sections: sections,
            footer: footer,
          ),
        );
        final p = scroll.position;
        expect(p.pixels, closeTo(p.maxScrollExtent, 0.01));
        // The last row ends at the viewport's end.
        expect(
          tester.getBottomLeft(find.text('r1998')).dy,
          closeTo(300 - (footer ? 16 : 0), 0.01),
        );
      });
    }
  }
}

// ---- splice ----

// ignore_for_file: cascade_invocations

// The per-item layout arrays (gap buffers), and the relayout after a data
// change (removals, insertions, moves, in sections), checked against a
// fresh list of the same rows in every layout.

typedef _Entry = ({String id, TestRowKind kind, String? parent});

/// Two sections, the second nested, each closed by a footer.
List<_Entry> _initialItems() {
  final entries = <_Entry>[];
  var next = 0;
  void items(String section, int count) {
    for (var i = 0; i < count; i++) {
      entries.add((
        id: 'item${next++}',
        kind: TestRowKind.item,
        parent: section,
      ));
    }
  }

  for (final outer in ['a', 'b', 'c']) {
    entries.add((id: outer, kind: TestRowKind.header, parent: null));
    items(outer, 7);
    final inner = '$outer-inner';
    entries.add((id: inner, kind: TestRowKind.header, parent: outer));
    items(inner, 11);
    entries
      ..add((id: '$inner-f', kind: TestRowKind.footer, parent: inner))
      ..add((id: '$outer-f', kind: TestRowKind.footer, parent: outer));
  }
  items('c', 0);
  return entries;
}

double _extentOf(String id) =>
    id.startsWith('item') ? 20.0 + (id.hashCode % 5) * 7 : 30;

MzSliverChildDelegate _data(List<_Entry> entries) {
  final frozen = List.of(entries);
  return testIndexed(
    itemCount: frozen.length,
    idAt: (i) => frozen[i].id,
    kindAt: (i) => frozen[i].kind,
    sectionIdAt: (i) => frozen[i].parent,
    extentAt: (i) => _extentOf(frozen[i].id),
    itemBuilder: (_, i) =>
        SizedBox(height: _extentOf(frozen[i].id), child: Text(frozen[i].id)),
    dataVersion: frozen,
  );
}

const _layouts = <String, MzSliverLayout>{
  'list': MzListLayout(spacing: 3, padding: EdgeInsets.fromLTRB(4, 5, 6, 7)),
  'grid': MzGridLayout(
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
      mainAxisExtent: 40,
      mainAxisSpacing: 2,
      crossAxisSpacing: 5,
    ),
    padding: EdgeInsets.fromLTRB(4, 5, 6, 7),
  ),
  'masonry': MzMasonryLayout(
    gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
    ),
    mainAxisSpacing: 2,
    crossAxisSpacing: 5,
    padding: EdgeInsets.fromLTRB(4, 5, 6, 7),
  ),
};

/// Hosts the edited list next to a fresh list of the same entries, so the
/// relayout after a data change can be compared with a first layout.
class _Harness {
  _Harness(this.tester, this.layout);

  final WidgetTester tester;
  MzSliverLayout layout;
  List<_Entry> entries = _initialItems();
  final _edited = GlobalKey();
  // The fresh list mounts anew each pump.
  Key _fresh = const ValueKey(0);
  var _pumps = 0;

  Widget _list(Key key, MzSliverChildDelegate data) => SizedBox(
    width: 300,
    child: CustomScrollView(
      slivers: [MzSliver(key: key, delegate: data, layout: layout)],
    ),
  );

  Future<void> pump() {
    _fresh = ValueKey(++_pumps);
    return tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            _list(_edited, _data(entries)),
            _list(_fresh, _data(entries)),
          ],
        ),
      ),
    );
  }

  Future<void> start() => pump();

  void remove(int start, int count) {
    entries.removeRange(start, start + count);
  }

  void insert(int at, int count, String section) {
    final added = [
      for (var i = 0; i < count; i++)
        (
          id: 'new$at-$i-${entries.length}',
          kind: TestRowKind.item,
          parent: section,
        ),
    ];
    entries.insertAll(at, added);
  }

  void move(int from, int to) {
    final entry = entries.removeAt(from);
    entries.insert(to > from ? to - 1 : to, entry);
  }

  int indexOf(String id) => entries.indexWhere((entry) => entry.id == id);

  void expectMatchesFullLayout() {
    final edited = tester.renderObject<RenderMzSliver>(find.byKey(_edited));
    final fresh = tester.renderObject<RenderMzSliver>(find.byKey(_fresh));
    expect(edited.debugTotalExtent, closeTo(fresh.debugTotalExtent, 1e-6));
    for (var i = 0; i < entries.length; i++) {
      final a = edited.debugItemLayout(i);
      final b = fresh.debugItemLayout(i);
      final reason = 'entry $i (${entries[i].id})';
      expect(a.$1, closeTo(b.$1, 1e-6), reason: reason);
      expect(a.$2, closeTo(b.$2, 1e-6), reason: reason);
      expect(a.$3, closeTo(b.$3, 1e-6), reason: reason);
      expect(a.$4, closeTo(b.$4, 1e-6), reason: reason);
    }
  }
}

void _spliceTests() {
  _longRunTests();
  for (final MapEntry(key: name, value: layout) in _layouts.entries) {
    group('$name relayout after a data change matches a fresh list', () {
      testWidgets('after removals', (tester) async {
        final h = _Harness(tester, layout);
        await h.start();
        // Middle of a run, start of a run, a whole run, the list tail.
        h.remove(h.indexOf('item3'), 2);
        await h.pump();
        h.expectMatchesFullLayout();
        h.remove(h.indexOf('a-inner') + 1, 1);
        await h.pump();
        h.expectMatchesFullLayout();
        final run = h.indexOf('b-inner') + 1;
        h.remove(run, h.indexOf('b-inner-f') - run);
        await h.pump();
        h.expectMatchesFullLayout();
        h.remove(h.entries.length - 3, 1);
        await h.pump();
        h.expectMatchesFullLayout();
      });

      testWidgets('after insertions', (tester) async {
        final h = _Harness(tester, layout);
        await h.start();
        h.insert(h.indexOf('a') + 1, 4, 'a');
        await h.pump();
        h.expectMatchesFullLayout();
        h.insert(h.indexOf('b-inner-f'), 5, 'b-inner');
        await h.pump();
        h.expectMatchesFullLayout();
        // Re-fill an emptied run.
        final run = h.indexOf('c-inner') + 1;
        h.remove(run, h.indexOf('c-inner-f') - run);
        await h.pump();
        h.insert(run, 2, 'c-inner');
        await h.pump();
        h.expectMatchesFullLayout();
      });

      testWidgets('after moves', (tester) async {
        final h = _Harness(tester, layout);
        await h.start();
        final first = h.indexOf('item0');
        h.move(first, first + 5);
        await h.pump();
        h.expectMatchesFullLayout();
        final inner = h.indexOf('item22');
        h.move(inner, inner - 3);
        await h.pump();
        h.expectMatchesFullLayout();
      });

      testWidgets('after several changes in one frame', (tester) async {
        final h = _Harness(tester, layout);
        await h.start();
        h
          ..remove(h.indexOf('item2'), 3)
          ..insert(h.indexOf('c-inner') + 1, 3, 'c-inner')
          ..move(h.indexOf('item8'), h.indexOf('item8') + 4)
          ..insert(h.indexOf('a') + 1, 1, 'a')
          ..remove(h.indexOf('item30'), 2);
        await h.pump();
        h.expectMatchesFullLayout();
      });
    });
  }

  testWidgets('a layout swap in the same frame as a data change stays '
      'correct', (tester) async {
    final h = _Harness(tester, _layouts['list']!);
    await h.start();
    h
      ..remove(h.indexOf('item4'), 2)
      ..layout = _layouts['grid']!;
    await h.pump();
    h.expectMatchesFullLayout();
  });
}

/// One long masonry run, so a change re-flows many tiles before the run
/// ends.
void _longRunTests() {
  testWidgets('masonry changes in a long run match a fresh list', (
    tester,
  ) async {
    var ids = [for (var i = 0; i < 300; i++) 'm$i'];
    double extent(String id) =>
        id.startsWith('x') ? 33 : 20.0 + (int.parse(id.substring(1)) * 37) % 61;
    MzSliverChildDelegate data(List<String> ids) {
      final frozen = List.of(ids);
      return testIndexed(
        itemCount: frozen.length,
        idAt: (i) => frozen[i],
        extentAt: (i) => extent(frozen[i]),
        itemBuilder: (_, i) => SizedBox(height: extent(frozen[i])),
        dataVersion: frozen,
      );
    }

    const layout = MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
      ),
      mainAxisSpacing: 2,
    );
    final edited = GlobalKey();
    var fresh = const ValueKey(0);
    var pumps = 0;
    Future<void> pump() {
      fresh = ValueKey(++pumps);
      return tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              for (final key in <Key>[edited, fresh])
                SizedBox(
                  width: 300,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver(key: key, delegate: data(ids), layout: layout),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    }

    void expectMatches() {
      final a = tester.renderObject<RenderMzSliver>(find.byKey(edited));
      final b = tester.renderObject<RenderMzSliver>(find.byKey(fresh));
      expect(a.debugTotalExtent, closeTo(b.debugTotalExtent, 1e-6));
      for (var i = 0; i < ids.length; i++) {
        expect(
          a.debugItemLayout(i),
          b.debugItemLayout(i),
          reason: 'entry $i (${ids[i]})',
        );
      }
    }

    await pump();
    // Move forward, backward, between equal heights; insert; remove.
    for (final (from, to) in [(40, 47), (120, 101), (10, 11), (200, 260)]) {
      final id = ids.removeAt(from);
      ids = [...ids]..insert(to > from ? to - 1 : to, id);
      await pump();
      expectMatches();
    }
    ids = [...ids]..insertAll(150, ['x1', 'x2']);
    await pump();
    expectMatches();
    ids = [...ids]..removeRange(80, 83);
    await pump();
    expectMatches();
  });
}

// ---- stale relayout ----

late ScrollController _controller;

Widget _staleHost({required double inset, int? budget}) => testHost(
  [
    MzSliver(
      delegate: testIndexed(
        extentAt: (_) => 40,
        itemCount: 200,
        idAt: (i) => 'r$i',
        itemBuilder: (_, i) => SizedBox(key: ValueKey(i), height: 40),
      ),
      layout: MzListLayout(padding: EdgeInsets.symmetric(horizontal: inset)),
      pacing: budget == null ? null : MzMountPacing(chunkedMountBudget: budget),
    ),
  ],
  width: 300,
  height: 400,
  controller: _controller,
  cacheExtent: 400,
);

/// A row kept alive ([AutomaticKeepAlive]) wherever it scrolls.
class _Kept extends StatefulWidget {
  const _Kept();
  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return const SizedBox(height: 40, child: Text('kept'));
  }
}

/// Rows [order] (r0 kept alive); [epoch] is the other rows' revision.
Widget _ordered(List<String> order, {required int epoch}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 300,
      height: 400,
      child: CustomScrollView(
        controller: _controller,
        slivers: [
          MzSliver(
            delegate: testIndexed(
              extentAt: (_) => 40,
              itemCount: order.length,
              idAt: (i) => order[i],
              revisionAt: (i) => order[i] == 'r0' ? 0 : epoch,
              itemBuilder: (_, i) => order[i] == 'r0'
                  ? const _Kept()
                  : SizedBox(height: 40, child: Text(order[i])),
            ),
          ),
        ],
      ),
    ),
  ),
);

double _width(WidgetTester tester, int row) =>
    tester.getSize(find.byKey(ValueKey(row))).width;

void _staleRelayoutTests() {
  setUp(() => _controller = ScrollController());
  tearDown(() => _controller.dispose());
  testWidgets('without a budget visible rows relayout at once and off-screen '
      'ones within frames', (tester) async {
    await tester.pumpWidget(_staleHost(inset: 0));
    await tester.pumpWidget(_staleHost(inset: 10));
    for (var row = 0; row < 10; row++) {
      expect(_width(tester, row), 280, reason: 'row $row');
    }
    var frames = 0;
    while ([
      for (var row = 10; row < 20; row++) _width(tester, row),
    ].any((width) => width != 280)) {
      await tester.pump();
      expect(++frames, lessThan(5));
    }
  });

  testWidgets('off-screen rows catch up over frames under a budget', (
    tester,
  ) async {
    await tester.pumpWidget(_staleHost(inset: 0, budget: 1));
    await tester.pumpWidget(_staleHost(inset: 10, budget: 1));
    // Visible rows are correct in the first frame.
    for (var row = 0; row < 10; row++) {
      expect(_width(tester, row), 280, reason: 'row $row');
    }
    // Two cache-zone rows per frame (twice the mount budget).
    final stale = [for (var row = 10; row < 20; row++) _width(tester, row)];
    expect(stale.where((width) => width == 280), hasLength(2));

    var frames = 0;
    while ([
      for (var row = 10; row < 20; row++) _width(tester, row),
    ].any((width) => width != 280)) {
      await tester.pump();
      expect(++frames, lessThan(10));
    }
    expect(frames, greaterThan(1));
  });

  testWidgets('a stale row scrolled into view relayouts that frame', (
    tester,
  ) async {
    await tester.pumpWidget(_staleHost(inset: 0, budget: 1));
    await tester.pumpWidget(_staleHost(inset: 10, budget: 1));
    expect(_width(tester, 19), 300);
    _controller.jumpTo(400);
    await tester.pump();
    for (var row = 10; row < 20; row++) {
      expect(_width(tester, row), 280, reason: 'row $row');
    }
    expect(tester.takeException(), isNull);
  });

  for (final grid in [false, true]) {
    testWidgets('in a ${grid ? 'grid' : 'list'}, rows rebuilt for a new item '
        'extent lay out at it in its first frame under a budget', (
      tester,
    ) async {
      // A new extent with rows built for it: the rows the budget would
      // leave at the old extent were rebuilt, so their content lays out
      // anyway, and at the old extent it overflows.
      Widget host(double extent) => testHost(
        [
          MzSliver(
            delegate: testIndexed(
              extentAt: (_) => extent,
              itemCount: 400,
              idAt: (i) => 'r$i',
              itemBuilder: (_, i) => Column(
                key: ValueKey(i),
                mainAxisSize: MainAxisSize.min,
                children: [SizedBox(height: extent - 12)],
              ),
              dataVersion: extent,
            ),
            layout: grid
                ? MzGridLayout.count(crossAxisCount: 2, mainAxisExtent: extent)
                : const MzListLayout(),
            pacing: const MzMountPacing(chunkedMountBudget: 1),
          ),
        ],
        width: 300,
        height: 400,
        controller: _controller,
        cacheExtent: 400,
      );
      await tester.pumpWidget(host(56));
      await tester.pumpAndSettle();
      await tester.pumpWidget(host(112));
      expect(tester.takeException(), isNull);
      final rows = find.byType(Column, skipOffstage: false);
      expect(rows, findsWidgets);
      for (final row in tester.renderObjectList<RenderBox>(rows)) {
        expect(row.constraints.maxHeight, isNot(56));
      }
    });
  }

  testWidgets('semantics skips rows an animated layout switch left dirty', (
    tester,
  ) async {
    // Switching a horizontal list to an animated vertical grid while the
    // rows rebuild leaves rows mounted but not laid out that frame, with
    // their horizontal size (as tall as the cross axis) reaching into view.
    // Paint skips them; semantics must too.
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Widget host(Axis axis, String label) => MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          height: 400,
          child: CustomScrollView(
            controller: controller,
            scrollDirection: axis,
            scrollCacheExtent: const ScrollCacheExtent.pixels(400),
            slivers: [
              MzSliver(
                delegate: testIndexed(
                  itemCount: 200,
                  idAt: (i) => 'r$i',
                  itemBuilder: (_, i) => axis == Axis.vertical
                      ? SizedBox(height: 56, child: Text('$label$i'))
                      : SizedBox(width: 56, child: Text('$label$i')),
                  dataVersion: label,
                ),
                layout: axis == Axis.vertical
                    ? const MzGridLayout(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisExtent: 50,
                        ),
                      )
                    : const MzListLayout(),
                layoutTransition: const AnimationStyle(
                  duration: Duration(milliseconds: 200),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(host(Axis.horizontal, 'a'));
    controller.jumpTo(180);
    await tester.pump();
    await tester.pumpWidget(host(Axis.vertical, 'b'));
    expect(tester.takeException(), isNull);
    for (var f = 0; f < 10; f++) {
      await tester.pump();
    }
    expect(find.text('b55'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a kept-alive row moved out of the cache area stays stale '
      'through the next update', (tester) async {
    // The layout keeps it alive unbuilt; the next update found it moved
    // again (from where it was built) and moved its item to the item it
    // already had, which Flutter asserts against.
    final order = [for (var i = 0; i < 200; i++) 'r$i'];
    await tester.pumpWidget(_ordered(order, epoch: 0));
    final moved = [...order.skip(1), 'r0'];
    await tester.pumpWidget(_ordered(moved, epoch: 1));
    await tester.pumpWidget(_ordered(moved, epoch: 2));
    expect(tester.takeException(), isNull);

    _controller.jumpTo(_controller.position.maxScrollExtent);
    await tester.pump();
    expect(tester.getTopLeft(find.text('kept')).dy, 360);
  });
}

// ---- visible range ----

// Regression tests for `lib/src/render/render_mz_sliver.dart`
// (`RenderMzSliver`): which items a layout mounts for the visible and
// cache ranges.

/// Item indices mounted (not parked) under the list's render object.
List<int> _mounted(WidgetTester tester) {
  final render = tester.renderObject<RenderMzSliver>(find.byType(RawMzSliver));
  final indices = <int>[];
  for (final node in render.debugDescribeChildren()) {
    final match = RegExp(r'child with index (\d+)').firstMatch('${node.name}');
    if (match != null) indices.add(int.parse(match.group(1)!));
  }
  return indices..sort();
}

Widget _vrScroll(
  ScrollController controller,
  Widget sliver, {
  double? cacheExtent,
  double height = 300,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: SizedBox(
      width: 300,
      height: height,
      child: CustomScrollView(
        controller: controller,
        scrollCacheExtent: cacheExtent == null
            ? null
            : ScrollCacheExtent.pixels(cacheExtent),
        slivers: [sliver],
      ),
    ),
  ),
);

MzSliverChildDelegate _items(int count, {double? extent}) => testIndexed(
  itemCount: count,
  extentAt: (_) => extent,
  idAt: (i) => 'i$i',
  itemBuilder: (_, i) => Text('$i'),
);

void _visibleRangeTests() {
  group('visible range', () {
    testWidgets('a grid row cut by the leading edge mounts all its cells', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _vrScroll(
          controller,
          MzSliver(
            delegate: _items(60),
            layout: const MzGridLayout(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisExtent: 100,
              ),
            ),
          ),
          cacheExtent: 0,
        ),
      );
      // Row 1 (cells 3-5) spans 100-200; the viewport shows 150-450.
      controller.jumpTo(150);
      await tester.pump();
      expect(_mounted(tester), [for (var i = 3; i < 15; i++) i]);
      for (final cell in ['3', '4', '5']) {
        expect(find.text(cell), findsOneWidget, reason: 'cell $cell');
      }
      await tester.tap(find.text('3'));
    });

    testWidgets('mounts the cache window SliverFixedExtentList mounts', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      // 600 px viewport, default 250 px cache, 50 px rows.
      await tester.pumpWidget(
        _vrScroll(
          controller,
          MzSliver(delegate: _items(200, extent: 50)),
          height: 600,
        ),
      );
      controller.jumpTo(1000);
      await tester.pump();
      // SliverFixedExtentList: rows ending after 750 and starting before
      // 1850, the cache origin plus the remaining cache extent.
      expect(_mounted(tester), [for (var i = 15; i <= 36; i++) i]);
    });

    testWidgets('an item ending at the cache start is not mounted', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _vrScroll(controller, MzSliver(delegate: _items(40)), cacheExtent: 0),
      );
      // Measured rows: Text is 14 px tall under the test font.
      final row = tester.getSize(find.text('0')).height;
      controller.jumpTo(row * 4);
      await tester.pump();
      expect(_mounted(tester).first, 4);
    });
  });

  group('headers and footers in the cache area', () {
    // Sections of a 40 px header, ten 35 px rows and a 30 px footer:
    // headers at 0, 420, 840, ..., footers at 390, 810, 1230, ...
    MzSliverChildDelegate sections(int count) => testIndexed(
      itemCount: count * 12,
      idAt: (i) => switch (i % 12) {
        0 => 'h${i ~/ 12}',
        11 => 'f${i ~/ 12}',
        _ => 'r$i',
      },
      kindAt: (i) => switch (i % 12) {
        0 => TestRowKind.header,
        11 => TestRowKind.footer,
        _ => TestRowKind.item,
      },
      sectionIdAt: (i) => i % 12 == 0 ? null : 'h${i ~/ 12}',
      extentAt: (i) => switch (i % 12) {
        0 => 40,
        11 => 30,
        _ => 35,
      },
      itemBuilder: (_, i) => Text(switch (i % 12) {
        0 => 'h${i ~/ 12}',
        11 => 'f${i ~/ 12}',
        _ => 'r$i',
      }),
    );

    List<int> semantics(WidgetTester tester) {
      final render = tester.renderObject<RenderMzSliver>(
        find.byType(RawMzSliver),
      );
      final visited = <int>[];
      render.visitChildrenForSemantics((child) {
        visited.add((child.parentData! as MzSliverParentData).itemIndex);
      });
      return visited..sort();
    }

    testWidgets('mount like the rows around them', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      // 600 px viewport, default 250 px cache.
      await tester.pumpWidget(
        _vrScroll(controller, MzSliver(delegate: sections(20)), height: 600),
      );
      // Header h2 (840, item 24) lies in the trailing cache area, 600-850,
      // after row 22 and footer f1 (pinned at the bottom).
      expect(_mounted(tester), containsAll(<int>[22, 23, 24]));
      expect(semantics(tester), contains(24));

      // Scrolled to 1300: h3 (item 36) pins; footer f2 (1230, item 35) is
      // in the leading cache area, 1050-1300, after row 34.
      controller.jumpTo(1300);
      await tester.pump();
      expect(_mounted(tester), containsAll(<int>[34, 35, 36]));
      expect(semantics(tester), contains(35));
    });
  });

  group('first layout', () {
    testWidgets(
      'builds the items on screen and the cache area, as a SliverList',
      semanticsEnabled: false,
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        // 300 px viewport, default 250 px cache: items 0-5 show, 6-10 cache.
        await tester.pumpWidget(
          _vrScroll(controller, MzSliver(delegate: _items(100, extent: 50))),
        );
        expect(_mounted(tester), [for (var i = 0; i < 11; i++) i]);
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );

    testWidgets(
      'Tab from the last row on screen reaches the next row',
      semanticsEnabled: false,
      (tester) async {
        final nodes = [for (var i = 0; i < 100; i++) FocusNode()];
        final after = FocusNode();
        addTearDown(() {
          for (final node in [...nodes, after]) {
            node.dispose();
          }
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Column(
              children: [
                SizedBox(
                  height: 400,
                  child: CustomScrollView(
                    slivers: [
                      MzSliver.builder(
                        itemCount: 100,
                        itemExtent: 40,
                        itemBuilder: (_, i) =>
                            Focus(focusNode: nodes[i], child: Text('$i')),
                      ),
                    ],
                  ),
                ),
                Focus(focusNode: after, child: const Text('after')),
              ],
            ),
          ),
        );
        nodes[9].requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(nodes[10].hasPrimaryFocus, isTrue);
      },
    );
  });
}

// ---- grid resize ----

// A resize of a grouped grid lays out no item again, for any grid
// layout and whatever its headers measure: a regular grid's places are
// computed from its runs ([SliverGridLayout.computeMaxScrollOffset]) and
// its cells from [SliverGridLayout.getGeometryForChildIndex], and a new
// estimate of the headers not measured yet is read as they are placed,
// not written into every section. Flutter's SliverGrid is O(1) per
// resize for any grid layout. Headers whose title wraps (their extent
// follows the width) still sit right between the cells around them.

const _gridItems = 100000;

/// Regular tiles of a type of their own: a delegate's own layout.
class _Same extends SliverGridRegularTileLayout {
  const _Same({
    required super.crossAxisCount,
    required super.mainAxisStride,
    required super.crossAxisStride,
    required super.childMainAxisExtent,
    required super.childCrossAxisExtent,
    required super.reverseCrossAxis,
  });
}

/// Four square columns, as SliverGridDelegateWithFixedCrossAxisCount(4),
/// as a layout of its own type.
class _OwnTiles extends SliverGridDelegate {
  const _OwnTiles();

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final w = constraints.crossAxisExtent / 4;
    return _Same(
      crossAxisCount: 4,
      mainAxisStride: w,
      crossAxisStride: w,
      childMainAxisExtent: w,
      childCrossAxisExtent: w,
      reverseCrossAxis: false,
    );
  }

  @override
  bool shouldRelayout(_OwnTiles oldDelegate) => false;
}

Widget _header(int i, bool wraps) => wraps
    ? LayoutBuilder(
        builder: (_, c) => SizedBox(
          height: (24 + (800 - c.maxWidth) / 20).roundToDouble(),
          child: Text('h$i'),
        ),
      )
    : SizedBox(height: 24, child: Text('h$i'));

Widget _gridHost(
  double width,
  SliverGridDelegate grid, {
  required bool wraps,
  required bool lazy,
  required bool pinned,
  ScrollController? controller,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      height: 600,
      child: CustomScrollView(
        controller: controller,
        slivers: [
          MzSliver.builder(
            itemCount: _gridItems,
            dataVersion: 1,
            itemKindBuilder: (i) => i % 50 == 0
                ? MzSliverItemKind.header(level: 0, pinned: pinned)
                : MzSliverItemKind.item,
            itemSectionBuilder: lazy
                ? (i) => i % 50 == 0 ? null : i - i % 50
                : null,
            layout: MzGridLayout(gridDelegate: grid),
            itemBuilder: (context, i) =>
                i % 50 == 0 ? _header(i, wraps) : Text('$i'),
          ),
        ],
      ),
    ),
  ),
);

/// Each header on screen starts the cells after it, right below it.
void _expectStacked(WidgetTester tester) {
  final rects = <int, Rect>{};
  for (final e in find.byType(Text).evaluate()) {
    final data = (e.widget as Text).data!;
    final header = data.startsWith('h');
    final i = int.parse(header ? data.substring(1) : data);
    final box = e.findRenderObject()! as RenderBox;
    final row = header ? box.parent! as RenderBox : box;
    rects[i] = row.localToGlobal(Offset.zero) & row.size;
  }
  for (final i in rects.keys) {
    if (i % 50 != 0 || !rects.containsKey(i + 1)) continue;
    expect(
      rects[i + 1]!.top,
      closeTo(rects[i]!.bottom, 0.01),
      reason: 'cell ${i + 1} starts where header $i ends',
    );
  }
}

void _gridResizeTests() {
  const shapes = <String, SliverGridDelegate>{
    'count 4, square': SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 4,
    ),
    'count 4, aspect 1.5': SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 4,
      childAspectRatio: 1.5,
    ),
    'count 4, mainAxisExtent 80': SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 4,
      mainAxisExtent: 80,
    ),
    'max 150, square (columns change)':
        SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 150),
    'own tile layout': _OwnTiles(),
  };
  for (final pinned in [true, false]) {
    for (final lazy in [true, false]) {
      for (final wraps in [false, true]) {
        for (final MapEntry(key: name, value: grid) in shapes.entries) {
          testWidgets('$name, headers ${pinned ? 'pinned' : 'not pinned'}, '
              '${wraps ? 'wrapping' : 'fixed'}, '
              '${lazy ? 'sections read lazily' : 'kinds read up front'}: '
              'a resize lays out no item again', (tester) async {
            final controller = ScrollController();
            addTearDown(controller.dispose);
            Widget host(double width) => _gridHost(
              width,
              grid,
              wraps: wraps,
              lazy: lazy,
              pinned: pinned,
              controller: controller,
            );
            await tester.pumpWidget(host(780));
            // A section header (row 50) near the top, sections above
            // measured.
            controller.jumpTo(300);
            await tester.pump();
            final render = tester.renderObject<RenderMzSliver>(
              find.byType(MzSliver),
            );
            final full = render.debugFullLayouts;
            final laidOut = render.debugItemsLaidOut;
            for (var k = 1; k <= 20; k++) {
              await tester.pumpWidget(host(780 - k * 5.0));
              // A pinned header leaves its cells as they scroll.
              if (!pinned) _expectStacked(tester);
            }
            expect(render.debugFullLayouts, full);
            expect(render.debugItemsLaidOut - laidOut, lessThan(1000));
          });
        }
      }
    }
  }
}

// ---- grid spacing ----

// ignore_for_file: avoid_redundant_argument_values, lines_longer_than_80_chars

// RenderMzSliver behaviour: grid mode and spacing. Split from the former
// render_internals_test.dart; runs against the public surface
// (`MzPinnedSectionListView` from the test fixture).

void _gridSpacingTests() {
  group('grid mode', () {
    testWidgets(
      'items pack into a 2-column grid; pinned headers stay full-width',
      (tester) async {
        // Setup: 1 header + 8 items + 1 footer, with a 2-column
        // grid delegate. Cell aspect ratio chosen so cell width =
        // viewport / 2 = 200px and cell height = 50px (aspect 4).
        const headerHeight = 40.0;
        const itemHeight = 50.0;
        const footerHeight = 30.0;
        final items = <TestRow>[
          TestRow.header(
            id: 'h',
            builder: (_) =>
                const TestHeader(label: 'Header', height: headerHeight),
          ),
          for (var i = 0; i < 8; i++)
            TestRow.item(
              id: 'g$i',
              builder: (_) =>
                  TestFixedItem(label: 'item $i', height: itemHeight),
            ),
          TestRow.footer(
            id: 'f',
            builder: (_) => Container(
              height: footerHeight,
              color: Colors.green,
              child: const Center(child: Text('Footer')),
            ),
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: viewportWidth,
                  height: viewportHeight,
                  child: MzPinnedSectionListView(
                    items: items,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          // 400px viewport / 2 cols = 200px cell width.
                          // aspect 4 → 50px cell height.
                          childAspectRatio: 4,
                        ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final listY = tester
            .getTopLeft(find.byType(MzPinnedSectionListView))
            .dy;

        // Header full-width at top.
        final hRect = tester.getRect(itemById('h'));
        expect(hRect.left - 0, closeTo(0, 0.5));
        expect(hRect.width, closeTo(viewportWidth, 0.5));
        expect(hRect.top - listY, closeTo(0, 0.5));
        expect(hRect.height, closeTo(headerHeight, 0.5));

        // Items 0 and 1 share the first grid row (y = 40, 50px tall).
        // item 0 at left column (x=0), item 1 at right column (x=200).
        final i0 = tester.getRect(itemById('g0'));
        final i1 = tester.getRect(itemById('g1'));
        expect(i0.top - listY, closeTo(headerHeight, 0.5));
        expect(i1.top - listY, closeTo(headerHeight, 0.5));
        expect(i0.left, closeTo(0, 0.5));
        expect(i1.left, closeTo(viewportWidth / 2, 0.5));
        expect(i0.width, closeTo(viewportWidth / 2, 0.5));
        expect(i0.height, closeTo(itemHeight, 0.5));

        // Items 2 and 3 are on the next grid row (y = 40 + 50 = 90).
        final i2 = tester.getRect(itemById('g2'));
        expect(i2.top - listY, closeTo(headerHeight + itemHeight, 0.5));

        // Footer is full-width below all 4 grid rows (8 items / 2 cols).
        // y = headerHeight + 4 rows * itemHeight = 40 + 200 = 240.
        final fRect = tester.getRect(itemById('f'));
        expect(fRect.left - 0, closeTo(0, 0.5));
        expect(fRect.width, closeTo(viewportWidth, 0.5));
        expect(fRect.top - listY, closeTo(headerHeight + 4 * itemHeight, 0.5));
      },
    );

    testWidgets('cross-extent change re-flows the grid (responsive resize)', (
      tester,
    ) async {
      // Regression test: when the viewport's cross-axis extent
      // changes — e.g. the user resizes the window — the grid must
      // recompute *and* propagate the new natural offsets to
      // already-mounted children. Without the fix, items keep
      // their old `pd.mainAxisOffset` and the grid renders with
      // gaps / overlaps.
      //
      // Uses `SliverGridDelegateWithMaxCrossAxisExtent` so cells
      // stay the same size at both widths but the *column count*
      // changes (2 cols at 400-wide → 4 cols at 800-wide). This
      // isolates the cross-extent path from the height-delta path.
      const headerHeight = 40.0;
      const cellMaxExtent = 200.0;
      const cellHeight = cellMaxExtent / 4; // aspect 4 → 50px tall
      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) =>
              const TestHeader(label: 'Header', height: headerHeight),
        ),
        for (var i = 0; i < 8; i++)
          TestRow.item(
            id: 'g$i',
            builder: (_) => TestFixedItem(label: 'item $i', height: cellHeight),
          ),
      ];

      Widget host(double width) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                items: items,
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: cellMaxExtent,
                  childAspectRatio: 4,
                ),
              ),
            ),
          ),
        ),
      );

      // Phase 1: 400-px viewport → 2 cols. Item 2 sits on row 1
      // col 0 (y = headerHeight + 1 row).
      await tester.pumpWidget(host(400));
      await tester.pump();
      final listY = tester.getTopLeft(find.byType(MzPinnedSectionListView)).dy;
      expect(
        tester.getRect(itemById('g2')).top - listY,
        closeTo(headerHeight + cellHeight, 0.5),
      );

      // Phase 2: resize to 800-px → 4 cols, same cell size. Item 2
      // must move to row 0 col 2 (y = headerHeight, x = 2 * 200).
      // Without the fix this fails — item 2 stays at the old
      // (row 1, col 0) main offset because pd.mainAxisOffset was
      // never refreshed.
      await tester.pumpWidget(host(800));
      await tester.pump();

      final g2 = tester.getRect(itemById('g2'));
      expect(g2.top - listY, closeTo(headerHeight, 0.5));
      expect(g2.left, closeTo(2 * cellMaxExtent, 0.5));

      // Items 0..3 must all share row 0 (top = headerHeight).
      for (var i = 0; i < 4; i++) {
        expect(
          tester.getRect(itemById('g$i')).top - listY,
          closeTo(headerHeight, 0.5),
          reason: 'item $i should be on the first grid row',
        );
      }
      // Items 4..7 share row 1.
      for (var i = 4; i < 8; i++) {
        expect(
          tester.getRect(itemById('g$i')).top - listY,
          closeTo(headerHeight + cellHeight, 0.5),
          reason: 'item $i should be on the second grid row',
        );
      }
    });
  });

  group('spacing', () {
    testWidgets('spacing inserts gap between consecutive items', (
      tester,
    ) async {
      const headerHeight = 40.0;
      const itemHeight = 50.0;
      const spacing = 8.0;
      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) => const TestHeader(label: 'H', height: headerHeight),
        ),
        for (var i = 0; i < 3; i++)
          TestRow.item(
            id: 'i$i',
            builder: (_) =>
                const TestFixedItem(label: 'item', height: itemHeight),
          ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(items: items, spacing: spacing),
            ),
          ),
        ),
      );
      await tester.pump();
      final listY = tester.getTopLeft(find.byType(MzPinnedSectionListView)).dy;

      expect(tester.getRect(itemById('h')).top - listY, closeTo(0, 0.5));
      // First item flush against the header (no gap header → item).
      expect(
        tester.getRect(itemById('i0')).top - listY,
        closeTo(headerHeight, 0.5),
      );
      // Subsequent items get `spacing` gap above each.
      expect(
        tester.getRect(itemById('i1')).top - listY,
        closeTo(headerHeight + itemHeight + spacing, 0.5),
      );
      expect(
        tester.getRect(itemById('i2')).top - listY,
        closeTo(headerHeight + 2 * (itemHeight + spacing), 0.5),
      );
    });

    testWidgets('padding insets items run vertically (header flush)', (
      tester,
    ) async {
      const headerHeight = 40.0;
      const itemHeight = 50.0;
      const footerHeight = 30.0;
      const padTop = 10.0;
      const padBottom = 14.0;
      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) => const TestHeader(label: 'H', height: headerHeight),
        ),
        TestRow.item(
          id: 'i0',
          builder: (_) => const TestFixedItem(label: 'i0', height: itemHeight),
        ),
        TestRow.item(
          id: 'i1',
          builder: (_) => const TestFixedItem(label: 'i1', height: itemHeight),
        ),
        TestRow.footer(
          id: 'f',
          builder: (_) => Container(
            height: footerHeight,
            color: Colors.green,
            child: const Center(child: Text('footer')),
          ),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                items: items,
                padding: const EdgeInsets.only(top: padTop, bottom: padBottom),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final listY = tester.getTopLeft(find.byType(MzPinnedSectionListView)).dy;

      // Header flush at top — no leading padding above a pinned item.
      expect(tester.getRect(itemById('h')).top - listY, closeTo(0, 0.5));
      // First item starts after the header + `pad.top`.
      expect(
        tester.getRect(itemById('i0')).top - listY,
        closeTo(headerHeight + padTop, 0.5),
      );
      // Footer sits flush after the last item + `pad.bottom`.
      expect(
        tester.getRect(itemById('f')).top - listY,
        closeTo(headerHeight + padTop + 2 * itemHeight + padBottom, 0.5),
      );
    });

    testWidgets('padding insets items horizontally; headers full', (
      tester,
    ) async {
      // Items get `pad.left/.right`; headers stay full cross extent
      // (flush against the viewport edges).
      const headerHeight = 40.0;
      const itemHeight = 50.0;
      const padLeft = 12.0;
      const padRight = 8.0;
      final items = <TestRow>[
        TestRow.header(
          id: 'h',
          builder: (_) => const TestHeader(label: 'H', height: headerHeight),
        ),
        TestRow.item(
          id: 'i0',
          builder: (_) => const TestFixedItem(label: 'i0', height: itemHeight),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                items: items,
                padding: const EdgeInsets.only(left: padLeft, right: padRight),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final listX = tester.getTopLeft(find.byType(MzPinnedSectionListView)).dx;
      const innerWidth = viewportWidth - padLeft - padRight;

      // Header: full width, flush left.
      final h = tester.getRect(itemById('h'));
      expect(h.left - listX, closeTo(0, 0.5));
      expect(h.width, closeTo(viewportWidth, 0.5));

      // Item: inset on both sides.
      final i0 = tester.getRect(itemById('i0'));
      expect(i0.left - listX, closeTo(padLeft, 0.5));
      expect(i0.width, closeTo(innerWidth, 0.5));
    });

    testWidgets('multi-level header chain stays flush (no inter-header gap)', (
      tester,
    ) async {
      // Region (depth 0) → Country (depth 1) header chain. The two
      // headers must sit flush — padding never inserts a gap
      // between two pinned items.
      const headerHeight = 40.0;
      final items = <TestRow>[
        TestRow.header(
          id: 'r',
          builder: (_) =>
              const TestHeader(label: 'Region', height: headerHeight),
        ),
        TestRow.header(
          id: 'c',
          builder: (_) =>
              const TestHeader(label: 'Country', height: headerHeight),
        ),
        TestRow.item(
          id: 'p0',
          builder: (_) => const TestFixedItem(label: 'p0', height: 50),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: viewportWidth,
              height: viewportHeight,
              child: MzPinnedSectionListView(
                items: items,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final listY = tester.getTopLeft(find.byType(MzPinnedSectionListView)).dy;
      final rTop = tester.getRect(itemById('r')).top - listY;
      final cTop = tester.getRect(itemById('c')).top - listY;

      // Country header flush below region header.
      expect(cTop - rTop, closeTo(headerHeight, 0.5));
    });
  });
}
