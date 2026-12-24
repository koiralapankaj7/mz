import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/edit_harness.dart';
import '../support/table_harness.dart';

MzColumn _col(String id, {double width = 80, bool check = false}) => MzColumn(
  id: id,
  width: MzColumnWidth.fixed(width),
  text: (row) => '$id$row',
  editor: check
      ? (context, cell, draft) => MzCellCheckboxEditor(cell: cell, draft: draft)
      : textEditor,
);

/// A table whose columns a..d edit; [hidden] makes column b no cell the
/// keys stop at: 'zero' (no width), 'minimized', and row 2 is disabled
/// with 'disabled'; with 'span' row 1's cell a covers b and c.
class _Table {
  _Table(this.hidden, {this.check = false});
  final String hidden;
  final bool check;
  late MzTableController c;
  final edits = <MzCellEditEnd>[];

  List<MzColumn> get columns => [
    for (final id in ['a', 'b', 'c', 'd'])
      _col(
        id,
        width: hidden == 'zero' && id == 'b' ? 0 : 80,
        check: check,
      ).copyWith(minimized: hidden == 'minimized' && id == 'b'),
  ];

  Future<void> pump(WidgetTester tester) async {
    c = MzTableController();
    addTearDown(c.dispose);
    await pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 300,
          child: MzTable.builder(
            rowCount: 4,
            rowKey: (i) => i,
            controller: c,
            columns: columns,
            itemExtent: editRowHeight,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(onEdit: onCommit(edits.add)),
            style: hidden == 'disabled'
                ? MzTableStyle(
                    row: (i) =>
                        i == 2 ? const MzRowStyle(enabled: false) : null,
                  )
                : null,
            mergedCells: hidden == 'span'
                ? MzMergedCells(
                    columnSpan: (index, column) =>
                        index == 1 && column.id == 'a' ? 3 : 1,
                  )
                : null,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Opens the editor of the cell at row [row], column [column].
  Future<void> edit(WidgetTester tester, int row, String column) async {
    c.cursor.value = MzCellPosition(
      row: row,
      rowKey: row,
      column: column,
      active: true,
    );
    await tester.pump();
    await tester.pump();
    expect(at, (row, column));
  }

  (int?, Object?) get at => (c.cursor.value?.row, c.cursor.value?.column);
}

Future<void> _shiftTab(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  await tester.pump();
  await tester.pump();
}

// Ported from test/legacy/cell_row/mz_cell_row_hover_sync_test.dart ("the
// active cell keeps its column when the columns move"): the open editor
// stays on its column as the app moves it, and as it moves another
// column before it.
void _movesKeepTheEditor() {
  testWidgets('the open editor keeps its column when the columns move', (
    tester,
  ) async {
    final c = MzTableController();
    addTearDown(c.dispose);
    var order = ['a', 'b', 'c'];
    late StateSetter setState;
    await pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 300,
          child: StatefulBuilder(
            builder: (context, set) {
              setState = set;
              return MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                controller: c,
                columns: [for (final id in order) _col(id)],
                itemExtent: editRowHeight,
                navigation: const MzTableNavigation.cells(),
                editing: MzTableEditing(onEdit: (_) {}),
              );
            },
          ),
        ),
      ),
    );
    c.cursor.value = const MzCellPosition(
      row: 1,
      rowKey: 1,
      column: 'a',
      active: true,
    );
    await tester.pump();
    String editorText() =>
        tester.widget<EditableText>(find.byType(EditableText)).controller.text;
    expect(editorText(), 'a1');
    // The edited column moves, then another one moves before it.
    for (final next in [
      ['b', 'c', 'a'],
      ['c', 'b', 'a'],
    ]) {
      setState(() => order = next);
      await tester.pump();
      expect(find.byType(EditableText), findsOneWidget);
      expect(editorText(), 'a1');
      expect(c.cursor.value?.column, 'a');
    }
  });
}

class _S1Item {
  _S1Item(this.id, this.name);
  final int id;
  String name;
  bool done = false;
}

List<MzColumnNode> _s1Columns(List<_S1Item> items) => [
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(150),
    text: (row) => items[row].name,
    editor: textEditor,
  ),
  // MzColumnType gives a column its checkbox editor with `editable`; the
  // table reports the edit and the app writes it.
  MzColumn(
    id: 'done',
    type: MzColumnType.boolean(value: (row) => items[row].done, editable: true),
  ),
];

MzTableController _s1Controller() {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  return controller;
}

Widget _s1Table(MzTableController controller, List<_S1Item> items) => SizedBox(
  width: 400,
  height: 300,
  child: MzTable.builder(
    rowCount: items.length,
    rowKey: (row) => items[row].id,
    controller: controller,
    columns: _s1Columns(items),
    itemExtent: editRowHeight,
    navigation: const MzTableNavigation.cells(),
    editing: MzTableEditing(
      // The table reports an edit; the app writes it (here, at once).
      onEdit: onCommit(
        (edit) => switch (edit.columnId) {
          'name' => items[edit.row].name = edit.value! as String,
          _ => items[edit.row].done = edit.value! as bool,
        },
      ),
    ),
  ),
);

bool _s1FocusedAt(MzTableController c, Object key, Object column) {
  final at = c.cursor.value;
  return at != null && at.rowKey == key && at.column == column && !at.active;
}

class _S2Item {
  _S2Item(this.id, this.name);
  final int id;
  String name;
  bool active = true;
}

/// Rows read live from [rows] (a filter's or a source's), keyed by id:
/// they change in place and the delegate notifies the table.
final class _S2Live extends MzTableDelegate with ChangeNotifier {
  _S2Live(this.rows) {
    addTearDown(dispose);
  }

  List<_S2Item> rows;

  void change(List<_S2Item> next) {
    rows = next;
    notifyListeners();
  }

  @override
  int get rowCount => rows.length;

  @override
  Object? rowKey(int index) => rows[index].id;

  @override
  int? indexOfRowKey(Object key) {
    final at = rows.indexWhere((row) => row.id == key);
    return at < 0 ? null : at;
  }
}

List<MzColumnNode> _s2Columns(
  List<_S2Item> Function() rows, {
  Object? Function(int row, Object? value)? validate,
}) => [
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(150),
    text: (i) => rows()[i].name,
    value: (i) => rows()[i].name,
    validate: validate,
    editor: textEditor,
  ),
  MzColumn(
    id: 'id',
    width: const MzColumnWidth.fixed(80),
    text: (i) => '${rows()[i].id}',
  ),
];

List<_S2Item> _s2Items([int count = 5]) => [
  for (var i = 0; i < count; i++) _S2Item(i, 'n$i'),
];

/// The app's write of a committed cell, by its row's key.
void Function(MzCellEditEnd) _s2Writer(List<_S2Item> items) => (edit) {
  final item = items.firstWhere((i) => i.id == edit.rowKey);
  switch (edit.columnId) {
    case 'active':
      item.active = edit.value! as bool;
    default:
      item.name = edit.value! as String;
  }
};

Widget _s2Host(Widget table) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 300, child: table),
    ),
  ),
);

/// A table of [rows] (a live delegate, or a list given as new data).
Widget _s2Table(
  MzTableController controller,
  List<_S2Item> items,
  Object rows, {
  MzEditMode editMode = MzEditMode.cell,
  ValueChanged<MzCellEditEvent>? onEdit,
  List<MzColumnNode>? columns,
}) {
  final delegate = switch (rows) {
    final _S2Live live => live,
    final List<_S2Item> list => MzTableBuilderDelegate(
      rowCount: list.length,
      rowKey: (i) => list[i].id,
      indexOfRowKey: (key) {
        final at = list.indexWhere((row) => row.id == key);
        return at < 0 ? null : at;
      },
      dataVersion: list,
    ),
    _ => throw ArgumentError(rows),
  };
  List<_S2Item> shown() => switch (rows) {
    final _S2Live live => live.rows,
    final List<_S2Item> list => list,
    _ => const [],
  };
  return _s2Host(
    MzTable(
      columns: columns ?? _s2Columns(shown),
      controller: controller,
      navigation: const MzTableNavigation.cells(),
      editing: MzTableEditing(
        mode: editMode,
        onEdit: onCommit(_s2Writer(items), mode: editMode, also: onEdit),
      ),
      delegate: delegate,
    ),
  );
}

MzTableController _s2Controller() {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  return controller;
}

/// The old quick filter: the rows whose name contains [text].
void _s2Filter(_S2Live live, List<_S2Item> items, String text) => live.change([
  for (final i in items)
    if (i.name.contains(text)) i,
]);

/// Where the cursor is: (row key, column).
(Object?, Object?) _s2At(MzTableController c) =>
    (c.cursor.value?.rowKey, c.cursor.value?.column);

/// Focuses [item]'s cell in [column] from the keyboard (the table takes
/// the focus by a tap on the cell first).
Future<void> _s2FocusCell(
  WidgetTester tester,
  MzTableController controller,
  List<_S2Item> rows,
  _S2Item item,
  Object column,
) async {
  final row = rows.indexOf(item);
  await tapCell(tester, row, 'id');
  controller.cursor.value = MzCellPosition(
    row: row,
    rowKey: item.id,
    column: column,
    byKeyboard: true,
  );
  await tester.pump();
}

/// Focuses the table, then opens the editor of [item]'s name with Enter
/// and types [text] into it.
Future<void> _s2Type(
  WidgetTester tester,
  MzTableController controller,
  List<_S2Item> rows,
  _S2Item item,
  String text,
) async {
  await _s2FocusCell(tester, controller, rows, item, 'name');
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
  await tester.pump();
  expect(editorField, findsOneWidget);
  await tester.enterText(editorField, text);
}

/// Opens [item]'s name from code.
void _s2Activate(MzTableController c, List<_S2Item> rows, _S2Item item) =>
    c.cursor.value = MzCellPosition(
      row: _s2Math0(rows.indexOf(item)),
      rowKey: item.id,
      column: 'name',
      active: true,
    );

int _s2Math0(int i) => i < 0 ? 0 : i;

/// The scheduler phases the cursor's listeners hear during [change].
Future<List<SchedulerPhase>> _s2Heard(
  MzCellCursor cursor,
  Future<void> Function() change,
) async {
  final phases = <SchedulerPhase>[];
  void listener() => phases.add(SchedulerBinding.instance.schedulerPhase);
  cursor.addListener(listener);
  try {
    await change();
  } finally {
    cursor.removeListener(listener);
  }
  return phases;
}

/// The keys of the rows that show the focus.
List<Object?> _s2FocusShownOn(WidgetTester tester) => [
  for (final row in rowsOf(tester, role: MzTableRowRole.data))
    if (row.cursorMarks?.holdsCursor(row.index, row.rowKey) ?? false)
      row.rowKey,
];

