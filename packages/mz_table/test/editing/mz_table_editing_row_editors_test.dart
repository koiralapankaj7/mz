import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/table_harness.dart';

/// The keys off (review list 51: a table that edits takes the keys by
/// default): a press edits at once, as these cases were written for.
const _keysOff = MzTableNavigation.cells(focusMode: MzCellFocusMode.none);

class _Item {
  _Item(this.id, this.name, this.qty, this.kind);
  final int id;
  String name;
  int qty;
  String kind;
  bool done = false;
}

/// The app's rows, recording commits and transactions (EditApp: it
/// stages what the table reports and writes a row at its end).
class _EditingRows {
  _EditingRows(this.list);

  final List<_Item> list;
  final List<(int, Object, Object?)> commits = [];
  int transactions = 0;
  late final app = EditApp(mode: MzEditMode.row, write: _write);

  void _write(Object key, Map<Object, Object?> values) {
    transactions++;
    final row = list.firstWhere((i) => i.id == key);
    for (final MapEntry(key: id, :value) in values.entries) {
      commits.add((row.id, id, value));
      switch (id) {
        case 'name':
          row.name = value! as String;
        case 'qty':
          row.qty = value! as int;
        case 'kind':
          row.kind = value! as String;
        case 'done':
          row.done = value! as bool;
      }
    }
  }

  List<MzColumnNode> columns({bool choice = false, bool checkbox = false}) => [
    MzColumn(
      id: 'name',
      width: const MzColumnWidth.fixed(120),
      text: (row) => list[row].name,
      value: (row) => list[row].name,
      editor: textEditor,
    ),
    MzColumn(
      id: 'note',
      width: const MzColumnWidth.fixed(80),
      text: (row) => 'n${list[row].id}',
    ),
    MzColumn(
      id: 'qty',
      width: const MzColumnWidth.fixed(80),
      value: (row) => list[row].qty,
      parse: (text) =>
          int.tryParse(text) ?? (throw const FormatException('Not a number')),
      editor: textEditor,
    ),
    if (choice)
      MzColumn(
        id: 'kind',
        width: const MzColumnWidth.fixed(100),
        text: (row) => list[row].kind,
        value: (row) => list[row].kind,
        editor: (context, cell, draft) => MzCellChoiceEditor<String>(
          cell: cell,
          draft: draft,
          options: const ['x', 'y'],
          labelOf: (v) => '${v ?? ''}',
        ),
      ),
    if (checkbox)
      MzColumn(
        id: 'done',
        width: const MzColumnWidth.fixed(60),
        type: MzColumnType.boolean(
          value: (row) => list[row].done,
          editable: true,
        ),
      ),
  ];
}

List<_Item> _items() => [
  _Item(1, 'a', 1, 'x'),
  _Item(2, 'b', 2, 'x'),
  _Item(3, 'c', 3, 'y'),
];

Future<(_EditingRows, MzTableController)> _pump(
  WidgetTester tester, {
  MzRowEditors rowEditors = MzRowEditors.all,
  MzRowValidator? validateRow,
  bool cellNavigation = false,
  bool choice = false,
  bool checkbox = false,
  FocusNode? outside,
  ValueChanged<MzTableController>? onRange,
}) async {
  final rows = _EditingRows(_items());
  final controller = MzTableController();
  addTearDown(controller.dispose);
  addTearDown(rows.app.dispose);
  Widget around(Widget table) => outside == null
      ? table
      : Column(
          children: [
            Focus(focusNode: outside, child: const SizedBox(height: 10)),
            Expanded(child: table),
          ],
        );
  await pumpTable(
    tester,
    rows.app.listen(
      () => around(
        MzTable.builder(
          rowCount: rows.list.length,
          rowKey: (row) => rows.list[row].id,
          indexOfRowKey: (key) => rows.list.indexWhere((i) => i.id == key),
          columns: rows.columns(choice: choice, checkbox: checkbox),
          itemExtent: editRowHeight,
          controller: controller,
          selection: onRange == null
              ? null
              : MzTableSelection.cells(
                  onRangeChanged: (_) => onRange(controller),
                ),
          editing: MzTableEditing(
            mode: MzEditMode.row,
            rowEditors: rowEditors,
            validateRow: validateRow,
            onEdit: rows.app.onEdit,
            pending: rows.app.pending,
            errors: rows.app.errors,
          ),
          navigation: cellNavigation
              ? const MzTableNavigation.cells()
              : _keysOff,
        ),
      ),
    ),
  );
  return (rows, controller);
}

/// Opens the edit of [column] in row [row] from code (the legacy
/// `cursor.activate`): nothing is reported.
void _activate(MzTableController controller, int row, int key, Object column) {
  controller.cursor.value = MzCellPosition(
    row: row,
    rowKey: key,
    column: column,
    active: true,
  );
}

bool _isAt(MzTableController controller, int key, Object column) =>
    controller.cursor.value?.rowKey == key &&
    controller.cursor.value?.column == column;

bool _active(MzTableController controller) =>
    controller.cursor.value?.active ?? false;

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

/// The text field showing [text].
Finder _field(String text) => find.byWidgetPredicate(
  (w) => w is EditableText && w.controller.text == text,
);

EditableText _focusedField(WidgetTester tester) => tester
    .widgetList<EditableText>(find.byType(EditableText))
    .singleWhere((field) => field.focusNode.hasFocus);

/// The keys off (review list 51: a table that edits takes the keys by
/// default): a press edits at once, as these cases were written for.
const _s1KeysOff = MzTableNavigation.cells(focusMode: MzCellFocusMode.none);

class _S1Item {
  _S1Item(this.id, this.name, this.qty);
  final int id;
  String name;
  int qty;
}

List<MzColumnNode> _s1Columns(List<_S1Item> items) => [
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(150),
    text: (i) => items[i].name,
    value: (i) => items[i].name,
    editor: textEditor,
  ),
  MzColumn(
    id: 'note',
    width: const MzColumnWidth.fixed(80),
    text: (i) => 'n${items[i].id}',
  ),
  MzColumn(
    id: 'qty',
    width: const MzColumnWidth.fixed(100),
    value: (i) => items[i].qty,
    parse: (text) =>
        int.tryParse(text) ?? (throw const FormatException('Not a number')),
    editor: textEditor,
  ),
];

/// The app's rows, recording the edit flow's writes: each written row (a
/// cell in cell mode) or each save is one transaction.
class _S1Rows {
  _S1Rows(this.list, {MzEditMode mode = MzEditMode.cell}) {
    app = EditApp(mode: mode, write: _write);
    addTearDown(app.dispose);
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);
  }

  final List<_S1Item> list;
  final controller = MzTableController();
  final focusNode = FocusNode();
  final List<(int, Object, Object?)> commits = [];
  int transactions = 0;
  late final EditApp app;
  bool _saving = false;

  void _write(Object id, Map<Object, Object?> values) {
    if (!_saving) transactions++;
    final row = list.firstWhere((i) => i.id == id);
    for (final MapEntry(key: column, :value) in values.entries) {
      commits.add((row.id, column, value));
      if (column == 'name') row.name = value! as String;
      if (column == 'qty') row.qty = value! as int;
    }
  }

  /// The app's save of every staged row, in one transaction.
  bool save({
    Object? Function(_S1Item row, Map<Object, Object?> values)? check,
  }) {
    _saving = true;
    transactions++;
    final saved = app.commitAll(
      validateRow: check == null
          ? null
          : (id, values) => check(list.firstWhere((i) => i.id == id), values),
    );
    _saving = false;
    return saved;
  }

  Widget table({MzRowValidator? validateRow, MzTableNavigation? navigation}) =>
      MzTable.builder(
        rowCount: list.length,
        rowKey: (i) => list[i].id,
        indexOfRowKey: (key) => switch (list.indexWhere((i) => i.id == key)) {
          -1 => null,
          final i => i,
        },
        columns: _s1Columns(list),
        controller: controller,
        focusNode: focusNode,
        navigation: navigation ?? _s1KeysOff,
        editing: MzTableEditing(
          mode: app.mode,
          validateRow: validateRow,
          onEdit: app.onEdit,
          pending: app.pending,
          errors: app.errors,
        ),
      );

  Future<void> pump(
    WidgetTester tester, {
    MzRowValidator? validateRow,
    MzTableNavigation? navigation,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 300,
            child: app.listen(
              () => table(validateRow: validateRow, navigation: navigation),
            ),
          ),
        ),
      ),
    ),
  );

  int _indexOf(_S1Item item) => list.indexOf(item);

  /// Opens [column]'s editor on [item] from code.
  Future<void> activate(
    WidgetTester tester,
    _S1Item item,
    Object column,
  ) async {
    controller.cursor.value = MzCellPosition(
      row: _indexOf(item),
      rowKey: item.id,
      column: column,
      active: true,
    );
    await tester.pump();
    await tester.pump();
  }

  /// Code leaves the edit (legacy's `cursor.clear`).
  Future<void> clear(WidgetTester tester) async {
    controller.cursor.value = null;
    await tester.pump();
    await tester.pump();
  }

  /// Code ends the edit without reporting it (the cursor stays, inactive).
  Future<void> endByCode(WidgetTester tester) async {
    final at = controller.cursor.value;
    if (at != null) controller.cursor.value = at.copyWith(active: false);
    await tester.pump();
    await tester.pump();
  }

  /// Whether the cursor is active on [item]'s [column].
  bool isAt(_S1Item item, Object column) {
    final at = controller.cursor.value;
    return at != null &&
        at.active &&
        at.rowKey == item.id &&
        at.column == column;
  }

  /// Whether the cursor is on [item]'s [column], not editing.
  bool isFocusedAt(_S1Item item, Object column) {
    final at = controller.cursor.value;
    return at != null &&
        !at.active &&
        at.rowKey == item.id &&
        at.column == column;
  }

  bool get isActive => controller.cursor.value?.active ?? false;

  /// Whether the draft is [item]'s [column]'s.
  bool draftAt(_S1Item item, Object column) => controller.draft.holds(
    MzTableVicinity(row: _indexOf(item), column: column, rowKey: item.id),
  );

  /// Taps the cell of [item] at [dx] from its row's left edge (name: 20,
  /// qty: 250), as the user does.
  Future<void> tap(WidgetTester tester, _S1Item item, [double dx = 20]) async {
    await tester.tapAt(
      tester.getTopLeft(dataRow(_indexOf(item))) + Offset(dx, 10),
    );
    await tester.pump();
    await tester.pump();
  }
}

