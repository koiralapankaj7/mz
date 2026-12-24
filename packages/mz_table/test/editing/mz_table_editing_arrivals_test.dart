// Another value arrives for the cell whose editor is open, from a stream or
// another user: the editor goes on as it shows, a value the user picks in it
// counts against the one the cell holds now, and one the user leaves untouched
// changes nothing.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_routes.dart';

MzColumn _options(Object? Function(int) read) => typedColumn(
  MzColumnType.choice<String>(
    value: (r) => read(r) as String?,
    options: const ['open', 'closed', 'held'],
    editable: true,
  ),
);

/// How a column shows its dates.
final _dates = <String, EditColumn>{
  'as they are': dateColumn,
  'in UTC': (read) => typedColumn(
    MzColumnType.date(
      value: (r) => read(r) as DateTime?,
      format: (date) => MzColumnType.isoDate(date.toUtc()),
      editable: true,
    ),
  ),
};

void main() {
  final asked = <DateTime>[];
  // The day the user picks, or null to close the picker.
  DateTime? picks;

  Future<EditPage> open(
    WidgetTester tester,
    EditColumn column,
    Object? stored,
    MzEditMode mode,
  ) async {
    asked.clear();
    final page = EditPage(
      tester,
      column,
      stored: stored,
      mode: mode,
      staging: Staging.none,
      picker: (_, details) async {
        asked.add(details.initialDate);
        return switch (picks) {
          final day? => details.valueOn(day),
          null => null,
        };
      },
    );
    addTearDown(page.close);
    await page.pump();
    // The list or the picker waits to be opened.
    await page.open(WayIn.tabFromLeft);
    page.events.clear();
    return page;
  }

  Future<void> arrive(EditPage page, Object? value) async {
    page.rows[2]['x'] = value;
    await page.rebuild();
  }

  for (final mode in [MzEditMode.cell, MzEditMode.row]) {
    group('${mode.name} mode:', () {
      testWidgets('the option an open list started on is a change', (
        tester,
      ) async {
        final page = await open(tester, _options, 'open', mode);
        await page.key(LogicalKeyboardKey.space);
        await page.settle();
        expect(page.picking, isTrue);
        await arrive(page, 'closed');
        await page.key(LogicalKeyboardKey.enter);
        await page.settle();
        page.controller.endEdit();
        final end = page.ends.first;
        expect((end.oldValue, end.value), ('closed', 'open'));
        expect(page.valueAt(2), 'open');
      });

      testWidgets('an open list that is left keeps the value that arrived', (
        tester,
      ) async {
        final page = await open(tester, _options, 'open', mode);
        await page.key(LogicalKeyboardKey.space);
        await page.settle();
        await arrive(page, 'closed');
        await page.key(LogicalKeyboardKey.tab);
        await page.settle();
        page.controller.endEdit();
        final end = page.ends.first;
        expect((end.oldValue, end.value), ('closed', 'closed'));
        expect(page.valueAt(2), 'closed');
      });

      for (final MapEntry(key: how, value: column) in _dates.entries) {
        testWidgets('a date picker opens on the day the editor shows, which is '
            'a change to pick (dates shown $how)', (tester) async {
          final stored = DateTime(2026, 3, 4, 15, 30);
          final page = await open(tester, column, stored, mode);
          final shown = page.draft.text!.text;
          await arrive(page, DateTime(2026, 3, 20, 15, 30));
          expect(page.draft.text!.text, shown);
          picks = DateTime.parse(shown);
          await page.key(LogicalKeyboardKey.space);
          await page.settle();
          expect(asked.single, picks);
          page.controller.endEdit();
          expect(page.valueAt(2), stored);
        });
      }

      testWidgets('a date picker opens again on the day picked', (
        tester,
      ) async {
        final page = await open(tester, dateColumn, DateTime(2026, 3, 4), mode);
        picks = DateTime(2026, 3, 9);
        await page.key(LogicalKeyboardKey.space);
        await page.settle();
        picks = null;
        await page.key(
          mode == MzEditMode.row
              ? LogicalKeyboardKey.space
              : LogicalKeyboardKey.f2,
        );
        await page.settle();
        expect(asked.last, DateTime(2026, 3, 9));
      });
    });
  }
}
