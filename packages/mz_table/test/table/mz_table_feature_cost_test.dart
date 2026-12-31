// ignore_for_file: avoid_print, library_private_types_in_public_api, lines_longer_than_80_chars, the numbers are the result

import 'dart:convert' show jsonEncode;
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show
        MzMountPacing,
        MzSliverCounters,
        debugMzSliverCounters,
        debugMzSliverMountClock;
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_table_row_shape.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/action_cost_budgets.dart' show ActionKeys;
import '../support/action_table.dart' show MatrixRows, matrixRunsOf;
import '../support/cost_probe.dart';
import '../support/counting_delegate.dart';
import '../support/feature_cost_budgets.dart';
import '../support/perf_harness.dart';
import '../support/table_harness.dart';
import 'mz_table_barest_cost_test.dart'
    show
        bodyRow,
        columnCount,
        data,
        headerHeight,
        host,
        rowCount,
        rowHeight,
        setView,
        settleFrames,
        verticalPosition;

void main() {
  group('mz table feature cost', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.windows);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    for (final variant in variants) {
      testWidgets(variant.name, (tester) async {
        setView(tester);
        if (variant.horizontal) {
          final side = _sideways = ScrollController();
          addTearDown(() {
            _sideways = null;
            side.dispose();
          });
        }
        print(await summarize(tester, variant));
        debugDefaultTargetPlatformOverride = null;
      });
    }
  });

  group('mz table jump cost', () {
    for (final cacheExtent in [null, 0.0]) {
      testWidgets('a jump lays out the painted rows and the cache area '
          '(cacheExtent $cacheExtent)', (tester) async {
        await pumpBigTable(
          tester,
          MzTable.builder(
            rowCount: rowCountBig,
            rowKey: (i) => bigRows[i].id,
            columns: bigTableColumns(),
            cacheExtent: cacheExtent,
          ),
        );
        final v = scrollOf(tester, Axis.vertical);
        final texts = textLayoutsOf(tester);
        final p = await measureFrame(tester, () async {
          v.jumpTo(v.maxScrollExtent / 2);
        }, rows: tableRows);
        final fitted = textLayoutsOf(tester) - texts;
        await unmount(tester);
        expect(p.rowPaints, lessThanOrEqualTo(visibleRows));
        // The rows of the cache area: Flutter's 250 px before and after.
        // Rows occluded behind the pinned header are culled at paint, so
        // `rowPaints` can be strictly smaller than `visibleRows`.
        final cached = cacheExtent == null
            ? 2 * (RenderAbstractViewport.defaultCacheExtent / rowH).ceil()
            : 0;
        expect(
          p.rowLayouts,
          lessThanOrEqualTo(visibleRows + cached),
          reason: '$p',
        );
        expect(fitted, lessThanOrEqualTo(p.rowLayouts * 15), reason: '$p');
      });
    }

    // The legacy test/legacy/core/mz_sliver_table_jump_islands_cost_test.dart
    // (audit 6): jumps all over a grouped 100k table (scrollbar drags,
    // search reveals) leave islands of read rows; a jump's reads must not
    // grow with the islands read before. The legacy test printed its
    // times; the row kinds a jump reads are counted here.
    testWidgets('a jump reads as many row kinds after 400 jumps as after '
        'the first', (tester) async {
      final calls = DelegateCalls();
      // 99,000 rows: a group row every 10 (the cells read the big rows by
      // index, so the table stays within them).
      final entries = <Object>[
        for (var g = 0; g < rowCountBig * 9 ~/ 100; g++) ...[
          MzTableGroup(
            key: 'g$g',
            columnId: 'c0',
            value: 'g$g',
            depth: 0,
            count: 10,
            collapsed: false,
          ),
          ...bigRows.skip(g * 10).take(10),
        ],
      ];
      final rows = MatrixRows(
        entries,
        calls,
        keys: ActionKeys.keyed,
        index: {
          for (var i = 0; i < entries.length; i++)
            if (entries[i] case final PRow r) r.id: i,
        },
        runs: matrixRunsOf(entries),
      );
      await pumpBigTable(
        tester,
        MzTable(
          delegate: rows,
          columns: bigTableColumns().take(4).toList(),
          grouping: const MzTableGrouping(),
        ),
      );
      final v = scrollOf(tester, Axis.vertical);
      final max = v.maxScrollExtent;
      final kinds = <int>[];
      // 400 jumps over the whole range, golden-ratio spread: new islands.
      for (var i = 0; i < 400; i++) {
        final at = (i * 0.6180339887) % 1.0;
        calls.reset();
        v.jumpTo(max * at);
        await tester.pump();
        kinds.add(calls.rowKindAt);
      }
      await unmount(tester);
      int avg(Iterable<int> xs) => xs.reduce((a, b) => a + b) ~/ xs.length;
      expect(kinds.first, 0, reason: 'the table is at that place already');
      final first = avg(kinds.skip(1).take(40));
      final last = avg(kinds.skip(360));
      expect(last, lessThanOrEqualTo(first), reason: '$first then $last');
      // O(visible): the rows a jump shows and its cache area, a few reads
      // each (the list's index, the rows, the sticky group); about 3.5 a
      // shown row today.
      expect(
        kinds.reduce(math.max),
        lessThanOrEqualTo(visibleRows * 5),
        reason: '$kinds',
      );
    });

    // What a jump mounts for each row, against a ListView's item (its
    // KeyedSubtree, keep-alives, IndexedSemantics and RepaintBoundary, then
    // the row's own widgets): mz_slivers' item wrappers (the reorderable
    // item, its keep-alives and its boundary box), the row's gestures and
    // the row, 3 render objects and the row's own layer; nothing made only
    // to be thrown away (a recognizer for a marker the row does not show),
    // and no theme read by a row that neither swipes nor shows a marker
    // (the tokens, derived from the Material theme when the app has no
    // MzTableTheme, were made again for every row twice). Before hx4 each row
    // also made and disposed a TapGestureRecognizer, and its shape and its
    // build depended on Theme.
    testWidgets('a jump mounts each row with no more than its widgets, '
        'boxes and layer', (tester) async {
      await pumpBigTable(
        tester,
        MzTable.builder(
          rowCount: rowCountBig,
          columns: bigTableColumns(),
          cacheExtent: 0,
        ),
      );
      final v = scrollOf(tester, Axis.vertical);
      final made = Allocations();
      await made.record(() async {
        v.jumpTo(v.maxScrollExtent / 2);
        await tester.pump();
      });
      final rows = made.created['MzTableRowElement'] ?? 0;
      final shapes = find.byType(MzTableRowShape).evaluate().toList();
      final themed = [
        for (final shape in shapes)
          if (RegExp(r'\b(Mz)?Theme\b|_InheritedTheme').hasMatch(
            shape
                    .toDiagnosticsNode()
                    .getProperties()
                    .where((p) => p.name == 'dependencies')
                    .firstOrNull
                    ?.toDescription() ??
                '',
          ))
            shape,
      ];
      await unmount(tester);
      expect(rows, greaterThanOrEqualTo(visibleRows - 2));
      final elements = made.of('Element');
      final renders = made.of('RenderObject');
      expect(total(elements), lessThanOrEqualTo(8 * rows), reason: '$elements');
      expect(total(renders), lessThanOrEqualTo(3 * rows), reason: '$renders');
      // Each row's layer and picture, the list's picture, and the sliver's rows
      // clip layer allocated when the pinned header first pins off offset 0.
      expect(
        total(made.of('Layer')),
        lessThanOrEqualTo(2 * rows + 2),
        reason: '${made.of('Layer')}',
      );
      expect(made.of('GestureRecognizer'), isEmpty);
      expect(
        made.disposed.keys.where((k) => k.contains('Recognizer')),
        isEmpty,
      );
      expect(themed, isEmpty, reason: '${themed.length} of ${shapes.length}');
    });

    // A table row's build is cheap: its text is read and laid out in the
    // row's layout. Paced by its build alone, a frame that settles a jump
    // took every row in; with mountBudgetIncludesLayout the pacer counts the
    // first layout and paint too. The drag is frame_gate's jump scene (1/200
    // of the table a frame for 8 frames, then settling); the pacer's clock
    // moves only as a row reads its text, 1 ms a row against the 3 ms settle
    // budget.
    for (final includesLayout in [false, true]) {
      testWidgets('a paced jump settles at most its budget of rows a frame '
          '(mountBudgetIncludesLayout $includesLayout)', (tester) async {
        var micros = 0;
        debugMzSliverMountClock = () => micros;
        await pumpBigTable(
          tester,
          MzTable.builder(
            rowCount: rowCountBig,
            columns: [
              MzColumn(
                id: 'slow',
                width: const MzColumnWidth.fixed(120),
                text: (r) {
                  micros += 1000;
                  return '$r';
                },
              ),
              ...bigTableColumns(),
            ],
            performance: MzTablePerformance(
              pacing: MzMountPacing(mountBudgetIncludesLayout: includesLayout),
            ),
          ),
        );
        final v = scrollOf(tester, Axis.vertical);
        final counters = debugMzSliverCounters = MzSliverCounters();
        addTearDown(() => debugMzSliverCounters = null);
        final perFrame = <int>[];
        final drag = v.drag(DragStartDetails(), () {});
        for (var f = 0; f < 24; f++) {
          if (f < 8) {
            final d = -v.maxScrollExtent / 200;
            drag.update(
              DragUpdateDetails(
                globalPosition: Offset.zero,
                delta: Offset(0, d),
                primaryDelta: d,
              ),
            );
          } else if (f == 8) {
            drag.end(DragEndDetails(primaryVelocity: 0));
          }
          counters.rowsMounted = 0;
          await tester.pump(const Duration(milliseconds: 16));
          perFrame.add(counters.rowsMounted);
        }
        debugMzSliverCounters = null;
        await unmount(tester);
        final settled = perFrame.fold(0, (a, b) => a + b);
        expect(settled, greaterThanOrEqualTo(visibleRows), reason: '$perFrame');
        if (includesLayout) {
          expect(perFrame.every((n) => n <= 3), isTrue, reason: '$perFrame');
        } else {
          expect(perFrame.any((n) => n > 3), isTrue, reason: '$perFrame');
        }
      });
    }
  });

  group('mz table paint perf', () {
    // Timed: the leak tracker (flutter_test_config.dart) would add its own
    // cost to every frame.
    LeakTesting.settings = LeakTesting.settings.withIgnoredAll();
    testWidgets('fixed-height text table', (tester) async {
      final result = await _run(tester, autoRowHeight: false);
      print('BENCH fixed-height $result');
      expect(tester.takeException(), isNull);
      expect(result['elements'], lessThanOrEqualTo(579));
      expect(result['elements_after_scroll'], lessThanOrEqualTo(743));
    });

    testWidgets('auto-height text table', (tester) async {
      final result = await _run(tester, autoRowHeight: true);
      print('BENCH auto-height $result');
      expect(tester.takeException(), isNull);
      expect(result['elements'], lessThanOrEqualTo(579));
      expect(result['elements_after_scroll'], lessThanOrEqualTo(615));
    });

    for (final hover in [false, true]) {
      testWidgets('pointer sweep over rows (hover paint: $hover)', (
        tester,
      ) async {
        await _sweep(tester, hover: hover);
      });
    }
  });

  group('mz table parent rebuild callbacks cost', () {
    // The same delegate and columns for every build, as an app's fields.
    final columns = bigTableColumns();

    Future<Probe> parentRebuild(
      WidgetTester tester,
      MzTable Function(MzTableDelegate delegate, VoidCallback update) build, {
      MzTableDelegate? delegate,
    }) async {
      final rows = delegate ?? CountingDelegate(bigRows, DelegateCalls());
      late StateSetter rebuild;
      await pumpBigTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return build(rows, () => setState(() {}));
          },
        ),
      );
      return measureFrame(tester, () async => rebuild(() {}), rows: tableRows);
    }

    testWidgets('grouping with a callback: a parent rebuild builds no row', (
      tester,
    ) async {
      final p = await parentRebuild(
        tester,
        delegate: _Grouped(),
        (rows, update) => MzTable(
          delegate: rows,
          columns: columns,
          grouping: MzTableGrouping(onExpansionChanged: (_) => update()),
        ),
      );
      await unmount(tester);
      expect(p.rowBuilds, lessThanOrEqualTo(1), reason: '$p');
    });

    final rowCases = <String, MzTable Function(MzTableDelegate, VoidCallback)>{
      'tree': (rows, update) => MzTable(
        delegate: rows,
        columns: columns,
        tree: MzTableTree(onExpansionChanged: (_) => update()),
      ),
      'columnReordering': (rows, update) => MzTable(
        delegate: rows,
        columns: columns,
        columnReordering: MzColumnReordering(onReorder: (_) => update()),
      ),
      'contextMenuBuilder': (rows, update) => MzTable(
        delegate: rows,
        columns: columns,
        contextMenuBuilder: (context, details) => const SizedBox(),
      ),
      'rowDetails': (rows, update) => MzTable(
        delegate: rows,
        columns: columns,
        rowDetails: MzRowDetails(
          builder: (context, index) => const SizedBox(),
          onExpansionChanged: (_) => update(),
        ),
      ),
    };
    for (final MapEntry(:key, :value) in rowCases.entries) {
      testWidgets('$key with a callback: a parent rebuild builds no row', (
        tester,
      ) async {
        final p = await parentRebuild(tester, value);
        await unmount(tester);
        expect(p.rowBuilds, lessThanOrEqualTo(1), reason: '$p');
      });
    }

    final headerCases =
        <String, MzTable Function(MzTableDelegate, VoidCallback)>{
          'sorting': (rows, update) => MzTable(
            delegate: rows,
            columns: columns,
            sorting: MzTableSorting(
              sortKeys: const [],
              onSort: (_) => update(),
            ),
          ),
          'filtering': (rows, update) => MzTable(
            delegate: rows,
            columns: columns,
            filtering: MzTableFiltering(onChanged: (_) => update()),
          ),
        };
    for (final MapEntry(:key, :value) in headerCases.entries) {
      testWidgets('$key with a callback: a parent rebuild keeps the header', (
        tester,
      ) async {
        final p = await parentRebuild(tester, value);
        final elements = tester.allElements.length;
        await unmount(tester);
        // The legacy bounds were a few dozen element builds and no paint.
        // Contract A5 (ruling A9-6): the table's build updates every row on
        // screen, the header and filter rows too, as `ListView.builder`
        // builds its visible children, so the builds are O(what is on
        // screen): no element builds twice. The paints stay the legacy's.
        // The bound is O(rows on screen) (ruling 6 on ix1): the mounted tree
        // holds only the rows on screen and the cache band, never the
        // delegate's other rows, so its element count grows with the view,
        // not with the rows.
        expect(p.rowBuilds, lessThanOrEqualTo(1), reason: '$p');
        expect(p.builds, lessThanOrEqualTo(elements), reason: '$p');
        expect(p.paints, lessThan(20), reason: '$p');
      });
    }
  });

  group('mz table parent rebuild cost', () {
    for (final v in _M4Variant.values) {
      testWidgets('parent rebuild: ${v.name}', (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => null,
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        final cols = bigTableColumns();
        final rows = _Rows();
        final kept = MzColumnResizing(onResize: (e) {});
        final key = GlobalKey<HostState>();
        await pumpApp(
          tester,
          Host(
            key: key,
            builder: (context, h) => switch (v) {
              _M4Variant.builderBare => MzTable.builder(
                rowCount: rowCountBig,
                columns: cols,
                itemExtent: rowH,
              ),
              _M4Variant.builderNewResizing => MzTable.builder(
                rowCount: rowCountBig,
                columns: cols,
                itemExtent: rowH,
                columnResizing: MzColumnResizing(onResize: (e) {}),
              ),
              _M4Variant.builderKeptResizing => MzTable.builder(
                rowCount: rowCountBig,
                columns: cols,
                itemExtent: rowH,
                columnResizing: kept,
              ),
              // A height function written in build: no news (the heights
              // change with the rows stamp, as MzSliver's do).
              _M4Variant.builderInlineExtents => MzTable.builder(
                rowCount: rowCountBig,
                columns: cols,
                itemExtentBuilder: (i) => rowH,
              ),
              // Editing settings with closures written in build.
              _M4Variant.builderInlineEditing => MzTable.builder(
                rowCount: rowCountBig,
                rowKey: (i) => i,
                indexOfRowKey: (key) => key as int,
                columns: cols,
                itemExtent: rowH,
                editing: MzTableEditing(
                  onEdit: (e) {},
                  editorFor: (column) => null,
                ),
                navigation: MzTableNavigation.cells(
                  canActivate: (cell) => true,
                ),
              ),
              // Merged cells with functions written in build: no news (the
              // spans are read again with the rows stamp, audit 7 fx2 item 9).
              _M4Variant.builderInlineMerges => MzTable.builder(
                rowCount: rowCountBig,
                columns: cols,
                itemExtent: rowH,
                mergedCells: MzMergedCells(
                  columnSpan: (row, column) => 1,
                  mergesDown: (row, column) => false,
                ),
                // The cursor marks hold the merges too.
                navigation: const MzTableNavigation.cells(),
              ),
              _M4Variant.delegateBare => MzTable(
                delegate: rows,
                columns: cols,
                itemExtent: rowH,
              ),
              _M4Variant.delegateNewStyle => MzTable(
                delegate: rows,
                columns: cols,
                itemExtent: rowH,
                style: MzTableStyle(row: (i) => null),
              ),
              _M4Variant.delegateNewEachBuild => MzTable(
                delegate: _NewRows(),
                columns: cols,
                itemExtent: rowH,
              ),
            },
          ),
          size: viewSize,
        );
        await tester.pump();
        // The painted cells the data rows hold (on screen and in the cache
        // extents): each may be read once more.
        final shownCells = [
          for (final element in find.byType(RawMzTableRow).evaluate())
            if (element.renderObject case final RenderMzTableRow row
                when row.role == MzTableRowRole.data)
              ...row.windowCells,
        ].length;
        Calls.reset();
        final p = await measureFrame(
          tester,
          () async => key.currentState!.update(),
          rows: tableRows,
        );
        final cost =
            'text=${Calls.text} builds=${p.builds} rowBuilds=${p.rowBuilds} '
            'layouts=${p.layouts} rowLayouts=${p.rowLayouts} '
            'paints=${p.paints} rowPaints=${p.rowPaints} '
            'top ${p.top(p.buildTypes, 5)} | layouts ${p.top(p.layoutTypes, 4)}';
        print('PARENT REBUILD ${v.name}: $cost (of $shownCells cells)');
        expect(Calls.text, lessThanOrEqualTo(shownCells), reason: cost);
        // Every variant costs the same (contract A5): the table's build
        // updates every row on screen, whose setters compare what they are
        // given (a new style closure, a new delegate, editing callbacks
        // written in build) and lay out and paint nothing; no row element
        // builds of its own (M9-11, gx3 ruling 3: an inline row style
        // builds no row).
        expect(p.rowBuilds, 0, reason: cost);
        expect(p.rowLayouts, 0, reason: cost);
        expect(p.rowPaints, 0, reason: cost);
        // No full list layout: mz_slivers keeps its index.
        expect(p.layoutTypes['RenderMzSliver'] ?? 0, lessThanOrEqualTo(1));
      });
    }
  });

  group('mz table performance', () {
    test('defaults', () {
      const performance = MzTablePerformance();
      expect(performance.columnCacheExtent, 200);
      expect(performance.pacing, isNull);
      // The engine's measured constant.
      expect(performance.textCacheSize, 4096);
      expect(performance, const MzTablePerformance.engine());
    });

    test('equal by value', () {
      expect(
        const MzTablePerformance(columnCacheExtent: 10),
        const MzTablePerformance(columnCacheExtent: 10),
      );
      expect(
        const MzTablePerformance(columnCacheExtent: 10).hashCode,
        const MzTablePerformance(columnCacheExtent: 10).hashCode,
      );
      expect(
        const MzTablePerformance(columnCacheExtent: 10),
        isNot(const MzTablePerformance(columnCacheExtent: 11)),
      );
      const pacing = MzMountPacing();
      expect(
        const MzTablePerformance(pacing: pacing),
        isNot(const MzTablePerformance()),
      );
      expect(
        const MzTablePerformance.engine(textCacheSize: 5),
        isNot(const MzTablePerformance.engine(textCacheSize: 6)),
      );
      expect(
        const MzTablePerformance.engine(textCacheSize: 5).hashCode,
        const MzTablePerformance.engine(textCacheSize: 5).hashCode,
      );
    });

    test('describes what differs from the defaults', () {
      expect(
        const MzTablePerformance().toString(),
        isNot(contains('columnCacheExtent')),
      );
      expect(
        const MzTablePerformance(columnCacheExtent: 5).toString(),
        contains('columnCacheExtent: 5.0'),
      );
    });

    // From test/legacy/core/mz_table_performance_test.dart.
    test('a negative column cache is refused', () {
      expect(
        () => MzTablePerformance(columnCacheExtent: -1.0 + 0),
        throwsAssertionError,
      );
    });
  });
}

