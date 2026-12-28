// Consolidated tests for rendering/render_mz_table_row_semantics_test.dart.

import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/perf_harness.dart';
import '../support/semantics.dart';
import '../support/table_harness.dart';

// ---- cell (render_mz_table_row_semantics_cell_test.dart) ----
// A row's cell semantics: what a sideways scroll frame costs, and what
// screen readers learn about the cells that do not show.
//
// The 1:1 port of
// test/legacy/cell_row/mz_cell_row_render_semantics_test.dart (each
// MzCellRow is the one data row of a table with no header; its painted
// cells are columns with text; a row "with no column window" is a row
// whose cache extent covers every column). As a viewport's children in
// its cache area are, the cells the row lays out but does not show are
// hidden nodes. Not ported here: the cell hints and states
// (MzCellRowSemantics.cellHint, MzCellSemantics: "asks no cell again", "a
// rebuild asks every cell again", the hint half of "cells without
// semantics indexes"), stage 2's (cell states), so a cell of the last
// case is found by its role; "a cell that turns into its editor" (stages
// 3 and 4).

const _count = 40;

/// [_count] columns of 100 pixels: column 0 pinned leading, column 3
/// scrolled-past.
List<MzColumnNode> _columns({MzColumnCellBuilder? builder}) => [
  for (var i = 0; i < _count; i++)
    MzColumn(
      id: 'c$i',
      width: const MzColumnWidth.fixed(100),
      pin: i == 0
          ? MzColumnPin.leading
          : i == 3
          ? MzColumnPin.leadingWhenScrolledPast
          : MzColumnPin.none,
      text: builder == null ? (_) => 'c$i' : null,
      cellBuilder: builder,
    ),
];

/// [table] at the top left of the app, [width] wide.
Widget _app(Widget table, {double width = 500, double height = 40}) =>
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: table),
        ),
      ),
    );

/// A one-row table over [columns] with no header, its rows 40 high; a
/// cache extent of [cacheExtent] (every column by default).
Widget _row(
  List<MzColumnNode> columns, {
  ScrollController? controller,
  ScrollController? leadingArea,
  MzTablePinning? pinning,
  double cacheExtent = 10000,
  TextDirection direction = TextDirection.ltr,
}) => Directionality(
  textDirection: direction,
  child: MzTable(
    delegate: const MzTableBuilderDelegate(rowCount: 1),
    header: null,
    itemExtent: 40,
    columns: columns,
    pinning: pinning,
    horizontalDetails: controller == null
        ? null
        : ScrollableDetails.horizontal(controller: controller),
    leadingAreaDetails: leadingArea == null
        ? null
        : ScrollableDetails.horizontal(controller: leadingArea),
    performance: MzTablePerformance(columnCacheExtent: cacheExtent),
  ),
);

Future<ScrollController> _pumpRow(
  WidgetTester tester, {
  TextDirection direction = TextDirection.ltr,
}) async {
  final controller = _scrollController();
  await tester.pumpWidget(
    _app(_row(_columns(), controller: controller, direction: direction)),
  );
  return controller;
}

SemanticsNode _cell(int column) =>
    find.semantics.byLabel('c$column').evaluate().single;

/// The rect of [node] in the root node's coordinates, in logical pixels.
Rect _globalRect(WidgetTester tester, SemanticsNode node) {
  var rect = node.rect;
  for (SemanticsNode? at = node; at != null; at = at.parent) {
    if (at.transform case final transform?) {
      rect = MatrixUtils.transformRect(transform, rect);
    }
  }
  final ratio = tester.view.devicePixelRatio;
  return Rect.fromLTRB(
    rect.left / ratio,
    rect.top / ratio,
    rect.right / ratio,
    rect.bottom / ratio,
  );
}

/// The columns whose cell is hidden from screen readers.
List<int> _hidden() => [
  for (var c = 0; c < _count; c++)
    if (_cell(c).flagsCollection.isHidden) c,
];

List<String> _hiddenOf(List<String> labels) => [
  for (final label in labels)
    if (find.semantics
        .byLabel(label)
        .evaluate()
        .single
        .flagsCollection
        .isHidden)
      label,
];

class _Described extends LeafRenderObjectWidget {
  const _Described({required this.label, required this.onDescribe});

  final String label;

  final ValueChanged<String> onDescribe;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderDescribed(label, onDescribe);
}

class _RenderDescribed extends RenderProxyBox {
  _RenderDescribed(this.label, this.onDescribe);

  final String label;

  final ValueChanged<String> onDescribe;

  @override
  void performLayout() => size = constraints.constrain(const Size(100, 40));

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    onDescribe(label);
    config
      ..isSemanticBoundary = true
      ..label = label
      ..textDirection = TextDirection.ltr;
  }
}

/// A scroll controller disposed when the test ends.
ScrollController _scrollController() {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  return controller;
}

// ---- cellState (render_mz_table_row_semantics_cell_state_test.dart) ----
// The cell states a data row reports to screen readers: a cell the range
// holds is selected, the cells of a disabled row (MzRowStyle.enabled
// false) are disabled, painted and widget cells alike. Ported from the
// legacy cell_row/mz_cell_row_render_state and
// _render_semantics_cells tests: the states come from the table (the
// range, the row style), as a DataTable's cells take theirs from their
// row; the per-cell MzCellRowCells / MzCellSemantics values are gone
// (D6, FL-12), and a cell's spoken words are MzColumn.semanticsText.

