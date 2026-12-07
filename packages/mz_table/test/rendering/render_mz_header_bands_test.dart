// Header bands of column groups, both layouts (MzBandLayout.levels and
// .spanned): the legacy tests of test/legacy/header/mz_header_bands_test,
// mz_header_bands_ops_test and the stage-1 scenes of
// mz_header_bands_edges_test, with their assertions, on the new table. The
// header shows in a whole table, so a standalone header row's
// `bandLine`, `bandHeight` and `bandLayout` are the theme's
// (`MzTableBorder.header`, `MzTableThemeData.bandTheme`,
// `MzTableHeaderCellThemeData.bandLayout`), as a legacy table took them.
// Group labels are painted, so a group's place is its painted text's
// (`RenderMzTableRow.debugCells`), as a legacy test read its `Text`.

import 'dart:typed_data';

import 'package:flutter/gestures.dart'
    show PointerScrollEvent, kDoubleTapTimeout;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_header_bands.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/table_harness.dart';

const _red = Color(0xFFFF0000);
const _blue = Color(0xFF0000FF);

MzColumn _col(
  String id, {
  double width = 100,
  bool hidden = false,
  MzColumnPin pin = MzColumnPin.none,
}) => MzColumn(
  id: id,
  title: id,
  width: MzColumnWidth.fixed(width),
  hidden: hidden,
  pin: pin,
  headerBuilder: (_) => Text('h-$id'),
);

MzColumnGroup _group(String id, List<MzColumnNode> children) =>
    MzColumnGroup(id: id, label: id, children: children);

// solo | A[a1, A1[a2, a3]] | B[B1[B11[b1]], b2], 100 wide each:
// four rows (three band levels and the leaves).
List<MzColumnNode> _deep() => [
  _col('solo'),
  _group('A', [
    _col('a1'),
    _group('A1', [_col('a2'), _col('a3')]),
  ]),
  _group('B', [
    _group('B1', [
      _group('B11', [_col('b1')]),
    ]),
    _col('b2'),
  ]),
];

/// A table of [columns] with no rows, its header 40 high and its bands 30.
Future<void> _pump(
  WidgetTester tester,
  List<MzColumnNode> columns, {
  MzBandLayout? layout = MzBandLayout.spanned,
  bool autoHeight = false,
  double? columnCacheExtent,
  double width = 800,
  int rows = 0,
  MzTablePinning? pinning,
  MzTableBorder border = const MzTableBorder(
    column: BorderSide(color: _blue),
    header: BorderSide(color: _red),
  ),
}) => pumpApp(
  tester,
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: MzTableTheme(
        data: MzTableThemeData(
          dataRowHeight: 30,
          bandTheme: const MzTableRowThemeData(height: 30),
          border: border,
          headerCellTheme: MzTableHeaderCellThemeData(bandLayout: layout),
          scrollbars: const MzTableScrollbars(horizontal: false),
        ),
        child: DefaultTextStyle(
          style: const TextStyle(fontSize: 14),
          child: MzTable.builder(
            rowCount: rows,
            columns: columns,
            pinning: pinning,
            header: MzTableHeader(height: 40, autoHeight: autoHeight),
            performance: MzTablePerformance(
              columnCacheExtent: columnCacheExtent ?? 200,
            ),
          ),
        ),
      ),
    ),
  ),
);

Finder get _bands => find.byType(MzHeaderBands);

/// The header's height: the bands' stack, or the lone header row.
double _height(WidgetTester tester) => _bands.evaluate().isEmpty
    ? rowsOf(tester, role: MzTableRowRole.header).single.size.height
    : tester.getSize(_bands).height;

/// The header rows on screen: the bands, then the leaf row.
List<RenderMzTableRow> _headerRows(WidgetTester tester) => [
  ...rowsOf(tester, role: MzTableRowRole.band),
  ...rowsOf(tester, role: MzTableRowRole.header),
];

/// Global rects of the cells of group [id] (left to right).
List<Rect> _groupRects(WidgetTester tester, String id) {
  final rects = <Rect>[
    for (final row in rowsOf(tester, role: MzTableRowRole.band))
      for (final cell in row.debugCells)
        if (cell.group == id)
          MatrixUtils.transformRect(row.getTransformTo(null), cell.rect),
  ]..sort((a, b) => a.left.compareTo(b.left));
  return rects;
}

