// Queued updates cost the items they touch, not the rows the collection
// holds. Counted, not timed: `debugScannedElements` (assert-only) counts
// the items and projection runs that lookups visit one by one.

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
// The scan counter is internal to the package.
import 'package:mz_collection/src/utils/list_utils.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, String name, int v});
typedef _Node = ({String id, String? parent, int v});

const _updates = 50;
const _rounds = 4;

/// Elements scanned per flush of [_updates] queued updates, in a flat
/// collection of [n] rows searched for `an` (the even rows match).
/// [which] picks the rows updated: `hidden`, `shown` or `mixed`.
double _filteredFlush(int n, String which, {bool sorted = false}) {
  final search = SearchFilter<_Row>(valuesRetriever: (r) => [r.name]);
  final sort = sorted
      ? (SortManager<_Row>()..add(
          ValueSortOption<_Row, int>(id: 'v', sortIdentifier: (r) => r.v),
          reset: false,
        ))
      : null;
  final controller =
      CollectionController<_Row>(
        keyOf: (r) => r.id,
        filter: FilterManager<_Row>(filters: [search]),
        sort: sort,
      )..addAll([
        for (var i = 0; i < n; i++)
          (id: 'r$i', name: i.isEven ? 'anna$i' : 'bob$i', v: i),
      ]);
  addTearDown(() {
    controller.dispose();
    sort?.close();
  });
  search.add('an');
  controller.items.length;
  var k = 0;
  int index() {
    final step = k++ * 7919;
    return switch (which) {
      'hidden' => step % (n ~/ 2) * 2 + 1,
      'shown' => step % (n ~/ 2) * 2,
      _ => step % n,
    };
  }

  void round() {
    controller
      ..queueUpdates([
        for (var e = 0; e < _updates; e++)
          () {
            final r = controller['r${index()}']!;
            return (id: r.id, name: r.name, v: r.v);
          }(),
      ])
      ..flushUpdates();
    controller.items.length;
  }

  round(); // The first round builds the key index.
  debugScannedElements = 0;
  for (var i = 0; i < _rounds; i++) {
    round();
  }
  return debugScannedElements / _rounds;
}

/// Elements scanned per flush of [_updates] queued in-place updates in an
/// item tree of [n] rows, three levels like the playground's (every 100th
/// row a root, every 10th a branch under it, the rest leaves), all
/// expanded, read through a [CollectionProjection].
double _treeFlush(int n) {
  final controller =
      CollectionController<_Node>(
        keyOf: (r) => r.id,
        parentKeyOf: (r) => r.parent,
        initiallyExpanded: true,
      )..addAll([
        for (var i = 0; i < n; i++)
          (
            id: 'r$i',
            parent: i % 100 == 0
                ? null
                : i % 10 == 0
                ? 'r${i - i % 100}'
                : 'r${i - i % 10}',
            v: i,
          ),
      ]);
  final projection = CollectionProjection<_Node>(controller: controller);
  addTearDown(() {
    projection.dispose();
    controller.dispose();
  });
  projection.totalSlots;
  var k = 0;
  var updated = 0;
  projection.addChangeListener(() {
    for (final change in projection.changes) {
      if (change is ProjectionUpdate) updated += change.count;
    }
  });
  void round() {
    controller
      ..queueUpdates([
        for (var e = 0; e < _updates; e++)
          () {
            final r = controller['r${k++ * 7919 % n}']!;
            return (id: r.id, parent: r.parent, v: r.v + 1);
          }(),
      ])
      ..flushUpdates();
    projection
      ..totalSlots
      ..getItem(5);
  }

  round(); // The first round indexes the runs.
  debugScannedElements = 0;
  updated = 0;
  for (var i = 0; i < _rounds; i++) {
    round();
  }
  expect(updated, _updates * _rounds, reason: 'one row update per item');
  return debugScannedElements / _rounds;
}

typedef _Staff = ({String id, int dept, int status, int salary});

