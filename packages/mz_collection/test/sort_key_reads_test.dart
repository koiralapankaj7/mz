// Every sort reads each sort value once per row: the value getters
// (sortIdentifier, comparables, a custom sort's value, a group's
// valueBuilder) run once per item of the sorted list, not once or twice
// per comparison.

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, int rank, String? name, int team, String? parent});

_Row _row(int i, {int? rank, String? name, int? team, String? parent}) => (
  id: 'r$i',
  rank: rank ?? (i * 7919) % 1009,
  name: name,
  team: team ?? i % 3,
  parent: parent,
);

List<_Row> _rows(int count) => [for (var i = 0; i < count; i++) _row(i)];

/// Counts the reads of its sort values.
final class _Reads {
  int count = 0;

  ValueSortOption<_Row, int> byRank({SortOrder order = SortOrder.ascending}) =>
      ValueSortOption<_Row, int>(
        id: 'rank',
        sortOrder: order,
        sortIdentifier: (r) {
          count++;
          return r.rank;
        },
      );

  ValueSortOption<_Row, String> byName() => ValueSortOption<_Row, String>(
    id: 'name',
    sortIdentifier: (r) {
      count++;
      return r.name;
    },
  );
}

SortManager<_Row> _manager(List<SortOption<_Row, dynamic>> sorts) {
  final manager = SortManager<_Row>();
  for (final sort in sorts) {
    manager.add(sort, reset: false);
  }
  addTearDown(manager.close);
  return manager;
}

