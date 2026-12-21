// README.md's Dart snippets compile and do what their text says. Each
// ```dart block of the README is in this file, line for line (indentation
// aside, and a block's leading imports among this file's; the first test
// checks it), so the analyzer and the test run check
// it. Edit a snippet in both places.
//
// The other cases check the samples' behaviour: the app's selected rows
// (MzTableSelection's sample), a header tap sorting through onSort (the
// README's builder sample) and a column panel beside a table with a
// controller (the README's MzTableController paragraph).

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import 'support/feature_table.dart';
import 'support/semantics.dart';

// README, The smallest table.
class Person {
  const Person(this.id, this.name, this.age);
  final int id;
  final String name;
  final int age;
}

const people = [Person(1, 'Carol', 41), Person(2, 'Alice', 30)];

final columns = <MzColumnNode>[
  MzColumn(id: 'name', title: 'Name', text: (row) => people[row].name),
  MzColumn(
    id: 'age',
    title: 'Age',
    width: const MzColumnWidth.fixed(80),
    text: (row) => '${people[row].age}',
  ),
];

Widget peopleTable() => MzTable.builder(
  rowCount: people.length,
  rowKey: (row) => people[row].id,
  columns: columns,
);

// README, Auto-fit columns.
class PersonBadge extends StatelessWidget {
  const PersonBadge(this.person, {super.key});
  final Person person;

  @override
  Widget build(BuildContext context) => Text(person.name);
}

final nameColumn = MzColumn(
  id: 'name',
  title: 'Name',
  width: const MzColumnWidth.fit(),
  measure: (measure, row) => 32 + measure.text(people[row].name),
  cellBuilder: (context, cell) => PersonBadge(people[cell.row]),
);

// README, Features.
class Order {
  const Order(this.id, this.customer);
  final int id;
  final String customer;
}

class OrdersTable extends StatefulWidget {
  const OrdersTable({required this.orders, super.key});

  final List<Order> orders;

  @override
  State<OrdersTable> createState() => _OrdersTableState();
}

class _OrdersTableState extends State<OrdersTable> {
  late final orderColumns = <MzColumnNode>[
    MzColumn(
      id: 'id',
      title: 'Order',
      pin: MzColumnPin.leading,
      text: (row) => '${_shown[row].id}',
    ),
    MzColumn(
      id: 'customer',
      title: 'Customer',
      text: (row) => _shown[row].customer,
    ),
  ];

  List<MzSortKey> _sort = const [];
  late List<Order> _shown = widget.orders;

  void _onSort(MzSortChange change) => setState(() {
    _sort = change.keys;
    _shown = [...widget.orders];
    if (_sort.firstOrNull case MzSortKey(columnId: 'customer', :final order)) {
      _shown.sort((a, b) => a.customer.compareTo(b.customer));
      if (order == MzSortOrder.descending) _shown = [..._shown.reversed];
    }
  });

  @override
  Widget build(BuildContext context) => MzTable.builder(
    rowCount: _shown.length,
    rowKey: (row) => _shown[row].id,
    // A sort makes a new list: the rows changed.
    dataVersion: _shown,
    columns: orderColumns,
    itemExtent: 36,
    sorting: MzTableSorting(sortKeys: _sort, onSort: _onSort),
    navigation: const MzTableNavigation.cells(),
  );
}