String _text(int r) => 'r$r';
String? _tip(int r) => 'tip $r';
Object _keyOf(int r) => r;
int _indexOf(Object key) => key as int;
Widget _footerCell(BuildContext context, MzColumn column) => const Text('f');
Widget _menu(BuildContext context, MzTableContextMenuDetails details) =>
    const SizedBox();
void _noop(int index) {}
void _move(MzRowReorderEvent event) {}
void _resize(MzColumnResizeEvent event) {}
void _reorder(MzColumnReorderEvent event) {}
MzGestureResult _rowTap(MzRowTapDetails details) => .forwarded;
void _sort(MzSortChange change) {}
void _rows(MzRowSelectionChange change) {}
void _edit(MzCellEditEvent edit) {}
Widget _detail(BuildContext context, int index) => Text('detail $index');

List<MzColumnNode> cols({
  MzColumnWidth width = const MzColumnWidth.flex(),
  bool showMenu = true,
  String? Function(int)? tooltip,
  bool editable = false,
  MzColumnWidth? fit,
  bool cellBuilder = false,
}) => [
  for (var c = 0; c < columnCount; c++)
    MzColumn(
      id: 'c$c',
      title: 'Column $c',
      width: c == 0 && fit != null ? fit : width,
      tooltip: tooltip,
      text: cellBuilder && c == 2 ? null : _text,
      cellBuilder: cellBuilder && c == 2
          ? (context, cell) => Text('w${cell.row}')
          : null,
      type: editable && c == 1 ? MzColumnType.number(value: (r) => r) : null,
      actions: {
        MzColumnAction.resize,
        MzColumnAction.reorder,
        MzColumnAction.pin,
        MzColumnAction.hide,
        MzColumnAction.select,
        if (showMenu) MzColumnAction.menu,
      },
    ),
];