/// The flags of the one semantics node labelled [label].
SemanticsFlags _flags(String label) =>
    find.semantics.byLabel(label).evaluate().single.flagsCollection;

/// The flags of the cell node around the widget cell [text].
SemanticsFlags _widgetCell(WidgetTester tester, String text) =>
    tester.getSemantics(find.text(text)).parent!.flagsCollection;

Widget _table(
  MzTableController controller, {
  MzRowStyle? Function(int index)? row,
}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
      height: 200,
      child: MzTable.builder(
        rowCount: 3,
        rowKey: (i) => i,
        indexOfRowKey: (key) => key as int,
        itemExtent: 40,
        controller: controller,
        navigation: const MzTableNavigation.cells(),
        style: row == null ? null : MzTableStyle(row: row),
        selection: const MzTableSelection.cells(),
        columns: [
          for (final id in ['a', 'b'])
            MzColumn(
              id: id,
              width: const MzColumnWidth.fixed(100),
              text: (i) => '$id$i',
            ),
          MzColumn(
            id: 'w',
            width: const MzColumnWidth.fixed(100),
            cellBuilder: (context, cell) => Text('w${cell.row}'),
          ),
        ],
      ),
    ),
  ),
);

// ---- rebuildCost (render_mz_table_row_semantics_rebuild_cost_test.dart) ----
// A parent rebuild with a screen reader on costs what it costs without
// one (M10-3): a column's spoken words (`MzColumn.semanticsText`) are read
// again in the row's update and compared with the ones its node says, as
// `RenderParagraph.text` marks its semantics only when the text differs,
// so equal words lay out and paint no row; other words update the row's
// semantics alone.

// ---- release (render_mz_table_row_semantics_release_test.dart) ----
// A row lets go of the semantics nodes it keeps for its cells when it
// goes.
//
// The port of the first case of
// test/legacy/cell_row/mz_cell_row_render_test.dart (the data row of a
// one-row table with a widget cell). Its other cases (a row is a mouse
// target only when it follows the mouse: hover looks, enter and exit
// callbacks, cursor, cell hover) wait for hover, stage 2.

// ---- widgetCellLabel (render_mz_table_row_widget_cell_label_test.dart) ----
// A widget cell (MzColumn.cellBuilder) of a tappable row is a tap target
// of its own in the semantics tree: it carries a label, the column's
// semanticsText when it has one, else the text of the widget inside.
// Ported from the legacy cell_row/mz_cell_row_render_widget_cell_label
// test: the assertions kept, the setup the index API (the drag grip of
// the second case is a plain icon: the row drag handle is row reorder's).

Widget _widgetCellLabelTable({
  String? Function(BuildContext context, int row)? semanticsText,
  bool grip = false,
  MzTableGestures? gestures,
}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
      height: 300,
      child: MzTable.builder(
        rowCount: 3,
        rowKey: (i) => i,
        columns: [
          MzColumn(
            id: 'rating',
            title: 'Rating',
            width: const MzColumnWidth.fixed(120),
            semanticsText: semanticsText,
            cellBuilder: (context, cell) => grip
                ? const Icon(Icons.drag_indicator)
                : Row(
                    children: [
                      for (var i = 0; i <= cell.row; i++)
                        const Icon(Icons.star, size: 12),
                      Flexible(
                        child: Text('${cell.row + 1} stars', maxLines: 1),
                      ),
                    ],
                  ),
          ),
          MzColumn(
            id: 'id',
            title: 'Id',
            width: const MzColumnWidth.fixed(100),
            text: (i) => '$i',
          ),
        ],
        gestures: gestures ?? MzTableGestures(onRowTap: (_) => .forwarded),
      ),
    ),
  ),
);

/// The cell nodes (tappable) whose rect holds the rating column's cells.
List<SemanticsData> _ratingCells(WidgetTester tester) {
  final found = <SemanticsData>[];
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.hasAction(SemanticsAction.tap) && !node.isMergedIntoParent) {
      final rect = node.rect;
      if (rect.width == 120) found.add(data);
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  for (final view in tester.binding.renderViews) {
    visit(view.owner!.semanticsOwner!.rootSemanticsNode!);
  }
  return found;
}

