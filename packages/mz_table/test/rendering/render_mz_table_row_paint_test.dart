// Consolidated tests for rendering/render_mz_table_row_paint_test.dart.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

import '../support/table_harness.dart';

// ---- painted (render_mz_table_row_painted_test.dart) ----
// Painted cells: a row paints its columns' text with no widget, mounts
// widgets only for the columns that build one, paints the columns a
// sideways scroll brings in without building, reads its text again for
// new data, and paints its cells' decoration under their text.
//
// The 1:1 port of test/legacy/cell_row/mz_cell_row_painted_test.dart (the
// one data row of a 600 wide table with no header: 100 columns of 100,
// the first pinned leading, the last trailing). The cell painter is gone
// (the row reads the column's text at render time, blueprint §2.5), so a
// column the painter declined is a column with a cellBuilder. The cursor
// cases (a tap or Tab activating a cell's editor, focus leaving it, a
// drag not activating, a screen reader's activate action) are stage 3
// and 4's; the cell recognizers stage 2's (per-row gestures).

const _columnWidth = 100.0;

class _Probe {
  final built = <String>[];
  final painted = <String>[];

  /// The one row's item, read by index.
  String item = 'r';
}

List<MzColumnNode> _columns(
  _Probe probe, {
  int count = 100,
  Set<String> widgetColumns = const {},
}) => [
  for (var i = 0; i < count; i++)
    MzColumn(
      id: 'c$i',
      width: const MzColumnWidth.fixed(_columnWidth),
      pin: i == 0
          ? MzColumnPin.leading
          : i == count - 1
          ? MzColumnPin.trailing
          : MzColumnPin.none,
      text: widgetColumns.contains('c$i')
          ? null
          : (_) {
              probe.painted.add('c$i:${probe.item}');
              return 'c$i:${probe.item}';
            },
      cellBuilder: widgetColumns.contains('c$i')
          ? (_, vicinity) {
              probe.built.add('${vicinity.column}:${probe.item}');
              return TextField(
                key: ValueKey('${vicinity.column}:${probe.item}'),
                controller: _textController('${vicinity.column}'),
              );
            }
          : null,
    ),
];

Widget _host(
  List<MzColumnNode> columns, {
  required ScrollController controller,
  Object? dataVersion = 0,
}) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 600,
        height: 40,
        child: MzTable(
          delegate: MzTableBuilderDelegate(
            rowCount: 1,
            dataVersion: dataVersion,
          ),
          header: null,
          itemExtent: 40,
          columns: columns,
          horizontalDetails: ScrollableDetails.horizontal(
            controller: controller,
          ),
          performance: const MzTablePerformance(columnCacheExtent: 100),
        ),
      ),
    ),
  ),
);

/// A scroll controller disposed when the test ends.
ScrollController _scrollController() {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  return controller;
}

/// A text controller disposed when the test ends.
TextEditingController _textController(String text) {
  final controller = TextEditingController(text: text);
  addTearDown(controller.dispose);
  return controller;
}

// ---- cellBorder (render_mz_table_row_cell_border_test.dart) ----
// The focus ring and the range outline are drawn over the cell's
// backgrounds and over the table's lines, so neither a conditional format
// nor a column or pin line hides them.
//
// Ported from the legacy test/legacy/cell_row/mz_cell_row_render_cell_border_test.dart,
// pixel for pixel. Contract changes, each from its clause:
//  * Blueprint 2.2: the rows are indexes (`MzTable.builder`).
//  * Blueprint 2.8: code places the cursor with `cursor.value` and the
//    table takes the focus through its `focusNode`.
//  * D6: the rows scroll sideways with the table's horizontal controller
//    (legacy's MzCellRowSync).
//  * Blueprint 2.5: a cell painter paints into the cell's rect
//    (`MzCellPainter`); the painted-text case paints the cell's ink
//    from its start edge (legacy's MzPaintedCell of wide text).

const _shot = Key('shot');
const _ring = Color(0xff00c000);
const _range = Color(0xffc000c0);
const _line = Color(0xff0000ff);
const _format = Color(0xffffff00);
const _white = Color(0xffffffff);

class _Shot {
  _Shot(this.width, this.bytes);
  final int width;
  final ByteData bytes;

  Color at(int x, int y) {
    final i = (y * width + x) * 4;
    return Color.fromARGB(
      bytes.getUint8(i + 3),
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  }

  /// The runs of [color] along pixel row [y], as (first, last) x.
  List<(int, int)> runs(int y, Color color) {
    final runs = <(int, int)>[];
    int? start;
    for (var x = 0; x <= width; x++) {
      if (x < width && at(x, y) == color) {
        start ??= x;
      } else if (start != null) {
        runs.add((start, x - 1));
        start = null;
      }
    }
    return runs;
  }
}

class _Table {
  final controller = MzTableController();
  final focus = FocusNode();
  final scroll = ScrollController();
}

/// A 300 x 120 table: a leading pinned column `p` (80) and body columns
/// `a`, `b` (100 each), rows of 30.
Future<_Table> _pump(
  WidgetTester tester, {
  BorderSide? columnLine,
  BorderSide? pinLine,
  MzCellStyle? format,
  TextDirection direction = TextDirection.ltr,
  bool outerColumns = false,
  bool pinned = true,
  MzCellPainter? cellPainter,
  MzCellStyleBuilder? cellStyle,
  List<MzColumn>? columns,
  bool columnAtRegionEnds = true,
  MzPinExtent? trailingScrollAreaExtent,
}) async {
  final table = _Table();
  addTearDown(table.controller.dispose);
  addTearDown(table.focus.dispose);
  addTearDown(table.scroll.dispose);
  MzColumn column(Object id, double width, {bool pin = false}) => MzColumn(
    id: id,
    width: MzColumnWidth.fixed(width),
    pin: pin ? MzColumnPin.leading : MzColumnPin.none,
    text: (i) => '',
    cellFormat: format == null ? null : (i) => format,
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: _shot,
            child: SizedBox(
              width: 300,
              height: 120,
              child: MzTableTheme.merge(
                data: MzTableThemeData(
                  color: _white,
                  dataRowHeight: 30,
                  border: MzTableBorder(
                    column: columnLine,
                    pinned: pinLine,
                    outerColumns: outerColumns,
                    columnAtRegionEnds: columnAtRegionEnds,
                  ),
                  cellTheme: const MzTableCellThemeData(
                    color: WidgetStatePropertyAll(_white),
                    focusedBorder: BorderSide(color: _ring, width: 2),
                    rangeBorder: BorderSide(color: _range, width: 2),
                  ),
                  pinTheme: const MzTablePinThemeData(
                    shadow: MzPinShadow(color: Color(0x00000000)),
                  ),
                ),
                child: MzTable.builder(
                  rowCount: 3,
                  rowKey: (i) => i,
                  controller: table.controller,
                  focusNode: table.focus,
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: table.scroll,
                  ),
                  editing: const MzTableEditing(),
                  navigation: const MzTableNavigation.cells(),
                  header: null,
                  pinning: trailingScrollAreaExtent == null
                      ? null
                      : MzTablePinning(
                          trailingExtent: trailingScrollAreaExtent,
                        ),
                  columns:
                      columns ??
                      [
                        column('p', 80, pin: pinned),
                        column('a', 100),
                        column('b', 100),
                      ],
                  selection: const MzTableSelection.cells(),
                  style: MzTableStyle(painter: cellPainter, cell: cellStyle),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return table;
}

/// Puts the keyboard focus on row 1's cell [column], the table focused.
Future<void> _focus(WidgetTester tester, _Table table, Object column) async {
  table.controller.cursor.value = MzCellPosition(
    row: 1,
    rowKey: 1,
    column: column,
    byKeyboard: true,
  );
  table.focus.requestFocus();
  await tester.pump();
}

Future<_Shot> _capture(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shot),
  );
  late _Shot shot;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    shot = _Shot(image.width, (await image.toByteData())!);
    image.dispose();
  });
  return shot;
}

