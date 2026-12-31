import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/clipboard_harness.dart';
import '../support/selection_harness.dart';
import '../support/table_harness.dart';

const double _s1RowHeight = 40;

Widget _s1Host(Widget child) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 300,
      height: 400,
      child: MzTableTheme(
        data: const MzTableThemeData(dataRowHeight: _s1RowHeight),
        child: child,
      ),
    ),
  ),
);

/// Row keys, or cell keys in [cells] focus mode.
MzTableNavigation _s1Navigation(MzCellFocusMode? cells) => cells == null
    ? const MzTableNavigation.rows()
    : MzTableNavigation.cells(focusMode: cells);

final List<MzColumn> _s1Columns = [
  for (final id in ['a', 'b'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(100),
      cellBuilder: (_, cell) => Text('$id${cell.row}'),
    ),
];

Future<MzTableController> _s1Pump(
  WidgetTester tester,
  AppRows rows, {
  int count = 8,
  MzSelectionMode mode = MzSelectionMode.multi,
  MzCellFocusMode? cells,
  Object? Function(int index)? rowKey,
  MzTableSelection? cellSelection,
}) async {
  final controller = MzTableController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _s1Host(
      AppRowsBuilder(
        rows: rows,
        builder: (context, selected) => MzTable.builder(
          rowCount: count,
          rowKey: rowKey ?? (i) => i,
          indexOfRowKey: (key) => key as int,
          columns: _s1Columns,
          controller: controller,
          navigation: _s1Navigation(cells),
          editing: cells != null ? const MzTableEditing() : null,
          selection: MzTableSelection.rows(
            selected: selected,
            // The app applies each change to its latest rows (keys sent
            // in one frame come before the table builds with them).
            onChanged: (change) => rows.take(change.applyTo(rows.value)),
            mode: mode,
            selectOnTap: null,
            cells: cellSelection,
          ),
        ),
      ),
    ),
  );
  return controller;
}

Future<void> _s1FocusRow(WidgetTester tester, int row) async {
  await tester.tap(find.text('a$row'));
  await tester.pump();
}

Future<void> _s1Shift(
  WidgetTester tester,
  LogicalKeyboardKey key, [
  int times = 1,
]) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
  }
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

List<int> _s1Selected(AppRows rows, [int count = 8]) => [
  for (var i = 0; i < count; i++)
    if (rows.value.contains(i)) i,
];

// 4 columns of 100 px, rows of 40 px under a 40 px header.
Offset _s2Cell(int row, int column) =>
    Offset(column * 100 + 50, 40 + row * 40 + 20);

Widget _s2Table(List<MzCellRangeChange> events, MzTableController controller) =>
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 400,
          child: MzTableTheme.merge(
            data: const MzTableThemeData(dataRowHeight: 40),
            child: MzTable.builder(
              rowCount: 8,
              rowKey: (i) => i,
              indexOfRowKey: (key) => key as int,
              itemExtent: 40,
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              columns: [
                for (final id in ['a', 'b', 'c', 'd'])
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => '$id$i',
                  ),
              ],
              selection: MzTableSelection.cells(onRangeChanged: events.add),
            ),
          ),
        ),
      ),
    );

