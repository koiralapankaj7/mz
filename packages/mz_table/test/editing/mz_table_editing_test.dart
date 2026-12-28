import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/action_cost_budgets.dart';
import '../support/counting_delegate.dart';
import '../support/edit_harness.dart';
import '../support/perf_harness.dart';
import '../support/row_counters.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

MzColumn _s3Column(
  String id, {
  double width = editColumnWidth,
  bool hidden = false,
  bool minimized = false,
}) => MzColumn(
  id: id,
  title: id.toUpperCase(),
  width: MzColumnWidth.fixed(width),
  text: (row) => '$id$row',
  editor: textEditor,
  hidden: hidden,
  minimized: minimized,
  groupShow: id == 'b' ? MzColumnGroupShow.open : MzColumnGroupShow.always,
);

List<MzColumnNode> _s3Grouped({
  bool expanded = true,
  bool hidden = false,
  bool minimized = false,
}) => [
  _s3Column('a'),
  MzColumnGroup(
    id: 'g',
    collapsible: true,
    expanded: expanded,
    children: [
      _s3Column('b', hidden: hidden, minimized: minimized),
      _s3Column('c'),
    ],
  ),
];

/// The ways column b goes: the columns the app builds the table with
/// next (as its column menu, column chooser or a saved view do).
final _s3Ways = <String, List<MzColumnNode> Function()>{
  'hidden': () => _s3Grouped(hidden: true),
  'minimized': () => _s3Grouped(minimized: true),
  'in a collapsed group': () => _s3Grouped(expanded: false),
  'made zero wide': () => [
    _s3Column('a'),
    _s3Column('b', width: 0),
    _s3Column('c'),
  ],
  'replaced without it': () => [_s3Column('a'), _s3Column('c')],
};

class _S3Harness {
  final c = MzTableController();
  final edits = <String>[];
  final ends = <MzCellEditEvent>[];
  final rowEdits = <String>[];
  late StateSetter _set;
  List<MzColumnNode> columns = _s3Grouped();

  void setColumns(List<MzColumnNode> next) => _set(() => columns = next);

  void activate(int row, Object column) => c.cursor.value = MzCellPosition(
    row: row,
    rowKey: row,
    column: column,
    active: true,
  );

  bool get active => c.cursor.value?.active ?? false;

  Future<void> pump(WidgetTester tester, {MzEditMode? mode}) async {
    addTearDown(c.dispose);
    final editMode = mode ?? MzEditMode.cell;
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          _set = setState;
          return MzTable.builder(
            rowCount: 5,
            rowKey: (i) => i,
            controller: c,
            columns: columns,
            itemExtent: editRowHeight,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(
              mode: editMode,
              onEdit: (e) {
                switch (e) {
                  case MzRowEditEnd():
                    rowEdits.add('${e.rowKey}:${e.values}');
                  case MzCellEditEnd():
                    ends.add(e);
                    // A cell-mode commit is the app's to write.
                    if (!e.cancelled && editMode == MzEditMode.cell) {
                      edits.add('${e.rowKey}:${e.columnId}=${e.value}');
                    }
                  default:
                }
              },
            ),
          );
        },
      ),
    );
  }
}

MzColumn _s4Col(String id, {MzColumnPin pin = MzColumnPin.none}) => MzColumn(
  id: id,
  title: id,
  width: const MzColumnWidth.fixed(200),
  pin: pin,
  actions: const {...MzColumnAction.defaults, MzColumnAction.minimize},
  text: (row) => '$id$row',
  editor: textEditor,
);

bool _s4Minimized(WidgetTester tester, Object id) =>
    solutionOf(tester).budgetMinimizedIds.contains(id);

/// An immutable row: edits return a copy.
@immutable
class _S5Order {
  const _S5Order(this.id, this.name, this.note);
  final int id;
  final String name;
  final String note;
  _S5Order copyWith({String? name, String? note}) =>
      _S5Order(id, name ?? this.name, note ?? this.note);
}

List<MzColumnNode> _s5Columns(List<_S5Order> Function() items) => [
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(120),
    text: (row) => items()[row].name,
    value: (row) => items()[row].name,
    editor: textEditor,
  ),
  MzColumn(
    id: 'note',
    width: const MzColumnWidth.fixed(120),
    text: (row) => items()[row].note,
  ),
];

const _s7Rows = 200;

/// Builds [builder] with the value [app] stages for [row] in [column],
/// again only when that value changes (as a `Selector` of a listenable).
class _S7Staged extends StatefulWidget {
  const _S7Staged({
    required this.app,
    required this.row,
    required this.column,
    required this.builder,
  });

  final EditApp app;
  final int row;
  final Object column;
  final Widget Function(String? staged) builder;

  @override
  State<_S7Staged> createState() => _S7StagedState();
}

class _S7StagedState extends State<_S7Staged> {
  String? _staged;

  String? _read() => widget.app.has(widget.row, widget.column)
      ? '${widget.app.valueOf(widget.row, widget.column)}'
      : null;

  void _changed() {
    final staged = _read();
    if (staged != _staged) setState(() => _staged = staged);
  }

  @override
  void initState() {
    super.initState();
    _staged = _read();
    widget.app.addListener(_changed);
  }

  @override
  void dispose() {
    widget.app.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_staged);
}

const _s7Columns = 20;

final _s8Columns = <MzColumnNode>[
  for (final id in ['a', 'b', 'c'])
    MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(editColumnWidth),
      text: (row) => '$id$row',
      editor: textEditor,
    ),
];

Future<void> _s8Key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
  await tester.pump();
}

TextEditingValue _s8Editor(WidgetTester tester) =>
    tester.widget<EditableText>(editorField).controller.value;

class _S9Item {
  _S9Item(this.id, this.name, this.qty);
  final int id;
  String name;
  int qty;
}

List<MzColumnNode> _s9Columns(List<_S9Item> items) => [
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(150),
    text: (i) => items[i].name,
    value: (i) => items[i].name,
    editor: textEditor,
  ),
  MzColumn(
    id: 'qty',
    width: const MzColumnWidth.fixed(100),
    value: (i) => items[i].qty,
    parse: (text) =>
        int.tryParse(text) ?? (throw const FormatException('Not a number')),
    validate: (i, v) => (v! as int) >= 0 ? null : 'Must be ≥ 0',
    editor: textEditor,
  ),
];

/// The app's write of a committed cell into [items].
ValueChanged<MzCellEditEvent> _s9Write(
  List<_S9Item> items, {
  List<(int, Object, Object?)>? commits,
}) => onCommit((edit) {
  commits?.add((edit.rowKey! as int, edit.columnId, edit.value));
  final item = items[edit.row];
  switch (edit.columnId) {
    case 'name':
      item.name = edit.value! as String;
    case 'qty':
      item.qty = edit.value! as int;
  }
});

Future<void> _s9Pump(WidgetTester tester, Widget table) => tester.pumpWidget(
  MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 400, height: 300, child: table),
      ),
    ),
  ),
);

Widget _s9Table(
  List<_S9Item> items,
  MzTableController controller, {
  List<MzColumnNode>? columns,
  MzTableNavigation? navigation,
  MzTableEditing? editing,
}) => MzTable.builder(
  rowCount: items.length,
  rowKey: (i) => items[i].id,
  columns: columns ?? _s9Columns(items),
  controller: controller,
  navigation: navigation,
  editing: editing ?? MzTableEditing(onEdit: _s9Write(items)),
);

/// Opens [column]'s editor on [row] and submits [text].
Future<void> _s9Edit(
  WidgetTester tester,
  MzTableController controller,
  List<_S9Item> items,
  int row,
  Object column,
  String text,
) async {
  controller.cursor.value = MzCellPosition(
    row: row,
    rowKey: items[row].id,
    column: column,
    active: true,
  );
  await tester.pump();
  await tester.pump();
  await tester.enterText(find.byType(EditableText), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
}

MzTableController _s9Controller() {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  return controller;
}

/// What FocusManager does on AppLifecycleState.inactive on desktop/web:
/// remembers the primary focus and focuses the root scope.
Future<FocusNode?> _s10SwitchAway(WidgetTester tester) async {
  final manager = FocusManager.instance;
  final suspended = manager.primaryFocus;
  suspended!.ancestors
      .lastWhere((node) => node is FocusScopeNode && node != manager.rootScope)
      .unfocus();
  await tester.pump();
  return suspended;
}

/// What it does on resumed: the suspended node gets the focus back unless
/// the focus moved meanwhile.
Future<void> _s10SwitchBack(WidgetTester tester, FocusNode? suspended) async {
  final manager = FocusManager.instance;
  if (manager.primaryFocus == manager.rootScope) suspended?.requestFocus();
  await tester.pump();
}

const _s10A1 = MzCellPosition(row: 1, rowKey: 1, column: 'a', active: true);

Widget _s10Table(
  MzTableController c, {
  MzEditMode mode = MzEditMode.cell,
  bool navigates = true,
  ValueChanged<MzCellEditEvent>? onEdit,
  Object? Function(int row, MzColumn column, Object? value)? validate,
  MzTableSelection? selection,
  MzRowSwiping? rowSwiping,
}) => MzTable.builder(
  rowCount: 5,
  rowKey: (i) => i,
  indexOfRowKey: (key) => key as int,
  controller: c,
  columns: editColumns,
  itemExtent: editRowHeight,
  navigation: navigates ? const MzTableNavigation.cells() : null,
  selection: selection,
  rowSwiping: rowSwiping,
  editing: MzTableEditing(mode: mode, onEdit: onEdit, validate: validate),
);

class _S11Item {
  _S11Item(this.id, this.name, this.qty);
  final int id;
  String name;
  int qty;
}

List<MzColumnNode> _s11Columns(List<_S11Item> items) => [
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(150),
    text: (row) => items[row].name,
    editor: textEditor,
  ),
  MzColumn(
    id: 'qty',
    width: const MzColumnWidth.fixed(100),
    text: (row) => '${items[row].qty}',
    value: (row) => items[row].qty,
    editor: textEditor,
  ),
];

/// A name starting with Z needs a quantity of 10 or more.
String? _s11Rule(_S11Item item, Map<Object, Object?> values) {
  final name = values['name'] as String? ?? item.name;
  final qty = values['qty'] as int? ?? item.qty;
  return name.startsWith('Z') && qty < 10 ? 'Z needs 10 or more' : null;
}

void _s11Clipboard(WidgetTester tester, String text) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => call.method == 'Clipboard.getData' ? {'text': text} : null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
}

Future<void> _s11Pump(
  WidgetTester tester, {
  required List<_S11Item> items,
  required MzEditMode mode,
  required ValueChanged<MzCellPaste> onPaste,
  required ValueChanged<MzCellEditEvent> onEdit,
  MzRowValidator? validateRow,
}) => pumpApp(
  tester,
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
      height: 300,
      child: MzTable.builder(
        rowCount: items.length,
        rowKey: (row) => items[row].id,
        columns: _s11Columns(items),
        itemExtent: editRowHeight,
        navigation: const MzTableNavigation.cells(),
        selection: const MzTableSelection.cells(columns: true),
        clipboard: MzTableClipboard(onPaste: onPaste),
        editing: MzTableEditing(
          mode: mode,
          validateRow: validateRow,
          onEdit: onEdit,
        ),
      ),
    ),
  ),
);

Future<void> _s11Paste(WidgetTester tester, int row) async {
  await tapCell(tester, row, 'name');
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

/// Rows read live from [rows], keyed `k<row>`; [notify] tells the table
/// that they changed in place.
final class _S12LiveRows extends MzTableDelegate with ChangeNotifier {
  _S12LiveRows(this.rows);

  void notify() => notifyListeners();

  final List<int> rows;

  @override
  int get rowCount => rows.length;

  @override
  Object? rowKey(int index) => 'k${rows[index]}';

  @override
  int? indexOfRowKey(Object key) {
    final at = rows.indexWhere((row) => 'k$row' == key);
    return at < 0 ? null : at;
  }
}

final List<MzColumnNode> _s13Columns = [
  for (var c = 0; c < 8; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(editColumnWidth),
      text: (row) => 'c$c-$row',
      editor: textEditor,
    ),
];

Widget _s13Table(MzTableController controller, {required bool sliver}) {
  final editing = MzTableEditing(onEdit: (_) {});
  if (!sliver) {
    return MzTable.builder(
      rowCount: 20,
      rowKey: (row) => row,
      columns: _s13Columns,
      itemExtent: editRowHeight,
      controller: controller,
      navigation: const MzTableNavigation.cells(),
      editing: editing,
    );
  }
  return CustomScrollView(
    slivers: [
      MzSliverTable.builder(
        rowCount: 20,
        rowKey: (row) => row,
        columns: _s13Columns,
        itemExtent: editRowHeight,
        controller: controller,
        navigation: const MzTableNavigation.cells(),
        editing: editing,
      ),
    ],
  );
}

class _S16Item {
  _S16Item(this.id, this.code);
  final int id;
  String code;
}

List<MzColumnNode> _s16Columns(List<_S16Item> items) => [
  MzColumn(
    id: 'code',
    width: const MzColumnWidth.fixed(150),
    text: (row) => items[row].code,
    editor: textEditor,
  ),
];

Future<(MzTableController, List<_S16Item>)> _s16PumpFocused(
  WidgetTester tester,
) async {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  final items = [_S16Item(1, 'a'), _S16Item(2, 'b')];
  await pumpTable(
    tester,
    Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        height: 200,
        child: MzTable.builder(
          rowCount: items.length,
          rowKey: (row) => items[row].id,
          columns: _s16Columns(items),
          controller: controller,
          editing: const MzTableEditing(),
          navigation: const MzTableNavigation.cells(),
        ),
      ),
    ),
  );
  await tester.tapAt(tester.getTopLeft(dataRow(1)) + const Offset(20, 10));
  await tester.pump();
  final cursor = controller.cursor.value!;
  expect(
    (cursor.rowKey, cursor.column, cursor.active),
    (items[1].id, 'code', false),
  );
  return (controller, items);
}

enum _S17Level { low, high }

@immutable
class _S17Task {
  const _S17Task(this.id, this.level, {this.done = false});
  final int id;
  final _S17Level level;
  final bool done;
  _S17Task withLevel(_S17Level level) => _S17Task(id, level, done: done);
  _S17Task withDone({required bool done}) => _S17Task(id, level, done: done);
}

Future<void> _s17Pump(
  WidgetTester tester,
  MzTableController controller,
  List<_S17Task> tasks,
  List<MzColumn> columns, {
  MzRowValidator? validateRow,
  ValueChanged<MzCellEditEvent>? onEdit,
  bool navigation = false,
  MzTableSelection? selection,
}) => pumpApp(
  tester,
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
      height: 300,
      child: MzTable.builder(
        rowCount: tasks.length,
        rowKey: (i) => tasks[i].id,
        indexOfRowKey: (key) => tasks.indexWhere((t) => t.id == key),
        columns: columns,
        itemExtent: editRowHeight,
        controller: controller,
        navigation: navigation ? const MzTableNavigation.cells() : null,
        selection: selection,
        editing: MzTableEditing(validateRow: validateRow, onEdit: onEdit),
      ),
    ),
  ),
);

/// Counts its states: a new one means the cell's widgets were remounted.
class _S18Counter extends StatefulWidget {
  const _S18Counter();

  static int created = 0;
  static int builds = 0;

  @override
  State<_S18Counter> createState() => _S18CounterState();
}

class _S18CounterState extends State<_S18Counter> {
  _S18CounterState() {
    _S18Counter.created++;
  }

  int n = 0;

  @override
  Widget build(BuildContext context) {
    _S18Counter.builds++;
    return Text('n$n');
  }
}

String _s18Text(int i) => 't$i';

Widget _s18CounterCell(BuildContext context, MzTableVicinity cell) =>
    const _S18Counter();

Future<MzTableController> _s18Pump(
  WidgetTester tester, {
  bool editing = true,
  bool cellNavigation = true,
  MzTableController? controller,
}) async {
  final c = controller ?? MzTableController();
  if (controller == null) addTearDown(c.dispose);
  await pumpApp(
    tester,
    Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        height: 200,
        child: MzTable.builder(
          rowCount: 2,
          rowKey: (row) => row,
          indexOfRowKey: (key) => key as int,
          controller: c,
          editing: editing ? const MzTableEditing() : null,
          navigation: cellNavigation ? const MzTableNavigation.cells() : null,
          header: null,
          itemExtent: editRowHeight,
          columns: const [
            MzColumn(
              id: 'a',
              width: MzColumnWidth.fixed(100),
              cellBuilder: _s18CounterCell,
            ),
            MzColumn(
              id: 'b',
              width: MzColumnWidth.fixed(100),
              text: _s18Text,
              editor: textEditor,
            ),
          ],
        ),
      ),
    ),
  );
  return c;
}

// Row 0's counter.
_S18CounterState _s18First(WidgetTester tester) =>
    tester.state<_S18CounterState>(
      find.descendant(of: dataRow(0), matching: find.byType(_S18Counter)),
    );

MzCellPosition _s18At(int row, Object column, {bool active = true}) =>
    MzCellPosition(row: row, rowKey: row, column: column, active: active);