final List<MzColumnNode> _plain = cols();
final List<MzColumnNode> _wide = cols(width: const MzColumnWidth.fixed(200));
final List<MzColumnNode> _tooltips = cols(tooltip: _tip);
final List<MzColumnNode> _noMenu = cols(showMenu: false);
final List<MzColumnNode> _resizable = cols(
  width: const MzColumnWidth.resizable(120),
);
final List<MzColumnNode> _editors = cols(editable: true);
final List<MzColumnNode> _widgetCells = cols(cellBuilder: true);
final List<MzColumnNode> _fit = cols(fit: const MzColumnWidth.fit());

class _Variant {
  _Variant(this.name, this.build, {this.horizontal = false});
  final String name;
  final Widget Function() build;
  final bool horizontal;
}

// The sideways scroll of a horizontal variant: made for each test and
// disposed after it (the same object each build, as in an app).
ScrollController? _sideways;

const _rowSelection = MzTableSelection.rows(
  selected: MzSelectedRows.none,
  onChanged: _rows,
);
const _sorting = MzTableSorting(sortKeys: [], onSort: _sort);
const _revisioned = MzTableBuilderDelegate(
  rowCount: rowCount,
  rowKey: _keyOf,
  indexOfRowKey: _indexOf,
);

Widget table({
  List<MzColumnNode>? columns,
  MzTableDelegate? rows,
  MzColumnMenu? columnMenu,
  MzTableSelection? selection,
  MzTableSorting? sorting,
  MzColumnResizing? columnResizing,
  MzTableNavigation? navigation,
  MzTableEditing? editing,
  MzTableFiltering? filtering,
  MzTableContextMenuBuilder? contextMenuBuilder,
  MzRowSwiping? rowSwiping,
  MzRowReordering? rowReordering,
  MzColumnReordering? columnReordering,
  MzTableGrouping? grouping,
  int pinnedRowCount = 0,
  MzTableFooter? footer,
  MzPinBudget? budget,
  MzCellTooltips? tooltips,
  MzRowGestureCallback? onRowTap,
  MzRowDetails? rowDetails,
  bool header = true,
}) => MzTable(
  horizontalDetails: _sideways == null
      ? null
      : ScrollableDetails.horizontal(controller: _sideways),
  columns: columns ?? _plain,
  delegate: rows ?? data,
  columnMenu: columnMenu,
  selection: selection,
  sorting: sorting,
  columnResizing: columnResizing,
  navigation: navigation,
  editing: editing,
  filtering: filtering,
  contextMenuBuilder: contextMenuBuilder,
  rowSwiping: rowSwiping,
  rowReordering: rowReordering,
  columnReordering: columnReordering,
  grouping: grouping,
  pinning: MzTablePinning(leadingRowCount: pinnedRowCount, budget: budget),
  footer: footer,
  tooltips: tooltips,
  rowDetails: rowDetails,
  header: header ? const MzTableHeader() : null,
  gestures: onRowTap == null ? null : MzTableGestures(onRowTap: onRowTap),
);

