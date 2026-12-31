// An app that keeps its rows in one list, and sorts that list as it hears of an
// edit, before it builds the table again: the table goes by the rows' keys, not
// by their places.

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/fuzz_seeds.dart';

const _columns = ['x', 'z'];

/// How the table finds the row of a key.
enum _Index {
  /// It searches the keys.
  none,

  /// The app looks the key up in its list.
  live,

  /// The app looks the key up in a map it made as it built the table last.
  built,
}

/// An app with eight rows of two texts, which it stores by column.
class _App {
  _App(this.tester, this.random, this.index, this.mode);

  final WidgetTester tester;
  final Random random;
  final _Index index;
  final MzEditMode mode;

  final MzTableController controller = MzTableController();
  final List<({int id, Map<String, String> texts})> rows = [
    for (var id = 0; id < 8; id++)
      (id: id, texts: {for (final column in _columns) column: '$column$id'}),
  ];
  final events = <MzCellEditEvent>[];
  late StateSetter _setState;

  Map<String, String> textsOf(Object? id) =>
      rows.firstWhere((row) => row.id == id).texts;

  void _heard(MzCellEditEvent event) {
    events.add(event);
    final written = switch (event) {
      MzCellEditEnd(:final columnId, :final value)
          when mode == MzEditMode.cell =>
        {columnId: value},
      MzRowEditEnd(:final values) => values,
      _ => const <Object, Object?>{},
    };
    for (final MapEntry(:key, :value) in written.entries) {
      textsOf(event.rowKey)['$key'] = '$value';
    }
    if (event is MzCellEditEnd || event is MzRowEditEnd) {
      _setState(() => rows.shuffle(random));
    }
  }

  Widget _table() {
    final places = {for (final (i, row) in rows.indexed) row.id: i};
    return MzTable.builder(
      controller: controller,
      rowCount: rows.length,
      rowKey: (r) => rows[r].id,
      indexOfRowKey: switch (index) {
        _Index.none => null,
        _Index.live => (key) => rows.indexWhere((row) => row.id == key),
        _Index.built => (key) => places[key],
      },
      dataVersion: Object(),
      navigation: const MzTableNavigation.cells(),
      editing: MzTableEditing(mode: mode, onEdit: _heard),
      columns: [
        for (final id in _columns)
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(150),
            text: (r) => rows[r].texts[id]!,
            editor: textEditor,
          ),
      ],
    );
  }

  Future<void> pump() => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, set) {
            _setState = set;
            return _table();
          },
        ),
      ),
    ),
  );

  Future<void> tab({required bool back}) async {
    if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  }

  /// The cell Tab goes to from [column] of the row [id]: the next in the rows'
  /// order now, in a row's edit within the row.
  (int, String)? next(int id, String column, {required bool back}) {
    final cells = [
      for (final row in rows)
        if (mode == MzEditMode.cell || row.id == id)
          for (final column in _columns) (row.id, column),
    ];
    final at = cells.indexOf((id, column)) + (back ? -1 : 1);
    if (mode == MzEditMode.row) return cells[at % cells.length];
    return at < 0 || at == cells.length ? null : cells[at];
  }
}

void main() {
  for (final mode in [MzEditMode.cell, MzEditMode.row]) {
    for (final index in _Index.values) {
      testWidgets('the edits of rows sorted as they end stay with their rows '
          '(${mode.name} mode, index: ${index.name})', (tester) async {
        for (final seed in fuzzSeeds(12)) {
          final random = Random(seed);
          final app = _App(tester, random, index, mode);
          await app.pump();
          final written = {
            for (final row in app.rows) row.id: Map.of(row.texts),
          };
          var (row, column) = (app.rows[3].id, _columns[random.nextInt(2)]);
          app.controller.cursor.value = MzCellPosition(
            row: 3,
            rowKey: row,
            column: column,
            active: true,
          );
          await tester.pump();
          await tester.pump();
          for (var step = 0; step < 6; step++) {
            final at = 'seed $seed, step $step';
            app.events.clear();
            final text = 'typed $seed.$step';
            await tester.enterText(find.byType(EditableText), text);
            written[row]![column] = text;
            final ends = step == 5;
            final back = random.nextBool();
            final to = app.next(row, column, back: back);
            await (ends
                ? tester.testTextInput.receiveAction(TextInputAction.done)
                : app.tab(back: back));
            await tester.pump();
            await tester.pump();
            final end = app.events.whereType<MzCellEditEnd>().single;
            expect((end.rowKey, end.columnId, end.value), (row, column, text));
            final rowEnds = app.events.whereType<MzRowEditEnd>();
            if (mode == MzEditMode.row && ends) {
              expect(rowEnds.single.rowKey, row, reason: at);
              expect(rowEnds.single.values[column], text, reason: at);
            } else {
              expect(rowEnds, isEmpty, reason: at);
            }
            final draft = app.controller.draft;
            if (ends || to == null) {
              expect(draft.cell, isNull, reason: at);
              break;
            }
            (row, column) = to;
            expect(
              (draft.cell?.rowKey, draft.cell?.column, draft.text?.text),
              (row, column, written[row]![column]),
              reason: at,
            );
          }
          expect({for (final row in app.rows) row.id: row.texts}, written);
          await tester.pumpWidget(const SizedBox());
          app.controller.dispose();
        }
      });
    }
  }
}