void main() {
  group('mz_table_editing_test', () {
    test('an event names its row by key, else by index', () {
      const keyed = MzCellEditStart(
        row: 3,
        rowKey: 'k',
        columnId: 'a',
        value: 1,
      );
      const plain = MzCellEditStart(
        row: 3,
        rowKey: null,
        columnId: 'a',
        value: 1,
      );
      expect(keyed.rowId, 'k');
      expect(plain.rowId, 3);
    });

    test('an end is cancelled by Escape only', () {
      MzCellEditEnd end(MzCellEditEndReason reason) => MzCellEditEnd(
        row: 0,
        rowKey: null,
        columnId: 'a',
        oldValue: 1,
        value: 2,
        reason: reason,
      );
      for (final reason in MzCellEditEndReason.values) {
        expect(end(reason).cancelled, reason == MzCellEditEndReason.escape);
      }
      const row = MzRowEditEnd(
        row: 0,
        rowKey: 1,
        columnId: 'a',
        values: {},
        reason: MzCellEditEndReason.escape,
      );
      expect(row.cancelled, isTrue);
      const update = MzCellEditUpdate(
        row: 0,
        rowKey: 1,
        columnId: 'a',
        text: TextEditingValue(text: 'x'),
      );
      expect(update.toString(), contains('"x"'));
    });

    // Not const: two equal fills that are not one canonical object.
    // ignore_for_file: prefer_const_constructors
    // ignore_for_file: prefer_const_literals_to_create_immutables
    test('a fill is equal by source, target and rows', () {
      final a = MzCellFill(
        source: MzCellRange.cell(1, 'a'),
        target: MzCellRange(1, 'a', 4, 'a'),
        sourceRows: [1],
        sourceColumns: ['a'],
        targetRows: [2, 3, 4],
        targetColumns: ['a'],
      );
      final b = MzCellFill(
        source: MzCellRange.cell(1, 'a'),
        target: MzCellRange(1, 'a', 4, 'a'),
        sourceRows: [1],
        sourceColumns: ['a'],
        targetRows: [2, 3, 4],
        targetColumns: ['a'],
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      final skipping = MzCellFill(
        source: a.source,
        target: a.target,
        sourceRows: a.sourceRows,
        sourceColumns: a.sourceColumns,
        targetRows: [2, 4],
        targetColumns: a.targetColumns,
      );
      expect(a, isNot(skipping));
    });

    test('every editor of a row needs row mode', () {
      expect(
        () => MzTableEditing(rowEditors: MzRowEditors.all),
        throwsAssertionError,
      );
      expect(
        const MzTableEditing(
          mode: MzEditMode.row,
          rowEditors: MzRowEditors.all,
        ).rowEditors,
        MzRowEditors.all,
      );
    });
  });
  group('mz_table_editing_draft_test', () {
    test('begin holds the cell and value, with a text controller on ask', () {
      final draft = MzEditDraft();
      addTearDown(draft.dispose);
      var notes = 0;
      draft.addListener(() => notes++);
      const cell = MzTableVicinity(row: 1, column: 'a');
      draft.begin(cell, value: 42, text: '42');
      expect(draft.cell, cell);
      expect(draft.value, 42);
      expect(draft.text?.text, '42');
      expect(draft.initialText, '42');
      draft
        ..value = 43
        ..value = 43;
      expect(notes, 2);
      draft.clear();
      expect(draft.cell, isNull);
      expect(draft.text, isNull);
      expect(notes, 3);
      draft.clear();
      expect(notes, 3, reason: 'nothing to clear');
    });
  });
  group('mz_table_editing_cells_test', () {
    late List<MzCellEditEnd> edits;
    late EditApp app;
    late MzTableController controller;

    setUp(() {
      edits = [];
      app = EditApp();
      controller = MzTableController();
    });
    tearDown(() {
      controller.dispose();
      app.dispose();
    });

    MzCellPosition? cursor() => controller.cursor.value;
    bool focusedAt(int row, Object column) =>
        cursor()?.row == row &&
        cursor()?.column == column &&
        !(cursor()?.active ?? true);
    bool editingAt(int row, Object column) =>
        cursor()?.row == row &&
        cursor()?.column == column &&
        (cursor()?.active ?? false);
    bool active() => cursor()?.active ?? false;

    Widget table({
      int rows = 10,
      List<MzColumnNode>? columns,
      Object? Function(MzColumn column, String text)? parse,
      Object? Function(int row, MzColumn column, Object? value)? validate,
      MzRowValidator? validateRow,
      MzTableNavigation navigation = const MzTableNavigation.cells(),
    }) => app.listen(
      () => MzTable.builder(
        rowCount: rows,
        rowKey: (row) => row,
        indexOfRowKey: (key) => key as int,
        columns: columns ?? editColumns,
        itemExtent: editRowHeight,
        controller: controller,
        navigation: navigation,
        editing: MzTableEditing(
          parse: parse,
          validate: validate,
          validateRow: validateRow,
          onEdit: onCommit(edits.add, also: app.onEdit),
          pending: app.pending,
          errors: app.errors,
        ),
      ),
    );

    group('cell mode', () {
      testWidgets('Enter edits; submitting reports the value and gives the '
          'focus back to the table', (tester) async {
        await pumpTable(tester, table());
        await tapCell(tester, 2, 'a');
        expect(focusedAt(2, 'a'), isTrue);
        await sendKey(tester, LogicalKeyboardKey.enter);
        expect(editingAt(2, 'a'), isTrue);
        expect(editorText(tester), 'a2');
        await typeInEditor(tester, 'new');
        await submitEditor(tester);
        expect(edits.single.value, 'new');
        // The rows are their indexes, keyed by themselves.
        expect(edits.single.row, 2);
        expect(edits.single.rowKey, 2);
        expect(edits.single.columnId, 'a');
        expect(active(), isFalse);
        expect(app.ends.single.reason, MzCellEditEndReason.enter);
        expect(app.ends.single.cancelled, isFalse);
        // The keys move on from the cell.
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        expect(focusedAt(3, 'a'), isTrue);
      });

      testWidgets('F2 edits too; Escape cancels and keeps the cell focused', (
        tester,
      ) async {
        await pumpTable(tester, table());
        await tapCell(tester, 1, 'b');
        await sendKey(tester, LogicalKeyboardKey.f2);
        expect(editingAt(1, 'b'), isTrue);
        await typeInEditor(tester, 'dropped');
        await sendKey(tester, LogicalKeyboardKey.escape);
        expect(active(), isFalse);
        expect(focusedAt(1, 'b'), isTrue);
        expect(edits, isEmpty);
        expect(app.ends.single.reason, MzCellEditEndReason.escape);
        expect(app.ends.single.cancelled, isTrue);
      });

      testWidgets("F4 and Alt+Down open the focused cell's editor, keeping "
          'its value', (tester) async {
        await pumpTable(tester, table());
        await tapCell(tester, 1, 'b');
        await sendKey(tester, LogicalKeyboardKey.f4);
        expect(editingAt(1, 'b'), isTrue);
        expect(editorText(tester), 'b1');
        await sendKey(tester, LogicalKeyboardKey.escape);
        expect(active(), isFalse);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
        expect(editingAt(1, 'b'), isTrue);
        expect(editorText(tester), 'b1');
      });

      testWidgets('typing on a focused cell starts editing with that text', (
        tester,
      ) async {
        await pumpTable(tester, table());
        await tapCell(tester, 1, 'a');
        await sendKey(tester, LogicalKeyboardKey.keyX);
        expect(editingAt(1, 'a'), isTrue);
        expect(editorText(tester), 'x');
        await typeInEditor(tester, 'xy');
        await submitEditor(tester);
        expect(edits.single.value, 'xy');
        // A cell without an editor ignores typing.
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        expect(focusedAt(1, 'c'), isTrue);
        await sendKey(tester, LogicalKeyboardKey.keyQ);
        expect(active(), isFalse);
      });

      // A hidden column keeps the focus (the keys come back to it), not an
      // edit: typing or F2 there edits nothing, with or without canActivate.
      for (final restrict in [false, true]) {
        testWidgets('typing on a focused cell whose column hid edits nothing'
            '${restrict ? ' (canActivate)' : ''}', (tester) async {
          // The same settings across the app's builds.
          final navigation = MzTableNavigation.cells(
            canActivate: restrict ? (cell) => true : null,
          );
          Widget shown({bool hidden = false}) => table(
            // The app hides column a.
            columns: [
              for (final column in editColumns.cast<MzColumn>())
                if (column.id == 'a')
                  column.copyWith(hidden: hidden)
                else
                  column,
            ],
            navigation: navigation,
          );
          await pumpTable(tester, shown());
          await tapCell(tester, 1, 'a');
          await pumpTable(tester, shown(hidden: true));
          expect((cursor()?.row, cursor()?.column), (1, 'a'));
          await sendKey(tester, LogicalKeyboardKey.keyX);
          await sendKey(tester, LogicalKeyboardKey.f2);
          expect(tester.takeException(), isNull);
          expect(active(), isFalse);
          expect(editorField, findsNothing);
        });
      }

      testWidgets('Enter on a cell without an editor activates it', (
        tester,
      ) async {
        final activated = <(Object?, Object?)>[];
        await pumpTable(
          tester,
          table(
            navigation: MzTableNavigation.cells(
              onCellActivate: (event) =>
                  activated.add((event.row, event.column)),
            ),
          ),
        );
        await tapCell(tester, 3, 'c');
        await sendKey(tester, LogicalKeyboardKey.enter);
        expect(active(), isFalse);
        expect(activated, const [(3, 'c')]);
      });

      testWidgets('a parse error keeps the editor open with its message', (
        tester,
      ) async {
        await pumpTable(
          tester,
          table(
            parse: (column, text) =>
                int.tryParse(text) ?? (throw const FormatException('Number')),
          ),
        );
        await tapCell(tester, 2, 'a');
        await sendKey(tester, LogicalKeyboardKey.enter);
        await typeInEditor(tester, 'x');
        await submitEditor(tester);
        expect(edits, isEmpty);
        expect(editingAt(2, 'a'), isTrue);
        expect(find.text('Number'), findsOne);
        expect(app.ends, isEmpty, reason: 'a refused value is not reported');
        await typeInEditor(tester, '42');
        await submitEditor(tester);
        expect(edits.single.value, 42);
        expect(find.text('Number'), findsNothing);
      });

      // Rewritten to the new contract (rule 5, s5 ruling): code that ends
      // the edit (the cursor made inactive) reports nothing, as setting
      // `TextEditingController.text` does not call `onChanged`.
      testWidgets('code cancelling an editor with a parse error closes it and '
          'drops the message, reporting nothing', (tester) async {
        await pumpTable(
          tester,
          table(
            parse: (column, text) =>
                int.tryParse(text) ?? (throw const FormatException('Number')),
          ),
        );
        await tapCell(tester, 2, 'a');
        await sendKey(tester, LogicalKeyboardKey.enter);
        await typeInEditor(tester, 'x');
        await submitEditor(tester);
        expect(find.text('Number'), findsOne);
        controller.cursor.value = cursor()!.copyWith(active: false);
        controller.draft.clear();
        await tester.pump();
        expect(active(), isFalse);
        expect(find.text('Number'), findsNothing);
        expect(edits, isEmpty);
        expect(app.ends, isEmpty);
      });

      testWidgets('an error a parse throws that is no FormatException is '
          'reported, not shown', (tester) async {
        await pumpTable(
          tester,
          table(parse: (column, text) => throw StateError('no')),
        );
        await tapCell(tester, 2, 'a');
        await sendKey(tester, LogicalKeyboardKey.enter);
        await typeInEditor(tester, 'x');
        await submitEditor(tester);
        expect(tester.takeException(), isA<StateError>());
        expect(edits, isEmpty);
        expect(find.text('Bad state: no'), findsNothing);
      });

      testWidgets('validate refuses with a message; a warning accepts', (
        tester,
      ) async {
        await pumpTable(
          tester,
          table(
            validate: (row, column, value) => switch (value) {
              'bad' => 'Not that',
              'meh' => const MzValidation.warning('Sure?'),
              _ => null,
            },
          ),
        );
        await tapCell(tester, 2, 'a');
        await sendKey(tester, LogicalKeyboardKey.enter);
        await typeInEditor(tester, 'bad');
        await submitEditor(tester);
        expect(edits, isEmpty);
        expect(find.text('Not that'), findsOne);
        expect(app.ends, isEmpty);
        await typeInEditor(tester, 'meh');
        await submitEditor(tester);
        expect(edits.single.value, 'meh');
        expect(app.ends.single.reason, MzCellEditEndReason.enter);
        expect(app.ends.single.validation, const MzValidation.warning('Sure?'));
      });

      testWidgets('validateRow guards single cell commits', (tester) async {
        await pumpTable(
          tester,
          table(
            validateRow: (row, values) => values['a'] == 'x' ? 'Row' : null,
          ),
        );
        await tapCell(tester, 1, 'a');
        await sendKey(tester, LogicalKeyboardKey.enter);
        await typeInEditor(tester, 'x');
        await submitEditor(tester);
        expect(edits, isEmpty);
        expect(find.text('Row'), findsOne);
      });

      testWidgets('Tab commits the editor and moves to the next editor', (
        tester,
      ) async {
        await pumpTable(tester, table());
        await tapCell(tester, 1, 'a');
        await sendKey(tester, LogicalKeyboardKey.enter);
        await typeInEditor(tester, 'one');
        await sendKey(tester, LogicalKeyboardKey.tab);
        expect(edits.single.value, 'one');
        expect(editingAt(1, 'b'), isTrue);
        // Past the last editor of the row: the next row's first.
        await sendKey(tester, LogicalKeyboardKey.tab);
        expect(editingAt(2, 'a'), isTrue);
      });

      testWidgets('a tap on another cell commits the edit', (tester) async {
        await pumpTable(tester, table());
        await tapCell(tester, 1, 'a');
        await sendKey(tester, LogicalKeyboardKey.enter);
        await typeInEditor(tester, 'tapped');
        await tapCell(tester, 4, 'b');
        await tester.pump();
        expect(edits.single.value, 'tapped');
        expect(app.ends.single.reason, MzCellEditEndReason.tap);
      });
    });
  });
  group('mz_table_editing_columns_test', () {
    for (final MapEntry(key: how, value: go) in _s3Ways.entries) {
      testWidgets('column b $how mid-edit: the edit ends, nothing written or '
          'reported', (tester) async {
        final h = _S3Harness();
        await h.pump(tester);
        h.activate(1, 'b');
        await tester.pump();
        await tester.pump();
        await tester.enterText(find.byType(EditableText), 'half');
        await tester.pump();
        h.setColumns(go());
        await tester.pump();
        await tester.pump();
        expect(h.edits, isEmpty);
        // R21: the cursor keeps the address; no cell shows an editor for it.
        expect(h.active, isTrue);
        expect(find.byType(EditableText), findsNothing);
        expect(h.ends, isEmpty);
        expect(h.c.draft.text?.text, 'half');
      });
    }

    testWidgets('column b hidden mid-edit from the keyboard: the table keeps '
        'the keys, and Enter edits a cell that shows', (tester) async {
      final h = _S3Harness();
      await h.pump(tester);
      await tapCell(tester, 1, 'b');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await tester.enterText(find.byType(EditableText), 'half');
      await tester.pump();
      h.setColumns(_s3Grouped(hidden: true));
      await tester.pump();
      await tester.pump();
      expect(h.edits, isEmpty);
      // R21: the cursor keeps the address; no cell shows an editor for it.
      expect(h.active, isTrue);
      // The table keeps the keyboard: the arrows move its cursor.
      expect(
        FocusManager.instance.primaryFocus?.context?.widget,
        isNot(isA<EditableText>()),
      );
      h.c.cursor.value = const MzCellPosition(row: 1, rowKey: 1, column: 'c');
      await tester.pump();
      await sendKey(tester, LogicalKeyboardKey.enter);
      expect((h.active, h.c.cursor.value?.column), (true, 'c'));
      expect(find.byType(EditableText), findsOneWidget);
    });

    testWidgets('row mode: column b hidden mid-edit reports no row', (
      tester,
    ) async {
      final h = _S3Harness();
      await h.pump(tester, mode: MzEditMode.row);
      h.activate(1, 'b');
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(EditableText), 'half');
      await tester.pump();
      h.setColumns(_s3Grouped(hidden: true));
      await tester.pump();
      await tester.pump();
      expect(h.rowEdits, isEmpty);
      expect(h.ends, isEmpty);
      // R21: the cursor keeps the address; no cell shows an editor for it.
      expect(h.active, isTrue);
      expect(h.c.draft.text?.text, 'half');
    });

    // A cell activated from code in a column that shows no cell to edit
    // never opens.
    for (final MapEntry(key: how, value: go) in (Map.of(
      _s3Ways,
    )..remove('replaced without it')).entries) {
      testWidgets('a cell activated from code in column b $how does not open', (
        tester,
      ) async {
        final h = _S3Harness();
        await h.pump(tester);
        h.setColumns(go());
        await tester.pump();
        h.activate(1, 'b');
        await tester.pump();
        await tester.pump();
        // R21: the cursor keeps the address; no cell shows an editor for it.
        expect(h.active, isTrue);
        expect(find.byType(EditableText), findsNothing);
        expect(h.ends, isEmpty);
        // A cell that shows still opens.
        h.activate(1, 'a');
        await tester.pump();
        await tester.pump();
        expect(
          h.c.cursor.value,
          const MzCellPosition(row: 1, rowKey: 1, column: 'a', active: true),
        );
        expect(find.byType(EditableText), findsOneWidget);
      });
    }

    testWidgets('a column added, then activated, opens its editor', (
      tester,
    ) async {
      final h = _S3Harness();
      await h.pump(tester);
      h.setColumns([_s3Column('a'), _s3Column('d')]);
      await tester.pump();
      h.activate(1, 'd');
      await tester.pump();
      await tester.pump();
      expect(
        h.c.cursor.value,
        const MzCellPosition(row: 1, rowKey: 1, column: 'd', active: true),
      );
      expect(find.byType(EditableText), findsOneWidget);
    });
  });
  group('mz_table_editing_columns_budget_test', () {
    testWidgets('a window that shrinks mid-edit keeps the edited column '
        'whole; it minimizes once the edit ends', (tester) async {
      final edits = <String>[];
      final ends = <MzCellEditEnd>[];
      final c = MzTableController();
      addTearDown(c.dispose);
      var width = 800.0;
      late StateSetter set;
      await pumpTable(
        tester,
        size: const Size(800, 300),
        Align(
          alignment: Alignment.topLeft,
          child: StatefulBuilder(
            builder: (context, s) {
              set = s;
              return SizedBox(
                width: width,
                height: 300,
                child: MzTable.builder(
                  rowCount: 5,
                  rowKey: (i) => i,
                  controller: c,
                  columns: [
                    _s4Col('p1', pin: MzColumnPin.leading),
                    _s4Col('p2', pin: MzColumnPin.leading),
                    _s4Col('b1'),
                    _s4Col('b2'),
                  ],
                  itemExtent: editRowHeight,
                  navigation: const MzTableNavigation.cells(),
                  pinning: const MzTablePinning(
                    budget: MzPinBudget(
                      maxLeading: MzPinExtent.fraction(0.6),
                      minimizeFirst: true,
                    ),
                  ),
                  editing: MzTableEditing(
                    onEdit: (e) {
                      if (e is! MzCellEditEnd) return;
                      ends.add(e);
                      if (!e.cancelled) {
                        edits.add('${e.rowKey}:${e.columnId}=${e.value}');
                      }
                    },
                  ),
                ),
              );
            },
          ),
        ),
      );
      // At 500 wide, 400 pinned is over the 300 budget: one of the two
      // pinned columns minimizes.
      set(() => width = 500);
      await tester.pump();
      expect(_s4Minimized(tester, 'p2'), isTrue);
      set(() => width = 800);
      await tester.pump();
      expect(_s4Minimized(tester, 'p2'), isFalse);

      c.cursor.value = const MzCellPosition(
        row: 1,
        rowKey: 1,
        column: 'p2',
        active: true,
      );
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(EditableText), 'half');
      await tester.pump();
      set(() => width = 500);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_s4Minimized(tester, 'p2'), isFalse, reason: 'the edited column');
      expect(_s4Minimized(tester, 'p1'), isFalse);
      expect(c.cursor.value?.column, 'p2');
      expect(c.cursor.value?.row, 1);
      expect(find.byType(EditableText), findsOneWidget);
      expect(
        edits,
        isEmpty,
        reason: 'nothing is written as the table lays out',
      );

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump();
      expect(edits, ['1:p2=half']);
      expect(ends.single.reason, MzCellEditEndReason.enter);
      expect(c.cursor.value?.active, isFalse);
      expect(_s4Minimized(tester, 'p2'), isTrue, reason: 'the edit ended');
      expect(find.byType(EditableText), findsNothing);
    });

    testWidgets('without a minimizeFirst budget an edit opening makes no new '
        'plan', (tester) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 3,
          rowKey: (i) => i,
          controller: c,
          columns: [_s4Col('a'), _s4Col('b')],
          itemExtent: editRowHeight,
          navigation: const MzTableNavigation.cells(),
          editing: MzTableEditing(onEdit: (_) {}),
        ),
      );
      final before = planOf(tester);
      c.cursor.value = const MzCellPosition(
        row: 1,
        rowKey: 1,
        column: 'a',
        active: true,
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(EditableText), findsOneWidget);
      expect(planOf(tester), same(before));
      expect(planOf(tester).editedColumn, isNull);
    });
  });
  group('mz_table_editing_commit_test', () {
    testWidgets('a staged value follows its row by key through a refresh', (
      tester,
    ) async {
      var items = [
        const _S5Order(1, 'a', 'old'),
        const _S5Order(2, 'b', 'old'),
      ];
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final app = EditApp(mode: MzEditMode.batch);
      addTearDown(app.dispose);
      late StateSetter setOuter;
      final columns = _s5Columns(() => items);
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            setOuter = setState;
            return app.listen(
              () => MzTable.builder(
                rowCount: items.length,
                rowKey: (row) => items[row].id,
                indexOfRowKey: (key) => items.indexWhere((o) => o.id == key),
                columns: columns,
                controller: controller,
                editing: MzTableEditing(
                  mode: MzEditMode.batch,
                  onEdit: app.onEdit,
                  pending: app.pending,
                ),
              ),
            );
          },
        ),
      );
      app.stage(2, 'name', 'B');
      // The rows reload while the value is staged.
      setOuter(() => items = [for (final o in items) o.copyWith(note: 'new')]);
      await tester.pump();
      controller.cursor.value = MzCellPosition(
        row: 1,
        rowKey: items[1].id,
        column: 'name',
        active: true,
      );
      await tester.pump();
      await tester.pump();
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'B',
      );
      expect(items[1].name, 'b', reason: 'the app saves it');
    });

    testWidgets(
      'clicking a column header commits and closes an open text editor',
      (tester) async {
        final items = [
          const _S5Order(1, 'alpha', 'n1'),
          const _S5Order(2, 'beta', 'n2'),
        ];
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final events = <MzCellEditEvent>[];
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: items.length,
            rowKey: (row) => items[row].id,
            columns: _s5Columns(() => items),
            controller: controller,
            editing: MzTableEditing(onEdit: events.add),
            sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
          ),
        );
        controller.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 1,
          column: 'name',
          active: true,
        );
        await tester.pump();
        await tester.pump();
        expect(find.byType(EditableText), findsOneWidget);
        await tester.enterText(find.byType(EditableText), 'alpha-edited');
        await tester.pump();
        // Click on the column header (not a data row): must commit and close.
        final header = tester.getRect(headerRow());
        await tester.tapAt(Offset(header.left + 60, header.center.dy));
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsNothing);
        expect(events.whereType<MzCellEditEnd>().single.value, 'alpha-edited');
      },
    );

    testWidgets('row-focus editing skips columns covered by columnSpan', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final started = <Object>[];
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 2,
          rowKey: (row) => row,
          controller: controller,
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              text: (r) => 'a$r',
            ),
            MzColumn(
              id: 'b',
              width: const MzColumnWidth.fixed(100),
              text: (r) => 'b$r',
              editor: textEditor,
            ),
            MzColumn(
              id: 'c',
              width: const MzColumnWidth.fixed(100),
              text: (r) => 'c$r',
              editor: textEditor,
            ),
          ],
          mergedCells: MzMergedCells(
            // Row 0 merges [a, b], so 'b' is covered by non-editable 'a'.
            columnSpan: (row, col) => row == 0 && col.id == 'a' ? 2 : 1,
          ),
          navigation: const MzTableNavigation.rows(),
          editing: MzTableEditing(
            onEdit: (e) {
              if (e is MzCellEditStart) started.add(e.columnId);
            },
          ),
        ),
      );
      // Focus row 0 via tap on 'a', then press F2 to start row-focus editing.
      final r0 = tester.getRect(dataRow(0));
      await tester.tapAt(Offset(r0.left + 40, r0.center.dy));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pump();
      // Must skip covered 'b' and open 'c' instead.
      expect(started, ['c']);
    });

    testWidgets(
      'staged pending edit in a spanRows column unmerges from the row '
      'above',
      (tester) async {
        final items = [
          const _S5Order(1, 'Same', 'n1'),
          const _S5Order(2, 'Same', 'n2'),
        ];
        final app = EditApp(mode: MzEditMode.batch);
        addTearDown(app.dispose);
        await pumpTable(
          tester,
          app.listen(
            () => MzTable.builder(
              rowCount: items.length,
              rowKey: (row) => items[row].id,
              columns: [
                MzColumn(
                  id: 'name',
                  width: const MzColumnWidth.fixed(120),
                  spanRows: true,
                  text: (row) => items[row].name,
                  value: (row) => items[row].name,
                  editor: textEditor,
                ),
                MzColumn(
                  id: 'note',
                  width: const MzColumnWidth.fixed(120),
                  text: (row) => items[row].note,
                ),
              ],
              editing: MzTableEditing(
                mode: MzEditMode.batch,
                onEdit: app.onEdit,
                pending: app.pending,
              ),
            ),
          ),
        );
        // Initially row 1 merges up with row 0 (both 'Same').
        expect(
          renderRow(
            tester,
            dataRow(1),
          ).geometry!.mergesUp(1, planOf(tester).columnById('name')!),
          isTrue,
        );
        // Stage a different value on row 1 (key 2): row 1 must unmerge.
        app.stage(2, 'name', 'Different');
        await tester.pump();
        expect(
          renderRow(
            tester,
            dataRow(1),
          ).geometry!.mergesUp(1, planOf(tester).columnById('name')!),
          isFalse,
        );
      },
    );
  });
  group('mz_table_editing_commit_cost_test', () {
    for (final (immutable, semantics) in [
      (false, false),
      (true, false),
      (false, true),
    ]) {
      final write = immutable
          ? 'a new object for the edited row'
          : 'the row written in place';
      final label =
          '$write${semantics ? ', semantics on (screen reader)' : ''}';
      testWidgets('one Enter at 100k keyed rows reads O(visible) rows '
          '($label)', (tester) async {
        final calls = DelegateCalls();
        final controller = MzTableController();
        addTearDown(controller.dispose);
        var rows = List<PRow>.of(bigRows);
        late StateSetter set;
        // The rows whose cells the table reads (the legacy rowAt).
        final built = <int>{};
        final columns = <MzColumnNode>[
          for (var c = 0; c < columnCountBig; c++)
            MzColumn(
              id: 'c$c',
              width: const MzColumnWidth.fixed(125),
              text: (row) {
                built.add(row);
                return rows[row].at(c);
              },
              editor: textEditor,
            ),
        ];
        final edited = <MzCellEditEnd>[];
        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              set = setState;
              return MzTable(
                delegate: CountingDelegate(rows, calls),
                controller: controller,
                columns: columns,
                itemExtent: rowH,
                navigation: const MzTableNavigation.cells(),
                editing: MzTableEditing(
                  onEdit: onCommit((e) {
                    edited.add(e);
                    set(() {
                      rows = List<PRow>.of(rows);
                      final c = int.parse('${e.columnId}'.substring(1));
                      final old = rows[e.row];
                      final row = immutable ? PRow(old.id) : old;
                      if (immutable) row.values.setAll(0, old.values);
                      row.values[c] = '${e.value}';
                      rows[e.row] = row;
                    });
                  }),
                ),
              );
            },
          ),
        );
        controller.cursor.value = const MzCellPosition(
          row: 3,
          rowKey: 3,
          column: 'c0',
          active: true,
        );
        await tester.pump();
        await tester.pump();
        await tester.enterText(find.byType(EditableText), 'typed $label');
        await tester.pump();
        calls.reset();
        built.clear();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        await tester.pump();
        expect(edited, hasLength(1));
        // The app's rebuild: the rows held read their cells once more
        // (contract A1), the rows past them none.
        expect(
          built.length,
          lessThanOrEqualTo(mountedDataRows().length),
          reason: 'read $built',
        );
        final checks = calls.rowKey + calls.indexOfRowKey;
        expect(
          checks,
          lessThanOrEqualTo(const ActionBudget().limit(visibleRows).reads),
          reason: 'read $calls',
        );
        expect(
          calls.rowKindAt,
          lessThanOrEqualTo(semantics ? visibleRows * columnCountBig : 40),
          reason: 'read $calls',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }, semanticsEnabled: semantics);
    }
  });
  group('mz_table_editing_cost_test', () {
    late MzTableController controller;
    late EditApp app;
    late RowCounters counters;
    // Painter and cell builder calls, by row.
    late Map<int, int> painted;
    late Map<int, int> built;
    late List<MzColumn> cols;

    String textOf(int row, int c) => 'r$row c$c';

    List<MzColumn> columns({required bool widgets}) => [
      for (var c = 0; c < _s7Columns; c++)
        if (widgets)
          MzColumn(
            id: c,
            width: const MzColumnWidth.fixed(60),
            // Rows of the theme's height: a cell that drives the row's
            // height lays the row out as it changes (the last test).
            drivesHeight: false,
            editor: textEditor,
            // A widget cell that shows the app's staged value, as it
            // changes (its own listener, a Selector of it).
            cellBuilder: (context, cell) => _S7Staged(
              app: app,
              row: cell.row,
              column: c,
              builder: (staged) {
                built[cell.row] = (built[cell.row] ?? 0) + 1;
                return SizedBox.expand(
                  child: Text(staged ?? textOf(cell.row, c)),
                );
              },
            ),
          )
        else
          MzColumn(
            id: c,
            width: const MzColumnWidth.fixed(60),
            editor: textEditor,
            text: (row) {
              painted[row] = (painted[row] ?? 0) + 1;
              return textOf(row, c);
            },
          ),
    ];

    Future<void> pump(
      WidgetTester tester, {
      required bool revisions,
      required bool widgets,
    }) async {
      tester.view
        ..physicalSize = const Size(1300, 1000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      cols = columns(widgets: widgets);
      // Row reuse: rows that carry a revision (their index) or none. The
      // same delegate each time the app builds (what a new one costs is not
      // the editing's).
      final delegate = MzTableBuilderDelegate(
        rowCount: _s7Rows,
        rowKey: (r) => r,
        indexOfRowKey: (key) => key as int,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: app.listen(
              () => MzTable(
                delegate: delegate,
                controller: controller,
                columns: cols,
                editing: MzTableEditing(
                  mode: MzEditMode.batch,
                  onEdit: app.onEdit,
                  pending: app.pending,
                  errors: app.errors,
                ),
                selection: MzTableSelection.rows(
                  selected: MzSelectedRows.none,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      // Rows past the first ones mount over the next frames.
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }
    }

    setUp(() {
      painted = {};
      built = {};
      counters = RowCounters(tableRows);
      controller = MzTableController();
      app = EditApp(mode: MzEditMode.batch);
    });
    tearDown(() {
      controller.dispose();
      app.dispose();
    });

    /// Runs [run] counting, from zero.
    Future<void> measure(Future<void> Function() run) async {
      painted.clear();
      built.clear();
      counters.clear();
      await counters.record(run);
    }

    for (final widgets in [false, true]) {
      for (final revisions in [false, true]) {
        final name =
            '${widgets ? 'widget' : 'painted'} cells, '
            '${revisions ? 'reused' : 'rebuilt'} rows';

        testWidgets('a staged value rebuilds its row alone ($name)', (
          tester,
        ) async {
          await pump(tester, revisions: revisions, widgets: widgets);
          await measure(() async {
            app.stage(3, cols[4].id, 'staged');
            await tester.pump();
          });
          // The row reads its edits again after the app's build (contract
          // A1): it shows the staged value, built again or not, and no other
          // row builds.
          expect(counters.builds.keys, everyElement(3));
          if (!widgets) {
            expect(
              renderRow(tester, dataRow(3)).debugCellTexts[cols[4].id],
              'staged',
            );
          }
          expect(counters.layouts, widgets ? 0 : 1);
          expect(counters.paintedItems, {3});
          // The rows held read their painted cells once more (contract A1).
          if (!widgets) {
            expect(painted.keys, contains(3));
            expect(
              painted.values.fold(0, (a, b) => a + b),
              lessThanOrEqualTo(mountedPaintedCells()),
            );
          } else {
            expect(painted.keys, isEmpty);
          }
          // Contract A5 (ruling A9-6; rewritten from [3] by ix1): the app's
          // build builds the app cells of every row on screen, each once.
          if (widgets) {
            final widgetColumns = cols
                .whereType<MzColumn>()
                .where((c) => c.cellBuilder != null)
                .length;
            expect(built.keys, contains(3));
            expect(
              built.values,
              everyElement(lessThanOrEqualTo(widgetColumns)),
            );
          } else {
            expect(built.keys, isEmpty);
          }
          if (widgets) expect(find.text('staged'), findsOneWidget);

          // Discarding it brings the cell's own value back.
          await measure(() async {
            app.discardAll();
            await tester.pump();
          });
          expect(counters.builds.keys, everyElement(3));
          if (!widgets) {
            expect(
              renderRow(tester, dataRow(3)).debugCellTexts[cols[4].id],
              textOf(3, 4),
            );
          }
          expect(counters.paintedItems, {3});
          if (widgets) {
            expect(find.text('staged'), findsNothing);
            expect(find.text(textOf(3, 4)), findsOneWidget);
          }
        });

        testWidgets('an error on a cell rebuilds its row alone ($name)', (
          tester,
        ) async {
          await pump(tester, revisions: revisions, widgets: widgets);
          // The first error turns on the table's error tooltips.
          app.setValidation(0, 0, const MzValidation.error('first'));
          await tester.pump();
          await measure(() async {
            app.setValidation(3, 4, const MzValidation.error('bad'));
            await tester.pump();
          });
          // Read again after the app's build (contract A1): no other row
          // builds; the frame shows (the paint below).
          expect(counters.builds.keys, everyElement(3));
          expect(counters.layouts, 0);
          // A painted cell frames its error; a widget cell shows its own.
          expect(counters.paintedItems, widgets ? isEmpty : {3});
        });

        testWidgets('committing staged values rebuilds their rows ($name)', (
          tester,
        ) async {
          await pump(tester, revisions: revisions, widgets: widgets);
          app.stage(3, cols[4].id, 'staged');
          await tester.pump();
          await measure(() async {
            app.commitAll();
            await tester.pump();
          });
          // Rows reused by revision rebuild where a value was dropped; other
          // rows rebuild without laying out or painting.
          if (revisions) expect(counters.builds.keys, everyElement(3));
          expect(counters.paintedItems, {3});
          expect(app.isEmpty, isTrue);
        });
      }
    }

    testWidgets('a widget cell that drives the row height grows its row as '
        'its content grows', (tester) async {
      final lines = ValueNotifier(1);
      addTearDown(lines.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: MzTable.builder(
              rowCount: 3,
              header: null,
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(100),
                  cellBuilder: (context, cell) => ValueListenableBuilder<int>(
                    valueListenable: lines,
                    builder: (context, n, _) => Text(
                      List.filled(n, 'line').join('\n'),
                      key: ValueKey(cell.row),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final before = tester.getSize(find.byKey(const ValueKey(0))).height;
      lines.value = 4;
      await tester.pump();
      expect(
        tester.getSize(find.byKey(const ValueKey(0))).height,
        greaterThan(before),
      );
      expect(
        tester.getBottomLeft(find.byKey(const ValueKey(0))).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.byKey(const ValueKey(1))).dy),
        reason: 'the row grew: the next row is below its text',
      );
    });
  });
  group('mz_table_editing_enter_mode_test', () {
    late List<(int, Object, Object?)> edits;
    late MzTableController controller;

    Future<void> pump(WidgetTester tester) async {
      edits = [];
      controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 10,
          rowKey: (row) => row,
          columns: _s8Columns,
          itemExtent: editRowHeight,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(),
          editing: MzTableEditing(
            onEdit: onCommit(
              (edit) => edits.add((edit.row, edit.columnId, edit.value)),
            ),
          ),
        ),
      );
    }

    (int?, Object?, bool) at() {
      final cursor = controller.cursor.value!;
      return (cursor.row, cursor.column, cursor.active);
    }

    for (final (move, to) in [
      (LogicalKeyboardKey.arrowDown, (3, 'a')),
      (LogicalKeyboardKey.arrowUp, (1, 'a')),
      (LogicalKeyboardKey.arrowRight, (2, 'b')),
      (LogicalKeyboardKey.tab, (2, 'b')),
    ]) {
      testWidgets('type 5, ${move.keyLabel}, type 6: both keys replace', (
        tester,
      ) async {
        await pump(tester);
        await tapCell(tester, 2, 'a');
        await _s8Key(tester, LogicalKeyboardKey.digit5);
        expect(controller.cursor.value!.active, isTrue);
        await _s8Key(tester, move);
        expect(edits, [(2, 'a', '5')]);
        expect(at(), (to.$1, to.$2, false), reason: 'committed and moved on');
        await _s8Key(tester, LogicalKeyboardKey.digit6);
        expect(
          _s8Editor(tester).text,
          '6',
          reason: 'the key replaces the value',
        );
        await _s8Key(tester, move);
        expect(edits, [(2, 'a', '5'), (to.$1, to.$2, '6')]);
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
    }

    testWidgets('Shift+Down in Enter mode commits and extends the range', (
      tester,
    ) async {
      await pump(tester);
      await tapCell(tester, 2, 'a');
      await _s8Key(tester, LogicalKeyboardKey.digit5);
      await _s8Key(tester, LogicalKeyboardKey.arrowDown, shift: true);
      expect(edits, [(2, 'a', '5')]);
      expect(controller.range.ranges.single, const MzCellRange(2, 'a', 3, 'a'));
      expect(controller.cursor.value!.active, isFalse);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('F2 edits in Edit mode: Left moves the caret', (tester) async {
      await pump(tester);
      await tapCell(tester, 2, 'a');
      await _s8Key(tester, LogicalKeyboardKey.f2);
      expect(
        _s8Editor(tester).selection,
        const TextSelection.collapsed(offset: 2),
      );
      await _s8Key(tester, LogicalKeyboardKey.arrowLeft);
      expect(at(), (2, 'a', true));
      expect(
        _s8Editor(tester).selection,
        const TextSelection.collapsed(offset: 1),
      );
      expect(edits, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('F2 switches an Enter mode edit to Edit mode and back', (
      tester,
    ) async {
      await pump(tester);
      await tapCell(tester, 2, 'a');
      await _s8Key(tester, LogicalKeyboardKey.digit5);
      expect(_s8Editor(tester).selection.baseOffset, 1);
      await _s8Key(tester, LogicalKeyboardKey.f2);
      await _s8Key(tester, LogicalKeyboardKey.arrowLeft);
      expect(at(), (2, 'a', true), reason: 'Edit mode: the caret moved');
      expect(_s8Editor(tester).selection.baseOffset, 0);
      await _s8Key(tester, LogicalKeyboardKey.f2);
      await _s8Key(tester, LogicalKeyboardKey.arrowRight);
      expect(edits, [(2, 'a', '5')]);
      expect(at(), (2, 'b', false), reason: 'Enter mode again: moved on');
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });
  group('mz_table_editing_flow_test', () {
    testWidgets('the app writes what an editor commits', (tester) async {
      final controller = _s9Controller();
      final items = [_S9Item(1, 'a', 1), _S9Item(2, 'b', 2)];
      await _s9Pump(tester, _s9Table(items, controller));
      await _s9Edit(tester, controller, items, 0, 'name', 'zz');
      expect(items[0].name, 'zz');
    });

    // A refused value is not reported: its editor stays open with why.
    testWidgets('parse and validation errors keep the value and show', (
      tester,
    ) async {
      final controller = _s9Controller();
      final items = [_S9Item(1, 'a', 1)];
      await _s9Pump(tester, _s9Table(items, controller));
      await _s9Edit(tester, controller, items, 0, 'qty', 'x');
      expect(find.text('Not a number'), findsOneWidget);
      await tester.enterText(find.byType(EditableText), '-5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.text('Must be ≥ 0'), findsOneWidget);
      expect(items[0].qty, 1);
      await tester.enterText(find.byType(EditableText), '7');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.text('Must be ≥ 0'), findsNothing);
      expect(items[0].qty, 7);
    });

    testWidgets('the text editor sits in its cell like the cell text', (
      tester,
    ) async {
      final items = [_S9Item(1, 'a', 1)];
      final columns = <MzColumnNode>[
        MzColumn(
          id: 'qty',
          width: const MzColumnWidth.fixed(100),
          value: (i) => items[i].qty,
          numeric: true,
          parse: int.parse,
          editor: textEditor,
        ),
      ];
      final controller = _s9Controller();
      await _s9Pump(
        tester,
        DefaultTextStyle(
          style: const TextStyle(fontSize: 11, color: Color(0xff123456)),
          child: MzTableTheme.merge(
            data: const MzTableThemeData(dataRowHeight: 48),
            child: _s9Table(items, controller, columns: columns),
          ),
        ),
      );
      controller.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 1,
        column: 'qty',
        active: true,
      );
      await tester.pump();
      await tester.pump();
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.textAlign, TextAlign.right);
      // Vertically centred in the 48 px row, like the cell text.
      final row = tester.getRect(dataRow(0));
      expect(
        tester.getCenter(find.byType(EditableText)).dy,
        moreOrLessEquals(row.center.dy, epsilon: 1),
      );
      final cellStyle = DefaultTextStyle.of(
        tester.element(find.byType(EditableText)),
      ).style;
      expect(field.style, cellStyle);
      expect(field.style.fontSize, 11);

      // An invalid value frames the editor in the error colour.
      await tester.enterText(find.byType(EditableText), 'x');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      final frame = tester.widget<DecoratedBox>(
        find
            .ancestor(
              of: find.byType(EditableText),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final context = tester.element(find.byType(EditableText));
      expect(
        (frame.decoration as BoxDecoration).border!.top.color,
        MzTableTheme.of(context).cellTheme.errorColor ??
            MzTableTokens.of(context).colors.error,
      );
    });

    testWidgets('the app records commits and takes Ctrl+Z', (tester) async {
      final controller = _s9Controller();
      final items = [_S9Item(1, 'a', 1), _S9Item(2, 'b', 2)];
      final commits = <(int, Object, Object?)>[];
      var undos = 0;
      await _s9Pump(
        tester,
        _s9Table(
          items,
          controller,
          navigation: const MzTableNavigation.cells(),
          editing: MzTableEditing(
            onEdit: _s9Write(items, commits: commits),
            onUndo: (_) => undos++,
          ),
        ),
      );
      await _s9Edit(tester, controller, items, 1, 'qty', '9');
      expect(commits, [(2, 'qty', 9)]);
      expect(items[1].qty, 9);
      // The table has the focus back after the commit; then undo.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(undos, 1);
    });

    group('the validation message', () {
      const message = 'The quantity must be zero or more, and a whole number';
      List<MzColumnNode> columns(List<_S9Item> items) => [
        MzColumn(
          id: 'name',
          width: const MzColumnWidth.fixed(300),
          text: (i) => items[i].name,
        ),
        MzColumn(
          id: 'qty',
          width: const MzColumnWidth.fixed(100),
          value: (i) => items[i].qty,
          parse: int.parse,
          validate: (i, v) => (v! as int) >= 0 ? null : message,
          editor: textEditor,
        ),
      ];

      for (final direction in TextDirection.values) {
        for (final scale in [1.0, 2.0]) {
          testWidgets('stays on screen at the end edge '
              '(${direction.name}, ${scale}x)', (tester) async {
            tester.view
              ..physicalSize = const Size(400, 600)
              ..devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            final controller = _s9Controller();
            final items = [for (var i = 0; i < 40; i++) _S9Item(i, 'n$i', i)];
            await tester.pumpWidget(
              MaterialApp(
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: Directionality(
                    textDirection: direction,
                    child: child!,
                  ),
                ),
                home: Material(
                  child: _s9Table(
                    items,
                    controller,
                    columns: columns(items),
                    navigation: const MzTableNavigation.cells(),
                  ),
                ),
              ),
            );
            await _s9Edit(tester, controller, items, 0, 'qty', '-4');
            await tester.pump();
            final cell = tester.getRect(find.byType(EditableText));
            final row = tester.getRect(dataRow(0));
            // The qty cell is at the end edge.
            expect(
              direction == TextDirection.ltr ? row.right : row.left,
              direction == TextDirection.ltr ? 400 : 0,
            );
            final bubble = tester.getRect(find.text(message));
            expect(bubble.left, greaterThanOrEqualTo(0), reason: '$bubble');
            expect(bubble.right, lessThanOrEqualTo(400), reason: '$bubble');
            // Below the cell.
            expect(bubble.top, greaterThan(cell.bottom));
            // It follows the cell when the rows scroll.
            final rows = find.descendant(
              of: find.byType(MzTable),
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            );
            tester.state<ScrollableState>(rows.first).position.jumpTo(10);
            await tester.pump();
            expect(
              tester.getRect(find.byType(EditableText)).top,
              cell.top - 10,
            );
            expect(tester.getRect(find.text(message)).top, bubble.top - 10);
          });
        }
      }
    });
  });
  group('mz_table_editing_focus_test', () {
    testWidgets('control: a TextField keeps its focus and text across a '
        'window switch', (tester) async {
      final text = TextEditingController();
      addTearDown(text.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TextField(controller: text)),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '12');
      final suspended = await _s10SwitchAway(tester);
      await _s10SwitchBack(tester, suspended);
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>(),
        isNotNull,
      );
      expect(text.text, '12');
    });

    for (final mode in MzEditMode.values) {
      for (final navigates in [true, false]) {
        final name = '${mode.name} mode, ${navigates ? '' : 'no '}navigation';
        testWidgets('$name: an open edit survives a window switch, and the '
            'text typed after it goes on in the same editor', (tester) async {
          final c = MzTableController();
          addTearDown(c.dispose);
          final edits = <MzCellEditEnd>[];
          final rowEdits = <Object>[];
          await pumpTable(
            tester,
            _s10Table(
              c,
              mode: mode,
              navigates: navigates,
              onEdit: (e) => switch (e) {
                MzCellEditEnd() => edits.add(e),
                MzRowEditEnd() => rowEdits.add(e.rowId),
                _ => null,
              },
            ),
          );
          c.cursor.value = _s10A1;
          await tester.pump();
          await tester.pump();
          await tester.enterText(find.byType(EditableText), '12');
          await tester.pump();
          final editor = tester.state(find.byType(EditableText));
          final suspended = await _s10SwitchAway(tester);
          final away = FocusManager.instance.primaryFocus;
          await _s10SwitchBack(tester, suspended);
          expect(
            away,
            FocusManager.instance.rootScope,
            reason: 'the table took the focus while the window was inactive',
          );
          expect(c.cursor.value, _s10A1, reason: 'the edit ended');
          expect(edits, isEmpty, reason: 'the half-typed text was reported');
          expect(tester.state(find.byType(EditableText)), same(editor));
          expect(
            FocusManager.instance.primaryFocus?.context
                ?.findAncestorStateOfType<EditableTextState>(),
            same(editor),
          );
          expect(editorText(tester), '12');
          await tester.enterText(find.byType(EditableText), '123');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          // The value is reported as committed in every mode (the app
          // stages it in row and batch mode); a row edit's end with it.
          expect(edits.map((e) => (e.row, e.value, e.reason)), [
            (1, '123', MzCellEditEndReason.enter),
          ]);
          expect(rowEdits, mode == MzEditMode.row ? [1] : isEmpty);
        });
      }
    }

    testWidgets('a mouse click outside the editor ends the edit, written', (
      tester,
    ) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      final edits = <MzCellEditEnd>[];
      await pumpTable(
        tester,
        Column(
          children: [
            Expanded(child: _s10Table(c, onEdit: onCommit(edits.add))),
            const SizedBox(key: Key('outside'), height: 40),
          ],
        ),
      );
      c.cursor.value = _s10A1;
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(EditableText), 'x');
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const Key('outside'))),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.up();
      await tester.pump();
      expect(c.cursor.value?.active, isFalse);
      expect(edits.map((e) => e.value), ['x']);
    });

    group('Control+Tab', () {
      Future<MzTableController> pump(WidgetTester tester) async {
        final c = MzTableController();
        addTearDown(c.dispose);
        await pumpTable(
          tester,
          Column(
            children: [
              Expanded(
                child: _s10Table(
                  c,
                  onEdit: (_) {},
                  validate: (row, column, value) =>
                      value == 'bad' ? 'Invalid' : null,
                ),
              ),
              const TextField(key: Key('after')),
            ],
          ),
        );
        await tapCell(tester, 1, 'a');
        await sendKey(tester, LogicalKeyboardKey.f2);
        return c;
      }

      Future<void> ctrlTab(WidgetTester tester) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
      }

      bool inAfter() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<TextField>()
              ?.key ==
          const Key('after');

      testWidgets('leaves the table from a valid edit', (tester) async {
        final c = await pump(tester);
        await tester.enterText(find.byType(EditableText).first, 'good');
        await ctrlTab(tester);
        expect(inAfter(), isTrue);
        expect(c.cursor.value?.active, isFalse);
      });

      testWidgets('leaves the table from an invalid edit, which keeps its '
          'value and error, as a click elsewhere does', (tester) async {
        final c = await pump(tester);
        await tester.enterText(find.byType(EditableText).first, 'bad');
        await ctrlTab(tester);
        expect(inAfter(), isTrue, reason: 'Control+Tab did nothing');
        expect(cellOf(c.cursor.value), _s10A1);
        // Refused, so not reported: the editor shows why.
        expect(find.text('Invalid'), findsOneWidget);
      });
    });

    // A setting that wraps the rows turned on or off while an editor is
    // open updates the editor in place: the row's widget shape is the same
    // whichever features are on, so the field keeps its state (its undo
    // history included), its text and the focus.
    for (final setting in ['cells', 'swiping']) {
      testWidgets('turning $setting on and off keeps the same editor', (
        tester,
      ) async {
        final c = MzTableController();
        addTearDown(c.dispose);
        var on = false;
        late StateSetter update;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return _s10Table(
                c,
                onEdit: (_) {},
                selection: on && setting == 'cells'
                    ? const MzTableSelection.cells()
                    : null,
                rowSwiping: on && setting == 'swiping'
                    ? MzRowSwiping(
                        end: [MzSwipeAction(label: 'x', onPressed: (_) {})],
                      )
                    : null,
              );
            },
          ),
        );
        await tapCell(tester, 1, 'a');
        await sendKey(tester, LogicalKeyboardKey.f2);
        await tester.enterText(find.byType(EditableText), 'draft');
        await tester.pump();
        final before = tester.state(find.byType(EditableText));
        for (final value in [true, false]) {
          update(() => on = value);
          await tester.pump();
          expect(tester.state(find.byType(EditableText)), same(before));
          expect(editorText(tester), 'draft');
          expect(
            FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<EditableText>(),
            isNotNull,
          );
        }
      });
    }
  });
  group('mz_table_editing_paste_test', () {
    for (final mode in MzEditMode.values) {
      testWidgets('${mode.name} mode: a paste is reported once, as text, '
          'from the row it starts at; nothing is checked or written', (
        tester,
      ) async {
        final items = [
          _S11Item(1, 'a', 1),
          _S11Item(2, 'b', 2),
          _S11Item(3, 'c', 3),
        ];
        final pastes = <MzCellPaste>[];
        final edits = <MzCellEditEvent>[];
        var validations = 0;
        _s11Clipboard(tester, 'Zed\t12\nZoe\tx');
        await _s11Pump(
          tester,
          items: items,
          mode: mode,
          onPaste: pastes.add,
          onEdit: edits.add,
          validateRow: (row, values) {
            validations++;
            return _s11Rule(items[row], values);
          },
        );
        await _s11Paste(tester, 1);
        expect((pastes.single.rowKey, pastes.single.column), (2, 'name'));
        expect(pastes.single.row, 1);
        expect(pastes.single.values, [
          ['Zed', '12'],
          ['Zoe', 'x'],
        ]);
        expect(validations, 0, reason: "the app's to check");
        expect(edits, isEmpty);
        expect(
          [for (final i in items) (i.name, i.qty)],
          [('a', 1), ('b', 2), ('c', 3)],
        );
      });
    }

    // The legacy mz_table_editing_row_mode_paste_test (audit 4).
    testWidgets('a paste in row mode is reported once and the app writes it', (
      tester,
    ) async {
      _s11Clipboard(tester, 'x\ny');
      final items = [
        _S11Item(1, 'a', 1),
        _S11Item(2, 'b', 2),
        _S11Item(3, 'c', 3),
      ];
      final edits = <MzCellEditEvent>[];
      final pastes = <MzCellPaste>[];
      await _s11Pump(
        tester,
        items: items,
        mode: MzEditMode.row,
        onEdit: edits.add,
        onPaste: (paste) {
          pastes.add(paste);
          // The app writes each line to the row under it.
          for (var i = 0; i < paste.values.length; i++) {
            items[paste.row + i].name = paste.values[i].first!;
          }
        },
      );
      await _s11Paste(tester, 0);
      // The paste is reported once, from its top-left cell ...
      expect((pastes.single.rowKey, pastes.single.column), (1, 'name'));
      expect(pastes.single.values, [
        ['x'],
        ['y'],
      ]);
      // ... no edit is, and the app wrote both rows.
      expect(edits, isEmpty);
      expect([for (final i in items) i.name], ['x', 'y', 'c']);
    });
  });
  group('mz_table_editing_paths_test', () {
    late List<MzCellEditEnd> edits;
    late List<(Object, Map<Object, Object?>)> written;
    late EditApp app;
    late MzTableController controller;

    setUp(() {
      edits = [];
      written = [];
      app = EditApp(write: (id, values) => written.add((id, values)));
      controller = MzTableController();
    });
    tearDown(() {
      controller.dispose();
      app.dispose();
    });

    MzCellPosition? cursor() => controller.cursor.value;
    bool active() => cursor()?.active ?? false;
    bool at(int row, Object column) =>
        cursor()?.row == row && cursor()?.column == column;

    Widget table({
      int rows = 10,
      List<int>? data,
      List<MzColumnNode>? columns,
      MzEditMode mode = MzEditMode.cell,
      Object? Function(int row, MzColumn column, Object? value)? validate,
      ValueChanged<MzCellFill>? onFill,
      ValueChanged<MzEditUndo>? onUndo,
      ValueChanged<MzEditRedo>? onRedo,
      MzTableSelection? selection,
    }) {
      app.mode = mode;
      return app.listen(() {
        final shown = data ?? [for (var i = 0; i < rows; i++) i];
        return MzTable.builder(
          rowCount: shown.length,
          rowKey: (row) => shown[row],
          indexOfRowKey: (key) {
            final at = shown.indexOf(key as int);
            return at < 0 ? null : at;
          },
          columns: [
            for (final column in columns ?? editColumns)
              if (column case final MzColumn c)
                MzColumn(
                  id: c.id,
                  title: c.title,
                  width: c.width,
                  // The cell of the row's data (its key), wherever it is.
                  text: (row) => '${c.id}${shown[row]}',
                  editor: c.editor,
                ),
          ],
          itemExtent: editRowHeight,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          selection: selection,
          editing: MzTableEditing(
            mode: mode,
            validate: validate,
            onEdit: onCommit(edits.add, mode: mode, also: app.onEdit),
            pending: app.pending,
            errors: app.errors,
            onFill: onFill,
            onUndo: onUndo,
            onRedo: onRedo,
          ),
        );
      });
    }

    Future<void> openAt(WidgetTester tester, int row, Object column) async {
      await tapCell(tester, row, column);
      await sendKey(tester, LogicalKeyboardKey.enter);
    }

    group('onEdit on every path', () {
      testWidgets('the row leaves the rows', (tester) async {
        await pumpTable(tester, table());
        await openAt(tester, 3, 'a');
        await typeInEditor(tester, 'lost');
        await pumpTable(tester, table(data: [0, 1, 2, 4, 5, 6, 7, 8, 9]));
        // Rows given to the widget hide the edit as the table builds: the
        // app's own doing. Nothing is reported (no callback runs in a
        // build); the typed text stays in the controller's draft.
        expect(app.ends, isEmpty);
        expect(app.rowEnds, isEmpty);
        expect(
          controller.draft.holds(
            const MzTableVicinity(row: 3, column: 'a', rowKey: 3),
          ),
          isTrue,
        );
        expect(controller.draft.text?.text, 'lost');
        expect(edits, isEmpty);
        expect(editorField, findsNothing);
      });

      testWidgets('a row that comes back under another key is another row: '
          'the edit is hidden, unwritten and unreported', (tester) async {
        // A regroup that gives the edited row's place another key: the old
        // row leaves and a new one shows its data. The row key is the row's
        // one identity: the new key is another row.
        Widget keyed(String prefix) => MzTable.builder(
          rowCount: 100,
          rowKey: (row) => '$prefix${prefix == 'x' ? row : 99 - row}',
          columns: editColumns,
          itemExtent: editRowHeight,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          editing: MzTableEditing(
            onEdit: onCommit(edits.add, also: app.onEdit),
          ),
        );
        await pumpTable(tester, keyed('x'));
        await openAt(tester, 3, 'a');
        await typeInEditor(tester, 'kept');
        await pumpTable(tester, keyed('y'));
        expect(app.ends, isEmpty);
        expect(edits, isEmpty);
        expect(
          controller.draft.holds(
            const MzTableVicinity(row: 3, column: 'a', rowKey: 'x3'),
          ),
          isTrue,
        );
        expect(controller.draft.text?.text, 'kept');
        expect(editorField, findsNothing);
      });

      testWidgets('an update that replaces the edited row keeps the edit open '
          'on the new row (by key)', (tester) async {
        await pumpTable(tester, table());
        await openAt(tester, 3, 'a');
        expect(cursor()?.rowKey, 3);
        await typeInEditor(tester, 'kept');
        // New rows under the same keys: the same row, the edit kept.
        await pumpTable(tester, table());
        expect(active(), isTrue);
        expect(app.ends, isEmpty);
        expect(cursor()?.rowKey, 3);
        expect(editorText(tester), 'kept');
      });

      testWidgets("the column's editor goes", (tester) async {
        await pumpTable(tester, table());
        await openAt(tester, 3, 'b');
        expect(active(), isTrue);
        await pumpTable(
          tester,
          table(columns: [editColumns[0], editColumns[2]]),
        );
        // Columns given to the widget hide the edit: nothing reported (no
        // callback in the build), the draft kept on the controller.
        expect(app.ends, isEmpty);
        expect(
          controller.draft.holds(
            const MzTableVicinity(row: 3, column: 'b', rowKey: 3),
          ),
          isTrue,
        );
        expect(editorField, findsNothing);
      });

      // Rewritten to the stage 4 contract (lead decision after s5, rule 5):
      // code that ends the edit reports nothing, as setting a
      // TextEditingController's text calls no onChanged (legacy: an
      // MzCellEditEnd with the code's text).
      testWidgets('code ends the edit: nothing is reported', (tester) async {
        await pumpTable(tester, table());
        await openAt(tester, 3, 'a');
        await typeInEditor(tester, 'code');
        controller.cursor.value = cursor()!.copyWith(active: false);
        await tester.pump();
        expect(edits, isEmpty);
        expect(app.ends, isEmpty);
        expect(editorField, findsNothing);
      });

      testWidgets('a refused value that is cancelled ends cancelled, the '
          'value unreported', (tester) async {
        await pumpTable(tester, table(validate: (row, column, value) => 'No'));
        await openAt(tester, 3, 'a');
        await typeInEditor(tester, 'x');
        await submitEditor(tester);
        await sendKey(tester, LogicalKeyboardKey.escape);
        expect(app.ends.single.reason, MzCellEditEndReason.escape);
        expect(app.ends.single.value, app.ends.single.oldValue);
        expect(find.text('No'), findsNothing);
      });
    });

    group('row mode', () {
      testWidgets('Tab moves within the row and Enter reports it as one', (
        tester,
      ) async {
        await pumpTable(tester, table(mode: MzEditMode.row));
        await openAt(tester, 2, 'a');
        await typeInEditor(tester, 'A');
        await sendKey(tester, LogicalKeyboardKey.tab);
        expect(at(2, 'b'), isTrue);
        expect(app.rowEnds, isEmpty);
        await typeInEditor(tester, 'B');
        await submitEditor(tester);
        expect(app.rowEnds.single.rowKey, 2);
        expect(app.rowEnds.single.values, {'a': 'A', 'b': 'B'});
        expect(app.ends.map((e) => e.value), ['A', 'B']);
        expect(written.single.$1, 2);
        expect(written.single.$2, {'a': 'A', 'b': 'B'});
        expect(edits, isEmpty, reason: 'the app writes cell-mode commits only');
      });

      testWidgets('Escape cancels the whole row', (tester) async {
        await pumpTable(tester, table(mode: MzEditMode.row));
        await openAt(tester, 2, 'a');
        await typeInEditor(tester, 'A');
        await sendKey(tester, LogicalKeyboardKey.tab);
        await typeInEditor(tester, 'B');
        await sendKey(tester, LogicalKeyboardKey.escape);
        expect(active(), isFalse);
        expect(app.rowEnds.single.cancelled, isTrue);
        expect(app.isEmpty, isTrue);
        expect(written, isEmpty);
      });
    });

    group('batch mode', () {
      testWidgets('edits are reported to stage; the app writes them at its '
          'save', (tester) async {
        await pumpTable(tester, table(mode: MzEditMode.batch));
        await openAt(tester, 1, 'a');
        await typeInEditor(tester, 'p1');
        await submitEditor(tester);
        await openAt(tester, 2, 'b');
        await typeInEditor(tester, 'p2');
        await submitEditor(tester);
        expect(edits, isEmpty);
        expect(written, isEmpty);
        expect(app.ends.map((e) => (e.rowKey, e.columnId, e.value)), [
          (1, 'a', 'p1'),
          (2, 'b', 'p2'),
        ]);
        expect(app.valueOf(1, 'a'), 'p1');
        // The staged value handed back: the editor starts from it.
        await openAt(tester, 1, 'a');
        expect(editorText(tester), 'p1');
        await sendKey(tester, LogicalKeyboardKey.escape);
        expect(app.commitAll(), isTrue);
        await tester.pump();
        expect(written.map((w) => w.$1), [1, 2]);
        expect(written.first.$2, {'a': 'p1'});
        expect(written.last.$2, {'b': 'p2'});
        expect(app.isEmpty, isTrue);
      });

      testWidgets("the app's discard drops staged values; the editor starts "
          "from the cell's value again", (tester) async {
        await pumpTable(tester, table(mode: MzEditMode.batch));
        await openAt(tester, 1, 'a');
        await typeInEditor(tester, 'p1');
        await submitEditor(tester);
        app.discardAll();
        await tester.pump();
        expect(app.isEmpty, isTrue);
        expect(app.commitAll(), isTrue);
        expect(written, isEmpty);
        expect(edits, isEmpty);
        await openAt(tester, 1, 'a');
        expect(editorText(tester), 'a1');
      });
    });

    group('undo, redo and fill', () {
      testWidgets('Ctrl+Z and Ctrl+Y call the hooks', (tester) async {
        final log = <String>[];
        await pumpTable(
          tester,
          table(onUndo: (_) => log.add('undo'), onRedo: (_) => log.add('redo')),
        );
        await tapCell(tester, 1, 'c');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(log, ['undo', 'redo']);
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      Widget fillTable(List<MzCellFill> fills) =>
          table(onFill: fills.add, selection: const MzTableSelection.cells());

      Future<void> selectRange(WidgetTester tester) async {
        final mouse = await tester.startGesture(
          cellCenterOf(tester, 1, 'a'),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await mouse.moveTo(cellCenterOf(tester, 2, 'b'));
        await tester.pump();
        await mouse.up();
        await tester.pump();
      }

      testWidgets('Ctrl+D fills the range down from its top row', (
        tester,
      ) async {
        final fills = <MzCellFill>[];
        await pumpTable(tester, fillTable(fills));
        await selectRange(tester);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(fills.single.source, const MzCellRange(1, 'a', 1, 'b'));
        expect(fills.single.target, const MzCellRange(1, 'a', 2, 'b'));
        expect(fills.single.series, isFalse, reason: 'copied as it is');
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      testWidgets('dragging the fill handle reports source and target', (
        tester,
      ) async {
        final fills = <MzCellFill>[];
        await pumpTable(tester, fillTable(fills));
        await selectRange(tester);
        // The handle: the bottom trailing corner of the range's last cell.
        final corner =
            cellRect(tester, dataRow(2), 'b')!.bottomRight - const Offset(1, 1);
        final mouse = await tester.startGesture(
          corner,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await mouse.moveTo(cellCenterOf(tester, 5, 'b'));
        await tester.pump();
        await mouse.up();
        await tester.pump();
        expect(fills.single.source, const MzCellRange(1, 'a', 2, 'b'));
        expect(fills.single.target, const MzCellRange(1, 'a', 5, 'b'));
        expect(fills.single.series, isTrue);
        // The source and what it filled end selected.
        expect(
          controller.range.ranges.single,
          const MzCellRange(1, 'a', 5, 'b'),
        );
      });

      testWidgets('the pointer over the fill handle shows the precise '
          'cursor', (tester) async {
        await pumpTable(tester, fillTable([]));
        // The range from code: the test's mouse only hovers.
        controller.range
          ..startRange(1, 'a')
          ..extendRange(2, 'b');
        await tester.pump();
        final corner =
            cellRect(tester, dataRow(2), 'b')!.bottomRight - const Offset(1, 1);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: cellCenterOf(tester, 2, 'b'));
        await tester.pump();
        MouseCursor? cursor() => RendererBinding
            .instance
            .mouseTracker // A test mouse is device 1.
            .debugDeviceActiveCursor(1);
        expect(cursor(), isNot(SystemMouseCursors.precise));
        await mouse.moveTo(corner);
        await tester.pump();
        expect(cursor(), SystemMouseCursors.precise);
        // Off the handle, the cell's cursor again.
        await mouse.moveTo(cellCenterOf(tester, 2, 'a'));
        await tester.pump();
        expect(cursor(), isNot(SystemMouseCursors.precise));
      });

      testWidgets('a click on the fill handle fills nothing', (tester) async {
        final fills = <MzCellFill>[];
        await pumpTable(tester, fillTable(fills));
        await selectRange(tester);
        await tester.tapAt(
          cellRect(tester, dataRow(2), 'b')!.bottomRight - const Offset(1, 1),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(fills, isEmpty);
      });

      // The keyboard's fill series and fill up: Alt+Shift+Down (Up) fills
      // the next row from the whole range, as a drag of the handle one row
      // does, and selects it, so each press fills one more.
      testWidgets(
        'Alt+Shift+Down fills the next row from the range, again and again',
        (tester) async {
          final fills = <MzCellFill>[];
          await pumpTable(tester, fillTable(fills));
          await selectRange(tester);
          Future<void> fillRow(LogicalKeyboardKey key) async {
            await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
            await tester.sendKeyEvent(key);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
            await tester.pump();
          }

          await fillRow(LogicalKeyboardKey.arrowDown);
          await fillRow(LogicalKeyboardKey.arrowDown);
          expect(fills, const [
            MzCellFill(
              source: MzCellRange(1, 'a', 2, 'b'),
              target: MzCellRange(1, 'a', 3, 'b'),
              sourceRows: [1, 2],
              sourceColumns: ['a', 'b'],
              targetRows: [3],
              targetColumns: ['a', 'b'],
            ),
            MzCellFill(
              source: MzCellRange(1, 'a', 3, 'b'),
              target: MzCellRange(1, 'a', 4, 'b'),
              sourceRows: [1, 2, 3],
              sourceColumns: ['a', 'b'],
              targetRows: [4],
              targetColumns: ['a', 'b'],
            ),
          ]);
          expect(
            controller.range.ranges.single,
            const MzCellRange(1, 'a', 4, 'b'),
          );
          // Up from the range's bottom.
          await fillRow(LogicalKeyboardKey.arrowUp);
          expect(
            fills.last,
            const MzCellFill(
              source: MzCellRange(1, 'a', 4, 'b'),
              target: MzCellRange(4, 'a', 0, 'b'),
              sourceRows: [4, 3, 2, 1],
              sourceColumns: ['a', 'b'],
              targetRows: [0],
              targetColumns: ['a', 'b'],
            ),
          );
        },
        variant: TargetPlatformVariant.only(TargetPlatform.linux),
      );
    });

    testWidgets('editorFor replaces the columns editors', (tester) async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 10,
          rowKey: (row) => row,
          indexOfRowKey: (key) => key as int,
          columns: editColumns,
          itemExtent: editRowHeight,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          editing: MzTableEditing(
            editorFor: (column) => column.id == 'c' ? textEditor : null,
            onEdit: onCommit(edits.add),
          ),
        ),
      );
      await openAt(tester, 1, 'a');
      expect(active(), isFalse);
      await openAt(tester, 1, 'c');
      expect(at(1, 'c') && active(), isTrue);
    });

    // Rewritten to the stage 7e contract (the controller holds the cursor,
    // the range and the draft only, attached as a ScrollController is):
    // legacy read the cursor's rows and callbacks, which no longer exist.
    testWidgets("the app's controller outlives its table: it keeps none of "
        "the table's rows or callbacks", (tester) async {
      await pumpTable(tester, table());
      expect(controller.hasClients, isTrue);
      await pumpTable(tester, const SizedBox());
      expect(controller.hasClients, isFalse);
      // A table that takes the controller again attaches it again.
      await pumpTable(tester, table());
      expect(controller.hasClients, isTrue);
    });

    // Rewritten to the stage 7 contract (was: MzTableController.rowsChanged
    // dropped the edit at once, outside a build): a delegate that changes in
    // place is a Listenable; it notifies, the table builds again, and the
    // edit whose row went is hidden as it builds.
    testWidgets('rows that change in place (a Listenable delegate) hide an '
        'edit whose row they hid, unwritten and unreported', (tester) async {
      final live = _S12LiveRows([0, 1, 2, 3]);
      addTearDown(live.dispose);
      await pumpTable(
        tester,
        MzTable(
          delegate: live,
          columns: editColumns,
          itemExtent: editRowHeight,
          controller: controller,
          navigation: const MzTableNavigation.cells(),
          editing: MzTableEditing(
            onEdit: onCommit(edits.add, also: app.onEdit),
          ),
        ),
      );
      controller.cursor.value = const MzCellPosition(
        row: 2,
        rowKey: 'k2',
        column: 'a',
        active: true,
      );
      await tester.pump();
      await typeInEditor(tester, 'typed');
      // A row the data still holds, hidden (a filter).
      live.rows.remove(2);
      live.notify();
      await tester.pump();
      expect(edits, isEmpty);
      expect(app.ends, isEmpty);
      expect(
        controller.draft.holds(
          const MzTableVicinity(row: 2, column: 'a', rowKey: 'k2'),
        ),
        isTrue,
      );
      expect(controller.draft.text?.text, 'typed');
      expect(editorField, findsNothing);
      // Rows that still have the edited row change nothing.
      controller.cursor.value = const MzCellPosition(
        row: 1,
        rowKey: 'k1',
        column: 'a',
        active: true,
      );
      await tester.pump();
      live.notify();
      await tester.pump();
      expect(edits, isEmpty);
      expect(cursor()?.rowKey, 'k1');
      expect(editorField, findsOneWidget);
    });
  });
  group('mz_table_editing_reveal_test', () {
    for (final sliver in [false, true]) {
      for (final direction in TextDirection.values) {
        final form = '${sliver ? 'sliver' : 'box'}, ${direction.name}';
        testWidgets('$form: Tab into an editor in an off-screen column shows '
            'it', (tester) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);
          await pumpTable(
            tester,
            _s13Table(controller, sliver: sliver),
            direction: direction,
          );
          controller.cursor.value = const MzCellPosition(
            row: 1,
            rowKey: 1,
            column: 'c0',
            active: true,
          );
          await tester.pump();
          await tester.pump();
          final view = tester.getRect(find.byType(RawMzTableRow).first);
          for (var c = 1; c < 7; c++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pumpAndSettle();
            expect(controller.cursor.value?.column, 'c$c');
            final editor = tester.getRect(editorField);
            expect(
              editor.left >= view.left - 0.5 &&
                  editor.right <= view.right + 0.5,
              isTrue,
              reason: 'c$c editor at $editor in $view',
            );
          }
        });
      }
    }

    testWidgets('an edited cell the sideways scroll took out of the window '
        'transforms to where it would show', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpTable(tester, _s13Table(controller, sliver: false));
      controller.cursor.value = const MzCellPosition(
        row: 1,
        rowKey: 1,
        column: 'c0',
        active: true,
      );
      await tester.pump();
      await tester.pump();
      final row = renderRow(tester, dataRow(1));
      final before = tester.getRect(editorField);
      // Scroll the body sideways by 5 columns: c0 leaves the window.
      final body = (row.horizontal.body as ScrollPosition)
        ..jumpTo(5 * editColumnWidth);
      await tester.pump();
      expect(body.pixels, 5 * editColumnWidth);
      expect(editorField, findsOneWidget, reason: 'kept mounted');
      final box = tester.renderObject<RenderBox>(editorField);
      final at = MatrixUtils.transformPoint(
        box.getTransformTo(row),
        Offset.zero,
      );
      expect(at.dx, closeTo(before.left - 5 * editColumnWidth, 0.5));
    });

    // Tab along an edit shows the cell it moves to: a checkbox editor, which
    // does not scroll itself into view, and a text editor wider than the
    // rows, whose own reveal shows only its caret, from its start. Ported
    // from the legacy test/legacy/cells/mz_painted_cell_tab_reveal_test.dart.
    for (final direction in TextDirection.values) {
      Future<(MzTableController, ScrollController)> pump(
        WidgetTester tester,
      ) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        final done = List.filled(4, false);
        MzColumn text(String id, double width) => MzColumn(
          id: id,
          width: MzColumnWidth.fixed(width),
          text: (row) => '$id $row',
          editor: textEditor,
        );
        await pumpTable(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 300,
              child: MzTable.builder(
                rowCount: 4,
                rowKey: (row) => row,
                columns: [
                  text('name', 120),
                  for (final id in ['a', 'b', 'c'])
                    MzColumn(
                      id: id,
                      width: const MzColumnWidth.fixed(100),
                      text: (row) => '$id$row',
                    ),
                  MzColumn(
                    id: 'done',
                    type: MzColumnType.boolean(
                      value: (row) => done[row],
                      editable: true,
                    ),
                  ),
                  text('notes', 600),
                ],
                controller: controller,
                horizontalDetails: ScrollableDetails.horizontal(
                  controller: scroll,
                ),
                navigation: const MzTableNavigation.cells(),
                editing: MzTableEditing(onEdit: (_) {}),
              ),
            ),
          ),
          direction: direction,
        );
        controller.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 1,
          column: 'name',
          active: true,
        );
        await tester.pumpAndSettle();
        return (controller, scroll);
      }

      Future<void> tab(WidgetTester tester) async {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }

      /// The part of [finder]'s box inside the table's 300 px.
      double shown(WidgetTester tester, Finder finder) {
        final rect = tester.getRect(finder);
        return (rect.right.clamp(0, 300) - rect.left.clamp(0, 300)).toDouble();
      }

      testWidgets('${direction.name}: Tab shows the checkbox it moves to', (
        tester,
      ) async {
        final (controller, scroll) = await pump(tester);
        await tab(tester);
        expect(controller.cursor.value?.column, 'done');
        // The whole cell, not only part of it.
        expect(
          shown(tester, find.byType(MzCellCheckboxEditor)),
          greaterThan(0),
        );
        expect(scroll.offset, greaterThan(0));
      });

      testWidgets('${direction.name}: Tab to a text editor wider than the rows '
          'shows its start', (tester) async {
        final (controller, _) = await pump(tester);
        await tab(tester);
        await tab(tester);
        expect(controller.cursor.value?.column, 'notes');
        final rect = tester.getRect(editorField);
        // Its start at the rows' start edge (with the cell's padding).
        if (direction == TextDirection.ltr) {
          expect(rect.left, inInclusiveRange(0, 24), reason: '$rect');
        } else {
          expect(rect.right, inInclusiveRange(276, 300), reason: '$rect');
        }
        expect(shown(tester, editorField), greaterThan(250));
      });
    }
  });
  group('mz_table_editing_semantics_test', () {
    testWidgets('an editable cell reads differently from a read-only one', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: people.length,
          rowKey: (row) => people[row].id,
          indexOfRowKey: (key) => people.indexWhere((p) => p.id == key),
          columns: [
            MzColumn(
              id: 'name',
              title: 'Name',
              width: const MzColumnWidth.fixed(100),
              text: (row) => people[row].name,
              editor: textEditor,
            ),
            MzColumn(
              id: 'city',
              title: 'City',
              width: const MzColumnWidth.fixed(100),
              text: (row) => people[row].city,
            ),
          ],
          navigation: const MzTableNavigation.cells(),
          editing: MzTableEditing(onEdit: (_) {}),
        ),
      );
      SemanticsNode byLabel(String label) {
        SemanticsNode? hit;
        void visit(SemanticsNode n) {
          if (n.label == label) hit = n;
          n.visitChildren((c) {
            visit(c);
            return true;
          });
        }

        var root = tester.getSemantics(find.byType(MzTable));
        while (root.parent != null) {
          root = root.parent!;
        }
        visit(root);
        return hit!;
      }

      final first = people.first;
      final name = byLabel(first.name).getSemanticsData();
      final city = byLabel(first.city).getSemanticsData();
      // Everything but the words and the place: flags, actions, custom
      // actions, the hint with its header and numbers taken out.
      String shape(SemanticsData d) => d
          .toString()
          .replaceAll(RegExp(r'Rect\.fromLTRB\([^)]*\)'), '')
          .replaceAll(
            RegExp('${first.name}|${first.city}|Name|City|[0-9]'),
            '#',
          );
      expect(
        shape(name),
        isNot(shape(city)),
        reason: 'editable and read-only cells are announced the same',
      );
      expect(name.hint, endsWith('editable'));
      expect(city.hint, isNot(contains('editable')));
      // An "Edit" action on the editable cell only, which opens its editor.
      String? actionLabel(int id) => CustomSemanticsAction.getAction(id)?.label;
      expect(name.customSemanticsActionIds?.map(actionLabel), ['Edit']);
      expect(city.customSemanticsActionIds ?? const <int>[], isEmpty);
      expect(find.byType(EditableText), findsNothing);
      final node = byLabel(first.name);
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        name.customSemanticsActionIds!.single,
      );
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsOneWidget);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        first.name,
      );
      semantics.dispose();
    });

    testWidgets("screen readers hear a cell's validation message as its "
        'hint', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = EditApp();
      addTearDown(app.dispose);
      await pumpTable(
        tester,
        app.listen(
          () => MzTable.builder(
            rowCount: 10,
            rowKey: (row) => row,
            indexOfRowKey: (key) => key as int,
            columns: editColumns,
            itemExtent: editRowHeight,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(
              validate: (row, column, value) =>
                  value == 'meh' ? const MzValidation.warning('Sure?') : null,
              onEdit: app.onEdit,
              pending: app.pending,
              errors: app.errors,
            ),
          ),
        ),
      );
      await tapCell(tester, 2, 'a');
      await sendKey(tester, LogicalKeyboardKey.enter);
      await typeInEditor(tester, 'meh');
      await submitEditor(tester);
      // Its place first (the table's words, as legacy's hint), its message,
      // and last that it edits.
      expect(
        find.semantics.byHint(
          'A, row 3 of 10, column 1 of 3, Warning: Sure?, editable',
        ),
        findsOne,
      );
      expect(find.semantics.byLabel('a2'), findsOne);
      // Results the app hands back rebuild the rows they name.
      app.setValidation(4, 'b', const MzValidation.error('Bad value'));
      await tester.pump();
      expect(
        find.semantics.byPredicate(
          (node) =>
              node.label == 'b4' &&
              node.hint == 'B, row 5 of 10, column 2 of 3, Bad value, editable',
        ),
        findsOne,
      );
      app.setValidation(4, 'b', null);
      await tester.pump();
      expect(
        find.semantics.byPredicate((node) => node.hint.contains('Bad value')),
        findsNothing,
      );
      expect(
        find.semantics.byPredicate(
          (node) =>
              node.label == 'b4' &&
              node.hint == 'B, row 5 of 10, column 2 of 3, editable',
        ),
        findsOne,
      );
      semantics.dispose();
    });
  });
  group('mz_table_editing_touch_tap_test', () {
    // Mouse passes; touch fails: the tap's cell is dropped.
    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
      testWidgets('a tap on another cell while editing commits and focuses '
          'the tapped cell ($kind)', (tester) async {
        final edits = <MzCellEditEnd>[];
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpTable(
          tester,
          MzTable.builder(
            rowKey: (row) => row,
            rowCount: 10,
            columns: editColumns,
            itemExtent: editRowHeight,
            controller: controller,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(onEdit: onCommit(edits.add)),
          ),
        );
        await tapCell(tester, 2, 'a', kind: kind);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
        await tester.pump();
        await tester.pump();
        await tapCell(tester, 5, 'b', kind: kind);
        await tester.pumpAndSettle();
        expect(edits.single.value, 'h');
        final cursor = controller.cursor.value!;
        expect(
          (cursor.row, cursor.column),
          (5, 'b'),
          reason: 'the click lands on row 5 column b',
        );
      });
    }
  });
  group('mz_table_editing_type_test', () {
    testWidgets('an input method composing on the focused cell opens its '
        'editor with the text composed so far, and goes on there', (
      tester,
    ) async {
      await _s16PumpFocused(tester);
      expect(find.byType(EditableText), findsNothing);
      // The table holds the text input while no editor is open: the
      // composition's first value reaches it.
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'に',
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange(start: 0, end: 1),
        ),
      );
      await tester.pump();
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.controller.text, 'に');
      // The editor took the text input over: the input method's next value
      // is the editor's, nothing typed twice.
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '日本',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      await tester.pump();
      expect(field.controller.text, '日本');
    });

    testWidgets('keys typed faster than a frame all reach the editor', (
      tester,
    ) async {
      await _s16PumpFocused(tester);
      // A barcode scanner: the digits arrive before the editor mounts.
      for (final key in [
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit0,
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit7,
      ]) {
        await tester.sendKeyEvent(key);
      }
      await tester.pump();
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.controller.text, '4017');
      expect(
        field.controller.selection,
        const TextSelection.collapsed(offset: 4),
      );
    });
  });
  group('mz_table_editing_typed_test', () {
    testWidgets('a choice column checks its option, not its label', (
      tester,
    ) async {
      final seen = <Object?>[];
      var tasks = [const _S17Task(1, _S17Level.low)];
      final level = MzColumn(
        id: 'level',
        type: MzColumnType.choice<_S17Level>(
          value: (i) => tasks[i].level,
          options: _S17Level.values,
          labelOf: (l) => l.name.toUpperCase(),
          editable: true,
          validate: (row, v) {
            seen.add(v);
            return v == _S17Level.high
                ? const MzValidation.warning('High')
                : null;
          },
        ),
      );
      final ends = <MzCellEditEnd>[];
      final controller = MzTableController();
      addTearDown(controller.dispose);
      Future<void> pump() => _s17Pump(
        tester,
        controller,
        tasks,
        [level],
        onEdit: onCommit((e) {
          ends.add(e);
          tasks = [
            for (final t in tasks)
              if (t.id == e.rowKey) t.withLevel(e.value! as _S17Level) else t,
          ];
        }),
      );
      await pump();
      controller.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 1,
        column: 'level',
        active: true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('HIGH'));
      await tester.pumpAndSettle();
      await pump();
      expect(tasks[0].level, _S17Level.high);
      expect(seen, [_S17Level.high]);
      expect(ends.single.value, _S17Level.high);
      expect(ends.single.validation, const MzValidation.warning('High'));
      // An app update: the table checks nothing again (the app keeps its
      // results and checks its data).
      seen.clear();
      tasks = [const _S17Task(1, _S17Level.low)];
      await pump();
      expect(tester.takeException(), isNull);
      expect(seen, isEmpty);
    });

    testWidgets('validateRow sees a boolean column as a bool', (tester) async {
      final rows = <Map<Object, Object?>>[];
      var tasks = [const _S17Task(1, _S17Level.low)];
      final done = MzColumn(
        id: 'done',
        type: MzColumnType.boolean(value: (i) => tasks[i].done, editable: true),
      );
      final ends = <MzCellEditEnd>[];
      final controller = MzTableController();
      addTearDown(controller.dispose);
      Future<void> pump() => _s17Pump(
        tester,
        controller,
        tasks,
        [done],
        onEdit: onCommit((e) {
          ends.add(e);
          tasks = [
            for (final t in tasks)
              if (t.id == e.rowKey) t.withDone(done: e.value! as bool) else t,
          ];
        }),
        validateRow: (row, values) {
          rows.add(values);
          return values['done'] == true
              ? const MzValidation.info('Done')
              : null;
        },
      );
      await pump();
      controller.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 1,
        column: 'done',
        active: true,
      );
      await tester.pump();
      await tester.tap(find.byType(MzCellCheckboxEditor));
      await tester.pump();
      await pump();
      expect(tasks[0].done, isTrue);
      expect(rows.single, {'done': true});
      expect(ends.single.validation, const MzValidation.info('Done'));
      // The app sets it again (a new object, still done): the table checks
      // nothing again.
      tasks = [const _S17Task(1, _S17Level.low, done: true)];
      await pump();
      expect(rows, hasLength(1));
    });

    testWidgets('Space on a focused checkbox cell toggles it, not the row '
        'selection', (tester) async {
      var tasks = [
        const _S17Task(1, _S17Level.low),
        const _S17Task(2, _S17Level.low),
      ];
      final done = MzColumn(
        id: 'done',
        type: MzColumnType.boolean(value: (i) => tasks[i].done, editable: true),
      );
      expect(done.editorKind, MzCellEditorKind.checkbox);
      var selected = MzSelectedRows.none;
      final controller = MzTableController();
      addTearDown(controller.dispose);
      Future<void> pump() => _s17Pump(
        tester,
        controller,
        tasks,
        [
          MzColumn(
            id: 'id',
            width: const MzColumnWidth.fixed(60),
            text: (i) => '${tasks[i].id}',
          ),
          done,
        ],
        navigation: true,
        selection: MzTableSelection.rows(
          selected: selected,
          onChanged: (change) => selected = change.applyTo(selected),
        ),
        onEdit: onCommit(
          (e) => tasks = [
            for (final t in tasks)
              if (t.id == e.rowKey) t.withDone(done: e.value! as bool) else t,
          ],
        ),
      );
      await pump();
      // The keyboard on the second row's checkbox cell.
      await tapCell(tester, 1, 'id');
      await sendKey(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.cursor.value?.column, 'done');
      // The tap selected its row: the app clears it.
      selected = MzSelectedRows.none;
      await pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await pump();
      expect(tasks[1].done, isTrue);
      expect(tasks[0].done, isFalse);
      expect(selected.keys, isEmpty);
      expect(controller.cursor.value?.active, isFalse);
      // Again: back to false.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await pump();
      expect(tasks[1].done, isFalse);
    });

    testWidgets('a key typed on a choice cell lists the options it starts, '
        'on a date cell starts its text entry', (tester) async {
      const tasks = [_S17Task(1, _S17Level.low)];
      final level = MzColumn(
        id: 'level',
        type: MzColumnType.choice<_S17Level>(
          value: (i) => tasks[i].level,
          options: _S17Level.values,
          labelOf: (l) => l.name.toUpperCase(),
          editable: true,
        ),
      );
      final due = MzColumn(
        id: 'due',
        type: MzColumnType.date(
          value: (i) => DateTime(2026, 3, tasks[i].id),
          editable: true,
        ),
      );
      expect(level.editorKind, MzCellEditorKind.choice);
      expect(due.editorKind, MzCellEditorKind.date);
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await _s17Pump(
        tester,
        controller,
        tasks,
        [
          MzColumn(
            id: 'id',
            width: const MzColumnWidth.fixed(60),
            text: (i) => '${tasks[i].id}',
          ),
          level,
          due,
        ],
        navigation: true,
        onEdit: (_) {},
      );
      await tapCell(tester, 0, 'id');
      await sendKey(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.cursor.value?.column, 'level');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
      await tester.pumpAndSettle();
      // The list holds HIGH alone; LOW is the cell's current option.
      expect(find.text('HIGH'), findsOneWidget);
      expect(find.text('LOW'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await sendKey(tester, LogicalKeyboardKey.arrowRight);
      expect(controller.cursor.value?.column, 'due');
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pumpAndSettle();
      // The date is typed in the cell, starting with the key.
      expect(editorText(tester), '2');
    });
  });
  group('mz_table_editing_widget_cells_test', () {
    setUp(() {
      _S18Counter.created = 0;
      _S18Counter.builds = 0;
    });

    testWidgets('a widget cell keeps its state when code activates it and '
        'moves away', (tester) async {
      final controller = await _s18Pump(tester);
      expect(_S18Counter.created, 2);
      final state = _s18First(tester)
        // ignore: invalid_use_of_protected_member, the test calls it as the class does
        ..setState(() {})
        ..n = 5;
      await tester.pump();

      controller.cursor.value = _s18At(0, 'a');
      await tester.pump();
      expect(_s18First(tester), same(state));
      expect(find.text('n5'), findsOneWidget);

      controller.cursor.value = _s18At(0, 'b');
      await tester.pump();
      expect(_s18First(tester), same(state));
      expect(find.text('n5'), findsOneWidget);

      controller.cursor.value = null;
      await tester.pump();
      expect(_s18First(tester), same(state));
      expect(_S18Counter.created, 2);
    });

    testWidgets('a widget cell keeps its state when the keyboard moves the '
        'edit past it and away', (tester) async {
      // An edit moves on to editor cells only: Shift+Tab from b, the row's
      // only editor, keeps the edit on b.
      final controller = await _s18Pump(tester, cellNavigation: false);
      final state = _s18First(tester);
      controller.cursor.value = _s18At(0, 'b');
      await tester.pump();
      await tester.pump();
      expect(controller.cursor.value, _s18At(0, 'b'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(_s18First(tester), same(state));
      controller.cursor.value = _s18At(0, 'b');
      await tester.pump();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(cellOf(controller.cursor.value), _s18At(1, 'b'));
      expect(_s18First(tester), same(state));
      expect(_S18Counter.created, 2);
    });

    testWidgets('the cursor rebuilds no widget of a const widget cell', (
      tester,
    ) async {
      final controller = await _s18Pump(tester);
      _S18Counter.builds = 0;
      controller.cursor.value = _s18At(0, 'a', active: false);
      await tester.pump();
      controller.cursor.value = _s18At(1, 'a');
      await tester.pump();
      controller.cursor.value = null;
      await tester.pump();
      expect(_S18Counter.builds, 0);
      expect(_S18Counter.created, 2);
    });

    // One Tab stop: Tab from a widget in a cell leaves the table, and
    // Shift+Tab comes back to it.
    testWidgets('Tab from a button in a widget cell the cursor is not on '
        'leaves the table', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final nodes = [for (var i = 0; i < 2; i++) FocusNode(debugLabel: 'b$i')];
      final after = FocusNode(debugLabel: 'after');
      addTearDown(after.dispose);
      addTearDown(() {
        for (final node in nodes) {
          node.dispose();
        }
      });
      await pumpApp(
        tester,
        Column(
          children: [
            SizedBox(
              width: 300,
              height: 200,
              child: MzTable.builder(
                rowCount: 2,
                rowKey: (row) => row,
                controller: controller,
                editing: const MzTableEditing(),
                navigation: const MzTableNavigation.cells(),
                header: null,
                itemExtent: editRowHeight,
                columns: [
                  for (final (i, id) in ['a', 'b'].indexed)
                    MzColumn(
                      id: id,
                      width: const MzColumnWidth.fixed(100),
                      cellBuilder: (context, cell) => cell.row == 0
                          ? TextButton(
                              focusNode: nodes[i],
                              onPressed: () {},
                              child: Text(id),
                            )
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
            TextButton(
              focusNode: after,
              onPressed: () {},
              child: const Text('after'),
            ),
          ],
        ),
      );
      nodes[0].requestFocus();
      await tester.pump();
      expect(nodes[0].hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(after.hasPrimaryFocus, isTrue, reason: 'past the table');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus,
        isNot(after),
        reason: 'back in the table',
      );
      // The buttons took no key for the cursor: it is still nowhere active.
      expect(controller.cursor.value?.active ?? false, isFalse);
    });

    testWidgets('a tap on a button in a widget cell the cursor is not on '
        'presses it and leaves the edit', (tester) async {
      var pressed = 0;
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              rowCount: 2,
              rowKey: (row) => row,
              controller: controller,
              editing: const MzTableEditing(),
              navigation: const MzTableNavigation.cells(),
              header: null,
              itemExtent: editRowHeight,
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(100),
                  cellBuilder: (context, cell) => TextButton(
                    onPressed: () => pressed++,
                    child: const Text('press'),
                  ),
                ),
                const MzColumn(
                  id: 'b',
                  width: MzColumnWidth.fixed(100),
                  text: _s18Text,
                  editor: textEditor,
                ),
              ],
            ),
          ),
        ),
      );
      controller.cursor.value = _s18At(1, 'b');
      await tester.pump();
      await tester.tap(find.text('press').first);
      await tester.pump();
      expect(pressed, 1);
    });

    testWidgets('the keys turned on over mounted widget cells keep them', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await _s18Pump(
        tester,
        controller: controller,
        editing: false,
        cellNavigation: false,
      );
      final state = _s18First(tester)..n = 7;
      await _s18Pump(tester, controller: controller);
      expect(_s18First(tester), same(state));
      controller.cursor.value = _s18At(0, 'a', active: false);
      await tester.pump();
      controller.cursor.value = _s18At(1, 'a', active: false);
      await tester.pump();
      expect(_s18First(tester), same(state));
      await _s18Pump(
        tester,
        controller: controller,
        editing: false,
        cellNavigation: false,
      );
      expect(_s18First(tester), same(state));
      expect(_S18Counter.created, 2);
      expect(tester.takeException(), isNull);
    });

    for (final navigates in [true, false]) {
      testWidgets('a text field in a widget cell keeps its focus as the cursor '
          'clears (cellNavigation $navigates)', (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final text = TextEditingController();
        addTearDown(text.dispose);
        await pumpApp(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 200,
              child: MzTable.builder(
                rowCount: 2,
                rowKey: (row) => row,
                controller: controller,
                editing: const MzTableEditing(),
                navigation: navigates ? const MzTableNavigation.cells() : null,
                header: null,
                itemExtent: editRowHeight,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(100),
                    cellBuilder: (context, cell) => cell.row == 0
                        ? TextField(controller: text)
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.tap(find.byType(TextField));
        await tester.pump();
        final field = tester.state<EditableTextState>(
          find.byType(EditableText),
        );
        expect(field.widget.focusNode.hasPrimaryFocus, isTrue);
        // A cell without an editor does not edit. R21 (lead ruling on
        // st4e): the cursor keeps the address code set, and no editor opens.
        controller.cursor.value = _s18At(0, 'a');
        await tester.pump();
        expect(controller.cursor.value?.active, isTrue);
        expect(field.widget.focusNode.hasPrimaryFocus, isTrue);
        controller.cursor.value = null;
        await tester.pump();
        expect(find.byType(EditableText), findsOneWidget);
        expect(tester.state(find.byType(EditableText)), same(field));
      });
    }
  });

  group('regressions & coverage', () {
    test('MzTableEditing diagnostics and editing event toString/hashCode', () {
      final editing = MzTableEditing(
        mode: MzEditMode.row,
        rowEditors: MzRowEditors.all,
        editorFor: (_) => null,
        parse: (_, t) => t,
        validate: (_, _, _) => null,
        validateRow: (_, _) => null,
        pending: const {
          0: {'a': 1},
        },
        errors: const {
          0: {'a': MzValidation.warning('warn')},
        },
        onEdit: (_) {},
        onFill: (_) {},
        onUndo: (_) {},
        onRedo: (_) {},
      );
      final desc = editing.toString();
      expect(desc, contains('mode: row'));
      expect(desc, contains('has onEdit'));
      expect(desc, contains('has onFill'));
      expect(desc, contains('has onUndo'));
      expect(desc, contains('has onRedo'));

      expect(
        const MzCellEditStart(
          row: 1,
          rowKey: 'k',
          columnId: 'a',
          value: 'v',
        ).toString(),
        contains('MzCellEditStart('),
      );
      expect(
        const MzCellEditUpdate(
          row: 1,
          rowKey: 'k',
          columnId: 'a',
          text: TextEditingValue(text: 'x'),
        ).toString(),
        contains('MzCellEditUpdate('),
      );
      expect(
        const MzCellEditEnd(
          row: 1,
          rowKey: 'k',
          columnId: 'a',
          oldValue: 'a',
          value: 'b',
          reason: MzCellEditEndReason.escape,
        ).toString(),
        contains('MzCellEditEnd('),
      );
      expect(
        const MzRowEditEnd(
          row: 1,
          rowKey: 'k',
          columnId: 'a',
          values: {'a': 'x'},
          reason: MzCellEditEndReason.enter,
        ).toString(),
        contains('MzRowEditEnd('),
      );
      const fill1 = MzCellFill(
        source: MzCellRange(0, 'a', 0, 'a'),
        target: MzCellRange(0, 'a', 2, 'a'),
        sourceRows: [0],
        sourceColumns: ['a'],
        targetRows: [1, 2],
        targetColumns: ['a'],
      );
      expect(fill1.hashCode, fill1.hashCode);
      expect(fill1.toString(), contains('MzCellFill('));
      expect(const MzEditUndo().toString(), 'MzEditUndo()');
      expect(const MzEditRedo().toString(), 'MzEditRedo()');

      const v1 = MzValidation.error('bad');
      const v2 = MzValidation.error('bad');
      expect(v1, v2);
      expect(v1.hashCode, v2.hashCode);
      expect(v1.toString(), contains('bad'));
      expect(const MzValidation.info('note').toString(), contains('note'));
    });

    testWidgets('Chrome P1 #3: programmatic active cursor on off-screen '
        'column horizontally reveals the cell even when table holds focus', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final columns = [
        for (var i = 0; i < 6; i++)
          MzColumn(
            id: i == 5 ? 'rating' : 'c$i',
            title: i == 5 ? 'Rating' : 'C$i',
            width: const MzColumnWidth.fixed(140),
            text: (r) => 'r$r-$i',
            value: (r) => i,
            editor: (context, cell, draft) =>
                Focus(autofocus: true, child: Text('edit-${cell.column}')),
          ),
      ];
      await pumpTable(
        tester,
        SizedBox(
          width: 300,
          height: 200,
          child: MzTable.builder(
            rowCount: 10,
            rowKey: (i) => i,
            controller: controller,
            itemExtent: 40,
            columns: columns,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(onEdit: (_) {}),
          ),
        ),
      );
      // Focus row 0 col 0, edit then Escape so table's focusNode holds focus.
      await tapCell(tester, 0, 'c0');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await sendKey(tester, LogicalKeyboardKey.escape);
      expect(find.text('edit-rating'), findsNothing);

      // Programmatically activate off-screen 'rating' column on mounted row 0.
      controller.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 0,
        column: 'rating',
        active: true,
      );
      await tester.pump();
      await tester.pumpAndSettle();
      // Horizontal scroll revealed the off-screen column and mounted editor!
      expect(find.text('edit-rating'), findsOneWidget);
      final tableRight = tester.getRect(find.byType(MzTable)).right;
      final editorRect = tester.getRect(find.text('edit-rating'));
      expect(editorRect.right, lessThanOrEqualTo(tableRight + 1));
    });

    test('MzValidation constructors and non-String validator coercion', () {
      const custom = MzValidation('warn', MzValidationSeverity.warning);
      const info = MzValidation.info('note');
      expect(custom.severity, MzValidationSeverity.warning);
      expect(info.severity, MzValidationSeverity.info);
      expect(info.isError, isFalse);
      expect(() => MzValidation.of(42), throwsAssertionError);
    });

    testWidgets(
      'checkbox Space validation, Ctrl+D over group rows, and errorBorder',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final ended = <MzCellEditEvent>[];
        final fills = <MzCellFill>[];
        const checkVal = false;
        await pumpTable(
          tester,
          MzTableTheme(
            data: MzTableThemeData(
              editorTheme: MzCellEditorThemeData(
                all: MzCellEditorStyle(
                  errorBorder: Border.all(
                    color: const Color(0xFFDD0000),
                    width: 2,
                  ),
                ),
              ),
            ),
            child: MzTable(
              controller: ctrl,
              autofocus: true,
              delegate: MzTableBuilderDelegate(
                rowCount: 4,
                rowKey: (i) => i == 0 ? 'g0' : 'r$i',
                rowKindAt: (i) => i == 0 || i == 2
                    ? const MzTableRowKind.group(level: 0)
                    : MzTableRowKind.row,
                groupAt: (i) => i == 0 || i == 2
                    ? MzTableGroup(
                        key: 'g$i',
                        columnId: 'name',
                        value: 'G$i',
                        depth: 0,
                        count: 1,
                        collapsed: false,
                      )
                    : null,
              ),
              grouping: const MzTableGrouping(pinned: false),
              columns: [
                MzColumn(
                  id: 'name',
                  title: 'Name',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'n$i',
                  editor: textEditor,
                  validate: (row, value) =>
                      value == 'bad' ? const MzValidation.error('bad') : null,
                ),
                MzColumn(
                  id: 'flag',
                  title: 'Flag',
                  width: const MzColumnWidth.fixed(80),
                  type: MzColumnType.boolean(value: (i) => checkVal),
                  validate: (row, value) => const MzValidation.error('blocked'),
                ),
              ],
              navigation: const MzTableNavigation.cells(),
              selection: const MzTableSelection.cells(),
              editing: MzTableEditing(onEdit: ended.add, onFill: fills.add),
            ),
          ),
        );
        // Space on checkbox blocked by validation error: no editEnd reported.
        ctrl.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 'r1',
          column: 'flag',
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(ended, isEmpty);

        // Open text editor and trigger validation error to hit errorBorder.
        ctrl.cursor.value = const MzCellPosition(
          row: 1,
          rowKey: 'r1',
          column: 'name',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText), 'bad');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(ctrl.draft.error, 'bad');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();

        // Ctrl+D over a range starting at group row 0 fills down.
        ctrl.range.setRange(const MzCellRange(0, 'name', 3, 'name'));
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(fills, isNotEmpty);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'row-mode checkbox validation error, header tap commitOpenEdit, '
      'single-editable-column arrow move, blocked Space checkbox toggle, and '
      'Ctrl+D skipping group row',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final ended = <MzCellEditEvent>[];
        final fills = <MzCellFill>[];
        final sorts = <MzSortChange>[];
        await pumpTable(
          tester,
          MzTable(
            controller: ctrl,
            itemExtent: 32,
            delegate: MzTableBuilderDelegate(
              rowCount: 4,
              rowKey: (i) => 'r$i',
              rowKindAt: (i) => i == 1
                  ? const MzTableRowKind.group(level: 0)
                  : MzTableRowKind.row,
              groupAt: (i) => i == 1
                  ? const MzTableGroup(
                      key: 'g1',
                      columnId: 'name',
                      value: 'Group',
                      depth: 0,
                      count: 2,
                      collapsed: false,
                    )
                  : null,
            ),
            grouping: const MzTableGrouping(pinned: false),
            sorting: MzTableSorting(sortKeys: const [], onSort: sorts.add),
            navigation: const MzTableNavigation.cells(),
            selection: const MzTableSelection.cells(),
            editing: MzTableEditing(
              mode: MzEditMode.row,
              onEdit: ended.add,
              onFill: fills.add,
            ),
            columns: [
              MzColumn(
                id: 'flag',
                title: 'Flag',
                width: const MzColumnWidth.fixed(100),
                type: MzColumnType.boolean(value: (_) => false, editable: true),
                validate: (_, _) => const MzValidation.error('blocked'),
              ),
              MzColumn(
                id: 'name',
                title: 'Name',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'n$i',
              ),
            ],
          ),
        );

        // 1. Space on focused checkbox cell blocked by validate error.
        await tapCell(tester, 0, 'flag');
        await sendKey(tester, LogicalKeyboardKey.space);
        expect(ended, isEmpty);

        // 2. Open row-mode edit on checkbox, toggle via Enter/Space -> sets
        // draft.error on row-mode checkbox validation error.
        await sendKey(tester, LogicalKeyboardKey.f2);
        await tester.tap(find.byType(MzCellCheckboxEditor));
        await tester.pump();
        expect(ctrl.draft.error, 'blocked');

        // 3. Row-mode single editable column: Tab / ArrowRight stays put.
        await sendKey(tester, LogicalKeyboardKey.arrowRight);
        await sendKey(tester, LogicalKeyboardKey.escape);

        // 4. Ctrl+D on row 2 skips group row 1 to fill from data row 0.
        await tapCell(tester, 2, 'name');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(fills, isNotEmpty);

        // 5. Tapping header while an edit is open calls commitOpenEdit().
        final ctrl2 = MzTableController();
        addTearDown(ctrl2.dispose);
        final ended2 = <MzCellEditEvent>[];
        MzEditDraft? openDraft;
        await pumpTable(
          tester,
          MzTable.builder(
            controller: ctrl2,
            rowCount: 3,
            rowKey: (i) => 'k$i',
            itemExtent: 32,
            sorting: MzTableSorting(sortKeys: const [], onSort: sorts.add),
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(mode: MzEditMode.row, onEdit: ended2.add),
            columns: [
              MzColumn(
                id: 'name',
                title: 'Name',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'n$i',
                // Custom editor without TapRegion so header tap reaches
                // commitOpenEdit() while openCell is still open.
                editor: (c, cell, d) {
                  openDraft = d;
                  return const SizedBox.expand();
                },
              ),
            ],
          ),
        );
        await tapCell(tester, 0, 'name');
        await sendKey(tester, LogicalKeyboardKey.f2);
        openDraft!.value = 'updated';
        await tester.pump();
        // Tap header cell while edit is open -> triggers commitOpenEdit().
        await tester.tapAt(
          tester.getTopLeft(headerRow()) + const Offset(50, 15),
        );
        await tester.pumpAndSettle();
        expect(ended2.whereType<MzCellEditEnd>(), isNotEmpty);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );
  });

  group('cell saving visuals & fast keyboard entry (0.3.0)', () {
    test(
      'MzTableEditing.debugFillProperties reports saving & entry fields',
      () {
        void customPainter(
          Canvas canvas,
          Rect rect,
          double progress,
          Color color,
          TextDirection textDirection,
        ) {}

        final editing = MzTableEditing(
          saving: const {
            'r0': {'a'},
          },
          savingStyle: MzCellSavingStyle.spinner,
          savingPainter: customPainter,
          enterMove: MzEnterMove.down,
          tabToEditable: true,
        );
        final desc = editing.toString();
        expect(desc, contains('saving'));
        expect(desc, contains('savingStyle'));
        expect(desc, contains('has savingPainter'));
        expect(desc, contains('enterMove'));
        expect(desc, contains('tabToEditable'));
      },
    );

    testWidgets(
      'zero tickers when unused or style none; all 4 styles + RTL + '
      'widget cells + custom painter + reduced motion + semantics',
      (tester) => withSemantics(tester, () async {
        var saving = <Object, Set<Object>>{};
        MzCellSavingStyle? editStyle;
        MzCellSavingPainter? editPainter;
        MzCellSavingStyle? themeStyle;
        AlignmentGeometry? savingAlignment;
        var textDirection = TextDirection.ltr;
        var disableAnimations = false;
        final painterCalls = <(Rect, double, Color, TextDirection)>[];
        late StateSetter rebuild;

        void recordPainter(
          Canvas canvas,
          Rect rect,
          double progress,
          Color color,
          TextDirection dir,
        ) {
          painterCalls.add((rect, progress, color, dir));
        }

        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: disableAnimations),
                child: Directionality(
                  textDirection: textDirection,
                  child: MzTableTheme(
                    data: MzTableThemeData(
                      cellTheme: MzTableCellThemeData(
                        savingColor: const Color(0xFF0066CC),
                        savingStyle: themeStyle,
                        savingAlignment: savingAlignment,
                        savingThickness: 2,
                        savingSize: 12,
                      ),
                    ),
                    child: SizedBox(
                      width: 420,
                      height: 220,
                      child: MzTable.builder(
                        rowCount: 2,
                        rowKey: (i) => i,
                        itemExtent: 36,
                        navigation: const MzTableNavigation.cells(),
                        editing: MzTableEditing(
                          saving: saving,
                          savingStyle: editStyle,
                          savingPainter: editPainter,
                        ),
                        columns: [
                          MzColumn(
                            id: 'a',
                            title: 'A',
                            width: const MzColumnWidth.fixed(120),
                            text: (i) => 'a$i',
                            editor: textEditor,
                          ),
                          MzColumn(
                            id: 'w',
                            title: 'W',
                            width: const MzColumnWidth.fixed(120),
                            cellBuilder: (context, i) => Text('w$i'),
                          ),
                          MzColumn(
                            id: 'tiny',
                            title: 'T',
                            width: const MzColumnWidth.fixed(2),
                            text: (i) => '',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );

        // 1. Idle (empty map & empty column set) -> zero active tickers.
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
        rebuild(() => saving = const {0: <Object>{}});
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);

        // 2. Style none -> zero active tickers even when cells are saving.
        rebuild(() {
          saving = const {
            0: {'a', 'w', 'tiny'},
          };
          editStyle = MzCellSavingStyle.none;
        });
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);

        // 3. All 4 built-in styles in LTR and RTL (top & bottom line).
        for (final dir in const [TextDirection.ltr, TextDirection.rtl]) {
          for (final style in const [
            MzCellSavingStyle.line,
            MzCellSavingStyle.shimmer,
            MzCellSavingStyle.spinner,
            MzCellSavingStyle.dot,
          ]) {
            rebuild(() {
              textDirection = dir;
              editStyle = style;
              savingAlignment =
                  style == MzCellSavingStyle.line && dir == TextDirection.rtl
                  ? Alignment.topCenter
                  : null;
            });
            await tester.pump(const Duration(milliseconds: 200));
            expect(tester.binding.hasScheduledFrame, isTrue);
          }
        }

        // 4. Screen-reader semantics exposes 'saving' in the cell hint.
        final hints = <String>[];
        void collectHints(SemanticsNode node) {
          if (node.hint.isNotEmpty) hints.add(node.hint);
          node.visitChildren((child) {
            collectHints(child);
            return true;
          });
        }

        collectHints(
          tester
              .binding
              .renderViews
              .first
              .owner!
              .semanticsOwner!
              .rootSemanticsNode!,
        );
        expect(hints.any((h) => h.contains('saving')), isTrue);

        // 5. Custom savingPainter overrides MzCellSavingStyle.none & animates.
        painterCalls.clear();
        rebuild(() {
          textDirection = TextDirection.ltr;
          editStyle = MzCellSavingStyle.none;
          editPainter = recordPainter;
        });
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump(const Duration(milliseconds: 250));
        expect(painterCalls, isNotEmpty);
        expect(painterCalls.last.$3, const Color(0xFF0066CC));
        expect(painterCalls.last.$4, TextDirection.ltr);
        expect(tester.binding.hasScheduledFrame, isTrue);

        // 6. Reduced motion: zero tickers + static fallback for all styles +
        // custom painter receives progress == 0.0.
        painterCalls.clear();
        rebuild(() => disableAnimations = true);
        await tester.pump();
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(painterCalls, isNotEmpty);
        expect(painterCalls.last.$2, 0.0);

        for (final style in const [
          MzCellSavingStyle.line,
          MzCellSavingStyle.shimmer,
          MzCellSavingStyle.spinner,
          MzCellSavingStyle.dot,
        ]) {
          rebuild(() {
            editPainter = null;
            editStyle = style;
          });
          await tester.pump();
          expect(tester.binding.hasScheduledFrame, isFalse);
        }

        // 7. Clearing saving disposes ticker cleanly (0 scheduled frames).
        rebuild(() {
          disableAnimations = false;
          editStyle = MzCellSavingStyle.line;
          saving = const {};
        });
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
      }),
    );

    testWidgets(
      'saving updates never disrupt active EditableText focus and saving cells '
      'remain immediately re-editable',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final marks = _SavingTestMarks();
        addTearDown(marks.dispose);
        var saving = <Object, Set<Object>>{};
        late StateSetter rebuild;

        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return SizedBox(
                width: 400,
                height: 220,
                child: MzTable.builder(
                  controller: ctrl,
                  rowCount: 3,
                  rowKey: (i) => i,
                  itemExtent: 36,
                  navigation: const MzTableNavigation.cells(),
                  cellMarks: marks,
                  editing: MzTableEditing(saving: saving),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'a$i',
                      editor: textEditor,
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'b$i',
                      editor: textEditor,
                    ),
                  ],
                ),
              );
            },
          ),
        );

        // Open editor in (0, 'b') and capture its FocusNode.
        await tapCell(tester, 0, 'b');
        await sendKey(tester, LogicalKeyboardKey.f2);
        final editorFinder = find.byType(EditableText);
        expect(editorFinder, findsOneWidget);
        final initialNode = tester.widget<EditableText>(editorFinder).focusNode;
        expect(initialNode.hasFocus, isTrue);

        // Flip sibling cell (0, 'a') saving -> idle via MzTableEditing.saving.
        rebuild(
          () => saving = const {
            0: {'a'},
          },
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          tester.widget<EditableText>(editorFinder).focusNode,
          same(initialNode),
        );
        expect(initialNode.hasFocus, isTrue);

        rebuild(() => saving = const {});
        await tester.pump(const Duration(milliseconds: 100));
        expect(initialNode.hasFocus, isTrue);

        // Flip sibling cell (0, 'a') saving -> idle via MzCellMarks.isSavingAt.
        marks
          ..saving = {(0, 'a')}
          ..changed([0]);
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          tester.widget<EditableText>(editorFinder).focusNode,
          same(initialNode),
        );
        expect(initialNode.hasFocus, isTrue);

        // Saving cell (0, 'a') is 100% re-editable while saving (and editor
        // suppresses the saving overlay while open).
        await sendKey(tester, LogicalKeyboardKey.escape);
        await tapCell(tester, 0, 'a');
        await sendKey(tester, LogicalKeyboardKey.f2);
        expect(
          ctrl.draft.cell,
          const MzTableVicinity(row: 0, column: 'a', rowKey: 0),
        );
        expect(find.byType(EditableText), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 100));

        // Cleanup saving state before test completes.
        marks
          ..saving = {}
          ..changed([0]);
        await tester.pump(const Duration(milliseconds: 700));
      },
    );

    testWidgets(
      'tabToEditable skips read-only columns on Tab/Shift+Tab in Enter mode',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);

        Widget buildTable({required bool tabToEditable}) => SizedBox(
          width: 480,
          height: 220,
          child: MzTable.builder(
            controller: ctrl,
            rowCount: 3,
            rowKey: (i) => i,
            itemExtent: 36,
            navigation: const MzTableNavigation.cells(),
            editing: MzTableEditing(tabToEditable: tabToEditable),
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'a$i',
                editor: textEditor,
              ),
              MzColumn(
                id: 'ro',
                title: 'RO',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'ro$i',
              ),
              MzColumn(
                id: 'b',
                title: 'B',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'b$i',
                editor: textEditor,
              ),
            ],
          ),
        );

        // Default tabToEditable: false -> typing starts Enter mode
        // (draft.entering == true) and Tab lands on read-only 'ro'.
        await pumpApp(tester, buildTable(tabToEditable: false));
        await tapCell(tester, 0, 'a');
        await sendKey(tester, LogicalKeyboardKey.keyX);
        expect(ctrl.draft.entering, isTrue);
        expect(
          ctrl.draft.cell,
          const MzTableVicinity(row: 0, column: 'a', rowKey: 0),
        );
        await sendKey(tester, LogicalKeyboardKey.tab);
        expect(ctrl.cursor.value?.column, 'ro');

        // tabToEditable: true -> Tab in Enter mode skips 'ro' to 'b', and
        // Shift+Tab skips 'ro' back to 'a'.
        await pumpApp(tester, buildTable(tabToEditable: true));
        await tapCell(tester, 0, 'a');
        await sendKey(tester, LogicalKeyboardKey.keyX);
        expect(ctrl.draft.entering, isTrue);
        expect(
          ctrl.draft.cell,
          const MzTableVicinity(row: 0, column: 'a', rowKey: 0),
        );
        await sendKey(tester, LogicalKeyboardKey.tab);
        expect(ctrl.cursor.value?.column, 'b');

        await sendKey(tester, LogicalKeyboardKey.keyY);
        expect(ctrl.draft.entering, isTrue);
        expect(
          ctrl.draft.cell,
          const MzTableVicinity(row: 0, column: 'b', rowKey: 0),
        );
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(ctrl.cursor.value?.column, 'a');
      },
    );

    testWidgets(
      'enterMove supports stay, down, nextEditable, and blocks move on '
      'validation error',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        var enterMove = MzEnterMove.stay;
        var reject = false;
        late StateSetter rebuild;

        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return SizedBox(
                width: 480,
                height: 220,
                child: MzTable.builder(
                  controller: ctrl,
                  rowCount: 3,
                  rowKey: (i) => i,
                  itemExtent: 36,
                  navigation: const MzTableNavigation.cells(),
                  editing: MzTableEditing(
                    enterMove: enterMove,
                    validate: (_, _, _) => reject ? 'invalid' : null,
                  ),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'a$i',
                      editor: textEditor,
                    ),
                    MzColumn(
                      id: 'ro',
                      title: 'RO',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'ro$i',
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'b$i',
                      editor: textEditor,
                    ),
                  ],
                ),
              );
            },
          ),
        );

        // 1. MzEnterMove.stay (default) stays on (0, 'a').
        await tapCell(tester, 0, 'a');
        await sendKey(tester, LogicalKeyboardKey.f2);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(ctrl.cursor.value?.row, 0);
        expect(ctrl.cursor.value?.column, 'a');

        // 2. MzEnterMove.down moves from (0, 'a') to (1, 'a').
        rebuild(() => enterMove = MzEnterMove.down);
        await tester.pump();
        await sendKey(tester, LogicalKeyboardKey.f2);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(ctrl.cursor.value?.row, 1);
        expect(ctrl.cursor.value?.column, 'a');

        // 3. MzEnterMove.nextEditable skips read-only 'ro' to (1, 'b'), then
        // wraps to (2, 'a').
        rebuild(() => enterMove = MzEnterMove.nextEditable);
        await tester.pump();
        await sendKey(tester, LogicalKeyboardKey.f2);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(ctrl.cursor.value?.row, 1);
        expect(ctrl.cursor.value?.column, 'b');

        await sendKey(tester, LogicalKeyboardKey.f2);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(ctrl.cursor.value?.row, 2);
        expect(ctrl.cursor.value?.column, 'a');

        // 4. Validation error prevents moving and keeps editor open.
        rebuild(() => reject = true);
        await tester.pump();
        await sendKey(tester, LogicalKeyboardKey.f2);
        await typeInEditor(tester, 'refused');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(
          ctrl.draft.cell,
          const MzTableVicinity(row: 2, column: 'a', rowKey: 2),
        );
        expect(ctrl.cursor.value?.row, 2);
        expect(ctrl.cursor.value?.column, 'a');
      },
    );

    testWidgets(
      'MzEditTrigger (tap, doubleTap, manual, focusedTap) and selectAllOnEdit',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final commits = <(int, Object, Object?)>[];
        var trigger = MzEditTrigger.tap;
        const selectAll = true;
        late StateSetter rebuild;

        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                controller: ctrl,
                itemExtent: editRowHeight,
                navigation: const MzTableNavigation.cells(),
                tooltips: const MzCellTooltips(waitDuration: Duration.zero),
                editing: MzTableEditing(
                  trigger: trigger,
                  selectAllOnEdit: selectAll,
                  onEdit: (e) {
                    if (e is MzCellEditEnd && !e.cancelled) {
                      commits.add((e.row, e.columnId, e.value));
                    }
                  },
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'alpha$i',
                    tooltip: (i) => 'tip-a-$i',
                    editor: textEditor,
                  ),
                  MzColumn(
                    id: 'b',
                    title: 'B',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'beta$i',
                    editor: textEditor,
                  ),
                ],
              );
            },
          ),
        );

        // Hover (0, 'a') so tooltip is visible, then 1-click with trigger.tap:
        // opens editor immediately, dismisses tooltip, and selects all text!
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: cellCenterOf(tester, 0, 'a'));
        await tester.pump();
        await tester.pump();
        expect(find.text('tip-a-0'), findsOneWidget);

        await tapCell(tester, 0, 'a');
        expect(ctrl.cursor.value?.active, isTrue);
        expect(ctrl.cursor.value?.column, 'a');
        expect(find.text('tip-a-0'), findsNothing);
        expect(
          ctrl.draft.text!.selection,
          const TextSelection(baseOffset: 0, extentOffset: 6),
        );

        // Single-click cell (0, 'b') while editing (0, 'a'): commits (0, 'a')
        // and immediately opens (0, 'b') in 1 click with selectAll!
        await tester.enterText(find.byType(EditableText), 'newA');
        await tapCell(tester, 0, 'b');
        expect(commits.last, (0, 'a', 'newA'));
        expect(ctrl.cursor.value?.active, isTrue);
        expect(ctrl.cursor.value?.column, 'b');
        expect(
          ctrl.draft.text!.selection,
          const TextSelection(baseOffset: 0, extentOffset: 5),
        );

        // Escape closes editor; typing a replacement character does NOT select
        // all (caret stays collapsed at 1).
        await sendKey(tester, LogicalKeyboardKey.escape);
        expect(ctrl.cursor.value?.active, isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.pump();
        await tester.pump();
        expect(ctrl.cursor.value?.active, isTrue);
        expect(ctrl.draft.text!.text, 'z');
        expect(
          ctrl.draft.text!.selection,
          const TextSelection.collapsed(offset: 1),
        );
        await sendKey(tester, LogicalKeyboardKey.escape);

        // MzEditTrigger.doubleTap: single click focuses; double-click edits.
        rebuild(() => trigger = MzEditTrigger.doubleTap);
        await tester.pump();
        await tapCell(tester, 1, 'a');
        expect(ctrl.cursor.value?.row, 1);
        expect(ctrl.cursor.value?.active, isFalse);
        await tester.tapAt(cellCenterOf(tester, 1, 'a'));
        await tester.pump(const Duration(milliseconds: 40));
        await tester.tapAt(cellCenterOf(tester, 1, 'a'));
        await tester.pump();
        await tester.pump();
        expect(ctrl.cursor.value?.active, isTrue);
        await sendKey(tester, LogicalKeyboardKey.escape);

        // MzEditTrigger.manual: taps never open editor; F2 still does.
        rebuild(() => trigger = MzEditTrigger.manual);
        await tester.pump();
        await tapCell(tester, 2, 'a');
        expect(ctrl.cursor.value?.row, 2);
        expect(ctrl.cursor.value?.active, isFalse);
        await tapCell(tester, 2, 'a');
        expect(ctrl.cursor.value?.active, isFalse);
        await sendKey(tester, LogicalKeyboardKey.f2);
        expect(ctrl.cursor.value?.active, isTrue);
        expect(
          ctrl.draft.text!.selection,
          const TextSelection(baseOffset: 0, extentOffset: 6),
        );
        await sendKey(tester, LogicalKeyboardKey.escape);

        // Diagnostics coverage for trigger and selectAllOnEdit.
        final editing = MzTableEditing(
          trigger: MzEditTrigger.tap,
          selectAllOnEdit: true,
        );
        expect(editing.toString(), contains('trigger: tap'));
        expect(editing.toString(), contains('selectAllOnEdit'));
      },
    );

    testWidgets(
      'endEdit(cancel: true) on a cellBuilder column unmounts the editor '
      'without requiring a parent table rebuild',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final rows = ['alpha', 'beta'];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 200,
                child: MzTable.builder(
                  controller: controller,
                  rowCount: rows.length,
                  rowKey: (i) => 'r$i',
                  itemExtent: 40,
                  editing: MzTableEditing(
                    trigger: MzEditTrigger.tap,
                    onEdit: (_) {},
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      title: 'Name',
                      width: const MzColumnWidth.fixed(160),
                      text: (row) => rows[row],
                      value: (row) => rows[row],
                      editor: textEditor,
                      cellBuilder: (_, v) => Text('widget:${rows[v.row]}'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('widget:alpha'), findsOneWidget);
        expect(find.byType(EditableText), findsNothing);

        await tapCell(tester, 0, 'name');

        expect(find.byType(EditableText), findsOneWidget);
        expect(find.text('widget:alpha'), findsNothing);

        expect(controller.endEdit(cancel: true), isTrue);
        await tester.pump();

        expect(find.byType(EditableText), findsNothing);
        expect(find.text('widget:alpha'), findsOneWidget);
      },
    );

    testWidgets('editsAt rejects cells disabled via column.enabledOf', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final rows = ['locked', 'open'];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 200,
              child: MzTable.builder(
                controller: controller,
                rowCount: rows.length,
                rowKey: (i) => 'r$i',
                itemExtent: 40,
                editing: MzTableEditing(
                  trigger: MzEditTrigger.tap,
                  onEdit: (_) {},
                ),
                columns: [
                  MzColumn(
                    id: 'name',
                    title: 'Name',
                    width: const MzColumnWidth.fixed(160),
                    text: (row) => rows[row],
                    value: (row) => rows[row],
                    enabledOf: (row) => row == 1,
                    editor: textEditor,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tapCell(tester, 0, 'name');
      await sendKey(tester, LogicalKeyboardKey.enter);
      expect(find.byType(EditableText), findsNothing);

      await tapCell(tester, 1, 'name');
      expect(find.byType(EditableText), findsOneWidget);
    });
  });
}

