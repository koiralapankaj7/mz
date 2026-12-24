// Consolidated tests for rendering/render_mz_table_row_text_test.dart.

import 'dart:io';
import 'dart:math' as math;
import 'dart:math' show Random;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

import '../support/fuzz_seeds.dart';
import '../support/perf_harness.dart';
import '../support/table_harness.dart';

// ---- cache (render_mz_table_row_text_cache_test.dart) ----
// Painted text is laid out once per text, style and width, whichever row
// lays it out: rows scrolled into view, rows built again and per-cell
// format styles reuse the paragraphs other rows laid out.
//
// The port of test/legacy/cells/mz_painted_cell_text_cache_test.dart (rows
// by index). The legacy fitted-text layouts and lookups are the table's
// text cache misses and lookups (hits + misses). The legacy merged-style
// memo (MzPaintedStyles) is gone: a style made per cell is compared by
// value in the cache key, so "bounded" is the cache's entry count. The
// sideways scroll goes through a controller (the table's sideways
// position is not a Scrollable widget's).

const _columnCount = 30;

/// [_columnCount] columns whose text overflows its cell, so each cell is
/// ellipsized (laid out against the cell width).
List<MzColumnNode> _columns(
  String tag, {
  TextStyle? style,
  MzCellStyle? Function(int row)? format,
}) => [
  for (var c = 0; c < _columnCount; c++)
    MzColumn(
      id: c,
      width: const MzColumnWidth.fixed(60),
      text: (row) => '$tag r$row c$c overflowing text',
      cellStyle: MzCellStyle.from(textStyle: style),
      cellFormat: format,
    ),
];

/// Pumps a 30-column table of 200 rows; returns a callback that rebuilds
/// the table's parent.
Future<VoidCallback> _pumpTable(
  WidgetTester tester,
  String tag, {
  TextStyle? style,
  MzCellStyle? Function(int row)? format,
  ScrollController? horizontal,
}) async {
  late StateSetter setState;
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 600,
            height: 440,
            child: StatefulBuilder(
              builder: (context, set) {
                setState = set;
                return MzTableTheme(
                  data: const MzTableThemeData(dataRowHeight: 40),
                  child: MzTable.builder(
                    rowCount: 200,
                    columns: _columns(tag, style: style, format: format),
                    horizontalDetails: ScrollableDetails.horizontal(
                      controller: horizontal,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return () => setState(() {});
}

String _long(int row) => 'row $row with a text of more than one line';

ScrollPosition _vertical(WidgetTester tester) => tester
    .stateList<ScrollableState>(find.byType(Scrollable))
    .firstWhere((s) => s.axisDirection == AxisDirection.down)
    .position;

MzTextCache _cache(WidgetTester tester) =>
    MzTableScope.of(tester.element(find.byType(RawMzTableRow).first)).textCache;

/// The painted cells of one body row's column window.
Iterable<RenderMzTableRow> _dataRows(WidgetTester tester) =>
    rowsOf(tester, role: MzTableRowRole.data);

/// The texts of a row in the view that are in the view themselves.
int _paintedCells(WidgetTester tester) =>
    _dataRows(tester).map((row) => row.debugParagraphs.length).reduce(math.max);

/// Paragraphs laid out while [action] runs.
Future<int> _layoutsDuring(
  WidgetTester tester,
  Future<void> Function() action,
) async {
  final cache = _cache(tester);
  final before = cache.misses;
  await action();
  return cache.misses - before;
}

// ---- cost (render_mz_table_row_text_cost_test.dart) ----
// How often a row lays its painted text out. One ellipsized line is laid out
// once, at the cell's width, whether it overflows or fits (before: 'r49983
// c15', 140 px in a 120 px column, was laid out at its own width and again
// ellipsized: 1,410 layouts for 705 cells).
//
// The port of test/legacy/cell_row/mz_cell_row_render_text_cost_test.dart
// (rows by index; the text layouts are the table's text cache misses; the
// table's text cache is its own, so no cache is cleared). The resize is
// rewritten to the contract: the app owns column widths (blueprint §2.3),
// so a resize drag's steps are new column widths the app passes.

// ---- fidelity (render_mz_table_row_text_fidelity_test.dart) ----
// A row's painted text as it lays it out: ellipsis and clipping, a font
// change, wrapping to the row's room, line breaks and alignment; widget
// cells that read inherited widgets; and rows without a fixed height,
// which measure the columns that drive their height wherever they are.
//
// The 1:1 port of test/legacy/cell_row/mz_cell_row_text_fidelity_test.dart
// (the one data row of a table with no header, columns 100 wide). The
// cell painter and MzPaintedCell are gone (the row reads its text from
// the columns at render time, blueprint §2.5, R13), so a painted cell's
// settings are its column's (maxLines, textOverflow, its cell style's
// alignment) and
// the "contextual painter" cases are the widget cells' (cellBuilder),
// which read inherited widgets as any widget does. Rewritten to the
// contract: "rows without a column window" is a row whose cache extent
// covers every column; MzPaintedCell.copyWith is MzColumn.copyWith; the
// minimum height a row honours is the theme's row height (a table row
// has no parent minimum of its own). Dropped: "a cell text scaler
// overrides the row scaler" (a painted cell's own scaler was
// MzPaintedCell's; rows lay out at the table's text scale).

const _width = 100.0;

List<MzColumnNode> _fidelityColumns({
  int count = 3,
  String Function(int column)? text,
  int? maxLines = 1,
  TextOverflow overflow = TextOverflow.clip,
  AlignmentGeometry? alignment,
  MzColumnCellBuilder? Function(int column)? builder,
  bool? Function(int column)? drives,
}) => [
  for (var i = 0; i < count; i++)
    MzColumn(
      id: 'c$i',
      width: const MzColumnWidth.fixed(_width),
      text: builder?.call(i) != null ? null : (_) => text?.call(i) ?? 'c$i',
      maxLines: maxLines,
      textOverflow: overflow,
      cellStyle: alignment == null
          ? null
          : MzCellStyle.from(alignment: alignment),
      cellBuilder: builder?.call(i),
      drivesHeight: drives?.call(i),
    ),
];

Widget _host(
  List<MzColumnNode> columns, {
  double? itemExtent = 40,
  double width = 300,
  double columnCacheExtent = 100,
  double dataRowHeight = 20,
  ScrollController? horizontal,
  Widget Function(Widget table)? wrap,
}) {
  final table = MzTable(
    delegate: const MzTableBuilderDelegate(rowCount: 1),
    header: null,
    itemExtent: itemExtent,
    columns: columns,
    horizontalDetails: horizontal == null
        ? null
        : ScrollableDetails.horizontal(controller: horizontal),
    performance: MzTablePerformance(columnCacheExtent: columnCacheExtent),
  );
  return MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          height: 400,
          child: MzTableTheme.merge(
            data: MzTableThemeData(dataRowHeight: dataRowHeight),
            child: wrap?.call(table) ?? table,
          ),
        ),
      ),
    ),
  );
}

/// Paragraphs drawn by [object] and its descendants, in order.
List<ui.Paragraph> _paragraphs(RenderObject object) {
  final drawn = <ui.Paragraph>[];
  expect(
    object,
    paints..everything((method, arguments) {
      if (method == #drawParagraph) drawn.add(arguments[0]! as ui.Paragraph);
      return true;
    }),
  );
  return drawn;
}

class _Marker extends InheritedWidget {
  const _Marker({required this.value, required super.child});

  final String value;

  @override
  bool updateShouldNotify(_Marker oldWidget) => value != oldWidget.value;
}

/// A scroll controller disposed when the test ends.
ScrollController _scrollController() {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  return controller;
}

// ---- richText (render_mz_table_row_rich_text_test.dart) ----
// Rich text in painted cells: MzColumn.richText paints styled runs with
// the plain cells' lines, overflow, alignment, row height and semantics.
//
// The 1:1 port of test/legacy/cells/mz_painted_cell_rich_text_test.dart
// (rows by index). MzPaintedCell is gone (the row lays the column's text
// out itself, blueprint §2.5): its value case (plain text of a span) is
// the semantics case here, which reads the span's plain text. Rewritten to
// the contract: MzTableStyle.painter is a paint-time callback that returns
// no cell (st1 decision 4), so "a cellPainter can return rich cells" is a
// column's richText that overflows its cell, clipped on one line.

class _Row {
  const _Row(this.id, this.values);
  final int id;
  final List<double> values;

  String get text => values.map((v) => v.toStringAsFixed(1)).join('\n');
}

const _grey = TextStyle(color: Color(0xff999999));
const _bold = TextStyle(fontWeight: FontWeight.w700);

const _rows = [
  _Row(1, [8, 0, 0]),
  _Row(2, [0]),
  _Row(3, [1.5, 2, 0]),
];

/// One line per value, zero lines grey.
TextSpan _lines(int i) => TextSpan(
  children: [
    for (final (n, v) in _rows[i].values.indexed)
      TextSpan(
        text: '${n == 0 ? '' : '\n'}${v.toStringAsFixed(1)}',
        style: v == 0 ? _grey : _bold,
      ),
  ],
);

List<MzColumnNode> _richTextColumns({
  int? maxLines = 3,
  TextOverflow overflow = TextOverflow.ellipsis,
  double width = 120,
}) => [
  MzColumn(
    id: 'id',
    width: const MzColumnWidth.fixed(60),
    text: (i) => '#${_rows[i].id}',
  ),
  MzColumn(
    id: 'hours',
    width: MzColumnWidth.fixed(width),
    text: (i) => _rows[i].text,
    richText: _lines,
    maxLines: maxLines,
    textOverflow: overflow,
    cellStyle: const MzCellStyle(alignment: AlignmentDirectional.centerEnd),
    overflowTooltip: true,
  ),
];

Widget _richTextHost(Widget table) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 400, child: table),
    ),
  ),
);

