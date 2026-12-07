import 'dart:async' show unawaited;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzMountPacing, debugMzSliverMountClock;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart'
    show MzTableScrollbarStrip;

import '../support/table_harness.dart';
import '../support/value_semantics.dart';

void main() {
  _run0(); // mz_column_width
  _run1(); // mz_column_width_fit_stale
  _run2(); // mz_column_width_fit_table
}

// ---- columns/mz_column_width_test.dart ----
// MzColumnWidth as a value: a row relays out when a cell's
// width changes, so widths compare by value (a sizer by identity), and a
// span adds up its parts.

/// [value], known only at run time (so a constructor call is not const).
double _late(double value) => value;

void _run0() {
  group('MzColumnWidth', () {
    test('fixed, fraction and flex compare by value', () {
      expectValueSemantics(
        MzColumnWidth.fixed(_late(80)),
        MzColumnWidth.fixed(_late(80)),
        changed: {
          'pixels': MzColumnWidth.fixed(_late(81)),
          'kind': MzColumnWidth.fraction(_late(0.8)),
        },
      );
      expectValueSemantics(
        MzColumnWidth.fraction(_late(0.25)),
        MzColumnWidth.fraction(_late(0.25)),
        changed: {'fraction': MzColumnWidth.fraction(_late(0.5))},
      );
      expectValueSemantics(
        MzColumnWidth.flex(flex: 2, minExtent: _late(10), maxExtent: 90),
        MzColumnWidth.flex(flex: 2, minExtent: _late(10), maxExtent: 90),
        changed: {
          'flex': MzColumnWidth.flex(
            flex: 3,
            minExtent: _late(10),
            maxExtent: 90,
          ),
          'minExtent': MzColumnWidth.flex(
            flex: 2,
            minExtent: _late(11),
            maxExtent: 90,
          ),
          'maxExtent': MzColumnWidth.flex(
            flex: 2,
            minExtent: _late(10),
            maxExtent: 91,
          ),
        },
      );
    });

    test('resizable compares by value and clamps its start', () {
      expectValueSemantics(
        MzColumnWidth.resizable(_late(120), minExtent: 40, maxExtent: 200),
        MzColumnWidth.resizable(_late(120), minExtent: 40, maxExtent: 200),
        changed: {
          'initial': MzColumnWidth.resizable(
            _late(121),
            minExtent: 40,
            maxExtent: 200,
          ),
          'minExtent': MzColumnWidth.resizable(
            _late(120),
            minExtent: 41,
            maxExtent: 200,
          ),
          'maxExtent': MzColumnWidth.resizable(
            _late(120),
            minExtent: 40,
            maxExtent: 201,
          ),
        },
      );
      expect(
        const MzResizableColumnWidth(300, maxExtent: 200).clampedInitial,
        200,
      );
      expect(
        const MzResizableColumnWidth(10, minExtent: 40).clampedInitial,
        40,
      );
      expect(
        () => MzColumnWidth.resizable(_late(10), minExtent: 50, maxExtent: 20),
        throwsAssertionError,
      );
    });

    test('a resizable width is a value: the same width and bounds', () {
      const a = MzColumnWidth.resizable(60);
      expect(a, const MzColumnWidth.resizable(60));
      expect(a.hashCode, const MzColumnWidth.resizable(60).hashCode);
      expect(a, isNot(const MzColumnWidth.resizable(70)));
      expect(a, isNot(const MzColumnWidth.resizable(60, minExtent: 10)));
      expect(
        a.toString(),
        'MzColumnWidth.resizable(60.0, minExtent: 0.0, maxExtent: Infinity)',
      );
    });

    test(
      'a span adds up its fixed and resizable parts, and follows new parts',
      () {
        const span = MzSpanColumnWidth([
          MzColumnWidth.fixed(30),
          MzColumnWidth.resizable(50),
        ]);
        expect(span.resolve(), 80);
        // The app gives the span a new part, as it applies a resize.
        const resized = MzSpanColumnWidth([
          MzColumnWidth.fixed(30),
          MzColumnWidth.resizable(70),
        ]);
        expect(resized.resolve(), 100);
        expect(
          span,
          const MzSpanColumnWidth([
            MzColumnWidth.fixed(30),
            MzColumnWidth.resizable(50),
          ]),
        );
        expect(
          span.hashCode,
          const MzSpanColumnWidth([
            MzColumnWidth.fixed(30),
            MzColumnWidth.resizable(50),
          ]).hashCode,
        );
        expect(span, isNot(resized));
        expect(span.toString(), 'MzColumnWidth.span(2 parts)');
        expect(
          () =>
              const MzSpanColumnWidth([MzColumnWidth.fraction(0.5)]).resolve(),
          throwsAssertionError,
        );
      },
    );

    test('widths describe themselves', () {
      expect(
        const MzColumnWidth.fixed(8).toString(),
        'MzColumnWidth.fixed(8.0)',
      );
      expect(
        const MzColumnWidth.fraction(0.5).toString(),
        'MzColumnWidth.fraction(0.5)',
      );
      expect(
        const MzColumnWidth.flex(flex: 2).toString(),
        'MzColumnWidth.flex(flex: 2, minExtent: 0.0, maxExtent: Infinity)',
      );
      expect(
        const MzColumnWidth.resizable(9).toString(),
        'MzColumnWidth.resizable(9.0, minExtent: 0.0, maxExtent: Infinity)',
      );
    });

    test('bounds are checked', () {
      expect(() => MzColumnWidth.fraction(_late(1.5)), throwsAssertionError);
      expect(() => MzColumnWidth.flex(flex: _late(0)), throwsAssertionError);
      expect(
        () => MzColumnWidth.flex(minExtent: _late(5), maxExtent: 4),
        throwsAssertionError,
      );
      expect(MzSpanColumnWidth([MzColumnWidth.fixed(_late(50))]).resolve(), 50);
    });
  });
}

