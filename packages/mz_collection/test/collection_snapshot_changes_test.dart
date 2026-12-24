// A snapshot with the changes between two others is what the same acts make
// of it: what a user does before a stored state arrives ends as if done after.

import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Act = void Function(CollectionController<int> rows);

void main() {
  final sorts = [
    for (final id in ['up', 'down'])
      SortOption<int, num>(
        id: id,
        sortIdentifier: (row) => id == 'up' ? row : -row,
      ),
  ];

  CollectionController<int> open([CollectionSnapshot? state]) {
    final rows = CollectionController<int>(
      keyOf: (row) => '$row',
      sort: SortManager<int>(options: sorts),
      group: GroupManager<int>(
        options: [
          GroupOption<int, int>(id: 'k', valueBuilder: (row) => row % 4),
        ],
      ),
    )..addAll([for (var row = 0; row < 8; row++) row]);
    addTearDown(rows.dispose);
    if (state != null) rows.restoreState(state);
    return rows;
  }

  for (final seed in fuzzSeeds(60)) {
    test('changes laid over a snapshot (seed $seed)', () {
      final random = Random(seed);
      // Acts that change what [rows] shows now, each a decision by itself.
      List<_Act> actsOn(CollectionController<int> rows) => [
        for (var row = 0; row < 8; row++)
          if (random.nextInt(3) == 0)
            switch (rows.selection.isSelected('$row')) {
              final selected => (rows) => rows.selection.select(
                '$row',
                state: selected ? .no : .yes,
              ),
            },
        for (var group = 0; group < 4; group++)
          if (random.nextInt(3) == 0)
            switch (!rows.isExpanded('k:$group')) {
              final expanded => (rows) => rows.setExpanded(
                'k:$group',
                expanded: expanded,
              ),
            },
      ];
      CollectionSnapshot after(
        CollectionController<int> rows,
        List<_Act> acts,
      ) {
        for (final act in acts) {
          act(rows);
        }
        return rows.captureState();
      }

      final start = open();
      final from = after(start, actsOn(start));
      final other = open();
      final stored = after(other, actsOn(other));
      final acts = actsOn(start);
      final to = after(start, acts);

      final laid = open(stored.withChanges(from: from, to: to));
      final done = open(stored);
      after(done, acts);
      expect(laid.selection.selectedKeys(), done.selection.selectedKeys());
      expect(
        [for (var k = 0; k < 4; k++) laid.isExpanded('k:$k')],
        [for (var k = 0; k < 4; k++) done.isExpanded('k:$k')],
      );
      expect(stored.withChanges(from: from, to: from), stored);
    });
  }

  test('a sort, and closing everything at once, replace the stored ones', () {
    final other = open()
      ..setExpanded('k:1', expanded: false)
      ..sort!.setCurrentById('up');
    final stored = other.captureState();
    final rows = open();
    final from = rows.captureState();
    rows
      ..sort!.setCurrentById('down')
      ..collapseToLevel(0);
    final laid = stored.withChanges(from: from, to: rows.captureState());
    expect(laid.sort, rows.captureState().sort);
    expect(laid.collapse, rows.captureState().collapse);
  });
}