final variants = <_Variant>[
  _Variant('barest', table),
  _Variant(
    'pre-2.0 defaults: full column menu, selection multiple',
    () => table(
      columnMenu: const MzColumnMenu(),
      selection: const MzTableSelection.rows(
        selected: MzSelectedRows.none,
        onChanged: _rows,
        cells: MzTableSelection.cells(),
      ),
    ),
  ),
  _Variant(
    'MzColumnMenu (no dialogs)',
    () => table(columnMenu: const MzColumnMenu()),
  ),
  _Variant(
    'MzColumnMenu, MzColumn.showMenu false',
    () => table(columnMenu: const MzColumnMenu(), columns: _noMenu),
  ),
  _Variant(
    'row/cell/column selection multiple',
    () => table(
      selection: const MzTableSelection.rows(
        selected: MzSelectedRows.none,
        onChanged: _rows,
        cells: MzTableSelection.cells(columns: true),
      ),
    ),
  ),
  // ---- Default-on features turned off ----
  _Variant('off: header null', () => table(header: false)),
  // ---- Column widths ----
  _Variant(
    'resizable widths (MzColumnWidth.resizable) + columnResizing',
    () => table(
      columns: _resizable,
      columnResizing: const MzColumnResizing(onResize: _resize),
    ),
  ),
  _Variant(
    'wide fixed widths (horizontal scroll)',
    () => table(columns: _wide),
    horizontal: true,
  ),
  // ---- Opt-in features turned on, not used ----
  _Variant('sortable columns + sorting', () => table(sorting: _sorting)),
  _Variant(
    'tooltip columns + tooltips',
    () => table(columns: _tooltips, tooltips: const MzCellTooltips()),
  ),
  _Variant('a widget (cellBuilder) column', () => table(columns: _widgetCells)),
  _Variant(
    'cell navigation + editing',
    () => table(
      navigation: const MzTableNavigation.cells(),
      editing: const MzTableEditing(onEdit: _edit),
    ),
  ),
  _Variant(
    'a widget (cellBuilder) column + editing',
    () => table(
      columns: _widgetCells,
      editing: const MzTableEditing(onEdit: _edit),
    ),
  ),
  _Variant(
    'range selection (cells multiple)',
    () => table(selection: const MzTableSelection.cells()),
  ),
  _Variant(
    'filter row',
    () => table(filtering: MzTableFiltering(onChanged: (_) {})),
  ),
  _Variant(
    'checkbox column (+ row selection multiple)',
    () => table(
      selection: const MzTableSelection.rows(
        selected: MzSelectedRows.none,
        onChanged: _rows,
        checkboxColumn: MzCheckboxColumn(),
      ),
    ),
  ),
  _Variant(
    'editor column (cursor)',
    () => table(
      columns: _editors,
      editing: const MzTableEditing(onEdit: _edit),
    ),
  ),
  _Variant('contextMenuBuilder', () => table(contextMenuBuilder: _menu)),
  _Variant(
    'rowSwiping',
    () => table(
      rowSwiping: const MzRowSwiping(
        end: [MzSwipeAction(label: 'Delete', onPressed: _noop)],
      ),
    ),
  ),
  _Variant(
    'rowReordering',
    () => table(rowReordering: const MzRowReordering(onReorder: _move)),
  ),
  _Variant(
    'columnReordering',
    () => table(
      columnReordering: const MzColumnReordering(
        behavior: MzColumnReorderBehavior.all,
        onReorder: _reorder,
      ),
    ),
  ),
  _Variant(
    'grouping, scrolled-past (no groups)',
    () => table(grouping: const MzTableGrouping()),
  ),
  _Variant('pinnedRowCount 1', () => table(pinnedRowCount: 1)),
  _Variant(
    'footer',
    () => table(footer: const MzTableFooter(cellBuilder: _footerCell)),
  ),
  _Variant(
    'scroll area budget',
    () =>
        table(budget: const MzPinBudget(maxLeading: MzPinExtent.fraction(0.5))),
  ),
  _Variant('auto-fit column', () => table(columns: _fit)),
  _Variant('onRowTap', () => table(onRowTap: _rowTap)),
  _Variant(
    'detail (none expanded)',
    () => table(rowDetails: const MzRowDetails(builder: _detail)),
  ),
  _Variant('rowRevision rows', () => table(rows: _revisioned)),
  _Variant(
    'typical: sort + resize, row selection',
    () => table(
      columns: _resizable,
      sorting: _sorting,
      columnResizing: const MzColumnResizing(onResize: _resize),
      selection: _rowSelection,
    ),
  ),
];

