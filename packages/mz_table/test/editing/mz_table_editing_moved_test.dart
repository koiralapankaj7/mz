// What an open edit keeps while its row moves or is off screen: the option
// list, the date picker and the keyboard belong to the edit, not to the widget
// that shows it.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/edit_routes.dart';

MzColumn _options(Object? Function(int) read) => typedColumn(
  MzColumnType.choice<String>(
    value: (r) => read(r) as String?,
    options: const ['open', 'closed', 'held'],
    editable: true,
  ),
);

MzColumn _notes(Object? Function(int) read) => MzColumn(
  id: 'x',
  title: 'X',
  width: const MzColumnWidth.fixed(150),
  text: (r) => '${read(r)}',
  editor: textEditor,
);

void main() {
  Future<EditPage> show(
    WidgetTester tester,
    EditColumn column, {
    Object? stored,
    MzEditMode mode = MzEditMode.cell,
    MzShowDatePicker? picker,
  }) async {
    final page = EditPage(
      tester,
      column,
      stored: stored,
      mode: mode,
      picker: picker,
    );
    addTearDown(page.close);
    await page.pump();
    return page;
  }

  // Sorts that move row 2 up, down and out of sight.
  final sorts = <String, Future<void> Function(EditPage)>{
    'up': (page) => page.sort(from: 2),
    'down': (page) => page.sort(),
  };

  group('an open option list', () {
    for (final MapEntry(key: way, value: sort) in sorts.entries) {
      for (final mode in [MzEditMode.cell, MzEditMode.row]) {
        for (final into in [WayIn.f2, WayIn.tabFromLeft]) {
          testWidgets('stays open as a sort moves its row $way '
              '(${mode.name} mode, ${into.name})', (tester) async {
            final page = await show(
              tester,
              _options,
              stored: 'open',
              mode: mode,
            );
            await page.open(into);
            if (into == WayIn.tabFromLeft) {
              expect(page.picking, isFalse);
              await page.key(LogicalKeyboardKey.space);
              await page.settle();
            }
            expect(page.picking, isTrue);
            await sort(page);
            await page.settle();
            expect(page.isOpen(), isTrue);
            expect(page.picking, isTrue);
            // The keyboard is in the list: the next option, picked.
            await page.key(LogicalKeyboardKey.arrowDown);
            await page.key(LogicalKeyboardKey.enter);
            await page.settle();
            page.controller.endEdit();
            expect(page.valueAt(2), 'closed');
          });
        }
      }
    }

    testWidgets('that was closed stays closed as a sort moves its row', (
      tester,
    ) async {
      final page = await show(
        tester,
        _options,
        stored: 'open',
        mode: MzEditMode.row,
      );
      await page.open(WayIn.f2);
      await page.key(LogicalKeyboardKey.escape);
      await page.settle();
      expect(page.picking, isFalse);
      expect(page.isOpen(), isTrue);
      await page.sort();
      await page.settle();
      expect(page.picking, isFalse);
      expect(page.isOpen(), isTrue);
    });
  });

  group('a date chosen in the picker', () {
    final stored = DateTime.utc(2026, 3, 4, 15, 30);
    final moves = <String, Future<void> Function(EditPage)>{
      ...sorts,
      'out of sight': (page) => page.scrollTo(1500),
    };
    for (final MapEntry(key: way, value: move) in moves.entries) {
      for (final mode in [MzEditMode.cell, MzEditMode.row]) {
        testWidgets('reaches its cell after the row went $way '
            '(${mode.name} mode)', (tester) async {
          final asked = <Completer<DateTime?>>[];
          final page = await show(
            tester,
            dateColumn,
            stored: stored,
            mode: mode,
            picker: (_, _) {
              asked.add(Completer());
              return asked.last.future;
            },
          );
          await page.open(WayIn.f2);
          await move(page);
          asked.first.complete(DateTime(2026, 3, 9));
          await page.settle();
          expect(asked, hasLength(1));
          expect(page.isOpen(), mode == MzEditMode.row);
          page.controller.endEdit();
          expect(page.valueAt(2), stored.copyWith(day: 9));
          expect([
            for (final row in page.rows.skip(3)) row['x'],
          ], everyElement(stored));
        });
      }
    }

    testWidgets('does not reach another edit of the cell', (tester) async {
      final asked = <Completer<DateTime?>>[];
      final page = await show(
        tester,
        dateColumn,
        stored: stored,
        picker: (_, _) {
          asked.add(Completer());
          return asked.last.future;
        },
      );
      await page.open(WayIn.f2);
      page.controller.endEdit(cancel: true);
      await page.settle();
      await page.open(WayIn.f2);
      asked.first.complete(DateTime(2026, 3, 9));
      await page.settle();
      expect(page.isOpen(), isTrue);
      expect(page.valueAt(2), stored);
    });

    testWidgets('is dropped when the table went away', (tester) async {
      final asked = Completer<DateTime?>();
      final page = await show(
        tester,
        dateColumn,
        stored: stored,
        picker: (_, _) => asked.future,
      );
      await page.open(WayIn.f2);
      await tester.pumpWidget(const SizedBox());
      asked.complete(DateTime(2026, 3, 9));
      await page.settle();
      expect(page.valueAt(2), stored);
    });

    testWidgets('is not ended by a press beside the picker after a sort', (
      tester,
    ) async {
      final page = await show(
        tester,
        dateColumn,
        stored: stored,
        picker: (context, details) => showDialog(
          context: context,
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => Navigator.pop(context, DateTime(2026, 3, 9)),
              child: const Text('the 9th'),
            ),
          ),
        ),
      );
      await page.open(WayIn.f2);
      await page.sort();
      await page.settle();
      await tester.tap(find.text('the 9th'));
      await page.settle();
      expect(page.valueAt(2), stored.copyWith(day: 9));
    });
  });

  group('an edit opened by code out of sight', () {
    Future<EditPage> hidden(WidgetTester tester) async {
      final page = await show(tester, _notes, stored: 'a');
      page.controller.cursor.value = const MzCellPosition(
        row: 40,
        rowKey: 40,
        column: 'x',
        active: true,
      );
      await page.settle();
      expect(page.isOpen(40), isTrue);
      expect(page.field, findsNothing);
      return page;
    }

    testWidgets('leaves the focus to another field as it comes into sight', (
      tester,
    ) async {
      final page = await hidden(tester);
      await page.focusOutside();
      await page.scrollTo(1500);
      await page.settle();
      expect(page.field, findsOneWidget);
      expect(page.outsideFocused, isTrue);
    });

    testWidgets('leaves it to the field the user came from, too', (
      tester,
    ) async {
      final page = await show(tester, _notes, stored: 'a');
      await page.focusOutside();
      page.controller.cursor.value = const MzCellPosition(
        row: 40,
        rowKey: 40,
        column: 'x',
        active: true,
      );
      await page.settle();
      expect(page.outsideFocused, isFalse);
      await page.focusOutside();
      await page.scrollTo(1500);
      await page.settle();
      expect(page.field, findsOneWidget);
      expect(page.outsideFocused, isTrue);
    });

    testWidgets('takes the focus from the table as it comes into sight', (
      tester,
    ) async {
      final page = await hidden(tester);
      await page.scrollTo(1500);
      await page.settle();
      expect(
        tester.widget<EditableText>(page.field).focusNode.hasFocus,
        isTrue,
      );
    });
  });
}