// README, Custom input fields, edit triggers, saving & interactive tooltips.
Widget editablePeopleTable({
  required Map<Object, Set<Object>> savingCells,
  required ValueChanged<MzCellEditEvent> handleEdit,
  required void Function(Object? rowKey, Object columnId) retrySave,
}) => MzTableTheme.merge(
  data: MzTableThemeData(
    cellTheme: MzTableCellThemeData(
      editableCellStyle: MzCellStyle.inputField(
        borderColor: const Color(0xFFCBD5E1),
        hoverBorderColor: const Color(0xFF2563EB),
        borderRadius: const BorderRadius.all(Radius.circular(6)),
      ),
      editableCellInset: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    ),
  ),
  child: MzTable.builder(
    rowCount: people.length,
    rowKey: (row) => people[row].id,
    columns: [
      MzColumn(
        id: 'name',
        title: 'Name',
        text: (row) => people[row].name,
        editor: (context, cell, draft) => MzCellEditorHost(
          cell: cell,
          draft: draft,
          builder: (context, editor) => TextField(
            focusNode: editor.focusNode,
            controller: editor.textController,
            onSubmitted: (_) => editor.commit(),
            decoration: const InputDecoration(isDense: true),
          ),
        ),
      ),
    ],
    editing: MzTableEditing(
      trigger: MzEditTrigger.tap,
      selectAllOnEdit: true,
      tabToEditable: true,
      enterMove: MzEnterMove.down,
      saving: savingCells,
      savingStyle: MzCellSavingStyle.line,
      onEdit: handleEdit,
    ),
    tooltips: MzCellTooltips(
      interactive: true,
      waitDuration: const Duration(milliseconds: 120),
      builder: (context, details) {
        if (!details.isSaving && details.validation == null) return null;
        return DecoratedBox(
          decoration: const BoxDecoration(color: Color(0xFF1E293B)),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  details.isSaving ? 'Saving…' : details.validation!.message,
                ),
                GestureDetector(
                  onTap: () {
                    retrySave(details.rowKey, details.columnId);
                    details.dismiss();
                  },
                  child: const Text(' Retry'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  ),
);

// README, Opt-in Timeline & Gantt Column.
Widget timelineTable(
  List<({int id, String title, DateTime start, DateTime end})> tasks,
) => MzTimeline(
  start: DateTime(2026),
  end: DateTime(2026, 3, 31),
  child: MzTimelineWheelZoom(
    child: Builder(
      builder: (context) => MzTable.builder(
        rowCount: tasks.length,
        rowKey: (row) => tasks[row].id,
        itemExtent: 40,
        columns: [
          MzColumn(
            id: 'title',
            title: 'Task',
            pin: MzColumnPin.leading,
            text: (row) => tasks[row].title,
          ),
          MzTimeline.column(
            controller: MzTimeline.of(context),
            barOf: (row) => MzTimelineBar(
              start: tasks[row].start,
              end: tasks[row].end,
              label: tasks[row].title,
            ),
          ),
        ],
      ),
    ),
  ),
);

List<String> _lines(String text) => [
  for (final line in text.split('\n'))
    if (line.trim().isNotEmpty) line.trim(),
];

/// Whether [lines] hold [snippet]: its leading imports among this file's
/// own, and the rest line for line.
bool _holds(List<String> lines, List<String> snippet) {
  final imports = snippet.takeWhile((line) => line.startsWith('import '));
  final hasMaterialUi = lines.contains(
    "import 'package:material_ui/material_ui.dart';",
  );
  bool hasImport(String line) =>
      lines.contains(line) ||
      (hasMaterialUi && line == "import 'package:flutter/widgets.dart';");
  if (!imports.every(hasImport)) return false;
  final code = snippet.skip(imports.length).toList();
  if (code.isEmpty) return true;
  for (var i = 0; i + code.length <= lines.length; i++) {
    var j = 0;
    while (j < code.length && lines[i + j] == code[j]) {
      j++;
    }
    if (j == code.length) return true;
  }
  return false;
}

/// The names the table shows, top to bottom: each painted cell's node
/// sits under its row's ("Row 1 of 2").
List<String> _names(WidgetTester tester) {
  String? rowOf(String name) {
    for (
      var node = find.semantics.byLabel(name).evaluate().single.parent;
      node != null;
      node = node.parent
    ) {
      if (node.label.startsWith('Row ')) return node.label;
    }
    return null;
  }

  return [
    for (var row = 1; row <= people.length; row++)
      for (final person in people)
        if (rowOf(person.name) == 'Row $row of ${people.length}') person.name,
  ];
}

/// Taps the row showing [name].
Future<void> _tapRow(
  WidgetTester tester,
  String name, {
  double top = 56,
}) async {
  final row = people.indexWhere((person) => person.name == name);
  await tester.tapAt(
    tester.getTopLeft(find.byType(MzTable)) +
        Offset(100, top + 40.0 * row + 20),
  );
  await tester.pump(kDoubleTapTimeout);
}

void main() {
  test("README.md's Dart snippets are in this file", () {
    final readme = File('README.md').readAsStringSync();
    final snippets = [
      for (final m in RegExp(
        r'```dart\n(.*?)```',
        dotAll: true,
      ).allMatches(readme))
        m[1]!,
    ];
    expect(snippets, hasLength(6));
    final source = _lines(File('test/readme_test.dart').readAsStringSync());
    for (final snippet in snippets) {
      expect(_holds(source, _lines(snippet)), isTrue, reason: snippet);
    }
  });

  testWidgets("the README's tables show their rows", (tester) async {
    final semantics = tester.ensureSemantics();
    Widget host(Widget table) => MaterialApp(
      builder: MzMaterialTableTheme.builder,
      home: Scaffold(body: table),
    );
    await tester.pumpWidget(host(peopleTable()));
    expect(find.semantics.byLabel('Carol'), findsOne);

    await tester.pumpWidget(
      host(const OrdersTable(orders: [Order(1, 'Acme'), Order(2, 'Initech')])),
    );
    expect(find.semantics.byLabel('Initech'), findsOne);
    await tapHeader(tester, 'customer');
    await tester.pump();
    final state = tester.state<_OrdersTableState>(find.byType(OrdersTable));
    expect(state._sort.single.columnId, 'customer');
    // The app sorted its orders: Acme before Initech.
    expect([for (final o in state._shown) o.customer], ['Acme', 'Initech']);

    await tester.pumpWidget(
      host(
        editablePeopleTable(
          savingCells: const {
            1: {'name'},
          },
          handleEdit: (_) {},
          retrySave: (_, _) {},
        ),
      ),
    );
    expect(find.semantics.byLabel('Carol'), findsOne);

    await tester.pumpWidget(
      host(
        timelineTable([
          (
            id: 1,
            title: 'Design',
            start: DateTime(2026, 1, 5),
            end: DateTime(2026, 1, 16),
          ),
        ]),
      ),
    );
    expect(find.semantics.byLabel(RegExp('^Design')), findsOne);

    semantics.dispose();
  });

  testWidgets('the selection sample selects rows its button clears', (
    tester,
  ) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    // MzTableSelection's sample: the app owns the selected rows.
    var selected = MzSelectedRows.none;
    await tester.pumpWidget(
      MaterialApp(
        builder: MzMaterialTableTheme.builder,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                TextButton(
                  onPressed: () =>
                      setState(() => selected = MzSelectedRows.none),
                  child: const Text('Clear selection'),
                ),
                Expanded(
                  child: MzTable.builder(
                    rowCount: people.length,
                    rowKey: (row) => people[row].id,
                    columns: columns,
                    controller: controller,
                    selection: MzTableSelection.rows(
                      selected: selected,
                      onChanged: (change) =>
                          setState(() => selected = change.applyTo(selected)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // The rows as given: Carol, then Alice.
    await _tapRow(tester, 'Alice', top: 40);
    expect(selected.keys, {2});
    await tester.tap(find.text('Clear selection'));
    await tester.pump();
    expect(selected.isEmpty, isTrue);
  });

  testWidgets("the README's builder sample sorts on a header tap", (
    tester,
  ) async {
    await withSemantics(tester, () async {
      var shown = [...people];
      var sort = const <MzSortKey>[];
      await tester.pumpWidget(
        MaterialApp(
          builder: MzMaterialTableTheme.builder,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => MzTable.builder(
                rowCount: shown.length,
                rowKey: (row) => shown[row].id,
                columns: [
                  MzColumn(
                    id: 'name',
                    title: 'Name',
                    pin: MzColumnPin.leading,
                    text: (row) => shown[row].name,
                  ),
                ],
                itemExtent: 36,
                sorting: MzTableSorting(
                  sortKeys: sort,
                  onSort: (request) => setState(() {
                    sort = request.keys;
                    final key = sort.firstOrNull;
                    shown = [...people];
                    if (key != null && key.columnId == 'name') {
                      shown.sort((a, b) => a.name.compareTo(b.name));
                      if (key.order == MzSortOrder.descending) {
                        shown = shown.reversed.toList();
                      }
                    }
                  }),
                ),
                navigation: const MzTableNavigation.cells(),
              ),
            ),
          ),
        ),
      );
      expect(_names(tester), ['Carol', 'Alice']);
      await tapHeader(tester, 'name');
      await tester.pumpAndSettle();
      expect(_names(tester), ['Alice', 'Carol']);
    });
  });

  testWidgets('a column panel beside a table with a controller lays out', (
    tester,
  ) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: MzMaterialTableTheme.builder,
        home: Scaffold(
          body: Row(
            children: <Widget>[
              Expanded(
                child: MzTable.builder(
                  rowCount: people.length,
                  controller: controller,
                  columns: columns,
                ),
              ),
              SizedBox(width: 280, child: MzColumnPanel(columns: columns)),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byType(MzColumnPanel),
        matching: find.text('Name'),
      ),
      findsOneWidget,
    );
  });
}