/// One summary of [variant]: counts after mount, per row, and the cost of
/// scrolling and hovering, each against its budget.
Future<String> summarize(WidgetTester tester, _Variant variant) async {
  await tester.pumpWidget(host(const SizedBox.expand()));
  final baseElements = elementsByType();
  final baseRenders = rendersByType();
  final baseFocus = focusNodes();
  final baseMouse = mouseRegions();
  await tester.pumpWidget(host(variant.build()));
  await settleFrames(tester);
  final elements = diff(elementsByType(), baseElements);
  final renders = diff(rendersByType(), baseRenders);
  final rows = find
      .byWidgetPredicate((w) => w is RawMzTableRow, skipOffstage: false)
      .evaluate()
      .length;
  final body = bodyRow();
  final rowElements = elementsByType(root: body);
  final rowRenders = rendersByType(root: body.findRenderObject());
  final focus = diff(focusNodes(), baseFocus);
  final mouse = diff(mouseRegions(), baseMouse);

  Future<FrameWork> run(Future<void> Function() action) async {
    final work = FrameWork();
    await work.record(() async {
      await action();
      await settleFrames(tester);
    });
    return work;
  }

  String brief(FrameWork w) =>
      'builds ${total(w.builds)} layouts ${total(w.layouts)} paints '
      '${total(w.paints)}';

  final position = verticalPosition(tester);
  final small = await run(() async {
    position.jumpTo(position.pixels + 5);
    await tester.pump();
  });
  final big = await run(() async {
    position.jumpTo(position.pixels + 10 * rowHeight);
    await tester.pump();
  });
  // The rows' sideways scroll (the table's own position, through the
  // app's controller), measured with the horizontal bar's thumb shown:
  // the first scroll fades it in (RawScrollbar's fade, as for any scroll;
  // the legacy variant's jump moved a header row's own position, which
  // its bar never heard), and while it fades in only the bar repaints,
  // no row.
  FrameWork? sideways;
  if (_sideways case final side?) {
    // A first scroll off the body's start; the fade-in and the measured
    // scroll come after it.
    await run(() async {
      side.jumpTo(side.offset + 5);
      await tester.pump();
    });
    final fadeIn = await run(() async {
      side.jumpTo(side.offset + 5);
      await tester.pump();
    });
    sideways = await run(() async {
      side.jumpTo(side.offset + 5);
      await tester.pump();
    });
    for (final row in ['RenderMzTableRow', 'RenderMzRowShape']) {
      expect(fadeIn.paints[row], sideways.paints[row], reason: row);
    }
  }
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: Offset(200, headerHeight + 200));
  await tester.pump();
  await settleFrames(tester);
  final hover = await run(() async {
    await gesture.moveTo(Offset(400, headerHeight + 200 + rowHeight));
    await tester.pump();
  });
  // Across the header: from one header cell to the next.
  await gesture.moveTo(Offset(60, headerHeight / 2));
  await tester.pump();
  await settleFrames(tester);
  final header = await run(() async {
    await gesture.moveTo(Offset(60 + 1300 / columnCount, headerHeight / 2));
    await tester.pump();
  });
  await gesture.removePointer();
  await tester.pump();

  final out = StringBuffer('---- ${variant.name} ----\n')
    ..writeln(
      '  tree: ${total(elements)} elements, ${total(renders)} render '
      'objects; $rows rows mounted',
    )
    ..writeln(
      '  per body row: ${total(rowElements)} elements, '
      '${total(rowRenders)} render objects',
    )
    ..writeln('  focus nodes: ${total(focus)} $focus')
    ..writeln('  mouse annotations: ${total(mouse)} $mouse')
    ..writeln('  scroll 5px: ${brief(small)}')
    ..writeln('  scroll 10 rows: ${brief(big)}')
    ..writeln('  hover row to row: ${brief(hover)}')
    ..writeln('  hover header cell to cell: ${brief(header)}');
  if (sideways != null) out.writeln('  horizontal 5px: ${brief(sideways)}');
  final measured = <String, int>{
    'elements': total(elements),
    'renders': total(renders),
    'rows': rows,
    'rowElements': total(rowElements),
    'rowRenders': total(rowRenders),
    'focus': total(focus),
    'mouse': total(mouse),
    for (final (name, work) in [
      ('scroll5', small),
      ('scroll10', big),
      ('hover', hover),
      ('header', header),
      if (sideways != null) ('sideways', sideways),
    ]) ...{
      '$name.builds': total(work.builds),
      '$name.layouts': total(work.layouts),
      '$name.paints': total(work.paints),
    },
  };
  if (Platform.environment.containsKey('UPDATE_COST_BUDGETS')) {
    print('BUDGET ${jsonEncode(variant.name)}: ${jsonEncode(measured)},');
  }
  await tester.pumpWidget(host(const SizedBox.expand()));
  final budget = featureBudgets[variant.name];
  expect(budget, isNotNull, reason: 'a budget for ${variant.name}');
  for (final MapEntry(:key, :value) in measured.entries) {
    expect(
      value,
      lessThanOrEqualTo(budget![key]!),
      reason: '${variant.name}: $key\n$out',
    );
  }
  return out.toString();
}

