import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';

typedef _P = ({String id, String team, int score, String? parent});

_P _p(String id, String team, int score, [String? parent]) =>
    (id: id, team: team, score: score, parent: parent);

final List<_P> _people = [
  _p('a', 'red', 3),
  _p('b', 'blue', 1),
  _p('c', 'red', 2),
  _p('d', 'blue', 4),
];

IndexTableData<_P> _data({bool tree = false, List<_P>? items}) {
  final data = IndexTableData<_P>(
    keyOf: (p) => p.id,
    items: items ?? _people,
    values: {'team': (p) => p.team, 'score': (p) => p.score},
    compare: {'id': (a, b) => b.id.compareTo(a.id)},
    parentKeyOf: tree ? (p) => p.parent : null,
    initiallyExpanded: true,
  );
  addTearDown(data.dispose);
  return data;
}

List<Object?> _keys(IndexTableData<_P> data) => [
  for (var i = 0; i < data.rowCount; i++)
    if (data.isGroupAt(i))
      'group ${data.groupAt(i)!.value}'
    else
      data.rowKey(i),
];

void main() {
  test('reads the rows by index, and an index by key', () {
    final data = _data();
    expect(data.rowCount, 4);
    expect(_keys(data), ['a', 'b', 'c', 'd']);
    expect(data.itemAt(2), _people[2]);
    expect(data.isItemAt(2), isTrue);
    expect(data.indexOfRowKey('c'), 2);
    expect(data.indexOfRowKey('x'), isNull);
    expect(data.indexOfRowKey(3), isNull, reason: 'keys are Strings');
    expect(data.groupRowOf(2), isNull);
    expect(data.treeAt(2), isNull);
  });

  test('a sort by a column value, by a comparator, and a chain', () {
    final data = _data();
    var notified = 0;
    data.addListener(() => notified++);
    final before = data.dataVersion;
    data.sortBy('score');
    expect(_keys(data), ['b', 'c', 'a', 'd']);
    expect(data.dataVersion, isNot(before));
    expect(notified, greaterThan(0));
    data.sortBy('score', descending: true);
    expect(_keys(data), ['d', 'a', 'c', 'b']);
    data.sortBy('id');
    expect(_keys(data), ['d', 'c', 'b', 'a'], reason: 'its own comparator');
    data
      ..sortBy('team')
      ..sortBy('score', add: true);
    expect(data.sortKeys, const [MzSortKey('team'), MzSortKey('score')]);
    expect(_keys(data), ['b', 'd', 'c', 'a']);
    data.clearSort();
    expect(data.sortKeys, isEmpty);
    expect(_keys(data), ['a', 'b', 'c', 'd']);
  });

  test('groups: group rows, the group row of a row, collapse', () {
    final data = _data()..groupBy = ['team'];
    expect(data.groupBy, ['team']);
    // The groups in the order of their values (as the legacy TableData).
    expect(_keys(data), ['group blue', 'b', 'd', 'group red', 'a', 'c']);
    expect(data.isGroupAt(3), isTrue);
    expect(data.itemAt(3), isNull);
    expect(data.rowKey(3), isNull);
    expect(data.groupRowOf(5), 3);
    expect(data.groupRowOf(2), 0);
    expect(data.depthAt(3), 0);
    final red = data.groupAt(3)!.groupId;
    data.setExpanded(red, expanded: false);
    expect(data.isExpanded(red), isFalse);
    expect(_keys(data), ['group blue', 'b', 'd', 'group red']);
    expect(data.indexOfRowKey('a'), isNull, reason: 'in a collapsed group');
    data.groupBy = const [];
    expect(_keys(data), ['a', 'b', 'c', 'd']);
  });

  test('a tree reads its place per row', () {
    final data = _data(
      tree: true,
      items: [_p('r', 'red', 0), _p('k', 'red', 1, 'r')],
    );
    expect(_keys(data), ['r', 'k']);
    expect(data.treeAt(0)!.isBranch, isTrue);
    expect(data.treeAt(1)!.depth, 1);
    data.setExpanded('r', expanded: false);
    expect(_keys(data), ['r']);
  });

  test('the selection is by key, and notifies', () {
    final data = _data();
    var notified = 0;
    data
      ..addListener(() => notified++)
      ..select('c');
    expect(data.isSelected('c'), isTrue);
    expect(notified, 1);
    data.select('c');
    expect(data.isSelected('c'), isFalse);
  });
}
