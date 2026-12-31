import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/fuzz_seeds.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

void main() {
  _run0(); // mz_column_type
  _run1(); // mz_column_type_clipboard
  _run2(); // mz_column_type_editors
  _run3(); // mz_column_type_fuzz
  _run4(); // mz_column_type_locale
}

// ---- columns/mz_column_type_test.dart ----
void _run0() {
  group('number', () {
    final values = <num?>[1234.5, null, 7];
    final type = MzColumnType.number(value: (row) => values[row]);

    test('formats, aligns at the end and reads its text back', () {
      expect(type.text!(0), '1234.50');
      expect(type.text!(1), '');
      expect(type.textAlignment, AlignmentDirectional.centerEnd);
      expect(type.parse!('1,234.5'), 1234.5);
      expect(type.value!(2), 7);
    });

    test('decimals and separators', () {
      final euro = MzColumnType.number(
        value: (row) => values[row],
        decimals: 2,
        decimalSeparator: ',',
        groupSeparator: '.',
      );
      expect(euro.text!(0), '1234,50');
      expect(euro.parse!('1.234,5'), 1234.5);
    });
  });

  test('date: ISO text, read back', () {
    final days = [DateTime(2024, 2, 29)];
    final type = MzColumnType.date(value: (row) => days[row]);
    expect(type.text!(0), '2024-02-29');
    expect(type.parse!('2024-02-29'), DateTime(2024, 2, 29));
    expect(() => type.parse!('2023-02-29'), throwsFormatException);
  });

  testWidgets('boolean: a check, centered, 1 and 0, heard in words', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    final flags = [true, false];
    final type = MzColumnType.boolean(value: (row) => flags[row]);
    expect(type.text!(0), '✓');
    expect(type.text!(1), '');
    expect(type.value!(0), 1);
    expect(type.textAlignment, AlignmentDirectional.center);
    expect(type.parse!('yes'), isTrue);
    expect(type.semanticsText!(context, 1), 'not checked');
  });

  test('choice: labels, read back by label', () {
    final picks = ['b', null];
    final type = MzColumnType.choice<String>(
      value: (row) => picks[row],
      options: const ['a', 'b'],
      labelOf: (v) => v.toUpperCase(),
    );
    expect(type.text!(0), 'B');
    expect(type.text!(1), '');
    expect(type.parse!('b'), 'b');
  });

  test("the column's own settings win over the type's", () {
    final type = MzColumnType.number(value: (row) => row);
    final typed = MzColumn(id: 'n', type: type);
    expect(typed.width, const MzColumnWidth.fixed(120));
    expect(typed.textAlignment, AlignmentDirectional.centerEnd);
    expect(typed.text!(3), '3');
    final own = MzColumn(
      id: 'n',
      type: type,
      width: const MzColumnWidth.fixed(50),
      text: (row) => 'own $row',
    );
    expect(own.width, const MzColumnWidth.fixed(50));
    expect(own.text!(3), 'own 3');
  });
}

// ---- columns/mz_column_type_test.dart ----
// Copy and paste through the keyboard (Ctrl+C, Ctrl+V) in every
// ready-made column type: what a range copies (each type's text) pastes
// back into other rows as the same values (each type's parse), in other
// locales too, and text a column cannot read is refused with an error in
// its cell, the value kept.
//
// Ported from the legacy test/legacy/columns/mz_column_type_test.dart.
// Contract changes, each from its clause:
//  * Blueprint 2.2: the rows are indexes; a type reads its row's value by
//    index (`MzColumnType.number(value: (row) => ...)`).
//  * Blueprint 3: the table never writes. It reports the paste
//    (`MzTableClipboard.onPaste`, an `MzCellPaste` of cell texts from its
//    top-left cell) and the app parses each text with its column's
//    `MzColumn.parse` (the type's), checks it and writes it: legacy's
//    `pasteInto` helper and the types' `write:` are the app's code here
//    ([_paste]). A cell takes a paste only where its column edits, as
//    legacy's helper did.
//  * The table's keys come with its navigation (blueprint 2.7): the
//    tables have `MzTableNavigation.cells()` and a focus node of the
//    test's (legacy found its Focus by debug label).

class _Row {
  _Row(this.id, {this.amount, this.due, this.done, this.level, this.note});
  final int id;
  num? amount;
  DateTime? due;
  bool? done;
  _Level? level;
  String? note;

  List<Object?> get values => [amount, due, done ?? false, level, note];
}

enum _Level { low, high }

/// How the app writes each column's value into a row.
final Map<Object, void Function(_Row row, Object? value)> _writes = {
  'amount': (r, v) => r.amount = v as num?,
  'due': (r, v) => r.due = v as DateTime?,
  'done': (r, v) => r.done = v as bool?,
  'level': (r, v) => r.level = v as _Level?,
  'note': (r, v) => r.note = (v! as String).isEmpty ? null : v as String,
};

List<MzColumn> _columns(
  List<_Row> rows, {
  String decimalSeparator = '.',
  String groupSeparator = ',',
  String Function(DateTime date)? formatDate,
  DateTime? Function(String text)? parseDate,
  String checked = '✓',
  String unchecked = '',
  Map<_Level, String> labels = const {_Level.low: 'Low', _Level.high: 'High'},
}) => [
  MzColumn(
    id: 'amount',
    type: MzColumnType.number(
      value: (i) => rows[i].amount,
      decimals: 2,
      decimalSeparator: decimalSeparator,
      groupSeparator: groupSeparator,
      editable: true,
    ),
  ),
  MzColumn(
    id: 'due',
    type: MzColumnType.date(
      value: (i) => rows[i].due,
      format: formatDate,
      parse: parseDate,
      editable: true,
    ),
  ),
  MzColumn(
    id: 'done',
    type: MzColumnType.boolean(
      value: (i) => rows[i].done,
      checked: checked,
      unchecked: unchecked,
      editable: true,
    ),
  ),
  MzColumn(
    id: 'level',
    type: MzColumnType.choice<_Level>(
      value: (i) => rows[i].level,
      options: _Level.values,
      labelOf: (v) => labels[v]!,
      editable: true,
    ),
  ),
  MzColumn(
    id: 'note',
    width: const MzColumnWidth.fixed(120),
    text: (i) => rows[i].note ?? '',
    editor: textEditor,
  ),
];

/// A clipboard the table copies into and pastes from.
class _Clipboard {
  _Clipboard(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
        switch (call.method) {
          case 'Clipboard.setData':
            text = (call.arguments as Map)['text'] as String?;
          case 'Clipboard.getData':
            return text == null ? null : {'text': text};
        }
        return null;
      });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  }

  String? text;
}

/// The errors the app keeps of the cells a paste refused, by row id.
var _errors = <Object, Map<Object, String>>{};

/// The app's paste: each text from the paste's top-left cell, parsed by
/// its column (`MzColumn.parse`), checked (`MzColumn.validate`) and
/// written; a text the column cannot read keeps the value and an error.
ValueChanged<MzCellPaste> _paste(List<_Row> rows, List<MzColumn> columns) =>
    (paste) {
      final first = columns.indexWhere((c) => c.id == paste.column);
      if (first < 0) return;
      for (final (k, line) in paste.values.indexed) {
        final at = paste.row + k;
        if (at >= rows.length) break;
        for (final (j, text) in line.indexed) {
          if (first + j >= columns.length) break;
          final column = columns[first + j];
          if (column.editor == null) continue;
          final id = rows[at].id;
          Object? value = text;
          String? error;
          try {
            if (column.parse case final parse?) value = parse(text!);
          } on FormatException catch (e) {
            error = e.message;
          }
          if (error == null) {
            final result = MzValidation.of(column.validate?.call(at, value));
            if (result != null && result.isError) error = result.message;
          }
          if (error != null) {
            (_errors[id] ??= {})[column.id] = error;
            continue;
          }
          _errors[id]?.remove(column.id);
          if (_errors[id]?.isEmpty ?? false) _errors.remove(id);
          _writes[column.id]!(rows[at], value);
        }
      }
    };

Future<(MzTableController, FocusNode)> _pump(
  WidgetTester tester,
  List<_Row> rows,
  List<MzColumn> columns,
) async {
  _errors = {};
  final controller = MzTableController();
  addTearDown(controller.dispose);
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SizedBox(
          width: 900,
          height: 400,
          child: MzTable.builder(
            rowCount: rows.length,
            rowKey: (i) => rows[i].id,
            columns: columns,
            controller: controller,
            focusNode: focus,
            navigation: const MzTableNavigation.cells(),
            selection: const MzTableSelection.cells(),
            clipboard: MzTableClipboard(onPaste: _paste(rows, columns)),
            editing: const MzTableEditing(),
          ),
        ),
      ),
    ),
  );
  return (controller, focus);
}

