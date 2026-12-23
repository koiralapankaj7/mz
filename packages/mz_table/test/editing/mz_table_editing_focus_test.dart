// Who has the keyboard around an edit: the open editor, unless the user or the
// app gave it to something else.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/edit_routes.dart';

MzColumn _notes(Object? Function(int) read) => MzColumn(
  id: 'x',
  title: 'X',
  width: const MzColumnWidth.fixed(150),
  text: (r) => '${read(r)}',
  editor: textEditor,
);

MzColumn _options(Object? Function(int) read) => typedColumn(
  MzColumnType.choice<String>(
    value: (r) => read(r) as String?,
    options: const ['open', 'closed', 'held'],
    editable: true,
  ),
);

bool _editorHasFocus(EditPage page) {
  final editor = page.draft.editorFocus;
  return editor != null && editor.hasPrimaryFocus;
}

void main() {
  Future<EditPage> show(
    WidgetTester tester,
    EditColumn column, {
    Object? stored,
    MzEditMode mode = MzEditMode.cell,
    MzTableNavigation navigation = const MzTableNavigation.cells(),
    MzShowDatePicker? picker,
  }) async {
    final page = EditPage(
      tester,
      column,
      stored: stored,
      mode: mode,
      navigation: navigation,
      picker: picker,
    );
    addTearDown(page.close);
    await page.pump();
    return page;
  }

  group('a pick in a row edit leaves the keyboard in the editor', () {
    testWidgets('or Escape, from an option list', (tester) async {
      final page = await show(
        tester,
        _options,
        stored: 'open',
        mode: MzEditMode.row,
      );
      await page.open(WayIn.f2);
      expect(page.picking, isTrue);
      await page.key(LogicalKeyboardKey.escape);
      await page.settle();
      expect(page.picking, isFalse);
      expect(page.isOpen(), isTrue);
      expect(_editorHasFocus(page), isTrue);
    });

    testWidgets('from an option list', (tester) async {
      final page = await show(
        tester,
        _options,
        stored: 'open',
        mode: MzEditMode.row,
      );
      await page.open(WayIn.f2);
      await page.key(LogicalKeyboardKey.arrowDown);
      await page.key(LogicalKeyboardKey.enter);
      await page.settle();
      expect(page.isOpen(), isTrue);
      expect(page.picking, isFalse);
      expect(_editorHasFocus(page), isTrue);
    });

    testWidgets('from a date picker without a route', (tester) async {
      final asked = <Completer<DateTime?>>[];
      final page = await show(
        tester,
        dateColumn,
        stored: DateTime(2026, 3, 4),
        mode: MzEditMode.row,
        picker: (_, _) {
          asked.add(Completer());
          // As a picker beside the table does.
          FocusManager.instance.primaryFocus!.unfocus();
          return asked.last.future;
        },
      );
      await page.open(WayIn.f2);
      asked.single.complete(DateTime(2026, 3, 9));
      await page.settle();
      expect(page.isOpen(), isTrue);
      expect(_editorHasFocus(page), isTrue);
      // It has the keyboard back with its picker closed.
      expect(asked, hasLength(1));
    });
  });

  test('a new edit knows nothing of the editor before it', () {
    final draft = MzEditDraft();
    final focus = FocusNode();
    addTearDown(draft.dispose);
    addTearDown(focus.dispose);
    MzTableVicinity cell(int row) =>
        MzTableVicinity(row: row, column: 'x', rowKey: row);
    draft
      ..begin(cell(2))
      ..editorFocus = focus
      ..takesFocus = false
      ..begin(cell(2));
    expect((draft.editorFocus, draft.takesFocus), (focus, false));
    draft.begin(cell(3));
    expect((draft.editorFocus, draft.takesFocus), (null, true));
  });

  group("the table's focus is the open edit's", () {
    Future<EditPage> hidden(WidgetTester tester) async {
      final page = await show(tester, _notes, stored: 'a');
      page.controller.cursor.value = const MzCellPosition(
        row: 40,
        rowKey: 40,
        column: 'x',
        active: true,
      );
      await page.settle();
      expect(page.field, findsNothing);
      return page;
    }

    testWidgets('back from a field, before the cell comes into sight', (
      tester,
    ) async {
      final page = await hidden(tester);
      await page.focusOutside();
      await page.key(LogicalKeyboardKey.tab);
      expect(page.outsideFocused, isFalse);
      await page.scrollTo(1500);
      await page.settle();
      expect(_editorHasFocus(page), isTrue);
    });

    testWidgets('back from a field, once the cell came into sight', (
      tester,
    ) async {
      final page = await hidden(tester);
      await page.focusOutside();
      await page.scrollTo(1500);
      await page.settle();
      expect(page.outsideFocused, isTrue);
      await page.key(LogicalKeyboardKey.tab);
      await page.settle();
      expect(_editorHasFocus(page), isTrue);
    });

    testWidgets('back from a dialog, before the cell comes into sight', (
      tester,
    ) async {
      final page = await hidden(tester);
      unawaited(
        showDialog<void>(
          context: page.context,
          builder: (_) => const Dialog(child: TextField(autofocus: true)),
        ),
      );
      await tester.pumpAndSettle();
      Navigator.of(page.context).pop();
      await tester.pumpAndSettle();
      await page.scrollTo(1500);
      await page.settle();
      expect(_editorHasFocus(page), isTrue);
    });

    testWidgets('or nobody has it as the cell comes into sight', (
      tester,
    ) async {
      final page = await hidden(tester);
      FocusManager.instance.primaryFocus!.unfocus();
      await page.scrollTo(1500);
      await page.settle();
      expect(_editorHasFocus(page), isTrue);
    });

    testWidgets('and stays in the background with the window', (tester) async {
      final page = await hidden(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      await page.scrollTo(1500);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await page.settle();
      expect(_editorHasFocus(page), isTrue);
    });

    testWidgets('and the first editor of each edit takes it, in a table that '
        'takes none itself', (tester) async {
      final focusNode = FocusNode(canRequestFocus: false);
      addTearDown(focusNode.dispose);
      final page = EditPage(tester, _notes, stored: 'a', focusNode: focusNode);
      addTearDown(page.close);
      await page.pump();
      for (var i = 0; i < 2; i++) {
        await page.focusOutside();
        expect(page.draft.cell, isNull);
        await page.open(WayIn.code);
        expect(_editorHasFocus(page), isTrue);
      }
      await page.key(LogicalKeyboardKey.tab);
      expect(page.draft.cell?.column, 'z');
      await page.settle();
      expect(_editorHasFocus(page), isTrue);
    });
  });

  testWidgets('an editor keeps the keyboard as the app pins its column', (
    tester,
  ) async {
    var pin = MzColumnPin.none;
    final page = await show(
      tester,
      (read) => _notes(read).copyWith(pin: pin),
      stored: 'a',
    );
    await page.open(WayIn.f2);
    await page.type('new');
    for (final to in [MzColumnPin.leading, MzColumnPin.trailing, pin]) {
      pin = to;
      await page.rebuild();
      await page.settle();
      expect(page.isOpen(), isTrue);
      expect(_editorHasFocus(page), isTrue, reason: '$to');
    }
    await page.key(LogicalKeyboardKey.enter);
    expect(page.valueAt(2), 'new');
  });

  for (final (name, pinning) in [
    ('first', const MzTablePinning(leadingRowCount: 1)),
    ('last', const MzTablePinning(trailingRowCount: 1)),
  ]) {
    testWidgets('an editor keeps the keyboard as a sort takes its row to the '
        '$name, pinned rows and back', (tester) async {
      final page = EditPage(tester, _notes, stored: 'a', pinning: pinning);
      addTearDown(page.close);
      await page.pump();
      await page.open(WayIn.f2);
      await page.type('new');
      for (var i = 0; i < 4; i++) {
        final row = page.order.firstWhere((r) => r['id'] == 2);
        page.order = [...page.order]..remove(row);
        page.order.insert(switch ((i.isEven, name)) {
          (true, 'first') => 0,
          (true, _) => page.order.length,
          _ => 2,
        }, row);
        await page.rebuild();
        await page.settle();
        expect(page.isOpen(), isTrue);
        expect(_editorHasFocus(page), isTrue, reason: 'sort $i');
      }
      await page.key(LogicalKeyboardKey.enter);
      expect(page.valueAt(2), 'new');
    });
  }

  group('a date picker opens as its cell first has the keyboard', () {
    for (final mode in [MzEditMode.cell, MzEditMode.row]) {
      testWidgets('and not again as a refused day leaves it there '
          '(${mode.name} mode)', (tester) async {
        final asked = <Completer<DateTime?>>[];
        final page = EditPage(
          tester,
          dateColumn,
          stored: DateTime(2026, 3, 4),
          mode: mode,
          validate: (_, _, _) => 'not then',
          picker: (context, details) {
            asked.add(Completer());
            FocusManager.instance.primaryFocus!.unfocus();
            return asked.last.future;
          },
        );
        addTearDown(page.close);
        await page.pump();
        await page.open(WayIn.f2);
        expect(asked, hasLength(1));
        asked.single.complete(DateTime(2026, 3, 9));
        await page.settle();
        expect(page.isOpen(), isTrue);
        expect(page.draft.error, 'not then');
        await page.sort();
        await page.settle();
        expect(_editorHasFocus(page), isTrue);
        expect(asked, hasLength(1));
      });
    }

    testWidgets('also when the user went to a field before', (tester) async {
      final asked = <Completer<DateTime?>>[];
      final page = await show(
        tester,
        dateColumn,
        stored: DateTime(2026, 3, 4),
        picker: (_, _) {
          asked.add(Completer());
          return asked.last.future;
        },
      );
      page.controller.cursor.value = const MzCellPosition(
        row: 40,
        rowKey: 40,
        column: 'x',
        active: true,
      );
      await page.settle();
      await page.focusOutside();
      await page.scrollTo(1500);
      await page.settle();
      expect(asked, isEmpty);
      await page.key(LogicalKeyboardKey.tab);
      await page.settle();
      expect(asked, hasLength(1));
    });
  });
}
