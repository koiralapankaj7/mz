// Items given as runs are the items given one by one: the same index, places
// and estimates, also with items that measure although they declare an extent.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';

import '../support/fuzz_seeds.dart';
import '../support/index_tables.dart';
import '../support/test_rows.dart';

typedef _Item = (MzSliverItemKind, double?);

MzSliverItemKind _randomKind(math.Random random) => switch (random.nextInt(9)) {
  0 => MzSliverItemKind.header(level: random.nextInt(3)),
  1 => MzSliverItemKind.header(level: random.nextInt(3), pinned: false),
  // Pinned, it would have to close a header that pins.
  2 => MzSliverItemKind.footer(level: random.nextInt(3), pinned: false),
  3 => MzSliverItemKind.header(
    level: 2,
    pinned: random.nextBool(),
    closes: random.nextInt(3),
  ),
  _ => MzSliverItemKind.item,
};

MzSliverChildBuilderDelegate _delegate(
  MzSliverItemRuns runs, {
  List<int> measured = const [],
  Object? version = 0,
}) => MzSliverChildBuilderDelegate(
  childCount: runs.itemCount,
  itemRuns: runs,
  measuredItems: measured,
  dataVersion: version,
  builder: (_, _) => const SizedBox(),
);

void main() {
  test('runs make the index the items one by one make', () {
    for (final seed in fuzzSeeds(200)) {
      final random = math.Random(seed);
      final items = <_Item>[];
      final runs = MzSliverItemRuns.build((add) {
        for (var k = random.nextInt(12); k >= 0; k--) {
          final kind = _randomKind(random);
          final extent = random.nextBool() ? 20.0 + random.nextInt(3) : null;
          final count = random.nextInt(4);
          add(count, kind: kind, extent: extent);
          items.addAll(List.filled(count, (kind, extent)));
        }
      });
      final index = testIndex(
        itemCount: items.length,
        kindAt: (i) => items[i].$1,
        extentAt: (i) => items[i].$2,
      );
      expect(runs.itemCount, items.length);
      expect(runs.index.debugTables(), index.debugTables(), reason: '$seed');
      for (final (i, (kind, extent)) in items.indexed) {
        expect(runs.kindAt(i), kind, reason: 'seed $seed, item $i');
        expect(runs.extentAt(i), extent, reason: 'seed $seed, item $i');
      }

      // Measuring some of them reads as if they had declared nothing.
      final measured = {
        for (final (i, _) in items.indexed)
          if (random.nextInt(3) == 0) i,
      };
      final some = MzSliverIndex.of(_delegate(runs, measured: [...measured]));
      final undeclared = testIndex(
        itemCount: items.length,
        kindAt: (i) => items[i].$1,
        extentAt: (i) => measured.contains(i) ? null : items[i].$2,
      );
      expect(some.debugTables(), undeclared.debugTables(), reason: '$seed');
      const estimates = [31.0, 37.0, 41.0, 43.0];
      final measuring = [
        for (final (i, _) in items.indexed)
          if (undeclared.declaredAt(i).isNaN) i,
      ];
      for (var i = 0; i <= items.length; i++) {
        final reason = 'seed $seed, item $i';
        expect(
          some.extentBefore(i, estimates),
          undeclared.extentBefore(i, estimates),
          reason: reason,
        );
        for (var kind = 0; kind < mzEstimateKinds; kind++) {
          final before = measuring.where(
            (m) => m < i && undeclared.estimateKindAt(m) == kind,
          );
          for (final index in [some, undeclared]) {
            expect(
              index.measuringBefore(i, kind),
              before.length,
              reason: reason,
            );
          }
        }
        final next = measuring.where(
          (m) => m >= i && undeclared.flagsAt(m) == 0,
        );
        for (final index in [some, undeclared]) {
          expect(
            index.firstUndeclaredUnpinned(i),
            next.firstOrNull ?? -1,
            reason: reason,
          );
        }
        if (i == items.length) continue;
        // Where the next stretch starts may be told earlier, never later.
        expect(
          some.stretchEndAfter(i),
          lessThanOrEqualTo(undeclared.stretchEndAfter(i)),
          reason: reason,
        );
        expect(some.estimateKindAt(i), undeclared.estimateKindAt(i));
      }
    }
  });

  test('a header or footer ends the sections from the level it closes on', () {
    for (final seed in fuzzSeeds(200)) {
      final random = math.Random(seed);
      final kinds = [
        for (var i = random.nextInt(20); i >= 0; i--)
          switch (random.nextInt(6)) {
            0 || 1 => MzSliverItemKind.item,
            2 => MzSliverItemKind.header(level: random.nextInt(4)),
            3 => MzSliverItemKind.footer(level: random.nextInt(4)),
            4 => MzSliverItemKind.footer(
              level: 3,
              pinned: random.nextBool(),
              closes: random.nextInt(4),
            ),
            _ => MzSliverItemKind.header(level: 3, closes: random.nextInt(4)),
          },
      ];
      final index = testIndex(itemCount: kinds.length, kindAt: (i) => kinds[i]);
      // The headers open before each item, outermost first.
      var open = <int>[];
      final parents = <int?>[];
      final ends = {
        for (final (i, kind) in kinds.indexed)
          if (kind.isHeader) i: kinds.length,
      };
      for (final (i, kind) in kinds.indexed) {
        final level = kind.level ?? 0;
        final least =
            kind.closes ??
            (kind.isItem ? 4 : (kind.isFooter ? level + 1 : level));
        for (final h in open.where((h) => kinds[h].level! >= least)) {
          ends[h] = i;
        }
        open = [
          for (final h in open)
            if (kinds[h].level! < least) h,
        ];
        final own =
            kind.isFooter && open.isNotEmpty && kinds[open.last].level == level;
        parents.add(open.isEmpty || kind.isFooter && !own ? null : open.last);
        if (own) ends[open.removeLast()] = i + 1;
        if (kind.isHeader) open.add(i);
      }
      for (final (i, kind) in kinds.indexed) {
        final reason = 'seed $seed, item $i of $kinds';
        expect(index.sectionOf(i), parents[i], reason: reason);
        expect(index.kindAt(i), kind, reason: reason);
        if (!kind.isHeader) continue;
        expect(
          index.nextSectionBoundaryOf(i),
          kinds.indexWhere((kind) => kind.isHeader, ends[i]!),
          reason: reason,
        );
        // A footer of no section leaves the ones it follows, but is in none.
        var end = ends[i]!;
        while (kinds[end - 1].isFooter && parents[end - 1] == null) {
          end--;
        }
        expect(index.sectionEndOf(i), end, reason: reason);
      }
    }
  });

  test('items that measure share the tables of the runs', () {
    final runs = MzSliverItemRuns.build((add) => add(1000000, extent: 32));
    final index = MzSliverIndex.of(_delegate(runs));
    expect(index, same(runs.index));
    final open = index.measuring([7, 500000]);
    expect(open.measuring([7, 500000]), same(open));
    expect(open.measuring([500000, 7, 500000]), same(open));
    expect(open.declaredAt(500000), isNaN);
    expect(open.runExtentAt(500000), 32);
    expect(open.declaredBefore(1000000), 999998 * 32);
    expect(open.uniformFrom, 500001);
    expect(open.measuring([]).declaredBefore(1000000), 1000000 * 32);
    // Out of range, or with no extent to begin with: nothing to except.
    expect(index.measuring([-1, 1000000]), same(index));
  });

  test('other runs are a new structure, other measured items are not', () {
    MzSliverItemRuns make() =>
        MzSliverItemRuns.build((add) => add(10, extent: 32));
    final runs = make();
    final delegate = _delegate(runs);
    expect(delegate.structureChanged(_delegate(runs)), isFalse);
    expect(_delegate(runs, measured: [3]).structureChanged(delegate), isFalse);
    expect(_delegate(make()).structureChanged(delegate), isTrue);
    expect(_delegate(runs, version: 1).structureChanged(delegate), isTrue);
    expect(delegate.uniformItems, isFalse);
    expect(delegate.kindOf(3), MzSliverItemKind.item);
    expect(delegate.extentOf(3), 32);
  });

  test('runs and callbacks that say the same twice are refused', () {
    final runs = MzSliverItemRuns.build((add) => add(10));
    expect(
      () => MzSliverChildBuilderDelegate(
        childCount: 10,
        itemRuns: runs,
        itemKindBuilder: (_) => MzSliverItemKind.item,
        builder: (_, _) => const SizedBox(),
      ),
      throwsAssertionError,
    );
  });
}