Future<void> _chord(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

/// Copies rows [from] (indices, all columns) and pastes them over the
/// rows from index [to].
Future<String> _copyPaste(
  WidgetTester tester,
  (MzTableController, FocusNode) table,
  _Clipboard clipboard, {
  required List<int> from,
  required int to,
}) async {
  final (controller, focus) = table;
  controller.range
    ..startRange(from.first, 'amount')
    ..extendRange(from.last, 'note');
  focus.requestFocus();
  await tester.pump();
  await _chord(tester, LogicalKeyboardKey.keyC);
  final copied = clipboard.text!;
  controller.range.startRange(to, 'amount');
  await tester.pump();
  await _chord(tester, LogicalKeyboardKey.keyV);
  return copied;
}

List<_Row> _rows() => [
  _Row(
    1,
    amount: 1234.5,
    due: DateTime(2026, 10, 22),
    done: true,
    level: _Level.high,
    note: 'tab\there "quoted"',
  ),
  _Row(2, amount: -0.25, due: DateTime(2024, 2, 29), done: false),
  _Row(3),
  _Row(4, amount: 1, due: DateTime(1999), done: true, level: _Level.low),
  _Row(5, amount: 2, due: DateTime(2000), done: true, level: _Level.low),
  _Row(6, amount: 3, due: DateTime(2001), done: true, level: _Level.low),
];

void _run1() {
  setUpAll(() async {
    await initializeDateFormatting('de_DE');
    await initializeDateFormatting('fr_FR');
  });

  testWidgets('every type pastes back what it copies, blanks included', (
    tester,
  ) async {
    final clipboard = _Clipboard(tester);
    final rows = _rows();
    final table = await _pump(tester, rows, _columns(rows));
    await _copyPaste(tester, table, clipboard, from: [0, 2], to: 3);
    for (var i = 0; i < 3; i++) {
      expect(rows[3 + i].values, rows[i].values, reason: 'row ${4 + i}');
    }
    expect(_errors, isEmpty);
  });

  for (final (locale, decimal, group) in [
    ('de_DE', ',', '.'),
    ('fr_FR', ',', ' '),
  ]) {
    testWidgets('$locale: separators and a formatted date paste back', (
      tester,
    ) async {
      final clipboard = _Clipboard(tester);
      final format = DateFormat.yMd(locale);
      final rows = _rows();
      final table = await _pump(
        tester,
        rows,
        _columns(
          rows,
          decimalSeparator: decimal,
          groupSeparator: group,
          formatDate: format.format,
          parseDate: (text) =>
              text.trim().isEmpty ? null : format.parseStrict(text.trim()),
          checked: 'Ja',
          unchecked: 'Nein',
          labels: const {_Level.low: 'Niedrig', _Level.high: 'Hoch'},
        ),
      );
      final copied = await _copyPaste(
        tester,
        table,
        clipboard,
        from: [0, 2],
        to: 3,
      );
      expect(copied, contains('1234${decimal}50'));
      for (var i = 0; i < 3; i++) {
        expect(rows[3 + i].values, rows[i].values, reason: 'row ${4 + i}');
      }
      expect(_errors, isEmpty);
    });
  }

  testWidgets('a copied column whose last cell is blank pastes the blank', (
    tester,
  ) async {
    _Clipboard(tester);
    final rows = _rows();
    final (controller, focus) = await _pump(tester, rows, _columns(rows));
    controller.range
      ..startRange(1, 'note')
      ..extendRange(2, 'note');
    rows[1].note = 'x';
    focus.requestFocus();
    await tester.pump();
    await _chord(tester, LogicalKeyboardKey.keyC);
    controller.range.startRange(3, 'note');
    rows[3].note = 'kept?';
    rows[4].note = 'cleared?';
    await tester.pump();
    await _chord(tester, LogicalKeyboardKey.keyV);
    expect(rows[3].note, 'x');
    expect(rows[4].note, isNull, reason: 'the blank cell pastes as blank');
  });

  testWidgets('text a type cannot read is refused in its cell, value kept', (
    tester,
  ) async {
    final clipboard = _Clipboard(tester);
    final rows = _rows();
    final (controller, focus) = await _pump(tester, rows, _columns(rows));
    final before = [...rows[0].values];
    clipboard.text = '1,5\t30/02/2026\tmaybe\tMedium\tok';
    controller.range.startRange(0, 'amount');
    focus.requestFocus();
    await tester.pump();
    await _chord(tester, LogicalKeyboardKey.keyV);
    expect(rows[0].values, [...before.take(4), 'ok']);
    for (final id in ['amount', 'due', 'done', 'level']) {
      expect(_errors[1]?[id], isNotNull, reason: id);
    }
    expect(_errors[1]?['note'], isNull);

    // Good text clears the errors.
    clipboard.text = '7\t2026-01-02\tyes\thigh\t';
    await _chord(tester, LogicalKeyboardKey.keyV);
    expect(rows[0].values, [7, DateTime(2026, 1, 2), true, _Level.high, null]);
    expect(_errors, isEmpty);
  });

  testWidgets('a paste longer than the rows or wider than the columns '
      'writes what fits', (tester) async {
    final clipboard = _Clipboard(tester);
    final rows = _rows();
    final (controller, focus) = await _pump(tester, rows, _columns(rows));
    clipboard.text = [for (var i = 0; i < 10; i++) 'n$i\textra\tmore']
        .join('\r\n');
    controller.range.startRange(4, 'note');
    focus.requestFocus();
    await tester.pump();
    await _chord(tester, LogicalKeyboardKey.keyV);
    expect(rows[4].note, 'n0');
    expect(rows[5].note, 'n1');
    expect(_errors, isEmpty);
  });
}

// ---- columns/mz_column_type_test.dart ----
// The column type presets (MzColumnType: number, date, boolean, choice)
// as editors: what they show and read back, and their editors end to end.
// The table reports edits (MzTableEditing.onEdit) and the app writes them.
//
// Ported from legacy/columns/mz_column_type_test.dart. Contract
// changes, each from its clause:
//  * Blueprint 3: the types have no `write`; `editable: true` gives the
//    editor, the app writes what the table reports (legacy's
//    `writeBack`). An immutable row is the app's to replace, by its key
//    ("a cell edit of an immutable item reaches onEdit", "batch edits of
//    immutable items are written by the app").
//  * Blueprint 2.2: the rows are indexes; the types read the app's list.
//  * Blueprint 2.8: code opens a cell through the cursor.
//  * D7: the editors are the table's own (an EditableText, the checkbox
//    and choice editors), not Material's Checkbox and menu; the Material
//    editors, the date picker with them, are stage 7's: "the date editor
//    writes the picked date", "Escape closes a date picker opened with
//    the keyboard", "the date editor opens inside firstDate..lastDate"
//    (with `firstDate` and `lastDate`), the range test and the date half
//    of "date and choice editors are named after their column" wait for
//    it. The new date type edits its ISO text.

class _Item {
  // Positional for brevity in the fixtures below.
  // ignore: avoid_positional_boolean_parameters
  _Item(this.id, this.amount, this.due, this.done, this.status);
  final int id;
  num? amount;
  DateTime? due;
  bool done;
  String? status;
}

enum _Level2 { low, high }

List<MzColumnNode> _columns_2(List<_Item> items) => [
  MzColumn(
    id: 'amount',
    type: MzColumnType.number(
      value: (i) => items[i].amount,
      decimals: 2,
      validate: (i, v) => (v ?? 0) < 0 ? 'Must be ≥ 0' : null,
      editable: true,
    ),
  ),
  MzColumn(
    id: 'due',
    type: MzColumnType.date(value: (i) => items[i].due, editable: true),
  ),
  MzColumn(
    id: 'done',
    type: MzColumnType.boolean(value: (i) => items[i].done, editable: true),
  ),
  MzColumn(
    id: 'status',
    type: MzColumnType.choice<String>(
      value: (i) => items[i].status,
      options: const ['open', 'closed'],
      labelOf: (v) => v.toUpperCase(),
      editable: true,
    ),
  ),
];

/// The app's write of a committed cell into [items].
ValueChanged<MzCellEditEvent> _write(List<_Item> items) => onCommit((edit) {
  final item = items[edit.row];
  switch (edit.columnId) {
    case 'amount':
      item.amount = edit.value as num?;
    case 'due':
      item.due = edit.value as DateTime?;
    case 'done':
      item.done = edit.value! as bool;
    case 'status':
      item.status = edit.value as String?;
  }
});

MzTableController _controller() {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  return controller;
}

Widget _table(
  List<_Item> items,
  MzTableController controller, {
  MzTableNavigation? navigation,
}) => MzTable.builder(
  rowCount: items.length,
  rowKey: (i) => items[i].id,
  columns: _columns_2(items),
  controller: controller,
  navigation: navigation,
  editing: MzTableEditing(onEdit: _write(items)),
);

void _open(MzTableController c, List<_Item> items, int row, Object column) =>
    c.cursor.value = MzCellPosition(
      row: row,
      rowKey: items[row].id,
      column: column,
      active: true,
    );

bool _focusedAt(MzTableController c, Object key, Object column) =>
    c.cursor.value?.rowKey == key &&
    c.cursor.value?.column == column &&
    !(c.cursor.value?.active ?? false);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

void _run2() {
  group('presets', () {
    test('number formats, aligns end and parses with separators', () {
      final items = [_Item(1, 1234.56, null, false, null)];
      final column = MzColumn(
        id: 'n',
        type: MzColumnType.number(value: (i) => items[i].amount, decimals: 1),
      );
      expect(column.text!(0), '1234.6');
      expect(column.textAlignment, AlignmentDirectional.centerEnd);
      expect(column.parse!('1,234.5'), 1234.5);
      expect(column.parse!(''), isNull);
      expect(() => column.parse!('abc'), throwsFormatException);
      expect(column.editor, isNull, reason: 'read-only unless editable');
    });

    test('date shows and parses ISO dates', () {
      final items = [_Item(1, null, DateTime(2026, 3, 7), false, null)];
      final column = MzColumn(
        id: 'd',
        type: MzColumnType.date(value: (i) => items[i].due),
      );
      expect(column.text!(0), '2026-03-07');
      expect(column.parse!('2026-12-31'), DateTime(2026, 12, 31));
      expect(() => column.parse!('31/12'), throwsFormatException);
    });

    test('boolean and choice show their labels', () {
      final items = [_Item(1, null, null, true, 'open')];
      final done = MzColumn(
        id: 'b',
        type: MzColumnType.boolean(value: (i) => items[i].done),
      );
      final status = MzColumn(
        id: 's',
        type: MzColumnType.choice<String>(
          value: (i) => items[i].status,
          options: const ['open'],
          labelOf: (v) => v.toUpperCase(),
        ),
      );
      expect(done.text!(0), '✓');
      expect(status.text!(0), 'OPEN');
    });
  });

  group('paste parsing', () {
    test('dates out of the calendar are rejected, not rolled over', () {
      expect(MzColumnType.parseIsoDate('2026-03-07'), DateTime(2026, 3, 7));
      expect(MzColumnType.parseIsoDate(' 2024-02-29 '), DateTime(2024, 2, 29));
      expect(
        MzColumnType.parseIsoDate('2026-03-07T10:30'),
        DateTime(2026, 3, 7, 10, 30),
      );
      for (final text in [
        '2026-13-45',
        '2026-02-30',
        '2025-02-29',
        '2026-00-10',
        '2026-03-07T25:00',
        '2026-03-07T10:61',
      ]) {
        expect(
          () => MzColumnType.parseIsoDate(text),
          throwsFormatException,
          reason: text,
        );
      }
    });

    test('boolean parses the glyphs it copies', () {
      final done = MzColumn(
        id: 'b',
        type: MzColumnType.boolean(value: (i) => false, editable: true),
      );
      expect(done.parse!('✓'), isTrue);
      expect(done.parse!(''), isFalse);
      expect(done.parse!(' TRUE '), isTrue);
      expect(done.parse!('no'), isFalse);
      expect(done.parse!('1'), isTrue);
      expect(() => done.parse!('maybe'), throwsFormatException);
      final custom = MzColumn(
        id: 'c',
        type: MzColumnType.boolean(
          value: (i) => false,
          checked: 'Yes',
          unchecked: 'No',
        ),
      );
      expect(custom.parse!('yes'), isTrue);
      expect(custom.parse!('No'), isFalse);
    });

    test('choice parses the labels it copies into options', () {
      final level = MzColumn(
        id: 'l',
        type: MzColumnType.choice<_Level2>(
          value: (i) => null,
          options: _Level2.values,
          labelOf: (v) => v.name.toUpperCase(),
          editable: true,
        ),
      );
      final copied = level.format!(_Level2.high);
      expect(copied, 'HIGH');
      expect(level.parse!(copied), _Level2.high);
      expect(level.parse!(' low '), _Level2.low);
      expect(level.parse!(''), isNull);
      expect(() => level.parse!('urgent'), throwsFormatException);

      final named = MzColumn(
        id: 'n',
        type: MzColumnType.choice<String>(
          value: (i) => null,
          options: const ['a'],
          labelOf: (v) => 'Alpha',
        ),
      );
      expect(named.parse!('Alpha'), 'a');
      // The choice editor commits the option itself.
      expect(named.parse!('a'), 'a');
    });
  });

  group('editors', () {
    testWidgets('the number editor parses, validates and writes', (
      tester,
    ) async {
      final controller = _controller();
      final items = [_Item(1, 5, null, false, null)];
      await pumpTable(tester, _table(items, controller));
      _open(controller, items, 0, 'amount');
      await _settle(tester);
      await tester.enterText(editorField, '1,250.5');
      await submitEditor(tester);
      expect(items[0].amount, 1250.5);

      _open(controller, items, 0, 'amount');
      await _settle(tester);
      await tester.enterText(editorField, '-3');
      await submitEditor(tester);
      expect(items[0].amount, 1250.5, reason: 'invalid value not written');
    });

    testWidgets('a refused value keeps the keyboard on the editor', (
      tester,
    ) async {
      final controller = _controller();
      final items = [_Item(1, 5, null, false, null)];
      await pumpTable(tester, _table(items, controller));
      _open(controller, items, 0, 'amount');
      await _settle(tester);
      await tester.enterText(editorField, '-3');
      final field = tester.state<EditableTextState>(editorField);
      await submitEditor(tester);
      expect(items[0].amount, 5, reason: 'invalid value not written');

      // The same field keeps its text input connection: typing goes on
      // without a tap.
      expect(tester.state(editorField), same(field));
      expect(tester.testTextInput.hasAnyClients, isTrue);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(text: '7'),
      );
      await submitEditor(tester);
      expect(items[0].amount, 7);
    });

    testWidgets('the checkbox editor toggles the value', (tester) async {
      final controller = _controller();
      final items = [_Item(1, null, null, false, null)];
      await pumpTable(tester, _table(items, controller));
      _open(controller, items, 0, 'done');
      await _settle(tester);
      await tester.tap(find.byType(MzCellCheckboxEditor));
      await tester.pump();
      expect(items[0].done, isTrue);
    });

    testWidgets('the checkbox editor is labelled with its column', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        final controller = _controller();
        final items = [_Item(1, null, null, false, null)];
        await pumpTable(tester, _table(items, controller));
        _open(controller, items, 0, 'done');
        await _settle(tester);
        expect(
          tester.getSemantics(find.byType(MzCellCheckboxEditor)).label,
          contains('done'),
        );
      });
    });

    testWidgets('Escape leaves a keyboard-opened checkbox editor', (
      tester,
    ) async {
      final controller = _controller();
      final items = [_Item(1, null, null, false, null)];
      await pumpTable(
        tester,
        _table(items, controller, navigation: const MzTableNavigation.cells()),
      );
      await tapCell(tester, 0, 'done');
      expect(_focusedAt(controller, 1, 'done'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      expect(find.byType(MzCellCheckboxEditor), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      // Escape changes nothing on screen by itself: the edit must still
      // end, so a frame has to be on its way (the web waited for the next
      // unrelated frame).
      expect(tester.binding.hasScheduledFrame, isTrue);
      await _settle(tester);
      expect(find.byType(MzCellCheckboxEditor), findsNothing);
      expect(_focusedAt(controller, 1, 'done'), isTrue);
      expect(items[0].done, isFalse);
      // The table has the keys back: Space toggles the cell.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(items[0].done, isTrue);
    });

    testWidgets('picking a choice returns focus to its cell', (tester) async {
      final controller = _controller();
      final items = [_Item(1, null, null, false, 'open')];
      await pumpTable(
        tester,
        _table(items, controller, navigation: const MzTableNavigation.cells()),
      );
      await tapCell(tester, 0, 'status');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(items[0].status, 'closed');
      expect(_focusedAt(controller, 1, 'status'), isTrue);
      // The table has the keys: Enter opens the list again.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(MzCellChoiceEditor<String>), findsOneWidget);
    });

    testWidgets('the choice editor writes the picked option', (tester) async {
      final controller = _controller();
      final items = [_Item(1, null, null, false, 'open')];
      await pumpTable(tester, _table(items, controller));
      _open(controller, items, 0, 'status');
      await tester.pumpAndSettle();
      await tester.tap(find.text('CLOSED').last);
      await tester.pumpAndSettle();
      expect(items[0].status, 'closed');
    });

    testWidgets('the date editor writes the typed ISO date', (tester) async {
      final controller = _controller();
      final items = [_Item(1, null, DateTime(2026, 3, 7), false, null)];
      await pumpTable(tester, _table(items, controller));
      _open(controller, items, 0, 'due');
      await _settle(tester);
      expect(editorText(tester), '2026-03-07');
      await tester.enterText(editorField, '2026-03-15');
      await submitEditor(tester);
      expect(items[0].due, DateTime(2026, 3, 15));
    });
  });

  group('review fixes', () {
    testWidgets('a cell edit of an immutable item reaches onEdit', (
      tester,
    ) async {
      var items = [const _Amount(1, 5)];
      final edits = <(Object, num?, num?)>[];
      final controller = _controller();
      late StateSetter update;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return MzTable.builder(
              rowCount: items.length,
              rowKey: (i) => items[i].id,
              columns: [
                MzColumn(
                  id: 'amount',
                  type: MzColumnType.number(
                    value: (i) => items[i].amount,
                    editable: true,
                  ),
                ),
              ],
              controller: controller,
              editing: MzTableEditing(
                onEdit: onCommit((edit) {
                  final old = items[edit.row];
                  final next = old.copyWith(amount: edit.value as num?);
                  edits.add((edit.columnId, old.amount, next.amount));
                  update(
                    () => items = [
                      for (final item in items)
                        if (item.id == edit.rowKey) next else item,
                    ],
                  );
                }),
              ),
            );
          },
        ),
      );
      controller.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 1,
        column: 'amount',
        active: true,
      );
      await _settle(tester);
      await tester.enterText(editorField, '42');
      await submitEditor(tester);
      expect(edits, [('amount', 5, 42)]);
      expect(items.single.amount, 42);
    });

    // A batch is staged by the app (README 3.3) and saved by it.
    testWidgets('batch edits of immutable items are written by the app', (
      tester,
    ) async {
      var items = [const _Amount(1, 5)];
      final edits = <(num?, num?)>[];
      final app = EditApp(
        mode: MzEditMode.batch,
        write: (key, values) {
          final old = items.firstWhere((r) => r.id == key);
          final next = old.copyWith(amount: values['amount'] as num?);
          edits.add((old.amount, next.amount));
          items = [
            for (final r in items)
              if (r.id == key) next else r,
          ];
        },
      );
      addTearDown(app.dispose);
      final controller = _controller();
      await pumpTable(
        tester,
        app.listen(
          () => MzTable.builder(
            rowCount: items.length,
            rowKey: (i) => items[i].id,
            columns: [
              MzColumn(
                id: 'amount',
                type: MzColumnType.number(
                  value: (i) => items[i].amount,
                  editable: true,
                ),
              ),
            ],
            controller: controller,
            editing: MzTableEditing(
              mode: MzEditMode.batch,
              onEdit: app.onEdit,
              pending: app.pending,
            ),
          ),
        ),
      );
      controller.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 1,
        column: 'amount',
        active: true,
      );
      await _settle(tester);
      await tester.enterText(editorField, '7');
      await submitEditor(tester);
      expect(edits, isEmpty, reason: 'pending until committed');
      expect(app.valueOf(1, 'amount'), 7);
      expect(app.commitAll(), isTrue);
      expect(edits, [(5, 7)]);
    });

    test('the date type filters as a date', () {
      expect(
        MzColumn(
          id: 'x',
          type: MzColumnType.date(value: (_) => null),
        ).filterKind,
        MzFilterInputKind.date,
      );
    });

    test('a number in another notation is rejected, not misread', () {
      expect(MzColumnType.parseNumber('1,234.5'), 1234.5);
      expect(() => MzColumnType.parseNumber('1,5'), throwsFormatException);
      expect(() => MzColumnType.parseNumber('1.2,3'), throwsFormatException);
      expect(
        MzColumnType.parseNumber(
          '1.234,5',
          decimalSeparator: ',',
          groupSeparator: '.',
        ),
        1234.5,
      );
      expect(
        () => MzColumnType.parseNumber(
          '1.5',
          decimalSeparator: ',',
          groupSeparator: '.',
        ),
        throwsFormatException,
      );
      final column = MzColumn(
        id: 'amount',
        type: MzColumnType.number(
          value: (i) => null,
          decimalSeparator: ',',
          groupSeparator: '.',
          decimals: 1,
        ),
      );
      expect(column.parse!('2,5'), 2.5);
      expect(column.format!(2.5), '2,5');
    });

    test('only decimal numbers parse: no NaN, infinity or hex', () {
      for (final text in [
        'NaN',
        'Infinity',
        '-Infinity',
        '1e400',
        '0x1F',
        '-0x10',
        '1_000',
        '١٢',
      ]) {
        expect(
          () => MzColumnType.parseNumber(text),
          throwsFormatException,
          reason: text,
        );
      }
      expect(MzColumnType.parseNumber(' -1,234.5 '), -1234.5);
      expect(MzColumnType.parseNumber('+.5'), 0.5);
      expect(MzColumnType.parseNumber('5.'), 5.0);
      expect(MzColumnType.parseNumber('1.5e3'), 1500.0);
      expect(MzColumnType.parseNumber('-12'), -12);
      expect(MzColumnType.parseNumber('007'), 7);
    });

    test('boolean text accepts extra words', () {
      expect(MzColumnType.parseBoolean('ja', trueTexts: const {'ja'}), isTrue);
      expect(() => MzColumnType.parseBoolean('ja'), throwsFormatException);
    });

    testWidgets('the choice editor is named after its column', (tester) async {
      await withSemantics(tester, () async {
        final controller = _controller();
        final items = [_Item(1, null, DateTime(2026, 3, 15), false, 'open')];
        await pumpTable(tester, _table(items, controller));
        _open(controller, items, 0, 'status');
        await tester.pumpAndSettle();
        // The editor's own node (the widget's top node is the row's).
        final choice = tester.getSemantics(
          find.descendant(
            of: find.byType(MzCellChoiceEditor<String>),
            matching: find.bySemanticsLabel('status'),
          ),
        );
        expect(choice, isSemantics(isButton: true, label: 'status'));
        expect(choice.value, 'OPEN');
      });
    });

    testWidgets('text and number editors are named after their column', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        final controller = _controller();
        final items = [_Item(1, 5, null, false, 'open')];
        await pumpTable(tester, _table(items, controller));
        _open(controller, items, 0, 'amount');
        await _settle(tester);
        final field = tester.getSemantics(editorField);
        expect(field, isSemantics(isTextField: true, label: 'amount'));
        expect(field.value, '5.00');
        // A message below the cell is read with the field's name.
        await tester.enterText(editorField, '-1');
        await submitEditor(tester);
        final invalid = tester.getSemantics(editorField);
        expect(invalid, isSemantics(isTextField: true, isLiveRegion: true));
        expect(invalid.label, 'Must be ≥ 0\namount');
      });
    });
  });

  group('typed text reads back', () {
    String slashes(DateTime d) => '${d.day}/${d.month}/${d.year}';
    DateTime? readSlashes(String text) {
      final parts = text.trim().split('/');
      if (parts.length != 3) throw FormatException('Not a date: $text');
      return DateTime(
        int.parse(parts[2]),
        int.parse(parts[1]),
        int.parse(parts[0]),
      );
    }

    test('a formatted date column reads its own text through parse', () {
      final items = [_Item(1, null, DateTime(2026, 10, 22), false, null)];
      final column = MzColumn(
        id: 'due',
        type: MzColumnType.date(
          value: (i) => items[i].due,
          format: slashes,
          parse: readSlashes,
        ),
      );
      expect(column.parse!(column.text!(0)), DateTime(2026, 10, 22));
    });

    test('the U+2212 minus sign reads as minus', () {
      expect(MzColumnType.parseNumber('−1,234.5'), -1234.5);
      expect(
        MzColumnType.parseNumber(
          '−1 234,5',
          decimalSeparator: ',',
          groupSeparator: ' ',
        ),
        -1234.5,
      );
      expect(MzColumnType.parseNumber('1e−2'), 0.01);
      expect(() => MzColumnType.parseNumber('−−1'), throwsFormatException);
    });

    testWidgets('the number editor keeps a pasted U+2212 minus sign', (
      tester,
    ) async {
      final controller = _controller();
      final items = [_Item(1, 5, null, false, null)];
      await pumpTable(tester, _table(items, controller));
      _open(controller, items, 0, 'amount');
      await _settle(tester);
      await tester.enterText(editorField, '−3');
      expect(editorText(tester), '−3', reason: 'not stripped to 3');
      await submitEditor(tester);
      expect(items[0].amount, 5, reason: '-3 is refused, not written as 3');
      // A refused value is not reported: its editor stays open with why.
      expect(find.text('Must be ≥ 0'), findsOneWidget);
    });

    testWidgets(
      'the number editor rejects invalid syntax without silently corrupting it',
      (tester) async {
        final controller = _controller();
        final items = [_Item(1, 42, null, false, null)];
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: items.length,
            rowKey: (i) => items[i].id,
            columns: [
              MzColumn(
                id: 'amount',
                type: MzColumnType.number(
                  value: (i) => items[i].amount,
                  editable: true,
                ),
              ),
            ],
            controller: controller,
            editing: MzTableEditing(onEdit: _write(items)),
          ),
        );

        for (final bad in ['(5)', '50%', '0x10', '٥', '١٢', r'$100', 'abc']) {
          _open(controller, items, 0, 'amount');
          await _settle(tester);
          await tester.enterText(editorField, bad);
          expect(
            editorText(tester),
            bad,
            reason: '$bad must not be silently stripped',
          );
          await submitEditor(tester);
          expect(
            items[0].amount,
            42,
            reason: '$bad must be rejected, never stored as corrupted value',
          );
          expect(
            controller.cursor.value?.active,
            isTrue,
            reason: 'editor stays open on invalid input: $bad',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester);
        }

        // Valid negatives, decimals, grouping separators, and explicit clear.
        for (final (text, expected) in <(String, num?)>[
          ('-5', -5),
          ('−12.5', -12.5),
          ('1,234.56', 1234.56),
          ('-1,234.56', -1234.56),
          ('', null),
        ]) {
          _open(controller, items, 0, 'amount');
          await _settle(tester);
          await tester.enterText(editorField, text);
          await submitEditor(tester);
          expect(items[0].amount, expected, reason: 'input: "$text"');
        }
      },
    );

    test('parseNumber rejects accounting, percent, hex, and Arabic digits', () {
      for (final bad in ['(5)', '50%', '0x10', '٥', '١٢', r'$100']) {
        expect(
          () => MzColumnType.parseNumber(bad),
          throwsFormatException,
          reason: bad,
        );
      }
    });
  });

  testWidgets('a number shown rounded edits with every digit it holds', (
    tester,
  ) async {
    final controller = _controller();
    final items = [
      _Item(1, 1234.5678, null, false, null),
      _Item(2, 5, null, false, null),
    ];
    await pumpTable(tester, _table(items, controller));
    _open(controller, items, 0, 'amount');
    await _settle(tester);
    expect(editorText(tester), '1234.5678');
    await tester.enterText(editorField, '1234.5679');
    await submitEditor(tester);
    expect(items[0].amount, 1234.5679);
    // Text that rounds nothing stays as shown.
    _open(controller, items, 1, 'amount');
    await _settle(tester);
    expect(editorText(tester), '5.00');
  });
}