/// Elements scanned per flush of [_updates] queued updates under a local
/// sort, in [n] rows grouped by two unsorted levels (department, then
/// status, as the playground's), each update a small salary step; with
/// [crossEvery] k, every k-th update also moves its row to another status
/// of its department (1: all of them), the others stay in their group.
double _groupChangeFlush(int n, {required int crossEvery}) {
  final controller =
      CollectionController<_Staff>(
        keyOf: (r) => r.id,
        group: GroupManager<_Staff>(
          options: [
            GroupOption<_Staff, int>(id: 'd', valueBuilder: (r) => r.dept),
            GroupOption<_Staff, int>(id: 'st', valueBuilder: (r) => r.status),
          ],
        ),
        sort: SortManager<_Staff>(
          options: [
            ValueSortOption<_Staff, int>(
              id: 's',
              sortIdentifier: (r) => r.salary,
            ),
          ],
        ),
      )..addAll([
        for (var i = 0; i < n; i++)
          (
            id: 'r$i',
            dept: i % 8,
            status: (i ~/ 8) % 5,
            salary: (i * 7919) % 200000,
          ),
      ]);
  addTearDown(controller.dispose);
  var rebuilt = 0;
  controller.addChangeListener(() {
    if (controller.changes.any((e) => e is CollectionRebuilt)) rebuilt++;
  });
  var k = 0;
  void round() {
    controller
      ..queueUpdates([
        for (var e = 0; e < _updates; e++)
          () {
            final r = controller['r${k * 7919 % n}']!;
            final cross = k++ % crossEvery == 0;
            return (
              id: r.id,
              dept: r.dept,
              status: cross ? (r.status + 1) % 5 : r.status,
              salary: r.salary + 500,
            );
          }(),
      ])
      ..flushUpdates();
  }

  round(); // The first round reads each group's first rank once.
  debugScannedElements = 0;
  for (var i = 0; i < _rounds; i++) {
    round();
  }
  expect(rebuilt, 0, reason: 'the flushes are patches');
  return debugScannedElements / _rounds;
}

/// Elements scanned by the first 12 flushes of [_updates] live updates
/// after the structure is built, as the playground's group=2 sort=multi
/// feed: grouped by department (unsorted), then by status (a sorted
/// level), sorted by department and salary; 1 update in 20 moves its row
/// to another status, which asks its department's first rank.
int _firstRankFlushes(int n) {
  final controller =
      CollectionController<_Staff>(
        keyOf: (r) => r.id,
        group: GroupManager<_Staff>(
          options: [
            GroupOption<_Staff, int>(id: 'd', valueBuilder: (r) => r.dept),
            GroupOption<_Staff, int>(
              id: 'st',
              valueBuilder: (r) => r.status,
              sortOption: ValueSortOption<int, int>(
                id: 'order',
                sortIdentifier: (status) => status,
              ),
            ),
          ],
        ),
        sort: SortManager<_Staff>(
          options: [
            ValueSortOption<_Staff, int>(
              id: 'dept',
              sortIdentifier: (r) => r.dept,
            ),
            ValueSortOption<_Staff, int>(
              id: 'salary',
              sortIdentifier: (r) => r.salary,
              sortOrder: SortOrder.descending,
            ),
          ],
        ),
      )..addAll([
        for (var i = 0; i < n; i++)
          (
            id: 'r$i',
            dept: (i * 31) % 8,
            status: (i * 17 ~/ 3) % 5,
            salary: (i * 7919) % 200000,
          ),
      ]);
  addTearDown(controller.dispose);
  var rebuilt = 0;
  controller.addChangeListener(() {
    if (controller.changes.any((e) => e is CollectionRebuilt)) rebuilt++;
  });
  final random = math.Random(3);
  controller.items.length;
  debugScannedElements = 0;
  for (var k = 0; k < 12; k++) {
    controller
      ..queueUpdates([
        for (var e = 0; e < _updates; e++)
          () {
            final r = controller['r${random.nextInt(n)}']!;
            return (
              id: r.id,
              dept: r.dept,
              status: random.nextInt(20) == 0 ? random.nextInt(5) : r.status,
              salary: math.max(
                1000,
                r.salary + (random.nextInt(21) - 10) * 500,
              ),
            );
          }(),
      ])
      ..flushUpdates();
    controller.items.length;
  }
  expect(rebuilt, 0, reason: 'the flushes are patches');
  return debugScannedElements;
}

