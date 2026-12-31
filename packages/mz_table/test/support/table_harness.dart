// Helpers for the tests of the new table (package:mz_table/mz_table.dart): a
// small app around a table, and what its rows paint, read from the row
// render objects (`RenderMzTableRow.debugCellTexts`), as a test of `Text`
// reads `RenderParagraph.text`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzSliverCounters, debugMzSliverCounters;
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

import 'perf_harness.dart';

String nameOf(int i) => 'Name $i';
String cityOf(int i) => 'City ${i % 7}';

/// A pinned row-number column, a name column and [more] city columns,
/// each 150 wide.
List<MzColumnNode> testColumns({int more = 8, bool pinned = true}) => [
  MzColumn(
    id: 'id',
    title: 'Id',
    width: const MzColumnWidth.fixed(80),
    pin: pinned ? MzColumnPin.leading : MzColumnPin.none,
    rowNumberStart: 1,
  ),
  const MzColumn(
    id: 'name',
    title: 'Name',
    width: MzColumnWidth.fixed(200),
    text: nameOf,
  ),
  for (var c = 0; c < more; c++)
    MzColumn(
      id: 'c$c',
      title: 'Col $c',
      width: const MzColumnWidth.fixed(150),
      text: cityOf,
    ),
];

/// [child] in a Material app with a [size] view.
Future<void> pumpApp(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(800, 600),
  TextDirection direction = TextDirection.ltr,
  ThemeData? theme,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Directionality(
        textDirection: direction,
        child: Scaffold(body: child),
      ),
    ),
  );
}

/// The columns selected whole in [range], each a range of its own.
Set<Object> columnsOf(MzCellRangeController range) => {
  for (final r in range.ranges)
    if (r.isColumn) r.focusColumn,
};

/// The data rows the tables hold (on screen and in the cache extents).
List<RenderMzTableRow> mountedDataRows() => [
  for (final element in find.byType(RawMzTableRow).evaluate())
    if (element.renderObject case final RenderMzTableRow row
        when row.attached && row.role == MzTableRowRole.data)
      row,
];

/// The data rows of [mountedDataRows] that show in a table's body, not
/// only in its cache band (the rows that build a widget column entering
/// sideways, H9-6).
List<RenderMzTableRow> dataRowsOnScreen(WidgetTester tester) {
  final views = [
    for (final element in find.byType(Scrollable).evaluate())
      if (element.renderObject case final RenderBox box when box.hasSize)
        box.localToGlobal(Offset.zero) & box.size,
  ];
  return [
    for (final row in mountedDataRows())
      if (views.any(
        (view) =>
            (row.localToGlobal(Offset.zero) & row.size).intersect(view).height >
            0,
      ))
        row,
  ];
}

/// The data rows' elements the tables hold, for a check that a build kept
/// them (the same elements after it).
List<Element> dataRowElements() => [
  for (final element in find.byType(RawMzTableRow).evaluate())
    if (element.widget case final RawMzTableRow row
        when row.role == MzTableRowRole.data)
      element,
];

/// Contract A1's read bound of a build: after each build the data rows
/// held read each painted cell they laid out once more (`readCells`). The
/// count of those cells.
int mountedPaintedCells() => [
  for (final row in mountedDataRows())
    for (final cell in row.windowCells)
      if (cell.child == null && !cell.minimized) cell,
].length;

/// The rows of the table on screen, top to bottom, of [role] (all when
/// null).
List<RenderMzTableRow> rowsOf(WidgetTester tester, {MzTableRowRole? role}) {
  final rows =
      [
        for (final element in find.byType(RawMzTableRow).evaluate())
          element.renderObject! as RenderMzTableRow,
      ].where((row) {
        if (!row.attached || (role != null && row.role != role)) return false;
        // Rows the list keeps in its cache area, out of the view, are not
        // shown.
        final top = row.localToGlobal(Offset.zero).dy;
        final view =
            tester.view.physicalSize.height / tester.view.devicePixelRatio;
        return top + row.size.height > 0 && top < view;
      });
  final list = rows.toList()
    ..sort(
      (a, b) => a
          .localToGlobal(Offset.zero)
          .dy
          .compareTo(b.localToGlobal(Offset.zero).dy),
    );
  return list;
}

