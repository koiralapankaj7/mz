import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzSliverItemKind, MzSliverItemRuns;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart' show MzRowSlotKinds;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

import '../support/fuzz_seeds.dart';
import '../support/grouped_rows.dart';
import '../support/table_harness.dart';

void main() {
  // A phone in landscape is 320 to 360 px high, 264 px under an app bar.
  for (final (height, filterRow) in [
    (264.0, false),
    (264.0, true),
    (320.0, true),
    (360.0, true),
  ]) {
    testWidgets('the header${filterRow ? ', its filter row' : ''} and a frozen '
        'row stay in a view of $height px', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 100,
          rowKey: (i) => i,
          pinning: const MzTablePinning(leadingRowCount: 1),
          filtering: filterRow ? const MzTableFiltering() : null,
          columns: [MzColumn(id: 'a', title: 'A', text: (i) => 'Row $i')],
          verticalDetails: ScrollableDetails.vertical(controller: controller),
        ),
        size: Size(700, height),
      );
      List<Rect> pinned() => [
        for (final role in [
          MzTableRowRole.header,
          if (filterRow) MzTableRowRole.filter,
          MzTableRowRole.data,
        ])
          rowsOf(tester, role: role)
              .where((row) => role != MzTableRowRole.data || row.index == 0)
              .map((row) => row.localToGlobal(Offset.zero) & row.size)
              .single,
      ];
      final top = pinned();
      expect(top.last.bottom, filterRow ? 144 : 96);
      controller.jumpTo(1000);
      await tester.pump();
      expect(pinned(), top);
    });
  }

  _run0(); // mz_table_pinning_rows
  _run1(); // mz_table_pinning_row_pin
}

// ---- pinning/mz_table_pinning_rows_test.dart ----
// The pinned header and footer slots and pinned rows: filled so rows do
// not show through, the footer pinned without a header, pinned rows
// under the header and above the footer, and the rows clipped short of
// the pinned edges at a fractional device pixel ratio.
//
// The 1:1 port of test/legacy/pinning/mz_table_pinning_rows_test.dart
// (rows by index; the legacy `tableView` jumps are the vertical
// controller's). The header label is painted, so the header slot is
// found by its row; the legacy grouped delegate is a builder delegate
// with group rows under MzTableGrouping. Waiting for its stage: the tap
// half of "pinned rows stay under the header and above the footer" (row
// gestures, stage 2).

List<MzColumnNode> _columns() => [
  MzColumn(
    id: 'a',
    title: 'A',
    width: const MzColumnWidth.fixed(100),
    cellBuilder: (_, cell) => Text('r${cell.row}'),
  ),
];

ScrollController _vertical() {
  final v = ScrollController();
  addTearDown(v.dispose);
  return v;
}