// ---- columns/mz_column_width_test.dart ----
// Audit 9 M9-5 (rules A9-2, A9-6): a fit column measures the rows on
// screen on every build, as IntrinsicColumnWidth measures on every
// layout. A value grows in place (same count, no dataVersion, so the rows
// stamp holds): the column widens and the new text is not cut.

class _Host extends StatefulWidget {
  const _Host();
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  List<String> names = ['ab', 'cd', 'ef'];

  late final List<MzColumnNode> columns = [
    MzColumn(
      id: 'name',
      title: 'N',
      width: const MzColumnWidth.fit(),
      text: (i) => names[i],
    ),
  ];

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Material(
      child: SizedBox(
        width: 800,
        height: 300,
        child: MzTable.builder(
          rowCount: names.length,
          rowKey: (i) => i,
          itemExtent: 30,
          columns: columns,
        ),
      ),
    ),
  );
}

void _run1() {
  testWidgets('a fit column grows with the values the app now has', (
    tester,
  ) async {
    await tester.pumpWidget(const _Host());
    final before = solutionOf(tester).widthById['name']!;
    final host = tester.state<_HostState>(find.byType(_Host));
    // ignore: invalid_use_of_protected_member
    host.setState(
      () => host.names = [...host.names]..[1] = 'a much much longer name',
    );
    await tester.pump();
    expect(columnTexts(tester, 'name')[1], 'a much much longer name');
    final after = solutionOf(tester).widthById['name']!;
    expect(after, greaterThan(before + 50), reason: '$before -> $after');
  });
}

// ---- columns/mz_column_width_test.dart ----
// MzColumnWidth.fit in a table: the table measures a fit column from its
// rows' data (a widget column through MzColumn.measure, a painted column
// from its text, the header label in its style and sort state) as it
// builds, and the header, every row and the decorations (the sideways
// scrollbar strip, the grab zones, a pin budget's strips) show the width in
// that frame.
//
// Ported from test/legacy/columns/mz_text_auto_fit_table_test.dart.
// Contract changes: the rows are read by index (MzColumn.measure gets the
// row's index), so a row whose data changes is new data the app versions
// (MzTableBuilderDelegate.dataVersion; MzTable.builder's new delegate on
// each build is new data, as SliverChildBuilderDelegate.shouldRebuild);
// legacy's per-row revisions for the sample are that version. MzTable.frame
// is an MzSliverTable in the app's CustomScrollView. The sorted header puts
// its indicator right after the label, so the fit makes room for the
// indicator alone (legacy added 4 more for its header's gap).

const _rowHeight = 40.0;

/// The sideways scrollbar shows where the platform shows them for a
/// mouse (MzTableScrollbars).
final _desktop = TargetPlatformVariant.only(TargetPlatform.linux);

const _style = MzTableThemeData(
  dataRowHeight: _rowHeight,
  headerTheme: MzTableRowThemeData(height: _rowHeight),
);

/// The rows' data: the width of each row's fitted cell content.
class _Data {
  _Data(this.widths);

  List<double> widths;

  /// Moved with each new list of widths.
  int version = 0;

  void set(List<double> next) {
    widths = next;
    version++;
  }
}