/// Left and right of each shown cell of group [id], left to right.
List<(double, double)> _groupCells(WidgetTester tester, String id) => [
  for (final r in _groupRects(tester, id)) (r.left, r.right),
];

/// The centre of a leaf's header widget, or of a group's painted label.
Offset _centre(WidgetTester tester, String label) {
  if (label.startsWith(RegExp('[a-z]'))) {
    return tester.getCenter(find.text('h-$label'));
  }
  for (final row in rowsOf(tester, role: MzTableRowRole.band)) {
    for (final cell in row.debugCells) {
      if (cell.group == label) {
        return MatrixUtils.transformRect(
          row.getTransformTo(null),
          cell.textRect!,
        ).center;
      }
    }
  }
  throw StateError('no group $label');
}

/// Every draw call of the header, at header coordinates.
List<RecordedInvocation> _paintCalls(WidgetTester tester) {
  final box = tester.renderObject<RenderBox>(_bands);
  final canvas = TestRecordingCanvas();
  final context = TestRecordingPaintingContext(canvas);
  box.paint(context, Offset.zero);
  return canvas.invocations;
}

Color? _colorOf(RecordedInvocation call) => call.invocation.positionalArguments
    .whereType<Paint>()
    .map((p) => p.color)
    .firstOrNull;

/// Bounds of the red band lines.
List<Rect> _bandLines(WidgetTester tester) => [
  for (final call in _paintCalls(tester))
    if (_colorOf(call) == _red)
      switch (call.invocation.positionalArguments.first) {
        final Path path => path.getBounds(),
        final Rect rect => rect,
        final Offset a => Rect.fromPoints(
          a,
          call.invocation.positionalArguments[1] as Offset,
        ),
        _ => Rect.zero,
      },
];

