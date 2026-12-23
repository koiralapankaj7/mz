// Regression, memory-shrink, coverage, and seeded differential fuzz tests for
// MzItemExtents, MzItemPlaces, MzListLayout, MzGridLayout, and MzMasonryLayout.

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';
import 'package:mz_slivers/src/layout/item_places.dart';

import '../support/fuzz_seeds.dart';
import '../support/layout_harness.dart';
import '../support/test_rows.dart';

class _IndexItems extends MzItemExtentSource {
  _IndexItems(this.index, this.extents, {this.fallback = 40});

  final MzSliverIndex index;
  final Map<int, double> extents;
  final double fallback;

  @override
  double extentOf(int i) => extents[i] ?? fallback;

  @override
  MzSliverItemKind kindOf(int i) => index.kindAt(i);
}

void main() {
  group('0-width MzGridLayout and 0-extent freeze guards', () {
    test('0-width MzGridLayout keeps isList == false and mounts 0 cells', () {
      const layout = MzGridLayout(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 120,
          mainAxisExtent: 80,
        ),
        padding: EdgeInsets.symmetric(horizontal: 16),
      );
      const count = 100000;
      final sink = MzItemExtents();
      final items = FakeItems(defaultExtent: 0);

      // crossAxisExtent <= padding.cross (32) must not throw or collapse to
      // list.
      layout.computeLayout(
        constraints: sliverConstraints(crossAxisExtent: 20),
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: items,
        sink: sink,
      );
      expect(sink.places, isNotNull);
      expect(sink.places!.isList, isFalse);
      expect(sink.places!.isEmptyCrossGrid, isTrue);
      expect(sink.lastIntersecting(1000, count), -1);

      // Resizing back to positive width cleanly retiles the grid.
      final total = layout.computeLayout(
        constraints: sliverConstraints(crossAxisExtent: 432),
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: items,
        sink: sink,
      );
      expect(sink.places!.isList, isFalse);
      expect(sink.places!.isEmptyCrossGrid, isFalse);
      expect(total, greaterThan(0));
      expect(sink.lastIntersecting(1000, count), inInclusiveRange(10, 100));
    });

    test('grouped 0-width grid caps 0-extent cell plateau', () {
      const layout = MzGridLayout(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisExtent: 60,
        ),
      );
      const count = 100001;
      final index = MzSliverIndex.compileKinds(
        itemCount: count,
        kindAt: (i) => i == 0
            ? const MzSliverItemKind.header(level: 0)
            : MzSliverItemKind.item,
        extentAt: (i) => i == 0 ? 40 : null,
      );
      final sink = MzItemExtents()..index = index;
      layout.computeLayout(
        constraints: sliverConstraints(crossAxisExtent: 0),
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: _IndexItems(index, const {0: 40}, fallback: 0),
        sink: sink,
      );
      expect(sink.lastIntersecting(1000, count), lessThanOrEqualTo(64));
    });

    test('MzListLayout(itemExtent: 0) caps visible window instead of N', () {
      const layout = MzListLayout(itemExtent: 0);
      const count = 100000;
      final sink = MzItemExtents();
      layout.computeLayout(
        constraints: sliverConstraints(),
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: FakeItems(defaultExtent: 0),
        sink: sink,
      );
      expect(sink.lastIntersecting(1000, count), lessThan(100));
    });

    test('wide grid with >64 positive-height columns is not capped', () {
      const layout = MzGridLayout(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 100,
          mainAxisExtent: 40,
        ),
      );
      const count = 500;
      final sink = MzItemExtents();
      layout.computeLayout(
        constraints: sliverConstraints(crossAxisExtent: 2000),
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: FakeItems(),
        sink: sink,
      );
      // 3 rows of 100 cells fit inside 100px (0, 40, 80 < 100) => index 299.
      expect(sink.lastIntersecting(100, count), 299);
    });
  });

  group('MzItemExtents shrink, clear, and coverage', () {
    test('keepRows is O(measured) on 1M -> 10 shrink and updates averages', () {
      final large = MzSliverIndex.unread(1000000);
      final sink = MzItemExtents()
        ..index = large
        ..resetRows(1000000);
      for (var i = 0; i < 20; i++) {
        sink.record(i, 30.0 + i);
      }
      sink.record(999990, 500);
      expect(sink.measuredItemCount, 21);

      final small = MzSliverIndex.unread(10);
      sink.index = small;
      final sw = Stopwatch()..start();
      sink.keepRows(10, large);
      sw.stop();
      expect(sink.rowLength, 10);
      expect(sink.measuredItemCount, 10);
      expect(sink.measuredItems(), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);
      expect(sink.averageMeasuredItem, closeTo(34.5, 1e-9));
      // O(measured) must be sub-millisecond even in debug mode (vs 1M loop).
      expect(sw.elapsedMilliseconds, lessThan(200));

      // Shrink to 0 drops everything cleanly.
      final empty = MzSliverIndex.unread(0);
      sink
        ..index = empty
        ..keepRows(0, small);
      expect(sink.rowLength, 0);
      expect(sink.measuredCount, 0);
      expect(sink.measuredItems(), isEmpty);
    });

    test('clear() and placesFor() drop masonry buffers and cached refs', () {
      const masonry = MzMasonryLayout(
        gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
        ),
      );
      final index = MzSliverIndex.unread(500);
      final sink = MzItemExtents()
        ..index = index
        ..spaceForLayout = MzSectionSpace.fromGaps({0: 8})
        ..resetRows(500)
        ..record(0, 44)
        ..moveMeasured(1, 52);
      masonry.computeLayout(
        constraints: sliverConstraints(),
        textDirection: TextDirection.ltr,
        itemCount: 500,
        items: FakeItems(),
        sink: sink,
      );
      // Force _maxBottomUpTo allocation via non-monotonic search.
      expect(
        sink.firstIntersecting(300, 500, monotonic: false),
        greaterThan(0),
      );
      sink.noteOffsetSlack(12);
      expect(sink.lastIntersecting(300, 500), greaterThan(0));

      // Switching to List frees masonry buffers.
      const MzListLayout(itemExtent: 40).computeLayout(
        constraints: sliverConstraints(),
        textDirection: TextDirection.ltr,
        itemCount: 10,
        items: FakeItems(),
        sink: sink,
      );
      expect(sink.places, isNotNull);

      // clear() releases every cached ref and resets sums/counts.
      sink.clear();
      expect(sink.index, isNull);
      expect(sink.spaceForLayout, isNull);
      expect(sink.places, isNull);
      expect(sink.length, 0);
      expect(sink.rowLength, 0);
      expect(sink.measuredCount, 0);
      expect(sink.averageMeasuredItem, isNull);
      expect(sink.averageMeasuredHeader, isNull);
      expect(sink.averageMeasuredFooter, isNull);
      expect(sink.averageMeasuredAnyPinned, isNull);
      expect(sink.keptRows, isEmpty);
    });

    test('pinned header/footer averages, estimateKindAt, and applyExtentChangesLazily', () {
      final index = MzSliverIndex.compileKinds(
        itemCount: 6,
        kindAt: (i) => switch (i) {
          0 => const MzSliverItemKind.header(level: 0),
          2 => const MzSliverItemKind.header(level: 1, pinned: false),
          4 => const MzSliverItemKind.footer(level: 1, pinned: false),
          5 => const MzSliverItemKind.footer(level: 0),
          _ => MzSliverItemKind.item,
        },
      );
      final sink = MzItemExtents()
        ..index = index
        ..resetRows(6);
      expect(sink.estimateKindAt(0), 1);
      expect(sink.estimateKindAt(1), 0);
      expect(sink.estimateKindAt(2), 3);
      expect(sink.estimateKindAt(4), 3);
      expect(sink.estimateKindAt(5), 2);
      sink
        ..record(0, 36)
        ..record(5, 24)
        ..record(1, 50);
      expect(sink.averageMeasuredHeader, 36);
      expect(sink.averageMeasuredFooter, 24);
      expect(sink.averageMeasuredAnyPinned, 30);

      // Direct array path for applyExtentChangesLazily and
      // collapseUniformCrossAxis.
      sink.ensureSized(6);
      var y = 0.0;
      for (var i = 0; i < 6; i++) {
        sink.naturalOffsets[i] = y;
        sink.extents[i] = 40;
        sink.crossOffsets[i] = i == 0 || i == 5 ? 0 : 12;
        sink.crossExtents[i] = i == 0 || i == 5 ? 400 : 376;
        y += 40;
      }
      sink
        ..totalExtent = y
        ..collapseUniformCrossAxis(uniform: true, count: 6);
      expect(sink.crossOffsetOf(1), 12);
      expect(sink.crossExtentOf(1), 376);
      expect(sink.crossOffsetOf(0), 0);
      expect(sink.crossExtentOf(0), 400);

      sink.applyExtentChangesLazily({1: 60, 3: 20});
      expect(sink.totalExtent, 240);
      expect(sink.offsetAt(2), 100);
      expect(sink.offsetAt(4), 160);
    });
  });

  group('differential fuzz: MzItemPlaces applyChanges vs fresh layOut', () {
    test('80 seeds match fresh layOut across batches and shrink cleanly', () {
      for (var seed = 0; seed < 80; seed++) {
        final rng = math.Random(seed);
        final count = 5 + rng.nextInt(120);
        final kinds = List<MzSliverItemKind>.generate(count, (i) {
          if (i % 13 == 0 && rng.nextBool()) {
            return MzSliverItemKind.header(level: 0, pinned: rng.nextBool());
          }
          return MzSliverItemKind.item;
        });
        final declared = List<double?>.generate(
          count,
          (i) => rng.nextInt(4) == 0 ? 32.0 + rng.nextInt(3) * 8.0 : null,
        );
        final index = MzSliverIndex.compileKinds(
          itemCount: count,
          kindAt: (i) => kinds[i],
          extentAt: (i) => declared[i],
        );
        final gaps = <int, double>{
          for (var i = 0; i <= count; i++)
            if (rng.nextInt(10) == 0) i: 4.0 + rng.nextInt(12),
        };
        final space = MzSectionSpace.fromGaps(gaps);
        final spacing = rng.nextBool() ? 6.0 : 0.0;
        const lead = 8.0;
        const trail = 10.0;

        final sink = MzItemExtents()
          ..index = index
          ..resetRows(count);
        sink.estimates
          ..[0] = 44
          ..[1] = 36
          ..[2] = 28
          ..[3] = 34;

        final measuredMap = <int, double>{};
        double extentOf(int i) =>
            measuredMap[i] ??
            declared[i] ??
            sink.estimates[sink.estimateKindAt(i)];

        final places = sink.placesFor(count)
          ..layOut(
            extentOf,
            (i) => index.flagsAt(i) != 0,
            pad: (lead: lead, trail: trail, start: 8, cross: 16),
            rigid: false,
            spacing: spacing,
            space: space,
            cellCross: 384,
            crossExtent: 400,
          );

        // Apply 8 random batches (empty, top, mid, bottom, re-measurements).
        expect(places.applyChanges(const {}), isTrue);
        for (var step = 0; step < 8; step++) {
          final batchSize = 1 + rng.nextInt(12);
          final batch = <int, double>{};
          for (var b = 0; b < batchSize; b++) {
            final i = rng.nextInt(count);
            if (declared[i] != null && index.flagsAt(i) == 0) continue;
            final v = 16.0 + rng.nextInt(60);
            batch[i] = v;
            measuredMap[i] = v;
            sink.record(i, v);
          }
          expect(places.applyChanges(batch), isTrue);

          // Compare against a brand-new MzItemPlaces laid out from scratch.
          final fresh = MzItemPlaces(sink)
            ..layOut(
              extentOf,
              (i) => index.flagsAt(i) != 0,
              pad: (lead: lead, trail: trail, start: 8, cross: 16),
              rigid: false,
              spacing: spacing,
              space: space,
              cellCross: 384,
              crossExtent: 400,
            );
          expect(places.totalExtent, closeTo(fresh.totalExtent, 1e-6));
          for (var i = 0; i < count; i++) {
            expect(
              places.offsetOf(i),
              closeTo(fresh.offsetOf(i), 1e-6),
              reason: 'step=$step offsetOf($i)',
            );
            expect(
              places.extentAt(i),
              closeTo(fresh.extentAt(i), 1e-6),
              reason: 'step=$step extentAt($i)',
            );
          }
        }

        // Shrinking to 5 items also compacts backing arrays cleanly.
        final tiny = MzSliverIndex.unread(5);
        sink.index = tiny;
        sink.placesFor(5)
          ..clear()
          ..layOut(
            (_) => 40,
            (_) => false,
            pad: (lead: 0, trail: 0, start: 0, cross: 0),
            cellCross: 400,
            crossExtent: 400,
          );
        expect(places.copy().totalExtent, closeTo(200, 1e-6));
      }
    });

    test('batch applyChanges on 10,000 sections stays fast', () {
      const sections = 10000;
      const count = sections * 3;
      final index = MzSliverIndex.compileKinds(
        itemCount: count,
        kindAt: (i) => i % 3 == 0
            ? const MzSliverItemKind.header(level: 0)
            : MzSliverItemKind.item,
      );
      final sink = MzItemExtents()
        ..index = index
        ..resetRows(count);
      sink.estimates
        ..[0] = 40
        ..[1] = 32;
      final places = sink.placesFor(count)
        ..layOut(
          (i) => sink.estimates[sink.estimateKindAt(i)],
          (i) => index.flagsAt(i) != 0,
          pad: (lead: 0, trail: 0, start: 0, cross: 0),
          rigid: false,
          cellCross: 400,
          crossExtent: 400,
        );
      final batch = <int, double>{
        for (var i = 1; i < 60; i++)
          if (i % 3 != 0) i: 52.0 + (i % 5),
      };
      final sw = Stopwatch()..start();
      expect(places.applyChanges(batch), isTrue);
      sw.stop();
      expect(places.offsetOf(count - 1), greaterThan(0));
      expect(sw.elapsedMilliseconds, lessThan(250));
    });
  });

  group('MzGridLayout.layoutReorderPreview section breaks', () {
    test('respects sectionParentAt break without footer in drag preview', () {
      // Section 0 (header 0) -> subsection 1 (header 1, cells 2, 3) ->
      // resumes section 0 at cell 4 (via itemAt(1)), cell 5.
      final index = MzSliverIndex.compileKinds(
        itemCount: 6,
        kindAt: (i) => switch (i) {
          0 => const MzSliverItemKind.header(level: 0),
          1 => const MzSliverItemKind.header(level: 1),
          4 => const MzSliverItemKind.itemAt(1),
          _ => MzSliverItemKind.item,
        },
        extentAt: (i) => i <= 1 ? 30 : null,
      );
      const layout = MzGridLayout(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisExtent: 50,
        ),
      );
      final items = _IndexItems(index, const {0: 30, 1: 30}, fallback: 50);
      final laidOut = MzItemExtents()..index = index;
      layout.computeLayout(
        constraints: sliverConstraints(crossAxisExtent: 300),
        textDirection: TextDirection.ltr,
        itemCount: 6,
        items: items,
        sink: laidOut,
      );
      // In laidOut: header 0 [0..30], header 1 [30..60], cells 2,3 at y=60,
      // then section break closes subsection 1 so cells 4,5 start at y=110.
      expect(laidOut.offsetAt(2), 60);
      expect(laidOut.offsetAt(3), 60);
      expect(laidOut.offsetAt(4), 110);
      expect(laidOut.crossOffsetOf(4), 0);

      // Reorder preview with preview.index == null must still break at index 4!
      final preview = MzItemExtents();
      layout.layoutReorderPreview(
        constraints: sliverConstraints(crossAxisExtent: 300),
        textDirection: TextDirection.ltr,
        count: 6,
        items: items,
        sink: preview,
        start: 2,
        laidOut: laidOut,
      );
      expect(preview.offsetAt(2), 60);
      expect(preview.offsetAt(3), 60);
      expect(preview.offsetAt(4), 110);
      expect(preview.crossOffsetOf(4), 0);
    });
  });

  group('MzMasonryLayout frontier cap and non-settling reorder preview', () {
    test('upward scrolling >100 restarts caps frontiers and matches fresh', () {
      const layout = MzMasonryLayout(
        gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
        ),
        mainAxisSpacing: 4,
        crossAxisSpacing: 6,
      );
      const count = 240;
      final extents = <int, double>{
        for (var i = 0; i < count; i++) i: 40.0 + (i % 5) * 10,
      };
      final items = FakeItems(extents: extents);
      final sink = MzItemExtents();
      sink.totalExtent = layout.computeLayout(
        constraints: sliverConstraints(crossAxisExtent: 360),
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: items,
        sink: sink,
      );
      // Measure near the bottom first, then scroll UP 90 times (past cap 64).
      for (var i = count - 10; i >= 10; i -= 2) {
        final nextHeight = 32.0 + ((i * 17) % 60);
        extents[i] = nextHeight;
        layout.applyExtentChanges(
          extents: {i: nextHeight},
          constraints: sliverConstraints(crossAxisExtent: 360),
          textDirection: TextDirection.ltr,
          itemCount: count,
          items: items,
          sink: sink,
        );
      }
      // Settle all deferred items and compare bit-for-bit against fresh layout.
      final fresh = MzItemExtents();
      fresh.totalExtent = layout.computeLayout(
        constraints: sliverConstraints(crossAxisExtent: 360),
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: items,
        sink: fresh,
      );
      expect(sink.naturalOffsets, fresh.naturalOffsets);
      expect(sink.totalExtent, closeTo(fresh.totalExtent, 1e-6));
    });

    test('layoutReorderPreview does not settle deferred tail', () {
      const layout = MzMasonryLayout(
        gridDelegate: MzMasonryGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
        ),
      );
      const count = 2000;
      final extents = <int, double>{for (var i = 0; i < count; i++) i: 50};
      final items = FakeItems(extents: extents);
      final laidOut = MzItemExtents();
      laidOut.totalExtent = layout.computeLayout(
        constraints: sliverConstraints(),
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: items,
        sink: laidOut,
      );
      // Trigger deferred placement at item 5.
      extents[5] = 80;
      layout.applyExtentChanges(
        extents: const {5: 80},
        constraints: sliverConstraints(),
        textDirection: TextDirection.ltr,
        itemCount: count,
        items: items,
        sink: laidOut,
      );
      expect(laidOut.deferred, isNotNull);
      expect(laidOut.placedBefore, lessThan(100));

      final preview = MzItemExtents();
      layout.layoutReorderPreview(
        constraints: sliverConstraints(),
        textDirection: TextDirection.ltr,
        count: 40,
        items: items,
        sink: preview,
        start: 10,
        laidOut: laidOut,
      );
      // Must NOT have settled all 2000 items!
      expect(laidOut.deferred, isNotNull);
      expect(laidOut.placedBefore, lessThan(200));
      // Reading crossOffsetOf past placedBefore triggers placeThrough.
      final beforePlaced = laidOut.placedBefore;
      expect(laidOut.crossOffsetOf(beforePlaced + 5), greaterThanOrEqualTo(0));
      expect(laidOut.placedBefore, greaterThan(beforePlaced));
    });
  });

  group('keepRows and MzItemPlaces shrink/splice/capacity paths', () {
    test('keepRows re-bins newly pinned items and forgets unread pins', () {
      final oldIdx = MzSliverIndex.compileKinds(
        itemCount: 4,
        kindAt: (i) => i == 0
            ? const MzSliverItemKind.header(level: 0)
            : MzSliverItemKind.item,
      );
      final newIdx = MzSliverIndex.unread(4)
          .readItems(
            2,
            2,
            kindOf: (i) => i == 2
                ? const MzSliverItemKind.header(level: 0)
                : MzSliverItemKind.item,
            extentOf: (_) => null,
          )!
          .index;
      final sink = MzItemExtents()
        ..index = oldIdx
        ..resetRows(4)
        ..record(0, 32)
        ..record(2, 44);
      expect(sink.averageMeasuredHeader, 32);
      expect(sink.averageMeasuredItem, 44);

      sink
        ..index = newIdx
        ..keepRows(4, oldIdx);
      // Item 0 was pinned in oldIdx and is unread in newIdx -> forgotten.
      expect(sink.measuredAt(0).isNaN, isTrue);
      // Item 2 became a pinned header in newIdx -> re-binned to header.
      expect(sink.averageMeasuredItem, isNull);
      expect(sink.averageMeasuredHeader, 44);

      // A pinned header whose declared extent changed forgets its measurement.
      final dOld = MzSliverIndex.compileKinds(
        itemCount: 3,
        kindAt: (i) => i == 0
            ? const MzSliverItemKind.header(level: 0)
            : MzSliverItemKind.item,
        extentAt: (i) => i == 0 ? 30 : null,
      );
      final dNew = MzSliverIndex.compileKinds(
        itemCount: 3,
        kindAt: (i) => i == 0
            ? const MzSliverItemKind.header(level: 0)
            : MzSliverItemKind.item,
        extentAt: (i) => i == 0 ? 48 : null,
      );
      final s2 = MzItemExtents()
        ..index = dOld
        ..resetRows(3)
        ..record(0, 30)
        ..index = dNew;
      expect(s2.keepRows(3, dOld), isTrue);
      expect(s2.measuredAt(0).isNaN, isTrue);
    });

    test('MzItemPlaces shrinks >256 pieces, splices tails, and grows >2x', () {
      // Build >256 pieces, then shrink to 6 items to exercise _resize shrink.
      const big = 300;
      final bigIdx = MzSliverIndex.compileKinds(
        itemCount: big,
        kindAt: (i) => i.isEven
            ? const MzSliverItemKind.header(level: 0)
            : MzSliverItemKind.item,
      );
      final sink = MzItemExtents()
        ..index = bigIdx
        ..resetRows(big)
        ..record(1, 50);
      final places = sink.placesFor(big)
        ..layOut(
          (_) => 40,
          (i) => bigIdx.flagsAt(i) != 0,
          pad: (lead: 4, trail: 6, start: 0, cross: 0),
          rigid: false,
          cellCross: 400,
          crossExtent: 400,
        );
      expect(places.itemCount, big);
      expect(places.pieces, greaterThan(256));

      // Shrink to 6 items (triggers _resize shrink on layOut).
      final smallIdx = MzSliverIndex.compileKinds(
        itemCount: 6,
        kindAt: (i) => i == 0 || i == 4
            ? const MzSliverItemKind.header(level: 0)
            : MzSliverItemKind.item,
      );
      sink
        ..index = smallIdx
        ..resetRows(6)
        ..record(0, 30)
        ..record(2, 55);
      sink.placesFor(6)
        ..clear()
        ..layOut(
          (_) => 40,
          (i) => smallIdx.flagsAt(i) != 0,
          pad: (lead: 4, trail: 6, start: 0, cross: 0),
          rigid: false,
          cellCross: 400,
          crossExtent: 400,
        );
      expect(places.itemCount, 6);
      // Splice ending at a pinned header (index 4) and at the tail (index 6).
      places
        ..splice(smallIdx, 0, 4, [0, 2])
        ..splice(smallIdx, 5, 6, const []);
      expect(places.totalExtent, greaterThan(0));

      // Single batch applyChanges adding >32 cuts from capacity 16 triggers
      // multi-doubling loop in _ensureCapacity.
      final fresh = MzItemExtents()..resetRows(100);
      final p2 = fresh.placesFor(100)
        ..layOut(
          (_) => 40,
          (_) => false,
          pad: (lead: 0, trail: 0, start: 0, cross: 0),
          rigid: false,
          cellCross: 400,
          crossExtent: 400,
        );
      expect(p2.applyChanges({for (var i = 1; i < 80; i += 2) i: 45}), isTrue);
      expect(p2.pieces, greaterThan(40));
    });
  });

  group('sizing', () {
    test('keeps the preserved geometry over random sizes and capacities', () {
      for (final seed in fuzzSeeds(200)) {
        final random = math.Random(seed);
        final store = MzItemExtents();
        var model = <double>[];
        for (var step = 0; step < 30; step++) {
          final count = random.nextInt(random.nextBool() ? 40 : 3000);
          final preserve = random.nextInt(math.min(model.length, count) + 1);
          final all = random.nextBool();
          final capacity = all ? null : random.nextInt(count + 1);
          store.ensureSized(count, capacity: capacity, preserve: preserve);
          final sized = math.max(preserve, capacity ?? count);
          final placed = math.min(count, sized + random.nextInt(50));
          store.ensureCapacity(placed, preserve: sized);
          model = [
            ...model.take(preserve),
            for (var i = preserve; i < placed; i++) random.nextDouble(),
          ];
          for (var i = preserve; i < placed; i++) {
            store.offsetStore[i] = model[i];
          }
          expect(store.length, count, reason: 'seed $seed, step $step');
          expect(
            [for (var i = 0; i < placed; i++) store.offsetAt(i)],
            model,
            reason: 'seed $seed, step $step: $count, $capacity, $preserve',
          );
        }
      }
    });
  });

  group('array-backed pending shift and grid cell fallback', () {
    test('applyExtentChangesLazily settles pending array shift via _addTo', () {
      final sink = MzItemExtents()..ensureSized(10);
      for (var i = 0; i < 10; i++) {
        sink.naturalOffsets[i] = i * 20.0;
        sink.extents[i] = 20.0;
      }
      // First change creates a pending shift from index 3 onward.
      sink
        ..totalExtent = 200
        ..applyExtentChangesLazily({2: 35});
      expect(sink.shiftFrom, 3);
      expect(sink.shift, 15);
      expect(sink.offsetAt(2), 40);
      expect(sink.offsetAt(3), 75);

      // Second change at index 6 merges via _addTo on [3, 6).
      sink.applyExtentChangesLazily({6: 10});
      expect(sink.offsetAt(5), 115);
      expect(sink.offsetAt(7), 145);

      // Reading naturalOffsets invokes _settleShift -> _addTo on tail.
      final settled = sink.naturalOffsets;
      expect(sink.shiftFrom, MzItemExtents.noShift);
      expect(sink.shift, 0);
      expect(settled[7], 145);
      expect(settled[9], 185);
      expect(sink.totalExtent, 205);

      // Zero-delta change leaves offsets intact and hits empty/no-op _addTo.
      sink.applyExtentChangesLazily({9: 20});
      expect(sink.naturalOffsets[9], 185);
    });

    test(
      'applyExtentChangesLazily writes places out when a grid cell changes',
      () {
        const layout = MzGridLayout(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisExtent: 40,
          ),
        );
        final items = FakeItems(kinds: {0: TestRowKind.header});
        final sink = MzItemExtents();
        sink.totalExtent = layout.computeLayout(
          constraints: sliverConstraints(),
          textDirection: TextDirection.ltr,
          itemCount: 5,
          items: items,
          sink: sink,
        );
        expect(sink.places, isNotNull);
        // Changing a grid cell makes places.applyChanges return false, forcing
        // _writePlaces() fallback to per-item arrays.
        sink.applyExtentChangesLazily({1: 55});
        expect(sink.places, isNull);
        expect(sink.extentAt(1), 55);
        expect(sink.offsetAt(2), sink.offsetAt(1) + 15);
      },
    );
  });

  group('pinned declared extents', () {
    for (final headerExtent in [null, 30.0]) {
      testWidgets('an insert below the top row moves only the rows after it '
          '(header declares $headerExtent, builds 12)', (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        var ids = ['H', for (var i = 0; i < 40; i++) 'i$i'];
        var version = 0;
        Widget build() => MaterialApp(
          home: CustomScrollView(
            controller: controller,
            slivers: [
              MzSliver(
                delegate: testIndexed(
                  itemCount: ids.length,
                  idAt: (i) => ids[i],
                  kindAt: (i) =>
                      ids[i] == 'H' ? TestRowKind.header : TestRowKind.item,
                  sectionIdAt: (i) => ids[i] == 'H' ? null : 'H',
                  extentAt: (i) => ids[i] == 'H' ? headerExtent : 40,
                  itemBuilder: (_, i) => SizedBox(
                    height: ids[i] == 'H' ? 12 : 40,
                    child: Text(ids[i]),
                  ),
                  dataVersion: ++version,
                ),
              ),
            ],
          ),
        );
        await tester.pumpWidget(build());
        controller.jumpTo(38.8);
        await tester.pump();
        double top(String id) => tester.getTopLeft(find.text(id)).dy;
        final h = headerExtent ?? 12;
        expect(top('i0'), moreOrLessEquals(h - 38.8));
        final i5 = top('i5');

        ids = [...ids]..insert(2, 'new');
        await tester.pumpWidget(build());
        await tester.pump();
        expect(controller.offset, moreOrLessEquals(38.8));
        expect(top('i0'), moreOrLessEquals(h - 38.8));
        expect(top('new'), moreOrLessEquals(h + 40 - 38.8));
        expect(top('i5'), moreOrLessEquals(i5 + 40));
        expect(tester.getSize(find.text('H')).height, h);
      });
    }

    for (final kind in [TestRowKind.header, TestRowKind.footer]) {
      for (final readd in [false, true]) {
        testWidgets(
          'a new declared extent replaces an off-screen ${kind.name}: old '
          'measurement${readd ? ', also when removed and added back' : ''}',
          (tester) async {
            var pinned = 20.0;
            var rows = 4;
            var present = true;
            var version = 0;
            final controller = ScrollController();
            addTearDown(controller.dispose);
            List<(String, TestRowKind, String?, double)> items() => [
              ('A', TestRowKind.header, null, 30),
              for (var i = 0; i < rows; i++) ('a$i', TestRowKind.item, 'A', 80),
              if (kind == TestRowKind.header && present)
                ('B', TestRowKind.header, null, pinned)
              else if (kind == TestRowKind.footer) ...[
                ('B', TestRowKind.header, null, 30),
                if (present) ('B/f', TestRowKind.footer, 'B', pinned),
              ],
            ];
            Widget build() {
              final list = items();
              return MaterialApp(
                home: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    height: 400,
                    child: CustomScrollView(
                      controller: controller,
                      slivers: [
                        MzSliver(
                          delegate: testIndexed(
                            itemCount: list.length,
                            idAt: (i) => list[i].$1,
                            kindAt: (i) => list[i].$2,
                            sectionIdAt: (i) => list[i].$3,
                            extentAt: (i) => list[i].$4,
                            itemBuilder: (_, i) => SizedBox(
                              height: list[i].$4,
                              child: Text(list[i].$1),
                            ),
                            dataVersion: ++version,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            double extent() => tester
                .renderObject<RenderSliver>(find.byType(MzSliver))
                .geometry!
                .scrollExtent;
            double expected() => items().fold(0, (sum, s) => sum + s.$4);

            await tester.pumpWidget(build());
            expect(extent(), expected());
            rows = 9;
            await tester.pumpWidget(build());
            expect(extent(), expected());
            if (readd) {
              present = false;
              await tester.pumpWidget(build());
              expect(extent(), expected());
              present = true;
            }
            pinned = 44;
            await tester.pumpWidget(build());
            expect(extent(), expected());
          },
        );
      }
    }

    testWidgets('a header declared 30 lays out at 30 whether it pins or not', (
      tester,
    ) async {
      Widget host({required bool pinned}) => MaterialApp(
        home: CustomScrollView(
          slivers: [
            MzSliver.builder(
              itemCount: 20,
              itemKindBuilder: (i) => i == 0
                  ? MzSliverItemKind.header(level: 0, pinned: pinned)
                  : MzSliverItemKind.item,
              itemExtentBuilder: (i) => i == 0 ? 30 : 40,
              itemBuilder: (_, i) =>
                  SizedBox(height: i == 0 ? 12 : 40, child: Text('$i')),
            ),
          ],
        ),
      );
      for (final pinned in [false, true]) {
        await tester.pumpWidget(host(pinned: pinned));
        expect(tester.getTopLeft(find.text('1')).dy, 30, reason: '$pinned');
        expect(tester.getSize(find.text('0')).height, 30, reason: '$pinned');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('layout switch Grid -> List clears stale grid tiles', () {
    test('MzItemPlaces reused from grouped grid to list has no stale _tiles '
        'after applyChanges and splice', () {
      final gridIdx = MzSliverIndex.compileKinds(
        itemCount: 10,
        kindAt: (i) => i == 0 || i == 4 || i == 7
            ? const MzSliverItemKind.header(level: 0)
            : MzSliverItemKind.item,
      );
      final sink = MzItemExtents()
        ..index = gridIdx
        ..resetRows(10);
      const gridDelegate = SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
      );
      final gridLayout = gridDelegate.getLayout(sliverConstraints());
      final places = sink.placesFor(10)
        ..layOut(
          (_) => 48,
          (i) => gridIdx.flagsAt(i) != 0,
          pad: (lead: 0, trail: 0, start: 0, cross: 0),
          crossExtent: 900,
          grid: gridLayout,
        );
      // Grid creates multiple pieces with non-zero cumulative tile offsets.
      expect(places.pieces, greaterThanOrEqualTo(5));
      expect(places.offsetOf(4), greaterThan(100));

      // Reuse the same MzItemPlaces for an ungrouped variable-height list.
      final listIdx = MzSliverIndex.compileKinds(
        itemCount: 6,
        kindAt: (_) => MzSliverItemKind.item,
      );
      sink
        ..index = listIdx
        ..resetRows(6)
        ..record(0, 48);
      sink.estimates[0] = 48;
      sink.placesFor(6)
        ..clear()
        ..layOut(
          (i) => i == 0 ? 48 : 48,
          (_) => false,
          pad: (lead: 0, trail: 0, start: 0, cross: 0),
          rigid: false,
          cellCross: 900,
          crossExtent: 900,
        );
      // Splitting the trailing run via applyChanges must not inherit stale
      // grid tile heights from the previous grid layout.
      expect(places.applyChanges({1: 40, 2: 40, 3: 48}), isTrue);
      expect(places.offsetOf(0), 0);
      expect(places.offsetOf(1), 48);
      expect(places.offsetOf(2), 88);
      expect(places.offsetOf(3), 128);
      expect(places.offsetOf(4), 176);

      // Splicing unread list ranges must also keep zero tile offsets.
      places.splice(listIdx, 4, 6, const [0]);
      expect(places.offsetOf(4), 176);
      expect(places.offsetOf(5), 224);
    });

    testWidgets(
      'switching grouped MzGridLayout to variable-height MzListLayout '
      'produces contiguous item offsets with zero stale grid gap',
      (tester) async {
        var gridMode = true;
        var version = 0;

        Widget host() => MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 900,
              height: 600,
              child: CustomScrollView(
                slivers: [
                  MzSliver(
                    layout: gridMode
                        ? const MzGridLayout(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  mainAxisSpacing: 8,
                                  crossAxisSpacing: 8,
                                ),
                          )
                        : const MzListLayout(),
                    delegate: gridMode
                        ? MzSliverChildBuilderDelegate(
                            childCount: 10,
                            dataVersion: ++version,
                            itemKindBuilder: (i) => i == 0 || i == 4 || i == 7
                                ? const MzSliverItemKind.header(level: 0)
                                : MzSliverItemKind.item,
                            builder: (_, i) => i == 0 || i == 4 || i == 7
                                ? SizedBox(height: 48, child: Text('G$i'))
                                : Card(child: Text('Cell $i')),
                          )
                        : MzSliverChildBuilderDelegate(
                            childCount: 6,
                            dataVersion: ++version,
                            builder: (_, i) => SizedBox(
                              height: i == 0 || i == 3 ? 48 : 40,
                              child: Text('Row $i'),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.pumpWidget(host());
        await tester.pumpAndSettle();
        // Verify grid laid out cells at ~294px height.
        expect(tester.getSize(find.text('Cell 1')).height, greaterThan(200));

        // Switch from grouped Grid to variable-height List.
        gridMode = false;
        await tester.pumpWidget(host());
        await tester.pumpAndSettle();

        expect(tester.getTopLeft(find.text('Row 0')).dy, 0);
        expect(tester.getTopLeft(find.text('Row 1')).dy, 48);
        expect(tester.getTopLeft(find.text('Row 2')).dy, 88);
        expect(tester.getTopLeft(find.text('Row 3')).dy, 128);
        expect(tester.getTopLeft(find.text('Row 4')).dy, 176);
        expect(tester.getTopLeft(find.text('Row 5')).dy, 216);
      },
    );
  });
}