void main() {
  group('cache', () {
    const style = TextStyle(fontSize: 13);

    for (final rowHeight in [30.0, null]) {
      testWidgets('a text the engine refuses is reported and leaves only its '
          'own cell blank, in rows ${rowHeight ?? 'of automatic height'}', (
        tester,
      ) async {
        final halfAnEmoji = '\u{1F600}'.substring(0, 1);
        final columns = [
          MzColumn(
            id: 'merged',
            width: const MzColumnWidth.fixed(100),
            text: (row) => row == 0 ? halfAnEmoji : '${row ~/ 3}',
            spanRowsWhen: (a, b) => a ~/ 3 == b ~/ 3,
          ),
          for (final id in ['a', 'b'])
            MzColumn(
              id: id,
              width: const MzColumnWidth.fixed(100),
              text: (row) => id == 'a' && row == 1 ? halfAnEmoji : '$id $row',
            ),
        ];
        Future<void> pump() => tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: 6,
                  itemExtentBuilder: (_) => rowHeight,
                  tooltips: const MzCellTooltips(overflow: true),
                  columns: columns,
                ),
              ),
            ),
          ),
        );
        await pump();
        expect('${tester.takeException()}', contains('exceptions (2)'));
        // Those of b and of the merged cell, whose first row has no text.
        expect(_dataRows(tester).elementAt(1).debugParagraphs, hasLength(2));
        await pump();

        final row = _dataRows(tester).elementAt(1);
        expect(row.isCutAt('a'), isFalse);
        expect(row.debugTextRects.keys, contains('b'));
        expect(row.debugTextRects.keys, isNot(contains('a')));
        expect(
          _dataRows(tester).elementAt(3).debugPaintedParagraphs,
          contains('merged'),
        );
        expect(tester.takeException(), isNull);
      });
    }

    for (final (column, place) in [(1, 'in'), (7, 'out of')]) {
      group('in a column $place the window that sets the row height,', () {
        var text = '';
        final columns = [
          for (var c = 0; c < 8; c++)
            MzColumn(
              id: c,
              width: const MzColumnWidth.fixed(100),
              maxLines: null,
              drivesHeight: true,
              text: (row) => row == 1 && c == column ? text : 'c$c r$row',
            ),
        ];
        Future<void> show(
          WidgetTester tester,
          String value, {
          ScrollController? sideways,
        }) => tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 200,
                child: MzTable.builder(
                  rowCount: 4,
                  dataVersion: text = value,
                  itemExtentBuilder: (_) => null,
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: sideways,
                  ),
                  performance: const MzTablePerformance(columnCacheExtent: 0),
                  columns: columns,
                ),
              ),
            ),
          ),
        );

        testWidgets('a text the engine refuses is reported once', (
          tester,
        ) async {
          final sideways = ScrollController();
          addTearDown(sideways.dispose);
          final reports = <String>[];
          final report = FlutterError.onError;
          FlutterError.onError = (details) => reports.add('${details.context}');
          final halfAnEmoji = '\u{1F600}'.substring(0, 1);
          for (var i = 0; i < 2; i++) {
            await show(tester, halfAnEmoji, sideways: sideways);
          }
          for (final offset in [30.0, 110.0, 500.0, 110.0, 0.0]) {
            sideways.jumpTo(offset);
            await tester.pump();
          }
          final first = reports.length;
          // It counts anew once the cell showed another text.
          await show(tester, 'whole', sideways: sideways);
          await show(tester, halfAnEmoji, sideways: sideways);
          FlutterError.onError = report;
          expect(reports, everyElement(contains('row 1, column $column')));
          expect((first, reports.length), (1, 2));
        });

        testWidgets('another text gives the row its height', (tester) async {
          double height() => _dataRows(tester).elementAt(1).size.height;
          await show(tester, 'short');
          final short = height();
          await show(tester, 'one\ntwo\nthree');
          expect(height(), greaterThan(short));
          await show(tester, 'short');
          expect(height(), short);
        });
      });
    }

    testWidgets('only the texts in the view are laid out', (tester) async {
      await _pumpTable(tester, 'view', style: style);
      final rows = _dataRows(tester).toList();
      final (inView, outside) = (rows.take(10), rows.skip(10));
      expect(outside, isNotEmpty, reason: 'the cache area has rows');
      for (final row in inView) {
        expect(row.debugParagraphs, hasLength(10));
        expect(row.debugCellTexts.length, greaterThan(10));
      }
      for (final row in outside) {
        expect(row.debugParagraphs, isEmpty);
        expect(row.debugCellTexts.length, greaterThan(10));
      }
    });

    testWidgets('the text of merged cells is laid out in the view only', (
      tester,
    ) async {
      MzColumn column(int id, {bool isMerged = false}) => MzColumn(
        id: id,
        width: const MzColumnWidth.fixed(100),
        text: (row) => isMerged ? 'merged ${row ~/ 3}' : '$id $row',
        spanRowsWhen: isMerged ? (a, b) => a ~/ 3 == b ~/ 3 : null,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 240,
              child: MzTable.builder(
                rowCount: 60,
                itemExtent: 40,
                performance: const MzTablePerformance(columnCacheExtent: 500),
                columns: [
                  column(0, isMerged: true),
                  for (var id = 1; id < 4; id++) column(id),
                  column(4, isMerged: true),
                ],
              ),
            ),
          ),
        ),
      );
      final rows = [..._dataRows(tester)];
      expect(rows.length, greaterThan(5));
      expect(rows.first.debugWindow, contains(4));
      for (final row in rows) {
        final isInView = row.index < 5; // The header is as high as a row.
        expect(
          row.debugParagraphs,
          hasLength(isInView ? (row.index % 3 == 0 ? 3 : 2) : 0),
          reason: 'row ${row.index}',
        );
      }
    });

    testWidgets('a text that was not laid out yet still answers for its cell', (
      tester,
    ) async {
      await _pumpTable(tester, 'ask', style: style);
      final row = _dataRows(tester).last;
      expect(row.debugParagraphs, isEmpty);
      expect(row.isCutAt(3), isTrue);
      expect(row.debugParagraphs, hasLength(1));
      expect(row.isCutAt('no such column'), isFalse);
    });

    testWidgets('rows as high as their texts lay them out before the paint', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: MzTable.builder(
              rowCount: 200,
              itemExtentBuilder: (_) => null,
              columns: const [
                MzColumn(
                  id: 'a',
                  width: .fixed(80),
                  maxLines: null,
                  text: _long,
                ),
              ],
            ),
          ),
        ),
      );
      final last = _dataRows(tester).last;
      expect(last.debugParagraphs, hasLength(1));
      expect(
        last.size.height,
        greaterThanOrEqualTo(last.debugParagraphs.single.height),
      );
    });

    testWidgets('scrolling one row lays out only the new row', (tester) async {
      final rebuild = await _pumpTable(tester, 'one', style: style);
      rebuild();
      await tester.pump();
      final painted = _paintedCells(tester);
      expect(painted, 10);
      final layouts = await _layoutsDuring(tester, () async {
        _vertical(tester).jumpTo(40);
        await tester.pump();
      });
      expect(layouts, painted);
    });

    testWidgets('rows scrolled back into view lay out no text', (tester) async {
      await _pumpTable(tester, 'back', style: style);
      _vertical(tester).jumpTo(1000);
      await tester.pump();
      final layouts = await _layoutsDuring(tester, () async {
        _vertical(tester).jumpTo(0);
        await tester.pump();
      });
      expect(layouts, 0);
    });

    testWidgets('a parent rebuild lays out no text', (tester) async {
      final rebuild = await _pumpTable(tester, 'plain');
      final layouts = await _layoutsDuring(tester, () async {
        rebuild();
        await tester.pump();
      });
      expect(layouts, 0);
    });

    testWidgets('cell format styles lay out no text on a rebuild', (
      tester,
    ) async {
      final rebuild = await _pumpTable(
        tester,
        'format',
        style: style,
        // A new style for every cell, as a format callback usually builds.
        format: (row) => MzCellStyle.from(
          textStyle: TextStyle(fontWeight: FontWeight.values[row % 3 + 3])
              .copyWith(color: row.isEven ? const Color(0xffff0000) : null),
        ),
      );
      final layouts = await _layoutsDuring(tester, () async {
        for (var i = 0; i < 5; i++) {
          rebuild();
          await tester.pump();
        }
      });
      expect(layouts, 0);
    });

    testWidgets('styles built per cell keep the merged styles bounded', (
      tester,
    ) async {
      final rebuild = await _pumpTable(
        tester,
        'memo',
        format: (row) => MzCellStyle.from(
          textStyle: TextStyle(fontWeight: FontWeight.values[row % 3 + 3]),
        ),
      );
      final held = _cache(tester).length;
      for (var i = 0; i < 20; i++) {
        rebuild();
        await tester.pump();
      }
      expect(_cache(tester).length, held);
    });

    testWidgets('a sideways scroll fits only the cells entering the window', (
      tester,
    ) async {
      // The table scrolls sideways through its own scroll context, driven
      // by the app's controller.
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await _pumpTable(tester, 'side', style: style, horizontal: horizontal);
      final rows = find.byType(RawMzTableRow).evaluate().length;
      final cache = _cache(tester);
      final before = cache.hits + cache.misses;
      // Five columns scroll out of the window and five scroll in.
      horizontal.jumpTo(5 * 60.0);
      await tester.pump();
      // Cells that stay in the window keep their fitted text: only the
      // five that come in are looked up.
      expect(cache.hits + cache.misses - before, lessThanOrEqualTo(rows * 5));
    });
  });
  group('cost', () {
    testWidgets('a jump lays each cell out once, overflowing or not', (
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
      final layouts = textLayoutsOf(tester);
      final p = await measureFrame(tester, () async {
        v.jumpTo(v.maxScrollExtent * 0.37);
      }, rows: tableRows);
      final laidOut = textLayoutsOf(tester) - layouts;
      await unmount(tester);
      expect(p.text, greaterThan(0));
      expect(laidOut, lessThanOrEqualTo(p.text), reason: '$p');
    });

    testWidgets('a column resize lays a cell that fits out at most once more', (
      tester,
    ) async {
      late HostState host;
      var width = 200.0;
      await pumpBigTable(
        tester,
        Host(
          builder: (context, state) {
            host = state;
            return MzTable.builder(
              rowCount: rowCountBig,
              rowKey: (i) => bigRows[i].id,
              columns: [
                MzColumn(
                  id: 'c0',
                  width: MzColumnWidth.fixed(width),
                  text: (r) => bigRows[r].at(0),
                ),
              ],
            );
          },
        ),
      );
      final layouts = textLayoutsOf(tester);
      final p = await measureFrames(tester, 10, (i) async {
        // A resize drag's steps: the app passes the width it previews.
        host.update(() => width = 201.0 + i);
      }, rows: tableRows);
      final laidOut = textLayoutsOf(tester) - layouts;
      final rows = find.byType(RawMzTableRow).evaluate().length;
      await unmount(tester);
      expect(p.rowLayouts, greaterThan(0));
      // The first width takes each row's line; the others none.
      expect(laidOut, lessThanOrEqualTo(rows), reason: '$p');
    });
  });
  group('fidelity', () {
    group('widget cells in context', () {
      testWidgets('read inherited widgets inside the row', (tester) async {
        final seen = <String>[];
        final columns = _fidelityColumns(
          builder: (i) => (context, vicinity) {
            final value = context
                .dependOnInheritedWidgetOfExactType<_Marker>()!
                .value;
            seen.add('${vicinity.column}:$value');
            return Text('$value ${vicinity.column}');
          },
        );
        Widget build(String marker) => _host(
          columns,
          wrap: (table) => _Marker(value: marker, child: table),
        );
        await tester.pumpWidget(build('a'));
        expect(seen, ['c0:a', 'c1:a', 'c2:a']);
        seen.clear();
        // A dependency change builds the window again.
        await tester.pumpWidget(build('b'));
        expect(seen, containsAll(['c0:b', 'c1:b', 'c2:b']));
      });

      testWidgets('a widget cell mounts in the layout that asks for it, '
          'built once', (tester) async {
        var builds = 0;
        await tester.pumpWidget(
          _host(
            _fidelityColumns(
              builder: (i) => i == 1
                  ? (_, _) {
                      builds++;
                      return const Text('probed');
                    }
                  : null,
            ),
          ),
        );
        expect(find.text('probed'), findsOneWidget);
        expect(builds, 1);
      });

      testWidgets('a focused widget cell keeps its state when the row '
          'rebuilds', (tester) async {
        Widget field() => const TextField(key: ValueKey('field'));
        final columns = _fidelityColumns(
          builder: (i) => (context, _) {
            context.dependOnInheritedWidgetOfExactType<_Marker>();
            return i == 1 ? field() : const SizedBox();
          },
        );
        Widget build(String marker) => _host(
          columns,
          itemExtent: 48,
          wrap: (table) => _Marker(value: marker, child: table),
        );
        await tester.pumpWidget(build('a'));
        await tester.tap(find.byKey(const ValueKey('field')));
        await tester.pump();
        final state = tester.state(find.byType(EditableText));
        expect(FocusManager.instance.primaryFocus?.context?.mounted, isTrue);
        await tester.pumpWidget(build('b'));
        await tester.pump();
        expect(tester.state(find.byType(EditableText)), same(state));
        expect(
          tester
              .state<EditableTextState>(find.byType(EditableText))
              .widget
              .focusNode
              .hasPrimaryFocus,
          isTrue,
        );
      });
    });

    testWidgets('a row whose cache extent covers every column paints them '
        'all', (tester) async {
      final read = <int>[];
      await tester.pumpWidget(
        _host(
          _fidelityColumns(
            count: 6,
            text: (i) {
              read.add(i);
              return 'c$i';
            },
          ),
          columnCacheExtent: 1000,
        ),
      );
      // Every column, scrolled out of view or not, and no widgets.
      expect(read.toSet(), {0, 1, 2, 3, 4, 5});
      expect(renderRow(tester, dataRow(0)).debugCellTexts.keys, [
        'c0',
        'c1',
        'c2',
        'c3',
        'c4',
        'c5',
      ]);
      expect(
        find.descendant(of: dataRow(0), matching: find.byType(Widget)),
        findsNothing,
      );
    });

    group('text fidelity', () {
      Future<List<ui.Paragraph>> pumpCell(
        WidgetTester tester,
        String text, {
        int? maxLines = 1,
        TextOverflow overflow = TextOverflow.clip,
        AlignmentGeometry? alignment,
        double rowHeight = 40,
      }) async {
        await tester.pumpWidget(
          _host(
            _fidelityColumns(
              count: 1,
              text: (_) => text,
              maxLines: maxLines,
              overflow: overflow,
              alignment: alignment,
            ),
            itemExtent: rowHeight,
          ),
        );
        return _paragraphs(renderRow(tester, dataRow(0)));
      }

      const long = 'a long label that cannot fit';

      testWidgets('ellipsis fits overflowing text to the cell', (tester) async {
        final clipped = await pumpCell(tester, long);
        expect(clipped.single.longestLine, greaterThan(_width));
        final ellipsized = await pumpCell(
          tester,
          long,
          overflow: TextOverflow.ellipsis,
        );
        expect(ellipsized.single.longestLine, lessThanOrEqualTo(_width));
        expect(ellipsized.single.didExceedMaxLines, isTrue);
      });

      testWidgets('a font change lays painted text out again', (tester) async {
        for (final (text, overflow) in const [
          ('★★★', TextOverflow.clip),
          (long, TextOverflow.ellipsis),
        ]) {
          final before = (await pumpCell(
            tester,
            text,
            overflow: overflow,
          )).single;
          // Web fallback fonts (symbols, CJK) finishing their download.
          await tester.binding.handleSystemMessage(const {
            'type': 'fontsChange',
          });
          await tester.pump();
          final after = _paragraphs(renderRow(tester, dataRow(0))).single;
          expect(identical(after, before), isFalse, reason: text);
        }
      });

      testWidgets('a font that loads after the first frame draws in its '
          'own metrics once it loads (audit 2, H2)', (tester) async {
        const style = TextStyle(fontFamily: 'LateFont', fontSize: 14);
        double drawn() =>
            _paragraphs(renderRow(tester, dataRow(0))).single.longestLine;
        await tester.pumpWidget(
          _host(
            _fidelityColumns(count: 1, text: (_) => 'Hello table'),
            wrap: (table) => DefaultTextStyle(style: style, child: table),
          ),
        );
        final fallback = drawn();
        // The font arrives (FontLoader, google_fonts), and the engine says
        // the system fonts changed.
        await tester.runAsync(
          () =>
              (FontLoader('LateFont')..addFont(
                    Future.value(
                      ByteData.sublistView(
                        File('example/assets/Roboto-Regular.ttf')
                            .readAsBytesSync(),
                      ),
                    ),
                  ))
                  .load(),
        );
        await tester.binding.handleSystemMessage(const {'type': 'fontsChange'});
        await tester.pump();
        final text = ui.ParagraphBuilder(style.getParagraphStyle())
          ..pushStyle(style.getTextStyle())
          ..addText('Hello table');
        final real = text.build()
          ..layout(const ui.ParagraphConstraints(width: double.infinity));
        addTearDown(real.dispose);
        expect(real.longestLine, isNot(fallback), reason: 'control');
        expect(drawn(), real.longestLine);
      });

      testWidgets('a font change empties the text cache when it comes', (
        tester,
      ) async {
        await pumpCell(tester, 'cached');
        final cache = MzTableScope.of(tester.element(dataRow(0))).textCache;
        for (var change = 0; change < 2; change++) {
          expect(cache.length, greaterThan(0));
          await tester.binding.handleSystemMessage(const {
            'type': 'fontsChange',
          });
          // Before the next frame: a measurement made now (a column's auto
          // fit) finds no line laid out with the old fonts.
          expect(cache.length, 0);
          await tester.pump();
        }
      });

      testWidgets('one ellipsized line that fits is laid out once, at the '
          'cell width, whole', (tester) async {
        final drawn = await pumpCell(
          tester,
          'ok',
          overflow: TextOverflow.ellipsis,
        );
        expect(drawn.single.didExceedMaxLines, isFalse);
        expect(drawn.single.width, lessThan(double.infinity));
        expect(drawn.single.longestLine, lessThan(drawn.single.width));
      });

      testWidgets('wraps to the lines the row height allows', (tester) async {
        final line = (await pumpCell(tester, 'x')).single;
        final drawn = await pumpCell(
          tester,
          long,
          maxLines: null,
          rowHeight: line.height * 3 + 1,
        );
        expect(drawn.single.computeLineMetrics(), hasLength(3));
        final one = await pumpCell(
          tester,
          long,
          maxLines: null,
          rowHeight: line.height + 1,
        );
        // One line fits: the cached line, clipped.
        expect(one.single.width, double.infinity);
      });

      testWidgets('hard line breaks paint every line that fits', (
        tester,
      ) async {
        final line = (await pumpCell(tester, 'x')).single;
        final drawn = await pumpCell(
          tester,
          'one\ntwo\nthree',
          maxLines: 3,
          rowHeight: line.height * 3 + 1,
        );
        expect(drawn.single.computeLineMetrics(), hasLength(3));
      });

      testWidgets('textAlign places wrapped lines', (tester) async {
        Future<List<double>> lefts(AlignmentGeometry align) async {
          final drawn = await pumpCell(
            tester,
            long,
            maxLines: 2,
            alignment: align,
            rowHeight: 80,
          );
          return [for (final l in drawn.single.computeLineMetrics()) l.left];
        }

        expect(await lefts(Alignment.centerLeft), everyElement(lessThan(1)));
        expect(await lefts(Alignment.centerRight), anyElement(greaterThan(1)));
      });

      test('copyWith keeps unspecified fields', () {
        final column = MzColumn(
          id: 't',
          maxLines: 3,
          textOverflow: TextOverflow.clip,
          cellStyle: MzCellStyle.from(alignment: Alignment.center),
        );
        final copy = column.copyWith(id: 'u');
        expect(copy.id, 'u');
        expect(copy.maxLines, 3);
        expect(copy.textOverflow, TextOverflow.clip);
        expect(copy.textAlignment, Alignment.center);
      });
    });

    group('auto-height windowed rows', () {
      const tall = 'tall text over several lines here';

      Widget row({
        required ScrollController controller,
        required List<String> built,
        double dataRowHeight = 0,
        Set<int> widgetColumns = const {},
        bool? Function(int index)? drives,
      }) => _host(
        _fidelityColumns(
          count: 20,
          maxLines: null,
          text: (i) => i == 15 ? tall : 'c$i',
          builder: (i) => widgetColumns.contains(i)
              ? (_, vicinity) {
                  built.add('${vicinity.column}');
                  return const SizedBox(height: 90);
                }
              : null,
          drives: drives,
        ),
        itemExtent: null,
        columnCacheExtent: 0,
        dataRowHeight: dataRowHeight,
        horizontal: controller,
      );

      testWidgets('painted text drives the height without mounting', (
        tester,
      ) async {
        final built = <String>[];
        final controller = _scrollController();
        await tester.pumpWidget(row(controller: controller, built: built));
        final box = renderRow(tester, dataRow(0));
        // Column 15 is far outside the window yet wraps the row to 3+ lines.
        expect(box.debugWindow, isNot(contains('c15')));
        expect(box.size.height, greaterThanOrEqualTo(42));
        expect(built, isEmpty);
        final height = box.size.height;
        controller.jumpTo(800);
        await tester.pump();
        expect(box.size.height, height);
      });

      testWidgets('honours the theme row height as its minimum', (
        tester,
      ) async {
        final built = <String>[];
        await tester.pumpWidget(
          row(
            controller: _scrollController(),
            built: built,
            dataRowHeight: 200,
          ),
        );
        expect(tester.getSize(dataRow(0)).height, 200);
      });

      testWidgets('height-driving widget columns stay mounted', (tester) async {
        final built = <String>[];
        await tester.pumpWidget(
          row(
            controller: _scrollController(),
            built: built,
            widgetColumns: {12, 13},
            drives: (i) => i == 13 ? false : null,
          ),
        );
        // c12 (drives by default) mounts outside the window and sets the
        // height; c13 opted out and windows normally.
        expect(built, ['c12']);
        expect(tester.getSize(dataRow(0)).height, greaterThanOrEqualTo(90));
      });
    });

    test('drivesRowHeight defaults', () {
      MzColumn column({
        String Function(int)? text,
        int? maxLines = 1,
        bool? drivesHeight,
        bool widget = false,
        bool paint = false,
      }) => MzColumn(
        id: 'c',
        width: const MzColumnWidth.fixed(10),
        text: text,
        maxLines: maxLines,
        drivesHeight: drivesHeight,
        cellBuilder: widget ? (_, _) => const SizedBox() : null,
        paint: paint ? (_, _, _) {} : null,
      );
      String label(int i) => '$i';
      expect(column(text: label).drivesRowHeight, isFalse);
      expect(column(text: label, maxLines: null).drivesRowHeight, isTrue);
      expect(column(widget: true).drivesRowHeight, isTrue);
      expect(column(paint: true).drivesRowHeight, isFalse);
      expect(
        column(widget: true, drivesHeight: false).drivesRowHeight,
        isFalse,
      );
      expect(column(text: label, drivesHeight: true).drivesRowHeight, isTrue);
    });
  });
  group('richText', () {
    group('rich text', () {
      testWidgets('a row paints the span; semantics read its plain text', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        // Rows size to their content unless given an extent.
        await tester.pumpWidget(
          _richTextHost(
            MzTable.builder(
              rowCount: _rows.length,
              columns: _richTextColumns(),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        // No widget per cell.
        expect(
          find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText().contains('8.0'),
          ),
          findsNothing,
        );
        expect(find.semantics.byLabel('8.0\n0.0\n0.0'), findsOneWidget);
        semantics.dispose();
      });

      testWidgets('rows size to the span lines like plain multi-line text', (
        tester,
      ) async {
        Future<List<double>> heights({required bool rich}) async {
          final columns = <MzColumnNode>[
            MzColumn(
              id: 'hours',
              width: const MzColumnWidth.fixed(120),
              text: (i) => _rows[i].text,
              richText: rich ? _lines : null,
              maxLines: null,
            ),
          ];
          await tester.pumpWidget(
            _richTextHost(
              MzTableTheme(
                data: const MzTableThemeData(dataRowHeight: 20),
                child: MzTable.builder(
                  rowCount: _rows.length,
                  columns: columns,
                ),
              ),
            ),
          );
          return [
            for (var i = 0; i < _rows.length; i++)
              tester.getSize(dataRow(i)).height,
          ];
        }

        final plain = await heights(rich: false);
        final rich = await heights(rich: true);
        // Three lines grow the row past one line; same as plain text.
        expect(plain[0], greaterThan(plain[1]));
        expect(rich[0], greaterThan(rich[1]));
        expect(rich[0], moreOrLessEquals(plain[0], epsilon: 4));
      });

      testWidgets('a fixed height keeps only the lines that fit', (
        tester,
      ) async {
        // A fixed row height comes from itemExtent.
        await tester.pumpWidget(
          _richTextHost(
            MzTable.builder(
              rowCount: _rows.length,
              columns: _richTextColumns(),
              itemExtent: 24,
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(tester.getSize(dataRow(0)).height, 24);
      });
    });

    testWidgets('rich cells that overflow are clipped and keep their natural '
        'width', (tester) async {
      final tableColumns = <MzColumnNode>[
        MzColumn(
          id: 'a',
          width: const MzColumnWidth.fixed(40),
          text: (i) => '${_rows[i].id}',
          richText: (_) => const TextSpan(
            children: [
              TextSpan(text: 'a very long ', style: _grey),
              TextSpan(text: 'line', style: _bold),
            ],
          ),
          textOverflow: TextOverflow.clip,
        ),
      ];
      await tester.pumpWidget(
        _richTextHost(
          MzTable.builder(rowCount: _rows.length, columns: tableColumns),
        ),
      );
      expect(tester.takeException(), isNull);
      final row = tester.renderObject(dataRow(0));
      // Clipped to the cell (overflow clip), on one line.
      expect(
        row,
        paints
          ..clipRect()
          ..paragraph(),
      );
    });

    testWidgets(
      'RTL group header at 2x text scale ellipsizes to a single line',
      (tester) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.rtl,
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: MaterialApp(
                home: Material(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 240,
                      height: 300,
                      child: MzTable(
                        delegate: MzTableBuilderDelegate(
                          rowCount: 2,
                          rowKey: (i) => i,
                          rowKindAt: (i) => i == 0
                              ? const MzTableRowKind.group(level: 0)
                              : MzTableRowKind.row,
                          groupAt: (i) => i == 0
                              ? const MzTableGroup(
                                  key: 'g0',
                                  columnId: 'g',
                                  value: 'مجموعة طويلة جدا لا تتسع في صف واحد',
                                  depth: 0,
                                  collapsed: false,
                                  count: 1,
                                )
                              : null,
                        ),
                        grouping: const MzTableGrouping(pinned: false),
                        columns: [
                          MzColumn(
                            id: 'g',
                            width: const MzColumnWidth.fixed(120),
                            text: (i) => 'r$i',
                          ),
                          MzColumn(
                            id: 'v',
                            width: const MzColumnWidth.fixed(120),
                            text: (i) => 'v$i',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final groupRow = rowsOf(tester, role: MzTableRowRole.group).single;
        final para = groupRow.debugParagraphs.first.paragraph;
        expect(para.computeLineMetrics().length, 1);
      },
    );

    testWidgets(
      'tree disclosure offsets MzCellMarks icon and drivesHeight includes '
      'icon width',
      (tester) async {
        final marks = _IconMarks();
        addTearDown(marks.dispose);
        await pumpApp(
          tester,
          SizedBox(
            width: 140,
            height: 200,
            child: MzTable(
              delegate: MzTableBuilderDelegate(
                rowCount: 2,
                rowKey: (i) => i,
                treeAt: (i) => MzTreeNode(
                  depth: i == 0 ? 0 : 1,
                  hasChildren: i == 0,
                  expanded: true,
                ),
              ),
              cellMarks: marks,
              tree: const MzTableTree(column: 'a'),
              performance: const MzTablePerformance(columnCacheExtent: 0),
              columns: [
                MzColumn(
                  id: 'a',
                  width: const MzColumnWidth.fixed(140),
                  text: (i) => 'Node $i',
                ),
                MzColumn(
                  id: 'off',
                  width: const MzColumnWidth.fixed(60),
                  drivesHeight: true,
                  maxLines: null,
                  text: (_) => 'long wrapped text here',
                ),
              ],
            ),
          ),
        );
        final row = renderRow(tester, dataRow(0));
        final cellA = row.debugCells.firstWhere((c) => c.column == 'a');
        // Text starts past disclosure + icon gap.
        expect(cellA.textRect!.left, greaterThan(36));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'maxLines: 1 with newline lays out with ellipsis and sets cut for '
      'overflowTooltip',
      (tester) async {
        await tester.pumpWidget(
          _host([
            MzColumn(
              id: 'c0',
              width: const MzColumnWidth.fixed(200),
              text: (_) => 'Line 1\nLine 2',
            ),
          ], width: 240),
        );
        final row = renderRow(tester, dataRow(0));
        expect(row.isCutAt('c0'), isTrue);
        final para = row.debugParagraphs.single;
        expect(para.exceeded, isTrue);
        expect(para.layoutWidth.isFinite, isTrue);
      },
    );

    testWidgets('footer rows do not inherit data-cell vertical padding from '
        'col.cellStyle when footerTheme.cellStyle is provided', (tester) async {
      await pumpApp(
        tester,
        SizedBox(
          width: 300,
          height: 200,
          child: MzTableTheme(
            data: const MzTableThemeData(
              footerTheme: MzTableRowThemeData(
                height: 36,
                cellStyle: MzCellStyle(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                ),
              ),
            ),
            child: MzTable.builder(
              rowCount: 1,
              columns: [
                MzColumn(
                  id: 'amt',
                  title: 'Amount',
                  width: const MzColumnWidth.fixed(160),
                  value: (_) => 42,
                  aggregate: MzAggregate.sum,
                  cellStyle: const MzCellStyle(
                    alignment: Alignment.centerRight,
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 20),
                  ),
                ),
              ],
              footer: const MzTableFooter.totals(totals: {'amt': 42}),
            ),
          ),
        ),
      );
      final footer = rowsOf(tester, role: MzTableRowRole.footer).single;
      final textRect = footer.debugTextRects['amt']!;
      // Vertically centered within the 36px footer (not pushed off by 20px
      // data-cell vertical padding), while keeping right alignment.
      expect(textRect.top, greaterThanOrEqualTo(0));
      expect(textRect.bottom, lessThanOrEqualTo(36));
      expect(textRect.center.dy, closeTo(18, 2));
      expect(textRect.right, closeTo(160 - 8, 2));
    });

    testWidgets(
      'narrow cell at 2.0x text scale does not vanish blank when ellipsis '
      'exceeds inner width',
      (tester) async {
        await pumpApp(
          tester,
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: MzTableTheme(
                data: const MzTableThemeData(
                  dataRowHeight: 42,
                  cellStyle: MzCellStyle(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
                child: SizedBox(
                  width: 200,
                  height: 200,
                  child: MzTable.builder(
                    rowCount: 1,
                    columns: [
                      MzColumn(
                        id: 'num',
                        title: '#',
                        width: const MzColumnWidth.fixed(46),
                        text: (_) => '10',
                        numeric: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final row = renderRow(tester, dataRow(0));
        expect(row.isCutAt('num'), isTrue);
        final para = row.debugParagraphs.single;
        final metrics = para.paragraph.computeLineMetrics();
        // Must paint visible glyphs rather than a 0px blank ellipsized line.
        expect(
          metrics.isNotEmpty ? metrics.first.width : 0,
          greaterThan(0),
          reason:
              'width=${para.width} layoutWidth=${para.layoutWidth} '
              'metrics=$metrics rect=${row.debugTextRects['num']}',
        );
        expect(para.width, greaterThan(0));
      },
    );
  });

  group('a text wider than its cell', () {
    // What a reader takes for one character each.
    const characters = [
      'e\u0301', // e and an accent
      'n\u0303', // n and a tilde
      '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}', // a family
      '\u{1F1F3}\u{1F1F5}', // a flag
      '\u0634', // an Arabic letter
      '7',
      'W',
    ];
    for (final seed in fuzzSeeds(30)) {
      testWidgets('shows its first character at its start edge (seed $seed)', (
        tester,
      ) async {
        final random = Random(seed);
        final first = characters[random.nextInt(characters.length)];
        final text = [
          first,
          for (var i = 0; i < 6; i++)
            characters[random.nextInt(characters.length)],
        ].join();
        final direction = TextDirection.values[random.nextInt(2)];
        final alignment = AlignmentDirectional(random.nextInt(3) - 1.0, 0);
        // Between the padding and an ellipsis with one character.
        final width = 17.0 + random.nextInt(12);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(800, 600)),
            child: Directionality(
              textDirection: direction,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: MzTable.builder(
                    rowCount: 1,
                    header: null,
                    columns: [
                      MzColumn(
                        id: 'a',
                        width: MzColumnWidth.fixed(width),
                        cellStyle: MzCellStyle(alignment: alignment),
                        text: (_) => text,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final row = rowsOf(tester).single;
        final painted = row.debugParagraphs.single.paragraph;
        final reason = '$text in $width $direction $alignment';
        expect(row.isCutAt('a'), isTrue, reason: reason);
        expect(
          painted.getGlyphInfoAt(0)?.graphemeClusterCodeUnitRange,
          TextRange(start: 0, end: first.length),
          reason: reason,
        );
        final at = row.debugTextRects['a']!;
        expect(
          direction == TextDirection.ltr ? at.left : at.right,
          moreOrLessEquals(direction == TextDirection.ltr ? 8 : width - 8),
          reason: reason,
        );
      });
    }
  });

  group('the labels of a header and a band', () {
    const alignments = <AlignmentGeometry>[
      Alignment.topLeft,
      Alignment.center,
      Alignment.bottomRight,
      AlignmentDirectional.topEnd,
      AlignmentDirectional.centerStart,
      AlignmentDirectional.bottomCenter,
    ];
    for (final seed in fuzzSeeds(20)) {
      testWidgets('stand where the style of the row places them (seed $seed)', (
        tester,
      ) async {
        final random = Random(seed);
        AlignmentGeometry? some() => random.nextBool()
            ? null
            : alignments[random.nextInt(alignments.length)];
        MzCellStyle? styleOf(AlignmentGeometry? alignment) =>
            alignment == null ? null : MzCellStyle(alignment: alignment);

        final (band, header) = (some(), some());
        final (own, cells) = (some(), some());
        final direction = TextDirection.values[random.nextInt(2)];
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(800, 600)),
            child: Directionality(
              textDirection: direction,
              child: MzTableTheme(
                data: MzTableThemeData(
                  headerTheme: MzTableRowThemeData(
                    height: 80,
                    cellStyle: styleOf(header),
                  ),
                  bandTheme: MzTableRowThemeData(
                    height: 60,
                    cellStyle: styleOf(band),
                  ),
                ),
                child: MzTable.builder(
                  rowCount: 1,
                  columns: [
                    MzColumnGroup(
                      id: 'group',
                      label: 'Group',
                      children: [
                        MzColumn(
                          id: 'a',
                          title: 'A',
                          width: const MzColumnWidth.fixed(300),
                          headerStyle: styleOf(own),
                          cellStyle: styleOf(cells),
                          text: (row) => '$row',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        void expectAt(MzTableRowRole role, double height, Alignment at) {
          final text = rowsOf(
            tester,
            role: role,
          ).single.debugTextRects.values.single;
          final column = tester.getSize(find.byType(MzTable)).width;
          final left = direction == TextDirection.ltr ? 0.0 : column - 300;
          final room = Rect.fromLTWH(left, 0, 300, height);
          expect(
            text,
            rectMoreOrLessEquals(
              at.inscribe(
                text.size,
                const EdgeInsets.symmetric(horizontal: 8).deflateRect(room),
              ),
              epsilon: 1,
            ),
            reason: '$role: band $band header $header own $own cells $cells',
          );
        }

        expectAt(
          MzTableRowRole.band,
          60,
          (band ?? Alignment.center).resolve(direction),
        );
        final ofCells = (cells ?? AlignmentDirectional.centerStart).resolve(
          direction,
        );
        expectAt(
          MzTableRowRole.header,
          80,
          own?.resolve(direction) ??
              (cells == null ? header?.resolve(direction) : null) ??
              Alignment(ofCells.x, 0),
        );
      });
    }
  });
}

class _IconMarks extends MzCellMarks with ChangeNotifier {
  @override
  Set<Object> get markedColumns => const {'a', 'off'};

  @override
  MzCellIcon? iconAt(Object rowKey, Object columnId) =>
      const MzCellIcon(Icons.folder);
}