void main() {
  group('SortManager.sort', () {
    for (final count in [2, 10, 200, 999, 1000, 3000]) {
      test('reads a value once per row ($count rows)', () {
        final reads = _Reads();
        final manager = _manager([reads.byRank()]);
        final sorted = manager.sort(_rows(count));
        expect(reads.count, count);
        for (var i = 1; i < sorted.length; i++) {
          expect(sorted[i - 1].rank <= sorted[i].rank, isTrue);
        }
      });
    }

    test('reads each level once per row in a multi-level sort', () {
      final rank = _Reads();
      final name = _Reads();
      final manager = _manager([
        name.byName(),
        rank.byRank(order: SortOrder.descending),
      ]);
      final rows = [
        for (var i = 0; i < 300; i++) _row(i, name: 'n${i % 7}'),
      ];
      manager.sort(rows);
      expect(name.count, 300);
      expect(rank.count, 300);
    });

    test('reads comparables and custom values once per row', () {
      var comparables = 0;
      var custom = 0;
      final manager = _manager([
        ComparableSortOption<_Row>(
          id: 'team-rank',
          comparables: (r) {
            comparables++;
            return [r.team, r.rank];
          },
        ),
        CustomSortOption<_Row>(
          id: 'custom',
          values: [
            SortValue<_Row>(
              id: 'name',
              value: (r) {
                custom++;
                return r.id;
              },
            ),
          ],
        ),
      ]);
      manager.sort(_rows(250));
      expect(comparables, 250);
      expect(custom, 250);
    });

    test('reverses a multi-level order reading each value once', () {
      final rank = _Reads();
      final name = _Reads();
      final manager = _manager([name.byName(), rank.byRank()]);
      final rows = [
        for (var i = 0; i < 120; i++) _row(i, name: 'n${i % 4}'),
      ];
      final sorted = manager.sort(rows);
      for (final sort in manager.activeSorts) {
        sort.silentUpdate(SortOrder.descending);
      }
      name.count = 0;
      rank.count = 0;
      final reversed = manager.reverseOrder(sorted);
      expect(name.count, 120);
      expect(rank.count, 120);
      expect(reversed, manager.sort(rows));
    });

    test('orders like the comparator at every size', () {
      final random = math.Random(7);
      for (final count in [2, 3, 17, 64, 333, 1000, 1500]) {
        final rows = [
          for (var i = 0; i < count; i++)
            _row(
              i,
              rank: random.nextInt(20),
              name: random.nextInt(9) == 0
                  ? null
                  : ['b', 'B', 'a', 'A', 'c', 'ab'][random.nextInt(6)],
            ),
        ];
        final sorts = <SortOption<_Row, dynamic>>[
          ValueSortOption<_Row, String>(
            id: 'name',
            sortIdentifier: (r) => r.name,
            nullsLast: random.nextBool(),
          ),
          ValueSortOption<_Row, int>(
            id: 'rank',
            sortIdentifier: (r) => r.rank,
            sortOrder: SortOrder.descending,
          ),
          SortOption<_Row, Never>.withComparator(
            id: 'id',
            comparator: (a, b) => a.id.compareTo(b.id),
          ),
        ];
        for (var levels = 1; levels <= sorts.length; levels++) {
          final manager = _manager(sorts.sublist(0, levels));
          final positions = List<int>.generate(count, (i) => i)
            ..sort((a, b) {
              final result = manager.compare(rows[a], rows[b]);
              return result != 0 ? result : a - b;
            });
          expect(
            manager.sort(rows),
            [for (final i in positions) rows[i]],
            reason: '$count rows, $levels levels',
          );
          for (final sort in sorts) {
            sort.silentUpdate(SortOrder.ascending);
          }
          sorts[1].silentUpdate(SortOrder.descending);
        }
      }
    });

    test('orders -0.0 before 0.0 like the comparator at every size', () {
      for (final count in [5, 17, 64, 1500]) {
        for (final order in [SortOrder.ascending, SortOrder.descending]) {
          final values = [
            for (var i = 0; i < count; i++) [0.0, -0.0, 1.5][i % 3],
          ];
          final manager = SortManager<int>();
          addTearDown(manager.close);
          manager.add(
            ValueSortOption<int, double>(
              id: 'value',
              sortOrder: order,
              sortIdentifier: (i) => values[i],
            ),
            reset: false,
          );
          final rows = List<int>.generate(count, (i) => i);
          final expected = [...rows]
            ..sort((a, b) {
              final result = manager.compare(a, b);
              return result != 0 ? result : a - b;
            });
          expect(manager.sort(rows), expected, reason: '$count rows, $order');
        }
      }
    });
  });

  group('CollectionController', () {
    CollectionController<_Row> controller(
      SortManager<_Row> sort, {
      GroupManager<_Row>? group,
      bool tree = false,
    }) {
      final c = CollectionController<_Row>(
        keyOf: (r) => r.id,
        sort: sort,
        group: group,
        parentKeyOf: tree ? (r) => r.parent : null,
        initiallyExpanded: true,
      );
      addTearDown(c.dispose);
      return c;
    }

    test('a sort of a list reads each value once', () {
      final reads = _Reads();
      final sort = _manager([]);
      final c = controller(sort)..addAll(_rows(400));
      sort.add(reads.byRank());
      expect(reads.count, 400);
      expect(c.items.first.rank, 0);
    });

    test('a sort of grouped rows reads each value once', () {
      final reads = _Reads();
      final sort = _manager([]);
      final group = GroupManager<_Row>(
        options: [
          GroupOption<_Row, int>(id: 'team', valueBuilder: (r) => r.team),
        ],
      );
      addTearDown(group.close);
      controller(sort, group: group).addAll(_rows(600));
      sort.add(reads.byRank());
      expect(reads.count, 600);
    });

    test('a sort of tree branches reads each value once', () {
      final reads = _Reads();
      final sort = _manager([]);
      final c = controller(sort, tree: true)
        ..addAll([
          for (var i = 0; i < 300; i++)
            _row(i, parent: i < 10 ? null : 'r${i % 10}'),
        ]);
      sort.add(reads.byRank());
      expect(reads.count, 300);
      expect(c.length, 300);
    });

    test('groups sorted by their sort option read each value once', () {
      var values = 0;
      var keys = 0;
      final group = GroupManager<_Row>(
        options: [
          GroupOption<_Row, int>(
            id: 'bucket',
            valueBuilder: (r) {
              values++;
              return r.rank % 50;
            },
            sortOption: ValueSortOption<int, int>(
              id: 'bucket',
              sortIdentifier: (v) {
                keys++;
                return -v;
              },
            ),
          ),
        ],
      );
      addTearDown(group.close);
      final c = CollectionController<_Row>(keyOf: (r) => r.id, group: group)
        ..addAll(_rows(500));
      addTearDown(c.dispose);
      expect(c.root.childCount, 50);
      expect(values, 500 + 50, reason: 'once per row, then once per group');
      expect(keys, 50);
    });

    test('a batch added to a sorted collection is sorted reading once', () {
      final reads = _Reads();
      final sort = _manager([reads.byRank()]);
      final c = controller(sort)..addAll(_rows(4000));
      reads.count = 0;
      // A batch that sorts after every stored row, so placing it is a
      // binary search per row in the sorted copy and an append in the
      // section: at most 2 * 13 reads per row (4100 < 2^13) to place it,
      // plus the batch's own sort.
      c.addAll([
        for (var i = 0; i < 100; i++)
          _row(5000 + i, rank: 2000 + (i * 37) % 100),
      ]);
      expect(c.length, 4100);
      expect(reads.count, lessThanOrEqualTo(100 + 100 * 2 * 13 + 2 * 13));
    });
  });
}
