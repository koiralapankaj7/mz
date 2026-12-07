// The fits of column resizing (columns/mz_column_resizing.dart), ported
// from test/legacy/columns/mz_column_sizing_test.dart,
// test/legacy/columns/mz_column_menu_fit_sample_test.dart,
// test/legacy/columns/mz_column_menu_fit_test.dart,
// test/legacy/columns/mz_text_auto_fit_test.dart,
// test/legacy/columns/mz_column_width_fit_rows_test.dart,
// test/legacy/core/mz_sliver_table_size_to_fit_test.dart and
// test/legacy/core/mz_table_controller_size_to_fit_test.dart:
// "Size columns to fit" shares the table's width among the shown
// resizable columns in their proportions (a bound clamps a column, the
// rest share what is left; a column that does not resize keeps its
// width), filling the table with pinned columns too and leaving nothing
// to scroll; "Auto-fit width" measures every row (no sample cap) and the
// whole title in the header's style; new rows measure again. Each fit is
// one MzColumnResizeEnd for MzColumnResizeReason.fit, which the app
// applies.

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column.dart' show mzLeavesOf;

import '../support/table_harness.dart';

/// An app that keeps its columns and applies each resize end.
class _App {
  _App(this.columns);

  List<MzColumnNode> columns;
  final ends = <MzColumnResizeEnd>[];

  void onResize(MzColumnResizeEvent event) {
    if (event is! MzColumnResizeEnd) return;
    ends.add(event);
    _set?.call(() => columns = event.applyTo(columns));
  }

  StateSetter? _set;

  Widget build(Widget Function(List<MzColumnNode> columns) table) =>
      StatefulBuilder(
        builder: (context, setState) {
          _set = setState;
          return table(columns);
        },
      );

  double widthOf(Object id) =>
      switch (mzLeavesOf(columns).firstWhere((c) => c.id == id).width) {
        final MzResizableColumnWidth w => w.initial,
        final MzFixedColumnWidth w => w.pixels,
        final MzFitColumnWidth w => w.initial,
        _ => double.nan,
      };
}

Future<void> _menu(WidgetTester tester, String title, String entry) async {
  await tester.tap(find.text(title).first, buttons: kSecondaryButton);
  await tester.pumpAndSettle();
  await tester.tap(find.text(entry));
  await tester.pumpAndSettle();
}

MzColumn _sized(
  String id,
  double width, {
  double maxExtent = double.infinity,
  Set<MzColumnAction> actions = MzColumnAction.defaults,
  MzColumnPin pin = MzColumnPin.none,
}) => MzColumn(
  id: id,
  title: id.toUpperCase(),
  width: MzColumnWidth.resizable(width, maxExtent: maxExtent),
  actions: actions,
  pin: pin,
  text: (i) => '$id$i',
);