Future<void> _s2Drag(WidgetTester tester, List<(int, int)> cells) async {
  final mouse = await tester.startGesture(
    _s2Cell(cells.first.$1, cells.first.$2),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  for (final (row, column) in cells.skip(1)) {
    await mouse.moveTo(_s2Cell(row, column));
    await tester.pump();
  }
  await mouse.up();
  await tester.pump(kDoubleTapTimeout);
}

Future<void> _s2Shift(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

void main() {
  group('mz_table_selection_keys_anchor_test', () {
    late TestClipboard clipboard;
    late StateSetter rebuild;
    late bool cells;
    late MzCellFocusMode? focusMode;
    late MzSelectedRows selected;

    Future<MzTableController> pump(
      WidgetTester tester, {
      bool cellNavigation = true,
      bool focusCell = true,
      MzCellFocusMode? mode,
    }) async {
      cells = cellNavigation;
      selected = MzSelectedRows.none;
      focusMode = mode;
      clipboard = TestClipboard()..install(tester);
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            final mode = focusMode;
            return MzTable.builder(
              rowCount: 10,
              rowKey: (i) => i,
              indexOfRowKey: (key) => key as int,
              itemExtent: 30,
              controller: controller,
              columns: [
                for (final id in ['a', 'b', 'c'])
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(90),
                    text: (i) => '$id$i',
                  ),
              ],
              navigation: !cells
                  ? const MzTableNavigation.rows()
                  : mode == null
                  ? const MzTableNavigation.cells()
                  : MzTableNavigation.cells(focusMode: mode),
              // The app owns the row selection, and the keys of a table
              // with a row selection act on the rows.
              selection: cells && mode != MzCellFocusMode.row
                  ? const MzTableSelection.cells()
                  : MzTableSelection.rows(
                      selected: selected,
                      onChanged: (change) =>
                          setState(() => selected = change.applyTo(selected)),
                      cells: const MzTableSelection.cells(),
                    ),
              clipboard: const MzTableClipboard(),
            );
          },
        ),
      );
      if (cellNavigation && focusCell) controller.cursor.focusCell(1, 'b');
      tester
          .widget<Focus>(
            find.byWidgetPredicate(
              (w) => w is Focus && w.focusNode?.debugLabel == 'MzTable',
            ),
          )
          .focusNode!
          .requestFocus();
      await tester.pump();
      return controller;
    }

    Future<void> press(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool shift = false,
      bool control = false,
      int times = 1,
    }) async {
      for (var i = 0; i < times; i++) {
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        if (control) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        }
        await tester.sendKeyEvent(key);
        if (control) {
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        }
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
      }
    }

    const down = LogicalKeyboardKey.arrowDown;
    const right = LogicalKeyboardKey.arrowRight;
    List<int> rowsSelected() => [
      for (var i = 0; i < 10; i++)
        if (selected.contains(i)) i,
    ];

    testWidgets('a cursor move from code: Shift+Down starts at the cursor', (
      tester,
    ) async {
      final controller = await pump(tester);
      await press(tester, down, shift: true);
      expect(controller.range.ranges, const [MzCellRange(1, 'b', 2, 'b')]);
      controller.cursor.focusCell(6, 'c');
      await tester.pump();
      await press(tester, down, shift: true);
      expect(controller.range.ranges, const [MzCellRange(6, 'c', 7, 'c')]);
      expect(controller.cursor.value?.row, 7);
    });

    Offset cell(WidgetTester tester, int row, int column) {
      final rect = tester.getRect(dataRow(row));
      return Offset(rect.left + column * 90 + 45, rect.center.dy);
    }

    // Drags with the mouse from row 3, column a to row 5, column b.
    Future<void> drag(WidgetTester tester) async {
      final gesture = await tester.startGesture(
        cell(tester, 3, 0),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(cell(tester, 4, 1));
      await tester.pump();
      await gesture.moveTo(cell(tester, 5, 1));
      await tester.pump();
      await gesture.up();
      await tester.pump(kDoubleTapTimeout);
    }

    for (final focused in [true, false]) {
      final prior = focused ? 'a cursor' : 'no cursor';
      testWidgets('$prior: a mouse drag goes on from its moving end', (
        tester,
      ) async {
        final controller = await pump(tester, focusCell: focused);
        expect(controller.cursor.value != null, focused);
        await drag(tester);
        expect(controller.range.ranges, const [MzCellRange(3, 'a', 5, 'b')]);
        await press(tester, down, shift: true);
        expect(controller.range.ranges, const [MzCellRange(3, 'a', 6, 'b')]);
        expect(controller.cursor.value?.row, 6);
        expect(controller.cursor.value?.column, 'b');
        await press(tester, right, shift: true);
        expect(controller.range.ranges, const [MzCellRange(3, 'a', 6, 'c')]);
      });
    }

    // Rewritten, for review: legacy's plain key after a drag came in at
    // the range's moving end (5, b). The press puts the cursor on the
    // pressed cell, which a drag keeps (a spreadsheet's active cell), so a
    // plain key moves from there; a Shift+arrow goes on from the moving end
    // (above).
    testWidgets('no cursor: a plain key after a drag moves from the pressed '
        'cell', (tester) async {
      final controller = await pump(tester, focusCell: false);
      await drag(tester);
      expect(controller.cursor.value?.row, 3);
      expect(controller.cursor.value?.column, 'a');
      await press(tester, down);
      expect(controller.cursor.value?.row, 4);
      expect(controller.cursor.value?.column, 'a');
    });

    for (final (name, off, on) in [
      ('row navigation', (false, null), (true, null)),
      (
        'focus mode row',
        (true, MzCellFocusMode.row),
        (true, MzCellFocusMode.cell),
      ),
    ]) {
      testWidgets('$name: row keys leave no cell range, and the cursor coming '
          'back starts a new one', (tester) async {
        final controller = await pump(tester);
        await press(tester, right, shift: true);
        await press(tester, down, shift: true);
        expect(controller.range.ranges, const [MzCellRange(1, 'b', 2, 'c')]);
        rebuild(() => (cells, focusMode) = off);
        await tester.pump();
        await press(tester, down, shift: true);
        expect(controller.range.ranges, isEmpty);
        final rows = rowsSelected();
        expect(rows, hasLength(2));
        await press(tester, LogicalKeyboardKey.keyC, control: true);
        expect(clipboard.text!.split('\n'), hasLength(2));
        expect(clipboard.text, startsWith('a${rows.first}\t'));
        await press(tester, down);
        final row = controller.cursor.value?.row;
        rebuild(() => (cells, focusMode) = on);
        await tester.pump();
        await press(tester, right, shift: true);
        final range = controller.range.ranges.single;
        expect(range.anchorRow, row);
        expect(range.focusRow, row);
        expect(controller.cursor.value?.row, row);
      });
    }

    for (final (name, cellNavigation, mode) in [
      ('row navigation', false, null),
      ('focus mode row', true, MzCellFocusMode.row),
    ]) {
      testWidgets('$name: Ctrl+A selects every row, no cell range', (
        tester,
      ) async {
        final controller = await pump(
          tester,
          cellNavigation: cellNavigation,
          mode: mode,
        );
        if (!cellNavigation) controller.cursor.focusCell(1, null);
        await tester.pump();
        await press(tester, down, shift: true, times: 2);
        await press(tester, LogicalKeyboardKey.keyA, control: true);
        expect(controller.range.ranges, isEmpty);
        expect(rowsSelected(), hasLength(10));
      });
    }

    testWidgets('cell focus: Ctrl+A still selects every cell', (tester) async {
      final controller = await pump(tester);
      await press(tester, LogicalKeyboardKey.keyA, control: true);
      expect(controller.range.ranges, const [
        MzCellRange(0, 'a', MzCellRange.lastRow, 'c'),
      ]);
    });

    testWidgets('Ctrl+A then Shift+Up starts at the cursor, which select '
        'all leaves where it was', (tester) async {
      final controller = await pump(tester);
      controller.cursor.focusCell(3, 'b');
      await tester.pump();
      await press(tester, LogicalKeyboardKey.keyA, control: true);
      expect(controller.range.ranges, const [
        MzCellRange(0, 'a', MzCellRange.lastRow, 'c'),
      ]);
      expect(controller.cursor.value?.row, 3);
      expect(controller.cursor.value?.column, 'b');
      await press(tester, LogicalKeyboardKey.arrowUp, shift: true);
      expect(controller.range.ranges, const [MzCellRange(3, 'b', 2, 'b')]);
      expect(controller.cursor.value?.row, 2);
      expect(controller.cursor.value?.column, 'b');
    });
  });
  group('mz_table_selection_keys_rows_test', () {
    testWidgets('range mode: Shift+Down extends the cell range, not the rows', (
      tester,
    ) async {
      final rows = AppRows();
      addTearDown(rows.dispose);
      final controller = await _s1Pump(
        tester,
        rows,
        cells: MzCellFocusMode.cell,
        cellSelection: const MzTableSelection.cells(),
      );
      await _s1FocusRow(tester, 2);
      rows.take(MzSelectedRows.none);
      await tester.pump();
      await _s1Shift(tester, LogicalKeyboardKey.arrowDown);
      expect(controller.cursor.value?.row, 3);
      expect(_s1Selected(rows), isEmpty);
      expect(controller.range.ranges.single.rows, (2, 3));
    });

    for (final mode in [MzSelectionMode.multi, MzSelectionMode.single]) {
      testWidgets('row mode, Shift+Down extends a ${mode.name} row selection '
          'from the row toggled last, as a list does', (tester) async {
        final rows = AppRows();
        addTearDown(rows.dispose);
        final controller = await _s1Pump(tester, rows, mode: mode);
        await _s1FocusRow(tester, 1);
        expect(controller.cursor.value?.row, 1);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(rows.value.contains(1), isTrue);
        await _s1Shift(tester, LogicalKeyboardKey.arrowDown, 2);
        expect(controller.cursor.value?.row, 3);
        // Single selection: the keys only move.
        expect(
          _s1Selected(rows),
          mode == MzSelectionMode.multi ? [1, 2, 3] : [1],
        );
      });
    }

    for (final cells in [null, MzCellFocusMode.cell, MzCellFocusMode.row]) {
      testWidgets(
        '${cells == null ? 'row mode' : 'cell mode (${cells.name})'}: '
        'Shift+Up after Shift+Down shrinks the row range',
        (tester) async {
          final rows = AppRows();
          addTearDown(rows.dispose);
          final controller = await _s1Pump(tester, rows, cells: cells);
          await _s1FocusRow(tester, 2);
          // Selected before: they stay whatever the range does.
          rows.take(const MzSelectedRows({3, 6}));
          await tester.pump();
          int? focus() => controller.cursor.value?.row;

          expect(focus(), 2);
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pump();
          expect(_s1Selected(rows), [2, 3, 6]);
          await _s1Shift(tester, LogicalKeyboardKey.arrowDown, 3);
          expect(focus(), 5);
          expect(_s1Selected(rows), [2, 3, 4, 5, 6]);
          await _s1Shift(tester, LogicalKeyboardKey.arrowUp);
          expect(focus(), 4);
          expect(_s1Selected(rows), [2, 3, 4, 6]);
          // Back over the anchor: the range turns, 3 stays as it was before.
          await _s1Shift(tester, LogicalKeyboardKey.arrowUp, 3);
          expect(focus(), 1);
          expect(_s1Selected(rows), [1, 2, 3, 6]);
          // A new anchor starts a new range; the old one's rows stay.
          for (var i = 0; i < 4; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          }
          await tester.pump();
          expect(focus(), 5);
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pump();
          await _s1Shift(tester, LogicalKeyboardKey.arrowDown);
          await _s1Shift(tester, LogicalKeyboardKey.arrowUp, 2);
          expect(focus(), 4);
          expect(_s1Selected(rows), [1, 2, 3, 4, 5, 6]);
        },
      );
    }

    testWidgets('Ctrl+Shift+Down extends the rows to the last one', (
      tester,
    ) async {
      final rows = AppRows();
      addTearDown(rows.dispose);
      final controller = await _s1Pump(tester, rows);
      await _s1FocusRow(tester, 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await _s1Shift(tester, LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(controller.cursor.value?.row, 7);
      expect(_s1Selected(rows), [2, 3, 4, 5, 6, 7]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    // A one-row step of a long Shift+arrow range changes only the rows
    // between the old focus and the new one: the work per key stays flat as
    // the range grows (counted in row keys the table reads).
    for (final cells in [null, MzCellFocusMode.row]) {
      for (final count in [10000, 100000]) {
        testWidgets('${cells == null ? 'row mode' : 'cursor row focus'}: '
            'Shift+Up on a $count-row range reads a few rows', (tester) async {
          var keys = 0;
          final rows = AppRows();
          addTearDown(rows.dispose);
          await _s1Pump(
            tester,
            rows,
            count: count,
            cells: cells,
            rowKey: (i) {
              keys++;
              return i;
            },
          );
          await _s1FocusRow(tester, 2);
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.end);
          await tester.pump();
          expect(rows.value.keys.length, count - 2);
          final perKey = <int>[];
          for (var i = 0; i < 3; i++) {
            keys = 0;
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
            await tester.pump();
            perKey.add(keys);
          }
          expect(rows.value.keys.length, count - 5);
          expect(rows.value.contains(count - 4), isTrue);
          expect(rows.value.contains(count - 3), isFalse);
          expect(perKey, everyElement(lessThan(200)), reason: '$perKey');
          // A selection changed since the last step: the next one runs the
          // whole range from the anchor again.
          rows.take(MzSelectedRows({...rows.value.keys}..remove(10)));
          // The table sees the app's rows as it builds with them.
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump();
          expect(rows.value.contains(10), isTrue);
          expect(rows.value.keys.length, count - 6);
        });
      }
    }

    // Legacy's selection test ("Shift+Down extends from the focused row once
    // the anchor row went"): the app filters the anchor's row out; the
    // focus goes on to the row in its place, and Shift+Down runs from
    // there.
    testWidgets('Shift+Down extends from the focused row once the anchor row '
        'went', (tester) async {
      final rows = AppRows();
      addTearDown(rows.dispose);
      var keys = [for (var i = 0; i < 8; i++) i];
      late StateSetter update;
      await tester.pumpWidget(
        _s1Host(
          StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              final shown = keys;
              return AppRowsBuilder(
                rows: rows,
                builder: (context, selected) => MzTable.builder(
                  rowCount: shown.length,
                  rowKey: (i) => shown[i],
                  indexOfRowKey: (key) {
                    final at = shown.indexOf(key as int);
                    return at < 0 ? null : at;
                  },
                  columns: [
                    MzColumn(
                      id: 'a',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'a${shown[i]}',
                    ),
                  ],
                  navigation: const MzTableNavigation.rows(),
                  selection: MzTableSelection.rows(
                    selected: selected,
                    onChanged: (change) =>
                        rows.take(change.applyTo(rows.value)),
                    selectOnTap: null,
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.tapAt(cellRect(tester, dataRow(3), 'a')!.center);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(rows.value.keys, {3});
      // The app filters the anchor's row out and clears its selection.
      update(
        () => keys = [
          for (var i = 0; i < 8; i++)
            if (i != 3) i,
        ],
      );
      rows.take(MzSelectedRows.none);
      await tester.pump();
      await _s1Shift(tester, LogicalKeyboardKey.arrowDown);
      expect(rows.value.keys, {4, 5});
    });
  });
  group('mz_table_selection_drag_keys_test', () {
    late List<MzCellRangeChange> events;
    late MzTableController controller;
    setUp(() {
      events = [];
      controller = MzTableController();
    });
    tearDown(() => controller.dispose());

    testWidgets('a press then a drag report tap, then drag', (tester) async {
      await tester.pumpWidget(_s2Table(events, controller));
      await _s2Drag(tester, [(1, 1), (2, 2), (3, 2)]);
      expect(events.first.cause, SelectionChangedCause.tap);
      expect(events.first.ranges, const [MzCellRange(1, 'b', 1, 'b')]);
      expect(events.skip(1).map((e) => e.cause).toSet(), {
        SelectionChangedCause.drag,
      });
      expect(events.last.ranges, const [MzCellRange(1, 'b', 3, 'c')]);
      // Each event is a change: never the same cells twice in a row.
      for (var i = 1; i < events.length; i++) {
        expect(events[i].ranges, isNot(events[i - 1].ranges));
      }
    });

    testWidgets('Shift+arrow and Ctrl+A report the keyboard', (tester) async {
      await tester.pumpWidget(_s2Table(events, controller));
      await tester.tapAt(_s2Cell(0, 0));
      await tester.pump(const Duration(milliseconds: 500));
      events.clear();
      await _s2Shift(tester, LogicalKeyboardKey.arrowDown);
      expect(events.last.cause, SelectionChangedCause.keyboard);
      expect(events.last.ranges, const [MzCellRange(0, 'a', 1, 'a')]);
      events.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(events.single.cause, SelectionChangedCause.keyboard);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    for (final prior in ['none', 'keys']) {
      testWidgets("Shift+Down goes on from a dragged range's moving end "
          '(focused before: $prior)', (tester) async {
        await tester.pumpWidget(_s2Table(events, controller));
        if (prior == 'keys') {
          await tester.tapAt(_s2Cell(6, 3));
          await tester.pump(kDoubleTapTimeout);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
        }
        await _s2Drag(tester, [(1, 0), (2, 1), (3, 1)]);
        expect(events.last.ranges, const [MzCellRange(1, 'a', 3, 'b')]);
        await _s2Shift(tester, LogicalKeyboardKey.arrowDown);
        expect(events.last.ranges, const [MzCellRange(1, 'a', 4, 'b')]);
        expect(controller.cursor.value?.row, 4);
        expect(controller.cursor.value?.column, 'b');
        await _s2Shift(tester, LogicalKeyboardKey.arrowRight);
        expect(events.last.ranges, const [MzCellRange(1, 'a', 4, 'c')]);
      });
    }
  });

  group('regressions & coverage', () {
    testWidgets('select-all rows announces count on iOS semantics and '
        'survives unmount inside onChanged', (tester) async {
      final semantics = tester.ensureSemantics();
      var mountedTable = true;
      var unmountOnChange = false;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                if (!mountedTable) return const SizedBox();
                return SizedBox(
                  width: 300,
                  height: 200,
                  child: MzTable.builder(
                    rowCount: 4,
                    rowKey: (i) => i,
                    columns: [
                      MzColumn(
                        id: 'a',
                        width: const MzColumnWidth.fixed(100),
                        text: (i) => 'a$i',
                      ),
                    ],
                    itemExtent: 30,
                    navigation: const MzTableNavigation.rows(),
                    selection: MzTableSelection.rows(
                      selected: MzSelectedRows.none,
                      onChanged: (_) {
                        if (unmountOnChange) {
                          rebuild(() => mountedTable = false);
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
      await tester.tapAt(const Offset(50, 50));
      await tester.pump();
      tester.takeAnnouncements();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(tester.takeAnnouncements(), isNotEmpty);

      // Now unmount inside onChanged: no crash!
      unmountOnChange = true;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(mountedTable, isFalse);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets(
      'Shift+ArrowDown in row-selection mode extends selection range',
      (tester) async {
        final ctrl = MzTableController();
        addTearDown(ctrl.dispose);
        final changes = <MzRowSelectionChange>[];
        await pumpTable(
          tester,
          MzTable.builder(
            controller: ctrl,
            autofocus: true,
            rowCount: 4,
            rowKey: (i) => 'r$i',
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                width: const MzColumnWidth.fixed(120),
                text: (i) => 'a$i',
              ),
            ],
            navigation: const MzTableNavigation.rows(),
            selection: MzTableSelection.rows(
              selected: const MzSelectedRows({'r0'}),
              onChanged: changes.add,
            ),
          ),
        );
        ctrl.cursor.value = const MzCellPosition(
          row: 0,
          rowKey: 'r0',
          column: 'a',
        );
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(changes, isNotEmpty);
      },
    );
  });
}
