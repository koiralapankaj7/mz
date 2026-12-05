// Helpers of the new table's feature tests (package:mz_table/mz_table.dart),
// the legacy test/legacy/support/feature_harness.dart with rows as their
// indexes: [count] columns of fixed width, a press on a cell by its row
// and its shown column's place, and the keys held around a gesture.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import 'table_harness.dart';

/// The row height the feature tests give their tables (the theme's of
/// [pumpTable]).
const featureRowHeight = 30.0;

/// The column width of [featureColumns].
const featureColumnWidth = 100.0;

// One column list per count for the whole run, so a rebuild keeps the
// columns.
final Map<int, List<MzColumnNode>> _lists = {};

/// [count] fixed columns, column `c` (id `c`) titled `C<c>` showing
/// `r<row> c<c>`; the same list for the same count.
List<MzColumnNode> featureColumns([int count = 4]) => _lists.putIfAbsent(
  count,
  () => [
    for (var c = 0; c < count; c++)
      MzColumn(
        id: c,
        title: 'C$c',
        width: const MzColumnWidth.fixed(featureColumnWidth),
        text: (row) => 'r$row c$c',
      ),
  ],
);

/// The center of the cell of row [row] in the [place]th shown column of
/// [featureColumns] (the legacy `cellCenter`).
Offset featureCellCenter(WidgetTester tester, int row, int place) {
  final rect = tester.getRect(dataRow(row));
  return Offset(
    rect.left + place * featureColumnWidth + featureColumnWidth / 2,
    rect.center.dy,
  );
}

/// Taps the cell of [row] in the [place]th shown column (the legacy
/// `tapCell`), with a finger unless [kind] says otherwise.
Future<void> tapFeatureCell(
  WidgetTester tester,
  int row,
  int place, {
  int buttons = kPrimaryButton,
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  await tester.tapAt(
    featureCellCenter(tester, row, place),
    buttons: buttons,
    kind: kind,
  );
  await tester.pump();
}

/// Clicks the cell of [row] in the [place]th shown column with the mouse.
Future<void> clickFeatureCell(
  WidgetTester tester,
  int row,
  int place, {
  int buttons = kPrimaryButton,
}) => tapFeatureCell(
  tester,
  row,
  place,
  buttons: buttons,
  kind: PointerDeviceKind.mouse,
);

/// Runs [body] with [modifier] held, then pumps.
Future<void> withKeyHeld(
  WidgetTester tester,
  LogicalKeyboardKey modifier,
  Future<void> Function() body,
) async {
  await tester.sendKeyDownEvent(modifier);
  await body();
  await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

/// The platform's primary modifier: Cmd on macOS, else Ctrl.
LogicalKeyboardKey get primaryModifier =>
    defaultTargetPlatform == TargetPlatform.macOS
    ? LogicalKeyboardKey.metaLeft
    : LogicalKeyboardKey.controlLeft;

/// The center of the header cell of column [id], globally (where the
/// legacy tests found the header's `Text`; the new header paints it).
Offset headerCenter(WidgetTester tester, Object id) =>
    cellRect(tester, headerRow(), id)!.center;

/// Taps the header cell of column [id] (the legacy
/// `tester.tap(find.text(title))`).
Future<void> tapHeader(WidgetTester tester, Object id) =>
    tester.tapAt(headerCenter(tester, id));
