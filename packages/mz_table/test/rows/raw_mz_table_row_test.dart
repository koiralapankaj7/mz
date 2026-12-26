import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/cost_probe.dart' show Allocations, total;
import '../support/perf_harness.dart';
import '../support/row_counters.dart';
import '../support/table_harness.dart';

void main() {
  group('raw mz table row', () {
    setUp(() => _Cell.created = 0);

    testWidgets('builds widget cells for the window only', (tester) async {
      await _pump(tester, _columns());
      // 800 wide: columns c0 to c5 (the sixth starts at 750).
      expect(find.text('w 0:c5'), findsOneWidget);
      expect(find.text('w 0:c6'), findsNothing);
    });

    testWidgets('a sideways scroll builds the new columns and keeps the rest', (
      tester,
    ) async {
      final horizontal = await _pump(tester, _columns());
      final before = _Cell.created;
      horizontal.jumpTo(300);
      await tester.pump();
      expect(find.text('w 0:c7'), findsOneWidget);
      expect(find.text('w 0:c0'), findsNothing);
      // Two new columns in each of the three rows.
      expect(_Cell.created - before, 6);
    });

    testWidgets('new columns rebuild the cells and keep their State', (
      tester,
    ) async {
      await _pump(tester, _columns());
      final before = _Cell.created;
      await _pump(tester, _columns(prefix: 'v'));
      expect(find.text('v 1:c2'), findsOneWidget);
      expect(_Cell.created, before);
    });

    testWidgets('a column without a builder paints its text instead', (
      tester,
    ) async {
      await _pump(tester, [
        const MzColumn(id: 'name', text: nameOf),
        MzColumn(id: 'w', cellBuilder: (context, cell) => const Text('w')),
      ]);
      expect(find.text('w'), findsNWidgets(3));
      expect(columnTexts(tester, 'name'), ['Name 0', 'Name 1', 'Name 2']);
    });

    testWidgets('a cell whose builder now gives none paints its text again', (
      tester,
    ) async {
      // A sideways scroll keeps the cells it showed as they were; a cell
      // whose widget goes away (here, the header's builder gives none any
      // more) paints its text from that layout on.
      Future<void> pump({required bool built}) => pumpApp(
        tester,
        MzTable.builder(
          rowCount: 1,
          columns: const [
            MzColumn(id: 'a', title: 'Title A', text: nameOf),
            MzColumn(id: 'b', title: 'Title B', text: cityOf),
          ],
          header: MzTableHeader(
            cellBuilder: (context, column) =>
                built && column.id == 'a' ? const Text('Own A') : null,
          ),
        ),
      );
      await pump(built: true);
      final header = renderRow(tester, headerRow());
      expect(find.text('Own A'), findsOneWidget);
      expect(header.debugCellTexts['a'], isNull);
      await pump(built: false);
      expect(find.text('Own A'), findsNothing);
      expect(header.debugCellTexts['a'], 'Title A');
      expect(header.debugCellTexts['b'], 'Title B');
    });

    testWidgets('a widget cell is its own repaint boundary unless its column '
        'says not; a change keeps its State and paints it', (tester) async {
      // The box of each cell around its widget (the cell's frame).
      List<RenderObject> frames() => [
        for (final text in tester.renderObjectList(find.textContaining('w ')))
          text.parent!,
      ];
      List<MzColumnNode> columns({required bool boundaries}) => [
        for (final c in _columns().cast<MzColumn>())
          c.copyWith(addRepaintBoundaries: boundaries),
      ];
      await _pump(tester, _columns());
      final cells = frames();
      expect(cells, hasLength(18));
      expect(cells.every((cell) => cell.isRepaintBoundary), isTrue);
      final created = _Cell.created;
      await _pump(tester, columns(boundaries: false));
      expect(frames(), cells, reason: 'the same boxes');
      expect(cells.any((cell) => cell.isRepaintBoundary), isFalse);
      expect(cells.any((cell) => cell.debugLayer != null), isFalse);
      expect(_Cell.created, created);
      expect(find.text('w 2:c5'), findsOneWidget);
      await _pump(tester, columns(boundaries: true));
      expect(cells.every((cell) => cell.isRepaintBoundary), isTrue);
      expect(cells.every((cell) => cell.debugLayer != null), isTrue);
      expect(_Cell.created, created);
    });
  });

  group('ownership', () {
    testWidgets('direct objects and opaque cell keys survive column reorder', (
      tester,
    ) async {
      const a = _Identity(1);
      const b = _Identity(2);
      Widget cell(BuildContext context, MzTableVicinity vicinity) {
        expect(vicinity.row, 0);
        return _Remember(vicinity.column);
      }

      var columns = <MzColumnNode>[
        MzColumn(
          id: a,
          width: const MzColumnWidth.fixed(80),
          cellBuilder: cell,
        ),
        MzColumn(
          id: b,
          width: const MzColumnWidth.fixed(80),
          cellBuilder: cell,
        ),
      ];
      Widget host() => MzTable.builder(rowCount: 1, columns: columns);
      await pumpTable(tester, host(), size: const Size(300, 200));
      columns = columns.reversed.toList();
      await pumpTable(tester, host(), size: const Size(300, 200));
      final states = tester.stateList<_RememberState>(find.byType(_Remember));
      expect(states, hasLength(2));
      for (final state in states) {
        expect(identical(state.original, state.widget.id), isTrue);
      }
      expect(solutionOf(tester).widthById.keys, containsAll([a, b]));
    });
  });

  group('rebuild cost', () {
    late RowCounters counters;
    late _Probe probe;

    setUp(() {
      counters = RowCounters(tableRows);
      probe = _Probe();
    });

    testWidgets('a parent rebuild that changes nothing lays out and paints '
        'nothing', (tester) async {
      probe.widgets.add('c3');
      final columns = _layout(probe);
      await _m2Pump(tester, _host(columns));
      final layouts = textLayoutsOf(tester);
      probe.built.clear();
      await counters.record(() => tester.pumpWidget(_host(columns)));
      expect(counters.layouts, 0);
      // The data row; the table around it lays out its slivers again.
      expect(counters.paintedItems.whereType<int>(), isEmpty);
      expect(textLayoutsOf(tester), layouts);
      // Contract A5: every table build updates the row, so its widget cell
      // builds once again (as `ListView.builder` builds its visible
      // children), laying out and painting nothing.
      expect(probe.built, ['c3:0']);
      probe.built.clear();
      // A new delegate whose rows may differ (a ListView.builder's parent
      // rebuild): the widget cell rebuilds, as a list rebuilds its items;
      // the row reads its texts again in layout (R13), all from the cache.
      counters.clear();
      await counters.record(
        () => tester.pumpWidget(
          _host(columns, rows: const MzTableBuilderDelegate(rowCount: 1)),
        ),
      );
      expect(probe.built, ['c3:0']);
      expect(counters.layouts, lessThanOrEqualTo(1));
      expect(textLayoutsOf(tester), layouts);
    });

    testWidgets('a changed text relayouts the row and keeps the other texts', (
      tester,
    ) async {
      final columns = _layout(probe);
      await _m2Pump(tester, _host(columns));
      final layouts = textLayoutsOf(tester);
      probe.changed.add('c2');
      await counters.record(
        () => tester.pumpWidget(
          _host(
            columns,
            rows: const MzTableBuilderDelegate(rowCount: 1, dataVersion: 1),
          ),
        ),
      );
      expect(counters.layouts, 1);
      // Only the changed text is laid out again.
      expect(textLayoutsOf(tester), layouts + 1);
      expect(renderRow(tester, dataRow(0)).debugCellTexts['c2'], 'changed');
    });

    testWidgets('a changed fill repaints the row without a layout', (
      tester,
    ) async {
      final columns = _layout(probe);
      await _m2Pump(tester, _host(columns));
      await counters.record(
        () => tester.pumpWidget(_host(columns, cellStyle: _green)),
      );
      expect(counters.layouts, 0);
      expect(counters.paintCount, 1);
      expect(
        renderRow(tester, dataRow(0)),
        paints..rect(color: const Color(0xff00ff00)),
      );
    });

    testWidgets('a new cell style repaints the row without a layout', (
      tester,
    ) async {
      final columns = _layout(probe);
      await _m2Pump(tester, _host(columns, cellStyle: _green));
      expect(
        renderRow(tester, dataRow(0)),
        paints..rect(color: const Color(0xff00ff00)),
      );
      // The same resolver again: nothing to paint.
      await counters.record(
        () => tester.pumpWidget(_host(columns, cellStyle: _green)),
      );
      expect(counters.layouts, 0);
      expect(counters.paintCount, 0);
      counters.clear();
      await counters.record(
        () => tester.pumpWidget(_host(columns, cellStyle: _red)),
      );
      expect(counters.layouts, 0);
      expect(counters.paintCount, 1);
      expect(
        renderRow(tester, dataRow(0)),
        paints..rect(color: const Color(0xffff0000)),
      );
    });

    testWidgets('a parent rebuild of a table lays out and paints no body row', (
      tester,
    ) async {
      final columns = [
        for (var c = 0; c < 20; c++)
          MzColumn(
            id: c,
            width: const MzColumnWidth.fixed(60),
            text: (row) => 'r$row c$c',
          ),
      ];
      Widget table() => MaterialApp(
        home: Material(
          child: MzTable(
            delegate: const MzTableBuilderDelegate(
              rowCount: 100,
              dataVersion: 0,
            ),
            columns: columns,
          ),
        ),
      );
      await tester.pumpWidget(table());
      // Rows past the first ones mount over the next frames.
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }
      await counters.record(() => tester.pumpWidget(table()));
      expect(counters.layouts, 0);
      // Body rows paint behind their own repaint boundaries; the header row
      // (item null) paints with the table around it.
      expect(counters.paintedItems.whereType<int>(), isEmpty);
    });

    // M3 of the conformance review: the ambient text style is a value. A
    // DefaultTextStyle above the table that notifies (its maxLines changed)
    // with an equal style made again lays out and paints no row; its widget
    // cell builds once again with the table (contract A5), and no more.
    testWidgets('an equal ambient text style made again lays out and paints '
        'no row', (tester) async {
      probe.widgets.add('c3');
      final columns = _layout(probe);
      var size = 13.0;
      var maxLines = 5;
      Widget merged() => MaterialApp(
        home: Material(
          child: DefaultTextStyle(
            style: TextStyle(fontSize: size),
            maxLines: maxLines,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 600,
                height: 40,
                child: MzTable(
                  delegate: _rows,
                  header: null,
                  itemExtent: 40,
                  columns: columns,
                  performance: const MzTablePerformance(columnCacheExtent: 100),
                ),
              ),
            ),
          ),
        ),
      );
      await _m2Pump(tester, merged());
      final layouts = textLayoutsOf(tester);
      probe.built.clear();
      size = 13;
      maxLines = 6;
      await counters.record(() => tester.pumpWidget(merged()));
      expect(counters.layouts, 0);
      expect(counters.paintedItems.whereType<int>(), isEmpty);
      expect(textLayoutsOf(tester), layouts);
      expect(probe.built, ['c3:0']);
    });
  });

  group('row key', () {
    for (final cacheExtent in [100.0, null]) {
      final mode = cacheExtent == null ? 'eager' : 'windowed';

      testWidgets('a new rowKey remounts the widget cells ($mode)', (
        tester,
      ) async {
        final log = _Log();
        await tester.pumpWidget(
          _row('a', log, cacheExtent: cacheExtent, rowKey: 'a'),
        );
        expect(log.created, unorderedEquals(['c0:a', 'c1:a', 'c2:a']));
        log.created.clear();

        await tester.pumpWidget(
          _row('b', log, cacheExtent: cacheExtent, rowKey: 'b'),
        );
        expect(log.created, unorderedEquals(['c0:b', 'c1:b', 'c2:b']));
        expect(log.disposed, unorderedEquals(['c0:a', 'c1:a', 'c2:a']));
        expect(find.text('c1:b'), findsOneWidget);

        // The same key keeps the cells, as without a key.
        log
          ..created.clear()
          ..disposed.clear();
        await tester.pumpWidget(
          _row('b2', log, cacheExtent: cacheExtent, rowKey: 'b'),
        );
        expect(log.created, isEmpty);
        expect(log.disposed, isEmpty);
      });

      testWidgets('without a rowKey a new item updates the cells ($mode)', (
        tester,
      ) async {
        final log = _Log();
        await tester.pumpWidget(_row('a', log, cacheExtent: cacheExtent));
        log.created.clear();
        await tester.pumpWidget(_row('b', log, cacheExtent: cacheExtent));
        expect(log.created, isEmpty);
        expect(log.disposed, isEmpty);
      });
    }
  });

  group('sideways cost', () {
    for (final set in _Set.values) {
      testWidgets('a sideways scroll over ${set.name} widget cells mounts a '
          "column's cells a frame", (tester) async {
        tester.view
          ..physicalSize = const Size(1280, 800)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final horizontal = ScrollController();
        final vertical = ScrollController();
        addTearDown(horizontal.dispose);
        addTearDown(vertical.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTable.builder(
                rowCount: 100000,
                columns: _m4Columns(set),
                itemExtent: 32,
                verticalDetails: ScrollableDetails.vertical(
                  controller: vertical,
                ),
                horizontalDetails: ScrollableDetails.horizontal(
                  controller: horizontal,
                ),
              ),
            ),
          ),
        );
        vertical.jumpTo(vertical.position.maxScrollExtent / 2);
        await tester.pump();
        var direction = 1.0;
        void step() {
          var to = horizontal.offset + direction * 40;
          if (to < 0 || to > horizontal.position.maxScrollExtent) {
            direction = -direction;
            to = horizontal.offset + direction * 40;
          }
          horizontal.jumpTo(to);
        }

        // The warm-up: a sweep right and back.
        for (var i = 0; i < 120; i++) {
          step();
          await tester.pump(const Duration(milliseconds: 8));
        }
        final rows = find.byType(RawMzTableRow).evaluate().length;
        // The painted columns a data row holds laid out: the window's.
        final row = tester.renderObject<RenderMzTableRow>(
          find.byType(RawMzTableRow).at(rows ~/ 2),
        );
        Set<Object> window() => row.debugCellTexts.keys.toSet();
        final made = Allocations();
        var entries = 0;
        var rowPaints = 0;
        await made.record(() async {
          for (var i = 0; i < 120; i++) {
            _draws = 0;
            final frame = await measureFrame(tester, () async {
              step();
            }, rows: tableRows);
            rowPaints += frame.rowPaints;
            final paragraphs = frame.layoutTypes['RenderParagraph'] ?? 0;
            if (paragraphs == 0) continue;
            entries++;
            final reason = 'frame $i: ${frame.layoutTypes}';
            // Each row draws its window's painted cells once.
            expect(
              _draws,
              lessThanOrEqualTo(window().length * rows),
              reason: '$reason, $_draws drawn',
            );
            // The new cell's texts in each row: its Text, or the heavy
            // cell's icon, text and chip.
            final texts = set == _Set.widgetText ? 1 : 3;
            expect(paragraphs, lessThanOrEqualTo(texts * rows), reason: reason);
            // The rows, and in each the new cell's frame, box and texts (and
            // the heavy cell's row of parts).
            expect(
              frame.layouts,
              lessThanOrEqualTo(
                set == _Set.widgetText ? 3.1 * rows : 15 * rows,
              ),
              reason: reason,
            );
            expect(frame.rowBuilds, 0, reason: reason);
          }
        });
        // A widget column comes in every 3 to 4 frames (every 19 in mixed).
        expect(entries, greaterThanOrEqualTo(set == _Set.mixed ? 5 : 25));
        // A column's cells an entry; what comes in goes again.
        final elements = total(made.of('Element'));
        final perCell = set == _Set.widgetText ? 6 : 20;
        expect(elements, lessThanOrEqualTo(entries * perCell * rows));
        final disposed = made.disposed.entries
            .where((e) => e.key.endsWith('Element'))
            .fold(0, (a, e) => a + e.value);
        expect(elements - disposed, lessThanOrEqualTo(perCell * rows));
        // A repainted row of widget cells records one picture, its lines
        // and pin edges over its cells, as a Viewport of repaint boundaries
        // records none: a pass of cells that draw nothing takes no canvas
        // (it recorded three: the decorations' and the pinned fill's, both
        // empty, and the lines'). The cells that come in record theirs.
        if (set != _Set.mixed) {
          expect(
            made.of('Layer')['PictureLayer'] ?? 0,
            lessThanOrEqualTo(rowPaints + entries * rows),
          );
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('widget cells', () {
    for (final kind in _Kind.values) {
      testWidgets('a cell scrolling in mounts and the one that left unmounts '
          '(${kind.name})', (tester) async {
        final log = _M5Log();
        final controller = _controller(tester);
        await tester.pumpWidget(
          _table(log, controller: controller, kind: kind),
        );
        expect(log.created.toSet(), {
          'c0',
          'c99',
          for (var i = 1; i <= 5; i++) 'c$i',
        });
        // c6 comes into reach, nothing has left it: c6 mounts.
        controller.jumpTo(100);
        await tester.pump();
        expect(log.created.last, 'c6');
        log.created.clear();
        // c1 leaves reach as c7 comes in.
        controller.jumpTo(200);
        await tester.pump();
        expect(log.created, ['c7']);
        expect(log.disposed, ['c1']);
        expect(log.updated, isEmpty);
        expect(find.text('c1'), findsNothing);
        // It sits as c7 and, once in view, taps as c7.
        expect(
          tester.getTopLeft(find.text('c7')).dx,
          100 + 6 * _columnWidth - 200,
        );
        controller.jumpTo(300);
        await tester.pump();
        await tester.tap(find.text('c7'));
        expect(log.tapped, ['c7']);
      });
    }

    testWidgets('a column that leaves reach unmounts at once', (tester) async {
      final log = _M5Log();
      final controller = _controller(tester);
      await tester.pumpWidget(_table(log, controller: controller));
      // c7 (from 600 in the body) comes into reach at 150, while c1 (0 to
      // 100) is still in it.
      controller.jumpTo(150);
      await tester.pump();
      expect(log.created.last, 'c7');
      expect(log.disposed, isEmpty);
      // At 200 c1 is out of reach: it unmounts, nothing comes in.
      log.created.clear();
      controller.jumpTo(200);
      await tester.pump();
      expect(find.text('c1'), findsNothing);
      expect(log.disposed, ['c1']);
      expect(log.created, isEmpty);
      // Back again: c1 mounts anew.
      controller.jumpTo(150);
      await tester.pump();
      expect(log.created, ['c1']);
      expect(log.updated, isEmpty);
    });

    testWidgets('a cell reads as its own column', (tester) async {
      final semantics = tester.ensureSemantics();
      final log = _M5Log();
      final controller = _controller(tester);
      await tester.pumpWidget(_table(log, controller: controller));
      controller.jumpTo(100);
      await tester.pump();
      controller.jumpTo(200);
      await tester.pump();
      expect(find.bySemanticsLabel('c7'), findsOneWidget);
      expect(find.bySemanticsLabel('c1'), findsNothing);
      semantics.dispose();
    });

    testWidgets('an aligned widget cell is one box around its content', (
      tester,
    ) async {
      final controller = _controller(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 600,
              height: 40,
              child: MzTable.builder(
                rowCount: 1,
                header: null,
                itemExtent: 40,
                horizontalDetails: ScrollableDetails.horizontal(
                  controller: controller,
                ),
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(200),
                    cellStyle: const MzCellStyle(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      alignment: AlignmentDirectional.centerEnd,
                    ),
                    cellBuilder: (_, _) => const SizedBox(
                      key: Key('content'),
                      width: 50,
                      height: 10,
                      child: Text('x'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      // The cell's box (its semantics and repaint boundary) places the
      // content itself, as Align would: no box between them.
      final content = tester.renderObject<RenderBox>(
        find.byKey(const Key('content')),
      );
      expect(content.parent?.parent, isA<RenderMzTableRow>());
      // At the end of the 200 pixel cell, inside its 8 pixel padding, and
      // centered in the 40 pixel row.
      final at = content.localToGlobal(Offset.zero);
      expect(at, const Offset(200 - 8 - 50, 15));
    });

    testWidgets('a sideways sweep over stateless cells mounts each cell that '
        'comes in, a column at a time', (tester) async {
      final sweep = await _sweep(tester, stateful: false);
      expect(sweep.created, sweep.built);
      expect(sweep.disposed, greaterThanOrEqualTo(9 * sweep.rows));
      // A column at a time (40 pixels a frame over 120 pixel columns).
      expect(sweep.most, lessThanOrEqualTo(sweep.rows), reason: 'in a frame');
      expect(
        sweep.built,
        greaterThanOrEqualTo(9 * sweep.rows),
        reason: 'built',
      );
    });

    testWidgets('a sweep over cells with a State mounts each cell that comes '
        'in', (tester) async {
      final sweep = await _sweep(tester, stateful: true);
      expect(sweep.created, sweep.built);
      expect(sweep.disposed, greaterThanOrEqualTo(9 * sweep.rows));
    });
  });

  group('window', () {
    testWidgets('mounts the visible window, cache and pinned columns only', (
      tester,
    ) async {
      final log = _M6Log();
      await tester.pumpWidget(
        _m6Host(_m6Row(_m6Layout(), log, controller: _scrollController())),
      );
      // Body viewport 400 (600 minus two pinned 100px columns) + 100 cache.
      expect(log.created.toSet(), {
        'c0:r',
        'c99:r',
        for (var i = 1; i <= 5; i++) 'c$i:r',
      });
    });

    testWidgets('every row mounts its widget cells within the cache extent', (
      tester,
    ) async {
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 40,
          itemExtent: 40,
          header: null,
          horizontalDetails: ScrollableDetails.horizontal(
            controller: horizontal,
          ),
          performance: const MzTablePerformance(columnCacheExtent: 250),
          columns: [
            for (var c = 0; c < 30; c++)
              MzColumn(
                id: 'c$c',
                width: const MzColumnWidth.fixed(100),
                text: c.isEven ? (row) => '$row' : null,
                cellBuilder: c.isEven
                    ? null
                    : (_, cell) => SizedBox(key: ValueKey((cell.row, c))),
              ),
          ],
        ),
        size: const Size(400, 200),
      );
      final rows = [for (final row in mountedDataRows()) row.index];
      expect(rows.length, greaterThan(5));
      Map<int, List<int>> mounted() => {
        for (final row in rows)
          row: [
            for (var c = 0; c < 30; c++)
              if (find
                  .byKey(ValueKey((row, c)), skipOffstage: false)
                  .evaluate()
                  .isNotEmpty)
                c,
          ],
      };

      // The view ends at 400, the cache at 650.
      expect(mounted(), {
        for (final row in rows) row: [1, 3, 5],
      });
      // The view is 1000 to 1400, the cache 750 to 1650.
      horizontal.jumpTo(1000);
      await tester.pump();
      expect(mounted(), {
        for (final row in rows) row: [7, 9, 11, 13, 15],
      });
    });

    testWidgets('positions match an eager row while scrolled', (tester) async {
      final windowedLog = _M6Log();
      final eagerLog = _M6Log();
      final windowed = _scrollController();
      final eager = _scrollController();
      final layout = _m6Layout(scrolledPast: true);
      await tester.pumpWidget(
        _m6Host(
          _m6Row(layout, windowedLog, controller: windowed, item: 'w'),
          second: _m6Row(
            layout,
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
          final cell = find.text('c$i:w');
          if (cell.evaluate().isEmpty) continue;
          final w = tester.getTopLeft(cell);
          final e = tester.getTopLeft(find.text('c$i:e'));
          expect(w.dx, e.dx, reason: 'c$i at $offset');
          compared++;
        }
        expect(compared, greaterThan(4));
      }
    });

    testWidgets('scrolling mounts new columns without rebuilding kept ones', (
      tester,
    ) async {
      final log = _M6Log();
      final controller = _scrollController();
      await tester.pumpWidget(
        _m6Host(_m6Row(_m6Layout(), log, controller: controller)),
      );
      log.built.clear();
      controller.jumpTo(_m6ColumnWidth);
      await tester.pump();
      expect(log.built, ['c6:r']);
      expect(log.disposed, isEmpty);
      controller.jumpTo(5 * _m6ColumnWidth);
      await tester.pump();
      expect(log.disposed, containsAll(['c1:r', 'c2:r', 'c3:r']));
      expect(find.text('c9:r'), findsOneWidget);
      expect(find.text('c0:r'), findsOneWidget);
      expect(find.text('c99:r'), findsOneWidget);
    });

    testWidgets('a cell scrolled out by less than the cache extent and back '
        'stays mounted, as a ListView child in its cacheExtent', (
      tester,
    ) async {
      final log = _M6Log();
      final controller = _scrollController();
      await tester.pumpWidget(
        _m6Host(_m6Row(_m6Layout(), log, controller: controller)),
      );
      controller.jumpTo(3 * _m6ColumnWidth);
      await tester.pump();
      final mounted = {...log.created}..removeAll(log.disposed);
      log
        ..created.clear()
        ..disposed.clear();
      // c3 leaves the view by 90 px (the cache holds 100), and comes back.
      controller.jumpTo(3 * _m6ColumnWidth + 90);
      await tester.pump();
      controller.jumpTo(3 * _m6ColumnWidth);
      await tester.pump();
      expect(log.disposed, isNot(contains('c3:r')));
      expect(log.created.toSet().intersection(mounted), isEmpty);
      expect(find.text('c3:r', skipOffstage: false), findsOneWidget);
    });

    testWidgets('scrolled-past columns stay mounted', (tester) async {
      final log = _M6Log();
      final controller = _scrollController();
      await tester.pumpWidget(
        _m6Host(
          _m6Row(_m6Layout(scrolledPast: true), log, controller: controller),
        ),
      );
      expect(find.text('c50:r'), findsOneWidget);
      controller.jumpTo(8000);
      await tester.pump();
      // Stuck at the leading pinned edge.
      expect(tester.getTopLeft(find.text('c50:r')).dx, _m6ColumnWidth);
    });

    testWidgets('rebuilding the row refreshes mounted cells', (tester) async {
      final log = _M6Log();
      final controller = _scrollController();
      await tester.pumpWidget(
        _m6Host(_m6Row(_m6Layout(), log, controller: controller)),
      );
      await tester.pumpWidget(
        _m6Host(_m6Row(_m6Layout(), log, controller: controller, item: 's')),
      );
      expect(find.text('c3:s'), findsOneWidget);
      expect(find.text('c3:r'), findsNothing);
    });

    testWidgets('taps reach windowed cells', (tester) async {
      final log = _M6Log();
      final controller = _scrollController();
      await tester.pumpWidget(
        _m6Host(_m6Row(_m6Layout(), log, controller: controller)),
      );
      controller.jumpTo(3000);
      await tester.pump();
      await tester.tap(find.text('c32:r'));
      expect(log.tapped, ['c32:r']);
    });

    testWidgets('a column reorder keeps the state of mounted cells', (
      tester,
    ) async {
      final log = _M6Log();
      final controller = _scrollController();
      final order = [for (var i = 0; i < 100; i++) i];
      await tester.pumpWidget(
        _m6Host(_m6Row(_ordered(order), log, controller: controller)),
      );
      log.created.clear();
      final swapped = [...order]
        ..[2] = 3
        ..[3] = 2;
      await tester.pumpWidget(
        _m6Host(_m6Row(_ordered(swapped), log, controller: controller)),
      );
      expect(log.created, isEmpty);
      expect(log.disposed, isEmpty);
      expect(tester.getTopLeft(find.text('c3:r')).dx, 2 * _m6ColumnWidth);
      expect(tester.getTopLeft(find.text('c2:r')).dx, 3 * _m6ColumnWidth);
      await tester.tap(find.text('c2:r'));
      expect(log.tapped, ['c2:r']);
    });

    testWidgets('cells focus in reading order under a row focus node', (
      tester,
    ) async {
      final log = _M6Log();
      final nodes = {
        for (final row in ['a', 'b'])
          for (var i = 0; i < 5; i++) '$row$i': FocusNode(debugLabel: '$row$i'),
      };
      addTearDown(() {
        for (final node in nodes.values) {
          node.dispose();
        }
      });
      Widget row(String item) => _m6Row(
        _m6Layout(count: 5),
        log,
        controller: _scrollController(),
        item: item,
        focusNodes: {for (var i = 0; i < 5; i++) 'c$i': nodes['$item$i']!},
      );
      await tester.pumpWidget(_m6Host(row('a'), second: row('b')));
      nodes['a0']!.requestFocus();
      await tester.pump();
      final order = <String>[];
      for (var i = 0; i < 9; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        order.add(FocusManager.instance.primaryFocus!.debugLabel!);
      }
      expect(order, ['a1', 'a2', 'a3', 'a4', 'b0', 'b1', 'b2', 'b3', 'b4']);
      final parent = nodes['a2']!.parent!;
      expect(parent, isNot(isA<FocusScopeNode>()));
      expect(parent.canRequestFocus, isFalse);
      expect(nodes['b2']!.parent, isNot(same(parent)));
    });

    testWidgets(
      'RawMzTableRow diagnostics, band cell rebuild on update (#84), and '
      'groupCellBuilder coverage',
      (tester) async {
        var rev = 0;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return SizedBox(
                    width: 400,
                    height: 200,
                    child: MzTable.builder(
                      rowCount: 2,
                      rowKey: (i) => i,
                      header: MzTableHeader(
                        groupCellBuilder: (_, group) => group.id == 'grp'
                            ? Text('${group.label}-$rev')
                            : null,
                      ),
                      columns: [
                        MzColumnGroup(
                          id: 'grp',
                          label: 'Band',
                          children: [
                            MzColumn(
                              id: 'a',
                              title: 'A',
                              width: const MzColumnWidth.fixed(100),
                              text: (i) => 'a$i',
                              semanticsText: (_, i) => 'spoken $i',
                            ),
                            MzColumn(
                              id: 'b',
                              title: 'B',
                              width: const MzColumnWidth.fixed(100),
                              text: (i) => 'b$i',
                            ),
                          ],
                        ),
                        MzColumnGroup(
                          id: 'grp2',
                          headerBuilder: (_) => const Text('Grp2'),
                          children: [
                            MzColumn(
                              id: 'c',
                              title: 'C',
                              width: const MzColumnWidth.fixed(100),
                              text: (i) => 'c$i',
                              cellStyle: const MzCellStyle(
                                alignment: Alignment.centerRight,
                              ),
                              cellBuilder: (_, cell) => Text('wc${cell.row}'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Band-0'), findsOneWidget);
        final headerWidget = tester.widget<RawMzTableRow>(
          find.byType(RawMzTableRow).first,
        );
        expect(
          headerWidget.toDiagnosticsNode().toStringDeep(),
          contains('role'),
        );
        rebuild(() => rev = 1);
        await tester.pumpAndSettle();
        expect(find.text('Band-1'), findsOneWidget);
      },
    );

    testWidgets(
      '_RenderMzCellSemantics computeDryLayout and placeholder widget',
      (tester) async {
        expect(const MzTablePlaceholder(), isNotNull);
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 1,
            rowKey: (i) => i,
            columns: [
              MzColumn(
                id: 'a',
                title: 'A',
                width: const MzColumnWidth.fixed(120),
                cellBuilder: (_, _) => const Text('widget-cell'),
              ),
              MzColumn(
                id: 'b',
                title: 'B',
                width: const MzColumnWidth.fixed(120),
                cellStyle: const MzCellStyle(alignment: Alignment.centerRight),
                cellBuilder: (_, _) => const Text('aligned-cell'),
              ),
            ],
          ),
        );
        // Exercise computeDryLayout on _RenderMzCellSemantics render objects.
        var found = 0;
        void walk(RenderObject o) {
          if (o.runtimeType.toString() == '_RenderMzCellSemantics') {
            final b = o as RenderBox;
            expect(
              b.getDryLayout(
                const BoxConstraints(maxWidth: 120, maxHeight: 44),
              ),
              isNot(Size.zero),
            );
            expect(
              b.getDryLayout(
                const BoxConstraints.tightFor(width: 120, height: 44),
              ),
              const Size(120, 44),
            );
            found++;
          }
          o.visitChildren(walk);
        }

        walk(tester.renderObject(find.byType(MzTable)));
        expect(found, greaterThanOrEqualTo(2));

        // Auto-height aligned widget cell exercises _RenderMzCellAlign loose
        // constraints layout path.
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 1,
            rowKey: (i) => i,
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(140),
                cellStyle: const MzCellStyle(alignment: Alignment.centerRight),
                cellBuilder: (_, _) =>
                    const SizedBox(width: 40, height: 24, child: Text('loose')),
              ),
            ],
          ),
        );
        expect(find.text('loose'), findsOneWidget);
      },
    );

    testWidgets('GlobalKey reparent out of widget cell triggers forgetChild', (
      tester,
    ) async {
      final cellKey = GlobalKey();
      var showInCell = true;
      var showOutside = false;
      late StateSetter rebuild;
      await pumpTable(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return Column(
              children: [
                if (showOutside) SizedBox(key: cellKey, height: 20),
                Expanded(
                  child: MzTable.builder(
                    rowCount: 1,
                    rowKey: (i) => i,
                    columns: [
                      MzColumn(
                        id: 'a',
                        title: 'A',
                        width: const MzColumnWidth.fixed(120),
                        cellBuilder: showInCell
                            ? (_, _) => SizedBox(key: cellKey)
                            : null,
                        text: (i) => 'a$i',
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      );
      // Move GlobalKey out of the table cell -> triggers forgetChild.
      rebuild(() {
        showInCell = false;
        showOutside = true;
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'moving a GlobalKey widget cell between columns within the same row '
      'updates cell slot via moveRenderObjectChild',
      (tester) async {
        final sharedKey = GlobalKey();
        var inB = false;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTable.builder(
                rowCount: 1,
                rowKey: (i) => i,
                columns: [
                  MzColumn(
                    id: 'a',
                    width: const MzColumnWidth.fixed(120),
                    cellBuilder: !inB
                        ? (_, _) =>
                              SizedBox(key: sharedKey, child: const Text('K'))
                        : null,
                    text: (_) => 'a',
                  ),
                  MzColumn(
                    id: 'b',
                    width: const MzColumnWidth.fixed(120),
                    cellBuilder: inB
                        ? (_, _) =>
                              SizedBox(key: sharedKey, child: const Text('K'))
                        : null,
                    text: (_) => 'b',
                  ),
                ],
              );
            },
          ),
        );
        expect(find.text('K'), findsOneWidget);
        rebuild(() => inB = true);
        await tester.pumpAndSettle();
        expect(find.text('K'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

/// A widget cell that counts its States.
class _Cell extends StatefulWidget {
  const _Cell(this.label);

  final String label;

  static int created = 0;

  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  @override
  void initState() {
    super.initState();
    _Cell.created++;
  }

  @override
  Widget build(BuildContext context) => Text(widget.label);
}

/// Widget columns of one line: they do not drive the height of the rows
/// (which have no item extent), so they window (MzColumn.drivesHeight).
List<MzColumnNode> _columns({String prefix = 'w'}) => [
  for (var c = 0; c < 12; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(150),
      drivesHeight: false,
      cellBuilder: (context, cell) =>
          _Cell('$prefix ${cell.row}:${cell.column}'),
    ),
];

Future<ScrollController> _pump(
  WidgetTester tester,
  List<MzColumnNode> columns,
) async {
  final horizontal = ScrollController();
  addTearDown(horizontal.dispose);
  await pumpApp(
    tester,
    MzTable.builder(
      rowCount: 3,
      columns: columns,
      header: null,
      horizontalDetails: ScrollableDetails.horizontal(controller: horizontal),
      performance: const MzTablePerformance(columnCacheExtent: 0),
    ),
  );
  return horizontal;
}

// --- Helpers from raw_mz_table_row_ownership_test.dart ---
class _Identity {
  const _Identity(this.value);
  final int value;
  @override
  String toString() => 'same';
}

class _Remember extends StatefulWidget {
  const _Remember(this.id);
  final Object id;
  @override
  State<_Remember> createState() => _RememberState();
}

class _RememberState extends State<_Remember> {
  late final Object original = widget.id;
  @override
  Widget build(BuildContext context) => Text('${original.hashCode}');
}

// --- Helpers from raw_mz_table_row_rebuild_cost_test.dart ---
class _Probe {
  final built = <String>[];

  /// Columns whose painted text reads `changed`.
  final changed = <String>{};

  /// Columns that mount their widget instead of painting.
  final widgets = <String>{};
}

// Top-level, so the columns compare equal across builds.
String _text(_Probe probe, String id, int row) =>
    probe.changed.contains(id) ? 'changed' : '$id:$row';

List<MzColumnNode> _layout(_Probe probe) => [
  for (var i = 0; i < 40; i++)
    MzColumn(
      id: 'c$i',
      width: const MzColumnWidth.fixed(100),
      text: probe.widgets.contains('c$i')
          ? null
          : (row) => _text(probe, 'c$i', row),
      cellBuilder: probe.widgets.contains('c$i')
          ? (_, vicinity) {
              probe.built.add('${vicinity.column}:${vicinity.row}');
              return Text('${vicinity.column}:${vicinity.row}');
            }
          : null,
    ),
];

/// The rows of the one-row table: the same object across builds unless a
/// test gives another (`dataVersion` moves when the data does).
const _rows = MzTableBuilderDelegate(rowCount: 1, dataVersion: 0);

/// Pumps [table] and the frames its rows settle in.
Future<void> _m2Pump(WidgetTester tester, Widget table) async {
  await tester.pumpWidget(table);
  await tester.pump();
}

Widget _host(
  List<MzColumnNode> columns, {
  MzCellStyleBuilder? cellStyle,
  MzTableDelegate rows = _rows,
}) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 600,
        height: 40,
        child: MzTable(
          delegate: rows,
          header: null,
          itemExtent: 40,
          columns: columns,
          performance: const MzTablePerformance(columnCacheExtent: 100),
          style: MzTableStyle(cell: cellStyle),
        ),
      ),
    ),
  ),
);

MzCellStyle? _green(MzColumn column) => column.id == 'c2'
    ? MzCellStyle.from(background: const Color(0xff00ff00))
    : null;

MzCellStyle? _red(MzColumn column) => column.id == 'c2'
    ? MzCellStyle.from(background: const Color(0xffff0000))
    : null;

// --- Helpers from raw_mz_table_row_row_key_test.dart ---
class _Log {
  final created = <String>[];
  final disposed = <String>[];
}

class _M3Cell extends StatefulWidget {
  const _M3Cell(this.label, this.log);
  final String label;
  final _Log log;

  @override
  State<_M3Cell> createState() => _M3CellState();
}

class _M3CellState extends State<_M3Cell> {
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
  Widget build(BuildContext context) => Text(widget.label);
}

Widget _row(
  String item,
  _Log log, {
  required double? cacheExtent,
  Object? rowKey,
}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 600,
      height: 200,
      child: MzTable.builder(
        rowCount: 1,
        rowKey: rowKey == null ? null : (_) => rowKey,
        indexOfRowKey: rowKey == null ? null : (_) => 0,
        // The row's item changes in place: the rows changed.
        dataVersion: item,
        header: null,
        performance: cacheExtent == null
            ? const MzTablePerformance()
            : MzTablePerformance(columnCacheExtent: cacheExtent),
        columns: [
          for (var i = 0; i < 3; i++)
            MzColumn(
              id: 'c$i',
              width: const MzColumnWidth.fixed(100),
              cellBuilder: (_, vicinity) =>
                  _M3Cell('${vicinity.column}:$item', log),
            ),
        ],
      ),
    ),
  ),
);

// --- Helpers from raw_mz_table_row_sideways_cost_test.dart ---
enum _Set { widgetText, heavy, mixed }

const _chips = ['OK', 'New', 'Hold', 'Late'];
const _chipColors = [
  Color(0xFF2E7D32),
  Color(0xFF1565C0),
  Color(0xFFEF6C00),
  Color(0xFFC62828),
];
const List<IconData> _icons = [
  Icons.check_circle,
  Icons.fiber_new,
  Icons.pause_circle,
  Icons.error,
];

String _m4Text(int row, int column) => 'r$row c$column text';

/// The painted body cells of the mixed set drawn this frame
/// (`MzColumn.paint`).
var _draws = 0;

/// The frame gate's heavy cell.
Widget _heavyCell(int row, int column) {
  final status = (row + column) % _chips.length;
  final color = _chipColors[status];
  return Row(
    children: [
      Icon(_icons[status], size: 16, color: color),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          _m4Text(row, column),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      const SizedBox(width: 4),
      DecoratedBox(
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          border: Border.all(color: color),
          borderRadius: const BorderRadius.all(Radius.circular(8)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          child: Text(
            _chips[status],
            style: TextStyle(fontSize: 11, color: color),
          ),
        ),
      ),
    ],
  );
}

List<MzColumnNode> _m4Columns(_Set set) => [
  for (var c = 0; c < 30; c++)
    if (set == _Set.mixed && c % 6 != 5)
      MzColumn(
        id: c,
        title: 'Column $c',
        width: MzColumnWidth.fixed(c % 5 == 1 ? 160 : 120),
        pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
        text: (row) => _m4Text(row, c),
        paint: c < 2
            ? null
            : (canvas, rect, row) {
                _draws++;
              },
      )
    else
      MzColumn(
        id: c,
        title: 'Column $c',
        width: MzColumnWidth.fixed(c % 5 == 1 ? 160 : 120),
        pin: c < 2 ? MzColumnPin.leading : MzColumnPin.none,
        cellStyle: const MzCellStyle(
          padding: EdgeInsets.symmetric(horizontal: 8),
          alignment: AlignmentDirectional.centerStart,
        ),
        drivesHeight: false,
        cellBuilder: set == _Set.widgetText
            ? (context, cell) => Text(_m4Text(cell.row, c))
            : (context, cell) => _heavyCell(cell.row, c),
      ),
];

// --- Helpers from raw_mz_table_row_widget_cells_test.dart ---
const _columnWidth = 100.0;

class _M5Log {
  final created = <String>[];
  final updated = <String>[];
  final disposed = <String>[];
  final tapped = <String>[];
}

/// A cell with no State: its element logs its life.
class _M5Cell extends StatelessWidget {
  const _M5Cell(this.label, this.log, {super.key});
  final String label;
  final _M5Log log;

  @override
  StatelessElement createElement() => _CellElement(this);

  @override
  Widget build(BuildContext context) =>
      Listener(onPointerDown: (_) => log.tapped.add(label), child: Text(label));
}

class _CellElement extends StatelessElement {
  _CellElement(_M5Cell super.widget);

  _M5Cell get _cell => widget as _M5Cell;

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    _cell.log.created.add(_cell.label);
  }

  @override
  void update(_M5Cell newWidget) {
    final old = _cell.label;
    super.update(newWidget);
    if (old != newWidget.label) _cell.log.updated.add('$old>${_cell.label}');
  }

  @override
  void unmount() {
    _cell.log.disposed.add(_cell.label);
    super.unmount();
  }
}

/// A cell with a State: a tap and a focus.
class _StatefulCell extends StatefulWidget {
  const _StatefulCell(this.label, this.log);
  final String label;
  final _M5Log log;
  @override
  State<_StatefulCell> createState() => _StatefulCellState();
}

class _StatefulCellState extends State<_StatefulCell> {
  @override
  void initState() {
    super.initState();
    widget.log.created.add(widget.label);
  }

  @override
  void didUpdateWidget(_StatefulCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.label != widget.label) {
      widget.log.updated.add('${oldWidget.label}>${widget.label}');
    }
  }

  @override
  void dispose() {
    widget.log.disposed.add(widget.label);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => widget.log.tapped.add(widget.label),
    child: Focus(child: Text(widget.label)),
  );
}

/// What a column's cells are.
enum _Kind {
  stateless,
  keyed,
  stateful,

  /// A stateless cell with a State below it.
  statefulInside,
}

/// One row, 600 wide: c0 pinned leading, c99 trailing, a 400 pixel body
/// with a 100 pixel cache extent on each side.
Widget _table(
  _M5Log log, {
  required ScrollController controller,
  _Kind kind = _Kind.stateless,
}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 600,
      height: 40,
      child: MzTable.builder(
        rowCount: 1,
        header: null,
        itemExtent: 40,
        horizontalDetails: ScrollableDetails.horizontal(controller: controller),
        performance: const MzTablePerformance(columnCacheExtent: 100),
        columns: [
          for (var i = 0; i < 100; i++)
            MzColumn(
              id: 'c$i',
              width: const MzColumnWidth.fixed(_columnWidth),
              pin: i == 0
                  ? MzColumnPin.leading
                  : i == 99
                  ? MzColumnPin.trailing
                  : MzColumnPin.none,
              cellBuilder: (_, cell) {
                final label = '${cell.column}';
                return switch (kind) {
                  _Kind.stateless => _M5Cell(label, log),
                  _Kind.keyed => _M5Cell(label, log, key: ValueKey(cell)),
                  _Kind.stateful => _StatefulCell(label, log),
                  _Kind.statefulInside => Padding(
                    padding: EdgeInsets.zero,
                    child: _StatefulCell(label, log),
                  ),
                };
              },
            ),
        ],
      ),
    ),
  ),
);

ScrollController _controller(WidgetTester tester) {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  return controller;
}

/// A 30-frame sideways scroll at 40 pixels a frame over 32 widget columns
/// 120 wide ([stateful] or not), after the 11 frames in which the first
/// column leaves reach: the cells mounted, unmounted and built, the most
/// built in a frame, and the rows on screen (whose cells are counted).
Future<({int created, int disposed, int built, int most, int rows})> _sweep(
  WidgetTester tester, {
  required bool stateful,
}) async {
  var created = 0;
  var disposed = 0;
  var built = 0;
  var shown = const <int>{};
  final side = ScrollController();
  addTearDown(side.dispose);
  await pumpBigTable(
    tester,
    MzTable.builder(
      rowCount: rowCountBig,
      rowKey: (i) => bigRows[i].id,
      columns: [
        for (var c = 0; c < columnCountBig; c++)
          MzColumn(
            id: 'c$c',
            width: const MzColumnWidth.fixed(120),
            drivesHeight: false,
            cellBuilder: (_, cell) {
              if (shown.isEmpty || shown.contains(cell.row)) built++;
              final text = bigRows[cell.row].at(c);
              // Counted for the rows on screen: a row of the cache band
              // builds no column that comes in sideways (H9-6).
              void create() => shown.contains(cell.row) ? created++ : null;
              void dispose() => shown.contains(cell.row) ? disposed++ : null;
              return stateful
                  ? _Counted(text, onCreate: create, onDispose: dispose)
                  : _CountedStateless(
                      text,
                      onCreate: create,
                      onDispose: dispose,
                    );
            },
          ),
      ],
      horizontalDetails: ScrollableDetails.horizontal(controller: side),
    ),
  );
  for (var i = 0; i <= 10; i++) {
    side.jumpTo(40.0 * i);
    await tester.pump();
  }
  created = disposed = 0;
  shown = {for (final row in dataRowsOnScreen(tester)) row.index};
  var most = 0;
  var total = 0;
  for (var i = 11; i <= 40; i++) {
    built = 0;
    side.jumpTo(40.0 * i);
    await tester.pump();
    most = most > built ? most : built;
    total += built;
  }
  return (
    created: created,
    disposed: disposed,
    built: total,
    most: most,
    rows: shown.length,
  );
}

class _Counted extends StatefulWidget {
  const _Counted(this.text, {required this.onCreate, required this.onDispose});
  final String text;
  final VoidCallback onCreate;
  final VoidCallback onDispose;
  @override
  State<_Counted> createState() => _CountedState();
}

class _CountedState extends State<_Counted> {
  @override
  void initState() {
    super.initState();
    widget.onCreate();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(widget.text);
}

class _CountedStateless extends StatelessWidget {
  const _CountedStateless(
    this.text, {
    required this.onCreate,
    required this.onDispose,
  });
  final String text;
  final VoidCallback onCreate;
  final VoidCallback onDispose;

  @override
  StatelessElement createElement() => _CountedStatelessElement(this);

  @override
  Widget build(BuildContext context) => Text(text);
}

class _CountedStatelessElement extends StatelessElement {
  _CountedStatelessElement(_CountedStateless super.widget);

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    (widget as _CountedStateless).onCreate();
  }

  @override
  void unmount() {
    (widget as _CountedStateless).onDispose();
    super.unmount();
  }
}

// --- Helpers from raw_mz_table_row_window_test.dart ---
const _m6ColumnWidth = 100.0;

List<MzColumnNode> _m6Layout({int count = 100, bool scrolledPast = false}) => [
  for (var i = 0; i < count; i++)
    MzColumn(
      id: 'c$i',
      width: const MzColumnWidth.fixed(_m6ColumnWidth),
      pin: i == 0
          ? MzColumnPin.leading
          : i == count - 1
          ? MzColumnPin.trailing
          : scrolledPast && i == 50
          ? MzColumnPin.leadingWhenScrolledPast
          : MzColumnPin.none,
    ),
];

List<MzColumnNode> _ordered(List<int> order) => [
  for (final i in order)
    MzColumn(
      id: 'c$i',
      width: const MzColumnWidth.fixed(_m6ColumnWidth),
      pin: i == 0
          ? MzColumnPin.leading
          : i == order.length - 1
          ? MzColumnPin.trailing
          : MzColumnPin.none,
    ),
];

class _M6Cell extends StatefulWidget {
  const _M6Cell(this.label, this.log, {this.focusNode});
  final String label;
  final _M6Log log;
  final FocusNode? focusNode;
  @override
  State<_M6Cell> createState() => _M6CellState();
}

class _M6CellState extends State<_M6Cell> {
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

class _M6Log {
  final created = <String>[];
  final disposed = <String>[];
  final built = <String>[];
  final tapped = <String>[];
}

Widget _m6Row(
  List<MzColumnNode> layout,
  _M6Log log, {
  required ScrollController controller,
  double? cacheExtent = 100,
  String item = 'r',
  Map<String, FocusNode> focusNodes = const {},
}) => SizedBox(
  height: 40,
  child: MzTable.builder(
    rowCount: 1,
    header: null,
    itemExtent: 40,
    horizontalDetails: ScrollableDetails.horizontal(controller: controller),
    performance: MzTablePerformance(
      columnCacheExtent: cacheExtent ?? double.infinity,
    ),
    columns: [
      for (final column in layout)
        (column as MzColumn).copyWith(
          cellBuilder: (_, vicinity) => _M6Cell(
            '${vicinity.column}:$item',
            log,
            focusNode: focusNodes[vicinity.column],
          ),
        ),
    ],
  ),
);

Widget _m6Host(Widget child, {Widget? second}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 600,
      child: Column(mainAxisSize: MainAxisSize.min, children: [child, ?second]),
    ),
  ),
);

/// A scroll controller disposed when the test ends.
ScrollController _scrollController() {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  return controller;
}