// --- Helpers from mz_table_paint_perf_test.dart ---
const _m2Rows = 2000;
const _columns = 100;
const _frames = 60;

typedef _Row = int;

String _note(_Row row) => row.isEven
    ? 'r$row short'
    : 'r$row a longer note that wraps over two or three lines';

final _tableColumns = <MzColumnNode>[
  for (var c = 0; c < _columns; c++)
    MzColumn(
      id: c,
      width: const MzColumnWidth.fixed(120),
      pin: c == 0 ? MzColumnPin.leading : MzColumnPin.none,
      text: c == 3 ? _note : (row) => 'r$row c$c',
      maxLines: c == 3 ? null : 1,
    ),
];

Future<Map<String, num>> _run(
  WidgetTester tester, {
  required bool autoRowHeight,
  MzTableThemeData? style,
}) async {
  tester.view
    ..physicalSize = const Size(1280, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final side = ScrollController();
  addTearDown(side.dispose);
  final watch = Stopwatch()..start();
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: MzTableTheme.merge(
          data: style ?? const MzTableThemeData(),
          child: MzTable.builder(
            rowCount: _m2Rows,
            rowKey: (r) => r,
            indexOfRowKey: (key) => key as int,
            columns: _tableColumns,
            horizontalDetails: ScrollableDetails.horizontal(controller: side),
            // Rows without an extent size to their content.
            itemExtent: autoRowHeight
                ? null
                : MzTableThemeData.defaultRowHeight,
          ),
        ),
      ),
    ),
  );
  final mountUs = watch.elapsedMicroseconds;
  final elements = tester.allElements.length;
  final vertical = tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .firstWhere((s) => s.axisDirection == AxisDirection.down)
      .position;
  watch
    ..reset()
    ..start();
  for (var f = 1; f <= _frames; f++) {
    vertical.jumpTo(f * 37.0);
    await tester.pump();
  }
  final verticalUs = watch.elapsedMicroseconds / _frames;
  final horizontal = side.position;
  watch
    ..reset()
    ..start();
  for (var f = 1; f <= _frames; f++) {
    horizontal.jumpTo(f * 53.0);
    await tester.pump();
  }
  final horizontalUs = watch.elapsedMicroseconds / _frames;
  return {
    'mount_us': mountUs,
    'elements': elements,
    'vertical_frame_us': verticalUs.round(),
    'horizontal_frame_us': horizontalUs.round(),
    'elements_after_scroll': tester.allElements.length,
  };
}

