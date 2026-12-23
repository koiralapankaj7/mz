// Who has the keyboard around an edit: the open editor, unless the user or the
// app gave it to something else. What the app does with the focus as it hears
// of an end stays, however the user left the editor.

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

/// The ways a user goes on from the open cell of row 2.
final _on = <String, Future<void> Function(EditPage)>{
  'Enter': (page) => page.key(LogicalKeyboardKey.enter),
  'Tab': (page) => page.key(LogicalKeyboardKey.tab),
  'Shift+Tab': (page) => page.key(LogicalKeyboardKey.tab, shift: true),
  'an arrow': (page) => page.key(LogicalKeyboardKey.arrowDown),
  'a press on a cell': (page) => page.tap(4, 'z'),
  'a press on a cell of the row': (page) => page.tap(2, 'z'),
  'an edit asked for elsewhere': (page) async {
    Actions.invoke(
      page.tester.element(find.byType(MzCellTextEditor)),
      const MzEditCellIntent(
        cell: MzTableVicinity(row: 3, column: 'z', rowKey: 3),
      ),
    );
  },
};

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
    MzEnterMove enterMove = MzEnterMove.stay,
    MzTableNavigation navigation = const MzTableNavigation.cells(),
    MzShowDatePicker? picker,
    MzChoicePickerBuilder? list,
    FocusNode? focusNode,
    void Function(EditPage page, MzCellEditEvent event)? answer,
  }) async {
    final page = EditPage(
      tester,
      column,
      stored: stored,
      mode: mode,
      enterMove: enterMove,
      navigation: navigation,
      picker: picker,
      list: list,
      focusNode: focusNode,
      answer: answer,
    );
    addTearDown(page.close);
    await page.pump();
    return page;
  }

  void toField(EditPage page, MzCellEditEvent event) {
    if (event is MzCellEditEnd) page.focusField();
  }

  group('the focus the app moves as it hears of an end stays', () {
    for (final mode in [MzEditMode.cell, MzEditMode.row]) {
      for (final enterMove in MzEnterMove.values) {
        for (final MapEntry(key: name, value: goOn) in _on.entries) {
          // Enter alone moves on by it, and ends a row edit where it is.
          if (enterMove != .stay && (name != 'Enter' || mode == .row)) continue;
          // Up and Down stay with the field in a row edit.
          if (mode == .row && name == 'an arrow') continue;
          testWidgets('after $name (${mode.name} mode, ${enterMove.name})', (
            tester,
          ) async {
            final page = await show(
              tester,
              _notes,
              stored: 'a',
              mode: mode,
              enterMove: enterMove,
              answer: toField,
            );
            await page.open(WayIn.f2);
            await page.type('new');
            await goOn(page);
            await page.settle();
            expect(page.outsideFocused, isTrue);
            expect(page.draft.cell, isNull);
            expect(page.valueAt(2), 'new');
            // One end, of the row too: nothing goes on without the keyboard.
            expect(page.ends, hasLength(1));
            expect(page.rowEnds, hasLength(mode == .row ? 1 : 0));
          });
        }
      }
      testWidgets('after a pick from an option list (${mode.name} mode)', (
        tester,
      ) async {
        final page = await show(
          tester,
          _options,
          stored: 'open',
          mode: mode,
          answer: toField,
        );
        await page.open(WayIn.f2);
        await page.key(LogicalKeyboardKey.arrowDown);
        await page.key(LogicalKeyboardKey.enter);
        await page.settle();
        expect(page.outsideFocused, isTrue);
        expect(page.draft.cell, isNull);
        expect(page.valueAt(2), 'closed');
        expect(page.rowEnds, hasLength(mode == .row ? 1 : 0));
      });

      testWidgets('after a pick from a date picker (${mode.name} mode)', (
        tester,
      ) async {
        final page = await show(
          tester,
          dateColumn,
          stored: DateTime(2026, 3, 4),
          mode: mode,
          picker: (_, _) async => DateTime(2026, 3, 9),
          answer: toField,
        );
        await page.open(WayIn.f2).catchError((_) {});
        await page.settle();
        expect(page.outsideFocused, isTrue);
        expect(page.draft.cell, isNull);
        expect(page.valueAt(2), DateTime(2026, 3, 9));
        expect(page.rowEnds, hasLength(mode == .row ? 1 : 0));
      });
    }

    testWidgets('on another editor it opens', (tester) async {
      final page = await show(
        tester,
        _notes,
        stored: 'a',
        answer: (page, event) {
          if (event is! MzCellEditEnd || event.rowKey != 2) return;
          page.controller.cursor.value = const MzCellPosition(
            row: 5,
            rowKey: 5,
            column: 'x',
            active: true,
          );
        },
      );
      for (final way in ['Enter', 'Tab', 'an arrow', 'a press on a cell']) {
        await page.open(WayIn.f2);
        await _on[way]!(page);
        await page.settle();
        expect(page.isOpen(5), isTrue, reason: '$way: ${page.draft.cell}');
        expect(_editorHasFocus(page), isTrue, reason: way);
        await page.reset();
      }
    });

    testWidgets('in a dialog, and is back in the next editor after it', (
      tester,
    ) async {
      final page = await show(
        tester,
        _notes,
        stored: 'a',
        answer: (page, event) {
          if (event is! MzCellEditEnd || event.columnId != 'x') return;
          unawaited(
            showDialog<void>(
              context: page.context,
              builder: (_) => const Dialog(child: TextField(autofocus: true)),
            ),
          );
        },
      );
      await page.open(WayIn.f2);
      await page.key(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      FocusNode? focus() => FocusManager.instance.primaryFocus;
      expect(
        focus()!.context!.findAncestorWidgetOfExactType<Dialog>(),
        isNotNull,
      );
      Navigator.of(page.context).pop();
      await tester.pumpAndSettle();
      expect(page.draft.cell?.column, 'z');
      expect(_editorHasFocus(page), isTrue);
    });
  });

  group("the table's own focus, asked for by the app as it hears of an edit, "
      'changes nothing', () {
    Future<void> pick(EditPage page) async {
      if (!page.picking) await page.key(LogicalKeyboardKey.space);
      await page.tester.pumpAndSettle();
      await page.tester.tap(find.text('closed').last);
    }

    final ways =
        <String, (EditColumn, Object?, Future<void> Function(EditPage))>{
          for (final MapEntry(key: name, value: go) in _on.entries)
            name: (
              _notes,
              'a',
              (page) async {
                await page.type('new');
                await go(page);
              },
            ),
          'a pick': (_options, 'open', pick),
          'a pick and Tab': (
            _options,
            'open',
            (page) async {
              await pick(page);
              await page.settle();
              await page.key(LogicalKeyboardKey.tab);
            },
          ),
          'a toggle': (
            checkboxColumn,
            false,
            (page) => page.key(LogicalKeyboardKey.space),
          ),
        };
    for (final MapEntry(key: name, value: (column, stored, go))
        in ways.entries) {
      for (final mode in MzEditMode.values) {
        testWidgets('$name (${mode.name} mode)', (tester) async {
          // What the app hears, the cell then open, and whether that or the
          // table has the keyboard.
          Future<(String, Object?, bool)> run({required bool asks}) async {
            final focusNode = FocusNode();
            final page = EditPage(
              tester,
              column,
              stored: stored,
              mode: mode,
              focusNode: focusNode,
              answer: (_, _) {
                if (asks) focusNode.requestFocus();
              },
            );
            await page.pump();
            await page.open(WayIn.f2);
            await go(page);
            await page.settle();
            final left = (
              '${page.events}',
              page.draft.cell,
              page.draft.cell == null
                  ? focusNode.hasPrimaryFocus
                  : _editorHasFocus(page),
            );
            await page.close();
            focusNode.dispose();
            return left;
          }

          final (events, cell, _) = await run(asks: false);
          expect(await run(asks: true), (events, cell, true));
        });
      }
    }
  });

  for (final mode in MzEditMode.values) {
    testWidgets("an open option list has the table's focus that code asks for "
        '(${mode.name} mode)', (tester) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      final page = await show(
        tester,
        _options,
        stored: 'open',
        mode: mode,
        focusNode: focusNode,
      );
      await page.open(WayIn.f2);
      focusNode.requestFocus();
      await tester.pumpAndSettle();
      expect(page.picking, isTrue);
      await page.key(LogicalKeyboardKey.arrowDown);
      await page.key(LogicalKeyboardKey.enter);
      expect(page.ends.single.value, 'closed');
    });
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

  group('a list closed without a pick gives the keyboard back', () {
    for (final (name, list) in <(String, MzChoicePickerBuilder?)>[
      ('an option list', null),
      (
        "the app's option list with a field",
        (_, _) => const Material(
          child: SizedBox(width: 150, child: TextField(autofocus: true)),
        ),
      ),
    ]) {
      for (final (way, close) in <(String, Future<void> Function(EditPage))>[
        ('Escape', (page) => page.key(LogicalKeyboardKey.escape)),
        ('a scroll', (page) => page.scrollTo(30)),
      ]) {
        testWidgets('$name in a row edit, by $way', (tester) async {
          final page = await show(
            tester,
            _options,
            stored: 'open',
            mode: MzEditMode.row,
            list: list,
          );
          await page.open(WayIn.f2);
          await page.settle();
          expect(page.picking, isTrue);
          expect(_editorHasFocus(page), isFalse);
          await close(page);
          await page.settle();
          expect(page.picking, isFalse);
          expect(page.isOpen(), isTrue);
          expect(_editorHasFocus(page), isTrue);
        });
      }
    }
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

  for (final mode in MzEditMode.values) {
    testWidgets('an editor keeps the keyboard, and its edit goes on, as an '
        'arrow finds no cell beside it (${mode.name} mode)', (tester) async {
      final page = await show(
        tester,
        checkboxColumn,
        stored: false,
        mode: mode,
        navigation: MzTableNavigation.cells(
          canActivate: (cell) => cell.column == 'x',
        ),
      );
      await page.open(WayIn.f2);
      final events = page.events.length;
      for (final arrow in [
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowLeft,
      ]) {
        await page.key(arrow);
        await page.settle();
        expect(page.isOpen(), isTrue);
        expect(_editorHasFocus(page), isTrue);
        expect(page.events, hasLength(events));
      }
    });
  }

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

  group('a field keeps the keyboard it took from an open option list, as the '
      'row goes and comes back', () {
    final ways = <String, Future<void> Function(EditPage)>{
      'pressed': (page) => page.tester.tap(find.byType(TextField)),
      'focused by the app': (page) => page.focusOutside(),
    };
    for (final MapEntry(key: name, value: go) in ways.entries) {
      for (final mode in MzEditMode.values) {
        testWidgets('$name (${mode.name} mode)', (tester) async {
          final page = await show(tester, _options, stored: 'open', mode: mode);
          await page.open(WayIn.f2);
          expect(page.picking, isTrue);
          await go(page);
          await tester.pumpAndSettle();
          expect(page.outsideFocused, isTrue);
          await page.filterOut(2);
          expect(page.outsideFocused, isTrue);
          page.unsort();
          await tester.pumpAndSettle();
          expect(page.outsideFocused, isTrue);
          expect(page.picking, isFalse);
        });
      }
    }
  });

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
