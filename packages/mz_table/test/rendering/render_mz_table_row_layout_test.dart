// Consolidated tests for rendering/render_mz_table_row_layout_test.dart.

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/perf_harness.dart';
import '../support/row_counters.dart';
import '../support/table_harness.dart';

// ---- layout (render_mz_table_row_layout_test.dart) ----
// ignore_for_file: cascade_invocations
// A row's cells: their widths (fixed, flex, fraction, span, a width type
// switched at run time), the pinned regions at the edges and the body
// between them at the sideways offset, left to right and right to left,
// hit tests through the offset, scrolled-past pins, the row's height
// (auto and forced), its cells' semantics order, its decoration scope and
// columns replaced or moved under their ids.
//
// The 1:1 port of test/legacy/cell_row/mz_cell_row_test.dart: each
// MzCellRow is a table's data row (a table with no header, 40 high rows,
// its sideways ScrollController the row's). Rewritten to the contract:
// the row's own Scrollable is the table's horizontal position (D9), so
// "Scrollable.of reachable from cell content" finds the table's, and the
// right-to-left axis direction is the position's; MzCellSlot's semantics
// index is the order of the row's cell nodes (cell semantics are the
// row's own nodes, §2.17); a sizer's width is the app's resizable width
// (§2.3); a row with no rowHeight is a table without an itemExtent whose
// theme row height is 0; "a move of equal columns does not build the
// row" counts the list's row builds, and the moved cell keeps its element
// and builds again (the app owns the columns: a move is a new list, a new
// plan, and widget cells build again, §2.3). Not ported here:
// indexCells: false (the MzCellRowSemantics settings are gone, D6), the
// row's semantics label
// (the table's row semantics, core), the row-level cellBuilder override
// (cells come from the columns, §2.2) and onHeightChanged (no row metrics
// callback: a row's height is its layout's, read by the list).

const double _kCellH = 40;

Widget _cell(String text, {Color color = Colors.blue}) {
  // Keyed by text so the test can find the cell's actual rendered
  // bounds (not just the centered Text widget's bounds, which only
  // reflect the glyph extent).
  return Container(
    key: ValueKey('cell:$text'),
    color: color,
    alignment: Alignment.center,
    child: Text(text, textDirection: TextDirection.ltr),
  );
}

Finder _cellFinder(String text) => find.byKey(ValueKey('cell:$text'));

/// A column of [width] whose cell is [_cell].
MzColumn _col(
  String id, {
  MzColumnWidth width = const MzColumnWidth.fixed(100),
  MzColumnPin pin = MzColumnPin.none,
  Color color = Colors.blue,
  Widget Function(Widget cell)? wrap,
}) => MzColumn(
  id: id,
  width: width,
  pin: pin,
  cellBuilder: (_, _) => wrap?.call(_cell(id, color: color)) ?? _cell(id),
);

/// A table of [rowCount] rows over [columns], [width] wide and centered,
/// as the legacy harness centered its row.
Widget _harness(
  List<MzColumnNode> columns, {
  double width = 600,
  TextDirection direction = TextDirection.ltr,
  ScrollController? controller,
  double? itemExtent = _kCellH,
  double? height,
  int rowCount = 1,
  MzTableStyle? style,
  double dataRowHeight = 30,
}) => MaterialApp(
  home: Directionality(
    textDirection: direction,
    child: Center(
      child: SizedBox(
        width: width,
        height: height ?? 200,
        child: MzTableTheme.merge(
          data: MzTableThemeData(dataRowHeight: dataRowHeight),
          child: MzTable(
            // The same rows across builds: an app rebuild changes no data.
            delegate: rowCount == 1 ? _oneRow : _twoRows,
            header: null,
            itemExtent: itemExtent,
            columns: columns,
            style: style,
            horizontalDetails: controller == null
                ? null
                : ScrollableDetails.horizontal(controller: controller),
          ),
        ),
      ),
    ),
  ),
);

const _oneRow = MzTableBuilderDelegate(rowCount: 1);
const _twoRows = MzTableBuilderDelegate(rowCount: 2);

/// A scroll controller disposed when the test ends.
ScrollController _scrollController() {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  return controller;
}

// ---- flex (render_mz_table_row_flex_test.dart) ----
// A row whose cells fill it does not scroll, even when its widths sum to
// a hair over its width; a bare row's flex slots end on whole logical
// pixels and freeze at their bounds whatever their order.
//
// The 1:1 port of test/legacy/cell_row/mz_cell_row_render_flex_test.dart
// (the data row of a one-row table; its sideways position is the table's,
// read through the app's controller).

Future<ScrollController> _pump(
  WidgetTester tester,
  double width,
  List<MzColumnNode> columns,
) async {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          height: 200,
          child: MzTable.builder(
            rowCount: 1,
            columns: columns,
            horizontalDetails: ScrollableDetails.horizontal(
              controller: controller,
            ),
          ),
        ),
      ),
    ),
  );
  return controller;
}

Widget _flexCell(BuildContext context, MzTableVicinity vicinity) =>
    SizedBox.expand(key: ValueKey('cell ${vicinity.column}'));

List<MzColumnNode> _slots(List<(Object, MzColumnWidth)> cells) => [
  for (final (id, width) in cells)
    MzColumn(id: id, width: width, cellBuilder: _flexCell),
];

double _width(WidgetTester tester, Object id) =>
    tester.getSize(find.byKey(ValueKey('cell $id'))).width;

double _end(WidgetTester tester, Object id) =>
    tester.getTopRight(find.byKey(ValueKey('cell $id'))).dx;

// ---- region (render_mz_table_row_region_test.dart) ----
// A row keeps a laid-out cell across a new column solution only while it
// shows in the same region: an inner pin the budget released into the body and
// takes back at a wider view (same column, same width) moves its cell to
// the pin, also while the body is scrolled.

final _columns = [
  for (var c = 0; c < 10; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(100),
      pin: c >= 8 ? MzColumnPin.trailing : MzColumnPin.none,
      text: (r) => 'r$r c$c',
    ),
];

// ---- firstSidewaysCost ----
// The first sideways frame after rows mount, or after a vertical jump
// mounted new ones: a row lays out and reads only the columns the scroll
// brings into its window, and the rows the scroll moves are repainted,
// not rebuilt.
//
// The port of test/legacy/cell_row/mz_cell_row_first_sideways_perf_test.dart
// (rows by index; the sideways scroll is the app's controller in place of
// MzCellRowSync; text layouts are the table's text cache misses). Rewritten
// to D8 (the stage-1 Chrome bench, brief 2026-11-24): body chunk layers
// are not ported, so a row records its whole body when it repaints: the
// chunk-recording budgets have no subject, and the paint budgets are one
// repaint per row the scroll moves (the legacy moved layers: one row
// recording and 16 paints after a jump).

