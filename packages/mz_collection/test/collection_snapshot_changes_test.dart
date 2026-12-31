// What changed between two snapshots, laid over a third: by its name what is
// changed by name, as one what is one choice, and the third's own for the rest.

import 'dart:convert';
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

enum _Size { small, large }

CollectionController<int> _open([CollectionSnapshot? state]) {
  final rows = CollectionController<int>(
    keyOf: (row) => '$row',
    filter: FilterManager<int>(
      filters: [
        Filter<int, int>(id: 'not', test: (row, value) => row != value),
        Filter<int, DateTime>(id: 'since', test: (_, _) => true),
        // Reads what JSON holds, and nothing else.
        Filter<int, _Size>(
          id: 'size',
          test: (_, _) => true,
          valueFromJson: (value) =>
              _Size.values.byName((value! as String).split('.').last),
        ),
      ],
    ),
    sort: SortManager<int>(
      options: [
        for (final id in ['up', 'down'])
          SortOption<int, num>(
            id: id,
            sortIdentifier: (row) => id == 'up' ? row : -row,
          ),
      ],
    ),
    group: GroupManager<int>(
      options: [GroupOption<int, int>(id: 'k', valueBuilder: (row) => row % 4)],
    ),
  )..addAll([for (var row = 0; row < 8; row++) row]);
  addTearDown(rows.dispose);
  if (state != null) rows.restoreState(state);
  return rows;
}

/// The state of [rows], by the names that are taken one by one.
Map<String, String> _shown(CollectionController<int> rows) => {
  'selection': '${rows.selection.selectedKeys().toList()..sort()}',
  'sort': '${rows.sort!.captureState()}',
  for (final filter in rows.filter!.filters) filter.id: '${filter.values}',
  for (var group = 0; group < 4; group++)
    'k:$group': '${rows.captureState().collapse!.groups['k:$group']}',
};

void _change(CollectionController<int> rows, Random random) {
  bool maybe() => random.nextInt(3) == 0;
  for (var row = 0; row < 8; row++) {
    if (maybe()) rows.selection.select('$row', state: .toggle);
  }
  if (maybe()) {
    rows.selection
      ..clear()
      ..select('${random.nextInt(8)}');
  }
  if (maybe()) rows.sort!.setCurrentById(random.nextBool() ? 'up' : 'down');
  for (final (id, values) in [
    ('not', [100, 101]),
    ('since', [DateTime.utc(2026), DateTime.utc(2027)]),
    ('size', _Size.values),
  ]) {
    if (maybe()) {
      rows.filter![id]!.setAll([
        for (final value in values)
          if (random.nextBool()) value,
      ]);
    }
  }
  for (var group = 0; group < 4; group++) {
    if (maybe()) rows.setExpanded('k:$group', expanded: random.nextBool());
  }
}

void main() {
  for (final seed in fuzzSeeds(80)) {
    test('changes laid over a snapshot (seed $seed)', () {
      final random = Random(seed);
      final other = _open();
      _change(other, random);
      final stored = _shown(other);
      var snapshot = other.captureState();
      if (random.nextBool()) {
        snapshot = CollectionSnapshot.fromJson(
          jsonDecode(jsonEncode(snapshot.toJson())) as Map<String, dynamic>,
        );
      }

      final rows = _open();
      if (random.nextBool()) _change(rows, random);
      final before = _shown(rows);
      var from = rows.captureState();
      // A table has no filters before the first one is made.
      if (from.filter!.isEmpty) from = from.copyWith(filter: null);
      _change(rows, random);
      final now = _shown(rows);

      final laid = snapshot.withChanges(from: from, to: rows.captureState());
      expect(_shown(_open(laid)), {
        for (final name in stored.keys)
          name: before[name] == now[name] ? stored[name] : now[name],
      });
      expect(snapshot.withChanges(from: from, to: from), snapshot);
    });
  }

  test('a reader of JSON reads the stored values, and only those', () {
    CollectionController<int> filtered() {
      final rows = CollectionController<int>(
        keyOf: (row) => '$row',
        filter: FilterManager<int>(
          filters: [
            for (final id in ['stored', 'changed'])
              Filter<int, String>(
                id: id,
                test: (_, _) => true,
                valueFromJson: (value) =>
                    value == 'gone' ? null : value! as String,
              ),
          ],
        ),
      );
      addTearDown(rows.dispose);
      return rows;
    }

    final rows = filtered();
    final from = rows.captureState();
    rows.filter!['changed']!.add('gone');
    final laid = filtered()
      ..restoreState(
        CollectionSnapshot(
          filter: FilterSnapshot.fromJson(const {
            'stored': ['gone', 'here'],
            'changed': ['here'],
          }),
        ).withChanges(from: from, to: rows.captureState()),
      );
    expect(laid.filter!['stored']!.values, {'here'});
    expect(laid.filter!['changed']!.values, {'gone'});
  });

  test('a branch closed during the load is closed under the stored filter', () {
    CollectionController<String> tree() {
      final items = CollectionController<String>(
        keyOf: (item) => item,
        parentKeyOf: (item) =>
            item.length == 1 ? null : item.substring(0, item.length - 1),
        filter: FilterManager<String>(
          filters: [Filter<String, String>(id: 'not', test: (i, v) => i != v)],
        ),
      )..addAll(['a', 'aa', 'b', 'bb']);
      addTearDown(items.dispose);
      return items;
    }

    final other = tree();
    other.filter!['not']!.add('x');
    other.setExpanded('b', expanded: false);
    final rows = tree();
    final from = rows.captureState();
    rows.setExpanded('a', expanded: false);
    final laid = tree()
      ..restoreState(
        other.captureState().withChanges(from: from, to: rows.captureState()),
      );
    expect((laid.isExpanded('a'), laid.isExpanded('b')), (false, false));
    expect(laid.filter!['not']!.values, {'x'});
  });

  test('closing everything at once replaces what is stored', () {
    final stored = (_open()..setExpanded('k:1', expanded: false))
        .captureState();
    final rows = _open();
    final from = rows.captureState();
    final to = (rows..collapseToLevel(0)).captureState();
    expect(stored.withChanges(from: from, to: to).collapse, to.collapse);
  });
}