MzColumn _fitColumn(
  _Data data,
  MzColumnWidth fit, {
  MzColumnPin pin = MzColumnPin.none,
  VoidCallback? onMeasure,
  VoidCallback? onBuild,
}) => MzColumn(
  id: 'fit',
  // No label to measure: the rows' widths alone fit the column.
  title: '',
  width: fit,
  pin: pin,
  headerBuilder: (_) => const SizedBox.expand(key: ValueKey('header')),
  cellBuilder: (_, cell) {
    onBuild?.call();
    return SizedBox(
      key: ValueKey('cell:${cell.row}'),
      width: data.widths[cell.row],
    );
  },
  measure: (_, row) {
    onMeasure?.call();
    return data.widths[row];
  },
);

MzColumn _fixedColumn(
  String id, {
  MzColumnPin pin = MzColumnPin.none,
  bool minimizable = false,
}) => MzColumn(
  id: id,
  width: const MzColumnWidth.fixed(150),
  pin: pin,
  headerBuilder: (_) => SizedBox.expand(key: ValueKey('$id-header')),
  cellBuilder: (_, cell) => Text('$id-${cell.row}'),
  actions: {
    ...MzColumnAction.defaults,
    if (minimizable) MzColumnAction.minimize,
  },
);

/// Counts the measurements of its box.
class _Counted extends SingleChildRenderObjectWidget {
  const _Counted({required this.onMeasure, super.child});

  final VoidCallback onMeasure;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCounted(onMeasure);
}

class _RenderCounted extends RenderProxyBox {
  _RenderCounted(this.onMeasure);

  final VoidCallback onMeasure;

  @override
  double computeMaxIntrinsicWidth(double height) {
    onMeasure();
    return super.computeMaxIntrinsicWidth(height);
  }
}

/// [child], 600 x 400 at the top left of an 800 x 600 window, in a
/// MaterialApp without a Material (the test font's plain style: no letter
/// spacing).
Future<void> _pump(WidgetTester tester, Widget child, {double width = 600}) {
  tester.view
    ..physicalSize = const Size(800, 600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: 400, child: child),
      ),
    ),
  );
}

/// The rows the table has mounted, the header included.
Iterable<RenderMzTableRow> _rows() => [
  for (final e in find.byType(RawMzTableRow, skipOffstage: false).evaluate())
    e.renderObject! as RenderMzTableRow,
];

/// Expects the header and every mounted row cell of the fitted column
/// [id] at [width].
void _expectFitted(WidgetTester tester, double width, [Object id = 'fit']) {
  expect(cellRect(tester, headerRow(), id)?.width, width, reason: 'header');
  final data = [
    for (final row in _rows())
      if (row.role == MzTableRowRole.data) row,
  ];
  expect(data, isNotEmpty);
  for (final row in data) {
    expect(row.debugCellRects[id]?.width, width, reason: 'a data row');
  }
}

/// The width the table solved for the fitted column [id].
double _fitWidth(WidgetTester tester, [Object id = 'fit']) =>
    solutionOf(tester).widthById[id]!;

/// The sideways scrollbar strip's bar.
final _strip = find.descendant(
  of: find.byType(MzTableScrollbarStrip),
  matching: find.byWidgetPredicate((w) => w is RawScrollbar),
);

MouseCursor? _cursor() =>
    RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

/// Expects the decorations of a table whose fitted column, [width] wide,
/// is pinned first: the sideways scrollbar's track starts past the pinned
/// columns ([pinned] wide, the fitted column alone when null) and scrolls
/// as far as the rows, and the column's grab zone ends at its edge.
Future<void> _expectDecorations(
  WidgetTester tester,
  double width, {
  double? pinned,
}) async {
  final solution = solutionOf(tester);
  expect(
    tester.widget<RawScrollbar>(_strip).padding,
    EdgeInsets.only(left: pinned ?? width),
    reason: 'scrollbar track',
  );
  expect(
    tester.widget<RawScrollbar>(_strip).controller!.position.maxScrollExtent,
    solution.bodyContentWidth -
        (solution.viewportWidth -
            solution.leadingPinnedWidth -
            solution.trailingPinnedWidth),
    reason: 'scrollbar extent',
  );
  // A mouse grabs the zone inside the column's edge, not past it.
  final mouse = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
    pointer: 1,
  );
  await mouse.addPointer(location: const Offset(590, 390));
  await tester.pump();
  final y = tester.getCenter(headerRow()).dy;
  await mouse.moveTo(Offset(width - 2, y));
  await tester.pump();
  expect(_cursor(), SystemMouseCursors.resizeColumn, reason: 'grab zone');
  await mouse.moveTo(Offset(width + 30, y));
  await tester.pump();
  expect(_cursor(), isNot(SystemMouseCursors.resizeColumn));
  await mouse.removePointer();
  await tester.pump();
}