int _mountedRows() => find.byType(RawMzTableRow).evaluate().length;

// ---- jumpCost (render_mz_table_row_jump_cost_test.dart) ----
// A jump frame lays out the rows it paints and the rows of the cache area
// beyond the view (as any sliver list's cache extent does), and lays text
// out for the cells of the rows it lays out. Budget: text layouts for the
// laid-out rows' cells; row layouts for the mounted rows only.
//
// The port of test/legacy/cell_row/mz_cell_row_render_layout_cache_rows_test.dart
// (rows by index; the text layouts are the table's text cache misses).
// Rewritten to the contract on one budget: the legacy rows laid a cache
// row's painted text out at its first paint; the new rows read and lay
// out their cells' text in layout, as RenderParagraph does (blueprint §1),
// so the text budget is the laid-out rows' cells, not the painted rows'.

// ---- marksCost (render_mz_table_row_marks_cost_test.dart) ----
// What moving the cursor and changing the cell selection cost the visible
// rows: counted row rebuilds, layouts and paints, text and cell builder
// calls. Each runs with painted and widget cells, with and without a cell
// style, with and without a held dataVersion (the delegate's
// rowRevision until contract A5 deleted it).
//
// Ported from the legacy test/legacy/core/mz_table_row_builder_state_cost_test.dart.
// Contract changes, each from its clause:
//  * Blueprint 2.2: the rows are indexes (`MzTableBuilderDelegate`); a cell
//    builder gets the cell's vicinity (legacy's column and row item).
//  * The cursor is the controller's `MzCellCursor` (legacy's
//    `cursor.focusCell` and `cursor.home`): the code puts it on a cell and
//    the table's focus node takes the keys.
//  * Blueprint 2.2: a delegate says its rows are the same through
//    `dataVersion` (a new builder delegate without one reads its rows
//    again, as `SliverChildBuilderDelegate.shouldRebuild`): the app that
//    selects a row builds the table with the same version.
//  * A widget cell whose look changes keeps its build: only its
//    `DefaultTextStyle` updates (`MzTableRowElement`), where legacy built
//    the cell again, so the cell builder runs for none (legacy: one per
//    restyled cell).
//  * A row is a render object widget the list updates in place, which
//    `debugOnRebuildDirtyWidget` does not count: a row selection rebuilds
//    no row as dirty in either form (legacy counted the flipped row's
//    rebuild with rows reused by revision); the paint pins the flipped
//    row alone.
//  * A cell's own states (selected in a range, focused) reach its text
//    style: painted text is laid out again at paint in it (as
//    `RenderParagraph.paint` lays its text out), a widget cell's text
//    style updates alone, the row neither building nor laying out.

const _rows = 200;
const _marksCostColumns = 20;
const _selectedText = Color(0xffff0000);

MzCellStyle? _look(MzColumn column) => _selectedLook;

const _selectedLook = MzCellStyle(
  textStyle: WidgetStateProperty.fromMap({
    WidgetState.selected: TextStyle(color: _selectedText),
  }),
  background: WidgetStateProperty.fromMap({
    // The selected look has no fill of its own.
    WidgetState.selected: null,
    WidgetState.focused: Color(0xff00ff00),
  }),
);