/// The active rows whose name starts with n.
List<_S2Item> _s2ShownRows(List<_S2Item> items) => [
  for (final i in items)
    if (i.active && i.name.startsWith('n')) i,
];

List<MzColumnNode> _s2RowColumns(List<_S2Item> Function() rows) => [
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(150),
    text: (i) => rows()[i].name,
    value: (i) => rows()[i].name,
    editor: textEditor,
  ),
  MzColumn(
    id: 'id',
    width: const MzColumnWidth.fixed(40),
    text: (i) => '${rows()[i].id}',
  ),
  MzColumn(
    id: 'active',
    type: MzColumnType.boolean(value: (i) => rows()[i].active, editable: true),
  ),
];

class _S3Item {
  _S3Item(this.id, this.name, this.dept);
  final int id;
  String name;
  final String dept;
}

/// A group row of the app's rows: its department.
class _S3Group {
  const _S3Group(this.dept);
  final String dept;
}

List<_S3Item> _s3Items() => [
  for (var i = 0; i < 100; i++) _S3Item(i, 'Name $i', 'D${i % 4}'),
];

/// The values the table reported committed (the app writes them).
final _s3Committed = <MzCellEditEnd>[];

class _S3Host extends StatefulWidget {
  const _S3Host({
    required this.controller,
    required this.items,
    this.editMode = MzEditMode.cell,
  });

  final MzTableController controller;
  final List<_S3Item> items;
  final MzEditMode editMode;

  @override
  State<_S3Host> createState() => _S3HostState();
}

class _S3HostState extends State<_S3Host> {
  /// The rows as the app's data layer gives them (sorted, grouped).
  late List<Object> entries = [...widget.items];

  void show(List<Object> next) => setState(() => entries = next);

  _S3Item? _itemAt(int i) => switch (entries[i]) {
    final _S3Item item => item,
    _ => null,
  };

  late final List<MzColumnNode> _columns = [
    MzColumn(
      id: 'id',
      width: const MzColumnWidth.fixed(80),
      value: (i) => _itemAt(i)?.id,
    ),
    MzColumn(
      id: 'name',
      width: const MzColumnWidth.fixed(150),
      text: (i) => _itemAt(i)?.name ?? '',
      value: (i) => _itemAt(i)?.name,
      editor: textEditor,
    ),
  ];

  void _write(MzCellEditEnd e) {
    if (e.cancelled) return;
    if (e.value != e.oldValue) _s3Committed.add(e);
    widget.items.firstWhere((i) => i.id == e.rowKey).name = e.value! as String;
  }

  @override
  Widget build(BuildContext context) {
    final entries = this.entries;
    MzTableRowKind kindAt(int i) => entries[i] is _S3Group
        ? const MzTableRowKind.group(level: 0)
        : MzTableRowKind.row;
    return MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 400,
            child: MzTable(
              columns: _columns,
              controller: widget.controller,
              editing: MzTableEditing(
                mode: widget.editMode,
                onEdit: (event) {
                  // Each mode ends in the cell's end; a row or batch edit
                  // is written as its cells end, the app's choice here.
                  if (event is MzCellEditEnd) _write(event);
                },
              ),
              navigation: const MzTableNavigation.cells(),
              delegate: MzTableBuilderDelegate(
                rowCount: entries.length,
                rowKey: (i) => switch (entries[i]) {
                  final _S3Item item => item.id,
                  final _S3Group group => group.dept,
                  _ => null,
                },
                indexOfRowKey: (key) {
                  final i = entries.indexWhere(
                    (e) =>
                        (e is _S3Item && e.id == key) ||
                        (e is _S3Group && e.dept == key),
                  );
                  return i < 0 ? null : i;
                },
                dataVersion: entries,
                rowKindAt: kindAt,
                specialRowBuilder: (context, i, kind) =>
                    Text((entries[i] as _S3Group).dept),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

List<Object> _s3Grouped(List<_S3Item> items) => [
  for (final dept in ['D0', 'D1', 'D2', 'D3']) ...[
    _S3Group(dept),
    ...items.where((i) => i.dept == dept),
  ],
];

_S3HostState _s3Host(WidgetTester tester) =>
    tester.state<_S3HostState>(find.byType(_S3Host));

/// Opens [item]'s name from code, as an app's "edit this record" would.
void _s3Activate(WidgetTester tester, MzTableController c, _S3Item item) {
  final row = _s3Host(tester).entries.indexOf(item);
  c.cursor.value = MzCellPosition(
    row: row < 0 ? 0 : row,
    rowKey: item.id,
    column: 'name',
    active: true,
  );
}

bool _s3IsAt(MzTableController c, _S3Item item) =>
    c.cursor.value?.rowKey == item.id && c.cursor.value?.column == 'name';

bool _s3IsActive(MzTableController c) => c.cursor.value?.active ?? false;

MzTableController _s3Controller() {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  return controller;
}

@immutable
class _S4Item {
  const _S4Item(this.id, this.name, this.qty);
  final int id;
  final String name;
  final int qty;
}

Future<void> _s4Pump(WidgetTester tester, Widget table) => tester.pumpWidget(
  MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 400, height: 300, child: table),
      ),
    ),
  ),
);

/// [item] with [column]'s cell set to [value], as the app writes it.
_S4Item _s4Write(_S4Item item, Object? column, Object? value) =>
    column == 'name'
    ? _S4Item(item.id, value! as String, item.qty)
    : _S4Item(item.id, item.name, value! as int);

MzColumn _s4Column(List<_S4Item> items, String id) => MzColumn(
  id: id,
  width: MzColumnWidth.fixed(id == 'name' ? 150 : 100),
  text: (i) => id == 'name' ? items[i].name : '${items[i].qty}',
  value: (i) => id == 'name' ? items[i].name : items[i].qty,
  parse: id == 'name' ? null : int.parse,
  editor: textEditor,
);

/// A table of [items] whose edits the app writes as new values.
Widget _s4Replacing(
  List<_S4Item> items,
  MzTableController controller,
  FocusNode node,
  List<String> columns,
) => StatefulBuilder(
  builder: (context, setState) => MzTable.builder(
    rowCount: items.length,
    rowKey: (i) => items[i].id,
    controller: controller,
    focusNode: node,
    columns: [for (final id in columns) _s4Column(items, id)],
    navigation: const MzTableNavigation.cells(),
    editing: MzTableEditing(
      onEdit: onCommit(
        (edit) => setState(
          () => items[edit.row] = _s4Write(
            items[edit.row],
            edit.columnId,
            edit.value,
          ),
        ),
      ),
    ),
  ),
);

(MzTableController, FocusNode) _s4Owners() {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  final node = FocusNode();
  addTearDown(node.dispose);
  return (controller, node);
}

Object? _s4Same(int i) => i;

class _S5Host extends StatefulWidget {
  const _S5Host({required this.events, this.keyed = true});

  final List<MzCellEditEvent> events;
  final bool keyed;

  @override
  State<_S5Host> createState() => _S5HostState();
}

class _S5HostState extends State<_S5Host> {
  // The app's rows: names of ids.
  List<int> ids = [for (var i = 0; i < 6; i++) i];
  bool bHidden = false;

  void update(VoidCallback f) => setState(f);

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 500,
          height: 300,
          child: MzTable.builder(
            rowCount: ids.length,
            rowKey: widget.keyed ? (i) => ids[i] : null,
            itemExtent: 30,
            navigation: const MzTableNavigation.cells(),
            columns: [
              for (final id in ['a', 'b', 'c'])
                MzColumn(
                  id: id,
                  width: const MzColumnWidth.fixed(120),
                  hidden: id == 'b' && bHidden,
                  text: (i) => '$id${ids[i]}',
                  editor: textEditor,
                ),
            ],
            editing: MzTableEditing(onEdit: widget.events.add),
          ),
        ),
      ),
    ),
  );
}

Future<void> _s5OpenAndType(
  WidgetTester tester,
  int row,
  String column,
  String text,
) async {
  await tapCell(tester, row, column);
  await sendKey(tester, LogicalKeyboardKey.f2);
  expect(editorField, findsOneWidget, reason: 'editor opened');
  await tester.enterText(editorField, text);
  await tester.pump();
}

MzColumnNode _s6NameColumn(List<String> Function() rows) => MzColumn(
  id: 'name',
  width: const MzColumnWidth.fixed(100),
  text: (i) => rows()[i],
  editor: textEditor,
);

class _S6Harness {
  _S6Harness({required this.keyed, required this.mode});

  final bool keyed;
  final MzEditMode mode;
  final c = MzTableController();
  // The app: it stages by key and writes "key=name".
  late final app = EditApp(
    mode: mode,
    write: (key, values) => written.add('$key=${values['name']}'),
  );
  final written = <String>[];
  late List<String> shown;

  /// The values the table reported committed, as "row=value".
  List<String> get edits => [
    for (final e in app.ends)
      if (!e.cancelled) '${e.rowKey}=${e.value}',
  ];
  late StateSetter _update;

  Future<void> pump(WidgetTester tester, List<String> rows) async {
    addTearDown(c.dispose);
    addTearDown(app.dispose);
    shown = rows;
    tester.view
      ..physicalSize = const Size(600, 400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              _update = setState;
              return app.listen(
                () => MzTable.builder(
                  rowCount: shown.length,
                  rowKey: keyed ? (i) => shown[i] : null,
                  indexOfRowKey: keyed ? (key) => _s6IndexIn(shown, key) : null,
                  controller: c,
                  columns: [_s6NameColumn(() => shown)],
                  navigation: const MzTableNavigation.cells(),
                  editing: MzTableEditing(
                    mode: mode,
                    onEdit: app.onEdit,
                    pending: app.pending,
                    errors: app.errors,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> rows(WidgetTester tester, List<String> rows) async {
    _update(() => shown = rows);
    await tester.pump();
    await tester.pump();
  }

  Future<void> type(WidgetTester tester, String row, String text) async {
    c.cursor.value = MzCellPosition(
      row: shown.indexOf(row),
      rowKey: row,
      column: 'name',
      active: true,
    );
    await tester.pump();
    await tester.pump();
    await tester.enterText(find.byType(EditableText), text);
    await tester.pump();
  }

  void clear() => c.cursor.value = null;
}

int? _s6IndexIn(List<String> rows, Object key) {
  final i = rows.indexOf('$key');
  return i < 0 ? null : i;
}

/// Columns 'a' and 'b' of equal text in every row ('a7', 'b7').
final _s6EqualColumns = <MzColumnNode>[
  for (final id in ['a', 'b'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(editColumnWidth),
      text: (_) => '${id}7',
      editor: textEditor,
    ),
];

/// The index of key `k<i>` among [count] rows.
int? Function(Object) _s6KIndex(int count) =>
    (key) => switch (key) {
      final String k when k.startsWith('k') => switch (int.tryParse(
        k.substring(1),
      )) {
        final i? when i < count => i,
        _ => null,
      },
      _ => null,
    };

Future<void> _s6PumpEqual(WidgetTester tester, Widget table) =>
    tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 400, height: 300, child: table),
          ),
        ),
      ),
    );

/// A row of the app's data: a record, `==` by its fields, as with freezed
/// or equatable models.
typedef _S6Person = ({int id, String name, String city});

const ({String city, int id, String name}) _s6Blank = (
  id: 0,
  name: '',
  city: '',
);

const ({String city, int id, String name}) _s6Ann = (
  id: 1,
  name: 'Ann',
  city: 'Oslo',
);

const ({String city, int id, String name}) _s6Bob = (
  id: 2,
  name: 'Bob',
  city: 'Rome',
);

/// Rows of records keyed by their index (`k0`, `k1`, ...), not by their
/// values, so equal records are different rows; the app writes an edit as
/// a new record.
class _S6PeopleHarness {
  late MzTableController c;
  late List<_S6Person> rows;
  final focusNode = FocusNode();
  final edits = <MzCellEditEnd>[];
  final ends = <MzCellEditEnd>[];
  final rowEnds = <MzRowEditEnd>[];
  late StateSetter _set;