void _orderTests() {
  for (final direction in TextDirection.values) {
    final ltr = direction == TextDirection.ltr;
    // The first column p: x 0..80 (ltr) or 220..300 (rtl).
    final (left, right) = ltr ? (0, 79) : (220, 299);
    for (final pinned in [true, false]) {
      final where = pinned ? 'pinned' : 'body';
      testWidgets('the first $where cell keeps its focus ring over the start '
          'edge line ($direction)', (tester) async {
        final table = await _pump(
          tester,
          columnLine: const BorderSide(color: _line),
          outerColumns: true,
          pinned: pinned,
          direction: direction,
        );
        await _focus(tester, table, 'p');
        final shot = await _capture(tester);
        expect(shot.runs(45, _ring), [(left, left + 1), (right - 1, right)]);
        // The start edge line still shows in the other rows.
        expect(shot.at(ltr ? 0 : 299, 15), _line);
      });

      testWidgets('a range in the first $where column keeps its outline over '
          'the start edge line ($direction)', (tester) async {
        final table = await _pump(
          tester,
          columnLine: const BorderSide(color: _line),
          outerColumns: true,
          pinned: pinned,
          direction: direction,
        );
        table.controller.range
          ..startRange(1, 'p')
          ..extendRange(2, 'p');
        await tester.pump();
        final shot = await _capture(tester);
        expect(shot.runs(60, _range), [(left, left + 1), (right - 1, right)]);
        expect(shot.at(ltr ? 0 : 299, 15), _line);
      });
    }
  }

  MzColumn column(Object id, double width, MzColumnPin pin) => MzColumn(
    id: id,
    width: MzColumnWidth.fixed(width),
    pin: pin,
    text: (i) => '',
  );

  testWidgets(
    'a stuck scrolled-past cell covers the ring of the cell under it at '
    'the start edge line',
    (tester) async {
      final table = await _pump(
        tester,
        columnLine: const BorderSide(color: _line),
        outerColumns: true,
        columns: [
          column('s', 80, MzColumnPin.leadingWhenScrolledPast),
          column('a', 100, MzColumnPin.none),
          column('b', 100, MzColumnPin.none),
          column('c', 100, MzColumnPin.none),
        ],
      );
      await _focus(tester, table, 'a');
      // a starts at the start edge, under s.
      table.scroll.jumpTo(80);
      await tester.pump();
      final shot = await _capture(tester);
      // a's ring shows only past s; the line at the start edge is whole.
      expect(shot.runs(45, _ring), [(98, 99)]);
      expect(shot.at(0, 45), _line);
    },
  );

  testWidgets(
    'a trailing scroll area cell keeps its focus ring over the scroll area '
    "region's end line",
    (tester) async {
      final table = await _pump(
        tester,
        columnLine: const BorderSide(color: _line),
        columnAtRegionEnds: false,
        trailingScrollAreaExtent: const MzPinExtent.pixels(80),
        columns: [
          column('a', 100, MzColumnPin.none),
          column('f', 80, MzColumnPin.trailingScrollArea),
          column('t', 60, MzColumnPin.trailing),
        ],
      );
      await _focus(tester, table, 'f');
      final shot = await _capture(tester);
      // f: x 160..240, before the trailing pin t (240..300).
      expect(shot.runs(45, _ring), [(160, 161), (238, 239)]);
      expect(shot.at(239, 15), _line);
    },
  );

  testWidgets('a painted cell paints its text in the style of its own '
      'states, laid out again at paint', (tester) async {
    const ink = Color(0xff000000);
    const selectedInk = Color(0xffff0000);
    const look = MzCellStyle(
      textStyle: WidgetStateProperty.fromMap({
        WidgetState.selected: TextStyle(color: selectedInk),
        WidgetState.any: TextStyle(color: ink),
      }),
    );
    // The style each cell of row 1 painted its text in, as the painter
    // is told it.
    final inks = <Object, Color?>{};
    final table = await _pump(
      tester,
      columns: [
        for (final id in ['p', 'a', 'b'])
          MzColumn(
            id: id,
            width: const MzColumnWidth.fixed(100),
            text: (i) => 'MMMM',
            cellFormat: (i) => look,
          ),
      ],
      cellPainter: (canvas, rect, details) {
        if (details.row == 1) {
          inks[details.column.id] = details.textStyle.color;
        }
        return false;
      },
    );
    MzCachedParagraph painted() =>
        renderRow(tester, dataRow(1)).debugPaintedParagraphs['a']!;
    final plain = painted();
    expect(inks, {'p': ink, 'a': ink, 'b': ink});
    table.controller.range.startRange(1, 'a');
    await tester.pump();
    expect(inks, {'p': ink, 'a': selectedInk, 'b': ink});
    // Its text laid out again in that style, the row's height kept.
    expect(painted(), isNot(same(plain)));
    expect(renderRow(tester, dataRow(1)).size.height, 30);
    table.controller.range.clear();
    await tester.pump();
    expect(inks['a'], ink);
    expect(painted(), same(plain));
  });

  testWidgets('the focus ring shows over painted text', (tester) async {
    const ink = Color(0xff000000);
    final table = await _pump(
      tester,
      cellPainter: (canvas, rect, details) {
        canvas.drawRect(rect, Paint()..color = ink);
        return true;
      },
    );
    await _focus(tester, table, 'a');
    final shot = await _capture(tester);
    // The ink starts at the cell's edge, under the ring.
    expect(shot.at(82, 45), ink);
    expect(shot.runs(45, _ring), [(80, 81), (178, 179)]);
  });

  for (final pinned in [true, false]) {
    final where = pinned ? 'a pinned' : 'a body';
    testWidgets('$where cell draws its focus ring over its state border', (
      tester,
    ) async {
      const state = Color(0xffff0000);
      // The focused state shows while the focus highlight is not in touch
      // mode.
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      final table = await _pump(
        tester,
        pinLine: const BorderSide(color: _line),
        cellStyle: (column) => MzCellStyle(
          border: WidgetStateProperty.fromMap({
            WidgetState.focused: Border.all(color: state, width: 4),
          }),
        ),
      );
      await _focus(tester, table, pinned ? 'p' : 'a');
      final shot = await _capture(tester);
      final (left, right) = pinned ? (0, 79) : (80, 179);
      // The state border's inner half shows inside the ring.
      expect(shot.runs(45, state), [
        (left + 2, left + 3),
        (right - 3, right - 2),
      ]);
      expect(shot.runs(45, _ring), [(left, left + 1), (right - 1, right)]);
    });
  }
}

void _pinTests() {
  for (final direction in TextDirection.values) {
    final ltr = direction == TextDirection.ltr;
    // The pinned column p: x 0..80 (ltr) or 220..300 (rtl).
    final (left, right) = ltr ? (0, 79) : (220, 299);

    testWidgets('a pinned cell keeps its focus ring over the pin line '
        '($direction)', (tester) async {
      final table = await _pump(
        tester,
        pinLine: const BorderSide(color: _line),
        direction: direction,
      );
      await _focus(tester, table, 'p');
      final shot = await _capture(tester);
      expect(shot.runs(45, _ring), [(left, left + 1), (right - 1, right)]);
      // The pin line still shows in the other rows.
      expect(shot.at(ltr ? 79 : 220, 15), _line);
    });

    testWidgets('a range in the pinned column keeps its outline over the pin '
        'line ($direction)', (tester) async {
      final table = await _pump(
        tester,
        pinLine: const BorderSide(color: _line),
        direction: direction,
      );
      table.controller.range
        ..startRange(1, 'p')
        ..extendRange(2, 'p');
      await tester.pump();
      final shot = await _capture(tester);
      expect(shot.runs(60, _range), [(left, left + 1), (right - 1, right)]);
      expect(shot.at(ltr ? 79 : 220, 15), _line);
    });
  }
}

// ---- decoration (render_mz_table_row_decoration_test.dart) ----
// A cell-range row decoration covers its cells where they show: painted
// or mounted, windowed or not, scrolled or not.
//
// The 1:1 port of test/legacy/cell_row/mz_cell_row_render_decoration_test.dart
// (the data row of a one-row table, decorated by the table style's row
// style; painted cells are the columns' text, mounted ones their
// cellBuilder's; the window's cache extent is the table's
// columnCacheExtent).

const _color = Color(0xff123456);

MzRowStyle? _rowStyle(int index) => const MzRowStyle(
  decoration: WidgetStatePropertyAll(
    MzRowDecoration(
      color: _color,
      scope: MzRowDecorationScope.cellRange(start: 2, end: 3),
    ),
  ),
);