void _run2() {
  group('widget cells measured by MzColumn.measure', () {
    late MzColumnWidth fit;
    setUp(() => fit = const MzColumnWidth.fit(initial: 50));

    Widget table(
      _Data data, {
      List<MzColumn>? columns,
      ScrollableDetails vertical = const ScrollableDetails.vertical(),
      ScrollableDetails? horizontal,
    }) => MzTableTheme.merge(
      data: _style,
      child: MzTable(
        // Rows size to their content without an item extent.
        itemExtent: _rowHeight,
        delegate: MzTableBuilderDelegate(
          rowCount: data.widths.length,
          rowKey: (i) => i,
          dataVersion: data.version,
        ),
        verticalDetails: vertical,
        horizontalDetails: horizontal,
        columns: columns ?? [_fitColumn(data, fit), _fixedColumn('b')],
      ),
    );

    testWidgets('the header and the rows show the fitted width in the frame '
        'the rows first appear', (tester) async {
      await _pump(tester, table(_Data([80, 140, 100])));
      expect(_fitWidth(tester), 140);
      _expectFitted(tester, 140);
    });

    testWidgets('a row scrolled into view shows the column fitted', (
      tester,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final data = _Data([
        for (var i = 0; i < 60; i++)
          if (i == 40) 260 else 90,
      ]);
      await _pump(
        tester,
        table(data, vertical: ScrollableDetails.vertical(controller: scroll)),
      );
      await tester.pumpAndSettle();
      // The table measures its sampled rows (all 60) from their data before
      // they mount, so the column is fitted to row 40 before it scrolls in.
      _expectFitted(tester, 260);

      scroll.jumpTo(38 * _rowHeight);
      await tester.pump();
      expect(find.byKey(const ValueKey('cell:40')), findsOneWidget);
      _expectFitted(tester, 260);
    });

    testWidgets('a row whose data changes widens the column in that frame', (
      tester,
    ) async {
      final data = _Data([80, 140, 100]);
      await _pump(tester, table(data));
      await tester.pumpAndSettle();

      data.set([80, 230, 100]);
      await _pump(tester, table(data));
      _expectFitted(tester, 230);
    });

    testWidgets('only sampled rows are measured, from their data, and no '
        'widget', (tester) async {
      fit = const MzColumnWidth.fit(initial: 50, sampleSize: 3);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var measured = 0;
      var intrinsic = 0;
      final data = _Data([for (var i = 0; i < 60; i++) 90]);
      await _pump(
        tester,
        table(
          data,
          vertical: ScrollableDetails.vertical(controller: scroll),
          columns: [
            MzColumn(
              id: 'fit',
              title: '',
              width: fit,
              cellBuilder: (_, cell) => _Counted(
                onMeasure: () => intrinsic++,
                child: SizedBox(width: data.widths[cell.row]),
              ),
              measure: (_, row) {
                measured++;
                return data.widths[row];
              },
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      // The 3 sampled rows' data, once; no cell widget is measured.
      expect(measured, 3);
      expect(intrinsic, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Rows past the sample are not measured.
      scroll.jumpTo(30 * _rowHeight);
      await tester.pumpAndSettle();
      expect(measured, 3);
      expect(intrinsic, 0);
    });

    testWidgets('a column scrolled out of view still fits the rows, so it '
        'shows fitted when it scrolls in', (tester) async {
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      final data = _Data([80, 170, 100]);
      await _pump(
        tester,
        table(
          data,
          horizontal: ScrollableDetails.horizontal(controller: horizontal),
          columns: [
            for (var c = 0; c < 8; c++) _fixedColumn('c$c'),
            _fitColumn(data, fit),
          ],
        ),
      );
      expect(_fitWidth(tester), 170);
      await tester.pumpAndSettle();

      horizontal.jumpTo(horizontal.position.maxScrollExtent);
      await tester.pump();
      _expectFitted(tester, 170);
    });

    testWidgets('a sampled row and a row on screen widen the column', (
      tester,
    ) async {
      fit = const MzColumnWidth.fit(initial: 50, sampleSize: 2);
      final data = _Data([80, 140, 100]);
      await _pump(tester, table(data));
      _expectFitted(tester, 140);

      // Row 2 is not sampled, but on screen: measured on every build
      // (rule A9-6), as IntrinsicColumnWidth measures every layout.
      data.set([80, 140, 300]);
      await _pump(tester, table(data));
      _expectFitted(tester, 300);
      data.set([220, 140, 100]);
      await _pump(tester, table(data));
      _expectFitted(tester, 220);
    });

    testWidgets('the sample is measured once per data, and builds no cell', (
      tester,
    ) async {
      fit = const MzColumnWidth.fit(initial: 50, sampleSize: 30);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var built = 0;
      var measured = 0;
      final data = _Data([
        for (var i = 0; i < 60; i++)
          if (i == 25) 240 else 90,
      ]);
      // The same columns each build: only new data measures.
      final columns = [
        MzColumn(
          id: 'fit',
          title: '',
          width: fit,
          cellBuilder: (_, cell) {
            built++;
            return SizedBox(
              key: const ValueKey('fitted'),
              width: data.widths[cell.row],
            );
          },
          measure: (_, row) {
            measured++;
            return data.widths[row];
          },
        ),
      ];
      Widget build() => table(
        data,
        columns: columns,
        vertical: ScrollableDetails.vertical(controller: scroll),
      );
      int mounted() => find
          .byKey(const ValueKey('fitted'), skipOffstage: false)
          .evaluate()
          .length;
      await _pump(tester, build());
      // Row 25, not mounted, fits the column in the first frame.
      expect(_fitWidth(tester), 240);
      expect(mounted(), lessThan(30));
      expect(measured, 30);
      // Only the mounted rows build their cells.
      expect(built, mounted());

      // A rebuild with the same data measures the rows on screen only
      // (rule A9-6), a frame and a scroll measure none; the new delegate
      // builds the mounted cells again, as a ListView.builder's children
      // (contract A1).
      built = 0;
      measured = 0;
      await _pump(tester, build());
      await tester.pump();
      expect(built, lessThanOrEqualTo(mounted()));
      expect(measured, lessThanOrEqualTo(mounted()));
      measured = 0;
      scroll.jumpTo(40 * _rowHeight);
      await tester.pump();
      expect(measured, 0);

      // New data: measured again, so row 28 (not mounted) fits it.
      data.set([...data.widths]..[28] = 300);
      await _pump(tester, build());
      expect(_fitWidth(tester), 300);
      // The sample, and the rows on screen.
      expect(measured, inInclusiveRange(30, 30 + mounted()));
    });
  });

  // Text the table paints (no cellBuilder): measured from the rows' data,
  // as the column menu's auto-fit measures, header label included.
  group('painted text columns', () {
    late MzColumnWidth fit;
    setUp(() => fit = const MzColumnWidth.fit(initial: 50));

    // The test font draws every glyph a square of the font size: a text
    // is 10 per character (the header's too), and the cells pad it 8 on
    // each side.
    const style = MzTableThemeData(
      dataRowHeight: _rowHeight,
      rowTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 10)),
      headerTheme: MzTableRowThemeData(
        height: _rowHeight,
        textStyle: TextStyle(fontSize: 10),
      ),
    );
    double fitted(String text) => text.length * 10.0 + 16;

    Widget table(
      List<String> items, {
      String title = 'N',
      String Function(String)? text,
      MzTableThemeData theme = style,
      MzTableSorting? sorting,
      MzMountPacing? pacing,
      Object? version,
      List<MzColumnNode>? columns,
    }) => MzTableTheme.merge(
      data: theme,
      child: MzTable(
        // Rows size to their content without an item extent.
        itemExtent: _rowHeight,
        delegate: MzTableBuilderDelegate(
          rowCount: items.length,
          rowKey: (i) => items[i],
          dataVersion: version,
        ),
        sorting: sorting,
        performance: MzTablePerformance(pacing: pacing),
        columns:
            columns ??
            [
              MzColumn(
                id: 'name',
                title: title,
                width: fit,
                text: (i) => (text ?? (s) => s)(items[i]),
              ),
            ],
      ),
    );

    testWidgets('fit their widest text in the frame the rows first appear', (
      tester,
    ) async {
      await _pump(tester, table(['ab', 'a much longer name', 'b']));
      expect(_fitWidth(tester, 'name'), fitted('a much longer name'));
      _expectFitted(tester, fitted('a much longer name'), 'name');
    });

    testWidgets('fit their header label', (tester) async {
      await _pump(tester, table(['ab', 'b'], title: 'A long title'));
      expect(_fitWidth(tester, 'name'), fitted('A long title'));
    });

    testWidgets('fit their header label in the header style', (tester) async {
      await _pump(
        tester,
        table(
          ['ab'],
          title: 'A long title',
          theme: style.merge(
            const MzTableThemeData(
              headerTheme: MzTableRowThemeData(
                textStyle: TextStyle(fontSize: 20),
              ),
            ),
          ),
        ),
      );
      // 12 characters of 20, padded 8 on each side.
      expect(_fitWidth(tester, 'name'), 12 * 20 + 16);
    });

    for (final canSort in [true, false]) {
      testWidgets('fit ${canSort ? '' : 'no '}room for the sort indicator of '
          'a column a tap ${canSort ? 'sorts' : 'does not sort'}', (
        tester,
      ) async {
        await _pump(
          tester,
          table(
            ['ab'],
            title: 'A long title',
            theme: style.merge(
              const MzTableThemeData(
                headerTheme: MzTableRowThemeData(
                  textStyle: TextStyle(fontSize: 20),
                ),
                headerCellTheme: MzTableHeaderCellThemeData(sortIconSize: 18),
              ),
            ),
            sorting: MzTableSorting(
              sortKeys: const [],
              onSort: (_) {},
              canSort: (_) => canSort,
            ),
          ),
        );
        // The title, its padding and the indicator.
        expect(_fitWidth(tester, 'name'), 12 * 20 + 16 + (canSort ? 18 : 0));
      });
    }

    testWidgets('fit new rows in the frame they come', (tester) async {
      await _pump(tester, table(['ab', 'b']));
      // Fitted, not grown from MzFitColumnWidth.initial (the width outside a
      // table).
      expect(_fitWidth(tester, 'name'), fitted('ab'));
      await _pump(tester, table(['ab', 'b', 'a wider row']));
      expect(_fitWidth(tester, 'name'), fitted('a wider row'));
      _expectFitted(tester, fitted('a wider row'), 'name');
    });

    // A table with pacing paces the rows of its cache area (below the
    // view) by the time their mounts take on the mount clock. A fake clock
    // makes the rows each frame mounts the same on every machine: a stopped
    // one (rows cost nothing) mounts the whole cache area in the next
    // frame, one that moves 5 ms a read (rows over the 3 ms budget) one row
    // a frame. Either way the table reads the texts of the rows it paints,
    // and measures the sample only when the rows change.
    for (final (clock, first) in [
      // The view's rows and the cache area's, all in the first frame.
      ('stopped', 16),
      // The view's rows, then one more row a frame.
      ('5 ms a read', 9),
    ]) {
      testWidgets('measure only sampled rows, and only when the rows change '
          '(mount clock: $clock)', (tester) async {
        var now = 0;
        debugMzSliverMountClock = clock == 'stopped'
            ? () => 0
            : () => now += 5000;
        addTearDown(() => debugMzSliverMountClock = null);
        fit = const MzColumnWidth.fit(initial: 50, sampleSize: 30);
        final read = <String>{};
        String text(String s) {
          read.add(s);
          return s;
        }

        Set<String> rows(int count) => {for (var i = 0; i < count; i++) 'r$i'};
        Set<String> mounted() => {
          for (final row in _rows())
            if (row.role == MzTableRowRole.data) 'r${row.index}',
        };

        final items = [for (var i = 0; i < 60; i++) 'r$i'];
        // The same columns and the same data version each build.
        final columns = [
          MzColumn(
            id: 'name',
            title: 'N',
            width: fit,
            text: (i) => text(items[i]),
          ),
        ];
        Widget build() => table(
          items,
          columns: columns,
          version: 0,
          pacing: const MzMountPacing(),
        );
        await _pump(tester, build());
        // The sample (the rows on screen among it); not the rows past it.
        expect(read, rows(30));

        // The same rows and columns: nothing is measured; a row the pacer
        // mounts reads its texts.
        final before = mounted();
        expect(before, rows(first));
        read.clear();
        await _pump(tester, build());
        final paced = clock == 'stopped' ? first : first + 1;
        expect(mounted(), rows(paced));
        // The rows held read their texts once more (contract A1), the new
        // one too; no row past them is measured.
        expect(read.difference(mounted()), isEmpty);
        expect(read, containsAll(mounted().difference(before)));

        // Nothing changes: nothing reads, but a row the pacer still mounts.
        read.clear();
        await tester.pump();
        expect(read, clock == 'stopped' ? isEmpty : {'r$paced'});
      });
    }

    testWidgets('without pacing (the default) the cache area mounts in the '
        'frame it comes, however slow its rows', (tester) async {
      var now = 0;
      debugMzSliverMountClock = () => now += 5000;
      addTearDown(() => debugMzSliverMountClock = null);
      final items = [for (var i = 0; i < 60; i++) 'r$i'];
      await _pump(tester, table(items));
      final first = _rows().where((r) => r.role == MzTableRowRole.data).length;
      await tester.pump();
      // Nothing more mounts a frame later: all in the first frame.
      expect(_rows().where((r) => r.role == MzTableRowRole.data).length, first);
      // More than the view holds: the cache area too.
      expect(first, greaterThan(400 ~/ _rowHeight));
    });

    // MzTable.builder makes a new delegate on every parent build, which is
    // new data (SliverChildBuilderDelegate.shouldRebuild); a delegate with
    // a dataVersion measures again only when the version moves.
    testWidgets('a versioned table measures again only when its data '
        'changes', (tester) async {
      final items = [for (var i = 0; i < 60; i++) 'r$i'];
      var version = 0;
      final read = <String>[];
      final columns = [
        MzColumn(
          id: 'name',
          title: 'N',
          width: fit,
          text: (i) {
            read.add(items[i]);
            return items[i];
          },
        ),
      ];
      Widget build() => table(items, columns: columns, version: version);
      await _pump(tester, build());
      await tester.pumpAndSettle();
      read.clear();
      await _pump(tester, build());
      // The rows held read their texts once more (contract A1), and the fit
      // column measures the rows on screen again (rule A9-6); no row past
      // them is measured.
      final held = {for (final row in mountedDataRows()) items[row.index]};
      expect(read.toSet().difference(held), isEmpty);
      expect(read.length, lessThanOrEqualTo(2 * mountedPaintedCells()));

      items[40] = 'a much wider row 40';
      version++;
      await _pump(tester, build());
      expect(read, contains('a much wider row 40'));
      expect(_fitWidth(tester, 'name'), fitted('a much wider row 40'));
    });
  });

  // MzTable.frame is gone; its place is an MzSliverTable in the app's
  // own CustomScrollView.
  group('in a CustomScrollView', () {
    const fit = MzColumnWidth.fit(initial: 50);

    testWidgets('the header above the body and the body rows agree in the '
        'frame rows appear and in the frame one scrolls in', (tester) async {
      final data = _Data([
        for (var i = 0; i < 60; i++)
          if (i == 40) 230 else 120,
      ]);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await _pump(
        tester,
        MzTableTheme.merge(
          data: _style,
          child: CustomScrollView(
            controller: scroll,
            slivers: [
              MzSliverTable.builder(
                itemExtent: _rowHeight,
                rowCount: data.widths.length,
                rowKey: (i) => i,
                columns: [_fitColumn(data, fit), _fixedColumn('b')],
              ),
            ],
          ),
        ),
      );
      // The table measures its sampled rows (all 60) from their data before
      // they mount, so the column is fitted to row 40 before it scrolls in.
      _expectFitted(tester, 230);

      scroll.jumpTo(38 * _rowHeight);
      await tester.pump();
      expect(find.byKey(const ValueKey('cell:40')), findsOneWidget);
      _expectFitted(tester, 230);
    });

    testWidgets('a body that shows its rows by itself fits the header in '
        'that frame', (tester) async {
      final shown = ValueNotifier<bool>(false);
      addTearDown(shown.dispose);
      final data = _Data([80, 170, 100]);
      await _pump(
        tester,
        MzTableTheme.merge(
          data: _style,
          // Rebuilds itself, not the app around it.
          child: ValueListenableBuilder<bool>(
            valueListenable: shown,
            builder: (context, shown, _) => CustomScrollView(
              slivers: [
                MzSliverTable.builder(
                  itemExtent: _rowHeight,
                  rowCount: shown ? 3 : 0,
                  rowKey: (i) => i,
                  columns: [_fitColumn(data, fit), _fixedColumn('b')],
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('cell:0')), findsNothing);

      shown.value = true;
      await tester.pump();
      _expectFitted(tester, 170);
    });
  });

  group('the decorations', () {
    const fit = MzColumnWidth.fit(initial: 50);

    // The fitted column pinned at the start, 900 px of body columns after
    // it, and a sideways scrollbar strip under the rows.
    Widget table(
      _Data data, {
      MzTableController? controller,
      List<MzColumn>? columns,
      MzPinBudget? budget,
      ValueChanged<MzColumnPinChange>? onPinChanged,
    }) => MzTableTheme.merge(
      data: _style.copyWith(scrollbars: const MzTableScrollbars()),
      child: MzTable(
        // Rows size to their content without an item extent.
        itemExtent: _rowHeight,
        delegate: MzTableBuilderDelegate(
          rowCount: data.widths.length,
          rowKey: (i) => i,
          dataVersion: data.version,
        ),
        controller: controller,
        columns:
            columns ??
            [
              _fitColumn(data, fit, pin: MzColumnPin.leading),
              for (var c = 0; c < 6; c++) _fixedColumn('c$c'),
            ],
        pinning: MzTablePinning(budget: budget, onPinChanged: onPinChanged),
        // The grab zones come with the resizing feature.
        columnResizing: MzColumnResizing(onResize: (_) {}),
      ),
    );

    testWidgets('the scrollbar strip and the grab zones follow the column '
        'in the frame the rows first appear and in the frame one widens', (
      tester,
    ) async {
      final data = _Data([80, 140, 100]);
      await _pump(tester, table(data));
      _expectFitted(tester, 140);
      await _expectDecorations(tester, 140);

      data.set([80, 140, 210]);
      await _pump(tester, table(data));
      _expectFitted(tester, 210);
      await _expectDecorations(tester, 210);
    }, variant: _desktop);

    testWidgets('they follow the column in the frame rows first appear in '
        'a table that was empty', (tester) async {
      final data = _Data(const []);
      await _pump(tester, table(data));
      data.set([80, 140, 100]);
      await _pump(tester, table(data));
      _expectFitted(tester, 140);
      await _expectDecorations(tester, 140);
    }, variant: _desktop);

    testWidgets('they follow the column in the frame a row scrolls in', (
      tester,
    ) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final data = _Data([
        for (var i = 0; i < 60; i++)
          if (i == 40) 260 else 90,
      ]);
      await _pump(tester, table(data, controller: controller));
      await tester.pumpAndSettle();
      // The table measures its sampled rows (all 60) from their data before
      // they mount, so the column is fitted to row 40 before it scrolls in.
      await _expectDecorations(tester, 260);

      unawaited(controller.revealCell(40, 'fit'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cell:40')), findsOneWidget);
      _expectFitted(tester, 260);
      await _expectDecorations(tester, 260);
    }, variant: _desktop);

    testWidgets('they follow the column in the frame the table reveals a '
        'row added with the data', (tester) async {
      final controller = MzTableController();
      addTearDown(controller.dispose);
      final data = _Data([for (var i = 0; i < 30; i++) 90]);
      late StateSetter update;
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return table(data, controller: controller);
          },
        ),
      );
      await tester.pumpAndSettle();
      await _expectDecorations(tester, 90);

      update(() => data.set([...data.widths, 280]));
      await tester.pump();
      unawaited(controller.revealCell(30, 'fit'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cell:30')), findsOneWidget);
      _expectFitted(tester, 280);
      await _expectDecorations(tester, 280);
    }, variant: _desktop);

    testWidgets('a pin budget the widened column goes over minimizes a '
        'column in the header and the rows, with its strip, in that frame', (
      tester,
    ) async {
      final told = <Object>[];
      final data = _Data([100, 90, 80]);
      Widget build() => table(
        data,
        columns: [
          _fitColumn(data, fit, pin: MzColumnPin.leading),
          _fixedColumn('p', pin: MzColumnPin.leading, minimizable: true),
          for (var c = 0; c < 4; c++) _fixedColumn('c$c'),
        ],
        budget: const MzPinBudget(
          maxLeading: MzPinExtent.pixels(300),
          minimizeFirst: true,
        ),
        onPinChanged: told.add,
      );
      await _pump(tester, build());
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('p-header')), findsOneWidget);
      expect(find.text('p-0'), findsOneWidget);
      expect(solutionOf(tester).budgetMinimizedIds, isEmpty);

      data.set([200, 90, 80]);
      await _pump(tester, build());
      _expectFitted(tester, 200);
      // A width fitted as the table builds minimizes p as a new viewport
      // width does: the header, the rows and the strips resolve it as they
      // lay out, and nobody is told.
      expect(told, isEmpty);
      expect(solutionOf(tester).budgetMinimizedIds, {'p'});
      expect(find.byKey(const ValueKey('p-header')), findsNothing);
      expect(find.text('p-0'), findsNothing);
      final strip = cellRect(tester, headerRow(), 'p')!;
      expect(strip.left, 200);
      // Minimized to MzTablePinning.minimizedExtent (44).
      expect(strip.width, 44);
      await _expectDecorations(tester, 200, pinned: 200 + 44);
    }, variant: _desktop);
  });

  test('MzColumnWidth.fit value semantics, clamp, toString, and asserts', () {
    const a = MzColumnWidth.fit(
      initial: 90,
      sampleSize: 20,
      padding: 12,
      minExtent: 40,
      maxExtent: 200,
    );
    // Non-const second instance exercises operator == field comparisons.
    // ignore: prefer_const_constructors
    final b = MzColumnWidth.fit(
      initial: 90,
      sampleSize: 20,
      padding: 12,
      minExtent: 40,
      maxExtent: 200,
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a.toString(), contains('MzColumnWidth.fit('));
    expect((a as MzFitColumnWidth).clamp(10), 40);
    expect(a.clamp(100), 112);
    expect(a.clamp(500), 200);
    expect(() => MzColumnWidth.fit(initial: -1), throwsAssertionError);
    expect(() => MzColumnWidth.fit(sampleSize: 0), throwsAssertionError);
    expect(() => MzColumnWidth.fit(padding: -1), throwsAssertionError);
    expect(() => MzColumnWidth.fit(minExtent: -1), throwsAssertionError);
    expect(
      () => MzColumnWidth.fit(minExtent: 100, maxExtent: 50),
      throwsAssertionError,
    );
  });
}