  void removeLast() => _set(rows.removeLast);

  Future<void> pump(
    WidgetTester tester, {
    required List<_S6Person> initial,
    MzEditMode mode = MzEditMode.cell,
  }) async {
    c = MzTableController();
    addTearDown(c.dispose);
    addTearDown(focusNode.dispose);
    rows = [...initial];
    MzColumn column(String id, String Function(_S6Person) text) => MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(100),
      text: (i) => text(rows[i]),
      editor: textEditor,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              _set = setState;
              return MzTable.builder(
                rowCount: rows.length,
                rowKey: (i) => 'k$i',
                indexOfRowKey: _s6KIndex(rows.length),
                controller: c,
                focusNode: focusNode,
                columns: [
                  column('name', (p) => p.name),
                  column('city', (p) => p.city),
                ],
                navigation: const MzTableNavigation.cells(),
                editing: MzTableEditing(
                  mode: mode,
                  onEdit: onCommit(
                    (e) {
                      edits.add(e);
                      // The app writes the row as a new record.
                      setState(() {
                        final p = rows[e.row];
                        rows[e.row] = e.columnId == 'name'
                            ? (id: p.id, name: '${e.value}', city: p.city)
                            : (id: p.id, name: p.name, city: '${e.value}');
                      });
                    },
                    mode: mode,
                    also: (e) => switch (e) {
                      MzCellEditEnd() => ends.add(e),
                      MzRowEditEnd() => rowEnds.add(e),
                      _ => null,
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

int? _s7IndexOf(Object key, int count) {
  if (key is! String || !key.startsWith('k')) return null;
  final i = int.tryParse(key.substring(1));
  return i != null && i >= 0 && i < count ? i : null;
}

List<MzColumnNode> _s7Columns(List<int> rows) => [
  for (final id in ['a', 'b'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(editColumnWidth),
      text: (row) => '${rows[row]}',
      editor: textEditor,
    ),
];

MzColumn _s8Col(String id) => MzColumn(
  id: id,
  title: id.toUpperCase(),
  width: const MzColumnWidth.fixed(editColumnWidth),
  text: (row) => '$id$row',
  editor: textEditor,
);

class _S8H {
  late MzTableController c;
  late StateSetter set;
  final edits = <String>[];
  final rowEdits = <String>[];
  List<MzColumnNode> cols = [_s8Col('a'), _s8Col('b'), _s8Col('c')];

  Future<void> pump(
    WidgetTester tester, {
    bool sliver = false,
    MzEditMode mode = MzEditMode.cell,
  }) async {
    c = MzTableController();
    addTearDown(c.dispose);
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          set = setState;
          final editing = MzTableEditing(
            mode: mode,
            onEdit: onCommit(
              (e) => edits.add('${e.rowKey}:${e.columnId}=${e.value}'),
              mode: mode,
              also: (e) {
                if (e is MzRowEditEnd) {
                  rowEdits.add('${e.rowKey}:${e.values}');
                }
              },
            ),
          );
          const nav = MzTableNavigation.cells();
          return sliver
              ? CustomScrollView(
                  slivers: [
                    MzSliverTable.builder(
                      rowCount: 5,
                      rowKey: (i) => i,
                      controller: c,
                      columns: cols,
                      itemExtent: editRowHeight,
                      navigation: nav,
                      editing: editing,
                    ),
                  ],
                )
              : MzTable.builder(
                  rowCount: 5,
                  rowKey: (i) => i,
                  controller: c,
                  columns: cols,
                  itemExtent: editRowHeight,
                  navigation: nav,
                  editing: editing,
                );
        },
      ),
    );
  }

  /// The app hiding column [id]: the table builds without it.
  void hide(Object id) => set(
    () => cols = [
      for (final column in cols.cast<MzColumn>())
        if (column.id == id) column.copyWith(hidden: true) else column,
    ],
  );

  String state() =>
      'editors: ${find.byType(EditableText).evaluate().length}, cursor: '
      '${c.cursor.value}, edits: $edits, rowEdits: $rowEdits, draft: '
      '${c.draft}';
}

final List<MzColumnNode> _s9Editable = [
  for (final id in ['a', 'b'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(100),
      text: (row) => '$id$row',
      editor: textEditor,
    ),
];

Future<MzTableController> _s9Pump(WidgetTester tester, int target) async {
  final c = MzTableController();
  addTearDown(c.dispose);
  bool canActivate(MzTableVicinity cell) => cell.row == 0 || cell.row == target;
  await pumpTable(
    tester,
    MzTable.builder(
      rowCount: target + 10,
      rowKey: (row) => row,
      itemExtent: editRowHeight,
      controller: c,
      columns: _s9Editable,
      navigation: MzTableNavigation.cells(canActivate: canActivate),
      editing: MzTableEditing(onEdit: (_) {}),
    ),
  );
  await tapCell(tester, 0, 'b', kind: PointerDeviceKind.mouse); // b0
  await sendKey(tester, LogicalKeyboardKey.f2);
  await tester.pump();
  expect(c.cursor.value?.active, isTrue);
  expect(c.cursor.value?.column, 'b');
  return c;
}

class _S10Item {
  _S10Item(this.id) : when = DateTime(2024, 3, 15);
  final int id;
  DateTime when;
}

void main() {
  group('mz_table_editing_active_cell_moves_test', () {
    _movesKeepTheEditor();
    group('the editor keys pass over a column', () {
      for (final hidden in ['zero', 'minimized']) {
        testWidgets('$hidden: Tab and Shift+Tab', (tester) async {
          final t = _Table(hidden);
          await t.pump(tester);
          await t.edit(tester, 0, 'a');
          await sendKey(tester, LogicalKeyboardKey.tab);
          expect(t.at, (0, 'c'));
          await _shiftTab(tester);
          expect(t.at, (0, 'a'));
        });

        testWidgets('$hidden: Right and Left from an editor without a caret', (
          tester,
        ) async {
          final t = _Table(hidden, check: true);
          await t.pump(tester);
          await t.edit(tester, 0, 'a');
          await sendKey(tester, LogicalKeyboardKey.arrowRight);
          expect(t.at, (0, 'c'));
          await sendKey(tester, LogicalKeyboardKey.arrowLeft);
          expect(t.at, (0, 'a'));
        });
      }
    });

    group('the editor keys pass over the cells a span covers', () {
      testWidgets('Tab from the span cell goes to the cell after it, and the '
          'value typed there is written there', (tester) async {
        final t = _Table('span');
        await t.pump(tester);
        await t.edit(tester, 1, 'a');
        await sendKey(tester, LogicalKeyboardKey.tab);
        expect(t.at, (1, 'd'));
        await tester.enterText(find.byType(EditableText), 'typed');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        // Every edit ends once (the span cell's with its own text, as Tab
        // commits it); the typed value is written in d.
        expect(t.edits.map((e) => (e.row, e.columnId, e.value)), [
          (1, 'a', 'a1'),
          (1, 'd', 'typed'),
        ]);
        expect(t.c.cursor.value?.column, 'd');
      });

      testWidgets('Shift+Tab from the cell after the span lands on the span '
          'cell', (tester) async {
        final t = _Table('span');
        await t.pump(tester);
        await t.edit(tester, 1, 'd');
        await _shiftTab(tester);
        expect(t.at, (1, 'a'));
      });

      testWidgets('Down into a covered column lands on the span cell', (
        tester,
      ) async {
        final t = _Table('span');
        await t.pump(tester);
        await t.edit(tester, 0, 'c');
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        expect(t.at, (1, 'a'));
      });

      testWidgets('Up into a covered column lands on the span cell', (
        tester,
      ) async {
        final t = _Table('span');
        await t.pump(tester);
        await t.edit(tester, 2, 'b');
        await sendKey(tester, LogicalKeyboardKey.arrowUp);
        expect(t.at, (1, 'a'));
      });

      testWidgets('Right from a checkbox before the span ends after it', (
        tester,
      ) async {
        final t = _Table('span', check: true);
        await t.pump(tester);
        await t.edit(tester, 1, 'a');
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        expect(t.at, (1, 'd'));
      });
    });

    group('the editor keys pass over a disabled row', () {
      testWidgets('Down and Up', (tester) async {
        final t = _Table('disabled');
        await t.pump(tester);
        await t.edit(tester, 1, 'b');
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        expect(t.at, (3, 'b'));
        await sendKey(tester, LogicalKeyboardKey.arrowUp);
        expect(t.at, (1, 'b'));
      });

      testWidgets('Tab past the row end and Shift+Tab back', (tester) async {
        final t = _Table('disabled');
        await t.pump(tester);
        await t.edit(tester, 1, 'd');
        await sendKey(tester, LogicalKeyboardKey.tab);
        expect(t.at, (3, 'a'));
        await _shiftTab(tester);
        expect(t.at, (1, 'd'));
      });
    });
  });
  group('mz_table_editing_active_cell_test', () {
    testWidgets('an arrow right after Escape moves the focused cell', (
      tester,
    ) async {
      final controller = _s1Controller();
      final items = [_S1Item(0, 'a'), _S1Item(1, 'b'), _S1Item(2, 'c')];
      await pumpApp(
        tester,
        Align(alignment: Alignment.topLeft, child: _s1Table(controller, items)),
      );
      await tapCell(tester, 0, 'name');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(controller.cursor.value?.rowKey, items[0].id);
      expect(controller.cursor.value?.column, 'name');
      await tester.enterText(find.byType(EditableText), 'draft');
      // Both keys arrive before the next frame.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump();
      expect(controller.cursor.value!.active, isFalse);
      expect(_s1FocusedAt(controller, items[1].id, 'name'), isTrue);
      expect(find.byType(EditableText), findsNothing);
      expect(items.map((i) => i.name), ['a', 'b', 'c']);
    });

    testWidgets('Escape that ends an edit does not close the dialog', (
      tester,
    ) async {
      final controller = _s1Controller();
      final items = [_S1Item(0, 'a'), _S1Item(1, 'b')];
      await pumpApp(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) =>
                  Dialog(child: Material(child: _s1Table(controller, items))),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tapCell(tester, 0, 'done');
      expect(_s1FocusedAt(controller, items[0].id, 'done'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.byType(MzCellCheckboxEditor), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(MzCellCheckboxEditor), findsNothing);
      expect(primaryFocus?.debugLabel, 'MzTable');
      expect(_s1FocusedAt(controller, items[0].id, 'done'), isTrue);
      // A second Escape, with no edit open, closes it.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    });
  });
  group('mz_table_editing_row_gone_test', () {
    testWidgets('a filter that hides the row drops its edit: nothing is '
        'written or reported', (tester) async {
      final controller = _s2Controller();
      final items = _s2Items();
      final live = _S2Live([...items]);
      final ends = <MzCellEditEnd>[];
      void onEdit(MzCellEditEvent e) {
        if (e is MzCellEditEnd) ends.add(e);
      }

      await tester.pumpWidget(
        _s2Table(controller, items, live, onEdit: onEdit),
      );
      await _s2Type(tester, controller, live.rows, items[1], 'typed');

      _s2Filter(live, items, 'n3');
      await tester.pump();
      expect(ends, isEmpty);
      expect(items[1].name, 'n1');
      expect(controller.draft.text!.text, 'typed');
      expect(editorField, findsNothing);

      // The user opens another cell while the row is away: the hidden edit
      // is let go and nothing is written into it.
      controller.cursor.value = MzCellPosition(
        row: 0,
        rowKey: items[3].id,
        column: 'name',
        byKeyboard: true,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(_s2At(controller), (items[3].id, 'name'));
      expect(items[1].name, 'n1');
      expect(ends, isEmpty);
      // The row comes back without its edit.
      _s2Filter(live, items, '');
      await tester.pump();
      expect(_s2At(controller), (items[3].id, 'name'));
      expect(editorField, findsOneWidget);
      expect(editorText(tester), 'n3');
      expect(items[1].name, 'n1');
      expect(ends, isEmpty);
    });

    testWidgets('a filter that hides a row with a refused value drops it '
        'unreported', (tester) async {
      final controller = _s2Controller();
      final items = _s2Items();
      final live = _S2Live([...items]);
      final events = <MzCellEditEvent>[];
      await tester.pumpWidget(
        _s2Table(
          controller,
          items,
          live,
          onEdit: events.add,
          columns: _s2Columns(
            () => live.rows,
            validate: (i, v) => v == 'bad' ? 'Not a name' : null,
          ),
        ),
      );
      await _s2Type(tester, controller, live.rows, items[1], 'bad');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.text('Not a name'), findsOneWidget);
      _s2Filter(live, items, 'n3');
      await tester.pump();
      expect(events.whereType<MzCellEditEnd>(), isEmpty);
      expect(items[1].name, 'n1');
      await tester.pump();
      expect(editorField, findsNothing);
      expect(find.text('Not a name'), findsNothing);
    });

    testWidgets('new data without the row drops its edit; the app reads the '
        'text from its controller', (tester) async {
      final controller = _s2Controller();
      final items = _s2Items();
      final ends = <MzCellEditEvent>[];
      await tester.pumpWidget(
        _s2Table(controller, items, items, onEdit: ends.add),
      );
      await _s2Type(tester, controller, items, items[1], 'typed');
      ends.clear();

      final heard = await _s2Heard(controller.cursor, () async {
        await tester.pumpWidget(
          _s2Table(controller, items, [items[0], items[2]], onEdit: ends.add),
        );
        await tester.pump();
      });
      // The new rows came as the table built, the app's own doing: nothing
      // written or reported (as Flutter calls no onChanged for a widget's
      // configuration), and the cursor is not written.
      expect(heard, isEmpty);
      expect(ends, isEmpty);
      expect(editorField, findsNothing);
      final draft = controller.draft;
      expect(
        (draft.cell?.rowKey, draft.cell?.column, draft.text?.text),
        (1, 'name', 'typed'),
      );
      // The row comes back: its edit shows again with the typed text (an
      // edit shows while its cell shows, a pure read), and nothing is
      // written or reported.
      await tester.pumpWidget(
        _s2Table(controller, items, items, onEdit: ends.add),
      );
      expect(_s2At(controller), (1, 'name'));
      expect(editorText(tester), 'typed');
      await tester.pump();
      expect(ends, isEmpty);
      expect(items[1].name, 'n1');
    });

    testWidgets('a cell activated before the table attaches, on a row its '
        'rows lack, shows no editor, told to nobody', (tester) async {
      final controller = _s2Controller();
      final items = _s2Items();
      final cursor = controller.cursor
        ..value = const MzCellPosition(
          row: 0,
          rowKey: 9,
          column: 'name',
          active: true,
        );
      final heard = await _s2Heard(cursor, () async {
        await tester.pumpWidget(_s2Table(controller, items, items));
        await tester.pump();
      });
      expect(heard, isEmpty);
      expect(editorField, findsNothing);
    });

    testWidgets('new data with the row keeps its editor and the text', (
      tester,
    ) async {
      final controller = _s2Controller();
      final items = _s2Items();
      await tester.pumpWidget(_s2Table(controller, items, items));
      await _s2Type(tester, controller, items, items[1], 'typed');

      // A live update: a new list, a new item for the row, same key.
      final next = [...items]..[1] = _S2Item(1, 'n1 updated');
      await tester.pumpWidget(_s2Table(controller, next, next));
      await tester.pump();
      expect(controller.cursor.value?.active, isTrue);
      expect(editorField, findsOneWidget);
      expect(editorText(tester), 'typed');
    });

    for (final source in [true, false]) {
      final how = source ? 'a filter hides' : 'new data lacks';
      testWidgets('a row edit whose row $how reports no row', (tester) async {
        final controller = _s2Controller();
        final items = _s2Items();
        final live = _S2Live([...items]);
        final events = <MzCellEditEvent>[];
        // A row edit reports its row; the app writes its values.
        void onEdit(MzCellEditEvent e) {
          events.add(e);
          if (e case MzRowEditEnd(:final values, :final rowKey)) {
            if (values['name'] case final String name) {
              items.firstWhere((i) => i.id == rowKey).name = name;
            }
          }
        }

        Widget table(Object rows) => _s2Host(
          MzTable(
            columns: _s2Columns(
              () => source ? live.rows : rows as List<_S2Item>,
            ),
            controller: controller,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(mode: MzEditMode.row, onEdit: onEdit),
            delegate: switch (rows) {
              final _S2Live live => live,
              final List<_S2Item> list => MzTableBuilderDelegate(
                rowCount: list.length,
                rowKey: (i) => list[i].id,
                dataVersion: list,
              ),
              _ => throw ArgumentError(rows),
            },
          ),
        );
        await tester.pumpWidget(table(source ? live : items));
        await _s2Type(tester, controller, items, items[1], 'typed');
        // Tab reports the value (the app stages it) and keeps the row edit
        // open (it wraps).
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.pump();
        expect(events.whereType<MzCellEditEnd>().single.value, 'typed');

        if (source) {
          _s2Filter(live, items, 'n3');
        } else {
          await tester.pumpWidget(table([items[0]]));
        }
        await tester.pump();
        expect(editorField, findsNothing);
        expect(events.whereType<MzRowEditEnd>(), isEmpty);
        expect(items[1].name, 'n1');
      });
    }

    // A cell activated from code mounts its editor once its row shows; its
    // row may go before that.
    for (final source in [false, true]) {
      final how = source ? 'a filter hides its row' : 'its row goes';
      testWidgets('a cell activated out of view shows no editor when $how', (
        tester,
      ) async {
        final controller = _s2Controller();
        final items = _s2Items(60);
        final live = _S2Live([...items]);
        await tester.pumpWidget(
          _s2Table(controller, items, source ? live : items),
        );
        _s2Activate(controller, items, items[50]);
        await tester.pump();
        expect(editorField, findsNothing);
        expect(controller.cursor.value?.active, isTrue);

        if (source) {
          _s2Filter(live, items, 'n1');
        } else {
          await tester.pumpWidget(
            _s2Table(controller, items, [...items]..removeAt(50)),
          );
        }
        await tester.pump();
        expect(editorField, findsNothing);

        // The row comes back and scrolls into view: its edit shows again
        // (it shows while its cell shows, a pure read).
        if (source) {
          _s2Filter(live, items, '');
        } else {
          await tester.pumpWidget(_s2Table(controller, items, items));
        }
        await tester.pump();
        expect(_s2At(controller), (items[50].id, 'name'));
        unawaited(controller.revealCell(50, 'name'));
        await tester.pumpAndSettle();
        expect(editorField, findsOneWidget);
        expect(items[50].name, 'n50');
      });
    }

    // The edit ends where the rows change, told to nobody: new data given to
    // the widget is configured state (ADR-011 section 5), and rows that
    // change in place are read again as the table builds; the cursor keeps
    // its address and a widget that follows the cursor reads it as it
    // builds.
    group('the edit ends as the rows change, the cursor unwritten', () {
      testWidgets('a filter', (tester) async {
        final controller = _s2Controller();
        final items = _s2Items();
        final live = _S2Live([...items]);
        await tester.pumpWidget(_s2Table(controller, items, live));
        await _s2Type(tester, controller, live.rows, items[1], 'typed');
        final heard = await _s2Heard(controller.cursor, () async {
          _s2Filter(live, items, 'n3');
          await tester.pump();
        });
        expect(heard, isEmpty);
        expect(editorField, findsNothing);
      });

      testWidgets('rows from a source', (tester) async {
        final controller = _s2Controller();
        final items = _s2Items();
        final live = _S2Live([...items]);
        await tester.pumpWidget(_s2Table(controller, items, live));
        await _s2Type(tester, controller, live.rows, items[1], 'typed');
        final heard = await _s2Heard(controller.cursor, () async {
          live.change([items[0]]);
          await tester.pump();
        });
        expect(heard, isEmpty);
        expect(editorField, findsNothing);
        // Dropped: nothing written.
        expect(items[1].name, 'n1');
      });

      testWidgets('new data', (tester) async {
        final controller = _s2Controller();
        final items = _s2Items();
        await tester.pumpWidget(_s2Table(controller, items, items));
        await _s2Type(tester, controller, items, items[1], 'typed');
        final heard = await _s2Heard(
          controller.cursor,
          () => tester.pumpWidget(
            _s2Table(controller, items, [items[0], items[2]]),
          ),
        );
        expect(heard, isEmpty);
        expect(editorField, findsNothing);
        await tester.pump();
        expect(items[1].name, 'n1');
      });
    });

    // An edit that makes its own row leave the rows (the app filters by the
    // edited value): the row that takes its place shows the focus, in row
    // mode as in cell mode, so the next key acts on a row that shows.
    for (final (mode, source) in [
      for (final mode in [MzEditMode.cell, MzEditMode.row])
        for (final source in [false, true]) (mode, source),
    ]) {
      testWidgets('${mode.name} mode${source ? ', rows from a source' : ''}: '
          'a commit that hides its row hands the focus to the next row '
          'shown', (tester) async {
        final controller = _s2Controller();
        final items = _s2Items();
        final version = ValueNotifier(0);
        addTearDown(version.dispose);
        // Only the names that start with n show.
        List<_S2Item> shown() => [
          for (final i in items)
            if (i.name.startsWith('n')) i,
        ];
        final live = _S2Live(shown());
        void wrote() {
          // A source hears of the write at once (a collection does).
          source ? live.change(shown()) : version.value++;
        }

        final write = _s2Writer(items);
        late List<_S2Item> list;
        await tester.pumpWidget(
          _s2Host(
            ValueListenableBuilder(
              valueListenable: version,
              builder: (context, _, _) {
                list = shown();
                return MzTable(
                  columns: _s2Columns(() => source ? live.rows : list),
                  controller: controller,
                  navigation: const MzTableNavigation.cells(),
                  editing: MzTableEditing(
                    mode: mode,
                    onEdit: onCommit(
                      (edit) {
                        write(edit);
                        wrote();
                      },
                      mode: mode,
                      also: (e) {
                        if (e case MzRowEditEnd(:final values, :final rowKey)) {
                          if (values['name'] case final String name) {
                            items.firstWhere((i) => i.id == rowKey).name = name;
                          }
                          wrote();
                        }
                      },
                    ),
                  ),
                  delegate: source
                      ? live
                      : MzTableBuilderDelegate(
                          rowCount: list.length,
                          rowKey: (i) => list[i].id,
                          dataVersion: list,
                        ),
                );
              },
            ),
          ),
        );
        await _s2Type(tester, controller, items, items[1], 'x1');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(items[1].name, 'x1');
        expect(controller.cursor.value?.active ?? false, isFalse);
        expect(_s2FocusShownOn(tester), [items[2].id]);
        // A letter edits there.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
        await tester.pumpAndSettle();
        expect(controller.cursor.value?.active, isTrue);
        expect(_s2At(controller), (items[2].id, 'name'));
      });
    }

    // An editor whose own write hides its row while it stays open (a
    // checkbox under a filter on its value; a text editor whose Tab or Down
    // moves the edit on): the source notifies, the table builds with its
    // rows and drops the edit as it builds. The cursor's listeners never
    // hear of it while the table builds.
    group('a commit that hides its own row ends the edit outside a build', () {
      /// The writes the table reported, by row key.
      final writes = <Object?>[];
      setUp(writes.clear);

      Future<void> pump(
        WidgetTester tester,
        MzTableController controller,
        _S2Live rows,
        List<_S2Item> items,
      ) {
        final write = _s2Writer(items);
        return tester.pumpWidget(
          _s2Host(
            MzTable(
              columns: _s2RowColumns(() => rows.rows),
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(
                // A source hears of each write at once, as a collection
                // does.
                onEdit: onCommit((edit) {
                  writes.add(edit.rowKey);
                  write(edit);
                  rows.change(_s2ShownRows(items));
                }),
              ),
              delegate: rows,
            ),
          ),
        );
      }

      testWidgets('a checkbox: Space', (tester) async {
        final items = _s2Items();
        final rows = _S2Live(_s2ShownRows(items));
        final controller = _s2Controller();
        await pump(tester, controller, rows, items);
        await _s2FocusCell(tester, controller, rows.rows, items[1], 'active');
        final phases = await _s2Heard(controller.cursor, () async {
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          expect(items[1].active, isFalse);
          expect(writes, [items[1].id]);
          await tester.pumpAndSettle();
        });
        expect(phases, everyElement(isNot(SchedulerPhase.persistentCallbacks)));
        expect(tester.takeException(), isNull);
        expect(controller.cursor.value?.active ?? false, isFalse);
        // The focus shows on the row that took its place, in the table.
        expect(_s2FocusShownOn(tester), [items[2].id]);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(_s2At(controller), (items[3].id, 'active'));
      });

      for (final key in [
        LogicalKeyboardKey.tab,
        LogicalKeyboardKey.arrowDown,
      ]) {
        testWidgets('a text editor: ${key.keyLabel}', (tester) async {
          final items = _s2Items();
          final rows = _S2Live(_s2ShownRows(items));
          final controller = _s2Controller();
          await pump(tester, controller, rows, items);
          await _s2Type(tester, controller, rows.rows, items[1], 'x1');
          await tester.pump();
          final phases = await _s2Heard(controller.cursor, () async {
            await tester.sendKeyEvent(key);
            expect(items[1].name, 'x1');
            // Written once: the edit that ends as its row goes writes
            // nothing again.
            expect(writes, [items[1].id]);
            await tester.pumpAndSettle();
          });
          expect(
            phases,
            everyElement(isNot(SchedulerPhase.persistentCallbacks)),
          );
          expect(tester.takeException(), isNull);
          if (key == LogicalKeyboardKey.tab) {
            // The next cell of the row went with it: the edit ends, the
            // table takes the focus back and the row in its place shows it.
            expect(controller.cursor.value?.active ?? false, isFalse);
            expect(editorField, findsNothing);
            expect(_s2FocusShownOn(tester), [items[2].id]);
            // A letter edits there.
            await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
            await tester.pumpAndSettle();
            expect(_s2At(controller), (items[2].id, 'name'));
            expect(controller.cursor.value?.active, isTrue);
          } else {
            // Down goes on to the row below, which took the row's place.
            expect(_s2At(controller), (items[2].id, 'name'));
            expect(controller.cursor.value?.active, isTrue);
            expect(editorText(tester), 'n2');
          }
        });
      }
    });
  });
  group('mz_table_editing_rows_change_test', () {
    setUp(_s3Committed.clear);
    final flips = <String, List<Object> Function(List<_S3Item>)>{
      'a sort that moves the row out of view': (items) => [...items.reversed],
      'a sort that moves the row within view': (items) => [
        items[1],
        items[0],
        items[3],
        items[2],
        ...items.skip(4),
      ],
      'new groups': _s3Grouped,
    };
    for (final MapEntry(key: name, value: flip) in flips.entries) {
      testWidgets('unsaved editor text survives $name', (tester) async {
        final controller = _s3Controller();
        final items = _s3Items();
        await tester.pumpWidget(_S3Host(controller: controller, items: items));
        final row = items[2];
        _s3Activate(tester, controller, row);
        await tester.pumpAndSettle();
        expect(editorField, findsOneWidget);
        await tester.enterText(editorField, 'Unsaved Name');
        await tester.pump();
        _s3Host(tester).show(flip(items));
        // In the frame of the change: the editor follows its row.
        await tester.pump();
        expect(tester.takeException(), isNull);
        final kept = editorField.evaluate().any(
          (e) => (e.widget as EditableText).controller.text == 'Unsaved Name',
        );
        if (kept || row.name == 'Unsaved Name') return;
        // Moved out of view: the draft keeps the text, and the editor shows
        // it again with its row.
        unawaited(
          controller.revealCell(_s3Host(tester).entries.indexOf(row), 'name'),
        );
        await tester.pumpAndSettle();
        expect(
          editorField.evaluate().map(
            (e) => (e.widget as EditableText).controller.text,
          ),
          ['Unsaved Name'],
          reason: 'the typed text is neither in an open editor nor committed',
        );
      });
    }

    testWidgets('an editor scrolled out of view stays there on a sort', (
      tester,
    ) async {
      final controller = _s3Controller();
      final items = _s3Items();
      await tester.pumpWidget(_S3Host(controller: controller, items: items));
      _s3Activate(tester, controller, items[2]);
      await tester.pumpAndSettle();
      await tester.enterText(editorField, 'Unsaved Name');
      await tester.pump();
      unawaited(controller.revealCell(80, 'name'));
      await tester.pumpAndSettle();
      expect(editorField, findsNothing);
      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      final offset = scrollable.position.pixels;
      _s3Host(tester).show([items[1], items[0], ...items.skip(2)]);
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, offset);
      expect(editorField, findsNothing);
      // The text waits for the row.
      unawaited(controller.revealCell(2, 'name'));
      await tester.pumpAndSettle();
      expect(editorText(tester), 'Unsaved Name');
    });

    for (final mode in MzEditMode.values) {
      testWidgets('${mode.name} mode: activating a row the table does not '
          'show opens no editor', (tester) async {
        final controller = _s3Controller();
        final items = _s3Items();
        await tester.pumpWidget(
          _S3Host(controller: controller, items: items, editMode: mode),
        );
        // A row a filter or a collapsed tree parent hides.
        _s3Activate(tester, controller, _S3Item(500, 'Hidden', 'D0'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(editorField, findsNothing);
        expect(_s3Committed, isEmpty);
        // A row edited before, hidden since, activated again.
        _s3Activate(tester, controller, items[2]);
        await tester.pumpAndSettle();
        expect(editorField, findsOneWidget);
        controller.cursor.value = null;
        await tester.pumpAndSettle();
        _s3Host(tester).show([...items.take(2), ...items.skip(3)]);
        await tester.pumpAndSettle();
        _s3Activate(tester, controller, items[2]);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(editorField, findsNothing);
        expect(_s3Committed, isEmpty);
      });

      // From a build above the table that gives it the same table widget
      // (a cached child): the table builds for it.
      testWidgets('${mode.name} mode: activating a hidden row in a build '
          'above opens no editor', (tester) async {
        final controller = _s3Controller();
        final table = _S3Host(
          controller: controller,
          items: _s3Items(),
          editMode: mode,
        );
        var activate = false;
        late StateSetter update;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              if (activate) {
                activate = false;
                controller.cursor.value = const MzCellPosition(
                  row: 0,
                  rowKey: 500,
                  column: 'name',
                  active: true,
                );
              }
              return table;
            },
          ),
        );
        update(() => activate = true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(editorField, findsNothing);
        expect(_s3Committed, isEmpty);
      });

      testWidgets('${mode.name} mode: a row added and activated in one turn '
          'opens its editor', (tester) async {
        final controller = _s3Controller();
        final items = _s3Items();
        await tester.pumpWidget(
          _S3Host(controller: controller, items: items, editMode: mode),
        );
        final added = _S3Item(500, 'Added', 'D0');
        items.insert(0, added);
        _s3Host(tester).show([...items]);
        _s3Activate(tester, controller, added);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(_s3IsAt(controller, added), isTrue);
        expect(editorField, findsOneWidget);
      });
    }

    group('a key on a focused cell that a sort moved out of view', () {
      // Renaming a row in a sorted table sorts it away; the cursor stays on
      // it. A key that acts on the cell brings its row into view, and Escape
      // always ends an edit no editor shows.
      Future<(MzTableController, List<_S3Item>)> renamed(
        WidgetTester tester,
        MzEditMode mode,
      ) async {
        final controller = _s3Controller();
        final items = _s3Items();
        await tester.pumpWidget(
          _S3Host(controller: controller, items: items, editMode: mode),
        );
        _s3Activate(tester, controller, items[2]);
        await tester.pumpAndSettle();
        await tester.enterText(editorField, 'Zed');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        if (_s3IsActive(controller)) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }
        expect(_s3IsAt(controller, items[2]), isTrue);
        expect(_s3IsActive(controller), isFalse);
        // The sort the new name makes: the row goes to the end.
        _s3Host(tester).show([...items.where((i) => i != items[2]), items[2]]);
        await tester.pumpAndSettle();
        expect(find.text('Zed'), findsNothing);
        return (controller, items);
      }

      for (final mode in MzEditMode.values) {
        for (final (name, key) in [
          ('a typed letter', LogicalKeyboardKey.keyQ),
          ('F2', LogicalKeyboardKey.f2),
          ('Enter', LogicalKeyboardKey.enter),
        ]) {
          testWidgets('${mode.name} mode: $name edits in view', (tester) async {
            final (controller, items) = await renamed(tester, mode);
            await tester.sendKeyEvent(key);
            await tester.pumpAndSettle();
            expect(_s3IsAt(controller, items[2]), isTrue);
            expect(_s3IsActive(controller), isTrue);
            expect(editorField, findsOneWidget);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            expect(_s3IsActive(controller), isFalse);
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
            await tester.pumpAndSettle();
            expect(_s3IsAt(controller, items[99]), isTrue);
          });
        }

        testWidgets('${mode.name} mode: Escape ends an edit no editor shows', (
          tester,
        ) async {
          final (controller, items) = await renamed(tester, mode);
          // From code, on a row out of view: no editor mounts to take keys.
          _s3Activate(tester, controller, items[50]);
          await tester.pumpAndSettle();
          expect(editorField, findsNothing);
          expect(_s3IsActive(controller), isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(_s3IsActive(controller), isFalse);
          expect(items[50].name, 'Name 50');
        });

        testWidgets('${mode.name} mode: Escape ends an edit scrolled out of '
            'view', (tester) async {
          final controller = _s3Controller();
          final items = _s3Items();
          await tester.pumpWidget(
            _S3Host(controller: controller, items: items, editMode: mode),
          );
          _s3Activate(tester, controller, items[2]);
          await tester.pumpAndSettle();
          await tester.enterText(editorField, 'Unsaved');
          await tester.pump();
          unawaited(controller.revealCell(80, 'name'));
          await tester.pumpAndSettle();
          expect(editorField, findsNothing);
          expect(_s3IsActive(controller), isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(_s3IsActive(controller), isFalse);
          expect(_s3Committed, isEmpty);
          expect(items[2].name, 'Name 2');
        });
      }
    });
  });
  group('mz_table_editing_replaced_rows_test', () {
    testWidgets('a paste into immutable rows is reported once; the app '
        'chains each row value', (tester) async {
      final calls = <String>[];
      final pastes = <MzCellPaste>[];
      final (controller, node) = _s4Owners();
      final items = [
        const _S4Item(1, 'a', 1),
        const _S4Item(2, 'b', 2),
        const _S4Item(3, 'c', 3),
      ];
      final columns = [_s4Column(items, 'name'), _s4Column(items, 'qty')];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': 'B\t7\nC\t8'} : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await _s4Pump(
        tester,
        MzTableTheme(
          data: const MzTableThemeData(dataRowHeight: 40),
          child: MzTable.builder(
            rowCount: items.length,
            rowKey: (i) => items[i].id,
            selection: const MzTableSelection.cells(columns: true),
            navigation: const MzTableNavigation.cells(),
            // The app writes each pasted value into the row's value as it is
            // now (a row's cells one after the other).
            clipboard: MzTableClipboard(
              onPaste: (paste) {
                pastes.add(paste);
                for (final (k, line) in paste.values.indexed) {
                  for (final (j, text) in line.indexed) {
                    final column = columns[j];
                    final old = items[paste.row + k];
                    final value = column.parse?.call(text!) ?? text;
                    final next = _s4Write(old, column.id, value);
                    calls.add('${old.name}${old.qty}>${next.name}${next.qty}');
                    items[paste.row + k] = next;
                  }
                }
              },
            ),
            controller: controller,
            focusNode: node,
            columns: columns,
            editing: MzTableEditing(onEdit: (_) {}),
          ),
        ),
      );
      node.requestFocus();
      controller.cursor.value = const MzCellPosition(
        row: 1,
        rowKey: 2,
        column: 'name',
        byKeyboard: true,
      );
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect((pastes.single.row, pastes.single.rowKey), (1, 2));
      expect(pastes.single.column, 'name');
      expect(pastes.single.values, [
        ['B', '7'],
        ['C', '8'],
      ]);
      expect(calls, ['b2>B2', 'B2>B7', 'c3>C3', 'C3>C8']);
      expect([for (final i in items) '${i.name}${i.qty}'], ['a1', 'B7', 'C8']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('the focused cell keeps its focus when an edit replaces its '
        'value', (tester) async {
      final semantics = tester.ensureSemantics();
      final (controller, node) = _s4Owners();
      final items = [const _S4Item(1, 'a', 1), const _S4Item(2, 'b', 2)];
      await _s4Pump(tester, _s4Replacing(items, controller, node, ['name']));
      node.requestFocus();
      controller.cursor.value = const MzCellPosition(
        row: 1,
        rowKey: 2,
        column: 'name',
        byKeyboard: true,
      );
      await tester.pump();
      bool focused(String label) =>
          find.semantics
              .byLabel(label)
              .evaluate()
              .single
              .flagsCollection
              .isFocused ==
          Tristate.isTrue;
      expect(focused('b'), isTrue);

      await sendKey(tester, LogicalKeyboardKey.enter);
      await tester.enterText(find.byType(EditableText), 'B');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(items[1].name, 'B');
      // The cell under the cursor is the new value's, and shows the focus.
      expect(focused('B'), isTrue);
      expect(controller.cursor.value?.rowKey, 2);
      semantics.dispose();
    });

    testWidgets('Tab moves on when the edit replaced the row value', (
      tester,
    ) async {
      final (controller, node) = _s4Owners();
      final items = [const _S4Item(1, 'a', 1), const _S4Item(2, 'b', 2)];
      await _s4Pump(
        tester,
        _s4Replacing(items, controller, node, ['name', 'qty']),
      );
      node.requestFocus();
      controller.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 1,
        column: 'name',
        byKeyboard: true,
      );
      await tester.pump();
      await sendKey(tester, LogicalKeyboardKey.enter);
      await tester.enterText(find.byType(EditableText), 'A');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(items[0].name, 'A');
      // The quantity of the same row edits next, in a focused editor.
      final at = controller.cursor.value!;
      expect((at.active, at.rowKey, at.column), (true, 1, 'qty'));
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.focusNode.hasFocus, isTrue);
      expect(field.controller.text, '1');
    });

    for (final revision in [false, true]) {
      testWidgets('a controller reaches a table that edits after mount '
          '(rowRevision: $revision)', (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final names = ['a', 'b'];
        Widget table({required bool editable}) => MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: names.length,
            rowKey: (i) => i + 1,
          ),
          selection: const MzTableSelection.cells(range: false, columns: true),
          controller: controller,
          columns: [
            MzColumn(
              id: 'name',
              width: const MzColumnWidth.fixed(150),
              text: (i) => names[i],
              value: editable ? (i) => names[i] : null,
              editor: editable ? textEditor : null,
            ),
          ],
          editing: editable
              ? MzTableEditing(
                  onEdit: onCommit((edit) => names[edit.row] = '${edit.value}'),
                )
              : null,
        );
        await _s4Pump(tester, table(editable: false));
        await _s4Pump(tester, table(editable: true));
        controller.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 1,
          column: 'name',
          active: true,
        );
        await tester.pump();
        await tester.pump();
        expect(find.byType(EditableText), findsOneWidget);
      });
    }

    testWidgets('cell semantics text is built only while semantics are on', (
      tester,
    ) async {
      var built = 0;
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await _s4Pump(
        tester,
        MzTable(
          delegate: MzTableBuilderDelegate(rowCount: 3, rowKey: (i) => i),
          selection: const MzTableSelection.cells(range: false, columns: true),
          controller: controller,
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              text: (i) => '$i',
              semanticsText: (context, i) {
                built++;
                return 'item $i';
              },
            ),
          ],
        ),
      );
      expect(SemanticsBinding.instance.semanticsEnabled, isFalse);
      expect(built, 0);
      final semantics = tester.ensureSemantics();
      await tester.pump();
      // The rows the revision keeps say their cells once semantics turn
      // on.
      expect(built, 3);
      semantics.dispose();
    }, semanticsEnabled: false);

    testWidgets('a new MzRowSwiping with the same actions keeps the rows '
        'and builds each cell once', (tester) async {
      var cellBuilds = 0;
      final pressed = <String>[];
      final controller = MzTableController();
      addTearDown(controller.dispose);
      const rows = MzTableBuilderDelegate(rowCount: 3, rowKey: _s4Same);
      final columns = [
        MzColumn(
          id: 'a',
          width: const MzColumnWidth.fixed(100),
          cellBuilder: (context, cell) {
            cellBuilds++;
            return Text('a${cell.row}');
          },
        ),
      ];
      Widget table(String tag) => MzTable(
        delegate: rows,
        selection: const MzTableSelection.cells(range: false, columns: true),
        controller: controller,
        columns: columns,
        rowSwiping: MzRowSwiping(
          end: [
            MzSwipeAction(
              label: 'Delete',
              onPressed: (i) => pressed.add('$tag$i'),
            ),
          ],
        ),
      );
      await _s4Pump(tester, table('first'));
      final before = cellBuilds;
      final row = tester.element(find.text('a1'));
      await _s4Pump(tester, table('second'));
      // Contract A5 (ruling A9-6; rewritten from 0 by ix1): the table build
      // builds each app cell on screen once; the rows and cells keep their
      // elements.
      expect(cellBuilds - before, 3);
      expect(tester.element(find.text('a1')), same(row));
      // The kept row runs the current actions: its own node carries them
      // (a table's children are rows).
      final semantics = tester.ensureSemantics();
      await tester.pump();
      final target = tester.getSemantics(
        find.byWidgetPredicate(
          (w) =>
              w is RawMzTableRow &&
              w.role == MzTableRowRole.data &&
              w.index == 1,
        ),
      );
      final id = target.getSemanticsData().customSemanticsActionIds!.first;
      target.owner!.performAction(target.id, SemanticsAction.customAction, id);
      expect(pressed, ['second1']);
      semantics.dispose();
    });
  });
  group('mz_table_editing_draft_rows_change_test', () {
    testWidgets('unkeyed (release): rows change under an open draft; the '
        'draft must be dropped, never written to another row', (tester) async {
      // Release behaviour: the debug-only "needs keys" report is swallowed.
      final old = FlutterError.onError;
      final reported = <FlutterErrorDetails>[];
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = old);

      final events = <MzCellEditEvent>[];
      await tester.pumpWidget(_S5Host(events: events, keyed: false));
      final state = tester.state<_S5HostState>(find.byType(_S5Host));
      await _s5OpenAndType(tester, 2, 'a', 'typed for id 2');
      // The app inserts a row at the top (a live feed): id 2 is now row 3.
      state.update(() => state.ids = [99, ...state.ids]);
      await tester.pump();
      await tester.pump();
      final stillOpen = editorField.evaluate().isNotEmpty;
      if (stillOpen) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      }
      final ends = events
          .whereType<MzCellEditEnd>()
          .where((e) => !e.cancelled)
          .toList();
      FlutterError.onError = old;
      expect(reported, isNotEmpty, reason: 'debug: the rows need keys');
      expect(stillOpen, isFalse, reason: 'the draft is dropped');
      expect(ends, isEmpty, reason: 'never written to another row');
    });

    testWidgets('own controller: the edited column is hidden then shown '
        'again; the draft was dropped (no app controller)', (tester) async {
      final events = <MzCellEditEvent>[];
      await tester.pumpWidget(_S5Host(events: events));
      final state = tester.state<_S5HostState>(find.byType(_S5Host));
      await _s5OpenAndType(tester, 1, 'b', 'half');
      state.update(() => state.bHidden = true);
      await tester.pump();
      expect(editorField, findsNothing);
      state.update(() => state.bHidden = false);
      await tester.pump();
      await tester.pump();
      final back = editorField.evaluate().isNotEmpty;
      expect(back, isFalse, reason: 'a draft whose cell left is dropped');
    });

    testWidgets('own controller: the edited row is filtered out then back; '
        'the draft was dropped', (tester) async {
      final events = <MzCellEditEvent>[];
      await tester.pumpWidget(_S5Host(events: events));
      final state = tester.state<_S5HostState>(find.byType(_S5Host));
      await _s5OpenAndType(tester, 1, 'a', 'half');
      state.update(() => state.ids = [0, 2, 3, 4, 5]);
      await tester.pump();
      expect(editorField, findsNothing);
      state.update(() => state.ids = [0, 1, 2, 3, 4, 5]);
      await tester.pump();
      await tester.pump();
      final back = editorField.evaluate().isNotEmpty;
      expect(back, isFalse, reason: 'a draft whose cell left is dropped');
    });
  });
  group('mz_table_editing_identity_test', () {
    for (final mode in MzEditMode.values) {
      testWidgets('${mode.name} mode: an editable table without row keys '
          'says why it needs them', (tester) async {
        final h = _S6Harness(keyed: false, mode: mode);
        await h.pump(tester, ['Ann', 'Bob']);
        final error = tester.takeException();
        expect(error, isA<FlutterError>());
        expect(
          '$error',
          allOf(
            contains('An editable table needs a key on every row.'),
            contains('ReorderableListView'),
            contains('rowKey:'),
          ),
        );
      });
    }

    group('keyed rows', () {
      testWidgets('batch mode: a row added above, the staged value is '
          'written to the row it was typed in', (tester) async {
        final h = _S6Harness(keyed: true, mode: MzEditMode.batch);
        await h.pump(tester, ['Ann', 'Bob']);
        await h.type(tester, 'Bob', 'Robert');
        await submitEditor(tester);
        h.clear();
        await h.rows(tester, ['Cid', 'Ann', 'Bob']);
        expect(h.edits, ['Bob=Robert']);
        expect(h.app.pending.keys, ['Bob']);
        h.app.commitAll();
        await tester.pump();
        expect(h.written, ['Bob=Robert']);
      });

      testWidgets('row mode: a row added above while the row edit is open, '
          'its values go to the row they were typed in', (tester) async {
        final h = _S6Harness(keyed: true, mode: MzEditMode.row);
        await h.pump(tester, ['Ann', 'Bob']);
        await h.type(tester, 'Bob', 'Bobby');
        await h.rows(tester, ['Cid', 'Ann', 'Bob']);
        expect(h.edits, isEmpty, reason: 'the row edit is still open');
        // The user ends it (Enter): the cell, then the row, under Bob's key.
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(h.edits, ['Bob=Bobby']);
        expect([for (final e in h.app.rowEnds) e.rowKey], ['Bob']);
        expect(h.written, ['Bob=Bobby']);
      });

      testWidgets('batch mode: a row removed above, the values staged for two '
          'rows stay with their own rows', (tester) async {
        final h = _S6Harness(keyed: true, mode: MzEditMode.batch);
        await h.pump(tester, ['Ann', 'Bob', 'Cid']);
        await h.type(tester, 'Bob', 'Robert');
        await submitEditor(tester);
        h.clear();
        await h.rows(tester, ['Bob', 'Cid']);
        // Cid now has Bob's old index: what is typed there is Cid's own.
        await h.type(tester, 'Cid', 'Cyd');
        await submitEditor(tester);
        h.clear();
        expect(h.app.pending.keys, unorderedEquals(['Bob', 'Cid']));
        expect(h.edits, unorderedEquals(['Bob=Robert', 'Cid=Cyd']));
        h.app.commitAll();
        await tester.pump();
        expect(h.written, unorderedEquals(['Bob=Robert', 'Cid=Cyd']));
      });

      testWidgets('batch mode: a row the rows no longer have keeps its staged '
          "values under its key, the app's to write", (tester) async {
        final h = _S6Harness(keyed: true, mode: MzEditMode.batch);
        await h.pump(tester, ['Ann', 'Bob']);
        await h.type(tester, 'Bob', 'Robert');
        await submitEditor(tester);
        h.clear();
        await h.rows(tester, ['Ann', 'Cid']);
        expect(tester.takeException(), isNull);
        expect(h.app.pending.keys, ['Bob']);
        h.app.commitAll();
        await tester.pump();
        expect(h.written, ['Bob=Robert']);
      });

      testWidgets('cell mode: a rebuild with a new list of the same rows keeps '
          'the open edit and its text', (tester) async {
        final h = _S6Harness(keyed: true, mode: MzEditMode.cell);
        await h.pump(tester, ['Ann', 'Bob']);
        await h.type(tester, 'Bob', 'Robert');
        await h.rows(tester, ['Ann', 'Bob']);
        expect(h.c.cursor.value?.active, isTrue);
        // The cursor holds the row's key.
        expect(h.c.cursor.value?.rowKey, 'Bob');
        expect(find.text('Robert'), findsOneWidget);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(h.edits, ['Bob=Robert']);
      });
    });

    // ---- Rows the app writes again (records, freezed) ----------------------

    testWidgets('rows the app writes again: Tab after typing opens the next '
        'cell of the same row', (tester) async {
      final h = _S6PeopleHarness();
      await h.pump(tester, initial: const [_s6Ann, _s6Bob]);
      h.c.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 'k0',
        column: 'name',
        active: true,
      );
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(EditableText), 'Anna');
      await tester.pump();
      await sendKey(tester, LogicalKeyboardKey.tab);
      expect(h.edits.map((e) => '${e.row}:${e.value}'), ['0:Anna']);
      expect(h.rows[0], (id: 1, name: 'Anna', city: 'Oslo'));
      final at = h.c.cursor.value!;
      expect((at.active, at.column, at.rowKey), (true, 'city', 'k0'));
      expect(find.byType(EditableText), findsOneWidget);
    });

    testWidgets('rows the app writes again: Enter keeps the focused cell on '
        'its row', (tester) async {
      final h = _S6PeopleHarness();
      await h.pump(tester, initial: const [_s6Ann, _s6Bob]);
      h.focusNode.requestFocus();
      await tester.pump();
      h.c.cursor.value = const MzCellPosition(
        row: 1,
        rowKey: 'k1',
        column: 'name',
        byKeyboard: true,
      );
      await tester.pump();
      await sendKey(tester, LogicalKeyboardKey.f2);
      await tester.enterText(find.byType(EditableText), 'Bobby');
      await tester.pump();
      await submitEditor(tester);
      expect(h.rows[1], (id: 2, name: 'Bobby', city: 'Rome'));
      final at = h.c.cursor.value!;
      expect((at.active, at.rowKey), (false, 'k1'));
    });

    // ---- Equal values in two rows (blank new rows, equal records) ----------

    for (final mode in [MzEditMode.batch, MzEditMode.row]) {
      testWidgets('${mode.name} mode: a value staged in the 2nd of two equal '
          'blank rows is reported for that row', (tester) async {
        final h = _S6PeopleHarness();
        // Equal values, told apart by their keys alone.
        await h.pump(
          tester,
          initial: const [
            _s6Blank,
            _s6Blank,
            (id: 0, name: 'Zed', city: 'Kyiv'),
          ],
          mode: mode,
        );
        h.c.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 'k1',
          column: 'name',
          active: true,
        );
        await tester.pump();
        await tester.pump();
        await tester.enterText(find.byType(EditableText), 'Robert');
        await tester.pump();
        await submitEditor(tester);
        // Reported as committed, for that row (the app stages it); Enter
        // ends a row edit there too.
        expect(h.ends.map((e) => '${e.rowKey}:${e.value}'), ['k1:Robert']);
        if (mode == MzEditMode.row) {
          expect(h.rowEnds.map((e) => e.rowKey), ['k1']);
        }
      });
    }

