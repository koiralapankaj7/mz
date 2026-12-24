import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';

import '../support/fuzz_seeds.dart';
import '../support/item_moves.dart';
import '../support/layout_harness.dart';
import '../support/test_rows.dart';

/// Reference placement: shortest column first, ties to the lowest column.
List<Rect> _expectedColumns(List<double> heights, int columns, double width) {
  final bottoms = List<double>.filled(columns, 0);
  final columnWidth = width / columns;
  return [
    for (final h in heights)
      () {
        var c = 0;
        for (var k = 1; k < columns; k++) {
          if (bottoms[k] < bottoms[c]) c = k;
        }
        final rect = Rect.fromLTWH(c * columnWidth, bottoms[c], columnWidth, h);
        bottoms[c] += h;
        return rect;
      }(),
  ];
}

// A test probe: the count is the one mutable field.
// ignore: must_be_immutable
class _CountingMasonryDelegate
    extends MzMasonryGridDelegateWithMaxCrossAxisExtent {
  _CountingMasonryDelegate() : super(maxCrossAxisExtent: 200);

  int calls = 0;

  @override
  int getCrossAxisCount(SliverConstraints constraints, double spacing) {
    calls++;
    return super.getCrossAxisCount(constraints, spacing);
  }
}

RecordingSink _layout(
  MzSliverLayout layout,
  int itemCount,
  FakeItems items, {
  SliverConstraints? constraints,
}) {
  final sink = RecordingSink();
  sink.totalExtent = layout.computeLayout(
    constraints: constraints ?? sliverConstraints(),
    textDirection: TextDirection.ltr,
    itemCount: itemCount,
    items: items,
    sink: sink,
  );
  return sink;
}

/// [_layout], or with section [space] (which travels with the renderer's
/// store) into an [MzItemExtents] holding it: a full layout places every
/// item.
MzItemLayoutSink _layoutSpaced(
  MzSliverLayout layout,
  int itemCount,
  FakeItems items, {
  required SliverConstraints constraints,
  required MzSectionSpace? space,
}) {
  if (space == null) {
    return _layout(layout, itemCount, items, constraints: constraints);
  }
  final sink = MzItemExtents()..spaceForLayout = space;
  sink.totalExtent = layout.computeLayout(
    constraints: constraints,
    textDirection: TextDirection.ltr,
    itemCount: itemCount,
    items: items,
    sink: sink,
  );
  return sink;
}

