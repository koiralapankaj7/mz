import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/layout_harness.dart';
import '../support/test_rows.dart';

/// The grid [layout] lays out, item by item as the arrays read it: an
/// item of another kind across the cross axis, the others into the cells
/// of the current run ([SliverGridLayout.getGeometryForChildIndex]),
/// which space before an item closes. Returns the offsets, extents, cross
/// offsets and cross extents, and the total.
({
  List<double> offsets,
  List<double> extents,
  List<double> crossOffsets,
  List<double> crossExtents,
  double total,
})
_gridByItem(
  MzGridLayout layout,
  SliverConstraints constraints,
  int count,
  MzItemExtentSource items,
  MzSectionSpace? space,
) {
  final pad = layout.padding.resolve(TextDirection.ltr);
  final cross = constraints.crossAxisExtent;
  final grid = layout.gridDelegate.getLayout(
    constraints.copyWith(
      crossAxisExtent: (cross - pad.horizontal).clamp(0.0, cross),
    ),
  );
  final offsets = <double>[];
  final extents = <double>[];
  final crossOffsets = <double>[];
  final crossExtents = <double>[];
  var inRun = 0;
  var maxBottom = 0.0;
  var y = 0.0;
  for (var i = 0; i < count; i++) {
    final gap = space?[i] ?? 0;
    final spans = !items.kindOf(i).isItem;
    if (inRun > 0 && (gap != 0 || spans)) {
      y += maxBottom + pad.bottom;
      inRun = 0;
      maxBottom = 0;
    }
    y += gap;
    if (spans) {
      offsets.add(y);
      crossOffsets.add(0);
      crossExtents.add(cross);
      extents.add(items.extentOf(i));
      y += extents.last;
      continue;
    }
    if (inRun == 0) y += pad.top;
    final g = grid.getGeometryForChildIndex(inRun++);
    offsets.add(y + g.scrollOffset);
    crossOffsets.add(pad.left + g.crossAxisOffset);
    crossExtents.add(g.crossAxisExtent);
    extents.add(g.mainAxisExtent);
    maxBottom = math.max(maxBottom, g.scrollOffset + g.mainAxisExtent);
  }
  return (
    offsets: offsets,
    extents: extents,
    crossOffsets: crossOffsets,
    crossExtents: crossExtents,
    total: (inRun > 0 ? y + maxBottom + pad.bottom : y) + (space?[count] ?? 0),
  );
}

const _twoColumns = MzGridLayout(
  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 2,
    mainAxisExtent: 40,
  ),
);

/// A quilted grid (not regular tiles): four square columns, and every
/// three items make a block two cells high: one 2x2 tile at the start,
/// then two 2x1 tiles stacked beside it.
class _QuiltedDelegate extends SliverGridDelegate {
  const _QuiltedDelegate();

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      _QuiltedLayout(constraints.crossAxisExtent / 4);

  @override
  bool shouldRelayout(SliverGridDelegate oldDelegate) => false;
}

class _QuiltedLayout extends SliverGridLayout {
  const _QuiltedLayout(this.cell);

  final double cell;

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final top = index ~/ 3 * 2 * cell;
    return switch (index % 3) {
      0 => SliverGridGeometry(
        scrollOffset: top,
        crossAxisOffset: 0,
        mainAxisExtent: 2 * cell,
        crossAxisExtent: 2 * cell,
      ),
      final k => SliverGridGeometry(
        scrollOffset: top + (k - 1) * cell,
        crossAxisOffset: 2 * cell,
        mainAxisExtent: cell,
        crossAxisExtent: 2 * cell,
      ),
    };
  }

  @override
  double computeMaxScrollOffset(int childCount) =>
      (childCount + 2) ~/ 3 * 2 * cell;

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) =>
      scrollOffset ~/ (2 * cell) * 3;

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) =>
      (scrollOffset ~/ (2 * cell) + 1) * 3 - 1;
}

