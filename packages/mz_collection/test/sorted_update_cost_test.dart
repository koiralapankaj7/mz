// An update that moves an item within a sorted section costs the items it
// moves past, not the whole section: in a collection whose sort key has
// many ties (200 values over the rows), moving a row to the next value
// passes one run of ties. Counted, not timed: sort-value reads stand for
// comparisons, and `debugShiftedElements` (assert-only) counts the items
// the patches shift in the structure and the sorted list.

import 'package:mz_collection/mz_collection.dart';
// The shift counter is internal to the package.
import 'package:mz_collection/src/utils/list_utils.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, int salary, String? parent});

/// What [_run] counted per round of 50 updates.
typedef _Cost = ({double reads, double shifts});

const _updates = 50;
const _rounds = 4;

_Cost _run(
  int n, {
  required bool ties,
  required bool batch,
  bool tree = false,
  int step = 0,
}) {
  var reads = 0;
  final sort = SortManager<_Row>()
    ..add(
      ValueSortOption<_Row, int>(
        id: 'salary',
        sortIdentifier: (r) {
          reads++;
          return r.salary;
        },
      ),
      reset: false,
    );
  addTearDown(sort.close);
  int salaryOf(int i) =>
      ties ? 30000 + (i * 7919) % 200 * 500 : (i * 7919) % 100000 * 10;
  final rows = [
    for (var i = 0; i < n; i++) (id: 'r$i', salary: salaryOf(i), parent: null),
  ];
  final controller = CollectionController<_Row>(
    keyOf: (r) => r.id,
    sort: sort,
    parentKeyOf: tree ? (r) => r.parent : null,
  )..addAll(rows);
  addTearDown(controller.dispose);
  final byId = {for (final r in rows) r.id: r};
  var k = 0;
  void round() {
    final updates = <_Row>[];
    for (var j = 0; j < _updates; j++) {
      final r = byId[rows[(k++ * 31) % n].id]!;
      final next = (
        id: r.id,
        salary: r.salary + (step != 0 ? step : (ties ? 500 : 15)),
        parent: null,
      );
      byId[r.id] = next;
      updates.add(next);
    }
    if (batch) {
      controller.upsertAll(updates);
    } else {
      for (final u in updates) {
        controller.update(u.id, (_) => u);
      }
    }
  }

  round(); // The first round builds the key index.
  reads = 0;
  debugShiftedElements = 0;
  for (var i = 0; i < _rounds; i++) {
    round();
  }
  final cost = (
    reads: reads / _rounds,
    shifts: debugShiftedElements / _rounds,
  );
  // Still in order (by salary, then source order).
  final expected = [...byId.values]
    ..sort((a, b) {
      final bySalary = a.salary.compareTo(b.salary);
      return bySalary != 0
          ? bySalary
          : int.parse(
              a.id.substring(1),
            ).compareTo(int.parse(b.id.substring(1)));
    });
  expect(
    [for (final item in controller.root) item.id],
    [for (final r in expected) r.id],
  );
  return cost;
}

void main() {
  for (final batch in [false, true]) {
    final how = batch ? 'upsertAll' : 'update';
    group('$how of 50 sort keys', () {
      test('with ties: cost grows with log n and the tie run, not n', () {
        final small = _run(10000, ties: true, batch: batch);
        final large = _run(100000, ties: true, batch: batch);
        // Comparisons: a few binary searches per update (log 100k / log
        // 10k = 1.25).
        expect(
          large.reads / small.reads,
          lessThan(1.6),
          reason: '$small $large',
        );
        expect(large.reads, lessThan(_updates * 400));
        // Each update moves past one run of ties (n / 200 rows), in its
        // section and in the sorted list.
        expect(large.shifts, lessThan(_updates * 2 * 100000 / 200 * 1.5));
        expect(large.shifts / small.shifts, lessThan(12));
      });

      test('unique keys move a few items', () {
        final small = _run(10000, ties: false, batch: batch);
        final large = _run(100000, ties: false, batch: batch);
        // A few binary searches per update (the 100k rows sit closer, so
        // more of them move).
        expect(small.reads, lessThan(_updates * 400));
        expect(large.reads, lessThan(_updates * 400));
        expect(large.shifts, lessThan(_updates * 50));
      });

      // A batch in an item tree rebuilds (trees have no batch patch).
      if (!batch) {
        test('in an item tree', () {
          final large = _run(100000, ties: true, batch: batch, tree: true);
          expect(large.reads, lessThan(_updates * 400));
          expect(large.shifts, lessThan(_updates * 2 * 100000 / 200 * 1.5));
        });
      }
    });
  }

  test('far moves (across the list) stay correct', () {
    // Every update jumps past most rows: the batch falls back to one merge.
    final cost = _run(10000, ties: true, batch: true, step: 60000);
    expect(cost.shifts, lessThan(_updates * 4 * 10000));
    _run(10000, ties: true, batch: false, step: -60000);
  });
}