final class _SavingTestMarks extends ChangeNotifier implements MzCellMarks {
  Set<(Object, Object)> saving = {};

  @override
  Iterable<Object>? changedRowKeys;

  @override
  Set<Object> get markedColumns => const {'a'};

  @override
  bool isSavingAt(Object rowKey, Object columnId) =>
      saving.contains((rowKey, columnId));

  @override
  MzCellStyle? formatAt(Object rowKey, Object columnId) => null;

  @override
  List<MzTextMark>? textMarksAt(Object rowKey, Object columnId) => null;

  @override
  bool flashesAt(Object rowKey, Object columnId) => false;

  @override
  bool isDirtyAt(Object rowKey, Object columnId) => false;

  @override
  MzCellIcon? iconAt(Object rowKey, Object columnId) => null;

  @override
  MzCellBar? barAt(Object rowKey, Object columnId) => null;

  @override
  TextStyle get matchStyle => MzCellMarks.defaultMatchStyle;

  @override
  TextStyle get currentMatchStyle => MzCellMarks.defaultCurrentMatchStyle;

  @override
  TextSpan spanOf(String text, List<MzTextMark> marks) => TextSpan(text: text);

  void changed([Iterable<Object>? rows]) {
    changedRowKeys = rows;
    notifyListeners();
  }
}
