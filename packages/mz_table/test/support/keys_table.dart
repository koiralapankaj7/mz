// Shared helpers of the keyboard tests on the new table: columns of one
// text per row, a host box, and key, chord and tap helpers. The rows are
// indexes (row i is keyed 'k$i' where a test gives keys).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import 'table_harness.dart';

/// Columns 100 wide, cell text `<id><row>`.
List<MzColumnNode> keyColumns([
  List<String> ids = const ['a', 'b', 'c', 'd', 'e', 'f'],
]) => [
  for (final id in ids)
    MzColumn(
      id: id,
      title: id.toUpperCase(),
      width: const MzColumnWidth.fixed(100),
      text: (row) => '$id$row',
    ),
];

/// [table] in a 350 × 300 box at the top left of the app.
Future<void> pumpKeys(
  WidgetTester tester,
  Widget table, {
  TextDirection direction = TextDirection.ltr,
  double width = 350,
  double height = 300,
}) => pumpApp(
  tester,
  MzTableTheme.merge(
    data: const MzTableThemeData(dataRowHeight: 30),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: height, child: table),
    ),
  ),
  direction: direction,
);

/// Presses and releases [k], then pumps.
Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
  await tester.sendKeyEvent(k);
  await tester.pump();
}

/// Presses [k] with [modifier] held, then pumps.
Future<void> chord(
  WidgetTester tester,
  LogicalKeyboardKey modifier,
  LogicalKeyboardKey k,
) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(k);
  await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

/// Taps data row [row], [x] from its leading edge (10 more, inside a cell
/// that starts at [x]).
Future<void> tapCell(
  WidgetTester tester,
  int row,
  double x, {
  bool rtl = false,
}) async {
  final r = tester.getRect(dataRow(row));
  await tester.tapAt(
    rtl
        ? Offset(r.right - x - 10, r.center.dy)
        : Offset(r.left + x + 10, r.center.dy),
  );
  await tester.pump();
}

/// The data rows built, by index.
Iterable<int> builtRows(WidgetTester tester) => [
  for (final row in rowsOf(tester, role: MzTableRowRole.data)) row.index,
];