void main() {
  group('layout', () {
    group('a row of cells', () {
      testWidgets('lays out fixed-width cells in slot order', (tester) async {
        await tester.pumpWidget(
          _harness([
            for (var i = 0; i < 4; i++)
              _col('c$i', width: const MzColumnWidth.fixed(80)),
          ]),
        );

        // Each cell rendered at its slot's pixel width.
        for (var i = 0; i < 4; i++) {
          final size = tester.getSize(_cellFinder('c$i'));
          expect(size.width, 80);
          expect(size.height, _kCellH);
        }

        // Cells laid out left-to-right starting at 0 relative to the
        // (centered) row.
        final c0 = tester.getTopLeft(_cellFinder('c0'));
        final c1 = tester.getTopLeft(_cellFinder('c1'));
        final c2 = tester.getTopLeft(_cellFinder('c2'));
        expect(c1.dx - c0.dx, 80);
        expect(c2.dx - c1.dx, 80);
      });

      testWidgets('pinned-leading + pinned-trailing layout boundaries', (
        tester,
      ) async {
        await tester.pumpWidget(
          _harness(width: 400, [
            _col(
              'L',
              pin: MzColumnPin.leading,
              width: const MzColumnWidth.fixed(60),
              color: Colors.black,
            ),
            for (var i = 0; i < 5; i++) _col('B$i'),
            _col(
              'T',
              pin: MzColumnPin.trailing,
              width: const MzColumnWidth.fixed(80),
              color: Colors.orange,
            ),
          ]),
        );

        // Row's leftmost render is the leading-pinned cell at x=0
        // (relative to the row).
        final rowOffset = tester.getTopLeft(dataRow(0));
        final leading = tester.getTopLeft(_cellFinder('L'));
        expect(leading.dx - rowOffset.dx, 0);

        // Trailing-pinned cell sits at row.right - 80.
        final trailing = tester.getTopRight(_cellFinder('T'));
        final rowRight = tester.getTopRight(dataRow(0));
        expect(rowRight.dx - trailing.dx, 0);

        // First body cell starts immediately after the leading pin.
        final firstBody = tester.getTopLeft(_cellFinder('B0'));
        expect(firstBody.dx - rowOffset.dx, 60);
      });

      testWidgets('jumpTo translates body cells but leaves pinned cells', (
        tester,
      ) async {
        final ctrl = _scrollController();
        await tester.pumpWidget(
          _harness(width: 400, controller: ctrl, [
            _col(
              'L',
              pin: MzColumnPin.leading,
              width: const MzColumnWidth.fixed(60),
              color: Colors.black,
            ),
            for (var i = 0; i < 10; i++) _col('B$i'),
            _col(
              'T',
              pin: MzColumnPin.trailing,
              width: const MzColumnWidth.fixed(80),
              color: Colors.orange,
            ),
          ]),
        );

        final beforeLeading = tester.getTopLeft(_cellFinder('L'));
        final beforeTrailing = tester.getTopRight(_cellFinder('T'));
        final beforeBody0 = tester.getTopLeft(_cellFinder('B0'));

        // maxScrollExtent = body content (10 × 100 = 1000) - body
        // viewport (400 - 60 - 80 = 260) = 740.
        expect(ctrl.position.maxScrollExtent, 740);

        ctrl.jumpTo(200);
        await tester.pump();

        final afterLeading = tester.getTopLeft(_cellFinder('L'));
        final afterTrailing = tester.getTopRight(_cellFinder('T'));
        final afterBody0 = tester.getTopLeft(_cellFinder('B0'));

        // Pinned cells haven't moved.
        expect(afterLeading.dx, beforeLeading.dx);
        expect(afterTrailing.dx, beforeTrailing.dx);

        // First body cell scrolled left by 200px.
        expect(afterBody0.dx - beforeBody0.dx, -200);

        // Row width unchanged.
        expect(tester.getSize(dataRow(0)).width, 400);
      });

      testWidgets('flex columns share remaining body space proportionally', (
        tester,
      ) async {
        await tester.pumpWidget(
          _harness([
            _col('fixed'),
            _col('flex1', width: const MzColumnWidth.flex()),
            _col('flex2', width: const MzColumnWidth.flex(flex: 2)),
          ]),
        );

        // 600 - 100 = 500 distributed 1:2 → 166.67 + 333.33.
        final flex1 = tester.getSize(_cellFinder('flex1'));
        final flex2 = tester.getSize(_cellFinder('flex2'));
        expect(flex1.width, closeTo(500 / 3, 0.5));
        expect(flex2.width, closeTo(2 * 500 / 3, 0.5));
      });

      testWidgets('hit-test reaches body cell through scroll offset', (
        tester,
      ) async {
        final ctrl = _scrollController();
        var tapped = '';
        Widget Function(Widget) tap(String id) =>
            (cell) => GestureDetector(onTap: () => tapped = id, child: cell);

        await tester.pumpWidget(
          _harness(width: 400, controller: ctrl, [
            _col(
              'L',
              pin: MzColumnPin.leading,
              width: const MzColumnWidth.fixed(60),
              color: Colors.black,
              wrap: tap('L'),
            ),
            for (var i = 0; i < 10; i++) _col('B$i', wrap: tap('B$i')),
          ]),
        );

        // Tap leading-pinned cell.
        await tester.tap(_cellFinder('L'));
        expect(tapped, 'L');

        // Scroll body and tap a cell that's now visible past the pin.
        ctrl.jumpTo(300);
        await tester.pump();
        await tester.tap(_cellFinder('B4'));
        expect(tapped, 'B4');
      });

      testWidgets('Scrollable.of(context) reachable from cell content', (
        tester,
      ) async {
        ScrollableState? captured;
        await tester.pumpWidget(
          _harness([
            MzColumn(
              id: 'c',
              width: const MzColumnWidth.fixed(100),
              cellBuilder: (ctx, _) {
                captured = Scrollable.maybeOf(ctx);
                return _cell('c');
              },
            ),
          ]),
        );
        expect(
          captured,
          isNotNull,
          reason:
              "cells should resolve to the table's Scrollable so "
              'showOnScreen / keyboard nav / accessibility scroll work',
        );
      });

      testWidgets('auto-height (no itemExtent) takes tallest cell', (
        tester,
      ) async {
        // Mix cells with different intrinsic heights; the row should
        // resolve to the tallest.
        MzColumn sized(String id, double height, Color color) => MzColumn(
          id: id,
          width: const MzColumnWidth.fixed(100),
          cellBuilder: (_, _) => Container(
            key: ValueKey('cell:$id'),
            height: height,
            color: color,
          ),
        );
        await tester.pumpWidget(
          _harness(itemExtent: null, dataRowHeight: 0, [
            sized('short', 30, Colors.blue),
            sized('tall', 80, Colors.red),
            sized('medium', 50, Colors.green),
          ]),
        );

        // All cells should be stretched to the tallest height (80).
        for (final id in ['short', 'tall', 'medium']) {
          expect(
            tester.getSize(_cellFinder(id)).height,
            80,
            reason: 'cell $id should match the auto-resolved row height',
          );
        }
      });

      // From legacy/rows/mz_row_frame_test ("pads the row around its least
      // height"): a row that sizes to its content is at least the theme's
      // row height (dataRowHeight) inside its padding.
      testWidgets('auto-height: at least the theme row height, inside the '
          "row's padding", (tester) async {
        MzColumn sized(double height) => MzColumn(
          id: 'c',
          width: const MzColumnWidth.fixed(100),
          cellBuilder: (_, _) =>
              SizedBox(key: const ValueKey('cell:c'), height: height),
        );
        final padded = MzTableStyle(
          row: (_) => const MzRowStyle(padding: EdgeInsets.all(4)),
        );
        for (final (content, inner) in [(10.0, 30.0), (80.0, 80.0)]) {
          await tester.pumpWidget(
            _harness(itemExtent: null, rowCount: 2, style: padded, [
              sized(content),
            ]),
          );
          // The row's cells, inside the padding the row's slot adds.
          final first = tester.getRect(dataRow(0));
          final second = tester.getRect(dataRow(1));
          expect(first.height, inner, reason: 'content $content');
          expect(second.top - first.top, inner + 8, reason: 'content $content');
          expect(tester.getRect(_cellFinder('c').first).height, inner);
          expect(
            first.topLeft - tester.getTopLeft(find.byType(MzTable)),
            const Offset(4, 4),
          );
        }
      });

      testWidgets('column-span sums fixed and resizable widths', (
        tester,
      ) async {
        // The app keeps the widths and builds the table with them.
        final widths = ValueNotifier((60.0, 90.0));
        addTearDown(widths.dispose);
        await tester.pumpWidget(
          ValueListenableBuilder(
            valueListenable: widths,
            builder: (_, value, _) => _harness([
              _col(
                'span',
                width: MzColumnWidth.span([
                  const MzColumnWidth.fixed(50),
                  MzColumnWidth.resizable(
                    value.$1,
                    minExtent: 40,
                    maxExtent: 200,
                  ),
                  MzColumnWidth.resizable(
                    value.$2,
                    minExtent: 40,
                    maxExtent: 200,
                  ),
                ]),
              ),
            ]),
          ),
        );

        // 50 + 60 + 90 = 200.
        expect(tester.getSize(_cellFinder('span')).width, 200);

        // A new width inside the span lays the row out again.
        widths.value = (120, 90);
        await tester.pump();
        expect(tester.getSize(_cellFinder('span')).width, 260);
      });

      List<MzColumnNode> pinned(
        int body, {
        Widget Function(Widget)? Function(String id)? wrap,
      }) => [
        _col(
          'L',
          pin: MzColumnPin.leading,
          width: const MzColumnWidth.fixed(60),
          color: Colors.black,
          wrap: wrap?.call('L'),
        ),
        for (var i = 0; i < body; i++) _col('B$i', wrap: wrap?.call('B$i')),
        _col(
          'T',
          pin: MzColumnPin.trailing,
          width: const MzColumnWidth.fixed(80),
          color: Colors.orange,
          wrap: wrap?.call('T'),
        ),
      ];

      testWidgets('RTL: leading pinned anchors to right, trailing to left', (
        tester,
      ) async {
        await tester.pumpWidget(
          _harness(width: 400, direction: TextDirection.rtl, pinned(5)),
        );

        final row = tester.getRect(dataRow(0));
        // Leading at the right edge (width 60).
        final leadingRect = tester.getRect(_cellFinder('L'));
        expect(
          leadingRect.right,
          row.right,
          reason: 'leading-pinned cell should hug the right edge in RTL',
        );
        expect(leadingRect.width, 60);

        // Trailing at the left edge (width 80).
        final trailingRect = tester.getRect(_cellFinder('T'));
        expect(
          trailingRect.left,
          row.left,
          reason: 'trailing-pinned cell should hug the left edge in RTL',
        );
        expect(trailingRect.width, 80);

        // First body cell sits just to the LEFT of the leading-pinned
        // region (which is on the right). Its right edge meets the
        // leading region's left edge.
        final b0Rect = tester.getRect(_cellFinder('B0'));
        expect(
          b0Rect.right,
          leadingRect.left,
          reason:
              'first body cell should butt up against the leading '
              "region's left edge",
        );
      });

      testWidgets(
        'RTL: jumpTo shifts body cells rightward, pinned cells stay',
        (tester) async {
          final ctrl = _scrollController();
          await tester.pumpWidget(
            _harness(
              width: 400,
              direction: TextDirection.rtl,
              controller: ctrl,
              pinned(10),
            ),
          );

          // Body content = 1000 px; body viewport = 400 - 60 - 80 = 260;
          // maxScroll = 740.
          expect(ctrl.position.maxScrollExtent, 740);

          final beforeL = tester.getRect(_cellFinder('L'));
          final beforeT = tester.getRect(_cellFinder('T'));
          final beforeB0 = tester.getTopLeft(_cellFinder('B0'));

          ctrl.jumpTo(200);
          await tester.pump();

          // Pinned cells unmoved.
          expect(tester.getRect(_cellFinder('L')), beforeL);
          expect(tester.getRect(_cellFinder('T')), beforeT);

          // Body cell shifted rightward by 200 px (opposite of LTR).
          final afterB0 = tester.getTopLeft(_cellFinder('B0'));
          expect(afterB0.dx - beforeB0.dx, 200);
        },
      );

      testWidgets('RTL: hit-test reaches pinned-right (leading) cell', (
        tester,
      ) async {
        var tapped = '';
        await tester.pumpWidget(
          _harness(
            width: 400,
            direction: TextDirection.rtl,
            pinned(
              5,
              wrap: (id) =>
                  (cell) =>
                      GestureDetector(onTap: () => tapped = id, child: cell),
            ),
          ),
        );

        // Tap leading-pinned cell (right edge).
        await tester.tap(_cellFinder('L'));
        expect(tapped, 'L');

        // Tap trailing-pinned cell (left edge).
        await tester.tap(_cellFinder('T'));
        expect(tapped, 'T');

        // Tap a body cell. (B0 is to the left of L.)
        await tester.tap(_cellFinder('B0'));
        expect(tapped, 'B0');
      });

      testWidgets('RTL: the sideways axis direction flips to left', (
        tester,
      ) async {
        final ctrl = _scrollController();
        await tester.pumpWidget(
          _harness(width: 400, direction: TextDirection.rtl, controller: ctrl, [
            for (var i = 0; i < 6; i++) _col('c$i'),
          ]),
        );
        expect(
          ctrl.position.axisDirection,
          AxisDirection.left,
          reason:
              "an RTL table's sideways position goes toward the left, so a "
              'finger drag toward the start (right edge) maps to scrolling '
              'backward',
        );
      });

      testWidgets('cells are semantics nodes in slot order', (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(
          _harness([
            for (var i = 0; i < 3; i++)
              _col('c$i', width: const MzColumnWidth.fixed(80)),
          ]),
        );
        final row = renderRow(tester, dataRow(0)).debugSemantics!;
        final cells = <SemanticsNode>[];
        row.visitChildren((node) {
          cells.add(node);
          return true;
        });
        expect(cells, hasLength(3));
        expect([for (final cell in cells) cell.rect.left], [0, 80, 160]);
        for (final cell in cells) {
          expect(cell.role, SemanticsRole.cell);
        }
        // The row node carries its index, as an IndexedSemantics row.
        expect(row.indexInParent, 0);
        semantics.dispose();
      });

      testWidgets(
        'MzColumnWidth.fraction resolves to a fraction of the body region',
        (tester) async {
          // 400-wide row, 60-px leading pin, 80-px trailing pin → body
          // viewport = 260.  A 0.5 percent cell should resolve to 130 px.
          await tester.pumpWidget(
            _harness(width: 400, [
              _col(
                'L',
                pin: MzColumnPin.leading,
                width: const MzColumnWidth.fixed(60),
              ),
              _col('p50', width: const MzColumnWidth.fraction(0.5)),
              _col('p25', width: const MzColumnWidth.fraction(0.25)),
              _col(
                'T',
                pin: MzColumnPin.trailing,
                width: const MzColumnWidth.fixed(80),
              ),
            ]),
          );
          expect(tester.getSize(_cellFinder('p50')).width, 130);
          expect(tester.getSize(_cellFinder('p25')).width, 65);
        },
      );

      testWidgets('Percent and flex share body region without overlap', (
        tester,
      ) async {
        // Body width 300. Percent takes 60 (20%). Flex(1) + Flex(2)
        // share the remaining 240 → 80 + 160.
        await tester.pumpWidget(
          _harness(width: 300, [
            _col('percent', width: const MzColumnWidth.fraction(0.2)),
            _col('flex1', width: const MzColumnWidth.flex()),
            _col('flex2', width: const MzColumnWidth.flex(flex: 2)),
          ]),
        );
        expect(tester.getSize(_cellFinder('percent')).width, 60);
        expect(tester.getSize(_cellFinder('flex1')).width, closeTo(80, 0.5));
        expect(tester.getSize(_cellFinder('flex2')).width, closeTo(160, 0.5));
      });

      testWidgets('Switching width type at runtime fills body without gaps', (
        tester,
      ) async {
        var useFlex = false;
        late StateSetter rebuilder;
        MzColumnWidth width() => useFlex
            ? const MzColumnWidth.flex()
            : const MzColumnWidth.fixed(100);

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (_, setState) {
              rebuilder = setState;
              return _harness([
                _col('a', width: width()),
                _col('b', width: width()),
              ]);
            },
          ),
        );
        // Initially fixed 100 each → 200 total content, 400 px slack.
        expect(tester.getSize(_cellFinder('a')).width, 100);
        expect(tester.getSize(_cellFinder('b')).width, 100);

        // Switch to flex. Each cell should NOW occupy half the body
        // region (300 px each), totalling 600 px — no white space
        // left at the trailing edge.
        rebuilder(() => useFlex = true);
        await tester.pump();
        expect(
          tester.getSize(_cellFinder('a')).width,
          300,
          reason:
              'after fixed→flex switch, body cells must re-resolve '
              'to fill body region — stale widths from the previous '
              'mode must not freeze the column',
        );
        expect(tester.getSize(_cellFinder('b')).width, 300);
      });

      testWidgets('renders ~3 RenderObjects per cell (incl. user content)', (
        tester,
      ) async {
        await tester.pumpWidget(
          _harness([
            for (var i = 0; i < 10; i++)
              MzColumn(
                id: 'c$i',
                width: const MzColumnWidth.fixed(60),
                cellBuilder: (_, _) => const ColoredBox(color: Colors.blue),
              ),
          ]),
        );

        var renderObjectCount = 0;
        void visit(RenderObject ro) {
          renderObjectCount++;
          ro.visitChildren(visit);
        }

        renderRow(tester, dataRow(0)).visitChildren(visit);

        expect(
          renderObjectCount,
          lessThan(60),
          reason:
              "cell tower must stay flat — if this regresses we've "
              'reintroduced the per-cell widget tower',
        );
      });
    });

    group('rows over one column plan', () {
      MzColumn text(String id, MzColumnWidth width) => MzColumn(
        id: id,
        width: width,
        cellBuilder: (_, vicinity) => ColoredBox(
          color: const Color(0xFF223344),
          child: Text('$id:r${vicinity.row + 1}'),
        ),
      );

      testWidgets('two rows sharing one plan produce identical cell widths', (
        tester,
      ) async {
        await tester.pumpWidget(
          _harness(rowCount: 2, itemExtent: 48, [
            text('a', const MzColumnWidth.fixed(80)),
            text('b', const MzColumnWidth.flex()),
            text('c', const MzColumnWidth.fixed(60)),
          ]),
        );

        // Both rows should report identical widths for column 'b' (flex).
        final r1Cell = tester.getSize(find.text('b:r1')).width;
        final r2Cell = tester.getSize(find.text('b:r2')).width;
        expect(r1Cell, r2Cell);
        // Body = 600 - 80 - 60 = 460. 'b' is the only flex.
        expect(r1Cell, 460);
      });

      testWidgets('the column cellBuilder builds the cell', (tester) async {
        var defaultCalls = 0;
        await tester.pumpWidget(
          _harness(width: 200, [
            MzColumn(
              id: 'name',
              width: const MzColumnWidth.fixed(120),
              cellBuilder: (ctx, vicinity) {
                defaultCalls++;
                return Text('default:${vicinity.row}');
              },
            ),
          ]),
        );
        expect(find.text('default:0'), findsOneWidget);
        expect(defaultCalls, 1);
      });
    });

    group('scrolled-past pin: leadingWhenScrolledPast clamps at the edge '
        'when scrolled past', () {
      MzColumn labelled(String id, double width, MzColumnPin pin) => MzColumn(
        id: id,
        width: MzColumnWidth.fixed(width),
        pin: pin,
        cellBuilder: (_, _) => ColoredBox(color: Colors.blue, child: Text(id)),
      );

      testWidgets(
        'scrolled-past-leading cell sticks once scroll passes its position',
        (tester) async {
          final controller = _scrollController();
          await tester.pumpWidget(
            _harness(width: 400, controller: controller, [
              labelled('scrolledPast', 80, MzColumnPin.leadingWhenScrolledPast),
              for (var i = 0; i < 10; i++)
                labelled('b$i', 100, MzColumnPin.none),
            ]),
          );
          final row = tester.getTopLeft(dataRow(0)).dx;

          // Scroll = 0: scrolled-past cell at x=0 (its natural body position).
          expect(tester.getTopLeft(find.text('scrolledPast')).dx - row, 0);

          // Scroll the row substantially right; scrolled-past cell should
          // clamp to x=0 (the leading pins' width, 0).
          controller.jumpTo(300);
          await tester.pump();
          expect(
            tester.getTopLeft(find.text('scrolledPast')).dx - row,
            0,
            reason:
                'scrolled-past cell must clamp to leading edge when scroll '
                'exceeds its natural position',
          );
        },
      );

      testWidgets(
        'static leading + scrolled-past-leading stack at the leading edge',
        (tester) async {
          final controller = _scrollController();
          await tester.pumpWidget(
            _harness(width: 400, controller: controller, [
              labelled('staticPin', 40, MzColumnPin.leading),
              labelled('scrolledPast', 60, MzColumnPin.leadingWhenScrolledPast),
              for (var i = 0; i < 8; i++)
                labelled('b$i', 100, MzColumnPin.none),
            ]),
          );
          final row = tester.getTopLeft(dataRow(0)).dx;
          // At scroll 0, scrolled-past at its natural body x = 40 (after
          // the static pin).
          expect(tester.getTopLeft(find.text('scrolledPast')).dx - row, 40);
          controller.jumpTo(300);
          await tester.pump();
          // Stuck at x=40 (right next to the static pin).
          expect(tester.getTopLeft(find.text('scrolledPast')).dx - row, 40);
          // Static pin remains at x=0.
          expect(tester.getTopLeft(find.text('staticPin')).dx - row, 0);
        },
      );
    });

    group('MzRowDecoration: paint scope', () {
      testWidgets(
        'bodyOnly scope excludes pinned regions from the decoration',
        (tester) async {
          await tester.pumpWidget(
            _harness(
              width: 400,
              itemExtent: 48,
              style: MzTableStyle(
                row: (_) => MzRowStyle(
                  decoration: WidgetStatePropertyAll(
                    MzRowDecoration(
                      color: Colors.amber.shade100,
                      scope: const MzRowDecorationScope.bodyOnly(),
                    ),
                  ),
                ),
              ),
              [
                MzColumn(
                  pin: MzColumnPin.leading,
                  id: 'lp',
                  width: const MzColumnWidth.fixed(40),
                  cellBuilder: (_, _) => const SizedBox(),
                ),
                MzColumn(
                  id: 'b1',
                  width: const MzColumnWidth.fixed(120),
                  cellBuilder: (_, _) => const SizedBox(),
                ),
              ],
            ),
          );
          // The decoration paints from the body's start, past the pin.
          expect(
            renderRow(tester, dataRow(0)),
            paints..rect(
              rect: const Rect.fromLTWH(40, 0, 360, 48),
              color: Colors.amber.shade100,
            ),
          );
        },
      );

      test('cellRange scope clamps to start..end inclusive', () {
        // Pure construction test — assertion fires on bad ranges.
        expect(
          () => MzRowDecorationScope.cellRange(start: -1, end: 2),
          throwsAssertionError,
        );
        expect(
          () => MzRowDecorationScope.cellRange(start: 3, end: 1),
          throwsAssertionError,
        );
        // Valid range constructs without error.
        const MzRowDecorationScope.cellRange(start: 1, end: 5);
      });
    });

    testWidgets('an auto-height row clamps cells to a forced row height '
        '(no bleed into the next row)', (tester) async {
      // A fixed item extent forces each row to its height; cells with
      // multi-line content must not paint past the row's size and overlap
      // the next row.
      const enforcedExtent = 40.0;
      await tester.pumpWidget(
        _harness(dataRowHeight: 0, [
          MzColumn(
            id: 'tall',
            width: const MzColumnWidth.fixed(200),
            cellBuilder: (_, _) => const Text(
              // Many lines — natural intrinsic height ≈ 80px (way past the
              // 40px forced on the row).
              'Line 1\nLine 2\nLine 3\nLine 4\nLine 5',
              textDirection: TextDirection.ltr,
            ),
          ),
          MzColumn(
            id: 'short',
            width: const MzColumnWidth.fixed(200),
            cellBuilder: (_, _) =>
                const Text('short', textDirection: TextDirection.ltr),
          ),
        ]),
      );

      // The row itself should report at most the enforced height.
      expect(tester.getSize(dataRow(0)).height, enforcedExtent);

      // Each cell child's render box must NOT exceed the row's height.
      final tallRO = tester.renderObject(
        find.text('Line 1\nLine 2\nLine 3\nLine 4\nLine 5'),
      ) as RenderBox;
      expect(tallRO.size.height, lessThanOrEqualTo(enforcedExtent));
    });

    group('a column replaced under its id', () {
      var builds = <String, int>{};
      setUp(() => builds = {});

      MzColumn col(String id, String label) => MzColumn(
        id: id,
        width: const MzColumnWidth.fixed(100),
        cellBuilder: (context, vicinity) {
          builds[id] = (builds[id] ?? 0) + 1;
          return Text('$label${vicinity.row + 1}');
        },
      );

      // A row follows a column move without being built again; a column
      // replaced under its id by one that builds otherwise (here with a new
      // setting) is no move.
      for (final moved in [false, true]) {
        testWidgets('builds its cells again (moved $moved)', (tester) async {
          // The app keeps the columns and builds the table with them.
          final columns = ValueNotifier<List<MzColumnNode>>([
            col('a', 'old'),
            col('b', 'b'),
          ]);
          addTearDown(columns.dispose);
          await tester.pumpWidget(
            ValueListenableBuilder(
              valueListenable: columns,
              builder: (_, value, _) => _harness(width: 400, value),
            ),
          );
          expect(find.text('old1'), findsOneWidget);
          final replaced = col('a', 'new').copyWith(maxLines: 2);
          columns.value = moved
              ? [col('b', 'b'), replaced]
              : [replaced, col('b', 'b')];
          await tester.pump();
          expect(find.text('old1'), findsNothing);
          expect(find.text('new1'), findsOneWidget);
          expect(find.text('b1'), findsOneWidget);
        });
      }

      // A move is a new columns list, so a new plan: the widget cells build
      // again (R13, §2.3, as the sliver table's "equal columns written in
      // build rebuild the widget cells only"), and the moved cell keeps its
      // element, as a keyed child that moves.
      testWidgets('a move of equal columns builds the row once, at its index', (
        tester,
      ) async {
        const a = MzColumn(id: 'a', width: MzColumnWidth.fixed(100));
        final b = col('b', 'b');
        final columns = ValueNotifier<List<MzColumnNode>>([a, b]);
        addTearDown(columns.dispose);
        await tester.pumpWidget(
          ValueListenableBuilder(
            valueListenable: columns,
            builder: (_, value, _) => _harness(width: 400, value),
          ),
        );
        final cell = tester.element(find.text('b1'));
        expect(builds['b'], 1);
        final rows = await listBuildsDuring(() async {
          columns.value = [b, a];
          await tester.pump();
        });
        // Contract A5 (ruling A9-6): every table build updates the row on
        // screen once, at its index; its cells keep their elements.
        expect(rows, 1, reason: 'the list updates its one row');
        expect(planOf(tester).leaves.map((c) => c.id), ['b', 'a']);
        expect(identical(planOf(tester).leaves[0], b), isTrue);
        expect(find.text('b1'), findsOneWidget);
        expect(tester.element(find.text('b1')), same(cell));
        expect(builds['b'], 2);
      });
    });
  });
  group('flex', () {
    testWidgets('flex columns that fill the row do not scroll it', (
      tester,
    ) async {
      // 385 / 6 summed six times is 385.00000000000006.
      final controller = await _pump(tester, 385, [
        for (var i = 0; i < 6; i++)
          MzColumn(id: i, cellBuilder: (_, _) => const SizedBox.expand()),
      ]);
      expect(controller.position.maxScrollExtent, 0);
    });

    testWidgets('fixed slots that fill the row do not scroll it', (
      tester,
    ) async {
      // 66.7 * 3 sums to 200.10000000000002.
      final controller = await _pump(
        tester,
        200.1,
        _slots([
          for (var i = 0; i < 3; i++) (i, const MzColumnWidth.fixed(66.7)),
        ]),
      );
      expect(controller.position.maxScrollExtent, 0);
    });

    testWidgets('flex slots fill the row exactly on whole pixels', (
      tester,
    ) async {
      final controller = await _pump(
        tester,
        385,
        _slots([for (var i = 0; i < 6; i++) (i, const MzColumnWidth.flex())]),
      );
      expect(controller.position.maxScrollExtent, 0);
      for (var i = 0; i < 6; i++) {
        final end = _end(tester, i);
        expect(end, end.roundToDouble());
      }
      expect(_end(tester, 5), 385);
    });

    for (final order in [
      ['a', 'b', 'c'],
      ['c', 'a', 'b'],
    ]) {
      testWidgets('flex slot bounds freeze whatever their order '
          '(${order.join()})', (tester) async {
        const widths = {
          'a': MzColumnWidth.flex(maxExtent: 60),
          'b': MzColumnWidth.flex(maxExtent: 60),
          'c': MzColumnWidth.flex(minExtent: 150),
        };
        await _pump(
          tester,
          300,
          _slots([for (final id in order) (id, widths[id]!)]),
        );
        expect(
          [_width(tester, 'a'), _width(tester, 'b'), _width(tester, 'c')],
          [60, 60, 180],
        );
      });
    }
  });
  group('region', () {
    testWidgets('a pin taken back from the body shows at its pin', (
      tester,
    ) async {
      final side = ScrollController();
      addTearDown(side.dispose);
      final table = MzTable.builder(
        rowCount: 5,
        rowKey: (i) => i,
        header: null,
        columns: _columns,
        // Under 450 for the body the trailing pin goes into it.
        pinning: const MzTablePinning(
          budget: MzPinBudget(minBody: MzPinExtent.pixels(450)),
        ),
        horizontalDetails: ScrollableDetails.horizontal(controller: side),
      );
      await pumpTable(tester, table, size: const Size(500, 300));
      // The inner pin, c8, goes into the body; at its end c8 shows there.
      expect(solutionOf(tester).regionOf('c8'), MzColumnPin.none);
      side.jumpTo(side.position.maxScrollExtent);
      await tester.pump();
      expect(cellRect(tester, dataRow(0), 'c8')?.right, 400);
      // Wider: the pin is back, at the row's end.
      tester.view.physicalSize = const Size(800, 300);
      await tester.pump();
      expect(solutionOf(tester).regionOf('c8'), MzColumnPin.trailing);
      // Before c9, the outer pin, at the row's end.
      final rect = cellRect(tester, dataRow(0), 'c8')!;
      expect([rect.left, rect.right], [600, 700]);
    });
  });
  group('firstSidewaysCost', () {
    testWidgets('first sideways frame after mount lays out the new column '
        'only', (tester) async {
      final side = ScrollController();
      addTearDown(side.dispose);
      await pumpBigTable(
        tester,
        MzTable.builder(
          rowCount: rowCountBig,
          rowKey: (i) => bigRows[i].id,
          columns: bigTableColumns(),
          horizontalDetails: ScrollableDetails.horizontal(controller: side),
        ),
      );
      final layouts = textLayoutsOf(tester);
      final p = await measureFrame(
        tester,
        () async => side.jumpTo(5),
        rows: tableRows,
      );
      final texts = textLayoutsOf(tester) - layouts;
      report('first sideways frame', p, visibleRows: _mountedRows());
      // The window's edge is at a column's edge: the first pixel brings
      // column 15 into every row, which lays the rows out; each reads and
      // lays out only that column's text.
      final rows = _mountedRows();
      expect(texts, lessThanOrEqualTo(rows), reason: 'texts');
      expect(p.rowBuilds, 0, reason: 'row builds');
      // The legacy report's budget (measured at 38 rows: 6 builds, 172
      // layouts, 212 paints).
      expect(p.builds, lessThanOrEqualTo(6), reason: 'builds');
      expect(p.layouts, lessThanOrEqualTo(172), reason: 'layouts');
      expect(p.paints, lessThanOrEqualTo(212), reason: 'paints');
      expect(p.rowLayouts, lessThanOrEqualTo(rows), reason: 'row layouts');
      expect(p.rowPaints, lessThanOrEqualTo(rows), reason: 'row paints');
      expect(p.text, lessThanOrEqualTo(rows), reason: 'text() reads');
    });

    testWidgets('sideways frame after a vertical jump lays nothing out', (
      tester,
    ) async {
      final side = ScrollController();
      final vc = ScrollController();
      addTearDown(side.dispose);
      addTearDown(vc.dispose);
      await pumpBigTable(
        tester,
        MzTable.builder(
          rowCount: rowCountBig,
          rowKey: (i) => bigRows[i].id,
          columns: bigTableColumns(),
          horizontalDetails: ScrollableDetails.horizontal(controller: side),
          verticalDetails: ScrollableDetails.vertical(controller: vc),
        ),
      );
      side.jumpTo(5);
      await tester.pump();
      side.jumpTo(10);
      await tester.pump();
      vc.jumpTo(rowH * 500);
      await tester.pump();
      await tester.pump();
      final p = await measureFrame(
        tester,
        () async => side.jumpTo(15),
        rows: tableRows,
      );
      report('sideways after vertical jump', p, visibleRows: _mountedRows());
      expect(p.rowLayouts, lessThanOrEqualTo(3), reason: 'row layouts');
      expect([p.builds, p.rowBuilds, p.text], [0, 0, 0]);
      expect(p.rowPaints, lessThanOrEqualTo(_mountedRows()), reason: 'paints');
    });
  });
  group('jumpCost', () {
    testWidgets('a jump lays out text only for the rows it lays out', (
      tester,
    ) async {
      await pumpBigTable(
        tester,
        MzTable.builder(
          rowCount: rowCountBig,
          rowKey: (i) => bigRows[i].id,
          columns: bigTableColumns(),
        ),
      );
      final v = scrollOf(tester, Axis.vertical);
      final texts = textLayoutsOf(tester);
      final p = await measureFrame(tester, () async {
        v.jumpTo(v.maxScrollExtent / 2);
      }, rows: tableRows);
      final fitted = textLayoutsOf(tester) - texts;
      await unmount(tester);
      // Control: 31 rows painted.
      expect(p.rowPaints, lessThanOrEqualTo(visibleRows));
      expect(fitted, lessThanOrEqualTo(p.rowLayouts * 15), reason: '$p');
      // The cache area's rows lay out: 47 mounted.
      expect(p.rowLayouts, lessThanOrEqualTo(47), reason: '$p');
    });
  });
  group('marksCost', () {
    late MzTableController controller;
    late FocusNode focus;
    late RowCounters counters;
    // Text and cell builder calls, by row.
    late Map<int, int> painted;
    late Map<int, int> built;
    // The app's row selection and how it builds the table with a new one.
    MzSelectedRows? selected;
    late void Function(MzSelectedRows rows) selectRows;

    List<MzColumn> columns({required bool widgets}) => [
      for (var c = 0; c < _marksCostColumns; c++)
        if (widgets)
          MzColumn(
            id: c,
            width: const MzColumnWidth.fixed(60),
            cellBuilder: (_, cell) {
              built[cell.row] = (built[cell.row] ?? 0) + 1;
              return Text('r${cell.row} c$c');
            },
          )
        else
          MzColumn(
            id: c,
            width: const MzColumnWidth.fixed(60),
            text: (row) {
              painted[row] = (painted[row] ?? 0) + 1;
              return 'r$row c$c';
            },
          ),
    ];

    Future<void> pump(
      WidgetTester tester, {
      required bool revisions,
      required bool cellStyle,
      required bool widgets,
      bool rangeSelection = false,
      MzSelectedRows? rows,
    }) async {
      selected = rows;
      tester.view
        ..physicalSize = const Size(1300, 1000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final cols = columns(widgets: widgets);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: StatefulBuilder(
              builder: (context, setState) {
                selectRows = (rows) => setState(() => selected = rows);
                final rows = selected;
                final cells = MzTableSelection.cells(
                  range: rangeSelection,
                  columns: true,
                );
                return MzTable(
                  delegate: MzTableBuilderDelegate(
                    rowCount: _rows,
                    rowKey: (i) => i,
                    // The rows never change here.
                    dataVersion: 0,
                  ),
                  controller: controller,
                  focusNode: focus,
                  // The body rows are counted: the header row builds its
                  // widget cells again on a parent rebuild
                  // (rows/raw_mz_table_row_rebuild_cost_test, "a parent
                  // rebuild of a table lays out and paints no body row").
                  header: null,
                  columns: cols,
                  navigation: const MzTableNavigation.cells(),
                  editing: const MzTableEditing(),
                  // The app's row selection, only where a test selects rows.
                  selection: rows == null
                      ? cells
                      : MzTableSelection.rows(
                          selected: rows,
                          onChanged: (_) {},
                          cells: cells,
                        ),
                  style: MzTableStyle(cell: cellStyle ? _look : null),
                );
              },
            ),
          ),
        ),
      );
      // Rows past the first ones mount over the next frames.
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }
    }

    /// Gives the table focus with the cursor at [row], [column].
    Future<void> focusCell(WidgetTester tester, int row, int column) async {
      controller.cursor.focusCell(row, column, rowKey: row);
      focus.requestFocus();
      await tester.pump();
    }

    Offset cellAt(WidgetTester tester, int row, int column) {
      final finder = dataRow(row);
      return tester.getTopLeft(finder) +
          Offset(column * 60 + 30, tester.getSize(finder).height / 2);
    }

    setUp(() {
      painted = {};
      built = {};
      counters = RowCounters(tableRows);
      controller = MzTableController();
      focus = FocusNode(debugLabel: 'table');
    });
    tearDown(() {
      controller.dispose();
      focus.dispose();
    });

    /// Runs [run] counting, from zero.
    Future<void> measure(Future<void> Function() run) async {
      painted.clear();
      built.clear();
      counters.clear();
      await counters.record(run);
    }

    for (final widgets in [false, true]) {
      for (final revisions in [false, true]) {
        for (final cellStyle in [false, true]) {
          final name =
              '${widgets ? 'widget' : 'painted'} cells, '
              '${revisions ? 'reused' : 'rebuilt'} rows, '
              'cell style ${cellStyle ? 'on' : 'off'}';
          Future<void> setUpTable(
            WidgetTester tester, {
            bool rangeSelection = false,
            MzSelectedRows? rows,
          }) => pump(
            tester,
            revisions: revisions,
            cellStyle: cellStyle,
            widgets: widgets,
            rangeSelection: rangeSelection,
            rows: rows,
          );

          testWidgets('an arrow key repaints the two rows it moves between, '
              'rebuilding none ($name)', (tester) async {
            await setUpTable(tester);
            await focusCell(tester, 2, 2);
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
            await tester.pump();
            expect(controller.cursor.value?.row, 3);
            await measure(() async {
              await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
              await tester.pump();
            });
            expect(controller.cursor.value?.row, 4);
            expect(counters.buildCount, 0);
            expect(counters.layouts, 0);
            expect(counters.paintedItems, {3, 4});
            expect(built, isEmpty);

            await measure(() async {
              await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
              await tester.pump();
            });
            expect(counters.buildCount, 0);
            expect(counters.paintedItems, {4});
            expect(built, isEmpty);
          });

          testWidgets('a cell selection repaints its row alone ($name)', (
            tester,
          ) async {
            await setUpTable(tester);
            await measure(() async {
              controller.range.selectCell(3, 4);
              await tester.pump();
            });
            expect(counters.buildCount, 0);
            expect(counters.layouts, 0);
            expect(counters.paintedItems, {3});
            expect(painted, isEmpty);
            // A mounted cell whose look changed takes its new text style,
            // without building again.
            expect(built, isEmpty);
            expect(renderRow(tester, dataRow(3)).debugSelectedCells, {4});

            await measure(() async {
              controller.range.selectCell(3, 4, selected: false);
              await tester.pump();
            });
            expect(counters.buildCount, 0);
            expect(counters.paintedItems, {3});
            expect(renderRow(tester, dataRow(3)).debugSelectedCells, isEmpty);
          });

          if (!widgets && cellStyle) {
            testWidgets('a selected painted cell paints in its selected text '
                'style, laid out again at paint ($name)', (tester) async {
              await setUpTable(tester);
              controller.range.selectCell(3, 4);
              await tester.pump();
              final row = renderRow(tester, dataRow(3));
              expect(row.debugTextStyles[4]?.color, _selectedText);
              expect(row.debugTextStyles[3]?.color, isNot(_selectedText));
              controller.range.selectCell(3, 4, selected: false);
              await tester.pump();
              expect(row.debugTextStyles[4]?.color, isNot(_selectedText));
            });
          }

          if (widgets && cellStyle) {
            testWidgets('a selected widget cell takes its selected text style '
                '($name)', (tester) async {
              await setUpTable(tester);
              controller.range.selectCell(3, 4);
              await tester.pump();
              // A mounted cell reads its look from the text style above it.
              final text = tester.widget<RichText>(
                find.descendant(
                  of: find.text('r3 c4'),
                  matching: find.byType(RichText),
                ),
              );
              expect(text.text.style?.color, _selectedText);
            });
          }

          testWidgets('a range drag repaints the rows whose part of the range '
              'changed ($name)', (tester) async {
            await setUpTable(tester, rangeSelection: true);
            final gesture = await tester.startGesture(
              cellAt(tester, 2, 2),
              kind: PointerDeviceKind.mouse,
            );
            await tester.pump();
            await gesture.moveTo(cellAt(tester, 4, 4));
            await tester.pump();
            await measure(() async {
              await gesture.moveTo(cellAt(tester, 5, 4));
              await tester.pump();
            });
            // Row 4 loses the range's bottom edge, row 5 joins it.
            expect(counters.buildCount, 0);
            expect(counters.layouts, 0);
            expect(counters.paintedItems, {4, 5});
            expect(painted, isEmpty);
            expect(built, isEmpty);
            expect(renderRow(tester, dataRow(5)).debugSelectedCells, {2, 3, 4});
            await gesture.up();
            await tester.pump();
          });

          testWidgets('shift+arrow repaints the rows the range grows over '
              '($name)', (tester) async {
            await setUpTable(tester, rangeSelection: true);
            await focusCell(tester, 2, 2);
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
            await tester.pump();
            await measure(() async {
              await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
              await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
              await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
              await tester.pump();
            });
            expect(controller.range.ranges, [const MzCellRange(3, 2, 4, 2)]);
            expect(counters.buildCount, 0);
            expect(counters.layouts, 0);
            expect(counters.paintedItems, {3, 4});
            expect(built, isEmpty);
          });

          testWidgets('a row selection repaints its row alone ($name)', (
            tester,
          ) async {
            // The app selects the row and builds the table again (the row
            // selection is the app's).
            await setUpTable(tester, rows: MzSelectedRows.none);
            await measure(() async {
              selectRows(const MzSelectedRows({3}));
              await tester.pump();
            });
            // The list updates the rows in place (no row rebuilds as dirty
            // in either form); none lays out, the flipped one alone paints.
            expect(counters.builds, isEmpty);
            expect(counters.layouts, 0);
            expect(counters.paintedItems, {3});
          });
        }
      }
    }
  });
}