void main() {
  group('a queued update with a search on', () {
    for (final sorted in [false, true]) {
      for (final which in ['hidden', 'shown', 'mixed']) {
        test('of $which rows scans nothing (sorted: $sorted)', () {
          final small = _filteredFlush(10000, which, sorted: sorted);
          final large = _filteredFlush(100000, which, sorted: sorted);
          // The counts, for the report of a run.
          // ignore: avoid_print
          print('SCANS filtered $which sorted=$sorted: $small / $large');
          expect(large, 0, reason: '10k: $small, 100k: $large per flush');
        });
      }
    }

    test('removing hidden rows scans nothing', () {
      for (final n in [10000, 100000]) {
        final search = SearchFilter<_Row>(valuesRetriever: (r) => [r.name]);
        final controller =
            CollectionController<_Row>(
              keyOf: (r) => r.id,
              filter: FilterManager<_Row>(filters: [search]),
            )..addAll([
              for (var i = 0; i < n; i++)
                (id: 'r$i', name: i.isEven ? 'anna$i' : 'bob$i', v: i),
            ]);
        addTearDown(controller.dispose);
        search.add('an');
        controller.items.length;
        debugScannedElements = 0;
        for (var i = 0; i < _updates; i++) {
          controller.remove('r${i * 2 + 1}');
        }
        expect(controller.containsKey('r1'), isFalse);
        expect(controller.items.length, n ~/ 2);
        expect(debugScannedElements, 0, reason: '$n rows');
      }
    });
  });

  for (final crossEvery in [1, 20]) {
    test('a sorted update that changes an unsorted group reads no group '
        '(1 in $crossEvery)', () {
      final small = _groupChangeFlush(10000, crossEvery: crossEvery);
      final large = _groupChangeFlush(100000, crossEvery: crossEvery);
      // The counts, for the report of a run.
      // ignore: avoid_print
      print('SCANS group change 1/$crossEvery: $small / $large');
      // Each update finds its item by a binary search; the groups it
      // leaves and joins answer their first rank without a read.
      expect(large, lessThan(_updates * 4), reason: '10k: $small per flush');
      expect(large, lessThanOrEqualTo(small * 2 + _updates));
    });
  }

  test('the first flushes under a sort find each first rank without '
      'reading the sections', () {
    final small = _firstRankFlushes(10000);
    final large = _firstRankFlushes(100000);
    // The counts, for the report of a run.
    // ignore: avoid_print
    print('SCANS first flushes: $small / $large');
    // Each update finds its item by a binary search; a department's first
    // rank is the rank of its first item in source order, found among the
    // first rows, not by reading its 12,500 sorted items.
    expect(large, lessThanOrEqualTo(small * 2 + 1000));
    expect(large, lessThan(12 * _updates * 8));
  });

  test('a queued update in an item tree read by a projection scans '
      'nothing', () {
    final small = _treeFlush(10000);
    final large = _treeFlush(100000);
    // The counts, for the report of a run.
    // ignore: avoid_print
    print('SCANS tree: $small / $large');
    expect(large, 0, reason: '10k: $small, 100k: $large per flush');
  });

  test('tree updates report the rows of the items, around collapsed '
      'branches, inserts and removals', () {
    final controller =
        CollectionController<_Node>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          initiallyExpanded: true,
        )..addAll([
          for (var i = 0; i < 300; i++)
            (
              id: 'r$i',
              parent: i % 100 == 0
                  ? null
                  : i % 10 == 0
                  ? 'r${i - i % 100}'
                  : 'r${i - i % 10}',
              v: i,
            ),
        ]);
    final projection = CollectionProjection<_Node>(controller: controller);
    addTearDown(() {
      projection.dispose();
      controller.dispose();
    });
    projection.totalSlots;
    controller.setExpanded('r110', expanded: false);
    projection.totalSlots;
    expect(projection.indexOfKey('r115'), -1, reason: 'r110 collapsed');
    for (final step in [
      () => controller.add((id: 'n1', parent: 'r20', v: 0)),
      () => controller.remove('r33'),
      () => controller.add((id: 'n2', parent: null, v: 0)),
      () {},
    ]) {
      step();
      final keys = ['r21', 'r115', 'r110', 'r209', 'r100', 'n1', 'r2'];
      controller
        ..queueUpdates([
          for (final key in keys)
            if (controller[key] case final r?)
              (id: r.id, parent: r.parent, v: r.v + 1),
        ])
        ..flushUpdates();
      final rows = projection.changes
          .whereType<ProjectionUpdate>()
          .map((u) => u.index)
          .toSet();
      final expected = {
        for (final key in keys)
          if (projection.indexOfKey(key) case final at when at >= 0) at,
      };
      expect(rows, expected);
      expect(
        [for (final at in rows) projection.getItem(at)!.id],
        containsAll(['r21', 'r209', 'r2']),
      );
    }
  });
}
