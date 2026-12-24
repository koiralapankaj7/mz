// Consolidated tests for cells/mz_cell_geometry_test.dart.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';

import '../support/edit_harness.dart' show editorField, textEditor;
import '../support/table_harness.dart';

// ---- core (mz_cell_geometry_test.dart) ----
// Merged cells in one geometry (MzMergedCells, MzColumn.spanRows): the
// geometry's answers, and what the table makes of them: one painted cell
// over the columns a span covers, a tap there the spanning cell's, the
// keys passing over covered cells (the legacy merged cells hit and
// navigation tests), and a run of rows showing its value once.

/// Row 2's cell of column 3 covers columns 3, 4 and 5.
int _span(int index, MzColumn column) => index == 2 && column.id == 3 ? 3 : 1;

List<MzColumn> _columns({int count = 8, MzColumnPin Function(int)? pin}) => [
  for (var i = 0; i < count; i++)
    MzColumn(
      id: i,
      title: 'C$i',
      width: const MzColumnWidth.fixed(70),
      pin: pin?.call(i) ?? MzColumnPin.none,
      text: (row) => 'r$row c$i',
    ),
];

// ---- reread (mz_cell_geometry_reread_test.dart) ----
// Merged cells are read again for the rows on screen on every build
// (contract A6, ruling A10-2): a row keeps the merges it laid out with
// and compares the fresh answers with them in `readCells`, as
// `RenderParagraph.text` compares the span it holds and `TableView` reads
// `rowMergeSpan` in every layout. Neither a held `dataVersion` nor the
// app's kept column objects keep a stale run (H10-1).

/// Columns kept in a State field (identical between builds), column 'a'
/// spanning rows by value.
class _Host extends StatefulWidget {
  const _Host({required this.versioned});
  final bool versioned;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  List<int> values = [1, 1, 1, 2, 2, 3];
  late final List<MzColumnNode> columns = [
    MzColumn(
      id: 'a',
      spanRows: true,
      width: const MzColumnWidth.fixed(100),
      text: (i) => 'v${values[i]}',
    ),
    MzColumn(
      id: 'b',
      width: const MzColumnWidth.fixed(100),
      text: (i) => 'b$i',
    ),
  ];

  @override
  Widget build(BuildContext context) => MzTable(
    delegate: MzTableBuilderDelegate(
      rowCount: values.length,
      // The order version: a cell value edit keeps order, kinds, heights.
      dataVersion: widget.versioned ? 'order-1' : null,
    ),
    columns: columns,
  );
}

bool _shows(WidgetTester tester, int row, Object column) =>
    renderRow(tester, dataRow(row)).debugTextRects.containsKey(column);

// ---- vicinity (mz_cell_geometry_vicinity_test.dart) ----
// MzTableVicinity names a cell by row index, column id and row key, equal
// by value (blueprint §3: the column is its id, not its place).

// ---- window (mz_cell_geometry_window_test.dart) ----
// The widget cells a row mounts when merged cells span its columns
// (MzMergedCells.columnSpan): the visible window, its cache and the
// pinned columns; a span is one cell, mounted while any part of it is in
// the window, where an eager row puts it; kept cells are not rebuilt and
// keep their state; a resize moves the window; taps reach windowed spans;
// an auto-height row mounts every cell.
//
// The port of test/legacy/cell_row/mz_cell_row_element_slot_window_test.dart
// (the one row of a table, 600 wide with no header; the legacy row's
// two-column merges, `MzColumnWidth.span`, are cells that span two
// columns; its scroll controller and cache extent are the table's
// horizontal controller and column cache extent; an eager row has an
// infinite cache extent). Its "a focused cell stays mounted when scrolled
// away" case is the window test's keyboard-focus keep-alive (stage 3,
// ledger note): the new row keeps only the open editor's cell mounted.

const _width = 100.0;

class _Cell extends StatefulWidget {
  const _Cell(this.label, this.log, {this.focusNode});
  final String label;
  final _Log log;
  final FocusNode? focusNode;
  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  @override
  void initState() {
    super.initState();
    widget.log.created.add(widget.label);
  }

  @override
  void dispose() {
    widget.log.disposed.add(widget.label);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.log.built.add(widget.label);
    return GestureDetector(
      onTap: () => widget.log.tapped.add(widget.label),
      child: Focus(focusNode: widget.focusNode, child: Text(widget.label)),
    );
  }
}

class _Log {
  final created = <String>[];
  final disposed = <String>[];
  final built = <String>[];
  final tapped = <String>[];
}

/// 100 columns: leading pinned `s0`, trailing pinned `s99`, and every run
/// of four body columns from `s1` to `s96` starting with a cell that spans
/// two (`s1` covers `s2`, `s5` covers `s6`, ...).
int _windowSpan(int index, MzColumn column) {
  final i = int.parse((column.id as String).substring(1));
  return i < 97 && i % 4 == 1 ? 2 : 1;
}

Widget _row(
  _Log log, {
  required ScrollController controller,
  double? cacheExtent = 100,
  bool fixedHeight = true,
  String item = 'r',
  double firstWidth = _width,
  Map<String, FocusNode> focusNodes = const {},
}) => SizedBox(
  height: 40,
  child: MzTable.builder(
    rowCount: 1,
    header: null,
    itemExtent: fixedHeight ? 40 : null,
    horizontalDetails: ScrollableDetails.horizontal(controller: controller),
    performance: MzTablePerformance(
      columnCacheExtent: cacheExtent ?? double.infinity,
    ),
    mergedCells: const MzMergedCells(columnSpan: _windowSpan),
    columns: [
      for (var i = 0; i < 100; i++)
        MzColumn(
          id: 's$i',
          width: MzColumnWidth.fixed(i == 1 ? firstWidth : _width),
          pin: i == 0
              ? MzColumnPin.leading
              : i == 99
              ? MzColumnPin.trailing
              : MzColumnPin.none,
          cellBuilder: (_, vicinity) => _Cell(
            '${vicinity.column}:$item',
            log,
            focusNode: focusNodes[vicinity.column],
          ),
        ),
    ],
  ),
);

Widget _host(Widget child, {Widget? second}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 600,
      child: Column(mainAxisSize: MainAxisSize.min, children: [child, ?second]),
    ),
  ),
);

Rect _rect(WidgetTester tester, String label) => tester.getRect(
  find.ancestor(of: find.text(label), matching: find.byType(_Cell)),
);

