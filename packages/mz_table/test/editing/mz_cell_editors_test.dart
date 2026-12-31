import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/material.dart'
    show Checkbox, MaterialApp, Scaffold, TextField;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

import '../support/edit_harness.dart';
import '../support/table_harness.dart';

class _S1Item {
  _S1Item(this.id, this.qty);
  final int id;
  num? qty;
}

Future<MzTableController> _s1Pump(
  WidgetTester tester, {
  required MzEditMode editMode,
  AlignmentDirectional? alignment,
}) async {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  final items = [_S1Item(1, 1234), _S1Item(2, 5)];
  await pumpTable(
    tester,
    Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 300,
        child: MzTable.builder(
          rowCount: items.length,
          rowKey: (row) => items[row].id,
          columns: [
            MzColumn(
              id: 'qty',
              width: const MzColumnWidth.fixed(140),
              type: MzColumnType.number(
                value: (row) => items[row].qty,
                editable: true,
              ),
            ).copyWith(cellStyle: MzCellStyle(alignment: alignment)),
          ],
          controller: controller,
          editing: MzTableEditing(mode: editMode),
        ),
      ),
    ),
  );
  controller.cursor.value = MzCellPosition(
    row: 0,
    rowKey: items.first.id,
    column: 'qty',
    active: true,
  );
  await tester.pump();
  await tester.pump();
  return controller;
}

TextEditingController _s1Text(WidgetTester tester) =>
    tester.widget<EditableText>(find.byType(EditableText)).controller;

Future<void> _s1Key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
  expect(tester.takeException(), isNull);
}

