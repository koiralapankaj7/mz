// Consolidated tests for theme/mz_table_border_test.dart.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';

import '../support/cost_probe.dart';
import '../support/grouped_rows.dart';
import '../support/table_harness.dart';

// ---- core (mz_table_border_test.dart) ----
// MzTableBorder: the table's lines, a value. The legacy file's painted
// cases return with the row render object.

// ---- lines (mz_table_border_lines_test.dart) ----
// MzTableBorder on the table: column dividers between cells, a column's
// own divider, the row, header and footer lines, the surface's outline,
// the theme's border, and the pinned lines and shadow.
//
// The port of test/legacy/theme/mz_table_border_test.dart (rows by
// index). The legacy tests pumped a stand-alone MzCellRow with a look, or
// read the row widget's look; the new rows take the table's resolved
// theme, so each test pumps a table with the border and reads what its
// rows paint; a merged cell is MzMergedCells.columnSpan.

const _line = BorderSide(color: Color(0xffabcdef));

List<MzColumn> _columns() => [
  for (final id in ['a', 'b', 'c'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(100),
      headerBuilder: (_) => Text('h$id'),
      cellBuilder: (_, v) => Text('$id${v.row}'),
    ),
];

MzColumn _column(String id, {BorderSide? divider, bool painted = false}) =>
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(100),
      text: painted ? (i) => '$id$i' : null,
      cellBuilder: painted ? null : (_, v) => Text('$id${v.row}'),
      divider: divider,
    );

Widget _host(Widget child) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 300, height: 300, child: child),
  ),
);

/// A one-row table of [columns] with [border], 40 px rows.
Widget _table(
  List<MzColumnNode> columns, {
  MzTableBorder? border,
  ScrollController? horizontal,
  MzMergedCells? mergedCells,
}) => _host(
  MzTableTheme.merge(
    data: MzTableThemeData(dataRowHeight: 40, border: border),
    child: MzTable.builder(
      rowCount: 1,
      rowKey: (i) => i,
      header: null,
      // The legacy rows' fixed height (a widget cell would grow the row to
      // its text, 48 px in the fallback style of an app without Material).
      itemExtent: 40,
      columns: columns,
      mergedCells: mergedCells,
      horizontalDetails: ScrollableDetails.horizontal(controller: horizontal),
    ),
  ),
);

// ---- relayout (mz_table_border_relayout_test.dart) ----
// Which MzTableBorder changes lay a row out again.
//
// The port of legacy/cell_row/mz_row_look_test.dart "only the region-end
// lines lay a row out again". The legacy rows reserved the region-end
// line in their layout (MzRowLook.laysOutDifferently); the new rows paint
// every line over cells laid out without them, so a border change of any
// kind (a column line, the outer lines, the pin line, the region ends,
// the gap line, the row line) repaints the rows and lays none out. A new
// row height still lays them out. The tables have no header: a header
// row builds its widget cells in its layout, as LayoutBuilder does, so a
// table built again lays it out again whatever changed.

const _relayoutLine = BorderSide(color: Color(0xffabcdef));
const _other = BorderSide(color: Color(0xff123456), width: 2);

// One table widget for every pump, as an app's theme changes above an
// unchanged table: new columns or rows would lay the rows out anyway.
final List<MzColumn> _relayoutColumns = [
  MzColumn(
    id: 'a',
    width: const MzColumnWidth.fixed(80),
    pin: MzColumnPin.leading,
    text: (i) => 'a$i',
  ),
  for (final id in ['b', 'c'])
    MzColumn(
      id: id,
      width: const MzColumnWidth.fixed(80),
      text: (i) => '$id$i',
    ),
];

final Widget _tableWidget = MzTable.builder(
  rowCount: 4,
  rowKey: (i) => i,
  header: null,
  columns: _relayoutColumns,
);

Widget _relayoutTable(MzTableBorder border, {double rowHeight = 40}) =>
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 300,
          child: MzTableTheme.merge(
            data: MzTableThemeData(dataRowHeight: rowHeight, border: border),
            child: _tableWidget,
          ),
        ),
      ),
    );

// ---- sides (mz_table_border_sides_test.dart) ----
// MzTableBorder's second sides: rowTop, headerTop and outerColumns, on
// the table, and copyWith.
//
// The port of test/legacy/theme/mz_table_border_test.dart (rows by
// index). The legacy rows carried their lines as a decoration border; the
// new rows paint them (the row's top line, then its bottom line), so the
// tests read what a row paints. The group rows are a grouped delegate's
// (MzTableGrouping), read by index.

