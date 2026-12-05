// The platform clipboard of a test, and the columns and taps of the
// clipboard tests on the new table: column `c` (id c, an int) shows
// `r<row> c<c>`, 100 wide, rows 30 high.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import 'table_harness.dart';

const double clipColumnWidth = 100;

/// [count] fixed columns, column `c` showing `r<row> c<c>`.
List<MzColumnNode> clipColumns([int count = 3]) => [
  for (var c = 0; c < count; c++)
    MzColumn(
      id: c,
      title: 'C$c',
      width: const MzColumnWidth.fixed(clipColumnWidth),
      text: (row) => 'r$row c$c',
    ),
];

/// The platform clipboard: [text] is what it holds.
class TestClipboard {
  String? text;

  void install(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        switch (call.method) {
          case 'Clipboard.setData':
            text = (call.arguments as Map)['text'] as String?;
          case 'Clipboard.getData':
            return text == null ? null : {'text': text};
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }
}

/// The center of data row [row]'s cell in the [column]th shown column.
Offset clipCellCenter(WidgetTester tester, int row, int column) {
  final rect = tester.getRect(dataRow(row));
  return Offset(
    rect.left + column * clipColumnWidth + clipColumnWidth / 2,
    rect.center.dy,
  );
}

/// Taps data row [row]'s cell in the [column]th shown column.
Future<void> clipTap(
  WidgetTester tester,
  int row,
  int column, {
  int buttons = kPrimaryButton,
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  await tester.tapAt(
    clipCellCenter(tester, row, column),
    buttons: buttons,
    kind: kind,
  );
  await tester.pump();
}

/// Ctrl (+Shift) and [key].
Future<void> command(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

/// A mouse drag from row 1's first cell to row 2's second: the range
/// (1, 0) to (2, 1).
Future<void> selectRange(WidgetTester tester) async {
  final mouse = await tester.startGesture(
    clipCellCenter(tester, 1, 0),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await mouse.moveTo(clipCellCenter(tester, 2, 1));
  await tester.pump();
  await mouse.up();
  await tester.pump();
}