void main() {
  group('cell', () {
    testWidgets('a sideways scroll moves the painted cell nodes', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final controller = await _pumpRow(tester);
      for (var f = 1; f <= 10; f++) {
        controller.jumpTo(f * 37.0);
        await tester.pump();
      }
      // The cells still follow the scroll.
      final before = _cell(13).rect;
      controller.jumpTo(controller.offset + 10);
      await tester.pump();
      expect(_cell(13).rect, before.shift(const Offset(-10, 0)));
      semantics.dispose();
    });

    testWidgets('a sideways scroll describes no mounted cell again, and '
        'their nodes follow it', (tester) async {
      final semantics = tester.ensureSemantics();
      final controller = _scrollController();
      final described = <String>[];
      await tester.pumpWidget(
        _app(
          _row(
            _columns(
              builder: (context, vicinity) => _Described(
                label: vicinity.column as String,
                onDescribe: described.add,
              ),
            ),
            controller: controller,
          ),
        ),
      );
      // Every cell is mounted (the cache extent covers every column).
      expect(described.toSet(), {for (var c = 0; c < _count; c++) 'c$c'});
      described.clear();
      final before = _globalRect(tester, _cell(4));
      for (var f = 1; f <= 10; f++) {
        controller.jumpTo(f * 10.0);
        await tester.pump();
      }
      // Before: each frame described every mounted cell again (rows x
      // cells per frame of a table).
      expect(described, isEmpty);
      // The cell's node moved with the scroll, 100 logical pixels.
      expect(
        _globalRect(tester, _cell(4)),
        before.shift(const Offset(-100, 0)),
      );
      semantics.dispose();
    });

    for (final direction in TextDirection.values) {
      testWidgets('cells that do not show are hidden (${direction.name})', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final controller = await _pumpRow(tester, direction: direction);
        // Columns 0 to 4 fill the row.
        expect(_hidden(), [for (var c = 5; c < _count; c++) c]);
        // Scrolled ten columns: the pinned column and the stuck scrolled-past
        // one show, then columns 12 to 14; column 11 is under the
        // scrolled-past one.
        controller.jumpTo(1000);
        await tester.pump();
        final shown = {0, 3, 12, 13, 14};
        expect(_hidden(), [
          for (var c = 0; c < _count; c++)
            if (!shown.contains(c)) c,
        ]);
        // Half of column 15 scrolls in.
        controller.jumpTo(1050);
        await tester.pump();
        expect(_hidden(), isNot(contains(15)));
        semantics.dispose();
      });
    }

    testWidgets('scroll area cells scrolled out of their region are hidden', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      // Columns f0 to f5 share a 300 pixel scroll area; b0 and b1 are the
      // body.
      final area = _scrollController();
      await tester.pumpWidget(
        _app(
          _row(
            [
              for (var i = 0; i < 6; i++)
                MzColumn(
                  id: 'f$i',
                  width: const MzColumnWidth.fixed(100),
                  pin: MzColumnPin.leadingScrollArea,
                  text: (_) => 'f$i',
                ),
              for (var i = 0; i < 2; i++)
                MzColumn(
                  id: 'b$i',
                  width: const MzColumnWidth.fixed(100),
                  text: (_) => 'b$i',
                ),
            ],
            leadingArea: area,
            pinning: const MzTablePinning(
              leadingExtent: MzPinExtent.pixels(300),
            ),
          ),
        ),
      );
      const labels = ['f0', 'f1', 'f2', 'f3', 'f4', 'f5', 'b0', 'b1'];
      expect(_hiddenOf(labels), ['f3', 'f4', 'f5']);
      area.jumpTo(200);
      await tester.pump();
      expect(_hiddenOf(labels), ['f0', 'f1', 'f5']);
      semantics.dispose();
    });

    testWidgets('a table row tells screen readers when its scroll area '
        'scrolls', (tester) async {
      final semantics = tester.ensureSemantics();
      // f0 to f3 share a 150 pixel scroll area; every cell is painted, so
      // the row has no child to carry the news.
      final area = _scrollController();
      await tester.pumpWidget(
        _app(
          width: 400,
          height: 200,
          MzTable(
            delegate: const MzTableBuilderDelegate(rowCount: 1),
            columns: [
              for (var i = 0; i < 4; i++)
                MzColumn(
                  id: 'f$i',
                  width: const MzColumnWidth.fixed(100),
                  pin: MzColumnPin.leadingScrollArea,
                  text: (_) => 'r f$i',
                ),
              MzColumn(
                id: 'b',
                width: const MzColumnWidth.fixed(100),
                text: (_) => 'r b',
              ),
            ],
            leadingAreaDetails: ScrollableDetails.horizontal(controller: area),
            pinning: const MzTablePinning(
              leadingExtent: MzPinExtent.pixels(150),
            ),
          ),
        ),
      );
      // The cells, not the header's.
      const labels = ['r f0', 'r f1', 'r f2', 'r f3'];
      expect(_hiddenOf(labels), ['r f2', 'r f3']);
      area.jumpTo(100);
      await tester.pump();
      expect(_hiddenOf(labels), ['r f0', 'r f3']);
      area.jumpTo(250);
      await tester.pump();
      expect(_hiddenOf(labels), ['r f0', 'r f1']);
      area.jumpTo(0);
      await tester.pump();
      expect(_hiddenOf(labels), ['r f2', 'r f3']);
      semantics.dispose();
    });

    // A row in the cache area, above or below the view, is hidden from
    // screen readers, and so are its cells, as a list's children there are.
    // A row in the cache area, above or below the view, is hidden from
    // screen readers, and so are its cells, a group row's label included,
    // as a list's children there are. (The legacy grouped run pumped the
    // same ungrouped table; here it has a group row before each half.)
    for (final grouped in [false, true]) {
      testWidgets('cells of rows out of view are hidden (grouped $grouped)', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final vertical = _scrollController();
        await tester.pumpWidget(
          _app(
            width: 300,
            height: 300,
            MzTableTheme.merge(
              data: const MzTableThemeData(
                dataRowHeight: 30,
                headerTheme: MzTableRowThemeData(height: 30),
              ),
              child: MzTable(
                // Grouped: "even" (group row 0, rows 1 to 30) and "odd"
                // (group row 31, rows 32 to 61).
                delegate: grouped
                    ? MzTableBuilderDelegate(
                        rowCount: 62,
                        rowKindAt: (i) => i == 0 || i == 31
                            ? const MzTableRowKind.group(level: 0)
                            : MzTableRowKind.row,
                        groupRowOf: (i) => i == 0 || i == 31
                            ? null
                            : i < 31
                            ? 0
                            : 31,
                        groupAt: (i) => i == 0 || i == 31
                            ? MzTableGroup(
                                key: i,
                                columnId: 'g',
                                value: i == 0 ? 'even' : 'odd',
                                depth: 0,
                                count: 30,
                                collapsed: false,
                              )
                            : null,
                      )
                    : const MzTableBuilderDelegate(rowCount: 60),
                grouping: grouped ? const MzTableGrouping() : null,
                verticalDetails: ScrollableDetails.vertical(
                  controller: vertical,
                ),
                columns: [
                  MzColumn(
                    id: 'n',
                    width: const MzColumnWidth.fixed(100),
                    text: (row) => 'n$row',
                  ),
                  MzColumn(
                    id: 'g',
                    width: const MzColumnWidth.fixed(100),
                    text: (row) => row < 30 ? 'even' : 'odd',
                  ),
                ],
              ),
            ),
          ),
        );
        final view = tester.getRect(find.byType(MzTable));
        for (final offset in [0.0, 500.0, 800.0]) {
          vertical.jumpTo(offset);
          await tester.pump();
          final shown = <String>[];
          void visit(SemanticsNode node, Matrix4 transform) {
            final to = node.transform == null
                ? transform
                : transform.multiplied(node.transform!);
            final rect = MatrixUtils.transformRect(to, node.rect);
            final ratio = tester.view.devicePixelRatio;
            final logical = Rect.fromLTRB(
              rect.left / ratio,
              rect.top / ratio,
              rect.right / ratio,
              rect.bottom / ratio,
            );
            if (node.label.isNotEmpty &&
                !node.flagsCollection.isHidden &&
                !logical.overlaps(view)) {
              shown.add(node.label);
            }
            node.visitChildren((child) {
              visit(child, to);
              return true;
            });
          }

          visit(
            tester
                .renderObject(find.byType(MzTable))
                .owner!
                .semanticsOwner!
                .rootSemanticsNode!,
            Matrix4.identity(),
          );
          expect(shown, isEmpty, reason: 'at $offset');
        }
        semantics.dispose();
      });
    }

    for (final direction in TextDirection.values) {
      testWidgets('a cell partly out of its region reads as the part that '
          'shows (${direction.name})', (tester) async {
        final semantics = tester.ensureSemantics();
        final area = _scrollController();
        final controller = _scrollController();
        await tester.pumpWidget(
          _app(
            width: 400,
            _row(
              [
                for (var i = 0; i < 4; i++)
                  MzColumn(
                    id: 'f$i',
                    width: const MzColumnWidth.fixed(100),
                    pin: MzColumnPin.leadingScrollArea,
                    text: (_) => 'f$i',
                  ),
                for (var i = 0; i < 6; i++)
                  MzColumn(
                    id: 'b$i',
                    width: const MzColumnWidth.fixed(100),
                    text: i == 1 ? null : (_) => 'b$i',
                    cellBuilder: i == 1
                        ? (_, vicinity) => Semantics(
                            container: true,
                            label: 'in ${vicinity.column}',
                            child: const SizedBox.expand(),
                          )
                        : null,
                  ),
              ],
              controller: controller,
              leadingArea: area,
              pinning: const MzTablePinning(
                leadingExtent: MzPinExtent.pixels(150),
              ),
              direction: direction,
            ),
          ),
        );
        final rtl = direction == TextDirection.rtl;
        Rect span(double start, double end) => rtl
            ? Rect.fromLTRB(400 - end, 0, 400 - start, 40)
            : Rect.fromLTRB(start, 0, end, 40);
        Rect rect(String label) => _globalRect(
          tester,
          find.semantics.byLabel(label).evaluate().single,
        );

        area.jumpTo(50);
        controller.jumpTo(170);
        await tester.pump();
        expect(rect('f0'), span(0, 50));
        expect(rect('f1'), span(50, 150));
        expect(rect('f2'), span(150, 250));
        expect(rect('in b1'), span(150, 180));
        expect(rect('b2'), span(180, 280));
        expect(rect('b4'), span(380, 400));
        expect(rect('b5'), span(480, 580));

        // The last bit in view is the rounding of its edges: it reads hidden,
        // as wide as it is, never as a rect of no width.
        controller.jumpTo(100 - 1e-9);
        await tester.pump();
        final node = find.semantics.byLabel('b0').evaluate().single;
        expect(node.flagsCollection.isHidden, isTrue);
        expect(rect('b0').width, closeTo(100, 1e-6));
        semantics.dispose();
      });
    }

    for (final direction in TextDirection.values) {
      testWidgets('built cells keep their nodes when cells before them have '
          'none (${direction.name})', (tester) async {
        final semantics = tester.ensureSemantics();
        const widths = <double>[48, 84, 180, 130, 295, 120, 120, 90, 80, 120];
        const scrollAreaEnd = 48.0 + 84 + 180;
        final controller = _scrollController();
        await tester.pumpWidget(
          _app(
            width: 650,
            height: 300,
            Directionality(
              textDirection: direction,
              child: MzTable(
                delegate: const MzTableBuilderDelegate(rowCount: 2),
                // Widget labels, as the legacy header's.
                header: MzTableHeader(
                  cellBuilder: (_, column) => Text(column.label),
                ),
                horizontalDetails: ScrollableDetails.horizontal(
                  controller: controller,
                ),
                columns: [
                  for (var i = 0; i < widths.length; i++)
                    MzColumn(
                      id: 'c$i',
                      title: 'Col $i',
                      width: MzColumnWidth.fixed(widths[i]),
                      pin: i < 3 ? MzColumnPin.leading : MzColumnPin.none,
                      cellBuilder: (context, vicinity) =>
                          Text('r${vicinity.row + 1} c$i'),
                    ),
                ],
              ),
            ),
          ),
        );
        controller.jumpTo(controller.position.maxScrollExtent);
        await tester.pumpAndSettle();

        var checked = 0;
        for (var i = 0; i < widths.length; i++) {
          for (final text in ['Col $i', 'r1 c$i']) {
            final shown = find.text(text);
            if (shown.evaluate().isEmpty) continue;
            final at = tester.getRect(shown);
            if (i >= 3 &&
                (direction == TextDirection.ltr
                    ? at.left < scrollAreaEnd
                    : at.right > 650 - scrollAreaEnd)) {
              continue;
            }
            final node = find.semantics.byLabel(text).evaluate().single;
            for (SemanticsNode? n = node; n != null; n = n.parent) {
              expect(
                n.flagsCollection.isHidden,
                isFalse,
                reason: '$text hidden',
              );
            }
            expect(
              _globalRect(tester, node.parent!).contains(at.center),
              isTrue,
              reason:
                  '$text at $at, its cell node at '
                  '${_globalRect(tester, node.parent!)}',
            );
            checked++;
          }
        }
        expect(checked, 12);
        semantics.dispose();
      });
    }

    testWidgets('cells of a region with no width are hidden', (tester) async {
      final semantics = tester.ensureSemantics();
      final area = _scrollController();
      final controller = _scrollController();
      await tester.pumpWidget(
        _app(
          width: 300,
          _row(
            [
              MzColumn(
                id: 'p',
                width: const MzColumnWidth.fixed(100),
                pin: MzColumnPin.leading,
                text: (_) => 'p',
              ),
              for (var i = 0; i < 2; i++)
                MzColumn(
                  id: 'f$i',
                  width: const MzColumnWidth.fixed(100),
                  pin: MzColumnPin.leadingScrollArea,
                  text: (_) => 'f$i',
                ),
              for (var i = 0; i < 2; i++)
                MzColumn(
                  id: 'b$i',
                  width: const MzColumnWidth.fixed(100),
                  text: (_) => 'b$i',
                ),
              MzColumn(
                id: 't',
                width: const MzColumnWidth.fixed(200),
                pin: MzColumnPin.trailing,
                text: (_) => 't',
              ),
            ],
            controller: controller,
            leadingArea: area,
            pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(0)),
          ),
        ),
      );
      if (area.hasClients) area.jumpTo(50);
      if (controller.hasClients) controller.jumpTo(50);
      await tester.pump();
      expect(_hiddenOf(['p', 'f0', 'f1', 'b0', 'b1', 't']), [
        'f0',
        'f1',
        'b0',
        'b1',
      ]);
      semantics.dispose();
    });

    for (final direction in TextDirection.values) {
      testWidgets('built cells keep their own nodes (${direction.name})', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final two = ValueNotifier(true);
        addTearDown(two.dispose);
        await tester.pumpWidget(
          _app(
            _row(
              [
                for (var i = 0; i < 5; i++)
                  MzColumn(
                    id: 'c$i',
                    width: const MzColumnWidth.fixed(100),
                    cellBuilder: (context, vicinity) =>
                        switch (vicinity.column) {
                          'c0' => const SizedBox.shrink(),
                          'c2' => ValueListenableBuilder<bool>(
                            valueListenable: two,
                            builder: (context, two, _) => Row(
                              children: [
                                const Expanded(child: Text('c2 a')),
                                if (two) const Expanded(child: Text('c2 b')),
                              ],
                            ),
                          ),
                          _ => Text('${vicinity.column}'),
                        },
                  ),
              ],
              controller: _scrollController(),
              direction: direction,
            ),
          ),
        );
        for (final label in ['c1', 'c2 a', 'c2 b', 'c3', 'c4']) {
          final node = find.semantics.byLabel(label).evaluate().single;
          final cell = node.parent!;
          expect(cell.role, SemanticsRole.cell, reason: label);
          final text = tester.getRect(find.text(label));
          expect(
            _globalRect(tester, cell).contains(text.center),
            isTrue,
            reason: '$label at $text, its cell node at ${cell.rect}',
          );
        }
        final c2 = find.semantics.byLabel('c2 a').evaluate().single.parent!;
        expect(c2.childrenCount, 2);
        two.value = false;
        await tester.pump();
        expect(find.semantics.byLabel('c2 b'), findsNothing);
        final after = find.semantics.byLabel('c2 a').evaluate().single.parent!;
        expect(after, same(c2));
        expect(after.childrenCount, 1);
        expect(after.role, SemanticsRole.cell);
        semantics.dispose();
      });
    }

    for (final painted in [true, false]) {
      testWidgets(
        'a cell without width adds no node (${painted ? 'painted' : 'built'})',
        (tester) async {
          final semantics = tester.ensureSemantics();
          MzColumn column(String id, MzColumnWidth width) => MzColumn(
            id: id,
            width: width,
            text: painted ? (_) => id : null,
            cellBuilder: painted ? null : (_, vicinity) => Text(id),
          );
          await tester.pumpWidget(
            _app(
              width: 200,
              _row([
                column('a', const MzColumnWidth.fixed(150)),
                column('b', const MzColumnWidth.fixed(100)),
                column('flex', const MzColumnWidth.flex()),
              ]),
            ),
          );
          expect(tester.takeException(), isNull);
          final labels = <String>[];
          bool visit(SemanticsNode node) {
            labels.add(node.label);
            node.visitChildren(visit);
            return true;
          }

          visit(
            tester
                .renderObject(dataRow(0))
                .owner!
                .semanticsOwner!
                .rootSemanticsNode!,
          );
          expect(labels, containsAll(['a', 'b']));
          expect(labels, isNot(contains('flex')));
          semantics.dispose();
        },
      );
    }
  });
  group('cellState', () {
    late MzTableController controller;
    setUp(() => controller = MzTableController());
    tearDown(() => controller.dispose());

    testWidgets('the cells the range holds are selected, painted and widget '
        'cells alike', (tester) async {
      await withSemantics(tester, () async {
        await tester.pumpWidget(_table(controller));
        controller.range.setRange(const MzCellRange(1, 'b', 2, 'w'));
        await tester.pump();
        expect(_flags('b1').isSelected, Tristate.isTrue);
        expect(_flags('b2').isSelected, Tristate.isTrue);
        expect(_widgetCell(tester, 'w1').isSelected, Tristate.isTrue);
        expect(_flags('a1').isSelected, isNot(Tristate.isTrue));
        expect(_flags('b0').isSelected, isNot(Tristate.isTrue));
        expect(_widgetCell(tester, 'w0').isSelected, isNot(Tristate.isTrue));
        // A new range updates the cells.
        controller.range.setRange(const MzCellRange(0, 'a', 0, 'a'));
        await tester.pump();
        expect(_flags('a0').isSelected, Tristate.isTrue);
        expect(_flags('b1').isSelected, isNot(Tristate.isTrue));
        expect(_widgetCell(tester, 'w1').isSelected, isNot(Tristate.isTrue));
        controller.range.clear();
        await tester.pump();
        expect(_flags('a0').isSelected, isNot(Tristate.isTrue));
      });
    });

    testWidgets('the cells of a disabled row are disabled', (tester) async {
      await withSemantics(tester, () async {
        await tester.pumpWidget(
          _table(
            controller,
            row: (index) =>
                index == 1 ? const MzRowStyle(enabled: false) : null,
          ),
        );
        expect(_flags('a1').isEnabled, Tristate.isFalse);
        expect(_flags('b1').isEnabled, Tristate.isFalse);
        expect(_widgetCell(tester, 'w1').isEnabled, Tristate.isFalse);
        expect(_flags('a0').isEnabled, isNot(Tristate.isFalse));
        expect(_widgetCell(tester, 'w2').isEnabled, isNot(Tristate.isFalse));
        // The row enabled again: its cells are too.
        await tester.pumpWidget(_table(controller, row: (index) => null));
        expect(_flags('a1').isEnabled, isNot(Tristate.isFalse));
        expect(_widgetCell(tester, 'w1').isEnabled, isNot(Tristate.isFalse));
      });
    });
  });
  group('rebuildCost', () {
    for (final spoken in [false, true]) {
      testWidgets('a parent rebuild with semantics on and a spoken column: '
          '$spoken', (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => null,
        );
        final handle = tester.ensureSemantics();
        final columns = <MzColumnNode>[
          for (var c = 0; c < 10; c++)
            MzColumn(
              id: 'c$c',
              title: 'C$c',
              width: const MzColumnWidth.fixed(120),
              text: (r) => 'r$r c$c',
              semanticsText: spoken && c == 0 ? (context, r) => 'row $r' : null,
            ),
        ];
        final key = GlobalKey<HostState>();
        await pumpApp(
          tester,
          Host(
            key: key,
            builder: (context, h) => MzTable.builder(
              rowCount: 100000,
              rowKey: (i) => i,
              columns: columns,
              itemExtent: rowH,
            ),
          ),
          size: viewSize,
        );
        await tester.pumpAndSettle();
        final probe = await measureFrame(
          tester,
          () async => key.currentState!.update(),
          rows: tableRows,
        );
        handle.dispose();
        await unmount(tester);
        expect(probe.rowLayouts, 0, reason: '$probe');
        expect(probe.rowPaints, 0, reason: '$probe');
        expect(probe.layouts, lessThanOrEqualTo(3), reason: '$probe');
        expect(probe.paints, lessThanOrEqualTo(3), reason: '$probe');
      });
    }

    testWidgets('new spoken words reach the screen reader on a parent '
        'rebuild', (tester) async {
      await withSemantics(tester, () async {
        var word = 'old';
        late StateSetter rebuild;
        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 5,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'a$i',
                    semanticsText: (context, i) => '$word $i',
                  ),
                ],
              );
            },
          ),
        );
        expect(find.semantics.byLabel('old 1'), findsOneWidget);
        word = 'new';
        rebuild(() {});
        await tester.pump();
        expect(find.semantics.byLabel('new 1'), findsOneWidget);
        expect(find.semantics.byLabel('old 1'), findsNothing);
      });
    });
  });
  group('release', () {
    testWidgets('source semantic owners release cached cell nodes', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          home: MzTable.builder(
            rowCount: 1,
            itemExtent: 48,
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(120),
                cellBuilder: (context, vicinity) => const Text('cell'),
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      final renderer = renderRow(tester, dataRow(0));
      expect(renderer.debugCellSemanticsCount, greaterThan(0));
      await tester.pumpWidget(const SizedBox());
      expect(renderer.debugCellSemanticsCount, 0);
      semantics.dispose();
      expect(tester.takeException(), isNull);
    });
  });
  group('widgetCellLabel', () {
    testWidgets('a widget cell reads its widget text as its label', (
      tester,
    ) async {
      await withSemantics(tester, () async {
        await tester.pumpWidget(_widgetCellLabelTable());
        final cells = _ratingCells(tester);
        expect(cells, isNotEmpty);
        expect(cells.map((c) => c.label), contains(contains('2 stars')));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        // The text is the cell's: not read again in a node of its own.
        expect(find.bySemanticsLabel('2 stars'), findsOneWidget);
      });
    });

    testWidgets(
      'a widget cell reads its semanticsText in place of its widget',
      (tester) async {
        await withSemantics(tester, () async {
          await tester.pumpWidget(
            _widgetCellLabelTable(
              grip: true,
              semanticsText: (context, row) => 'Move row $row',
            ),
          );
          final cells = _ratingCells(tester);
          expect(cells.map((c) => c.label), contains('Move row 1'));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        });
      },
    );

    testWidgets("a screen reader's tap on a widget cell is the cell's tap", (
      tester,
    ) async {
      await withSemantics(tester, () async {
        final taps = <Object?>[];
        await tester.pumpWidget(
          _widgetCellLabelTable(
            gestures: MzTableGestures(
              onCellTap: (details) {
                taps.add(details.column);
                return .forwarded;
              },
            ),
          ),
        );
        tester.semantics.tap(find.semantics.byLabel('2 stars'));
        await tester.pump();
        expect(taps, ['rating']);
      });
    });

    testWidgets('a widget cell of a row with no taps reads its semanticsText '
        'and takes no tap', (tester) async {
      await withSemantics(tester, () async {
        await tester.pumpWidget(
          _widgetCellLabelTable(
            grip: true,
            semanticsText: (context, row) => 'Move row $row',
            gestures: const MzTableGestures(),
          ),
        );
        expect(find.bySemanticsLabel('Move row 1'), findsOneWidget);
        expect(_ratingCells(tester), isEmpty);
      });
    });

    testWidgets(
      'open editor omits outer cell focus and redundant Edit action',
      (tester) async {
        await withSemantics(tester, () async {
          final controller = MzTableController();
          addTearDown(controller.dispose);
          await tester.pumpWidget(
            MaterialApp(
              home: Material(
                child: SizedBox(
                  width: 400,
                  height: 200,
                  child: MzTable.builder(
                    rowCount: 1,
                    rowKey: (i) => i,
                    controller: controller,
                    navigation: const MzTableNavigation.cells(),
                    editing: MzTableEditing(onEdit: (_) {}),
                    columns: [
                      MzColumn(
                        id: 'name',
                        title: 'Name',
                        width: const MzColumnWidth.fixed(160),
                        text: (_) => 'Alice',
                        editor: (_, cell, draft) =>
                            MzCellTextEditor(cell: cell, draft: draft),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          final row = renderRow(tester, dataRow(0));
          SemanticsNode? firstCell() {
            SemanticsNode? out;
            row.debugSemantics?.visitChildren((child) {
              out = child;
              return false;
            });
            return out;
          }

          final before = firstCell()!.getSemanticsData();
          expect(before.customSemanticsActionIds, hasLength(1));
          // Performing the Edit semantics action opens the editor.
          final cellNode = firstCell()!;
          cellNode.owner!.performAction(
            cellNode.id,
            SemanticsAction.customAction,
            before.customSemanticsActionIds!.single,
          );
          await tester.pump();
          await tester.pump();
          expect(controller.cursor.value?.active, isTrue);

          // Open the cell editor: outer cell node must not claim isFocused
          // and must not advertise a redundant Edit action.
          final after = firstCell()!.getSemanticsData();
          expect(after.flagsCollection.isFocused, isNot(Tristate.isTrue));
          expect(after.customSemanticsActionIds ?? const <int>[], isEmpty);
        });
      },
    );

    testWidgets(
      'custom row cellSemantics customSemanticsActions are preserved',
      (tester) async {
        await withSemantics(tester, () async {
          const customAction = CustomSemanticsAction(label: 'Inspect');
          var fired = 0;
          await tester.pumpWidget(
            MaterialApp(
              home: Material(
                child: SizedBox(
                  width: 400,
                  height: 200,
                  child: MzTable(
                    delegate: MzTableBuilderDelegate(
                      rowCount: 1,
                      rowKindAt: (_) => MzTableRowKind.custom,
                      specialRowBuilder: (context, index, kind) =>
                          MzTableRow.cells(
                            plan: MzSliverTable.planOf(context),
                            cellText: (_) => 'Special',
                            cellSemantics: (_) => MzCellSemantics(
                              actions: {customAction: () => fired++},
                            ),
                          ),
                    ),
                    columns: const [
                      MzColumn(
                        id: 'name',
                        title: 'Name',
                        width: MzColumnWidth.fixed(160),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          final customRow = rowsOf(tester, role: MzTableRowRole.custom).single;
          SemanticsNode? node;
          customRow.debugSemantics?.visitChildren((child) {
            node = child;
            return false;
          });
          expect(node, isNotNull);
          expect(
            node!.getSemanticsData().customSemanticsActionIds,
            contains(CustomSemanticsAction.getIdentifier(customAction)),
          );
          node!.owner!.performAction(
            node!.id,
            SemanticsAction.customAction,
            CustomSemanticsAction.getIdentifier(customAction),
          );
          expect(fired, 1);
        });
      },
    );

    testWidgets(
      'cell disabled via MzColumn.enabledOf omits Editable hint and Edit '
      'custom semantics action',
      (tester) async {
        await withSemantics(tester, () async {
          var bEnabled = false;
          late StateSetter rebuild;
          final columns = <MzColumnNode>[
            MzColumn(
              id: 'a',
              title: 'A',
              width: const MzColumnWidth.fixed(120),
              text: (row) => 'a$row',
              editor: (_, cell, draft) =>
                  MzCellTextEditor(cell: cell, draft: draft),
            ),
            MzColumn(
              id: 'b',
              title: 'B',
              width: const MzColumnWidth.fixed(120),
              text: (row) => 'b$row',
              enabledOf: (row) => row != 0 || bEnabled,
              editor: (_, cell, draft) =>
                  MzCellTextEditor(cell: cell, draft: draft),
            ),
          ];

          await tester.pumpWidget(
            MaterialApp(
              home: Material(
                child: SizedBox(
                  width: 400,
                  height: 200,
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      rebuild = setState;
                      return MzTable.builder(
                        rowCount: 2,
                        rowKey: (row) => row,
                        itemExtent: 40,
                        navigation: const MzTableNavigation.cells(),
                        editing: MzTableEditing(onEdit: (_) {}),
                        columns: columns,
                      );
                    },
                  ),
                ),
              ),
            ),
          );

          SemanticsData cellData(String label) => find.semantics
              .byLabel(label)
              .evaluate()
              .single
              .getSemanticsData();

          // Enabled sibling (0, 'a') and row 1 (1, 'b') expose editable + Edit.
          final a0 = cellData('a0');
          expect(a0.flagsCollection.isEnabled, isNot(Tristate.isFalse));
          expect(a0.hint, contains('editable'));
          expect(a0.customSemanticsActionIds, hasLength(1));

          final b1 = cellData('b1');
          expect(b1.flagsCollection.isEnabled, isNot(Tristate.isFalse));
          expect(b1.hint, contains('editable'));
          expect(b1.customSemanticsActionIds, hasLength(1));

          // Disabled cell (0, 'b') must be disabled with NO editable hint and
          // NO dead Edit custom semantics action.
          final b0Disabled = cellData('b0');
          expect(b0Disabled.flagsCollection.isEnabled, Tristate.isFalse);
          expect(b0Disabled.hint, isNot(contains('editable')));
          expect(b0Disabled.customSemanticsActionIds ?? const <int>[], isEmpty);

          // Enabling (0, 'b') live restores editable hint and Edit action.
          rebuild(() => bEnabled = true);
          await tester.pump();
          final b0Enabled = cellData('b0');
          expect(b0Enabled.flagsCollection.isEnabled, isNot(Tristate.isFalse));
          expect(b0Enabled.hint, contains('editable'));
          expect(b0Enabled.customSemanticsActionIds, hasLength(1));

          // Disabling again removes them cleanly.
          rebuild(() => bEnabled = false);
          await tester.pump();
          final b0DisabledAgain = cellData('b0');
          expect(b0DisabledAgain.flagsCollection.isEnabled, Tristate.isFalse);
          expect(b0DisabledAgain.hint, isNot(contains('editable')));
          expect(
            b0DisabledAgain.customSemanticsActionIds ?? const <int>[],
            isEmpty,
          );
        });
      },
    );
  });
}
