import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';

class Person {
  const Person(this.id, this.name, this.team, this.age);
  final int id;
  final String name;
  final String team;
  final int age;
}

final people = [
  const Person(1, 'Carol', 'Ops', 41),
  const Person(2, 'Alice', 'Dev', 30),
  const Person(3, 'Bob', 'Dev', 25),
];

/// A column reads the row it paints by index, as `ListView.builder`'s
/// itemBuilder does: here row `i` is `people[i]`.
final columns = <MzColumnNode>[
  MzColumn(
    id: 'name',
    title: 'Name',
    pin: MzColumnPin.leading,
    text: (row) => people[row].name,
  ),
  MzColumn(
    id: 'age',
    title: 'Age',
    width: const MzColumnWidth.fixed(80),
    numeric: true,
    value: (row) => people[row].age,
    text: (row) => '${people[row].age}',
  ),
];

/// The app sorts and selects; the table shows the result and reports.
Widget peopleTable({
  required List<MzSortKey> sort,
  required ValueChanged<MzSortChange> onSort,
  required MzSelectedRows selected,
  required ValueChanged<MzRowSelectionChange> onSelected,
}) => MzTable.builder(
  rowCount: people.length,
  // Keys let the selection and the cursor follow a row when rows move.
  rowKey: (row) => people[row].id,
  indexOfRowKey: (key) => switch (people.indexWhere((p) => p.id == key)) {
    -1 => null,
    final row => row,
  },
  columns: columns,
  sorting: MzTableSorting(sortKeys: sort, onSort: onSort),
  selection: MzTableSelection.rows(selected: selected, onChanged: onSelected),
  navigation: const MzTableNavigation.cells(),
);

/// The rows grouped by team, as laid out: a team's name (its group row),
/// then its people.
final teamRows = <Object>[
  for (final team in {for (final p in people) p.team}) ...[
    team,
    ...people.where((p) => p.team == team),
  ],
];

/// Which of [teamRows] are group rows, and how many rows each group has: made
/// with them and kept.
final teamRuns = MzTableRowRuns.build((add) {
  for (final team in {for (final p in people) p.team}) {
    add(1, kind: const MzTableRowKind.group(level: 0));
    add(people.where((p) => p.team == team).length);
  }
});

/// Group rows come from the delegate: a group row, then its rows.
MzTableDelegate groupedByTeam() => MzTableBuilderDelegate(
  rowCount: teamRows.length,
  rowKey: (i) => switch (teamRows[i]) {
    final Person p => p.id,
    final team => 'team:$team',
  },
  rowRuns: teamRuns,
  groupAt: (i) => switch (teamRows[i]) {
    final String team => MzTableGroup(
      key: 'team:$team',
      columnId: 'team',
      value: team,
      depth: 0,
      count: people.where((p) => p.team == team).length,
      collapsed: false,
    ),
    _ => null,
  },
);

void main() {
  final table = peopleTable(
    sort: const [MzSortKey('age', MzSortOrder.descending)],
    onSort: (request) {},
    selected: const MzSelectedRows({2}),
    onSelected: (change) {},
  );
  assert(table is MzTable, 'a box table over the list');

  // The selection is the app's value: keys, or all but some keys.
  assert(const MzSelectedRows({2}).contains(2), 'row 2 is selected');
  assert(
    const MzSelectedRows.allExcept({3}).contains(1),
    'all but row 3 is selected',
  );

  // A column's id defaults to its title.
  assert(const MzColumn(title: 'Team').id == 'Team', 'id from title');

  final grouped = groupedByTeam();
  assert(grouped.rowKindAt(0).isGroup, 'the first row is a group row');
  assert(grouped.rowKindAt(1).isRow, 'then a data row');
  assert(grouped.groupAt(0)!.count == 1, 'Ops has one person');

  // The columns are the app's: a resize, move, pin or hide reports its End
  // and the app applies it to its own list.
  final resized = const MzColumnResizeEnd(
    columnId: 'age',
    widths: {'age': 120},
    reason: MzColumnResizeReason.drag,
  ).applyTo(columns);
  assert(
    (resized[1] as MzColumn).width == const MzColumnWidth.fixed(120),
    'the app keeps the new width',
  );
}