void _run0() {
  testWidgets('header and footer slots are filled so rows do not show '
      'through', (tester) async {
    const fill = Color(0xff123456);
    final v = _vertical();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 400,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(color: fill),
              child: MzTable.builder(
                rowCount: 100,
                rowKey: (i) => i,
                verticalDetails: ScrollableDetails.vertical(controller: v),
                columns: _columns(),
                footer: MzTableFooter(cellBuilder: (_, c) => const Text('sum')),
              ),
            ),
          ),
        ),
      ),
    );
    v.jumpTo(500);
    await tester.pump();
    // The header shows its label 'A' (painted) and the footer its 'sum'.
    expect(renderRow(tester, headerRow()).debugCellTexts['a'], 'A');
    expect(
      find.ancestor(of: find.text('sum'), matching: footerRow()),
      findsOneWidget,
    );
    for (final slot in [headerRow(), find.text('sum')]) {
      expect(
        find.ancestor(
          of: slot,
          matching: find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == fill,
          ),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('a footer pins at the bottom without a header', (tester) async {
    final v = _vertical();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 400,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(dataRowHeight: 40),
              child: MzTable.builder(
                rowCount: 100,
                rowKey: (i) => i,
                verticalDetails: ScrollableDetails.vertical(controller: v),
                columns: _columns(),
                header: null,
                footer: MzTableFooter(cellBuilder: (_, c) => const Text('sum')),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(find.text('sum')).dy, closeTo(360, 15));
    v.jumpTo(1000);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(find.text('sum')).dy, closeTo(360, 15));
  });

  // A footer without a header pins at the bottom for the whole table, with
  // group rows scrolled past too.
  testWidgets('a footer without a header pins for the whole table, also '
      'with scrolled-past groups', (tester) async {
    MzTableGroup group(String key) => MzTableGroup(
      key: key,
      columnId: 'a',
      value: key,
      depth: 0,
      count: 40,
      collapsed: false,
    );
    // Groups A (rows 0 to 39) and B (rows 40 to 79).
    final groups = {0: group('A'), 41: group('B')};
    MzTableRowKind kindAt(int i) => groups.containsKey(i)
        ? const MzTableRowKind.group(level: 0)
        : MzTableRowKind.row;
    final starts = groupStartsOf(82, kindAt);
    final v = _vertical();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 400,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(dataRowHeight: 40),
              child: MzTable(
                columns: _columns(),
                delegate: MzTableBuilderDelegate(
                  rowCount: 82,
                  rowKey: (i) => i,
                  rowKindAt: kindAt,
                  groupRowOf: (i) => starts[i] < 0 ? null : starts[i],
                  groupAt: (i) => groups[i],
                ),
                verticalDetails: ScrollableDetails.vertical(controller: v),
                header: null,
                grouping: const MzTableGrouping(),
                footer: MzTableFooter(cellBuilder: (_, c) => const Text('sum')),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    // Group A in view, B far below: the footer pins at the bottom.
    expect(tester.getTopLeft(find.text('sum')).dy, closeTo(360, 15));
    v.jumpTo(800);
    await tester.pump();
    expect(tester.getTopLeft(find.text('sum')).dy, closeTo(360, 15));
    v.jumpTo(2400);
    await tester.pump();
    expect(tester.getTopLeft(find.text('sum')).dy, closeTo(360, 15));
    expect(tester.takeException(), isNull);
  });

  testWidgets('pinned rows stay under the header and above the footer', (
    tester,
  ) async {
    final v = _vertical();
    // Old pinnedTop / pinnedBottom items: now the first and last rows of
    // the delegate (leadingRowCount, trailingRowCount).
    final rows = [-1, ...List.generate(1000, (i) => i), -2, -3];
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 400,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(dataRowHeight: 40),
              child: MzTable.builder(
                rowCount: rows.length,
                rowKey: (i) => rows[i],
                verticalDetails: ScrollableDetails.vertical(controller: v),
                columns: [
                  MzColumn(
                    id: 'a',
                    title: 'A',
                    width: const MzColumnWidth.fixed(100),
                    cellBuilder: (_, cell) => Text('r${rows[cell.row]}'),
                  ),
                ],
                // Old rows had the theme's height; rows size to their
                // widget cells.
                itemExtent: 40,
                pinning: const MzTablePinning(
                  leadingRowCount: 1,
                  trailingRowCount: 2,
                ),
                footer: MzTableFooter(cellBuilder: (_, c) => const Text('sum')),
              ),
            ),
          ),
        ),
      ),
    );
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('r-1'), closeTo(40, 15)); // under the 40 px header
    v.jumpTo(20000);
    await tester.pump();
    expect(top('r-1'), closeTo(40, 15));
    // Footer at the bottom (360–400), pinned bottom rows above it.
    expect(top('sum'), closeTo(360, 15));
    expect(top('r-3'), closeTo(320, 15));
    expect(top('r-2'), closeTo(280, 15));
    expect(find.text('r0'), findsNothing);
    // The legacy tap on 'r-1' (reported as the delegate's row 0) waits
    // for row gestures (stage 2).
  });

  // A viewport edge inside a device pixel (a fractional device pixel ratio,
  // a fractional table position): the hard clip keeps that pixel for the
  // rows under the pinned header and footer, which are opaque, so the
  // table clips the rows short of it (MzSliver.clipRowsAtPinnedEdges).
  testWidgets('body rows do not show in the edge pixel of the pinned header '
      'and footer at a fractional device pixel ratio', (tester) async {
    const dpr = 1.25;
    final v = _vertical();
    await _pumpPinnedEdges(tester, dpr: dpr, vertical: v);
    v.jumpTo(100);
    await tester.pump();
    final pixels = await _pixels(tester, dpr: dpr);
    // Both edge pixels mix a pinned slot (blue) with the white around the
    // table: red and green stay equal unless a row shows.
    for (final main in [_leadPixel, _trailPixel]) {
      final (r, g) = pixels(main);
      expect((r - g).abs(), lessThan(6), reason: 'pixel $main: r $r g $g');
    }
  });

  testWidgets('the rows clip is added only while a pinned slot is held', (
    tester,
  ) async {
    // Clips taller than a row: each row clips its own body cells (a layer
    // while its cells paint into their own pictures), the rows clip spans
    // the view.
    int clips() => tester.layers
        .whereType<ClipRectLayer>()
        .where((clip) => clip.clipRect!.height > 100)
        .length;
    // Scrolled to the top without a footer, the header sits at its own
    // place: no slot is held at an edge, so the rows have no clip.
    final v = _vertical();
    await _pumpPinnedEdges(tester, dpr: 1.25, footer: false, vertical: v);
    final atRest = clips();
    v.jumpTo(100);
    await tester.pump();
    expect(clips(), atRest + 1);
    v.jumpTo(0);
    await tester.pump();
    expect(clips(), atRest);
  });
}

const _shot = Key('shot');
const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);

// The table's edges in device pixels: 30.3 and 930.8, inside pixels the
// hard clip keeps (their centres are inside).
const _leadPixel = 30;
const _trailPixel = 930;