/// The blue column lines as (x, top, bottom).
List<(double, double, double)> _columnLines(WidgetTester tester) => [
  for (final call in _paintCalls(tester))
    if (_colorOf(call) == _blue && call.invocation.memberName == #drawLine)
      (
        (call.invocation.positionalArguments[0] as Offset).dx,
        (call.invocation.positionalArguments[0] as Offset).dy,
        (call.invocation.positionalArguments[1] as Offset).dy,
      ),
];

void main() {
  group('mz_header_bands_test', () {
    testWidgets('groups sit on their children; shallow cells reach up', (
      tester,
    ) async {
      await _pump(tester, _deep());
      // Rows: three bands of 30 (0, 30, 60) and the leaves (90-130).
      expect(_height(tester), 130);
      final expected = {
        'solo': const Offset(50, 65), // all four rows
        'A': const Offset(250, 30), // rows 0-1, on A1 and a1
        'A1': const Offset(300, 75), // row 2
        'a1': const Offset(150, 95), // rows 2-3
        'a2': const Offset(250, 110), // row 3
        'B': const Offset(500, 15), // row 0
        'B1': const Offset(450, 45), // row 1
        'B11': const Offset(450, 75), // row 2
        'b1': const Offset(450, 110), // row 3
        'b2': const Offset(550, 80), // rows 1-3
      };
      for (final MapEntry(:key, :value) in expected.entries) {
        expect(_centre(tester, key), value, reason: key);
      }
    });

    testWidgets('the levels layout keeps every leaf in the bottom row', (
      tester,
    ) async {
      await _pump(tester, _deep(), layout: null);
      expect(_centre(tester, 'solo').dy, _centre(tester, 'b2').dy);
      expect(_centre(tester, 'a1').dy, _centre(tester, 'a2').dy);
      // Groups at the top: A and B in the first band.
      expect(_centre(tester, 'A').dy, _centre(tester, 'B').dy);
    });

    testWidgets('each group cell has the band line under it, once', (
      tester,
    ) async {
      await _pump(tester, _deep());
      expect(
        _bandLines(tester),
        unorderedEquals(const [
          Rect.fromLTRB(400, 29, 600, 30), // B
          Rect.fromLTRB(100, 59, 400, 60), // A
          Rect.fromLTRB(400, 59, 500, 60), // B1
          Rect.fromLTRB(200, 89, 400, 90), // A1
          Rect.fromLTRB(400, 89, 500, 90), // B11
          // The header line under the leaf row: in a table the band line
          // is `MzTableBorder.header`, the leaf row's line too.
          Rect.fromLTRB(0, 129, 800, 130),
        ]),
      );
    });

    testWidgets('column lines box every cell and never overlap', (
      tester,
    ) async {
      await _pump(tester, _deep());
      expect(
        _columnLines(tester),
        unorderedEquals(const [
          (99.5, 0.0, 130.0), // solo, all rows
          (199.5, 60.0, 130.0), // a1
          (299.5, 90.0, 130.0), // a2
          (399.5, 0.0, 60.0), // A
          (399.5, 60.0, 90.0), // A1
          (399.5, 90.0, 130.0), // a3
          (499.5, 30.0, 60.0), // B1
          (499.5, 60.0, 90.0), // B11
          (499.5, 90.0, 130.0), // b1
          (599.5, 0.0, 30.0), // B
          (599.5, 30.0, 130.0), // b2
        ]),
      );
    });

    // Legacy "taps on the part of a cell above its row reach it" sorts on
    // a tap: sorting is stage 2. The hit test it rests on is checked here,
    // on widget cells.
    testWidgets('a pointer over the part of a cell above its row reaches it', (
      tester,
    ) async {
      final taps = <String>[];
      MzColumn tapped(String id) => MzColumn(
        id: id,
        title: id,
        width: const MzColumnWidth.fixed(100),
        headerBuilder: (_) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => taps.add(id),
          child: Text('h-$id'),
        ),
      );
      await _pump(tester, [
        tapped('solo'),
        _group('B', [
          _group('B1', [tapped('b1')]),
          tapped('b2'),
        ]),
      ]);
      // solo's top is in the first band row, b2's in the second.
      await tester.tapAt(const Offset(50, 15));
      await tester.tapAt(const Offset(150, 75));
      await tester.tapAt(const Offset(250, 40));
      expect(taps, ['solo', 'b1', 'b2']);
    });

    testWidgets('auto height: a band fits its tallest own cell', (
      tester,
    ) async {
      await _pump(tester, [
        _col('solo'),
        _group('A', [
          _col('a1'),
          _group('A1', [_col('a2'), _col('a3')]),
        ]),
        _group('B', [
          MzColumnGroup(
            id: 'B1',
            label: 'B1',
            headerBuilder: (_) =>
                const SizedBox(height: 50, child: Center(child: Text('B1'))),
            children: [
              _group('B11', [_col('b1')]),
            ],
          ),
          _col('b2'),
        ]),
      ], autoHeight: true);
      // Rows: 0-30, 30-80 (B1 is 50 tall), 80-110, 110-150.
      expect(_height(tester), 150);
      expect(_centre(tester, 'solo'), const Offset(50, 75));
      expect(_centre(tester, 'A').dy, 40); // rows 0-1; it does not size row 1
      expect(tester.getCenter(find.text('B1')).dy, 55);
      expect(_centre(tester, 'B11').dy, 95);
      expect(_centre(tester, 'b2').dy, 90);
      expect(
        _bandLines(tester),
        containsAll(const [
          Rect.fromLTRB(100, 79, 400, 80), // A
          Rect.fromLTRB(400, 79, 500, 80), // B1
        ]),
      );
    });

    testWidgets('auto height: a band that grows moves the cells rising over '
        'it', (tester) async {
      List<MzColumnNode> columns(double height) => [
        _col('solo'),
        _group('B', [
          MzColumnGroup(
            id: 'B1',
            label: 'B1',
            headerBuilder: (_) => SizedBox(
              height: height,
              child: const Center(child: Text('B1')),
            ),
            children: [
              _group('B11', [_col('b1')]),
            ],
          ),
          _col('b2'),
        ]),
      ];
      await _pump(tester, columns(50), autoHeight: true);
      // Rows: 0-30, 30-80 (B1), 80-110, 110-150; solo spans them all.
      expect(_centre(tester, 'solo'), const Offset(50, 75));
      expect(_centre(tester, 'b2').dy, 90);

      // The rows below B1's band take its new height as their tops.
      await _pump(tester, columns(80), autoHeight: true);
      expect(_height(tester), 180);
      expect(_centre(tester, 'solo'), const Offset(50, 90));
      expect(_centre(tester, 'b2').dy, 105);
    });

    // Legacy also expected b2's cell to stay mounted off the window, for
    // Shift+Tab into the header (the header's focus, stage 3), and a tap
    // to sort (stage 2).
    testWidgets('windowed rows lay out the same cells', (tester) async {
      await _pump(tester, _deep(), columnCacheExtent: 0, width: 250);
      expect(_centre(tester, 'solo'), const Offset(50, 65));
      expect(_centre(tester, 'a1'), const Offset(150, 95));
      // Off the window: a3 and b1 unmount.
      expect(find.text('h-a3'), findsNothing);
      expect(find.text('h-b1'), findsNothing);
    });
  });

  group('mz_header_bands_ops_test', () {
    // solo | A[a1, A1[a2, a3]] | B[b1, b2], 100 wide each.
    List<MzColumnNode> app({
      Map<String, double> widths = const {},
      Set<String> hidden = const {},
      Map<String, MzColumnPin> pins = const {},
    }) {
      MzColumn c(String id) => _col(
        id,
        width: widths[id] ?? 100,
        hidden: hidden.contains(id),
        pin: pins[id] ?? MzColumnPin.none,
      );
      return [
        c('solo'),
        _group('A', [
          c('a1'),
          _group('A1', [c('a2'), c('a3')]),
        ]),
        _group('B', [c('b1'), c('b2')]),
      ];
    }

    for (final layout in MzBandLayout.values) {
      group(layout.name, () {
        Future<void> pump(
          WidgetTester tester,
          List<MzColumnNode> columns, {
          double width = 1000,
        }) => _pump(tester, columns, layout: layout, width: width);

        testWidgets('group cells follow a column resized inside them', (
          tester,
        ) async {
          await pump(tester, app());
          expect(_groupCells(tester, 'A'), [(100.0, 400.0)]);
          await pump(tester, app(widths: {'a2': 160}));
          expect(_groupCells(tester, 'A'), [(100.0, 460.0)]);
          expect(_groupCells(tester, 'A1'), [(200.0, 460.0)]);
          expect(_groupCells(tester, 'B'), [(460.0, 660.0)]);
        });

        testWidgets('a column moved across bands shows its group over each '
            'run of its columns', (tester) async {
          await pump(tester, app());
          // a1 between b1 and b2, keeping its group: A over a2..a3 and
          // over a1; B split.
          final a = _group('A', [
            _group('A1', [_col('a2'), _col('a3')]),
          ]);
          final b = _group('B', [_col('b1')]);
          final moved = [
            _col('solo'),
            a,
            b,
            MzColumnGroup(id: 'A', label: 'A', children: [_col('a1')]),
            MzColumnGroup(id: 'B', label: 'B', children: [_col('b2')]),
          ];
          await pump(tester, moved);
          expect(
            [for (final c in MzColumnPlan(moved).leaves) c.id],
            ['solo', 'a2', 'a3', 'b1', 'a1', 'b2'],
          );
          expect(_groupCells(tester, 'A'), [(100.0, 300.0), (400.0, 500.0)]);
          expect(_groupCells(tester, 'A1'), [(100.0, 300.0)]);
          expect(_groupCells(tester, 'B'), [(300.0, 400.0), (500.0, 600.0)]);
          // Back in place, the groups join again.
          await pump(tester, app());
          expect(_groupCells(tester, 'A'), [(100.0, 400.0)]);
          expect(_groupCells(tester, 'B'), [(400.0, 600.0)]);
        });

        testWidgets('a group whose columns are all hidden shows no cell', (
          tester,
        ) async {
          await pump(tester, app());
          final full = _height(tester);
          await pump(tester, app(hidden: {'a2', 'a3'}));
          expect(_groupCells(tester, 'A1'), isEmpty);
          expect(_groupCells(tester, 'A'), [(100.0, 200.0)]);
          expect(_groupCells(tester, 'B'), [(200.0, 400.0)]);
          await pump(tester, app(hidden: {'a2', 'a3', 'b1', 'b2'}));
          expect(_groupCells(tester, 'B'), isEmpty);
          expect(tester.takeException(), isNull);
          // Every grouped column hidden: no band rows are left to show.
          await pump(tester, app(hidden: {'a1', 'a2', 'a3', 'b1', 'b2'}));
          expect(_groupCells(tester, 'A'), isEmpty);
          expect(_height(tester), 40, reason: 'from $full');
          // Shown again: the bands come back.
          await pump(tester, app());
          expect(_height(tester), full);
          expect(_groupCells(tester, 'A'), [(100.0, 400.0)]);
        });

        testWidgets('pinning part of a group splits its cell at the region '
            'edge', (tester) async {
          await pump(tester, app(), width: 450);
          await pump(
            tester,
            app(pins: {'a3': MzColumnPin.leading}),
            width: 450,
          );
          // a3 pinned (0..100) under A and A1; the rest of A in the body.
          final a = _groupCells(tester, 'A');
          expect(a.first, (0.0, 100.0));
          expect(a.length, 2);
          expect(a.last.$1, 200.0, reason: 'after solo');
          final a1 = _groupCells(tester, 'A1');
          expect(a1.first, (0.0, 100.0));
          expect(tester.takeException(), isNull);
          // Unpinned: one cell again.
          await pump(tester, app(), width: 450);
          expect(_groupCells(tester, 'A'), [(100.0, 400.0)]);
        });
      });
    }

    testWidgets('a table with every grouped column hidden starts its rows '
        'under the leaf header', (tester) async {
      Future<void> pump(Set<String> hidden) =>
          _pump(tester, app(hidden: hidden), layout: null, rows: 2);
      double gap() {
        final first = rowsOf(tester, role: MzTableRowRole.data).first;
        final header = rowsOf(tester, role: MzTableRowRole.header).single;
        return first.localToGlobal(Offset.zero).dy -
            header.localToGlobal(Offset(0, header.size.height)).dy;
      }

      await pump(const {});
      expect(gap(), 0);
      await pump({'a1', 'a2', 'a3', 'b1', 'b2'});
      expect(_groupCells(tester, 'A'), isEmpty);
      expect(gap(), 0);
      expect(_bands, findsNothing);
      expect(_height(tester), 40);
      await pump({'a1', 'a2', 'a3', 'b1'});
      expect(_groupCells(tester, 'B'), hasLength(1));
      expect(gap(), 0);
    });
  });

  group('mz_header_bands_edges_test (stage-1 scenes)', () {
    const column = _blue;
    const band = _red;
    const shot = ValueKey('shot');

    MzColumn leaf(
      String id,
      MzColumnWidth width, {
      MzColumnPin pin = MzColumnPin.none,
    }) => MzColumn(
      id: id,
      title: id,
      width: width,
      pin: pin,
      // No labels: the pixels checked are the lines only.
      headerBuilder: (_) => const SizedBox.shrink(),
      cellBuilder: (_, _) => const SizedBox.shrink(),
    );
    MzColumnGroup grp(String id, List<MzColumnNode> children) => MzColumnGroup(
      id: id,
      children: children,
      headerBuilder: (_) => const SizedBox.shrink(),
    );

    /// p (pinned, 40) | A[a1 100, A1[a2 100]] | B[b1 100, b2 flex] | t?
    /// Header rows: bands 0-30, 30-60, leaves 60-100. Body rows 40 tall.
    List<MzColumnNode> columns({
      bool trailing = false,
      MzColumnWidth a2 = const MzColumnWidth.fixed(100),
    }) => [
      leaf('p', const MzColumnWidth.fixed(40), pin: MzColumnPin.leading),
      grp('A', [
        leaf('a1', const MzColumnWidth.fixed(100)),
        grp('A1', [leaf('a2', a2)]),
      ]),
      grp('B', [
        leaf('b1', const MzColumnWidth.fixed(100)),
        leaf('b2', const MzColumnWidth.flex(minExtent: 100)),
      ]),
      if (trailing)
        leaf('t', const MzColumnWidth.fixed(60), pin: MzColumnPin.trailing),
    ];

    Future<void> pump(
      WidgetTester tester, {
      double width = 600,
      bool trailing = false,
      List<MzColumnNode>? nodes,
      MzColumnResizing? resizing,
    }) => pumpApp(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: shot,
          child: SizedBox(
            width: width,
            height: 220,
            child: MzTableTheme(
              data: const MzTableThemeData(
                dataRowHeight: 40,
                headerTheme: MzTableRowThemeData(height: 40),
                bandTheme: MzTableRowThemeData(height: 30),
                border: MzTableBorder(
                  column: BorderSide(color: column),
                  header: BorderSide(color: band),
                ),
                headerCellTheme: MzTableHeaderCellThemeData(
                  bandLayout: MzBandLayout.spanned,
                ),
                pinTheme: MzTablePinThemeData(
                  shadow: MzPinShadow(color: Color(0x00000000)),
                ),
                scrollbars: MzTableScrollbars(horizontal: false),
              ),
              child: MzTable.builder(
                rowCount: 3,
                columns: nodes ?? columns(trailing: trailing),
                columnResizing: resizing,
              ),
            ),
          ),
        ),
      ),
    );

    Future<_Shot> capture(WidgetTester tester) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(shot),
      );
      late _Shot result;
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = (await image.toByteData())!;
        result = _Shot(image.width, image.height, bytes);
        image.dispose();
      });
      return result;
    }

    // A spans 40-240, A1 140-240, B 240-600 (b2 stretched to 260).
    void expectBands(_Shot shot, {required double a1, required double a2}) {
      final aEnd = 40 + a1 + a2;
      // Line under A (band row 0), A1 (row 1) and B (rows 0-1).
      expect(shot.bandRuns(30), hasLength(1));
      _expectSpan(shot.bandRuns(30).single, 40, aEnd - 1);
      final row1 = shot.bandRuns(60);
      expect(row1.first.$1, closeTo(40 + a1, 1), reason: 'A1 starts at a2');
      expect(row1.last.$2, closeTo(599, 1), reason: 'B ends at b2 (flex)');
      expect(
        row1.any((r) => r.$1 <= aEnd + 1 && r.$2 >= 598),
        isTrue,
        reason: 'A1 and B lines run to the stretched last column: $row1',
      );
    }

    testWidgets('group cells span the laid-out widths of a flex last column', (
      tester,
    ) async {
      await pump(tester);
      final s = await capture(tester);
      expectBands(s, a1: 100, a2: 100);
      // Each group cell is boxed: lines at its edges through its rows.
      _expectRun(s.verticalRun(column, 240), 0);
      expect(s.verticalRun(column, 40)?.$1, 0);
      // a1's line starts under A, at the top of a1's own cell (y 30).
      expect(s.verticalRun(column, 140)?.$1, closeTo(30, 1));
      // b1's line starts under B (y 60).
      expect(s.verticalRun(column, 340)?.$1, closeTo(60, 1));
    });

    // The resize grab zone and indicator scenes are the column resize's:
    // `columns/mz_column_resizing_handles_test.dart`, "band-aware zones".

    testWidgets('group cells follow a resize, live and after it', (
      tester,
    ) async {
      // The app keeps a2's width; it shows again with each pump.
      var a2 = 100.0;
      Future<void> show() => pump(
        tester,
        nodes: columns(a2: MzColumnWidth.resizable(a2, minExtent: 40)),
        resizing: MzColumnResizing(
          onResize: (event) {
            if (event is MzColumnResizeEnd) a2 = event.widths['a2'] ?? a2;
          },
        ),
      );
      await show();
      // Drag a2's edge (x 240) 30 right from the leaf header.
      final gesture = await tester.startGesture(const Offset(238, 80));
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump();
      // The table previews the drag; the app's width follows at its end.
      expect(a2, 100);
      expectBands(await capture(tester), a1: 100, a2: 130);
      await gesture.up();
      await tester.pump(kDoubleTapTimeout);
      expect(a2, 130);
      await show();
      final s = await capture(tester);
      expectBands(s, a1: 100, a2: 130);
      // The A / B edge moved with it, b2 (flex) gave up the width.
      _expectRun(s.verticalRun(column, 270), 0);
    });

    testWidgets('scrolled band lines stay inside the scrolling region', (
      tester,
    ) async {
      // 400 wide: p 40 | body 300 | t 60, body content 100+100+100+100.
      await pump(tester, width: 400, trailing: true);
      final view = tester.getRect(find.byType(MzTable));
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: view.center,
          scrollDelta: const Offset(70, 0),
        ),
      );
      await tester.pump();
      final s = await capture(tester);
      // Scrolled 70: A -30-170 (shown from 40), A1 70-170, B 170-370
      // (shown up to t at 340). No band line may reach into p (x < 40) or
      // t (x >= 340).
      for (final y in [30, 60]) {
        for (final run in s.bandRuns(y)) {
          expect(run.$1, greaterThanOrEqualTo(40), reason: 'row $y: $run');
          expect(run.$2, lessThan(340), reason: 'row $y: $run');
        }
      }
      _expectSpan(s.bandRun(30), 40, 169);
      // B: from A's end to the trailing region.
      _expectSpan(s.bandRuns(60).last, 170, 339);
      // A / B edge boxed through all rows.
      expect(s.verticalRun(column, 170)?.$1, 0);
    });
  });

  group('rows', () {
    testWidgets('a band row is the table row of its groups', (tester) async {
      await _pump(tester, _deep());
      final rows = _headerRows(tester);
      expect(rows, hasLength(4));
      expect([for (final r in rows) r.band?.index], [0, 1, 2, 3]);
      expect(rows.last.role, MzTableRowRole.header);
      // An unlabelled group says what it is.
      await _pump(tester, [
        const MzColumnGroup(
          id: 'g',
          children: [
            MzColumn(id: 'x', title: 'x'),
            MzColumn(id: 'y'),
          ],
        ),
      ]);
      expect(
        rowsOf(tester, role: MzTableRowRole.band).single.debugCells.single.text,
        'Column group, 2 columns',
      );
    });

    testWidgets('groupCellBuilder builds a band cell; null paints the label', (
      tester,
    ) async {
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 1,
          columns: [
            _group('A', [_col('a1')]),
            _group('B', [_col('b1')]),
          ],
          header: MzTableHeader(
            groupCellBuilder: (context, group) =>
                group.id == 'A' ? const Text('Built A') : null,
          ),
        ),
      );
      expect(find.text('Built A'), findsOneWidget);
      final band = rowsOf(tester, role: MzTableRowRole.band).single;
      expect([for (final c in band.debugCells) c.text], [null, 'B']);
    });
  });

  group('painted band truncation and horizontal scroll', () {
    testWidgets(
      'fixed-height painted band stays single-line with ellipsis and padding '
      'when narrow',
      (tester) async {
        await _pump(
          tester,
          [
            MzColumnGroup(
              id: 'long',
              label: 'Very Long Column Group Title',
              children: [_col('a', width: 90)],
            ),
            _col('b'),
          ],
          layout: MzBandLayout.levels,
          width: 300,
        );
        final band = rowsOf(tester, role: MzTableRowRole.band).single;
        final para = band.debugParagraphs.first.paragraph;
        expect(para.computeLineMetrics().length, 1);
        final cell = band.debugCells.firstWhere((c) => c.group == 'long');
        expect(cell.textRect!.left, greaterThanOrEqualTo(cell.rect.left + 7.5));
        expect(cell.textRect!.right, lessThanOrEqualTo(cell.rect.right - 7.5));
      },
    );

    testWidgets(
      'normal-width painted band stays centered in its cell when scrolling '
      'partially off-screen',
      (tester) async {
        final side = ScrollController();
        addTearDown(side.dispose);
        await pumpApp(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 160,
              child: MzTableTheme(
                data: const MzTableThemeData(
                  bandTheme: MzTableRowThemeData(height: 30),
                  scrollbars: MzTableScrollbars(horizontal: false),
                ),
                child: MzTable.builder(
                  rowCount: 1,
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: side,
                  ),
                  columns: [
                    _col('p', pin: MzColumnPin.leading),
                    MzColumnGroup(
                      id: 'g',
                      label: 'Base pay',
                      children: [_col('a', width: 80), _col('b', width: 80)],
                    ),
                    _col('c', width: 200),
                  ],
                ),
              ),
            ),
          ),
        );
        // Body viewport is 200px (x=100..300), group 'g' is 160px wide
        // (<= 200px). Scroll 130px so only 30px of 'g' remains visible.
        // Its painted label must stay centered at x = (100 - 130) + 80 = 50,
        // not shifted past rect.right (130).
        side.jumpTo(130);
        await tester.pump();
        final band = rowsOf(tester, role: MzTableRowRole.band).single;
        final drawXs = <double>[];
        expect(
          band,
          paints..everything((method, args) {
            if (method == #drawParagraph) {
              drawXs.add((args[1] as Offset).dx);
            }
            return true;
          }),
        );
        expect(drawXs, hasLength(1));
        final para = band.debugParagraphs.first.paragraph;
        final textW = para.maxIntrinsicWidth;
        // Cell rect is [-30, 130]; centered label starts at 50 - textW/2.
        expect(drawXs.single, closeTo(50 - textW / 2, 1));
      },
    );

    testWidgets(
      'spanned hit test stops at a risen leaf widget cell and does not hit '
      'the hollow band row behind it',
      (tester) async {
        var leafTaps = 0;
        var bandTaps = 0;
        await _pump(tester, [
          MzColumn(
            id: 'solo',
            title: 'solo',
            width: const MzColumnWidth.fixed(100),
            headerBuilder: (_) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => leafTaps++,
              child: const Text('h-solo'),
            ),
          ),
          MzColumnGroup(
            id: 'G',
            label: 'G',
            headerBuilder: (_) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => bandTaps++,
              child: const Text('G'),
            ),
            children: [_col('a')],
          ),
        ]);
        final bands = tester.renderObject<RenderMzHeaderBands>(_bands);
        expect(bands.isOverBands(const Offset(50, 15)), isFalse);
        expect(bands.isOverBands(const Offset(150, 15)), isTrue);
        expect(bands.getMinIntrinsicHeight(800), 70);
        expect(bands.getMaxIntrinsicHeight(800), 70);
        expect(
          bands.getDryLayout(const BoxConstraints.tightFor(width: 800)),
          const Size(800, 70),
        );
        expect(bands.toDiagnosticsNode().toStringDeep(), contains('spanned'));
        // Hit-test result at the risen part of 'solo' stops at the risen
        // widget cell and must NOT fall through to the hollow band row.
        final hit = BoxHitTestResult();
        expect(bands.hitTest(hit, position: const Offset(50, 15)), isTrue);
        final hitRows = [
          for (final entry in hit.path)
            if (entry.target case final RenderMzTableRow r) r.role,
        ];
        expect(hitRows, isNot(contains(MzTableRowRole.band)));
        await tester.tapAt(const Offset(50, 15));
        expect(leafTaps, 1);
        expect(bandTaps, 0);
      },
    );
  });
}

