// The ways into an open cell and out of it, for the tests of what an edit
// leaves in a cell: a page with a text field above a table of one typed
// column 'x' between two text columns 'p' and 'z', the app that writes what
// the table reports, and each route as the user takes it.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';

import 'edit_harness.dart';

/// Makes column 'x' over the stored values [read] gives.
typedef EditColumn = MzColumn Function(Object? Function(int row) read);

/// A kind of column 'x', with a stored value its text does not fully say.
class EditKind {
  const EditKind(this.name, this.stored, this.column, {this.other});

  final String name;
  final Object? stored;
  final EditColumn column;

  /// What the user makes of the cell instead: the text typed, or the option
  /// picked, and the value the cell then holds. Null for a checkbox.
  final (String, Object?)? other;

  bool get isChoice => name.startsWith('choice');
  bool get isCheckbox => name.startsWith('checkbox');
  bool get isText => !isChoice && !isCheckbox;
}

MzColumn typedColumn(MzColumnType type) => MzColumn(
  id: 'x',
  title: 'X',
  type: type,
  width: const MzColumnWidth.fixed(150),
);

MzColumn _textual(
  String Function(int row) text, {
  Object? Function(int row)? value,
  Object? Function(String text)? parse,
}) => MzColumn(
  id: 'x',
  title: 'X',
  width: const MzColumnWidth.fixed(150),
  value: value,
  text: text,
  parse: parse,
  editor: textEditor,
);

MzColumn dateColumn(Object? Function(int row) read) => typedColumn(
  MzColumnType.date(value: (r) => read(r) as DateTime?, editable: true),
);

MzColumn checkboxColumn(Object? Function(int row) read) => typedColumn(
  MzColumnType.boolean(value: (r) => read(r) as bool?, editable: true),
);

EditColumn _number({
  int? decimals,
  String Function(num)? format,
  num? Function(String)? parse,
}) =>
    (read) => typedColumn(
      MzColumnType.number(
        value: (r) => read(r) as num?,
        decimals: decimals,
        format: format,
        parse: parse,
        editable: true,
      ),
    );

EditColumn _choice<V>(List<V> options, {String Function(V)? labelOf}) =>
    (read) => typedColumn(
      MzColumnType.choice<V>(
        value: (r) => read(r) as V?,
        options: options,
        labelOf: labelOf,
        editable: true,
      ),
    );

DateTime _shortDate(String text) {
  final [month, day, year] = text.split('/').map(int.parse).toList();
  return DateTime(2000 + year, month, day);
}