/// Pumps a table with a pinned header and (with [footer]) a footer, its
/// rows red and the pinned slots blue, with its edges inside device pixels
/// [_leadPixel] and [_trailPixel], scrolled by [vertical].
Future<void> _pumpPinnedEdges(
  WidgetTester tester, {
  required double dpr,
  required ScrollController vertical,
  bool footer = true,
}) async {
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  final lead = (_leadPixel + 0.3) / dpr;
  final extent = 900.5 / dpr;
  const cross = 200.0;
  const slot = MzTableRowThemeData(
    height: 40,
    decoration: MzRowDecoration(color: _blue),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: _shot,
          child: ColoredBox(
            color: const Color(0xffffffff),
            child: SizedBox(
              width: cross,
              height: lead + extent + 20,
              child: Padding(
                padding: EdgeInsets.only(top: lead),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: cross,
                    height: extent,
                    child: MzTableTheme.merge(
                      data: const MzTableThemeData(
                        color: _blue,
                        dataRowHeight: 33.3,
                        rowDecoration: WidgetStatePropertyAll(
                          MzRowDecoration(color: _red),
                        ),
                        headerTheme: slot,
                        footerTheme: slot,
                      ),
                      child: MzTable.builder(
                        rowCount: 100,
                        rowKey: (i) => i,
                        verticalDetails: ScrollableDetails.vertical(
                          controller: vertical,
                        ),
                        columns: [
                          MzColumn(
                            id: 'a',
                            width: const MzColumnWidth.fixed(100),
                            headerBuilder: (_) => const SizedBox.shrink(),
                            cellBuilder: (_, _) => const SizedBox.shrink(),
                          ),
                        ],
                        footer: footer
                            ? MzTableFooter(
                                cellBuilder: (_, _) => const SizedBox.shrink(),
                              )
                            : null,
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
}

/// The red and green of the pixel at a device pixel row of the table
/// [_pumpPinnedEdges] pumped, in the middle of the first column.
Future<(int, int) Function(int)> _pixels(
  WidgetTester tester, {
  required double dpr,
}) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shot),
  );
  late ByteData bytes;
  late int width;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: dpr);
    width = image.width;
    bytes = (await image.toByteData())!;
    image.dispose();
  });
  final mid = (50 * dpr).floor();
  (int, int) pixelAt(int main) {
    final i = (main * width + mid) * 4;
    return (bytes.getUint8(i), bytes.getUint8(i + 1));
  }

  return pixelAt;
}

// ---- pinning/mz_table_pinning_rows_test.dart ----
ScrollController _vertical_1() {
  final v = ScrollController();
  addTearDown(v.dispose);
  return v;
}

/// Rows whose groups are told, not found: a row can come after a group that is
/// in its own.
class _Told extends GroupedRows {
  _Told(super.entries, this.groups);

  final List<int?> groups;

  @override
  int? groupRowOf(int index) => groups[index];
}

/// The row whose section each of [entries] is in (for a footer, the one it
/// closes), under a pinned header; null outside every one.
List<int?> _sectionsOf(
  List<Object?> entries,
  List<int?> groups,
  Map<int, MzRowPin> pins, {
  bool footers = false,
}) {
  final rows = _Told(entries, groups);
  final grouping = MzTableGrouping(pinFooters: footers);
  final kinds = MzRowSlotKinds(rows, 0, grouping, (i) => pins[i]);
  final index = MzSliverItemRuns.build((add) {
    add(1, kind: const MzSliverItemKind.header(level: 0));
    for (var i = 0; i < entries.length; i++) {
      add(1, kind: kinds.of(i));
    }
    // ignore: invalid_use_of_internal_member, the test looks inside the package
  }).index;
  return [
    for (var i = 0; i < entries.length; i++)
      switch (index.sectionOf(i + 1)) {
        final slot? when slot > 0 => slot - 1,
        _ => null,
      },
  ];
}

MzTableGroup _group(String key, int count, {int depth = 0}) => MzTableGroup(
  key: key,
  columnId: 'name',
  value: key,
  depth: depth,
  count: count,
  collapsed: false,
);

List<MzColumnNode> _columns_1(List<Object?> entries) => [
  MzColumn(
    id: 'name',
    title: 'Name',
    width: const MzColumnWidth.fixed(200),
    cellBuilder: (_, cell) => Text('${entries[cell.row]}'),
  ),
];