void main() {
  group('mz_cell_editors_test', () {
    late EditApp app;
    late MzTableController controller;

    setUp(() {
      app = EditApp();
      controller = MzTableController();
    });
    tearDown(() {
      controller.dispose();
      app.dispose();
    });

    Widget table(
      MzColumnType type, {
      Map<Object, Map<Object, Object?>> pending = const {},
      MzCellEditorBuilder? editor,
    }) => MzTable.builder(
      rowCount: 5,
      rowKey: (row) => row,
      indexOfRowKey: (key) => key as int,
      columns: [
        MzColumn(
          id: 'v',
          width: const MzColumnWidth.fixed(editColumnWidth),
          type: type,
          editor: editor,
        ),
      ],
      itemExtent: editRowHeight,
      controller: controller,
      navigation: const MzTableNavigation.cells(),
      editing: MzTableEditing(onEdit: app.onEdit, pending: pending),
    );

    Future<void> openAt(WidgetTester tester, int row) async {
      await tapCell(tester, row, 'v');
      await sendKey(tester, LogicalKeyboardKey.enter);
    }

    group('MzColumnType editable:', () {
      test('false (the default) sets no editor', () {
        expect(MzColumnType.number(value: (row) => row).editor, isNull);
        expect(MzColumnType.date(value: (row) => null).editor, isNull);
        expect(MzColumnType.boolean(value: (row) => true).editor, isNull);
        expect(
          MzColumnType.choice<String>(
            value: (row) => 'a',
            options: const ['a'],
          ).editor,
          isNull,
        );
      });

      test('true sets the editor of the type and its kind', () {
        final number = MzColumnType.number(value: (row) => row, editable: true);
        expect(number.editor, isNotNull);
        expect(number.editorKind, MzCellEditorKind.number);
        expect(
          MzColumnType.boolean(value: (row) => true, editable: true).editorKind,
          MzCellEditorKind.checkbox,
        );
        expect(
          MzColumnType.choice<String>(
            value: (row) => 'a',
            options: const ['a'],
            editable: true,
          ).editorKind,
          MzCellEditorKind.choice,
        );
      });
    });

    group('the number editor', () {
      testWidgets('starts from every digit, rejects non-numeric text, commits '
          'a num', (tester) async {
        await pumpTable(
          tester,
          table(
            MzColumnType.number(
              value: (row) => row + 0.125,
              decimals: 1,
              editable: true,
            ),
          ),
        );
        await openAt(tester, 2);
        // Shown as 2.1; the editor keeps the stored precision.
        expect(editorText(tester), '2.125');
        final field = tester.widget<EditableText>(editorField);
        expect(field.keyboardType.decimal, isTrue);
        await typeInEditor(tester, '12x.5');
        expect(editorText(tester), '12x.5');
        await submitEditor(tester);
        expect(editorField, findsOneWidget);
        expect(controller.draft.error, isNotNull);
        expect(app.ends.where((e) => !e.cancelled), isEmpty);
        await typeInEditor(tester, '12.5');
        await submitEditor(tester);
        expect(app.ends.single.value, 12.5);
        expect(app.ends.single.oldValue, 2.125);
      });

      testWidgets('a staged value starts from every digit too', (tester) async {
        // One function gives the editor's start (MzColumn.editValue), for
        // the cell's value and the app's staged one alike (lead ruling 2).
        await pumpTable(
          tester,
          table(
            MzColumnType.number(
              value: (row) => row.toDouble(),
              decimals: 1,
              editable: true,
            ),
            pending: {
              2: {'v': 7.375},
            },
          ),
        );
        await openAt(tester, 2);
        expect(editorText(tester), '7.375');
        await submitEditor(tester);
        expect(app.ends.single.oldValue, 7.375);
        expect(app.ends.single.value, 7.375);
      });

      testWidgets('a text that is no number keeps the editor open', (
        tester,
      ) async {
        await pumpTable(
          tester,
          table(MzColumnType.number(value: (row) => row, editable: true)),
        );
        await openAt(tester, 1);
        await typeInEditor(tester, '1e');
        await submitEditor(tester);
        expect(editorField, findsOneWidget);
        expect(controller.draft.error, isNotNull);
        expect(app.ends.where((e) => !e.cancelled), isEmpty);
      });

      testWidgets("the column's validate refuses a value", (tester) async {
        await pumpTable(
          tester,
          table(
            MzColumnType.number(
              value: (row) => row,
              editable: true,
              validate: (row, value) =>
                  (value ?? 0) < 0 ? 'Not below zero' : null,
            ),
          ),
        );
        await openAt(tester, 1);
        await typeInEditor(tester, '-3');
        await submitEditor(tester);
        expect(editorField, findsOneWidget);
        expect(controller.draft.error, 'Not below zero');
        await typeInEditor(tester, '3');
        await submitEditor(tester);
        expect(editorField, findsNothing);
        expect(app.ends.single.value, 3);
      });
    });

    group('the date editor', () {
      testWidgets('edits ISO text and commits a DateTime', (tester) async {
        await pumpTable(
          tester,
          table(
            MzColumnType.date(
              value: (row) => DateTime(2024, 1, row + 1),
              format: (d) => '${d.day}/${d.month}/${d.year}',
              editable: true,
            ),
          ),
        );
        await openAt(tester, 0);
        expect(editorText(tester), '2024-01-01');
        await typeInEditor(tester, '2025-03-04');
        await submitEditor(tester);
        expect(app.ends.single.value, DateTime(2025, 3, 4));
      });

      testWidgets('formatInEditor edits the shown text', (tester) async {
        await pumpTable(
          tester,
          table(
            MzColumnType.date(
              value: (row) => DateTime(2024, 1, row + 1),
              format: (d) => '${d.day}/${d.month}/${d.year}',
              parse: (text) {
                final [d, m, y] = text.split('/').map(int.parse).toList();
                return DateTime(y, m, d);
              },
              editable: true,
              formatInEditor: true,
            ),
          ),
        );
        await openAt(tester, 1);
        expect(editorText(tester), '2/1/2024');
        await typeInEditor(tester, '5/6/2024');
        await submitEditor(tester);
        expect(app.ends.single.value, DateTime(2024, 6, 5));
      });
    });

    group("an app's editor", () {
      testWidgets('commits through MzCommitEditIntent', (tester) async {
        // An editor asks the table through its intents (Actions.invoke), as
        // EditableText invokes its field's intents (lead ruling 4).
        await pumpTable(
          tester,
          table(
            MzColumnType.number(value: (row) => row),
            editor: (context, cell, draft) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Actions.invoke(
                context,
                MzCommitEditIntent(cell, '42', MzCellEditEndReason.tap),
              ),
              child: const SizedBox.expand(key: ValueKey('mine')),
            ),
          ),
        );
        await openAt(tester, 3);
        expect(find.byKey(const ValueKey('mine')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('mine')));
        await tester.pump();
        expect(app.ends.single.value, 42);
        expect(app.ends.single.reason, MzCellEditEndReason.tap);
        expect(find.byKey(const ValueKey('mine')), findsNothing);
      });

      testWidgets('an Actions above the table overrides the commit', (
        tester,
      ) async {
        final asked = <MzCommitEditIntent>[];
        await pumpTable(
          tester,
          Actions(
            actions: {
              MzCommitEditIntent: CallbackAction<MzCommitEditIntent>(
                onInvoke: asked.add,
              ),
            },
            child: table(
              MzColumnType.number(value: (row) => row, editable: true),
            ),
          ),
        );
        await openAt(tester, 1);
        await typeInEditor(tester, '9');
        await submitEditor(tester);
        expect(asked.single.input, '9');
        expect(app.ends, isEmpty);
      });
    });

    group('the checkbox editor', () {
      final flags = [true, false, true, false, true];
      MzColumnType boolean() =>
          MzColumnType.boolean(value: (row) => flags[row], editable: true);

      testWidgets('Space on the focused cell reports the other value, '
          'without an editor', (tester) async {
        await pumpTable(tester, table(boolean()));
        await tapCell(tester, 1, 'v');
        await sendKey(tester, LogicalKeyboardKey.space);
        expect(find.byType(MzCellCheckboxEditor), findsNothing);
        final end = app.ends.single;
        expect((end.rowId, end.value, end.oldValue), (1, true, false));
      });

      testWidgets('opened, a tap on it commits the other value', (
        tester,
      ) async {
        await pumpTable(tester, table(boolean()));
        await openAt(tester, 0);
        expect(find.byType(MzCellCheckboxEditor), findsOneWidget);
        await tester.tap(find.byType(MzCellCheckboxEditor));
        await tester.pump();
        final end = app.ends.single;
        expect((end.value, end.reason), (false, MzCellEditEndReason.tap));
      });
    });

    group('the choice editor', () {
      MzColumnType choice() => MzColumnType.choice<String>(
        value: (row) => ['red', 'green', 'blue'][row % 3],
        options: const ['red', 'green', 'blue'],
        labelOf: (v) => v.toUpperCase(),
        editable: true,
      );

      testWidgets('opens its list; a pick commits the option', (tester) async {
        await pumpTable(tester, table(choice()));
        await openAt(tester, 0);
        await tester.pump();
        expect(find.text('GREEN'), findsOneWidget);
        await tester.tap(find.text('GREEN'));
        await tester.pump();
        expect(find.text('BLUE'), findsNothing);
        expect(find.byType(MzCellChoiceEditor<String>), findsNothing);
        final end = app.ends.single;
        expect(
          (end.value, end.oldValue, end.cancelled),
          ('green', 'red', false),
        );
      });

      // Ported from the legacy mz_cell_choice_editor_test.dart (the menu
      // there was the Material slot's; the keys are the list's own).
      String? focusedOption() {
        final focus = FocusManager.instance.primaryFocus?.context;
        if (focus == null) return null;
        String? label;
        final texts = find.descendant(
          of: find.byElementPredicate((e) => e == focus),
          matching: find.byType(Text),
        );
        if (texts.evaluate().isNotEmpty) {
          label = (texts.evaluate().first.widget as Text).data;
        }
        return label;
      }

      testWidgets('the menu focuses the current option', (tester) async {
        await pumpTable(tester, table(choice()));
        // Row 1 is 'green'.
        await openAt(tester, 1);
        await tester.pump();
        expect(focusedOption(), 'GREEN');
        await sendKey(tester, LogicalKeyboardKey.arrowDown);
        await sendKey(tester, LogicalKeyboardKey.enter);
        expect(app.ends.single.value, 'blue');
      });

      testWidgets('without a current option it focuses the first', (
        tester,
      ) async {
        await pumpTable(
          tester,
          table(
            MzColumnType.choice<String>(
              value: (row) => null,
              options: const ['red', 'green', 'blue'],
              labelOf: (v) => v.toUpperCase(),
              editable: true,
            ),
          ),
        );
        await openAt(tester, 0);
        await tester.pump();
        expect(focusedOption(), 'RED');
        await sendKey(tester, LogicalKeyboardKey.enter);
        expect(app.ends.single.value, 'red');
      });

      testWidgets('Escape closes the list and cancels the edit, once', (
        tester,
      ) async {
        await pumpTable(tester, table(choice()));
        await openAt(tester, 1);
        await tester.pump();
        expect(find.text('BLUE'), findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.text('BLUE'), findsNothing);
        expect(app.ends.single.cancelled, isTrue);
      });
    });
  });
  group('mz_cell_editors_keys_test', () {
    for (final (name, alignment) in [
      ('a right-aligned', null),
      ('a centered', AlignmentDirectional.center),
      ('a left-aligned', AlignmentDirectional.centerStart),
    ]) {
      testWidgets('Page Up and Page Down in $name number editor', (
        tester,
      ) async {
        await _s1Pump(tester, editMode: MzEditMode.cell, alignment: alignment);
        final text = _s1Text(tester);
        expect(text.text, '1234');
        text.selection = const TextSelection.collapsed(offset: 2);
        await tester.pump();
        await _s1Key(tester, LogicalKeyboardKey.pageUp);
        expect(text.selection, const TextSelection.collapsed(offset: 0));
        await _s1Key(tester, LogicalKeyboardKey.pageDown);
        expect(text.selection, const TextSelection.collapsed(offset: 4));
        text.selection = const TextSelection.collapsed(offset: 2);
        await tester.pump();
        await _s1Key(tester, LogicalKeyboardKey.pageUp, shift: true);
        expect(
          text.selection,
          const TextSelection(baseOffset: 2, extentOffset: 0),
        );
      });

      testWidgets('Up and Down in $name number editor of a row edit', (
        tester,
      ) async {
        final controller = await _s1Pump(
          tester,
          editMode: MzEditMode.row,
          alignment: alignment,
        );
        final text = _s1Text(tester)
          ..selection = const TextSelection.collapsed(offset: 2);
        await tester.pump();
        await _s1Key(tester, LogicalKeyboardKey.arrowUp);
        expect(text.selection, const TextSelection.collapsed(offset: 0));
        await _s1Key(tester, LogicalKeyboardKey.arrowDown);
        expect(text.selection, const TextSelection.collapsed(offset: 4));
        await _s1Key(tester, LogicalKeyboardKey.arrowUp, shift: true);
        expect(
          text.selection,
          const TextSelection(baseOffset: 4, extentOffset: 0),
        );
        // Still editing the same cell.
        expect(controller.cursor.value?.active, isTrue);
      });
    }
  });

  group('regressions & coverage', () {
    testWidgets('Chrome web semantics: MzCellTextEditor exposes enabled '
        'textField with tap/focus keyboard actions, Shortcuts exclude '
        'semantics, and all editors report debugFillProperties', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final events = <MzCellEditEvent>[];
      Completer<DateTime?>? datePick;
      await pumpTable(
        tester,
        MzTableSlots(
          showDatePicker: (_, _) => (datePick = Completer<DateTime?>()).future,
          child: SizedBox(
            width: 450,
            height: 200,
            child: MzTable.builder(
              rowCount: 3,
              rowKey: (i) => i,
              controller: controller,
              itemExtent: 40,
              columns: [
                MzColumn(
                  id: 'name',
                  title: 'Name',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'r$i',
                  value: (i) => 'r$i',
                  editor: (context, cell, draft) => MzCellTextEditor(
                    cell: cell,
                    draft: draft,
                    keyboardType: TextInputType.text,
                  ),
                ),
                MzColumn(
                  id: 'done',
                  title: 'Done',
                  width: const MzColumnWidth.fixed(80),
                  value: (i) => false,
                  editor: (context, cell, draft) =>
                      MzCellCheckboxEditor(cell: cell, draft: draft),
                ),
                MzColumn(
                  id: 'choice',
                  title: 'Choice',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'A',
                  value: (i) => 'A',
                  editor: (context, cell, draft) => MzCellChoiceEditor<String>(
                    cell: cell,
                    draft: draft,
                    options: const ['A', 'B'],
                    labelOf: (v) => '$v',
                  ),
                ),
                MzColumn(
                  id: 'when',
                  title: 'When',
                  width: const MzColumnWidth.fixed(120),
                  value: (i) => DateTime(2025),
                  editor: (context, cell, draft) => MzCellDateEditor(
                    cell: cell,
                    draft: draft,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2030),
                  ),
                ),
              ],
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(onEdit: events.add),
            ),
          ),
        ),
      );
      await tapCell(tester, 0, 'name');
      await sendKey(tester, LogicalKeyboardKey.f2);
      final editorWidget = tester.widget<MzCellTextEditor>(
        find.byType(MzCellTextEditor),
      );
      expect(editorWidget.toString(), contains('cell:'));

      final node = tester.getSemantics(find.byType(MzCellTextEditor));
      final data = node.getSemanticsData();
      expect(data.flagsCollection.isTextField, isTrue);
      expect(data.flagsCollection.isEnabled, Tristate.isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.hasAction(SemanticsAction.focus), isTrue);
      tester.binding.rootPipelineOwner.semanticsOwner!.performAction(
        node.id,
        SemanticsAction.focus,
      );
      await tester.pump();
      // Clearing text flips isEmpty cleanly.
      await tester.enterText(find.byType(EditableText), '');
      await tester.pump();
      await tester.enterText(find.byType(EditableText), 'ok');
      await tester.pump();
      await sendKey(tester, LogicalKeyboardKey.escape);

      // Checkbox editor diagnostics & outside-tap reason.
      await tapCell(tester, 0, 'done');
      await sendKey(tester, LogicalKeyboardKey.f2);
      expect(
        tester
            .widget<MzCellCheckboxEditor>(find.byType(MzCellCheckboxEditor))
            .toString(),
        contains('cell:'),
      );
      await tapCell(tester, 2, 'name');
      expect(
        events.whereType<MzCellEditEnd>().last.reason,
        MzCellEditEndReason.tap,
      );

      // Choice editor diagnostics.
      await tapCell(tester, 0, 'choice');
      await sendKey(tester, LogicalKeyboardKey.f2);
      expect(
        tester
            .widget<MzCellChoiceEditor<String>>(
              find.byType(MzCellChoiceEditor<String>),
            )
            .toString(),
        contains('options:'),
      );
      await sendKey(tester, LogicalKeyboardKey.escape);

      // Date editor diagnostics.
      await tapCell(tester, 0, 'when');
      await sendKey(tester, LogicalKeyboardKey.f2);
      expect(
        tester
            .widget<MzCellDateEditor>(find.byType(MzCellDateEditor))
            .toString(),
        contains('firstDate:'),
      );
      datePick?.complete(null);
      await tester.pumpAndSettle();
      semantics.dispose();
    });

    testWidgets('editorBoxBuilder and choicePickerBuilder slots wrap text, '
        'checkbox, choice, and date editors', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final events = <MzCellEditEvent>[];
      await pumpTable(
        tester,
        MzTableSlots(
          editorBoxBuilder: (context, details) => DecoratedBox(
            decoration: const BoxDecoration(),
            child: details.child,
          ),
          choicePickerBuilder: (context, details) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < details.labels.length; i++)
                GestureDetector(
                  onTap: () => details.onPicked(i),
                  child: Text('pick-${details.labels[i]}'),
                ),
            ],
          ),
          showDatePicker: (_, _) async => DateTime(2025, 2),
          child: MzTableTheme.merge(
            data: MzTableThemeData(
              editorTheme: MzCellEditorThemeData(
                all: MzCellEditorStyle.outlined(),
                checkbox: MzCellEditorStyle.outlined(),
              ),
            ),
            child: SizedBox(
              width: 450,
              height: 200,
              child: MzTable.builder(
                rowCount: 2,
                rowKey: (i) => i,
                controller: controller,
                itemExtent: 40,
                columns: [
                  MzColumn(
                    id: 'name',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'r$i',
                    value: (i) => 'r$i',
                    editor: (context, cell, draft) =>
                        MzCellTextEditor(cell: cell, draft: draft),
                  ),
                  MzColumn(
                    id: 'done',
                    width: const MzColumnWidth.fixed(80),
                    value: (_) => false,
                    editor: (context, cell, draft) =>
                        MzCellCheckboxEditor(cell: cell, draft: draft),
                  ),
                  MzColumn(
                    id: 'choice',
                    width: const MzColumnWidth.fixed(100),
                    text: (_) => 'A',
                    value: (_) => 'A',
                    editor: (context, cell, draft) =>
                        MzCellChoiceEditor<String>(
                          cell: cell,
                          draft: draft,
                          options: const ['A', 'B'],
                          labelOf: (v) => '$v',
                        ),
                  ),
                  MzColumn(
                    id: 'when',
                    width: const MzColumnWidth.fixed(120),
                    value: (_) => DateTime(2025),
                    editor: (context, cell, draft) =>
                        MzCellDateEditor(cell: cell, draft: draft),
                  ),
                ],
                navigation: const MzTableNavigation.cells(),
                editing: MzTableEditing(onEdit: events.add),
              ),
            ),
          ),
        ),
      );
      await tapCell(tester, 0, 'name');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await sendKey(tester, LogicalKeyboardKey.escape);

      await tapCell(tester, 0, 'done');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await sendKey(tester, LogicalKeyboardKey.escape);

      await tapCell(tester, 0, 'choice');
      await sendKey(tester, LogicalKeyboardKey.f2);
      expect(find.text('pick-B'), findsOneWidget);
      await tester.tap(find.text('pick-B'));
      await tester.pumpAndSettle();
      expect(events.whereType<MzCellEditEnd>().last.value, 'B');

      await tapCell(tester, 0, 'when');
      await sendKey(tester, LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(events.whereType<MzCellEditEnd>().last.value, DateTime(2025, 2));
    });

    testWidgets(
      'checkbox int value, choice cancel on close, date non-DateTime parse '
      'and editor draft swap',
      (tester) async {
        final ctrl = MzTableController();
        final altDraft = MzEditDraft()
          ..begin(
            const MzTableVicinity(row: 0, rowKey: 0, column: 't'),
            text: 'bye',
          );
        addTearDown(() {
          ctrl.dispose();
          altDraft.dispose();
        });
        var useAlt = false;
        var openedPicker = 0;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          MzTableSlots(
            showDatePicker: (context, details) async {
              openedPicker++;
              return DateTime(2026, 3, 4);
            },
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTable.builder(
                  controller: ctrl,
                  rowCount: 2,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 't',
                      title: 'T',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'hi$i',
                      editor: (c, cell, draft) => MzCellTextEditor(
                        cell: cell,
                        draft: useAlt ? altDraft : draft,
                      ),
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(100),
                      value: (i) => 1,
                      text: (i) => '1',
                      editor: (c, cell, draft) => MzCellCheckboxEditor(
                        cell: cell,
                        draft: draft,
                        editorStyle: MzCellEditorStyle(
                          border: Border.all(color: const Color(0xFF3366CC)),
                        ),
                      ),
                    ),
                    MzColumn(
                      id: 'd',
                      title: 'D',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'not-a-date',
                      editor: (c, cell, draft) =>
                          MzCellDateEditor(cell: cell, draft: draft),
                    ),
                  ],
                  navigation: const MzTableNavigation.cells(),
                  editing: MzTableEditing(onEdit: (_) {}),
                );
              },
            ),
          ),
        );
        // Open text editor, swap draft, invoke vertical line/page selection intents.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 't',
          active: true,
        );
        await tester.pumpAndSettle();
        rebuild(() => useAlt = true);
        await tester.pump();
        rebuild(() => useAlt = false);
        await tester.pump();

        // Open checkbox editor with int value 1 + editorStyle border, tap it.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'b',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(MzCellCheckboxEditor));
        await tester.pumpAndSettle();

        // Open date editor with non-DateTime text; picker opens and closes.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'd',
          active: true,
        );
        await tester.pumpAndSettle();
        expect(openedPicker, greaterThanOrEqualTo(1));
      },
    );

    testWidgets(
      'text editor semantics tap, checkbox outside-tap commit, and choice '
      'Escape cancel',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final events = <MzCellEditEvent>[];
        await pumpTable(
          tester,
          Column(
            children: [
              const ColoredBox(
                key: ValueKey('outside'),
                color: Color(0x00000000),
                child: SizedBox(height: 30, width: 100),
              ),
              Expanded(
                child: MzTable.builder(
                  controller: ctrl,
                  autofocus: true,
                  rowCount: 2,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 't',
                      title: 'T',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'hi$i',
                      editor: (c, cell, draft) =>
                          MzCellTextEditor(cell: cell, draft: draft),
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(80),
                      value: (i) => true,
                      text: (i) => 'true',
                      editor: (c, cell, draft) =>
                          MzCellCheckboxEditor(cell: cell, draft: draft),
                    ),
                    MzColumn(
                      id: 'c',
                      title: 'C',
                      width: const MzColumnWidth.fixed(100),
                      value: (i) => 'A',
                      text: (i) => 'A',
                      editor: (c, cell, draft) => MzCellChoiceEditor<String>(
                        cell: cell,
                        draft: draft,
                        options: const ['A', 'B'],
                        labelOf: (v) => '$v',
                      ),
                    ),
                  ],
                  navigation: const MzTableNavigation.cells(),
                  editing: MzTableEditing(onEdit: events.add),
                ),
              ),
            ],
          ),
        );
        // 1. Open text editor and trigger semantics tap (_requestKeyboard).
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 't',
          active: true,
        );
        await tester.pumpAndSettle();
        tester.semantics.tap(find.semantics.byLabel('T').last);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();

        // 2. Open checkbox editor and tap outside to commitAway.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'b',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('outside')));
        await tester.pumpAndSettle();

        // 3. Open choice editor and press Escape to close without pick.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'c',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(events, isNotEmpty);
        semantics.dispose();
      },
    );

    testWidgets(
      'date text-mode rebuild keeps EditableText focus, non-text editors '
      'forward error/errorBorder/fillColor, and choice endEdit skips parse',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        var tick = 0;
        late StateSetter rebuild;
        var parseCalls = 0;
        final boxErrors = <MzCellEditorKind, bool>{};
        await pumpTable(
          tester,
          MzTableSlots(
            editorBoxBuilder: (context, details) {
              boxErrors[details.kind] = details.error;
              return details.child;
            },
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTable.builder(
                  controller: ctrl,
                  autofocus: true,
                  rowCount: 2,
                  rowKey: (i) => i,
                  columns: [
                    MzColumn(
                      id: 'd',
                      title: 'Date $tick',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => '2026-01-0${i + 1}',
                      editor: (c, cell, draft) =>
                          MzCellDateEditor(cell: cell, draft: draft),
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'Bool',
                      width: const MzColumnWidth.fixed(90),
                      value: (i) => false,
                      text: (i) => 'false',
                      validate: (_, v) => 'bad bool',
                      editor: (c, cell, draft) => MzCellCheckboxEditor(
                        cell: cell,
                        draft: draft,
                        editorStyle: const MzCellEditorStyle(
                          fillColor: Color(0xFFEEEEEE),
                          errorBorder: RoundedRectangleBorder(
                            side: BorderSide(color: Color(0xFFFF0000)),
                          ),
                        ),
                      ),
                    ),
                    MzColumn(
                      id: 'c',
                      title: 'Choice',
                      width: const MzColumnWidth.fixed(100),
                      type: MzColumnType.choice<String>(
                        value: (i) => 'A',
                        options: const ['A', 'A', 'B'],
                        labelOf: (v) => v,
                        editable: true,
                      ),
                    ),
                  ],
                  navigation: const MzTableNavigation.cells(),
                  editing: MzTableEditing(
                    parse: (col, text) {
                      parseCalls++;
                      return text;
                    },
                    onEdit: (_) {},
                  ),
                );
              },
            ),
          ),
        );

        // 1. Date editor without showDatePicker delegates to MzCellTextEditor;
        // parent rebuild must not steal focus from EditableText.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'd',
          active: true,
        );
        await tester.pumpAndSettle();
        final editable = tester.widget<EditableText>(find.byType(EditableText));
        expect(editable.focusNode.hasFocus, isTrue);
        expect(editable.autofillHints, isNull);
        for (final call in tester.testTextInput.log.where(
          (c) => c.method == 'TextInput.setClient',
        )) {
          final config = (call.arguments as List<Object?>)[1]! as Map;
          expect(config['autofill'], isNull);
        }
        rebuild(() => tick++);
        await tester.pump();
        expect(editable.focusNode.hasFocus, isTrue);

        // 2. Checkbox editor with validation error forwards error: true to
        // MzCellEditorBoxDetails.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'b',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(MzCellCheckboxEditor));
        await tester.pump();
        expect(boxErrors[MzCellEditorKind.checkbox], isTrue);

        // 3. Choice editor with duplicate options commits via endEdit() with
        // picked: true (skips editing.parse on already-parsed String).
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'c',
          active: true,
        );
        await tester.pumpAndSettle();
        parseCalls = 0;
        expect(ctrl.endEdit(), isTrue);
        await tester.pumpAndSettle();
        expect(parseCalls, 0);
      },
    );

    testWidgets(
      'text editor vertical selection extensions, Material checkbox tap, '
      'dropdown tap-outside commit, and standalone scrollable viewport check',
      (tester) async {
        // 1. Shift+Down and Shift+PageDown in MzCellTextEditor invoke
        // _MzLineEndAction for ExtendSelectionVerticallyToAdjacentLine/Page.
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final events = <MzCellEditEvent>[];
        var mode = MzEditMode.cell;
        late StateSetter rebuildMode;
        await pumpTable(
          tester,
          MzMaterialTableTheme(
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuildMode = setState;
                return Column(
                  children: [
                    const SizedBox(height: 30, child: Text('OutsideBanner')),
                    Expanded(
                      child: MzTable.builder(
                        controller: ctrl,
                        rowCount: 3,
                        rowKey: (i) => i,
                        itemExtent: 36,
                        navigation: const MzTableNavigation.cells(),
                        editing: MzTableEditing(mode: mode, onEdit: events.add),
                        columns: [
                          MzColumn(
                            id: 't',
                            width: const MzColumnWidth.fixed(140),
                            text: (i) => 'hello $i',
                            editor: (c, cell, d) =>
                                MzCellTextEditor(cell: cell, draft: d),
                          ),
                          MzColumn(
                            id: 'b',
                            width: const MzColumnWidth.fixed(100),
                            type: MzColumnType.boolean(
                              value: (_) => false,
                              editable: true,
                            ),
                          ),
                          MzColumn(
                            id: 'c',
                            width: const MzColumnWidth.fixed(140),
                            type: MzColumnType.choice<String>(
                              value: (_) => 'A',
                              options: const ['A', 'B'],
                              labelOf: (v) => v,
                              editable: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
        await tapCell(tester, 0, 't');
        await sendKey(tester, LogicalKeyboardKey.f2);
        final editableCtx = tester.element(find.byType(EditableText));
        expect(
          Actions.find<ExtendSelectionVerticallyToAdjacentLineIntent>(
            editableCtx,
          ).isEnabled(
            const ExtendSelectionVerticallyToAdjacentLineIntent(
              forward: true,
              collapseSelection: false,
            ),
          ),
          isTrue,
        );
        expect(
          Actions.find<ExtendSelectionVerticallyToAdjacentPageIntent>(
            editableCtx,
          ).isEnabled(
            const ExtendSelectionVerticallyToAdjacentPageIntent(
              forward: true,
              collapseSelection: false,
            ),
          ),
          isTrue,
        );
        await tester.pump();
        await sendKey(tester, LogicalKeyboardKey.escape);

        // 2. Tap inner Material Checkbox inside MzCellCheckboxEditor.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'b',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(Checkbox));
        await tester.pumpAndSettle();
        expect(
          events.whereType<MzCellEditEnd>().any(
            (e) => e.columnId == 'b' && e.value == true,
          ),
          isTrue,
        );

        // 3. In row mode, open choice editor, close popup with Escape (editor
        // stays open), then tap outside -> _commitAway commits.
        events.clear();
        rebuildMode(() => mode = MzEditMode.row);
        await tester.pump();
        await tapCell(tester, 0, 'c');
        await sendKey(tester, LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        // Close popup menu while keeping editor open in row mode.
        await sendKey(tester, LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(MzCellChoiceEditor<String>), findsOneWidget);
        await tester.tap(find.text('OutsideBanner'));
        await tester.pumpAndSettle();
        expect(events.whereType<MzCellEditEnd>(), isNotEmpty);

        // 4. Standalone MzCellTextEditor inside SingleChildScrollView (no
        // MzTableNode) exercises Scrollable.maybeOf fallback.
        final draft = MzEditDraft();
        addTearDown(draft.dispose);
        const cell = MzTableVicinity(row: 0, column: 't', rowKey: 0);
        draft.begin(cell, value: 'init', text: 'init');
        final plan = MzColumnPlan(const [
          MzColumn(id: 't', width: MzColumnWidth.fixed(120)),
        ]);
        final cache = MzTextCache();
        final off = ViewportOffset.zero();
        addTearDown(() {
          cache.dispose();
          off.dispose();
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  const SizedBox(height: 40, child: Text('OutsideScroll')),
                  Expanded(
                    child: SingleChildScrollView(
                      child: MzTableScope(
                        plan: plan,
                        columns: plan.columns,
                        theme: const MzTableThemeData(),
                        textCache: cache,
                        textStyle: const TextStyle(),
                        textScaler: TextScaler.noScaling,
                        horizontal: (body: off, leading: null, trailing: null),
                        style: null,
                        columnCacheExtent: 0,
                        child: SizedBox(
                          width: 200,
                          height: 40,
                          child: MzCellTextEditor(cell: cell, draft: draft),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('OutsideScroll'));
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'non-text editors (choice, date, checkbox) show validation error popover',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final pickedDate = DateTime(2026, 4);
        await pumpTable(
          tester,
          MzTableSlots(
            showDatePicker: (context, details) async => pickedDate,
            child: MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              controller: ctrl,
              itemExtent: 40,
              columns: [
                MzColumn(
                  id: 'choice',
                  title: 'Choice',
                  width: const MzColumnWidth.fixed(100),
                  type: MzColumnType.choice<String>(
                    value: (_) => 'A',
                    options: const ['A', 'B'],
                    labelOf: (v) => v,
                    editable: true,
                    validate: (_, v) =>
                        v == 'B' ? 'Choice B is forbidden' : null,
                  ),
                ),
                MzColumn(
                  id: 'date',
                  title: 'Date',
                  width: const MzColumnWidth.fixed(120),
                  type: MzColumnType.date(
                    value: (_) => DateTime(2026, 3),
                    editable: true,
                    validate: (_, v) =>
                        v == pickedDate ? 'April 1 is blocked' : null,
                  ),
                ),
                MzColumn(
                  id: 'flag',
                  title: 'Flag',
                  width: const MzColumnWidth.fixed(100),
                  type: MzColumnType.boolean(
                    value: (_) => false,
                    editable: true,
                    validate: (_, v) => v ? 'Cannot enable flag' : null,
                  ),
                ),
              ],
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(onEdit: (_) {}),
            ),
          ),
        );

        // 1. Choice editor validation error popover.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'choice',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('B'));
        await tester.pumpAndSettle();
        expect(find.text('Choice B is forbidden'), findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        // 2. Date editor validation error popover.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'date',
          active: true,
        );
        await tester.pumpAndSettle();
        expect(find.text('April 1 is blocked'), findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        // 3. Checkbox editor validation error popover.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'flag',
          active: true,
        );
        await tester.pumpAndSettle();
        await sendKey(tester, LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(find.text('Cannot enable flag'), findsOneWidget);
        await sendKey(tester, LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'clicking an external focus-taking widget commits the editor without '
      'stealing focus back to the table; external Discard still cancels',
      (tester) async {
        final ctrl = MzTableController();
        final tableFocus = FocusNode(debugLabel: 'table');
        final extFocus = FocusNode(debugLabel: 'external');
        addTearDown(ctrl.dispose);
        addTearDown(tableFocus.dispose);
        addTearDown(extFocus.dispose);

        final events = <MzCellEditEvent>[];
        await pumpTable(
          tester,
          MzTableSlots(
            showDatePicker: (_, _) async => null,
            child: Column(
              children: [
                Row(
                  children: [
                    Focus(
                      focusNode: extFocus,
                      child: GestureDetector(
                        onTap: extFocus.requestFocus,
                        child: const SizedBox(
                          width: 120,
                          height: 36,
                          child: Text('TakeFocus'),
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => ctrl.endEdit(cancel: true),
                      child: const SizedBox(
                        width: 100,
                        height: 36,
                        child: Text('Discard'),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    controller: ctrl,
                    focusNode: tableFocus,
                    itemExtent: 36,
                    navigation: const MzTableNavigation.cells(),
                    editing: MzTableEditing(onEdit: events.add),
                    columns: [
                      MzColumn(
                        id: 't',
                        title: 'T',
                        width: const MzColumnWidth.fixed(100),
                        text: (i) => 'hi$i',
                        editor: (c, cell, draft) =>
                            MzCellTextEditor(cell: cell, draft: draft),
                      ),
                      MzColumn(
                        id: 'b',
                        title: 'B',
                        width: const MzColumnWidth.fixed(80),
                        value: (_) => true,
                        text: (_) => 'true',
                        editor: (c, cell, draft) =>
                            MzCellCheckboxEditor(cell: cell, draft: draft),
                      ),
                      MzColumn(
                        id: 'c',
                        title: 'C',
                        width: const MzColumnWidth.fixed(100),
                        value: (_) => 'A',
                        text: (_) => 'A',
                        editor: (c, cell, draft) => MzCellChoiceEditor<String>(
                          cell: cell,
                          draft: draft,
                          options: const ['A', 'B'],
                          labelOf: (v) => '$v',
                        ),
                      ),
                      MzColumn(
                        id: 'd',
                        title: 'D',
                        width: const MzColumnWidth.fixed(100),
                        type: MzColumnType.date(
                          value: (_) => DateTime(2026, 3),
                          editable: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );

        // 1. Text editor: click external focus-taking widget -> commits and
        // preserves external focus.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 't',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText), 'updated');
        await tester.pump();
        await tester.tap(find.text('TakeFocus'));
        await tester.pumpAndSettle();
        expect(ctrl.cursor.value?.active, isFalse);
        expect(events.whereType<MzCellEditEnd>().last.value, 'updated');
        expect(extFocus.hasFocus, isTrue);
        expect(tableFocus.hasFocus, isFalse);

        // 2. Checkbox editor: click external focus-taking widget -> commits
        // and preserves external focus.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 'b',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('TakeFocus'));
        await tester.pumpAndSettle();
        expect(ctrl.cursor.value?.active, isFalse);
        expect(extFocus.hasFocus, isTrue);
        expect(tableFocus.hasFocus, isFalse);

        // 3. Choice editor (opened via moved/closed picker): click external
        // focus-taking widget -> commits and preserves external focus.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 't',
          active: true,
        );
        await tester.pumpAndSettle();
        await sendKey(tester, LogicalKeyboardKey.tab);
        await sendKey(tester, LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(find.byType(MzCellChoiceEditor<String>), findsOneWidget);
        await tester.tap(find.text('TakeFocus'));
        await tester.pumpAndSettle();
        expect(ctrl.cursor.value?.active, isFalse);
        expect(extFocus.hasFocus, isTrue);
        expect(tableFocus.hasFocus, isFalse);

        // 4. Date editor (opened via moved/closed picker): click external
        // focus-taking widget -> commits and preserves external focus.
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 't',
          active: true,
        );
        await tester.pumpAndSettle();
        await sendKey(tester, LogicalKeyboardKey.tab);
        await sendKey(tester, LogicalKeyboardKey.tab);
        await sendKey(tester, LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(find.byType(MzCellDateEditor), findsOneWidget);
        await tester.tap(find.text('TakeFocus'));
        await tester.pumpAndSettle();
        expect(ctrl.cursor.value?.active, isFalse);
        expect(extFocus.hasFocus, isTrue);
        expect(tableFocus.hasFocus, isFalse);

        // 5. External Discard button still cancels cleanly without committing.
        final endsBeforeDiscard = events.whereType<MzCellEditEnd>().length;
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 0,
          column: 't',
          active: true,
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText), 'discard-me');
        await tester.pump();
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(ctrl.cursor.value?.active, isFalse);
        expect(events.whereType<MzCellEditEnd>().length, endsBeforeDiscard);
      },
    );

    testWidgets(
      'MzCellChoiceEditor popup dismisses on horizontal wheel/jumpTo and '
      'vertical scroll without leaks',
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
                  width: 320,
                  height: 220,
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
                        id: 'role',
                        title: 'Role',
                        width: const MzColumnWidth.fixed(120),
                        type: MzColumnType.choice(
                          value: (_) => 'Admin',
                          options: const ['Admin', 'Editor', 'Viewer'],
                          editable: true,
                        ),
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
            ),
          ),
        );

        Future<void> openChoice() async {
          ctrl.cursor.value = const MzCellPosition(
            row: 0,
            rowKey: 0,
            column: 'role',
            active: true,
          );
          await tester.pump();
          await tester.pump();
          expect(find.text('Editor'), findsOneWidget);
        }

        // 1. Horizontal programmatic jumpTo dismisses the choice popup.
        await openChoice();
        hScroll.jumpTo(80);
        await tester.pump();
        expect(find.text('Editor'), findsNothing);

        // 2. Horizontal pointer wheel scroll dismisses the choice popup.
        hScroll.jumpTo(0);
        await tester.pump();
        await openChoice();
        await tester.sendEventToBinding(
          const PointerScrollEvent(
            position: Offset(280, 160),
            scrollDelta: Offset(60, 0),
          ),
        );
        await tester.pump();
        expect(find.text('Editor'), findsNothing);

        // 3. Vertical scroll dismisses the choice popup.
        hScroll.jumpTo(0);
        await tester.pump();
        await openChoice();
        vScroll.jumpTo(120);
        await tester.pump();
        expect(find.text('Editor'), findsNothing);

        // 4. Unmounting while open detaches listeners cleanly without leaks.
        vScroll.jumpTo(0);
        await tester.pump();
        await openChoice();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    group('MzCellEditorHost (0.3.0)', () {
      testWidgets(
        'wraps a custom TextField with auto-focus, text sync, Tab/Shift+Tab/ '
        'Arrow/F2/Escape navigation, explicit commit, and validation popover',
        (tester) async {
          final ctrl = MzTableController();
          addTearDown(ctrl.dispose);
          final updates = <String>[];
          final commits = <(int, Object, Object?, MzCellEditEndReason)>[];
          MzCellEditorController? latest;
          var rejectBad = true;
          var showErrorPopover = true;

          Widget buildHost(
            BuildContext context,
            MzTableVicinity cell,
            MzEditDraft draft,
          ) => MzCellEditorHost(
            cell: cell,
            draft: draft,
            editorStyle: MzCellEditorStyle.outlined(),
            showErrorPopover: showErrorPopover,
            builder: (context, editor) {
              latest = editor;
              return TextField(
                focusNode: editor.focusNode,
                controller: editor.textController,
                onSubmitted: (_) => editor.commit(),
              );
            },
          );

          late StateSetter rebuild;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    return SizedBox(
                      width: 480,
                      height: 300,
                      child: MzTable.builder(
                        rowCount: 3,
                        rowKey: (i) => i,
                        controller: ctrl,
                        navigation: const MzTableNavigation.cells(),
                        editing: MzTableEditing(
                          validate: (row, col, value) =>
                              rejectBad && value == 'bad' ? 'Bad value' : null,
                          onEdit: (e) {
                            if (e is MzCellEditUpdate) {
                              updates.add(e.text.text);
                            } else if (e is MzCellEditEnd) {
                              commits.add((
                                e.row,
                                e.columnId,
                                e.value,
                                e.reason,
                              ));
                            }
                          },
                        ),
                        columns: [
                          MzColumn(
                            id: 'a',
                            title: 'A',
                            width: const MzColumnWidth.fixed(160),
                            text: (i) => 'a$i',
                            editor: buildHost,
                          ),
                          MzColumn(
                            id: 'b',
                            title: 'B',
                            width: const MzColumnWidth.fixed(160),
                            text: (i) => 'b$i',
                            editor: buildHost,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          );

          // Open cell (0, 'a') via tap + F2.
          await tapCell(tester, 0, 'a');
          await sendKey(tester, LogicalKeyboardKey.f2);
          expect(latest, isNotNull);
          expect(latest!.ownsDraft, isTrue);
          expect(latest!.entering, isFalse);
          expect(
            latest!.cell,
            const MzTableVicinity(row: 0, column: 'a', rowKey: 0),
          );
          expect(latest!.draft, same(ctrl.draft));
          expect(latest!.value, 'a0');
          expect(latest!.errorText, isNull);
          expect(latest!.validation, isNull);
          expect(latest!.focusNode.hasFocus, isTrue);

          // Programmatic setText updates textController and emits update.
          latest!.setText('hello');
          await tester.pump();
          expect(latest!.textController!.text, 'hello');
          expect(updates, contains('hello'));

          // Tab commits and moves to (0, 'b').
          await sendKey(tester, LogicalKeyboardKey.tab);
          expect(commits.last, (0, 'a', 'hello', MzCellEditEndReason.tab));
          expect(ctrl.cursor.value?.column, 'b');

          // Enter validation failure: errorText & validation exposed + popover.
          latest!.setText('bad');
          await tester.pump();
          latest!.commit();
          await tester.pump();
          expect(latest!.errorText, 'Bad value');
          expect(latest!.validation?.message, 'Bad value');
          expect(find.text('Bad value'), findsOneWidget);

          // Hide error popover when showErrorPopover is false.
          rebuild(() => showErrorPopover = false);
          await tester.pump();
          expect(find.text('Bad value'), findsNothing);

          // Cancel via controller restores and exits edit.
          latest!.cancel();
          await tester.pump();
          expect(commits.last.$4, MzCellEditEndReason.escape);
          expect(ctrl.cursor.value?.active, isFalse);

          // Explicit commit(value) including commit(null).
          await sendKey(tester, LogicalKeyboardKey.f2);
          latest!.commit('forced');
          await tester.pump();
          expect(commits.last, (0, 'b', 'forced', MzCellEditEndReason.enter));

          await sendKey(tester, LogicalKeyboardKey.f2);
          latest!.commit(null);
          await tester.pump();
          expect(commits.last, (0, 'b', null, MzCellEditEndReason.enter));

          // Enter mode (typing) + F2 toggles Enter mode + ArrowDown commits.
          await tapCell(tester, 0, 'a');
          await sendKey(tester, LogicalKeyboardKey.f2);
          expect(latest!.draft.entering, isFalse);
          await sendKey(tester, LogicalKeyboardKey.f2);
          expect(latest!.draft.entering, isTrue);
          await sendKey(tester, LogicalKeyboardKey.arrowDown);
          expect(commits.last.$4, MzCellEditEndReason.arrow);
          expect(ctrl.cursor.value?.row, 1);
          rejectBad = false;
        },
      );

      testWidgets(
        'custom non-text stepper uses setValue across Tab, outside tap, '
        'commitOnFocusLoss, handleNavigationKeys, and MzRowEditors.all preview',
        (tester) async {
          final ctrl = MzTableController();
          addTearDown(ctrl.dispose);
          final commits = <(int, Object, Object?, MzCellEditEndReason)>[];
          var commitOnFocusLoss = true;
          var handleNavigationKeys = true;
          var rowMode = false;
          var keyHandlerHits = 0;
          final controllers = <Object, MzCellEditorController>{};

          Widget stepperEditor(
            BuildContext context,
            MzTableVicinity cell,
            MzEditDraft draft,
          ) => MzCellEditorHost(
            cell: cell,
            draft: draft,
            kind: MzCellEditorKind.number,
            commitOnFocusLoss: commitOnFocusLoss,
            handleNavigationKeys: handleNavigationKeys,
            builder: (context, editor) {
              controllers[cell.column] = editor;
              final current = (editor.value as num?) ?? 0;
              return Focus(
                focusNode: editor.focusNode,
                onKeyEvent: (node, event) {
                  if (!handleNavigationKeys &&
                      event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.escape) {
                    keyHandlerHits++;
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('v:$current'),
                    GestureDetector(
                      key: ValueKey('inc-${cell.column}'),
                      onTap: () => editor.setValue(current + 1),
                      child: const Text('+'),
                    ),
                  ],
                ),
              );
            },
          );

          late StateSetter rebuild;
          final outsideFocus = FocusNode();
          addTearDown(outsideFocus.dispose);

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    return Column(
                      children: [
                        Focus(
                          focusNode: outsideFocus,
                          child: const SizedBox(
                            key: Key('outside-box'),
                            width: 100,
                            height: 30,
                          ),
                        ),
                        Expanded(
                          child: SizedBox(
                            width: 480,
                            child: MzTable.builder(
                              rowCount: 2,
                              rowKey: (i) => i,
                              controller: ctrl,
                              navigation: const MzTableNavigation.cells(),
                              editing: MzTableEditing(
                                mode: rowMode
                                    ? MzEditMode.row
                                    : MzEditMode.cell,
                                rowEditors: rowMode
                                    ? MzRowEditors.all
                                    : MzRowEditors.active,
                                onEdit: (e) {
                                  if (e is MzCellEditEnd) {
                                    commits.add((
                                      e.row,
                                      e.columnId,
                                      e.value,
                                      e.reason,
                                    ));
                                  }
                                },
                              ),
                              columns: [
                                MzColumn(
                                  id: 'qty',
                                  title: 'Qty',
                                  width: const MzColumnWidth.fixed(160),
                                  value: (i) => (i + 1) * 10,
                                  editor: stepperEditor,
                                ),
                                MzColumn(
                                  id: 'max',
                                  title: 'Max',
                                  width: const MzColumnWidth.fixed(160),
                                  value: (i) => (i + 1) * 100,
                                  editor: stepperEditor,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );

          // Open (0, 'qty'), tap '+' -> setValue(11), then Tab commits 11!
          await tapCell(tester, 0, 'qty');
          await sendKey(tester, LogicalKeyboardKey.f2);
          await tester.tap(find.byKey(const ValueKey('inc-qty')));
          await tester.pump();
          expect(controllers['qty']!.value, 11);
          await sendKey(tester, LogicalKeyboardKey.tab);
          expect(commits.last, (0, 'qty', 11, MzCellEditEndReason.tab));

          // Now on (0, 'max'): tap '+' -> 101, then focus leaves -> commits!
          await tester.tap(find.byKey(const ValueKey('inc-max')));
          await tester.pump();
          outsideFocus.requestFocus();
          await tester.pump();
          expect(commits.last, (0, 'max', 101, MzCellEditEndReason.focusLeft));

          // commitOnFocusLoss: false keeps edit open on focus loss & outside
          // tap.
          rebuild(() => commitOnFocusLoss = false);
          await tester.pump();
          await tapCell(tester, 0, 'qty');
          await sendKey(tester, LogicalKeyboardKey.f2);
          final beforeCount = commits.length;
          outsideFocus.requestFocus();
          await tester.pump();
          await tester.tap(find.byKey(const Key('outside-box')));
          await tester.pump();
          expect(commits.length, beforeCount);
          expect(ctrl.cursor.value?.active, isTrue);

          // With commitOnFocusLoss: true, outside tap commits the custom value!
          rebuild(() => commitOnFocusLoss = true);
          await tester.pump();
          controllers['qty']!.setValue(42);
          await tester.pump();
          await tester.tap(find.byKey(const Key('outside-box')));
          await tester.pump();
          expect(commits.last, (0, 'qty', 42, MzCellEditEndReason.focusLeft));

          // handleNavigationKeys: false lets child intercept Escape.
          rebuild(() {
            commitOnFocusLoss = true;
            handleNavigationKeys = false;
          });
          await tester.pump();
          await tapCell(tester, 0, 'qty');
          await sendKey(tester, LogicalKeyboardKey.f2);
          await sendKey(tester, LogicalKeyboardKey.escape);
          expect(keyHandlerHits, 1);
          expect(ctrl.cursor.value?.active, isTrue);
          controllers['qty']!.cancel();
          await tester.pump();

          // MzRowEditors.all mounts inactive preview host on sibling 'max'.
          rebuild(() {
            handleNavigationKeys = true;
            rowMode = true;
          });
          await tester.pump();
          controllers.clear();
          await tapCell(tester, 0, 'qty');
          await sendKey(tester, LogicalKeyboardKey.f2);
          expect(controllers['qty']!.ownsDraft, isTrue);
          expect(controllers['max']!.ownsDraft, isFalse);
          expect(controllers['max']!.entering, isFalse);
          expect(controllers['max']!.textController?.text, '100');
          expect(controllers['max']!.errorText, isNull);
          expect(controllers['max']!.validation, isNull);
          expect(controllers['max']!.value, 100);
          // Inactive preview controller methods are safe no-ops.
          controllers['max']!.setText('ignored');
          controllers['max']!.setValue(999);
          controllers['max']!.commit();
          controllers['max']!.cancel();
          await tester.pump();

          // Diagnostics coverage on MzCellEditorHost.
          final host = MzCellEditorHost(
            cell: const MzTableVicinity(row: 0, column: 'qty'),
            draft: ctrl.draft,
            kind: MzCellEditorKind.number,
            editorStyle: MzCellEditorStyle.outlined(),
            showErrorPopover: false,
            commitOnFocusLoss: false,
            handleNavigationKeys: false,
            builder: (_, _) => const SizedBox.shrink(),
          );
          final desc = host.toStringDeep();
          expect(desc, contains('cell'));
          expect(desc, contains('number'));
          expect(desc, contains('editorStyle'));
          expect(desc, contains('no error popover'));
          expect(desc, contains('no commit on focus loss'));
          expect(desc, contains('no navigation keys'));
        },
      );

      testWidgets(
        'supports choice/checkbox sideways shortcuts and reparenting activate()',
        (tester) async {
          final ctrl = MzTableController();
          addTearDown(ctrl.dispose);
          final hostKey = GlobalKey();
          var reparent = false;
          late StateSetter rebuild;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    return SizedBox(
                      width: 320,
                      height: 200,
                      child: MzTable.builder(
                        rowCount: 2,
                        rowKey: (i) => i,
                        controller: ctrl,
                        navigation: const MzTableNavigation.cells(),
                        editing: MzTableEditing(onEdit: (_) {}),
                        columns: [
                          MzColumn(
                            id: 'role',
                            title: 'Role',
                            width: const MzColumnWidth.fixed(160),
                            text: (i) => 'r$i',
                            editor: (context, cell, draft) {
                              final host = MzCellEditorHost(
                                key: hostKey,
                                cell: cell,
                                draft: draft,
                                kind: MzCellEditorKind.choice,
                                builder: (context, editor) => Focus(
                                  focusNode: editor.focusNode,
                                  child: Text('${editor.value}'),
                                ),
                              );
                              return reparent
                                  ? SizedBox(child: host)
                                  : Padding(
                                      padding: EdgeInsets.zero,
                                      child: host,
                                    );
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          );

          await tapCell(tester, 0, 'role');
          await sendKey(tester, LogicalKeyboardKey.f2);
          expect(ctrl.cursor.value?.active, isTrue);
          // Reparenting the GlobalKey triggers deactivate() -> activate().
          rebuild(() => reparent = true);
          await tester.pump();
          expect(ctrl.cursor.value?.active, isTrue);
          await sendKey(tester, LogicalKeyboardKey.escape);
          expect(ctrl.cursor.value?.active, isFalse);
        },
      );
    });

    group('MzCellTextEditor native pointer selection (0.3.0)', () {
      testWidgets(
        'supports click caret placement, drag select, double-click word/number '
        'select, triple-click select all, and Shift+click extend',
        (tester) async {
          final ctrl = MzTableController();
          addTearDown(ctrl.dispose);
          final commits = <(Object, Object?)>[];

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 560,
                  height: 240,
                  child: MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    controller: ctrl,
                    navigation: const MzTableNavigation.cells(),
                    editing: MzTableEditing(
                      trigger: MzEditTrigger.tap,
                      onEdit: (e) {
                        if (e is MzCellEditEnd && !e.cancelled) {
                          commits.add((e.columnId, e.value));
                        }
                      },
                    ),
                    columns: [
                      MzColumn(
                        id: 'text',
                        title: 'Text',
                        width: const MzColumnWidth.fixed(260),
                        text: (i) => i == 0 ? 'hello world' : 'alpha beta',
                        editor: (context, cell, draft) => MzCellTextEditor(
                          cell: cell,
                          draft: draft,
                          editorStyle: MzCellEditorStyle.outlined(),
                        ),
                      ),
                      MzColumn(
                        id: 'num',
                        title: 'Num',
                        width: const MzColumnWidth.fixed(180),
                        type: MzColumnType.number(
                          value: (i) => i == 0 ? 12345 : 67890,
                          editable: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          // 1. Open text cell ('hello world') via single click.
          await tapCell(tester, 0, 'text');
          expect(ctrl.cursor.value?.active, isTrue);
          final textCtrl = ctrl.draft.text!;
          expect(textCtrl.text, 'hello world');

          final editableRect = tester.getRect(find.byType(EditableText));
          final leftPos = Offset(
            editableRect.left + 14,
            editableRect.center.dy,
          );
          final rightPos = Offset(
            editableRect.left + 96,
            editableRect.center.dy,
          );

          // 2. Single-click places caret inside text.
          await tester.tapAt(leftPos);
          await tester.pump(const Duration(milliseconds: 500));
          expect(textCtrl.selection.isCollapsed, isTrue);
          final caretOffset = textCtrl.selection.baseOffset;
          expect(caretOffset, lessThan(textCtrl.text.length));

          // 3. Shift+click extends selection from caret toward rightPos.
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.tapAt(rightPos);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump(const Duration(milliseconds: 500));
          expect(textCtrl.selection.isCollapsed, isFalse);
          expect(textCtrl.selection.extentOffset, greaterThan(caretOffset));

          // 4. Drag-to-select selects a substring across mouse drag.
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.removePointer);
          await mouse.down(leftPos);
          await tester.pump(const Duration(milliseconds: 50));
          await mouse.moveTo(rightPos);
          await tester.pump(const Duration(milliseconds: 50));
          await mouse.up();
          await tester.pump(const Duration(milliseconds: 500));
          expect(textCtrl.selection.isCollapsed, isFalse);
          expect(
            textCtrl.selection.textInside(textCtrl.text).isNotEmpty,
            isTrue,
          );

          // 5. Double-click selects word 'hello' (0..5).
          await tester.tapAt(leftPos);
          await tester.pump(const Duration(milliseconds: 40));
          await tester.tapAt(leftPos);
          await tester.pump(const Duration(milliseconds: 500));
          expect(textCtrl.selection.textInside(textCtrl.text), 'hello');

          // 6. Triple-click selects the entire line 'hello world'.
          await tester.tapAt(leftPos);
          await tester.pump(const Duration(milliseconds: 40));
          await tester.tapAt(leftPos);
          await tester.pump(const Duration(milliseconds: 40));
          await tester.tapAt(leftPos);
          await tester.pump(const Duration(milliseconds: 500));
          expect(textCtrl.selection.textInside(textCtrl.text), 'hello world');

          // Commit via Enter (TextInputAction.done) still works cleanly.
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          expect(commits.last, ('text', 'hello world'));

          // 7. Double-click on numeric cell selects entire number '12345'.
          await tapCell(tester, 0, 'num');
          expect(ctrl.cursor.value?.active, isTrue);
          final numCtrl = ctrl.draft.text!;
          final numRect = tester.getRect(find.byType(EditableText));
          final numPos = Offset(numRect.right - 20, numRect.center.dy);
          await tester.tapAt(numPos);
          await tester.pump(const Duration(milliseconds: 40));
          await tester.tapAt(numPos);
          await tester.pump(const Duration(milliseconds: 500));
          expect(numCtrl.selection.textInside(numCtrl.text), '12345');

          await sendKey(tester, LogicalKeyboardKey.escape);
          expect(ctrl.cursor.value?.active, isFalse);
        },
      );
    });
  });
}