final editKinds = <EditKind>[
  EditKind(
    'text with spaces',
    '  Ann  ',
    (read) => _textual((r) => '${read(r) ?? ''}'),
    other: ('Bob', 'Bob'),
  ),
  EditKind(
    'value shown trimmed',
    '  Ann  ',
    (read) => _textual((r) => '${read(r) ?? ''}'.trim(), value: read),
    other: ('Bob', 'Bob'),
  ),
  EditKind(
    'null shown as a dash',
    null,
    (read) => _textual((r) => '${read(r) ?? '-'}', value: read),
    other: ('Bob', 'Bob'),
  ),
  EditKind(
    'int without a parser',
    7,
    (read) => _textual((r) => '${read(r)}', value: read),
    other: ('8', '8'),
  ),
  EditKind(
    'text a parser normalises',
    'e\u0301',
    (read) => _textual(
      (r) => '${read(r)}',
      value: read,
      parse: (s) => s.replaceAll('e\u0301', '\u00e9'),
    ),
    other: ('be\u0301', 'b\u00e9'),
  ),
  EditKind(
    'number with 2 decimals',
    1 / 3,
    _number(decimals: 2),
    other: ('1.5', 1.5),
  ),
  EditKind(
    'number rounded by its format',
    1234.5678,
    _number(
      format: (n) => '\$${n.toStringAsFixed(1)}',
      parse: (s) => num.parse(s.replaceAll(r'$', '')),
    ),
    other: (r'$12.5', 12.5),
  ),
  EditKind('number NaN', double.nan, _number(), other: ('5', 5)),
  EditKind('number -0.0', -0.0, _number(), other: ('5', 5)),
  EditKind(
    'date with a local time',
    DateTime(2026, 3, 4, 15, 30, 12, 345, 678),
    dateColumn,
    other: ('2027-01-02', DateTime(2027, 1, 2, 15, 30, 12, 345, 678)),
  ),
  EditKind(
    'date in UTC',
    DateTime.utc(2026, 3, 4, 23, 59, 59, 999),
    dateColumn,
    other: ('2027-01-02', DateTime.utc(2027, 1, 2, 23, 59, 59, 999)),
  ),
  EditKind(
    'date null',
    null,
    dateColumn,
    other: ('2027-01-02', DateTime(2027, 1, 2)),
  ),
  EditKind(
    'date with a two digit year',
    DateTime(1926, 3, 4, 5, 6),
    (read) => typedColumn(
      MzColumnType.date(
        value: (r) => read(r) as DateTime?,
        format: (d) => '${d.month}/${d.day}/${d.year % 100}',
        parse: _shortDate,
        formatInEditor: true,
        editable: true,
      ),
    ),
    other: ('1/2/27', DateTime(2027, 1, 2, 5, 6)),
  ),
  EditKind(
    'date shown as a month',
    DateTime(2026, 3, 2, 10, 30),
    (read) => typedColumn(
      MzColumnType.date(
        value: (r) => read(r) as DateTime?,
        format: (d) => '${d.year}-${d.month}',
        parse: (text) {
          final [year, month] = text.split('-').map(int.parse).toList();
          return DateTime(year, month);
        },
        formatInEditor: true,
        editable: true,
      ),
    ),
    other: ('2026-5', DateTime(2026, 5, 1, 10, 30)),
  ),
  EditKind(
    'duration in minutes',
    const Duration(hours: 1, minutes: 2, seconds: 3),
    (read) => typedColumn(
      MzColumnType(
        value: read,
        format: (v) => '${(v! as Duration).inMinutes}',
        parse: (s) => Duration(minutes: int.parse(s)),
        editor: textEditor,
      ),
    ),
    other: ('5', const Duration(minutes: 5)),
  ),
  EditKind(
    'choice with equal labels',
    2,
    _choice<int>(const [1, 2, 3], labelOf: (i) => i == 3 ? 'Ann' : 'John'),
    other: ('Ann', 3),
  ),
  EditKind(
    'choice outside its options',
    'archived',
    _choice<String>(const ['open', 'closed']),
    other: ('closed', 'closed'),
  ),
  EditKind(
    'choice equal to the label of another',
    'open',
    _choice<String>(
      const ['o', 'c'],
      labelOf: (s) => switch (s) {
        'o' => 'open',
        'c' => 'closed',
        _ => s,
      },
    ),
    other: ('closed', 'c'),
  ),
  EditKind(
    'choice null',
    null,
    _choice<String>(const ['open', 'closed']),
    other: ('closed', 'closed'),
  ),
  const EditKind('checkbox null', null, checkboxColumn),
  const EditKind('checkbox true', true, checkboxColumn),
];

/// How the user opens the cell of column 'x'.
enum WayIn {
  enter,
  f2,
  doubleTap,
  tap,
  tapTwice,
  tabFromLeft,
  shiftTabFromRight,
  code,
}

/// How the user leaves it.
enum WayOut {
  tab,
  shiftTab,
  enter,
  escape,
  tapOtherCell,
  tapOutside,
  tapField,
  focusOutside,
  appSwitchThenTab,
  scrollAwayAndBackThenTab,
  scrollAwayThenCodeEnd,
  sortThenTab,
  codeEnd,
  arrowDown,
  tapHeader,
  unmount,
}

/// The ways out that give the field above the table the focus.
const toField = {WayOut.tapField, WayOut.focusOutside};

/// What the app does with the values a row or batch edit reports before its
/// end.
enum Staging {
  /// Writes them in the map the table has.
  inPlace,

  /// Gives the table a new map as it builds again.
  newMap,

  /// Nothing: it waits for the end of the row's edit.
  none,
}

/// Whether [a] and [b] are one value, to the last digit, zone and type.
bool sameStored(Object? a, Object? b) => switch ((a, b)) {
  (final double a, final double b) => a.compareTo(b) == 0,
  (final DateTime a, final DateTime b) => a == b && a.isUtc == b.isUtc,
  _ => a.runtimeType == b.runtimeType && a == b,
};

/// The page of the routes, and the app behind it.
class EditPage {
  EditPage(
    this.tester,
    this.column, {
    this.stored,
    this.material = false,
    this.mode = MzEditMode.cell,
    this.staging = Staging.inPlace,
    this.late = false,
    this.picker,
    this.list,
    this.validate,
    this.validateRow,
    this.enterMove = MzEnterMove.stay,
    this.navigation = const MzTableNavigation.cells(),
    this.pinning,
    this.focusNode,
    this.tooltips,
    this.answer,
  }) : rows = [
         for (var i = 0; i < 60; i++)
           {'id': i, 'p': 'p$i', 'x': stored, 'z': 'z$i'},
       ] {
    order = rows;
  }

