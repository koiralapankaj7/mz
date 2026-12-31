// What the rows show of the cursor and the range
// (rendering/mz_cursor_range_marks.dart): selected cells, the range's
// edges, the focused cell, and a row repaints only when its part of them
// changed, so a cursor move repaints two rows.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';

import '../support/perf_harness.dart';
import '../support/table_harness.dart';

const _leaves = [MzColumn(id: 'a'), MzColumn(id: 'b'), MzColumn(id: 'c')];

/// The places [marks] shows selected in [leaves], as the rows read them.
List<(int, int, int, int)> _rects(
  MzCursorRangeMarks marks, [
  List<MzColumn> leaves = _leaves,
]) => marks.resolveRects(leaves, marks.shownRanges, {
  for (final (i, column) in leaves.indexed) column.id: i,
});

void main() {
  late MzCellCursor cursor;
  late MzCellRangeController range;
  late ValueNotifier<bool> focused;
  late MzCursorRangeMarks marks;

  setUp(() {
    cursor = MzCellCursor();
    range = MzCellRangeController();
    focused = ValueNotifier(true);
    marks = MzCursorRangeMarks(
      cursor: cursor,
      range: range,
      focused: focused,
      listenable: Listenable.merge([cursor, range, focused]),
      focusMode: MzCellFocusMode.cell,
      rowCount: 10,
    );
  });
  tearDown(() {
    cursor.dispose();
    range.dispose();
    focused.dispose();
  });

  test('a cell is selected in a range, a column or by itself', () {
    range.setRange(const MzCellRange(1, 'a', 2, 'b'));
    bool selected(int row, int at) =>
        marks.isSelectedIn(row, at, _leaves, _rects(marks));
    expect(selected(1, 1), isTrue);
    expect(selected(1, 2), isFalse);
    expect(selected(3, 0), isFalse);
    range.setRanges([...range.ranges, const MzCellRange.column('c')]);
    expect(selected(7, 2), isTrue);
    range.startRange(9, 'a', add: true);
    expect(selected(9, 0), isTrue);
  });

  test('the range edges a cell lies on', () {
    range.setRange(const MzCellRange(1, 'a', 3, 'c'));
    expect(marks.rangeEdgesIn(1, 0, _rects(marks)), (
      top: true,
      bottom: false,
      left: true,
      right: false,
    ));
    expect(marks.rangeEdgesIn(3, 2, _rects(marks)), (
      top: false,
      bottom: true,
      left: false,
      right: true,
    ));
  });

  test('the cursor shows only while the table has the focus', () {
    cursor.focusCell(2, 'b', rowKey: 'k');
    expect(marks.cursorColumnOf(5, 'k'), 'b', reason: 'by its key');
    expect(marks.holdsCursor(2, 'other'), isFalse);
    focused.value = false;
    expect(marks.holdsCursor(5, 'k'), isFalse);
  });

  test("a row's signature changes only with what it shows", () {
    expect(marks.signatureOf(4, null), isNull);
    cursor.focusCell(2, 'b');
    final before = marks.signatureOf(4, null);
    cursor.focusCell(3, 'b');
    expect(marks.signatureOf(4, null), before);
    expect(marks.signatureOf(3, null), isNotNull);
  });

  test("a gone row's stand-in is the table's answer, by the keys' rule", () {
    // Keys without a key index: the cursor's row is searched for.
    final names = ['x', 'z', 'w'];
    final delegate = MzTableBuilderDelegate(
      rowCount: names.length,
      rowKey: (i) => names[i],
    );
    int? shownRowOf(MzCellPosition p) =>
        MzScreenPointer.cursor(p).rowIn(delegate) ??
        (p.isHeader ? null : mzStandInRow(p.row, delegate));
    final gone = MzCursorRangeMarks(
      cursor: cursor,
      range: range,
      focused: focused,
      listenable: Listenable.merge([cursor, range, focused]),
      focusMode: MzCellFocusMode.cell,
      rowCount: names.length,
      shownRowOf: shownRowOf,
      handsFocusOn: true,
    );
    cursor.focusCell(1, 'b', rowKey: 'y');
    final position = cursor.value!;
    final keys = shownRowOf(position);
    final shown = [
      for (var i = 0; i < names.length; i++)
        if (gone.holdsCursor(i, names[i])) i,
    ];
    expect(shown, [keys], reason: 'the keys and the paint agree');
    // Without handsFocusOn nothing stands in, and nothing is asked.
    expect(marks.holdsCursor(1, 'z'), isFalse);
  });

  testWidgets('a cursor set onto a gone row shows on its stand-in with no '
      'table build', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    final controller = MzTableController();
    addTearDown(controller.dispose);
    final names = ['x', 'y', 'z'];
    var reads = 0;
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: names.length,
        rowKey: (i) {
          reads++;
          return names[i];
        },
        columns: testColumns(),
        itemExtent: 30,
        controller: controller,
        navigation: const MzTableNavigation.cells(),
      ),
    );
    await tester.tapAt(
      rowsOf(
        tester,
        role: MzTableRowRole.data,
      ).firstWhere((r) => r.index == 0).localToGlobal(const Offset(150, 15)),
    );
    await tester.pump();
    final before = rowsOf(tester, role: MzTableRowRole.data).first.cursorMarks;
    // The app sets the cursor onto a row the rows do not have.
    controller.cursor.value = MzCellPosition(
      row: 1,
      rowKey: 'gone',
      column: controller.cursor.value!.column,
    );
    await tester.pump();
    final rows = rowsOf(tester, role: MzTableRowRole.data);
    expect(
      identical(rows.first.cursorMarks, before),
      isTrue,
      reason: 'the table did not build again',
    );
    expect(
      [
        for (final r in rows)
          if (r.cursorMarks!.holdsCursor(r.index, r.rowKey)) r.index,
      ],
      [1],
    );
    // Worked out once per cursor position and rows stamp (the table's
    // one cache key), not once per row that asks.
    reads = 0;
    for (final r in rows) {
      r.cursorMarks!.holdsCursor(r.index, r.rowKey);
    }
    expect(reads, 0);
  });

  testWidgets('a cursor move repaints the two rows it leaves and enters', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: 100,
        columns: testColumns(more: 2),
        itemExtent: 30,
        controller: controller,
        navigation: const MzTableNavigation.cells(),
        selection: const MzTableSelection.cells(),
      ),
    );
    final row = rowsOf(tester).firstWhere((r) => r.index == 3);
    await tester.tapAt(row.localToGlobal(const Offset(150, 15)));
    await tester.pump();
    final probe = await measureFrame(tester, () async {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }, rows: tableRows);
    expect(controller.cursor.value?.row, 4);
    expect(probe.rowBuilds, 0);
    expect(probe.rowLayouts, 0);
    expect(probe.rowPaints, 2);
  });

  testWidgets('selecting a covered column selects and outlines the whole '
      'merged cell', (tester) async {
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpApp(
      tester,
      MzTable.builder(
        rowCount: 3,
        itemExtent: 30,
        controller: controller,
        columns: const [
          MzColumn(id: 'a', width: MzColumnWidth.fixed(80)),
          MzColumn(id: 'b', width: MzColumnWidth.fixed(80)),
          MzColumn(id: 'c', width: MzColumnWidth.fixed(80)),
          MzColumn(id: 'd', width: MzColumnWidth.fixed(80)),
        ],
        mergedCells: MzMergedCells(
          columnSpan: (row, col) => row == 1 && col.id == 'b' ? 2 : 1,
        ),
        selection: const MzTableSelection.cells(columns: true),
      ),
    );
    controller.range.setRange(const MzCellRange.column('c'));
    await tester.pump();
    final row1 = renderRow(tester, dataRow(1));
    final marks = row1.cursorMarks!;
    final leaves = row1.markLeaves!;
    // Merged cell [b, c] on row 1 (places 1..2) must be both selected and have
    // full left + right edges.
    final rects = _rects(marks, leaves);
    expect(marks.isSelectedIn(1, 1, leaves, rects, end: 2), isTrue);
    final edges = marks.rangeEdgesIn(1, 1, rects, end: 2);
    expect(edges.left, isTrue);
    expect(edges.right, isTrue);
  });

  _themeLooks();
}