void main() {
  test('asserts a non-positive estimated extent', () {
    expect(
      () => MzMasonryLayout(
        gridDelegate: const MzMasonryGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
        ),
        estimatedItemExtent: 0,
      ),
      throwsAssertionError,
    );
  });

  test('asserts non-finite spacings and estimated extent', () {
    for (final value in [double.infinity, double.nan]) {
      expect(
        () => MzMasonryLayout(
          gridDelegate: const MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
          ),
          mainAxisSpacing: value,
        ),
        throwsAssertionError,
      );
      expect(
        () => MzMasonryLayout(
          gridDelegate: const MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
          ),
          crossAxisSpacing: value,
        ),
        throwsAssertionError,
      );
      expect(
        () => MzMasonryLayout(
          gridDelegate: const MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
          ),
          estimatedItemExtent: value,
        ),
        throwsAssertionError,
      );
    }
  });

  test('a section start spans the row and restarts the columns', () {
    final sink = _layout(
      const MzMasonryLayout(
        gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
        ),
      ),
      4,
      FakeItems(kinds: {1: TestRowKind.section}, extents: {1: 30}),
    );
    expect(sink.rects, [
      (0, 0, 200, 40),
      (0, 40, 400, 30),
      (0, 70, 200, 40),
      (200, 70, 200, 40),
    ]);
    expect(sink.totalExtent, 110);
  });

  test('a zero extent stays zero', () {
    const layout = MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 1,
      ),
    );
    expect(layout.estimatedItemExtent, 100);
    final sink = _layout(layout, 3, FakeItems(extents: {1: 0}));
    expect(sink.naturalOffsets, [0, 40, 40]);
    expect(sink.extents, [40, 0, 40]);
    expect(sink.totalExtent, 80);
  });

  testWidgets('items measured at zero drop the estimate', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: testRows([
                for (var i = 0; i < 400; i++)
                  TestRow.item(
                    id: '$i',
                    builder: (_) => const SizedBox(height: 0),
                  ),
              ]),
              layout: const MzMasonryLayout(
                gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 1,
                ),
                estimatedItemExtent: 50,
              ),
            ),
          ],
        ),
      ),
    );
    // Every built item measured zero, so the running average is zero and
    // the zero-height items do not keep a phantom estimate.
    final sliver = tester.renderObject<RenderSliver>(
      find.byType(MzSliver, skipOffstage: false),
    );
    expect(sliver.geometry!.scrollExtent, 0);
  });

  group('applyExtentChanges matches a full layout', () {
    const kinds = [TestRowKind.header, TestRowKind.section, TestRowKind.footer];
    for (final seed in fuzzSeeds(60)) {
      test('seed $seed', () {
        final random = math.Random(seed);
        final count = 1 + random.nextInt(80);
        final kindOf = <int, TestRowKind>{
          for (var i = 0; i < count; i++)
            if (random.nextInt(6) == 0) i: kinds[random.nextInt(kinds.length)],
        };
        double extent() =>
            random.nextInt(4) == 0 ? 0 : (10 + random.nextInt(90)).toDouble();
        final before = {for (var i = 0; i < count; i++) i: extent()};
        final spaced = seed.isEven;
        final space = spaced
            ? denseSpace(
                Float64List(count + 1)..[random.nextInt(count + 1)] = 13,
              )
            : null;
        final layout = MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 1 + random.nextInt(4),
          ),
          mainAxisSpacing: random.nextInt(3) * 4.0,
          crossAxisSpacing: random.nextInt(3) * 4.0,
          padding: EdgeInsets.fromLTRB(
            random.nextInt(2) * 3.0,
            random.nextInt(2) * 5.0,
            random.nextInt(2) * 7.0,
            random.nextInt(2) * 11.0,
          ),
        );
        final constraints = sliverConstraints(
          crossAxisDirection: seed % 3 == 0
              ? AxisDirection.left
              : AxisDirection.right,
          crossAxisExtent: seed % 7 == 0 ? 0 : 400,
        );
        FakeItems items(Map<int, double> extents) =>
            FakeItems(extents: extents, kinds: kindOf);

        final sink = _layoutSpaced(
          layout,
          count,
          items(before),
          constraints: constraints,
          space: space,
        );
        if (sink is MzItemExtents) sink.resetRows(count);
        final changes = {
          for (var k = 0; k < 1 + random.nextInt(4); k++)
            random.nextInt(count): extent(),
        };
        layout.applyExtentChanges(
          extents: changes,
          constraints: constraints,
          textDirection: TextDirection.ltr,
          itemCount: count,
          // The source reads the new extents, as the renderer's does.
          items: items({...before, ...changes}),
          sink: sink,
        );

        // No item measured: every item re-flows to the column that ends
        // first, as a full layout places it.
        final expected = _layoutSpaced(
          layout,
          count,
          items({...before, ...changes}),
          constraints: constraints,
          space: space,
        );
        expect(snapshotOf(sink), orderedEquals(snapshotOf(expected)));
      });
    }
  });

  group('an item measured above kept rows', () {
    // Three columns of items at an estimate of 80; the rows from 9 on kept.
    List<double> offsetsAfter(int item, double extent) {
      final layout = MzMasonryLayout.count(
        crossAxisCount: 3,
        estimatedItemExtent: 80,
      );
      final measured = <int, double>{};
      final items = FakeItems(extents: measured, defaultExtent: 80);
      final sink = MzItemExtents();
      sink
        ..totalExtent = layout.computeLayout(
          constraints: sliverConstraints(),
          textDirection: TextDirection.ltr,
          itemCount: 30,
          items: items,
          sink: sink,
        )
        ..resetRows(30);
      for (var i = 9; i < 15; i++) {
        sink
          ..record(i, 80)
          ..keptRows.add(i);
      }
      measured[item] = extent;
      sink.record(item, extent);
      layout.applyExtentChanges(
        extents: measured,
        constraints: sliverConstraints(),
        textDirection: TextDirection.ltr,
        itemCount: 30,
        items: items,
        sink: sink,
      );
      return [for (var i = 0; i < 15; i++) sink.offsetAt(i)];
    }

    test('grows up in its column, above the item before it', () {
      expect(offsetsAfter(8, 100), [
        for (final row in [0, 80]) ...[row, row, row],
        // The estimate above it gives the 20 px.
        ...[160, 160, 140],
        for (final row in [240, 320]) ...[row, row, row],
      ]);
    });

    test('moves every column alike where its run starts', () {
      expect(offsetsAfter(2, 100), [
        ...[0, 0, 0],
        for (final row in [100, 180, 260, 340]) ...[row, row, row],
      ]);
    });

    test('takes all but a pixel of an estimate', () {
      expect(offsetsAfter(5, 80 + 79), [
        ...[0, 0, 0],
        ...[80, 80, 1],
        for (final row in [160, 240, 320]) ...[row, row, row],
      ]);
      expect(offsetsAfter(5, 80 + 80), [
        ...[0, 0, 0],
        // The estimates of the other columns grow by the pixel left.
        ...[80, 80, 1],
        for (final row in [161, 241, 321]) ...[row, row, row],
      ]);
    });
  });

  // What the renderer measures as the view moves: rows above the rows the
  // previous layout laid out ([MzItemExtents.keptRows]) and rows below
  // them. The kept rows keep their columns, and their places while the
  // estimates above them in their run make room in every column: each can give
  // all but a pixel. Each column's items follow one another without a gap.
  group('kept rows keep their columns, and their places while there is room '
      'above', () {
    for (final seed in fuzzSeeds(60)) {
      test('seed $seed', () {
        final random = math.Random(seed);
        final count = 200 + random.nextInt(200);
        final kindOf = <int, TestRowKind>{
          for (var i = 0; i < count; i++)
            if (random.nextInt(25) == 0) i: TestRowKind.section,
        };
        final layout = MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 1 + random.nextInt(4),
          ),
          mainAxisSpacing: random.nextInt(3) * 4.0,
          estimatedItemExtent: 80,
        );
        final measured = <int, double>{};
        final items = FakeItems(
          extents: measured,
          kinds: kindOf,
          defaultExtent: 80,
        );
        final sink = MzItemExtents();
        sink
          ..totalExtent = layout.computeLayout(
            constraints: sliverConstraints(),
            textDirection: TextDirection.ltr,
            itemCount: count,
            items: items,
            sink: sink,
          )
          ..resetRows(count);
        // The view: items [first, last) laid out and kept.
        final first = 100 + random.nextInt(40);
        final last = first + 10 + random.nextInt(20);
        for (var i = first; i < last; i++) {
          sink
            ..record(i, 80)
            ..keptRows.add(i);
        }
        final old = snapshotOf(sink);
        double extent() => (20 + random.nextInt(160)).toDouble();
        final changes = {
          for (var k = 0; k < 1 + random.nextInt(6); k++)
            first - 1 - random.nextInt(8): extent(),
          for (var k = 0; k < random.nextInt(6); k++)
            last + random.nextInt(8): extent(),
        }..forEach(sink.record);
        measured.addAll(changes);
        layout.applyExtentChanges(
          extents: changes,
          constraints: sliverConstraints(),
          textDirection: TextDirection.ltr,
          itemCount: count,
          items: items,
          sink: sink,
        );
        final now = snapshotOf(sink);
        double column(List<double> places, int i) => places[2 * count + i];
        final moves = <double>{};
        for (var i = first; i < last; i++) {
          expect(column(now, i), column(old, i), reason: 'column of $i');
        }
        var start = first;
        while (start > 0 && !kindOf.containsKey(start - 1)) {
          start--;
        }
        // What the estimates above those that changed in the run of the first
        // kept row can still give, by column.
        final above = changes.keys.where(
          (j) => j >= start && j < first && changes[j] != old[count + j],
        );
        final lowest = above.fold(start, math.max);
        final room = <double, double>{};
        for (var i = start; i < last && !kindOf.containsKey(i); i++) {
          final own = room[column(now, i)] ?? 0;
          if (i >= first) moves.add((now[i] - old[i]).roundToDouble());
          final gives = i < lowest && sink.estimatedAt(i);
          room[column(now, i)] = gives ? own + now[count + i] - 1 : own;
          if (gives) expect(now[count + i], greaterThan(1 - 1e-9));
        }
        final inRun = changes.keys.every((j) => j >= start);
        if (moves.length > 1 || inRun && moves.any((move) => move != 0)) {
          expect(room.values, contains(closeTo(0, 1e-6)), reason: '$moves');
        }
        for (final MapEntry(key: j, value: extent) in changes.entries) {
          expect(now[count + j], extent);
        }
        // Items of one column follow one another from the start of their run.
        final ends = <double, double>{};
        var runStart = 0.0;
        var end = 0.0;
        for (var i = 0; i < count; i++) {
          final bottom = now[i] + now[count + i];
          if (kindOf.containsKey(i)) {
            expect(now[i], closeTo(end, 1e-6), reason: 'header $i');
            ends.clear();
            runStart = end = bottom;
            continue;
          }
          final top = ends[column(now, i)] ?? runStart;
          expect(now[i], closeTo(top, 1e-6), reason: 'item $i');
          ends[column(now, i)] = bottom + layout.mainAxisSpacing;
          end = math.max(end, bottom);
        }
      });
    }
  });

  // The renderer's sink places the items past the view only when they are
  // read: frame after frame of measurements must still give the items read
  // the places a full layout gives them, and the full layout once all are.
  group('deferred placement matches a full layout', () {
    for (final seed in fuzzSeeds(60)) {
      test('seed $seed', () {
        final random = math.Random(seed);
        final indexed = seed % 4 < 2;
        // An index takes no footer after a header that scrolls.
        final kinds = [
          TestRowKind.header,
          if (!indexed) TestRowKind.section,
          TestRowKind.footer,
        ];
        final count = 1 + random.nextInt(400);
        final kindOf = <int, TestRowKind>{
          for (var i = 0; i < count; i++)
            if (random.nextInt(40) == 0) i: kinds[random.nextInt(kinds.length)],
        };
        double extent() =>
            random.nextInt(8) == 0 ? 0 : (10 + random.nextInt(90)).toDouble();
        final current = {for (var i = 0; i < count; i++) i: 50.0};
        final space = seed.isEven
            ? denseSpace(
                Float64List(count + 1)..[random.nextInt(count + 1)] = 13,
              )
            : null;
        final layout = MzMasonryLayout(
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 1 + random.nextInt(4),
          ),
          mainAxisSpacing: random.nextInt(3) * 4.0,
          crossAxisSpacing: random.nextInt(3) * 4.0,
          padding: EdgeInsets.fromLTRB(
            random.nextInt(2) * 3.0,
            random.nextInt(2) * 5.0,
            random.nextInt(2) * 7.0,
            random.nextInt(2) * 11.0,
          ),
        );
        final constraints = sliverConstraints(
          crossAxisDirection: seed % 3 == 0
              ? AxisDirection.left
              : AxisDirection.right,
        );
        // Live, as the renderer is: a deferred placement reads it later.
        FakeItems items() => FakeItems(extents: current, kinds: kindOf);
        // With an index, as the renderer has one, the items are placed a run
        // of columns at a time, and those not measured are left for later;
        // the expected layout has none and places them one by one.
        final sink = MzItemExtents()
          ..spaceForLayout = space
          ..index = indexed
              ? testIndex(itemCount: count, kindAt: items().kindOf)
              : null;
        void layOut() {
          sink
            ..dropShift()
            ..totalExtent = layout.computeLayout(
              constraints: constraints,
              textDirection: TextDirection.ltr,
              itemCount: count,
              items: items(),
              sink: sink,
            );
        }

        sink.resetRows(count);
        layOut();
        void expectPlaced(MzItemLayoutSink expected, int upTo) {
          for (var i = 0; i < upTo; i++) {
            expect(
              sink.offsetStore[i],
              expected.naturalOffsets[i],
              reason: '$i',
            );
            expect(sink.crossOffsets[i], expected.crossOffsets[i]);
            expect(sink.extents[i], expected.extents[i]);
          }
        }

        // Rows measure as a view moves down the list, sometimes back up.
        var view = 0;
        for (var frame = 0; frame < 12; frame++) {
          view = (view + random.nextInt(count ~/ 4 + 1) - count ~/ 16).clamp(
            0,
            count - 1,
          );
          final changes = {
            for (var k = 0; k < 1 + random.nextInt(6); k++)
              (view + random.nextInt(8)).clamp(0, count - 1): extent(),
          };
          // The source reads the new extents, as the renderer's does.
          current.addAll(changes);
          changes.forEach(sink.record);
          layout.applyExtentChanges(
            extents: changes,
            constraints: constraints,
            textDirection: TextDirection.ltr,
            itemCount: count,
            items: items(),
            sink: sink,
          );
          final expected = _layoutSpaced(
            layout,
            count,
            items(),
            constraints: constraints,
            space: space,
          );
          expectPlaced(expected, sink.placedBefore);
          // A read past the placed items places them.
          final probe = random.nextInt(count);
          expect(sink.offsetAt(probe), expected.naturalOffsets[probe]);
          expect(sink.crossOffsetOf(probe), expected.crossOffsets[probe]);
          expectPlaced(expected, sink.placedBefore);
        }
        final expected = _layoutSpaced(
          layout,
          count,
          items(),
          constraints: constraints,
          space: space,
        );
        sink.naturalOffsets;
        expect(sink.deferred, isNull);
        expectPlaced(expected, count);
        expect(sink.totalExtent, expected.totalExtent);
      });
    }
  });

  test('reading deferred items one by one places each once, at most twice '
      'as far as read', () {
    // A placement left deferred places, per read, at least as many items
    // as it placed since it started, as a growable list doubles.
    const layout = MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
      ),
    );
    const count = 100000;
    final sink = MzItemExtents();
    final items = FakeItems(defaultExtent: 80);
    final constraints = sliverConstraints();
    sink.totalExtent = layout.computeLayout(
      constraints: constraints,
      textDirection: TextDirection.ltr,
      itemCount: count,
      items: items,
      sink: sink,
    );
    // A measurement in view defers the items after it.
    layout.applyExtentChanges(
      extents: {10: 61.0},
      constraints: constraints,
      textDirection: TextDirection.ltr,
      itemCount: count,
      items: items,
      sink: sink,
    );
    final start = sink.placedBefore;
    expect(sink.deferred, isNotNull);
    expect(start, lessThan(count));
    final moved = sink.debugOffsetsShifted;
    for (var i = start; i < start + 5000; i++) {
      sink.offsetAt(i);
      final placed = sink.placedBefore - start;
      expect(placed, greaterThan(i - start));
      expect(placed, lessThanOrEqualTo(2 * (i - start + 1)));
    }
    // Each placed once.
    expect(sink.debugOffsetsShifted - moved, sink.placedBefore - start);
  });

  test('a measuring frame places the items up to the view only', () {
    const layout = MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
      ),
    );
    const count = 100000;
    final sink = MzItemExtents();
    final items = FakeItems(defaultExtent: 80);
    final constraints = sliverConstraints();
    sink.totalExtent = layout.computeLayout(
      constraints: constraints,
      textDirection: TextDirection.ltr,
      itemCount: count,
      items: items,
      sink: sink,
    );
    var first = 30;
    for (var frame = 0; frame < 50; frame++) {
      final scrollOffset = sink.offsetAt(first) - 300;
      final moved = sink.debugOffsetsShifted;
      layout.applyExtentChanges(
        extents: {for (var i = first; i < first + 3; i++) i: 60.0 + i % 5 * 13},
        constraints: constraints,
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: items,
        sink: sink,
      );
      final firstShown = sink.firstIntersecting(
        scrollOffset,
        count,
        monotonic: false,
      );
      final lastShown = sink.lastIntersecting(scrollOffset + 1000, count);
      expect(firstShown, lessThanOrEqualTo(first));
      expect(lastShown, greaterThan(first));
      // The view's items and a chunk past them, not the 100000.
      expect(sink.debugOffsetsShifted - moved, lessThan(200));
      first += 3;
    }
    expect(sink.placedBefore, lessThan(1000));
  });

  test('applyExtentChanges leaves the items before the change alone', () {
    const layout = MzMasonryLayout(
      gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
      ),
    );
    final items = FakeItems(
      kinds: {100: TestRowKind.header, 200: TestRowKind.header},
    );
    final sink = _layout(layout, 300, items);
    final reads = items.kindReads.length;
    layout.applyExtentChanges(
      extents: {150: 90},
      constraints: sliverConstraints(),
      textDirection: TextDirection.ltr,
      itemCount: 300,
      items: items,
      sink: sink,
    );
    // Kinds are read from the changed run on only.
    expect(items.kindReads.skip(reads).every((i) => i >= 99), isTrue);
  });

  group('masonry grid delegates and toString', () {
    double tileHeight(int i) => 40.0 + (i * 37) % 90;
    Widget delegateHost({
      required double width,
      required MzMasonryGridDelegate gridDelegate,
      int count = 60,
      bool declare = false,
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
              MzSliver(
                delegate: testIndexed(
                  itemCount: count,
                  idAt: (i) => 't$i',
                  extentAt: declare ? tileHeight : null,
                  dataVersion: (count, declare),
                  itemBuilder: (_, i) =>
                      SizedBox(height: tileHeight(i), child: Text('t$i')),
                ),
                layout: MzMasonryLayout(gridDelegate: gridDelegate),
              ),
            ],
          ),
        ),
      ),
    );

    Rect tileRect(WidgetTester tester, int i) => tester.getRect(
      find
          .ancestor(of: find.text('t$i'), matching: find.byType(SizedBox))
          .first,
    );

    test(
      'count, extent, fixed/max delegates, shouldRelayout, and toString',
      () {
        final count = MzMasonryLayout.count(
          crossAxisCount: 3,
          mainAxisSpacing: 4,
          crossAxisSpacing: 6,
          estimatedItemExtent: 50,
          padding: const EdgeInsets.all(2),
        );
        expect(
          count.gridDelegate,
          isA<MzMasonryGridDelegateWithFixedCrossAxisCount>(),
        );
        expect(count.gridDelegate.getCrossAxisCount(sliverConstraints(), 6), 3);
        expect(count.gridDelegate.toString(), contains('crossAxisCount: 3'));
        expect(
          count.toString(),
          allOf(
            contains('MzMasonryLayout('),
            contains('mainAxisSpacing: 4.0'),
            contains('crossAxisSpacing: 6.0'),
          ),
        );
        expect(
          (
            count.mainAxisSpacing,
            count.crossAxisSpacing,
            count.estimatedItemExtent,
          ),
          (4, 6, 50),
        );
        expect(count.padding, const EdgeInsets.all(2));
        final extent = MzMasonryLayout.extent(maxCrossAxisExtent: 200);
        expect(
          (extent.gridDelegate as MzMasonryGridDelegateWithMaxCrossAxisExtent)
              .maxCrossAxisExtent,
          200,
        );
        expect(
          extent.gridDelegate.toString(),
          contains('maxCrossAxisExtent: 200.0'),
        );
        expect(extent.padding, EdgeInsets.zero);
        expect(
          () => MzMasonryGridDelegateWithFixedCrossAxisCount(crossAxisCount: 0),
          throwsAssertionError,
        );
        expect(
          () => MzMasonryGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 0,
          ),
          throwsAssertionError,
        );

        final random = math.Random(7);
        for (var k = 0; k < 500; k++) {
          final width = random.nextInt(1600).toDouble() + random.nextDouble();
          final max = 20.0 + random.nextInt(300);
          final spacing = random.nextInt(4) * 6.0;
          final constraints = sliverConstraints(crossAxisExtent: width);
          final flutter = SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: max,
            crossAxisSpacing: spacing,
          ).getLayout(constraints) as SliverGridRegularTileLayout;
          expect(
            MzMasonryGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: max)
                .getCrossAxisCount(constraints, spacing),
            flutter.crossAxisCount,
            reason: 'width $width, max $max, spacing $spacing',
          );
        }
        expect(
          const MzMasonryGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 100,
          ).getCrossAxisCount(sliverConstraints(crossAxisExtent: 0), 0),
          1,
        );

        MzMasonryLayout fixed(int c) => MzMasonryLayout(
          // ignore: prefer_const_constructors
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: c,
          ),
        );
        MzMasonryLayout widest(double max) => MzMasonryLayout(
          // ignore: prefer_const_constructors
          gridDelegate: MzMasonryGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: max,
          ),
        );
        expect(fixed(2).shouldRelayout(fixed(2)), isFalse);
        expect(fixed(3).shouldRelayout(fixed(2)), isTrue);
        expect(widest(200).shouldRelayout(widest(200)), isFalse);
        expect(widest(150).shouldRelayout(widest(200)), isTrue);
        expect(widest(200).shouldRelayout(fixed(2)), isTrue);
      },
    );

    testWidgets('width change reflows columns, including while scrolled', (
      tester,
    ) async {
      const delegate = MzMasonryGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
      );
      final heights = [for (var i = 0; i < 60; i++) tileHeight(i)];
      void expectColumns(double width, int columns) {
        final expected = _expectedColumns(heights, columns, width);
        for (var i = 0; i < heights.length; i++) {
          if (expected[i].top >= 600) continue;
          expect(tileRect(tester, i), expected[i], reason: '$width: t$i');
        }
      }

      for (final (width, cols) in [
        (800.0, 4),
        (700.0, 4),
        (500.0, 3),
        (200.0, 1),
        (800.0, 4),
      ]) {
        await tester.pumpWidget(
          delegateHost(width: width, gridDelegate: delegate),
        );
        await tester.pump();
        expectColumns(width, cols);
      }

      const count = 2000;
      final scrolledHeights = [for (var i = 0; i < count; i++) tileHeight(i)];
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Future<void> pumpAt(double width) async {
        await tester.pumpWidget(
          delegateHost(
            width: width,
            gridDelegate: delegate,
            count: count,
            declare: true,
            controller: controller,
          ),
        );
        await tester.pump();
      }

      void expectVisible(double width, int columns) {
        final top = controller.offset;
        final expected = _expectedColumns(scrolledHeights, columns, width);
        var seen = 0;
        for (var i = 0; i < count; i++) {
          final rect = expected[i];
          if (rect.bottom <= top || rect.top >= top + 600) continue;
          expect(
            tileRect(tester, i),
            rect.translate(0, -top),
            reason: '$width: t$i',
          );
          seen++;
        }
        expect(seen, greaterThan(columns));
      }

      await pumpAt(800);
      controller.jumpTo(20000);
      await tester.pump();
      expectVisible(800, 4);
      await pumpAt(500);
      expectVisible(500, 3);
      controller.jumpTo(30000);
      await tester.pump();
      expectVisible(500, 3);
      await pumpAt(800);
      expectVisible(800, 4);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'equal non-const delegate keeps layout; count asked once/pass',
      (tester) async {
        Widget fixedHost(int count) => delegateHost(
          width: 800,
          // ignore: prefer_const_constructors
          gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: count,
          ),
        );
        await tester.pumpWidget(fixedHost(3));
        await tester.pump();
        final render = tester.renderObject<RenderMzSliver>(
          find.byType(MzSliver),
        );
        final before = render.debugFullLayouts;
        await tester.pumpWidget(fixedHost(3));
        expect(render.debugFullLayouts, before);
        await tester.pumpWidget(fixedHost(2));
        expect(render.debugFullLayouts, before + 1);

        final counting = _CountingMasonryDelegate();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          delegateHost(
            width: 800,
            gridDelegate: counting,
            count: 20000,
            controller: controller,
          ),
        );
        await tester.pump();
        expect(counting.calls, lessThanOrEqualTo(4));
        for (var frame = 0; frame < 20; frame++) {
          final prior = counting.calls;
          controller.jumpTo(controller.offset + 500);
          await tester.pump();
          expect(
            counting.calls - prior,
            lessThanOrEqualTo(4),
            reason: '$frame',
          );
        }
      },
    );
  });

  group('masonry right-to-left and reorder drop', () {
    const rtlWidth = 800.0;
    const rtlCols = 3;
    double rtlHeight(String id) =>
        60.0 + (int.parse(id.substring(1)) * 37) % 90;

    Widget rtlHost(
      List<String> ids, {
      bool declared = false,
      EdgeInsets padding = EdgeInsets.zero,
      double crossAxisSpacing = 0,
      MzReorderConfig? reorder,
    }) => MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: CustomScrollView(
          slivers: [
            MzSliver(
              delegate: testIndexed(
                itemCount: ids.length,
                idAt: (i) => ids[i],
                extentAt: declared ? (i) => rtlHeight(ids[i]) : null,
                dataVersion: ids.join(),
                itemBuilder: (_, i) =>
                    SizedBox(height: rtlHeight(ids[i]), child: Text(ids[i])),
              ),
              layout: MzMasonryLayout(
                gridDelegate:
                    const MzMasonryGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: rtlCols,
                    ),
                crossAxisSpacing: crossAxisSpacing,
                padding: padding,
              ),
              reorder: reorder,
            ),
          ],
        ),
      ),
    );

    Map<String, Rect> rtlFlow(List<String> ids) {
      final bottoms = List<double>.filled(rtlCols, 0);
      const colW = rtlWidth / rtlCols;
      return {
        for (final id in ids)
          id: () {
            var c = 0;
            for (var k = 1; k < rtlCols; k++) {
              if (bottoms[k] < bottoms[c]) c = k;
            }
            final rect = Rect.fromLTWH(
              rtlWidth - (c + 1) * colW,
              bottoms[c],
              colW,
              rtlHeight(id),
            );
            bottoms[c] += rtlHeight(id);
            return rect;
          }(),
      };
    }

    final ids = [for (var i = 0; i < 12; i++) 't$i'];

    for (final declared in [true, false]) {
      testWidgets('RTL fills columns from the right (declared: $declared)', (
        tester,
      ) async {
        await tester.pumpWidget(
          rtlHost(
            ids,
            declared: declared,
            crossAxisSpacing: 10,
            padding: const EdgeInsets.only(left: 4, right: 8),
          ),
        );
        await tester.pumpAndSettle();
        const colW = (rtlWidth - 12 - 2 * 10) / rtlCols;
        double left(String id) => tester.getTopLeft(find.text(id)).dx;
        expect(left('t0'), closeTo(rtlWidth - 8 - colW, 0.01));
        expect(left('t1'), closeTo(rtlWidth - 8 - 2 * colW - 10, 0.01));
        expect(left('t2'), closeTo(4, 0.01));
      });
    }

    testWidgets('RTL drop leaves every tile where it was shown', (
      tester,
    ) async {
      final order = [...ids];
      late StateSetter setState;
      final config = MzReorderConfig(
        onReorder: itemMoves(
          (from, to) => setState(() {
            final id = order.removeAt(from);
            order.insert(to, id);
          }),
        ),
      );
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, set) {
            setState = set;
            return rtlHost([...order], declared: true, reorder: config);
          },
        ),
      );
      final natural = rtlFlow(order);
      for (final id in ids) {
        expect(
          tester.getRect(find.text(id)),
          rectMoreOrLessEquals(natural[id]!),
          reason: id,
        );
      }
      final gesture = await tester.startGesture(natural['t9']!.center);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(natural['t2']!.center);
      await tester.pump();
      await tester.pumpAndSettle();
      final shown = {
        for (final id in ids)
          if (id != 't9') id: tester.getRect(find.text(id)),
      };
      await gesture.up();
      await tester.pumpAndSettle();

      final expected = rtlFlow(order);
      expect(order.indexOf('t9'), 2);
      for (final id in ids) {
        expect(
          tester.getRect(find.text(id)),
          rectMoreOrLessEquals(expected[id]!),
          reason: id,
        );
        if (id != 't9') {
          expect(tester.getRect(find.text(id)), shown[id], reason: id);
        }
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('masonry widget placement, headers, far scroll, and drag', () {
    Widget masonryWidget(
      int count,
      double Function(int) heightOf, {
      bool declare = true,
      ScrollController? controller,
      TestRowKind Function(int)? kindAt,
      String? Function(int)? sectionAt,
    }) => MaterialApp(
      home: CustomScrollView(
        controller: controller,
        slivers: [
          MzSliver(
            delegate: testIndexed(
              itemCount: count,
              idAt: (i) => 's$i',
              kindAt: kindAt,
              sectionIdAt: sectionAt,
              extentAt: declare ? heightOf : null,
              itemBuilder: (_, i) =>
                  SizedBox(height: heightOf(i), child: Text('s$i')),
            ),
            layout: const MzMasonryLayout(
              gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
              ),
            ),
          ),
        ],
      ),
    );

    Rect cellRect(WidgetTester tester, int i) => tester.getRect(
      find
          .ancestor(of: find.text('s$i'), matching: find.byType(SizedBox))
          .first,
    );

    testWidgets('shortest column, measured reflow, and header restart', (
      tester,
    ) async {
      const heights = <double>[100, 50, 50, 100, 30];
      await tester.pumpWidget(masonryWidget(heights.length, (i) => heights[i]));
      final expected = _expectedColumns(heights, 2, 800);
      for (var i = 0; i < heights.length; i++) {
        expect(cellRect(tester, i), expected[i], reason: 's$i');
      }
      await tester.pumpWidget(const SizedBox());

      const measured = <double>[100, 50, 50, 100, 30, 70, 20];
      await tester.pumpWidget(
        masonryWidget(measured.length, (i) => measured[i], declare: false),
      );
      await tester.pump();
      final expectedMeasured = _expectedColumns(measured, 2, 800);
      for (var i = 0; i < measured.length; i++) {
        expect(cellRect(tester, i), expectedMeasured[i], reason: 's$i');
      }
      await tester.pumpWidget(const SizedBox());

      const withHeader = <double>[100, 50, 40, 60, 60];
      await tester.pumpWidget(
        masonryWidget(
          withHeader.length,
          (i) => withHeader[i],
          kindAt: (i) => i == 2 ? TestRowKind.header : TestRowKind.item,
          sectionAt: (i) => i > 2 ? 's2' : null,
        ),
      );
      expect(cellRect(tester, 2), const Rect.fromLTWH(0, 100, 800, 40));
      expect(cellRect(tester, 3), const Rect.fromLTWH(0, 140, 400, 60));
      expect(cellRect(tester, 4), const Rect.fromLTWH(400, 140, 400, 60));
    });

    testWidgets('far scroll and tall early tile visibility', (tester) async {
      double heightOf(int i) => 40.0 + (i * 37) % 120;
      const count = 1000;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        masonryWidget(count, heightOf, controller: controller),
      );
      final expected = _expectedColumns(
        [for (var i = 0; i < count; i++) heightOf(i)],
        2,
        800,
      );
      for (final offset in [20000.0, 35123.0, 5000.0]) {
        controller.jumpTo(offset);
        await tester.pump();
        for (var i = 0; i < count; i++) {
          final rect = expected[i].shift(Offset(0, -offset));
          if (rect.bottom <= 0 || rect.top >= 600) continue;
          expect(find.text('s$i'), findsOneWidget, reason: 's$i at $offset');
          expect(cellRect(tester, i), rect, reason: 's$i at $offset');
        }
      }

      final tallController = ScrollController();
      addTearDown(tallController.dispose);
      await tester.pumpWidget(
        masonryWidget(
          800,
          (i) => i == 0 ? 30000 : 50,
          controller: tallController,
        ),
      );
      tallController.jumpTo(20000);
      await tester.pump();
      expect(find.text('s0'), findsOneWidget);
      expect(cellRect(tester, 0).top, -20000);
      expect(find.text('s401'), findsOneWidget);
    });

    double farHeight(int i) => 20.0 + (i * 7919) % 100;
    for (final (name, header, declared) in [
      ('measured items', false, false),
      ('measured items with headers', true, false),
      ('measured and declared items', false, true),
    ]) {
      for (final up in [true, false]) {
        testWidgets('after far jump, drag moves tiles ($name, up=$up)', (
          tester,
        ) async {
          final c = ScrollController();
          addTearDown(c.dispose);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: CustomScrollView(
                  controller: c,
                  slivers: [
                    MzSliver(
                      layout: const MzMasonryLayout(
                        gridDelegate:
                            MzMasonryGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                            ),
                      ),
                      delegate: MzSliverChildBuilderDelegate(
                        childCount: 20000,
                        itemKindBuilder: header
                            ? (i) => i % 400 == 0
                                  ? const MzSliverItemKind.header(level: 0)
                                  : MzSliverItemKind.item
                            : null,
                        itemExtentBuilder: declared
                            ? (i) => i % 3 == 0 ? farHeight(i) : null
                            : null,
                        builder: (_, i) => SizedBox(
                          height: header && i % 400 == 0 ? 40 : farHeight(i),
                          child: Text('$i'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          c.jumpTo(300000);
          await tester.pumpAndSettle();
          final shown = [
            for (final e in find.byType(Text).evaluate())
              if (!header || int.parse((e.widget as Text).data!) % 400 != 0)
                (e.widget as Text).data!,
          ];
          Map<String, Rect> rects() => {
            for (final t in shown)
              if (find.text(t).evaluate().isNotEmpty)
                t: tester.getRect(find.text(t)),
          };
          var before = rects();
          for (var k = 0; k < 6; k++) {
            await tester.dragFrom(
              const Offset(400, 300),
              Offset(0, up ? 60 : -60),
            );
            await tester.pump();
            final now = rects();
            for (final MapEntry(key: t, value: rect) in before.entries) {
              final moved = now[t];
              if (moved == null || moved.bottom < 0 || moved.top > 600) {
                continue;
              }
              expect(
                moved,
                rect.shift(Offset(0, up ? 60 : -60)),
                reason: 'item $t, drag $k',
              );
            }
            before = now;
          }
        });
      }
    }
  });

  testWidgets(
    'masonry leaves zero inter-card column gaps after appending items and '
    'scrolling back to top',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      var count = 20;
      late StateSetter setPageState;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setPageState = setState;
                return CustomScrollView(
                  controller: controller,
                  slivers: [
                    MzSliver(
                      layout: MzMasonryLayout.count(
                        crossAxisCount: 4,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                      ),
                      delegate: MzSliverChildBuilderDelegate(
                        builder: (context, index) => SizedBox(
                          key: ValueKey<int>(index),
                          height: 160 + (index % 5) * 65.0,
                          child: ColoredBox(
                            color: Colors.blue,
                            child: Text('Item $index'),
                          ),
                        ),
                        childCount: count,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Paginate 3 times while scrolled near bottom.
      for (var page = 0; page < 3; page++) {
        controller.jumpTo(controller.position.maxScrollExtent);
        await tester.pump();
        setPageState(() => count += 20);
        await tester.pumpAndSettle();
      }

      // Scroll back to top in increments.
      for (var y = controller.position.pixels; y >= 0; y -= 400) {
        controller.jumpTo(y.clamp(0, controller.position.maxScrollExtent));
        await tester.pump();
      }
      controller.jumpTo(0);
      await tester.pumpAndSettle();

      // Group mounted visible items by column (rounded x) and verify every
      // adjacent pair in each column is separated by exactly 12 px (zero gaps).
      final byCol = <int, List<Rect>>{};
      for (var i = 0; i < count; i++) {
        final f = find.byKey(ValueKey<int>(i));
        if (f.evaluate().isEmpty) continue;
        final rect = tester.getRect(f);
        byCol.putIfAbsent(rect.left.round(), () => <Rect>[]).add(rect);
      }
      expect(byCol.length, 4);
      for (final entry in byCol.entries) {
        final rects = entry.value..sort((a, b) => a.top.compareTo(b.top));
        expect(rects.first.top, closeTo(0, 1.0));
        for (var k = 1; k < rects.length; k++) {
          final gap = rects[k].top - rects[k - 1].bottom;
          expect(
            gap,
            closeTo(12.0, 1.0),
            reason:
                'Column x=${entry.key} has gap $gap between '
                '${rects[k - 1]} and ${rects[k]}',
          );
        }
      }
    },
  );
}