void _run1() {
  group('MzRowPin', () {
    test('value semantics, predicates and toString', () {
      expect(MzRowPin.none.isPinned, isFalse);
      expect(MzRowPin.none.isLeading, isFalse);
      expect(MzRowPin.none.isTrailing, isFalse);
      expect(MzRowPin.none.level, 0);
      expect(MzRowPin.none.toString(), 'MzRowPin.none');

      const lead0 = MzRowPin.leading();
      const lead1 = MzRowPin.leading(level: 1);
      expect(lead0.isPinned, isTrue);
      expect(lead0.isLeading, isTrue);
      expect(lead0.isTrailing, isFalse);
      expect(lead0.level, 0);
      expect(lead0, const MzRowPin.leading());
      expect(lead0.hashCode, const MzRowPin.leading().hashCode);
      expect(lead0, isNot(lead1));
      expect(lead0.toString(), 'MzRowPin.leading(level: 0)');
      expect(lead1.toString(), 'MzRowPin.leading(level: 1)');

      const trail0 = MzRowPin.trailing();
      const trail1 = MzRowPin.trailing(level: 1);
      expect(trail0.isPinned, isTrue);
      expect(trail0.isLeading, isFalse);
      expect(trail0.isTrailing, isTrue);
      expect(trail0, const MzRowPin.trailing());
      expect(trail0, isNot(lead0));
      expect(trail0, isNot(trail1));
      expect(trail0.toString(), 'MzRowPin.trailing(level: 0)');
    });
  });

  testWidgets('pins a custom sub-header under its group row and switches '
      'when the next group arrives', (tester) async {
    final entries = <Object?>[
      _group('Group A', 8),
      const Custom('Units A'),
      for (var i = 0; i < 8; i++) 'A$i',
      _group('Group B', 8),
      const Custom('Units B'),
      for (var i = 0; i < 8; i++) 'B$i',
    ];
    final delegate = GroupedRows(entries);
    final v = _vertical_1();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 300,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(
                headerTheme: MzTableRowThemeData(height: 40),
                dataRowHeight: 40,
                groupTheme: MzTableRowThemeData(height: 40),
              ),
              child: MzTable(
                delegate: delegate,
                columns: _columns_1(entries),
                verticalDetails: ScrollableDetails.vertical(controller: v),
                grouping: const MzTableGrouping(),
                pinning: MzTablePinning(
                  rowPin: (i) => delegate.rowKindAt(i) == MzTableRowKind.custom
                      ? const MzRowPin.leading()
                      : null,
                ),
                itemExtentBuilder: (i) =>
                    delegate.rowKindAt(i) == MzTableRowKind.custom ? 40 : null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Scroll inside Group A: header (0..40), Group A (40..80),
    // Units A (80..120).
    v.jumpTo(120);
    await tester.pump();
    expect(tester.getTopLeft(headerRow()).dy, closeTo(0, 1));
    expect(tester.getTopLeft(find.text('Units A')).dy, closeTo(80, 1));
    // Data rows scroll cleanly under Units A (A3 sits below y=120, A0 scrolled
    // above Units A).
    expect(tester.getTopLeft(dataRow(5)).dy, greaterThanOrEqualTo(120));
    expect(tester.getTopLeft(dataRow(2)).dy, lessThan(80));

    // Scroll into Group B: Group B + Units B replace Group A + Units A.
    v.jumpTo(520);
    await tester.pump();
    expect(find.text('Units A'), findsNothing);
    expect(tester.getTopLeft(find.text('Units B')).dy, closeTo(80, 1));
  });

  testWidgets('cold jump straight into a later group pins its custom '
      'sub-header', (tester) async {
    final entries = <Object?>[
      _group('Group A', 20),
      const Custom('Units A'),
      for (var i = 0; i < 20; i++) 'A$i',
      _group('Group B', 20),
      const Custom('Units B'),
      for (var i = 0; i < 20; i++) 'B$i',
    ];
    final delegate = GroupedRows(entries);
    final v = _vertical_1();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 300,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(
                headerTheme: MzTableRowThemeData(height: 40),
                dataRowHeight: 40,
                groupTheme: MzTableRowThemeData(height: 40),
              ),
              child: MzTable(
                delegate: delegate,
                columns: _columns_1(entries),
                verticalDetails: ScrollableDetails.vertical(controller: v),
                grouping: const MzTableGrouping(),
                pinning: MzTablePinning(
                  rowPin: (i) => delegate.rowKindAt(i) == MzTableRowKind.custom
                      ? const MzRowPin.leading()
                      : null,
                ),
                itemExtentBuilder: (i) =>
                    delegate.rowKindAt(i) == MzTableRowKind.custom ? 40 : null,
              ),
            ),
          ),
        ),
      ),
    );
    // Jump directly past Group A + into the middle of Group B without visiting
    // Units B along the way.
    v.jumpTo(1050);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Units B')).dy, closeTo(80, 1));
  });

  testWidgets('stacks multiple leading pinned rows at increasing levels and '
      'replaces at the same level', (tester) async {
    final entries = <Object?>[
      _group('Group A', 12),
      const Custom('KPI'),
      const Custom('Units 1'),
      for (var i = 0; i < 6; i++) 'A$i',
      const Custom('Units 2'),
      for (var i = 6; i < 12; i++) 'A$i',
    ];
    final delegate = GroupedRows(entries);
    final v = _vertical_1();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 300,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(
                headerTheme: MzTableRowThemeData(height: 40),
                dataRowHeight: 40,
                groupTheme: MzTableRowThemeData(height: 40),
              ),
              child: MzTable(
                delegate: delegate,
                columns: _columns_1(entries),
                verticalDetails: ScrollableDetails.vertical(controller: v),
                grouping: const MzTableGrouping(),
                pinning: MzTablePinning(
                  rowPin: (i) => switch (entries[i]) {
                    Custom(label: 'KPI') => const MzRowPin.leading(),
                    Custom() => const MzRowPin.leading(level: 1),
                    _ => null,
                  },
                ),
                itemExtentBuilder: (i) =>
                    delegate.rowKindAt(i) == MzTableRowKind.custom ? 40 : null,
              ),
            ),
          ),
        ),
      ),
    );

    // Header (0..40), Group A (40..80), KPI (80..120), Units 1 (120..160).
    v.jumpTo(120);
    await tester.pump();
    expect(tester.getTopLeft(find.text('KPI')).dy, closeTo(80, 1));
    expect(tester.getTopLeft(find.text('Units 1')).dy, closeTo(120, 1));

    // Past Units 2 (same level 1 as Units 1): KPI stays at 80, Units 2
    // replaces Units 1 at 120 (Units 1 scrolled above the viewport).
    v.jumpTo(360);
    await tester.pump();
    expect(tester.getTopLeft(find.text('KPI')).dy, closeTo(80, 1));
    expect(tester.getTopLeft(find.text('Units 1')).dy, lessThan(0));
    expect(tester.getTopLeft(find.text('Units 2')).dy, closeTo(120, 1));
  });

  // A row of Group A after Group B, nested in it, with no footer between.
  for (final level in [0, 1, 2]) {
    for (final leading in [true, false]) {
      testWidgets('${leading ? 'leading' : 'trailing'} pin level $level after '
          'a nested group pins in its own group', (tester) async {
        final pin = leading
            ? MzRowPin.leading(level: level)
            : MzRowPin.trailing(level: level);
        final entries = <Object?>[
          _group('Group A', 14),
          for (var i = 0; i < 4; i++) 'A$i',
          _group('Group B', 4, depth: 1),
          for (var i = 0; i < 4; i++) 'B$i',
          const Custom('KPI'),
          for (var i = 4; i < 14; i++) 'A$i',
        ];
        final delegate = _Told(entries, [
          null,
          for (var i = 1; i < entries.length; i++)
            if (i > 5 && i < 10) 5 else 0,
        ]);
        final v = _vertical_1();
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 300,
                child: MzTableTheme.merge(
                  data: const MzTableThemeData(
                    headerTheme: MzTableRowThemeData(height: 40),
                    dataRowHeight: 40,
                    groupTheme: MzTableRowThemeData(height: 40),
                  ),
                  child: MzTable(
                    delegate: delegate,
                    columns: _columns_1(entries),
                    verticalDetails: ScrollableDetails.vertical(controller: v),
                    grouping: const MzTableGrouping(),
                    pinning: MzTablePinning(
                      rowPin: (i) => entries[i] is Custom ? pin : null,
                    ),
                    itemExtentBuilder: (i) => entries[i] is Custom ? 40 : null,
                  ),
                ),
              ),
            ),
          ),
        );
        double top() => tester.getTopLeft(find.text('KPI')).dy;

        if (leading) {
          // Right under the header (0..40) and Group A (40..80): Group B is
          // over, whether it stacks above the row or not.
          v.jumpTo(480);
          await tester.pump();
          expect(top(), 80);
          expect(find.text('Group B').hitTestable(), findsNothing);
        } else {
          // At the bottom before Group B comes into view.
          expect(find.text('Group B').hitTestable(), findsNothing);
          expect(top(), 260);
        }
      });
    }
  }

  test('a row is in the group its delegate tells, whatever pins above it', () {
    for (final seed in fuzzSeeds(300)) {
      final random = math.Random(seed);
      final entries = <Object?>[];
      final groups = <int?>[];
      void add(Object? entry, int? group) {
        entries.add(entry);
        groups.add(group);
      }

      void rowsOf(int? group, int depth) {
        for (var k = random.nextInt(5); k > 0; k--) {
          if (depth < 3 && random.nextInt(3) == 0) {
            final start = entries.length;
            add(_group('$start', 1, depth: depth), group);
            rowsOf(start, depth + 1);
            if (random.nextInt(4) == 0) add(GroupEnd(depth), start);
          } else {
            add(random.nextBool() ? const Custom('') : '', group);
          }
        }
      }

      rowsOf(null, 0);
      rowsOf(null, 0);
      final rows = _Told(entries, groups);
      final pins = {
        for (final (i, entry) in entries.indexed)
          if (entry is Custom)
            i: switch (random.nextInt(4)) {
              0 => MzRowPin.trailing(level: random.nextInt(3)),
              1 => MzRowPin.none,
              _ => MzRowPin.leading(level: random.nextInt(3)),
            },
      };
      const grouping = MzTableGrouping();
      final kinds = MzRowSlotKinds(rows, 0, grouping, (i) => pins[i]);
      final index = MzSliverItemRuns.build((add) {
        for (var i = 0; i < entries.length; i++) {
          add(1, kind: kinds.of(i));
        }
        // ignore: invalid_use_of_internal_member, the test looks inside the package
      }).index;
      for (var i = 0; i < entries.length; i++) {
        var section = index.sectionOf(i);
        while (section != null && !rows.rowKindAt(section).isGroup) {
          section = index.sectionOf(section);
        }
        // A trailing pin is the footer of no group, or of a pinned row above.
        final trailing = pins[i]?.isTrailing ?? false;
        expect(
          section,
          trailing ? anyOf(isNull, groups[i]) : groups[i],
          reason: 'seed $seed, row $i of $entries, $groups, $pins',
        );
      }
    }
  });

  testWidgets('pins a data row in an ungrouped table', (tester) async {
    final rows = [for (var i = 0; i < 30; i++) 'Row $i'];
    final v = _vertical_1();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 280,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(
                headerTheme: MzTableRowThemeData(height: 40),
                dataRowHeight: 40,
              ),
              child: MzTable.builder(
                rowCount: rows.length,
                columns: _columns_1(rows),
                verticalDetails: ScrollableDetails.vertical(controller: v),
                pinning: MzTablePinning(
                  rowPin: (i) => i == 2 ? const MzRowPin.leading() : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Scroll well past Row 2: it stays pinned right under the header (y=40).
    v.jumpTo(400);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Row 2')).dy, closeTo(40, 1));
  });

  testWidgets('MzRowPin.none unpins an individual group row while other groups '
      'stay pinned', (tester) async {
    final entries = <Object?>[
      _group('Unpinned Group', 10),
      for (var i = 0; i < 10; i++) 'U$i',
      _group('Pinned Group', 10),
      for (var i = 0; i < 10; i++) 'P$i',
    ];
    final delegate = GroupedRows(entries);
    final v = _vertical_1();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 280,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(
                headerTheme: MzTableRowThemeData(height: 40),
                dataRowHeight: 40,
                groupTheme: MzTableRowThemeData(height: 40),
              ),
              child: MzTable(
                delegate: delegate,
                columns: _columns_1(entries),
                verticalDetails: ScrollableDetails.vertical(controller: v),
                grouping: MzTableGrouping(
                  groupRowBuilder: (_, _, g) =>
                      SizedBox(height: 40, child: Text(g.key.toString())),
                ),
                pinning: MzTablePinning(
                  rowPin: (i) => i == 0 ? MzRowPin.none : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Scroll past row 0: Unpinned Group scrolls above the viewport (not pinned
    // at y=40).
    v.jumpTo(160);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Unpinned Group')).dy, lessThan(0));

    // Scroll into Pinned Group: it stays pinned at y=40.
    v.jumpTo(560);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Pinned Group')).dy, closeTo(40, 1));
  });

  testWidgets('MzRowPin.trailing pins a custom closing row at the bottom of '
      'its group', (tester) async {
    final entries = <Object?>[
      _group('Group A', 12),
      for (var i = 0; i < 12; i++) 'A$i',
      const Custom('Group A Action'),
      _group('Group B', 12),
      for (var i = 0; i < 12; i++) 'B$i',
    ];
    final delegate = GroupedRows(entries);
    final v = _vertical_1();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 280,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(
                headerTheme: MzTableRowThemeData(height: 40),
                dataRowHeight: 40,
                groupTheme: MzTableRowThemeData(height: 40),
              ),
              child: MzTable(
                delegate: delegate,
                columns: _columns_1(entries),
                verticalDetails: ScrollableDetails.vertical(controller: v),
                grouping: const MzTableGrouping(),
                pinning: MzTablePinning(
                  rowPin: (i) =>
                      entries[i] is Custom ? const MzRowPin.trailing() : null,
                ),
                itemExtentBuilder: (i) => entries[i] is Custom ? 40 : null,
              ),
            ),
          ),
        ),
      ),
    );

    // While viewing the top of Group A, its trailing custom row pins at the
    // bottom edge (280 - 40 = 240).
    expect(tester.getTopLeft(find.text('Group A Action')).dy, closeTo(240, 1));
    v.jumpTo(120);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Group A Action')).dy, closeTo(240, 1));
  });

  testWidgets('a closing row pins at the bottom only while its group is in '
      'view', (tester) async {
    final entries = <Object?>[
      _group('Group A', 12),
      for (var i = 0; i < 12; i++) 'A$i',
      _group('Group B', 12),
      for (var i = 0; i < 12; i++) 'B$i',
      const Custom('Group B Action'),
    ];
    final v = _vertical_1();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 280,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(
                headerTheme: MzTableRowThemeData(height: 40),
                dataRowHeight: 40,
                groupTheme: MzTableRowThemeData(height: 40),
              ),
              child: MzTable(
                delegate: GroupedRows(entries),
                columns: _columns_1(entries),
                verticalDetails: ScrollableDetails.vertical(controller: v),
                grouping: const MzTableGrouping(),
                pinning: MzTablePinning(
                  rowPin: (i) =>
                      entries[i] is Custom ? const MzRowPin.trailing() : null,
                ),
                itemExtentBuilder: (i) => entries[i] is Custom ? 40 : null,
              ),
            ),
          ),
        ),
      ),
    );
    final action = find.text('Group B Action');

    expect(action.hitTestable(), findsNothing);
    v.jumpTo(520);
    await tester.pump();
    expect(find.text('B0').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(action).dy, closeTo(240, 1));
  });

  group('the section of a pinned row', () {
    const leading = MzRowPin.leading();
    const trailing = MzRowPin.trailing();

    test('a row that ends its group is the footer of it', () {
      final sections = _sectionsOf(
        [_group('A', 1), 'a', _group('B', 2), 'b', 'total'],
        [null, 0, null, 2, 2],
        {4: trailing},
      );
      expect(sections[4], 2);
    });

    test('a trailing pin ends no leading one', () {
      expect(
        _sectionsOf([_group('A', 4), 'pinned', 'a', 'total'], [null, 0, 0, 0], {
          1: leading,
          3: trailing,
        }),
        [null, 0, 1, 0],
      );
      expect(
        _sectionsOf(['pinned', 'a', 'total', 'b'], [null, null, null, null], {
          0: leading,
          2: trailing,
        }),
        [null, 0, null, 0],
      );
    });

    test('is in its group, at whatever level the row of that pins', () {
      const level1 = MzRowPin.leading(level: 1);
      expect(
        _sectionsOf(
          [_group('A', 2), 'pinned', 'a', const GroupEnd(0)],
          [null, 0, 0, 0],
          {0: level1, 1: leading},
          footers: true,
        ),
        [null, 0, 1, 0],
      );
      expect(
        _sectionsOf(
          [_group('A', 1), _group('B', 1, depth: 1), 'b'],
          [null, 0, 1],
          {0: level1},
        ),
        [null, 0, 1],
      );
    });

    test('a group footer closes its group at whatever level it pins', () {
      expect(
        _sectionsOf([_group('A', 1), 'a', const GroupEnd(0)], [null, 0, 0], {
          2: const MzRowPin.trailing(level: 1),
        }, footers: true),
        [null, 0, 0],
      );
    });

    test('a footer scrolls with a group whose row does', () {
      for (final entry in [const GroupEnd(0), 'total']) {
        final sections = _sectionsOf(
          [_group('A', 1), 'a', entry],
          [null, 0, 0],
          {0: MzRowPin.none, if (entry is String) 2: trailing},
          footers: true,
        );
        expect(sections[1], 0);
      }
    });

    test('is the group its delegate tells, and a trailing pin changes that of '
        'no other row', () {
      for (final seed in fuzzSeeds(300)) {
        final random = math.Random(seed);
        final entries = <Object?>[];
        final groups = <int?>[];
        void add(Object? entry, int? group) {
          entries.add(entry);
          groups.add(group);
        }

        void rowsOf(int? group, int depth) {
          for (var k = random.nextInt(5); k > 0; k--) {
            if (depth < 3 && random.nextInt(3) == 0) {
              final start = entries.length;
              add(_group('$start', 1, depth: depth), group);
              rowsOf(start, depth + 1);
              if (random.nextInt(3) == 0) add(GroupEnd(depth), start);
            } else {
              add('', group);
            }
          }
        }

        rowsOf(null, 0);
        rowsOf(null, 0);
        // The rows of the groups of one depth pin alike: they replace each
        // other.
        final depths = [
          for (var i = 0; i < 3; i++)
            switch (random.nextInt(4)) {
              0 => null,
              1 => MzRowPin.none,
              _ => MzRowPin.leading(level: random.nextInt(3)),
            },
        ];
        // Whether row [i] comes right after one of a group in its own.
        bool returns(int i) =>
            i > 0 &&
            groups[i] !=
                switch (entries[i - 1]) {
                  MzTableGroup() => i - 1,
                  GroupEnd() => groups[groups[i - 1]!],
                  _ => groups[i - 1],
                };
        // Whether row [i] is the last one of a group whose row pins.
        bool closes(int i) => switch (groups[i]) {
          final group? when i + 1 == entries.length || groups[i + 1] != group =>
            depths[(entries[group]! as MzTableGroup).depth]?.isLeading ?? true,
          _ => false,
        };
        final pins = <int, MzRowPin>{};
        for (final (i, entry) in entries.indexed) {
          final level = random.nextInt(3);
          final pin = switch (entry) {
            MzTableGroup(:final depth) => depths[depth],
            GroupEnd() =>
              random.nextBool() ? MzRowPin.trailing(level: level) : null,
            _ => switch (random.nextInt(4)) {
              0 => MzRowPin.leading(level: returns(i) ? 0 : level),
              1 when !returns(i) || closes(i) => MzRowPin.trailing(
                level: level,
              ),
              _ => null,
            },
          };
          if (pin != null) pins[i] = pin;
        }
        final reason = 'seed $seed: $entries, $groups, $pins';
        final sections = _sectionsOf(entries, groups, pins, footers: true);
        bool isTrailing(int i) => pins[i]?.isTrailing ?? false;
        for (var i = 0; i < entries.length; i++) {
          var section = sections[i];
          while (section != null && entries[section] is! MzTableGroup) {
            section = sections[section];
          }
          expect(
            section,
            isTrailing(i) && entries[i] is String
                ? anyOf(isNull, groups[i])
                : groups[i],
            reason: '$reason, row $i',
          );
        }
        final without = _sectionsOf(entries, groups, {
          for (final MapEntry(key: i, value: pin) in pins.entries)
            if (entries[i] is! String || !pin.isTrailing) i: pin,
        }, footers: true);
        for (var i = 0; i < entries.length; i++) {
          if (isTrailing(i) && entries[i] is String) continue;
          expect(sections[i], without[i], reason: '$reason, row $i');
        }
      }
    });
  });

  testWidgets('toggling rowPin updates pinning live', (tester) async {
    final entries = <Object?>[
      _group('Group A', 12),
      const Custom('Units A'),
      for (var i = 0; i < 12; i++) 'A$i',
    ];
    final delegate = GroupedRows(entries);
    final v = _vertical_1();
    final pinUnits = ValueNotifier<bool>(false);
    addTearDown(pinUnits.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: pinUnits,
          builder: (context, pinned, _) => Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 280,
              child: MzTableTheme.merge(
                data: const MzTableThemeData(
                  headerTheme: MzTableRowThemeData(height: 40),
                  dataRowHeight: 40,
                  groupTheme: MzTableRowThemeData(height: 40),
                ),
                child: MzTable(
                  delegate: delegate,
                  columns: _columns_1(entries),
                  verticalDetails: ScrollableDetails.vertical(controller: v),
                  grouping: const MzTableGrouping(),
                  pinning: MzTablePinning(
                    rowPin: pinned
                        ? (i) => delegate.rowKindAt(i) == MzTableRowKind.custom
                              ? const MzRowPin.leading()
                              : null
                        : null,
                  ),
                  itemExtentBuilder: (i) =>
                      delegate.rowKindAt(i) == MzTableRowKind.custom
                      ? 40
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Scroll past Units A with pinning off: it scrolls above the viewport.
    v.jumpTo(160);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Units A')).dy, lessThan(0));

    // Turn pinning on: Units A immediately pins at y=80.
    pinUnits.value = true;
    await tester.pump();
    expect(tester.getTopLeft(find.text('Units A')).dy, closeTo(80, 1));

    // Turn pinning back off: Units A scrolls back above the viewport.
    pinUnits.value = false;
    await tester.pump();
    expect(tester.getTopLeft(find.text('Units A')).dy, lessThan(0));
  });

  testWidgets(
    'first pinned trailing row paints top horizontal divider (border.pinned '
    '?? border.row) separating it from scrolling body rows',
    (tester) async {
      const rowColor = Color(0xffcccccc);
      const pinnedColor = Color(0xff123456);

      Future<void> pumpWith(MzTableBorder border) => pumpTable(
        tester,
        MzTable.builder(
          rowCount: 10,
          rowKey: (i) => i,
          itemExtent: 36,
          pinning: const MzTablePinning(trailingRowCount: 2),
          columns: [
            MzColumn(
              id: 'a',
              title: 'A',
              width: const MzColumnWidth.fixed(180),
              text: (i) => 'Row $i',
            ),
          ],
        ),
        theme: MzTableThemeData(border: border),
        size: const Size(240, 260),
      );

      // 1. With border.pinned set, first trailing row (index 8) paints top
      //    line in pinnedColor; second trailing row (index 9) does not.
      await pumpWith(
        const MzTableBorder(
          row: BorderSide(color: rowColor),
          pinned: BorderSide(color: pinnedColor, width: 2),
        ),
      );
      expect(
        renderRow(tester, dataRow(8)),
        paints
          ..rect(rect: const Rect.fromLTWH(0, 0, 240, 2), color: pinnedColor),
      );
      expect(
        renderRow(tester, dataRow(9)),
        isNot(paints..rect(color: pinnedColor)),
      );

      // 2. With border.pinned null (horizontal border), first trailing row
      //    falls back to border.row along its top edge.
      await pumpWith(
        const MzTableBorder.horizontal(BorderSide(color: rowColor)),
      );
      expect(
        renderRow(tester, dataRow(8)),
        paints..rect(rect: const Rect.fromLTWH(0, 0, 240, 1), color: rowColor),
      );
      expect(
        renderRow(tester, dataRow(9)),
        isNot(paints..rect(rect: const Rect.fromLTWH(0, 0, 240, 1))),
      );
    },
  );
}
