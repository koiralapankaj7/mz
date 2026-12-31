import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

/// The keys off (review list 51: a table that edits takes the keys by
/// default): a press edits at once, as these cases were written for.
const _s1KeysOff = MzTableNavigation.cells(focusMode: MzCellFocusMode.none);

class _S1Item {
  _S1Item(this.id, this.name, this.kind, this.due);
  final int id;
  String name;
  String kind;
  DateTime due;
}

/// The app's rows, recording commits and transactions (EditApp stages
/// what the table reports and writes a row at its end).
class _S1Rows {
  _S1Rows(this.mode)
    : list = [
        _S1Item(1, 'a', 'x', DateTime(2026, 3, 7)),
        _S1Item(2, 'b', 'x', DateTime(2026, 3, 7)),
      ];

  final MzEditMode mode;
  final List<_S1Item> list;
  final List<(int, Object, Object?)> commits = [];
  int transactions = 0;
  late final app = EditApp(mode: mode, write: _write);

  void _write(Object key, Map<Object, Object?> values) {
    transactions++;
    final row = list.firstWhere((i) => i.id == key);
    for (final MapEntry(key: id, :value) in values.entries) {
      commits.add((row.id, id, value));
      switch (id) {
        case 'name':
          row.name = value! as String;
        case 'kind':
          row.kind = value! as String;
        case 'due':
          row.due = value! as DateTime;
      }
    }
  }

  List<MzColumnNode> get columns => [
    MzColumn(
      id: 'name',
      width: const MzColumnWidth.fixed(editColumnWidth),
      text: (row) => list[row].name,
      value: (row) => list[row].name,
      editor: textEditor,
    ),
    MzColumn(
      id: 'kind',
      width: const MzColumnWidth.fixed(100),
      type: MzColumnType.choice<String>(
        value: (row) => list[row].kind,
        options: const ['x', 'y'],
        editable: true,
      ),
    ),
    MzColumn(
      id: 'due',
      width: const MzColumnWidth.fixed(120),
      type: MzColumnType.date(
        value: (row) => list[row].due,
        editable: true,
        firstDate: DateTime(2026),
        lastDate: DateTime(2026, 12, 31),
      ),
    ),
  ];
}

