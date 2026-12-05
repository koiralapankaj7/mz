// Shared helpers of the page tests (test/pages/): open one gallery page,
// find its rows and cells, tap and type. The table's rows paint their
// cells, so the helpers read them from their render objects as mz_table's
// own tests do (test/support/table_harness.dart): no `Text` widget shows a
// cell or a header label.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
// The table's rows, as mz_table's own tests read them.
// ignore: implementation_imports
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/gallery_app.dart';
import 'package:mz_table_example/shell/gallery_settings.dart';

/// Opens the gallery on page [id] with [rowCount] sample rows, desktop
/// sized so the controls sit beside the table.
Future<GallerySettings> pumpPage(
  WidgetTester tester,
  String id, {
  int rowCount = 20,
  Size size = const Size(1600, 1000),
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final settings = GallerySettings(rowCount: rowCount);
  addTearDown(settings.dispose);
  await tester.pumpWidget(GalleryApp(settings: settings, initialPageId: id));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  return settings;
}

/// Unmounts the gallery and lets its timers run out.
Future<void> unmountPage(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 2));
}

/// The data rows of type [T] on screen, top to bottom.
List<T> shownItems<T>() => [
  for (final (index, _) in _nextDataRows())
    if (_nextItemAt<T>(index) case final T item) item,
];

/// The table's rows: the elements of its row render objects.
Finder get _nextRowElements =>
    find.byElementPredicate((e) => e.renderObject is RenderMzTableRow);

/// The table's rows of [role] whose render object passes [test].
Finder _nextRows(MzTableRowRole role, [bool Function(int index)? test]) =>
    find.byElementPredicate(
      (e) => switch (e.renderObject) {
        final RenderMzTableRow row =>
          row.role == role && (test?.call(row.index) ?? true),
        _ => false,
      },
    );

/// The table's data rows on screen, top to bottom: (index, render).
List<(int, RenderMzTableRow)> _nextDataRows() {
  final rows =
      [
        for (final element in _nextRows(MzTableRowRole.data).evaluate())
          if (element.renderObject! case final RenderMzTableRow row
              when row.attached && _inView(row))
            (row.index, row),
      ]..sort(
        (a, b) => a.$2
            .localToGlobal(Offset.zero)
            .dy
            .compareTo(b.$2.localToGlobal(Offset.zero).dy),
      );
  return rows;
}

bool _inView(RenderBox row) {
  final view = WidgetsBinding.instance.platformDispatcher.implicitView!;
  final top = row.localToGlobal(Offset.zero).dy;
  return top + row.size.height > 0 &&
      top < view.physicalSize.height / view.devicePixelRatio;
}

/// The table's delegate (the page's one table).
MzTableDelegate _nextDelegate() {
  final box = find.byType(MzTable).evaluate();
  if (box.isNotEmpty) return (box.first.widget as MzTable).delegate;
  return (find.byType(MzSliverTable).evaluate().first.widget as MzSliverTable)
      .delegate;
}

/// The item of the table's row [index] (its delegate is an
/// [IndexTableData]'s).
T? _nextItemAt<T>(int index) => switch (_nextDelegate()) {
  final ItemRows<T> rows => rows.itemAt(index),
  _ => null,
};

/// The table's row index of [item] on screen.
int _nextIndexOf<T>(T item) =>
    _nextDataRows().firstWhere((row) => _nextItemAt<T>(row.$1) == item).$1;

/// The shown employee [id]: a write puts in a copy, so a test reads the
/// shown item again after an edit.
Employee shownEmployee(int id) =>
    shownItems<Employee>().firstWhere((e) => e.id == id);

/// The data row showing [item].
Finder rowOf<T>(T item) =>
    _nextRows(MzTableRowRole.data, (index) => _nextItemAt<T>(index) == item);

/// The header label [title] (the first match: the header row), where the
/// header builds it as a widget; [headerAt] finds any header cell.
Finder header(String title) => find.text(title).first;

/// The center of the header cell of the column titled [title].
Offset headerAt(WidgetTester tester, String title) {
  final row = _nextRows(MzTableRowRole.header)
      .evaluate()
      .map((e) => e.renderObject! as RenderMzTableRow)
      .firstWhere((r) => r.attached);
  final id = _columnIdOf(title);
  return row.localToGlobal(row.debugCellRects[id]!.center);
}

/// The heights of the data rows (of [T]s) on screen.
Set<double> dataRowHeights<T>() => {
  for (final (_, row) in _nextDataRows()) row.size.height,
};

/// The group rows on screen.
Finder get groupRows => _nextRows(MzTableRowRole.group);