/// Regular tiles of a subclass: the subclass may place tiles its own way,
/// so the layout asks it for each tile.
class _ShiftedTileLayout extends SliverGridRegularTileLayout {
  const _ShiftedTileLayout({
    required super.crossAxisCount,
    required super.mainAxisStride,
    required super.crossAxisStride,
    required super.childMainAxisExtent,
    required super.childCrossAxisExtent,
  }) : super(reverseCrossAxis: false);

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final g = super.getGeometryForChildIndex(index);
    return SliverGridGeometry(
      scrollOffset: g.scrollOffset + 5,
      crossAxisOffset: g.crossAxisOffset,
      mainAxisExtent: g.mainAxisExtent,
      crossAxisExtent: g.crossAxisExtent,
    );
  }
}

class _ShiftedTileDelegate extends SliverGridDelegate {
  const _ShiftedTileDelegate();

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      _ShiftedTileLayout(
        crossAxisCount: 2,
        mainAxisStride: 40,
        crossAxisStride: constraints.crossAxisExtent / 2,
        childMainAxisExtent: 40,
        childCrossAxisExtent: constraints.crossAxisExtent / 2,
      );

  @override
  bool shouldRelayout(SliverGridDelegate oldDelegate) => false;
}

void main() {
  test('count and extent make the matching Flutter delegate', () {
    final count = MzGridLayout.count(
      crossAxisCount: 3,
      mainAxisSpacing: 4,
      crossAxisSpacing: 6,
      childAspectRatio: 2,
      mainAxisExtent: 40,
      padding: const EdgeInsets.all(2),
    );
    final c = count.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(
      (
        c.crossAxisCount,
        c.mainAxisSpacing,
        c.crossAxisSpacing,
        c.childAspectRatio,
        c.mainAxisExtent,
      ),
      (3, 4, 6, 2, 40),
    );
    expect(count.padding, const EdgeInsets.all(2));
    final extent = MzGridLayout.extent(maxCrossAxisExtent: 150);
    final e = extent.gridDelegate as SliverGridDelegateWithMaxCrossAxisExtent;
    expect((e.maxCrossAxisExtent, e.childAspectRatio), (150, 1));
  });

  test('flags', () {
    expect(_twoColumns.itemsHaveRigidMainExtent, isTrue);
    expect(_twoColumns.supportsTwoAxisReorder, isTrue);
  });

  test('shouldRelayout compares the delegate and the padding', () {
    const three = MzGridLayout(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
      ),
    );
    expect(three.shouldRelayout(_twoColumns), isTrue);
    expect(
      const MzGridLayout(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisExtent: 40,
        ),
        padding: EdgeInsets.all(1),
      ).shouldRelayout(_twoColumns),
      isTrue,
    );
    expect(_twoColumns.shouldRepaint(three), isFalse);
  });

  test('shouldRelayout asks the grid delegate, not its identity', () {
    MzGridLayout columns(int count) => MzGridLayout(
      // Not const on purpose: the delegates have no operator ==.
      // ignore: prefer_const_constructors
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: count,
      ),
    );
    expect(columns(2).shouldRelayout(columns(2)), isFalse);
    expect(columns(3).shouldRelayout(columns(2)), isTrue);
    expect(
      const MzGridLayout(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 200,
        ),
      ).shouldRelayout(columns(2)),
      isTrue,
    );
  });

  group('a new width', () {
    // A grid of sections whose header is a full-width row, in a box of
    // [width]; [extent] gives the cells a fixed main extent, else they are
    // square (their main extent follows the width).
    Widget host(double width, {double? extent, double? maxCell}) =>
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: CustomScrollView(
                slivers: [
                  MzSliver.builder(
                    itemCount: 2000,
                    itemExtent: 40,
                    // The same rows at every width: only the layout changes.
                    dataVersion: 0,
                    itemKindBuilder: (i) => i % 50 == 0
                        ? const MzSliverItemKind.header(level: 0)
                        : MzSliverItemKind.item,
                    layout: MzGridLayout(
                      gridDelegate: maxCell != null
                          ? SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: maxCell,
                              childAspectRatio: 1.5,
                            )
                          : SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 4,
                              mainAxisExtent: extent,
                            ),
                    ),
                    itemBuilder: (context, i) => Text('$i'),
                  ),
                ],
              ),
            ),
          ),
        );

    Map<String, Rect> rects(WidgetTester tester) => {
      for (final element in find.byType(Text).evaluate())
        (element.widget as Text).data!: tester.getRect(
          find.byWidget(element.widget),
        ),
    };

    testWidgets('moves fixed-extent cells across only, as a fresh layout '
        'places them', (tester) async {
      await tester.pumpWidget(host(800, extent: 60));
      final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      final before = render.debugFullLayouts;
      for (final width in [700.0, 620.0, 800.0]) {
        await tester.pumpWidget(host(width, extent: 60));
        expect(render.debugFullLayouts, before, reason: 'width $width');
        final resized = rects(tester);
        // A fresh grid at this width.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(host(width, extent: 60));
        expect(resized, rects(tester), reason: 'width $width');
      }
    });

    testWidgets('moves square cells to their new rows from the tiles, as a '
        'fresh layout places them', (tester) async {
      await tester.pumpWidget(host(800));
      final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      final before = render.debugFullLayouts;
      await tester.pumpWidget(host(600));
      expect(render.debugFullLayouts, before);
      final resized = rects(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(host(600));
      expect(resized, rects(tester));
    });

    testWidgets('recounts the rows for a new column count (max cross-axis '
        'extent, aspect-ratio cells), as a fresh layout places them', (
      tester,
    ) async {
      await tester.pumpWidget(host(800, maxCell: 150));
      final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
      final before = render.debugFullLayouts;
      // 6 columns, then 5 (a smaller cell), then 4.
      for (final width in [790.0, 740.0, 560.0]) {
        await tester.pumpWidget(host(width, maxCell: 150));
        expect(render.debugFullLayouts, before, reason: 'width $width');
        final resized = rects(tester);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(host(width, maxCell: 150));
        expect(resized, rects(tester), reason: 'width $width');
        await tester.pumpWidget(host(800, maxCell: 150));
      }
    });
  });

  testWidgets('an equal non-const grid delegate keeps the layout', (
    tester,
  ) async {
    final data = testRows([
      for (var i = 0; i < 20; i++)
        TestRow.item(id: 'i$i', builder: (_) => const SizedBox(height: 20)),
    ]);
    Widget host(int count) => Directionality(
      textDirection: TextDirection.ltr,
      child: CustomScrollView(
        slivers: [
          MzSliver(
            delegate: data,
            layout: MzGridLayout(
              // ignore: prefer_const_constructors
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: count,
              ),
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(host(2));
    final render = tester.renderObject<RenderMzSliver>(find.byType(MzSliver));
    final before = render.debugFullLayouts;

    await tester.pumpWidget(host(2));
    expect(render.debugFullLayouts, before);

    await tester.pumpWidget(host(3));
    expect(render.debugFullLayouts, before + 1);
  });

  test('a section start spans the row and restarts the grid', () {
    final sink = RecordingSink();
    final total = _twoColumns.computeLayout(
      constraints: sliverConstraints(),
      textDirection: TextDirection.ltr,
      itemCount: 4,
      items: FakeItems(kinds: {1: TestRowKind.section}, extents: {1: 30}),
      sink: sink,
    );
    expect(sink.rects, [
      (0, 0, 200, 40),
      (0, 40, 400, 30),
      (0, 70, 200, 40),
      (200, 70, 200, 40),
    ]);
    expect(total, 110);
  });

  testWidgets('a section start lays out full width at its own extent', (
    tester,
  ) async {
    Widget cell(String id) => SizedBox(key: ValueKey('cell-$id'), height: 40);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: testRows([
                TestRow.item(id: 'a', builder: (_) => cell('a')),
                TestRow.section(
                  id: 's',
                  builder: (_) =>
                      const SizedBox(key: ValueKey('cell-s'), height: 25),
                ),
                TestRow.item(id: 'x', parent: 's', builder: (_) => cell('x')),
                TestRow.item(id: 'y', parent: 's', builder: (_) => cell('y')),
              ]),
              layout: const MzGridLayout(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisExtent: 40,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('cell-a'))).topLeft,
      Offset.zero,
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('cell-s'))),
      const Rect.fromLTWH(0, 40, 800, 25),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('cell-x'))).topLeft,
      const Offset(0, 65),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('cell-y'))).topLeft,
      const Offset(400, 65),
    );
  });

  // The renderer's sink takes a regular grid's places as computed: every
  // item must read as a layout into arrays writes it, after a new cross
  // extent and after full-width items measure, and once written out.
  group('computed regular grid matches the arrays', () {
    const kinds = [TestRowKind.header, TestRowKind.section, TestRowKind.footer];
    for (final seed in fuzzSeeds(60)) {
      test('seed $seed', () {
        final random = math.Random(seed);
        final count = 1 + random.nextInt(300);
        final kindOf = <int, TestRowKind>{
          for (var i = 0; i < count; i++)
            if (random.nextInt(12) == 0) i: kinds[random.nextInt(kinds.length)],
        };
        final current = <int, double>{
          for (final i in kindOf.keys) i: (10 + random.nextInt(60)).toDouble(),
        };
        final space = seed.isEven
            ? denseSpace(
                Float64List(count + 1)
                  ..[random.nextInt(count + 1)] = 13
                  ..[random.nextInt(count + 1)] = 7,
              )
            : null;
        final layout = MzGridLayout(
          gridDelegate: seed % 3 == 0
              ? SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 60.0 + random.nextInt(80),
                  mainAxisSpacing: random.nextInt(3) * 4.0,
                  crossAxisSpacing: random.nextInt(3) * 4.0,
                )
              : SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 1 + random.nextInt(5),
                  mainAxisSpacing: random.nextInt(3) * 4.0,
                  crossAxisSpacing: random.nextInt(3) * 4.0,
                  childAspectRatio: 0.5 + random.nextDouble(),
                ),
          padding: EdgeInsets.fromLTRB(
            random.nextInt(2) * 3.0,
            random.nextInt(2) * 5.0,
            random.nextInt(2) * 7.0,
            random.nextInt(2) * 11.0,
          ),
        );
        FakeItems items() => FakeItems(extents: {...current}, kinds: kindOf);
        // The section space travels with the renderer's store.
        final sink = MzItemExtents()..spaceForLayout = space;
        void expectSame(SliverConstraints constraints) {
          final expected = _gridByItem(
            layout,
            constraints,
            count,
            items(),
            space,
          );
          // The places count a top as rows times the row stride, the
          // reference sums it row by row: the same to rounding.
          expect(sink.totalExtent, closeTo(expected.total, 1e-9));
          for (var i = 0; i < count; i++) {
            expect(
              sink.offsetAt(i),
              closeTo(expected.offsets[i], 1e-9),
              reason: '$i',
            );
            expect(sink.extentAt(i), expected.extents[i], reason: '$i');
            expect(sink.crossOffsetOf(i), expected.crossOffsets[i]);
            expect(sink.crossExtentOf(i), expected.crossExtents[i]);
          }
        }

        for (var frame = 0; frame < 6; frame++) {
          final constraints = sliverConstraints(
            crossAxisExtent: 200.0 + random.nextInt(400),
            crossAxisDirection: random.nextBool()
                ? AxisDirection.left
                : AxisDirection.right,
          );
          sink.totalExtent = layout.computeLayout(
            constraints: constraints,
            textDirection: TextDirection.ltr,
            itemCount: count,
            items: items(),
            sink: sink,
          );
          expect(sink.places, isNotNull);
          expectSame(constraints);
          if (kindOf.isNotEmpty) {
            final keys = kindOf.keys.toList();
            final changes = {
              for (var k = 0; k < 1 + random.nextInt(3); k++)
                keys[random.nextInt(keys.length)]: (10 + random.nextInt(60))
                    .toDouble(),
            };
            sink.applyExtentChangesLazily(changes);
            current.addAll(changes);
            expect(sink.places, isNotNull);
            expectSame(constraints);
          }
          if (frame == 5) {
            // Read in bulk, the arrays are written out.
            final offsets = Float64List.fromList(sink.naturalOffsets);
            expect(sink.places, isNull);
            for (var i = 0; i < count; i++) {
              expect(offsets[i], sink.offsetAt(i));
            }
            expectSame(constraints);
          }
        }
      });
    }
  });

  test('a new cross extent writes no item', () {
    const layout = MzGridLayout(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
      ),
    );
    final sink = MzItemExtents();
    final items = FakeItems(kinds: {0: TestRowKind.header});
    for (final width in [400.0, 380.0, 400.0]) {
      final before = sink.debugOffsetsShifted;
      sink.totalExtent = layout.computeLayout(
        constraints: sliverConstraints(crossAxisExtent: width),
        textDirection: TextDirection.ltr,
        itemCount: 100000,
        items: items,
        sink: sink,
      );
      expect(sink.debugOffsetsShifted, before);
      expect(sink.places, isNotNull);
      final cell = width / 4;
      expect(sink.offsetAt(99999), 40 + 99998 ~/ 4 * cell);
      expect(sink.totalExtent, 40 + 25000 * cell);
    }
  });

  group('any SliverGridDelegate', () {
    test('a quilted grid places items where its layout says', () {
      const layout = MzGridLayout(gridDelegate: _QuiltedDelegate());
      final sink = MzItemExtents();
      // Item 4 is a section start: the pattern restarts after it.
      final items = FakeItems(
        kinds: {4: TestRowKind.section},
        extents: {4: 30},
      );
      sink.totalExtent = layout.computeLayout(
        constraints: sliverConstraints(),
        textDirection: TextDirection.ltr,
        itemCount: 9,
        items: items,
        sink: sink,
      );
      // Not regular tiles: the same computed places, cells from the
      // layout's own geometry.
      expect(sink.places, isNotNull);
      final rects = [
        for (var i = 0; i < 9; i++)
          (
            sink.crossOffsetOf(i),
            sink.offsetAt(i),
            sink.crossExtentOf(i),
            sink.extentAt(i),
          ),
      ];
      expect(rects, [
        (0.0, 0.0, 200.0, 200.0),
        (200.0, 0.0, 200.0, 100.0),
        (200.0, 100.0, 200.0, 100.0),
        (0.0, 200.0, 200.0, 200.0),
        (0.0, 400.0, 400.0, 30.0),
        (0.0, 430.0, 200.0, 200.0),
        (200.0, 430.0, 200.0, 100.0),
        (200.0, 530.0, 200.0, 100.0),
        (0.0, 630.0, 200.0, 200.0),
      ]);
      expect(sink.totalExtent, 830);
    });

    testWidgets('a quilted grid lays its tiles out in a list', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: CustomScrollView(
            slivers: [
              MzSliver(
                delegate: testRows([
                  for (var i = 0; i < 30; i++)
                    TestRow.item(
                      id: 'q$i',
                      builder: (_) => SizedBox(key: ValueKey('q$i')),
                    ),
                ]),
                layout: const MzGridLayout(gridDelegate: _QuiltedDelegate()),
              ),
            ],
          ),
        ),
      );
      // 800 wide: cells of 200; items 0 to 5 are in the 600-high view or
      // its cache.
      for (var i = 0; i < 6; i++) {
        final top = i ~/ 3 * 400.0;
        final expected = switch (i % 3) {
          0 => Rect.fromLTWH(0, top, 400, 400),
          final k => Rect.fromLTWH(400, top + (k - 1) * 200, 400, 200),
        };
        expect(
          tester.getRect(find.byKey(ValueKey('q$i'), skipOffstage: false)),
          expected,
          reason: 'q$i',
        );
      }
      expect(tester.takeException(), isNull);
    });

    test(
      'any tiles take the computed path, a subclass of regular ones too',
      () {
        final items = FakeItems(kinds: {0: TestRowKind.header});
        final regular = MzItemExtents();
        regular.totalExtent = _twoColumns.computeLayout(
          constraints: sliverConstraints(),
          textDirection: TextDirection.ltr,
          itemCount: 5,
          items: items,
          sink: regular,
        );
        expect(regular.places, isNotNull);
        const shifted = MzGridLayout(gridDelegate: _ShiftedTileDelegate());
        final general = MzItemExtents();
        general.totalExtent = shifted.computeLayout(
          constraints: sliverConstraints(),
          textDirection: TextDirection.ltr,
          itemCount: 5,
          items: items,
          sink: general,
        );
        expect(general.places, isNotNull);
        // Header 0 at its estimate, then the subclass's tiles moved 5 down.
        final headerEnd = general.extentAt(0);
        for (var i = 1; i < 5; i++) {
          expect(general.offsetAt(i), regular.offsetAt(i) + 5, reason: '$i');
          expect(general.offsetAt(i), headerEnd + (i - 1) ~/ 2 * 40 + 5);
          expect(general.crossOffsetOf(i), regular.crossOffsetOf(i));
        }
      },
    );

    test('MzGridLayout.toString and itemAt-break preview from start > 0', () {
      expect(
        _twoColumns.toString(),
        allOf(
          contains('MzGridLayout('),
          contains('gridDelegate:'),
          contains('padding:'),
        ),
      );
      // H0, H1, i2, itemAt(1) i3 (section break from H1 -> H0), i4, i5
      final kinds = [
        const MzSliverItemKind.header(level: 0),
        const MzSliverItemKind.header(level: 1),
        MzSliverItemKind.item,
        const MzSliverItemKind.itemAt(1),
        MzSliverItemKind.item,
        MzSliverItemKind.item,
      ];
      final index = MzSliverIndex.compileKinds(
        itemCount: kinds.length,
        kindAt: (i) => kinds[i],
      );
      const padded = MzGridLayout(
        padding: EdgeInsets.symmetric(vertical: 6),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisExtent: 40,
        ),
      );
      final items = _IndexedSource(index);
      final laid = MzItemExtents()
        ..index = index
        ..spaceForLayout = MzSectionSpace.fromGaps({3: 10});
      laid.totalExtent = padded.computeLayout(
        constraints: sliverConstraints(),
        textDirection: TextDirection.ltr,
        itemCount: kinds.length,
        items: items,
        sink: laid,
      );
      final preview = MzItemExtents();
      padded.layoutReorderPreview(
        constraints: sliverConstraints(),
        textDirection: TextDirection.ltr,
        count: kinds.length,
        items: items,
        sink: preview,
        start: 4,
        laidOut: laid,
      );
      // `from` stops at the non-boundary section break (index 3) and matches
      // laid-out offsets for items 3..5.
      for (var i = 3; i < kinds.length; i++) {
        expect(preview.offsetAt(i), closeTo(laid.offsetAt(i), 1e-6));
      }
    });
  });
}

class _IndexedSource extends MzItemExtentSource {
  const _IndexedSource(this.index);
  final MzSliverIndex index;
  @override
  double extentOf(int i) => 30;
  @override
  MzSliverItemKind kindOf(int i) => index.kindAt(i);
}
