// WCAG 1.4.13 hover card tests (focus trigger, Escape dismissal, hoverable
// card, viewport clamping, full drag-preview bar fields), concurrent-drag
// HardwareKeyboard Escape leak regression, didUpdateWidget cleanup, narrow-bar
// handle tap, and FocusManager highlight-mode ring updates.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/timeline/mz_timeline_cell.dart'
    show MzTimelineEditableCell;
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

void main() {
  const at = TimelineHarness.at;

  group('hover card WCAG 1.4.13', () {
    testWidgets('shows on keyboard focus and dismisses with Escape', (
      tester,
    ) async {
      await pumpTimeline(tester);
      expect(cardDates(tester), isNull);

      // Tab focuses row 0's cell -> card appears without mouse hover.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(cardDates(tester), isNotNull);

      // Escape dismisses the hover/focus card.
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isTrue);
      await tester.pump();
      expect(cardDates(tester), isNull);

      // Second Escape is not consumed once the card is gone.
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);
    });

    testWidgets(
      'navigating table (rows & cells) shows focus card on cursor move and '
      'Escape dismisses card without blocking cell deactivation',
      (tester) async {
        for (final nav in const [
          MzTableNavigation.rows(),
          MzTableNavigation.cells(),
        ]) {
          final h = await pumpTimeline(tester, navigation: nav);
          expect(cardDates(tester), isNull);

          // Move keyboard cursor onto row 0.
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          for (
            var i = 0;
            i < 6 && h.table.cursor.value?.rowKey != h.rows[0].id;
            i++
          ) {
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
            await tester.pump();
          }
          if (nav == const MzTableNavigation.cells()) {
            // In cell mode, move right onto the timeline column.
            for (
              var i = 0;
              i < 4 && h.table.cursor.value?.column != 'timeline';
              i++
            ) {
              await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
              await tester.pump();
            }
          }
          expect(cardDates(tester), isNotNull);

          if (nav == const MzTableNavigation.cells()) {
            // Activate the cell with Enter, then verify Escape dismisses the
            // focus card AND still lets MzTimelineCancelAction deactivate the
            // active cell.
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            await tester.pump();
            expect(h.table.cursor.value?.active, isTrue);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pump();
            expect(cardDates(tester), isNull);
            expect(h.table.cursor.value?.active, isFalse);
          } else {
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pump();
            expect(cardDates(tester), isNull);
          }
        }
      },
    );

    testWidgets(
      'Tabbing out of a navigating table hides focus card and does not '
      'consume Escape outside the table',
      (tester) async {
        final outsideNode = FocusNode(debugLabel: 'outside');
        addTearDown(outsideNode.dispose);
        final h = await pumpTimeline(
          tester,
          navigation: const MzTableNavigation.rows(),
          around: (table) => Column(
            children: [
              Expanded(child: table),
              Focus(
                focusNode: outsideNode,
                child: const SizedBox(width: 40, height: 20),
              ),
            ],
          ),
        );

        // Move keyboard cursor onto row 0 inside the navigating table.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        for (
          var i = 0;
          i < 6 && h.table.cursor.value?.rowKey != h.rows[0].id;
          i++
        ) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
        }
        expect(cardDates(tester), isNotNull);

        // Tab out of the navigating table onto the outside focus stop.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(outsideNode.hasFocus, isTrue);
        expect(cardDates(tester), isNull);

        // Escape must NOT be consumed by the unfocused timeline cell.
        expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);
      },
    );

    testWidgets(
      'mouse click on navigating table row does not stick focus card open '
      'after pointer exit',
      (tester) async {
        final prevStrategy = FocusManager.instance.highlightStrategy;
        addTearDown(
          () => FocusManager.instance.highlightStrategy = prevStrategy,
        );
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;

        await pumpTimeline(tester, navigation: const MzTableNavigation.rows());
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);

        // Click row 0 in the name column with a mouse (byKeyboard == false).
        await mouse.addPointer(location: const Offset(40, 92));
        await mouse.down(const Offset(40, 92));
        await mouse.up();
        await tester.pump();
        expect(cardDates(tester), isNull);

        // Click on the bar itself and move mouse away: card must not stick.
        await mouse.moveTo(at(DateTime(2026, 1, 8), 0));
        await mouse.down(at(DateTime(2026, 1, 8), 0));
        await mouse.up();
        await tester.pump();
        expect(cardDates(tester), isNull);

        await mouse.moveTo(const Offset(790, 290));
        await tester.pump(const Duration(milliseconds: 400));
        expect(cardDates(tester), isNull);
      },
    );

    testWidgets(
      'focus card tracks vertical scroll and hides when bar scrolls out of '
      'vertical viewport bounds',
      (tester) async {
        final h = await pumpTimeline(
          tester,
          navigation: const MzTableNavigation.rows(),
          rows: [
            TimelineRow(0, DateTime(2026, 1, 5), DateTime(2026, 1, 11)),
            for (var i = 1; i < 20; i++) TimelineRow(i, null, null),
          ],
        );

        // Move keyboard cursor onto row 0 -> focus card appears.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        for (
          var i = 0;
          i < 6 && h.table.cursor.value?.rowKey != h.rows[0].id;
          i++
        ) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
        }
        final cardFinder = find.text('5 Jan 2026 – 11 Jan 2026 · 7 days');
        expect(cardFinder, findsOneWidget);
        final initialY = tester.getTopLeft(cardFinder).dy;

        // Scroll vertically down 20 px -> card tracks upward by 20 px on the
        // very same frame.
        h.vertical.jumpTo(20);
        await tester.pump();
        expect(cardFinder, findsOneWidget);
        expect(
          tester.getTopLeft(cardFinder).dy,
          moreOrLessEquals(initialY - 20, epsilon: 1),
        );

        // Scroll down 120 px so row 0 scrolls above the vertical viewport
        // bounds while remaining mounted in cacheExtent -> card hides.
        h.vertical.jumpTo(120);
        await tester.pump();
        expect(cardFinder, findsNothing);

        // Scroll back to 0 -> card reappears at its original vertical anchor.
        h.vertical.jumpTo(0);
        await tester.pump();
        expect(cardFinder, findsOneWidget);
        expect(
          tester.getTopLeft(cardFinder).dy,
          moreOrLessEquals(initialY, epsilon: 1),
        );
      },
    );

    testWidgets('hovering onto the card keeps it visible (not IgnorePointer)', (
      tester,
    ) async {
      await pumpTimeline(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(790, 290));
      await mouse.moveTo(at(DateTime(2026, 1, 8), 0));
      await tester.pump(const Duration(milliseconds: 400));

      final cardFinder = find.text('5 Jan 2026 – 11 Jan 2026 · 7 days');
      expect(cardFinder, findsOneWidget);

      // Move pointer onto the card itself -> card stays visible!
      final cardCenter = tester.getCenter(cardFinder);
      await mouse.moveTo(cardCenter);
      await tester.pump();
      expect(cardFinder, findsOneWidget);

      // Move pointer away from both bar and card -> card closes.
      await mouse.moveTo(const Offset(790, 290));
      await tester.pump();
      expect(cardFinder, findsNothing);
    });

    testWidgets('clamps inside viewport right and bottom edges', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 160);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 6),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);

      // Bar near right edge (day 22 * 28 = 616 in 700px body) and bottom row.
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 160,
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: 2,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  columns: [
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (i) => i == 1
                          ? MzTimelineBar(
                              start: DateTime(2026, 1, 24),
                              end: DateTime(2026, 1, 28),
                              label: 'Near right and bottom edge task',
                            )
                          : null,
                      editing: MzTimelineEditing(onChanged: (_) {}),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      final target = Offset(timeline.xOfDate(DateTime(2026, 1, 25)) + 14, 132);
      await mouse.addPointer(location: const Offset(10, 10));
      await tester.pump();
      await mouse.moveTo(target);
      await tester.pump(const Duration(milliseconds: 400));

      final cardFinder = find.text('Near right and bottom edge task');
      expect(cardFinder, findsOneWidget);
      final rect = tester.getRect(cardFinder);
      expect(rect.right, lessThanOrEqualTo(800));
      expect(rect.bottom, lessThanOrEqualTo(160));
      expect(rect.top, greaterThanOrEqualTo(0));
    });

    testWidgets('drag preview preserves full MzTimelineBar metadata', (
      tester,
    ) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 6),
        today: DateTime(2026),
        initialDate: DateTime(2026),
      );
      addTearDown(timeline.dispose);
      MzTimelineBar? seenPreview;
      final baseStart = DateTime(2026, 1, 3);
      final baseEnd = DateTime(2026, 1, 10);

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 200,
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: 1,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  columns: [
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (_) => MzTimelineBar(
                        start: DateTime(2026, 1, 5),
                        end: DateTime(2026, 1, 11),
                        label: 'Rich',
                        color: const Color(0xFF1565C0),
                        progress: 0.6,
                        striped: true,
                        baselineStart: baseStart,
                        baselineEnd: baseEnd,
                      ),
                      editing: MzTimelineEditing(
                        onChanged: (_) {},
                        hoverCardBuilder: (_, _, bar) {
                          seenPreview = bar;
                          return Text(bar.label ?? '');
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final start = Offset(timeline.xOfDate(DateTime(2026, 1, 8)) + 14, 92);
      final drag = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(56, 0));
      await tester.pump();
      expect(seenPreview, isNotNull);
      expect(seenPreview!.color, const Color(0xFF1565C0));
      expect(seenPreview!.progress, 0.6);
      expect(seenPreview!.striped, isTrue);
      expect(seenPreview!.baselineStart, baseStart);
      expect(seenPreview!.baselineEnd, baseEnd);
      await drag.up();
      await tester.pump();
    });
  });

  testWidgets(
    'concurrent mouse drag + touch hold does not leak Escape handler',
    (tester) async {
      await pumpTimeline(tester);
      final pos = at(DateTime(2026, 1, 8), 0);
      final mouse = await tester.startGesture(
        pos,
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(28, 0));
      await tester.pump();

      // Concurrent touch long-press on the same cell while mouse drag runs.
      final touch = await tester.startGesture(pos + const Offset(20, 0));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await touch.up();
      await mouse.up();
      await tester.pump();

      // After drag finishes, Escape handler must be completely unregistered.
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);
    },
  );

  testWidgets('didUpdateWidget cancels active drag when bar disappears or '
      'canEdit flips false', (tester) async {
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 4),
      today: DateTime(2026),
    );
    addTearDown(timeline.dispose);
    var editable = true;
    late StateSetter rebuild;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 800,
                height: 200,
                child: MzTimeline(
                  controller: timeline,
                  child: MzTable.builder(
                    controller: timeline,
                    rowCount: 1,
                    rowKey: (i) => i,
                    itemExtent: 40,
                    columns: [
                      MzTimeline.column(
                        controller: timeline,
                        barOf: (_) => MzTimelineBar(
                          start: DateTime(2026, 1, 5),
                          end: DateTime(2026, 1, 11),
                          label: 'Task',
                        ),
                        editing: MzTimelineEditing(
                          canEdit: (_) => editable,
                          onChanged: (_) {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();

    final drag = await tester.startGesture(
      Offset(timeline.xOfDate(DateTime(2026, 1, 8)) + 14, 92),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(56, 0));
    await tester.pump();
    expect(timeline.barDraft.value, isNotNull);

    rebuild(() => editable = false);
    await tester.pump();
    expect(timeline.barDraft.value, isNull);
    await drag.up();
    await tester.pump();
  });

  testWidgets('tapping handle edge on a narrow bar still invokes onTap', (
    tester,
  ) async {
    final h = await pumpTimeline(
      tester,
      rows: [TimelineRow(0, DateTime(2026, 1, 5), DateTime(2026, 1, 5))],
    );
    // Tap right on the start edge (handle zone) of a 1-day bar.
    await tester.tapAt(at(DateTime(2026, 1, 5), 0, dx: 2));
    await tester.pump(kDoubleTapTimeout);
    expect(h.log, ['tap 0']);
  });

  testWidgets('focus ring updates when FocusManager highlightMode switches', (
    tester,
  ) async {
    final prevStrategy = FocusManager.instance.highlightStrategy;
    addTearDown(() => FocusManager.instance.highlightStrategy = prevStrategy);
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;

    await pumpTimeline(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();

    Finder focusedRing() => find.descendant(
      of: find.byType(MzTimelineEditableCell).first,
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.position == DecorationPosition.foreground &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).border != null,
      ),
    );
    expect(focusedRing(), findsNothing);

    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    await tester.pump();
    expect(focusedRing(), findsOneWidget);
  });

  group('deferred portal visibility during build (persistentCallbacks)', () {
    testWidgets(
      'Path A: removing hovered bar or toggling hoverCard off in '
      'didUpdateWidget hides card without setState-during-build error',
      (tester) async {
        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 6),
          today: DateTime(2026),
          initialDate: DateTime(2026),
        );
        addTearDown(timeline.dispose);

        var hasBar = true;
        var hoverCard = true;
        var version = 0;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 800,
                    height: 200,
                    child: MzTimeline(
                      controller: timeline,
                      child: MzTable.builder(
                        controller: timeline,
                        dataVersion: version,
                        rowCount: 1,
                        rowKey: (i) => i,
                        itemExtent: 40,
                        columns: [
                          MzTimeline.column(
                            controller: timeline,
                            barOf: (_) => hasBar
                                ? MzTimelineBar(
                                    start: DateTime(2026, 1, 5),
                                    end: DateTime(2026, 1, 11),
                                    label: 'Sprint Task',
                                  )
                                : null,
                            editing: MzTimelineEditing(
                              hoverCard: hoverCard,
                              onChanged: (_) {},
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        final barPoint = Offset(
          timeline.xOfDate(DateTime(2026, 1, 8)) + 14,
          92,
        );
        await mouse.addPointer(location: const Offset(10, 10));
        await tester.pump();
        await mouse.moveTo(barPoint);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Sprint Task'), findsOneWidget);

        // Remove the bar during a normal build-phase rebuild (didUpdateWidget).
        rebuild(() {
          hasBar = false;
          version++;
        });
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Sprint Task'), findsNothing);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);

        // Restore bar, hover until card shows, then disable hoverCard during
        // didUpdateWidget.
        rebuild(() {
          hasBar = true;
          version++;
        });
        await tester.pump();
        await mouse.moveTo(const Offset(10, 10));
        await tester.pump();
        await mouse.moveTo(barPoint);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Sprint Task'), findsOneWidget);

        rebuild(() {
          hoverCard = false;
          version++;
        });
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Sprint Task'), findsNothing);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);
      },
    );

    testWidgets(
      'Path B: shifting keyboard cursor row or changing focus mode during '
      'didUpdateWidget / didChangeDependencies toggles portal cleanly post-frame',
      (tester) async {
        final prevStrategy = FocusManager.instance.highlightStrategy;
        addTearDown(
          () => FocusManager.instance.highlightStrategy = prevStrategy,
        );
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;

        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 6),
          today: DateTime(2026),
          initialDate: DateTime(2026),
        );
        addTearDown(timeline.dispose);

        var rows = [
          (id: 'a', start: DateTime(2026, 1, 5), end: DateTime(2026, 1, 11)),
          (id: 'b', start: DateTime(2026, 1, 7), end: DateTime(2026, 1, 14)),
        ];
        MzTableNavigation? navigation = const MzTableNavigation.rows();
        var version = 0;
        var mountedTable = true;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                if (!mountedTable) return const SizedBox.shrink();
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 800,
                    height: 240,
                    child: MzTimeline(
                      controller: timeline,
                      child: MzTable.builder(
                        controller: timeline,
                        dataVersion: version,
                        rowCount: rows.length,
                        rowKey: (i) => rows[i].id,
                        itemExtent: 40,
                        navigation: navigation,
                        columns: [
                          MzColumn(
                            id: 'name',
                            width: const MzColumnWidth.fixed(80),
                            text: (i) => rows[i].id,
                          ),
                          MzTimeline.column(
                            controller: timeline,
                            barOf: (i) => MzTimelineBar(
                              start: rows[i].start,
                              end: rows[i].end,
                              label: 'Bar ${rows[i].id}',
                            ),
                            editing: MzTimelineEditing(onChanged: (_) {}),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();

        // Keyboard focus row 'a' so its focus card opens.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        for (
          var i = 0;
          i < 6 &&
              timeline.effectiveTableController.cursor.value?.rowKey != 'a';
          i++
        ) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
        }
        expect(find.text('Bar a'), findsOneWidget);

        // Shift row 'a' out while replacing its slot with 'c' so the cell's
        // didUpdateWidget -> _syncCursorListener -> _updateCard runs during
        // persistentCallbacks (hide on old row, show on matching row).
        rebuild(() {
          rows = [
            (id: 'c', start: DateTime(2026, 1, 3), end: DateTime(2026, 1, 9)),
            (id: 'b', start: DateTime(2026, 1, 7), end: DateTime(2026, 1, 14)),
          ];
          version++;
        });
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Bar a'), findsNothing);
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Move cursor onto row 'c' (column 'name'), then switch focus mode
        // rows -> cells in didChangeDependencies while the focus card is
        // showing -> defers hide cleanly.
        timeline.effectiveTableController.cursor.value = const MzCellPosition(
          row: 0,
          column: 'name',
          rowKey: 'c',
          byKeyboard: true,
        );
        await tester.pump();
        expect(find.text('Bar c'), findsOneWidget);

        rebuild(() {
          navigation = const MzTableNavigation.cells();
          version++;
        });
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Bar c'), findsNothing);
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Switch focus mode back cells -> rows while cursor still points at
        // row 'c' -> didChangeDependencies -> _syncCursorListener ->
        // _updateCard defers show cleanly post-frame.
        rebuild(() {
          navigation = const MzTableNavigation.rows();
          version++;
        });
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Bar c'), findsOneWidget);

        // Toggle navigation off (reparenting MzTableNode) and verify zero
        // OverlayPortal _attachTarget or persistentCallbacks errors.
        rebuild(() {
          navigation = null;
          version++;
        });
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Bar c'), findsNothing);
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Trigger a deferred toggle and unmount immediately before post-frame
        // settles -> dispose guard prevents touching _portal after unmount.
        rebuild(() {
          navigation = const MzTableNavigation.rows();
          version++;
        });
        rebuild(() => mountedTable = false);
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
