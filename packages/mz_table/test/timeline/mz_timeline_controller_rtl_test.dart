import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

// Right to left, the table lays its columns out from the right and
// scrolls the other way; the timeline still runs from left to right
// inside its column. 800 wide: the pinned name column on the right
// (700..800), the timeline's visible part on the left (0..700).
//
// Port of test/legacy/timeline/mz_timeline_controller_rtl_test.dart. A
// timeline column past the table's column window keeps its header cell
// built (MzColumn.maintainHeaderState), so the switch with no day on
// screen still reaches the controller.

/// The y of [row]'s middle.
double _y(int row) => 92 + 40.0 * row;

void main() {
  const rtl = TextDirection.rtl;

  _switchTests();

  testWidgets('opens on today', (tester) async {
    final h = await pumpTimeline(tester, direction: rtl);
    // Today is 1 Jan, the first day: the timeline shows its start, at the
    // left edge.
    expect(h.timeline.visibleExtent, (start: 0.0, end: 700.0));
    // The bar from 5 to 11 Jan.
    await tester.tapAt(Offset(4 * 28 + 40, _y(0)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(h.log, ['tap 0']);
  });

  testWidgets('scrolls a date to the middle', (tester) async {
    final h = await pumpTimeline(tester, direction: rtl);
    await h.timeline.scrollToDate(DateTime(2026, 11, 5));
    await tester.pump();
    expect(h.timeline.centerDate, DateTime.utc(2026, 11, 5));
    // The bar from 2 to 8 Nov is in the middle of the visible part.
    await tester.tapAt(Offset(350, _y(2)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(h.log, ['tap 2']);
  });

  testWidgets('pages forward to later dates', (tester) async {
    final h = await pumpTimeline(tester, direction: rtl);
    await h.timeline.scrollToDate(DateTime(2026, 10, 16));
    await tester.pump();
    // A page is 80% of the visible part: 560 pixels, 20 days.
    await h.timeline.page(1, duration: null);
    await tester.pump();
    expect(h.timeline.centerDate, DateTime.utc(2026, 11, 5));
    await tester.tapAt(Offset(350, _y(2)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(h.log, ['tap 2']);
  });

  testWidgets('a drag held at the right edge scrolls to later dates and '
      'lands where the pointer is', (tester) async {
    final h = await pumpTimeline(tester, direction: rtl);
    // 8 Jan in row 0's bar.
    const from = Offset(7 * 28 + 14, 92);
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();
    // Held in the last 40 pixels of the visible part.
    await gesture.moveTo(const Offset(690, 92));
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final scrolled = h.timeline.visibleExtent!.start;
    expect(scrolled, greaterThan(100));
    await gesture.moveTo(const Offset(600, 92));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    final days = ((600 - from.dx + scrolled) / 28).round();
    final start = DateTime(2026, 1, 5 + days);
    final end = DateTime(2026, 1, 11 + days);
    expect(h.log, ['changed 0 ${ymd(start)} ${ymd(end)}']);
  });

  testWidgets('the wheel zoom keeps the day under the pointer', (tester) async {
    final h = await pumpTimeline(tester, direction: rtl);
    await h.timeline.scrollToDate(DateTime(2026, 6, 15));
    await tester.pump();
    // The day 200 pixels from the visible part's left edge.
    final day = h.timeline.dayAtX(h.timeline.visibleExtent!.start + 200);
    tester.binding.handlePointerEvent(
      const PointerScaleEvent(position: Offset(200, 150), scale: 2),
    );
    await tester.pump();
    final after = h.timeline.dayAtX(h.timeline.visibleExtent!.start + 200);
    expect(after, closeTo(day, 0.1));
  });

  testWidgets('the today line over the dependency lines sits on today', (
    tester,
  ) async {
    final h = await pumpTimeline(
      tester,
      direction: rtl,
      links: const [MzTimelineLink(from: 0, to: 2)],
    );
    // Today (1 Jan) is the first day, at the left edge: its line is
    // drawn in the middle of it.
    final lines = tester.renderObject<RenderBox>(find.byType(MzTimelineLinks));
    expect(
      lines,
      paints..rect(rect: Rect.fromLTRB(13, 0, 15, lines.size.height)),
    );
    expect(h.timeline.todayDay, mzDayOf(DateTime(2026)));
  });
}

void _switchTests() {
  for (final from in TextDirection.values) {
    final to = from == TextDirection.ltr
        ? TextDirection.rtl
        : TextDirection.ltr;
    testWidgets('a switch from ${from.name} to ${to.name} keeps the dates on '
        'screen', (tester) async {
      final directions = ValueNotifier(from);
      addTearDown(directions.dispose);
      final h = await pumpTimeline(tester, directions: directions);
      await h.timeline.scrollToDate(DateTime(2026, 6, 15));
      await tester.pump();
      expect(h.timeline.centerDate, DateTime.utc(2026, 6, 15));
      final visible = h.timeline.visibleExtent!;
      directions.value = to;
      await tester.pump();
      await tester.pump();
      expect(h.timeline.centerDate, DateTime.utc(2026, 6, 15));
      expect(h.timeline.visibleExtent, visible);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a switch with no day on screen keeps the columns on screen', (
    tester,
  ) async {
    final directions = ValueNotifier(TextDirection.ltr);
    addTearDown(directions.dispose);
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 12, 31),
      today: DateTime(2026),
    );
    addTearDown(timeline.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: directions,
          builder: (context, direction, child) =>
              Directionality(textDirection: direction, child: child!),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 300,
              child: MzTable.builder(
                controller: timeline,
                rowCount: 1,
                rowKey: (i) => i,
                horizontalDetails: ScrollableDetails.horizontal(
                  controller: scroll,
                ),
                columns: [
                  MzColumn(
                    id: 'wide',
                    width: const MzColumnWidth.fixed(1500),
                    text: (i) => 'W$i',
                  ),
                  MzTimeline.column(controller: timeline, barOf: (_) => null),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    // The table opens on today, the first day: back to the wide column's
    // start, with no day on screen.
    expect(scroll.offset, greaterThan(0));
    scroll.jumpTo(0);
    await tester.pump();
    expect(timeline.visibleExtent!.end, lessThanOrEqualTo(0));
    directions.value = TextDirection.rtl;
    await tester.pump();
    await tester.pump();
    // The wide column's start still shows (at the right now).
    expect(scroll.offset, 0);
    expect(
      timeline.visibleExtent!.start,
      greaterThanOrEqualTo(timeline.contentWidth),
    );
  });
}
