// Consolidated tests for rendering/render_mz_table_row_test.dart.

import 'dart:ui' show Tristate;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/mz_cell_parent_data.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

import '../support/row_counters.dart';
import '../support/table_harness.dart';

// ---- core (render_mz_table_row_test.dart) ----
Future<ScrollController> _table(
  WidgetTester tester, {
  TextDirection direction = TextDirection.ltr,
  MzTablePerformance performance = const MzTablePerformance(),
  List<MzColumnNode>? columns,
  double? itemExtent,
  MzTableGestures? gestures,
}) async {
  final horizontal = ScrollController();
  addTearDown(horizontal.dispose);
  await pumpApp(
    tester,
    MzTable.builder(
      rowCount: 50,
      columns: columns ?? testColumns(more: 20),
      horizontalDetails: ScrollableDetails.horizontal(controller: horizontal),
      performance: performance,
      itemExtent: itemExtent,
      gestures: gestures,
    ),
    direction: direction,
  );
  return horizontal;
}

String _long(int i) => 'A long text that wraps';

// ---- cacheRows (render_mz_table_row_cache_rows_test.dart) ----
// The rows in the list's cache area (off screen) are built rows like the
// ones on screen, as `RenderSliverList` lays out its cache-extent
// children: they build their widget cells and read their painted cells
// as they build, in the first frame too, and the keyboard and a screen
// reader reach them.

final _built = <int, int>{};

List<MzColumnNode> _columns() => [
  for (var c = 0; c < 6; c++)
    MzColumn(
      id: c,
      width: const MzColumnWidth.fixed(100),
      text: (row) => 'r$row c$c',
    ),
  MzColumn(
    id: 'w',
    width: const MzColumnWidth.fixed(100),
    drivesHeight: false,
    cellBuilder: (context, cell) {
      _built[cell.row] = (_built[cell.row] ?? 0) + 1;
      return Text('w${cell.row}');
    },
  ),
];