Future<void> _sweep(WidgetTester tester, {required bool hover}) async {
  await _run(
    tester,
    autoRowHeight: false,
    style: hover
        ? const MzTableThemeData(
            rowDecoration: WidgetStateProperty.fromMap({
              WidgetState.hovered: MzRowDecoration(color: Color(0x14000000)),
            }),
          )
        : null,
  );
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  addTearDown(gesture.removePointer);
  await gesture.addPointer(location: const Offset(400, 100));
  final watch = Stopwatch()..start();
  for (var f = 0; f < _frames; f++) {
    await gesture.moveTo(Offset(400, 100 + f * 9.0));
    await tester.pump();
  }
  print(
    'BENCH hover-sweep${hover ? '-painted' : ''} {frame_us: '
    '${(watch.elapsedMicroseconds / _frames).round()}}',
  );
  expect(tester.takeException(), isNull);
}

// --- Helpers from mz_table_parent_rebuild_callbacks_cost_test.dart ---
/// Every tenth row a group row of the nine after it.
class _Grouped extends MzTableDelegate {
  @override
  int get rowCount => 100000;

  @override
  final MzTableRowRuns rowRuns = MzTableRowRuns.build((add) {
    for (var g = 0; g < 10000; g++) {
      add(1, kind: const MzTableRowKind.group(level: 0));
      add(9);
    }
  });

  @override
  Object? rowKey(int index) => index;

  @override
  int? indexOfRowKey(Object key) => key is int ? key : null;

  @override
  MzTableGroup? groupAt(int index) => index % 10 == 0
      ? MzTableGroup(
          key: 'g$index',
          columnId: 'c0',
          value: index,
          depth: 0,
          count: 9,
          collapsed: false,
        )
      : null;
}

// --- Helpers from mz_table_parent_rebuild_cost_test.dart ---
class _Rows extends MzTableDelegate {
  @override
  int get rowCount => rowCountBig;
}

/// A delegate made in each build that says its rows changed, as
/// `SliverChildBuilderDelegate.shouldRebuild` does by default (gx4 N1).
class _NewRows extends MzTableDelegate {
  @override
  int get rowCount => rowCountBig;
}

enum _M4Variant {
  builderBare,
  builderNewResizing,
  builderKeptResizing,
  builderInlineExtents,
  builderInlineEditing,
  builderInlineMerges,
  delegateBare,
  delegateNewStyle,
  delegateNewEachBuild,
}
