// Port of test/legacy/timeline/mz_timeline_cell_drag_test.dart: a bar
// drag that scrolls the timeline at its edge lands under the pointer, the
// edge scroll asks for frames only at an edge, Escape cancels a drag, a
// dependency drawn at the bottom edge scrolls the rows (and lands on the
// bar it is dropped on, found by hit testing), a drag follows the axis
// moving under it, and the hover card waits. The edits are reported with
// the cell (the harness logs its row's id).

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

void main() {
  const at = TimelineHarness.at;

  group('a drag after the edge scrolled the timeline', () {
    testWidgets('lands where the pointer is', (tester) async {
      final h = await pumpTimeline(tester);
      final from = at(DateTime(2026, 1, 8), 0);
      final gesture = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      // Held in the last 40 pixels of the view, the timeline scrolls.
      await gesture.moveTo(Offset(790, from.dy));
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final scrolled = h.scroll.offset;
      expect(scrolled, greaterThan(100));
      // Back out of the edge: the bar follows the pointer over the
      // scrolled timeline.
      await gesture.moveTo(Offset(600, from.dy));
      await tester.pump();
      final days = ((600 - from.dx + scrolled) / 28).round();
      final start = DateTime(2026, 1, 5 + days);
      final end = DateTime(2026, 1, 11 + days);
      expect(h.scroll.offset, scrolled);
      expect(cardDates(tester), startsWith('${start.day} '));
      await gesture.up();
      await tester.pump();
      expect(h.log, ['changed 0 ${ymd(start)} ${ymd(end)}']);
    });

    testWidgets('draws a new bar up to the pointer', (tester) async {
      final h = await pumpTimeline(tester);
      final from = at(DateTime(2026, 1, 3), 1);
      final gesture = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      await gesture.moveTo(Offset(790, from.dy));
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final scrolled = h.scroll.offset;
      await gesture.moveTo(Offset(600, from.dy));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      // The day under the pointer, in the scrolled timeline.
      final day = ((600 - 100 + scrolled) / 28).floor();
      final end = mzDateOfDay(mzDayOf(DateTime(2026)) + day);
      expect(h.log, ['created 1 2026-01-03 ${ymd(end)}']);
    });
  });

  testWidgets('the edge scroll runs only while the pointer is at an edge', (
    tester,
  ) async {
    final h = await pumpTimeline(tester);
    final from = at(DateTime(2026, 1, 8), 0);
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // Held still away from the edges, the drag asks for no frames.
    expect(tester.binding.hasScheduledFrame, isFalse);

    await gesture.moveTo(Offset(790, from.dy));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(h.scroll.offset, greaterThan(0));

    await gesture.moveTo(Offset(600, from.dy));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await gesture.up();
    await tester.pump();
  });

  group('Escape', () {
    testWidgets('cancels a bar drag; the bar stays where it was', (
      tester,
    ) async {
      final h = await pumpTimeline(tester);
      final from = at(DateTime(2026, 1, 8), 0);
      final gesture = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(28 * 3, 0));
      await tester.pump();
      expect(cardDates(tester), startsWith('8 Jan 2026'));
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isTrue);
      await tester.pump();
      // The preview is gone; the rest of the drag does nothing.
      expect(cardDates(tester), isNot(startsWith('8 Jan 2026')));
      await gesture.moveBy(const Offset(28 * 2, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(h.log, isEmpty);
      // Escape outside a drag is left to the app.
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);
    });

    testWidgets('that cancels a drag or closes a card goes no further, '
        'also when it is held', (tester) async {
      await pumpTimeline(tester);
      final heard = <LogicalKeyboardKey>[];
      KeyEventResult hear(FocusNode _, KeyEvent event) {
        if (event is! KeyUpEvent) heard.add(event.logicalKey);
        return KeyEventResult.ignored;
      }

      FocusManager.instance.rootScope.onKeyEvent = hear;
      addTearDown(() => FocusManager.instance.rootScope.onKeyEvent = null);

      Future<void> hold() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      }

      final gesture = await tester.startGesture(
        at(DateTime(2026, 1, 8), 0),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(28 * 3, 0));
      await tester.pump();
      await hold();
      expect(heard, isEmpty);
      await gesture.up();
      await gesture.removePointer();
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      heard.clear();
      expect(cardDates(tester), isNotNull);
      await hold();
      expect(cardDates(tester), isNull);
      expect(heard, isEmpty);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(heard, [LogicalKeyboardKey.escape]);
    });

    testWidgets('cancels drawing a bar and drawing a dependency', (
      tester,
    ) async {
      final h = await pumpTimeline(
        tester,
        rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
      );
      final draw = await tester.startGesture(
        at(DateTime(2026, 1, 3), 1),
        kind: PointerDeviceKind.mouse,
      );
      await draw.moveBy(const Offset(28 * 4, 0));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await draw.up();
      await tester.pump();

      // From the dot after row 0's bar onto row 2's bar.
      final link = await tester.startGesture(
        at(DateTime(2026, 1, 12), 0, dx: 10),
        kind: PointerDeviceKind.mouse,
      );
      await link.moveBy(const Offset(20, 20));
      await tester.pump();
      await link.moveTo(at(DateTime(2026, 1, 16), 2));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await link.up();
      await tester.pump();
      expect(h.log, isEmpty);
    });
  });

  testWidgets('drawing a dependency at the bottom edge scrolls the rows', (
    tester,
  ) async {
    final h = await pumpTimeline(
      tester,
      rows: [
        for (var i = 0; i < 40; i++)
          TimelineRow(
            i,
            DateTime(2026, 1, 5 + i % 5),
            DateTime(2026, 1, 11 + i % 5),
          ),
      ],
    );
    final vertical = h.vertical.position;
    final gesture = await tester.startGesture(
      at(DateTime(2026, 1, 12), 0, dx: 10),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(20, 20));
    await tester.pump();
    // Into the last 40 pixels of the rows.
    await gesture.moveTo(const Offset(500, 295));
    await tester.pump();
    // Far enough that row 0 is well out of view.
    for (var i = 0; i < 200 && vertical.pixels < 25 * 40 - 100; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(vertical.pixels, greaterThanOrEqualTo(25 * 40 - 100));
    // Onto row 25's bar (5 to 11 Jan), now on screen.
    final y = 92 + 25 * 40 - vertical.pixels;
    await gesture.moveTo(Offset(at(DateTime(2026, 1, 8), 0).dx, y));
    await tester.pump();
    final stopped = vertical.pixels;
    await tester.pump(const Duration(milliseconds: 16));
    expect(vertical.pixels, stopped);
    await gesture.up();
    await tester.pump();
    expect(h.log, ['link 0 25']);
  });

  group('a drag lands on the dates under the pointer when the axis moves '
      'under it', () {
    for (final direction in TextDirection.values) {
      testWidgets('a range that starts earlier (${direction.name})', (
        tester,
      ) async {
        final h = await pumpTimeline(tester, direction: direction);
        await h.timeline.scrollToDate(DateTime(2026, 1, 10));
        await tester.pump();
        double xOf(DateTime date) =>
            h.timeline.bodyStart +
            h.timeline.xOfDate(date) -
            h.timeline.visibleExtent!.start +
            14;
        final from = Offset(xOf(DateTime(2026, 1, 8)), 92);
        final gesture = await tester.startGesture(
          from,
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveBy(const Offset(10, 0));
        await tester.pump();
        // The range now starts two months earlier; the dates on screen
        // stay where they are.
        h.timeline.setRange(DateTime(2025, 11), DateTime(2026, 12, 31));
        await tester.pump();
        expect(xOf(DateTime(2026, 1, 8)), moreOrLessEquals(from.dx));
        // Three days later.
        await gesture.moveTo(from + const Offset(3 * 28, 0));
        await tester.pump();
        expect(cardDates(tester), startsWith('8 Jan 2026'));
        await gesture.up();
        await tester.pump();
        expect(h.log, ['changed 0 2026-01-08 2026-01-14']);
      });

      testWidgets('a zoom (${direction.name})', (tester) async {
        final h = await pumpTimeline(tester, direction: direction);
        await h.timeline.scrollToDate(DateTime(2026, 1, 10));
        await tester.pump();
        double xOf(DateTime date) =>
            h.timeline.bodyStart +
            h.timeline.xOfDate(date) -
            h.timeline.visibleExtent!.start;
        // The middle of 8 Jan, in row 0's bar.
        final from = Offset(xOf(DateTime(2026, 1, 8)) + 14, 92);
        final gesture = await tester.startGesture(
          from,
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveBy(const Offset(10, 0));
        await tester.pump();
        // Days twice as wide, around the pressed day.
        final anchor =
            (from.dx - h.timeline.bodyStart) /
            h.scroll.position.viewportDimension;
        h.timeline.zoomBy(2, anchor: anchor);
        await tester.pump();
        // To the middle of 11 Jan at the new zoom.
        await gesture.moveTo(Offset(xOf(DateTime(2026, 1, 11)) + 28, 92));
        await tester.pump();
        await gesture.up();
        await tester.pump();
        expect(h.log, ['changed 0 2026-01-08 2026-01-14']);
      });
    }
  });

  for (final wait in [
    const Duration(milliseconds: 350),
    const Duration(milliseconds: 900),
  ]) {
    testWidgets('a resting mouse shows the bar card after '
        'hoverCardWaitDuration (${wait.inMilliseconds} ms)', (tester) async {
      await pumpTimeline(tester, hoverCardWaitDuration: wait);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(790, 290));
      await mouse.moveTo(TimelineHarness.at(DateTime(2026, 1, 7), 0));
      await tester.pump(wait - const Duration(milliseconds: 50));
      expect(cardDates(tester), isNull);
      await tester.pump(const Duration(milliseconds: 100));
      expect(cardDates(tester), isNotNull);
    });
  }

  group('a row that gets its key during a drag of', () {
    final (day, hour) = (at(DateTime(2026, 1, 8), 0), const Offset(4, 0));
    final (start, end) = (
      at(DateTime(2026, 1, 5), 0, dx: 0),
      at(DateTime(2026, 1, 12), 0, dx: 0),
    );
    final onto = at(DateTime(2026, 1, 22), 2);
    const days = Offset(56, 0);
    for (final (what, row, from, to, log) in [
      ('its bar', 0, day, day + days, 'changed 7 2026-01-07 2026-01-13'),
      (
        'the start of its bar',
        0,
        start + hour,
        start + hour + days,
        'changed 7 2026-01-07 2026-01-11',
      ),
      (
        'the end of its bar',
        0,
        end - hour,
        end - hour + days,
        'changed 7 2026-01-05 2026-01-13',
      ),
      (
        'a new bar',
        1,
        at(DateTime(2026, 1, 3), 1),
        at(DateTime(2026, 1, 5), 1),
        'created 7 2026-01-03 2026-01-05',
      ),
      ('a dependency from its start', 0, start - hour * 2, onto, 'link 2 7'),
      ('a dependency from its end', 0, end + hour * 2, onto, 'link 7 2'),
    ]) {
      for (final last in [false, true]) {
        testWidgets('$what goes on with it, at the last move: $last', (
          tester,
        ) async {
          final h = await pumpTimeline(
            tester,
            rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 19)),
          );
          void give(int id) {
            final was = h.rows[row];
            h.rows[row] = TimelineRow(id, was.start, was.end);
            h.table.rekeyRows((key) => key == was.id ? id : key);
            tester
                .element(
                  find
                      .ancestor(
                        of: find.byType(MzTimelineWheelZoom),
                        matching: find.byType(Builder),
                      )
                      .first,
                )
                .markNeedsBuild();
          }

          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer(location: at(DateTime(2026, 1, 8), row));
          await tester.pump();
          await mouse.moveTo(from);
          await tester.pump();
          await mouse.down(from);
          await mouse.moveTo(Offset.lerp(from, to, 0.5)!);
          await tester.pump();
          if (last) await mouse.moveTo(to);
          give(7);
          expect(h.timeline.linkDraft.value?.from, anyOf(isNull, 7));
          await tester.pump();
          if (!last) await mouse.moveTo(to);
          await tester.pump();
          await mouse.up();
          await tester.pump();
          expect(h.log, [log]);
        });
      }
    }
  });

  testWidgets('swapping controller mid-drag clears old barDraft cleanly', (
    tester,
  ) async {
    final c1 = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 4),
      today: DateTime(2026),
    );
    final c2 = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 4),
      today: DateTime(2026),
    );
    addTearDown(() {
      c1.dispose();
      c2.dispose();
    });

    Widget buildWith(MzTimelineController c) => MaterialApp(
      home: SizedBox(
        width: 800,
        height: 200,
        child: MzTable.builder(
          controller: c,
          rowCount: 1,
          rowKey: (i) => i,
          itemExtent: 40,
          columns: [
            MzTimeline.column(
              controller: c,
              barOf: (_) => MzTimelineBar(
                start: DateTime(2026, 1, 5),
                end: DateTime(2026, 1, 11),
                label: 'Drag',
              ),
              editing: MzTimelineEditing(onChanged: (_) {}),
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(buildWith(c1));
    await tester.pump();
    final gesture = await tester.startGesture(
      Offset(c1.xOfDate(DateTime(2026, 1, 8)) + 14, 92),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(56, 0));
    await tester.pump();
    expect(c1.barDraft.value, isNotNull);

    // Swap controller mid-drag: old controller's barDraft must be cleared!
    await tester.pumpWidget(buildWith(c2));
    await tester.pump();
    expect(c1.barDraft.value, isNull);

    await gesture.up();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