/// The data rows' texts of column [id], top to bottom.
List<String?> columnTexts(WidgetTester tester, Object id) => [
  for (final row in rowsOf(tester, role: MzTableRowRole.data))
    row.debugCellTexts[id],
];

/// The new table's rows, for the cost harness (perf_harness.dart): a row
/// is a `RawMzTableRow` (its item is its index, null for the header and
/// footer) over a `RenderMzTableRow`.
final RowTypes tableRows = RowTypes(
  isRow: (widget) => widget is RawMzTableRow,
  itemOf: (widget) => switch (widget) {
    RawMzTableRow(role: MzTableRowRole.data, :final index) => index,
    _ => null,
  },
  isRowRender: (object) => object is RenderMzTableRow,
  rowRenderName: 'RenderMzTableRow',
);

/// The data row of [index] (a legacy test's `MzCellRow` of an item).
Finder dataRow(int index) => find.byWidgetPredicate(
  (w) =>
      w is RawMzTableRow && w.role == MzTableRowRole.data && w.index == index,
);

/// The header row.
Finder headerRow() => find.byWidgetPredicate(
  (w) => w is RawMzTableRow && w.role == MzTableRowRole.header,
);

/// The footer row.
Finder footerRow() => find.byWidgetPredicate(
  (w) => w is RawMzTableRow && w.role == MzTableRowRole.footer,
);

/// The render object of the row [finder] finds.
RenderMzTableRow renderRow(WidgetTester tester, Finder finder) =>
    tester.renderObject<RenderMzTableRow>(finder);

/// Where the text of column [id] paints in the row [row] finds, globally
/// (a legacy test's `tester.getRect(find.text(...))`); null when the row
/// paints no text there.
Rect? textRect(WidgetTester tester, Finder row, Object id) {
  final render = renderRow(tester, row);
  final rect = render.debugTextRects[id];
  return rect?.shift(render.localToGlobal(Offset.zero));
}

/// Where the cell of column [id] shows in the row [row] finds, globally.
Rect? cellRect(WidgetTester tester, Finder row, Object id) {
  final render = renderRow(tester, row);
  final rect = render.debugCellRects[id];
  return rect?.shift(render.localToGlobal(Offset.zero));
}

/// The column solution the table on screen lays its rows out with (the
/// legacy `controller.layout.lastResult`): its plan solved at the rows'
/// width, which the plan keeps.
MzColumnSolution solutionOf(WidgetTester tester) {
  final row = find.byType(RawMzTableRow).first;
  return planOf(tester).solve(renderRow(tester, row).size.width);
}

/// The column plan of the table on screen.
MzColumnPlan planOf(WidgetTester tester) =>
    MzSliverTable.planOf(tester.element(find.byType(RawMzTableRow).first));

/// [table] in a [size] app with a 30 px row theme (the legacy
/// `pumpTable`).
Future<void> pumpTable(
  WidgetTester tester,
  Widget table, {
  Size size = const Size(600, 400),
  TextDirection direction = TextDirection.ltr,
  MzTableThemeData theme = const MzTableThemeData(dataRowHeight: 30),
}) => pumpApp(
  tester,
  MzTableTheme.merge(data: theme, child: table),
  size: size,
  direction: direction,
);

/// The scrollbar of the scroll area [controller] drives (the legacy
/// `scrollAreaBar`).
Finder scrollAreaBar(ScrollController controller) => find.byWidgetPredicate(
  (w) => w is RawScrollbar && identical(w.controller, controller),
);

