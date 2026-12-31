// A column that spans rows (`MzColumn.spanRows`) merges its cells by the values
// they show: in a row that edits, by what the row holds, also of an app that
// stages nothing and builds no table for it.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/edit_routes.dart';
import '../support/table_harness.dart';

MzColumn _texts(Object? Function(int) read) => MzColumn(
  id: 'x',
  title: 'X',
  width: const MzColumnWidth.fixed(150),
  spanRows: true,
  text: (r) => '${read(r)}',
  editor: textEditor,
);

MzColumn _numbers(Object? Function(int) read) => MzColumn(
  id: 'x',
  title: 'X',
  width: const MzColumnWidth.fixed(150),
  spanRows: true,
  text: (r) => '${read(r)}',
  parse: int.parse,
  editor: textEditor,
);

MzColumn _checkboxes(Object? Function(int) read) =>
    checkboxColumn(read).copyWith(spanRows: true);

/// The rows whose cells of column 'x' are merged, of the first six.
List<List<int>> _blocks(WidgetTester tester) {
  final blocks = <List<int>>[];
  bool? above;
  for (var row = 0; row < 6; row++) {
    final cells = renderRow(tester, dataRow(row)).windowCells;
    final cell = cells.singleWhere((c) => c.column.id == 'x');
    if (above != null) {
      expect(cell.joinsUp, above, reason: 'rows ${row - 1} and $row disagree');
    }
    cell.joinsUp ? blocks.last.add(row) : blocks.add([row]);
    above = cell.joinsDown;
  }
  return blocks;
}

void main() {
  Future<EditPage> open(
    WidgetTester tester,
    List<Object?> values, {
    required int row,
    EditColumn column = _texts,
    MzEditMode mode = MzEditMode.row,
    Staging staging = Staging.none,
  }) async {
    final page = EditPage(tester, column, mode: mode, staging: staging);
    addTearDown(page.close);
    for (final (i, value) in values.indexed) {
      page.rows[i]['x'] = value;
    }
    await page.pump();
    await page.open(WayIn.tabFromLeft, row: row);
    return page;
  }

  // Rows 1 to 3 are one block.
  const values = ['a', 'b', 'b', 'b', 'c', 'd'];
  const before = [
    [0],
    [1, 2, 3],
    [4],
    [5],
  ];

  for (final staging in Staging.values) {
    group('with an app that stages ${staging.name}', () {
      for (final (place, row, text, after) in [
        (
          'in its middle parts it',
          2,
          'new',
          [
            [0],
            [1],
            [2],
            [3],
            [4],
            [5],
          ],
        ),
        (
          'at its top takes the row from it',
          1,
          'new',
          [
            [0],
            [1],
            [2, 3],
            [4],
            [5],
          ],
        ),
        (
          'at its bottom takes the row from it',
          3,
          'new',
          [
            [0],
            [1, 2],
            [3],
            [4],
            [5],
          ],
        ),
        (
          'at its top merges the row with the one above',
          1,
          'a',
          [
            [0, 1],
            [2, 3],
            [4],
            [5],
          ],
        ),
        (
          'at its bottom merges the row with the one below',
          3,
          'c',
          [
            [0],
            [1, 2],
            [3, 4],
            [5],
          ],
        ),
        (
          'beside it merges the row with it',
          4,
          'b',
          [
            [0],
            [1, 2, 3, 4],
            [5],
          ],
        ),
      ]) {
        testWidgets('a value given to a block $place', (tester) async {
          final page = await open(tester, values, row: row, staging: staging);
          expect(_blocks(tester), before);
          await page.type(text);
          expect(_blocks(tester), before, reason: 'the app heard of no value');
          await page.key(LogicalKeyboardKey.tab);
          await page.settle();
          expect(page.draft.cell?.rowKey, row);
          expect(_blocks(tester), after, reason: 'as the row goes on');
          await page.key(LogicalKeyboardKey.enter);
          await page.settle();
          expect(page.valueAt(row), text);
          expect(_blocks(tester), after, reason: 'after its end');
        });

        testWidgets('a value given to a block $place, until Escape', (
          tester,
        ) async {
          final page = await open(tester, values, row: row, staging: staging);
          await page.type(text);
          await page.key(LogicalKeyboardKey.tab);
          await page.settle();
          expect(_blocks(tester), after);
          await page.key(LogicalKeyboardKey.escape);
          await page.settle();
          expect(page.valueAt(row), values[row]);
          expect(_blocks(tester), before);
        });
      }

      testWidgets('a pick parts the block in the open cell', (tester) async {
        final page = await open(
          tester,
          [null, true, true, true, null, null],
          row: 2,
          column: _checkboxes,
          staging: staging,
        );
        const whole = [
          [0],
          [1, 2, 3],
          [4, 5],
        ];
        expect(_blocks(tester), whole);
        await page.key(LogicalKeyboardKey.space);
        await page.settle();
        expect(page.isOpen(), isTrue);
        expect(_blocks(tester), [
          [0],
          [1],
          [2],
          [3],
          [4, 5],
        ]);
        await page.key(LogicalKeyboardKey.space);
        await page.settle();
        expect(_blocks(tester), whole);
      });

      testWidgets('a value given to a block counts while the table edits', (
        tester,
      ) async {
        final page = await open(tester, values, row: 1, staging: staging);
        await page.type('a');
        await page.key(LogicalKeyboardKey.tab);
        await page.settle();
        final after = _blocks(tester);
        expect(after, isNot(before));
        await page.turnEditing(on: false);
        expect(_blocks(tester), before);
        await page.turnEditing(on: true);
        expect(_blocks(tester), after);
      });

      testWidgets('a parsed value merges with the text that shows it', (
        tester,
      ) async {
        final page = await open(
          tester,
          [1, 2, 3, 4, 5, 6],
          row: 2,
          column: _numbers,
          staging: staging,
        );
        await page.type('2');
        await page.key(LogicalKeyboardKey.tab);
        await page.settle();
        expect(_blocks(tester), [
          [0],
          [1, 2],
          [3],
          [4],
          [5],
        ]);
      });
    });
  }

  testWidgets('a value given to a row reads no other row where none merge', (
    tester,
  ) async {
    final read = <int>{};
    await open(
      tester,
      [null, true, true, true, null, null],
      row: 2,
      column: (of) => checkboxColumn((row) {
        read.add(row);
        return of(row);
      }),
    );
    read.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(read.difference({2}), isEmpty);
  });
}