/// Ten columns of 100 in a 500 row, decorated over columns 2 and 3,
/// scrolled by [scroll].
Future<RenderObject> _decorationPump(
  WidgetTester tester, {
  required bool painted,
  double? cacheExtent,
  double scroll = 0,
  TextDirection direction = TextDirection.ltr,
}) async {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 500,
            height: 200,
            child: MzTable.builder(
              rowCount: 1,
              itemExtent: 40,
              style: const MzTableStyle(row: _rowStyle),
              performance: cacheExtent == null
                  ? const MzTablePerformance()
                  : MzTablePerformance(columnCacheExtent: cacheExtent),
              horizontalDetails: ScrollableDetails.horizontal(
                controller: controller,
              ),
              columns: [
                for (var i = 0; i < 10; i++)
                  MzColumn(
                    id: i,
                    width: const MzColumnWidth.fixed(100),
                    text: painted ? (_) => '$i' : null,
                    cellBuilder: painted ? null : (_, _) => Text('$i'),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  if (scroll != 0) {
    controller.jumpTo(scroll);
    await tester.pump();
  }
  return renderRow(tester, dataRow(0));
}

// ---- decorationPaint (render_mz_table_row_decoration_paint_test.dart) ----
// A row's look in one value: a rebuild with an equal look repaints
// nothing, a new decoration repaints the row alone.
//
// The port of the widget test of
// test/legacy/cell_row/mz_cell_row_style_test.dart. The MzCellRowStyle
// value group is gone (blueprint D6: the row's look is its decoration and
// the table's theme), so its defaults and diagnostics cases have no
// subject; the rebuild case runs on the row decoration a table hands its
// painted footer row (MzTableFooter.decoration), compared by value.

const _decorationPaintColumns = <MzColumnNode>[
  MzColumn(id: 'a', width: MzColumnWidth.fixed(100)),
];

Widget _app(Color color) => MaterialApp(
  home: Scaffold(
    body: MzTable.builder(
      rowCount: 1,
      columns: _decorationPaintColumns,
      // A new decoration object each time, equal when the colour is.
      footer: MzTableFooter.totals(
        totals: const {'a': 3},
        decoration: MzRowDecoration(color: color),
      ),
    ),
  ),
);

// ---- divider (render_mz_table_row_divider_test.dart) ----
// A column divider shows over a painted cell's background, as it does over
// a mounted cell's.
//
// The 1:1 port of test/legacy/cell_row/mz_cell_row_render_divider_test.dart
// (a data row of a one-column table; the cell's background is its column
// cell style, the divider the table border's column line).

const _background = Color(0xff00ff00);
const _divider = BorderSide(color: Color(0xffff0000), width: 2);

// ---- paintCost (render_mz_table_row_paint_cost_test.dart) ----
// What a painted row costs per frame: a sideways scroll paints the cells
// that show, however many columns the row has.
//
// The port of the first case of
// test/legacy/cell_row/mz_cell_row_render_paint_cost_test.dart (the data
// row of a one-row table with no column cache extent). The legacy count
// of painted slots a frame looked at is the cells' paragraphs the row
// draws per frame. The hover hit-test, pointer-to-cell and state-change
// cases wait for hover and cell states, stage 2.

const _paintCostColumnWidth = 100.0;

/// [count] columns: the first pinned leading, the last pinned trailing,
/// column 5 scrolled-past.
List<MzColumnNode> _paintCostColumns(int count) => [
  for (var i = 0; i < count; i++)
    MzColumn(
      id: 'c$i',
      width: const MzColumnWidth.fixed(_paintCostColumnWidth),
      text: (_) => 'c$i',
      pin: i == 0
          ? MzColumnPin.leading
          : i == count - 1
          ? MzColumnPin.trailing
          : i == 5
          ? MzColumnPin.leadingWhenScrolledPast
          : MzColumnPin.none,
    ),
];

/// Paragraphs the data row draws per frame over ten sideways scroll
/// frames of a 600 pixel wide table of [count] columns.
Future<int> _drawsPerScrollFrame(WidgetTester tester, int count) async {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 600,
          height: 200,
          child: MzTable.builder(
            // A table of its own for each count, as its rows mount.
            key: ValueKey(count),
            rowCount: 1,
            columns: _paintCostColumns(count),
            performance: const MzTablePerformance(columnCacheExtent: 0),
            horizontalDetails: ScrollableDetails.horizontal(
              controller: controller,
            ),
          ),
        ),
      ),
    ),
  );
  var draws = 0;
  for (var f = 1; f <= 10; f++) {
    controller.jumpTo(f * 37.0);
    await tester.pump();
    expect(
      renderRow(tester, dataRow(0)),
      paints..everything((method, args) {
        if (method == #drawParagraph) draws++;
        return true;
      }),
    );
  }
  return draws ~/ 10;
}

