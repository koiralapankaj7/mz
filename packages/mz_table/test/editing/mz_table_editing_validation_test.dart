import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/table_harness.dart';

class _Item {
  _Item(this.id, this.qty);
  final int id;
  int qty;
}

const _warningColor = Color(0xffff8800);

const _infoColor = Color(0xff0088ff);

/// Runs of [_validateQty].
var _checks = 0;

/// Negative: an error (a plain String). Over 100: a warning. Zero: an
/// info.
Object? _validateQty(int row, Object? value) {
  _checks++;
  final qty = value! as int;
  if (qty < 0) return 'Must not be negative';
  if (qty > 100) return MzValidation.warning('Over 100 ($qty)');
  if (qty == 0) return const MzValidation.info('Zero');
  return null;
}

MzColumn _qty(
  List<_Item> Function() items, {
  Object? Function(int row, Object? value)? validate = _validateQty,
}) => MzColumn(
  id: 'qty',
  title: 'Qty',
  width: const MzColumnWidth.fixed(120),
  text: (i) => '${items()[i].qty}',
  value: (i) => items()[i].qty,
  parse: int.parse,
  validate: validate,
  editor: textEditor,
);

/// The app: it writes each committed value and keeps its results.
late EditApp _app;

/// A table of [items] (read through [rows] when given, so the app can
/// replace the list) with [columns] (a [_qty] when null).
Future<MzTableController> _pump(
  WidgetTester tester,
  List<_Item> items, {
  List<_Item> Function()? rows,
  List<MzColumn>? columns,
  MzEditMode editMode = MzEditMode.cell,
  MzRowValidator? validateRow,
  MzCellTooltips? tooltips,
}) async {
  final read = rows ?? () => items;
  final cols = columns ?? [_qty(read)];
  final controller = MzTableController();
  addTearDown(controller.dispose);
  _app = EditApp(
    mode: editMode,
    write: (id, values) {
      if (values['qty'] case final int qty) {
        read().firstWhere((i) => i.id == id).qty = qty;
      }
    },
  );
  addTearDown(_app.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 300,
            child: MzTableTheme(
              data: const MzTableThemeData(
                dataRowHeight: 30,
                cellTheme: MzTableCellThemeData(
                  warningColor: _warningColor,
                  infoColor: _infoColor,
                ),
              ),
              child: _app.listen(
                () => MzTable.builder(
                  rowCount: read().length,
                  // The app's list: a new one is new rows (the rows stamp).
                  dataVersion: read(),
                  rowKey: (i) => read()[i].id,
                  indexOfRowKey: (key) => read().indexWhere((i) => i.id == key),
                  columns: cols,
                  controller: controller,
                  tooltips: tooltips,
                  editing: MzTableEditing(
                    mode: editMode,
                    validateRow: validateRow,
                    onEdit: _app.onEdit,
                    pending: _app.pending,
                    errors: _app.errors,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return controller;
}

/// Opens the editor of [row] and submits [text].
Future<void> _enter(
  WidgetTester tester,
  MzTableController controller,
  List<_Item> items,
  int row,
  String text,
) async {
  controller.cursor.value = MzCellPosition(
    row: row,
    rowKey: items[row].id,
    column: 'qty',
    active: true,
  );
  await tester.pump();
  await tester.enterText(find.byType(EditableText), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
}

/// Code leaves the edit (legacy's `cursor.clear`).
Future<void> _leave(WidgetTester tester, MzTableController controller) async {
  controller.cursor.value = null;
  await tester.pump();
}

PaintPattern _frame(Color color) =>
    paints..rect(color: color, style: PaintingStyle.stroke);

class _S1Item {
  _S1Item(this.id, this.qty);
  final int id;
  int qty;
}

const _s1Negative = 'Must not be negative';

List<MzColumn> _s1Columns(
  List<_S1Item> items, {
  Object? Function(int row, Object? value)? validate,
}) => [
  MzColumn(
    id: 'qty',
    title: 'Qty',
    width: const MzColumnWidth.fixed(120),
    text: (i) => '${items[i].qty}',
    value: (i) => items[i].qty,
    parse: int.parse,
    validate:
        validate ?? (row, value) => (value! as int) < 0 ? _s1Negative : null,
    editor: textEditor,
  ),
];

/// The app: it writes each committed value and keeps its results.
late EditApp _s1App;

Future<MzTableController> _s1Pump(
  WidgetTester tester,
  List<_S1Item> items, {
  bool cellNavigation = false,
  MzEditMode editMode = MzEditMode.cell,
  List<MzColumn>? columns,
}) async {
  final shown = columns ?? _s1Columns(items);
  final controller = MzTableController();
  addTearDown(controller.dispose);
  _s1App = EditApp(
    mode: editMode,
    write: (id, values) {
      if (values['qty'] case final int qty) {
        items.firstWhere((i) => i.id == id).qty = qty;
      }
    },
  );
  addTearDown(_s1App.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 300,
            child: MzTableTheme(
              data: const MzTableThemeData(dataRowHeight: 30),
              child: _s1App.listen(
                () => MzTable.builder(
                  rowCount: items.length,
                  rowKey: (i) => items[i].id,
                  indexOfRowKey: (key) => items.indexWhere((i) => i.id == key),
                  columns: shown,
                  controller: controller,
                  navigation: cellNavigation
                      ? const MzTableNavigation.cells()
                      : null,
                  editing: MzTableEditing(
                    mode: editMode,
                    onEdit: _s1App.onEdit,
                    pending: _s1App.pending,
                    errors: _s1App.errors,
                  ),
                  // Hover messages come with the tooltips.
                  tooltips: const MzCellTooltips(),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return controller;
}

void _s1Activate(MzTableController controller, List<_S1Item> items, int row) =>
    controller.cursor.value = MzCellPosition(
      row: row,
      rowKey: items[row].id,
      column: 'qty',
      active: true,
    );

bool _s1IsAt(MzTableController controller, int row) =>
    controller.cursor.value?.row == row &&
    controller.cursor.value?.column == 'qty' &&
    controller.cursor.value!.active;

/// Opens the editor of [row] and submits [text], which validation
/// rejects.
Future<void> _s1EnterInvalid(
  WidgetTester tester,
  MzTableController controller,
  List<_S1Item> items,
  int row, [
  String text = '-5',
]) async {
  _s1Activate(controller, items, row);
  await tester.pump();
  await tester.enterText(find.byType(EditableText), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
  // Refused: the editor stays, nothing is reported.
  expect(_s1IsAt(controller, row), isTrue);
  expect(_s1Committed, isEmpty);
}

/// The values the table reported committed.
List<MzCellEditEnd> get _s1Committed => [
  for (final e in _s1App.ends)
    if (!e.cancelled) e,
];

final _s2Columns = <MzColumnNode>[
  for (final id in ['a', 'b', 'c'])
    MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(editColumnWidth),
      text: (row) => '$id$row',
      editor: textEditor,
      // Digits only.
      validate: (row, value) =>
          RegExp(r'^\d*$').hasMatch('$value') ? null : 'digits only',
    ),
];

MzCellPosition _s3At(int row, Object column, {bool active = false}) =>
    MzCellPosition(row: row, rowKey: row, column: column, active: active);

class _S4Item {
  _S4Item(this.id, this.name);
  final int id;
  String name;
}

List<MzColumnNode> _s4Columns(List<_S4Item> items, {required bool edit}) => [
  MzColumn(
    id: 'id',
    width: const MzColumnWidth.fixed(80),
    value: (i) => items[i].id,
  ),
  MzColumn(
    id: 'name',
    width: const MzColumnWidth.fixed(150),
    text: (i) => items[i].name,
    value: (i) => items[i].name,
    editor: edit ? textEditor : null,
  ),
];

class _S4Host extends StatefulWidget {
  const _S4Host({
    required this.controller,
    required this.items,
    required this.navigation,
    required this.mode,
    this.onEdit,
  });

  final MzTableController controller;
  final List<_S4Item> items;
  final bool navigation;
  final MzEditMode mode;
  final ValueChanged<MzCellEditEvent>? onEdit;

  @override
  State<_S4Host> createState() => _S4HostState();
}

class _S4HostState extends State<_S4Host> {
  bool edit = true;
  bool shown = true;

  void setEdit({required bool value}) => setState(() => edit = value);
  void setShown({required bool value}) => setState(() => shown = value);

  /// The app writes each value the user commits, in place.
  void _onEdit(MzCellEditEvent event) {
    widget.onEdit?.call(event);
    final items = widget.items;
    switch (event) {
      case MzCellEditEnd(cancelled: false) when widget.mode == MzEditMode.cell:
        items[event.row].name = event.value! as String;
      case MzRowEditEnd(cancelled: false):
        if (event.values['name'] case final String name) {
          items[event.row].name = name;
        }
      default:
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 400,
            child: !shown
                ? const SizedBox.shrink()
                : MzTable.builder(
                    rowCount: items.length,
                    rowKey: (i) => items[i].id,
                    indexOfRowKey: (key) => key as int,
                    columns: _s4Columns(items, edit: edit),
                    itemExtent: editRowHeight,
                    controller: widget.controller,
                    navigation: widget.navigation
                        ? const MzTableNavigation.cells()
                        : null,
                    editing: MzTableEditing(mode: widget.mode, onEdit: _onEdit),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The center of the name cell four rows below the open editor's.
Offset _s4FourRowsDown(WidgetTester tester) =>
    tester.getCenter(find.byType(EditableText)) +
    const Offset(0, editRowHeight * 4);

void _s4Activate(MzTableController controller, int row) =>
    controller.cursor.value = MzCellPosition(
      row: row,
      rowKey: row,
      column: 'name',
      active: true,
    );

void _s4EndEdit(MzTableController controller) {
  final at = controller.cursor.value;
  if (at != null) controller.cursor.value = at.copyWith(active: false);
}

bool _s4Active(MzTableController controller) =>
    controller.cursor.value?.active ?? false;

void main() {
  group('mz_table_editing_validation_test', () {
    setUp(() => _checks = 0);

    test('of reads null, a String and a result', () {
      expect(MzValidation.of(null), isNull);
      expect(MzValidation.of('No'), const MzValidation.error('No'));
      const warning = MzValidation.warning('Over');
      expect(MzValidation.of(warning), same(warning));
      expect(warning.isError, isFalse);
      expect(const MzValidation.info('i').severity, MzValidationSeverity.info);
      expect(const MzValidation.error('e').isError, isTrue);
    });

    test('another answer is a bug of the validator', () {
      expect(() => MzValidation.of(42), throwsAssertionError);
    });

    test('equal by message and severity', () {
      expect(
        const MzValidation('m', MzValidationSeverity.warning),
        const MzValidation.warning('m'),
      );
      expect(
        const MzValidation.warning('m'),
        isNot(const MzValidation.error('m')),
      );
    });

    testWidgets('a String still means an error that blocks the edit', (
      tester,
    ) async {
      final items = [_Item(1, 3)];
      final controller = await _pump(tester, items);
      await _enter(tester, controller, items, 0, '-5');
      expect(items[0].qty, 3);
      // Refused: not reported; the editor stays open for a correction and
      // shows why.
      expect(_app.ends, isEmpty);
      expect(find.text('Must not be negative'), findsOneWidget);
      expect(find.byType(EditableText), findsOneWidget);
    });

    testWidgets('a warning lets the edit commit and marks the cell', (
      tester,
    ) async {
      final items = [_Item(1, 3)];
      final controller = await _pump(tester, items);
      await _enter(tester, controller, items, 0, '150');
      expect(items[0].qty, 150);
      expect(
        _app.ends.last.validation,
        const MzValidation.warning('Over 100 (150)'),
      );
      expect(
        _app.errors[1]?['qty'],
        const MzValidation.warning('Over 100 (150)'),
      );
      await _leave(tester, controller);
      expect(find.byType(EditableText), findsNothing);
      expect(renderRow(tester, dataRow(0)), _frame(_warningColor));
      // A fine value takes the mark away.
      await _enter(tester, controller, items, 0, '7');
      expect(_app.ends.last.validation, isNull);
      expect(_app.errors, isEmpty);
      await _leave(tester, controller);
      expect(renderRow(tester, dataRow(0)), isNot(_frame(_warningColor)));
    });

    testWidgets('an info commits and frames the cell in the info colour', (
      tester,
    ) async {
      final items = [_Item(1, 3)];
      final controller = await _pump(tester, items);
      await _enter(tester, controller, items, 0, '0');
      expect(items[0].qty, 0);
      await _leave(tester, controller);
      expect(_app.errors[1]?['qty'], const MzValidation.info('Zero'));
      expect(renderRow(tester, dataRow(0)), _frame(_infoColor));
    });

    testWidgets('a warning shows to screen readers', (tester) async {
      final semantics = tester.ensureSemantics();
      final items = [_Item(1, 3)];
      final controller = await _pump(tester, items);
      await _enter(tester, controller, items, 0, '150');
      await _leave(tester, controller);
      // An editable cell says so after its message.
      expect(
        find.semantics.byPredicate(
          (node) =>
              node.label == '150' &&
              node.hint ==
                  'Qty, row 1 of 1, column 1 of 1, Warning: Over 100 (150), '
                      'editable',
        ),
        findsOne,
      );
      semantics.dispose();
    });

    testWidgets(
      'with cell tooltips, a warning shows on hover',
      // A cell shows its validation message on hover with the cell tooltips
      // feature (MzCellTooltips), as a cell's tooltip; the screen reader
      // hears it without (the case above).
      (tester) async {
        final items = [_Item(1, 3)];
        final controller = await _pump(
          tester,
          items,
          tooltips: const MzCellTooltips(),
        );
        await _enter(tester, controller, items, 0, '150');
        await _leave(tester, controller);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(290, 290));
        await mouse.moveTo(
          tester.getTopLeft(dataRow(0)) + const Offset(60, 15),
        );
        // The frame that puts the tooltip's anchor over the cell, then the
        // wait (as a RawTooltip under a resting mouse, blueprint 2.16).
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Warning: Over 100 (150)'), findsOneWidget);
      },
    );

    testWidgets('Escape drops a warning with the edit it cancels', (
      tester,
    ) async {
      final items = [_Item(1, 3)];
      final controller = await _pump(tester, items, editMode: MzEditMode.row);
      controller.cursor.value = const MzCellPosition(
        row: 0,
        rowKey: 1,
        column: 'qty',
        active: true,
      );
      await tester.pump();
      await tester.enterText(find.byType(EditableText), '150');
      // Tab stages the value and keeps the row open (it wraps to the cell).
      await sendKey(tester, LogicalKeyboardKey.tab);
      expect(_app.errors[1]?['qty']?.severity, MzValidationSeverity.warning);
      expect(_app.isEmpty, isFalse);
      await sendKey(tester, LogicalKeyboardKey.escape);
      // The row's end, cancelled: the app drops its values and results.
      expect(_app.rowEnds.single.cancelled, isTrue);
      expect(_app.errors, isEmpty);
      expect(items[0].qty, 3);
    });

    testWidgets("a row warning comes with the row's end, which the app "
        'writes', (tester) async {
      final items = [_Item(1, 3), _Item(2, 4)];
      final controller = await _pump(
        tester,
        items,
        columns: [_qty(() => items, validate: null)],
        editMode: MzEditMode.row,
        validateRow: (row, values) => (values['qty']! as int) > 50
            ? const MzValidation.warning('Large order')
            : null,
      );
      await _enter(tester, controller, items, 0, '60');
      await tester.pump();
      expect(
        _app.rowEnds.single.validation,
        const MzValidation.warning('Large order'),
      );
      expect(items[0].qty, 60);
      expect(_app.isEmpty, isTrue);
    });

    testWidgets('a row error keeps the row staged by the app', (tester) async {
      final items = [_Item(1, 3)];
      final controller = await _pump(
        tester,
        items,
        columns: [_qty(() => items, validate: null)],
        editMode: MzEditMode.row,
        validateRow: (row, values) =>
            (values['qty']! as int) > 50 ? 'Too large' : null,
      );
      await _enter(tester, controller, items, 0, '60');
      await tester.pump();
      expect(
        _app.rowEnds.single.validation,
        const MzValidation.error('Too large'),
      );
      expect(items[0].qty, 3);
      expect(_app.valueOf(1, 'qty'), 60);
      expect(_app.rowErrorOf(1), 'Too large');
    });

    testWidgets('without validators an edit creates no validation state', (
      tester,
    ) async {
      final items = [_Item(1, 3)];
      final controller = await _pump(
        tester,
        items,
        columns: [_qty(() => items, validate: null)],
      );
      await _enter(tester, controller, items, 0, '9');
      expect(items[0].qty, 9);
      expect(_app.ends.last.validation, isNull);
      expect(_app.errors, isEmpty);
    });

    group("results are the app's", () {
      testWidgets('an undo, a redo or an app update checks nothing in the '
          'table', (tester) async {
        // The app's rows: an edit, an undo, a redo or an update is a new
        // list it rebuilds the table with.
        var lines = [_Item(1, 7), _Item(2, 8)];
        final controller = await _pump(tester, lines, rows: () => lines);
        await _enter(tester, controller, lines, 0, '150');
        expect(lines[0].qty, 150);
        expect(_checks, 1);
        await _leave(tester, controller);
        Future<void> put(List<_Item> next) async {
          lines = next;
          _app.discard();
          await tester.pump();
        }

        final edited = [for (final l in lines) _Item(l.id, l.qty)];
        // An undo, a redo, then an app update of the other row.
        await put([_Item(1, 7), _Item(2, 8)]);
        await put(edited);
        await put([edited[0], _Item(2, 300)]);
        expect(lines.map((l) => l.qty), [150, 300]);
        expect(columnTexts(tester, 'qty'), ['150', '300']);
        expect(_checks, 1);
      });

      testWidgets('a result the app keeps follows its row by key as the rows '
          'move', (tester) async {
        var lines = [_Item(1, 7), _Item(2, 150)];
        await _pump(tester, lines, rows: () => lines);
        _app.setValidation(2, 'qty', const MzValidation.warning('Over 100'));
        await tester.pump();
        // The validation frame.
        void expectMarked(int row, {required bool marked}) {
          final mark = _frame(_warningColor);
          expect(renderRow(tester, dataRow(row)), marked ? mark : isNot(mark));
        }

        expectMarked(0, marked: false);
        expectMarked(1, marked: true);
        lines = [lines[1], lines[0]];
        _app.discard();
        await tester.pump();
        expect(columnTexts(tester, 'qty'), ['150', '7']);
        expectMarked(0, marked: true);
        expectMarked(1, marked: false);
        expect(_checks, 0);
      });
    });
  });
  group('mz_table_editing_error_test', () {
    group('Escape drops the refused value with the edit it cancels', () {
      testWidgets('in a table without cell navigation', (tester) async {
        final items = [_S1Item(1, 3)];
        final controller = await _s1Pump(tester, items);
        await _s1EnterInvalid(tester, controller, items, 0);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.text(_s1Negative), findsNothing);
        // Leaving the restored editor keeps the cell clean.
        controller.cursor.value = null;
        await tester.pump();
        expect(_s1Committed, isEmpty);
        expect(_s1App.errors, isEmpty);
        expect(items[0].qty, 3);
      });

      testWidgets('in a table with cell navigation', (tester) async {
        final items = [_S1Item(1, 3)];
        final controller = await _s1Pump(tester, items, cellNavigation: true);
        await _s1EnterInvalid(tester, controller, items, 0);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(controller.cursor.value?.active ?? false, isFalse);
        expect(find.text(_s1Negative), findsNothing);
        expect(_s1Committed, isEmpty);
      });

      testWidgets('in a row edit whose invalid value never staged', (
        tester,
      ) async {
        final items = [_S1Item(1, 3)];
        final controller = await _s1Pump(
          tester,
          items,
          editMode: MzEditMode.row,
        );
        await _s1EnterInvalid(tester, controller, items, 0, 'abc');
        expect(_s1App.isEmpty, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(controller.cursor.value?.active ?? false, isFalse);
        expect(find.byType(EditableText), findsNothing);
        expect(_s1App.isEmpty, isTrue);
        expect(_s1App.errors, isEmpty);
      });

      testWidgets("the value the cell keeps keeps the app's warning", (
        tester,
      ) async {
        const large = MzValidation.warning('Large');
        final items = [_S1Item(1, 3)];
        final columns = _s1Columns(
          items,
          validate: (row, value) => switch (value! as int) {
            < 0 => _s1Negative,
            > 100 => large,
            _ => null,
          },
        );
        final controller = await _s1Pump(tester, items, columns: columns);
        _s1Activate(controller, items, 0);
        await tester.pump();
        await tester.enterText(find.byType(EditableText), '150');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(items[0].qty, 150);
        expect(_s1App.ends.last.validation, large);
        expect(_s1App.errors[1]?['qty'], large);
        _s1App.events.clear();
        await _s1EnterInvalid(tester, controller, items, 0);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(items[0].qty, 150);
        expect(_s1App.errors[1]?['qty'], large);
      });

      // Code leaving it reports nothing; the draft goes with the edit (audit
      // 8, R2: no draft while the cursor is not active; this case asserted
      // the controller kept the text).
      testWidgets('code leaving an invalid edit drops its text', (
        tester,
      ) async {
        final items = [_S1Item(1, 3)];
        final controller = await _s1Pump(tester, items);
        await _s1EnterInvalid(tester, controller, items, 0);
        controller.cursor.value = null;
        await tester.pump();
        expect(_s1Committed, isEmpty);
        expect(controller.draft.cell, isNull);
        expect(items[0].qty, 3);
      });
    });

    group('a click away from an invalid entry keeps its editor', () {
      for (final navigation in [false, true]) {
        testWidgets('on another row, cellNavigation: $navigation', (
          tester,
        ) async {
          final items = [_S1Item(1, 3), _S1Item(2, 4), _S1Item(3, 5)];
          final controller = await _s1Pump(
            tester,
            items,
            cellNavigation: navigation,
          );
          _s1Activate(controller, items, 0);
          await tester.pump();
          await tester.enterText(find.byType(EditableText), '-5');
          await tester.pump();
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.removePointer);
          Future<void> click(Offset at) async {
            await mouse.down(at);
            await mouse.up();
            await tester.pumpAndSettle();
          }

          await click(tester.getTopLeft(dataRow(2)) + const Offset(60, 15));
          expect(_s1IsAt(controller, 0), isTrue);
          expect(find.text(_s1Negative), findsOneWidget);
          expect(editorText(tester), '-5');
          expect(items[0].qty, 3);
          // The editor has the focus back, to correct the value.
          expect(
            tester.widget<EditableText>(editorField).focusNode.hasFocus,
            isTrue,
          );

          // A valid value lets the click move on.
          await tester.enterText(find.byType(EditableText), '7');
          await tester.pump();
          await click(tester.getTopLeft(dataRow(2)) + const Offset(60, 15));
          expect(items[0].qty, 7);
          expect(_s1IsAt(controller, 0), isFalse);
          expect(find.text(_s1Negative), findsNothing);
        });
      }

      testWidgets('outside the table', (tester) async {
        final items = [_S1Item(1, 3)];
        final controller = MzTableController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Column(
                children: [
                  const SizedBox(
                    width: 200,
                    child: TextField(key: Key('other')),
                  ),
                  SizedBox(
                    width: 300,
                    height: 200,
                    child: MzTable.builder(
                      rowCount: items.length,
                      rowKey: (i) => items[i].id,
                      columns: _s1Columns(items),
                      controller: controller,
                      navigation: const MzTableNavigation.cells(),
                      editing: MzTableEditing(
                        onEdit: onCommit(
                          (e) => items[e.row].qty = e.value! as int,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        _s1Activate(controller, items, 0);
        await tester.pump();
        final editor = find.descendant(
          of: find.byType(MzTable),
          matching: find.byType(EditableText),
        );
        await tester.enterText(editor, '-5');
        await tester.pump();
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.down(tester.getCenter(find.byKey(const Key('other'))));
        await mouse.up();
        await tester.pumpAndSettle();
        expect(_s1IsAt(controller, 0), isTrue);
        expect(tester.widget<EditableText>(editor).controller.text, '-5');
        expect(find.text(_s1Negative), findsOneWidget);
        expect(items[0].qty, 3);
      });
    });

    testWidgets('the editor shows its error below the cell while it has text', (
      tester,
    ) async {
      final items = [_S1Item(1, 3)];
      final controller = await _s1Pump(tester, items);
      await _s1EnterInvalid(tester, controller, items, 0);
      final message = find.text(_s1Negative);
      expect(message, findsOneWidget);
      expect(
        tester.getTopLeft(message).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(dataRow(0)).dy),
      );
      // A valid value takes it away.
      await tester.enterText(find.byType(EditableText), '4');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.text(_s1Negative), findsNothing);
    });

    testWidgets('hovering a painted cell with an error shows the error', (
      tester,
    ) async {
      final items = [_S1Item(1, 3)];
      await _s1Pump(tester, items);
      // The app's check of its data.
      _s1App.setValidation(1, 'qty', const MzValidation.error(_s1Negative));
      await tester.pump();
      expect(find.byType(EditableText), findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(290, 290));
      await mouse.moveTo(tester.getTopLeft(dataRow(0)) + const Offset(60, 15));
      // The frame that puts the tooltip's anchor over the cell, then the
      // wait (as a RawTooltip under a resting mouse, blueprint 2.16).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text(_s1Negative), findsOneWidget);
    });

    testWidgets('screen readers hear the error of a painted cell', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final items = [_S1Item(1, 3), _S1Item(2, 4)];
      await _s1Pump(tester, items);
      // The app's check of its data.
      _s1App.setValidation(1, 'qty', const MzValidation.error(_s1Negative));
      await tester.pump();
      // An editable cell says so last.
      expect(
        find.semantics.byPredicate(
          (node) =>
              node.label == '3' &&
              node.hint ==
                  'Qty, row 1 of 2, column 1 of 1, $_s1Negative, editable',
        ),
        findsOne,
      );
      expect(
        find.semantics.byPredicate(
          (node) =>
              node.label == '4' &&
              node.hint == 'Qty, row 2 of 2, column 1 of 1, editable',
        ),
        findsOne,
      );
      semantics.dispose();
    });
  });
  group('mz_table_editing_enter_mode_invalid_test', () {
    for (final mode in [MzEditMode.cell, MzEditMode.batch]) {
      for (final move in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.tab,
      ]) {
        testWidgets(
          '${mode.name}: type x (invalid), ${move.keyLabel}: the edit '
          'stays with its text',
          (tester) async {
            final edits = <MzCellEditEnd>[];
            final controller = MzTableController();
            addTearDown(controller.dispose);
            await pumpTable(
              tester,
              MzTable.builder(
                rowCount: 10,
                rowKey: (i) => i, // audit 6: editing asserts keys
                columns: _s2Columns,
                itemExtent: editRowHeight,
                controller: controller,
                navigation: const MzTableNavigation.cells(),
                editing: MzTableEditing(
                  mode: mode,
                  onEdit: onCommit(edits.add, mode: mode),
                ),
              ),
            );
            await tapCell(tester, 2, 'a');
            await sendKey(tester, LogicalKeyboardKey.keyX);
            expect(controller.cursor.value?.active, isTrue);
            await sendKey(tester, move);
            final cursor = controller.cursor.value!;
            expect(edits, isEmpty);
            expect(
              (cursor.active, cursor.row, cursor.column),
              (true, 2, 'a'),
              reason: 'an invalid typed value moved on',
            );
            expect(editorText(tester), 'x');
            // Refused, so not reported: the editor shows why.
            expect(find.text('digits only'), findsOneWidget);
          },
          variant: TargetPlatformVariant.only(TargetPlatform.linux),
        );
      }
    }
  });
  group('mz_table_editing_disabled_test', () {
    // Every edit event the table reports (the app would stage or write
    // the committed ones).
    Future<(MzTableController, List<MzCellEditEvent>, StateSetter)> pump(
      WidgetTester tester,
      Set<int> locked, {
      MzEditMode mode = MzEditMode.cell,
    }) async {
      final c = MzTableController();
      addTearDown(c.dispose);
      final edits = <MzCellEditEvent>[];
      late StateSetter setOuter;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            setOuter = setState;
            return MzTable.builder(
              rowCount: 5,
              rowKey: (i) => i,
              controller: c,
              columns: editColumns,
              itemExtent: editRowHeight,
              style: MzTableStyle(
                row: (i) => locked.contains(i)
                    ? const MzRowStyle(enabled: false)
                    : null,
              ),
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(mode: mode, onEdit: edits.add),
            );
          },
        ),
      );
      return (c, edits, setOuter);
    }

    testWidgets('taps, F2 and typing on a disabled row open no editor', (
      tester,
    ) async {
      final (c, _, _) = await pump(tester, {2});
      await tapCell(tester, 2, 'a');
      await tapCell(tester, 2, 'a');
      await tester.pump();
      expect(find.byType(EditableText), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.pump();
      expect(find.byType(EditableText), findsNothing);
      expect(c.cursor.value?.active ?? false, isFalse);
    });

    testWidgets('code activating a cell of a disabled row opens no editor', (
      tester,
    ) async {
      final (c, edits, _) = await pump(tester, {2});
      c.cursor.value = _s3At(2, 'a', active: true);
      await tester.pump();
      await tester.pump();
      expect(find.byType(EditableText), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.byType(EditableText), findsNothing);
      expect(edits, isEmpty);
    });

    for (final mode in MzEditMode.values) {
      testWidgets('${mode.name} mode: a row disabled while its cell is edited '
          'ends the edit, writing nothing', (tester) async {
        final locked = <int>{};
        final (c, edits, setOuter) = await pump(tester, locked, mode: mode);
        c.cursor.value = _s3At(2, 'a', active: true);
        await tester.pump();
        await tester.pump();
        expect(find.byType(EditableText), findsOneWidget);
        await tester.enterText(find.byType(EditableText), 'typed');
        // The app locks row 2 (another user took it; a save is in flight).
        setOuter(() => locked.add(2));
        await tester.pump();
        await tester.pump();
        expect(find.byType(EditableText), findsNothing);
        // R21: the cursor keeps the address code set (legacy cleared its
        // active flag); the row's cell shows no editor.
        expect(c.cursor.value, _s3At(2, 'a', active: true));
        // The app's doing: the edit is dropped, nothing is reported.
        expect(edits.whereType<MzCellEditEnd>(), isEmpty);
        expect(edits.whereType<MzRowEditEnd>(), isEmpty);
      });
    }

    for (final (name, column) in [
      ('row-number', MzColumn.rowNumberId),
      ('drag handle', MzRowReordering.handleColumnId),
      ('checkbox', 'select'),
    ]) {
      testWidgets('the $name column never edits, even with an editor for '
          'every column', (tester) async {
        final c = MzTableController();
        addTearDown(c.dispose);
        final edits = <MzCellEditEnd>[];
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 5,
            rowKey: (i) => i,
            controller: c,
            itemExtent: editRowHeight,
            columns: [
              if (column == MzColumn.rowNumberId) MzColumn.rowNumber(),
              ...editColumns,
            ],
            navigation: const MzTableNavigation.cells(),
            selection: column == 'select'
                ? MzTableSelection.rows(
                    selected: MzSelectedRows.none,
                    onChanged: (_) {},
                    checkboxColumn: const MzCheckboxColumn(),
                  )
                : null,
            rowReordering: column == MzRowReordering.handleColumnId
                ? MzRowReordering(onReorder: (_) {}, pickup: MzRowPickup.handle)
                : null,
            editing: MzTableEditing(
              editorFor: (_) => textEditor,
              onEdit: onCommit(edits.add),
            ),
          ),
        );
        // The table takes the keyboard on the feature column's cell.
        await tapCell(tester, 2, 'c');
        c.cursor.value = MzCellPosition(
          row: 2,
          rowKey: 2,
          column: column,
          byKeyboard: true,
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pump();
        await tester.pump();
        c.cursor.value = _s3At(2, column, active: true);
        await tester.pump();
        await tester.pump();
        expect(find.byType(EditableText), findsNothing);
        expect(edits, isEmpty);
        // Control: the data cells edit.
        c.cursor.value = _s3At(2, 'a', active: true);
        await tester.pump();
        await tester.pump();
        expect(find.byType(EditableText), findsOneWidget);
      });
    }
  });
  group('mz_table_editing_editor_off_test', () {
    for (final navigation in [true, false]) {
      for (final then in ['tap', 'endEdit', 'activate', 'table away']) {
        testWidgets('editor taken away, then $then '
            '(cellNavigation: $navigation)', (tester) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);
          final items = [for (var i = 0; i < 20; i++) _S4Item(i, 'Name $i')];
          await tester.pumpWidget(
            _S4Host(
              controller: controller,
              items: items,
              navigation: navigation,
              mode: MzEditMode.cell,
            ),
          );
          _s4Activate(controller, 2);
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(EditableText), 'Typed');
          await tester.pump();
          final below = _s4FourRowsDown(tester);
          final host = tester.state<_S4HostState>(find.byType(_S4Host))
            ..setEdit(value: false);
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.byType(EditableText), findsNothing);
          // The edit ended with its editor: the typed text was not
          // written (the app commits first when it wants it kept). R21:
          // the cursor keeps the address code set; the open edit is a
          // read, and no cell shows an editor for it.
          expect(_s4Active(controller), isTrue);
          expect(items[2].name, 'Name 2');
          switch (then) {
            case 'tap':
              await tester.tapAt(below, kind: PointerDeviceKind.mouse);
              await tester.pumpAndSettle();
            case 'endEdit':
              _s4EndEdit(controller);
              await tester.pumpAndSettle();
            case 'activate':
              host.setEdit(value: true);
              await tester.pumpAndSettle();
              _s4Activate(controller, 6);
              await tester.pumpAndSettle();
              expect(find.byType(EditableText), findsOneWidget);
              // The new editor starts from its own cell's text.
              expect(editorText(tester), 'Name 6');
              _s4EndEdit(controller);
              await tester.pumpAndSettle();
            case 'table away':
              host.setShown(value: false);
              await tester.pumpAndSettle();
              _s4EndEdit(controller);
              await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
          expect(items[2].name, 'Name 2');
          expect(items[6].name, 'Name 6');
        });
      }
    }

    testWidgets('an editor taken away is dropped: nothing is reported', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final items = [for (var i = 0; i < 20; i++) _S4Item(i, 'Name $i')];
      final ends = <MzCellEditEvent>[];
      // The cursor's listeners (a toolbar's Save and Discard) are not told
      // as the table builds: they read the cursor as they build.
      final heard = <SchedulerPhase>[];
      await tester.pumpWidget(
        _S4Host(
          controller: controller,
          items: items,
          navigation: true,
          mode: MzEditMode.cell,
          onEdit: ends.add,
        ),
      );
      _s4Activate(controller, 2);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'Typed');
      await tester.pump();
      ends.clear();
      void listener() => heard.add(SchedulerBinding.instance.schedulerPhase);
      controller.cursor.addListener(listener);
      addTearDown(() => controller.cursor.removeListener(listener));
      tester.state<_S4HostState>(find.byType(_S4Host)).setEdit(value: false);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(EditableText), findsNothing);
      expect(items[2].name, 'Name 2');
      // Columns given to the widget, the app's own doing: nothing is
      // reported; the controller keeps the draft.
      await tester.pump();
      expect(ends, isEmpty);
      final draft = controller.draft;
      expect((draft.cell?.rowKey, draft.cell?.column), (2, 'name'));
      expect(draft.text?.text, 'Typed');
      // No listener heard the cursor as the table built.
      expect(heard, isNot(contains(SchedulerPhase.persistentCallbacks)));
    });

    testWidgets('an editor that unmounts leaves no settle behind', (
      tester,
    ) async {
      // The edit stays open on a column that still edits while its editor
      // is rebuilt away and back: the editor mounted now commits.
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final items = [for (var i = 0; i < 20; i++) _S4Item(i, 'Name $i')];
      await tester.pumpWidget(
        _S4Host(
          controller: controller,
          items: items,
          navigation: true,
          mode: MzEditMode.cell,
        ),
      );
      _s4Activate(controller, 2);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'Kept');
      await tester.pump();
      await submitEditor(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(items[2].name, 'Kept');
    });

    testWidgets('a row edit whose editor goes ends unwritten', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final items = [for (var i = 0; i < 20; i++) _S4Item(i, 'Name $i')];
      await tester.pumpWidget(
        _S4Host(
          controller: controller,
          items: items,
          navigation: true,
          mode: MzEditMode.row,
        ),
      );
      _s4Activate(controller, 2);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'Typed');
      await tester.pump();
      final below = _s4FourRowsDown(tester);
      tester.state<_S4HostState>(find.byType(_S4Host)).setEdit(value: false);
      await tester.pump();
      expect(tester.takeException(), isNull);
      // R21: the cursor keeps its address; no editor shows for it.
      expect(_s4Active(controller), isTrue);
      expect(find.byType(EditableText), findsNothing);
      await tester.tapAt(below, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(items[2].name, 'Name 2');
    });

    test('MzValidation constructors work with runtime values', () {
      var msg = 'warn';
      final w = MzValidation(msg, MzValidationSeverity.warning);
      expect(w.message, 'warn');
      expect(w.severity, MzValidationSeverity.warning);
      msg = 'note';
      final info = MzValidation.info(msg);
      expect(info.message, 'note');
      expect(info.severity, MzValidationSeverity.info);
    });

    testWidgets(
      'checkbox editor in MzEditMode.row clears error border and popover '
      'when toggled from invalid to valid',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final events = <MzCellEditEvent>[];
        var accepted = false;
        var locked = true;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 2,
                rowKey: (i) => i,
                controller: ctrl,
                itemExtent: 40,
                navigation: const MzTableNavigation.cells(),
                editing: MzTableEditing(
                  mode: MzEditMode.row,
                  onEdit: (e) {
                    events.add(e);
                    if (e is MzRowEditEnd && !e.cancelled) {
                      if (e.values['ok'] case final bool v) {
                        rebuild(() => accepted = v);
                      }
                    }
                  },
                ),
                columns: [
                  MzColumn(
                    id: 'ok',
                    title: 'OK',
                    width: const MzColumnWidth.fixed(100),
                    type: MzColumnType.boolean(
                      value: (_) => accepted,
                      editable: true,
                      validate: (_, v) => v && locked ? 'Locked' : null,
                    ),
                  ),
                ],
              );
            },
          ),
        );

        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'ok',
          active: true,
        );
        await tester.pumpAndSettle();

        // A refused toggle shows the error popover.
        await tester.tap(find.byType(MzCellCheckboxEditor));
        await tester.pumpAndSettle();
        expect(ctrl.draft.error, 'Locked');
        expect(find.text('Locked'), findsOneWidget);

        // A toggle that is accepted clears the error state and dismisses the
        // popover immediately.
        locked = false;
        await tester.tap(find.byType(MzCellCheckboxEditor));
        await tester.pumpAndSettle();
        expect(ctrl.draft.value, isTrue);
        expect(ctrl.draft.error, isNull);
        expect(find.text('Locked'), findsNothing);
        expect(events.whereType<MzCellEditEnd>().last.value, isTrue);
      },
    );

    testWidgets(
      'validation error popover hides when cell scrolls horizontally out of '
      'table or vertically under sticky header and reappears on scroll back',
      (tester) async {
        final ctrl = MzTableController();
        final vScroll = ScrollController();
        final hScroll = ScrollController();
        addTearDown(ctrl.dispose);
        addTearDown(vScroll.dispose);
        addTearDown(hScroll.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 520,
                  height: 240,
                  child: Row(
                    children: [
                      const SizedBox(width: 200, child: Text('Sidebar')),
                      SizedBox(
                        width: 320,
                        height: 240,
                        child: MzTableTheme(
                          data: const MzTableThemeData(dataRowHeight: 36),
                          child: MzTable.builder(
                            rowCount: 30,
                            rowKey: (i) => i,
                            itemExtent: 36,
                            controller: ctrl,
                            verticalDetails: ScrollableDetails.vertical(
                              controller: vScroll,
                            ),
                            horizontalDetails: ScrollableDetails.horizontal(
                              controller: hScroll,
                            ),
                            navigation: const MzTableNavigation.cells(),
                            editing: MzTableEditing(onEdit: (_) {}),
                            columns: [
                              MzColumn(
                                id: 'id',
                                title: 'ID',
                                pin: MzColumnPin.leading,
                                width: const MzColumnWidth.fixed(60),
                                text: (i) => '$i',
                              ),
                              MzColumn(
                                id: 'qty',
                                title: 'Qty',
                                width: const MzColumnWidth.fixed(120),
                                text: (i) => '${i + 1}',
                                value: (i) => i + 1,
                                parse: int.parse,
                                validate: (_, v) => (v! as int) < 0
                                    ? 'Must not be negative'
                                    : null,
                                editor: textEditor,
                              ),
                              MzColumn(
                                id: 'notes',
                                title: 'Notes',
                                width: const MzColumnWidth.fixed(320),
                                text: (i) => 'Note $i',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        // Trigger validation error on row 0, qty column.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'qty',
          active: true,
        );
        await tester.pump();
        await tester.enterText(find.byType(EditableText), '-5');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(find.text('Must not be negative'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Must not be negative')).dx,
          greaterThanOrEqualTo(200),
          reason: 'error popover must stay inside the table, not over sidebar',
        );

        // 1. Horizontal scroll moves qty cell out of visible body region ->
        // error popover hides cleanly instead of floating over the sidebar.
        hScroll.jumpTo(160);
        await tester.pump();
        expect(find.text('Must not be negative'), findsNothing);

        // Scrolling horizontally back into view restores the error popover.
        hScroll.jumpTo(0);
        await tester.pump();
        expect(find.text('Must not be negative'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Must not be negative')).dx,
          greaterThanOrEqualTo(200),
        );

        // 2. Vertical scroll moves row 0 under the sticky header while still
        // mounted in cacheExtent -> error popover hides cleanly.
        vScroll.jumpTo(60);
        await tester.pump();
        expect(find.text('Must not be negative'), findsNothing);

        // Scrolling vertically back into view restores the error popover.
        vScroll.jumpTo(0);
        await tester.pump();
        expect(find.text('Must not be negative'), findsOneWidget);

        // 3. Unmounting while error popover is showing detaches cleanly.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'hot-swapping MzTable controller syncs validation error popover',
      (tester) async {
        final ctrlA = MzTableController();
        final ctrlB = MzTableController();
        addTearDown(ctrlA.dispose);
        addTearDown(ctrlB.dispose);

        final names = ['Ada', 'Lin', 'Max'];
        var activeController = ctrlB;
        late StateSetter rebuild;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MaterialApp(
                home: Material(
                  child: SizedBox(
                    width: 400,
                    height: 300,
                    child: MzTable.builder(
                      rowCount: names.length,
                      rowKey: (i) => i,
                      indexOfRowKey: (key) => key as int,
                      itemExtent: editRowHeight,
                      controller: activeController,
                      navigation: const MzTableNavigation.cells(),
                      columns: [
                        MzColumn(
                          id: 'name',
                          title: 'Name',
                          width: const MzColumnWidth.fixed(180),
                          text: (i) => names[i],
                          editor: (context, cell, draft) =>
                              MzCellTextEditor(cell: cell, draft: draft),
                          validate: (row, value) =>
                              value == 'BAD' ? 'Already Errored' : null,
                        ),
                      ],
                      editing: MzTableEditing(onEdit: (_) {}),
                    ),
                  ),
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        // 1. Trigger a validation error on ctrlB.
        _s4Activate(ctrlB, 0);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText), 'BAD');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.text('Already Errored'), findsOneWidget);

        // 2. Swap to ctrlA and open a clean edit on the same cell.
        rebuild(() => activeController = ctrlA);
        await tester.pumpAndSettle();
        _s4Activate(ctrlA, 0);
        await tester.pumpAndSettle();
        expect(find.text('Already Errored'), findsNothing);

        // 3. Swap back to ctrlB -> error popover reappears.
        rebuild(() => activeController = ctrlB);
        await tester.pumpAndSettle();
        expect(find.text('Already Errored'), findsOneWidget);
      },
    );

    testWidgets(
      'editable cellBuilder column paints validation error/warning/info '
      'frames when closed, repaints on errors-only updates, and suppresses '
      'the closed frame while its editor is open',
      (tester) async {
        const errorColor = Color(0xffcc1122);
        const warningColor = Color(0xffff8800);
        const infoColor = Color(0xff0088ff);
        final controller = MzTableController();
        addTearDown(controller.dispose);

        var errors = const <Object, Map<Object, MzValidation>>{};
        late StateSetter rebuild;

        for (final withStylePainter in [false, true]) {
          var row0Paints = 0;
          errors = const {};

          await tester.pumpWidget(
            MaterialApp(
              home: Material(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 300,
                    height: 200,
                    child: MzTableTheme(
                      data: const MzTableThemeData(
                        dataRowHeight: 30,
                        cellTheme: MzTableCellThemeData(
                          errorColor: errorColor,
                          warningColor: warningColor,
                          infoColor: infoColor,
                        ),
                      ),
                      child: StatefulBuilder(
                        builder: (context, setState) {
                          rebuild = setState;
                          return MzTable.builder(
                            rowCount: 2,
                            rowKey: (i) => i,
                            indexOfRowKey: (key) => key as int,
                            controller: controller,
                            style: withStylePainter
                                ? MzTableStyle(
                                    painter: (canvas, rect, details) {
                                      if (details.row == 0) row0Paints++;
                                      return false;
                                    },
                                  )
                                : null,
                            columns: [
                              MzColumn(
                                id: 'qty',
                                title: 'Qty',
                                width: const MzColumnWidth.fixed(140),
                                cellBuilder: (context, cell) =>
                                    Text('Widget ${cell.row}'),
                                value: (i) => i,
                                editor: (context, cell, draft) =>
                                    const SizedBox.shrink(key: ValueKey('ed')),
                              ),
                            ],
                            editing: MzTableEditing(
                              onEdit: (_) {},
                              errors: errors,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          RenderObject row0() => mountedDataRows().first;

          // Initially no validation borders.
          expect(row0(), isNot(_frame(errorColor)));
          expect(row0(), isNot(_frame(warningColor)));
          expect(row0(), isNot(_frame(infoColor)));

          // Adding an error without changing pending immediately repaints row.
          var paintsBefore = row0Paints;
          rebuild(
            () => errors = const {
              0: {'qty': MzValidation.error('Bad')},
            },
          );
          await tester.pump();
          if (withStylePainter) expect(row0Paints, greaterThan(paintsBefore));
          expect(row0(), _frame(errorColor));

          // Updating error -> warning repaints immediately.
          paintsBefore = row0Paints;
          rebuild(
            () => errors = const {
              0: {'qty': MzValidation.warning('Warn')},
            },
          );
          await tester.pump();
          if (withStylePainter) expect(row0Paints, greaterThan(paintsBefore));
          expect(row0(), isNot(_frame(errorColor)));
          expect(row0(), _frame(warningColor));

          // Updating warning -> info repaints immediately.
          paintsBefore = row0Paints;
          rebuild(
            () => errors = const {
              0: {'qty': MzValidation.info('Info')},
            },
          );
          await tester.pump();
          if (withStylePainter) expect(row0Paints, greaterThan(paintsBefore));
          expect(row0(), isNot(_frame(warningColor)));
          expect(row0(), _frame(infoColor));

          // Opening the editor suppresses the closed-cell validation border.
          controller.cursor.value = const MzCellPosition(
            row: 0,
            rowKey: 0,
            column: 'qty',
            active: true,
          );
          await tester.pump();
          expect(find.byKey(const ValueKey('ed')), findsOneWidget);
          expect(row0(), isNot(_frame(infoColor)));

          // Closing the editor restores the closed-cell validation border.
          controller.cursor.value = null;
          await tester.pump();
          expect(row0(), _frame(infoColor));

          // Clearing errors without changing pending repaints & drops frame.
          paintsBefore = row0Paints;
          rebuild(() => errors = const {});
          await tester.pump();
          if (withStylePainter) expect(row0Paints, greaterThan(paintsBefore));
          expect(row0(), isNot(_frame(infoColor)));
        }
      },
    );
  });
}