const _red = BorderSide(color: Color(0xffff0000));
const _green = BorderSide(color: Color(0xff00ff00));
const _blue = BorderSide(color: Color(0xff0000ff));
const _gray = BorderSide(color: Color(0xff888888));

const _sales = [(1, 'East'), (2, 'East'), (3, 'West')];

Widget _app(MzTableBorder border) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 400,
        child: MzTableTheme(
          data: MzTableThemeData(dataRowHeight: 40, border: border),
          child: MzTable.builder(
            rowCount: _sales.length,
            rowKey: (i) => _sales[i].$1,
            columns: [
              MzColumn(
                id: 'region',
                width: const MzColumnWidth.fixed(120),
                text: (i) => _sales[i].$2,
              ),
              MzColumn(
                id: 'id',
                width: const MzColumnWidth.fixed(80),
                text: (i) => '#${_sales[i].$1}',
              ),
            ],
          ),
        ),
      ),
    ),
  ),
);

/// East (2 rows) and West (1 row), group rows and data rows.
Future<void> _grouped(WidgetTester tester, MzTableBorder border) => pumpGrouped(
  tester,
  MzTable(
    delegate: GroupedRows([
      tableGroup('East', count: 2),
      'a',
      'b',
      tableGroup('West'),
      'c',
    ], keyOf: (e) => e),
    columns: [
      MzColumn(
        id: 'region',
        width: const MzColumnWidth.fixed(120),
        text: (i) => 'r$i',
      ),
    ],
    header: null,
    grouping: const MzTableGrouping(),
  ),
  theme: MzTableThemeData(dataRowHeight: 40, border: border),
);

/// The row's top line, then its bottom line, as the row paints them.
PaintPattern _lines(Size size, {BorderSide? top, BorderSide? bottom}) {
  final pattern = paints;
  if (top != null) {
    pattern.rect(
      rect: Rect.fromLTWH(0, 0, size.width, top.width),
      color: top.color,
    );
  }
  if (bottom != null) {
    pattern.rect(
      rect: Rect.fromLTWH(0, size.height - bottom.width, size.width, 1),
      color: bottom.color,
    );
  }
  return pattern;
}

