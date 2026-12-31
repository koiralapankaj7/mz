// What counts as a change of a cell, what a change keeps of the old value, and
// who has the keyboard while an edit is refused.

import 'dart:async';
import 'dart:ui' show CheckedState;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/edit_routes.dart';

void main() {
  final local = DateTime(2026, 3, 4, 15, 30, 12, 345);
  final utc = DateTime.utc(2026, 3, 4, 15, 30);

  Future<EditPage> open(
    WidgetTester tester,
    EditColumn column, {
    Object? stored,
    bool material = false,
    MzEditMode mode = MzEditMode.cell,
    Staging staging = Staging.inPlace,
    DateTime Function(MzDatePickerDetails)? pick,
    Object? Function(int, MzColumn, Object?)? validate,
    MzRowValidator? validateRow,
    WayIn into = WayIn.f2,
    void Function(EditPage page, MzCellEditEvent event)? answer,
  }) async {
    late MzDatePickerDetails asked;
    final picked = Completer<DateTime?>();
    final page = EditPage(
      tester,
      column,
      stored: stored,
      material: material,
      mode: mode,
      staging: staging,
      answer: answer,
      picker: pick == null
          ? null
          : (_, details) {
              asked = details;
              return picked.future;
            },
      validate: validate,
      validateRow: validateRow,
    );
    addTearDown(page.close);
    await page.pump();
    await page.open(into);
    if (pick != null) {
      picked.complete(pick(asked));
      await page.settle();
    }
    if (material) await tester.pumpAndSettle();
    return page;
  }

  EditColumn dates({
    String Function(DateTime)? format,
    DateTime? Function(String)? parse,
  }) =>
      (read) => typedColumn(
        MzColumnType.date(
          value: (r) => read(r) as DateTime?,
          format: format,
          parse: parse,
          formatInEditor: format != null,
          editable: true,
        ),
      );

  group('an edit end', () {
    testWidgets('says that nothing changed, with the stored value itself', (
      tester,
    ) async {
      final page = await open(tester, dateColumn, stored: local);
      await page.leave(WayOut.tab);
      final end = page.ends.first;
      expect(end.changed, isFalse);
      expect(end.value, same(end.oldValue));
    });

    testWidgets('says that a value changed', (tester) async {
      final page = await open(tester, dateColumn, stored: local);
      await page.type('2026-03-05');
      await page.leave(WayOut.tab);
      expect(page.ends.first.changed, isTrue);
    });

    for (final mode in MzEditMode.values) {
      for (final way in [WayOut.tab, WayOut.enter, WayOut.tapOtherCell]) {
        testWidgets('is told once, though the app ends the edit as it hears of '
            'it (${way.name}, ${mode.name} mode)', (tester) async {
          final page = await open(
            tester,
            dateColumn,
            stored: local,
            mode: mode,
            answer: (page, event) {
              if (event is MzCellEditEnd) page.controller.endEdit();
            },
          );
          await page.type('2026-03-05');
          await page.leave(way);
          expect(page.ends.where((e) => e.columnId == 'x'), hasLength(1));
        });
      }
    }

    test('takes NaN for NaN, and -0.0 not for 0.0', () {
      MzCellEditEnd end(Object? from, Object? to) => MzCellEditEnd(
        row: 0,
        rowKey: 0,
        columnId: 'x',
        oldValue: from,
        value: to,
        reason: MzCellEditEndReason.enter,
      );
      expect(end(double.nan, double.nan).changed, isFalse);
      expect(end(-0.0, 0.0).changed, isTrue);
      expect(end(1, 1.0).changed, isFalse);
      expect(end(null, '').changed, isTrue);
      expect(end(local, local.toUtc()).changed, isTrue);
    });

    testWidgets('has the staged value of a choice, though it reads as another '
        'option', (tester) async {
      final page = await open(
        tester,
        (read) => typedColumn(
          MzColumnType.choice<String>(
            value: (r) => read(r) as String?,
            options: const ['o', 'c'],
            labelOf: (code) => {'o': 'open', 'c': 'closed'}[code] ?? code,
            editable: true,
          ),
        ),
        stored: 'open',
        mode: MzEditMode.batch,
        into: WayIn.tabFromLeft,
      );
      await page.leave(WayOut.codeEnd);
      expect(page.pending[2]!['x'], 'open');
      await page.open(WayIn.tabFromLeft);
      await page.leave(WayOut.codeEnd);
      expect(page.ends.last.value, 'open');
      expect(page.ends.last.changed, isFalse);
    });

    testWidgets('keeps a value that came in under an untouched edit', (
      tester,
    ) async {
      final page = await open(tester, dateColumn, stored: local);
      page.rows[2]['x'] = utc;
      await page.rebuild();
      await page.leave(WayOut.tab);
      expect(page.valueAt(2), utc);
      expect(page.ends.first.changed, isFalse);
    });
  });

  group('the end of a row edit', () {
    testWidgets('has the changed columns alone', (tester) async {
      final page = await open(
        tester,
        checkboxColumn,
        mode: MzEditMode.row,
        into: WayIn.tabFromLeft,
      );
      await page.key(LogicalKeyboardKey.tab);
      expect(page.draft.cell?.column, 'z');
      await page.type('new');
      await page.key(LogicalKeyboardKey.enter);
      expect(page.rowEnds.single.values, {'z': 'new'});
    });

    for (final staging in Staging.values) {
      final app = 'an app that stages ${staging.name}';

      testWidgets('has a checkbox toggled in its last cell ($app)', (
        tester,
      ) async {
        final page = await open(
          tester,
          checkboxColumn,
          stored: false,
          mode: MzEditMode.row,
          staging: staging,
        );
        await page.key(LogicalKeyboardKey.space);
        await page.key(LogicalKeyboardKey.enter);
        expect(page.rowEnds.single.values, {'x': true});
        expect(page.valueAt(2), isTrue);
      });

      testWidgets('has a checkbox toggled in the frame of its end ($app)', (
        tester,
      ) async {
        final page = await open(
          tester,
          checkboxColumn,
          stored: false,
          mode: MzEditMode.row,
          staging: staging,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(page.rowEnds.single.values, {'x': true});
        expect(page.valueAt(2), isTrue);
      });

      testWidgets('has no checkbox toggled there and back ($app)', (
        tester,
      ) async {
        final page = await open(
          tester,
          checkboxColumn,
          stored: true,
          mode: MzEditMode.row,
          staging: staging,
        );
        await page.key(LogicalKeyboardKey.space);
        await page.key(LogicalKeyboardKey.space);
        await page.key(LogicalKeyboardKey.enter);
        expect(page.ends.take(2).map((end) => end.value), [false, true]);
        expect(page.rowEnds.single.values, isEmpty);
        expect(page.valueAt(2), isTrue);
      });

      testWidgets('has no checkbox toggled back in the frame of its end '
          '($app)', (tester) async {
        final page = await open(
          tester,
          checkboxColumn,
          stored: true,
          mode: MzEditMode.row,
          staging: staging,
        );
        await page.key(LogicalKeyboardKey.space);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(page.ends.map((end) => end.value), [
          false,
          true,
          false,
          true,
          true,
        ]);
        expect(page.rowEnds.single.values, isEmpty);
        expect(page.valueAt(2), isTrue);
      });

      testWidgets('has a date picked in its last cell ($app)', (tester) async {
        final page = await open(
          tester,
          dateColumn,
          stored: utc,
          mode: MzEditMode.row,
          staging: staging,
          pick: (_) => DateTime(2026, 3, 9),
        );
        await tester.pump();
        await page.key(LogicalKeyboardKey.enter);
        expect(page.rowEnds.single.values, {'x': utc.copyWith(day: 9)});
      });
    }

    testWidgets('has what the app made of a picked value', (tester) async {
      final page = await open(tester, checkboxColumn, mode: MzEditMode.row);
      await page.key(LogicalKeyboardKey.space);
      expect(page.pending[2], {'x': true});
      page.pending[2] = {'x': false};
      await page.rebuild();
      await page.key(LogicalKeyboardKey.enter);
      expect(page.rowEnds.single.values, {'x': false});
    });

    testWidgets('has no column that was changed and changed back', (
      tester,
    ) async {
      final page = await open(
        tester,
        checkboxColumn,
        stored: true,
        mode: MzEditMode.row,
      );
      await page.key(LogicalKeyboardKey.space);
      expect(page.pending[2], {'x': false});
      await page.key(LogicalKeyboardKey.space);
      await page.key(LogicalKeyboardKey.enter);
      expect(page.rowEnds.single.values, isEmpty);
      expect(page.pending, isEmpty);
    });
  });

  group('a text the column cannot read', () {
    MzColumn quantity(Object? Function(int) read) => MzColumn(
      id: 'x',
      title: 'X',
      width: const MzColumnWidth.fixed(150),
      text: (r) => '${read(r) ?? ''}',
      parse: (text) => text.isEmpty ? null : num.parse(text),
      editor: textEditor,
    );

    for (final mode in [MzEditMode.cell, MzEditMode.row]) {
      testWidgets('is replaced by nothing as the user clears it '
          '(${mode.name} mode)', (tester) async {
        final page = await open(tester, quantity, stored: 'n/a', mode: mode);
        await page.type('');
        await page.leave(WayOut.enter);
        final end = page.ends.single;
        expect((end.oldValue, end.value), ('n/a', null));
        expect(end.changed, isTrue);
        if (mode == MzEditMode.row) {
          expect(page.rowEnds.single.values, {'x': null});
        }
        expect(page.valueAt(2), isNull);
      });
    }

    testWidgets('stays in a cell left untouched', (tester) async {
      final page = await open(tester, quantity, stored: 'n/a');
      await page.leave(WayOut.tab);
      expect(page.ends.first.changed, isFalse);
      expect(page.valueAt(2), 'n/a');
    });
  });

  group('a calendar date', () {
    for (final from in [local, utc]) {
      final zone = from.isUtc ? 'UTC' : 'local';
      testWidgets('typed keeps the time of day ($zone)', (tester) async {
        final page = await open(tester, dateColumn, stored: from);
        await page.type('2026-03-05');
        await page.leave(WayOut.enter);
        expect(page.valueAt(2), from.copyWith(day: 5));
      });

      testWidgets('picked keeps the time of day ($zone)', (tester) async {
        final page = await open(
          tester,
          dateColumn,
          stored: from,
          material: true,
        );
        await tester.tap(find.text('5').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(page.valueAt(2), from.copyWith(day: 5));
      });

      testWidgets('picked again changes nothing ($zone)', (tester) async {
        final page = await open(
          tester,
          dateColumn,
          stored: from,
          material: true,
        );
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(page.ends.single.changed, isFalse);
        expect(page.valueAt(2), from);
      });
    }

    testWidgets('typed leaves the time the app gave the cell meanwhile', (
      tester,
    ) async {
      final page = await open(tester, dateColumn, stored: local);
      page.rows[2]['x'] = local.copyWith(hour: 9);
      await page.rebuild();
      await page.type('2026-03-05');
      await page.leave(WayOut.enter);
      expect(page.valueAt(2), local.copyWith(day: 5, hour: 9));
    });

    for (final (shows, day) in [
      (local, DateTime(2026, 3, 9)),
      (utc, DateTime(2026, 3, 9)),
    ]) {
      final zone = shows.isUtc ? 'UTC' : 'local';
      testWidgets('typed in a column of a value and a text keeps the time of '
          'day ($zone)', (tester) async {
        final page = await open(
          tester,
          (read) => MzColumn(
            id: 'x',
            title: 'X',
            width: const MzColumnWidth.fixed(150),
            value: read,
            text: (r) => MzColumnType.isoDate((read(r)! as DateTime).toLocal()),
            parse: MzColumnType.parseIsoDate,
            editor: (context, cell, draft) =>
                MzCellDateEditor(cell: cell, draft: draft),
          ),
          stored: shows,
        );
        await page.type(MzColumnType.isoDate(day));
        await page.leave(WayOut.enter);
        final now = page.valueAt(2)! as DateTime;
        expect(MzColumnType.isoDate(now.toLocal()), '2026-03-09');
        expect(
          (now.isUtc, now.hour, now.minute),
          (shows.isUtc, shows.hour, shows.minute),
        );
      });
    }

    testWidgets('typed in a format its parser fails at is that day', (
      tester,
    ) async {
      final stored = DateTime.utc(2026, 3, 4, 12);
      final page = await open(
        tester,
        (read) => typedColumn(
          MzColumnType.date(
            value: (r) => read(r) as DateTime?,
            // For the ISO text of the editor; the cell shows the year.
            parse: (text) => switch (text.split('-')) {
              [final y, final m, final d] => DateTime(
                int.parse(y),
                int.parse(m),
                int.parse(d),
              ),
              _ => throw StateError('Not three parts: $text'),
            },
            format: (d) => '${d.year}',
            editable: true,
          ),
        ),
        stored: stored,
      );
      await page.type('2026-03-09');
      await page.leave(WayOut.enter);
      expect(page.valueAt(2), stored.copyWith(day: 9));
    });

    testWidgets('typed in an empty cell is that date', (tester) async {
      final page = await open(tester, dateColumn);
      await page.type('2026-03-05');
      await page.leave(WayOut.enter);
      expect(page.valueAt(2), DateTime(2026, 3, 5));
    });

    testWidgets('with a time typed is taken as typed', (tester) async {
      final page = await open(tester, dateColumn, stored: local);
      await page.type('2026-03-05 08:15');
      await page.leave(WayOut.enter);
      expect(page.valueAt(2), DateTime(2026, 3, 5, 8, 15));
    });

    testWidgets('with midnight typed, where only the day shows, is the day', (
      tester,
    ) async {
      final page = await open(tester, dateColumn, stored: local);
      await page.type('2026-03-05T00:00');
      await page.leave(WayOut.enter);
      expect(page.valueAt(2), local.copyWith(day: 5));
    });

    // The numbers in [text]: year, month, day and the time parts it has.
    DateTime parts(String text) {
      final n = [
        for (final m in RegExp(r'\d+').allMatches(text)) int.parse(m[0]!),
      ];
      return DateTime(
        n[0],
        n[1],
        n[2],
        n.elementAtOrNull(3) ?? 0,
        n.elementAtOrNull(4) ?? 0,
      );
    }

    for (final (name, format, start, typed, expected) in [
      (
        'the hour',
        (DateTime d) => '${d.year}/${d.month}/${d.day} ${d.hour}h',
        DateTime(2026, 3, 4, 15),
        '2026/3/5 0h',
        DateTime(2026, 3, 5),
      ),
      (
        'the hour, from half past midnight',
        (DateTime d) => '${d.year}/${d.month}/${d.day} ${d.hour}h',
        DateTime(2026, 3, 4, 0, 30),
        '2026/3/5 0h',
        DateTime(2026, 3, 5),
      ),
    ]) {
      testWidgets('at midnight is typed in a column that shows $name', (
        tester,
      ) async {
        final page = await open(
          tester,
          dates(format: format, parse: parts),
          stored: start,
        );
        await page.type(typed);
        await page.leave(WayOut.enter);
        expect(page.valueAt(2), expected);
      });
    }

    for (final separator in ['/', ':']) {
      testWidgets('typed in a format of the day alone keeps time and UTC '
          '(separator $separator)', (tester) async {
        final page = await open(
          tester,
          dates(
            format: (d) => [d.year, d.month, d.day].join(separator),
            parse: parts,
          ),
          stored: utc,
        );
        await page.type([2026, 3, 5].join(separator));
        await page.leave(WayOut.enter);
        expect(page.valueAt(2), utc.copyWith(day: 5));
      });
    }

    testWidgets('typed in a format of another zone keeps time and UTC', (
      tester,
    ) async {
      DateTime zoned(DateTime d) => d.add(const Duration(hours: 9));
      final page = await open(
        tester,
        dates(format: (d) => MzColumnType.isoDate(zoned(d)), parse: parts),
        stored: DateTime.utc(2026, 3, 4, 20),
      );
      await page.type('2026-03-07');
      await page.leave(WayOut.enter);
      // Shown nine hours later: as the 7th.
      expect(page.valueAt(2), DateTime.utc(2026, 3, 6, 20));
    });

    group('from the picker', () {
      String minutes(DateTime d) => d.toString().substring(0, 16);

      for (final formatInEditor in [false, true]) {
        EditColumn times(String Function(DateTime) format) =>
            (read) => typedColumn(
              MzColumnType.date(
                value: (r) => read(r) as DateTime?,
                format: format,
                formatInEditor: formatInEditor,
                editable: true,
              ),
            );

        testWidgets('at midnight stands in a column that shows times '
            '(formatInEditor: $formatInEditor)', (tester) async {
          final page = await open(
            tester,
            times(minutes),
            stored: local,
            pick: (_) => DateTime(2026, 3, 9),
          );
          expect(page.valueAt(2), DateTime(2026, 3, 9));
        });

        testWidgets('keeps the time of day with a picker of days alone '
            '(formatInEditor: $formatInEditor)', (tester) async {
          for (final (stored, moved) in [
            (local, local.copyWith(day: 9)),
            (utc, utc.copyWith(day: 9)),
            // Midnight where it is stored, in the evening where it shows.
            (DateTime.utc(2026, 3, 5), null),
          ]) {
            for (final format in [
              minutes,
              (DateTime d) => minutes(d.toLocal()),
              (DateTime d) => MzColumnType.isoDate(d.toLocal()),
            ]) {
              late MzDatePickerDetails asked;
              final page = await open(
                tester,
                times(format),
                stored: stored,
                pick: (details) =>
                    (asked = details).valueOn(DateTime(2026, 3, 9)),
              );
              final now = page.valueAt(2)! as DateTime;
              expect(format(now), startsWith('2026-03-09'));
              expect(
                format(stored),
                startsWith(MzColumnType.isoDate(asked.initialDate)),
              );
              expect(
                (now.isUtc, now.hour, now.minute),
                (stored.isUtc, stored.hour, stored.minute),
              );
              if (moved != null && format == minutes) expect(now, moved);
            }
          }
        });
      }

      // The cell shows the day before the one it stores.
      for (final MapEntry(key: name, value: pick)
          in <String, DateTime Function(DateTime Function(DateTime) valueOn)>{
            'asked once': (valueOn) => valueOn(DateTime(2026, 3, 9)),
            'asked again': (valueOn) =>
                [for (var i = 0; i < 2; i++) valueOn(DateTime(2026, 3, 9))]
                    .first,
            'asked for other days since': (valueOn) => [
              for (final day in [9, 12, 20]) valueOn(DateTime(2026, 3, day)),
            ].first,
            'handed on as a copy': (valueOn) =>
                DateTime.parse('${valueOn(DateTime(2026, 3, 9))}'),
            'asked for another day alone': (valueOn) {
              valueOn(DateTime(2026, 3, 12));
              return DateTime(2026, 3, 9);
            },
          }.entries) {
        testWidgets("is the day it stands for: the picker's value $name", (
          tester,
        ) async {
          String shown(DateTime d) => MzColumnType.isoDate(
            d.toUtc().subtract(const Duration(hours: 6)),
          );
          final page = await open(
            tester,
            dates(format: shown),
            stored: DateTime.utc(2026, 3, 5),
            pick: (details) => pick(details.valueOn),
          );
          expect(page.valueAt(2), DateTime.utc(2026, 3, 10));
          expect(shown(page.valueAt(2)! as DateTime), '2026-03-09');
        });
      }

      testWidgets('with a time stands in a column that shows days', (
        tester,
      ) async {
        final page = await open(
          tester,
          dateColumn,
          stored: local,
          pick: (_) => DateTime(2026, 3, 9, 8, 15),
        );
        expect(page.valueAt(2), DateTime(2026, 3, 9, 8, 15));
      });

      testWidgets('in Material keeps the time of day it shows', (tester) async {
        final page = await open(
          tester,
          (read) => typedColumn(
            MzColumnType.date(
              value: (r) => read(r) as DateTime?,
              format: minutes,
              editable: true,
            ),
          ),
          stored: local,
          material: true,
        );
        await tester.tap(find.text('9').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(page.valueAt(2), local.copyWith(day: 9));
      });

      testWidgets('of an empty cell is the day', (tester) async {
        final page = await open(
          tester,
          dateColumn,
          pick: (details) => details.valueOn(DateTime(2026, 3, 9)),
        );
        expect(page.valueAt(2), DateTime(2026, 3, 9));
      });
    });
  });

  group('a checkbox', () {
    testWidgets('without a value is mixed, and a toggle checks it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final page = await open(tester, checkboxColumn);
      SemanticsData data() => tester
          .getSemantics(find.byType(MzCellCheckboxEditor))
          .getSemanticsData();
      expect(data().flagsCollection.isChecked, CheckedState.mixed);
      await page.key(LogicalKeyboardKey.space);
      expect(page.valueAt(2), isTrue);
      expect(page.ends.single.oldValue, isNull);
      handle.dispose();
    });

    testWidgets('without a value shows a dash in Material', (tester) async {
      await open(tester, checkboxColumn, material: true);
      final box = tester.widget<Checkbox>(find.byType(Checkbox));
      expect((box.value, box.tristate), (null, true));
    });
  });

  group('a rule the stored values break', () {
    testWidgets('does not keep the user in an untouched cell', (tester) async {
      final page = await open(
        tester,
        dateColumn,
        stored: local,
        validate: (_, column, _) => column.id == 'x' ? 'Not allowed' : null,
      );
      await page.leave(WayOut.tab);
      expect(page.draft.error, isNull);
      expect(page.draft.cell?.column, 'z');
    });

    testWidgets('of the row does not either', (tester) async {
      final page = await open(
        tester,
        dateColumn,
        stored: local,
        validateRow: (_, values) => 'The row is not complete',
      );
      await page.leave(WayOut.tab);
      expect(page.draft.error, isNull);
      expect(page.draft.cell?.column, 'z');
    });

    testWidgets('refuses a change', (tester) async {
      final page = await open(
        tester,
        dateColumn,
        stored: local,
        validate: (_, _, _) => 'Not allowed',
      );
      await page.type('2026-03-05');
      await page.leave(WayOut.tab);
      expect(page.draft.error, 'Not allowed');
      expect(page.isOpen(), isTrue);
    });
  });

  group('the keyboard', () {
    MzColumn notes(Object? Function(int) read) => MzColumn(
      id: 'x',
      title: 'X',
      width: const MzColumnWidth.fixed(150),
      text: (r) => '${read(r)}',
      editor: textEditor,
    );

    // An edit the rule refused as the user went to the field above the table.
    Future<EditPage> refused(
      WidgetTester tester, {
      MzEditMode mode = MzEditMode.cell,
    }) async {
      final page = await open(
        tester,
        notes,
        stored: 'a',
        mode: mode,
        validate: (_, _, value) => value == 'bad' ? 'Not allowed' : null,
      );
      await page.type('bad');
      await page.focusOutside();
      expect(page.outsideFocused, isTrue);
      expect(page.draft.error, 'Not allowed');
      return page;
    }

    bool editing(WidgetTester tester, EditPage page) =>
        tester.widget<EditableText>(page.field).focusNode.hasFocus;

    final moves = <String, Future<void> Function(EditPage)>{
      'the cell scrolled away and back': (page) async {
        await page.scrollTo(1500);
        await page.scrollTo(0);
      },
      'a sort moved the row': (page) => page.sort(),
      'the page built again': (page) => page.rebuild(),
    };
    for (final MapEntry(key: name, value: move) in moves.entries) {
      testWidgets('stays in another field after $name', (tester) async {
        final page = await refused(tester);
        await move(page);
        expect(page.outsideFocused, isTrue);
        expect(page.draft.text?.text, 'bad');
      });

      testWidgets('stays in the open editor after $name', (tester) async {
        final page = await open(tester, notes, stored: 'a');
        await page.type('b');
        await move(page);
        expect(editing(tester, page), isTrue);
        expect(page.draft.text?.text, 'b');
      });
    }

    testWidgets(
      'goes back to the refused editor with a press on another cell',
      (tester) async {
        final page = await refused(tester);
        await page.tap(4, 'z');
        expect(page.isOpen(), isTrue);
        expect(editing(tester, page), isTrue);
      },
    );

    testWidgets('goes back to the refused editor with a press on another cell '
        'of its row', (tester) async {
      final page = await refused(tester, mode: MzEditMode.row);
      await page.tap(2, 'z');
      expect(page.isOpen(), isTrue);
      expect(editing(tester, page), isTrue);
    });

    testWidgets('is with the editor of an edit opened by code', (tester) async {
      final page = await open(tester, notes, stored: 'a', into: WayIn.code);
      expect(editing(tester, page), isTrue);
    });

    testWidgets(
      'staging a pending edit on an editable widget column applies '
      'cellFormat padding, alignment, and textStyle changes',
      (tester) async {
        const cleanColor = Color(0xff111111);
        const dirtyColor = Color(0xffd97706);
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final pending = <Object, Map<Object, Object?>>{};
        late StateSetter rebuild;

        final columns = [
          MzColumn(
            id: 'title',
            width: const MzColumnWidth.fixed(200),
            value: (r) => 'Item $r',
            cellBuilder: (_, v) =>
                Text('${pending[v.rowKey]?['title'] ?? 'Item ${v.row}'}'),
            cellFormat: (r) {
              final isDirty = pending[r]?.containsKey('title') ?? false;
              return MzCellStyle(
                padding: EdgeInsets.only(left: isDirty ? 28 : 4),
                alignment: isDirty
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                textStyle: WidgetStatePropertyAll(
                  TextStyle(
                    fontWeight: isDirty ? FontWeight.w700 : FontWeight.w400,
                    color: isDirty ? dirtyColor : cleanColor,
                  ),
                ),
              );
            },
            editor: textEditor,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    width: 240,
                    height: 200,
                    child: MzTable.builder(
                      controller: controller,
                      rowCount: 2,
                      rowKey: (r) => r,
                      columns: columns,
                      navigation: const MzTableNavigation.cells(),
                      editing: MzTableEditing(
                        mode: MzEditMode.batch,
                        pending: {
                          for (final e in pending.entries)
                            e.key: Map.of(e.value),
                        },
                        onEdit: (event) {
                          if (event is MzCellEditEnd && event.changed) {
                            rebuild(() {
                              (pending[event.rowKey!] ??= {})[event.columnId] =
                                  event.value;
                            });
                          }
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );

        final beforeLeft = tester.getTopLeft(find.text('Item 0')).dx;
        expect(
          DefaultTextStyle.of(
            tester.element(find.text('Item 0')),
          ).style.fontWeight,
          FontWeight.w400,
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('Item 0'))).style.color,
          cleanColor,
        );

        // Stage a pending edit on the widget column without opening an editor
        // so RenderMzTableRow takes the _updateEdits `pend.isNotEmpty` path.
        rebuild(() => pending[0] = {'title': 'Edited'});
        await tester.pump();

        expect(find.text('Edited'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Edited')).dx,
          greaterThan(beforeLeft + 20),
        );
        expect(
          DefaultTextStyle.of(
            tester.element(find.text('Edited')),
          ).style.fontWeight,
          FontWeight.w700,
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('Edited'))).style.color,
          dirtyColor,
        );

        // Clearing the pending edit reverts padding, alignment, and textStyle.
        rebuild(pending.clear);
        await tester.pump();
        expect(tester.getTopLeft(find.text('Item 0')).dx, beforeLeft);
        expect(
          DefaultTextStyle.of(
            tester.element(find.text('Item 0')),
          ).style.fontWeight,
          FontWeight.w400,
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('Item 0'))).style.color,
          cleanColor,
        );
      },
    );
  });
}