    testWidgets('equal values: the edited one of two equal rows is removed, '
        'the open edit does not move to the other one', (tester) async {
      final h = _S6PeopleHarness();
      await h.pump(
        tester,
        initial: const [_s6Blank, (id: 0, name: 'Zed', city: 'Kyiv'), _s6Blank],
      );
      h.c.cursor.value = const MzCellPosition(
        row: 2,
        rowKey: 'k2',
        column: 'name',
        active: true,
      );
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(EditableText), 'Robert');
      await tester.pump();
      h.removeLast();
      await tester.pump();
      await tester.pump();
      // The removed row's cell shows no editor: nothing is left to commit.
      expect(find.byType(EditableText), findsNothing);
      expect(h.edits.where((e) => e.row == 0), isEmpty);
      // Dropped with its row, unreported.
      expect(h.ends, isEmpty);
    });

    testWidgets('equal values: a paste is reported once, from its start row, '
        'past a disabled row', (tester) async {
      String? clipboard = 'x\ny\nz';
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': clipboard} : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final c = MzTableController();
      addTearDown(c.dispose);
      final node = FocusNode();
      addTearDown(node.dispose);
      final pastes = <MzCellPaste>[];
      await _s6PumpEqual(
        tester,
        MzTable.builder(
          rowCount: 3,
          rowKey: (i) => 'k$i',
          indexOfRowKey: _s6KIndex(3),
          controller: c,
          focusNode: node,
          columns: _s6EqualColumns,
          style: MzTableStyle(
            row: (i) => i == 1 ? const MzRowStyle(enabled: false) : null,
          ),
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          clipboard: MzTableClipboard(onPaste: pastes.add),
          editing: MzTableEditing(onEdit: (_) {}),
        ),
      );
      node.requestFocus();
      await tester.pump();
      c.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 'k0',
        column: 'a',
        byKeyboard: true,
      );
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump();
      clipboard = null;
      // One report; the app skips the disabled row as it writes.
      expect(pastes.map((e) => (e.row, e.rowKey)), [(0, 'k0')]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('equal values: a screen reader hears "editable" only on the '
        'enabled one of two equal rows', (tester) async {
      final semantics = tester.ensureSemantics();
      await _s6PumpEqual(
        tester,
        MzTable.builder(
          rowCount: 2,
          rowKey: (i) => 'k$i',
          indexOfRowKey: _s6KIndex(2),
          columns: _s6EqualColumns,
          style: MzTableStyle(
            row: (i) => i == 0 ? const MzRowStyle(enabled: false) : null,
          ),
          navigation: const MzTableNavigation.cells(),
          editing: MzTableEditing(onEdit: (_) {}),
        ),
      );
      final editable = MzTableLocalizations.of(
        tester.element(find.byType(MzTable)),
      ).editableCell;
      final hints = [
        for (final node
            in find.semantics.byPredicate((n) => n.label == 'a7').evaluate())
          node.hint.contains(editable),
      ];
      expect(hints, [false, true]);
      semantics.dispose();
    });

    // ---- Validation results follow their row -------------------------------

    testWidgets('a warning stays on its row when a row is added above', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final c = MzTableController();
      addTearDown(c.dispose);
      // The app keeps the results by key and hands them back.
      final app = EditApp();
      addTearDown(app.dispose);
      var items = [10, 11, 12, 13];
      late StateSetter set;
      await _s6PumpEqual(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return app.listen(
              () => MzTable.builder(
                rowCount: items.length,
                rowKey: (i) => items[i],
                indexOfRowKey: (key) => switch (items.indexOf(key as int)) {
                  -1 => null,
                  final i => i,
                },
                controller: c,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(editColumnWidth),
                    text: (i) => 'a${items[i]}',
                    editor: textEditor,
                    validate: (row, value) => value == 'odd'
                        ? const MzValidation.warning('looks odd')
                        : null,
                  ),
                ],
                itemExtent: editRowHeight,
                navigation: const MzTableNavigation.cells(),
                editing: MzTableEditing(onEdit: app.onEdit, errors: app.errors),
              ),
            );
          },
        ),
      );
      c.cursor.value = const MzCellPosition(
        row: 2,
        rowKey: 12,
        column: 'a',
        active: true,
      );
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(EditableText), 'odd');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(app.ends.last.rowKey, 12);
      expect(app.errors[12]?['a']?.message, 'looks odd');
      set(() => items = [9, ...items]);
      await tester.pump();
      await tester.pump();
      // The cell of row 12 tells it, not the one now at its old index.
      bool tells(String label) => find.semantics
          .byPredicate((n) => n.label == label)
          .evaluate()
          .single
          .hint
          .contains('looks odd');
      expect((tells('a12'), tells('a11')), (true, false));
      semantics.dispose();
    });
  });
  group('mz_table_editing_keyed_by_place_test', () {
    String? clipboard;

    testWidgets('equal rows keyed by place: the paste starts at row 0 and '
        'skips the disabled row 1', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': clipboard} : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final c = MzTableController();
      addTearDown(c.dispose);
      final pastes = <MzCellPaste>[];
      final rows = [7, 7, 7];
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: rows.length,
          rowKey: (i) => 'k$i',
          indexOfRowKey: (key) => _s7IndexOf(key, rows.length),
          controller: c,
          columns: _s7Columns(rows),
          itemExtent: editRowHeight,
          style: MzTableStyle(
            row: (i) => i == 1 ? const MzRowStyle(enabled: false) : null,
          ),
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          clipboard: MzTableClipboard(onPaste: pastes.add),
          editing: const MzTableEditing(),
        ),
      );
      await tapCell(tester, 0, 'a');
      clipboard = 'x\ny\nz';
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump();
      expect(pastes.single.targetRows, [0, 2]);
      expect(pastes.single.values, [
        ['x'],
        ['y'],
      ]);
      expect(pastes.single.overflow, [
        ['z'],
      ]);
    });

    for (final mode in [MzEditMode.batch, MzEditMode.row]) {
      testWidgets('equal rows keyed by place, ${mode.name} mode: a value '
          'typed in row 1 is reported for row 1', (tester) async {
        final c = MzTableController();
        addTearDown(c.dispose);
        final edits = <String>[];
        final rows = [0, 0, 0];
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: rows.length,
            rowKey: (i) => 'k$i',
            indexOfRowKey: (key) => _s7IndexOf(key, rows.length),
            controller: c,
            columns: _s7Columns(rows),
            itemExtent: editRowHeight,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(
              mode: mode,
              onEdit: (e) {
                if (e is MzCellEditEnd) edits.add('${e.rowKey}=${e.value}');
              },
            ),
          ),
        );
        c.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 'k1',
          column: 'a',
          active: true,
        );
        await tester.pump();
        await tester.pump();
        await tester.enterText(find.byType(EditableText), 'Robert');
        await tester.pump();
        await submitEditor(tester);
        // The committed value is reported for row 1 as the user commits it
        // (the app stages it).
        expect(edits, ['k1=Robert']);
      });
    }

    testWidgets('equal rows keyed by place: Tab after typing in row 1 (the '
        'app writes a new value) opens row 1, column b', (tester) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      var rows = [0, 0, 0];
      late StateSetter set;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return MzTable.builder(
              rowCount: rows.length,
              rowKey: (i) => 'k$i',
              indexOfRowKey: (key) => _s7IndexOf(key, rows.length),
              controller: c,
              columns: _s7Columns(rows),
              itemExtent: editRowHeight,
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(
                onEdit: onCommit(
                  (e) => set(() => rows = [...rows]..[e.row] = 5),
                ),
              ),
            );
          },
        ),
      );
      await tapCell(tester, 1, 'a');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await tester.enterText(find.byType(EditableText), 'x');
      await sendKey(tester, LogicalKeyboardKey.tab);
      expect(
        cellOf(c.cursor.value),
        const MzCellPosition(row: 1, rowKey: 'k1', column: 'b', active: true),
      );
      expect(columnTexts(tester, 'a'), ['0', '5', '0']);
    });
  });
  group('mz_table_editing_hidden_column_test', () {
    for (final sliver in [false, true]) {
      final form = sliver ? 'sliver' : 'box';
      testWidgets('$form: code activates a cell of hidden column b: no editor '
          'opens', (tester) async {
        final h = _S8H();
        await h.pump(tester, sliver: sliver);
        h.hide('b');
        await tester.pump();
        h.c.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 1,
          column: 'b',
          active: true,
        );
        await tester.pump();
        await tester.pump();
        expect(find.byType(EditableText), findsNothing, reason: h.state());
        // R21: the raw address stays; nothing was reported.
        expect(h.edits, isEmpty, reason: h.state());
      });

      testWidgets('$form: Enter after code hid b while the focused cell is on '
          'b opens an editor in a shown column, or none', (tester) async {
        final h = _S8H();
        await h.pump(tester, sliver: sliver);
        await tapCell(tester, 1, 'b');
        expect(h.c.cursor.value?.column, 'b');
        h.hide('b');
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        await tester.pump();
        final cursor = h.c.cursor.value;
        expect(
          (cursor?.active ?? false) && cursor?.column == 'b',
          isFalse,
          reason: h.state(),
        );
        expect(h.edits, isEmpty, reason: h.state());
      });
    }
  });
  group('mz_table_editing_far_rows_test', () {
    testWidgets('control: Tab in the editor reaches row 30', (tester) async {
      final c = await _s9Pump(tester, 30);
      await sendKey(tester, LogicalKeyboardKey.tab);
      await tester.pump();
      expect(c.cursor.value?.row, 30);
      expect(c.cursor.value?.column, 'a');
    });

    testWidgets('Tab in the editor reaches row 100', (tester) async {
      final c = await _s9Pump(tester, 100);
      await sendKey(tester, LogicalKeyboardKey.tab);
      await tester.pump();
      expect(c.cursor.value?.row, 100);
      expect(c.cursor.value?.column, 'a');
    });
  });
  group('mz_table_editing_date_typed_test', () {
    late List<_S10Item> items;
    late MzTableController controller;
    late List<Object?> edits;

    Future<void> pump(WidgetTester tester) async {
      items = [for (var i = 0; i < 5; i++) _S10Item(i)];
      edits = [];
      controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: items.length,
          rowKey: (row) => items[row].id,
          itemExtent: editRowHeight,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          editing: MzTableEditing(
            onEdit: onCommit((edit) => edits.add(edit.value)),
          ),
          columns: [
            MzColumn(
              id: 'when',
              type: MzColumnType.date(
                value: (row) => items[row].when,
                editable: true,
              ),
            ),
          ],
        ),
      );
      // The legacy `cursor.focusCell` and a focus request on the table.
      await tapCell(tester, 1, 'when');
    }

    testWidgets('a key typed on a date cell starts the date entry with it', (
      tester,
    ) async {
      await pump(tester);
      expect(controller.cursor.value?.row, 1);
      expect(controller.cursor.value?.active, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pumpAndSettle();
      expect(editorText(tester), '2');
      // The rest of the date, then Down: Enter mode commits and moves on.
      await tester.enterText(editorField, '2024-05-01');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(edits, [DateTime(2024, 5)]);
      expect(controller.cursor.value?.active, isFalse);
      expect(controller.cursor.value?.row, items[2].id);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });
}