void main() {
  group('core', () {
    const side = BorderSide(width: 2);

    test('a border is equal by its lines', () {
      expect(
        const MzTableBorder(row: side, column: side),
        const MzTableBorder(row: side, column: side),
      );
      expect(const MzTableBorder(row: side), isNot(const MzTableBorder()));
    });

    test('lerp blends set lines and switches unset ones at the middle', () {
      final half = MzTableBorder.lerp(
        const MzTableBorder(row: BorderSide(width: 2)),
        const MzTableBorder(row: BorderSide(width: 4)),
        0.5,
      );
      expect(half?.row?.width, 3);
      expect(
        MzTableBorder.lerp(const MzTableBorder(row: side), null, 0.4)?.row,
        side,
      );
      expect(MzTableBorder.lerp(null, null, 0.5), isNull);
    });
  });
  group('lines', () {
    group('pins', () {
      testWidgets('pin dividers paint at each pinned inner edge', (
        tester,
      ) async {
        await tester.pumpWidget(
          _table([
            for (final (id, pin) in [
              ('a', MzColumnPin.leading),
              ('b', MzColumnPin.none),
              ('c', MzColumnPin.trailing),
            ])
              MzColumn(id: id, width: const MzColumnWidth.fixed(100), pin: pin),
          ], border: const MzTableBorder(pinned: _line)),
        );
        expect(
          tester.renderObject(dataRow(0)),
          paints
            ..line(p1: const Offset(99.5, 0), p2: const Offset(99.5, 40))
            ..line(p1: const Offset(200.5, 0), p2: const Offset(200.5, 40)),
        );
      });

      testWidgets('the table passes pinned lines and the pin shadow', (
        tester,
      ) async {
        const shadow = MzPinShadow(width: 3);
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await tester.pumpWidget(
          _host(
            MzTableTheme(
              data: const MzTableThemeData(
                pinTheme: MzTablePinThemeData(shadow: shadow),
              ),
              child: MzTableTheme.merge(
                data: const MzTableThemeData(
                  dataRowHeight: 40,
                  border: MzTableBorder(pinned: _line),
                ),
                child: MzTable.builder(
                  rowCount: 1,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: horizontal,
                  ),
                  columns: [
                    const MzColumn(
                      id: 'p',
                      width: MzColumnWidth.fixed(100),
                      pin: MzColumnPin.leading,
                    ),
                    ..._columns(),
                  ],
                ),
              ),
            ),
          ),
        );
        // Scrolled under the pin: the theme's shadow, then its line.
        horizontal.jumpTo(50);
        await tester.pump();
        expect(
          tester.renderObject(dataRow(0)),
          paints
            ..rect(rect: const Rect.fromLTWH(100, 0, 3, 40))
            ..line(p1: const Offset(99.5, 0), color: _line.color),
        );
      });
    });

    testWidgets('column dividers paint between cells, not at the edge', (
      tester,
    ) async {
      await tester.pumpWidget(
        _table(_columns(), border: const MzTableBorder(column: _line)),
      );
      final row = tester.renderObject(dataRow(0));
      expect(
        row,
        paints
          ..line(p1: const Offset(99.5, 0), p2: const Offset(99.5, 40))
          ..line(p1: const Offset(199.5, 0), p2: const Offset(199.5, 40)),
      );
      expect(row, isNot(paints..line(p1: const Offset(299.5, 0))));
    });

    testWidgets('a column divider replaces the row line at its cells', (
      tester,
    ) async {
      const own = BorderSide(color: Color(0xff123456), width: 2);
      MzColumn column(String id, [BorderSide? divider]) =>
          _column(id, divider: divider);
      MzColumn paintedColumn(String id, [BorderSide? divider]) =>
          _column(id, divider: divider, painted: true);
      Future<RenderObject> pump(
        List<MzColumn> columns, {
        BorderSide? line = _line,
        MzMergedCells? mergedCells,
      }) async {
        await tester.pumpWidget(
          _table(
            columns,
            border: MzTableBorder(column: line),
            mergedCells: mergedCells,
          ),
        );
        return tester.renderObject(dataRow(0));
      }

      // a draws none, b its own line, c (at the row's end) none.
      var row = await pump([
        column('a', BorderSide.none),
        column('b', own),
        column('c', own),
      ]);
      expect(row, paintsExactlyCountTimes(#drawLine, 1));
      expect(
        row,
        paints..line(
          p1: const Offset(199, 0),
          p2: const Offset(199, 40),
          color: own.color,
          strokeWidth: 2,
        ),
      );

      // Painted cells too.
      row = await pump([
        paintedColumn('a', BorderSide.none),
        paintedColumn('b', own),
        paintedColumn('c', own),
      ]);
      expect(row, paintsExactlyCountTimes(#drawLine, 1));
      expect(row, paints..line(p1: const Offset(199, 0), color: own.color));

      // Without a row line a column still draws its own.
      row = await pump([
        column('a', own),
        column('b'),
        column('c'),
      ], line: null);
      expect(row, paintsExactlyCountTimes(#drawLine, 1));
      expect(row, paints..line(p1: const Offset(99, 0), color: own.color));

      // A merged cell draws the divider of the last column it covers.
      row = await pump(
        [column('a', own), column('b', BorderSide.none), column('c')],
        mergedCells: MzMergedCells(
          columnSpan: (_, column) => column.id == 'a' ? 2 : 1,
        ),
      );
      expect(row, paintsExactlyCountTimes(#drawLine, 0));
    });

    test('MzTableBorder constructors', () {
      const all = MzTableBorder.all(_line);
      expect([
        all.column,
        all.row,
        all.header,
        all.footer,
      ], everyElement(_line));
      const horizontal = MzTableBorder.horizontal(_line);
      expect(horizontal.column, isNull);
      expect(horizontal.row, _line);
      const vertical = MzTableBorder.vertical(_line);
      expect((vertical.column, vertical.row), (_line, null));
      expect(const MzTableBorder.all(_line), all);
    });

    testWidgets('the table applies row, header and footer lines', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          MzTableTheme.merge(
            data: const MzTableThemeData(
              dataRowHeight: 40,
              border: MzTableBorder.all(_line),
            ),
            child: MzTable.builder(
              columns: _columns(),
              rowCount: 2,
              rowKey: (i) => i,
              footer: MzTableFooter(
                cellBuilder: (_, column) => Text('f${column.id}'),
              ),
            ),
          ),
        ),
      );
      // Every row draws the column lines.
      for (final row in [headerRow(), dataRow(0), dataRow(1), footerRow()]) {
        expect(
          tester.renderObject(row),
          paints..line(p1: const Offset(99.5, 0), color: _line.color),
        );
      }
      PaintPattern bottom(RenderBox row) => paints
        ..rect(
          rect: Rect.fromLTWH(0, row.size.height - 1, row.size.width, 1),
          color: _line.color,
        );
      PaintPattern top(RenderBox row) => paints
        ..rect(
          rect: Rect.fromLTWH(0, 0, row.size.width, 1),
          color: _line.color,
        );
      for (final row in [dataRow(0), dataRow(1), headerRow()]) {
        final box = renderRow(tester, row);
        expect(box, bottom(box));
      }
      final footer = renderRow(tester, footerRow());
      expect(footer, top(footer));
    });

    testWidgets('a rounded, outlined surface clips the rows and draws its '
        'outline over them', (tester) async {
      Future<void> pump(ShapeBorder? shape) => tester.pumpWidget(
        _host(
          MzTableTheme.merge(
            data: MzTableThemeData(
              color: Colors.white,
              shape: shape,
              headerTheme: const MzTableRowThemeData(
                decoration: MzRowDecoration(color: Color(0xfff3f3f6)),
              ),
            ),
            child: MzTable.builder(
              columns: _columns(),
              rowCount: 2,
              rowKey: (i) => i,
            ),
          ),
        ),
      );

      final table = find.byType(MzTable);

      await pump(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: _line,
        ),
      );
      // The fill, the rows clipped to the shape, then the outline over them.
      expect(
        table,
        paints
          ..rrect(color: Colors.white)
          ..drrect(color: _line.color)
          ..clipPath()
          ..drrect(color: _line.color),
      );

      // A fill alone keeps the single surface decoration.
      await pump(null);
      expect(table, paints..rect(color: Colors.white));
      expect(table, paintsExactlyCountTimes(#clipPath, 0));
      expect(table, paintsExactlyCountTimes(#drawDRRect, 0));
    });

    testWidgets('the theme border applies without a table border', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          MzTableTheme(
            data: const MzTableThemeData(border: MzTableBorder.vertical(_line)),
            child: MzTableTheme.merge(
              data: const MzTableThemeData(dataRowHeight: 40),
              child: MzTable.builder(
                columns: _columns(),
                rowCount: 1,
                rowKey: (i) => i,
              ),
            ),
          ),
        ),
      );
      final row = tester.renderObject(dataRow(0));
      expect(row, paints..line(p1: const Offset(99.5, 0), color: _line.color));
      // No row line: the vertical border has none, and the row no decoration.
      expect(row, paintsExactlyCountTimes(#drawRect, 0));
    });
  });
  group('relayout', () {
    Future<FrameWork> change(
      WidgetTester tester,
      MzTableBorder from,
      MzTableBorder to, {
      double rowHeight = 40,
    }) async {
      await tester.pumpWidget(_relayoutTable(from));
      final work = FrameWork();
      await work.record(
        () => tester.pumpWidget(_relayoutTable(to, rowHeight: rowHeight)),
      );
      return work;
    }

    const plain = MzTableBorder(column: _relayoutLine, pinned: _relayoutLine);
    final changes = <String, MzTableBorder>{
      'a column line': const MzTableBorder(
        column: _other,
        pinned: _relayoutLine,
      ),
      'the outer column lines': const MzTableBorder(
        column: _relayoutLine,
        pinned: _relayoutLine,
        outerColumns: true,
      ),
      'the pin line': const MzTableBorder(
        column: _relayoutLine,
        pinned: _other,
      ),
      'no region-end lines': const MzTableBorder(
        column: _relayoutLine,
        pinned: _relayoutLine,
        columnAtRegionEnds: false,
      ),
      'the gap line': const MzTableBorder(
        column: _relayoutLine,
        pinned: _relayoutLine,
        columnBeforeGap: true,
      ),
      'the row line': const MzTableBorder(
        column: _relayoutLine,
        pinned: _relayoutLine,
        row: _other,
      ),
    };

    for (final MapEntry(key: name, value: border) in changes.entries) {
      testWidgets('$name repaints the rows and lays none out', (tester) async {
        final work = await change(tester, plain, border);
        expect(
          work.layouts['RenderMzTableRow'],
          isNull,
          reason: '${work.layouts}',
        );
        expect(work.paints['RenderMzTableRow'], greaterThan(0));
      });
    }

    testWidgets('the gap line without the region-end lines lays none out', (
      tester,
    ) async {
      const noEnds = MzTableBorder(
        column: _relayoutLine,
        pinned: _relayoutLine,
        columnAtRegionEnds: false,
      );
      final work = await change(
        tester,
        noEnds,
        noEnds.copyWith(columnBeforeGap: true),
      );
      expect(
        work.layouts['RenderMzTableRow'],
        isNull,
        reason: '${work.layouts}',
      );
    });

    testWidgets('a new row height lays the rows out', (tester) async {
      final work = await change(tester, plain, plain, rowHeight: 48);
      expect(work.layouts['RenderMzTableRow'], greaterThan(0));
    });
  });
  group('sides', () {
    testWidgets('row lines on both edges', (tester) async {
      await tester.pumpWidget(
        _app(const MzTableBorder(row: _red, rowTop: _green)),
      );
      final row = renderRow(tester, dataRow(1));
      expect(row, _lines(row.size, top: _green, bottom: _red));
    });

    testWidgets('without the new sides rows keep one bottom line', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const MzTableBorder(row: _red)));
      final row = renderRow(tester, dataRow(1));
      expect(row, _lines(row.size, bottom: _red));
      expect(row, paintsExactlyCountTimes(#drawRect, 1));
    });

    testWidgets('header line on top', (tester) async {
      await tester.pumpWidget(
        _app(const MzTableBorder(header: _red, headerTop: _green)),
      );
      final row = renderRow(tester, headerRow());
      expect(row, _lines(row.size, top: _green, bottom: _red));
    });

    testWidgets('group rows take their own lines', (tester) async {
      await _grouped(
        tester,
        const MzTableBorder(
          row: _red,
          rowTop: _gray,
          group: _blue,
          groupTop: _green,
        ),
      );
      final east = groupRowRender(tester, 'East');
      expect(east, _lines(east.size, top: _green, bottom: _blue));
      final a = renderRow(tester, dataRow(1));
      expect(a, _lines(a.size, top: _gray, bottom: _red));
    });

    testWidgets('BorderSide.none removes a group line', (tester) async {
      await _grouped(
        tester,
        const MzTableBorder(row: _red, group: BorderSide.none),
      );
      expect(
        groupRowRender(tester, 'East'),
        paintsExactlyCountTimes(#drawRect, 0),
      );
      final a = renderRow(tester, dataRow(1));
      expect(a, _lines(a.size, bottom: _red));
    });

    testWidgets('with skipFirst the group line sits above the next row', (
      tester,
    ) async {
      await _grouped(
        tester,
        const MzTableBorder(
          row: _red,
          group: _blue,
          groupTop: _green,
          skipFirst: true,
        ),
      );
      expect(
        groupRowRender(tester, 'East'),
        paintsExactlyCountTimes(#drawRect, 0),
        reason: 'first row',
      );
      final a = renderRow(tester, dataRow(1));
      expect(a, _lines(a.size, top: _blue));
      final b = renderRow(tester, dataRow(2));
      expect(b, _lines(b.size, top: _red));
      final west = groupRowRender(tester, 'West');
      expect(west, _lines(west.size, top: _green));
    });

    testWidgets('outer column lines box every cell', (tester) async {
      const side = BorderSide(color: Color(0xff123456), width: 2);
      await tester.pumpWidget(
        _app(const MzTableBorder(column: side, outerColumns: true)),
      );
      final row = tester.renderObject(dataRow(0));
      expect(
        row,
        paints
          ..line(color: side.color) // After 'region'.
          ..line(color: side.color) // After 'id'.
          ..line(p1: const Offset(1, 0), color: side.color), // Start edge.
      );
      await tester.pumpWidget(_app(const MzTableBorder(column: side)));
      expect(
        tester.renderObject(dataRow(0)),
        isNot(paints..line(p1: const Offset(1, 0))),
      );
    });

    test('copyWith replaces only the given sides', () {
      const border = MzTableBorder(row: _red, header: _blue);
      final copy = border.copyWith(rowTop: _green, outerColumns: true);
      expect(copy.row, _red);
      expect(copy.header, _blue);
      expect(copy.rowTop, _green);
      expect(copy.outerColumns, isTrue);
      expect(copy, isNot(border));
      expect(border.copyWith(), border);
    });

    test(
      'named constructors all, horizontal, and vertical set expected sides',
      () {
        final skip = [true].single;
        final all = MzTableBorder.all(_red, skipFirst: skip);
        expect(
          (all.row, all.column, all.header, all.footer, all.skipFirst),
          (_red, _red, _red, _red, true),
        );
        final horiz = MzTableBorder.horizontal(_blue, skipFirst: skip);
        expect(
          (horiz.row, horiz.header, horiz.footer, horiz.column),
          (_blue, _blue, _blue, null),
        );
        final vert = MzTableBorder.vertical(_green, outerColumns: skip);
        expect(
          (vert.column, vert.outerColumns, vert.row),
          (_green, true, null),
        );
      },
    );
  });
}