Future<void> _s1Tab(WidgetTester tester) =>
    sendKey(tester, LogicalKeyboardKey.tab);

List<_S1Item> _s1Items() => [
  _S1Item(1, 'a', 1),
  _S1Item(2, 'b', 2),
  _S1Item(3, 'c', 3),
];

class _S2Item {
  _S2Item(this.id, this.name, this.qty);
  final int id;
  String name;
  int qty;
}

bool get _s2Building =>
    SchedulerBinding.instance.schedulerPhase ==
    SchedulerPhase.persistentCallbacks;

enum _S2Focus { cell, row }

typedef _S2Harness = ({
  MzTableController controller,
  EditApp app,
  List<_S2Item> items,
  List<String> writes,
  List<String> told,
  void Function(MzEditMode edit, _S2Focus focus) rebuild,
});

Future<_S2Harness> _s2Pump(
  WidgetTester tester, {
  required MzEditMode edit,
}) async {
  final items = [_S2Item(1, 'a', 1), _S2Item(2, 'b', 2), _S2Item(3, 'c', 3)];
  final writes = <String>[];
  final told = <String>[];
  final controller = MzTableController();
  addTearDown(controller.dispose);
  // The app writes a row's values (or a cell's, in cell mode).
  final app = EditApp(
    mode: edit,
    write: (id, values) {
      final item = items.firstWhere((i) => i.id == id);
      for (final MapEntry(key: column, :value) in values.entries) {
        writes.add('$id $column $value${_s2Building ? ' (in build)' : ''}');
        if (column == 'name') item.name = value! as String;
        if (column == 'qty') item.qty = value! as int;
      }
    },
  );
  addTearDown(app.dispose);
  app.addListener(() {
    if (_s2Building) told.add('app');
  });
  final columns = [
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
      text: (i) => '${items[i].qty}',
      value: (i) => items[i].qty,
      parse: (text) =>
          int.tryParse(text) ?? (throw const FormatException('Not a number')),
      editor: textEditor,
    ),
  ];
  var mode = edit;
  var focus = _S2Focus.cell;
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
            return app.listen(
              () => MzTable.builder(
                rowCount: items.length,
                rowKey: (i) => items[i].id,
                indexOfRowKey: (key) => items.indexWhere((i) => i.id == key),
                columns: columns,
                itemExtent: editRowHeight,
                controller: controller,
                navigation: switch (focus) {
                  _S2Focus.cell => const MzTableNavigation.cells(),
                  _S2Focus.row => const MzTableNavigation.rows(),
                },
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
  controller.cursor.addListener(() {
    if (_s2Building) told.add('cursor');
  });
  return (
    controller: controller,
    app: app,
    items: items,
    writes: writes,
    told: told,
    rebuild: (MzEditMode edit, _S2Focus next) => setState(() {
      mode = edit;
      app.mode = edit;
      focus = next;
    }),
  );
}

Future<void> _s2Settle(WidgetTester tester, void Function() change) async {
  change();
  await tester.pump();
  await tester.pump();
}

Future<void> _s2Activate(WidgetTester tester, _S2Harness h, int row) =>
    _s2Settle(
      tester,
      () => h.controller.cursor.value = MzCellPosition(
        row: row,
        rowKey: h.items[row].id,
        column: 'name',
        active: true,
      ),
    );

/// The keys off (review list 51: a table that edits takes the keys by
/// default): a press edits at once, as these cases were written for.
const _s3KeysOff = MzTableNavigation.cells(focusMode: MzCellFocusMode.none);

Future<void> _s3Settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

/// The editor showing [text].
Finder _s3Field(String text) => find.byWidgetPredicate(
  (w) => w is EditableText && w.controller.text == text,
);

EditableText _s3FocusedField(WidgetTester tester) => tester
    .widgetList<EditableText>(find.byType(EditableText))
    .singleWhere((field) => field.focusNode.hasFocus);

/// An order line: immutable, so a write is a new line.
@immutable
class _S3Line {
  const _S3Line(this.id, this.qty);
  final int id;
  final int qty;
}

var _s3Checks = 0;

Object? _s3OverHundred(int row, Object? value) {
  _s3Checks++;
  final qty = value! as int;
  return qty > 100 ? MzValidation.warning('Over 100 ($qty)') : null;
}

MzColumn _s3Qty(
  List<_S3Line> Function() lines, {
  Object? Function(int row, Object? value)? validate = _s3OverHundred,
}) => MzColumn(
  id: 'qty',
  width: const MzColumnWidth.fixed(editColumnWidth),
  text: (i) => '${lines()[i].qty}',
  value: (i) => lines()[i].qty,
  parse: (text) =>
      int.tryParse(text) ?? (throw const FormatException('Not a number')),
  validate: validate,
  editor: textEditor,
);

MzCellPosition _s3At(int row, Object column) =>
    MzCellPosition(row: row, rowKey: row, column: column, active: true);

class _S4Item {
  _S4Item(this.id, this.name);
  final int id;
  String name;
  bool done = false;
}

class _S4Harness {
  final controller = MzTableController();
  final items = [_S4Item(1, 'a'), _S4Item(2, 'b'), _S4Item(3, 'c')];
  late final app = EditApp(
    mode: MzEditMode.row,
    write: (id, values) {
      final item = items.firstWhere((i) => i.id == id);
      if (values['name'] case final String name) item.name = name;
      if (values['done'] case final bool done) item.done = done;
    },
  );
  final pastes = <MzCellPaste>[];
  final clears = <MzCellClear>[];

  /// The row ends reported, as "key:values".
  List<String> get rowEdits => [
    for (final e in app.rowEnds) '${e.rowKey}:${_s4Values(e.values)}',
  ];

  /// The cell ends reported, as "key=value".
  List<String> get cellEdits => [
    for (final e in app.ends) '${e.rowKey}=${e.value}',
  ];

  Future<void> pump(WidgetTester tester, {bool rowRefuses = false}) async {
    addTearDown(controller.dispose);
    addTearDown(app.dispose);
    await pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 300,
          child: app.listen(
            () => MzTable.builder(
              rowCount: items.length,
              rowKey: (i) => items[i].id,
              indexOfRowKey: (key) => items.indexWhere((i) => i.id == key),
              columns: [
                MzColumn(
                  id: 'name',
                  width: const MzColumnWidth.fixed(150),
                  text: (i) => items[i].name,
                  editor: textEditor,
                ),
                MzColumn(
                  id: 'done',
                  width: const MzColumnWidth.fixed(80),
                  type: MzColumnType.boolean(
                    value: (i) => items[i].done,
                    editable: true,
                  ),
                ),
              ],
              itemExtent: editRowHeight,
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              selection: const MzTableSelection.cells(),
              clipboard: MzTableClipboard(
                onPaste: pastes.add,
                onClear: clears.add,
              ),
              editing: MzTableEditing(
                mode: MzEditMode.row,
                validateRow: rowRefuses
                    ? (row, values) => values['name'] == 'y' ? 'No' : null
                    : null,
                onEdit: app.onEdit,
                pending: app.pending,
                errors: app.errors,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _s4Values(Map<Object, Object?> values) =>
    [for (final MapEntry(:key, :value) in values.entries) '$key=$value']
        .join(',');

Future<void> _s4Ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

void _s4Clipboard(WidgetTester tester, String text) {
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

void main() {
  group('mz_table_editing_row_editors_test', () {
    testWidgets('all editors: activating a cell mounts every editor of the row '
        'and focuses the active one', (tester) async {
      final (rows, controller) = await _pump(tester);
      _activate(controller, 0, rows.list[0].id, 'name');
      await _settle(tester);
      // name and qty edit; note has no editor and stays painted.
      expect(find.byType(EditableText), findsNWidgets(2));
      expect(_field('a'), findsOneWidget);
      expect(_field('1'), findsOneWidget);
      expect(_focusedField(tester).controller.text, 'a');
      // Other rows keep painting.
      expect(_field('b'), findsNothing);
    });

    // From test/legacy/cell_row/mz_cell_row_element_rebuild_cost_test.dart ("a
    // row edit wraps the mounted cells of its editors"): moving between the
    // row's cells keeps its editors (their states), and the row's end puts
    // the painted cells back.
    testWidgets("moving between the row's cells keeps its editors", (
      tester,
    ) async {
      final (rows, controller) = await _pump(tester);
      final first = rows.list[0];
      _activate(controller, 0, first.id, 'name');
      await _settle(tester);
      final name = tester.state(_field('a'));
      final qty = tester.state(_field('1'));
      _activate(controller, 0, first.id, 'qty');
      await _settle(tester);
      expect(tester.state(_field('a')), same(name));
      expect(tester.state(_field('1')), same(qty));
      controller.cursor.value = controller.cursor.value?.copyWith(
        active: false,
      );
      await _settle(tester);
      expect(find.byType(EditableText), findsNothing);
    });

    testWidgets('the default mounts only the active editor', (tester) async {
      final (rows, controller) = await _pump(
        tester,
        rowEditors: MzRowEditors.active,
      );
      _activate(controller, 0, rows.list[0].id, 'name');
      await _settle(tester);
      expect(find.byType(EditableText), findsOneWidget);
    });

    testWidgets('Tab moves focus between the mounted editors and Enter commits '
        'the row in one transaction', (tester) async {
      final (rows, controller) = await _pump(tester);
      final first = rows.list[0];
      _activate(controller, 0, first.id, 'name');
      await _settle(tester);
      await tester.enterText(_field('a'), 'A');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      expect(_isAt(controller, first.id, 'qty'), isTrue);
      expect(_focusedField(tester).controller.text, '1');
      // The name editor stayed mounted with its text; the value is pending.
      expect(_field('A'), findsOneWidget);
      expect(rows.app.valueOf(1, 'name'), 'A');
      expect(first.name, 'a');
      await tester.enterText(_field('1'), '7');
      // Shift+Tab wraps back to the name, staging the quantity.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await _settle(tester);
      expect(_isAt(controller, first.id, 'name'), isTrue);
      expect(rows.app.valueOf(1, 'qty'), 7);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      expect((first.name, first.qty), ('A', 7));
      expect(rows.commits, [(1, 'name', 'A'), (1, 'qty', 7)]);
      expect(rows.transactions, 1);
      expect(_active(controller), isFalse);
      // The row paints again.
      expect(find.byType(EditableText), findsNothing);
    });

    // Lead ruling (st4c question 5), as legacy: Tab onto a checkbox a row
    // edit shows (MzRowEditors.all) makes it the active cell, which holds
    // the focus (legacy: the active cell's node; here the checkbox, the
    // cell's one focusable widget, as the text editor takes it); Space
    // toggles it, the row's edit going on (legacy: a commit inside the
    // row's edit does not end the row), and Tab goes on from it.
    testWidgets('Tab onto a shown checkbox makes it the active cell; Space '
        'toggles it', (tester) async {
      final (rows, controller) = await _pump(tester, checkbox: true);
      final first = rows.list[0];
      _activate(controller, 0, first.id, 'qty');
      await _settle(tester);
      expect(find.byType(MzCellCheckboxEditor), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      expect(_isAt(controller, first.id, 'done'), isTrue);
      expect(_active(controller), isTrue);
      // No text editor keeps the focus.
      expect(
        tester
            .widgetList<EditableText>(find.byType(EditableText))
            .where((field) => field.focusNode.hasFocus),
        isEmpty,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await _settle(tester);
      final done = rows.app.ends.where((e) => e.columnId == 'done').toList();
      expect(done, hasLength(1));
      expect(done.single.value, isTrue);
      expect(rows.app.rowEnds, isEmpty);
      expect(rows.app.valueOf(first.id, 'done'), isTrue);
      expect(_active(controller), isTrue);
      // The row's edit goes on: Tab wraps to the row's first editor.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      expect(_isAt(controller, first.id, 'name'), isTrue);
      expect(_focusedField(tester).controller.text, 'a');
    });

    // Lead ruling (st4c question 3), as legacy (`MzActiveCellState`'s focus
    // listener: `userLeaveEdit(focusLeft)`, whose `userEdited(from, null)`
    // ends the row in row mode): the focus going to another widget commits
    // the cell and ends the row's edit, both by `focusLeft`.
    testWidgets('the focus leaving the table commits the cell and ends the '
        'row', (tester) async {
      final outside = FocusNode(debugLabel: 'outside');
      addTearDown(outside.dispose);
      final (rows, controller) = await _pump(tester, outside: outside);
      final first = rows.list[0];
      _activate(controller, 0, first.id, 'name');
      await _settle(tester);
      await tester.enterText(_field('a'), 'A');
      outside.requestFocus();
      await _settle(tester);
      final end = rows.app.ends.single;
      expect(end.columnId, 'name');
      expect(end.value, 'A');
      expect(end.reason, MzCellEditEndReason.focusLeft);
      final rowEnd = rows.app.rowEnds.single;
      expect(rowEnd.reason, MzCellEditEndReason.focusLeft);
      expect(rowEnd.values, {'name': 'A'});
      expect(_active(controller), isFalse);
      expect(outside.hasFocus, isTrue);
      expect(rows.transactions, 1);
    });

    testWidgets('a tap on another editor of the row moves the active cell '
        'without ending the row edit', (tester) async {
      final (rows, controller) = await _pump(tester);
      final first = rows.list[0];
      _activate(controller, 0, first.id, 'name');
      await _settle(tester);
      await tester.enterText(_field('a'), 'A');
      await tester.tap(_field('1'));
      await _settle(tester);
      expect(_isAt(controller, first.id, 'qty'), isTrue);
      expect(_focusedField(tester).controller.text, '1');
      expect(rows.app.valueOf(1, 'name'), 'A');
      expect(rows.commits, isEmpty);
      expect(find.byType(EditableText), findsNWidgets(2));
    });

    testWidgets('Escape cancels the whole row', (tester) async {
      final (rows, controller) = await _pump(tester);
      final first = rows.list[0];
      _activate(controller, 0, first.id, 'name');
      await _settle(tester);
      await tester.enterText(_field('a'), 'A');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      await tester.enterText(_field('1'), '9');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(_active(controller), isFalse);
      expect(rows.app.isEmpty, isTrue);
      expect(rows.commits, isEmpty);
      expect((first.name, first.qty), ('a', 1));
      expect(find.byType(EditableText), findsNothing);
    });

    testWidgets('validateRow rejects the row and keeps it pending', (
      tester,
    ) async {
      final (rows, controller) = await _pump(
        tester,
        validateRow: (row, values) =>
            values['qty'] == 0 ? 'Quantity is zero' : null,
      );
      final first = rows.list[0];
      _activate(controller, 0, first.id, 'qty');
      await _settle(tester);
      await tester.enterText(_field('1'), '0');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      expect(first.qty, 1);
      expect(rows.app.rowEnds.single.validation!.message, 'Quantity is zero');
      expect(rows.app.rowErrorOf(1), 'Quantity is zero');
      expect(rows.app.valueOf(1, 'qty'), 0);
      expect(rows.commits, isEmpty);
    });

    testWidgets('a tap into another row ends the first, which the app '
        'writes', (tester) async {
      final (rows, controller) = await _pump(tester);
      final [first, _, _] = rows.list;
      _activate(controller, 0, first.id, 'name');
      await _settle(tester);
      await tester.enterText(_field('a'), 'ok');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      // The qty cell of the second row.
      await tester.tapAt(cellCenterOf(tester, 1, 'qty'));
      await _settle(tester);
      expect(first.name, 'ok');
      expect(rows.commits, [(1, 'name', 'ok')]);
      // The second row's editors replace the first's.
      expect(_field('b'), findsOneWidget);
      expect(_field('ok'), findsNothing);
      expect(_focusedField(tester).controller.text, '2');
    });

    testWidgets('pickers of cells that are not active stay closed', (
      tester,
    ) async {
      final (rows, controller) = await _pump(tester, choice: true);
      _activate(controller, 0, rows.list[0].id, 'name');
      await _settle(tester);
      await tester.pumpAndSettle();
      expect(find.byType(MzCellChoiceEditor<String>), findsOneWidget);
      // The list is closed: its options are not shown.
      expect(find.text('y'), findsNothing);
      // Activating the choice cell itself opens its list.
      _activate(controller, 1, rows.list[1].id, 'kind');
      await tester.pumpAndSettle();
      expect(find.text('y'), findsOneWidget);
    });

    testWidgets('with cell navigation, Tab and Enter work across the mounted '
        'editors and focus returns to the table', (tester) async {
      final (rows, controller) = await _pump(tester, cellNavigation: true);
      final first = rows.list[0];
      _activate(controller, 0, first.id, 'name');
      await _settle(tester);
      await tester.enterText(_field('a'), 'A');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      expect(_isAt(controller, first.id, 'qty'), isTrue);
      expect(rows.commits, isEmpty);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      expect(first.name, 'A');
      expect(_active(controller), isFalse);
      expect(_isAt(controller, first.id, 'qty'), isTrue);
      expect(find.byType(EditableText), findsNothing);
    });

    testWidgets('an open row edit leaves the keys but Tab to its field: none '
        'moves it, only a page key scrolls the rows', (tester) async {
      final controller = MzTableController();
      final focusNode = FocusNode();
      final rows = ScrollController();
      final columns = ScrollController();
      addTearDown(controller.dispose);
      addTearDown(focusNode.dispose);
      addTearDown(rows.dispose);
      addTearDown(columns.dispose);
      await pumpApp(
        tester,
        MzTable.builder(
          controller: controller,
          focusNode: focusNode,
          rowCount: 200,
          rowKey: (row) => row,
          itemExtent: 40,
          verticalDetails: ScrollableDetails.vertical(controller: rows),
          horizontalDetails: ScrollableDetails.horizontal(controller: columns),
          navigation: const MzTableNavigation.rows(),
          editing: MzTableEditing(mode: MzEditMode.row, onEdit: (_) {}),
          columns: [
            for (var i = 0; i < 20; i++)
              MzColumn(
                id: 'c$i',
                width: const MzColumnWidth.fixed(120),
                text: (row) => 'c$i-$row',
                editor: i == 0 ? textEditor : null,
              ),
          ],
        ),
      );
      _activate(controller, 2, 2, 'c0');
      await _settle(tester);
      // The row's one editor: Tab stays in it.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await _settle(tester);
      // The app gives the focus to the table, which holds the edit's keys.
      focusNode.requestFocus();
      await _settle(tester);
      expect(focusNode.hasPrimaryFocus, isTrue);
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(_active(controller), isTrue, reason: '$key');
        expect(_isAt(controller, 2, 'c0'), isTrue, reason: '$key');
        expect(columns.offset, 0, reason: '$key');
      }

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await press(LogicalKeyboardKey.arrowRight);
      await press(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await press(LogicalKeyboardKey.arrowDown);
      expect(rows.offset, 0);
      await press(LogicalKeyboardKey.pageDown);
      expect(rows.offset, greaterThan(0));
    });
  });
  group('mz_table_editing_modes_test', () {
    group('cell mode', () {
      testWidgets('Tab commits the editor before moving on', (tester) async {
        final rows = _S1Rows(_s1Items());
        await rows.pump(tester);
        final first = rows.list[0];
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'tabbed');
        await _s1Tab(tester);
        expect(first.name, 'tabbed');
        expect(rows.isAt(first, 'qty'), isTrue);
      });

      testWidgets('Tab keeps an invalid value in its cell', (tester) async {
        final rows = _S1Rows(_s1Items());
        await rows.pump(tester);
        final first = rows.list[0];
        await rows.activate(tester, first, 'qty');
        await tester.enterText(editorField, 'x');
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(rows.isAt(first, 'qty'), isTrue);
        expect(find.text('Not a number'), findsOne);
      });

      // Audit 8, R2: the draft goes whenever the cursor is not active,
      // whoever made it so (these cases asserted the typed text stayed in
      // the draft); code still writes and reports nothing.
      testWidgets('code clearing the cursor writes nothing; the typed text '
          'goes with the edit', (tester) async {
        final rows = _S1Rows(_s1Items());
        await rows.pump(tester);
        final first = rows.list[0];
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'typed');
        await rows.clear(tester);
        expect(editorField, findsNothing);
        expect(first.name, 'a');
        expect(rows.app.ends, isEmpty);
        expect(rows.draftAt(first, 'name'), isFalse);
        expect(rows.controller.draft.cell, isNull);
      });

      testWidgets('Enter writes the text typed in the editor; code ending the '
          'edit does not', (tester) async {
        final rows = _S1Rows(_s1Items());
        await rows.pump(tester, navigation: const MzTableNavigation.cells());
        final [first, second, _] = rows.list;
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'kept');
        await submitEditor(tester);
        expect(first.name, 'kept');
        await rows.activate(tester, second, 'name');
        await tester.enterText(editorField, 'dropped');
        await rows.endByCode(tester);
        expect(second.name, 'b');
        expect(rows.app.ends.where((e) => e.rowKey == 2), isEmpty);
      });

      testWidgets('validateRow guards single cell commits', (tester) async {
        final rows = _S1Rows(_s1Items());
        await rows.pump(
          tester,
          validateRow: (row, values) =>
              values['name'] == 'bad' ? 'Bad row' : null,
        );
        final first = rows.list[0];
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'bad');
        await submitEditor(tester);
        expect(first.name, 'a');
        expect(find.text('Bad row'), findsOne);
      });
    });

    group('row mode', () {
      testWidgets('Tab moves within the row and Enter commits it as one '
          'transaction', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.row);
        await rows.pump(tester);
        final first = rows.list[0];
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'A');
        await _s1Tab(tester);
        // The non-editable note column is skipped; the name waits.
        expect(rows.isAt(first, 'qty'), isTrue);
        expect(rows.app.valueOf(1, 'name'), 'A');
        expect(first.name, 'a');
        // Tab wraps within the row and the editor shows the pending value.
        await _s1Tab(tester);
        expect(rows.isAt(first, 'name'), isTrue);
        expect(editorText(tester), 'A');
        await _s1Tab(tester);
        await tester.enterText(editorField, '7');
        await submitEditor(tester);
        expect((first.name, first.qty), ('A', 7));
        expect(rows.commits, [(1, 'name', 'A'), (1, 'qty', 7)]);
        expect(rows.transactions, 1);
        expect(rows.app.isEmpty, isTrue);
      });

      testWidgets('Escape cancels the whole row', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.row);
        await rows.pump(tester);
        final first = rows.list[0];
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'A');
        await _s1Tab(tester);
        await tester.enterText(editorField, '9');
        await sendKey(tester, LogicalKeyboardKey.escape);
        expect(rows.isActive, isFalse);
        expect(rows.app.rowEnds.single.cancelled, isTrue);
        expect(rows.app.isEmpty, isTrue);
        expect(rows.commits, isEmpty);
        expect((first.name, first.qty), ('a', 1));
      });

      testWidgets('code clearing the cursor ends the row edit unreported: '
          'nothing is written, the typed text goes with the edit', (
        tester,
      ) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.row);
        await rows.pump(tester);
        final first = rows.list[0];
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'A');
        await _s1Tab(tester);
        await tester.enterText(editorField, '7');
        await rows.clear(tester);
        expect(editorField, findsNothing);
        expect((first.name, first.qty), ('a', 1));
        expect(rows.commits, isEmpty);
        expect(rows.app.rowEnds, isEmpty);
        // What Tab committed is the app's, staged; the rest is the draft's.
        expect(rows.app.pending[1], {'name': 'A'});
        expect(rows.draftAt(first, 'qty'), isFalse);
        expect(rows.controller.draft.cell, isNull);
      });

      testWidgets('code clearing the cursor with invalid text in the editor '
          'writes nothing; the text goes with the edit', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.row);
        await rows.pump(tester);
        final first = rows.list[0];
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'A');
        await _s1Tab(tester);
        await tester.enterText(editorField, 'x');
        await rows.clear(tester);
        expect(rows.isActive, isFalse);
        expect((first.name, first.qty), ('a', 1));
        expect(rows.app.rowEnds, isEmpty);
        expect(rows.app.pending[1], {'name': 'A'});
        expect(rows.controller.draft.cell, isNull);
      });

      testWidgets('code ending the edit writes nothing of the row and reports '
          'nothing', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.row);
        await rows.pump(tester, navigation: const MzTableNavigation.cells());
        final first = rows.list[0];
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'A');
        await _s1Tab(tester);
        await tester.enterText(editorField, '7');
        await rows.endByCode(tester);
        expect(rows.isActive, isFalse);
        expect(rows.commits, isEmpty);
        expect((first.name, first.qty), ('a', 1));
        // Code's end is not the user's: the app keeps what it staged.
        expect(rows.app.rowEnds, isEmpty);
        expect(rows.app.pending[1], {'name': 'A'});
      });

      testWidgets('a tap into another row writes the first with the text '
          'typed in its editor', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.row);
        await rows.pump(tester);
        final [first, second, _] = rows.list;
        await rows.activate(tester, first, 'qty');
        await tester.enterText(editorField, '7');
        await rows.tap(tester, second);
        expect(first.qty, 7);
        expect(rows.commits, [(1, 'qty', 7)]);
        expect(rows.transactions, 1);
        expect(rows.isAt(second, 'name'), isTrue);
      });

      testWidgets('removing the row being edited writes nothing of it', (
        tester,
      ) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.row);
        await rows.pump(tester);
        final first = rows.list[0];
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'A');
        // The app removes the row (the data is the app's).
        rows.list.remove(first);
        await rows.pump(tester);
        await tester.pump();
        await tester.pump();
        // Its cell shows no editor (lead ruling on st4e, 1).
        expect(editorField, findsNothing);
        expect(rows.commits, isEmpty);
        expect(first.name, 'a');
        expect(rows.app.ends, isEmpty);
        expect(rows.app.isEmpty, isTrue);
      });

      testWidgets('a tap into another row ends the first; validateRow rejects '
          'a row, which the app keeps staged', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.row);
        await rows.pump(
          tester,
          validateRow: (row, values) =>
              values['name'] == 'bad' ? 'Name is bad' : null,
        );
        final [first, second, _] = rows.list;
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'ok');
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await rows.tap(tester, second);
        expect(first.name, 'ok');
        await tester.enterText(editorField, 'bad');
        await submitEditor(tester);
        expect(second.name, 'b');
        expect(rows.app.rowEnds.last.validation?.message, 'Name is bad');
        expect(rows.app.rowErrorOf(2), 'Name is bad');
        expect(rows.app.valueOf(2, 'name'), 'bad');
        rows.app.discardAll();
        expect(rows.app.rowErrorOf(2), isNull);
        expect(rows.app.isEmpty, isTrue);
      });
    });

    group('batch mode', () {
      testWidgets("edits stay staged until the app's save writes them in one "
          'transaction', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.batch);
        await rows.pump(tester);
        final [first, second, _] = rows.list;
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'A');
        await submitEditor(tester);
        await rows.activate(tester, second, 'qty');
        await tester.enterText(editorField, '20');
        await submitEditor(tester);
        expect(rows.app.pending.length, 2);
        expect((first.name, second.qty), ('a', 2));
        // An editor reopened on a pending cell starts from its value.
        await rows.activate(tester, first, 'name');
        expect(editorText(tester), 'A');
        await rows.clear(tester);
        expect(rows.save(), isTrue);
        expect((first.name, second.qty), ('A', 20));
        expect(rows.transactions, 1);
        expect(rows.app.isEmpty, isTrue);
      });

      testWidgets("the app's save keeps the rows its check refuses; its "
          'discard drops them', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.batch);
        final items = rows.list;
        await rows.pump(tester);
        await rows.activate(tester, items[0], 'qty');
        await tester.enterText(editorField, '11');
        await submitEditor(tester);
        await rows.activate(tester, items[1], 'name');
        await tester.enterText(editorField, 'B');
        await submitEditor(tester);
        expect(
          rows.save(
            check: (item, values) =>
                (values['qty'] as int? ?? item.qty) > 10 ? 'Too many' : null,
          ),
          isFalse,
        );
        expect(items[1].name, 'B');
        expect(items[0].qty, 1);
        expect(rows.app.rowErrorOf(1), 'Too many');
        expect(rows.app.pending.keys, [1]);
        rows.app.discardAll();
        expect(rows.app.isEmpty, isTrue);
        expect(rows.app.hasErrors, isFalse);
      });

      testWidgets("an app's save after the open edit ends (Enter) writes its "
          'value', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.batch);
        await rows.pump(tester);
        final [first, second, _] = rows.list;
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'A');
        await submitEditor(tester);
        // The second edit is still in its editor, not staged.
        await rows.activate(tester, second, 'qty');
        await tester.enterText(editorField, '20');
        await tester.pump();
        expect(rows.app.pending.length, 1);
        await submitEditor(tester);
        expect(rows.save(), isTrue);
        await tester.pump();
        expect((first.name, second.qty), ('A', 20));
        expect(rows.transactions, 1);
        expect(rows.app.isEmpty, isTrue);
        expect(rows.isActive, isFalse);
        expect(editorField, findsNothing);
      });

      testWidgets('the end of an edit gives the focus back to the table for '
          "the app's save", (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.batch);
        final items = rows.list;
        await rows.pump(tester, navigation: const MzTableNavigation.cells());
        await rows.activate(tester, items[1], 'name');
        await tester.enterText(editorField, 'B');
        await submitEditor(tester);
        expect(rows.save(), isTrue);
        await tester.pump();
        expect(items[1].name, 'B');
        expect(rows.focusNode.hasPrimaryFocus, isTrue);
        expect(rows.isFocusedAt(items[1], 'name'), isTrue);
      });

      testWidgets('an invalid open editor refuses its end and stages nothing '
          "for the app's save", (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.batch);
        final items = rows.list;
        await rows.pump(tester);
        await rows.activate(tester, items[0], 'name');
        await tester.enterText(editorField, 'A');
        await submitEditor(tester);
        await rows.activate(tester, items[1], 'qty');
        await tester.enterText(editorField, 'x');
        await submitEditor(tester);
        expect(items[0].name, 'a');
        expect(rows.commits, isEmpty);
        expect(rows.app.pending.length, 1);
        expect(rows.isAt(items[1], 'qty'), isTrue);
        expect(editorText(tester), 'x');
        expect(find.text('Not a number'), findsOne);
      });

      testWidgets("an app's discard with the open editor ended by code", (
        tester,
      ) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.batch);
        final items = rows.list;
        await rows.pump(tester);
        await rows.activate(tester, items[0], 'name');
        await tester.enterText(editorField, 'A');
        await submitEditor(tester);
        await rows.activate(tester, items[1], 'name');
        await tester.enterText(editorField, 'B');
        await tester.pump();
        await rows.endByCode(tester);
        rows.app.discardAll();
        await tester.pump();
        await tester.pump();
        expect(rows.app.isEmpty, isTrue);
        expect(rows.isActive, isFalse);
        expect(editorField, findsNothing);
        // Nothing comes back staged afterwards.
        expect(rows.save(), isTrue);
        expect([for (final i in items) i.name], ['a', 'b', 'c']);
      });

      testWidgets("an app's discard drops the error of an invalid open "
          'editor', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.batch);
        final items = rows.list;
        await rows.pump(tester);
        await rows.activate(tester, items[1], 'qty');
        await tester.enterText(editorField, 'x');
        await submitEditor(tester);
        expect(find.text('Not a number'), findsOne);
        await rows.endByCode(tester);
        rows.app.discardAll();
        await tester.pump();
        expect(rows.isActive, isFalse);
        expect(find.text('Not a number'), findsNothing);
        expect(rows.app.hasErrors, isFalse);
      });
    });

    testWidgets('typing on a focused cell starts editing with that text', (
      tester,
    ) async {
      final rows = _S1Rows(_s1Items());
      final items = rows.list;
      await rows.pump(tester, navigation: const MzTableNavigation.cells());
      await rows.tap(tester, items[1]);
      expect(rows.isFocusedAt(items[1], 'name'), isTrue);
      await sendKey(tester, LogicalKeyboardKey.keyX);
      expect(rows.isAt(items[1], 'name'), isTrue);
      expect(editorText(tester), 'x');
      await tester.enterText(editorField, 'xy');
      await submitEditor(tester);
      expect(items[1].name, 'xy');
      // A cell without an editor ignores typing.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
      await tester.pump();
      expect(rows.isActive, isFalse);
    });

    // MzTableController.endEdit, legacy's `cursor.endEdit()`: the open
    // editor commits what was typed in it, as Enter does (an app's "Commit
    // all" follows); a refused value keeps it open and endEdit says false;
    // endEdit(cancel: true) commits nothing.
    group("code ending the edit with the controller's endEdit", () {
      testWidgets('endEdit() writes the text typed in the editor; '
          'endEdit(cancel: true) does not', (tester) async {
        final rows = _S1Rows(_s1Items());
        await rows.pump(tester, navigation: const MzTableNavigation.cells());
        final [first, second, _] = rows.list;
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'kept');
        expect(rows.controller.endEdit(), isTrue);
        await tester.pump();
        await tester.pump();
        expect(first.name, 'kept');
        expect(rows.isActive, isFalse);
        await rows.activate(tester, second, 'name');
        await tester.enterText(editorField, 'dropped');
        expect(rows.controller.endEdit(cancel: true), isTrue);
        await tester.pump();
        await tester.pump();
        expect(second.name, 'b');
        expect(rows.app.ends.where((e) => e.rowKey == 2), isEmpty);
      });

      testWidgets("batch mode: an app's save writes the edit still in its "
          'editor', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.batch);
        await rows.pump(tester);
        final [first, second, _] = rows.list;
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'A');
        await submitEditor(tester);
        // The second edit is still in its editor, not staged.
        await rows.activate(tester, second, 'qty');
        await tester.enterText(editorField, '20');
        await tester.pump();
        expect(rows.app.pending.length, 1);
        expect(rows.controller.endEdit(), isTrue);
        expect(rows.save(), isTrue);
        await tester.pump();
        expect((first.name, second.qty), ('A', 20));
        expect(rows.transactions, 1);
        expect(rows.app.isEmpty, isTrue);
        expect(rows.isActive, isFalse);
        expect(editorField, findsNothing);
      });

      testWidgets("an app's save from a focused editor gives the focus back "
          'to the table', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.batch);
        final items = rows.list;
        await rows.pump(tester, navigation: const MzTableNavigation.cells());
        await rows.activate(tester, items[1], 'name');
        await tester.enterText(editorField, 'B');
        expect(rows.controller.endEdit(), isTrue);
        expect(rows.save(), isTrue);
        await tester.pump();
        expect(items[1].name, 'B');
        expect(rows.focusNode.hasPrimaryFocus, isTrue);
        expect(rows.isFocusedAt(items[1], 'name'), isTrue);
      });

      testWidgets("an app's save keeps an invalid open editor (endEdit says "
          'false) and writes nothing', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.batch);
        final items = rows.list;
        await rows.pump(tester);
        await rows.activate(tester, items[0], 'name');
        await tester.enterText(editorField, 'A');
        await submitEditor(tester);
        await rows.activate(tester, items[1], 'qty');
        await tester.enterText(editorField, 'x');
        await tester.pump();
        // The app saves only once the open edit ends.
        expect(rows.controller.endEdit(), isFalse);
        await tester.pump();
        expect(items[0].name, 'a');
        expect(rows.commits, isEmpty);
        expect(rows.app.pending.length, 1);
        expect(rows.isAt(items[1], 'qty'), isTrue);
        expect(editorText(tester), 'x');
        expect(find.text('Not a number'), findsOne);
      });

      testWidgets('row mode: endEdit() writes the row with the text typed in '
          'its editor', (tester) async {
        final rows = _S1Rows(_s1Items(), mode: MzEditMode.row);
        await rows.pump(tester, navigation: const MzTableNavigation.cells());
        final first = rows.list[0];
        await rows.activate(tester, first, 'name');
        await tester.enterText(editorField, 'A');
        await _s1Tab(tester);
        await tester.enterText(editorField, '7');
        expect(rows.controller.endEdit(), isTrue);
        await tester.pump();
        await tester.pump();
        expect(rows.isActive, isFalse);
        expect((first.name, first.qty), ('A', 7));
        expect(rows.transactions, 1);
      });
    });
  });
  group('mz_table_editing_mode_switch_test', () {
    for (final next in _S2Focus.values) {
      testWidgets('a row edit through batch mode, ended there, then row mode '
          'with focus mode ${next.name}: the staged value waits for '
          'commitAll', (tester) async {
        final h = await _s2Pump(tester, edit: MzEditMode.row);
        final [first, _, _] = h.items;
        await _s2Activate(tester, h, 0);
        await tester.enterText(find.byType(EditableText), 'A');
        // Batch mode while the row edit is open; the edit ends there.
        await _s2Settle(
          tester,
          () => h.rebuild(MzEditMode.batch, _S2Focus.cell),
        );
        expect(tester.takeException(), isNull);
        await submitEditor(tester);
        expect(h.app.valueOf(1, 'name'), 'A');
        // Back to row mode, with another focus mode or the same.
        await _s2Settle(tester, () => h.rebuild(MzEditMode.row, next));
        expect(tester.takeException(), isNull);
        expect(h.writes, isEmpty);
        expect(h.told, isEmpty);
        expect(h.app.valueOf(1, 'name'), 'A');
        // A row edit elsewhere, ended by leaving it: the first row's staged
        // value is still not written.
        await _s2Activate(tester, h, 1);
        await tester.enterText(find.byType(EditableText), 'B');
        await submitEditor(tester);
        expect(h.writes, ['2 name B']);
        expect(first.name, 'a');
        expect(h.app.valueOf(1, 'name'), 'A');
        expect(h.app.commitAll(), isTrue);
        expect(h.writes, ['2 name B', '1 name A']);
        expect(h.told, isEmpty);
      });
    }

    testWidgets('a row edit with a staged value, then cell mode: nothing is '
        'written as the table builds; the value waits for commitAll', (
      tester,
    ) async {
      final h = await _s2Pump(tester, edit: MzEditMode.row);
      final [first, _, _] = h.items;
      await _s2Activate(tester, h, 0);
      await tester.enterText(find.byType(EditableText), 'A');
      await sendKey(tester, LogicalKeyboardKey.tab);
      expect(
        cellOf(h.controller.cursor.value),
        const MzCellPosition(row: 0, rowKey: 1, column: 'qty', active: true),
      );
      expect(h.app.valueOf(1, 'name'), 'A');
      await _s2Settle(tester, () => h.rebuild(MzEditMode.cell, _S2Focus.row));
      expect(tester.takeException(), isNull);
      expect(h.writes, isEmpty);
      expect(h.told, isEmpty);
      // The open cell edits on in cell mode: its value is written as it ends.
      await tester.enterText(find.byType(EditableText), '7');
      await submitEditor(tester);
      expect(h.writes, ['1 qty 7']);
      await _s2Activate(tester, h, 1);
      expect(first.name, 'a');
      expect(h.app.valueOf(1, 'name'), 'A');
      expect(h.app.commitAll(), isTrue);
      expect(first.name, 'A');
      expect(h.told, isEmpty);
    });

    testWidgets('batch mode with a cell active, then row mode: that row edit '
        'opens, and leaving it reports the row', (tester) async {
      final h = await _s2Pump(tester, edit: MzEditMode.batch);
      await _s2Activate(tester, h, 0);
      await _s2Settle(tester, () => h.rebuild(MzEditMode.row, _S2Focus.cell));
      await tester.enterText(find.byType(EditableText), 'A');
      await sendKey(tester, LogicalKeyboardKey.tab);
      // Staged in the row edit, not written yet.
      expect(h.writes, isEmpty);
      // The user leaves the row (a tap on the next one): its edit ends.
      await tester.tapAt(tester.getTopLeft(dataRow(1)) + const Offset(40, 10));
      await tester.pumpAndSettle();
      expect(h.writes, ['1 name A']);
      expect(h.app.isEmpty, isTrue);
      expect(h.told, isEmpty);
    });
  });
  group('mz_table_editing_rows_test', () {
    group('rowEditors', () {
      late MzTableController controller;
      late EditApp app;

      setUp(() {
        controller = MzTableController();
        app = EditApp(mode: MzEditMode.row);
      });
      tearDown(() {
        controller.dispose();
        app.dispose();
      });

      /// The rows' ends the user made, not cancelled: (row, values).
      List<(Object?, Map<Object, Object?>)> rowsEdited() => [
        for (final end in app.rowEnds)
          if (!end.cancelled) (end.rowKey, end.values),
      ];

      bool isAt(int row, Object column) =>
          controller.cursor.value?.rowKey == row &&
          controller.cursor.value?.column == column;

      // 'a' and 'b' edit, 'n' has no editor.
      final columns = <MzColumnNode>[
        for (final id in ['a', 'n', 'b'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(editColumnWidth),
            text: (row) => '$id$row',
            editor: id == 'n' ? null : textEditor,
          ),
      ];

      Widget table({
        MzRowEditors rowEditors = MzRowEditors.all,
        MzRowValidator? validateRow,
        MzTableNavigation? navigation,
      }) => app.listen(
        () => MzTable.builder(
          rowCount: 5,
          rowKey: (row) => row,
          columns: columns,
          itemExtent: editRowHeight,
          controller: controller,
          navigation: navigation ?? _s3KeysOff,
          editing: MzTableEditing(
            mode: MzEditMode.row,
            rowEditors: rowEditors,
            validateRow: validateRow,
            onEdit: app.onEdit,
            pending: app.pending,
            errors: app.errors,
          ),
        ),
      );

      testWidgets('all: activating a cell mounts every editor of the row and '
          'focuses the active one', (tester) async {
        await pumpTable(tester, table());
        controller.cursor.value = _s3At(1, 'a');
        await _s3Settle(tester);
        expect(find.byType(EditableText), findsNWidgets(2));
        expect(_s3Field('a1'), findsOneWidget);
        expect(_s3Field('b1'), findsOneWidget);
        expect(_s3FocusedField(tester).controller.text, 'a1');
        // Other rows keep painting.
        expect(_s3Field('a2'), findsNothing);
      });

      testWidgets('the default mounts only the active editor', (tester) async {
        await pumpTable(tester, table(rowEditors: MzRowEditors.active));
        controller.cursor.value = _s3At(1, 'a');
        await _s3Settle(tester);
        expect(find.byType(EditableText), findsOneWidget);
      });

      testWidgets('Tab moves between the mounted editors and Enter reports '
          'the row as one', (tester) async {
        await pumpTable(tester, table());
        controller.cursor.value = _s3At(1, 'a');
        await _s3Settle(tester);
        await tester.enterText(_s3Field('a1'), 'A');
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await _s3Settle(tester);
        expect(isAt(1, 'b'), isTrue);
        expect(_s3FocusedField(tester).controller.text, 'b1');
        // The first editor stayed mounted with its text; the value pends.
        expect(_s3Field('A'), findsOneWidget);
        expect(app.valueOf(1, 'a'), 'A');
        await tester.enterText(_s3Field('b1'), 'B');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await _s3Settle(tester);
        expect(isAt(1, 'a'), isTrue);
        expect(app.valueOf(1, 'b'), 'B');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await _s3Settle(tester);
        expect(rowsEdited().single.$1, 1);
        expect(rowsEdited().single.$2, {'a': 'A', 'b': 'B'});
        expect(controller.cursor.value?.active ?? false, isFalse);
        expect(find.byType(EditableText), findsNothing);
      });

      testWidgets('a tap on another editor of the row moves the active cell '
          'without ending the row edit', (tester) async {
        await pumpTable(tester, table());
        controller.cursor.value = _s3At(1, 'a');
        await _s3Settle(tester);
        await tester.enterText(_s3Field('a1'), 'A');
        await tester.tap(_s3Field('b1'));
        await _s3Settle(tester);
        expect(isAt(1, 'b'), isTrue);
        expect(_s3FocusedField(tester).controller.text, 'b1');
        expect(app.valueOf(1, 'a'), 'A');
        expect(app.rowEnds, isEmpty);
        expect(find.byType(EditableText), findsNWidgets(2));
      });

      testWidgets('Escape cancels the whole row', (tester) async {
        await pumpTable(tester, table());
        controller.cursor.value = _s3At(1, 'a');
        await _s3Settle(tester);
        await tester.enterText(_s3Field('a1'), 'A');
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await _s3Settle(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await _s3Settle(tester);
        expect(controller.cursor.value?.active ?? false, isFalse);
        expect(app.rowEnds.single.cancelled, isTrue);
        expect(app.isEmpty, isTrue);
        expect(rowsEdited(), isEmpty);
        expect(find.byType(EditableText), findsNothing);
      });

      testWidgets('validateRow rejects the row, which the app keeps staged', (
        tester,
      ) async {
        await pumpTable(
          tester,
          table(
            validateRow: (row, values) =>
                values['b'] == '' ? 'B is empty' : null,
          ),
        );
        controller.cursor.value = _s3At(1, 'b');
        await _s3Settle(tester);
        await tester.enterText(_s3Field('b1'), '');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await _s3Settle(tester);
        expect(app.rowEnds.single.validation?.message, 'B is empty');
        expect(app.rowErrorOf(1), 'B is empty');
        expect(app.valueOf(1, 'b'), '');
      });

      testWidgets('a tap into another row reports the first', (tester) async {
        await pumpTable(tester, table());
        controller.cursor.value = _s3At(1, 'a');
        await _s3Settle(tester);
        await tester.enterText(_s3Field('a1'), 'ok');
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await _s3Settle(tester);
        await tapCell(tester, 2, 'b');
        await _s3Settle(tester);
        expect(rowsEdited().single.$1, 1);
        expect(rowsEdited().single.$2, {'a': 'ok'});
        // The second row's editors replace the first's.
        expect(_s3Field('a2'), findsOneWidget);
        expect(_s3Field('ok'), findsNothing);
        expect(_s3FocusedField(tester).controller.text, 'b2');
      });

      testWidgets('with cell navigation, Enter reports the row and the focus '
          'returns to the table', (tester) async {
        await pumpTable(
          tester,
          table(navigation: const MzTableNavigation.cells()),
        );
        controller.cursor.value = _s3At(1, 'a');
        await _s3Settle(tester);
        await tester.enterText(_s3Field('a1'), 'A');
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await _s3Settle(tester);
        expect(isAt(1, 'b'), isTrue);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await _s3Settle(tester);
        expect(rowsEdited().single.$2, {'a': 'A'});
        expect(controller.cursor.value?.active ?? false, isFalse);
        expect(isAt(1, 'b'), isTrue);
        expect(find.byType(EditableText), findsNothing);
      });

      test('all needs the row mode', () {
        expect(
          () => MzTableEditing(rowEditors: MzRowEditors.all),
          throwsAssertionError,
        );
      });
    });

    group('the look of a row edit', () {
      late MzTableController controller;
      late Map<int, Set<MzTableState>> states;
      late EditApp app;

      setUp(() {
        controller = MzTableController();
        states = {};
        app = EditApp();
      });
      tearDown(() {
        controller.dispose();
        app.dispose();
      });

      const editingColor = Color(0xFF0000FF);
      const dirty = Color(0xFF00FF00);
      final columns = <MzColumnNode>[
        for (final id in ['a', 'b'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(editColumnWidth),
            text: (row) => '$id$row',
            editor: textEditor,
          ),
      ];

      const highlightColor = Color(0xFFFF00FF);

      Widget table({MzEditMode mode = MzEditMode.row, int? highlighted}) =>
          MzTableTheme.merge(
            data: const MzTableThemeData(
              rowDecoration: WidgetStateMapper({
                MzTableState.editing: MzRowDecoration(color: editingColor),
                MzTableState.highlighted: MzRowDecoration(
                  color: highlightColor,
                ),
              }),
              cellTheme: MzTableCellThemeData(
                color: WidgetStateMapper({MzTableState.dirty: dirty}),
              ),
            ),
            child: app.listen(
              () => MzTable.builder(
                rowCount: 5,
                rowKey: (row) => row,
                columns: columns,
                itemExtent: editRowHeight,
                controller: controller,
                editing: MzTableEditing(
                  mode: app.mode = mode,
                  onEdit: app.onEdit,
                  pending: app.pending,
                ),
                style: MzTableStyle(
                  row: (row) => MzRowStyle(
                    highlighted: row == highlighted,
                    textStyle: WidgetStateProperty.resolveWith((rowStates) {
                      states[row] = (rowStates as MzTableStates).tableStates;
                      return null;
                    }),
                  ),
                ),
              ),
            ),
          );

      RenderBox rowBox(WidgetTester tester, int row) =>
          tester.renderObject<RenderBox>(dataRow(row));

      testWidgets('the row an edit is open in has the editing state and '
          'look until the edit ends', (tester) async {
        await pumpTable(tester, table());
        expect(states[1], isNot(contains(MzTableState.editing)));
        expect(rowBox(tester, 1), isNot(paints..rect(color: editingColor)));
        controller.cursor.value = _s3At(1, 'a');
        await _s3Settle(tester);
        expect(states[1], contains(MzTableState.editing));
        expect(states[2], isNot(contains(MzTableState.editing)));
        // (Its paint is read once no editor shows: a recorded paint of a row
        // with a mounted editor keeps the editor's layers alive.)
        // Tab stays in the row: still its edit.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await _s3Settle(tester);
        expect(states[1], contains(MzTableState.editing));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await _s3Settle(tester);
        expect(controller.cursor.value?.active ?? false, isFalse);
        expect(states[1], isNot(contains(MzTableState.editing)));
        expect(rowBox(tester, 1), isNot(paints..rect(color: editingColor)));
      });

      // The table's own states (editing, highlighted) paint their theme
      // layers as the widget states do.
      testWidgets('a highlighted row paints the theme layer of its state', (
        tester,
      ) async {
        await pumpTable(tester, table(highlighted: 3));
        expect(states[3], contains(MzTableState.highlighted));
        expect(rowBox(tester, 3), paints..rect(color: highlightColor));
        expect(rowBox(tester, 2), isNot(paints..rect(color: highlightColor)));
      });

      testWidgets('a cell edit has no editing row', (tester) async {
        await pumpTable(tester, table(mode: MzEditMode.cell));
        controller.cursor.value = _s3At(1, 'a');
        await _s3Settle(tester);
        expect(states[1], isNot(contains(MzTableState.editing)));
      });

      testWidgets('a staged value paints with the dirty colour', (
        tester,
      ) async {
        await pumpTable(tester, table(mode: MzEditMode.batch));
        expect(rowBox(tester, 2), isNot(paints..rect(color: dirty)));
        expect(renderRow(tester, dataRow(2)).debugCellTexts['b'], 'b2');
        // The app stages a value and hands it back.
        app.stage(2, 'b', 'x');
        await _s3Settle(tester);
        expect(renderRow(tester, dataRow(2)).debugCellTexts['b'], 'x');
        expect(rowBox(tester, 2), paints..rect(color: dirty));
      });
    });

    // The table keeps and checks no results again (rechecks were the
    // table's, MzRecheck): an edit's result comes with its end
    // (MzCellEditEnd.validation), the app keeps it and hands it back
    // (MzTableEditing.errors), and checks its own data when it changes.
    group("results are the app's, by row key", () {
      late MzTableController controller;
      late List<_S3Line> lines;
      late EditApp app;

      setUp(() {
        _s3Checks = 0;
        controller = MzTableController();
        lines = [const _S3Line(1, 7), const _S3Line(2, 8), const _S3Line(3, 9)];
        app = EditApp();
      });
      tearDown(() {
        controller.dispose();
        app.dispose();
      });

      /// The app writes each edit as a new line.
      void write(MzCellEditEnd edit) => lines = [
        for (final l in lines)
          if (l.id == edit.rowKey) _S3Line(l.id, edit.value! as int) else l,
      ];

      Widget table({MzColumn? qty, MzRowValidator? validateRow}) => app.listen(
        () => MzTable.builder(
          rowCount: lines.length,
          rowKey: (i) => lines[i].id,
          columns: [qty ?? _s3Qty(() => lines)],
          itemExtent: editRowHeight,
          controller: controller,
          editing: MzTableEditing(
            validateRow: validateRow,
            onEdit: onCommit(write, also: app.onEdit),
            errors: app.errors,
          ),
        ),
      );

      Future<void> enter(WidgetTester tester, int index, String text) async {
        controller.cursor.value = MzCellPosition(
          row: index,
          rowKey: lines[index].id,
          column: 'qty',
          active: true,
        );
        await _s3Settle(tester);
        await tester.enterText(find.byType(EditableText), text);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await _s3Settle(tester);
      }

      MzValidation? validationOf(Object id) => app.errors[id]?['qty'];

      testWidgets('a warning lets the edit through and comes with its end', (
        tester,
      ) async {
        await pumpTable(tester, table());
        await enter(tester, 0, '150');
        expect(lines[0].qty, 150);
        expect(
          app.ends.last.validation,
          const MzValidation.warning('Over 100 (150)'),
        );
        expect(app.hasErrors, isFalse);
        expect(validationOf(1), const MzValidation.warning('Over 100 (150)'));
      });

      testWidgets('new rows run no validator, with or without results', (
        tester,
      ) async {
        await pumpTable(tester, table());
        lines = [lines[0], const _S3Line(2, 300), lines[2]];
        await pumpTable(tester, table());
        expect(_s3Checks, 0);
        app.setValidation(
          1,
          'qty',
          const MzValidation.warning('Over 100 (150)'),
        );
        lines = [const _S3Line(1, 120), lines[1], const _S3Line(3, 10)];
        await pumpTable(tester, table());
        expect(_s3Checks, 0);
        // The app's result stays until the app changes it.
        expect(validationOf(1), const MzValidation.warning('Over 100 (150)'));
      });

      testWidgets('a refused value stays in its editor through new rows, '
          'checked again by nobody', (tester) async {
        await pumpTable(tester, table());
        await enter(tester, 0, 'x');
        expect(find.text('Not a number'), findsOne);
        _s3Checks = 0;
        lines = [const _S3Line(1, 8), ...lines.skip(1)];
        await pumpTable(tester, table());
        expect(_s3Checks, 0);
        expect(find.text('Not a number'), findsOne);
        expect(app.ends, isEmpty);
      });

      testWidgets("a row warning from validateRow comes with the cell's end", (
        tester,
      ) async {
        var rowChecks = 0;
        Object? large(int row, Map<Object, Object?> values) {
          rowChecks++;
          return (values['qty']! as int) > 50
              ? const MzValidation.warning('Large order')
              : null;
        }

        Widget build() =>
            table(qty: _s3Qty(() => lines, validate: null), validateRow: large);
        await pumpTable(tester, build());
        await enter(tester, 0, '60');
        await pumpTable(tester, build());
        expect(lines[0].qty, 60);
        expect(rowChecks, 1);
        expect(validationOf(1), const MzValidation.warning('Large order'));
        // New rows check nothing again.
        lines = [const _S3Line(1, 10), ...lines.skip(1)];
        await pumpTable(tester, build());
        expect(rowChecks, 1);
      });

      testWidgets('new rows tell nobody as the table builds: a widget outside '
          "the table reads the app's results as it builds", (tester) async {
        late StateSetter setLines;
        tester.view
          ..physicalSize = const Size(600, 400)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  app.listen(() => Text('notes: ${app.errors.isNotEmpty}')),
                  Expanded(
                    child: StatefulBuilder(
                      builder: (context, setState) {
                        setLines = setState;
                        return table();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        app.setValidation(
          1,
          'qty',
          const MzValidation.warning('Over 100 (150)'),
        );
        await tester.pump();
        expect(find.text('notes: true'), findsOneWidget);
        setLines(() => lines = [const _S3Line(1, 9), ...lines.skip(1)]);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(app.events, isEmpty);
        expect(_s3Checks, 0);
      });

      testWidgets("Escape keeps the cell's warning the app has", (
        tester,
      ) async {
        await pumpTable(tester, table());
        await enter(tester, 0, '150');
        await pumpTable(tester, table());
        controller.cursor.value = MzCellPosition(
          row: 0,
          rowKey: lines[0].id,
          column: 'qty',
          active: true,
        );
        await _s3Settle(tester);
        await tester.enterText(find.byType(EditableText), 'x');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await _s3Settle(tester);
        expect(find.text('Not a number'), findsOne);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await _s3Settle(tester);
        expect(find.text('Not a number'), findsNothing);
        expect(validationOf(1), const MzValidation.warning('Over 100 (150)'));
      });
    });
  });
  group('mz_table_editing_row_reports_test', () {
    testWidgets('a paste is reported as itself, not as row edits', (
      tester,
    ) async {
      _s4Clipboard(tester, 'x\ny');
      final h = _S4Harness();
      await h.pump(tester);
      await tapCell(tester, 0, 'name');
      await _s4Ctrl(tester, LogicalKeyboardKey.keyV);
      expect(h.pastes.single.values, [
        ['x'],
        ['y'],
      ]);
      expect(h.app.events, isEmpty);
    });

    testWidgets('a row validateRow refuses is reported with its error and '
        'stays staged by the app', (tester) async {
      final h = _S4Harness();
      await h.pump(tester, rowRefuses: true);
      await tapCell(tester, 1, 'name');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await tester.enterText(find.byType(EditableText), 'y');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(h.cellEdits, ['2=y']);
      expect(h.rowEdits, ['2:name=y']);
      expect(h.app.rowEnds.single.validation!.message, 'No');
      expect(h.app.pending[2], {'name': 'y'});
      expect(h.app.rowErrorOf(2), 'No');
      expect(h.items[1].name, 'b');
    });

    for (final key in [
      LogicalKeyboardKey.delete,
      LogicalKeyboardKey.backspace,
    ]) {
      testWidgets('${key.keyLabel} clearing a range is reported as itself', (
        tester,
      ) async {
        final h = _S4Harness();
        await h.pump(tester);
        await tapCell(tester, 0, 'name');
        h.controller.range
          ..startRange(0, 'name')
          ..extendRange(1, 'name');
        await tester.pump();
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(h.clears.single.ranges, const [
          MzCellRange(0, 'name', 1, 'name'),
        ]);
        expect(h.app.events, isEmpty);
      });
    }

    testWidgets('Space on a checkbox cell outside an open row edit reports '
        'its row', (tester) async {
      final h = _S4Harness();
      await h.pump(tester);
      await tapCell(tester, 1, 'name');
      await sendKey(tester, LogicalKeyboardKey.arrowRight);
      expect(h.controller.cursor.value?.column, 'done');
      await sendKey(tester, LogicalKeyboardKey.space);
      expect(h.rowEdits, ['2:done=true']);
      expect(h.cellEdits, ['2=true']);
      expect(h.app.isEmpty, isTrue);
      expect(h.items[1].done, isTrue);
    });

    testWidgets(
      'in MzEditMode.row Enter on checkbox commits the row while Space toggles',
      (tester) async {
        final (rows, controller) = await _pump(tester, checkbox: true);
        final first = rows.list[0];
        _activate(controller, 0, first.id, 'qty');
        await _settle(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await _settle(tester);
        expect(_isAt(controller, first.id, 'done'), isTrue);
        expect(_active(controller), isTrue);

        // Space toggles the checkbox and keeps the row edit open.
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await _settle(tester);
        expect(_active(controller), isTrue);
        expect(rows.app.valueOf(first.id, 'done'), isTrue);
        expect(rows.app.rowEnds, isEmpty);

        // Enter commits the row edit.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await _settle(tester);
        expect(_active(controller), isFalse);
        expect(rows.app.rowEnds, hasLength(1));
        expect(rows.app.rowEnds.single.reason, MzCellEditEndReason.enter);
        expect(rows.app.rowEnds.single.values['done'], isTrue);
      },
    );

    testWidgets(
      'single-clicking a visible non-active checkbox in MzEditMode.row + '
      'MzRowEditors.all activates and toggles it in one click',
      (tester) async {
        final (rows, controller) = await _pump(tester, checkbox: true);
        final first = rows.list[0];
        _activate(controller, 0, first.id, 'name');
        await _settle(tester);
        expect(_isAt(controller, first.id, 'name'), isTrue);
        expect(first.done, isFalse);

        // Single click on the visible non-active checkbox cell.
        await tester.tapAt(cellCenterOf(tester, 0, 'done'));
        await _settle(tester);
        expect(_isAt(controller, first.id, 'done'), isTrue);
        expect(_active(controller), isTrue);
        expect(rows.app.valueOf(first.id, 'done'), isTrue);
        expect(rows.app.rowEnds, isEmpty);
      },
    );

    for (final (row, column) in [(0, 'name'), (1, 'done')]) {
      testWidgets('a press on a shown checkbox toggles no other cell, when the '
          'app opens $column of row $row as it hears of the press', (
        tester,
      ) async {
        final (rows, controller) = await _pump(
          tester,
          checkbox: true,
          onRange: (controller) => _activate(controller, row, row + 1, column),
        );
        _activate(controller, 0, 1, 'qty');
        await _settle(tester);
        await tester.tapAt(cellCenterOf(tester, 0, 'done'));
        await _settle(tester);
        expect(_isAt(controller, row + 1, column), isTrue);
        expect(rows.app.ends.map((end) => end.columnId), ['qty']);
        expect(rows.app.pending, isEmpty);
      });
    }

    testWidgets(
      'clicking an external Discard button calling endEdit(cancel: true) '
      'cancels cleanly without committing on PointerDown',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final rows = _EditingRows(_items());
        addTearDown(rows.app.dispose);
        var discards = 0;
        await pumpTable(
          tester,
          rows.app.listen(
            () => Column(
              children: [
                Row(
                  children: [
                    TextButton(
                      onPressed: () {
                        discards++;
                        controller.endEdit(cancel: true);
                      },
                      child: const Text('Discard all'),
                    ),
                    const SizedBox(
                      width: 120,
                      height: 32,
                      child: Text('Blank'),
                    ),
                  ],
                ),
                Expanded(
                  child: MzTable.builder(
                    rowCount: rows.list.length,
                    rowKey: (row) => rows.list[row].id,
                    indexOfRowKey: (key) =>
                        rows.list.indexWhere((i) => i.id == key),
                    columns: rows.columns(choice: true, checkbox: true),
                    itemExtent: editRowHeight,
                    controller: controller,
                    editing: MzTableEditing(
                      mode: MzEditMode.row,
                      rowEditors: MzRowEditors.all,
                      onEdit: rows.app.onEdit,
                      pending: rows.app.pending,
                      errors: rows.app.errors,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        final first = rows.list[0];

        // 1. Open text editor, type new value, then click Discard all.
        _activate(controller, 0, first.id, 'name');
        await _settle(tester);
        await tester.enterText(_field('a'), 'CHANGED');
        await tester.pump();
        await tester.tap(find.text('Discard all'));
        await _settle(tester);
        expect(discards, 1);
        expect(_active(controller), isFalse);
        expect(rows.app.ends, isEmpty);
        expect(rows.app.rowEnds, isEmpty);
        expect(first.name, 'a');

        // 2. Open checkbox editor, then click Discard all.
        _activate(controller, 0, first.id, 'done');
        await _settle(tester);
        await tester.tap(find.text('Discard all'));
        await _settle(tester);
        expect(discards, 2);
        expect(_active(controller), isFalse);
        expect(rows.app.ends, isEmpty);
        expect(rows.app.rowEnds, isEmpty);

        // 3. Open text editor, type new value, then click Blank (not Discard):
        // commits on pointer up as normal.
        _activate(controller, 0, first.id, 'name');
        await _settle(tester);
        await tester.enterText(_field('a'), 'KEPT');
        await tester.pump();
        await tester.tap(find.text('Blank'));
        await _settle(tester);
        expect(_active(controller), isFalse);
        expect(rows.app.rowEnds, hasLength(1));
        expect(first.name, 'KEPT');
      },
    );

    testWidgets(
      'MzRowEditors.all skips cells disabled by MzColumn.enabledOf and '
      'mounts/unmounts editors live when enabledOf toggles',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        var bEnabled = false;
        var cEnabled = false;
        late StateSetter rebuild;

        // Reused column instances so toggling enabledOf exercises
        // RenderMzTableRow.readCells() without rebuilding the column plan.
        final columns = <MzColumnNode>[
          MzColumn(
            id: 'a',
            width: const MzColumnWidth.fixed(100),
            text: (row) => 'a$row',
            value: (row) => 'a$row',
            editor: textEditor,
          ),
          MzColumn(
            id: 'b',
            width: const MzColumnWidth.fixed(100),
            text: (row) => 'b$row',
            value: (row) => 'b$row',
            enabledOf: (row) => row != 0 || bEnabled,
            editor: textEditor,
          ),
          MzColumn(
            id: 'c',
            width: const MzColumnWidth.fixed(100),
            value: (row) => 'c$row',
            cellBuilder: (_, cell) => Text('wc${cell.row}'),
            enabledOf: (row) => row != 0 || cEnabled,
            editor: textEditor,
          ),
        ];

        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 2,
                rowKey: (row) => row + 1,
                indexOfRowKey: (key) => (key as int) - 1,
                columns: columns,
                itemExtent: editRowHeight,
                controller: controller,
                navigation: _keysOff,
                editing: MzTableEditing(
                  mode: MzEditMode.row,
                  rowEditors: MzRowEditors.all,
                  onEdit: (_) {},
                ),
              );
            },
          ),
        );

        // Open row edit on row 0 column 'a': disabled columns 'b' (painted)
        // and 'c' (widget) must NOT mount editors.
        _activate(controller, 0, 1, 'a');
        await _settle(tester);
        expect(_field('a0'), findsOneWidget);
        expect(_field('b0'), findsNothing);
        expect(_field('c0'), findsNothing);
        expect(find.byType(EditableText), findsOneWidget);
        expect(find.text('wc0'), findsOneWidget);
        expect(renderRow(tester, dataRow(0)).debugCellTexts['b'], 'b0');

        // Enable 'b' and 'c' live while row editors are open -> both mount.
        rebuild(() {
          bEnabled = true;
          cEnabled = true;
        });
        await _settle(tester);
        expect(_field('a0'), findsOneWidget);
        expect(_field('b0'), findsOneWidget);
        expect(_field('c0'), findsOneWidget);
        expect(find.byType(EditableText), findsNWidgets(3));
        expect(find.text('wc0'), findsNothing);

        // Disable 'b' and 'c' live -> both unmount cleanly back to painted and
        // widget cells while 'a' stays open.
        rebuild(() {
          bEnabled = false;
          cEnabled = false;
        });
        await _settle(tester);
        expect(_field('a0'), findsOneWidget);
        expect(_field('b0'), findsNothing);
        expect(_field('c0'), findsNothing);
        expect(find.byType(EditableText), findsOneWidget);
        expect(find.text('wc0'), findsOneWidget);
        expect(renderRow(tester, dataRow(0)).debugCellTexts['b'], 'b0');

        // Row 1 has all columns enabled -> mounts all 3 editors.
        _activate(controller, 1, 2, 'a');
        await _settle(tester);
        expect(_field('a1'), findsOneWidget);
        expect(_field('b1'), findsOneWidget);
        expect(_field('c1'), findsOneWidget);
        expect(find.byType(EditableText), findsNWidgets(3));
      },
    );
  });
}