/// The thumb [scrollAreaBar] paints, in global coordinates: the last
/// rectangle it draws (a track, when shown, is drawn first).
Rect scrollAreaThumb(WidgetTester tester, ScrollController controller) {
  final bar = find
      .descendant(
        of: scrollAreaBar(controller),
        matching: find.byType(CustomPaint),
      )
      .first;
  Rect? thumb;
  expect(
    bar,
    paints..everything((method, args) {
      if (method == #drawRRect) thumb = (args[0] as RRect).outerRect;
      if (method == #drawRect) thumb = args[0] as Rect;
      return true;
    }),
  );
  return thumb!.shift(tester.getTopLeft(bar));
}

/// The legacy harness's big columns (`bigColumns`): [columnCountBig]
/// columns, 120 wide, reading [bigRows] by index and counting the reads
/// ([Calls.text]).
List<MzColumnNode> bigTableColumns() => [
  for (var c = 0; c < columnCountBig; c++)
    MzColumn(
      id: 'c$c',
      title: 'C$c',
      width: const MzColumnWidth.fixed(120),
      text: (r) {
        Calls.text++;
        return bigRows[r].at(c);
      },
    ),
];

/// Rows a [viewSize] view shows at [rowH] (the legacy `visibleRows`).
final int visibleRows = (viewSize.height / rowH).ceil() + 1;

/// [table] in a [viewSize] Material app with [rowH] rows (the legacy
/// `pumpBig`).
Future<void> pumpBigTable(WidgetTester tester, Widget table) async {
  tester.view
    ..physicalSize = viewSize
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: TargetPlatform.linux),
      home: Scaffold(
        body: Builder(
          builder: (context) => MzTableTheme(
            data: MzTableThemeData(
              tokens: mzTableTokensFromMaterial(Theme.of(context)),
              dataRowHeight: rowH,
            ),
            child: table,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// The text layouts of the table on screen so far: its text cache's
/// misses (the legacy probe's fitted-text and cache layouts).
int textLayoutsOf(WidgetTester tester) =>
    MzTableScope.of(tester.element(find.byType(RawMzTableRow).first))
        .textCache
        .misses;

/// A row of the feature tests (the legacy harness's `Person`).
@immutable
class Person {
  const Person(this.id, this.name, this.city, this.age);

  /// Its key.
  final int id;

  /// Shown in column 'name'.
  final String name;

  /// Shown in column 'city'.
  final String city;

  /// Shown in column 'age'.
  final int age;

  @override
  String toString() => name;
}

/// Five people.
const people = [
  Person(1, 'Ann', 'Oslo', 31),
  Person(2, 'Bob', 'Rome', 25),
  Person(3, 'Cid', 'Lima', 40),
  Person(4, 'Dee', 'Oslo', 19),
  Person(5, 'Eve', 'Kyiv', 52),
];

/// The text column [id] shows of [person].
String personText(String id, Person person) => switch (id) {
  'name' => person.name,
  'city' => person.city,
  'age' => '${person.age}',
  _ => '$id ${person.id}',
};

/// A column of [rows], read by index (the legacy `personColumn`).
MzColumn personColumn(
  String id, {
  List<Person> rows = people,
  String? title,
  MzColumnWidth width = const MzColumnWidth.fixed(100),
}) => MzColumn(
  id: id,
  title: title ?? id[0].toUpperCase() + id.substring(1),
  width: width,
  text: (i) => personText(id, rows[i]),
);

/// Columns name, city and age of [rows], 100 wide.
List<MzColumnNode> personColumns({List<Person> rows = people}) => [
  personColumn('name', rows: rows),
  personColumn('city', rows: rows),
  personColumn('age', rows: rows),
];

/// The left edge of the header cell showing [title], globally.
double headerLeft(WidgetTester tester, String title) {
  final header = renderRow(tester, headerRow());
  final id = header.debugCellTexts.entries
      .firstWhere((e) => e.value == title)
      .key;
  return textRect(tester, headerRow(), id)!.left;
}

/// The rows (header and footer slots included) the table's list builds
/// while [run] runs: its item builder's runs (`MzSliverCounters.rowsBuilt`),
/// where a probe's row builds also count a row's render-object element
/// updating for a new plan or theme (R13).
Future<int> listBuildsDuring(Future<void> Function() run) async {
  final counters = debugMzSliverCounters = MzSliverCounters();
  try {
    await run();
  } finally {
    debugMzSliverCounters = null;
  }
  return counters.rowsBuilt;
}
