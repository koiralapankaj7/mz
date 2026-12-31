import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';

import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  group('mz table scrollbars', () {
    test('defaults: both bars, the body span, lines in the gutter', () {
      const bars = MzTableScrollbars();
      expect(bars.vertical, isTrue);
      expect(bars.horizontal, isTrue);
      expect(bars.horizontalSpan, MzScrollbarSpan.body);
      expect(bars.gutterLines, isTrue);
      expect(() => MzTableScrollbars(gutterExtent: -1), throwsAssertionError);
    });

    test('copyWith, equality and lerp', () {
      const a = MzTableScrollbars(thickness: 4);
      final b = a.copyWith(thickness: 8, horizontalSpan: MzScrollbarSpan.table);
      expect(
        b,
        const MzTableScrollbars(
          thickness: 8,
          horizontalSpan: MzScrollbarSpan.table,
        ),
      );
      expect(MzTableScrollbars.lerp(a, b, 0.5)?.thickness, 6);
      expect(MzTableScrollbars.lerp(a, null, 0.2), a);
    });

    test('a style merges and lerps field by field', () {
      const radius = Radius.circular(4);
      const base = MzScrollbarStyle(radius: radius, minThumbLength: 20);
      final merged = base.merge(const MzScrollbarStyle(minThumbLength: 40));
      expect(merged.radius, radius);
      expect(merged.minThumbLength, 40);
      expect(MzScrollbarStyle.lerp(base, merged, 0.5)?.minThumbLength, 30);
    });

    group('the strip', () {
      final strip = find.descendant(
        of: find.byType(MzTableScrollbarStrip),
        matching: find.byWidgetPredicate((w) => w is RawScrollbar),
      );

      Future<ScrollController> pump(
        WidgetTester tester, {
        int more = 20,
      }) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await pumpApp(
          tester,
          MzTable.builder(
            rowCount: 100,
            columns: testColumns(more: more),
            horizontalDetails: ScrollableDetails.horizontal(
              controller: horizontal,
            ),
          ),
        );
        return horizontal;
      }

      testWidgets('shows on desktop when the columns overflow', (tester) async {
        await pump(tester);
        expect(strip, findsOneWidget);
        // The bar's track covers the body, not the pinned column: the bar
        // is as wide as the table (its position's viewport) and its padding
        // keeps the track off the pin (§2.13 of the design).
        final bar = tester.getRect(strip);
        expect(bar.left, 0);
        expect(
          tester.widget<RawScrollbar>(strip).padding,
          const EdgeInsets.only(left: 80),
        );
        expect(bar.bottom, 600);
      }, variant: TargetPlatformVariant.desktop());

      testWidgets('not when the columns fit', (tester) async {
        await pump(tester, more: 1);
        expect(strip, findsNothing);
      }, variant: TargetPlatformVariant.desktop());

      testWidgets('not on a phone', (tester) async {
        await pump(tester);
        expect(find.byType(MzTableScrollbarStrip), findsNothing);
      }, variant: TargetPlatformVariant.mobile());

      testWidgets('the thumb follows the columns, not the rows', (
        tester,
      ) async {
        final horizontal = await pump(tester);
        final thumb = strip;
        horizontal.jumpTo(1000);
        await tester.pump();
        // Fading in: the strip hears the columns' scroll.
        await tester.pump(const Duration(milliseconds: 100));
        expect(thumb, paints..rrect());
        // A drag on the thumb moves the columns.
        final at = horizontal.offset;
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        final bar = tester.getRect(thumb);
        await tester.sendEventToBinding(
          pointer.hover(Offset(bar.left + 200, bar.center.dy)),
        );
        await tester.pump();
        await tester.sendEventToBinding(pointer.scroll(const Offset(50, 0)));
        await tester.pump();
        expect(horizontal.offset, at + 50);
      }, variant: TargetPlatformVariant.desktop());
    });
  });

  group('box', () {
    testWidgets('horizontal thumb spans the body track, start to end', (
      tester,
    ) async {
      // Leading pin 0–100: the track is 100–600.
      final horizontal = await _pumpWide(tester);
      var (start, end) = _horizontalThumb(tester);
      expect(start, closeTo(100, 1));
      horizontal.jumpTo(horizontal.position.maxScrollExtent);
      await tester.pumpAndSettle();
      (start, end) = _horizontalThumb(tester);
      expect(end, closeTo(600, 1));
    }, variant: _desktop);

    testWidgets('horizontal thumb reaches the end beside a trailing pin', (
      tester,
    ) async {
      // Pins 0–100 and 500–600: the track is 100–500.
      final horizontal = await _pumpWide(tester, trailingPin: true);
      var (start, end) = _horizontalThumb(tester);
      expect(start, closeTo(100, 1));
      horizontal.jumpTo(horizontal.position.maxScrollExtent);
      await tester.pumpAndSettle();
      (start, end) = _horizontalThumb(tester);
      expect(end, closeTo(500, 1));
    }, variant: _desktop);

    testWidgets('horizontal thumb reaches the end in right-to-left', (
      tester,
    ) async {
      // Leading pin on the right, 500–600: the track is 0–500 and the
      // scroll runs leftwards.
      final horizontal = await _pumpWide(tester, direction: TextDirection.rtl);
      var (start, end) = _horizontalThumb(tester);
      expect(end, closeTo(500, 1));
      horizontal.jumpTo(horizontal.position.maxScrollExtent);
      await tester.pumpAndSettle();
      (start, end) = _horizontalThumb(tester);
      expect(start, closeTo(0, 1));
    }, variant: _desktop);

    testWidgets('scrollbars are Flutter scrollbars', (tester) async {
      await _pumpWide(tester);
      expect(_scrollbars, findsNWidgets(2));
    }, variant: _desktop);

    testWidgets("without theme scrollbars, the app's ScrollBehavior's show", (
      tester,
    ) async {
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await tester.pumpWidget(
        _host(
          MzTableTheme.merge(
            data: const MzTableThemeData(dataRowHeight: 40),
            child: _table(horizontal),
          ),
        ),
      );
      // The vertical one Flutter adds to any desktop scroll view, and a
      // horizontal one with it: a mouse reaches every column.
      expect(_scrollbars, findsNWidgets(2));
      expect(find.byType(MzTableScrollbarStrip), findsOneWidget);
    }, variant: _desktop);

    for (final header in [true, false]) {
      testWidgets('the default horizontal scrollbar scrolls every row '
          '(header: $header)', (tester) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await tester.pumpWidget(
          _host(
            MzTableTheme.merge(
              data: const MzTableThemeData(dataRowHeight: 40),
              child: _table(
                horizontal,
                header: header ? const MzTableHeader() : null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(_scrollbars, findsNWidgets(2));
        // Over the bottom of the rows, the track between the pinned columns
        // (leading pin 100). Its thumb fades in as the mouse comes near, as
        // Flutter's vertical one does.
        final bottom = tester.getBottomLeft(find.byType(MzTable)).dy;
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset(130, bottom - 40));
        await gesture.moveTo(Offset(130, bottom - 4));
        await tester.pumpAndSettle();
        await gesture.down(Offset(130, bottom - 4));
        await tester.pump();
        await gesture.moveBy(const Offset(100, 0));
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pump();
        expect(horizontal.offset, greaterThan(0));
        expect(tester.getTopLeft(find.text('c5-0')).dx, lessThan(500));
        await gesture.removePointer();
      }, variant: _desktop);
    }

    testWidgets('no scrollbars where the ScrollBehavior builds none', (
      tester,
    ) async {
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      Future<void> pump({bool scrollbars = true}) => tester.pumpWidget(
        _host(
          ScrollConfiguration(
            behavior: const MaterialScrollBehavior().copyWith(
              scrollbars: scrollbars,
            ),
            child: MzTableTheme.merge(
              data: const MzTableThemeData(dataRowHeight: 40),
              child: _table(horizontal),
            ),
          ),
        ),
      );

      // Touch platforms build none.
      await pump();
      expect(find.byType(RawScrollbar), findsNothing);
      expect(find.byType(MzTableScrollbarStrip), findsNothing);
      // Neither does an app that turned them off.
      await pump(scrollbars: false);
      expect(find.byType(RawScrollbar), findsNothing);
      expect(find.byType(MzTableScrollbarStrip), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('dragging the horizontal thumb scrolls every row', (
      tester,
    ) async {
      final horizontal = await _pumpWide(tester);
      expect(_scrollbars, findsNWidgets(2));
      // Body track: 100–600 (leading pin 100); thumb at its start.
      final bottom = tester.getBottomLeft(find.byType(MzTable)).dy;
      final gesture = await tester.startGesture(Offset(130, bottom - 4));
      await tester.pumpAndSettle();
      await gesture.moveBy(const Offset(100, 0));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pump();
      expect(horizontal.offset, greaterThan(0));
      expect(tester.getTopLeft(find.text('c5-0')).dx, lessThan(500));
    }, variant: _desktop);

    testWidgets('dragging the vertical thumb scrolls the rows', (tester) async {
      final horizontal = ScrollController();
      final vertical = ScrollController();
      addTearDown(horizontal.dispose);
      addTearDown(vertical.dispose);
      await tester.pumpWidget(
        _host(
          MzTableTheme.merge(
            data: _scrollbarStyle,
            child: _table(horizontal, vertical: vertical),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final right = tester.getTopRight(find.byType(MzTable)).dx;
      // The track starts under the pinned header (O14, the vertical bar's
      // padding), where the legacy one started at the table's top.
      final top = tester
          .getRect(
            find.byWidgetPredicate(
              (w) => w is RawMzTableRow && w.role == MzTableRowRole.header,
            ),
          )
          .bottom;
      final gesture = await tester.startGesture(Offset(right - 4, top + 15));
      await tester.pumpAndSettle();
      await gesture.moveBy(const Offset(0, 100));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pump();
      expect(vertical.offset, greaterThan(0));
    }, variant: _desktop);

    testWidgets('the track starts under a header taller than the theme says', (
      tester,
    ) async {
      // A column that declares a taller header (a timeline's rows of units),
      // under a band of column groups: the table works out the height they
      // declare for the vertical bar.
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget table({required bool pinned, int lead = 0}) => _host(
        MzTableTheme.merge(
          data: _scrollbarStyle,
          child: MzTable.builder(
            rowCount: 100,
            rowKey: (i) => i,
            header: MzTableHeader(pinned: pinned),
            itemExtent: 30,
            pinning: MzTablePinning(leadingRowCount: lead),
            columns: [
              MzColumnGroup(
                id: 'g',
                label: 'Group',
                children: [
                  MzColumn(
                    id: 'tall',
                    headerExtent: 90,
                    cellBuilder: (_, cell) => Text('r${cell.row}'),
                  ),
                ],
              ),
            ],
            horizontalDetails: ScrollableDetails.horizontal(
              controller: controller,
            ),
          ),
        ),
      );
      ScrollbarPainter vertical() => tester.allRenderObjects
          .whereType<RenderCustomPaint>()
          .map((box) => box.foregroundPainter)
          .whereType<ScrollbarPainter>()
          .firstWhere((painter) => painter.scrollbarOrientation == null);
      await tester.pumpWidget(table(pinned: true));
      final header = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is RawMzTableRow && w.role == MzTableRowRole.header,
        ),
      );
      final top = tester.getTopLeft(find.byType(MzTable)).dy;
      expect(header.bottom - top, greaterThan(90));
      expect((vertical().padding as EdgeInsets).top, header.bottom - top);
      // Under it the leading pinned rows, at their extents.
      await tester.pumpWidget(table(pinned: true, lead: 2));
      expect((vertical().padding as EdgeInsets).top, header.bottom - top + 60);
      // A header that scrolls away leaves the whole track (and, over the
      // scrollbar strip's footer slot, opens no section the footer would
      // close: it used to assert in MzSliverIndex; nor does the rows' item
      // extent size it: it overflowed at 30).
      await tester.pumpWidget(table(pinned: false));
      expect((vertical().padding as EdgeInsets).top, 0);
    }, variant: _desktop);
  });

  group('look', () {
    testWidgets('both scrollbars are the plain look, in the tokens', (
      tester,
    ) async {
      await _pump(tester, const MzTableScrollbars(thumbVisibility: true));
      final painters = _painters(tester);
      expect(painters, hasLength(2));
      final context = tester.element(find.byType(MzTable));
      final ink = MzTableTokens.of(context).colors.onSurface;
      for (final (_, painter) in painters) {
        expect(painter.thickness, 8);
        expect(painter.crossAxisMargin, 2);
        expect(painter.radius, const Radius.circular(8));
        expect(painter.color.a, closeTo(0.1, 0.01));
        expect(painter.color.r, closeTo(ink.r, 0.01));
      }
      // The strip has room for the thumb and its margins.
      expect(
        tester.getSize(find.byType(MzTableScrollbarStrip)).height,
        8 + 2 * 2,
      );
    });

    testWidgets(
      'the thumb keeps its look when hovered and dragged, and drags',
      (tester) async {
        await _pump(tester, const MzTableScrollbars(thumbVisibility: true));
        final (box, painter) = _painters(tester).first;
        final thumb = box.localToGlobal(_thumbAt(box, painter));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: thumb - const Offset(100, 0));
        await mouse.moveTo(thumb);
        await tester.pump();
        expect(painter.color.a, closeTo(0.1, 0.01));
        await mouse.down(thumb);
        await tester.pumpAndSettle();
        await mouse.moveBy(const Offset(0, 20));
        await tester.pumpAndSettle();
        expect(painter.color.a, closeTo(0.1, 0.01));
        expect(find.text('r0-c0'), findsNothing, reason: 'the drag scrolled');
        await mouse.up();
        await tester.pump();
        expect(painter.color.a, closeTo(0.1, 0.01));
      },
    );

    testWidgets('a visible track shows, and the hovered thumb keeps its size', (
      tester,
    ) async {
      await _pump(
        tester,
        const MzTableScrollbars(thumbVisibility: true, trackVisibility: true),
      );
      final (box, painter) = _painters(tester).first;
      expect(painter.trackColor.a, closeTo(0.03, 0.01));
      expect(painter.thickness, 8);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      // On the thumb: the track starts under the pinned header (its
      // padding.top, blueprint §2.13 O14), not at the table's top.
      final thumb = box.localToGlobal(_thumbAt(box, painter));
      await mouse.addPointer(location: thumb - const Offset(100, 0));
      await mouse.moveTo(thumb);
      await tester.pump();
      expect(painter.thickness, 8);
      // The strip keeps room for the thickest thumb a slot's bar grows to
      // (a hovered Material thumb over a visible track).
      expect(
        tester.getSize(find.byType(MzTableScrollbarStrip)).height,
        12 + 2 * 2,
      );
    });

    testWidgets('a style goes over the look', (tester) async {
      const red = Color(0xFFFF0000);
      await _pump(
        tester,
        const MzTableScrollbars(
          thumbVisibility: true,
          style: MzScrollbarStyle(
            thumbColor: WidgetStatePropertyAll(red),
            radius: Radius.zero,
            minThumbLength: 30,
          ),
        ),
      );
      for (final (_, painter) in _painters(tester)) {
        expect(painter.color, red);
        expect(painter.radius, Radius.zero);
        expect(painter.minLength, 30);
        expect(painter.crossAxisMargin, 2, reason: "the look's");
      }
    });

    test('merge puts the other style on top', () {
      const a = MzScrollbarStyle(crossAxisMargin: 1, minThumbLength: 10);
      const b = MzScrollbarStyle(crossAxisMargin: 3);
      expect(a.merge(null), same(a));
      expect(
        a.merge(b),
        const MzScrollbarStyle(crossAxisMargin: 3, minThumbLength: 10),
      );
    });

    test('a scrollbar style copies and lerps as ScrollbarThemeData does', () {
      const a = MzScrollbarStyle(
        crossAxisMargin: 0,
        radius: Radius.circular(2),
        thumbColor: WidgetStatePropertyAll(Color(0xff000000)),
        interactive: false,
      );
      const b = MzScrollbarStyle(
        crossAxisMargin: 10,
        radius: Radius.circular(6),
        thumbColor: WidgetStatePropertyAll(Color(0xffffffff)),
        interactive: true,
      );
      expect(a.copyWith(crossAxisMargin: 10).crossAxisMargin, 10);
      expect(a.copyWith(), a);
      final mid = MzScrollbarStyle.lerp(a, b, 0.5)!;
      expect(mid.crossAxisMargin, 5);
      expect(mid.radius, const Radius.circular(4));
      expect(
        mid.thumbColor!.resolve({}),
        Color.lerp(const Color(0xff000000), const Color(0xffffffff), 0.5),
      );
      expect(mid.interactive, isTrue);
      expect(MzScrollbarStyle.lerp(a, b, 0.2)!.interactive, isFalse);
      expect(MzScrollbarStyle.lerp(a, a, 0.5), same(a));
    });

    test('table scrollbars lerp their numbers, colours and style', () {
      const a = MzTableScrollbars(
        gutterExtent: 10,
        gutterColor: Color(0xff000000),
        style: MzScrollbarStyle(mainAxisMargin: 0),
      );
      const b = MzTableScrollbars(
        gutterExtent: 20,
        gutterColor: Color(0xffffffff),
        vertical: false,
        style: MzScrollbarStyle(mainAxisMargin: 4),
      );
      final mid = MzTableScrollbars.lerp(a, b, 0.5)!;
      expect(mid.gutterExtent, 15);
      expect(
        mid.gutterColor,
        Color.lerp(const Color(0xff000000), const Color(0xffffffff), 0.5),
      );
      expect(mid.style!.mainAxisMargin, 2);
      expect(mid.vertical, isFalse, reason: 'switches halfway');
      expect(MzTableScrollbars.lerp(a, b, 0.2)!.vertical, isTrue);
      expect(MzTableScrollbars.lerp(null, b, 0.2), isNull);
      expect(MzTableScrollbars.lerp(null, b, 0.7), b);
      final theme = const MzTableThemeData(scrollbars: a)
          .lerp(const MzTableThemeData(scrollbars: b), 0.5);
      expect(theme.scrollbars!.gutterExtent, 15);
    });
  });

  group('rebuild cost', () {
    testWidgets(
      'table builds do not rebuild the default horizontal scrollbar',
      (tester) async {
        Widget table(int count) => MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 400,
              child: MzTable.builder(
                rowCount: count,
                rowKey: _keyOf,
                columns: _m3Columns,
              ),
            ),
          ),
        );
        await tester.pumpWidget(table(100));
        await tester.pumpAndSettle();
        expect(find.byType(MzTableScrollbarStrip), findsOneWidget);
        var inBar = 0;
        var all = 0;
        debugOnRebuildDirtyWidget = (element, _) {
          all++;
          var under = element.widget is MzTableScrollbarStrip;
          if (!under) {
            element.visitAncestorElements((a) {
              if (a.widget is MzTableScrollbarStrip) under = true;
              return !under;
            });
          }
          if (under) inBar++;
        };
        addTearDown(() => debugOnRebuildDirtyWidget = null);
        for (var i = 0; i < 3; i++) {
          await tester.pumpWidget(table(100));
        }
        await tester.pumpWidget(table(120));
        debugOnRebuildDirtyWidget = null;
        expect(all, greaterThan(0));
        expect(inBar, 0);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    // Kept, the bar still follows the columns: new columns, wider ones, a
    // new pin, as a bar built afresh for them.
    testWidgets('the kept bar follows new columns', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget table(List<MzColumnNode> columns) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 400,
            child: MzTable.builder(
              rowCount: 100,
              rowKey: _keyOf,
              columns: columns,
              horizontalDetails: ScrollableDetails.horizontal(
                controller: controller,
              ),
            ),
          ),
        ),
      );
      ScrollPosition bar() => controller.position;
      Future<(double, double, EdgeInsetsGeometry?)> extents(
        List<MzColumnNode> columns,
      ) async {
        await tester.pumpWidget(table(columns));
        await tester.pumpAndSettle();
        final scrollbar = tester.widget<RawScrollbar>(
          scrollAreaBar(controller),
        );
        return (
          bar().maxScrollExtent,
          bar().viewportDimension,
          scrollbar.padding,
        );
      }

      final wider = _columnsOf(20, width: 150);
      final more = _columnsOf(25);
      final unpinned = _columnsOf(25, pinned: false);
      final kept = [
        await extents(_m3Columns),
        await extents(wider),
        await extents(more),
        await extents(unpinned),
      ];
      final fresh = <(double, double, EdgeInsetsGeometry?)>[];
      for (final columns in [_m3Columns, wider, more, unpinned]) {
        await tester.pumpWidget(const SizedBox());
        fresh.add(await extents(columns));
      }
      expect(kept, fresh);
      expect(kept.toSet(), hasLength(4));
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });

  group('strip cost', () {
    testWidgets('the scrollbar strip mounts no cells', (tester) async {
      final cols = [
        for (var c = 0; c < 300; c++)
          MzColumn(
            id: 'c$c',
            title: 'C$c',
            width: const MzColumnWidth.fixed(120),
            text: (r) => bigRows[r].at(c % columnCountBig),
          ),
      ];
      await pumpBigTable(
        tester,
        MzTable.builder(
          rowCount: rowCountBig,
          rowKey: (i) => bigRows[i].id,
          columns: cols,
        ),
      );
      final strip = find.byType(MzTableScrollbarStrip);
      expect(strip, findsOneWidget);
      final cells = find.descendant(
        of: strip,
        matching: find.byType(KeyedSubtree),
      );
      // The bars' own notification contexts are the strip's only subtrees.
      expect(
        tester.widgetList<KeyedSubtree>(cells).every((w) => w.key is GlobalKey),
        isTrue,
      );
      expect(
        find.descendant(of: strip, matching: find.byType(RawMzTableRow)),
        findsNothing,
      );
    });
  });

  group('strip', () {
    testWidgets(
      'defaults: horizontal strip under the rows, inside the table',
      (tester) async {
        await tester.pumpWidget(_m5Host(_m5Table(const MzTableScrollbars())));
        expect(_strip, findsOneWidget);
        final strip = tester.getRect(_strip);
        expect(strip.bottom, 300);
        expect(strip.left, 0);
        expect(strip.width, 400);
        // Room for Flutter's thickest thumb and its margins.
        expect(strip.height, 12);
        expect(_verticalPainters(tester), hasLength(1));
      },
      // The table shows the strip where Flutter shows a mouse scrollbar (the
      // desktop platforms, ScrollBehavior.buildScrollbar).
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    group("the strip's pin shadow", () {
      testWidgets("the strip continues the rows' pinned divider and shadow", (
        tester,
      ) async {
        await tester.pumpWidget(
          _m5Host(
            _m5Table(
              const MzTableScrollbars(
                horizontalPlacement: MzScrollbarPlacement.inside,
              ),
            ),
          ),
        );
        // The divider and the shadow of the rows' pins, down the strip.
        expect(
          _strip,
          paints
            ..rect(rect: const Rect.fromLTWH(60, 0, 3, 12))
            ..line(p1: const Offset(59.5, 0), p2: const Offset(59.5, 12)),
        );

        await tester.pumpWidget(
          _m5Host(
            _m5Table(
              const MzTableScrollbars(
                horizontalPlacement: MzScrollbarPlacement.inside,
                gutterLines: false,
              ),
            ),
          ),
        );
        expect(_strip, isNot(paints..line()));
        expect(
          _strip,
          isNot(paints..rect(rect: const Rect.fromLTWH(60, 0, 3, 12))),
        );
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      testWidgets(
        "the strip paints the rows' pin shadow and divider, and no cells",
        (tester) async {
          await tester.pumpWidget(
            _m5Host(
              _m5Table(
                const MzTableScrollbars(
                  horizontalPlacement: MzScrollbarPlacement.inside,
                ),
              ),
            ),
          );
          // As wide as the rows: a 60px pin at each side of the 400px table.
          expect(tester.getSize(_strip), const Size(400, 12));
          expect(
            _strip,
            paints
              ..rect(rect: const Rect.fromLTWH(60, 0, 3, 12))
              ..rect(rect: const Rect.fromLTWH(337, 0, 3, 12))
              ..line(p1: const Offset(59.5, 0), p2: const Offset(59.5, 12))
              ..line(p1: const Offset(340.5, 0), p2: const Offset(340.5, 12)),
          );
          expect(
            find.descendant(of: _strip, matching: find.byType(RawMzTableRow)),
            findsNothing,
          );
        },
        variant: TargetPlatformVariant.only(TargetPlatform.linux),
      );
    });

    testWidgets('either scrollbar can be turned off', (tester) async {
      await tester.pumpWidget(
        _m5Host(_m5Table(const MzTableScrollbars(horizontal: false))),
      );
      expect(_strip, findsNothing);
      expect(_verticalPainters(tester), hasLength(1));

      await tester.pumpWidget(
        _m5Host(_m5Table(const MzTableScrollbars(vertical: false))),
      );
      await tester.pump();
      expect(_strip, findsOneWidget);
      expect(_verticalPainters(tester), isEmpty);
    }, variant: TargetPlatformVariant.desktop());

    group('whole-width track', () {
      testWidgets('a whole-width track spans the pinned columns', (
        tester,
      ) async {
        final horizontal = ScrollController();
        addTearDown(horizontal.dispose);
        await tester.pumpWidget(
          _m5Host(
            _m5Table(
              const MzTableScrollbars(
                thumbVisibility: true,
                horizontalSpan: MzScrollbarSpan.table,
              ),
              horizontal: horizontal,
            ),
          ),
        );
        await tester.pump();
        // Flutter's own scrollbar over the whole strip, linked to the rows'
        // scroll: the thumb starts at the table's start edge.
        final strip = tester.getRect(_strip);
        expect(strip.width, 400);
        final body = find.descendant(
          of: _strip,
          matching: find.byWidgetPredicate((w) => w is RawScrollbar),
        );
        expect(tester.getRect(body), strip);
        // Shown (thumbVisibility) once its fade-in ran.
        await tester.pumpAndSettle();
        Rect thumb() {
          Rect? rect;
          expect(
            find.descendant(of: body, matching: find.byType(CustomPaint)).first,
            paints..everything((method, args) {
              if (method == #drawRRect) rect = (args[0] as RRect).outerRect;
              if (method == #drawRect) rect = args[0] as Rect;
              return true;
            }),
          );
          return rect!.shift(tester.getTopLeft(body));
        }

        expect(thumb().left, moreOrLessEquals(strip.left));
        // At the end of the scroll the thumb reaches the table's end edge.
        horizontal.jumpTo(horizontal.position.maxScrollExtent);
        await tester.pump();
        expect(thumb().right, moreOrLessEquals(strip.right));

        // Over the body only, Flutter's scrollbar covers the body's width:
        // its track is kept off the pins by the bar's padding (§2.13 of
        // the design: MzScrollbarSpan maps to padding), so the thumb runs
        // from the body's start edge to its end edge.
        await tester.pumpWidget(
          _m5Host(
            _m5Table(
              const MzTableScrollbars(thumbVisibility: true),
              horizontal: horizontal,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<RawScrollbar>(body).padding,
          const EdgeInsets.only(left: 60, right: 60),
        );
        expect(thumb().right, moreOrLessEquals(400 - 60));
        horizontal.jumpTo(0);
        await tester.pump();
        expect(thumb().left, moreOrLessEquals(60));
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
    });

    testWidgets('the scrollbar style reaches both scrollbars', (tester) async {
      await tester.pumpWidget(
        _m5Host(
          _m5Table(
            const MzTableScrollbars(
              style: MzScrollbarStyle(crossAxisMargin: 6),
            ),
          ),
        ),
      );
      // The strip makes room for the larger margins.
      expect(tester.getRect(_strip).height, 8 + 12);
      final painters = [
        for (final box
            in tester.allRenderObjects.whereType<RenderCustomPaint>())
          if (box.foregroundPainter case final ScrollbarPainter painter)
            painter,
      ];
      expect(painters, hasLength(2));
      for (final painter in painters) {
        expect(painter.crossAxisMargin, 6);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    test('copyWith and equality cover the new settings', () {
      const bars = MzTableScrollbars();
      final changed = bars.copyWith(
        vertical: false,
        horizontalSpan: MzScrollbarSpan.table,
        gutterExtent: 10,
      );
      expect(changed == bars, isFalse);
      expect(changed.vertical, isFalse);
      expect(changed.horizontal, isTrue);
      expect(changed.copyWith(), changed);
      expect(changed.copyWith().hashCode, changed.hashCode);
      expect(
        const MzPinShadow().copyWith(scrollArea: true) == const MzPinShadow(),
        isFalse,
      );
    });

    group('scroll area shadow', () {
      testWidgets('scroll areas get an edge shadow when asked', (tester) async {
        final columns = <MzColumnNode>[
          const MzColumn(
            id: 'p',
            width: MzColumnWidth.fixed(50),
            pin: MzColumnPin.leading,
          ),
          for (var i = 0; i < 3; i++)
            MzColumn(
              id: 'f$i',
              width: const MzColumnWidth.fixed(100),
              pin: MzColumnPin.leadingScrollArea,
            ),
          for (var i = 0; i < 4; i++)
            MzColumn(id: 'b$i', width: const MzColumnWidth.fixed(100)),
        ];
        final area = ScrollController();
        addTearDown(area.dispose);
        Future<RenderObject> pump(MzPinShadow shadow) async {
          await tester.pumpWidget(
            _m5Host(
              MzTableTheme.merge(
                data: MzTableThemeData(
                  pinTheme: MzTablePinThemeData(shadow: shadow),
                ),
                child: MzTable.builder(
                  rowCount: 1,
                  header: null,
                  itemExtent: 40,
                  columns: columns,
                  pinning: const MzTablePinning(
                    leadingExtent: MzPinExtent.pixels(150),
                  ),
                  leadingAreaDetails: ScrollableDetails.horizontal(
                    controller: area,
                  ),
                ),
              ),
            ),
          );
          return tester.renderObject(dataRow(0));
        }

        const always = MzPinShadow(
          width: 4,
          visibility: MzPinShadowVisibility.always,
        );
        // The region's start edge is x 50; the plain pin edge shadow is at
        // 200.
        var row = await pump(always);
        expect(row, paints..rect(rect: const Rect.fromLTWH(200, 0, 4, 40)));
        expect(row, paintsExactlyCountTimes(#drawRect, 1));

        row = await pump(always.copyWith(scrollArea: true));
        expect(
          row,
          paints
            ..rect(rect: const Rect.fromLTWH(200, 0, 4, 40))
            ..rect(rect: const Rect.fromLTWH(50, 0, 4, 40)),
        );

        // Scrolled under: only once the region scrolls.
        const under = MzPinShadow(width: 4, scrollArea: true);
        row = await pump(under);
        expect(row, paintsExactlyCountTimes(#drawRect, 0));
        area.jumpTo(40);
        await tester.pump();
        expect(row, paints..rect(rect: const Rect.fromLTWH(50, 0, 4, 40)));
        expect(row, paintsExactlyCountTimes(#drawRect, 1));
      });
    });

    testWidgets('scroll area-region thumbs show only over the body span', (
      tester,
    ) async {
      final columns = <MzColumnNode>[
        const MzColumn(
          id: 'p',
          width: MzColumnWidth.fixed(50),
          pin: MzColumnPin.leading,
        ),
        for (var i = 0; i < 3; i++)
          MzColumn(
            id: 'f$i',
            width: const MzColumnWidth.fixed(100),
            pin: MzColumnPin.leadingScrollArea,
          ),
        for (var i = 0; i < 4; i++)
          MzColumn(id: 'b$i', width: const MzColumnWidth.fixed(100)),
      ];
      final area = ScrollController();
      addTearDown(area.dispose);
      const pinning = MzTablePinning(leadingExtent: MzPinExtent.pixels(150));
      await tester.pumpWidget(
        _m5Host(
          _m5Table(
            const MzTableScrollbars(thumbVisibility: true),
            columns: columns,
            pinning: pinning,
            leadingArea: area,
          ),
        ),
      );
      await tester.pump();
      final thumb = scrollAreaBar(area);
      expect(thumb, findsOneWidget);
      await tester.pumpWidget(
        _m5Host(
          _m5Table(
            const MzTableScrollbars(
              thumbVisibility: true,
              horizontalSpan: MzScrollbarSpan.table,
            ),
            columns: columns,
            pinning: pinning,
            leadingArea: area,
          ),
        ),
      );
      await tester.pump();
      expect(thumb, findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('dragging the horizontal thumb scrolls the rows', (
      tester,
    ) async {
      final horizontal = ScrollController();
      addTearDown(horizontal.dispose);
      await tester.pumpWidget(
        _m5Host(
          _m5Table(
            const MzTableScrollbars(
              thumbVisibility: true,
              horizontalSpan: MzScrollbarSpan.table,
            ),
            horizontal: horizontal,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(horizontal.offset, 0);
      // The thumb starts at the table's start, over the leading pin.
      final strip = tester.getRect(_strip);
      final gesture = await tester.startGesture(Offset(20, strip.bottom - 4));
      await tester.pumpAndSettle();
      await gesture.moveBy(const Offset(60, 0));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pump();
      expect(horizontal.offset, greaterThan(0));
    }, variant: TargetPlatformVariant.desktop());

    testWidgets(
      'the strip follows a drag preview: a resize past the width shows its bar',
      (tester) async {
        await tester.pumpWidget(
          _m5Host(
            MzTable.builder(
              rowCount: 20,
              columns: [
                for (final id in ['a', 'b', 'c'])
                  MzColumn(
                    id: id,
                    title: id,
                    width: const MzColumnWidth.resizable(100, maxExtent: 400),
                    text: (i) => '$id$i',
                  ),
              ],
              columnResizing: MzColumnResizing(onResize: (_) {}),
            ),
          ),
        );
        Finder bar() => find.descendant(
          of: _strip,
          matching: find.byWidgetPredicate((w) => w is RawScrollbar),
        );
        expect(bar(), findsNothing, reason: '300 of columns in 400');
        final g = await tester.startGesture(
          const Offset(98, 15),
          kind: PointerDeviceKind.mouse,
        );
        await g.moveBy(const Offset(150, 0));
        await tester.pump();
        expect(bar(), findsOneWidget, reason: 'the preview is 450 wide');
        await g.up();
        await tester.pump(kDoubleTapTimeout);
        // Not applied: the app's widths fit again.
        expect(bar(), findsNothing);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );
  });

  group('wheel', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.macOS);

    for (final (name, bars) in [
      ('the default bar', null),
      ('a visible bar', const MzTableScrollbars(thumbVisibility: true)),
    ]) {
      for (final dx in [130.0, 400.0]) {
        testWidgets('a vertical wheel over $name scrolls the rows (x $dx)', (
          tester,
        ) async {
          final horizontal = ScrollController();
          addTearDown(horizontal.dispose);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 600,
                  height: 400,
                  child: MzTableTheme.merge(
                    data: MzTableThemeData(dataRowHeight: 40, scrollbars: bars),
                    child: MzTable.builder(
                      rowCount: 100,
                      rowKey: (i) => i,
                      columns: _m6Wide(),
                      horizontalDetails: ScrollableDetails.horizontal(
                        controller: horizontal,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final scrollable = find
              .descendant(
                of: find.byType(MzTable),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Scrollable && w.axisDirection == AxisDirection.down,
                ),
              )
              .first;
          double pixels() =>
              tester.state<ScrollableState>(scrollable).position.pixels;
          final bottom = tester.getBottomLeft(find.byType(MzTable)).dy;
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.removePointer);
          await mouse.addPointer(location: Offset(dx, bottom - 60));
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: Offset(dx, bottom - 60),
              scrollDelta: const Offset(0, 80),
            ),
          );
          await tester.pumpAndSettle();
          expect(pixels(), 80);
          // Near the bottom: the thumb fades in, then the wheel.
          await mouse.moveTo(Offset(dx, bottom - 4));
          await tester.pumpAndSettle();
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: Offset(dx, bottom - 4),
              scrollDelta: const Offset(0, 80),
            ),
          );
          await tester.pumpAndSettle();
          expect(pixels(), 160);
          expect(horizontal.offset, 0);
          // A sideways wheel there still scrolls the columns.
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: Offset(dx, bottom - 4),
              scrollDelta: const Offset(80, 0),
            ),
          );
          await tester.pumpAndSettle();
          expect(horizontal.offset, 80);
          expect(pixels(), 160);
        }, variant: desktop);
      }
    }
  });

  group('scrollbar style diagnostics, lerp, merge, and strip intrinsics', () {
    test('MzScrollbarStyle debugFillProperties, ==, hashCode, merge, lerp', () {
      const a = MzScrollbarStyle(
        thumbVisibility: WidgetStatePropertyAll(true),
        thickness: WidgetStatePropertyAll(8),
        trackVisibility: WidgetStatePropertyAll(true),
        radius: Radius.circular(4),
        thumbColor: WidgetStatePropertyAll(Color(0xFF112233)),
        trackColor: WidgetStatePropertyAll(Color(0xFF445566)),
        trackBorderColor: WidgetStatePropertyAll(Color(0xFF778899)),
        crossAxisMargin: 2,
        mainAxisMargin: 4,
        minThumbLength: 32,
        interactive: true,
      );
      const b = MzScrollbarStyle(
        thumbVisibility: WidgetStatePropertyAll(false),
        thickness: WidgetStatePropertyAll(12),
        trackVisibility: WidgetStatePropertyAll(false),
        radius: Radius.circular(8),
        thumbColor: WidgetStatePropertyAll(Color(0xFFAABBCC)),
        trackColor: WidgetStatePropertyAll(Color(0xFFDDEEFF)),
        trackBorderColor: WidgetStatePropertyAll(Color(0xFF000000)),
        crossAxisMargin: 4,
        mainAxisMargin: 6,
        minThumbLength: 48,
        interactive: false,
      );
      expect(a, a.merge(null));
      expect(a.merge(b), b);
      expect(a.hashCode, a.merge(null).hashCode);
      expect(a == b, isFalse);
      expect(MzScrollbarStyle.lerp(a, a, 0.5), a);
      expect(MzScrollbarStyle.lerp(a, b, 0), a);
      expect(MzScrollbarStyle.lerp(a, b, 1), b);
      final mid = MzScrollbarStyle.lerp(a, b, 0.5)!;
      expect(mid.thickness?.resolve(const {}), 10);
      expect(mid.crossAxisMargin, 3);
      final diag = a.toDiagnosticsNode().toStringDeep();
      expect(diag, contains('thumbVisibility'));
      expect(diag, contains('crossAxisMargin'));
      expect(diag, contains('minThumbLength'));
    });

    testWidgets(
      'trailing scroll area strip, autoHeader live metrics, footer gutter '
      'line, and pin->unpin shader cleanup',
      (tester) async {
        var pinned = true;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return MzTableTheme(
                    data: const MzTableThemeData(
                      border: MzTableBorder(
                        row: BorderSide(),
                        header: BorderSide(),
                        footer: BorderSide(),
                        column: BorderSide(),
                        pinned: BorderSide(),
                      ),
                      scrollbars: MzTableScrollbars(
                        thumbVisibility: true,
                        horizontalPlacement: MzScrollbarPlacement.inside,
                        verticalPlacement: MzScrollbarPlacement.inside,
                      ),
                    ),
                    child: SizedBox(
                      width: 400,
                      height: 220,
                      child: MzTable.builder(
                        rowCount: 30,
                        rowKey: (i) => i,
                        header: const MzTableHeader(autoHeight: true),
                        footer: MzTableFooter(
                          cellBuilder: (_, col) => Text(col.id.toString()),
                        ),
                        pinning: pinned
                            ? const MzTablePinning(
                                trailingExtent: MzPinExtent.pixels(120),
                              )
                            : null,
                        columns: [
                          for (var i = 0; i < 6; i++)
                            MzColumn(
                              id: 'c$i',
                              title: 'Column $i Header',
                              pin: pinned && i >= 4
                                  ? MzColumnPin.trailingScrollArea
                                  : MzColumnPin.none,
                              width: const MzColumnWidth.fixed(100),
                              text: (r) => 'v$r-$i',
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final stripRo = tester.renderObject<RenderBox>(
          find.byType(MzTableScrollbarStrip).first,
        );
        expect(stripRo.getMinIntrinsicWidth(20), 0);
        expect(stripRo.getMaxIntrinsicWidth(20), 0);
        expect(stripRo.getMinIntrinsicHeight(400), greaterThan(0));
        expect(stripRo.getMaxIntrinsicHeight(400), greaterThan(0));
        expect(
          stripRo.getDryLayout(const BoxConstraints(maxWidth: 400)).height,
          greaterThan(0),
        );
        // Unpin to clear _edges shader cache cleanly (#11 P1 #7).
        rebuild(() => pinned = false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'scrollbar host baseline, live header metrics, and trackpad panZoom',
      (tester) async {
        var headerText = 'Short';
        late StateSetter rebuild;
        await pumpTable(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return Baseline(
                baseline: 40,
                baselineType: TextBaseline.alphabetic,
                child: SizedBox(
                  width: 300,
                  height: 220,
                  child: MzTableTheme(
                    data: const MzTableThemeData(
                      scrollbars: MzTableScrollbars(),
                    ),
                    child: MzTable.builder(
                      rowCount: 15,
                      rowKey: (i) => i,
                      header: const MzTableHeader(autoHeight: true),
                      columns: [
                        for (var i = 0; i < 6; i++)
                          MzColumn(
                            id: 'c$i',
                            title: i == 0 ? headerText : 'C$i',
                            headerMaxLines: 3,
                            width: const MzColumnWidth.fixed(90),
                            text: (r) => '$i-$r',
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
        // Grow autoHeight header to trigger live header-height metric update.
        rebuild(() => headerText = 'Line one\nLine two\nLine three');
        await tester.pumpAndSettle();
        // Trackpad horizontal pan-zoom over the body exercises recognizer.
        final center = tester.getCenter(find.byType(MzTable));
        final g = await tester.startGesture(
          center,
          kind: PointerDeviceKind.trackpad,
        );
        await g.moveBy(const Offset(-40, 0));
        await tester.pump();
        await g.up();
        await g.removePointer();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ScrollBehavior wrapper forwards getPlatform and hosted strip swaps slot '
      'listeners cleanly when toggled between hosted and inline',
      (tester) async {
        TargetPlatform? seenPlatform;
        await pumpTable(
          tester,
          MzTable.builder(
            rowCount: 3,
            columns: [
              MzColumn(
                id: 'a',
                width: const MzColumnWidth.fixed(120),
                cellBuilder: (ctx, cell) {
                  seenPlatform = const MzTableScrollBehavior(
                    ScrollBehavior(),
                    MzTableScrollbars(),
                  ).getPlatform(ctx);
                  return Text('r${cell.row}');
                },
              ),
            ],
          ),
        );
        expect(seenPlatform, isNotNull);

        // Swap slot on MzTableScrollbarStrip while attached.
        final s1 = MzScrollbarHostSlot();
        final s2 = MzScrollbarHostSlot();
        addTearDown(s1.dispose);
        addTearDown(s2.dispose);
        var active = s1;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return MzTableScrollbarStrip.hosted(slot: active);
                },
              ),
            ),
          ),
        );
        rebuild(() => active = s2);
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'inside horizontal scrollbar strip disposes cached pin-edge shaders on '
      'gutterLines toggle, unpinning, widening viewport, detach, and unmount',
      (tester) async {
        var gutterLines = true;
        var pinned = true;
        var width = 300.0;
        var wrapped = false;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  final table = SizedBox(
                    width: width,
                    height: 240,
                    child: MzTableTheme(
                      data: MzTableThemeData(
                        dataRowHeight: 40,
                        border: const MzTableBorder(pinned: _line),
                        pinTheme: const MzTablePinThemeData(shadow: _shadow),
                        scrollbars: MzTableScrollbars(
                          horizontalPlacement: MzScrollbarPlacement.inside,
                          gutterLines: gutterLines,
                        ),
                      ),
                      child: MzTable.builder(
                        rowCount: 10,
                        rowKey: (i) => i,
                        columns: [
                          MzColumn(
                            id: 'lead',
                            width: const MzColumnWidth.fixed(60),
                            pin: pinned
                                ? MzColumnPin.leading
                                : MzColumnPin.none,
                            text: (i) => 'L$i',
                          ),
                          for (var c = 0; c < 6; c++)
                            MzColumn(
                              id: 'c$c',
                              width: const MzColumnWidth.fixed(100),
                              text: (i) => 'r$i-c$c',
                            ),
                          MzColumn(
                            id: 'trail',
                            width: const MzColumnWidth.fixed(60),
                            pin: pinned
                                ? MzColumnPin.trailing
                                : MzColumnPin.none,
                            text: (i) => 'T$i',
                          ),
                        ],
                      ),
                    ),
                  );
                  return Align(
                    alignment: Alignment.topLeft,
                    child: wrapped
                        ? ColoredBox(
                            color: const Color(0x00000000),
                            child: table,
                          )
                        : table,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        List<ui.Shader> captureStripShaders() {
          final seen = <ui.Shader>[];
          expect(
            find.byType(MzTableScrollbarStrip),
            paints..everything((method, args) {
              if (method == #drawRect && args[1] is Paint) {
                final s = (args[1] as Paint).shader;
                if (s != null) seen.add(s);
              }
              return true;
            }),
          );
          return seen;
        }

        // Initial pinned overflow paints live shaders.
        final first = captureStripShaders();
        expect(first, isNotEmpty);
        expect(first.every((s) => !s.debugDisposed), isTrue);

        // Disabling gutterLines disposes cached shaders.
        rebuild(() => gutterLines = false);
        await tester.pump();
        expect(first.every((s) => s.debugDisposed), isTrue);

        // Re-enable, capture, then unpin all columns -> disposes shaders.
        rebuild(() => gutterLines = true);
        await tester.pump();
        final second = captureStripShaders();
        expect(second, isNotEmpty);
        rebuild(() => pinned = false);
        await tester.pump();
        expect(second.every((s) => s.debugDisposed), isTrue);

        // Re-pin, capture, then widen past overflow -> disposes shaders.
        rebuild(() => pinned = true);
        await tester.pump();
        final third = captureStripShaders();
        expect(third, isNotEmpty);
        rebuild(() => width = 1000.0);
        await tester.pump();
        expect(third.every((s) => s.debugDisposed), isTrue);

        // Narrow again, capture, then reparent (detach) -> disposes shaders.
        rebuild(() => width = 300.0);
        await tester.pump();
        final fourth = captureStripShaders();
        expect(fourth, isNotEmpty);
        rebuild(() => wrapped = true);
        await tester.pump();
        expect(fourth.every((s) => s.debugDisposed), isTrue);

        // Capture after reparent, then unmount (dispose) -> disposes remaining.
        final fifth = captureStripShaders();
        expect(fifth, isNotEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
        expect(fifth.every((s) => s.debugDisposed), isTrue);
      },
    );
  });
}

// --- Helpers from mz_table_scrollbars_box_test.dart ---
final _desktop = TargetPlatformVariant.only(TargetPlatform.macOS);

/// Flutter's scrollbars: RawScrollbar and the ones built on it (the
/// Material Scrollbar's). The table's horizontal bar is a RawScrollbar
/// (ScrollBehavior.buildScrollbar builds no horizontal bar); the legacy
/// Material looks made both Material ones, which come with material.dart
/// (stage 7).
final Finder _scrollbars = find.byWidgetPredicate((w) => w is RawScrollbar);

List<MzColumnNode> _wide({bool trailingPin = false}) => [
  for (var i = 0; i < 20; i++)
    MzColumn(
      id: 'c$i',
      width: const MzColumnWidth.fixed(100),
      pin: i == 0
          ? MzColumnPin.leading
          : trailingPin && i == 19
          ? MzColumnPin.trailing
          : MzColumnPin.none,
      cellBuilder: (_, cell) => Text('c$i-${cell.row}'),
    ),
];

const _scrollbarStyle = MzTableThemeData(
  dataRowHeight: 40,
  scrollbars: MzTableScrollbars(thumbVisibility: true),
);

Widget _host(Widget table) => MaterialApp(
  home: Scaffold(body: SizedBox(width: 600, height: 400, child: table)),
);

Widget _table(
  ScrollController horizontal, {
  bool trailingPin = false,
  MzTableHeader? header = const MzTableHeader(),
  ScrollController? vertical,
}) => MzTable.builder(
  rowCount: 100,
  rowKey: (i) => i,
  columns: _wide(trailingPin: trailingPin),
  header: header,
  verticalDetails: ScrollableDetails.vertical(controller: vertical),
  horizontalDetails: ScrollableDetails.horizontal(controller: horizontal),
);

// The horizontal thumb's span in global x, found by hit testing the
// painter of the table's horizontal scrollbar.
(double, double) _horizontalThumb(WidgetTester tester) {
  final paint = tester.allRenderObjects
      .whereType<RenderCustomPaint>()
      .firstWhere(
        (box) =>
            box.foregroundPainter is ScrollbarPainter && box.size.height < 30,
      );
  final painter = paint.foregroundPainter! as ScrollbarPainter;
  double? first;
  double? last;
  for (var x = 0.0; x <= paint.size.width; x += 0.5) {
    final at = Offset(x, paint.size.height - 4);
    if (painter.hitTestOnlyThumbInteractive(at, PointerDeviceKind.mouse)) {
      first ??= x;
      last = x;
    }
  }
  expect(first, isNotNull, reason: 'no horizontal thumb painted');
  final origin = paint.localToGlobal(Offset.zero).dx;
  return (origin + first!, origin + last!);
}

Future<ScrollController> _pumpWide(
  WidgetTester tester, {
  bool trailingPin = false,
  TextDirection direction = TextDirection.ltr,
}) async {
  final horizontal = ScrollController();
  addTearDown(horizontal.dispose);
  await tester.pumpWidget(
    _host(
      Directionality(
        textDirection: direction,
        child: MzTableTheme.merge(
          data: _scrollbarStyle,
          child: _table(horizontal, trailingPin: trailingPin),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return horizontal;
}

// --- Helpers from mz_table_scrollbars_look_test.dart ---
final List<MzColumn> _columns = [
  for (var c = 0; c < 8; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(100),
      text: (i) => 'r$i-c$c',
    ),
];

Future<void> _pump(WidgetTester tester, MzTableScrollbars scrollbars) async {
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xFF000000),
      pageRouteBuilder: <T>(settings, builder) =>
          PageRouteBuilder<T>(pageBuilder: (context, _, _) => builder(context)),
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 300,
          child: MzTableTheme(
            data: MzTableThemeData(dataRowHeight: 40, scrollbars: scrollbars),
            child: MzTable.builder(
              rowCount: 40,
              rowKey: (i) => i,
              columns: _columns,
            ),
          ),
        ),
      ),
    ),
  );
  // The painters place their thumbs as the first frame paints; visible
  // thumbs fade in.
  await tester.pumpAndSettle();
}

/// The scrollbar painters, the vertical one first.
List<(RenderCustomPaint, ScrollbarPainter)> _painters(WidgetTester tester) {
  final all = [
    for (final box in tester.allRenderObjects.whereType<RenderCustomPaint>())
      if (box.foregroundPainter case final ScrollbarPainter painter)
        (box, painter),
  ];
  return all..sort((a, b) => b.$1.size.height.compareTo(a.$1.size.height));
}

/// A point on the vertical thumb of [painter], painted on [box].
Offset _thumbAt(RenderBox box, ScrollbarPainter painter) {
  for (var y = 0.0; y < box.size.height; y += 1) {
    final at = Offset(box.size.width - 6, y);
    if (painter.hitTestOnlyThumbInteractive(at, PointerDeviceKind.mouse)) {
      return at;
    }
  }
  throw StateError('no thumb');
}

// --- Helpers from mz_table_scrollbars_rebuild_cost_test.dart ---
String _text(int row) => '$row';

List<MzColumnNode> _columnsOf(
  int count, {
  double width = 100,
  bool pinned = true,
}) => [
  for (var i = 0; i < count; i++)
    MzColumn(
      id: 'c$i',
      width: MzColumnWidth.fixed(width),
      pin: pinned && i == 0 ? MzColumnPin.leading : MzColumnPin.none,
      text: _text,
    ),
];

final List<MzColumnNode> _m3Columns = _columnsOf(20);

Object _keyOf(int i) => i;

// --- Helpers from mz_table_scrollbars_strip_test.dart ---
const _line = BorderSide(color: Color(0xFF00FF00));
const _shadow = MzPinShadow(width: 3, visibility: MzPinShadowVisibility.always);

/// A 60px leading pin, eight 100px body columns and a 60px trailing pin.
final _m5Columns = <MzColumnNode>[
  MzColumn(
    id: 'lead',
    width: const MzColumnWidth.fixed(60),
    pin: MzColumnPin.leading,
    text: (i) => 'L$i',
  ),
  for (var c = 0; c < 8; c++)
    MzColumn(
      id: 'c$c',
      width: const MzColumnWidth.fixed(100),
      text: (i) => 'r$i-c$c',
    ),
  MzColumn(
    id: 'trail',
    width: const MzColumnWidth.fixed(60),
    pin: MzColumnPin.trailing,
    text: (i) => 'T$i',
  ),
];

Widget _m5Host(Widget child) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 400, height: 300, child: child),
  ),
);

Widget _m5Table(
  MzTableScrollbars scrollbars, {
  List<MzColumnNode>? columns,
  ShapeBorder? shape,
  MzTablePinning? pinning,
  ScrollController? horizontal,
  ScrollController? leadingArea,
  MzPinShadow shadow = _shadow,
}) => MzTableTheme.merge(
  data: MzTableThemeData(
    dataRowHeight: 40,
    border: const MzTableBorder(pinned: _line),
    shape: shape,
    color: shape == null ? null : Colors.white,
    scrollbars: scrollbars,
    pinTheme: MzTablePinThemeData(shadow: shadow),
  ),
  child: MzTable.builder(
    rowCount: 40,
    rowKey: (i) => i,
    columns: columns ?? _m5Columns,
    pinning: pinning,
    horizontalDetails: ScrollableDetails.horizontal(controller: horizontal),
    leadingAreaDetails: leadingArea == null
        ? null
        : ScrollableDetails.horizontal(controller: leadingArea),
  ),
);

Finder get _strip => find.byType(MzTableScrollbarStrip);

/// The vertical scrollbar painters: Flutter's for the table's own scroll
/// view, tall ones only.
Iterable<RenderCustomPaint> _verticalPainters(WidgetTester tester) =>
    tester.allRenderObjects.whereType<RenderCustomPaint>().where(
      (box) =>
          box.foregroundPainter is ScrollbarPainter && box.size.height > 100,
    );

// --- Helpers from mz_table_scrollbars_wheel_test.dart ---
List<MzColumnNode> _m6Wide() => [
  for (var i = 0; i < 20; i++)
    MzColumn(
      id: 'c$i',
      width: const MzColumnWidth.fixed(100),
      pin: i == 0 ? MzColumnPin.leading : MzColumnPin.none,
      cellBuilder: (_, vicinity) => Text('${vicinity.column}-${vicinity.row}'),
    ),
];