@immutable
class _Amount {
  const _Amount(this.id, this.amount);
  final int id;
  final num? amount;
  _Amount copyWith({num? amount}) => _Amount(id, amount ?? this.amount);
}

// ---- columns/mz_column_type_test.dart ----
// A seeded fuzz of the ready-made column types (MzColumnType): random
// values, locales and formats.
//
// Per seed: every shown cell text parses back to its value; intl's own
// formatting of a number parses with the locale's separators; random text
// either parses to a value of the type or is refused with a
// FormatException (never another error, a NaN or a wrong type).
//
// The suite checks the values of 1000 seeds; fuzz_seeds.dart says how to
// run others.
//
// The 1:1 port of the value half of
// test/legacy/columns/mz_column_type_test.dart: the columns read row
// indices, with the TSV round trip (mzToTsv, mzParseTsv). The table that
// copies and pastes every type waits for the clipboard ports (stage 3):
// the table never writes (blueprint 3), so its paste is the app's
// MzTableClipboard.onPaste, which those ports set up.

const _locales = [
  'en_US',
  'en_GB',
  'de_DE',
  'de_CH',
  'fr_FR',
  'fr_CA',
  'es_ES',
  'es_MX',
  'it_IT',
  'pt_BR',
  'nl_NL',
  'pl_PL',
  'ru_RU',
  'sv_SE',
  'fi_FI',
  'nb_NO',
  'da_DK',
  'cs_CZ',
  'tr_TR',
  'ja_JP',
  'zh_CN',
  'ko_KR',
];

