// Edge auto-scroll (MzEdgeAutoScroller): EdgeDraggingAutoScroller's
// algorithm over a position and a viewport, the one path of the table's
// drags: a column move held at an edge of the scrolling columns scrolls
// the table's own sideways position, a range drag held below the rows
// scrolls the enclosing scroll view. Replaces the legacy MzTableEdgeScroll
// cases (test/legacy/scrolling/mz_table_edge_scroll_test.dart).

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_edge_auto_scroller.dart';

import '../support/edit_harness.dart' show cellCenterOf;
import '../support/table_harness.dart';

void main() {
  group('the algorithm', () {
    late ScrollController controller;
    late MzEdgeAutoScroller scroller;
    var steps = 0;
    Rect? target;

    Future<void> pumpList(WidgetTester tester, {bool reverse = false}) async {
      controller = ScrollController();
      addTearDown(controller.dispose);
      steps = 0;
      await pumpApp(
        tester,
        ListView.builder(
          controller: controller,
          reverse: reverse,
          itemExtent: 50,
          itemCount: 100,
          itemBuilder: (context, i) => Text('$i'),
        ),
      );
      final box = tester.renderObject(find.byType(Scrollable));
      scroller = MzEdgeAutoScroller(
        position: () => controller.position,
        viewport: () => mzGlobalRectOf(box),
        // A drag that holds still asks again with its rect after each
        // step, as SliverReorderableList does.
        onScrolled: () {
          steps++;
          if (target != null) scroller.startAutoScrollIfNecessary(target!);
        },
      );
    }

    testWidgets('a target past the end scrolls, 20 px a step at most', (
      tester,
    ) async {
      await pumpList(tester);
      // 600 tall: 30 px past the bottom edge.
      target = const Rect.fromLTWH(0, 580, 10, 50);
      scroller.startAutoScrollIfNecessary(target!);
      expect(scroller.scrolling, isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(controller.offset, 20);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(steps, greaterThan(1));
      expect(controller.offset, greaterThanOrEqualTo(60));
      target = null;
      scroller.stopAutoScroll();
      await tester.pumpAndSettle();
      final stopped = controller.offset;
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.offset, stopped);
      expect(scroller.scrolling, isFalse);
    });

    testWidgets('a target inside the viewport does not scroll', (tester) async {
      await pumpList(tester);
      target = null;
      scroller.startAutoScrollIfNecessary(const Rect.fromLTWH(0, 200, 10, 50));
      expect(scroller.scrolling, isFalse);
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.offset, 0);
    });

    testWidgets('at the start the target before it does not scroll', (
      tester,
    ) async {
      await pumpList(tester);
      target = null;
      scroller.startAutoScrollIfNecessary(const Rect.fromLTWH(0, -20, 10, 50));
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.offset, 0);
      expect(scroller.scrolling, isFalse);
    });

    testWidgets('a target past both edges does not scroll, however it '
        'holds', (tester) async {
      // Found by the header fuzz: a column dragged over a body narrower
      // than it turned the steps back and forth for ever.
      await pumpList(tester);
      controller.jumpTo(500);
      await tester.pump();
      target = const Rect.fromLTWH(0, -30, 10, 700);
      scroller.startAutoScrollIfNecessary(target!);
      expect(scroller.scrolling, isFalse);
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.offset, 500);
      expect(steps, 0);
    });

    testWidgets('a reversed axis scrolls on past its top', (tester) async {
      await pumpList(tester, reverse: true);
      target = null;
      scroller.startAutoScrollIfNecessary(const Rect.fromLTWH(0, -20, 10, 50));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(controller.offset, 20);
      scroller.stopAutoScroll();
      await tester.pumpAndSettle();
    });
  });

  group('the table', () {
    testWidgets('a column move held at the end scrolls the columns, and the '
        'column drops among the ones that came into view', (tester) async {
      final h = ScrollController();
      addTearDown(h.dispose);
      final events = <MzColumnReorderEvent>[];
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 20,
          columns: testColumns(more: 20),
          horizontalDetails: ScrollableDetails.horizontal(controller: h),
          columnReordering: MzColumnReordering(onReorder: events.add),
        ),
      );
      // The name column (80..280), dragged to the right edge and held.
      final g = await tester.startGesture(
        const Offset(150, 15),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveTo(const Offset(400, 15));
      await tester.pump();
      await g.moveTo(const Offset(790, 15));
      await tester.pump();
      final before = (events.last as MzColumnReorderUpdate).to;
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(h.offset, greaterThan(200));
      final after = (events.last as MzColumnReorderUpdate).to;
      expect(after, greaterThan(before));
      await g.up();
      await tester.pumpAndSettle();
      final end = events.last as MzColumnReorderEnd;
      expect(end.to, after);
      final stopped = h.offset;
      await tester.pump(const Duration(milliseconds: 200));
      expect(h.offset, stopped, reason: 'the scroll stops with the drag');
    });

    testWidgets('a range drag held below the rows scrolls them, and the range '
        'grows to the rows that came into view', (tester) async {
      final v = ScrollController();
      addTearDown(v.dispose);
      final controller = MzTableController();
      addTearDown(controller.dispose);
      await pumpApp(
        tester,
        MzTable.builder(
          rowCount: 200,
          columns: testColumns(more: 2),
          controller: controller,
          selection: const MzTableSelection.cells(),
          verticalDetails: ScrollableDetails.vertical(controller: v),
        ),
      );
      final g = await tester.startGesture(
        cellCenterOf(tester, 1, 'name'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await g.moveTo(cellCenterOf(tester, 3, 'name'));
      await tester.pump();
      await g.moveTo(const Offset(200, 598));
      await tester.pump();
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(v.offset, greaterThan(200));
      final range = controller.range.ranges.single;
      final shown = rowsOf(tester, role: MzTableRowRole.data).last.index;
      expect(range.focusRow, greaterThan(10));
      expect(range.focusRow, lessThanOrEqualTo(shown));
      await g.up();
      await tester.pumpAndSettle();
    });
  });

  group('ported from the legacy edge scroll', () {
    // Columns of 100 px, rows of 40 px under a 40 px header, in a 400 x 400
    // table: rows 0 to 8 show, 20 rows scroll 440 px.
    Offset cellAt(int row, int column) =>
        Offset(column * 100 + 50, 40 + row * 40 + 20);

    late MzTableController controller;
    late ScrollController vertical;
    late ScrollController horizontal;
    late List<MzCellFill> fills;

    setUp(() {
      fills = [];
      controller = MzTableController();
      vertical = ScrollController();
      horizontal = ScrollController();
    });
    tearDown(() {
      controller.dispose();
      vertical.dispose();
      horizontal.dispose();
    });

    Future<void> pump(
      WidgetTester tester, {
      int columns = 4,
      TextDirection direction = TextDirection.ltr,
    }) async {
      tester.view
        ..physicalSize = const Size(800, 600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 400,
                child: MzTable.builder(
                  rowCount: 20,
                  rowKey: (row) => row,
                  indexOfRowKey: (key) => key as int,
                  columns: [
                    for (var c = 0; c < columns; c++)
                      MzColumn(
                        id: 'c$c',
                        title: 'C$c',
                        width: const MzColumnWidth.fixed(100),
                        text: (i) => 'c$c/$i',
                      ),
                  ],
                  controller: controller,
                  header: const MzTableHeader(height: 40),
                  itemExtent: 40,
                  verticalDetails: ScrollableDetails.vertical(
                    controller: vertical,
                  ),
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: horizontal,
                  ),
                  selection: const MzTableSelection.cells(),
                  editing: MzTableEditing(onFill: fills.add),
                ),
              ),
            ),
          ),
        ),
      );
    }

    /// Presses at [from], moves to [to] and holds there for [frames]
    /// frames; returns the gesture, still down.
    Future<TestGesture> hold(
      WidgetTester tester,
      Offset from,
      Offset to, {
      int frames = 60,
    }) async {
      final gesture = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump();
      await gesture.moveTo(to);
      for (var i = 0; i < frames; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      return gesture;
    }

    MzCellRange range() => controller.range.ranges.single;
    double down() => vertical.position.pixels;
    double sideways() => horizontal.position.pixels;

    testWidgets('a range drag held at the bottom edge scrolls down and the '
        'range follows', (tester) async {
      await pump(tester);
      final gesture = await hold(tester, cellAt(1, 1), const Offset(150, 396));
      expect(down(), greaterThan(100));
      // The range ends at the row under the pointer, now further down.
      expect(range().anchorRow, 1);
      expect(range().focusRow, greaterThan(9));
      // Held long enough, it reaches the last row.
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(down(), vertical.position.maxScrollExtent);
      expect(range().focusRow, 19);
      // At the end of the rows the scrolling stops: no more frames.
      expect(tester.binding.transientCallbackCount, 0);
      await gesture.up();
      await tester.pump();
      expect(range(), const MzCellRange(1, 'c1', 19, 'c1'));
    });

    testWidgets('held at the top edge it scrolls back up', (tester) async {
      await pump(tester);
      vertical.jumpTo(440);
      await tester.pump();
      // Row 12 is the second row on screen now; the top edge is at y 40.
      final gesture = await hold(
        tester,
        const Offset(150, 100),
        const Offset(150, 44),
      );
      expect(down(), lessThan(340));
      expect(range().focusRow, lessThan(11));
      await gesture.up();
      await tester.pump();
    });

    testWidgets('a drag past the rows, off the table, still scrolls', (
      tester,
    ) async {
      await pump(tester);
      final gesture = await hold(tester, cellAt(1, 1), const Offset(150, 480));
      expect(down(), greaterThan(100));
      expect(range().focusRow, greaterThan(9));
      await gesture.up();
      await tester.pump();
      // Released: the scrolling stops.
      final offset = down();
      await tester.pump(const Duration(milliseconds: 16));
      expect(down(), offset);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('the fill handle held at the bottom edge scrolls and fills '
        'to the rows past it; the filled cells end selected', (tester) async {
      await pump(tester);
      final click = await tester.startGesture(
        cellAt(1, 1),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await click.up();
      await tester.pump();
      // Fill handle: bottom-right corner of cell (1, c1) = (200, 120).
      final gesture = await hold(
        tester,
        const Offset(199, 119),
        const Offset(150, 396),
      );
      expect(down(), greaterThan(100));
      await gesture.up();
      await tester.pump();
      final fill = fills.single;
      expect(fill.source, const MzCellRange(1, 'c1', 1, 'c1'));
      expect(fill.target.focusRow, greaterThan(9));
      expect(range(), fill.target);
    });

    testWidgets('a range drag held at the trailing edge scrolls the columns', (
      tester,
    ) async {
      await pump(tester, columns: 8);
      final gesture = await hold(tester, cellAt(1, 1), const Offset(396, 140));
      expect(sideways(), greaterThan(100));
      expect(range().focusColumn, isNot(anyOf('c1', 'c2', 'c3')));
      await gesture.up();
      await tester.pump();
    });

    testWidgets('right to left, the left edge scrolls the columns forward', (
      tester,
    ) async {
      await pump(tester, columns: 8, direction: TextDirection.rtl);
      final gesture = await hold(
        tester,
        const Offset(250, 140),
        const Offset(4, 140),
      );
      expect(sideways(), greaterThan(100));
      await gesture.up();
      await tester.pump();
    });

    // On desktop the horizontal scrollbar strip lies under the rows: a drag
    // held at that corner reaches the last row and column all the same.
    testWidgets(
      'a range drag held at the bottom-trailing corner follows both ways',
      (tester) async {
        await pump(tester, columns: 8);
        final gesture = await hold(
          tester,
          cellAt(1, 1),
          const Offset(396, 396),
          frames: 180,
        );
        expect(down(), vertical.position.maxScrollExtent);
        expect(sideways(), horizontal.position.maxScrollExtent);
        expect(range(), const MzCellRange(1, 'c1', 19, 'c7'));
        await gesture.up();
        await tester.pump();
        expect(range(), const MzCellRange(1, 'c1', 19, 'c7'));
      },
      variant: TargetPlatformVariant.desktop(),
    );

    testWidgets(
      'right to left, held at the bottom-left corner it follows both ways',
      (tester) async {
        await pump(tester, columns: 8, direction: TextDirection.rtl);
        // Column c1 is the second from the right in RTL.
        final gesture = await hold(
          tester,
          const Offset(250, 100),
          const Offset(4, 396),
          frames: 180,
        );
        expect(down(), vertical.position.maxScrollExtent);
        expect(sideways(), horizontal.position.maxScrollExtent);
        expect(range(), const MzCellRange(1, 'c1', 19, 'c7'));
        await gesture.up();
        await tester.pump();
      },
      variant: TargetPlatformVariant.desktop(),
    );

    testWidgets(
      'the fill handle held at the bottom-trailing corner fills to the last '
      'row',
      (tester) async {
        await pump(tester, columns: 8);
        final click = await tester.startGesture(
          cellAt(1, 1),
          kind: PointerDeviceKind.mouse,
        );
        await click.up();
        await tester.pump();
        final gesture = await hold(
          tester,
          const Offset(199, 119),
          const Offset(396, 396),
          frames: 180,
        );
        expect(sideways(), horizontal.position.maxScrollExtent);
        await gesture.up();
        await tester.pump();
        final fill = fills.single;
        expect(fill.source, const MzCellRange(1, 'c1', 1, 'c1'));
        expect(fill.target.focusRow, 19);
      },
      variant: TargetPlatformVariant.desktop(),
    );

    testWidgets('a drag away from the edges schedules no frame', (
      tester,
    ) async {
      await pump(tester);
      final gesture = await hold(
        tester,
        cellAt(1, 1),
        cellAt(4, 2),
        frames: 30,
      );
      expect(tester.binding.transientCallbackCount, 0);
      expect(range(), const MzCellRange(1, 'c1', 4, 'c2'));
      await gesture.up();
      await tester.pump();
    });

    testWidgets(
      'high velocityScalar clamps duration >= 1ms and stopAutoScroll/dispose '
      'mid-animation never throws (#85)',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              height: 100,
              child: ListView.builder(
                controller: controller,
                itemExtent: 40,
                itemCount: 40,
                itemBuilder: (_, i) => Text('Item $i'),
              ),
            ),
          ),
        );
        final scroller = MzEdgeAutoScroller(
          position: () => controller.hasClients ? controller.position : null,
          viewport: () => const Rect.fromLTWH(0, 0, 200, 100),
          velocityScalar: 5000,
        )..startAutoScrollIfNecessary(const Rect.fromLTWH(0, 95, 200, 20));
        await tester.pump(const Duration(milliseconds: 5));
        scroller.stopAutoScroll();
        await tester.pumpAndSettle();
        // Rapid stop + restart during an in-flight animateTo must not let the
        // stale epoch clobber the new scroll session.
        final slow = MzEdgeAutoScroller(
          position: () => controller.hasClients ? controller.position : null,
          viewport: () => const Rect.fromLTWH(0, 0, 200, 100),
          velocityScalar: 20,
        )..startAutoScrollIfNecessary(const Rect.fromLTWH(0, 95, 200, 20));
        await tester.pump(const Duration(milliseconds: 10));
        slow
          ..stopAutoScroll()
          ..startAutoScrollIfNecessary(const Rect.fromLTWH(0, 95, 200, 20));
        await tester.pump(const Duration(milliseconds: 20));
        expect(slow.scrolling, isTrue);
        slow.stopAutoScroll();
        await tester.pumpAndSettle();
        // Also test start -> immediate unmount mid-animation.
        scroller.startAutoScrollIfNecessary(
          const Rect.fromLTWH(0, 90, 200, 10),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'auto scroller handles null position, boundary stall, and position swap',
      (tester) async {
        // 1. Null position and null viewport -> immediate stop without error.
        final detached = MzEdgeAutoScroller(
          position: () => null,
          viewport: () => const Rect.fromLTWH(0, 0, 200, 100),
        )..startAutoScrollIfNecessary(const Rect.fromLTWH(0, 95, 200, 10));
        expect(detached.scrolling, isFalse);

        final c1 = ScrollController();
        final c2 = ScrollController();
        final c3 = ScrollController();
        addTearDown(c1.dispose);
        addTearDown(c2.dispose);
        addTearDown(c3.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Column(
              children: [
                SizedBox(
                  height: 100,
                  child: ListView.builder(
                    controller: c1,
                    itemExtent: 40,
                    itemCount: 10,
                    itemBuilder: (_, i) => Text('A$i'),
                  ),
                ),
                SizedBox(
                  height: 100,
                  child: ListView.builder(
                    controller: c2,
                    itemExtent: 40,
                    itemCount: 10,
                    itemBuilder: (_, i) => Text('B$i'),
                  ),
                ),
                SizedBox(
                  height: 100,
                  child: ListView.builder(
                    controller: c3,
                    physics: const NeverScrollableScrollPhysics(),
                    itemExtent: 40,
                    itemCount: 10,
                    itemBuilder: (_, i) => Text('C$i'),
                  ),
                ),
              ],
            ),
          ),
        );

        final noViewport = MzEdgeAutoScroller(
          position: () => c1.hasClients ? c1.position : null,
          viewport: () => null,
        )..startAutoScrollIfNecessary(const Rect.fromLTWH(0, 95, 200, 10));
        expect(noViewport.scrolling, isFalse);

        // 2. Position already at maxScrollExtent -> pixels unchanged -> stops.
        c1.jumpTo(c1.position.maxScrollExtent);
        await tester.pump();
        final atEdge = MzEdgeAutoScroller(
          position: () => c1.hasClients ? c1.position : null,
          viewport: () => const Rect.fromLTWH(0, 0, 200, 100),
          velocityScalar: 500,
        )..startAutoScrollIfNecessary(const Rect.fromLTWH(0, 95, 200, 10));
        await tester.pumpAndSettle();
        expect(atEdge.scrolling, isFalse);

        // 2b. animateTo finishes without moving pixels (scroll interrupted
        // immediately by jumpTo(0)) -> hits pixels == at.pixels stop branch.
        final stalled = MzEdgeAutoScroller(
          position: () => c3.hasClients ? c3.position : null,
          viewport: () => const Rect.fromLTWH(0, 0, 200, 100),
          velocityScalar: 500,
        )..startAutoScrollIfNecessary(const Rect.fromLTWH(0, 95, 200, 10));
        c3.jumpTo(0);
        await tester.pumpAndSettle();
        expect(stalled.scrolling, isFalse);

        // 3. Position swaps mid-scroll -> !identical(position(), at) stops.
        c1.jumpTo(0);
        await tester.pump();
        var useSecond = false;
        final swapped = MzEdgeAutoScroller(
          position: () => useSecond
              ? (c2.hasClients ? c2.position : null)
              : (c1.hasClients ? c1.position : null),
          viewport: () => const Rect.fromLTWH(0, 0, 200, 100),
          velocityScalar: 200,
        )..startAutoScrollIfNecessary(const Rect.fromLTWH(0, 95, 200, 10));
        await tester.pump(const Duration(milliseconds: 5));
        useSecond = true;
        await tester.pumpAndSettle();
        expect(swapped.scrolling, isFalse);
      },
    );

    testWidgets(
      'stopAutoScroll cancels an in-flight step animation immediately so '
      'scroll offset freezes mid-step with zero trailing frames',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              height: 100,
              child: ListView.builder(
                controller: controller,
                itemExtent: 40,
                itemCount: 40,
                itemBuilder: (_, i) => Text('Item $i'),
              ),
            ),
          ),
        );
        // velocityScalar: 5 -> 200ms step for 20px.
        final scroller = MzEdgeAutoScroller(
          position: () => controller.hasClients ? controller.position : null,
          viewport: () => const Rect.fromLTWH(0, 0, 200, 100),
          velocityScalar: 5,
        )..startAutoScrollIfNecessary(const Rect.fromLTWH(0, 95, 200, 20));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final midOffset = controller.offset;
        expect(midOffset, greaterThan(0));
        expect(midOffset, lessThan(20));

        // Stopping mid-step must cancel the in-flight DrivenScrollActivity
        // immediately rather than letting it finish the remaining 150ms.
        scroller.stopAutoScroll();
        expect(scroller.scrolling, isFalse);
        expect(tester.binding.transientCallbackCount, 0);
        await tester.pump(const Duration(milliseconds: 200));
        expect(controller.offset, midOffset);
      },
    );

    testWidgets(
      'unmounting table under MzTableHorizontalScroll or standalone while '
      'column-drag edge auto-scroll is in flight throws zero exceptions',
      (tester) async {
        // 1. Under MzTableHorizontalScroll (previously crashed in both debug
        // and release with Null check operator used on a null value).
        final columns = testColumns(more: 20);
        final plan = MzColumnPlan(columns);
        await pumpApp(
          tester,
          MzTableHorizontalScroll(
            plans: [plan],
            child: MzTable.builder(
              rowCount: 20,
              columns: columns,
              columnReordering: MzColumnReordering(onReorder: (_) {}),
            ),
          ),
        );
        final g1 = await tester.startGesture(
          const Offset(150, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g1.moveTo(const Offset(400, 15));
        await tester.pump();
        await g1.moveTo(const Offset(790, 15));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 5));
        expect(tester.binding.transientCallbackCount, greaterThan(0));

        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
        await g1.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 2. Standalone MzTable (previously asserted "Looking up a deactivated
        // widget's ancestor is unsafe").
        final h = ScrollController();
        addTearDown(h.dispose);
        await pumpApp(
          tester,
          MzTable.builder(
            rowCount: 20,
            columns: testColumns(more: 20),
            horizontalDetails: ScrollableDetails.horizontal(controller: h),
            columnReordering: MzColumnReordering(onReorder: (_) {}),
          ),
        );
        final g2 = await tester.startGesture(
          const Offset(150, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g2.moveTo(const Offset(400, 15));
        await tester.pump();
        await g2.moveTo(const Offset(790, 15));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 5));
        expect(tester.binding.transientCallbackCount, greaterThan(0));

        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
        await g2.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'cancelling column drag via didUpdateWidget (removing columnReordering '
      'or hiding dragged column) while edge auto-scroll is in flight never '
      'dispatches ScrollEndNotification during build',
      (tester) async {
        final phasesDuringEnd = <SchedulerPhase>[];
        var enableReorder = true;
        var hideName = false;
        late StateSetter rebuild;

        List<MzColumnNode> buildCols() => [
          for (final c in testColumns(more: 20).whereType<MzColumn>())
            if (c.id == 'name' && hideName) c.copyWith(hidden: true) else c,
        ];

        final h = ScrollController();
        addTearDown(h.dispose);
        await pumpApp(
          tester,
          NotificationListener<ScrollEndNotification>(
            onNotification: (_) {
              phasesDuringEnd.add(SchedulerBinding.instance.schedulerPhase);
              return false;
            },
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTable.builder(
                  rowCount: 20,
                  columns: buildCols(),
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: h,
                  ),
                  columnReordering: enableReorder
                      ? MzColumnReordering(onReorder: (_) {})
                      : null,
                );
              },
            ),
          ),
        );

        // 1. Remove columnReordering while edge auto-scroll is in flight.
        final g1 = await tester.startGesture(
          const Offset(150, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g1.moveTo(const Offset(400, 15));
        await tester.pump();
        await g1.moveTo(const Offset(790, 15));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 5));
        phasesDuringEnd.clear();

        rebuild(() => enableReorder = false);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          phasesDuringEnd,
          isNot(contains(SchedulerPhase.persistentCallbacks)),
          reason:
              'didUpdateWidget -> cancelMove must not dispatch '
              'ScrollEndNotification during build/layout',
        );
        await g1.up();
        await tester.pumpAndSettle();

        // 2. Hide dragged column while edge auto-scroll is in flight.
        h.jumpTo(0);
        rebuild(() => enableReorder = true);
        await tester.pumpAndSettle();

        final g2 = await tester.startGesture(
          const Offset(150, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g2.moveTo(const Offset(400, 15));
        await tester.pump();
        await g2.moveTo(const Offset(790, 15));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 5));
        phasesDuringEnd.clear();

        rebuild(() => hideName = true);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          phasesDuringEnd,
          isNot(contains(SchedulerPhase.persistentCallbacks)),
          reason:
              'hiding the dragged column in didUpdateWidget must not dispatch '
              'ScrollEndNotification during build/layout',
        );
        await g2.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'releasing cell-range or fill-handle press drag stops in-flight edge '
      'auto-scroll animation immediately',
      (tester) async {
        await pump(tester);
        // 1. Cell-range drag held at bottom edge, then released mid-step.
        final rangeDrag = await tester.startGesture(
          cellAt(1, 1),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await rangeDrag.moveTo(const Offset(150, 220));
        await tester.pump();
        await rangeDrag.moveTo(const Offset(150, 396));
        await tester.pump();
        // Advance 8ms into a 20ms auto-scroll step so animateTo is in flight.
        await tester.pump(const Duration(milliseconds: 8));
        expect(vertical.position.activity, isA<DrivenScrollActivity>());
        final rangeMidOffset = down();
        expect(rangeMidOffset, greaterThan(0));

        await rangeDrag.up();
        expect(
          vertical.position.activity,
          isA<IdleScrollActivity>(),
          reason:
              'rowPressDragEnd must stop in-flight press auto-scroll before '
              'clearing _pressRow',
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(down(), rangeMidOffset);

        // 2. Fill-handle drag held at bottom edge, then released mid-step.
        vertical.jumpTo(0);
        await tester.pump();
        final click = await tester.startGesture(
          cellAt(1, 1),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await click.up();
        await tester.pump();
        final fillDrag = await tester.startGesture(
          const Offset(199, 119),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await fillDrag.moveTo(const Offset(150, 220));
        await tester.pump();
        await fillDrag.moveTo(const Offset(150, 396));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 8));
        expect(vertical.position.activity, isA<DrivenScrollActivity>());
        final fillMidOffset = down();
        expect(fillMidOffset, greaterThan(0));

        await fillDrag.up();
        expect(
          vertical.position.activity,
          isA<IdleScrollActivity>(),
          reason:
              'releasing a fill-handle drag must cancel in-flight auto-scroll '
              'immediately',
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(down(), fillMidOffset);
      },
    );
  });
}