void main() {
  group('Size columns to fit', () {
    Future<_App> sizeToFit(
      WidgetTester tester,
      List<MzColumnNode> columns, {
      double width = 1000,
    }) async {
      final app = _App(columns);
      await pumpTable(
        tester,
        app.build(
          (columns) => MzTable.builder(
            rowCount: 3,
            columns: columns,
            itemExtent: 30,
            columnMenu: const MzColumnMenu(),
            columnResizing: MzColumnResizing(onResize: app.onResize),
          ),
        ),
        size: Size(width, 300),
      );
      final title = mzLeavesOf(columns).last.label;
      await _menu(tester, title, 'Size columns to fit');
      return app;
    }

    testWidgets('scales the resizable columns in their proportions', (
      tester,
    ) async {
      final app = await sizeToFit(tester, [
        MzColumn(
          id: 'fixed',
          title: 'FIXED',
          width: const MzColumnWidth.fixed(200),
          text: (i) => '$i',
        ),
        _sized('a', 100),
        _sized('b', 300),
      ]);
      // 800 for the two at 1:3.
      expect(app.ends.single.reason, MzColumnResizeReason.fit);
      expect(app.widthOf('a'), moreOrLessEquals(200));
      expect(app.widthOf('b'), moreOrLessEquals(600));
      expect(solutionOf(tester).bodyContentWidth, moreOrLessEquals(1000));
      // Sized already: nothing more to report.
      await _menu(tester, 'B', 'Size columns to fit');
      expect(app.ends, hasLength(1));
    });

    testWidgets('a clamped column keeps its bound; the rest share the '
        'space', (tester) async {
      final app = await sizeToFit(tester, [
        _sized('a', 100, maxExtent: 150),
        _sized('b', 100),
      ], width: 600);
      expect(app.widthOf('a'), 150);
      expect(app.widthOf('b'), moreOrLessEquals(450));
    });

    testWidgets('a column that does not resize keeps its width', (
      tester,
    ) async {
      final app = await sizeToFit(tester, [
        _sized(
          'a',
          100,
          actions: MzColumnAction.defaults.difference({MzColumnAction.resize}),
        ),
        _sized('b', 100),
      ], width: 500);
      expect(app.widthOf('a'), 100);
      expect(app.widthOf('b'), moreOrLessEquals(400));
    });

    for (final pinned in [0, 1]) {
      testWidgets('fills the table and leaves nothing to scroll ($pinned '
          'pinned)', (tester) async {
        await sizeToFit(tester, [
          for (var i = 0; i < 4; i++)
            _sized(
              'c$i',
              100,
              pin: i < pinned ? MzColumnPin.leading : MzColumnPin.none,
            ),
        ], width: 600);
        final s = solutionOf(tester);
        expect(
          s.leadingPinnedWidth + s.bodyContentWidth + s.trailingPinnedWidth,
          moreOrLessEquals(600, epsilon: 0.5),
        );
        final body = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        expect(body.maxScrollExtent, 0);
      });
    }
  });

  group('Auto-fit width', () {
    Future<double> fit(
      WidgetTester tester,
      MzColumn column, {
      int rowCount = 3,
      MzTableThemeData theme = const MzTableThemeData(),
      MzTableSorting? sorting,
      Iterable<int>? Function(Object columnId)? fitRows,
    }) async {
      final app = _App([column]);
      await pumpTable(
        tester,
        MzTableTheme(
          data: theme,
          child: app.build(
            (columns) => MzTable.builder(
              rowCount: rowCount,
              fitRows: fitRows,
              columns: columns,
              itemExtent: 30,
              sorting: sorting,
              columnMenu: const MzColumnMenu(),
              columnResizing: MzColumnResizing(onResize: app.onResize),
            ),
          ),
        ),
        size: const Size(2400, 300),
      );
      await _menu(tester, column.label, 'Auto-fit width');
      expect(app.ends.single.reason, MzColumnResizeReason.fit);
      return app.widthOf(column.id);
    }

    // Audit 7 P7-4 (ruled R4): the rows on screen and the rows the
    // delegate names, never every row; legacy measured every row.
    MzColumn column(int wide) => MzColumn(
      id: 'text',
      title: 'Text',
      width: const MzColumnWidth.resizable(60, minExtent: 30, maxExtent: 2000),
      text: (i) => i == wide ? 'W' * 60 : 'x',
    );

    testWidgets('takes a wide cell on screen, and off screen only when the '
        'delegate names its row', (tester) async {
      final shown = await fit(tester, column(3), rowCount: 1200);
      final off = await fit(tester, column(1100), rowCount: 1200);
      final named = await fit(
        tester,
        column(1100),
        rowCount: 1200,
        fitRows: (_) => const [1100],
      );
      expect(shown, greaterThan(300), reason: 'control: the wide cell fits');
      expect(off, lessThan(100));
      expect(named, shown);
    });

    String wideAt(int i, int wide) => i == wide ? 'W' * 60 : 'x';

    MzColumn widgetColumn(int wide) => MzColumn(
      id: 'text',
      title: 'Text',
      width: const MzColumnWidth.resizable(60, minExtent: 30, maxExtent: 2000),
      // A widget cell, measured by its column's hook.
      cellBuilder: (_, cell) => Text(wideAt(cell.row, wide)),
      measure: (m, i) => m.text(wideAt(i, wide)),
    );

    testWidgets('measures widget cells by their measure hook, on screen '
        'and in the rows the delegate names', (tester) async {
      final early = await fit(tester, widgetColumn(3), rowCount: 1200);
      final late = await fit(
        tester,
        widgetColumn(1100),
        rowCount: 1200,
        fitRows: (_) => const [1100],
      );
      expect(early, greaterThan(300), reason: 'control: the wide cell fits');
      expect(late, early);
    });

    testWidgets('measures the rows the delegate names', (tester) async {
      MzColumn column() => MzColumn(
        id: 'text',
        title: 'Text',
        width: const MzColumnWidth.resizable(
          60,
          minExtent: 30,
          maxExtent: 2000,
        ),
        text: (i) => wideAt(i, 1100),
      );
      final named = <Object>[];
      final wide = await fit(
        tester,
        column(),
        rowCount: 1200,
        fitRows: (id) {
          named.add(id);
          return const [3, 1100];
        },
      );
      expect(named, ['text']);
      expect(wide, greaterThan(300));
      // Row 1100 left out: only the title and narrow cells.
      final narrow = await fit(
        tester,
        column(),
        rowCount: 1200,
        fitRows: (_) => const [3, 4],
      );
      expect(narrow, lessThan(100));
    });

    for (final (name, theme, style) in [
      (
        'header row',
        const MzTableThemeData(
          headerTheme: MzTableRowThemeData(textStyle: TextStyle(fontSize: 28)),
        ),
        null,
      ),
      (
        'sorted label',
        const MzTableThemeData(
          headerCellTheme: MzTableHeaderCellThemeData(
            labelStyle: MzHeaderLabelStyle(sorted: TextStyle(fontSize: 28)),
          ),
        ),
        null,
      ),
      ('column', const MzTableThemeData(), const TextStyle(fontSize: 28)),
    ]) {
      testWidgets('shows the whole title in the $name style', (tester) async {
        await fit(
          tester,
          MzColumn(
            id: 'a',
            title: 'Quarterly revenue',
            headerStyle: MzCellStyle.from(textStyle: style),
            width: const MzColumnWidth.resizable(40, minExtent: 20),
            text: (i) => 'x',
          ),
          theme: theme,
          // Sorted by 'a': the header shows the sorted label.
          sorting: MzTableSorting(
            sortKeys: const [MzSortKey('a')],
            onSort: (_) {},
          ),
        );
        await tester.pump();
        final title = tester.renderObject<RenderParagraph>(
          find.text('Quarterly revenue'),
        );
        expect(title.didExceedMaxLines, isFalse);
      });
    }
  });

  for (final widgets in [false, true]) {
    testWidgets('a fit column measures the rows the delegate names, past its '
        'sample size (${widgets ? 'widget' : 'text'} cells)', (tester) async {
      String text(int i) => i == 400 ? 'W' * 60 : 'x';
      Future<double> fit(Iterable<int>? rows) async {
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 500,
            fitRows: rows == null ? null : (_) => rows,
            columns: [
              MzColumn(
                id: 'text',
                title: 'T',
                width: const MzColumnWidth.fit(initial: 40, sampleSize: 10),
                text: widgets ? null : text,
                cellBuilder: widgets ? (_, cell) => Text(text(cell.row)) : null,
                measure: widgets ? (m, i) => m.text(text(i)) : null,
              ),
            ],
          ),
        );
        return solutionOf(tester).widthById['text']!;
      }

      // The first 10 rows: row 400 is not in the sample.
      expect(await fit(null), lessThan(100));
      expect(await fit(const [0, 400]), greaterThan(300));
    });
  }

  testWidgets('a fit column measures new rows again', (tester) async {
    String text(int version, int i) =>
        version == 0 ? 'short' : 'a much longer cell text here';
    Widget table(int version) => MzTable(
      delegate: MzTableBuilderDelegate(rowCount: 3, dataVersion: version),
      columns: [
        MzColumn(
          id: 'a',
          width: const MzColumnWidth.fit(initial: 40),
          text: (i) => text(version, i),
        ),
      ],
    );
    await pumpTable(tester, table(0));
    final short = solutionOf(tester).widthById['a']!;
    await pumpTable(tester, table(1));
    expect(tester.takeException(), isNull);
    expect(solutionOf(tester).widthById['a'], greaterThan(short));
  });

  testWidgets('a fit column measures its title in its sort state, again as '
      'the sort changes', (tester) async {
    final columns = [
      MzColumn(
        id: 'a',
        title: 'Quarterly revenue',
        width: const MzColumnWidth.fit(initial: 20),
        text: (i) => 'x',
      ),
    ];
    const delegate = MzTableBuilderDelegate(rowCount: 3);
    Widget table(List<MzSortKey> keys) => MzTableTheme(
      data: const MzTableThemeData(
        headerCellTheme: MzTableHeaderCellThemeData(
          labelStyle: MzHeaderLabelStyle(sorted: TextStyle(fontSize: 28)),
        ),
      ),
      child: MzTable(
        delegate: delegate,
        columns: columns,
        sorting: MzTableSorting(sortKeys: keys, onSort: (_) {}),
      ),
    );
    await pumpTable(tester, table(const []), size: const Size(2400, 300));
    final unsorted = solutionOf(tester).widthById['a']!;
    await pumpTable(
      tester,
      table(const [MzSortKey('a')]),
      size: const Size(2400, 300),
    );
    // Legacy MzTextAutoFit: the sorted label's style and the indicator.
    expect(solutionOf(tester).widthById['a'], greaterThan(unsorted));
    final title = tester.renderObject<RenderParagraph>(
      find.text('Quarterly revenue'),
    );
    expect(title.didExceedMaxLines, isFalse);
    // A new settings object with the same keys measures nothing again.
    final plan = planOf(tester);
    await pumpTable(
      tester,
      table(const [MzSortKey('a')]),
      size: const Size(2400, 300),
    );
    expect(planOf(tester), same(plan));
  });

  test('a plan outside a table keeps a fit column at its initial width: '
      'nothing measures it', () {
    final plan = MzColumnPlan([
      MzColumn(
        id: 'r',
        width: const MzColumnWidth.fit(initial: 60, padding: 8),
        text: (i) => 'a long text that would not fit in sixty',
      ),
    ]);
    expect(plan.solve(600).widthById['r'], 60);
  });

  testWidgets('fit width and double-tap auto-fit skip horizontally merged '
      'and covered cells', (tester) async {
    await pumpTable(
      tester,
      MzTable.builder(
        rowCount: 4,
        columns: [
          MzColumn(
            id: 'a',
            title: 'A',
            width: const MzColumnWidth.fit(initial: 40, maxExtent: 1000),
            text: (i) => i == 1 ? 'W' * 60 : 'ok',
          ),
          MzColumn(
            id: 'b',
            title: 'B',
            width: const MzColumnWidth.fit(initial: 40, maxExtent: 1000),
            text: (i) => i == 1 ? 'W' * 60 : 'ok',
          ),
        ],
        mergedCells: MzMergedCells(
          columnSpan: (row, col) => row == 1 && col.id == 'a' ? 2 : 1,
        ),
      ),
      size: const Size(800, 200),
    );
    final solved = solutionOf(tester);
    // Neither 'a' (spanning 2 cols on row 1) nor 'b' (covered on row 1) should
    // bloat to the 60-'W' merged banner width.
    expect(solved.widthById['a'], lessThan(120));
    expect(solved.widthById['b'], lessThan(120));
  });

  testWidgets(
    'sizeColumnsToFit respects simultaneous min+max bounds and scroll area',
    (tester) async {
      final ends = <MzColumnResizeEnd>[];
      await pumpTable(
        tester,
        MzTable.builder(
          rowCount: 2,
          columns: [
            MzColumn(
              id: 'ls1',
              title: 'LS1',
              pin: MzColumnPin.leadingScrollArea,
              width: const MzColumnWidth.fixed(500),
              text: (i) => '$i',
            ),
            MzColumn(
              id: 'a',
              title: 'A',
              width: const MzColumnWidth.resizable(200, minExtent: 190),
              text: (i) => '$i',
            ),
            MzColumn(
              id: 'b',
              title: 'B',
              width: const MzColumnWidth.resizable(80, maxExtent: 80),
              text: (i) => '$i',
            ),
            MzColumn(
              id: 'c',
              title: 'C',
              width: const MzColumnWidth.resizable(80, maxExtent: 300),
              text: (i) => '$i',
            ),
          ],
          pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(150)),
          columnMenu: const MzColumnMenu(),
          columnResizing: MzColumnResizing(
            onResize: (e) {
              if (e is MzColumnResizeEnd) ends.add(e);
            },
          ),
        ),
        // Viewport 420 - 150 (capped scroll area, NOT 500!) = 270 for a,b,c.
        size: const Size(420, 200),
      );
      await _menu(tester, 'A', 'Size columns to fit');
      expect(ends, hasLength(1));
      final w = ends.single.widths;
      // a freezes at min 190; remaining 80 splits equally between b and c.
      expect(w['a'], closeTo(190, 0.5));
      expect(w['b'], closeTo(40, 0.5));
      expect(w['c'], closeTo(40, 0.5));
    },
  );
}