/// The table's data and group rows on screen, top to bottom:
/// (row index, rect).
List<(int, Rect)> bodyRows() {
  final rows = [
    for (final role in [MzTableRowRole.data, MzTableRowRole.group])
      for (final element in _nextRows(role).evaluate())
        if (element.renderObject! case final RenderMzTableRow row
            when row.attached && _inView(row))
          (row.index, row.localToGlobal(Offset.zero) & row.size),
  ]..sort((a, b) => a.$2.top.compareTo(b.$2.top));
  return rows;
}

/// The table's delegate (the page's one table).
MzTableDelegate nextDelegate() => _nextDelegate();

/// The page's table.
Finder get anyTable => find.byType(MzTable);

/// The bottom edge of the header row ([title] names a header label of
/// the table).
double headerBottom(WidgetTester tester, String title) {
  final row = _nextRows(MzTableRowRole.header)
      .evaluate()
      .map((e) => e.renderObject! as RenderMzTableRow)
      .firstWhere((r) => r.attached);
  return row.localToGlobal(Offset(0, row.size.height)).dy;
}

/// The id of the table's column titled [title].
Object _columnIdOf(String title) {
  final element = _nextRowElements.evaluate().first;
  return MzSliverTable.planOf(element).allLeaves
      .firstWhere((c) => c.title == title)
      .id;
}

/// The center of the cell of [item] under the header [title].
Offset cellAt<T>(WidgetTester tester, T item, String title) {
  final index = _nextIndexOf<T>(item);
  final row = _nextDataRows().firstWhere((r) => r.$1 == index).$2;
  return row.localToGlobal(row.debugCellRects[_columnIdOf(title)]!.center);
}

/// The texts the table's data rows on screen paint under the
/// column titled [title], top to bottom.
List<String?> columnTexts(String title) {
  final id = _columnIdOf(title);
  return [for (final (_, row) in _nextDataRows()) row.debugCellTexts[id]];
}

/// Clicks (mouse) the cell of [item] under the header [title].
Future<void> clickCell<T>(
  WidgetTester tester,
  T item,
  String title, {
  int buttons = kPrimaryButton,
}) async {
  await tester.tapAt(
    cellAt<T>(tester, item, title),
    buttons: buttons,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
}

/// Presses [key] (with [control] / [shift] held) and pumps.
Future<void> press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool control = false,
  bool shift = false,
}) async {
  if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
  await tester.pump();
}

/// Taps the button labelled [label] (a control of the page).
Future<void> tapButton(WidgetTester tester, String label) async {
  final button = find.text(label);
  await tester.ensureVisible(button.first);
  await tester.tap(button.first);
  await tester.pump();
}

/// Types [text] into the open cell editor and submits it.
Future<void> typeAndSubmit(WidgetTester tester, String text) async {
  final editor = find.descendant(
    of: find.byType(MzCellTextEditor),
    matching: find.byType(EditableText),
  );
  await tester.enterText(editor, text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
  await tester.pump();
}

/// The center of the checkbox column cell of [item] (the leading column).
Offset checkboxOf<T>(WidgetTester tester, T item) {
  final rect = tester.getRect(rowOf<T>(item).first);
  return Offset(rect.left + 20, rect.center.dy);
}

/// The center of the header checkbox (above the leading column), with
/// [anyHeader] a header label of the same table.
Offset headerCheckbox<T>(WidgetTester tester, T item, String anyHeader) =>
    Offset(
      tester.getRect(rowOf<T>(item).first).left + 20,
      headerAt(tester, anyHeader).dy,
    );

/// The text of the page's read-out that contains [part].
String readout(String part) => find
    .byWidgetPredicate(
      (w) => w is SelectableText && (w.data?.contains(part) ?? false),
    )
    .evaluate()
    .map((e) => (e.widget as SelectableText).data!)
    .single;

/// Picks [option] in the page's choice control that shows [current].
Future<void> choose(WidgetTester tester, String current, String option) async {
  await tester.ensureVisible(find.text(current).first);
  await tester.tap(find.text(current).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

/// Opens page [id], clicks the middle of its first data row and walks
/// down and right with the keys, then checks that the rows still show and
/// nothing threw: a smoke test of a page's table under the pointer and the
/// keys. The rows are painted, so the click goes to the topmost row.
Future<void> exercisePage(WidgetTester tester, String id) async {
  await pumpPage(tester, id);
  final rows = _nextRows(MzTableRowRole.data);
  expect(rows, findsWidgets, reason: '$id shows rows');
  // The topmost row on screen (the table mounts rows in the cache extent
  // too).
  final first = _nextDataRows().first.$2;
  final center = first.localToGlobal(first.size.center(Offset.zero));
  await tester.tapAt(center, kind: PointerDeviceKind.mouse);
  await tester.pump(kDoubleTapTimeout);
  for (final key in [
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowDown,
  ]) {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 300));
  expect(tester.takeException(), isNull, reason: id);
  expect(rows, findsWidgets, reason: '$id still shows rows');
  await unmountPage(tester);
}