void main() {
  group('painted', () {
    testWidgets('painted cells mount no widgets', (tester) async {
      final probe = _Probe();
      await tester.pumpWidget(
        _host(_columns(probe), controller: _scrollController()),
      );
      expect(probe.built, isEmpty);
      expect(find.byType(TextField), findsNothing);
      expect(probe.painted.toSet(), {
        'c0:r',
        'c99:r',
        for (var i = 1; i <= 5; i++) 'c$i:r',
      });
      expect(
        renderRow(tester, dataRow(0)),
        paints
          ..paragraph()
          ..paragraph()
          ..paragraph(),
      );
    });

    testWidgets('a text and its shadow look the same in the first frame and '
        'in later ones', (tester) async {
      final boundary = GlobalKey();
      await pumpApp(
        tester,
        RepaintBoundary(
          key: boundary,
          child: MzTableTheme(
            data: const MzTableThemeData(
              rowTextStyle: WidgetStatePropertyAll(
                TextStyle(
                  fontSize: 14,
                  shadows: [
                    Shadow(color: Color(0xFFFF0000), offset: Offset(6, 9)),
                  ],
                ),
              ),
            ),
            child: MzTable.builder(
              rowCount: 8,
              itemExtent: 40,
              columns: testColumns(more: 2, pinned: false),
            ),
          ),
        ),
      );
      Future<Uint8List> pixels() async => (await tester.runAsync(() async {
        final box =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await box.toImage();
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;

      final first = await pixels();
      for (var frame = 0; frame < 8; frame++) {
        for (final row in mountedDataRows()) {
          row.markNeedsPaint();
        }
        await tester.pump();
      }
      expect(await pixels(), first);
    });

    testWidgets('columns with a cell builder mount their widget', (
      tester,
    ) async {
      final probe = _Probe();
      await tester.pumpWidget(
        _host(
          _columns(probe, widgetColumns: {'c2'}),
          controller: _scrollController(),
        ),
      );
      expect(probe.built, ['c2:r']);
      expect(probe.painted, isNot(contains('c2:r')));
    });

    testWidgets('scrolling paints entering columns without building', (
      tester,
    ) async {
      final probe = _Probe();
      final controller = _scrollController();
      await tester.pumpWidget(_host(_columns(probe), controller: controller));
      probe.painted.clear();
      controller.jumpTo(_columnWidth);
      await tester.pump();
      // c6 comes into reach; the columns kept are not read again.
      expect(probe.painted, ['c6:r']);
      expect(probe.built, isEmpty);
    });

    testWidgets('new data paints the row from its columns again', (
      tester,
    ) async {
      final probe = _Probe();
      final controller = _scrollController();
      final columns = _columns(probe);
      await tester.pumpWidget(_host(columns, controller: controller));
      probe
        ..painted.clear()
        ..item = 's';
      await tester.pumpWidget(
        _host(columns, controller: controller, dataVersion: 1),
      );
      expect(probe.painted, contains('c3:s'));
      expect(probe.built, isEmpty);
    });

    testWidgets('painted cells follow the column decoration', (tester) async {
      await tester.pumpWidget(
        _host([
          MzColumn(
            id: 'a',
            width: const MzColumnWidth.fixed(_columnWidth),
            cellStyle: MzCellStyle.from(background: const Color(0xff00ff00)),
            text: (_) => 'a',
          ),
        ], controller: _scrollController()),
      );
      expect(
        renderRow(tester, dataRow(0)),
        paints
          ..rect(color: const Color(0xff00ff00))
          ..paragraph(),
      );
    });
  });
  group('cellBorder', () {
    // The test runs in touch mode (the focus manager's highlight mode): the
    // cell shows the ring but does not take WidgetState.focused, so the
    // format's null focused background leaves its own.
    testWidgets('the focus ring shows over a conditional format', (
      tester,
    ) async {
      final table = await _pump(
        tester,
        format: MzCellStyle.from(background: _format),
      );
      await _focus(tester, table, 'a');
      final shot = await _capture(tester);
      // Cell a of row 1: x 80..180, y 30..60, a ring 2 wide inside it.
      expect(shot.runs(45, _ring), [(80, 81), (178, 179)]);
      expect(shot.at(130, 45), _format);
    });

    testWidgets('outside touch mode the focused cell takes its focused look, '
        'and a mode change repaints it', (tester) async {
      const focusedFill = Color(0xff00ffff);
      final table = await _pump(
        tester,
        format: MzCellStyle.from(
          background: _format,
          focusedBackground: focusedFill,
        ),
      );
      await _focus(tester, table, 'a');
      expect((await _capture(tester)).at(130, 45), _format);
      final manager = FocusManager.instance
        ..highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => manager.highlightStrategy = FocusHighlightStrategy.automatic,
      );
      await tester.pump();
      expect((await _capture(tester)).at(130, 45), focusedFill);
      // A cursor code placed (not by a key) shows no focused look.
      table.controller.cursor.value = const MzCellPosition(
        row: 1,
        rowKey: 1,
        column: 'a',
      );
      await tester.pump();
      expect((await _capture(tester)).at(130, 45), _format);
    });

    for (final direction in TextDirection.values) {
      testWidgets('the focus ring is whole over the column line ($direction)', (
        tester,
      ) async {
        final table = await _pump(
          tester,
          columnLine: const BorderSide(color: _line),
          direction: direction,
        );
        await _focus(tester, table, 'a');
        final shot = await _capture(tester);
        final left = direction == TextDirection.ltr ? 80 : 120;
        expect(shot.runs(45, _ring), [
          (left, left + 1),
          (left + 98, left + 99),
        ]);
      });
    }

    _pinTests();
    _orderTests();
  });
  group('decoration', () {
    const range = Rect.fromLTRB(200, 0, 400, 40);
    final scrolled = range.translate(-150, 0);

    testWidgets('over painted cells', (tester) async {
      final row = await _decorationPump(tester, painted: true);
      expect(row, paints..rect(rect: range, color: _color));
    });

    testWidgets('over a windowed row scrolled past its first cells', (
      tester,
    ) async {
      final row = await _decorationPump(
        tester,
        painted: false,
        cacheExtent: 0,
        scroll: 150,
      );
      expect(row, paints..rect(rect: scrolled, color: _color));
    });

    testWidgets('over an eager row, scrolled', (tester) async {
      final row = await _decorationPump(tester, painted: false, scroll: 150);
      expect(row, paints..rect(rect: scrolled, color: _color));
    });

    testWidgets('over painted cells, scrolled', (tester) async {
      final row = await _decorationPump(tester, painted: true, scroll: 150);
      expect(row, paints..rect(rect: scrolled, color: _color));
    });

    testWidgets('over painted cells, right to left', (tester) async {
      final row = await _decorationPump(
        tester,
        painted: true,
        scroll: 150,
        direction: TextDirection.rtl,
      );
      // Columns 2 and 3 show at 100..300 unscrolled; the scroll moves them
      // right.
      expect(
        row,
        paints..rect(rect: const Rect.fromLTRB(250, 0, 450, 40), color: _color),
      );
    });
  });
  group('decorationPaint', () {
    testWidgets('an equal style on a rebuild leaves the row painted', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const Color(0xff112233)));
      final box = renderRow(tester, footerRow());
      expect(box, paints..rect(color: const Color(0xff112233)));

      // A new decoration with the same values: nothing is marked.
      await tester.pumpWidget(
        _app(const Color(0xff112233)),
        phase: EnginePhase.build,
      );
      expect(box.debugNeedsPaint, isFalse);
      expect(box.debugNeedsLayout, isFalse);

      // A new decoration repaints the row, without a layout.
      await tester.pumpWidget(
        _app(const Color(0xff445566)),
        phase: EnginePhase.build,
      );
      expect(box.debugNeedsPaint, isTrue);
      expect(box.debugNeedsLayout, isFalse);
      await tester.pump();
      expect(box, paints..rect(color: const Color(0xff445566)));
    });

    testWidgets('spanRows cells preserve row hover tint and suppress duplicate '
        'note markers on continuing rows', (tester) async {
      const spanBg = Color(0xffeeeeee);
      const hoverTint = Color(0x33112233);
      const noteColor = Color(0xffff0000);
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 3,
          rowKey: (i) => i,
          itemExtent: 30,
          columns: [
            MzColumn(
              id: 'g',
              title: 'Group',
              width: const MzColumnWidth.fixed(100),
              spanRows: true,
              text: (_) => 'Same',
              noteOf: (_) => 'Shared note',
            ),
            MzColumn(
              id: 'v',
              title: 'Val',
              width: const MzColumnWidth.fixed(100),
              text: (i) => 'v$i',
            ),
          ],
          tooltips: const MzCellTooltips(),
        ),
        theme: const MzTableThemeData(
          cellTheme: MzTableCellThemeData(
            rowSpanColor: spanBg,
            noteMarkerColor: noteColor,
          ),
          rowDecoration: WidgetStateMapper({
            WidgetState.hovered: MzRowDecoration(color: hoverTint),
          }),
        ),
      );
      // Continuing row 1 should not paint a duplicate note marker triangle.
      expect(renderRow(tester, dataRow(0)), paints..path(color: noteColor));
      expect(
        renderRow(tester, dataRow(1)),
        isNot(paints..path(color: noteColor)),
      );
      // Hovering row 1 should paint hoverTint over the rowSpanColor cell.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      final r1 = tester.getRect(dataRow(1));
      await mouse.addPointer(location: Offset.zero);
      await tester.pump();
      await mouse.moveTo(Offset(r1.left + 50, r1.center.dy));
      await tester.pump();
      expect(renderRow(tester, dataRow(1)), paints..rect(color: hoverTint));
    });
  });
  group('divider', () {
    testWidgets('a painted cell background leaves its divider on top', (
      tester,
    ) async {
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 1,
          columns: [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(100),
              cellStyle: const MzCellStyle(
                background: WidgetStatePropertyAll(_background),
              ),
              text: (_) => 'a',
            ),
          ],
        ),
        size: const Size(300, 200),
        theme: const MzTableThemeData(
          dataRowHeight: 40,
          border: MzTableBorder(column: _divider),
        ),
      );
      expect(
        renderRow(tester, dataRow(0)),
        paints
          ..rect(color: _background)
          ..line(color: _divider.color),
      );
    });
  });
  group('paintCost', () {
    testWidgets('a sideways scroll paints only the cells that show', (
      tester,
    ) async {
      final narrow = await _drawsPerScrollFrame(tester, 100);
      final wide = await _drawsPerScrollFrame(tester, 400);
      // Seven body columns, the scrolled-past one and the two pinned ones show.
      expect(narrow, greaterThan(0));
      expect(wide, lessThanOrEqualTo(2 * 10));
      expect(wide, narrow);
    });
  });
  group('regressions', () {
    testWidgets(
      'minimized strip with composited widget releases ClipRectLayer on '
      'un-minimize and unmount',
      (tester) async {
        var minimized = true;
        late StateSetter rebuild;
        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTableTheme(
                data: const MzTableThemeData(
                  pinTheme: MzTablePinThemeData(
                    minimizedFill: Color(0xFFE0E0E0),
                  ),
                ),
                child: MzTable.builder(
                  rowCount: 2,
                  columns: [
                    MzColumn(
                      id: 'a',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'a$i',
                    ),
                    MzColumn(
                      id: 'b',
                      width: const MzColumnWidth.fixed(120),
                      minimized: minimized,
                      headerBuilder: (_) =>
                          const RepaintBoundary(child: Text('H-B')),
                      text: (i) => 'b$i',
                    ),
                  ],
                ),
              );
            },
          ),
        );
        // Repaint minimized header strip, then restore, then unmount.
        rowsOf(tester, role: MzTableRowRole.header).single.markNeedsPaint();
        await tester.pump();
        rebuild(() => minimized = false);
        await tester.pump();
        expect(find.text('H-B'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'carried painted cell gaining a widget child clears stale painted text',
      (tester) async {
        var useWidget = false;
        late StateSetter rebuild;
        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 1,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(120),
                    text: useWidget ? null : (_) => 'painted-a',
                    cellBuilder: useWidget
                        ? (_, _) => const Text('widget-a')
                        : null,
                  ),
                ],
              );
            },
          ),
        );
        final row = renderRow(tester, dataRow(0));
        expect(row.debugCellTexts['a'], 'painted-a');
        rebuild(() => useWidget = true);
        await tester.pump();
        expect(find.text('widget-a'), findsOneWidget);
        expect(row.debugCellTexts['a'], isNull);
      },
    );

    testWidgets(
      'very narrow cell clips icon, note marker, and guards validation stroke',
      (tester) async {
        final marks = _SimpleMarks();
        addTearDown(marks.dispose);
        await pumpApp(
          tester,
          MzTableTheme(
            data: const MzTableThemeData(
              cellTheme: MzTableCellThemeData(noteMarkerColor: Colors.orange),
            ),
            child: MzTable.builder(
              rowCount: 1,
              rowKey: (i) => i,
              cellMarks: marks,
              editing: const MzTableEditing(
                errors: {
                  0: {'tiny': MzValidation.error('Bad')},
                },
              ),
              columns: [
                MzColumn(
                  id: 'tiny',
                  width: const MzColumnWidth.fixed(1.5),
                  text: (_) => 'x',
                  noteOf: (_) => 'note',
                ),
              ],
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'placeholder skeleton, gradient, cell bar, pinned fill, and RTL toggle '
      'paint cleanly',
      (tester) async {
        final marks = _RichMarks();
        addTearDown(marks.dispose);
        await pumpApp(
          tester,
          SizedBox(
            width: 400,
            height: 220,
            child: MzTableTheme(
              data: const MzTableThemeData(
                pinTheme: MzTablePinThemeData(fill: Color(0xFFF0F0F0)),
              ),
              child: MzTable(
                placeholder: const MzTablePlaceholder(),
                delegate: MzTableBuilderDelegate(
                  rowCount: 2,
                  rowKey: (i) => i,
                  rowKindAt: (i) =>
                      i == 1 ? MzTableRowKind.placeholder : MzTableRowKind.row,
                  treeAt: (i) => i == 0
                      ? const MzTreeNode(
                          depth: 0,
                          hasChildren: true,
                          expanded: false,
                        )
                      : null,
                ),
                tree: const MzTableTree(column: 'a'),
                cellMarks: marks,
                columns: [
                  MzColumn(
                    id: 'a',
                    pin: MzColumnPin.leading,
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'a$i',
                    cellStyle: const MzCellStyle(
                      gradient: LinearGradient(
                        colors: [Colors.white, Colors.blue],
                      ),
                    ),
                  ),
                  MzColumn(
                    id: 'b',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'b$i',
                  ),
                  MzColumn(
                    id: 'c',
                    pin: MzColumnPin.trailing,
                    width: const MzColumnWidth.fixed(80),
                    text: (i) => 'c$i',
                  ),
                ],
              ),
            ),
          ),
          direction: TextDirection.rtl,
        );
        expect(rowsOf(tester, role: MzTableRowRole.placeholder), hasLength(1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'rounded cell fill, gradient row, highlighted merged column, selected '
      'rowSpan join, and filter row border all paint cleanly',
      (tester) async {
        final controller = MzTableController();
        addTearDown(controller.dispose);
        for (final dir in TextDirection.values) {
          await pumpApp(
            tester,
            SizedBox(
              width: 400,
              height: 260,
              child: MzTableTheme(
                data: MzTableThemeData(
                  border: const MzTableBorder(
                    row: BorderSide(color: Colors.grey),
                    rowTop: BorderSide(color: Colors.grey),
                    header: BorderSide(),
                  ),
                  rowDecoration: const WidgetStatePropertyAll(
                    MzRowDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFFFFFFFF), Color(0xFFF5F5F5)],
                      ),
                    ),
                  ),
                  cellTheme: MzTableCellThemeData(
                    rowSpanColor: Colors.white,
                    color: WidgetStateProperty.fromMap({
                      WidgetState.selected: Colors.blue.withValues(alpha: 0.2),
                    }),
                  ),
                ),
                child: MzTable.builder(
                  rowCount: 3,
                  rowKey: (i) => i,
                  controller: controller,
                  navigation: const MzTableNavigation.cells(),
                  filtering: MzTableFiltering(onChanged: (_) {}),
                  mergedCells: MzMergedCells(
                    columnSpan: (row, col) => row == 0 && col.id == 'a' ? 2 : 1,
                  ),
                  style: MzTableStyle(
                    column: (id) => id == 'a'
                        ? const MzColumnStyle(highlighted: true)
                        : null,
                  ),
                  columns: [
                    MzColumn(
                      id: 'a',
                      title: 'A',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'a$i',
                      cellStyle: MzCellStyle(
                        background: const WidgetStatePropertyAll(Colors.amber),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    MzColumn(
                      id: 'b',
                      title: 'B',
                      width: const MzColumnWidth.fixed(100),
                      spanRows: true,
                      text: (_) => 'same',
                    ),
                  ],
                ),
              ),
            ),
            direction: dir,
          );
          controller.range.setRange(const MzCellRange(0, 'b', 2, 'b'));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'highlighted column without theme highlightedColumnDecoration paints '
      'default translucent tint',
      (tester) async {
        final col = MzColumn(
          id: 'a',
          width: const MzColumnWidth.fixed(120),
          text: (i) => 'r$i',
        );
        final plan = MzColumnPlan([col]);
        final cache = MzTextCache();
        final offset = ViewportOffset.zero();
        addTearDown(() {
          cache.dispose();
          offset.dispose();
        });
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MzTableScope(
              plan: plan,
              columns: [col],
              theme: const MzTableThemeData(),
              textCache: cache,
              textStyle: const TextStyle(fontSize: 14),
              textScaler: TextScaler.noScaling,
              horizontal: (body: offset, leading: null, trailing: null),
              style: MzTableStyle(
                column: (_) => const MzColumnStyle(highlighted: true),
              ),
              columnCacheExtent: 0,
              child: Semantics(
                role: SemanticsRole.table,
                child: const SizedBox(
                  width: 200,
                  height: 40,
                  child: RawMzTableRow(role: MzTableRowRole.data, extent: 40),
                ),
              ),
            ),
          ),
        );
        expect(renderRow(tester, dataRow(0)), paints..rect());
      },
    );

    testWidgets('stuck scrolled-past cells preserve headerTheme.decoration, '
        'zebra stripes, and row selection/hover tints', (tester) async {
      const surface = Color(0xffffffff);
      const headerBg = Color(0xff114488);
      const stripeBg = Color(0xffddeeff);
      const selectedTint = Color(0x4000aa00);
      const hoverTint = Color(0x40aa0000);
      final hScroll = ScrollController();
      addTearDown(hScroll.dispose);
      // Empty titles and data text so pixel samples read cell backgrounds
      // rather than text glyphs.
      final cols = [
        MzColumn(
          id: 'a',
          title: '',
          width: const MzColumnWidth.fixed(100),
          text: (i) => '',
        ),
        MzColumn(
          id: 'stickLead',
          title: '',
          pin: MzColumnPin.leadingWhenScrolledPast,
          width: const MzColumnWidth.fixed(80),
          text: (i) => '',
        ),
        MzColumn(
          id: 'mid1',
          title: '',
          width: const MzColumnWidth.fixed(100),
          text: (i) => '',
        ),
        MzColumn(
          id: 'mid2',
          title: '',
          width: const MzColumnWidth.fixed(100),
          text: (i) => '',
        ),
        MzColumn(
          id: 'stickTrail',
          title: '',
          pin: MzColumnPin.trailingWhenScrolledPast,
          width: const MzColumnWidth.fixed(80),
          text: (i) => '',
        ),
        MzColumn(
          id: 'z',
          title: '',
          width: const MzColumnWidth.fixed(100),
          text: (i) => '',
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: _shot,
              child: SizedBox(
                width: 300,
                height: 200,
                child: MzTableTheme.merge(
                  data: const MzTableThemeData(
                    color: surface,
                    dataRowHeight: 40,
                    headerTheme: MzTableRowThemeData(
                      height: 40,
                      decoration: MzRowDecoration(color: headerBg),
                    ),
                    stripeDecoration: MzRowDecoration(color: stripeBg),
                    rowDecoration: WidgetStateProperty.fromMap({
                      WidgetState.selected: MzRowDecoration(
                        color: selectedTint,
                      ),
                      WidgetState.hovered: MzRowDecoration(color: hoverTint),
                    }),
                    pinTheme: MzTablePinThemeData(
                      fill: Color(0xff999999),
                      shadow: MzPinShadow.none,
                    ),
                  ),
                  child: MzTable.builder(
                    rowCount: 3,
                    rowKey: (i) => i,
                    itemExtent: 40,
                    columns: cols,
                    horizontalDetails: ScrollableDetails.horizontal(
                      controller: hScroll,
                    ),
                    selection: MzTableSelection.rows(
                      selected: const MzSelectedRows({0}),
                      onChanged: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      // Scroll so stickLead (x 100..180) is stuck at leading edge (0..80)
      // and stickTrail (x 380..460) is stuck at trailing edge (220..300).
      hScroll.jumpTo(120);
      await tester.pump();

      // Hover row 2 (even, unselected) to verify hover tint on stuck cells.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(150, 140));
      await tester.pump();

      final shot = await _capture(tester);
      // Header row (y=20): both stuck leading (x=40) and stuck trailing (x=260)
      // keep headerBg instead of being overwritten by surface/pinTheme.fill.
      expect(shot.at(40, 20), headerBg);
      expect(shot.at(260, 20), headerBg);

      // Row 0 (y=60, selected): stuck cells apply custom pinTheme.fill beneath
      // the green selection tint (matching paintPinnedFill) even with
      // MzTableThemeData.color != null.
      const pinFill = Color(0xff999999);
      void expectBlended(Color actual, Color expected) {
        expect(actual.a, closeTo(expected.a, 0.01));
        expect(actual.r, closeTo(expected.r, 0.01));
        expect(actual.g, closeTo(expected.g, 0.01));
        expect(actual.b, closeTo(expected.b, 0.01));
      }

      final stuckSelected = Color.alphaBlend(selectedTint, pinFill);
      final bodySelected = shot.at(150, 60);
      expect(bodySelected, isNot(surface));
      expectBlended(shot.at(40, 60), stuckSelected);
      expect(shot.at(260, 60), shot.at(40, 60));

      // Row 1 (y=100, odd striped): stuck cells paint custom pinTheme.fill
      // over stripeDecoration (matching paintPinnedFill), while body keeps
      // stripeBg.
      expect(shot.at(40, 100), pinFill);
      expect(shot.at(260, 100), pinFill);
      expect(shot.at(150, 100), stripeBg);

      // Row 2 (y=140, hovered): stuck cells apply custom pinTheme.fill beneath
      // the red hover tint.
      final stuckHovered = Color.alphaBlend(hoverTint, pinFill);
      final bodyHovered = shot.at(150, 140);
      expect(bodyHovered, isNot(surface));
      expectBlended(shot.at(40, 140), stuckHovered);
      expect(shot.at(260, 140), shot.at(40, 140));
    });

    testWidgets('stuck scrolled-past cells apply custom pinTheme.fill when '
        'MzTableThemeData.color != null, matching leading pinned columns', (
      tester,
    ) async {
      const surface = Color(0xffffffff);
      const headerBg = Color(0xff114488);
      const pinFill = Color(0xffd0e0f0);
      final hScroll = ScrollController();
      addTearDown(hScroll.dispose);
      // Empty titles and data text so pixel samples read cell backgrounds
      // rather than text glyphs.
      final cols = [
        MzColumn(
          id: 'pinnedLead',
          title: '',
          pin: MzColumnPin.leading,
          width: const MzColumnWidth.fixed(60),
          text: (_) => '',
        ),
        MzColumn(
          id: 'a',
          title: '',
          width: const MzColumnWidth.fixed(80),
          text: (_) => '',
        ),
        MzColumn(
          id: 'stickLead',
          title: '',
          pin: MzColumnPin.leadingWhenScrolledPast,
          width: const MzColumnWidth.fixed(60),
          text: (_) => '',
        ),
        MzColumn(
          id: 'mid1',
          title: '',
          width: const MzColumnWidth.fixed(100),
          text: (_) => '',
        ),
        MzColumn(
          id: 'mid2',
          title: '',
          width: const MzColumnWidth.fixed(100),
          text: (_) => '',
        ),
        MzColumn(
          id: 'stickTrail',
          title: '',
          pin: MzColumnPin.trailingWhenScrolledPast,
          width: const MzColumnWidth.fixed(60),
          text: (_) => '',
        ),
        MzColumn(
          id: 'z',
          title: '',
          width: const MzColumnWidth.fixed(80),
          text: (_) => '',
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: _shot,
              child: SizedBox(
                width: 300,
                height: 120,
                child: MzTableTheme.merge(
                  data: const MzTableThemeData(
                    color: surface,
                    dataRowHeight: 40,
                    headerTheme: MzTableRowThemeData(
                      height: 40,
                      decoration: MzRowDecoration(color: headerBg),
                    ),
                    pinTheme: MzTablePinThemeData(
                      fill: pinFill,
                      shadow: MzPinShadow.none,
                    ),
                  ),
                  child: MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    itemExtent: 40,
                    columns: cols,
                    horizontalDetails: ScrollableDetails.horizontal(
                      controller: hScroll,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      // Scroll past column 'a' so stickLead sticks beside pinnedLead
      // (x 60..120) and stickTrail sticks at the trailing edge (x 240..300).
      hScroll.jumpTo(100);
      await tester.pump();

      final shot = await _capture(tester);
      // Header keeps headerBg across pinned and stuck cells.
      expect(shot.at(30, 20), headerBg);
      expect(shot.at(90, 20), headerBg);
      expect(shot.at(270, 20), headerBg);

      // Data row 0: regular pinned leading (x=30), stuck leading (x=90), and
      // stuck trailing (x=270) all paint pinFill, while body (x=180) paints
      // surface.
      expect(shot.at(30, 60), pinFill);
      expect(shot.at(90, 60), pinFill);
      expect(shot.at(270, 60), pinFill);
      expect(shot.at(180, 60), surface);
    });

    testWidgets(
      'stuck scrolled-past cells on odd striped rows match regular pinned '
      'columns pixel-for-pixel when custom pinTheme.fill is set',
      (tester) async {
        const surface = Color(0xffffffff);
        const stripeBg = Color(0xffe0e8f0);
        const pinFill = Color(0xffd0e0f0);
        final hScroll = ScrollController();
        addTearDown(hScroll.dispose);
        final cols = [
          MzColumn(
            id: 'pinnedLead',
            title: 'PL',
            pin: MzColumnPin.leading,
            width: const MzColumnWidth.fixed(60),
            text: (_) => '',
          ),
          MzColumn(
            id: 'a',
            title: 'A',
            width: const MzColumnWidth.fixed(80),
            text: (_) => '',
          ),
          MzColumn(
            id: 'stickLead',
            title: 'SL',
            pin: MzColumnPin.leadingWhenScrolledPast,
            width: const MzColumnWidth.fixed(60),
            text: (_) => '',
          ),
          MzColumn(
            id: 'mid1',
            title: 'M1',
            width: const MzColumnWidth.fixed(100),
            text: (_) => '',
          ),
          MzColumn(
            id: 'mid2',
            title: 'M2',
            width: const MzColumnWidth.fixed(100),
            text: (_) => '',
          ),
          MzColumn(
            id: 'stickTrail',
            title: 'ST',
            pin: MzColumnPin.trailingWhenScrolledPast,
            width: const MzColumnWidth.fixed(60),
            text: (_) => '',
          ),
          MzColumn(
            id: 'z',
            title: 'Z',
            width: const MzColumnWidth.fixed(80),
            text: (_) => '',
          ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: _shot,
                child: SizedBox(
                  width: 300,
                  height: 160,
                  child: MzTableTheme.merge(
                    data: const MzTableThemeData(
                      color: surface,
                      dataRowHeight: 40,
                      stripeDecoration: MzRowDecoration(color: stripeBg),
                      pinTheme: MzTablePinThemeData(
                        fill: pinFill,
                        shadow: MzPinShadow.none,
                      ),
                    ),
                    child: MzTable.builder(
                      rowCount: 3,
                      rowKey: (i) => i,
                      itemExtent: 40,
                      columns: cols,
                      horizontalDetails: ScrollableDetails.horizontal(
                        controller: hScroll,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        hScroll.jumpTo(100);
        await tester.pump();

        final shot = await _capture(tester);
        // Odd striped row 1 (y=100): regular leading pinned (x=30), stuck
        // leading (x=90), and stuck trailing (x=270) all match pinFill
        // pixel-for-pixel while scrolling body (x=180) keeps stripeBg.
        expect(shot.at(30, 100), pinFill);
        expect(shot.at(90, 100), pinFill);
        expect(shot.at(270, 100), pinFill);
        expect(shot.at(180, 100), stripeBg);
      },
    );

    testWidgets(
      'stuck scrolled-past cells match plain body selection and hover tint '
      'under default theme without double compositing',
      (tester) async {
        final hScroll = ScrollController();
        addTearDown(hScroll.dispose);
        final cols = [
          MzColumn(
            id: 'a',
            title: 'A',
            width: const MzColumnWidth.fixed(100),
            text: (i) => '',
          ),
          MzColumn(
            id: 'stickLead',
            title: 'SL',
            pin: MzColumnPin.leadingWhenScrolledPast,
            width: const MzColumnWidth.fixed(80),
            text: (i) => '',
          ),
          MzColumn(
            id: 'mid1',
            title: 'M1',
            width: const MzColumnWidth.fixed(100),
            text: (i) => '',
          ),
          MzColumn(
            id: 'mid2',
            title: 'M2',
            width: const MzColumnWidth.fixed(100),
            text: (i) => '',
          ),
          MzColumn(
            id: 'stickTrail',
            title: 'ST',
            pin: MzColumnPin.trailingWhenScrolledPast,
            width: const MzColumnWidth.fixed(80),
            text: (i) => '',
          ),
          MzColumn(
            id: 'z',
            title: 'Z',
            width: const MzColumnWidth.fixed(100),
            text: (i) => '',
          ),
        ];
        // Default theme: color == null and pinTheme.fill == null.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: RepaintBoundary(
                  key: _shot,
                  child: Builder(
                    builder: (context) => ColoredBox(
                      color: MzTableTokens.of(context).colors.surface,
                      child: SizedBox(
                        width: 300,
                        height: 200,
                        child: MzTableTheme.merge(
                          data: const MzTableThemeData(
                            dataRowHeight: 40,
                            headerTheme: MzTableRowThemeData(height: 40),
                            pinTheme: MzTablePinThemeData(
                              shadow: MzPinShadow.none,
                            ),
                          ),
                          child: MzTable.builder(
                            rowCount: 3,
                            rowKey: (i) => i,
                            itemExtent: 40,
                            columns: cols,
                            horizontalDetails: ScrollableDetails.horizontal(
                              controller: hScroll,
                            ),
                            selection: MzTableSelection.rows(
                              selected: const MzSelectedRows({0}),
                              onChanged: (_) {},
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        hScroll.jumpTo(120);
        await tester.pump();

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(150, 140));
        await tester.pump();

        final shot = await _capture(tester);
        final unselectedBody = shot.at(150, 100);

        // Row 0 (selected): stuck cells must match plain body single-composited
        // selection fill (no 2x alpha stacking).
        final bodySelected = shot.at(150, 60);
        expect(bodySelected, isNot(unselectedBody));
        expect(shot.at(40, 60), bodySelected);
        expect(shot.at(260, 60), bodySelected);

        // Row 2 (hovered): stuck cells must match plain body single-composited
        // hover fill (no 2x alpha stacking).
        final bodyHovered = shot.at(150, 140);
        expect(bodyHovered, isNot(unselectedBody));
        expect(shot.at(40, 140), bodyHovered);
        expect(shot.at(260, 140), bodyHovered);
      },
    );

    testWidgets(
      'row decoration gradient (_paintFill) and cell gradient (_paintGradient) '
      'dispose one-shot shaders immediately after painting',
      (tester) async {
        const rowGrad = LinearGradient(
          colors: [Color(0xff112233), Color(0xff445566)],
        );
        const cellGrad = LinearGradient(
          colors: [Color(0xffaa0000), Color(0xff00aa00)],
        );
        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 120,
            child: MzTable.builder(
              rowCount: 1,
              rowKey: (i) => i,
              itemExtent: 40,
              style: MzTableStyle(
                row: (_) => const MzRowStyle(
                  decoration: WidgetStatePropertyAll(
                    MzRowDecoration(gradient: rowGrad),
                  ),
                ),
              ),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(150),
                  text: (i) => 'a$i',
                  cellStyle: const MzCellStyle(gradient: cellGrad),
                ),
              ],
            ),
          ),
        );

        final row = rowsOf(tester, role: MzTableRowRole.data).single;
        final shaders = <ui.Shader>[];
        expect(
          row,
          paints..everything((method, args) {
            if ((method == #drawRect || method == #drawRRect) &&
                args[1] is Paint) {
              if ((args[1] as Paint).shader case final s?) shaders.add(s);
            }
            return true;
          }),
        );
        expect(shaders, hasLength(greaterThanOrEqualTo(2)));
        for (final s in shaders) {
          expect(s.debugDisposed, isTrue);
        }
      },
    );

    testWidgets(
      'shimmer saving and row gradient fill reset _fill.color to opaque '
      '0xFFFFFFFF after translucent/transparent fills',
      (tester) async {
        const rowGrad = LinearGradient(
          colors: [Color(0xFF112233), Color(0xFF445566)],
        );
        await pumpApp(
          tester,
          SizedBox(
            width: 360,
            height: 160,
            child: MzTableTheme(
              data: const MzTableThemeData(
                cellTheme: MzTableCellThemeData(
                  savingStyle: MzCellSavingStyle.shimmer,
                  savingColor: Color(0xFF0077CC),
                  savingPeriod: Duration(milliseconds: 600),
                ),
              ),
              child: MzTable.builder(
                rowCount: 2,
                rowKey: (i) => i,
                itemExtent: 40,
                style: MzTableStyle(
                  row: (i) => MzRowStyle(
                    decoration: WidgetStatePropertyAll(
                      i == 0
                          ? const MzRowDecoration(color: Color(0x0A000000))
                          : const MzRowDecoration(
                              color: Color(0x10FF0000),
                              gradient: rowGrad,
                            ),
                    ),
                  ),
                ),
                editing: const MzTableEditing(
                  saving: {
                    0: {'b', 'w'},
                  },
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(100),
                    text: (i) => 'a$i',
                    // Transparent fill immediately before saving cell 'b'
                    // leaves _fill.color alpha at 0x00 if shimmer omits reset.
                    cellStyle: const MzCellStyle(
                      background: WidgetStatePropertyAll(Color(0x00FF0000)),
                    ),
                  ),
                  MzColumn(
                    id: 'b',
                    width: const MzColumnWidth.fixed(120),
                    text: (i) => 'b$i',
                  ),
                  MzColumn(
                    id: 'w',
                    width: const MzColumnWidth.fixed(120),
                    cellBuilder: (_, cell) => Text('w${cell.row}'),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        List<(Rect, Color, ui.Shader)> shaderDraws(RenderMzTableRow row) {
          final draws = <(Rect, Color, ui.Shader)>[];
          expect(
            row,
            paints..everything((method, args) {
              if ((method == #drawRect || method == #drawRRect) &&
                  args[1] is Paint) {
                final paint = args[1] as Paint;
                if (paint.shader case final sh?) {
                  final rect = args[0] is RRect
                      ? (args[0] as RRect).outerRect
                      : args[0] as Rect;
                  draws.add((rect, paint.color, sh));
                }
              }
              return true;
            }),
          );
          return draws;
        }

        // Row 0: both painted cell 'b' and widget cell 'w' shimmer with full
        // opaque _fill.color (alpha 0xFF) despite preceding transparent fill.
        final row0 = rowsOf(
          tester,
          role: MzTableRowRole.data,
        ).firstWhere((r) => r.index == 0);
        final shimmerDraws = shaderDraws(row0);
        expect(shimmerDraws, hasLength(2));
        for (final (_, color, shader) in shimmerDraws) {
          expect(color, const Color(0xFFFFFFFF));
          expect(shader.debugDisposed, isTrue);
        }

        // Row 1: MzRowDecoration with both translucent color and gradient
        // paints the gradient with opaque _fill.color (alpha 0xFF).
        final row1 = rowsOf(
          tester,
          role: MzTableRowRole.data,
        ).firstWhere((r) => r.index == 1);
        final gradDraws = shaderDraws(row1);
        expect(gradDraws, hasLength(1));
        expect(gradDraws.single.$2, const Color(0xFFFFFFFF));
        expect(gradDraws.single.$3.debugDisposed, isTrue);
      },
    );

    testWidgets(
      'ghost-mode column drag on clipped non-composited widget cell '
      'composites inside ClipRectLayer and resets needsCompositing at rest',
      (tester) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        var mode = MzDragSourceMode.ghost;
        late StateSetter rebuild;

        await pumpApp(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 3,
                rowKey: (i) => i,
                itemExtent: 40,
                horizontalDetails: ScrollableDetails.horizontal(
                  controller: horizontal,
                ),
                columns: [
                  MzColumn(
                    id: 'pin',
                    title: 'Pin',
                    width: const MzColumnWidth.fixed(100),
                    pin: MzColumnPin.leading,
                    text: (i) => 'P$i',
                  ),
                  MzColumn(
                    id: 'w1',
                    title: 'W1',
                    width: const MzColumnWidth.fixed(120),
                    addRepaintBoundaries: false,
                    cellBuilder: (_, _) =>
                        const ColoredBox(color: Color(0xFF00AA00)),
                  ),
                  MzColumn(
                    id: 'w2',
                    title: 'W2',
                    width: const MzColumnWidth.fixed(120),
                    addRepaintBoundaries: false,
                    cellBuilder: (_, _) =>
                        const ColoredBox(color: Color(0xFF0000AA)),
                  ),
                  MzColumn(
                    id: 'w3',
                    title: 'W3',
                    width: const MzColumnWidth.fixed(120),
                    addRepaintBoundaries: false,
                    cellBuilder: (_, _) =>
                        const ColoredBox(color: Color(0xFFAA0000)),
                  ),
                ],
                columnReordering: MzColumnReordering(
                  sourceMode: mode,
                  displaceColumns: false,
                  onReorder: (_) {},
                ),
              );
            },
          ),
          size: const Size(260, 200),
        );

        RenderMzTableRow row0() => rowsOf(
          tester,
          role: MzTableRowRole.data,
        ).firstWhere((r) => r.index == 0);

        List<OpacityLayer> ghostOpacityLayers() {
          final found = <OpacityLayer>[];
          void walk(Layer layer) {
            if (layer is OpacityLayer && layer.alpha == 90) found.add(layer);
            if (layer is ContainerLayer) {
              for (var c = layer.firstChild; c != null; c = c.nextSibling) {
                walk(c);
              }
            }
          }

          walk(tester.binding.renderViews.first.debugLayer!);
          return found;
        }

        // At rest (unscrolled and scrolled/clipped), needsCompositing is false.
        expect(row0().needsCompositing, isFalse);
        horizontal.jumpTo(40);
        await tester.pump();
        expect(row0().needsCompositing, isFalse);
        expect(ghostOpacityLayers(), isEmpty);

        // Start ghost drag on clipped body widget column 'w1'.
        final gesture = await tester.startGesture(
          cellRect(tester, headerRow(), 'w1')!.center,
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveBy(const Offset(20, 0));
        await tester.pump();

        expect(row0().needsCompositing, isTrue);
        final ghosts = ghostOpacityLayers();
        expect(ghosts, hasLength(3));
        for (final opacity in ghosts) {
          ClipRectLayer? bodyClip;
          for (var p = opacity.parent; p != null; p = p.parent) {
            if (p is ClipRectLayer &&
                p.clipRect != null &&
                p.clipRect!.left >= 100.0 &&
                p.clipRect!.right <= 260.0) {
              bodyClip = p;
              break;
            }
          }
          expect(
            bodyClip,
            isNotNull,
            reason:
                'ghost OpacityLayer must stay inside body ClipRectLayer '
                'clear of the 100px leading pinned column',
          );
          // Subsequent widget cell ('w2') paints as a sibling inside the same
          // body ClipRectLayer, never escaping over the pinned column.
          expect(opacity.nextSibling, isA<PictureLayer>());
        }

        // Switching sourceMode to hidden drops compositing; ghost restores it.
        rebuild(() => mode = MzDragSourceMode.hidden);
        await tester.pump();
        expect(row0().needsCompositing, isFalse);
        expect(ghostOpacityLayers(), isEmpty);

        rebuild(() => mode = MzDragSourceMode.ghost);
        await tester.pump();
        expect(row0().needsCompositing, isTrue);
        expect(ghostOpacityLayers(), hasLength(3));

        // Ending the drag restores needsCompositing == false and clears layers.
        await gesture.up();
        await tester.pumpAndSettle();
        expect(row0().needsCompositing, isFalse);
        expect(ghostOpacityLayers(), isEmpty);
      },
    );

    testWidgets(
      'MzTreeGuides directional gradients resolve textDirection in LTR and RTL '
      'and recreate/dispose cached shaders on direction flips',
      (tester) async {
        const restingLinear = LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [Color(0xFF1565C0), Color(0xFF42A5F5)],
        );
        const restingRadial = RadialGradient(
          center: AlignmentDirectional.topStart,
          radius: 1,
          colors: [Color(0xFF1565C0), Color(0xFF90CAF9)],
        );
        const activeDirectional = LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: [Color(0xFF2E7D32), Color(0xFF66BB6A)],
        );
        const hoverDirectional = RadialGradient(
          center: AlignmentDirectional.topStart,
          radius: 1,
          colors: [Color(0xFFE65100), Color(0xFFFFB74D)],
        );
        const hlGradient = LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [Color(0xFF6A1B9A), Color(0xFFCE93D8)],
        );
        const hlGlowRadial = RadialGradient(
          center: AlignmentDirectional.topStart,
          radius: 1,
          colors: [Color(0xFF00838F), Color(0x0000838F)],
        );

        var dir = TextDirection.ltr;
        Gradient resting = restingLinear;
        Gradient? activeGrad = activeDirectional;
        Gradient? hoverGrad = hoverDirectional;
        int? activeIndex = 1;
        late StateSetter rebuild;

        // 24 rows (960px tall in a 240px viewport) also exercises mirrored
        // resting gradient bands when scrolling into odd bands.
        final scroll = ScrollController();
        addTearDown(scroll.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return Directionality(
                  textDirection: dir,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 320,
                      height: 240,
                      child: MzTable.builder(
                        rowCount: 24,
                        rowKey: (i) => i,
                        itemExtent: 40,
                        verticalDetails: ScrollableDetails.vertical(
                          controller: scroll,
                        ),
                        treeAt: (i) => i == 0
                            ? const MzTreeNode(
                                depth: 0,
                                hasChildren: true,
                                expanded: true,
                              )
                            : MzTreeNode(
                                depth: 1,
                                hasChildren: false,
                                expanded: false,
                                isLastSibling: i == 23,
                              ),
                        tree: MzTableTree(
                          guides: MzTreeGuides.solid(
                            gradient: resting,
                            activeGradient: activeGrad,
                            hoverGradient: hoverGrad,
                            activeIndex: activeIndex,
                            highlight: const MzTreeGuideHighlight(
                              gradient: hlGradient,
                              glowGradient: hlGlowRadial,
                              glowWidth: 4,
                              duration: Duration.zero,
                            ),
                          ),
                        ),
                        columns: [
                          MzColumn(
                            id: 'name',
                            title: 'Name',
                            width: const MzColumnWidth.fixed(300),
                            text: (i) => 'Item $i',
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        final row1 = renderRow(tester, dataRow(1));
        final ltrResting = row1.debugCachedRestingGuideShader;
        final ltrBranch = row1.debugCachedBranchGuideShader;
        expect(ltrResting, isNotNull);
        expect(ltrBranch, isNotNull);

        // Flip LTR -> RTL: cached resting and branch shaders must be recreated
        // for the new TextDirection without assertion errors.
        rebuild(() => dir = TextDirection.rtl);
        await tester.pump();
        expect(tester.takeException(), isNull);
        final rtlResting = row1.debugCachedRestingGuideShader;
        final rtlBranch = row1.debugCachedBranchGuideShader;
        expect(rtlResting, isNotNull);
        expect(rtlBranch, isNotNull);
        expect(identical(rtlResting, ltrResting), isFalse);
        expect(identical(rtlBranch, ltrBranch), isFalse);

        // Switch resting to RadialGradient(AlignmentDirectional) and exercise
        // hoverGradient (when activeIndex is null) + highlight.gradient
        // fallback across both RTL and LTR.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(310, 0));

        rebuild(() {
          resting = restingRadial;
          activeIndex = null;
        });
        await tester.pump();
        await mouse.moveTo(row1.localToGlobal(const Offset(260, 20)));
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Exercise MzTreeGuideHighlight.gradient fallback (hoverGradient null).
        rebuild(() {
          hoverGrad = null;
          activeGrad = null;
          dir = TextDirection.ltr;
        });
        await tester.pump();
        await mouse.moveTo(row1.localToGlobal(const Offset(30, 20)));
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Scroll into odd mirrored band with AlignmentDirectional
        // LinearGradient in both LTR and RTL.
        rebuild(() {
          resting = restingLinear;
          activeIndex = 10;
        });
        scroll.jumpTo(320);
        await tester.pump();
        expect(tester.takeException(), isNull);

        rebuild(() => dir = TextDirection.rtl);
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Unmount cleanly to verify leak-free shader disposal.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _RichMarks extends MzCellMarks with ChangeNotifier {
  @override
  Set<Object> get markedColumns => const {'b'};

  @override
  MzCellBar? barAt(Object rowKey, Object columnId) =>
      const MzCellBar(0.6, Colors.green);
}

class _SimpleMarks extends MzCellMarks with ChangeNotifier {
  @override
  Set<Object> get markedColumns => const {'tiny'};

  @override
  MzCellIcon? iconAt(Object rowKey, Object columnId) =>
      const MzCellIcon(Icons.star);
}