/// A scroll controller disposed when the test ends.
ScrollController _controller() {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  group('core', () {
    group('MzCellGeometry', () {
      const rows = MzTableBuilderDelegate(rowCount: 10);

      test('a span starts its cell and covers the columns after it', () {
        final geometry = MzCellGeometry(
          const MzMergedCells(columnSpan: _span),
          rows,
          _columns(),
        );
        expect(geometry.startsOf(1), isNull);
        expect(geometry.startsOf(2), [0, 1, 2, 3, 3, 3, 6, 7]);
        expect(geometry.startOf(2, 5), 3);
        expect(geometry.cellColumnOf(2, 4), 3);
        expect(geometry.cellColumnOf(1, 4), 4);
      });

      test('a span ends where the region changes', () {
        final geometry = MzCellGeometry(
          const MzMergedCells(columnSpan: _span),
          rows,
          _columns(
            pin: (i) => i >= 5 ? MzColumnPin.trailing : MzColumnPin.none,
          ),
        );
        expect(geometry.startsOf(2), [0, 1, 2, 3, 3, 5, 6, 7]);
      });

      test('a spanRows column continues the cell above by its value', () {
        final columns = [
          MzColumn(id: 'a', spanRows: true, text: (i) => '${i ~/ 3}'),
          MzColumn(id: 'b', text: (i) => '$i'),
        ];
        final geometry = MzCellGeometry(null, rows, columns);
        expect(geometry.mergesRows, isTrue);
        expect(
          [for (var i = 0; i < 6; i++) geometry.mergesUp(i, columns[0])],
          [false, true, true, false, true, true],
        );
        expect(geometry.mergesUp(1, columns[1]), isFalse);
      });

      test('group rows end a run', () {
        final rows = MzTableBuilderDelegate(
          rowCount: 4,
          rowKindAt: (i) => i == 2
              ? const MzTableRowKind.group(level: 0)
              : MzTableRowKind.row,
        );
        final column = MzColumn(id: 'a', spanRows: true, text: (i) => 'x');
        final geometry = MzCellGeometry(null, rows, [column]);
        expect(
          [for (var i = 0; i < 4; i++) geometry.mergesUp(i, column)],
          [false, true, false, false],
        );
      });
    });

    for (final direction in TextDirection.values) {
      testWidgets('${direction.name}: a merged cell paints once over its '
          'columns, and a tap there is its cell', (tester) async {
        final taps = <Object?>[];
        await pumpTable(
          tester,
          MzTable(
            delegate: const MzTableBuilderDelegate(rowCount: 10),
            columns: _columns(),
            mergedCells: const MzMergedCells(columnSpan: _span),
            gestures: MzTableGestures(
              onCellTap: (tap) {
                taps.add(tap.column);
                return .forwarded;
              },
            ),
          ),
          direction: direction,
        );
        final semantics = tester.ensureSemantics();
        await tester.pump();
        final row = renderRow(tester, dataRow(2));
        // Screen readers hear one cell over the span (8 columns, 6 cells).
        expect(row.debugCellSemanticsCount, 6);
        expect(renderRow(tester, dataRow(1)).debugCellSemanticsCount, 8);
        semantics.dispose();
        expect(row.debugCellTexts.keys, containsAll([3, 6]));
        expect(row.debugCellTexts.keys, isNot(contains(4)));
        expect(row.debugCellRects[3]!.width, 210);
        // Under header C4: inside the merged cell of column 3.
        await tester.tapAt(
          Offset(
            cellRect(tester, headerRow(), 4)!.center.dx,
            tester.getCenter(dataRow(2)).dy,
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(taps, [3]);
        // The span's rect sits under its columns' headers.
        final cell = cellRect(tester, dataRow(2), 3)!;
        final c3 = cellRect(tester, headerRow(), 3)!.center.dx;
        final c5 = cellRect(tester, headerRow(), 5)!.center.dx;
        expect(cell.left, lessThan(c3 < c5 ? c3 : c5));
        expect(cell.right, greaterThan(c3 < c5 ? c5 : c3));
      });
    }

    group('keys', () {
      late MzTableController controller;

      Future<void> pump(WidgetTester tester) async {
        controller = MzTableController();
        addTearDown(controller.dispose);
        await pumpTable(
          tester,
          MzTable(
            delegate: const MzTableBuilderDelegate(rowCount: 5),
            columns: _columns(count: 6),
            controller: controller,
            navigation: const MzTableNavigation.cells(),
            // Row 1: cell 1 spans 1, 2, 3.
            mergedCells: MzMergedCells(
              columnSpan: (index, column) =>
                  index == 1 && column.id == 1 ? 3 : 1,
            ),
          ),
        );
      }

      Future<void> tapCell(WidgetTester tester, int row, int column) async {
        await tester.tapAt(
          Offset(
            cellRect(tester, headerRow(), column)!.center.dx,
            tester.getCenter(dataRow(row)).dy,
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
      }

      Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }

      testWidgets('a tap on the covered area focuses the span cell', (
        tester,
      ) async {
        await pump(tester);
        await tapCell(tester, 1, 2);
        expect(controller.cursor.value?.column, 1);
      });

      testWidgets('Right from a spanning cell skips the cells it covers', (
        tester,
      ) async {
        await pump(tester);
        await tapCell(tester, 1, 1);
        await key(tester, LogicalKeyboardKey.arrowRight);
        expect(controller.cursor.value?.column, 4);
        await key(tester, LogicalKeyboardKey.arrowLeft);
        expect(controller.cursor.value?.column, 1);
      });

      testWidgets('Down into a spanned row lands on the spanning cell', (
        tester,
      ) async {
        await pump(tester);
        await tapCell(tester, 0, 2);
        await key(tester, LogicalKeyboardKey.arrowDown);
        expect(controller.cursor.value?.row, 1);
        expect(controller.cursor.value?.column, 1);
        await key(tester, LogicalKeyboardKey.arrowDown);
        expect(controller.cursor.value?.row, 2);
      });
    });

    testWidgets('a run of rows shows its value once, filled, its lines '
        'covered, and follows its rows', (tester) async {
      var values = [1, 1, 1, 2, 2, 3, 4, 5];
      late StateSetter rebuild;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return MzTable(
              delegate: MzTableBuilderDelegate(
                rowCount: values.length,
                dataVersion: values,
              ),
              columns: [
                MzColumn(
                  id: 'a',
                  spanRows: true,
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => 'v${values[i]}',
                ),
                MzColumn(
                  id: 'b',
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => 'b$i',
                ),
              ],
            );
          },
        ),
        theme: const MzTableThemeData(
          dataRowHeight: 30,
          border: MzTableBorder(row: BorderSide(color: Color(0xff0000ff))),
          cellTheme: MzTableCellThemeData(rowSpanColor: Color(0xff00ff00)),
        ),
      );
      List<bool> shows() => [
        for (var i = 0; i < values.length; i++)
          renderRow(tester, dataRow(i)).debugTextRects.containsKey('a'),
      ];
      expect(shows(), [true, false, false, true, false, true, true, true]);
      // The run fills its cells and covers the line under its first row.
      expect(
        renderRow(tester, dataRow(0)),
        paints
          ..rect(color: const Color(0xff00ff00))
          ..rect(color: const Color(0xff0000ff))
          ..rect(color: const Color(0xff00ff00)),
      );
      // The rows below see the run split.
      values = [1, 1, 9, 2, 2, 3, 4, 5];
      rebuild(() {});
      await tester.pump();
      expect(shows(), [true, false, true, true, false, true, true, true]);
    });

    testWidgets(
      'MzRowSpanAlignment: sticky pins label on scroll, center vertically '
      'centers across merged height, top anchors in row 0',
      (tester) async {
        // Theme copyWith, merge, lerp, equality & diagnostics cover
        // rowSpanAlignment.
        const a = MzTableCellThemeData(
          rowSpanAlignment: MzRowSpanAlignment.sticky,
        );
        const b = MzTableCellThemeData(
          rowSpanAlignment: MzRowSpanAlignment.center,
        );
        expect(a.copyWith(rowSpanAlignment: MzRowSpanAlignment.center), b);
        expect(a.merge(b), b);
        expect(MzTableCellThemeData.lerp(a, b, 0.25), a);
        expect(MzTableCellThemeData.lerp(a, b, 0.75), b);
        expect(a == b, isFalse);
        expect(a.hashCode == b.hashCode, isFalse);
        final props = DiagnosticPropertiesBuilder();
        b.debugFillProperties(props);
        expect(
          props.properties.any(
            (p) =>
                p.name == 'rowSpanAlignment' && p.value == b.rowSpanAlignment,
          ),
          isTrue,
        );

        Future<RenderObject> pumpSpan(
          MzRowSpanAlignment alignment,
          ScrollController vCtrl,
        ) async {
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 16,
              rowKey: (i) => i,
              itemExtent: 30,
              verticalDetails: ScrollableDetails.vertical(controller: vCtrl),
              columns: [
                MzColumn(
                  id: 'dept',
                  title: 'Dept',
                  spanRows: true,
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => i < 10 ? 'Engineering' : 'Design',
                ),
                MzColumn(
                  id: 'id',
                  title: 'ID',
                  width: const MzColumnWidth.fixed(80),
                  text: (i) => '$i',
                ),
              ],
            ),
            theme: MzTableThemeData(
              dataRowHeight: 30,
              headerTheme: const MzTableRowThemeData(height: 30),
              cellTheme: MzTableCellThemeData(rowSpanAlignment: alignment),
            ),
            size: const Size(300, 180),
          );
          await tester.pump();
          return tester.renderObject(find.byType(MzTableNode));
        }

        // 1. Sticky: scroll 90px (3 rows past Engineering's row 0) ->
        // RenderMzTableNode still paints the Engineering paragraph pinned
        // right under the 30px header (around y = 30..60).
        final vSticky = _controller();
        final nodeSticky = await pumpSpan(MzRowSpanAlignment.sticky, vSticky);
        vSticky.jumpTo(90);
        await tester.pump();
        expect(
          nodeSticky,
          paints
            ..something(
              (m, a) =>
                  m == #clipRect &&
                  a.first == const Rect.fromLTRB(0, 30, 120, 180),
            )
            ..paragraph(offset: const Offset(8, 35)),
        );

        // 2. Center: at scroll 0, 5 visible rows (150px tall, y = 30..180)
        // center the paragraph around y = 95 (well past row 0's 30..60!).
        final vCenter = _controller();
        final nodeCenter = await pumpSpan(MzRowSpanAlignment.center, vCenter);
        expect(
          nodeCenter,
          paints
            ..something(
              (m, a) =>
                  m == #clipRect &&
                  a.first == const Rect.fromLTRB(0, 30, 120, 180),
            )
            ..something(
              (m, a) => m == #drawParagraph && (a[1] as Offset).dy > 80,
            ),
        );

        // 3. Top: row 0 paints its own paragraph directly (not overlay).
        final vTop = _controller();
        await pumpSpan(MzRowSpanAlignment.top, vTop);
        expect(renderRow(tester, dataRow(0)), paints..paragraph());
      },
    );

    testWidgets('a merged cell edits over the columns it spans', (
      tester,
    ) async {
      await pumpTable(
        tester,
        MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: 4,
            rowKey: (i) => i,
            indexOfRowKey: (key) => key as int,
          ),
          columns: [
            for (final id in ['a', 'b', 'c'])
              MzColumn(
                id: id,
                width: const MzColumnWidth.fixed(120),
                text: (row) => '$id$row',
                editor: textEditor,
              ),
          ],
          navigation: const MzTableNavigation.cells(),
          editing: MzTableEditing(onEdit: (_) {}),
          mergedCells: MzMergedCells(
            columnSpan: (index, column) =>
                index == 1 && column.id == 'a' ? 2 : 1,
          ),
        ),
      );
      final cell = cellRect(tester, dataRow(1), 'a')!;
      expect(cell.width, 240);
      await tester.tapAt(cell.centerRight - const Offset(10, 0));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      final editor = tester.getRect(editorField);
      expect(editor.left, greaterThanOrEqualTo(cell.left));
      expect(editor.right, lessThanOrEqualTo(cell.right));
      expect(editor.width, greaterThan(120));
    });

    testWidgets('a span stops where a pin starts; positions after it match '
        'the unspanned row', (tester) async {
      await pumpTable(
        tester,
        MzTable(
          delegate: const MzTableBuilderDelegate(rowCount: 4),
          columns: _columns(
            count: 6,
            pin: (i) => i == 5 ? MzColumnPin.trailing : MzColumnPin.none,
          ),
          // Row 1: cell 2 asks for 9 columns; column 5 is pinned.
          mergedCells: MzMergedCells(
            columnSpan: (index, column) => index == 1 && column.id == 2 ? 9 : 1,
          ),
        ),
      );
      final spanned = renderRow(tester, dataRow(1)).debugCellRects;
      final plain = renderRow(tester, dataRow(0)).debugCellRects;
      expect(spanned[2]!.width, 210);
      expect(spanned[5], plain[5]);
      expect(spanned[1], plain[1]);
    });

    // Ported from the legacy
    // test/legacy/cell_row/mz_cell_row_regions_test.dart: a merged
    // cell spans the columns of one region, so it goes on over a column
    // pinned the same way, and stops where a scroll area starts; with and
    // without a column cache.
    for (final cache in [null, 0.0]) {
      for (final second in [
        MzColumnPin.leading,
        MzColumnPin.leadingScrollArea,
      ]) {
        testWidgets('a cell over a ${second.name} column (cache $cache)', (
          tester,
        ) async {
          await pumpTable(
            tester,
            MzTable(
              delegate: const MzTableBuilderDelegate(rowCount: 1),
              header: null,
              columns: [
                for (final (id, pin) in [
                  ('a', MzColumnPin.leading),
                  ('b', second),
                  ('c', MzColumnPin.none),
                ])
                  MzColumn(
                    id: id,
                    width: const MzColumnWidth.fixed(100),
                    pin: pin,
                    cellBuilder: (context, cell) =>
                        SizedBox.expand(key: ValueKey('cell ${cell.column}')),
                  ),
              ],
              pinning: const MzTablePinning(
                leadingExtent: MzPinExtent.pixels(300),
              ),
              performance: cache == null
                  ? const MzTablePerformance()
                  : MzTablePerformance(columnCacheExtent: cache),
              mergedCells: MzMergedCells(
                columnSpan: (index, column) => column.id == 'a' ? 2 : 1,
              ),
            ),
          );
          double width(String id) =>
              tester.getSize(find.byKey(ValueKey('cell $id'))).width;
          if (second == MzColumnPin.leading) {
            expect(width('a'), 200);
            expect(find.byKey(const ValueKey('cell b')), findsNothing);
          } else {
            expect(width('a'), 100);
            expect(width('b'), 100);
          }
        });
      }
    }

    testWidgets('a span stays laid out while any part of it shows', (
      tester,
    ) async {
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await pumpTable(
        tester,
        MzTable(
          delegate: const MzTableBuilderDelegate(rowCount: 4),
          columns: _columns(count: 20),
          horizontalDetails: ScrollableDetails.horizontal(
            controller: horizontal,
          ),
          performance: const MzTablePerformance(columnCacheExtent: 0),
          // Row 1: cell 0 spans 0 to 4 (350 wide).
          mergedCells: MzMergedCells(
            columnSpan: (index, column) => index == 1 && column.id == 0 ? 5 : 1,
          ),
        ),
      );
      horizontal.jumpTo(300);
      await tester.pump();
      expect(renderRow(tester, dataRow(1)).debugCellTexts, contains(0));
      // At 360 column 4, the span's last, is out of reach: the span goes.
      horizontal.jumpTo(360);
      await tester.pump();
      expect(renderRow(tester, dataRow(1)).debugCellTexts, isNot(contains(0)));
    });

    testWidgets('mergesDown and spanRowsWhen decide the runs; each slice '
        'takes its own taps', (tester) async {
      final taps = <String>[];
      await pumpTable(
        tester,
        MzTable(
          delegate: const MzTableBuilderDelegate(rowCount: 6),
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'a$i',
            ),
            MzColumn(
              id: 'b',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'b$i',
              // Rows 0 and 1, then 4 and 5, merge.
              spanRowsWhen: (above, below) =>
                  above.isEven && below == above + 1,
            ),
          ],
          mergedCells: MzMergedCells(
            mergesDown: (index, column) => column.id == 'a' && index < 3,
          ),
          gestures: MzTableGestures(
            onCellTap: (tap) {
              taps.add('${tap.index}:${tap.column}');
              return .forwarded;
            },
          ),
        ),
      );
      List<bool> shows(Object id) => [
        for (var i = 0; i < 6; i++)
          renderRow(tester, dataRow(i)).debugTextRects.containsKey(id),
      ];
      // mergesDown wins over the column's rule for every column.
      expect(shows('a'), [true, false, false, true, true, true]);
      expect(shows('b'), [true, true, true, true, true, true]);
      for (final index in [0, 1, 2]) {
        await tester.tapAt(cellRect(tester, dataRow(index), 'a')!.center);
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(taps, ['0:a', '1:a', '2:a']);
    });

    testWidgets('a selected row tints its slice of a run', (tester) async {
      const fill = Color(0xff00ff00);
      const tint = Color(0xff0000ff);
      await pumpTable(
        tester,
        MzTable(
          delegate: MzTableBuilderDelegate(rowCount: 4, rowKey: (i) => i),
          columns: [
            MzColumn(
              id: 'a',
              spanRows: true,
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'x',
            ),
          ],
          selection: MzTableSelection.rows(
            selected: const MzSelectedRows({1}),
            onChanged: (_) {},
          ),
        ),
        theme: const MzTableThemeData(
          dataRowHeight: 30,
          rowDecoration: WidgetStateProperty.fromMap({
            WidgetState.selected: MzRowDecoration(color: tint),
          }),
          cellTheme: MzTableCellThemeData(rowSpanColor: fill),
        ),
      );
      expect(
        renderRow(tester, dataRow(1)),
        paints
          ..rect(color: tint)
          ..rect(color: fill)
          ..rect(color: tint),
      );
      expect(
        renderRow(tester, dataRow(0)),
        isNot(
          paints
            ..rect(color: fill)
            ..rect(color: tint),
        ),
      );
    });

    testWidgets('an update costs the same joins at any row count', (
      tester,
    ) async {
      Future<int> readsAt(int count) async {
        var reads = 0;
        var version = 0;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable(
                delegate: MzTableBuilderDelegate(
                  rowCount: count,
                  dataVersion: version,
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    spanRows: true,
                    text: (i) {
                      reads++;
                      return '${i ~/ 4}';
                    },
                  ),
                ],
              );
            },
          ),
        );
        reads = 0;
        rebuild(() => version++);
        await tester.pump();
        return reads;
      }

      final small = await readsAt(1000);
      expect(await readsAt(100000), small);
    });

    testWidgets('covered widget cells are not mounted', (tester) async {
      await pumpTable(
        tester,
        MzTable(
          delegate: const MzTableBuilderDelegate(rowCount: 2),
          columns: [
            for (var i = 0; i < 4; i++)
              MzColumn(
                id: 'c$i',
                width: const MzColumnWidth.fixed(100),
                cellBuilder: (context, cell) =>
                    Text('${cell.column}:${cell.row}'),
              ),
          ],
          mergedCells: MzMergedCells(
            columnSpan: (index, column) =>
                index == 1 && column.id == 'c1' ? 3 : 1,
          ),
        ),
      );
      expect(find.text('c1:1'), findsOneWidget);
      expect(find.text('c2:1'), findsNothing);
      expect(find.text('c3:1'), findsNothing);
      expect(find.text('c2:0'), findsOneWidget);
      expect(tester.getSize(find.text('c1:1')).width, lessThanOrEqualTo(300));
      expect(cellRect(tester, dataRow(1), 'c1')!.width, 300);
    });

    testWidgets('covered columns out of the window size no auto-height row', (
      tester,
    ) async {
      String text(int row, int column) =>
          row < 2 && (column == 6 || column == 7)
          ? List.filled(12, 'word').join(' ')
          : 'x';
      await pumpTable(
        tester,
        MzTable(
          delegate: const MzTableBuilderDelegate(rowCount: 3),
          columns: [
            for (var i = 0; i < 10; i++)
              MzColumn(
                id: i,
                width: const MzColumnWidth.fixed(100),
                maxLines: null,
                text: (row) => text(row, i),
              ),
          ],
          performance: const MzTablePerformance(columnCacheExtent: 0),
          // Row 1: cell 5 covers 5, 6 and 7, all out of the window.
          mergedCells: MzMergedCells(
            columnSpan: (index, column) => index == 1 && column.id == 5 ? 3 : 1,
          ),
        ),
        size: const Size(300, 2000),
      );
      final heights = [
        for (var i = 0; i < 3; i++) tester.getSize(dataRow(i)).height,
      ];
      expect(heights[0], greaterThan(heights[2]));
      expect(heights[1], heights[2]);
    });

    testWidgets('a run paints its value in its first row only, the row below '
        'its other cells as plain ones', (tester) async {
      await pumpTable(
        tester,
        MzTable(
          delegate: const MzTableBuilderDelegate(rowCount: 4),
          columns: [
            MzColumn(
              id: 'region',
              spanRows: true,
              width: const MzColumnWidth.fixed(100),
              text: (i) => i < 3 ? 'East' : 'West',
            ),
            MzColumn(
              id: 'qty',
              width: const MzColumnWidth.fixed(100),
              text: (i) => '$i',
            ),
          ],
        ),
      );
      final middle = renderRow(tester, dataRow(1));
      expect(middle.debugTextRects.keys, ['qty']);
      final qty = middle.debugTextRects['qty']!;
      expect(qty.center.dy, closeTo(middle.size.height / 2, 0.5));
      expect(renderRow(tester, dataRow(0)).debugCellTexts['region'], 'East');
    });
  });
  group('reread', () {
    for (final versioned in [true, false]) {
      testWidgets('a value edit splits a run of merged cells with kept '
          'columns (held dataVersion: $versioned)', (tester) async {
        await pumpTable(tester, _Host(versioned: versioned));
        List<bool> shows() => [
          for (var i = 0; i < 6; i++) _shows(tester, i, 'a'),
        ];
        expect(shows(), [true, false, false, true, false, true]);
        final host = tester.state<_HostState>(find.byType(_Host));
        // ignore: invalid_use_of_protected_member, the test calls it as the class does
        host.setState(() => host.values = [1, 1, 1, 1, 2, 3]);
        await tester.pump();
        // Row 3 now continues row 2; row 4 starts a run of its own.
        expect(shows(), [true, false, false, false, true, true]);
      });
    }

    testWidgets('a value edit with an unchanged dataVersion re-reads '
        'mergesDown (the MzMergedCells doc example)', (tester) async {
      final region = ['east', 'east', 'east', 'west'];
      final columns = [
        MzColumn(
          id: 'region',
          width: const MzColumnWidth.fixed(100),
          text: (i) => region[i],
        ),
      ];
      Widget table() => MzTable(
        delegate: MzTableBuilderDelegate(
          rowCount: 4,
          rowKey: (i) => i,
          // Order, kinds and heights never change: the doc allows a held
          // version for a value edit.
          dataVersion: 1,
        ),
        columns: columns,
        mergedCells: MzMergedCells(
          mergesDown: (index, column) =>
              index > 0 && region[index] == region[index - 1],
        ),
      );
      await pumpTable(tester, table());
      List<bool> shows() => [
        for (var i = 0; i < 4; i++) _shows(tester, i, 'region'),
      ];
      expect(shows(), [true, false, false, true]);
      region[1] = 'north';
      await pumpTable(tester, table());
      // Row 1 says north and row 2 east again: both paint their value.
      expect(shows(), [true, true, true, true]);
    });

    testWidgets('a columnSpan answer that changes with kept settings lays the '
        'row out again', (tester) async {
      var wide = false;
      final columns = [
        for (final id in ['a', 'b', 'c'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(80),
            text: (i) => '$id$i',
          ),
      ];
      final merged = MzMergedCells(
        columnSpan: (index, column) =>
            wide && index == 1 && column.id == 'a' ? 3 : 1,
      );
      Widget table() => MzTable(
        delegate: const MzTableBuilderDelegate(rowCount: 4, dataVersion: 1),
        columns: columns,
        mergedCells: merged,
      );
      await pumpTable(tester, table());
      expect(cellRect(tester, dataRow(1), 'a')!.width, 80);
      wide = true;
      await pumpTable(tester, table());
      expect(cellRect(tester, dataRow(1), 'a')!.width, 240);
      expect(_shows(tester, 1, 'b'), isFalse);
    });
  });
  group('vicinity', () {
    test('a vicinity is equal by row, column id and row key', () {
      const cell = MzTableVicinity(row: 2, column: 'name', rowKey: 7);
      expect(cell, const MzTableVicinity(row: 2, column: 'name', rowKey: 7));
      expect(
        cell.hashCode,
        const MzTableVicinity(row: 2, column: 'name', rowKey: 7).hashCode,
      );
      expect(cell, isNot(const MzTableVicinity(row: 3, column: 'name')));
      expect(cell, isNot(const MzTableVicinity(row: 2, column: 'age')));
      expect(cell, isNot(const MzTableVicinity(row: 2, column: 'name')));
      expect(
        cell.toString(),
        'MzTableVicinity(row: 2, column: name, rowKey: 7)',
      );
    });

    test('a vicinity asserts a row before the header (-1)', () {
      expect(() => MzTableVicinity(row: -2, column: 0), throwsAssertionError);
      // The header row's cell, as MzCellPosition.header (the table's hover).
      expect(const MzTableVicinity(row: -1, column: 0).row, -1);
    });
  });
  group('window', () {
    testWidgets('mounts the visible window, cache and pinned cells only', (
      tester,
    ) async {
      final log = _Log();
      await tester.pumpWidget(_host(_row(log, controller: _controller())));
      // Body viewport 400 + 100 cache: s1 (spans 0-200), s3, s4, s5 (spans
      // 400-600) start before 500; covered s2 is never mounted.
      expect(log.created.toSet(), {
        's0:r',
        's99:r',
        's1:r',
        's3:r',
        's4:r',
        's5:r',
      });
    });

    testWidgets('positions and widths match an eager row while scrolled', (
      tester,
    ) async {
      final windowedLog = _Log();
      final eagerLog = _Log();
      final windowed = _controller();
      final eager = _controller();
      await tester.pumpWidget(
        _host(
          _row(windowedLog, controller: windowed, item: 'w'),
          second: _row(
            eagerLog,
            controller: eager,
            cacheExtent: null,
            item: 'e',
          ),
        ),
      );
      for (final offset in [
        0.0,
        250.0,
        4321.0,
        5500.0,
        9000.0,
        4400.0,
        120.0,
      ]) {
        windowed.jumpTo(offset);
        eager.jumpTo(offset);
        await tester.pump();
        var compared = 0;
        for (var i = 0; i < 100; i++) {
          if (find.text('s$i:w').evaluate().isEmpty) continue;
          final w = _rect(tester, 's$i:w');
          final e = _rect(tester, 's$i:e');
          expect(
            (w.left, w.width),
            (e.left, e.width),
            reason: 's$i at $offset',
          );
          compared++;
        }
        expect(compared, greaterThan(4));
      }
    });

    testWidgets('scrolling mounts new cells without rebuilding kept ones', (
      tester,
    ) async {
      final log = _Log();
      final controller = _controller();
      await tester.pumpWidget(_host(_row(log, controller: controller)));
      log.built.clear();
      controller.jumpTo(2 * _width);
      await tester.pump();
      expect(log.built, ['s7:r']);
      expect(log.disposed, isEmpty);
      controller.jumpTo(10 * _width);
      await tester.pump();
      expect(log.disposed, containsAll(['s1:r', 's3:r', 's4:r']));
      expect(find.text('s0:r'), findsOneWidget);
      expect(find.text('s99:r'), findsOneWidget);
    });

    testWidgets('a rebuilt row keeps the state of mounted cells', (
      tester,
    ) async {
      final log = _Log();
      final controller = _controller();
      await tester.pumpWidget(_host(_row(log, controller: controller)));
      controller.jumpTo(3000);
      await tester.pump();
      final created = log.created.length;
      await tester.pumpWidget(_host(_row(log, controller: controller)));
      expect(log.created.length, created);
      expect(log.disposed, isNot(contains('s29:r')));
    });

    testWidgets('a resize moves the window and its cells', (tester) async {
      final log = _Log();
      final controller = _controller();
      await tester.pumpWidget(_host(_row(log, controller: controller)));
      expect(tester.getTopLeft(find.text('s3:r')).dx, 300);
      // The app builds the row with the new width.
      await tester.pumpWidget(
        _host(_row(log, controller: controller, firstWidth: 400)),
      );
      // The first span grows to 500, pushing s3 out of the cache range.
      expect(find.text('s3:r'), findsNothing);
      expect(_rect(tester, 's1:r').width, 500);
    });

    testWidgets('rebuilding the row refreshes mounted cells', (tester) async {
      final log = _Log();
      final controller = _controller();
      await tester.pumpWidget(_host(_row(log, controller: controller)));
      await tester.pumpWidget(
        _host(_row(log, controller: controller, item: 's')),
      );
      expect(find.text('s3:s'), findsOneWidget);
      expect(find.text('s3:r'), findsNothing);
    });

    testWidgets('taps reach windowed spans', (tester) async {
      final log = _Log();
      final controller = _controller();
      await tester.pumpWidget(_host(_row(log, controller: controller)));
      controller.jumpTo(3000);
      await tester.pump();
      await tester.tap(find.text('s31:r'));
      expect(log.tapped, ['s31:r']);
      // The span before it, half scrolled under the pinned s0.
      expect(_rect(tester, 's29:r').width, 200);
    });

    testWidgets('auto-height rows mount every cell', (tester) async {
      final log = _Log();
      await tester.pumpWidget(
        _host(_row(log, controller: _controller(), fixedHeight: false)),
      );
      // 100 columns less the 24 that spans cover.
      expect(log.created, hasLength(76));
    });

    test(
      'startsOf bounds-checks row index and mergesUp checks details & pending',
      () {
        int span(int row, MzColumn col) => col.id == 'a' ? 2 : 1;
        bool down(int row, MzColumn col) => col.id == 'a';
        final s1 = MzMergedCells(columnSpan: span, mergesDown: down);
        final s2 = MzMergedCells(columnSpan: span, mergesDown: down);
        expect(s1, s2);
        expect(s1.hashCode, s2.hashCode);
        final props = DiagnosticPropertiesBuilder();
        s1.debugFillProperties(props);
        expect(
          props.properties.map((p) => p.name),
          containsAll(['columnSpan', 'mergesDown']),
        );

        final cols = [
          MzColumn(
            id: 'a',
            spanRows: true,
            value: (r) => r < 2 ? 'same' : 'diff',
          ),
          MzColumn(id: 'b', text: (r) => 'b$r'),
        ];
        final delegate = MzTableBuilderDelegate(rowCount: 3, rowKey: (i) => i);
        final g = MzCellGeometry(
          s1,
          delegate,
          cols,
          expandedDetails: const {0},
          editing: const MzTableEditing(
            pending: {
              1: {'a': 'diff'},
            },
          ),
        );
        expect(g.startsOf(-1), isNull);
        expect(g.startsOf(3), isNull);
        expect(g.startsOf(0), [0, 0]);
        expect(g.hashCode, isA<int>());
        // Expanded detail panel on row 0 breaks merge up into row 1.
        expect(g.mergesUp(1, cols[0]), isFalse);
        // Without mergesDown override, pending values drive spanRows matching.
        final gPending = MzCellGeometry(
          null,
          delegate,
          cols,
          editing: const MzTableEditing(
            pending: {
              1: {'a': 'diff'},
            },
          ),
        );
        expect(gPending.mergesUp(2, cols[0]), isTrue);
        expect(gPending.mergesUp(1, cols[0]), isFalse);

        // Pinned leading and trailing row boundaries break mergesUp runs.
        final pinnedPlan = MzColumnPlan(
          [
            MzColumn(id: 'a', spanRows: true, value: (_) => 'same'),
            MzColumn(id: 'b', text: (r) => 'b$r'),
          ],
          pinning: const MzTablePinning(
            leadingRowCount: 2,
            trailingRowCount: 2,
          ),
        );
        final sixRows = MzTableBuilderDelegate(rowCount: 6, rowKey: (i) => i);
        final gPinned = MzCellGeometry.maybeOf(null, sixRows, pinnedPlan)!;
        final colA = pinnedPlan.leaves.first;
        expect(gPinned.mergesUp(1, colA), isTrue); // pinned 0 & 1
        expect(gPinned.mergesUp(2, colA), isFalse); // leading -> body boundary
        expect(gPinned.mergesUp(3, colA), isTrue); // body 2 & 3
        expect(gPinned.mergesUp(4, colA), isFalse); // body -> trailing boundary
        expect(gPinned.mergesUp(5, colA), isTrue); // trailing 4 & 5
      },
    );

    for (final align in [
      MzRowSpanAlignment.sticky,
      MzRowSpanAlignment.center,
    ]) {
      testWidgets(
        'pinned leading and trailing rows sharing values with body paint '
        'their labels under ${align.name} alignment',
        (tester) async {
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 6,
              rowKey: (i) => i,
              itemExtent: 30,
              pinning: const MzTablePinning(
                leadingRowCount: 1,
                trailingRowCount: 1,
              ),
              columns: [
                MzColumn(
                  id: 'region',
                  title: 'Region',
                  spanRows: true,
                  width: const MzColumnWidth.fixed(120),
                  text: (_) => 'North',
                ),
                MzColumn(
                  id: 'name',
                  title: 'Name',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'Row $i',
                ),
              ],
            ),
            theme: MzTableThemeData(
              cellTheme: MzTableCellThemeData(rowSpanAlignment: align),
            ),
            size: const Size(300, 260),
          );
          // Single pinned leading row (0) and trailing row (5) do not merge
          // into body rows (1..4), so they paint their own label cleanly.
          expect(
            renderRow(tester, dataRow(0)).debugTextRects['region'],
            isNotNull,
          );
          expect(
            renderRow(tester, dataRow(5)).debugTextRects['region'],
            isNotNull,
          );
          expect(renderRow(tester, dataRow(0)), paints..paragraph());
          expect(renderRow(tester, dataRow(5)), paints..paragraph());

          // Two pinned leading rows (0, 1) and two pinned trailing rows (4, 5)
          // sharing values paint via MzTableNode's span overlay (not clipped
          // out by bodyTop/bodyBottom).
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 6,
              rowKey: (i) => i,
              itemExtent: 30,
              pinning: const MzTablePinning(
                leadingRowCount: 2,
                trailingRowCount: 2,
              ),
              columns: [
                MzColumn(
                  id: 'region',
                  title: 'Region',
                  spanRows: true,
                  width: const MzColumnWidth.fixed(120),
                  text: (_) => 'North',
                ),
                MzColumn(
                  id: 'name',
                  title: 'Name',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'Row $i',
                ),
              ],
            ),
            theme: MzTableThemeData(
              cellTheme: MzTableCellThemeData(rowSpanAlignment: align),
            ),
            size: const Size(300, 260),
          );
          final node = find.byType(MzTableNode);
          // 3 distinct span runs: leading (0..1), body (2..3), trailing (4..5).
          expect(
            node,
            paints
              ..paragraph()
              ..paragraph()
              ..paragraph(),
          );
        },
      );

      testWidgets(
        'autoHeight header + leadingRowCount clips unified row-span text '
        'below pinned leading data rows ($align)',
        (tester) async {
          final vScroll = ScrollController();
          addTearDown(vScroll.dispose);
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 15,
              rowKey: (i) => i,
              itemExtent: 36,
              verticalDetails: ScrollableDetails.vertical(controller: vScroll),
              header: const MzTableHeader(autoHeight: true),
              pinning: const MzTablePinning(leadingRowCount: 1),
              columns: [
                MzColumn(
                  id: 'region',
                  title: 'Very Long Wrapping Header Title That Grows Tall',
                  headerMaxLines: 4,
                  spanRows: true,
                  width: const MzColumnWidth.fixed(90),
                  text: (i) => i == 0 ? 'Pinned' : 'BodySpan',
                ),
                MzColumn(
                  id: 'name',
                  title: 'Name',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'Row $i',
                ),
              ],
            ),
            theme: MzTableThemeData(
              headerTheme: const MzTableRowThemeData(height: 36),
              cellTheme: MzTableCellThemeData(rowSpanAlignment: align),
            ),
            size: const Size(240, 260),
          );
          final leadingBottom = tester.getBottomLeft(dataRow(0)).dy;
          // Auto-height header grew taller than declared 36, pushing row 0
          // past 36 + 36 = 72.
          expect(leadingBottom, greaterThan(72));

          // Scroll body rows so BodySpan slides underneath pinned row 0.
          vScroll.jumpTo(54);
          await tester.pump();

          final clips = <Rect>[];
          expect(
            find.byType(MzTableNode),
            paints..everything((method, args) {
              if (method == #clipRect) clips.add(args[0] as Rect);
              return true;
            }),
          );
          expect(clips, isNotEmpty);
          final spanClip = clips.last;
          expect(
            spanClip.top,
            greaterThanOrEqualTo(leadingBottom - 0.5),
            reason:
                'unified body span clip top (${spanClip.top}) must not bleed '
                'over pinned leading row bottom ($leadingBottom)',
          );
        },
      );

      testWidgets(
        'leadingRowCount with expanded MzRowDetails clips unified body '
        'row-span text strictly below the detail panel ($align)',
        (tester) async {
          final vScroll = ScrollController();
          addTearDown(vScroll.dispose);
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 15,
              rowKey: (i) => i,
              itemExtent: 36,
              verticalDetails: ScrollableDetails.vertical(controller: vScroll),
              pinning: const MzTablePinning(leadingRowCount: 1),
              rowDetails: MzRowDetails(
                expanded: const {0},
                builder: (_, _) =>
                    const SizedBox(key: Key('lead-detail'), height: 80),
              ),
              columns: [
                MzColumn(
                  id: 'region',
                  title: 'Region',
                  spanRows: true,
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => i == 0 ? 'PinnedLead' : 'BodySpan',
                ),
                MzColumn(
                  id: 'name',
                  title: 'Name',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'Row $i',
                ),
              ],
            ),
            theme: MzTableThemeData(
              cellTheme: MzTableCellThemeData(rowSpanAlignment: align),
            ),
            size: const Size(240, 320),
          );

          final row0Bottom = tester.getBottomLeft(dataRow(0)).dy;
          final detailBottom = tester
              .getBottomLeft(find.byKey(const Key('lead-detail')))
              .dy;
          expect(detailBottom, greaterThanOrEqualTo(row0Bottom + 80 - 0.5));

          void checkClipTop() {
            final clips = <Rect>[];
            expect(
              find.byType(MzTableNode),
              paints..everything((method, args) {
                if (method == #clipRect) clips.add(args[0] as Rect);
                return true;
              }),
            );
            expect(clips, isNotEmpty);
            final spanClip = clips.last;
            expect(
              spanClip.top,
              greaterThanOrEqualTo(detailBottom - 0.5),
              reason:
                  'unified body span clip top (${spanClip.top}) must be '
                  'strictly below pinned leading detail bottom ($detailBottom)',
            );
          }

          checkClipTop();
          vScroll.jumpTo(54);
          await tester.pump();
          checkClipTop();
        },
      );

      testWidgets(
        'trailingRowCount with expanded MzRowDetails clips unified body '
        'row-span text above the pinned trailing row ($align)',
        (tester) async {
          final vScroll = ScrollController();
          addTearDown(vScroll.dispose);
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 15,
              rowKey: (i) => i,
              itemExtent: 36,
              verticalDetails: ScrollableDetails.vertical(controller: vScroll),
              pinning: const MzTablePinning(trailingRowCount: 1),
              rowDetails: MzRowDetails(
                expanded: const {14},
                builder: (_, _) => const SizedBox(height: 80),
              ),
              columns: [
                MzColumn(
                  id: 'region',
                  title: 'Region',
                  spanRows: true,
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => i == 14 ? 'PinnedTail' : 'BodySpan',
                ),
                MzColumn(
                  id: 'name',
                  title: 'Name',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'Row $i',
                ),
              ],
            ),
            theme: MzTableThemeData(
              cellTheme: MzTableCellThemeData(rowSpanAlignment: align),
            ),
            size: const Size(240, 260),
          );
          final trailingTop = tester.getTopLeft(dataRow(14)).dy;
          // Expanded MzRowDetails (80 px) pushes trailing row 14 well above
          // the declared single-row bottom inset (260 - 36 = 224).
          expect(trailingTop, lessThan(224));

          void checkClipBottom() {
            final clips = <Rect>[];
            expect(
              find.byType(MzTableNode),
              paints..everything((method, args) {
                if (method == #clipRect) clips.add(args[0] as Rect);
                return true;
              }),
            );
            expect(clips, isNotEmpty);
            final spanClip = clips.last;
            expect(
              spanClip.bottom,
              lessThanOrEqualTo(trailingTop + 0.5),
              reason:
                  'unified body span clip bottom (${spanClip.bottom}) must '
                  'not paint over trailing pinned row top ($trailingTop)',
            );
          }

          checkClipBottom();
          vScroll.jumpTo(54);
          await tester.pump();
          checkClipBottom();
        },
      );

      testWidgets(
        'unified body row-span clip excludes trailing pinned row top padding '
        '($align)',
        (tester) async {
          final vScroll = ScrollController();
          addTearDown(vScroll.dispose);
          const topPad = 16.0;
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 15,
              rowKey: (i) => i,
              itemExtent: 36,
              verticalDetails: ScrollableDetails.vertical(controller: vScroll),
              pinning: const MzTablePinning(trailingRowCount: 1),
              style: MzTableStyle(
                row: (i) => i == 14
                    ? const MzRowStyle(padding: EdgeInsets.only(top: topPad))
                    : null,
              ),
              columns: [
                MzColumn(
                  id: 'region',
                  title: 'Region',
                  spanRows: true,
                  width: const MzColumnWidth.fixed(100),
                  text: (i) => i == 14 ? 'PinnedTail' : 'BodySpan',
                ),
                MzColumn(
                  id: 'name',
                  title: 'Name',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'Row $i',
                ),
              ],
            ),
            theme: MzTableThemeData(
              cellTheme: MzTableCellThemeData(rowSpanAlignment: align),
            ),
            size: const Size(240, 260),
          );
          final trailingRowTop = tester.getTopLeft(dataRow(14)).dy;
          final expectedShapeTop = trailingRowTop - topPad;

          void checkClipBottom() {
            final clips = <Rect>[];
            expect(
              find.byType(MzTableNode),
              paints..everything((method, args) {
                if (method == #clipRect) clips.add(args[0] as Rect);
                return true;
              }),
            );
            expect(clips, isNotEmpty);
            final spanClip = clips.last;
            expect(
              spanClip.bottom,
              lessThanOrEqualTo(expectedShapeTop + 0.5),
              reason:
                  'unified body span clip bottom (${spanClip.bottom}) must '
                  'stop above trailing pinned row top padding '
                  '($expectedShapeTop, row top $trailingRowTop)',
            );
          }

          checkClipBottom();
          vScroll.jumpTo(54);
          await tester.pump();
          checkClipBottom();
        },
      );

      testWidgets(
        'editing row 0 of a row span does not paint a duplicate stale label '
        'on row 1 below the open editor ($align)',
        (tester) async {
          final controller = MzTableController();
          addTearDown(controller.dispose);
          await pumpTable(
            tester,
            MzTable.builder(
              rowCount: 5,
              rowKey: (i) => i,
              itemExtent: 40,
              controller: controller,
              navigation: const MzTableNavigation.cells(),
              editing: MzTableEditing(onEdit: (_) {}),
              columns: [
                MzColumn(
                  id: 'group',
                  title: 'Group',
                  spanRows: true,
                  width: const MzColumnWidth.fixed(140),
                  text: (i) => i < 3 ? 'Alpha' : 'Beta',
                  editor: (_, _, _) => const SizedBox(key: Key('span-editor')),
                ),
                MzColumn(
                  id: 'name',
                  title: 'Name',
                  width: const MzColumnWidth.fixed(120),
                  text: (i) => 'Row $i',
                ),
              ],
            ),
            theme: MzTableThemeData(
              cellTheme: MzTableCellThemeData(rowSpanAlignment: align),
            ),
            size: const Size(300, 300),
          );

          final row0Top = tester.getTopLeft(dataRow(0)).dy;
          final row1Top = tester.getTopLeft(dataRow(1)).dy;
          final row3Top = tester.getTopLeft(dataRow(3)).dy;

          List<double> groupSpanParagraphYs() {
            final ys = <double>[];
            expect(
              find.byType(MzTableNode),
              paints..everything((method, args) {
                if (method == #drawParagraph) {
                  final off = args[1] as Offset;
                  if (off.dx < 140 && off.dy >= row0Top) ys.add(off.dy);
                }
                return true;
              }),
            );
            return ys;
          }

          // Before editing: 2 merged spans painted ('Alpha' in 0..2,
          // 'Beta' in 3..4).
          final before = groupSpanParagraphYs();
          expect(before, hasLength(2));
          expect(before[0], inInclusiveRange(row0Top, row3Top));
          expect(before[1], greaterThanOrEqualTo(row3Top));

          // Open inline editor on row 0 of 'Alpha' span.
          final cell = cellRect(tester, dataRow(0), 'group')!;
          await tester.tapAt(cell.center);
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
          await tester.pump();
          expect(find.byKey(const Key('span-editor')), findsOneWidget);

          // Rows 1..2 of the 'Alpha' span must NOT paint a duplicate stale
          // label beneath the open editor, while 'Beta' (rows 3..4) still
          // paints cleanly.
          final after = groupSpanParagraphYs();
          expect(
            after.where((y) => y >= row1Top && y < row3Top),
            isEmpty,
            reason: 'duplicate stale label painted on rows 1..2: $after',
          );
          expect(
            after.where((y) => y >= row3Top),
            hasLength(1),
            reason: 'subsequent Beta span should still paint: $after',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump();
        },
      );
    }
  });
}
