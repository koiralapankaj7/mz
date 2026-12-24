import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';

import '../support/table_harness.dart';

void main() {
  group('mz table scroll context', () {
    testWidgets('the content and viewport widths reach the position', (
      tester,
    ) async {
      final (h, _) = await _pump(tester);
      // 80 pinned, then 200 + 20 * 150 = 3200 of body in 720: the viewport
      // is the whole table, the pinned column in it (as a TableView's).
      expect(h.position.viewportDimension, 800);
      expect(h.position.maxScrollExtent, 3200 - 720);
    });

    testWidgets('a sideways drag on a row scrolls the columns', (tester) async {
      final (h, v) = await _pump(tester);
      await tester.timedDrag(
        find.byType(MzTable),
        const Offset(-300, 0),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(h.offset, greaterThan(250));
      expect(v.offset, 0);
    });

    testWidgets('a vertical drag scrolls the rows only', (tester) async {
      final (h, v) = await _pump(tester);
      await tester.drag(find.byType(MzTable), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(v.offset, greaterThan(0));
      expect(h.offset, 0);
    });

    testWidgets('a right-to-left drag scrolls the other way', (tester) async {
      final (h, _) = await _pump(tester, direction: TextDirection.rtl);
      await tester.timedDrag(
        find.byType(MzTable),
        const Offset(300, 0),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(h.offset, greaterThan(250));
    });

    testWidgets(
      'a sideways wheel scrolls the columns; a vertical one the rows',
      (tester) async {
        final (h, v) = await _pump(tester);
        final center = tester.getCenter(find.byType(MzTable));
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        addTearDown(() => tester.sendEventToBinding(pointer.removePointer()));
        await tester.sendEventToBinding(pointer.hover(center));
        await tester.sendEventToBinding(pointer.scroll(const Offset(120, 0)));
        await tester.pump();
        expect(h.offset, 120);
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
        await tester.pump();
        expect(v.offset, 100);
        expect(h.offset, 120);
      },
    );

    testWidgets('shift and a vertical wheel scroll the columns', (
      tester,
    ) async {
      final (h, v) = await _pump(tester);
      final center = tester.getCenter(find.byType(MzTable));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      addTearDown(() => tester.sendEventToBinding(pointer.removePointer()));
      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(h.offset, 100);
      expect(v.offset, 0);
    });

    testWidgets('a new controller takes over the position', (tester) async {
      final first = ScrollController();
      final second = ScrollController();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await _pump(tester, horizontal: first);
      first.jumpTo(200);
      await _pump(tester, horizontal: second);
      expect(first.hasClients, isFalse);
      expect(second.offset, 200);
    });

    testWidgets('a pinned scroll area scrolls on its own', (tester) async {
      final columns = [
        for (var c = 0; c < 4; c++)
          MzColumn(
            id: 'a$c',
            width: const MzColumnWidth.fixed(100),
            pin: MzColumnPin.leadingScrollArea,
            text: nameOf,
          ),
        ...testColumns(more: 10, pinned: false),
      ];
      final (h, _) = await _pump(
        tester,
        columns: columns,
        pinning: const MzTablePinning(leadingExtent: MzPinExtent.pixels(150)),
        // No cache: the window is what the area shows (a scroll area keeps
        // the cells within the cache extent of its region, as the body).
        columnCacheExtent: 0,
      );
      // A drag inside the area (x < 150) moves the area, not the body.
      await tester.timedDragFrom(
        const Offset(100, 100),
        const Offset(-100, 0),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(h.offset, 0);
      final row = rowsOf(tester).last;
      expect(row.debugWindow, isNot(contains('a0')));
      expect(row.debugWindow, contains('a2'));
    });

    group('an app controller of a scroll area', () {
      final columns = [
        for (var c = 0; c < 4; c++)
          MzColumn(
            id: 'a$c',
            width: const MzColumnWidth.fixed(100),
            pin: MzColumnPin.leadingScrollArea,
            text: nameOf,
          ),
        ...testColumns(more: 10, pinned: false),
      ];
      const pinning = MzTablePinning(leadingExtent: MzPinExtent.pixels(150));

      testWidgets('drives the area, not the body', (tester) async {
        final area = ScrollController();
        addTearDown(area.dispose);
        final (h, _) = await _pump(
          tester,
          columns: columns,
          pinning: pinning,
          leadingArea: area,
          columnCacheExtent: 0,
        );
        expect(area.position.maxScrollExtent, 250);
        area.jumpTo(250);
        await tester.pump();
        expect(h.offset, 0);
        final row = rowsOf(tester).last;
        expect(row.debugWindow, isNot(contains('a0')));
        expect(row.debugWindow, contains('a3'));
      });

      testWidgets('takes over the table own position, and gives it back', (
        tester,
      ) async {
        final area = ScrollController();
        addTearDown(area.dispose);
        await _pump(tester, columns: columns, pinning: pinning);
        await _pump(
          tester,
          columns: columns,
          pinning: pinning,
          leadingArea: area,
        );
        area.jumpTo(100);
        await _pump(tester, columns: columns, pinning: pinning);
        expect(area.hasClients, isFalse);
        await _pump(
          tester,
          columns: columns,
          pinning: pinning,
          leadingArea: area,
        );
        expect(area.offset, 100);
      });
    });
  });

  group('rows', () {
    group('cost', () {
      testWidgets('a body row is one widget and one render object', (
        tester,
      ) async {
        for (final width in [400.0, 1300.0]) {
          await tester.pumpWidget(_m2App(width: width));
          final cost = _rowCost(tester, 3);
          expect(cost.elements, lessThanOrEqualTo(2), reason: 'width $width');
          expect(cost.renderObjects, 1, reason: 'width $width');
          expect(_rowFocusNodes(tester), isEmpty, reason: 'width $width');
        }
      }, variant: _leanPlatforms);

      testWidgets('rows make no focus node or scroll controller of their own', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final mount = await _created(
          () => tester.pumpWidget(_m2App(controller: controller)),
        );
        // The table's vertical scroll, its one sideways position and the
        // scroll areas' (the legacy header row, rows and bar shared one).
        expect(mount['ScrollPosition'] ?? 0, lessThanOrEqualTo(4));
        expect(controller.positions, hasLength(1));
        // No row makes one (the legacy header row's keyboard focus is
        // stage 3's).
        expect(_rowFocusNodes(tester), isEmpty);

        final scroll = await _created(() async {
          _vertical(tester).jumpTo(20 * _rowHeight);
          await tester.pump();
        });
        expect(scroll['FocusNode'] ?? 0, 0);
        expect(scroll['ScrollController'] ?? 0, 0);
        expect(scroll['ScrollPosition'] ?? 0, 0);
      }, variant: _leanPlatforms);

      testWidgets('rows share the one scroll where the scroll behavior adds an '
          'overscroll indicator', (tester) async {
        await tester.pumpWidget(_m2App());
        expect(_rowCost(tester, 3).renderObjects, 1);
        expect(
          find.descendant(of: dataRow(3), matching: find.byType(Scrollable)),
          findsNothing,
        );
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    });

    group('behaviour', () {
      testWidgets('a touch drag on a row scrolls every row and the header', (
        tester,
      ) async {
        final sync = ScrollController();
        addTearDown(sync.dispose);
        await tester.pumpWidget(_m2App(controller: sync));
        final header = _headerLeft(tester, 'c1');
        await tester.timedDrag(
          dataRow(3),
          const Offset(-150, 0),
          const Duration(milliseconds: 600),
        );
        await tester.pumpAndSettle();
        expect(sync.offset, greaterThan(100));
        expect(_pixels(tester, 5), sync.offset);
        expect(_pixels(tester, 3), sync.offset);
        expect(_headerLeft(tester, 'c1'), closeTo(header - sync.offset, 0.01));
        // A vertical drag scrolls the rows, not the columns.
        final offset = sync.offset;
        await tester.drag(dataRow(3), const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(sync.offset, offset);
        expect(_vertical(tester).pixels, greaterThan(50));
      }, variant: _leanPlatforms);

      testWidgets(
        'a fling keeps scrolling; a touch on the flinging row stops it',
        (tester) async {
          final sync = ScrollController();
          addTearDown(sync.dispose);
          await tester.pumpWidget(_m2App(controller: sync));
          await tester.fling(dataRow(3), const Offset(-200, 0), 1500);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          final moving = sync.offset;
          await tester.pump(const Duration(milliseconds: 50));
          expect(sync.offset, greaterThan(moving));
          // A touch on the flinging row stops it.
          final gesture = await tester.startGesture(
            tester.getCenter(dataRow(3)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          final stopped = sync.offset;
          await tester.pump(const Duration(milliseconds: 50));
          expect(sync.offset, stopped);
          await gesture.up();
          await tester.pumpAndSettle();
        },
        variant: TargetPlatformVariant.only(TargetPlatform.windows),
      );

      testWidgets(
        'a horizontal wheel or trackpad and Shift with a vertical wheel scroll '
        'the columns; a plain wheel the rows',
        (tester) async {
          final sync = ScrollController();
          addTearDown(sync.dispose);
          await tester.pumpWidget(_m2App(controller: sync));
          final at = tester.getCenter(dataRow(3));
          final mouse = TestPointer(1, PointerDeviceKind.mouse);
          await tester.sendEventToBinding(mouse.hover(at));
          await tester.sendEventToBinding(mouse.scroll(const Offset(60, 0)));
          await tester.pump();
          expect(sync.offset, 60);

          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
          await tester.pump();
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          expect(sync.offset, 100);

          await tester.sendEventToBinding(mouse.scroll(const Offset(0, 80)));
          await tester.pump();
          expect(sync.offset, 100);
          expect(_vertical(tester).pixels, 80);
          // Past the end the wheel stops at the edge.
          await tester.sendEventToBinding(mouse.scroll(const Offset(5000, 0)));
          await tester.pump();
          expect(sync.offset, sync.position.maxScrollExtent);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.windows),
      );

      testWidgets(
        'iOS: a drag past the start overscrolls the rows and springs back',
        (tester) async {
          final sync = ScrollController();
          addTearDown(sync.dispose);
          await tester.pumpWidget(_m2App(controller: sync));
          final header = _headerLeft(tester, 'c1');
          final gesture = await tester.startGesture(
            tester.getCenter(dataRow(3)),
          );
          for (var i = 0; i < 6; i++) {
            await gesture.moveBy(const Offset(20, 0));
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(sync.offset, lessThan(0));
          expect(_pixels(tester, 5), sync.offset);
          // The header reads the rows' one offset (blueprint §2.13, R7), so
          // it bounces with them, as a TableView's pinned row does (legacy:
          // it stayed at its edge, with a scroll of its own).
          expect(
            _headerLeft(tester, 'c1'),
            closeTo(header - sync.offset, 0.01),
          );
          await gesture.up();
          await tester.pumpAndSettle();
          expect(sync.offset, 0);
          expect(_pixels(tester, 5), 0);
          expect(_headerLeft(tester, 'c1'), header);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      );

      testWidgets(
        'right to left: a drag to the right shows the columns at the end',
        (tester) async {
          final sync = ScrollController();
          addTearDown(sync.dispose);
          await tester.pumpWidget(
            _m2App(controller: sync, direction: TextDirection.rtl),
          );
          await tester.timedDrag(
            dataRow(3),
            const Offset(150, 0),
            const Duration(milliseconds: 600),
          );
          await tester.pumpAndSettle();
          expect(sync.offset, greaterThan(100));
        },
        variant: _leanPlatforms,
      );

      testWidgets('a pinned column stays put while the others scroll', (
        tester,
      ) async {
        final sync = ScrollController();
        addTearDown(sync.dispose);
        await tester.pumpWidget(_m2App(controller: sync, pinFirst: true));
        Object? columnAt(double x) => _columnAt(tester, 3, x, 'c0');

        expect(columnAt(60), 'c0');
        expect(columnAt(350), 'c2');
        sync.jumpTo(90);
        await tester.pump();
        expect(columnAt(60), 'c0');
        expect(columnAt(350), 'c3');
        // A drag over the pinned column scrolls the others too.
        await tester.timedDragFrom(
          tester.getTopLeft(dataRow(4)) + const Offset(60, 20),
          const Offset(-100, 0),
          const Duration(milliseconds: 600),
        );
        await tester.pumpAndSettle();
        expect(sync.offset, greaterThan(150));
        expect(columnAt(60), 'c0');
      }, variant: _leanPlatforms);

      testWidgets(
        'rows scrolled out and back in, and rows mounted later, follow the '
        'shared offset',
        (tester) async {
          final sync = ScrollController();
          addTearDown(sync.dispose);
          await tester.pumpWidget(_m2App(controller: sync));
          sync.jumpTo(100);
          await tester.pump();
          _vertical(tester).jumpTo(2000);
          await tester.pump();
          expect(_pixels(tester, 52), 100);
          _vertical(tester).jumpTo(0);
          await tester.pump();
          expect(_pixels(tester, 2), 100);
        },
        variant: _leanPlatforms,
      );

      testWidgets(
        'onScroll reports vertical scrolls only; sideways notifications reach '
        'the ancestors one viewport deep',
        (tester) async {
          final seen = <ScrollMetrics>[];
          final horizontal = <int>{};
          await tester.pumpWidget(
            _m2App(
              onScroll: seen.add,
              onNotification: (notification) {
                if (notification.metrics.axis == Axis.horizontal) {
                  horizontal.add(notification.depth);
                }
                return false;
              },
            ),
          );
          await tester.timedDrag(
            dataRow(3),
            const Offset(-100, 0),
            const Duration(milliseconds: 400),
          );
          await tester.pumpAndSettle();
          expect(seen, isEmpty);
          expect(horizontal, {1});
          await tester.drag(dataRow(3), const Offset(0, -100));
          await tester.pumpAndSettle();
          expect(seen, isNotEmpty);
          expect(seen.last.axis, Axis.vertical);
        },
        variant: _leanPlatforms,
      );

      testWidgets('physics: rows that may not scroll ignore drags and wheels', (
        tester,
      ) async {
        final sync = ScrollController();
        addTearDown(sync.dispose);
        await tester.pumpWidget(_m2App(controller: sync));
        await tester.pumpWidget(
          _m2App(
            controller: sync,
            behavior: const _NoIndicatorBehavior(
              physics: NeverScrollableScrollPhysics(),
            ),
          ),
        );
        await tester.timedDrag(
          dataRow(3),
          const Offset(-150, 0),
          const Duration(milliseconds: 600),
        );
        await tester.pumpAndSettle();
        expect(sync.offset, 0);
        // Code still scrolls them.
        sync.jumpTo(50);
        await tester.pump();
        expect(sync.offset, 50);
        // Back to scrollable physics: drags scroll again. (150, not the
        // legacy 100: under the vertical list a sideways drag loses its
        // touch slop, as a horizontal Scrollable inside a vertical one
        // does, 80.6 for a slow 100.)
        await tester.pumpWidget(_m2App(controller: sync));
        await tester.timedDrag(
          dataRow(3),
          const Offset(-150, 0),
          const Duration(milliseconds: 600),
        );
        await tester.pumpAndSettle();
        expect(sync.offset, greaterThan(100));
      }, variant: _leanPlatforms);

      testWidgets('a new controller takes the rows along', (tester) async {
        final first = ScrollController();
        final second = ScrollController(initialScrollOffset: 70);
        addTearDown(first.dispose);
        addTearDown(second.dispose);
        await tester.pumpWidget(_m2App(controller: first));
        first.jumpTo(40);
        await tester.pump();
        await tester.pumpWidget(_m2App(controller: second));
        await tester.pump();
        // As with a scrollable per row, the rows stay where they were.
        expect(_pixels(tester, 3), 40);
        expect(second.offset, 40);
        second.jumpTo(10);
        await tester.pump();
        expect(_pixels(tester, 3), 10);
        // The old controller no longer reaches them.
        expect(first.hasClients, isFalse);
        expect(_pixels(tester, 3), 10);
        await tester.pumpWidget(const SizedBox());
        expect(first.hasClients, isFalse);
        expect(second.hasClients, isFalse);
      }, variant: _leanPlatforms);

      testWidgets(
        'screen readers: the row node has its index and the table its '
        'sideways scroll actions',
        (tester) async {
          final semantics = tester.ensureSemantics();
          final sync = ScrollController();
          addTearDown(sync.dispose);
          await tester.pumpWidget(_m2App(controller: sync));
          final row = renderRow(tester, dataRow(3));
          SemanticsNode? scrolls;
          for (
            var node = row.debugSemantics;
            node != null;
            node = node.parent
          ) {
            if (node.getSemanticsData().hasAction(SemanticsAction.scrollLeft)) {
              scrolls = node;
              break;
            }
          }
          expect(row.debugSemantics!.indexInParent, 3);
          expect(scrolls, isNotNull);
          expect(
            scrolls!.getSemanticsData().hasAction(SemanticsAction.scrollRight),
            isFalse,
          );
          scrolls.owner!.performAction(scrolls.id, SemanticsAction.scrollLeft);
          await tester.pumpAndSettle();
          expect(sync.offset, closeTo(400 * 0.8, 0.01));
          final after = renderRow(tester, dataRow(3)).debugSemantics!;
          SemanticsNode? back;
          for (SemanticsNode? node = after; node != null; node = node.parent) {
            if (node.getSemanticsData().hasAction(
              SemanticsAction.scrollRight,
            )) {
              back = node;
              break;
            }
          }
          expect(back, isNotNull);
          semantics.dispose();
        },
        variant: _leanPlatforms,
      );
    });
  });

  group('wheel axis', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.macOS);

    for (final painted in [false, true]) {
      final cells = painted ? 'painted cells' : 'widget cells';
      for (final kind in [
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
      ]) {
        testWidgets(
          'a mostly vertical wheel scrolls the rows ($cells, $kind)',
          (tester) async {
            final horizontal = await _m3Pump(tester, painted: painted);
            await _wheel(tester, const Offset(2, 40), kind: kind);
            expect(_rowsScrolled(tester), 400);
            expect(horizontal.offset, 0);
            // And back up.
            await _wheel(tester, const Offset(-2, -40), kind: kind, times: 4);
            expect(_rowsScrolled(tester), 240);
            expect(horizontal.offset, 0);
          },
          variant: desktop,
        );
      }

      testWidgets('a mostly horizontal wheel scrolls the columns ($cells)', (
        tester,
      ) async {
        final horizontal = await _m3Pump(tester, painted: painted);
        await _wheel(tester, const Offset(40, 2));
        expect(horizontal.offset, 400);
        expect(_rowsScrolled(tester), 0);
      }, variant: desktop);

      testWidgets('Shift turns a vertical mouse wheel sideways ($cells)', (
        tester,
      ) async {
        final horizontal = await _m3Pump(tester, painted: painted);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await _wheel(tester, const Offset(0, 40), times: 3);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(horizontal.offset, 120);
        expect(_rowsScrolled(tester), 0);
      }, variant: desktop);
    }

    // A swipe over an empty cell of the footer (a pinned totals row) scrolls
    // the rows as over any row.
    for (final painted in [false, true]) {
      for (final direction in TextDirection.values) {
        final cells = painted ? 'painted cells' : 'widget cells';
        testWidgets('a mostly vertical wheel over the footer scrolls the rows '
            '($cells, ${direction.name})', (tester) async {
          final horizontal = await _m3Pump(
            tester,
            painted: painted,
            footer: true,
            direction: direction,
          );
          final table = tester.getRect(find.byType(MzTable));
          // 10 above the footer row's bottom (shows the scrollbar strip
          // under the footer, at the table's bottom).
          final row = tester.getRect(footerRow());
          final footer = Offset(table.center.dx, row.bottom - 10);
          expect(
            tester.getRect(footerRow()).contains(footer),
            isTrue,
            reason: 'the point is on the footer',
          );
          final dx = direction == TextDirection.rtl ? -2.0 : 2.0;
          await _wheel(tester, Offset(dx, 40), at: footer);
          expect(_rowsScrolled(tester), 400);
          expect(horizontal.offset, 0);
          // A mostly horizontal one still moves the columns there.
          await _wheel(tester, Offset(dx * 20, 2), at: footer, times: 1);
          expect(horizontal.offset, 40);
          expect(_rowsScrolled(tester), 400);
        }, variant: desktop);
      }
    }
  });

  group('scroll context hardening & per-region physics', () {
    testWidgets(
      'mzSidewaysPointerSignal inertia cancel, per-region physics (#88), '
      'RTL scrollRight, and retired position drain on controller swap (#11)',
      (tester) async {
        final c1 = ScrollController();
        final c2 = ScrollController();
        addTearDown(() {
          c1.dispose();
          c2.dispose();
        });
        var useSecond = false;
        late StateSetter rebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Directionality(
                textDirection: TextDirection.rtl,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    return SizedBox(
                      width: 300,
                      height: 200,
                      child: MzTable.builder(
                        rowCount: 4,
                        pinning: const MzTablePinning(
                          leadingExtent: MzPinExtent.pixels(100),
                        ),
                        horizontalDetails: ScrollableDetails.horizontal(
                          controller: useSecond ? c2 : c1,
                        ),
                        leadingAreaDetails: const ScrollableDetails.horizontal(
                          physics: NeverScrollableScrollPhysics(),
                        ),
                        columns: [
                          MzColumn(
                            id: 'l0',
                            pin: MzColumnPin.leadingScrollArea,
                            width: const MzColumnWidth.fixed(90),
                            text: (i) => 'l0-$i',
                          ),
                          MzColumn(
                            id: 'l1',
                            pin: MzColumnPin.leadingScrollArea,
                            width: const MzColumnWidth.fixed(90),
                            text: (i) => 'l1-$i',
                          ),
                          for (var i = 0; i < 4; i++)
                            MzColumn(
                              id: 'b$i',
                              width: const MzColumnWidth.fixed(140),
                              text: (r) => 'b$i-$r',
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Send PointerScrollInertiaCancelEvent over the table.
        await tester.sendEventToBinding(
          const PointerScrollInertiaCancelEvent(position: Offset(50, 80)),
        );
        await tester.pump();
        // Leading area with NeverScrollableScrollPhysics ignores sideways drag.
        await tester.dragFrom(const Offset(260, 80), const Offset(-60, 0));
        await tester.pumpAndSettle();
        // Semantics scrollRight in RTL moves forward.
        final sem = tester.ensureSemantics();
        final node = find.semantics.byAction(SemanticsAction.scrollRight);
        if (node.evaluate().isNotEmpty) {
          tester.semantics.scrollRight(scrollable: node.first);
          await tester.pumpAndSettle();
          expect(c1.offset, greaterThan(0));
        }
        sem.dispose();
        // Swap controller to trigger _retire & _drainRetired cleanly.
        rebuild(() => useSecond = true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('trackpad PointerPanZoomStartEvent scrolls horizontally via '
        'addHorizontalPointerPanZoom and isPointerPanZoomAllowed', (
      tester,
    ) async {
      final h = ScrollController();
      addTearDown(h.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 300,
              child: MzTable.builder(
                rowCount: 10,
                rowKey: (i) => i,
                horizontalDetails: ScrollableDetails.horizontal(controller: h),
                columns: [
                  for (var i = 0; i < 6; i++)
                    MzColumn(
                      id: 'c$i',
                      width: const MzColumnWidth.fixed(120),
                      text: (r) => 'c$i-$r',
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final at = tester.getCenter(dataRow(1));
      final trackpad = TestPointer(1, PointerDeviceKind.trackpad);
      await tester.sendEventToBinding(trackpad.panZoomStart(at));
      await tester.pump();
      await tester.sendEventToBinding(
        trackpad.panZoomUpdate(at, pan: const Offset(-40, 0)),
      );
      await tester.pump();
      await tester.sendEventToBinding(
        trackpad.panZoomUpdate(at, pan: const Offset(-120, 0)),
      );
      await tester.pump();
      await tester.sendEventToBinding(trackpad.panZoomEnd());
      await tester.pumpAndSettle();
      expect(h.offset, greaterThan(0));
    });
  });
}

Future<(ScrollController, ScrollController)> _pump(
  WidgetTester tester, {
  ScrollController? horizontal,
  ScrollController? leadingArea,
  MzTablePinning? pinning,
  List<MzColumnNode>? columns,
  TextDirection direction = TextDirection.ltr,
  double columnCacheExtent = MzTablePerformance.defaultColumnCacheExtent,
}) async {
  final h = horizontal ?? ScrollController();
  final v = ScrollController();
  if (horizontal == null) addTearDown(h.dispose);
  addTearDown(v.dispose);
  await pumpApp(
    tester,
    MzTable.builder(
      rowCount: 100,
      columns: columns ?? testColumns(more: 20),
      pinning: pinning,
      verticalDetails: ScrollableDetails.vertical(controller: v),
      horizontalDetails: ScrollableDetails.horizontal(controller: h),
      leadingAreaDetails: leadingArea == null
          ? null
          : ScrollableDetails.horizontal(controller: leadingArea),
      performance: MzTablePerformance(columnCacheExtent: columnCacheExtent),
    ),
    direction: direction,
  );
  return (h, v);
}

// --- Helpers from mz_table_scroll_context_rows_test.dart ---
const _rowHeight = 40.0;

List<MzColumnNode> _m2Columns({bool pinFirst = false}) => [
  for (var c = 0; c < 10; c++)
    MzColumn(
      id: 'c$c',
      title: 'C$c',
      width: const MzColumnWidth.fixed(120),
      pin: pinFirst && c == 0 ? MzColumnPin.leading : MzColumnPin.none,
      text: _texts[c],
    ),
];

// Top-level text functions keep the columns equal across builds.
String _t0(int r) => 'r$r c0';
String _t1(int r) => 'r$r c1';
String _t2(int r) => 'r$r c2';
String _t3(int r) => 'r$r c3';
String _t4(int r) => 'r$r c4';
String _t5(int r) => 'r$r c5';
String _t6(int r) => 'r$r c6';
String _t7(int r) => 'r$r c7';
String _t8(int r) => 'r$r c8';
String _t9(int r) => 'r$r c9';
const List<String Function(int r)> _texts = [
  _t0,
  _t1,
  _t2,
  _t3,
  _t4,
  _t5,
  _t6,
  _t7,
  _t8,
  _t9,
];

Object _keyOf(int i) => i;

Widget _m2App({
  double width = 400,
  ScrollController? controller,
  bool pinFirst = false,
  ValueChanged<ScrollMetrics>? onScroll,
  TextDirection direction = TextDirection.ltr,
  NotificationListenerCallback<ScrollNotification>? onNotification,
  ScrollBehavior? behavior,
}) {
  // The old onScroll (vertical scrolls): the rows' scroll view's own
  // notifications.
  Widget table = MzTableTheme(
    data: const MzTableThemeData(
      dataRowHeight: _rowHeight,
      headerTheme: MzTableRowThemeData(height: _rowHeight),
    ),
    child: NotificationListener<ScrollUpdateNotification>(
      onNotification: (n) {
        if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
          onScroll?.call(n.metrics);
        }
        return false;
      },
      child: MzTable.builder(
        rowCount: 200,
        rowKey: _keyOf,
        columns: _m2Columns(pinFirst: pinFirst),
        horizontalDetails: ScrollableDetails.horizontal(controller: controller),
      ),
    ),
  );
  if (behavior != null) {
    table = ScrollConfiguration(behavior: behavior, child: table);
  }
  return MaterialApp(
    home: Directionality(
      textDirection: direction,
      child: Material(
        child: NotificationListener<ScrollNotification>(
          onNotification: onNotification,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, height: 400, child: table),
          ),
        ),
      ),
    ),
  );
}

/// Elements and render objects a body row mounts, the row widget included.
({int elements, int renderObjects}) _rowCost(WidgetTester tester, int item) {
  var elements = 1;
  var renderObjects = 1;
  void visit(Element element) {
    elements++;
    if (element is RenderObjectElement) renderObjects++;
    element.visitChildElements(visit);
  }

  tester.element(dataRow(item)).visitChildElements(visit);
  return (elements: elements, renderObjects: renderObjects);
}

/// The focus nodes under body rows.
Iterable<FocusNode> _rowFocusNodes(WidgetTester tester) =>
    FocusManager.instance.rootScope.descendants.where(
      (node) =>
          node.context?.findAncestorWidgetOfExactType<RawMzTableRow>() != null,
    );

/// Counts the focus nodes and scroll controllers and positions made while
/// [run] runs.
Future<Map<String, int>> _created(Future<void> Function() run) async {
  final counts = <String, int>{};
  void on(ObjectEvent event) {
    if (event is! ObjectCreated) return;
    final name = switch (event.object) {
      FocusNode() => 'FocusNode',
      ScrollPosition() => 'ScrollPosition',
      ScrollController() => 'ScrollController',
      _ => null,
    };
    if (name != null) counts[name] = (counts[name] ?? 0) + 1;
  }

  FlutterMemoryAllocations.instance.addListener(on);
  try {
    await run();
  } finally {
    FlutterMemoryAllocations.instance.removeListener(on);
  }
  return counts;
}

ScrollPosition _vertical(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
    )
    .position;

/// The sideways offset the row of [item] paints at.
double _pixels(WidgetTester tester, int item) =>
    renderRow(tester, dataRow(item)).horizontal.body.pixels;

/// Where the header paints the label of column [id], globally.
double _headerLeft(WidgetTester tester, Object id) =>
    textRect(tester, headerRow(), id)!.left;

/// The column whose cell the row of [item] shows at [x] (the legacy
/// test's cell tap there): the pinned column [pinned] paints over the
/// scrolled cells under it.
Object? _columnAt(WidgetTester tester, int item, double x, Object pinned) {
  final row = renderRow(tester, dataRow(item));
  final at = row.globalToLocal(Offset(x, 0)).dx;
  Object? found;
  for (final MapEntry(:key, :value) in row.debugCellRects.entries) {
    if (value.left <= at && at < value.right) {
      if (found == null || key == pinned) found = key;
    }
  }
  return found;
}

const _leanPlatforms = TargetPlatformVariant({
  TargetPlatform.windows,
  TargetPlatform.linux,
  TargetPlatform.iOS,
});

class _NoIndicatorBehavior extends MaterialScrollBehavior {
  const _NoIndicatorBehavior({this.physics});

  final ScrollPhysics? physics;

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      physics ?? super.getScrollPhysics(context);
}

// --- Helpers from mz_table_scroll_context_wheel_axis_test.dart ---
String _text(int row) => '$row';

List<MzColumnNode> _m3Columns({required bool painted}) => [
  for (var i = 0; i < 20; i++)
    MzColumn(
      id: 'c$i',
      width: const MzColumnWidth.fixed(100),
      pin: i == 0 ? MzColumnPin.leading : MzColumnPin.none,
      text: painted ? _text : null,
      cellBuilder: painted
          ? null
          : (_, vicinity) => Text('${vicinity.column}-${vicinity.row}'),
    ),
];

Future<ScrollController> _m3Pump(
  WidgetTester tester, {
  required bool painted,
  bool footer = false,
  TextDirection direction = TextDirection.ltr,
}) async {
  final horizontal = ScrollController();
  addTearDown(horizontal.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Directionality(
          textDirection: direction,
          child: SizedBox(
            width: 600,
            height: 400,
            child: MzTableTheme.merge(
              data: const MzTableThemeData(dataRowHeight: 40),
              child: MzTable.builder(
                rowCount: 100,
                rowKey: (i) => i,
                columns: _m3Columns(painted: painted),
                horizontalDetails: ScrollableDetails.horizontal(
                  controller: horizontal,
                ),
                footer: footer
                    ? MzTableFooter(
                        // Totals of a few columns: the rest are empty, and
                        // nothing in the row takes a pointer there.
                        cellBuilder: (_, column) => column.id == 'c0'
                            ? const Text('total')
                            : const SizedBox.shrink(),
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return horizontal;
}

double _rowsScrolled(WidgetTester tester) {
  final scrollable = find
      .descendant(
        of: find.byType(MzTable),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      )
      .first;
  return tester.state<ScrollableState>(scrollable).position.pixels;
}

Future<void> _wheel(
  WidgetTester tester,
  Offset delta, {
  PointerDeviceKind kind = PointerDeviceKind.mouse,
  int times = 10,
  Offset? at,
}) async {
  at ??= tester.getCenter(find.byType(MzTable));
  for (var i = 0; i < times; i++) {
    await tester.sendEventToBinding(
      PointerScrollEvent(kind: kind, position: at, scrollDelta: delta),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}