  final WidgetTester tester;
  final EditColumn column;
  final Object? stored;
  final bool material;
  final MzEditMode mode;
  final Staging staging;

  /// Whether the app writes or stages the value of a cell only as the test asks
  /// for it ([answerLate]).
  final bool late;
  final MzShowDatePicker? picker;

  /// The app's own option list.
  final MzChoicePickerBuilder? list;
  final Object? Function(int row, MzColumn column, Object? value)? validate;
  final MzRowValidator? validateRow;
  final MzEnterMove enterMove;
  final MzTableNavigation navigation;
  final MzTablePinning? pinning;
  final FocusNode? focusNode;
  final MzCellTooltips? tooltips;

  /// What the app does as it hears of an event, once it wrote or staged that.
  final void Function(EditPage page, MzCellEditEvent event)? answer;

  final List<Map<String, Object?>> rows;
  late List<Map<String, Object?>> order;
  Map<Object, Map<Object, Object?>> pending = {};
  final events = <MzCellEditEvent>[];
  final _unanswered = <VoidCallback>[];
  final controller = MzTableController();
  final _scroll = ScrollController();
  final _outside = FocusNode();
  var _trigger = MzEditTrigger.focusedTap;
  var _edits = true;
  var _hasX = true;
  late StateSetter _setState;
  late BuildContext context;

  MzEditDraft get draft => controller.draft;
  Iterable<MzCellEditEnd> get ends => events.whereType<MzCellEditEnd>();
  Iterable<MzRowEditEnd> get rowEnds => events.whereType<MzRowEditEnd>();
  bool get outsideFocused => _outside.hasFocus;
  Object? valueAt(int id, [String column = 'x']) => rows[id][column];

  /// What the cell of row [id] in column 'x' shows: its staged value, if any.
  Object? heldAt(int id) => {...rows[id], ...?pending[id]}['x'];

  /// The id of the row now at [index].
  Object? idAt(int index) => order[index]['id'];

  /// Whether an option list or a date picker is open.
  bool get picking => find.byType(Dialog).evaluate().isNotEmpty || _listOpen;

  /// Whether the user has to close an open picker with Escape to leave by
  /// [how]: only an option list leaves the page to a press.
  bool escapesFor(WayOut how) =>
      picking && !(_listOpen && toField.contains(how));

  bool get _listOpen => tester
      .widgetList<RawMenuAnchor>(find.byType(RawMenuAnchor))
      .any((menu) => menu.controller.isOpen);

  /// The open editor's text field.
  Finder get field => find.descendant(
    of: find.byType(MzCellTextEditor),
    matching: find.byType(EditableText),
  );