/// Characters random text is made of: digits, signs, separators, letters,
/// spaces, the minus sign, quotes, tabs and line breaks, and some
/// non-Latin ones.
const _alphabet = '0123456789+-−.,\'’   /:eEaZxé∞Ωا١٢日\t\n\r"';

String _randomText(math.Random random, {int max = 12}) => String.fromCharCodes([
  for (var i = random.nextInt(max + 1); i > 0; i--)
    _alphabet.codeUnitAt(random.nextInt(_alphabet.length)),
]);

num _randomNumber(math.Random random) {
  final magnitude = math.pow(10, random.nextInt(10) - 3);
  return switch (random.nextInt(4)) {
    0 => random.nextInt(2000000) - 1000000,
    1 => (random.nextDouble() * 2 - 1) * magnitude,
    2 => random.nextInt(100) * (random.nextBool() ? 1 : -1),
    _ => ((random.nextDouble() * 2 - 1) * magnitude * 100).round() / 100,
  };
}

DateTime _randomDate(math.Random random) => DateTime(
  1900 + random.nextInt(200),
  1 + random.nextInt(12),
  1 + random.nextInt(28),
  random.nextInt(24),
  random.nextInt(60),
);

class _Row3 {
  _Row3(this.id);
  final int id;
  num? amount;
  DateTime? due;
  bool? done;
  String? level;
}

