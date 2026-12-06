import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/utils/list_utils.dart';
import 'package:test/test.dart';

typedef _Row = ({String id, int a, int b, int v});

/// [CollectionController.move] patches the structure in place (a removal
/// and an insertion), as a rebuild of the moved source order shows it.
void main() {
  test('moving one item reports a removal and an insertion', () {
    final c = CollectionController<_Row>(
      keyOf: (r) => r.id,
    )..addAll([for (var i = 0; i < 100000; i++) (id: 'r$i', a: 0, b: 0, v: i)]);
    final p = CollectionProjection<_Row>(controller: c);
    addTearDown(() {
      p.dispose();
      c.dispose();
    });
    p.totalSlots;
    final seen = <List<CollectionChange>>[];
    c.addChangeListener(() => seen.add(c.changes));
    debugShiftedElements = 0;
    for (var k = 0; k < 20; k++) {
      c.move(2 + k, 3 + k);
      expect(p.changes, [
        ProjectionRemove(2 + k, 1),
        ProjectionInsert(3 + k, 1),
      ]);
    }
    // Only the items between the two places shift (source list, section).
    expect(debugShiftedElements, 20 * 2);
    expect(seen, hasLength(20));
    for (final changes in seen) {
      expect(changes, [
        isA<CollectionItemRemoved>(),
        isA<CollectionItemInserted>(),
      ]);
    }
    expect(
      [for (final r in c.sourceItems.take(24)) r.id],
      ['r0', 'r1', for (var i = 3; i < 23; i++) 'r$i', 'r2', 'r23'],
    );
    expect(p.indexOfKey('r2'), 22);
  });

  CollectionController<_Row> make({
    required int groups,
    required bool sortedGroups,
    required bool sorted,
    required bool filtered,
    List<_Row> rows = const [],
  }) => CollectionController<_Row>(
    keyOf: (r) => r.id,
    group: groups == 0
        ? null
        : GroupManager<_Row>(
            options: [
              GroupOption<_Row, int>(
                id: 'a',
                valueBuilder: (r) => r.a,
                sortOption: sortedGroups
                    ? ValueSortOption<int, int>(
                        id: 'ga',
                        sortIdentifier: (v) => v,
                      )
                    : null,
              ),
              if (groups > 1)
                GroupOption<_Row, int>(
                  id: 'b',
                  valueBuilder: (r) => r.b,
                  order: 1,
                ),
            ],
          ),
    sort: sorted
        ? SortManager<_Row>(
            options: [
              ValueSortOption<_Row, int>(
                id: 'v',
                sortIdentifier: (r) => r.v ~/ 3,
              ),
            ],
          )
        : null,
    filter: filtered
        ? (FilterManager<_Row>(
            filters: [
              Filter<_Row, int>(id: 'odd', test: (r, _) => r.v % 5 != 0),
            ],
          )..['odd']!.add(0))
        : null,
  )..addAll(rows);

  List<Object> shape(Node<_Row> node) => [
    node.id,
    [for (var i = 0; i < node.length; i++) node.at(i).id],
    for (final child in node.children) shape(child),
  ];

  for (final groups in [0, 1, 2]) {
    for (final sortedGroups in [false, true]) {
      if (groups == 0 && sortedGroups) continue;
      for (final sorted in [false, true]) {
        for (final filtered in [false, true]) {
          final name =
              'groups $groups${sortedGroups ? ' sorted' : ''}, '
              'sort $sorted, filter $filtered';
          test('random moves match a rebuild: $name', () {
            final random = math.Random(name.hashCode);
            final c = make(
              groups: groups,
              sortedGroups: sortedGroups,
              sorted: sorted,
              filtered: filtered,
              rows: [
                for (var i = 0; i < 60; i++)
                  (
                    id: '$i',
                    a: random.nextInt(4),
                    b: random.nextInt(3),
                    v: random.nextInt(30),
                  ),
              ],
            );
            final projection = CollectionProjection<_Row>(controller: c);
            addTearDown(() {
              projection.dispose();
              c.dispose();
            });
            projection.totalSlots;
            var rebuilt = 0;
            c.addChangeListener(() {
              if (c.changes.any((e) => e is CollectionRebuilt)) rebuilt++;
            });
            for (var step = 0; step < 200; step++) {
              final from = random.nextInt(c.length);
              final to = random.nextBool()
                  ? random.nextInt(c.length)
                  : (from + random.nextInt(3) - 1).clamp(0, c.length - 1);
              c.move(from, to);
              final fresh = make(
                groups: groups,
                sortedGroups: sortedGroups,
                sorted: sorted,
                filtered: filtered,
                rows: c.sourceItems,
              );
              expect(shape(c.root), shape(fresh.root), reason: 'step $step');
              expect(
                [for (final r in c.items) r.id],
                [for (final r in fresh.items) r.id],
                reason: 'step $step',
              );
              final again = CollectionProjection<_Row>(controller: c);
              expect(projection.totalSlots, again.totalSlots);
              for (var i = 0; i < again.totalSlots; i++) {
                expect(
                  projection.slotIdAt(i),
                  again.slotIdAt(i),
                  reason: 'step $step slot $i',
                );
              }
              again.dispose();
              fresh.dispose();
            }
            expect(rebuilt, 0);
          });
        }
      }
    }
  }
}