// The focused cell and range looks the theme gives
// (MzTableCellThemeData.color, focusedBorder, rangeBorder), ported from
// legacy/selection/mz_table_selection_focus_range_style_test: the marks
// the rows paint by, and what they paint. The range outline's edges are
// `selection/mz_table_selection_table_test.dart` ("a range is outlined
// as one").
void _themeLooks() {
  const focusFill = Color(0xff00aa00);
  const ring = Color(0xffaa0000);
  const outline = Color(0xff0000aa);
  const selected = Color(0xff0000ee);

  Future<MzTableController> pump(
    WidgetTester tester, {
    MzTableThemeData style = const MzTableThemeData(),
    MzCellStyle? bStyle,
  }) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    final controller = MzTableController();
    addTearDown(controller.dispose);
    await pumpApp(
      tester,
      MzTableTheme.merge(
        data: style.merge(const MzTableThemeData(dataRowHeight: 40)),
        child: MzTable.builder(
          rowCount: 4,
          controller: controller,
          itemExtent: 40,
          navigation: const MzTableNavigation.cells(),
          selection: const MzTableSelection.cells(columns: true),
          columns: [
            for (final id in ['a', 'b', 'c'])
              MzColumn(
                id: id,
                width: const MzColumnWidth.fixed(100),
                cellStyle: id == 'b' ? bStyle : null,
                text: (i) => '$id$i',
              ),
          ],
        ),
      ),
    );
    return controller;
  }

  MzCursorRangeMarks marksOf(WidgetTester tester, int row) =>
      renderRow(tester, dataRow(row)).cursorMarks!;

  testWidgets('defaults draw a 2 px focus ring and a 2 px range outline', (
    tester,
  ) async {
    await pump(tester);
    final marks = marksOf(tester, 1);
    expect(marks.focusRing?.width, 2);
    expect(marks.rangeBorder?.width, 2);
    expect(marks.focusRing?.color, isNot(Colors.transparent));
    expect(marks.rangeBorder?.color, marks.focusRing?.color);
  });

  testWidgets('focused color and focusedBorder style the focused cell', (
    tester,
  ) async {
    final controller = await pump(
      tester,
      style: const MzTableThemeData(
        cellTheme: MzTableCellThemeData(
          color: WidgetStateProperty.fromMap({WidgetState.focused: focusFill}),
          focusedBorder: BorderSide(color: ring, width: 2),
        ),
      ),
    );
    expect(marksOf(tester, 1).focusColor, focusFill);
    expect(
      marksOf(tester, 1).focusRing,
      const BorderSide(color: ring, width: 2),
    );
    expect(dataRow(1), isNot(paints..rect(color: focusFill)));
    // Keys give the focused look: tap, then a key.
    await tester.tapAt(cellRect(tester, dataRow(0), 'b')!.center);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(controller.cursor.value?.row, 1);
    // The focused fill, then the ring (painted with the cell's edges in
    // `render_mz_table_row_cell_border_test.dart`).
    expect(dataRow(1), paints..rect(color: focusFill));
    expect(dataRow(2), isNot(paints..rect(color: focusFill)));
  });

  testWidgets('a column with its own cell style still shows selected and '
      'focused cells', (tester) async {
    final controller = await pump(
      tester,
      style: const MzTableThemeData(
        cellTheme: MzTableCellThemeData(
          color: WidgetStateProperty.fromMap({
            WidgetState.selected: selected,
            WidgetState.focused: focusFill,
          }),
          focusedBorder: BorderSide(color: ring, width: 2),
          rangeBorder: BorderSide(color: outline, width: 2),
        ),
      ),
      // Only padding: the state looks stay the table's.
      bStyle: MzCellStyle.from(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 4),
      ),
    );
    await tester.tapAt(cellRect(tester, dataRow(1), 'b')!.center);
    await tester.pump();
    // Shift+Down: b1 selected, the cursor on b2.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(controller.range.range, const MzCellRange(1, 'b', 2, 'b'));
    expect(dataRow(1), paints..rect(color: selected));
    expect(dataRow(2), paints..rect(color: focusFill));
  });

  test('a focused border takes part in equality', () {
    final a = MzCellStyle.from(focusedBorder: const Border());
    expect(a, MzCellStyle.from(focusedBorder: const Border()));
    expect(a == MzCellStyle.from(), isFalse);
    expect(a.paints, isTrue);
    expect(MzCellStyle.from().copyWith(border: a.border), a);
  });

  test(
    'active edit on top row changes bottom row signature and hides fill handle',
    () {
      final cursor = MzCellCursor();
      final range = MzCellRangeController();
      final focused = ValueNotifier<bool>(true);
      addTearDown(cursor.dispose);
      addTearDown(range.dispose);
      addTearDown(focused.dispose);
      const hidden = MzColumn(id: 'h');
      final withHandle = MzCursorRangeMarks(
        cursor: cursor,
        range: range,
        focused: focused,
        listenable: Listenable.merge([cursor, range, focused]),
        focusMode: MzCellFocusMode.cell,
        rowCount: 6,
        allLeaves: [_leaves[0], hidden, _leaves[1], _leaves[2]],
        fillHandleColor: Colors.blue,
        rangeBorder: const BorderSide(color: Colors.blue),
      );
      expect(withHandle.hashCode, isA<int>());
      range.setRange(const MzCellRange(0, 'a', 5, 'c'));
      cursor.focusCell(0, 'a');
      final sigBefore = withHandle.signatureOf(5, null);
      expect(withHandle.fillHandleOf(_leaves), isNotNull);

      // Activating an edit on row 0 changes row 5's signature (hiding handle).
      cursor.value = const MzCellPosition(row: 0, column: 'a', active: true);
      final sigActive = withHandle.signatureOf(5, null);
      expect(sigActive, isNot(sigBefore));
      expect(withHandle.fillHandleOf(_leaves), isNull);

      // Canceling restores row 5's signature and fill handle.
      cursor.focusCell(0, 'a');
      expect(withHandle.signatureOf(5, null), sigBefore);

      // Hidden-endpoint range resolution via resolveRects matches rectIn.
      range.setRange(const MzCellRange(1, 'h', 3, 'b'));
      final idx = {for (var i = 0; i < _leaves.length; i++) _leaves[i].id: i};
      final rects = withHandle.resolveRects(
        _leaves,
        withHandle.shownRanges,
        idx,
      );
      expect(rects, [(1, 3, 1, 1)]);
      expect(withHandle.fillHandleFromRects(rects), (3, 1));
      expect(withHandle.isSelectedIn(2, 1, _leaves, rects), isTrue);
      expect(withHandle.isSelectedIn(2, 0, _leaves, rects), isFalse);
      final edges = withHandle.rangeEdgesIn(1, 1, rects);
      expect(edges, (top: true, bottom: false, left: true, right: true));
    },
  );
}