/// One seed's columns over [rows]: a locale and the formats it picked.
class _Case {
  _Case(int seed) : random = math.Random(seed) {
    locale = _locales[random.nextInt(_locales.length)];
    final symbols = NumberFormat.decimalPattern(locale).symbols;
    final (String, String) separators;
    if (random.nextBool()) {
      separators = (symbols.DECIMAL_SEP, symbols.GROUP_SEP);
    } else {
      separators = [
        ('.', ','),
        (',', '.'),
        ('.', ''),
        (',', ' '),
        ('.', '’'),
        (',', ' '),
      ][random.nextInt(6)];
    }
    decimal = separators.$1;
    group = separators.$2;
    decimals = [null, 0, 1, 2, 3][random.nextInt(5)];
    final dateFormat = switch (random.nextInt(4)) {
      0 => null,
      1 => DateFormat.yMd(locale),
      2 => DateFormat.yMMMd(locale),
      _ => DateFormat('dd.MM.yyyy'),
    };
    formatDate = dateFormat?.format;
    parseDate = dateFormat == null
        ? null
        : (text) => text.trim().isEmpty
              ? null
              : (dateFormat.tryParseStrict(text.trim()) ??
                    (throw FormatException('Not a date: $text')));
    final words = [
      ('✓', ''),
      ('Ja', 'Nein'),
      ('Oui', 'Non'),
      ('X', '-'),
      ('はい', 'いいえ'),
      ('on', 'off'),
    ];
    final pair = words[random.nextInt(words.length)];
    checked = pair.$1;
    unchecked = pair.$2;
    final pool = [
      'Low',
      'Medium',
      'High',
      'Ärger',
      'naïve',
      'Straße',
      '日本',
      'a b',
      'Q1/Q2',
      '10%',
      'x\ty',
      'say "hi"',
    ]..shuffle(random);
    options = pool.take(2 + random.nextInt(5)).toList();
  }

  final math.Random random;
  late final String locale;
  late final String decimal;
  late final String group;
  late final int? decimals;
  late final String Function(DateTime date)? formatDate;
  late final DateTime? Function(String text)? parseDate;
  late final String checked;
  late final String unchecked;
  late final List<String> options;

  /// The rows the columns read; a check puts its probe row at index 0.
  final rows = <_Row3>[_Row3(0)];