  Future<void> pump() async {
    // Small: the routes run by the hundred.
    tester.view
      ..physicalSize = const Size(600, 300)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    MzColumn text(String id) => MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(100),
      text: (r) => '${order[r][id]}',
      editor: textEditor,
    );
    final page = StatefulBuilder(
      builder: (context, setState) {
        _setState = setState;
        this.context = context;
        return Column(
          children: [
            SizedBox(
              height: 40,
              width: 200,
              child: TextField(focusNode: _outside),
            ),
            Expanded(
              child: MzTable.builder(
                controller: controller,
                verticalDetails: ScrollableDetails.vertical(
                  controller: _scroll,
                ),
                rowCount: order.length,
                rowKey: (r) => order[r]['id'],
                dataVersion: order,
                itemExtent: 40,
                columns: [
                  text('p'),
                  if (_hasX) column((r) => order[r]['x']),
                  text('z'),
                ],
                sorting: MzTableSorting(sortKeys: const [], onSort: (_) {}),
                navigation: navigation,
                pinning: pinning,
                focusNode: focusNode,
                clipboard: const MzTableClipboard(),
                tooltips: tooltips,
                editing: !_edits
                    ? null
                    : MzTableEditing(
                        mode: mode,
                        enterMove: enterMove,
                        pending: pending,
                        trigger: _trigger,
                        validate: validate,
                        validateRow: validateRow,
                        onEdit: (event) {
                          _onEdit(event);
                          // An app that does nothing about it builds no table.
                          if (staging != Staging.none ||
                              answer != null ||
                              event is MzRowEditEnd && !event.cancelled) {
                            setState(() {});
                          }
                        },
                      ),
              ),
            ),
          ],
        );
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: material
              ? MzMaterialTableTheme(child: page)
              : picker == null && list == null
              ? page
              : MzTableSlots(
                  showDatePicker: picker,
                  choicePickerBuilder: list,
                  child: page,
                ),
        ),
      ),
    );
  }

  void _onEdit(MzCellEditEvent event) {
    events.add(event);
    _write(event);
    answer?.call(this, event);
  }

  void _write(MzCellEditEvent event) {
    void write(Object? column, Object? value) =>
        rows[event.rowKey! as int]['$column'] = value;
    switch (event) {
      case MzCellEditEnd(cancelled: false):
        void keep() => mode == MzEditMode.cell
            ? write(event.columnId, event.value)
            : stage(event.rowKey!, event.columnId, event.value);
        late ? _unanswered.add(keep) : keep();
      case MzRowEditEnd(cancelled: false, validation: null):
        event.values.forEach(write);
        _unstage(event.rowKey);
      case MzRowEditEnd(cancelled: true):
        _unstage(event.rowKey);
      default:
    }
  }

  /// Stages [value] for the cell of [row] in [column], as the app does it
  /// ([staging]).
  void stage(Object row, Object column, Object? value) {
    if (staging == Staging.inPlace) {
      (pending[row] ??= {})[column] = value;
    } else if (staging == Staging.newMap) {
      pending = {
        ...pending,
        row: {...?pending[row], column: value},
      };
    }
  }

  void _unstage(Object? row) {
    _unanswered.clear();
    staging == Staging.inPlace
        ? pending.remove(row)
        : pending = {
            for (final MapEntry(:key, :value) in pending.entries)
              if (key != row) key: value,
          };
  }

  /// Writes or stages what an app that is [late] heard of so far.
  Future<void> answerLate() async {
    for (final keep in _unanswered) {
      keep();
    }
    _unanswered.clear();
    await rebuild();
  }

  /// Writes what a batch edit staged, as the app's Save does.
  void save() => _setState(() {
    pending.forEach(
      (row, values) => values.forEach(
        (column, value) => rows[row as int]['$column'] = value,
      ),
    );
    pending = {};
  });

  /// Takes the page down, and what the tests made with it.
  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    _scroll.dispose();
    _outside.dispose();
  }

  Future<void> settle() async {
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  Offset cellAt(int row, Object column) =>
      // The table's client gives the cell's rect: only used to aim.
      // ignore: invalid_use_of_internal_member
      controller.client!.cellRect(row, column)!.center;

  Future<void> tap(int row, Object column, {int times = 1}) async {
    final at = cellAt(row, column);
    for (var i = 0; i < times; i++) {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
    }
    await settle();
  }

  Future<void> key(LogicalKeyboardKey key, {bool shift = false}) async {
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    // As a platform sends Enter: the key, then, when nothing took it, the
    // text field's action.
    final handled = await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (key == LogicalKeyboardKey.enter &&
        !handled &&
        tester.testTextInput.hasAnyClients) {
      await tester.testTextInput.receiveAction(TextInputAction.done);
    }
    await tester.pump();
  }

  /// Whether the open editor takes typed text.
  bool get canType => field.evaluate().isNotEmpty;

  /// Types [text] in place of the open field's text.
  Future<void> type(String text) async {
    await tester.enterText(field, text);
    await tester.pump();
  }

  /// Puts row [from] first.
  Future<void> sort({int from = 5}) async {
    _setState(() => order = [rows[from], ...rows.toList()..removeAt(from)]);
    await tester.pump();
    await tester.pump();
  }

  /// Leaves the row of [id] out, as a filter does.
  Future<void> filterOut(int id) async {
    _setState(() => order = [...rows.where((row) => row['id'] != id)]);
    await tester.pumpAndSettle();
  }

  /// Puts all rows back in their order.
  void unsort() => _setState(() => order = rows);

  /// Turns the table's editing [on] or off.
  Future<void> turnEditing({required bool on}) async {
    _setState(() => _edits = on);
    await tester.pump();
  }

  /// Takes column 'x' out of the table.
  Future<void> removeColumn() async {
    _setState(() => _hasX = false);
    await tester.pump();
  }

  Future<void> rebuild() async {
    _setState(() {});
    await tester.pump();
  }

  Future<void> scrollTo(double offset) async {
    _scroll.jumpTo(offset);
    await tester.pump();
    await tester.pump();
  }

  Future<void> focusOutside() async {
    focusField();
    await settle();
  }

  /// Gives the focus to the field above the table, as the app does.
  void focusField() => _outside.requestFocus();

  bool isOpen([int row = 2]) =>
      draft.cell?.column == 'x' && draft.cell?.rowKey == row;

  /// Ends the edit the page is in as code does, drops what a row edit staged,
  /// and shows the first rows.
  Future<void> reset() async {
    if (picking) {
      await key(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
    controller
      ..endEdit(cancel: true)
      ..cursor.value = null;
    if (mode != MzEditMode.batch) pending = {};
    events.clear();
    await scrollTo(0);
    await settle();
  }

  /// Opens the cell of [row] in column 'x'.
  Future<void> open(WayIn how, {int row = 2}) async {
    await _openOn(switch (how) {
      WayIn.tap => MzEditTrigger.tap,
      WayIn.doubleTap => MzEditTrigger.doubleTap,
      _ => MzEditTrigger.focusedTap,
    });
    switch (how) {
      case WayIn.enter || WayIn.f2:
        await tap(row, 'x');
        if (!isOpen(row)) {
          await key(
            how == WayIn.f2 ? LogicalKeyboardKey.f2 : LogicalKeyboardKey.enter,
          );
        }
      case WayIn.doubleTap:
        await tap(row, 'x', times: 2);
      case WayIn.tap || WayIn.tapTwice:
        await tap(row, 'x');
        if (!isOpen(row)) await tap(row, 'x');
      case WayIn.tabFromLeft || WayIn.shiftTabFromRight:
        final left = how == WayIn.tabFromLeft;
        await tap(row, left ? 'p' : 'z');
        await key(LogicalKeyboardKey.f2);
        await key(LogicalKeyboardKey.tab, shift: !left);
      case WayIn.code:
        controller.cursor.value = MzCellPosition(
          row: row,
          rowKey: row,
          column: 'x',
          active: true,
        );
        await tester.pump();
    }
    await settle();
    expect(isOpen(row), isTrue, reason: '$how opened ${draft.cell}');
  }

  Future<void> _openOn(MzEditTrigger trigger) async {
    if (trigger == _trigger) return;
    _setState(() => _trigger = trigger);
    await tester.pump();
  }

  /// Types a 7 onto the cell of [row] in column 'x', which opens it.
  Future<void> typeOnto(int row) async {
    await _openOn(MzEditTrigger.focusedTap);
    await tap(row, 'x');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit7, character: '7');
    await settle();
    expect(isOpen(row), isTrue, reason: 'typed onto ${draft.cell}');
  }

  /// Leaves the open cell. An open option list or date picker is closed with
  /// Escape first, as a user does, which can end the edit; an option list is
  /// left open on the way to the field above the table.
  Future<void> leave(WayOut how) async {
    if (escapesFor(how)) {
      await key(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      if (draft.cell == null && !toField.contains(how)) return;
    }
    switch (how) {
      case WayOut.tab:
        await key(LogicalKeyboardKey.tab);
      case WayOut.shiftTab:
        await key(LogicalKeyboardKey.tab, shift: true);
      case WayOut.enter:
        await key(LogicalKeyboardKey.enter);
      case WayOut.escape:
        await key(LogicalKeyboardKey.escape);
      case WayOut.tapOtherCell:
        await tap(4, 'z');
      case WayOut.tapOutside:
        await tester.tapAt(const Offset(500, 20));
      case WayOut.tapField:
        await tester.tap(find.byType(TextField).first);
      case WayOut.focusOutside:
        focusField();
      case WayOut.appSwitchThenTab:
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
          await tester.pump();
        }
        await key(LogicalKeyboardKey.tab);
      case WayOut.scrollAwayAndBackThenTab:
        await scrollTo(1500);
        await scrollTo(0);
        await key(LogicalKeyboardKey.tab);
      case WayOut.scrollAwayThenCodeEnd:
        await scrollTo(1500);
        controller.endEdit();
        await scrollTo(0);
      case WayOut.sortThenTab:
        await sort();
        await key(LogicalKeyboardKey.tab);
        await settle();
        unsort();
      case WayOut.codeEnd:
        controller.endEdit();
      case WayOut.arrowDown:
        await key(LogicalKeyboardKey.arrowDown);
      case WayOut.tapHeader:
        final cell = cellAt(0, 'z');
        await tester.tapAt(Offset(cell.dx, cell.dy - 32));
      case WayOut.unmount:
        await tester.pumpWidget(const SizedBox());
    }
    await settle();
  }
}