/// The rendered table's pixels.
class _Shot {
  _Shot(this.width, this.height, this.bytes);

  final int width;
  final int height;
  final ByteData bytes;

  Color at(num x, num y) {
    final i = (y.toInt() * width + x.toInt()) * 4;
    return Color.fromARGB(
      bytes.getUint8(i + 3),
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  }

  /// Whether [color] is at x within a pixel of [x], at height [y].
  bool vertical(Color color, num x, num y) =>
      [x - 1, x, x - 2].any((v) => v >= 0 && v < width && at(v, y) == color);

  /// Whether [color] is at height within a pixel of [y], at [x].
  bool horizontal(Color color, num x, num y) =>
      [y - 1, y, y - 2].any((v) => v >= 0 && v < height && at(x, v) == color);

  /// The x range (inclusive) where the band line just above [y] is drawn.
  (int, int)? bandRun(num y) {
    int? first;
    int? last;
    for (var x = 0; x < width; x++) {
      if (horizontal(_red, x, y)) {
        first ??= x;
        last = x;
      }
    }
    return first == null ? null : (first, last!);
  }

  /// Every x range where the band line just above [y] is drawn.
  List<(int, int)> bandRuns(num y) {
    final runs = <(int, int)>[];
    int? start;
    for (var x = 0; x <= width; x++) {
      final on = x < width && horizontal(_red, x, y);
      if (on) {
        start ??= x;
      } else if (start != null) {
        runs.add((start, x - 1));
        start = null;
      }
    }
    return runs;
  }

  /// The y range where [color] is drawn at the edge [x].
  (int, int)? verticalRun(Color color, num x) {
    int? first;
    int? last;
    for (var y = 0; y < height; y++) {
      if (vertical(color, x, y)) {
        first ??= y;
        last = y;
      }
    }
    return first == null ? null : (first, last!);
  }
}

/// Expects [run] to start at [top] (within a pixel) and reach below
/// [below].
void _expectRun((int, int)? run, num top, {num below = 200}) {
  expect(run, isNotNull);
  expect(run!.$1, closeTo(top, 1), reason: '$run');
  expect(run.$2, greaterThan(below), reason: '$run');
}

/// Expects [run] to span [from] to [to] (within a pixel).
void _expectSpan((int, int)? run, num from, num to) {
  expect(run, isNotNull);
  // A column line may cover the band line's last pixel or two.
  expect(run!.$1, closeTo(from, 2), reason: '$run');
  expect(run.$2, closeTo(to, 2), reason: '$run');
}