  late final number = MzColumn(
    id: 'amount',
    type: MzColumnType.number(
      value: (i) => rows[i].amount,
      decimals: decimals,
      decimalSeparator: decimal,
      groupSeparator: group,
    ),
  );

  late final date = MzColumn(
    id: 'due',
    type: MzColumnType.date(
      value: (i) => rows[i].due,
      format: formatDate,
      parse: parseDate,
    ),
  );

  late final boolean = MzColumn(
    id: 'done',
    type: MzColumnType.boolean(
      value: (i) => rows[i].done,
      checked: checked,
      unchecked: unchecked,
    ),
  );

  late final choice = MzColumn(
    id: 'level',
    type: MzColumnType.choice<String>(
      value: (i) => rows[i].level,
      options: options,
    ),
  );

  /// The text [column] shows for [row] (put at index 0).
  String textOf(MzColumn column, _Row3 row) {
    rows[0] = row;
    return column.text?.call(0) ?? '';
  }
}

String _context(int seed, _Case c) =>
    'seed $seed, ${c.locale}, decimal "${c.decimal}" group "${c.group}", '
    'decimals ${c.decimals}';

void _checkValues(int seed) {
  final c = _Case(seed);
  final why = _context(seed, c);

  // Numbers: the shown text reads back as the shown value.
  for (var i = 0; i < 20; i++) {
    final row = _Row3(i)..amount = _randomNumber(c.random);
    final text = c.textOf(c.number, row);
    final dotted = text.replaceAll(c.decimal, '.');
    final expected = num.parse(dotted);
    expect(c.number.parse!(text), expected, reason: '$why: "$text"');
  }
  // intl's grouped text, where intl groups by three.
  final intl = NumberFormat.decimalPattern(c.locale);
  final symbols = intl.symbols;
  if (c.decimal == symbols.DECIMAL_SEP &&
      c.group == symbols.GROUP_SEP &&
      intl.parse(intl.format(1234567)) == 1234567 &&
      intl.format(1234567).contains(RegExp(r'\d{3}\D\d{3}$'))) {
    for (var i = 0; i < 10; i++) {
      final value = _randomNumber(c.random);
      final text = intl.format(value);
      expect(c.number.parse!(text), intl.parse(text), reason: '$why: "$text"');
    }
  }
  // Dates: the shown text reads back as the day.
  for (var i = 0; i < 20; i++) {
    final day = _randomDate(c.random);
    final text = c.textOf(c.date, _Row3(0)..due = day);
    expect(
      c.date.parse!(text),
      DateTime(day.year, day.month, day.day),
      reason: '$why: "$text"',
    );
  }

  // Booleans and choices: every shown text reads back.
  for (final value in [true, false, null]) {
    final text = c.textOf(c.boolean, _Row3(0)..done = value);
    expect(c.boolean.parse!(text), value ?? false, reason: '$why: "$text"');
  }
  for (final option in [...c.options, null]) {
    final text = c.textOf(c.choice, _Row3(0)..level = option);
    expect(c.choice.parse!(text), option, reason: '$why: "$text"');
  }

  // Random text: a value of the type, or a FormatException.
  for (var i = 0; i < 40; i++) {
    final text = _randomText(c.random);
    for (final (column, check) in <(MzColumn, bool Function(Object?))>[
      (c.number, (v) => v == null || (v is num && v.isFinite)),
      (c.date, (v) => v == null || v is DateTime),
      (c.boolean, (v) => v is bool),
      (c.choice, (v) => v == null || c.options.contains(v)),
    ]) {
      Object? value;
      try {
        value = column.parse!(text);
      } on FormatException {
        continue;
      }
      expect(check(value), isTrue, reason: '$why: ${column.id} "$text"');
    }
  }

  // TSV grids read back as written.
  for (var i = 0; i < 10; i++) {
    final width = 1 + c.random.nextInt(4);
    final grid = [
      for (var r = 1 + c.random.nextInt(4); r > 0; r--)
        [for (var w = 0; w < width; w++) _randomText(c.random, max: 4)],
    ];
    expect(mzParseTsv(mzToTsv(grid)), grid, reason: '$why: $grid');
  }
}

void _run3() {
  setUpAll(() async {
    for (final locale in _locales) {
      await initializeDateFormatting(locale);
    }
  });

  final values = fuzzSeeds(1000, first: 1);
  test(
    'values, random text and TSV, seeds ${values.first}..${values.last}',
    () {
      values.forEach(_checkValues);
    },
  );
}

// ---- columns/mz_column_type_test.dart ----
// The ready-made column types (MzColumnType) across locales: what a cell
// shows parses back to its value (a copy pastes back), and rows sort by
// the typed value, nulls and mixed values included. Locale formats come
// from package:intl, as an app would write them.
//
// Ported 1:1 from test/legacy/columns/mz_column_type_test.dart:
// the columns read row indices (`value: (i) => rows[i].amount`). The
// legacy `write:` arguments become `editable:` (blueprint 3).

Object? _sortValue(MzColumn column, int row) =>
    column.value != null ? column.value!(row) : column.text?.call(row);

// The rows of [items] sorted by [keys] the way an app sorts by its
// columns (which read row indices into [items]): the app's [compare] for
// a column, or its value (else text) by _compareValues; a stable sort.
List<T> _sortItems<T>(
  List<T> items,
  List<MzSortKey> keys,
  Iterable<MzColumn> columns, {
  Map<Object, Comparator<int>> compare = const {},
}) {
  final levels = [
    for (final key in keys)
      for (final column in columns)
        if (column.id == key.columnId)
          (
            compare[column.id] ??
                (int a, int b) => _compareValues(
                  _sortValue(column, a),
                  _sortValue(column, b),
                ),
            key.order == MzSortOrder.descending,
          ),
  ];
  final indices = [for (var i = 0; i < items.length; i++) i]
    ..sort((a, b) {
      for (final (compare, descending) in levels) {
        final result = compare(a, b);
        if (result != 0) return descending ? -result : result;
      }
      return a.compareTo(b);
    });
  return [for (final i in indices) items[i]];
}

// The app's sort of cell values: nulls first, [Comparable] values
// of one kind by `compareTo` (numbers of any kind together), other values
// of one kind by their text.
//
// Values of different kinds (a column whose values mix types) sort
// numbers first, then text, then the other kinds, kind by kind (by type
// name): one order whatever order the rows come in.
int _compareValues(Object? a, Object? b) {
  if (identical(a, b)) return 0;
  if (a == null) return -1;
  if (b == null) return 1;
  if (a is num && b is num) return a.compareTo(b);
  if (a is String && b is String) return a.compareTo(b);
  if (a.runtimeType == b.runtimeType) {
    return a is Comparable<Object>
        ? a.compareTo(b)
        : a.toString().compareTo(b.toString());
  }
  // Mixed kinds compared by text would not be one order: 10 < 9.5 by
  // text but not by value, so the result would hang on the rows' order.
  final byKind = _kindRank(a).compareTo(_kindRank(b));
  if (byKind != 0) return byKind;
  final byType = '${a.runtimeType}'.compareTo('${b.runtimeType}');
  return byType != 0 ? byType : a.toString().compareTo(b.toString());
}

int _kindRank(Object value) => switch (value) {
  num() => 0,
  String() => 1,
  _ => 2,
};

class _Row4 {
  _Row4(this.id, {this.amount, this.due, this.done, this.level, this.span});
  final int id;
  num? amount;
  DateTime? due;
  bool? done;
  _Level4? level;
  Duration? span;
}

enum _Level4 { low, medium, high }

const _locales_4 = [
  'en_US',
  'en_GB',
  'de_DE',
  'de_CH',
  'fr_FR',
  'es_ES',
  'it_IT',
  'pt_BR',
  'nl_NL',
  'pl_PL',
  'ru_RU',
  'sv_SE',
  'ja_JP',
  'zh_CN',
];

/// The number column over [rows] a [locale] app writes with the built-in
/// parser: its separators from intl.
MzColumn _numberColumn(
  String locale, {
  List<_Row4> rows = const [],
  int? decimals = 2,
}) {
  final symbols = NumberFormat.decimalPattern(locale).symbols;
  return MzColumn(
    id: 'amount',
    type: MzColumnType.number(
      value: (i) => rows[i].amount,
      decimals: decimals,
      decimalSeparator: symbols.DECIMAL_SEP,
      groupSeparator: symbols.GROUP_SEP,
    ),
  );
}

String _text(MzColumn column, int row) =>
    column.text?.call(row) ?? column.format!(column.value!(row));