Future<(ScrollController, ScrollController)> _pump(WidgetTester tester) async {
  _built.clear();
  final vertical = ScrollController();
  final horizontal = ScrollController();
  addTearDown(vertical.dispose);
  addTearDown(horizontal.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 330,
            child: MzTable.builder(
              rowCount: 200,
              columns: _columns(),
              itemExtent: 30,
              navigation: const MzTableNavigation.cells(),
              verticalDetails: ScrollableDetails.vertical(controller: vertical),
              horizontalDetails: ScrollableDetails.horizontal(
                controller: horizontal,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
  return (vertical, horizontal);
}

/// The data rows that show in the table's body (not only in its cache).
Set<int> _rowsOnScreen(WidgetTester tester) {
  final table = tester.getRect(find.byType(MzTable));
  return {
    for (final row in mountedDataRows())
      if ((row.localToGlobal(Offset.zero) & row.size).overlaps(table))
        row.index,
  };
}

// The same for data: a table build with new data reads the painted cells
// of every built row at once (contract A6), the cache rows too, so any
// way a cache row comes on screen, or anything that reaches it first (a
// key move, a screen reader), finds its new data.

/// The data generation the cells show, and the rows whose cells are read
/// while [_reads] records.
late ValueNotifier<int> _generation;
List<int>? _reads;

/// Pumps a frame in a guard's step.
late Future<void> Function() pumpFrames;

/// The table's height, which a test changes (a viewport resize).
late ValueNotifier<double> _height;

/// The table over the app's data, in columns the app keeps.
Future<(ScrollController, ScrollController)> _pumpData(
  WidgetTester tester,
) async {
  addTearDown((_height = ValueNotifier<double>(330)).dispose);
  final generation = _generation = ValueNotifier<int>(0);
  final vertical = ScrollController();
  final horizontal = ScrollController();
  addTearDown(generation.dispose);
  addTearDown(vertical.dispose);
  addTearDown(horizontal.dispose);
  final columns = [
    for (var c = 0; c < 6; c++)
      MzColumn(
        id: c,
        width: const MzColumnWidth.fixed(100),
        text: (row) {
          _reads?.add(row);
          return 'g${generation.value} r$row c$c';
        },
      ),
  ];
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: ValueListenableBuilder(
            valueListenable: _height,
            builder: (context, height, child) =>
                SizedBox(width: 400, height: height, child: child),
            child: ValueListenableBuilder(
              valueListenable: _generation,
              builder: (context, value, _) => MzTable.builder(
                rowCount: 200,
                dataVersion: value,
                columns: columns,
                itemExtent: 30,
                navigation: const MzTableNavigation.cells(),
                verticalDetails: ScrollableDetails.vertical(
                  controller: vertical,
                ),
                horizontalDetails: ScrollableDetails.horizontal(
                  controller: horizontal,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
  return (vertical, horizontal);
}

/// The rows of [rows] whose painted cells show another generation than
/// [generation].
Set<int> _stale(Iterable<RenderMzTableRow> rows, int generation) => {
  for (final row in rows)
    if (row.debugCellTexts.values.any((t) => !t.startsWith('g$generation ')))
      row.index,
};

/// A new generation, applied by the app; the cells read meanwhile.
Future<List<int>> _newData(WidgetTester tester) async {
  _reads = [];
  _generation.value++;
  await tester.pump();
  final read = _reads!;
  _reads = null;
  return read;
}

void dataTests() {
  // M11-2: every way a cache row comes on screen shows the app's data.
  for (final (how, show) in <(String, Future<void> Function(ScrollController))>[
    ('the table grows taller', (_) async => _height.value = 600),
    (
      'a jump by one row',
      (vertical) async => vertical.jumpTo(vertical.position.pixels + 30),
    ),
    (
      'a jump of a screen and back',
      (vertical) async {
        final at = vertical.position.pixels;
        vertical.jumpTo(at + 330);
        await pumpFrames();
        vertical.jumpTo(at);
      },
    ),
    (
      'a drag by one row',
      (vertical) async {
        vertical.position.drag(DragStartDetails(), () {})
          ..update(
            DragUpdateDetails(
              globalPosition: Offset.zero,
              delta: const Offset(0, -30),
              primaryDelta: -30,
            ),
          )
          ..end(DragEndDetails(primaryVelocity: 0));
      },
    ),
  ]) {
    testWidgets(
      'a cache row that got new data shows it when $how (M11-2)',
      semanticsEnabled: false,
      (tester) async {
        pumpFrames = () => tester.pump();
        final (vertical, _) = await _pumpData(tester);
        vertical.jumpTo(600);
        for (var i = 0; i < 3; i++) {
          await tester.pump();
        }
        await _newData(tester);
        expect(_stale(mountedDataRows(), 1), isEmpty);
        await show(vertical);
        // In the very frame the held rows show (final audit L-3): no frame
        // of old data, then still after more frames.
        await tester.pump();
        expect(
          _stale(dataRowsOnScreen(tester), 1),
          isEmpty,
          reason: 'the frame a held row shows draws the app data',
        );
        for (var i = 0; i < 2; i++) {
          await tester.pump();
        }
        expect(_stale(dataRowsOnScreen(tester), 1), isEmpty);
      },
    );
  }

  testWidgets(
    'new data is read for every built row, once; a row that comes in '
    'reads as it mounts',
    semanticsEnabled: false,
    (tester) async {
      final (vertical, _) = await _pumpData(tester);
      vertical.jumpTo(600);
      for (var i = 0; i < 3; i++) {
        await tester.pump();
      }
      final shown = _rowsOnScreen(tester);
      final first = shown.reduce((a, b) => a < b ? a : b);
      final mounted = {for (final row in mountedDataRows()) row.index};
      final cache = mounted.difference(shown);
      expect(cache.where((r) => r < first), isNotEmpty);
      expect(cache.where((r) => r > first + shown.length), isNotEmpty);

      final read = await _newData(tester);
      expect(read.toSet(), mounted, reason: 'every built row reads');
      expect(read.length, mounted.length * 6, reason: 'each cell once');
      expect(_stale(mountedDataRows(), 1), isEmpty);

      // A scroll reads only the rows that mount, as they mount.
      final before = {for (final row in mountedDataRows()) row.index};
      _reads = [];
      vertical.jumpTo(vertical.position.pixels + 60);
      await tester.pump();
      final mountedNow = {for (final row in mountedDataRows()) row.index}
          .difference(before);
      expect(_reads!.toSet(), mountedNow);
      expect(_reads!.length, mountedNow.length * 6);
      _reads = null;
      expect(_stale(dataRowsOnScreen(tester), 1), isEmpty);
    },
  );

  testWidgets(
    'an insert above moves the keyed rows: every built row reads at its '
    'new index',
    semanticsEnabled: false,
    (tester) async {
      final ids = ValueNotifier([for (var i = 0; i < 200; i++) i]);
      addTearDown(ids.dispose);
      final columns = [
        for (var c = 0; c < 6; c++)
          MzColumn(
            id: c,
            width: const MzColumnWidth.fixed(100),
            text: (row) {
              _reads?.add(row);
              return 'id${ids.value[row]} c$c';
            },
          ),
      ];
      final vertical = ScrollController();
      addTearDown(vertical.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 330,
                child: ValueListenableBuilder(
                  valueListenable: ids,
                  builder: (context, list, _) => MzTable.builder(
                    rowCount: list.length,
                    rowKey: (i) => list[i],
                    indexOfRowKey: (key) => list.indexOf(key as int),
                    columns: columns,
                    itemExtent: 30,
                    verticalDetails: ScrollableDetails.vertical(
                      controller: vertical,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      vertical.jumpTo(600);
      for (var i = 0; i < 3; i++) {
        await tester.pump();
      }
      _reads = [];
      ids.value = [-1, ...ids.value];
      await tester.pump();
      final read = _reads!;
      _reads = null;
      // The list keeps its offset, so every built row is a record further
      // up: each reads at its new index, once.
      final mounted = {for (final row in mountedDataRows()) row.index};
      expect(read.toSet(), mounted);
      expect(read.length, mounted.length * 6);
      bool current(RenderMzTableRow row) =>
          row.debugCellTexts[0] == 'id${ids.value[row.index]} c0';
      expect(mountedDataRows().every(current), isTrue);
      vertical.jumpTo(vertical.position.pixels + 60);
      await tester.pump();
      expect(dataRowsOnScreen(tester).every(current), isTrue);
    },
  );

  testWidgets(
    'new data builds the widget cells of every built row, the cache rows '
    'too, as SliverMultiBoxAdaptorElement builds its cache-area children '
    '(audit 11, C11-1)',
    semanticsEnabled: false,
    (tester) async {
      _built.clear();
      final generation = ValueNotifier(0);
      addTearDown(generation.dispose);
      final columns = [
        MzColumn(
          id: 'w',
          width: const MzColumnWidth.fixed(100),
          drivesHeight: false,
          cellBuilder: (context, cell) {
            _built[cell.row] = (_built[cell.row] ?? 0) + 1;
            return Text('g${generation.value} w${cell.row}');
          },
        ),
        MzColumn(
          id: 0,
          width: const MzColumnWidth.fixed(100),
          text: (row) => 'g${generation.value} r$row c0',
        ),
      ];
      final vertical = ScrollController();
      addTearDown(vertical.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 330,
                child: ValueListenableBuilder(
                  valueListenable: generation,
                  builder: (context, value, _) => MzTable.builder(
                    rowCount: 200,
                    dataVersion: value,
                    columns: columns,
                    itemExtent: 30,
                    verticalDetails: ScrollableDetails.vertical(
                      controller: vertical,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      vertical.jumpTo(600);
      for (var i = 0; i < 3; i++) {
        await tester.pump();
      }
      final shown = _rowsOnScreen(tester);
      final last = shown.reduce((a, b) => a > b ? a : b);
      expect(find.text('g0 w${last + 2}', skipOffstage: false), findsOne);
      _built.clear();
      generation.value++;
      await tester.pump();
      // Every row on screen and the cache row below built once.
      expect(_built.keys.toSet(), containsAll(shown));
      expect(_built[last + 2], 1);
      expect(_built.values.every((n) => n == 1), isTrue);
      expect(find.text('g1 w${last + 2}', skipOffstage: false), findsOne);
      _built.clear();
      vertical.jumpTo(vertical.position.pixels + 60);
      await tester.pump();
      for (final row in _rowsOnScreen(tester)) {
        expect(find.text('g1 w$row'), findsOne);
      }
    },
  );

  for (final reader in [false, true]) {
    testWidgets(
      'a field the user types in, in a cache row, reports into its own '
      'record after the rows move (screen reader: $reader; audit 11, '
      'C11-1)',
      semanticsEnabled: reader,
      (tester) async {
        final ids = ValueNotifier([for (var i = 0; i < 100; i++) i]);
        addTearDown(ids.dispose);
        final vertical = ScrollController();
        addTearDown(vertical.dispose);
        final log = <String>[];
        final columns = [
          MzColumn(
            id: 'name',
            width: const MzColumnWidth.fixed(100),
            text: (row) => 'id${ids.value[row]}',
          ),
          MzColumn(
            id: 'note',
            width: const MzColumnWidth.fixed(200),
            drivesHeight: false,
            cellBuilder: (context, cell) {
              final row = cell.row;
              return TextField(
                key: ValueKey('note ${ids.value[row]}'),
                onChanged: (v) => log.add('id${ids.value[row]}: $v'),
              );
            },
          ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 330,
                  child: ValueListenableBuilder(
                    valueListenable: ids,
                    builder: (context, list, _) => MzTable.builder(
                      rowCount: list.length,
                      rowKey: (i) => list[i],
                      indexOfRowKey: (key) => list.indexOf(key as int),
                      columns: columns,
                      itemExtent: 40,
                      verticalDetails: ScrollableDetails.vertical(
                        controller: vertical,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('note 5')));
        await tester.pump();
        tester.testTextInput.enterText('a');
        await tester.pump();
        // Record 5 goes into the cache area above the top edge, focused.
        vertical.jumpTo(40.0 * 10);
        await tester.pump();
        await tester.pump();
        // A live update inserts two records at the top.
        ids.value = [-2, -1, ...ids.value];
        await tester.pump();
        await tester.pump();
        tester.testTextInput.enterText('ab');
        await tester.pump();
        expect(log, ['id5: a', 'id5: ab']);
      },
    );
  }

  testWidgets(
    'a key move onto a cache row shows its new data',
    semanticsEnabled: false,
    (tester) async {
      await _pumpData(tester);
      final shown = _rowsOnScreen(tester);
      final last = shown.reduce((a, b) => a > b ? a : b);
      // Row 0's first cell.
      final top = dataRowsOnScreen(tester).firstWhere((row) => row.index == 0);
      await tester.tapAt(top.localToGlobal(const Offset(50, 15)));
      await tester.pump();
      await _newData(tester);
      expect(_stale(mountedDataRows(), 1), isEmpty);
      for (var i = 0; i < last + 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      final rows = dataRowsOnScreen(tester);
      expect(rows.map((row) => row.index), contains(last + 2));
      expect(_stale(rows, 1), isEmpty);
    },
  );
}

// The frame a held row comes on screen, for the ways the guards above do
// not take (the final audit's first-frame probe, folded in as L-3): a box
// above an MzSliverTable shrinks (the sliver moves up with no scroll), and
// new data in the same frame as a scroll.
void firstFrameTests() {
  for (final sliver in [true, false]) {
    final how = sliver ? 'a box above shrinks' : 'data and scroll in one frame';
    testWidgets(
      'a held row shows new data in the frame it shows: $how',
      semanticsEnabled: false,
      (tester) async {
        final generation = ValueNotifier<int>(0);
        final above = ValueNotifier<double>(200);
        final vertical = ScrollController();
        addTearDown(generation.dispose);
        addTearDown(above.dispose);
        addTearDown(vertical.dispose);
        final columns = [
          for (var c = 0; c < 3; c++)
            MzColumn(
              id: c,
              width: const MzColumnWidth.fixed(100),
              text: (row) => 'g${generation.value} r$row c$c',
            ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 330,
                  child: ValueListenableBuilder(
                    valueListenable: generation,
                    builder: (context, g, _) => sliver
                        ? CustomScrollView(
                            controller: vertical,
                            slivers: [
                              SliverToBoxAdapter(
                                child: ValueListenableBuilder(
                                  valueListenable: above,
                                  builder: (context, a, _) =>
                                      SizedBox(height: a),
                                ),
                              ),
                              MzSliverTable.builder(
                                rowCount: 200,
                                dataVersion: g,
                                columns: columns,
                                itemExtent: 30,
                              ),
                            ],
                          )
                        : MzTable.builder(
                            rowCount: 200,
                            dataVersion: g,
                            columns: columns,
                            itemExtent: 30,
                            verticalDetails: ScrollableDetails.vertical(
                              controller: vertical,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        );
        for (var i = 0; i < 3; i++) {
          await tester.pump();
        }
        if (sliver) {
          generation.value++;
          await tester.pump();
          expect(_stale(dataRowsOnScreen(tester), 1), isEmpty);
          above.value = 140;
        } else {
          vertical.jumpTo(600);
          for (var i = 0; i < 3; i++) {
            await tester.pump();
          }
          generation.value++;
          vertical.jumpTo(vertical.position.pixels + 30);
        }
        await tester.pump();
        expect(
          _stale(dataRowsOnScreen(tester), 1),
          isEmpty,
          reason: 'the frame a held row shows draws the app data',
        );
      },
    );
  }
}

class _NotingPainter extends CustomPainter {
  const _NotingPainter(this.onPaint);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_NotingPainter oldDelegate) => false;
}

void main() {
  group('core', () {
    testWidgets('a row lays out the columns of its window only', (
      tester,
    ) async {
      await _table(
        tester,
        performance: const MzTablePerformance(columnCacheExtent: 0),
      );
      final row = rowsOf(tester, role: MzTableRowRole.data).first;
      // 800 wide: the pinned id (80), the name (200), then 150-wide columns.
      expect(row.debugWindow, ['id', 'name', 'c0', 'c1', 'c2', 'c3']);
    });

    testWidgets('the cache extent keeps more columns laid out', (tester) async {
      await _table(tester);
      final row = rowsOf(tester, role: MzTableRowRole.data).first;
      expect(row.debugWindow, ['id', 'name', 'c0', 'c1', 'c2', 'c3', 'c4']);
    });

    testWidgets('a short sideways scroll only paints', (tester) async {
      final horizontal = await _table(tester);
      final counters = RowCounters(tableRows);
      await counters.record(() async {
        horizontal.jumpTo(20);
        await tester.pump();
      });
      expect(counters.layouts, 0);
      expect(counters.paintCount, greaterThan(0));
    });

    testWidgets('a long sideways scroll lays the rows out once', (
      tester,
    ) async {
      final horizontal = await _table(tester);
      final rows = find.byType(RawMzTableRow).evaluate().length;
      final counters = RowCounters(tableRows);
      await counters.record(() async {
        horizontal.jumpTo(1500);
        await tester.pump();
      });
      expect(counters.layouts, lessThanOrEqualTo(rows + 1));
      final row = rowsOf(tester, role: MzTableRowRole.data).first;
      expect(row.debugWindow, isNot(contains('c0')));
      expect(row.debugWindow.first, 'id');
    });

    testWidgets('rows grow with a column that drives the height', (
      tester,
    ) async {
      await _table(
        tester,
        columns: const [
          MzColumn(
            id: 'long',
            width: MzColumnWidth.fixed(60),
            maxLines: null,
            text: _long,
          ),
        ],
      );
      final row = rowsOf(tester, role: MzTableRowRole.data).first;
      expect(row.size.height, greaterThan(48));
    });

    testWidgets('itemExtent fixes the height', (tester) async {
      await _table(tester, itemExtent: 30);
      final row = rowsOf(tester, role: MzTableRowRole.data).first;
      expect(row.size.height, 30);
    });

    testWidgets('right to left: the pinned column is at the right', (
      tester,
    ) async {
      // The column a tap reports: the table's one column-under-the-pointer
      // (the plan's), on the row's own position.
      final taps = <Object?>[];
      await _table(
        tester,
        direction: TextDirection.rtl,
        gestures: MzTableGestures(
          onCellTap: (d) {
            taps.add(d.column);
            return .forwarded;
          },
        ),
      );
      final row = rowsOf(tester, role: MzTableRowRole.data).first;
      await tester.tapAt(row.localToGlobal(const Offset(760, 10)));
      await tester.pump(kDoubleTapTimeout);
      await tester.tapAt(row.localToGlobal(const Offset(700, 10)));
      await tester.pump(kDoubleTapTimeout);
      expect(taps, ['id', 'name']);
    });

    testWidgets('showOnScreen scrolls a body cell into view', (tester) async {
      final horizontal = await _table(tester);
      // Column c10 starts at 80 + 200 + 10 * 150 = 1780 from the left.
      rowsOf(
        tester,
        role: MzTableRowRole.data,
      ).first.showOnScreen(rect: const Rect.fromLTWH(1780, 0, 150, 48));
      await tester.pump();
      expect(horizontal.offset, greaterThan(0));
      final shown = rowsOf(tester, role: MzTableRowRole.data).first;
      expect(shown.debugWindow, contains('c10'));
    });

    group('minimized strips (R17.1)', () {
      const fill = Color(0xff00ff00);
      const line = Color(0xff0000ff);
      final reads = <Object>[];

      MzColumn column(
        String id, {
        double width = 100,
        MzColumnPin pin = MzColumnPin.none,
        bool minimized = false,
      }) => MzColumn(
        id: id,
        title: 'Column $id',
        width: MzColumnWidth.fixed(width),
        pin: pin,
        minimized: minimized,
        text: (i) {
          reads.add(id);
          return '$id$i';
        },
      );

      Future<ScrollController> pump(
        WidgetTester tester,
        List<MzColumnNode> columns, {
        TextDirection direction = TextDirection.ltr,
        double width = 800,
      }) async {
        reads.clear();
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await pumpApp(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: 300,
              child: MzTableTheme(
                data: const MzTableThemeData(
                  dataRowHeight: 40,
                  headerTheme: MzTableRowThemeData(height: 40),
                  border: MzTableBorder(column: BorderSide(color: line)),
                  pinTheme: MzTablePinThemeData(minimizedFill: fill),
                ),
                child: MzTable.builder(
                  rowCount: 10,
                  columns: columns,
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: horizontal,
                  ),
                ),
              ),
            ),
          ),
          direction: direction,
        );
        return horizontal;
      }

      /// The fill rects [row] paints, row-local.
      List<Rect> fills(RenderMzTableRow row) {
        final canvas = TestRecordingCanvas();
        row.paint(TestRecordingPaintingContext(canvas), Offset.zero);
        return [
          for (final call in canvas.invocations)
            if (call.invocation.memberName == #drawRect &&
                (call.invocation.positionalArguments[1] as Paint).color == fill)
              call.invocation.positionalArguments[0] as Rect,
        ];
      }

      // Legacy test/legacy/pinning/mz_minimized_strips_cascade_test
      // "minimize: shrinks the column ...": the label on its side is the
      // overlay sliver's (stopped for the lead, see st1c.md), and a tap on
      // it restores the column at stage 6 (column hiding).
      testWidgets('a minimized column is a strip its cells paint nothing in', (
        tester,
      ) async {
        await pump(tester, [column('a'), column('b', width: 150)]);
        expect(reads, contains('b'));
        await pump(tester, [
          column('a'),
          column('b', width: 150, minimized: true),
        ]);
        final plan = MzSliverTable.planOf(
          tester.element(find.byType(RawMzTableRow).first),
        );
        expect(plan.solve(800).widthById['b'], 44);
        // Its cells read and paint nothing.
        expect(reads, isNot(contains('b')));
        expect(columnTexts(tester, 'b'), everyElement(isNull));
        // Each row fills the strip, leaving its column line showing at the
        // strip's end.
        for (final row in rowsOf(tester)) {
          expect(fills(row), [Rect.fromLTWH(100, 0, 43, row.size.height)]);
        }
      });

      testWidgets("a minimized column's header shows the expand marker", (
        tester,
      ) async {
        await pump(tester, [column('a'), column('b', minimized: true)]);
        final header = rowsOf(tester, role: MzTableRowRole.header).single;
        expect(header.debugCellTexts, {'a': 'Column a'});
        final marker = find.descendant(
          of: find.byType(RawMzTableRow).first,
          matching: find.byType(Center),
        );
        expect(marker, findsWidgets);
        expect(tester.getCenter(marker.first), const Offset(100 + 43 / 2, 20));
      });

      testWidgets('no fill leaves the rows showing through', (tester) async {
        reads.clear();
        await pumpApp(
          tester,
          MzTable.builder(
            rowCount: 3,
            columns: [column('a'), column('b', minimized: true)],
          ),
        );
        expect(reads, isNot(contains('b')));
        for (final row in rowsOf(tester)) {
          expect(fills(row), isEmpty);
        }
      });

      // Legacy test/legacy/pinning/mz_minimized_strips_taps_test: a body
      // strip scrolled partly under a pinned column, or under a
      // scrolled-past one stuck at the body's edge, shows only where the
      // body shows it. Its taps (the pinned column's, the strip's restore)
      // are stage 2's and stage 6's.
      for (final scrolledPast in [false, true]) {
        for (final rtl in [false, true]) {
          testWidgets('a strip partly under a '
              '${scrolledPast ? 'stuck scrolled-past' : 'pinned'} column shows '
              'only where the body shows it (${rtl ? 'rtl' : 'ltr'})', (
            tester,
          ) async {
            final horizontal = await pump(
              tester,
              [
                if (scrolledPast) ...[
                  column('a'),
                  column('p', pin: MzColumnPin.leadingWhenScrolledPast),
                ] else ...[
                  column('p', pin: MzColumnPin.leading),
                  column('a'),
                ],
                column('b', minimized: true),
                column('c'),
                column('d'),
                column('e'),
              ],
              width: 300,
              direction: rtl ? TextDirection.rtl : TextDirection.ltr,
            );
            // b's 44 px strip spans 80..124 from the start edge; p covers
            // 0..100 of it.
            horizontal.jumpTo(120);
            await tester.pump();
            double x(double logical) => rtl ? 300 - logical : logical;
            final row = rowsOf(tester, role: MzTableRowRole.data)[3];
            final strip = fills(row).single;
            expect(
              rtl ? strip.right : strip.left,
              moreOrLessEquals(x(100)),
              reason: 'the strip starts where the body shows it',
            );
            expect(rtl ? strip.left : strip.right, moreOrLessEquals(x(123)));
          });
        }
      }
    });
  });
  group('cacheRows', () {
    for (final direction in TextDirection.values) {
      testWidgets(
        'the first column that comes near the view leaves the cells that show '
        'as they are ($direction)',
        semanticsEnabled: false,
        (tester) async {
          final painted = <Object>[];
          final horizontal = ScrollController();
          addTearDown(horizontal.dispose);
          await tester.pumpWidget(
            MaterialApp(
              home: Directionality(
                textDirection: direction,
                child: MzTable.builder(
                  rowCount: 20,
                  itemExtent: 30,
                  columns: [
                    for (var c = 0; c < 20; c++)
                      MzColumn(
                        id: c,
                        width: const MzColumnWidth.fixed(100),
                        cellStyle: const MzCellStyle(
                          alignment: AlignmentDirectional.centerStart,
                        ),
                        cellBuilder: (_, _) => CustomPaint(
                          painter: _NotingPainter(() => painted.add(c)),
                          child: Text('w$c'),
                        ),
                      ),
                  ],
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: horizontal,
                  ),
                ),
              ),
            ),
          );
          expect(painted.toSet(), {0, 1, 2, 3, 4, 5, 6, 7});
          expect(find.text('w10', skipOffstage: false), findsNothing);
          painted.clear();
          horizontal.jumpTo(50);
          await tester.pump();
          expect(find.text('w10', skipOffstage: false), findsWidgets);
          expect(painted.toSet(), {8}, reason: 'the column that came on');
        },
      );
    }

    testWidgets('a widget column entering sideways builds in every built '
        'row, the cache rows too', (tester) async {
      final (vertical, horizontal) = await _pump(tester);
      expect(_built, isEmpty, reason: 'the widget column is out of view');
      horizontal.jumpTo(horizontal.position.maxScrollExtent);
      await tester.pump();
      final shown = _rowsOnScreen(tester);
      final mounted = {for (final row in mountedDataRows()) row.index};
      expect(mounted.difference(shown), isNotEmpty);
      expect(_built.keys.toSet(), mounted);
      final next = shown.reduce((a, b) => a > b ? a : b) + 1;
      expect(find.text('w$next', skipOffstage: false), findsOne);
      _built.clear();
      vertical.jumpTo(vertical.position.pixels + 30);
      await tester.pump();
      // The cache row that came on screen built nothing again.
      expect(_built[next], isNull);
      expect(find.text('w$next'), findsOneWidget);
    });

    testWidgets('a key move onto a cache row shows its widget cell', (
      tester,
    ) async {
      final (_, horizontal) = await _pump(tester);
      horizontal.jumpTo(horizontal.position.maxScrollExtent);
      await tester.pump();
      final shown = _rowsOnScreen(tester);
      final last = shown.reduce((a, b) => a > b ? a : b);
      await tester.tap(find.text('w${shown.first}'));
      await tester.pump();
      for (var i = 0; i < last + 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      expect(find.text('w${last + 2}'), findsOneWidget);
    });

    testWidgets('a screen reader reads the widget cell of a row that scrolled '
        'on', (tester) async {
      final semantics = tester.ensureSemantics();
      final (vertical, horizontal) = await _pump(tester);
      horizontal.jumpTo(horizontal.position.maxScrollExtent);
      await tester.pump();
      final next = _rowsOnScreen(tester).reduce((a, b) => a > b ? a : b) + 1;
      vertical.jumpTo(vertical.position.pixels + 60);
      await tester.pump();
      expect(find.bySemanticsLabel('w$next'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets(
      'the first frame builds the cache rows too, widget cells included',
      semanticsEnabled: false,
      (tester) async {
        _built.clear();
        final vertical = ScrollController();
        addTearDown(vertical.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 330,
                  child: MzTable.builder(
                    rowCount: 200,
                    columns: [_columns().last],
                    itemExtent: 30,
                    verticalDetails: ScrollableDetails.vertical(
                      controller: vertical,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final shown = _rowsOnScreen(tester);
        final mounted = {for (final row in mountedDataRows()) row.index};
        final last = shown.reduce((a, b) => a > b ? a : b);
        expect(mounted, contains(last + 2), reason: 'a cache row below');
        expect(_built.keys.toSet(), mounted);
        expect(find.text('w${last + 2}', skipOffstage: false), findsOne);
      },
    );

    testWidgets(
      "Tab from a widget cell's own focus in the last row on screen reaches "
      'the next row',
      semanticsEnabled: false,
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Column(
                children: [
                  SizedBox(
                    width: 400,
                    height: 300,
                    child: MzTable.builder(
                      rowCount: 200,
                      itemExtent: 30,
                      columns: [
                        MzColumn(
                          id: 'f',
                          title: 'F',
                          width: const MzColumnWidth.fixed(150),
                          cellBuilder: (context, cell) => Focus(
                            debugLabel: 'cell ${cell.row}',
                            child: Text('f${cell.row}'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Focus(debugLabel: 'after', child: Text('after')),
                ],
              ),
            ),
          ),
        );
        final last = _rowsOnScreen(tester).reduce((a, b) => a > b ? a : b);
        Focus.of(tester.element(find.text('f$last'))).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'cell ${last + 1}',
        );
      },
    );

    dataTests();
    firstFrameTests();

    testWidgets(
      'ownRect clamps oversized decorationInset and pre-layout queries are '
      'safe',
      (tester) async {
        await pumpApp(
          tester,
          SizedBox(
            width: 80,
            height: 120,
            child: MzTableTheme(
              data: const MzTableThemeData(dataRowHeight: 10),
              child: MzTable(
                delegate: MzTableBuilderDelegate(
                  rowCount: 2,
                  rowKey: (i) => i,
                  rowKindAt: (i) => i == 0
                      ? const MzTableRowKind.group(level: 0)
                      : MzTableRowKind.row,
                  groupRowOf: (i) => i == 1 ? 0 : null,
                  groupAt: (i) => i == 0
                      ? const MzTableGroup(
                          key: 'g',
                          columnId: 'a',
                          value: 'G',
                          depth: 0,
                          collapsed: false,
                          count: 1,
                        )
                      : null,
                ),
                grouping: MzTableGrouping(
                  pinned: false,
                  decoration: (_) =>
                      const MzGroupDecoration(rowInset: EdgeInsets.all(20)),
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(20),
                    text: (_) => 'a',
                  ),
                ],
              ),
            ),
          ),
        );
        final row = renderRow(tester, dataRow(1));
        final rect = row.ownRect(Offset.zero);
        expect(rect.width, greaterThanOrEqualTo(0));
        expect(rect.height, greaterThanOrEqualTo(0));
        expect(row.toDiagnosticsNode().toStringDeep(), contains('role'));

        final rowElement = tester.element(dataRow(1));
        final rawWidget = rowElement.widget as RawMzTableRow;
        final scope = MzTableScope.of(rowElement);
        final unlaid = RenderMzTableRow(rawWidget, scope, TextDirection.ltr);
        addTearDown(unlaid.dispose);
        expect(unlaid.markLeaves, isNull);
        expect(unlaid.keepsPointerAt(Offset.zero), isFalse);

        final lead = [12.0].single;
        final d1 = MzRowDisclosure(column: 'a', lead: lead, expanded: true);
        final d2 = MzRowDisclosure(column: 'a', lead: lead, expanded: true);
        expect(d1, d2);
        expect(d1.hashCode, d2.hashCode);
        expect(row.extent, isNull);
        expect(row.autoHeight, isFalse);
        expect(row.bandTops, isNull);
        expect(const _PlainCellText().spanOf(const MzColumn(id: 'a')), 1);
        // Layout an un-managed row with a child box exercises the byId map.
        final childBox = RenderConstrainedBox(
          additionalConstraints: const BoxConstraints.tightFor(
            width: 20,
            height: 10,
          ),
        );
        addTearDown(() {
          unlaid.remove(childBox);
          childBox.dispose();
        });
        unlaid.insert(childBox);
        (childBox.parentData! as MzCellParentData).columnId = 'a';
        unlaid.layout(const BoxConstraints.tightFor(width: 80));
        expect(unlaid.hasSize, isTrue);
        expect(unlaid.getOffsetToReveal(unlaid, 0).offset, 0);
        // mzDataRowWhere descending from outside RenderMzTableNode.
        final tableRender = tester.renderObject(find.byType(MzTable));
        expect(mzDataRowWhere(tableRender, (r) => r.index == 1), same(row));
      },
    );

    testWidgets(
      'cellRectOf on rising spanned header and group row with only checkbox '
      'column work cleanly',
      (tester) async {
        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 200,
            child: MzTableTheme(
              data: const MzTableThemeData(
                headerCellTheme: MzTableHeaderCellThemeData(
                  bandLayout: MzBandLayout.spanned,
                ),
              ),
              child: MzTable(
                delegate: MzTableBuilderDelegate(
                  rowCount: 2,
                  rowKey: (i) => i,
                  rowKindAt: (i) => i == 0
                      ? const MzTableRowKind.group(level: 0)
                      : MzTableRowKind.row,
                  groupAt: (i) => i == 0
                      ? const MzTableGroup(
                          key: 'g',
                          columnId: 'x',
                          value: 'Only',
                          depth: 0,
                          collapsed: false,
                          count: 1,
                        )
                      : null,
                ),
                grouping: const MzTableGrouping(pinned: false),
                selection: MzTableSelection.rows(
                  selected: MzSelectedRows.none,
                  checkboxColumn: const MzCheckboxColumn(),
                  onChanged: (_) {},
                ),
                columns: [
                  MzColumnGroup(
                    id: 'G',
                    label: 'G',
                    children: [
                      MzColumn(
                        id: 'x',
                        width: const MzColumnWidth.fixed(100),
                        aggregate: MzAggregate.count,
                        text: (i) => '$i',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
        final header = rowsOf(tester, role: MzTableRowRole.header).single;
        final checkId = header.plan.leaves.first.id;
        expect(header.cellRectOf(checkId), isNotNull);
        expect(rowsOf(tester, role: MzTableRowRole.group), hasLength(1));
      },
    );

    testWidgets(
      'semantics spoken update, row enabled toggle, focused rowTextStyle '
      'relayout, and checkbox-only row focus fallback',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          var spokenLabel = 'first spoken';
          var enabledRow = true;
          late StateSetter rebuild;
          final ctrl = MzTableController();
          addTearDown(ctrl.dispose);
          // Keep the same column list across rebuilds so _laidOut cells update
          // in place (exercising spoken & enabled semantics updates).
          final cols = [
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(140),
              text: (i) => 'r$i',
              semanticsText: (_, _) => spokenLabel,
            ),
          ];
          await pumpApp(
            tester,
            StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTableTheme(
                  data: const MzTableThemeData(
                    rowTextStyle: WidgetStatePropertyAll(
                      TextStyle(fontSize: 15),
                    ),
                  ),
                  child: MzTable.builder(
                    controller: ctrl,
                    autofocus: true,
                    rowCount: 2,
                    rowKey: (i) => i,
                    navigation: const MzTableNavigation.rows(),
                    style: MzTableStyle(
                      row: (i) =>
                          i == 0 ? MzRowStyle(enabled: enabledRow) : null,
                    ),
                    columns: cols,
                  ),
                );
              },
            ),
          );
          // Focus row 1 so _rowFocused flips with rowTextStyle set.
          ctrl.cursor.value = const MzCellPosition(
            row: 1,
            rowKey: 1,
            column: 'a',
          );
          await tester.pump();
          // Change spoken text & enabled flag -> lines 680, 683, 726.
          rebuild(() {
            spokenLabel = 'second spoken';
            enabledRow = false;
          });
          await tester.pump();
          expect(tester.takeException(), isNull);

          // Grouped table with checkbox-only visible column hits _labelRunOf
          // orElse fallback (line 1766).
          await pumpApp(
            tester,
            MzTable(
              delegate: MzTableBuilderDelegate(
                rowCount: 2,
                rowKey: (i) => i,
                rowKindAt: (i) => i == 0
                    ? const MzTableRowKind.group(level: 0)
                    : MzTableRowKind.row,
                groupAt: (i) => i == 0
                    ? const MzTableGroup(
                        key: 'g0',
                        columnId: 'hidden',
                        value: 'G0',
                        depth: 0,
                        count: 1,
                        collapsed: false,
                      )
                    : null,
              ),
              grouping: const MzTableGrouping(pinned: false),
              navigation: const MzTableNavigation.rows(),
              selection: MzTableSelection.rows(
                selected: MzSelectedRows.none,
                checkboxColumn: const MzCheckboxColumn(),
                onChanged: (_) {},
              ),
              columns: const [MzColumn(id: 'hidden', hidden: true)],
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);

          // Swapping scope.hover notifier rebinds listeners (lines 471, 522),
          // and auto-height placeholder row exercises _drives placeholder
          // branch (line 1810).
          final h1 = ValueNotifier<MzTableVicinity?>(null);
          final h2 = ValueNotifier<MzTableVicinity?>(
            const MzTableVicinity(row: 0, column: 'a'),
          );
          final cache = MzTextCache();
          final off = ViewportOffset.zero();
          addTearDown(() {
            h1.dispose();
            h2.dispose();
            cache.dispose();
            off.dispose();
          });
          final plan = MzColumnPlan(const [
            MzColumn(id: 'a', width: MzColumnWidth.fixed(100)),
          ]);
          var hover = h1;
          late StateSetter swapHover;
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: StatefulBuilder(
                builder: (context, setState) {
                  swapHover = setState;
                  return MzTableScope(
                    plan: plan,
                    columns: plan.columns,
                    theme: const MzTableThemeData(),
                    textCache: cache,
                    textStyle: const TextStyle(fontSize: 14),
                    textScaler: TextScaler.noScaling,
                    horizontal: (body: off, leading: null, trailing: null),
                    style: null,
                    hover: hover,
                    columnCacheExtent: 0,
                    child: Semantics(
                      role: SemanticsRole.table,
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 200,
                            height: 40,
                            child: RawMzTableRow(
                              role: MzTableRowRole.data,
                              extent: 40,
                            ),
                          ),
                          SizedBox(
                            width: 200,
                            child: RawMzTableRow(
                              index: 1,
                              role: MzTableRowRole.placeholder,
                              autoHeight: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          );
          swapHover(() => hover = h2);
          await tester.pump();
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'wide >24-column relayout uses keptMap, clearing cell text releases '
      'paragraph, variable-height aligned widget cell lays out, and row-select '
      'tap focuses without navigation',
      (tester) async {
        // 1. >24 visible columns relayout + painted text clearing to empty.
        var cellText = 'initial';
        late StateSetter rebuild;
        final manyCols = [
          for (var i = 0; i < 26; i++)
            MzColumn(
              id: 'c$i',
              width: const MzColumnWidth.fixed(30),
              text: (r) => i == 0 ? cellText : 'v$r',
            ),
        ];
        await pumpApp(
          tester,
          SizedBox(
            width: 900,
            height: 160,
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTable.builder(
                  rowCount: 2,
                  rowKey: (i) => i,
                  itemExtent: 36,
                  columns: manyCols,
                );
              },
            ),
          ),
        );
        // Trigger a second layout on the 26-column row while clearing cell 0.
        rebuild(() => cellText = '');
        await tester.pump();
        expect(tester.takeException(), isNull);

        // 2. Variable-height row with an aligned widget cell (loose height)
        // + row-selection-only tap without navigation (focuses table node).
        final focusNode = FocusNode(debugLabel: 'row-select-only');
        addTearDown(focusNode.dispose);
        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              rowCount: 2,
              rowKey: (i) => i,
              focusNode: focusNode,
              selection: MzTableSelection.rows(
                selected: MzSelectedRows.none,
                onChanged: (_) {},
              ),
              columns: [
                MzColumn(
                  id: 'w',
                  width: const MzColumnWidth.fixed(180),
                  cellStyle: const MzCellStyle(
                    alignment: AlignmentDirectional.centerEnd,
                  ),
                  cellBuilder: (_, cell) => Text('row ${cell.row}'),
                ),
              ],
            ),
          ),
        );
        await tester.tap(find.text('row 0'));
        await tester.pump();
        expect(focusNode.hasFocus, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'RenderMzTableRow.rowStyle guards index against delegate.rowCount',
      (tester) async {
        final items = ['a', 'b', 'c'];
        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              rowCount: items.length,
              rowKey: (i) => i,
              style: MzTableStyle(
                row: (index) => MzRowStyle(
                  decoration: WidgetStatePropertyAll(
                    MzRowDecoration(
                      color: items[index] == 'a'
                          ? const Color(0x11000000)
                          : null,
                    ),
                  ),
                ),
              ),
              columns: [
                MzColumn(
                  id: 'name',
                  width: const MzColumnWidth.fixed(160),
                  text: (i) => items[i],
                ),
              ],
            ),
          ),
        );
        final row2 = renderRow(tester, dataRow(2));
        expect(row2.rowStyle, isNotNull);
        // Simulate backing list shrinking before row render object detaches.
        items.removeLast();
        // Rebuild with smaller rowCount and check stale index >= rowCount
        // returns null.
        await pumpApp(
          tester,
          SizedBox(
            width: 300,
            height: 200,
            child: MzTable.builder(
              rowCount: items.length,
              rowKey: (i) => i,
              style: MzTableStyle(
                row: (index) => MzRowStyle(
                  decoration: WidgetStatePropertyAll(
                    MzRowDecoration(
                      color: items[index] == 'a'
                          ? const Color(0x11000000)
                          : null,
                    ),
                  ),
                ),
              ),
              columns: [
                MzColumn(
                  id: 'name',
                  width: const MzColumnWidth.fixed(160),
                  text: (i) => items[i],
                ),
              ],
            ),
          ),
        );
        final scope = MzTableScope.of(
          tester.element(find.byType(RawMzTableRow).first),
        );
        final stale = RenderMzTableRow(
          const RawMzTableRow(role: MzTableRowRole.data, index: 2),
          scope,
          TextDirection.ltr,
        );
        addTearDown(stale.dispose);
        expect(stale.rowStyle, isNull);
        expect(tester.takeException(), isNull);

        // Standalone scope (table: null) covers resolvedTreeIndent theme/default
        // fallbacks and disclosure-derived treeInfoAt.
        final standaloneTheme = scope.theme.copyWith(
          toggleTheme: const MzTableToggleThemeData(indent: 20),
        );
        final standaloneScope = MzTableScope(
          plan: scope.plan,
          columns: scope.columns,
          theme: standaloneTheme,
          textCache: scope.textCache,
          textStyle: scope.textStyle,
          textScaler: scope.textScaler,
          horizontal: scope.horizontal,
          style: null,
          columnCacheExtent: 0,
          treeGuides: const MzTreeGuides.solid(),
          child: const SizedBox.shrink(),
        );
        final standalone = RenderMzTableRow(
          const RawMzTableRow(
            role: MzTableRowRole.data,
            index: 1,
            disclosure: MzRowDisclosure(
              column: 'name',
              lead: 40,
              expanded: true,
            ),
          ),
          standaloneScope,
          TextDirection.ltr,
        );
        addTearDown(standalone.dispose);
        expect(standalone.resolvedTreeIndent, 20);
        expect(standalone.treeInfoAt(0), isNull);
        final derived = standalone.treeInfoAt(1)!;
        expect(derived.depth, 2);
        expect(derived.hasChildren, isTrue);
        expect(derived.expanded, isTrue);

        // Fallback to kMzTreeIndent when guides, table, and theme omit indent.
        final bareScope = MzTableScope(
          plan: scope.plan,
          columns: scope.columns,
          theme: const MzTableThemeData(),
          textCache: scope.textCache,
          textStyle: scope.textStyle,
          textScaler: scope.textScaler,
          horizontal: scope.horizontal,
          style: null,
          columnCacheExtent: 0,
          child: const SizedBox.shrink(),
        );
        final bare = RenderMzTableRow(
          const RawMzTableRow(role: MzTableRowRole.data),
          bareScope,
          TextDirection.ltr,
        );
        addTearDown(bare.dispose);
        expect(bare.resolvedTreeIndent, kMzTreeIndent);
        expect(bare.treeInfoAt(0), isNull);
      },
    );

    testWidgets(
      'readCells updates widget cells (cellBuilder) for noteOf, tooltip, '
      'enabledOf, cellFormat, and columnStyle on reused columns',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          const noteColor = Color(0xFFCC3300);
          const bg1 = Color(0xFF112233);
          const bg2 = Color(0xFF445566);
          const editBorder = Color(0xFF00AA55);
          const text1 = Color(0xFF111111);
          const text2 = Color(0xFF222222);
          const hlColor = Color(0xFF9900CC);

          String? note = 'Initial note';
          String? tip = 'Initial tip';
          var enabled = true;
          var colHighlighted = false;
          TextStyle? observedTextStyle;

          MzCellStyle makeCellStyle({
            required Color bg,
            required EdgeInsets padding,
            required Alignment alignment,
            required Color baseTextColor,
          }) => MzCellStyle(
            background: WidgetStatePropertyAll(bg),
            padding: padding,
            alignment: alignment,
            textStyle: WidgetStateMapper<TextStyle>({
              MzTableState.columnHighlighted: const TextStyle(color: hlColor),
              WidgetState.any: TextStyle(color: baseTextColor),
            }),
          );

          var cellStyle = makeCellStyle(
            bg: bg1,
            padding: const EdgeInsets.all(4),
            alignment: Alignment.centerLeft,
            baseTextColor: text1,
          );

          // Reused column list & table style instances (same identity across
          // rebuilds, exercising RenderMzTableRow.readCells directly).
          final reusedColumns = [
            MzColumn(
              id: 'w',
              width: const MzColumnWidth.fixed(160),
              noteOf: (r) => r == 0 ? note : null,
              tooltip: (r) => r == 0 ? tip : null,
              enabledOf: (r) => r != 0 || enabled,
              cellFormat: (r) => r == 0 ? cellStyle : null,
              editor: (_, _, _) => const SizedBox.shrink(),
              cellBuilder: (context, cell) {
                if (cell.row == 0) {
                  observedTextStyle = DefaultTextStyle.of(context).style;
                }
                return SizedBox(
                  width: 40,
                  height: 20,
                  child: Text('cell ${cell.row}'),
                );
              },
            ),
          ];
          var tableStyle = MzTableStyle(
            column: (id) =>
                id == 'w' ? MzColumnStyle(highlighted: colHighlighted) : null,
          );
          late StateSetter rebuild;

          await pumpApp(
            tester,
            StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTableTheme(
                  data: const MzTableThemeData(
                    dataRowHeight: 48,
                    cellTheme: MzTableCellThemeData(
                      noteMarkerColor: noteColor,
                      editableCellStyle: MzCellStyle(
                        border: WidgetStatePropertyAll(
                          Border.fromBorderSide(
                            BorderSide(color: editBorder, width: 2),
                          ),
                        ),
                      ),
                    ),
                  ),
                  child: MzTable.builder(
                    rowCount: 2,
                    rowKey: (i) => i,
                    itemExtent: 48,
                    columns: reusedColumns,
                    style: tableStyle,
                    tooltips: const MzCellTooltips(),
                    editing: MzTableEditing(onEdit: (_) {}),
                  ),
                );
              },
            ),
          );

          RenderMzTableRow row0() => renderRow(tester, dataRow(0));
          SemanticsNode cellSem0() {
            final r = row0().debugSemantics!;
            late SemanticsNode found;
            r.visitChildren((c) {
              found = c;
              return false;
            });
            return found;
          }

          // Initial state: note marker, tooltip/note semantics, enabled editable
          // chrome, bg1, padding(4), centerLeft, base text1 color.
          expect(row0(), paints..path(color: noteColor));
          expect(row0(), paints..rect(color: bg1));
          expect(
            row0().isEditableCell(row0().windowCells.single),
            isTrue,
          );
          expect(cellSem0().hint, contains('Initial note'));
          expect(cellSem0().hint, contains('Initial tip'));
          expect(observedTextStyle?.color, text1);
          final child0 = row0().windowCells.single.child!;
          expect(
            (child0.parentData! as MzCellParentData).offset,
            const Offset(4, 4),
          );
          final leftBefore = tester.getTopLeft(find.text('cell 0')).dx;

          // Rebuild with SAME reusedColumns and SAME tableStyle instance:
          // update note, tooltip, enabled -> false, cellFormat (bg2,
          // padding 10, centerRight, text2), and columnStyle.highlighted.
          rebuild(() {
            note = 'Updated note';
            tip = 'Updated tip';
            enabled = false;
            colHighlighted = true;
            cellStyle = makeCellStyle(
              bg: bg2,
              padding: const EdgeInsets.all(10),
              alignment: Alignment.centerRight,
              baseTextColor: text2,
            );
          });
          await tester.pump();

          expect(row0(), paints..path(color: noteColor));
          expect(
            row0(),
            paints
              ..rect() // column highlight behind cell background
              ..rect(color: bg2),
          );
          expect(
            row0().isEditableCell(row0().windowCells.single),
            isFalse,
          );
          expect(cellSem0().hint, contains('Updated note'));
          expect(cellSem0().hint, contains('Updated tip'));
          expect(cellSem0().hint, isNot(contains('Initial note')));
          expect(observedTextStyle?.color, hlColor);
          expect(
            (row0().windowCells.single.child!.parentData! as MzCellParentData)
                .offset,
            const Offset(10, 10),
          );
          expect(
            tester.getTopLeft(find.text('cell 0')).dx,
            greaterThan(leftBefore),
          );

          // Removing note (null and empty string) clears cell.note cleanly.
          rebuild(() {
            note = null;
            tip = null;
          });
          await tester.pump();
          expect(row0().windowCells.single.note, isNull);
          expect(row0(), isNot(paints..path(color: noteColor)));
          expect(cellSem0().hint, isNot(contains('Updated note')));
          expect(cellSem0().hint, isNot(contains('Updated tip')));

          // Re-adding a note then clearing via empty string also clears
          // cell.note even after a full layout (covering _showText).
          rebuild(() => note = 'Temp note');
          await tester.pump();
          expect(row0().windowCells.single.note, 'Temp note');
          rebuild(() {
            note = '';
            // New MzTableStyle identity toggling columnHighlighted -> false
            // exercises _updateStyle() DefaultTextStyle refresh.
            colHighlighted = false;
            tableStyle = MzTableStyle(
              column: (id) =>
                  id == 'w' ? MzColumnStyle(highlighted: colHighlighted) : null,
            );
          });
          await tester.pump();
          expect(row0().windowCells.single.note, isNull);
          expect(row0(), isNot(paints..path(color: noteColor)));
          expect(observedTextStyle?.color, text2);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'R7-4: silent focus handoff on row delete and rowKey swap updates '
      'rowTextStyle, cellBuilder MzCellStyle.textStyle, and semantics',
      (tester) async {
        const restRowColor = Color(0xff111827);
        const focusRowColor = Color(0xff1d4ed8);
        const restCellColor = Color(0xff374151);
        const focusCellColor = Color(0xffbe185d);
        final controller = MzTableController();
        addTearDown(controller.dispose);
        final semantics = tester.ensureSemantics();
        try {
          // Part 1: with rowTextStyle (painted + cellBuilder) AND cellBuilder
          // state-dependent MzCellStyle.textStyle.
          var keys = ['r0', 'r1', 'r2'];
          late StateSetter rebuild;
          await pumpApp(
            tester,
            StatefulBuilder(
              builder: (_, setState) {
                rebuild = setState;
                return MzTableTheme(
                  data: const MzTableThemeData(
                    rowTextStyle: WidgetStateProperty.fromMap({
                      WidgetState.focused: TextStyle(color: focusRowColor),
                      WidgetState.any: TextStyle(color: restRowColor),
                    }),
                  ),
                  child: MzTable.builder(
                    rowCount: keys.length,
                    rowKey: (i) => keys[i],
                    controller: controller,
                    navigation: const MzTableNavigation.rows(),
                    columns: [
                      MzColumn(
                        id: 'p',
                        title: 'P',
                        width: const MzColumnWidth.fixed(100),
                        text: (i) => 'P${keys[i]}',
                      ),
                      MzColumn(
                        id: 'w',
                        title: 'W',
                        width: const MzColumnWidth.fixed(100),
                        cellBuilder: (_, v) => Text('W${v.rowKey}'),
                      ),
                      MzColumn(
                        id: 'c',
                        title: 'C',
                        width: const MzColumnWidth.fixed(100),
                        cellStyle: const MzCellStyle(
                          textStyle: WidgetStateProperty.fromMap({
                            WidgetState.focused: TextStyle(
                              color: focusCellColor,
                            ),
                            WidgetState.any: TextStyle(color: restCellColor),
                          }),
                        ),
                        cellBuilder: (_, v) => Text('C${v.rowKey}'),
                      ),
                    ],
                  ),
                );
              },
            ),
          );

          // Tap row 0 and move keyboard focus down to row 2 ('r2').
          await tester.tap(find.text('Wr0'));
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();

          expect(renderRow(tester, dataRow(2)).debugRowFocused, isTrue);
          expect(renderRow(tester, dataRow(1)).debugRowFocused, isFalse);
          expect(
            renderRow(tester, dataRow(1)).debugTextStyles['p']?.color,
            restRowColor,
          );
          expect(
            DefaultTextStyle.of(tester.element(find.text('Wr1'))).style.color,
            restRowColor,
          );
          expect(
            DefaultTextStyle.of(tester.element(find.text('Cr1'))).style.color,
            restCellColor,
          );
          expect(
            renderRow(
              tester,
              dataRow(1),
            ).debugSemantics!.flagsCollection.isFocused,
            isNot(Tristate.isTrue),
          );

          // Delete focused row 2: handsFocusOn hands focus silently to row 1.
          rebuild(() => keys = ['r0', 'r1']);
          await tester.pump();

          final row1 = renderRow(tester, dataRow(1));
          expect(row1.debugRowFocused, isTrue);
          expect(row1.debugTextStyles['p']?.color, focusRowColor);
          expect(row1.windowCells.first.textStyle?.color, focusRowColor);
          expect(
            DefaultTextStyle.of(tester.element(find.text('Wr1'))).style.color,
            focusRowColor,
          );
          expect(
            DefaultTextStyle.of(tester.element(find.text('Cr1'))).style.color,
            focusCellColor,
          );
          expect(
            row1.debugSemantics!.flagsCollection.isFocused,
            Tristate.isTrue,
          );

          // Part 2: without rowTextStyle, only MzCellStyle.textStyle on painted
          // + cellBuilder columns; plus sibling rowKey swap (f & _fSig != 0).
          final controller2 = MzTableController();
          addTearDown(controller2.dispose);
          var keys2 = ['a0', 'a1', 'a2'];
          late StateSetter rebuild2;
          const focusCellStyle = MzCellStyle(
            textStyle: WidgetStateProperty.fromMap({
              WidgetState.focused: TextStyle(color: focusCellColor),
              WidgetState.any: TextStyle(color: restCellColor),
            }),
          );
          await pumpApp(
            tester,
            StatefulBuilder(
              builder: (_, setState) {
                rebuild2 = setState;
                return MzTable.builder(
                  rowCount: keys2.length,
                  rowKey: (i) => keys2[i],
                  controller: controller2,
                  navigation: const MzTableNavigation.rows(),
                  columns: [
                    MzColumn(
                      id: 'p',
                      title: 'P',
                      width: const MzColumnWidth.fixed(100),
                      cellStyle: focusCellStyle,
                      text: (i) => 'P${keys2[i]}',
                    ),
                    MzColumn(
                      id: 'c',
                      title: 'C',
                      width: const MzColumnWidth.fixed(100),
                      cellStyle: focusCellStyle,
                      cellBuilder: (_, v) => Text('C${v.rowKey}'),
                    ),
                  ],
                );
              },
            ),
          );

          await tester.tap(find.text('Ca0'));
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(renderRow(tester, dataRow(2)).debugRowFocused, isTrue);

          // Delete row 2: focus hands silently to row 1 via _updateCursorMarks.
          rebuild2(() => keys2 = ['a0', 'a1']);
          await tester.pump();
          final row1NoRowStyle = renderRow(tester, dataRow(1));
          expect(row1NoRowStyle.debugRowFocused, isTrue);
          expect(
            row1NoRowStyle.windowCells.first.textStyle?.color,
            focusCellColor,
          );
          expect(
            DefaultTextStyle.of(tester.element(find.text('Ca1'))).style.color,
            focusCellColor,
          );
          expect(
            row1NoRowStyle.debugSemantics!.flagsCollection.isFocused,
            Tristate.isTrue,
          );

          // Swap row keys with same rowCount (same cursorMarks, f & _fSig):
          // row 0 gets 'a1' (focused) and row 1 gets 'a0' (unfocused).
          rebuild2(() => keys2 = ['a1', 'a0']);
          await tester.pump();
          expect(renderRow(tester, dataRow(0)).debugRowFocused, isTrue);
          expect(
            renderRow(tester, dataRow(0)).windowCells.first.textStyle?.color,
            focusCellColor,
          );
          expect(
            DefaultTextStyle.of(tester.element(find.text('Ca1'))).style.color,
            focusCellColor,
          );
          expect(
            renderRow(
              tester,
              dataRow(0),
            ).debugSemantics!.flagsCollection.isFocused,
            Tristate.isTrue,
          );
          expect(renderRow(tester, dataRow(1)).debugRowFocused, isFalse);
          expect(
            renderRow(tester, dataRow(1)).windowCells.first.textStyle?.color,
            restCellColor,
          );
          expect(
            DefaultTextStyle.of(tester.element(find.text('Ca0'))).style.color,
            restCellColor,
          );
          expect(
            renderRow(
              tester,
              dataRow(1),
            ).debugSemantics!.flagsCollection.isFocused,
            isNot(Tristate.isTrue),
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'R7-5: hover updates rowTextStyle and cellBuilder MzCellStyle.textStyle, '
      'recovers cleanly after layout-during-hover + exit, and keeps 0 builds '
      'and 0 layouts without hover text styles',
      (tester) async {
        const restRowColor = Color(0xff111827);
        const hoverRowColor = Color(0xff2563eb);
        const restCellColor = Color(0xff374151);
        const hoverCellColor = Color(0xffdc2626);

        // Part 1: hover-dependent rowTextStyle (color-only) + cellBuilder
        // MzCellStyle.textStyle + layout during hover + exit.
        await pumpApp(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 440,
              height: 240,
              child: MzTableTheme(
                data: const MzTableThemeData(
                  headerTheme: MzTableRowThemeData(height: 40),
                  dataRowHeight: 40,
                  rowTextStyle: WidgetStateProperty.fromMap({
                    WidgetState.hovered: TextStyle(color: hoverRowColor),
                    WidgetState.any: TextStyle(color: restRowColor),
                  }),
                ),
                child: MzTable.builder(
                  rowCount: 3,
                  rowKey: (i) => 'r$i',
                  columns: [
                    MzColumn(
                      id: 'p',
                      title: 'P',
                      width: const MzColumnWidth.fixed(100),
                      text: (i) => 'P$i',
                    ),
                    MzColumn(
                      id: 'w',
                      title: 'W',
                      width: const MzColumnWidth.fixed(100),
                      cellBuilder: (_, v) => Text('W${v.row}'),
                    ),
                    MzColumn(
                      id: 'c',
                      title: 'C',
                      width: const MzColumnWidth.fixed(100),
                      cellStyle: const MzCellStyle(
                        textStyle: WidgetStateProperty.fromMap({
                          WidgetState.hovered: TextStyle(color: hoverCellColor),
                          WidgetState.any: TextStyle(color: restCellColor),
                        }),
                      ),
                      cellBuilder: (_, v) => Text('C${v.row}'),
                    ),
                    MzColumn(
                      id: 'pc',
                      title: 'PC',
                      width: const MzColumnWidth.fixed(100),
                      cellStyle: const MzCellStyle(
                        textStyle: WidgetStateProperty.fromMap({
                          WidgetState.hovered: TextStyle(color: hoverCellColor),
                          WidgetState.any: TextStyle(color: restCellColor),
                        }),
                      ),
                      text: (i) => 'PC$i',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final row0 = renderRow(tester, dataRow(0));
        expect(row0.baseTextStyle.color, restRowColor);
        expect(row0.windowCells[0].textStyle?.color, restRowColor);
        expect(
          DefaultTextStyle.of(tester.element(find.text('W0'))).style.color,
          restRowColor,
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('C0'))).style.color,
          restCellColor,
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(500, 500));
        await tester.pump();

        // Hover row 0, column 'c' (x=250, y=60): color-only rowTextStyle
        // updates painted + cellBuilder WITHOUT laying out the row!
        final c = RowCounters(tableRows);
        await c.record(() async {
          await mouse.moveTo(const Offset(250, 60));
          await tester.pump();
        });
        expect(c.layouts, 0);
        expect(row0.baseTextStyle.color, hoverRowColor);
        expect(row0.windowCells[0].textStyle?.color, hoverRowColor);
        expect(row0.debugTextStyles['p']?.color, hoverRowColor);
        expect(
          DefaultTextStyle.of(tester.element(find.text('W0'))).style.color,
          hoverRowColor,
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('C0'))).style.color,
          hoverCellColor,
        );
        expect(row0.debugTextStyles['pc']?.color, restCellColor);

        // Move horizontally to col 'pc' (x=350, y=60): 'c' reverts to
        // restCellColor, 'pc' turns hoverCellColor.
        await mouse.moveTo(const Offset(350, 60));
        await tester.pump();
        expect(
          DefaultTextStyle.of(tester.element(find.text('C0'))).style.color,
          restCellColor,
        );
        expect(row0.debugTextStyles['pc']?.color, hoverCellColor);
        expect(
          DefaultTextStyle.of(tester.element(find.text('W0'))).style.color,
          hoverRowColor,
        );

        // Trigger a full layout WHILE hovering row 0, then exit pointer:
        // resting text colors must be restored (NOT permanently stuck hovered).
        row0.markNeedsLayout();
        await tester.pump();
        expect(row0.laidOutStates.contains(WidgetState.hovered), isTrue);

        await mouse.moveTo(const Offset(500, 500));
        await tester.pump();
        expect(row0.laidOutStates.contains(WidgetState.hovered), isFalse);
        expect(row0.baseTextStyle.color, restRowColor);
        expect(row0.windowCells[0].textStyle?.color, restRowColor);
        expect(row0.debugTextStyles['p']?.color, restRowColor);
        expect(row0.debugTextStyles['pc']?.color, restCellColor);
        expect(
          DefaultTextStyle.of(tester.element(find.text('W0'))).style.color,
          restRowColor,
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('C0'))).style.color,
          restCellColor,
        );

        // Part 2: font-metric-changing hover rowTextStyle triggers relayout on
        // hover enter and restores cleanly on exit.
        await pumpApp(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 200,
              child: MzTableTheme(
                data: const MzTableThemeData(
                  headerTheme: MzTableRowThemeData(height: 40),
                  dataRowHeight: 40,
                  rowTextStyle: WidgetStateProperty.fromMap({
                    WidgetState.hovered: TextStyle(
                      fontSize: 20,
                      color: hoverRowColor,
                    ),
                    WidgetState.any: TextStyle(
                      fontSize: 14,
                      color: restRowColor,
                    ),
                  }),
                ),
                child: MzTable.builder(
                  rowCount: 2,
                  columns: [
                    MzColumn(
                      id: 'p',
                      title: 'P',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'M$i',
                    ),
                    MzColumn(
                      id: 'w',
                      title: 'W',
                      width: const MzColumnWidth.fixed(120),
                      cellBuilder: (_, v) => Text('MW${v.row}'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final metricRow = renderRow(tester, dataRow(0));
        expect(metricRow.baseTextStyle.fontSize, 14);
        await mouse.moveTo(const Offset(60, 60));
        await tester.pump();
        expect(metricRow.baseTextStyle.fontSize, 20);
        expect(
          DefaultTextStyle.of(tester.element(find.text('MW0'))).style.fontSize,
          20,
        );
        await mouse.moveTo(const Offset(500, 500));
        await tester.pump();
        expect(metricRow.baseTextStyle.fontSize, 14);
        expect(
          DefaultTextStyle.of(tester.element(find.text('MW0'))).style.fontSize,
          14,
        );

        // Part 3: no rowTextStyle, only hover-dependent MzCellStyle.textStyle
        // on painted + cellBuilder columns; layout-during-hover + exit
        // restores cleanly.
        const cellHoverOnly = MzCellStyle(
          textStyle: WidgetStateProperty.fromMap({
            WidgetState.hovered: TextStyle(color: hoverCellColor),
            WidgetState.any: TextStyle(color: restCellColor),
          }),
        );
        await pumpApp(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 200,
              child: MzTableTheme(
                data: const MzTableThemeData(
                  headerTheme: MzTableRowThemeData(height: 40),
                  dataRowHeight: 40,
                ),
                child: MzTable.builder(
                  rowCount: 2,
                  columns: [
                    MzColumn(
                      id: 'p',
                      title: 'P',
                      width: const MzColumnWidth.fixed(120),
                      cellStyle: cellHoverOnly,
                      text: (i) => 'CP$i',
                    ),
                    MzColumn(
                      id: 'w',
                      title: 'W',
                      width: const MzColumnWidth.fixed(120),
                      cellStyle: cellHoverOnly,
                      cellBuilder: (_, v) => Text('CW${v.row}'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final cellOnlyRow = renderRow(tester, dataRow(0));
        await mouse.moveTo(const Offset(180, 60));
        await tester.pump();
        expect(
          DefaultTextStyle.of(tester.element(find.text('CW0'))).style.color,
          hoverCellColor,
        );
        cellOnlyRow.markNeedsLayout();
        await tester.pump();
        await mouse.moveTo(const Offset(500, 500));
        await tester.pump();
        expect(
          cellOnlyRow.laidOutStates.contains(WidgetState.hovered),
          isFalse,
        );
        expect(cellOnlyRow.windowCells[0].textStyle?.color, restCellColor);
        expect(
          DefaultTextStyle.of(tester.element(find.text('CW0'))).style.color,
          restCellColor,
        );

        // Part 4: no hover-dependent text styles (painted + widget column +
        // hover rowDecoration overlay) -> 0 builds & 0 layouts on hover.
        await pumpApp(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 200,
              child: MzTableTheme(
                data: const MzTableThemeData(
                  headerTheme: MzTableRowThemeData(height: 40),
                  dataRowHeight: 40,
                  rowDecoration: WidgetStateProperty.fromMap({
                    WidgetState.hovered: MzRowDecoration(
                      color: Color(0x14000000),
                    ),
                  }),
                ),
                child: MzTable.builder(
                  rowCount: 3,
                  columns: [
                    MzColumn(
                      id: 'p',
                      title: 'P',
                      width: const MzColumnWidth.fixed(120),
                      text: (i) => 'Plain$i',
                    ),
                    MzColumn(
                      id: 'w',
                      title: 'W',
                      width: const MzColumnWidth.fixed(120),
                      cellBuilder: (_, v) => Text('PW${v.row}'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final cost = RowCounters(tableRows);
        await cost.record(() async {
          await mouse.moveTo(const Offset(60, 60));
          await tester.pump();
          await mouse.moveTo(const Offset(180, 60));
          await tester.pump();
          await mouse.moveTo(const Offset(60, 100));
          await tester.pump();
          await mouse.moveTo(const Offset(500, 500));
          await tester.pump();
        });
        expect(cost.buildCount, 0);
        expect(cost.layouts, 0);
      },
    );
  });
}

class _PlainCellText extends MzTableRowCellText {
  const _PlainCellText();

  @override
  String? textOf(MzColumnPlan plan, MzColumn column, double width) => null;
}