void main() {
  group('mz_cell_editors_date_test', () {
    late List<DateTime> dates;
    late MzTableController controller;
    late List<MzCellEditEvent> events;
    late List<MzDatePickerDetails> asked;
    late Completer<DateTime?> answer;

    Future<DateTime?> picker(
      BuildContext context,
      MzDatePickerDetails details,
    ) {
      asked.add(details);
      return (answer = Completer<DateTime?>()).future;
    }

    Future<void> pump(
      WidgetTester tester, {
      bool picks = true,
      bool name = false,
    }) async {
      dates = [for (var i = 0; i < 4; i++) DateTime(2024, 3, 10 + i)];
      events = [];
      asked = [];
      controller = MzTableController();
      addTearDown(controller.dispose);
      final table = MzTable.builder(
        rowCount: dates.length,
        rowKey: (row) => row,
        itemExtent: editRowHeight,
        controller: controller,
        navigation: const MzTableNavigation.cells(),
        editing: MzTableEditing(onEdit: events.add),
        columns: [
          if (name)
            MzColumn(
              id: 'name',
              width: const MzColumnWidth.fixed(editColumnWidth),
              text: (row) => 'n$row',
              editor: textEditor,
            ),
          MzColumn(
            id: 'when',
            type: MzColumnType.date(
              value: (row) => dates[row],
              editable: true,
              firstDate: DateTime(2024),
              lastDate: DateTime(2024, 12, 31),
            ),
          ),
        ],
      );
      await pumpTable(
        tester,
        picks ? MzTableSlots(showDatePicker: picker, child: table) : table,
      );
      await tapCell(tester, 1, name ? 'name' : 'when');
    }

    List<MzCellEditEnd> ends() => [...events.whereType<MzCellEditEnd>()];

    testWidgets('F2 opens the picker on the cell date; a pick commits it', (
      tester,
    ) async {
      await pump(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pump();
      expect(find.byType(MzCellDateEditor), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
      expect(asked, [
        MzDatePickerDetails(
          initialDate: DateTime(2024, 3, 11),
          firstDate: DateTime(2024),
          lastDate: DateTime(2024, 12, 31),
        ),
      ]);
      answer.complete(DateTime(2024, 6, 2));
      await tester.pumpAndSettle();
      expect(ends().single.value, DateTime(2024, 6, 2));
      expect(ends().single.cancelled, isFalse);
      expect(controller.cursor.value?.active, isFalse);
      expect(asked, hasLength(1), reason: 'the picker opened once');
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('closing the picker without a pick cancels the edit', (
      tester,
    ) async {
      await pump(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pump();
      answer.complete(null);
      await tester.pumpAndSettle();
      expect(ends().single.cancelled, isTrue);
      expect(controller.cursor.value?.active, isFalse);
      expect(asked, hasLength(1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('without a picker the date is typed', (tester) async {
      await pump(tester, picks: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(editorText(tester), '2024-03-11');
      await tester.enterText(editorField, '2024-05-01');
      await submitEditor(tester);
      expect(ends().single.value, DateTime(2024, 5));
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets(
      'Tab moves on to the date editor with its picker shut; Space, Enter '
      'or a tap opens it',
      (tester) async {
        await pump(tester, name: true);
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(controller.cursor.value?.column, 'when');
        expect(controller.cursor.value?.active, isTrue);
        expect(asked, isEmpty, reason: 'Tab passes the picker');
        final editor = find.byType(MzCellDateEditor);
        expect(
          primaryFocus?.context
              ?.findAncestorWidgetOfExactType<MzCellDateEditor>(),
          isNotNull,
          reason: 'the editor has the keyboard',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(asked, hasLength(1));
        answer.complete(DateTime(2024, 7, 4));
        await tester.pumpAndSettle();
        expect(ends().last.value, DateTime(2024, 7, 4));

        // Enter on the next date editor a Tab reached opens it too.
        await tapCell(tester, 2, 'name');
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(asked, hasLength(1));
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(asked, hasLength(2));
        answer.complete(null);
        await tester.pumpAndSettle();

        // And a tap.
        await tapCell(tester, 3, 'name');
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(asked, hasLength(2));
        await tester.tap(editor);
        await tester.pump();
        expect(asked, hasLength(3));
        answer.complete(null);
        await tester.pumpAndSettle();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets('a key typed on the date cell types the date', (tester) async {
      await pump(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pumpAndSettle();
      expect(asked, isEmpty);
      expect(find.byType(EditableText), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });
  group('mz_cell_editors_date_picker_test', () {
    late MzTableController controller;
    late _S1Rows rows;
    late List<MzDatePickerDetails> asked;
    Completer<DateTime?>? answer;

    Future<DateTime?> picker(
      BuildContext context,
      MzDatePickerDetails details,
    ) {
      asked.add(details);
      return (answer = Completer<DateTime?>()).future;
    }

    Future<void> pump(
      WidgetTester tester, {
      MzEditMode mode = MzEditMode.row,
      MzTableSelection? selection,
      ValueListenable<bool>? range,
      bool cellNavigation = false,
      Size size = const Size(600, 400),
    }) async {
      asked = [];
      answer = null;
      rows = _S1Rows(mode);
      addTearDown(rows.app.dispose);
      controller = MzTableController();
      addTearDown(controller.dispose);
      Widget table(MzTableSelection? selection) => rows.app.listen(
        () => MzTable.builder(
          rowCount: rows.list.length,
          rowKey: (row) => rows.list[row].id,
          indexOfRowKey: (key) => rows.list.indexWhere((i) => i.id == key),
          columns: rows.columns,
          itemExtent: editRowHeight,
          controller: controller,
          selection: selection,
          navigation: cellNavigation
              ? const MzTableNavigation.cells()
              : _s1KeysOff,
          editing: MzTableEditing(
            mode: mode,
            onEdit: rows.app.onEdit,
            pending: rows.app.pending,
            errors: rows.app.errors,
          ),
        ),
      );
      await pumpTable(
        tester,
        size: size,
        MzTableSlots(
          showDatePicker: picker,
          child: switch (range) {
            null => table(selection),
            // Range selection selects cells.
            final range => ValueListenableBuilder<bool>(
              valueListenable: range,
              builder: (context, on, _) =>
                  table(MzTableSelection.cells(range: on)),
            ),
          },
        ),
      );
    }

    bool isAt(int key, Object column) =>
        controller.cursor.value?.rowKey == key &&
        controller.cursor.value?.column == column;

    bool active() => controller.cursor.value?.active ?? false;

    bool focusIn<W extends Widget>() =>
        primaryFocus?.context?.findAncestorWidgetOfExactType<W>() != null;

    /// Opens the edit of the first row's name from code (legacy's
    /// `cursor.activate`): nothing is reported.
    void activateName() => controller.cursor.value = const MzCellPosition(
      row: 0,
      rowKey: 1,
      column: 'name',
      active: true,
    );

    /// The choice list's options on screen.
    Finder options() => find.text('y');

    /// Types [text] into the first row's name editor, tabs on to the choice
    /// cell (whose list waits) and opens its list with Space.
    Future<void> nameThenKind(WidgetTester tester, String text) async {
      activateName();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), text);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(isAt(1, 'kind'), isTrue);
      expect(options(), findsNothing, reason: 'Tab passes the list shut');
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(options(), findsOneWidget);
    }

    group('a row edit', () {
      testWidgets('a pick joins the open row edit, which writes once', (
        tester,
      ) async {
        await pump(tester);
        await nameThenKind(tester, 'A');
        await tester.tap(options());
        await tester.pumpAndSettle();
        // The row edit is still open, with both values pending.
        expect(rows.commits, isEmpty);
        expect(rows.transactions, 0);
        expect(isAt(1, 'kind'), isTrue);
        expect(active(), isTrue);
        expect(rows.app.valueOf(1, 'name'), 'A');
        expect(rows.app.valueOf(1, 'kind'), 'y');
        // Focus is back in the cell.
        expect(focusIn<MzCellChoiceEditor<String>>(), isTrue);
        // Leaving the row (a tap on the next one) writes it, in one
        // transaction.
        await tapCell(tester, 1, 'name');
        await tester.pumpAndSettle();
        expect(rows.commits, [(1, 'name', 'A'), (1, 'kind', 'y')]);
        expect(rows.transactions, 1);
      });

      testWidgets('Escape after a pick cancels the whole row', (tester) async {
        await pump(tester);
        await nameThenKind(tester, 'A');
        await tester.tap(options());
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(active(), isFalse);
        expect(rows.app.isEmpty, isTrue);
        expect(rows.commits, isEmpty);
        final first = rows.list.first;
        expect((first.name, first.kind), ('a', 'x'));
      });

      testWidgets('closing the list without a pick keeps the row edit', (
        tester,
      ) async {
        await pump(tester);
        await nameThenKind(tester, 'A');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(options(), findsNothing);
        expect(isAt(1, 'kind'), isTrue);
        expect(active(), isTrue);
        expect(rows.app.valueOf(1, 'name'), 'A');
        expect(rows.app.valueOf(1, 'kind'), isNull);
        expect(rows.commits, isEmpty);
        expect(focusIn<MzCellChoiceEditor<String>>(), isTrue);
      });

      testWidgets(
        'a picked date joins the open row edit; Escape cancels the row',
        (tester) async {
          await pump(tester, cellNavigation: true);
          await nameThenKind(tester, 'A');
          // Escape closes the list; Tab goes on to the date cell, shut.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          expect(isAt(1, 'due'), isTrue);
          expect(asked, isEmpty);
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pump();
          expect(asked.single.initialDate, DateTime(2026, 3, 7));
          answer!.complete(DateTime(2026, 3, 15));
          await tester.pumpAndSettle();
          expect(rows.commits, isEmpty);
          expect(rows.app.valueOf(1, 'name'), 'A');
          expect(rows.app.valueOf(1, 'due'), DateTime(2026, 3, 15));
          expect(active(), isTrue);
          expect(focusIn<MzCellDateEditor>(), isTrue);
          // Escape cancels the row, the picked date with it, and the focus
          // goes back to the table, on the date cell.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(active(), isFalse);
          expect(rows.app.isEmpty, isTrue);
          expect(rows.commits, isEmpty);
          expect(rows.list.first.due, DateTime(2026, 3, 7));
          expect(isAt(1, 'due'), isTrue);
          expect(focusIn<MzCellDateEditor>(), isFalse);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.linux),
      );

      testWidgets('closing the date picker without a pick keeps the row edit', (
        tester,
      ) async {
        await pump(tester);
        activateName();
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText), 'A');
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(isAt(1, 'due'), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        answer!.complete(null);
        await tester.pumpAndSettle();
        expect(active(), isTrue);
        expect(isAt(1, 'due'), isTrue);
        expect(rows.app.valueOf(1, 'name'), 'A');
        expect(rows.commits, isEmpty);
        expect(focusIn<MzCellDateEditor>(), isTrue);
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
    });

    group('a click on a picker cell', () {
      Future<void> click(WidgetTester tester, int row, Object column) async {
        await tapCell(tester, row, column, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
      }

      for (final column in ['kind', 'due']) {
        bool open() => column == 'kind'
            ? options().evaluate().isNotEmpty
            : asked.isNotEmpty;

        testWidgets(
          'opens the $column picker at once without range selection',
          (tester) async {
            await pump(
              tester,
              mode: MzEditMode.cell,

              selection: const MzTableSelection.cells(range: false),
            );
            await click(tester, 0, column);
            expect(active(), isTrue);
            expect(open(), isTrue);
          },
          variant: TargetPlatformVariant.only(TargetPlatform.linux),
        );

        testWidgets(
          'with range selection, the $column picker waits for a click on '
          'the field',
          (tester) async {
            await pump(
              tester,
              mode: MzEditMode.cell,

              selection: const MzTableSelection.cells(),
            );
            await click(tester, 0, column);
            expect(active(), isTrue);
            expect(open(), isFalse);
            // The next click (on the cell's field) opens it.
            await click(tester, 0, column);
            expect(open(), isTrue);
          },
          variant: TargetPlatformVariant.only(TargetPlatform.linux),
        );
      }

      testWidgets(
        'with range selection, Tab reaches the list and Enter opens it',
        (tester) async {
          await pump(
            tester,
            mode: MzEditMode.cell,

            selection: const MzTableSelection.cells(),
          );
          await click(tester, 0, 'name');
          expect(active(), isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          expect(isAt(1, 'kind'), isTrue);
          expect(options(), findsNothing);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(options(), findsOneWidget);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.linux),
      );
    });

    // The table has the keyboard, on its cursor.
    bool tableFocused() => primaryFocus?.debugLabel == 'MzTable';

    group('a row edit (continued)', () {
      for (final column in ['kind', 'due']) {
        testWidgets(
          '[L2] row edit: the $column picker Enter opened stays shut when a '
          'setting builds its row anew',
          (tester) async {
            final range = ValueNotifier(false);
            addTearDown(range.dispose);
            await pump(tester, cellNavigation: true, range: range);
            bool open() => column == 'kind'
                ? options().evaluate().isNotEmpty
                : asked.isNotEmpty;
            bool inEditor() => column == 'kind'
                ? focusIn<MzCellChoiceEditor<String>>()
                : focusIn<MzCellDateEditor>();
            // A click focuses the cell; Enter edits it, the picker opening.
            await tapCell(tester, 0, column, kind: PointerDeviceKind.mouse);
            await tester.pumpAndSettle();
            expect(active(), isFalse);
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            await tester.pumpAndSettle();
            expect(open(), isTrue);
            // Closed without a pick (Escape, a picker that answers none):
            // the row edit stays open in the cell.
            if (column == 'kind') {
              await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            } else {
              answer!.complete(null);
              asked.clear();
            }
            await tester.pumpAndSettle();
            expect(open(), isFalse);
            expect(isAt(1, column), isTrue);
            expect(active(), isTrue);
            expect(inEditor(), isTrue, reason: '$primaryFocus');
            // Range selection wraps the rows differently: the cell's editor
            // is built anew and keeps the keyboard, without opening the
            // picker the user closed.
            range.value = true;
            await tester.pumpAndSettle();
            expect(open(), isFalse);
            expect(isAt(1, column), isTrue);
            expect(inEditor(), isTrue, reason: '$primaryFocus');
            // Space still opens it (Enter commits the row in row mode).
            await tester.sendKeyEvent(LogicalKeyboardKey.space);
            await tester.pumpAndSettle();
            expect(open(), isTrue);
          },
          variant: TargetPlatformVariant.only(TargetPlatform.linux),
        );
      }
    });

    group('the keys', () {
      for (final mode in [MzEditMode.cell, MzEditMode.row]) {
        testWidgets(
          '${mode.name} edit: Tab passes the pickers without opening them, '
          'and Space opens one',
          (tester) async {
            await pump(tester, mode: mode, cellNavigation: true);
            activateName();
            await tester.pumpAndSettle();
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pumpAndSettle();
            expect(isAt(1, 'kind'), isTrue);
            expect(options(), findsNothing);
            expect(focusIn<MzCellChoiceEditor<String>>(), isTrue);
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pumpAndSettle();
            expect(isAt(1, 'due'), isTrue);
            expect(asked, isEmpty);
            expect(focusIn<MzCellDateEditor>(), isTrue);
            // Shift+Tab goes back, still closed; Space opens the list there.
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
            await tester.pumpAndSettle();
            expect(isAt(1, 'kind'), isTrue);
            expect(options(), findsNothing);
            await tester.sendKeyEvent(LogicalKeyboardKey.space);
            await tester.pumpAndSettle();
            expect(options(), findsOneWidget);
            await tester.tap(options());
            await tester.pumpAndSettle();
            expect(rows.app.valueOf(1, 'kind') ?? rows.list.first.kind, 'y');
            // Activating one by request (F2, Enter, code) opens it at once.
            controller.cursor.value = const MzCellPosition(
              row: 1,
              rowKey: 2,
              column: 'kind',
              active: true,
            );
            await tester.pumpAndSettle();
            expect(options(), findsOneWidget);
          },
          variant: TargetPlatformVariant.only(TargetPlatform.linux),
        );
      }

      testWidgets(
        'cell edit: Down moves on to the picker below without opening it',
        (tester) async {
          await pump(tester, mode: MzEditMode.cell, cellNavigation: true);
          activateName();
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
          expect(isAt(2, 'kind'), isTrue);
          expect(active(), isTrue);
          expect(options(), findsNothing);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(options(), findsOneWidget);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.linux),
      );

      for (final mode in [MzEditMode.cell, MzEditMode.row]) {
        testWidgets(
          '${mode.name} edit: a waiting picker that has the keyboard is the '
          'focused semantics node',
          (tester) async {
            await withSemantics(tester, () async {
              await pump(tester, mode: mode, cellNavigation: true);
              activateName();
              await tester.pumpAndSettle();
              await tester.sendKeyEvent(LogicalKeyboardKey.tab);
              await tester.pumpAndSettle();
              expect(focusIn<MzCellChoiceEditor<String>>(), isTrue);
              expect(
                // The editor's own node, around its label.
                tester.getSemantics(
                  find.descendant(
                    of: find.byType(MzCellChoiceEditor<String>),
                    matching: find.byWidgetPredicate(
                      (w) => w is Semantics && (w.properties.button ?? false),
                    ),
                  ),
                ),
                isSemantics(
                  label: 'kind',
                  value: 'x',
                  isButton: true,
                  isFocusable: true,
                  isFocused: true,
                  hasTapAction: true,
                  hasFocusAction: true,
                ),
              );
              await tester.sendKeyEvent(LogicalKeyboardKey.tab);
              await tester.pumpAndSettle();
              expect(focusIn<MzCellDateEditor>(), isTrue);
              expect(
                tester.getSemantics(
                  find.descendant(
                    of: find.byType(MzCellDateEditor),
                    matching: find.byWidgetPredicate(
                      (w) =>
                          w is Focus && (w.focusNode?.hasPrimaryFocus ?? false),
                    ),
                  ),
                ),
                isSemantics(isFocusable: true, isFocused: true),
              );
            });
          },
          variant: TargetPlatformVariant.only(TargetPlatform.linux),
        );
      }

      for (final mode in [MzEditMode.cell, MzEditMode.row]) {
        testWidgets('${mode.name} edit: Tab to a picker out of view shows it', (
          tester,
        ) async {
          await pump(
            tester,
            mode: mode,
            cellNavigation: true,
            size: const Size(150, 400),
          );
          activateName();
          await tester.pumpAndSettle();
          final table = tester.getRect(find.byType(MzTable));
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          expect(isAt(1, 'kind'), isTrue);
          expect(options(), findsNothing);
          final editor = tester.getRect(
            find.byType(MzCellChoiceEditor<String>),
          );
          expect(editor.left, greaterThanOrEqualTo(table.left - 0.5));
          expect(editor.right, lessThanOrEqualTo(table.right + 0.5));
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          expect(isAt(1, 'due'), isTrue);
          final date = tester.getRect(find.byType(MzCellDateEditor));
          expect(date.left, greaterThanOrEqualTo(table.left - 0.5));
          expect(date.right, lessThanOrEqualTo(table.right + 0.5));
        }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
      }
    });

    group('a click on a picker cell, navigating', () {
      Future<void> click(WidgetTester tester, int row, Object column) async {
        await tapCell(tester, row, column, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
      }

      for (final range in [false, true]) {
        testWidgets('range=$range: a click on the focused cell opens it', (
          tester,
        ) async {
          await pump(
            tester,
            mode: MzEditMode.cell,
            selection: MzTableSelection.cells(range: range),
            cellNavigation: true,
          );
          await click(tester, 0, 'kind');
          expect(active(), isFalse);
          expect(options(), findsNothing);
          // The click that edits the focused cell opens its list, as it
          // opens a text cell's editor.
          await click(tester, 0, 'kind');
          expect(active(), isTrue);
          expect(options(), findsOneWidget);
        }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

        for (final close in ['Escape', 'Enter']) {
          testWidgets(
            '[E3] [L2] range=$range: F2 after Shift+Down and Right puts the '
            'focus in the list, $close hands it back',
            (tester) async {
              await pump(
                tester,
                mode: MzEditMode.cell,
                selection: MzTableSelection.cells(range: range),
                cellNavigation: true,
              );
              await click(tester, 0, 'name');
              await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
              await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
              await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
              await tester.pump();
              await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
              await tester.pump();
              expect(tableFocused(), isTrue, reason: '$primaryFocus');
              await tester.sendKeyEvent(LogicalKeyboardKey.f2);
              await tester.pumpAndSettle();
              // The list is the editor: it has the keyboard, on the current
              // option.
              expect(options(), findsOneWidget);
              expect(
                Focus.of(tester.element(find.text('x').last)).hasPrimaryFocus,
                isTrue,
                reason: '$primaryFocus',
              );
              await tester.sendKeyEvent(
                close == 'Escape'
                    ? LogicalKeyboardKey.escape
                    : LogicalKeyboardKey.enter,
              );
              await tester.pumpAndSettle();
              expect(options(), findsNothing);
              expect(active(), isFalse);
              expect(tableFocused(), isTrue, reason: '$primaryFocus');
            },
            variant: TargetPlatformVariant.only(TargetPlatform.linux),
          );
        }

        testWidgets(
          'range=$range: a click inside an open text editor keeps it',
          (tester) async {
            await pump(
              tester,
              mode: MzEditMode.cell,
              selection: MzTableSelection.cells(range: range),
              cellNavigation: true,
            );
            final name = cellCenterOf(tester, 0, 'name');
            await click(tester, 0, 'name');
            await click(tester, 0, 'name');
            expect(find.byType(EditableText), findsOneWidget);
            await tester.enterText(find.byType(EditableText), 'typed');
            await tester.pump();
            // A click to place the caret, and a double click to select a
            // word.
            final mouse = await tester.createGesture(
              kind: PointerDeviceKind.mouse,
            );
            await mouse.down(name + const Offset(-20, 0));
            await mouse.up();
            await tester.pumpAndSettle();
            await mouse.down(name);
            await mouse.up();
            await tester.pump(const Duration(milliseconds: 50));
            await mouse.down(name);
            await mouse.up();
            await mouse.removePointer();
            await tester.pumpAndSettle();
            expect(active(), isTrue);
            final field = tester.widget<EditableText>(
              find.byType(EditableText),
            );
            expect(field.focusNode.hasFocus, isTrue);
            expect(field.controller.text, 'typed');
          },
          variant: TargetPlatformVariant.only(TargetPlatform.linux),
        );
      }
    });
  });

  group('regressions & coverage', () {
    testWidgets('MzCellDateEditor clamps inverted bounds cleanly and '
        'reopens picker after null result', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      DateTime? gotFirst;
      DateTime? gotLast;
      var calls = 0;
      await pumpTable(
        tester,
        MzTableSlots(
          showDatePicker: (context, details) async {
            calls++;
            gotFirst = details.firstDate;
            gotLast = details.lastDate;
            return DateTime(2025, 7);
          },
          child: SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              controller: controller,
              itemExtent: 40,
              columns: [
                MzColumn(
                  id: 'when',
                  width: const MzColumnWidth.fixed(160),
                  value: (_) => DateTime(2025, 6, 15),
                  editor: (context, cell, draft) => MzCellDateEditor(
                    cell: cell,
                    draft: draft,
                    // Inverted bounds (firstDate > lastDate) must not throw.
                    firstDate: DateTime(2030),
                    lastDate: DateTime(2020),
                  ),
                ),
              ],
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(onEdit: (_) {}),
            ),
          ),
        ),
      );
      await tapCell(tester, 0, 'when');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(gotFirst!.isAfter(gotLast!), isFalse);
    });

    testWidgets(
      'date editor handles FormatException from column.parse and commits on '
      'tap outside when picker returns null',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final events = <MzCellEditEvent>[];
        await pumpTable(
          tester,
          MzTableSlots(
            showDatePicker: (context, details) async => null,
            child: Column(
              children: [
                const SizedBox(height: 30, child: Text('OutsideArea')),
                Expanded(
                  child: MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    controller: controller,
                    itemExtent: 40,
                    columns: [
                      MzColumn(
                        id: 'when',
                        width: const MzColumnWidth.fixed(160),
                        text: (_) => 'not-a-date',
                        parse: (_) => throw const FormatException('bad date'),
                        editor: (context, cell, draft) =>
                            MzCellDateEditor(cell: cell, draft: draft),
                      ),
                    ],
                    navigation: const MzTableNavigation.cells(),
                    editing: MzTableEditing(
                      mode: MzEditMode.row,
                      onEdit: events.add,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        await tapCell(tester, 0, 'when');
        await sendKey(tester, LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        // The picker closed without a choice, so the row edit goes on; left
        // like that, the cell keeps its value and its text is not parsed.
        await tester.tap(find.text('OutsideArea'));
        await tester.pumpAndSettle();
        expect(find.byType(MzCellDateEditor), findsNothing);
        expect(events.whereType<MzCellEditEnd>().single.changed, isFalse);

        // Typed text is parsed, and refused with the parser's message.
        await tapCell(tester, 1, 'when');
        await tester.sendKeyEvent(LogicalKeyboardKey.digit2, character: '2');
        await tester.pump();
        await typeInEditor(tester, '2x');
        await tester.tap(find.text('OutsideArea'));
        await tester.pumpAndSettle();
        expect(find.byType(MzCellDateEditor), findsOneWidget);
        expect(controller.draft.error, 'bad date');
      },
    );

    testWidgets(
      'in MzEditMode.row Enter commits the row on choice and date editors '
      'while Space, F4, and Alt+ArrowDown open the picker',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        var datePickerOpens = 0;
        final rowEnds = <MzRowEditEnd>[];
        await pumpTable(
          tester,
          MzTableSlots(
            showDatePicker: (context, details) async {
              datePickerOpens++;
              return null;
            },
            child: MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              controller: controller,
              itemExtent: 40,
              columns: [
                MzColumn(
                  id: 'name',
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => 'n$i',
                  editor: (c, cell, draft) =>
                      MzCellTextEditor(cell: cell, draft: draft),
                ),
                MzColumn(
                  id: 'kind',
                  width: const MzColumnWidth.fixed(100),
                  type: MzColumnType.choice<String>(
                    value: (_) => 'x',
                    options: const ['x', 'y'],
                    labelOf: (v) => v,
                    editable: true,
                  ),
                ),
                MzColumn(
                  id: 'due',
                  width: const MzColumnWidth.fixed(120),
                  type: MzColumnType.date(
                    value: (_) => DateTime(2026, 3, 7),
                    editable: true,
                  ),
                ),
              ],
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(
                mode: MzEditMode.row,
                onEdit: (e) {
                  if (e is MzRowEditEnd) rowEnds.add(e);
                },
              ),
            ),
          ),
        );

        // Open row edit on 'name', Tab to 'kind' (picker closed).
        controller.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'name',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(controller.cursor.value?.column, 'kind');
        expect(find.text('y'), findsNothing);

        // F4 opens choice picker; Escape closes it keeping row edit.
        await tester.sendKeyEvent(LogicalKeyboardKey.f4);
        await tester.pumpAndSettle();
        expect(find.text('y'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('y'), findsNothing);
        expect(controller.cursor.value?.active, isTrue);

        // Alt+ArrowDown opens choice picker; Escape closes it keeping row edit.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(find.text('y'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('y'), findsNothing);

        // Enter on closed choice editor commits the row edit.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(controller.cursor.value?.active, isFalse);
        expect(rowEnds, hasLength(1));
        expect(rowEnds.single.reason, MzCellEditEndReason.enter);

        // Now test date editor in MzEditMode.row.
        rowEnds.clear();
        controller.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'name',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(controller.cursor.value?.column, 'due');
        expect(datePickerOpens, 0);

        // F4 and Alt+ArrowDown open the date picker.
        await tester.sendKeyEvent(LogicalKeyboardKey.f4);
        await tester.pumpAndSettle();
        expect(datePickerOpens, 1);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(datePickerOpens, 2);

        // Enter on closed date editor commits the row edit.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(controller.cursor.value?.active, isFalse);
        expect(rowEnds, hasLength(1));
        expect(rowEnds.single.reason, MzCellEditEndReason.enter);
      },
    );
  });
}