void _run4() {
  setUpAll(() async {
    for (final locale in _locales_4) {
      await initializeDateFormatting(locale);
    }
  });

  group('number', () {
    for (final locale in _locales_4) {
      test('$locale: shown text parses back to the value', () {
        final rows = <_Row4>[_Row4(1)];
        final column = _numberColumn(locale, rows: rows);
        for (final value in <num>[
          0,
          1,
          -1,
          0.5,
          -0.25,
          12.34,
          1234.5,
          -98765.43,
          1000000,
          123456789.01,
        ]) {
          rows[0] = _Row4(1, amount: value);
          final text = _text(column, 0);
          expect(
            column.parse!(text),
            closeTo(value, 0.005),
            reason: '$locale "$text"',
          );
        }
        rows[0] = _Row4(1);
        expect(column.parse!(_text(column, 0)), isNull);
      });

      test('$locale: intl grouped text parses with the built-in parser', () {
        final column = _numberColumn(locale);
        final format = NumberFormat.decimalPattern(locale);
        for (final value in <num>[1234.5, -1234567.25, 999, 1000, 0.75]) {
          final text = format.format(value);
          expect(column.parse!(text), value, reason: '$locale "$text"');
        }
      });

      test('$locale: an intl column (format and parse) round-trips', () {
        final format = NumberFormat.decimalPattern(locale);
        final rows = <_Row4>[_Row4(1)];
        final column = MzColumn(
          id: 'amount',
          type: MzColumnType.number(
            value: (i) => rows[i].amount,
            format: format.format,
            parse: (text) => text.trim().isEmpty ? null : format.parse(text),
          ),
        );
        for (final value in <num>[1234.5, -7, 0.125, 1e7]) {
          rows[0] = _Row4(1, amount: value);
          final text = _text(column, 0);
          expect(column.parse!(text), value, reason: '$locale "$text"');
        }
      });
    }

    test('text in another notation is an error, not another number', () {
      final de = _numberColumn('de_DE');
      expect(() => de.parse!('1,234.5'), throwsFormatException);
      expect(() => de.parse!('1.23'), throwsFormatException);
      final us = _numberColumn('en_US');
      expect(() => us.parse!('1,5'), throwsFormatException);
      expect(() => us.parse!('1.234,5'), throwsFormatException);
      for (final bad in ['abc', '1e', '--1', '1..2', 'NaN', '∞', '0x1F', '']) {
        if (bad.isEmpty) {
          expect(us.parse!(bad), isNull);
        } else {
          expect(() => us.parse!(bad), throwsFormatException, reason: bad);
        }
      }
    });
  });

  group('date', () {
    for (final locale in _locales_4) {
      test('$locale: shown ISO text parses back to the day', () {
        final rows = <_Row4>[_Row4(1)];
        final column = MzColumn(
          id: 'due',
          type: MzColumnType.date(value: (i) => rows[i].due),
        );
        for (final day in [
          DateTime(2026),
          DateTime(2024, 2, 29),
          DateTime(1999, 12, 31),
          DateTime(2026, 10, 22, 13, 45),
        ]) {
          rows[0] = _Row4(1, due: day);
          final text = _text(column, 0);
          expect(
            column.parse!(text),
            DateTime(day.year, day.month, day.day),
            reason: '$locale "$text"',
          );
        }
      });

      test('$locale: a formatted date column reads its own text', () {
        final format = DateFormat.yMd(locale);
        final rows = <_Row4>[_Row4(1)];
        final column = MzColumn(
          id: 'due',
          type: MzColumnType.date(
            value: (i) => rows[i].due,
            format: format.format,
            parse: (text) =>
                text.trim().isEmpty ? null : format.parseStrict(text),
          ),
        );
        for (final day in [DateTime(2026, 1, 2), DateTime(2024, 12, 31)]) {
          rows[0] = _Row4(1, due: day);
          final text = _text(column, 0);
          expect(column.parse!(text), day, reason: '$locale "$text"');
        }
      });
    }

    test('dates out of the calendar and other text are errors', () {
      for (final bad in ['2026-02-30', '2026-13-01', '22/10/2026', 'today']) {
        expect(
          () => MzColumnType.parseIsoDate(bad),
          throwsFormatException,
          reason: bad,
        );
      }
      expect(MzColumnType.parseIsoDate('  '), isNull);
    });
  });

  group('boolean', () {
    const words = {
      'de_DE': ('Ja', 'Nein'),
      'fr_FR': ('Oui', 'Non'),
      'ja_JP': ('はい', 'いいえ'),
    };
    for (final MapEntry(key: locale, value: (yes, no)) in words.entries) {
      test('$locale: its words round-trip, any case', () {
        final rows = <_Row4>[_Row4(1)];
        final column = MzColumn(
          id: 'done',
          type: MzColumnType.boolean(
            value: (i) => rows[i].done,
            checked: yes,
            unchecked: no,
          ),
        );
        for (final value in [true, false]) {
          rows[0] = _Row4(1, done: value);
          final text = _text(column, 0);
          expect(column.parse!(text), value, reason: text);
          expect(column.parse!(text.toUpperCase()), value, reason: text);
          expect(column.parse!(' $text '), value, reason: text);
        }
        // Null shows as unchecked and reads back as false.
        rows[0] = _Row4(1);
        expect(column.parse!(_text(column, 0)), isFalse);
        expect(() => column.parse!('maybe'), throwsFormatException);
      });
    }
  });

  group('choice', () {
    const labels = {
      _Level4.low: 'Niedrig',
      _Level4.medium: 'Mittel',
      _Level4.high: 'Hoch',
    };
    MzColumn column(List<_Row4> rows) => MzColumn(
      id: 'level',
      type: MzColumnType.choice<_Level4>(
        value: (i) => rows[i].level,
        options: _Level4.values,
        labelOf: (v) => labels[v]!,
      ),
    );

    test('labels round-trip to options, any case; blank is no option', () {
      final rows = <_Row4>[_Row4(1)];
      final c = column(rows);
      for (final level in _Level4.values) {
        rows[0] = _Row4(1, level: level);
        final text = _text(c, 0);
        expect(c.parse!(text), level);
        expect(c.parse!(text.toLowerCase()), level);
        expect(c.parse!('  $text\t'), level);
      }
      rows[0] = _Row4(1);
      expect(c.parse!(_text(c, 0)), isNull);
      expect(() => c.parse!('Sehr hoch'), throwsFormatException);
      // The option an editor opens on (`editValue`, stage 4: it maps the
      // cell's value, legacy read it from the row).
      expect(c.editValue!(_Level4.high), _Level4.high);
      // A value that is not an option: its label parsed, else none (lead
      // ruling on st4c, question 4).
      expect(c.editValue!('hoch'), _Level4.high);
      expect(c.editValue!('Sehr hoch'), isNull);
    });

    test('sorts by label, or by option order, nulls first', () {
      final rows = [
        _Row4(1, level: _Level4.high),
        _Row4(2),
        _Row4(3, level: _Level4.low),
        _Row4(4, level: _Level4.medium),
      ];
      List<int> ids(List<_Row4> rows) => [for (final r in rows) r.id];
      const up = [MzSortKey('level')];
      const down = [MzSortKey('level', MzSortOrder.descending)];
      // The app sorts by option order with its own compare.
      final byOption = <Object, Comparator<int>>{
        'level': (a, b) =>
            (rows[a].level?.index ?? -1).compareTo(rows[b].level?.index ?? -1),
      };
      // Hoch < Mittel < Niedrig.
      expect(ids(_sortItems(rows, up, [column(rows)])), [2, 1, 4, 3]);
      expect(ids(_sortItems(rows, up, [column(rows)], compare: byOption)), [
        2,
        3,
        4,
        1,
      ]);
      expect(ids(_sortItems(rows, down, [column(rows)], compare: byOption)), [
        1,
        4,
        3,
        2,
      ]);
    });
  });

  group('custom type', () {
    String show(Object? v) => switch (v) {
      final Duration d => '${d.inHours}h ${d.inMinutes.remainder(60)}m',
      _ => '',
    };
    Duration? read(String text) {
      final t = text.trim();
      if (t.isEmpty) return null;
      final match = RegExp(r'^(\d+)h\s*(\d+)m$').firstMatch(t);
      if (match == null) throw FormatException('Not a duration: $text');
      return Duration(
        hours: int.parse(match[1]!),
        minutes: int.parse(match[2]!),
      );
    }

    MzColumn column(List<_Row4> rows) => MzColumn(
      id: 'span',
      width: const MzColumnWidth.fixed(100),
      value: (i) => rows[i].span,
      format: show,
      parse: read,
    );

    test('round-trips and sorts by its Comparable value, nulls first', () {
      for (final d in const [
        Duration.zero,
        Duration(minutes: 5),
        Duration(hours: 26, minutes: 59),
      ]) {
        expect(read(_text(column([_Row4(1, span: d)]), 0)), d);
      }
      final rows = [
        _Row4(1, span: const Duration(hours: 2)),
        _Row4(2),
        _Row4(3, span: const Duration(minutes: 30)),
      ];
      expect(
        [
          for (final r in _sortItems(
            rows,
            const [MzSortKey('span')],
            [column(rows)],
          ))
            r.id,
        ],
        [2, 3, 1],
      );
    });
  });

  group('sorting by typed value', () {
    test('each type picks its filter box', () {
      final rows = <_Row4>[];
      expect(_numberColumn('de_DE').filterKind, MzFilterInputKind.number);
      expect(
        MzColumn(
          id: 'due',
          type: MzColumnType.date(value: (i) => rows[i].due),
        ).filterKind,
        MzFilterInputKind.date,
      );
      expect(
        MzColumn(
          id: 'done',
          type: MzColumnType.boolean(value: (i) => rows[i].done),
        ).filterKind,
        MzFilterInputKind.boolean,
      );
      expect(
        MzColumn(
          id: 'due',
          filterKind: MzFilterInputKind.none,
          type: MzColumnType.date(value: (i) => rows[i].due),
        ).filterKind,
        MzFilterInputKind.none,
      );
    });

    test('numbers sort by value, ints and doubles together, nulls first', () {
      final rows = [
        _Row4(1, amount: 10),
        _Row4(2, amount: 9.5),
        _Row4(3),
        _Row4(4, amount: -1),
        _Row4(5, amount: 100),
      ];
      final column = _numberColumn('de_DE', rows: rows);
      expect(
        [
          for (final r in _sortItems(
            rows,
            const [MzSortKey('amount')],
            [column],
          ))
            r.id,
        ],
        [3, 4, 2, 1, 5],
      );
    });

    test('booleans sort false (and blank) before true', () {
      final rows = [_Row4(1, done: true), _Row4(2), _Row4(3, done: false)];
      final column = MzColumn(
        id: 'done',
        type: MzColumnType.boolean(value: (i) => rows[i].done),
      );
      expect(
        [
          for (final r in _sortItems(rows, const [MzSortKey('done')], [column]))
            r.id,
        ],
        [2, 3, 1],
      );
    });

    test('mixed values in one column sort in one consistent order', () {
      final values = <Object?>[
        10,
        '9',
        9,
        null,
        'b',
        2.5,
        DateTime(2026),
        'A',
        true,
        -3,
      ];
      List<Object?> sorted(List<Object?> input) => _sortItems(
        input,
        const [MzSortKey('mixed')],
        [
          MzColumn(
            id: 'mixed',
            width: const MzColumnWidth.fixed(80),
            value: (i) => input[i],
          ),
        ],
      );
      final once = sorted(values);
      // A total order: any input order sorts the same, and the order is
      // transitive.
      for (var shift = 1; shift < values.length; shift++) {
        final rotated = [...values.skip(shift), ...values.take(shift)];
        expect(sorted(rotated), once, reason: 'rotated by $shift');
      }
      expect(sorted(once.reversed.toList()), once);
      for (var i = 0; i < once.length; i++) {
        for (var j = i + 1; j < once.length; j++) {
          expect(
            _compareValues(once[i], once[j]),
            lessThanOrEqualTo(0),
            reason: '${once[i]} vs ${once[j]}',
          );
        }
      }
    });

    test('column type fallbacks, validators, and ISO date edge cases', () {
      final numCol = MzColumn(
        id: 'n',
        type: MzColumnType.number(value: (_) => 5.0),
      );
      expect(numCol.format!('raw'), 'raw');
      expect(numCol.format!(12.0), '12');

      final dateCol = MzColumn(
        id: 'd',
        type: MzColumnType.date(
          value: (_) => DateTime(2026),
          validate: (_, d) => d == null ? 'req' : null,
        ),
      );
      expect(dateCol.format!('raw'), 'raw');
      expect(dateCol.editValue!('raw'), 'raw');
      expect(dateCol.validate!(0, null), 'req');
      // ISO date rejects impossible dates and 24:00 with fractional seconds.
      expect(() => dateCol.parse!('2024-02-30'), throwsFormatException);
      expect(
        () => dateCol.parse!('2024-02-28T24:00:00.123'),
        throwsFormatException,
      );
      expect(MzColumnType.parseIsoDate('2024-02-29T12:00:00Z')?.day, 29);
      final wholeDouble = MzColumn(
        id: 'wd',
        type: MzColumnType.number(
          value: (_) => 100.0,
          format: (n) => '\$${n.toStringAsFixed(2)}',
        ),
      );
      expect(wholeDouble.editValue!(100.0), '100');
      expect(wholeDouble.editValue!(42.5), '42.5');
      expect(wholeDouble.editValue!(7), '7');
      expect(wholeDouble.parse!(wholeDouble.editValue!(42.5)! as String), 42.5);
      expect(wholeDouble.parse!(wholeDouble.editValue!(7)! as String), 7);
      // When custom parse is also supplied, editValue is null so the formatted
      // display text is edited directly and parsed by the custom parser.
      final customParsed = MzColumn(
        id: 'cp',
        type: MzColumnType.number(
          value: (_) => 100.0,
          format: (n) => '$n%',
          parse: (t) => num.parse(t.replaceAll('%', '')),
        ),
      );
      expect(customParsed.editValue, isNull);
      expect(customParsed.parse!(customParsed.format!(100.0)), 100.0);

      final boolCol = MzColumn(
        id: 'b',
        type: MzColumnType.boolean(
          value: (_) => true,
          validate: (_, v) => v ? null : 'no',
        ),
      );
      expect(boolCol.format!(1), '\u2713');
      expect(boolCol.format!(0), '');
      expect(boolCol.validate!(0, 1), isNull);
      expect(boolCol.validate!(0, 0), 'no');

      final choiceCol = MzColumn(
        id: 'e',
        type: MzColumnType.choice<_Level4>(
          value: (_) => _Level4.low,
          options: _Level4.values,
          validate: (_, v) => v == _Level4.low ? null : 'bad',
        ),
      );
      expect(choiceCol.format!('raw'), 'raw');
      expect(choiceCol.validate!(0, _Level4.low), isNull);
      expect(choiceCol.validate!(0, _Level4.high), 'bad');

      // drivesRowHeight stays true when cellBuilder is set alongside value.
      final widgetValCol = MzColumn(
        id: 'wv',
        value: (r) => r,
        cellBuilder: (context, cell) => const SizedBox(height: 60),
      );
      expect(widgetValCol.drivesRowHeight, isTrue);

      // displayLeaves is unmodifiable.
      final plan = MzColumnPlan(const [MzColumn(id: 'a'), MzColumn(id: 'b')]);
      expect(
        () => plan.displayLeaves.add(const MzColumn(id: 'c')),
        throwsUnsupportedError,
      );

      // setMinimized respects MzColumnAction.minimize.
      final noMin = MzColumnPlan([
        MzColumn(
          id: 'locked',
          actions: MzColumnAction.defaults.difference({
            MzColumnAction.minimize,
          }),
        ),
      ]);
      final hiding = MzColumnHiding(onChanged: (_) {});
      expect(hiding.setMinimized(noMin, 'locked', minimized: true), isFalse);
    });

    testWidgets('MzColumnType.boolean uses localized checked semantics text', (
      tester,
    ) async {
      final col = MzColumn(
        id: 'b',
        type: MzColumnType.boolean(value: (r) => r == 0),
      );
      late String spokenTrue;
      late String spokenFalse;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            _CustomBooleanStringsDelegate(),
            DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) {
              spokenTrue = col.semanticsText!(context, 0)!;
              spokenFalse = col.semanticsText!(context, 1)!;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(spokenTrue, 'oui');
      expect(spokenFalse, 'non');
    });
  });
}

class _CustomBooleanStrings extends DefaultMzTableLocalizations {
  const _CustomBooleanStrings();
  @override
  String get cellChecked => 'oui';
  @override
  String get cellNotChecked => 'non';
}

class _CustomBooleanStringsDelegate
    extends LocalizationsDelegate<MzTableLocalizations> {
  const _CustomBooleanStringsDelegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<MzTableLocalizations> load(Locale locale) async =>
      const _CustomBooleanStrings();
  @override
  bool shouldReload(
    covariant LocalizationsDelegate<MzTableLocalizations> old,
  ) => false;
}
