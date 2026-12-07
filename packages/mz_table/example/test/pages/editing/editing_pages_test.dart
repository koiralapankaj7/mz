import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';

import '../page_test_utils.dart';

/// Opens the editors of the first row's Name cell (the row editors open
/// with it).
Future<void> _editFirstRow(WidgetTester tester) =>
    _edit(tester, (delegate) => 0, 'name');

/// Opens the editor of [column] in the row [rowOf] finds, from code (the
/// cursor, active).
Future<void> _edit(
  WidgetTester tester,
  int Function(MzTableDelegate delegate) rowOf,
  Object column,
) async {
  final table = tester.widget<MzTable>(find.byType(MzTable));
  final row = rowOf(table.delegate);
  table.controller!.cursor.value = MzCellPosition(
    row: row,
    rowKey: table.delegate.rowKey(row),
    column: column,
    active: true,
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('the undo page clears a dirty mark an undo brings back, and '
      'accepted values are the new clean state', (tester) async {
    await pumpPage(tester, 'undo-redo');
    Finder dirty(int n) => find.textContaining('dirty cells: $n');
    expect(dirty(0), findsOneWidget);
    await tapButton(tester, 'Raise 5 salaries 3 % (5 steps)');
    expect(dirty(5), findsOneWidget);
    await tapButton(tester, 'Undo');
    expect(dirty(4), findsOneWidget, reason: 'the undone cell is back');
    await tapButton(tester, 'Redo');
    expect(dirty(5), findsOneWidget);
    await tapButton(tester, 'Accept changes');
    expect(dirty(0), findsOneWidget);
    // An edit after the accept, undone, is back to the accepted value.
    await tapButton(tester, 'Raise 5 salaries 3 % (5 steps)');
    expect(dirty(5), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      await tapButton(tester, 'Undo');
    }
    expect(dirty(0), findsOneWidget);
    expect(find.textContaining('canUndo: true'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  testWidgets('the undo page saves a valid batch, refuses an invalid one '
      'and discards it', (tester) async {
    await pumpPage(tester, 'undo-redo');
    await tapButton(tester, 'Raise all salaries 3 % (batch)');
    await tapButton(tester, 'Clear the first name');
    await tapButton(tester, 'Accept changes');
    expect(find.textContaining('not saved: 1 cells refused'), findsOneWidget);
    expect(find.textContaining('refused cells: 1'), findsOneWidget);
    expect(find.textContaining('dirty cells: 0'), findsNothing);
    await tapButton(tester, 'Discard changes');
    await tester.pump();
    expect(find.textContaining('dirty cells: 0'), findsOneWidget);
    expect(find.textContaining('refused cells: 0'), findsOneWidget);
    await tapButton(tester, 'Raise 5 salaries 3 % (5 steps)');
    await tapButton(tester, 'Accept changes');
    expect(find.textContaining('saved: no cell is dirty'), findsOneWidget);
    expect(find.textContaining('dirty cells: 0'), findsOneWidget);
    await unmountPage(tester);
  });

  testWidgets('the edit modes page opens every editor of a row', (
    tester,
  ) async {
    await pumpPage(tester, 'edit-modes');
    await choose(tester, 'Active cell only', 'All editors');
    await _editFirstRow(tester);
    final fields = find.descendant(
      of: find.byType(MzTable),
      matching: find.byType(EditableText),
    );
    expect(fields.evaluate().length, greaterThan(1));
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  Future<void> typeInOpenEditor(WidgetTester tester, String text) async {
    await tester.enterText(
      find.descendant(
        of: find.byType(MzCellTextEditor),
        matching: find.byType(EditableText),
      ),
      text,
    );
    await tester.pump();
  }

  testWidgets('the edit modes page commits the open editor with Commit all', (
    tester,
  ) async {
    await pumpPage(tester, 'edit-modes');
    await _editFirstRow(tester);
    await typeInOpenEditor(tester, 'Zed Quill');
    await tapButton(tester, 'Commit all');
    expect(find.textContaining('data.commitAll() → true'), findsOneWidget);
    expect(shownItems<Employee>().first.name, 'Zed Quill');
    await unmountPage(tester);
  });

  // Legacy's Commit all ended the open edit first and, when its editor
  // held an invalid value, kept it open and saved nothing
  // (MzTableController.endEdit).
  testWidgets(
    'the edit modes page keeps an invalid open editor and saves nothing',
    (tester) async {
      await pumpPage(tester, 'edit-modes');
      await _editFirstRow(tester);
      await typeInOpenEditor(tester, '');
      await tapButton(tester, 'Commit all');
      expect(
        find.textContaining('the open editor holds an invalid value'),
        findsOneWidget,
      );
      expect(find.textContaining('data.commitAll()'), findsNothing);
      await unmountPage(tester);
    },
  );

  testWidgets('the editor styles page outlines every editor of a row', (
    tester,
  ) async {
    await pumpPage(tester, 'editor-styles');
    await tester.pump();
    final table = find.byType(MzTable);
    final decorators = find.descendant(
      of: table,
      matching: find.byType(InputDecorator),
    );
    // Text and number fields, and the boxed date and choice editors.
    expect(decorators.evaluate().length, greaterThan(3));
    // A text field's box: the decorator around an editable text.
    InputDecoration fieldDecoration() => tester
        .widget<InputDecorator>(
          find
              .ancestor(
                of: find.descendant(
                  of: table,
                  matching: find.byType(EditableText),
                ),
                matching: find.byType(InputDecorator),
              )
              .first,
        )
        .decoration;
    expect(fieldDecoration().border, isA<OutlineInputBorder>());
    final look = find.byKey(const ValueKey('choice-Look'));
    await tester.ensureVisible(look);
    await tester.tap(look);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Default (dense, borderless)').last);
    await tester.pumpAndSettle();
    // Leaving the table for the control may close the editors: reopen.
    await _editFirstRow(tester);
    expect(fieldDecoration().border, InputBorder.none);
    expect(tester.takeException(), isNull);
    await unmountPage(tester);
  });

  for (final id in [
    'editors',
    'immutable-items',
    'validation',
    'row-editing',
    'fill-series',
  ]) {
    testWidgets(
      '$id takes a click and the arrow keys',
      (tester) => exercisePage(tester, id),
    );
  }

  testWidgets('the editors page starts and ends an edit from code', (
    tester,
  ) async {
    await pumpPage(tester, 'editors');
    await tapButton(tester, 'Edit name of row 1');
    expect(readout('cursor.isActive'), contains('cursor.isActive: true'));
    await tapButton(tester, 'End edit');
    expect(readout('cursor.isActive'), contains('cursor.isActive: false'));
    await unmountPage(tester);
  });

  testWidgets('the editors page logs each commit with its row index '
      '(MzCellEditEnd)', (tester) async {
    await pumpPage(tester, 'editors');
    await tapButton(tester, 'Edit name of row 1');
    await typeAndSubmit(tester, 'Zed Quill');
    expect(
      find.textContaining('MzCellEditEnd row #0 name: Zed Quill'),
      findsOneWidget,
    );
    expect(shownItems<Employee>().first.name, 'Zed Quill');
    await unmountPage(tester);
  });

  testWidgets('the immutable items page replaces an edited line and undoes '
      'it', (tester) async {
    await pumpPage(tester, 'immutable-items');
    expect(readout('total:'), contains('total: 7860.00'));
    // Site survey (6 h at 85) gets 7 hours: one more hour at 85.
    final below = headerBottom(tester, 'Hours');
    final first = [for (final (_, rect) in bodyRows()) rect]
        .where((r) => r.top >= below)
        .reduce((a, b) => a.top < b.top ? a : b);
    await tester.tapAt(
      Offset(headerAt(tester, 'Hours').dx, first.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(kDoubleTapTimeout);
    await press(tester, LogicalKeyboardKey.enter);
    await typeAndSubmit(tester, '7');
    expect(readout('total:'), 'undo steps: 1  redo steps: 0\ntotal: 7945.00');
    await tapButton(tester, 'Undo');
    expect(readout('total:'), 'undo steps: 0  redo steps: 1\ntotal: 7860.00');
    await unmountPage(tester);
  });

  testWidgets('the validation page flags a cell from code and clears it', (
    tester,
  ) async {
    await pumpPage(tester, 'validation');
    await tapButton(tester, 'Flag a cell from code');
    expect(readout('errors.hasErrors'), contains('errors.hasErrors: true'));
    await tapButton(tester, 'Clear errors');
    expect(readout('errors.hasErrors'), 'errors.hasErrors: false');
    await unmountPage(tester);
  });

  testWidgets('the validation page marks a low rating at the severity '
      'chosen', (tester) async {
    await pumpPage(tester, 'validation');
    // A write puts in a copy of the employee: read the shown one again.
    final id = shownItems<Employee>().first.id;
    Employee shown() => shownItems<Employee>().firstWhere((e) => e.id == id);
    // Rating is off screen to the right: open its editor from code.
    Future<void> rate(String value) async {
      await _edit(
        tester,
        (delegate) => delegate.indexOfRowKey('$id')!,
        'rating',
      );
      await typeAndSubmit(tester, value);
    }

    // From 3, so each 1 is a change.
    await rate('3');
    await rate('1');
    expect(shown().rating, 1, reason: 'a warning lets the edit commit');
    expect(
      readout('errors.hasErrors'),
      contains('validationOf($id, rating): '),
    );
    await rate('3');
    await choose(tester, 'warning', 'error');
    await rate('1');
    expect(shown().rating, 3, reason: 'an error keeps the value out');
    // A refused value is not reported: its editor shows why.
    expect(find.text('Low rating: HR is told'), findsOne);
    await unmountPage(tester);
  });

  testWidgets('the row editing page inserts a row and undoes it', (
    tester,
  ) async {
    await pumpPage(tester, 'row-editing');
    await tapButton(tester, 'At top');
    expect(readout('items:'), startsWith('items: 21\nshown rows: 21'));
    // The Undo button, not the section of the same name.
    await tester.tap(
      find.ancestor(
        of: find.text('Undo'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    await tester.pump();
    expect(readout('items:'), startsWith('items: 20\nshown rows: 20'));
    await unmountPage(tester);
  });

  testWidgets('the fill series page selects its seed rows and extends a '
      'series', (tester) async {
    await pumpPage(tester, 'fill-series');
    expect(
      readout('fillSeries('),
      'fillSeries([Mon, Wed], 6)\n→ Fri, Sun, Tue, Thu, Sat, Mon',
    );
    await tapButton(tester, 'Select seed rows');
    // The first two rows, by index.
    expect(readout('active range'), 'active range: MzCellRange(0/id → 1/tag)');
    await unmountPage(tester);
  });
}
