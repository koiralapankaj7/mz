import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';

import '../support/edit_harness.dart';
import '../support/table_harness.dart';

void main() {
  group('mz table horizontal scroll', () {
    group('the scroll (MzCellRowSync)', () {
      testWidgets('a ruler of the app and the shared bar scroll with the '
          'rows', (tester) async {
        final scroll = _controller();
        final plan = MzColumnPlan(_cells('r', width: 150));
        await tester.pumpWidget(
          _host(
            MzTableHorizontalScroll(
              plans: [plan],
              controller: scroll,
              scrollbar: true,
              child: Column(
                children: [
                  MzTableRow(plan: plan, height: 40),
                  MzTableRow.cells(
                    plan: plan,
                    height: 20,
                    cellBuilder: (_, column) => Text('ruler ${column.id}'),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        );
        scroll.jumpTo(120);
        await tester.pump();
        expect(scroll.offset, 120);
        expect(_x(tester, 'r-c1'), 30);
        expect(_x(tester, 'ruler r-c1'), 30);
        // The shared bar is the scroll's: its thumb moved.
        expect(
          find.byWidgetPredicate((w) => w is RawScrollbar),
          findsOneWidget,
        );
        scroll.jumpTo(0);
        await tester.pump();
        expect(_x(tester, 'ruler r-c1'), 150);
      });

      testWidgets('one position: listeners hear a jump once', (tester) async {
        final scroll = _controller();
        final plan = MzColumnPlan(_cells('a', count: 20));
        await tester.pumpWidget(
          _host(
            MzTableHorizontalScroll(
              plans: [plan],
              controller: scroll,
              child: Column(
                children: [
                  for (var i = 0; i < 3; i++)
                    MzTableRow(plan: plan, index: i, height: 40),
                ],
              ),
            ),
          ),
        );
        var heard = 0;
        scroll
          ..addListener(() => heard++)
          ..jumpTo(300);
        expect(heard, 1);
        await tester.pump();
        expect(
          tester.widgetList(find.text('a-c4')).length,
          3,
          reason: 'every row shows the column',
        );
        for (final element in find.text('a-c4').evaluate()) {
          expect(
            tester.getTopLeft(find.byWidget(element.widget).first).dx,
            100,
          );
        }
        scroll.jumpTo(50);
        expect(heard, 2);
      });

      testWidgets('a table under the scroll takes a shrunk range at once', (
        tester,
      ) async {
        final scroll = _controller();
        var minimized = false;
        var rows = 8;
        late StateSetter setOuter;
        List<MzColumnNode> columns() => [
          for (var c = 0; c < 3; c++)
            MzColumn(
              id: 'c$c',
              width: const MzColumnWidth.fixed(150),
              text: (row) => 'c$c $row',
            ),
          MzColumn(
            id: 'last',
            width: const MzColumnWidth.resizable(300),
            minimized: minimized,
            text: (row) => 'last $row',
          ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  height: 400,
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      setOuter = setState;
                      final shown = columns();
                      return MzTableHorizontalScroll(
                        plans: [MzColumnPlan(shown)],
                        controller: scroll,
                        child: MzTable.builder(
                          rowCount: rows,
                          rowKey: (i) => i,
                          itemExtent: 30,
                          columns: shown,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pump();
        expect(scroll.offset, 350);
        // New rows, and the last column minimized (the range 256 shorter),
        // in one frame.
        setOuter(() {
          rows = 7;
          minimized = true;
        });
        await tester.pump();
        expect(scroll.position.maxScrollExtent, 94);
        expect(scroll.offset, 94);
        await tester.pump(const Duration(milliseconds: 200));
        expect(scroll.offset, 94);
      });
    });

    group('the range (sync target)', () {
      Widget rows(
        ScrollController scroll, {
        required int count,
        required double width,
      }) {
        final plan = MzColumnPlan(_cells('t', count: 10, width: width));
        return _host(
          MzTableHorizontalScroll(
            plans: [plan],
            controller: scroll,
            child: Column(
              children: [
                for (var r = 0; r < count; r++)
                  MzTableRow(key: ValueKey(r), plan: plan, height: 40),
              ],
            ),
          ),
        );
      }

      testWidgets('a jump past the end, then wider rows and a new row', (
        tester,
      ) async {
        final scroll = _controller();
        await tester.pumpWidget(rows(scroll, count: 2, width: 200));
        // The rows scroll to 1600 at most: a jump past it settles there.
        scroll.jumpTo(3000);
        await tester.pumpAndSettle();
        expect(scroll.offset, 1600);
        expect(tester.getTopLeft(find.text('t-c8').first).dx, 0);

        // Wider columns later: the rows stay.
        await tester.pumpWidget(rows(scroll, count: 2, width: 400));
        expect(scroll.offset, 1600);

        // A row that comes later starts where the rows are.
        await tester.pumpWidget(rows(scroll, count: 3, width: 400));
        expect(scroll.offset, 1600);
        expect(
          [
            for (final e in find.text('t-c4').evaluate())
              tester.getTopLeft(find.byElementPredicate((x) => x == e)).dx,
          ],
          [0, 0, 0],
        );
      });

      testWidgets('rows narrower than their scroll offset keep the rows '
          'still', (tester) async {
        final scroll = _controller();
        await tester.pumpWidget(rows(scroll, count: 2, width: 100));
        scroll.jumpTo(300);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(scroll.offset, 300);

        await tester.pumpWidget(rows(scroll, count: 2, width: 30));
        await tester.pumpAndSettle();
        expect(scroll.offset, 0);

        var moved = 0;
        void count() => moved++;
        scroll.addListener(count);
        addTearDown(() => scroll.removeListener(count));
        await tester.pumpWidget(rows(scroll, count: 3, width: 30));
        await tester.pump(const Duration(milliseconds: 16));
        expect(scroll.offset, 0);
        expect(moved, 0, reason: 'nothing scrolled');
      });
    });

    group('rows (sync rows)', () {
      Widget row(String prefix, MzColumnPlan plan) =>
          MzTableRow(plan: plan, height: 40);

      testWidgets('a jump and a drag of one row move every row', (
        tester,
      ) async {
        final scroll = _controller();
        MzColumnPlan plan(String p) => MzColumnPlan(
          _cells(
            p,
            leading: MzColumn(
              id: '$p-L',
              pin: MzColumnPin.leading,
              width: const MzColumnWidth.fixed(60),
              cellBuilder: (_, _) => Text('$p-L'),
            ),
          ),
        );
        final plans = [plan('A'), plan('B'), plan('C')];
        await tester.pumpWidget(
          _host(
            MzTableHorizontalScroll(
              plans: plans,
              controller: scroll,
              child: Column(
                children: [
                  row('A', plans[0]),
                  row('B', plans[1]),
                  row('C', plans[2]),
                ],
              ),
            ),
          ),
        );
        final before = _x(tester, 'A-c0');
        scroll.jumpTo(150);
        await tester.pump();
        for (final p in ['A', 'B', 'C']) {
          expect(_x(tester, '$p-c0'), before - 150, reason: 'row $p');
          // The pinned column stays.
          expect(_x(tester, '$p-L'), 0, reason: 'row $p');
        }
        // A drag on row B moves all three.
        await tester.dragFrom(const Offset(300, 60), const Offset(-50, 0));
        await tester.pumpAndSettle();
        expect(scroll.offset, greaterThan(150));
        for (final p in ['A', 'B', 'C']) {
          expect(_x(tester, '$p-c0'), 60 - scroll.offset, reason: 'row $p');
        }
      });

      testWidgets('a row moved under another scroll takes its offset', (
        tester,
      ) async {
        final a = _controller();
        final b = _controller();
        final plan = MzColumnPlan(_cells('m'));
        Widget under(ScrollController controller) => _host(
          MzTableHorizontalScroll(
            key: ValueKey(controller),
            plans: [plan],
            controller: controller,
            child: MzTableRow(plan: plan, height: 40),
          ),
        );
        await tester.pumpWidget(under(a));
        a.jumpTo(100);
        await tester.pump();
        expect(_x(tester, 'm-c1'), 0);
        await tester.pumpWidget(under(b));
        expect(a.hasClients, isFalse);
        expect(b.offset, 0);
        expect(_x(tester, 'm-c1'), 100);
      });
    });

    group('animateTo (sync animate)', () {
      // Ten 200 px columns in 400 px: maxScrollExtent 1600.
      Future<ScrollController> pumpRows(WidgetTester tester) async {
        final scroll = _controller();
        final plan = MzColumnPlan(_cells('n', count: 10, width: 200));
        await tester.pumpWidget(
          _host(
            MzTableHorizontalScroll(
              plans: [plan],
              controller: scroll,
              child: Column(
                children: [
                  MzTableRow(plan: plan, height: 40),
                  MzTableRow(plan: plan, height: 40),
                ],
              ),
            ),
          ),
        );
        return scroll;
      }

      testWidgets('a touch on a row stops animateTo', (tester) async {
        final scroll = await pumpRows(tester);
        var done = false;
        unawaited(
          scroll
              .animateTo(
                1000,
                duration: const Duration(milliseconds: 200),
                curve: Curves.linear,
              )
              .then((_) => done = true),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final gesture = await tester.startGesture(const Offset(100, 20));
        await tester.pump(const Duration(milliseconds: 16));
        final atTouch = scroll.offset;
        expect(atTouch, greaterThan(0));
        expect(atTouch, lessThan(1000));
        await tester.pump(const Duration(milliseconds: 100));
        expect(scroll.offset, atTouch);
        expect(done, isTrue);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(scroll.offset, atTouch);
      });

      testWidgets('a drag after a resting touch ends animateTo and scrolls', (
        tester,
      ) async {
        final scroll = await pumpRows(tester);
        var done = false;
        unawaited(
          scroll
              .animateTo(
                1000,
                duration: const Duration(seconds: 1),
                curve: Curves.linear,
              )
              .then((_) => done = true),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final gesture = await tester.startGesture(const Offset(200, 20));
        // The finger rests one frame before it passes the touch slop.
        await tester.pump(const Duration(milliseconds: 16));
        expect(done, isTrue);
        await gesture.moveBy(const Offset(-30, 0));
        await tester.pump(const Duration(milliseconds: 16));
        final a = scroll.offset;
        await gesture.moveBy(const Offset(-50, 0));
        await tester.pump(const Duration(milliseconds: 16));
        final b = scroll.offset;
        expect(b - a, closeTo(50, 1));
        // The other row follows the drag: one offset.
        final cells = find.text('n-c3').evaluate().toList();
        expect(cells, hasLength(2));
        await gesture.up();
        await tester.pumpAndSettle();
      });

      testWidgets('animateTo past the end stays within the extent', (
        tester,
      ) async {
        final scroll = await pumpRows(tester);
        expect(scroll.position.maxScrollExtent, 1600);
        final seen = <double>[];
        scroll.addListener(() => seen.add(scroll.offset));
        var done = false;
        unawaited(
          scroll
              .animateTo(
                5000,
                duration: const Duration(milliseconds: 100),
                curve: Curves.linear,
              )
              .then((_) => done = true),
        );
        await tester.pumpAndSettle();
        expect(seen, isNotEmpty);
        expect(seen.where((v) => v > 1600), isEmpty);
        expect(scroll.offset, 1600);
        expect(done, isTrue);
      });

      testWidgets('animateTo before the start stays within the extent', (
        tester,
      ) async {
        final scroll = await pumpRows(tester);
        scroll.jumpTo(400);
        await tester.pump();
        final seen = <double>[];
        scroll.addListener(() => seen.add(scroll.offset));

        scroll.animateTo(
          -2000,
          duration: const Duration(milliseconds: 100),
          curve: Curves.linear,
        );
        await tester.pumpAndSettle();
        expect(seen.where((v) => v < 0), isEmpty);
        expect(scroll.offset, 0);
      });

      testWidgets('an animateTo started by a listener on the last frame runs', (
        tester,
      ) async {
        final scroll = await pumpRows(tester);
        var chained = false;
        var secondDone = false;
        void chain() {
          if (chained || scroll.offset != 200) return;
          chained = true;
          unawaited(
            scroll
                .animateTo(
                  800,
                  duration: const Duration(milliseconds: 100),
                  curve: Curves.linear,
                )
                .then((_) => secondDone = true),
          );
        }

        scroll
          ..addListener(chain)
          ..animateTo(
            200,
            duration: const Duration(milliseconds: 100),
            curve: Curves.linear,
          );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(chained, isTrue);
        expect(secondDone, isFalse);
        await tester.pump(const Duration(milliseconds: 50));
        expect(scroll.offset, greaterThan(200));
        await tester.pumpAndSettle();
        expect(secondDone, isTrue);
        expect(scroll.offset, 800);
      });

      testWidgets('a jump ends a running animateTo (hover sync)', (
        tester,
      ) async {
        final scroll = await pumpRows(tester);
        var done = false;
        unawaited(
          scroll
              .animateTo(
                1000,
                duration: const Duration(milliseconds: 300),
                curve: Curves.linear,
              )
              .then((_) => done = true),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        scroll.jumpTo(10);
        await tester.pump(const Duration(milliseconds: 50));
        expect(done, isTrue);
        expect(scroll.offset, 10);
      });

      testWidgets('animateTo ends when the rows leave (hover sync)', (
        tester,
      ) async {
        final scroll = await pumpRows(tester);
        var done = false;
        unawaited(
          scroll
              .animateTo(
                1000,
                duration: const Duration(milliseconds: 300),
                curve: Curves.linear,
              )
              .then((_) => done = true),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpWidget(const SizedBox());
        expect(done, isTrue);
      });
    });

    group('tables joining and leaving (sliver table sync)', () {
      List<MzColumnNode> columns(String table) => [
        for (var c = 0; c < 6; c++)
          MzColumn(
            id: 'c$c',
            headerBuilder: (_) => Text('Col $c'),
            width: const MzColumnWidth.fixed(150),
            cellBuilder: (_, cell) => Text('$table${cell.row}-$c'),
          ),
      ];

      testWidgets('two tables under one scroll; one leaves and scrolls on its '
          'own from where it was', (tester) async {
        final scroll = _controller();
        final a = columns('a');
        final b = columns('b');
        final bKey = GlobalKey();
        Widget table(List<MzColumnNode> columns, {Key? key}) => MzTable.builder(
          key: key,
          rowCount: 5,
          rowKey: (i) => i,
          columns: columns,
        );
        Widget app({required bool linked}) => MaterialApp(
          home: Scaffold(
            body: MzTableTheme(
              data: _style,
              child: SizedBox(
                width: 400,
                child: MzTableHorizontalScroll(
                  plans: [MzColumnPlan(a), MzColumnPlan(b)],
                  controller: scroll,
                  child: Column(
                    children: [
                      Expanded(child: table(a)),
                      Expanded(
                        child: linked
                            ? table(b, key: bKey)
                            : MzTableHorizontalScroll.none(
                                child: table(b, key: bKey),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(app(linked: true));

        // A drag on one table's row moves the other's rows and header.
        await tester.drag(find.text('b2-1'), const Offset(-300, 0));
        await tester.pumpAndSettle();
        expect(scroll.offset, greaterThan(0));
        expect(_x(tester, 'a0-3'), _x(tester, 'b0-3'));
        expect(
          tester.getTopLeft(find.text('Col 3').first).dx,
          tester.getTopLeft(find.text('Col 3').last).dx,
        );

        scroll.jumpTo(0);
        await tester.pump();
        expect(_x(tester, 'a0-0'), _x(tester, 'b0-0'));
        expect(_x(tester, 'a0-0'), 0);

        // A table that leaves the scroll scrolls on its own, from where it
        // was.
        scroll.jumpTo(120);
        await tester.pump();
        await tester.pumpWidget(app(linked: false));
        expect(_x(tester, 'b0-1'), 150 - 120);
        await tester.drag(find.text('b2-1'), const Offset(300, 0));
        await tester.pumpAndSettle();
        expect(_x(tester, 'b0-1'), 150);
        expect(_x(tester, 'a0-1'), 150 - 120);
        // Its header goes with its rows.
        expect(tester.getTopLeft(find.text('Col 1').last).dx, 150);

        // The tables never dispose a controller they were given.
        await tester.pumpWidget(const SizedBox());
        expect(scroll.hasClients, isFalse);
      });

      testWidgets('horizontal-dominant trackpad/wheel signal inside '
          'MzTableHorizontalScroll scrolls horizontally without moving the '
          'inner vertical scroll view', (tester) async {
        final hCtrl = _controller();
        final vCtrl = _controller();
        final cols = columns('a');
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MzTableTheme(
                data: _style,
                child: SizedBox(
                  width: 400,
                  height: 200,
                  child: MzTableHorizontalScroll(
                    plans: [MzColumnPlan(cols)],
                    controller: hCtrl,
                    child: MzTable.builder(
                      rowCount: 40,
                      rowKey: (i) => i,
                      columns: cols,
                      itemExtent: 36,
                      verticalDetails: ScrollableDetails.vertical(
                        controller: vCtrl,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final center = tester.getCenter(find.byType(MzTable));
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        tester.binding.handlePointerEvent(pointer.hover(center));
        tester.binding.handlePointerEvent(pointer.scroll(const Offset(60, 12)));
        await tester.pumpAndSettle();
        expect(hCtrl.offset, greaterThan(0));
        expect(vCtrl.offset, 0);
      });

      testWidgets('a sliver table under the scroll as the box table is', (
        tester,
      ) async {
        final scroll = _controller();
        final a = columns('a');
        final b = columns('b');
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                child: MzTableHorizontalScroll(
                  plans: [MzColumnPlan(a), MzColumnPlan(b)],
                  controller: scroll,
                  child: Column(
                    children: [
                      Expanded(
                        child: CustomScrollView(
                          slivers: [
                            MzSliverTable.builder(rowCount: 5, columns: a),
                          ],
                        ),
                      ),
                      Expanded(child: MzTable.builder(rowCount: 5, columns: b)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        scroll.jumpTo(200);
        await tester.pump();
        expect(_x(tester, 'a1-2'), 300 - 200);
        expect(_x(tester, 'b1-2'), 300 - 200);
      });

      // The swap tests: a table moved under the scroll after its first
      // build, or out of it, keeps its header with its rows.
      List<MzColumnNode> painted() => [
        for (var c = 0; c < 10; c++)
          MzColumn(
            id: c,
            title: 'C$c',
            width: const MzColumnWidth.fixed(100),
            text: (row) => 'r$row c$c',
          ),
      ];

      double c3(WidgetTester tester) => textRect(tester, headerRow(), 3)!.left;

      Future<void> pump(WidgetTester tester, Widget table) async {
        tester.view
          ..physicalSize = const Size(600, 400)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: table)));
      }

      testWidgets('a scroll given after the first build moves the header '
          'too', (tester) async {
        final scroll = _controller();
        final key = GlobalKey();
        MzTableVicinity? tapped;
        final columns = painted();
        Widget table() => MzTable.builder(
          key: key,
          rowCount: 20,
          columns: columns,
          itemExtent: 30,
          gestures: MzTableGestures(
            onRowTap: (d) {
              tapped = MzTableVicinity(row: d.index, column: d.column!);
              return .forwarded;
            },
          ),
        );
        await pump(tester, table());
        // Header cell text of C3 starts at 300 + 8 (padding).
        expect(c3(tester), 308);
        await pump(
          tester,
          MzTableHorizontalScroll(
            plans: [MzColumnPlan(columns)],
            controller: scroll,
            child: table(),
          ),
        );
        scroll.jumpTo(200);
        await tester.pump();
        // The rows moved: x = 150 is now in column 3 (300..400 - 200).
        await tester.tapAt(Offset(150, tester.getCenter(dataRow(0)).dy));
        await tester.pump(const Duration(milliseconds: 500));
        expect(tapped?.column, 3, reason: 'the rows follow the new scroll');
        // The header shows the same offset as the rows.
        expect(c3(tester), 108);
      });

      testWidgets("a scroll dropped for the table's own: the header follows "
          'the sideways scroll', (tester) async {
        final scroll = _controller();
        final horizontal = _controller();
        final key = GlobalKey();
        final columns = painted();
        Widget table() => MzTable.builder(
          key: key,
          rowCount: 20,
          columns: columns,
          itemExtent: 30,
          horizontalDetails: ScrollableDetails.horizontal(
            controller: horizontal,
          ),
        );
        await pump(
          tester,
          MzTableHorizontalScroll(
            plans: [MzColumnPlan(columns)],
            controller: scroll,
            child: table(),
          ),
        );
        expect(horizontal.hasClients, isFalse);
        await pump(tester, table());
        horizontal.jumpTo(200);
        await tester.pump();
        expect(c3(tester), 108);
      });

      testWidgets('a scroll given while scrolled sideways: header and rows '
          'stay together', (tester) async {
        final scroll = _controller();
        final horizontal = _controller();
        final key = GlobalKey();
        MzTableVicinity? tapped;
        final columns = painted();
        Widget table() => MzTable.builder(
          key: key,
          rowCount: 20,
          columns: columns,
          itemExtent: 30,
          horizontalDetails: ScrollableDetails.horizontal(
            controller: horizontal,
          ),
          gestures: MzTableGestures(
            onRowTap: (d) {
              tapped = MzTableVicinity(row: d.index, column: d.column!);
              return .forwarded;
            },
          ),
        );
        await pump(tester, table());
        horizontal.jumpTo(200);
        await tester.pump();
        expect(c3(tester), 108);
        await pump(
          tester,
          MzTableHorizontalScroll(
            plans: [MzColumnPlan(columns)],
            controller: scroll,
            child: table(),
          ),
        );
        await tester.pump();
        await tester.tapAt(Offset(150, tester.getCenter(dataRow(0)).dy));
        await tester.pump(const Duration(milliseconds: 500));
        // The shared offset is the source (0 here): rows and header show it
        // together.
        expect((tapped?.column, c3(tester)), (1, 308.0));
      });
    });
  });

  group('bar', () {
    testWidgets("a stand-alone strip takes the table theme's pinned lines", (
      tester,
    ) async {
      await tester.pumpWidget(_m1Host(const MzTableScrollbars()));
      // The strip below the 40px row: room for the hovered thumb and its
      // margins, as a table's strip.
      expect(tester.getSize(_scroll), const Size(400, 52));
      // The theme's pin shadow and pinned line, down the strip.
      expect(_stripCalls(tester), [
        (#drawRect, const Rect.fromLTWH(60, 40, 3, 12)),
        (#drawRect, const Rect.fromLTWH(337, 40, 3, 12)),
        (#drawLine, const Rect.fromLTRB(59.5, 40, 59.5, 52)),
        (#drawLine, const Rect.fromLTRB(340.5, 40, 340.5, 52)),
      ]);

      await tester.pumpWidget(
        _m1Host(
          const MzTableScrollbars(
            gutterLines: false,
            gutterColor: Color(0xFF0000FF),
          ),
        ),
      );
      // The gutter colour, and no pinned edges.
      expect(_stripCalls(tester), [
        (#drawRect, const Rect.fromLTWH(0, 40, 400, 12)),
      ]);
    });

    testWidgets('no strip while the plan fits', (tester) async {
      final narrow = MzColumnPlan([
        MzColumn(
          id: 'only',
          width: const MzColumnWidth.fixed(100),
          cellBuilder: (_, _) => const SizedBox(),
        ),
      ]);
      await tester.pumpWidget(_m1Host(const MzTableScrollbars(), plan: narrow));
      expect(tester.getSize(_scroll), const Size(400, 40));
    });

    testWidgets('the track is off the pinned columns', (tester) async {
      final scroll = _m1Controller();
      await tester.pumpWidget(
        _m1Host(
          const MzTableScrollbars(thumbVisibility: true),
          controller: scroll,
        ),
      );
      await tester.pumpAndSettle();
      expect(_thumb(tester).left, moreOrLessEquals(60));
      expect(_thumb(tester).bottom, lessThanOrEqualTo(52));
      expect(_thumb(tester).top, greaterThanOrEqualTo(40));
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      expect(_thumb(tester).right, moreOrLessEquals(340));
    });

    testWidgets('right to left, the track is off the mirrored pins', (
      tester,
    ) async {
      final scroll = _m1Controller();
      await tester.pumpWidget(
        _m1Host(
          const MzTableScrollbars(thumbVisibility: true),
          controller: scroll,
          textDirection: TextDirection.rtl,
        ),
      );
      await tester.pumpAndSettle();
      expect(_thumb(tester).right, moreOrLessEquals(340));
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      expect(_thumb(tester).left, moreOrLessEquals(60));
    });

    testWidgets('a whole-width track spans the pinned columns', (tester) async {
      final scroll = _m1Controller();
      await tester.pumpWidget(
        _m1Host(
          const MzTableScrollbars(
            thumbVisibility: true,
            horizontalSpan: MzScrollbarSpan.table,
          ),
          controller: scroll,
        ),
      );
      await tester.pumpAndSettle();
      expect(_thumb(tester).left, moreOrLessEquals(0));
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      expect(_thumb(tester).right, moreOrLessEquals(400));
    });
  });

  group('linked', () {
    testWidgets('two groups of MzTableRows share one scroll', (tester) async {
      final scroll = _m2Scroll();
      final top = MzColumnPlan(_columns('a'));
      final bottom = MzColumnPlan(_columns('b'));
      Widget group(MzColumnPlan plan) => Column(
        children: [
          for (var i = 0; i < 5; i++)
            MzTableRow(plan: plan, index: i, height: 40),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MzTableTheme(
            data: _m2Style,
            child: SizedBox(
              width: 400,
              child: MzTableHorizontalScroll(
                plans: [top, bottom],
                controller: scroll,
                child: Column(children: [group(top), group(bottom)]),
              ),
            ),
          ),
        ),
      );

      // Dragging a row of the first group scrolls both groups.
      await tester.drag(find.text('a1-0'), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      expect(_cellX(tester, 'b', 3, 2), _cellX(tester, 'a', 0, 2));
      expect(_cellX(tester, 'b', 3, 2), 300 - scroll.offset);

      scroll.jumpTo(100);
      await tester.pump();
      expect(_cellX(tester, 'a', 2, 1), 50);
      expect(_cellX(tester, 'b', 4, 1), 50);
    });

    testWidgets('two tables under one scroll scroll together', (tester) async {
      final scroll = _m2Scroll();
      final aColumns = _columns('a');
      final bColumns = _columns('b');
      Widget table(List<MzColumnNode> columns) => MzTableTheme.merge(
        data: _m2Style,
        child: MzTable.builder(rowCount: 5, rowKey: (i) => i, columns: columns),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: MzTableHorizontalScroll(
                plans: [MzColumnPlan(aColumns), MzColumnPlan(bColumns)],
                controller: scroll,
                child: Column(
                  children: [
                    Expanded(child: table(aColumns)),
                    Expanded(child: table(bColumns)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.drag(find.text('b2-1'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      expect(_cellX(tester, 'a', 0, 3), _cellX(tester, 'b', 0, 3));
      // Both headers moved too.
      expect(
        tester.getTopLeft(find.text('Col 3').first).dx,
        tester.getTopLeft(find.text('Col 3').last).dx,
      );
      scroll.jumpTo(0);
      await tester.pump();
      expect(_cellX(tester, 'a', 0, 0), _cellX(tester, 'b', 0, 0));

      // The tables never dispose a controller they were given.
      await tester.pumpWidget(const SizedBox());
      expect(scroll.hasClients, isFalse);
    });

    testWidgets('two sliver tables in their own scroll views share one '
        'scroll', (tester) async {
      final scroll = _m2Scroll();
      final aColumns = _columns('a');
      final bColumns = _columns('b');
      // An MzSliverTable in a scroll view of the caller's.
      Widget frame(List<MzColumnNode> columns) => MzTableTheme(
        data: _m2Style,
        child: CustomScrollView(
          slivers: [
            MzSliverTable.builder(
              rowCount: 5,
              rowKey: (i) => i,
              columns: columns,
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: MzTableHorizontalScroll(
                plans: [MzColumnPlan(aColumns), MzColumnPlan(bColumns)],
                controller: scroll,
                child: Column(
                  children: [
                    Expanded(child: frame(aColumns)),
                    Expanded(child: frame(bColumns)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.drag(find.text('a1-1'), const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      expect(_cellX(tester, 'b', 4, 2), _cellX(tester, 'a', 1, 2));
      expect(_cellX(tester, 'b', 4, 2), 300 - scroll.offset);
    });

    testWidgets('two tables share a caller-owned horizontal scroll', (
      tester,
    ) async {
      final scroll = _m2Scroll();
      final columns = _columns('x');
      Widget table() => SizedBox(
        height: 150,
        child: MzTable.builder(
          rowCount: 1,
          rowKey: (i) => i,
          columns: columns,
          selection: MzTableSelection.rows(
            selected: MzSelectedRows.none,
            onChanged: (_) {},
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: MzTableHorizontalScroll(
                plans: [MzColumnPlan(columns)],
                controller: scroll,
                child: Column(children: [table(), table()]),
              ),
            ),
          ),
        ),
      );
      scroll.jumpTo(120);
      await tester.pump();
      expect(scroll.offset, 120);
      // Both tables' cells show at the shared offset.
      final cells = find.text('x0-1');
      expect(cells, findsNWidgets(2));
      expect(tester.getTopLeft(cells.first).dx, 150 - 120);
      expect(tester.getTopLeft(cells.last).dx, 150 - 120);
    });
  });

  group('rows', () {
    testWidgets('a navigable, editable table under the scroll paints every '
        'row and the header at its one offset', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final made = await _scrollObjects(
        () => tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 500,
                  height: 400,
                  child: MzTableHorizontalScroll(
                    plans: [MzColumnPlan(_m3Columns)],
                    controller: scroll,
                    child: MzTable.builder(
                      rowCount: 100,
                      rowKey: (i) => i,
                      columns: _m3Columns,
                      itemExtent: editRowHeight,
                      navigation: const MzTableNavigation.cells(),
                      selection: const MzTableSelection.cells(),
                      editing: MzTableEditing(onEdit: (_) {}),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      // The shared scroll's one position, and the vertical scroll view's
      // (its controller and its position, the first one replaced as it
      // configures): none per row, and none of the table's own sideways.
      expect(made, lessThanOrEqualTo(4));
      final rows = _rows(tester);
      expect(rows.length, greaterThan(5));
      final position = scroll.position;
      for (final row in rows) {
        expect(row.horizontal.body, same(position));
      }

      // Edit a cell, so the row mounts an editor.
      await tapCell(tester, 1, 'name');
      await tapCell(tester, 1, 'name');
      await tester.pump();
      expect(find.byType(EditableText), findsOneWidget);
      final editorX = tester.getTopLeft(find.byType(EditableText)).dx;
      final widgetX = tester.getTopLeft(find.text('w5')).dx;

      // A sideways drag on another row.
      await tester.dragFrom(
        Offset(300, tester.getCenter(dataRow(5)).dy),
        const Offset(-120, 0),
      );
      await tester.pump();
      final pixels = scroll.offset;
      expect(pixels, greaterThan(0));
      for (final row in _rows(tester)) {
        expect(row.horizontal.body.pixels, pixels);
      }
      // The header follows the offset, as do the cells and the editor.
      expect(
        renderRow(tester, headerRow()).horizontal.body,
        same(scroll.position),
      );
      expect(find.byType(EditableText), findsOneWidget);
      expect(tester.getTopLeft(find.byType(EditableText)).dx, editorX - pixels);
      expect(tester.getTopLeft(find.text('w5')).dx, widgetX - pixels);

      // Rows that scroll in make no scroll objects either.
      final scrolled = await _scrollObjects(() async {
        tester
            .state<ScrollableState>(
              find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .position
            .jumpTo(1500);
        await tester.pump();
      });
      expect(scrolled, 0);
      for (final row in _rows(tester)) {
        expect(row.horizontal.body, same(scroll.position));
      }
    });

    Widget twoTables(
      ScrollController scroll, {
      ScrollController? topVertical,
      bool scrollbar = false,
      MzTableThemeData theme = const MzTableThemeData(
        dataRowHeight: 40,
        headerTheme: MzTableRowThemeData(height: 40),
      ),
    }) {
      List<MzColumnNode> columns(String t) => [
        for (var c = 0; c < 6; c++)
          MzColumn(
            id: 'c$c',
            width: const MzColumnWidth.fixed(150),
            cellBuilder: (_, cell) => Text('$t${cell.row}-$c'),
          ),
      ];
      final a = columns('a');
      final b = columns('b');
      return MaterialApp(
        home: Scaffold(
          body: MzTableTheme(
            data: theme,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                child: MzTableHorizontalScroll(
                  plans: [MzColumnPlan(a), MzColumnPlan(b)],
                  controller: scroll,
                  scrollbar: scrollbar,
                  child: Column(
                    children: [
                      Expanded(
                        child: MzTable.builder(
                          rowCount: 30,
                          rowKey: (i) => i,
                          columns: a,
                          verticalDetails: ScrollableDetails.vertical(
                            controller: topVertical,
                          ),
                          navigation: const MzTableNavigation.cells(),
                          selection: const MzTableSelection.cells(),
                        ),
                      ),
                      Expanded(
                        child: MzTable.builder(
                          rowCount: 30,
                          rowKey: (i) => i,
                          columns: b,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('a drag on either table moves both', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(twoTables(scroll));
      await tester.drag(find.text('a1-1'), const Offset(-100, 0));
      await tester.pumpAndSettle();
      final first = scroll.offset;
      expect(first, greaterThan(0));
      expect(tester.getTopLeft(find.text('b1-1')).dx, 150 - first);
      await tester.drag(find.text('b1-2'), const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(first));
      expect(
        tester.getTopLeft(find.text('a1-2')).dx,
        tester.getTopLeft(find.text('b1-2')).dx,
      );
    });

    testWidgets('a shift-wheel scrolls both; a plain wheel scrolls one '
        'table down', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final top = ScrollController();
      addTearDown(top.dispose);
      await tester.pumpWidget(twoTables(scroll, topVertical: top));
      final at = tester.getCenter(find.text('a1-1'));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(at));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 60)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(scroll.offset, 60);
      expect(top.offset, 0);
      expect(tester.getTopLeft(find.text('b1-1')).dx, 150 - 60);

      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 40)));
      await tester.pump();
      expect(top.offset, 40);
      expect(scroll.offset, 60);

      // A trackpad's sideways scroll moves both too.
      await tester.sendEventToBinding(pointer.scroll(const Offset(30, 0)));
      await tester.pump();
      expect(scroll.offset, 90);
    });

    testWidgets('the keys reveal a cell through the shared offset', (
      tester,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(twoTables(scroll));
      // Focus a cell of the top table and walk right past the view.
      await tester.tap(find.text('a0-0'));
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      // Column 3 (450..600) shows in 400: the offset reached at least 200.
      expect(scroll.offset, greaterThanOrEqualTo(200));
      expect(
        tester.getTopLeft(find.text('b0-3')).dx,
        tester.getTopLeft(find.text('a0-3')).dx,
      );
    });

    testWidgets('animateTo moves both tables', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(twoTables(scroll));
      final done = scroll.animateTo(
        300,
        duration: const Duration(milliseconds: 200),
        curve: Curves.linear,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final mid = scroll.offset;
      expect(mid, inExclusiveRange(0, 300));
      expect(tester.getTopLeft(find.text('a1-1')).dx, closeTo(150 - mid, 0.01));
      expect(tester.getTopLeft(find.text('b1-1')).dx, closeTo(150 - mid, 0.01));
      await tester.pumpAndSettle();
      await done;
      expect(scroll.offset, 300);
    });

    testWidgets('the tables show no bar of their own; the shared bar ignores '
        'their vertical scrolls', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final top = ScrollController();
      addTearDown(top.dispose);
      final heard = <(int, Axis)>[];
      await tester.pumpWidget(
        NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) {
            heard.add((n.depth, n.metrics.axis));
            return false;
          },
          child: twoTables(
            scroll,
            topVertical: top,
            scrollbar: true,
            theme: const MzTableThemeData(
              dataRowHeight: 40,
              headerTheme: MzTableRowThemeData(height: 40),
              // Each table would show its own bar.
              scrollbars: MzTableScrollbars(),
            ),
          ),
        ),
      );
      // The one horizontal bar is the shared scroll's (each table keeps its
      // vertical bar).
      expect(find.byType(MzTableScrollbarStrip), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is RawScrollbar &&
              w.scrollbarOrientation == ScrollbarOrientation.bottom,
        ),
        findsOneWidget,
      );
      top.jumpTo(100);
      await tester.pump();
      scroll.jumpTo(50);
      await tester.pump();
      // The tables' vertical scroll reaches above the shared scroll at depth
      // 1 (its viewport is a viewport for notifications); the shared one at
      // depth 0.
      expect(
        heard,
        containsAll(<(int, Axis)>[(1, Axis.vertical), (0, Axis.horizontal)]),
      );
      expect(heard.where((n) => n.$1 == 0 && n.$2 == Axis.vertical), isEmpty);
    });

    testWidgets('a screen reader scrolls the shared offset', (tester) async {
      final semantics = tester.ensureSemantics();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(twoTables(scroll));
      // The shared scroll's node (the tables' own bodies scroll nothing).
      final nodes = find.semantics.byAction(SemanticsAction.scrollLeft);
      expect(nodes, findsOne);
      tester.semantics.scrollLeft(scrollable: nodes);
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      semantics.dispose();
    });
  });

  group('horizontal scroll diagnostics, toggle scrollbar & RTL', () {
    testWidgets(
      'debugFillProperties, toggling scrollbar/RTL, and pin->unpin cleanup',
      (tester) async {
        final colA = MzColumn(
          id: 'a',
          pin: MzColumnPin.leading,
          width: const MzColumnWidth.fixed(120),
          text: (i) => 'a$i',
        );
        final colB = MzColumn(
          id: 'b',
          width: const MzColumnWidth.fixed(400),
          text: (i) => 'b$i',
        );
        var plan = MzColumnPlan([colA, colB]);
        var showBar = true;
        var dir = TextDirection.ltr;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  final w = MzTableHorizontalScroll(
                    plans: [plan],
                    scrollbar: showBar,
                    child: SizedBox(
                      height: 120,
                      child: MzTable.builder(
                        rowCount: 3,
                        columns: plan.columns,
                      ),
                    ),
                  );
                  expect(
                    w.toDiagnosticsNode().toStringDeep(),
                    contains('plans: 1'),
                  );
                  return Directionality(
                    textDirection: dir,
                    child: SizedBox(width: 240, height: 150, child: w),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Flip RTL and remove pinning to clear _pinEdges (#11 P1 #7).
        rebuild(() {
          dir = TextDirection.rtl;
          plan = MzColumnPlan([
            MzColumn(
              id: 'a',
              width: const MzColumnWidth.fixed(120),
              text: (i) => 'a$i',
            ),
            colB,
          ]);
        });
        await tester.pumpAndSettle();
        // Toggle scrollbar off so listener detaches cleanly.
        rebuild(() => showBar = false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'RenderMzHorizontalScroll debugFillProperties and detach/re-attach',
      (tester) async {
        final cols = [
          for (var i = 0; i < 6; i++)
            MzColumn(
              id: 'c$i',
              title: 'C$i',
              width: const MzColumnWidth.fixed(120),
              text: (r) => '$i-$r',
            ),
        ];
        final plan = MzColumnPlan(cols);
        final key = GlobalKey();
        var wrap = false;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              final child = MzTableHorizontalScroll(
                key: key,
                plans: [plan],
                child: MzTable.builder(
                  rowCount: 3,
                  rowKey: (i) => i,
                  columns: cols,
                ),
              );
              return wrap ? SizedBox(child: child) : child;
            },
          ),
        );
        // Exercise debugFillProperties via toStringDeep().
        final dump = tester
            .renderObject(find.byType(MzTableHorizontalScroll))
            .toStringDeep();
        expect(dump, contains('stripExtent'));
        // Reparent via GlobalKey to trigger detach/attach listener toggle.
        rebuild(() => wrap = true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'toggling scrollbar on MzTableHorizontalScroll attaches and detaches '
      'strip paint listener while mounted',
      (tester) async {
        final cols = [
          for (var i = 0; i < 6; i++)
            MzColumn(
              id: 'c$i',
              width: const MzColumnWidth.fixed(150),
              text: (r) => '$i-$r',
            ),
        ];
        final plan = MzColumnPlan(cols);
        var showBar = false;
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return MzTableHorizontalScroll(
                plans: [plan],
                scrollbar: showBar,
                child: MzTableRow(plan: plan, height: 40),
              );
            },
          ),
        );
        // Toggle false -> true -> false while attached (hits lines 335-336).
        rebuild(() => showBar = true);
        await tester.pumpAndSettle();
        rebuild(() => showBar = false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'paints MzTableScrollbars.gutterDecoration over gutterColor and '
      'disposes BoxPainter cleanly on update, detach, and unmount',
      (tester) async {
        const pillA = BoxDecoration(
          color: Color(0xFF112233),
          borderRadius: BorderRadius.all(Radius.circular(6)),
        );
        const pillB = BoxDecoration(
          color: Color(0xFF445566),
          borderRadius: BorderRadius.all(Radius.circular(4)),
        );
        await tester.pumpWidget(
          _m1Host(
            const MzTableScrollbars(
              thumbVisibility: true,
              gutterColor: Color(0xFFFF0000),
              gutterDecoration: pillA,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(_scroll, paints..rrect(color: const Color(0xFF112233)));
        expect(_scroll, isNot(paints..rect(color: const Color(0xFFFF0000))));

        // Swap decoration to verify cached BoxPainter is replaced cleanly.
        await tester.pumpWidget(
          _m1Host(
            const MzTableScrollbars(
              thumbVisibility: true,
              gutterColor: Color(0xFFFF0000),
              gutterDecoration: pillB,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(_scroll, paints..rrect(color: const Color(0xFF445566)));

        // Remove decoration -> falls back to gutterColor.
        await tester.pumpWidget(
          _m1Host(
            const MzTableScrollbars(
              thumbVisibility: true,
              gutterColor: Color(0xFF00AA00),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final stripRects = <(Rect, int)>[];
        expect(
          _scroll,
          paints..everything((method, args) {
            if (method == #drawRect) {
              final r = args[0] as Rect;
              if (r.top >= 40) {
                stripRects.add((r, (args[1] as Paint).color.toARGB32()));
              }
            }
            return true;
          }),
        );
        expect(
          stripRects,
          contains((const Rect.fromLTWH(0, 40, 400, 12), 0xFF00AA00)),
        );

        // Unmount cleanly (exercises detach/dispose of BoxPainter).
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets(
      'toggling scrollbar true -> false -> true while scrolled keeps one '
      'ScrollPosition, preserves scroll offset, and does not remount children',
      (tester) async {
        final scroll = _controller();
        final plan = MzColumnPlan(_cells('tog', count: 10, width: 120));
        bool? showBar = true;
        var childMounts = 0;
        late StateSetter rebuild;
        await tester.pumpWidget(
          _host(
            StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MzTableHorizontalScroll(
                  plans: [plan],
                  controller: scroll,
                  scrollbar: showBar,
                  child: _MountCounter(
                    onInit: () => childMounts++,
                    child: MzTableRow(plan: plan, height: 40),
                  ),
                );
              },
            ),
          ),
        );
        expect(childMounts, 1);
        expect(scroll.positions, hasLength(1));

        scroll.jumpTo(220);
        await tester.pump();
        expect(scroll.offset, 220);

        for (final next in <bool?>[false, true, null, false, true]) {
          rebuild(() => showBar = next);
          await tester.pump();
          expect(tester.takeException(), isNull, reason: 'scrollbar=$next');
          expect(scroll.positions, hasLength(1), reason: 'scrollbar=$next');
          expect(scroll.offset, 220, reason: 'scrollbar=$next');
          expect(childMounts, 1, reason: 'child not remounted for $next');
        }
      },
    );

    testWidgets(
      'horizontal viewport disposes cached pin-edge shaders on gutterLines '
      'toggle, strip hide, detach, and dispose',
      (tester) async {
        final scroll = _controller();
        final scrollKey = GlobalKey();
        var showBar = true;
        var gutterLines = true;
        var wrapped = false;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                final w = Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    key: scrollKey,
                    width: 400,
                    child: MzTableTheme(
                      data: MzTableThemeData(
                        dataRowHeight: 40,
                        border: const MzTableBorder(pinned: _line),
                        pinTheme: const MzTablePinThemeData(shadow: _shadow),
                        scrollbars: MzTableScrollbars(
                          gutterLines: gutterLines,
                        ),
                      ),
                      child: MzTableHorizontalScroll(
                        plans: [_plan],
                        controller: scroll,
                        scrollbar: showBar,
                        child: MzTableRow(plan: _plan, height: 40),
                      ),
                    ),
                  ),
                );
                return wrapped
                    ? ColoredBox(color: const Color(0x00000000), child: w)
                    : w;
              },
            ),
          ),
        );

        List<ui.Shader> captureShaders() {
          final seen = <ui.Shader>[];
          expect(
            _scroll,
            paints..everything((method, args) {
              if (method == #drawRect &&
                  (args[0] as Rect).top >= 40 &&
                  args[1] is Paint) {
                final s = (args[1] as Paint).shader;
                if (s != null) seen.add(s);
              }
              return true;
            }),
          );
          return seen;
        }

        final first = captureShaders();
        expect(first, isNotEmpty);
        expect(first.every((s) => !s.debugDisposed), isTrue);

        // Disabling gutterLines disposes cached pin-edge shaders.
        rebuild(() => gutterLines = false);
        await tester.pump();
        expect(first.every((s) => s.debugDisposed), isTrue);

        // Re-enable, capture shaders, then hide scrollbar strip -> disposes.
        rebuild(() => gutterLines = true);
        await tester.pump();
        final second = captureShaders();
        expect(second, isNotEmpty);
        rebuild(() => showBar = false);
        await tester.pump();
        expect(second.every((s) => s.debugDisposed), isTrue);

        // Re-enable, capture shaders, then reparent (detach) -> disposes old.
        rebuild(() => showBar = true);
        await tester.pump();
        final third = captureShaders();
        expect(third, isNotEmpty);
        rebuild(() => wrapped = true);
        await tester.pump();
        expect(third.every((s) => s.debugDisposed), isTrue);

        // Capture again, then unmount (dispose) -> disposes all remaining.
        final fourth = captureShaders();
        expect(fourth, isNotEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
        expect(fourth.every((s) => s.debugDisposed), isTrue);
      },
    );
  });
}

class _MountCounter extends StatefulWidget {
  const _MountCounter({required this.onInit, required this.child});

  final VoidCallback onInit;
  final Widget child;

  @override
  State<_MountCounter> createState() => _MountCounterState();
}

class _MountCounterState extends State<_MountCounter> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

const _style = MzTableThemeData(
  dataRowHeight: 40,
  headerTheme: MzTableRowThemeData(height: 40),
);

/// [count] columns [width] wide, each a widget cell showing `$prefix-c$i`.
List<MzColumnNode> _cells(
  String prefix, {
  int count = 8,
  double width = 100,
  MzColumnNode? leading,
}) => [
  ?leading,
  for (var i = 0; i < count; i++)
    MzColumn(
      id: '$prefix-c$i',
      width: MzColumnWidth.fixed(width),
      cellBuilder: (_, _) => Text('$prefix-c$i'),
    ),
];

Widget _host(Widget child, {double width = 400}) => MaterialApp(
  home: Material(
    child: MzTableTheme(
      data: _style,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, child: child),
      ),
    ),
  ),
);

ScrollController _controller() {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  return controller;
}

double _x(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dx;

// --- Helpers from mz_table_horizontal_scroll_bar_test.dart ---
const _line = BorderSide(color: Color(0xFF00FF00));
const _shadow = MzPinShadow(width: 3, visibility: MzPinShadowVisibility.always);

/// A 60px leading pin, eight 100px body columns and a 60px trailing pin.
final _plan = MzColumnPlan([
  MzColumn(
    id: 'lead',
    width: const MzColumnWidth.fixed(60),
    pin: MzColumnPin.leading,
    cellBuilder: (_, _) => const SizedBox(),
  ),
  for (var c = 0; c < 8; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(100),
      cellBuilder: (_, _) => const SizedBox(),
    ),
  MzColumn(
    id: 'trail',
    width: const MzColumnWidth.fixed(60),
    pin: MzColumnPin.trailing,
    cellBuilder: (_, _) => const SizedBox(),
  ),
]);

Widget _m1Host(
  MzTableScrollbars bars, {
  MzColumnPlan? plan,
  ScrollController? controller,
  TextDirection textDirection = TextDirection.ltr,
}) {
  final shown = plan ?? _plan;
  return MaterialApp(
    home: Directionality(
      textDirection: textDirection,
      child: MzTableTheme(
        data: MzTableThemeData(
          dataRowHeight: 40,
          border: const MzTableBorder(pinned: _line),
          pinTheme: const MzTablePinThemeData(shadow: _shadow),
          scrollbars: bars,
        ),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: MzTableHorizontalScroll(
              plans: [shown],
              controller: controller,
              scrollbar: true,
              child: MzTableRow(plan: shown, height: 40),
            ),
          ),
        ),
      ),
    ),
  );
}

final Finder _scroll = find.byType(MzTableHorizontalScroll);
final Finder _bar = find.descendant(
  of: _scroll,
  matching: find.byWidgetPredicate((w) => w is RawScrollbar),
);

/// The thumb's rect, in the scroll's coordinates.
Rect _thumb(WidgetTester tester) {
  Rect? rect;
  expect(
    find.descendant(of: _bar, matching: find.byType(CustomPaint)).first,
    paints..everything((method, args) {
      if (method == #drawRRect) rect = (args[0] as RRect).outerRect;
      if (method == #drawRect) rect = args[0] as Rect;
      return true;
    }),
  );
  return rect!;
}

/// The rects and lines the scroll paints in the strip (below the 40px
/// row), bar aside; a line as the rect of its two ends.
List<(Symbol, Rect)> _stripCalls(WidgetTester tester) {
  final calls = <(Symbol, Rect)>[];
  expect(
    _scroll,
    paints..everything((method, args) {
      final rect = switch (method) {
        #drawRect => args[0] as Rect,
        #drawLine => Rect.fromPoints(args[0] as Offset, args[1] as Offset),
        _ => null,
      };
      if (rect != null && rect.top >= 40) calls.add((method, rect));
      return true;
    }),
  );
  return calls;
}

ScrollController _m1Controller() {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  return controller;
}

// --- Helpers from mz_table_horizontal_scroll_linked_test.dart ---
List<MzColumnNode> _columns(String table) => [
  for (var c = 0; c < 6; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(150),
      headerBuilder: (_) => Text('Col $c'),
      cellBuilder: (_, cell) => Text('$table${cell.row}-$c'),
    ),
];

const _m2Style = MzTableThemeData(
  dataRowHeight: 40,
  headerTheme: MzTableRowThemeData(height: 40),
);

/// The left edge of the text of [table]'s row [id], column [c].
double _cellX(WidgetTester tester, String table, int id, int c) =>
    tester.getTopLeft(find.text('$table$id-$c')).dx;

ScrollController _m2Scroll() {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  return controller;
}

// --- Helpers from mz_table_horizontal_scroll_rows_test.dart ---
final _m3Columns = <MzColumnNode>[
  MzColumn(
    id: 'id',
    width: const MzColumnWidth.fixed(80),
    pin: MzColumnPin.leading,
    text: (i) => '$i',
  ),
  const MzColumn(
    id: 'name',
    width: MzColumnWidth.fixed(150),
    text: _name,
    editor: textEditor,
  ),
  MzColumn(
    id: 'widget',
    width: const MzColumnWidth.fixed(150),
    cellBuilder: (context, cell) => Text('w${cell.row}'),
  ),
  for (var c = 0; c < 6; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(150),
      text: (i) => 'c$c-$i',
    ),
];

String _name(int i) => 'n$i';

/// The scroll controllers and positions made while [run] runs.
Future<int> _scrollObjects(Future<void> Function() run) async {
  var count = 0;
  void on(ObjectEvent event) {
    if (event is ObjectCreated &&
        (event.object is ScrollController || event.object is ScrollPosition)) {
      count++;
    }
  }

  FlutterMemoryAllocations.instance.addListener(on);
  try {
    await run();
  } finally {
    FlutterMemoryAllocations.instance.removeListener(on);
  }
  return count;
}

List<RenderMzTableRow> _rows(WidgetTester tester) => [
  for (final element in find.byType(RawMzTableRow).evaluate())
    element.renderObject! as RenderMzTableRow,
];
