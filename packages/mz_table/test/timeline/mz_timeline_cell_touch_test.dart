// Port of test/legacy/timeline/mz_timeline_cell_touch_test.dart: a swipe
// over a bar or an empty row scrolls the timeline, a long press picks a
// bar up or draws one, a bar's end is a finger wide, and touchDrag
// immediate drags at once.

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

void main() {
  const at = TimelineHarness.at;

  Future<void> swipe(WidgetTester tester, Offset from, double dx) async {
    final finger = await tester.startGesture(from);
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(Offset(dx / 10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pump();
  }

  testWidgets('a swipe over a bar scrolls the timeline', (tester) async {
    final h = await pumpTimeline(tester);
    await swipe(tester, at(DateTime(2026, 1, 8), 0), -200);
    expect(h.log, isEmpty);
    expect(h.scroll.offset, greaterThan(150));
  });

  testWidgets('a swipe over a row without a bar scrolls the timeline', (
    tester,
  ) async {
    final h = await pumpTimeline(tester);
    await swipe(tester, at(DateTime(2026, 1, 8), 1), -200);
    expect(h.log, isEmpty);
    expect(h.scroll.offset, greaterThan(150));
  });

  /// Holds a finger at [from] for a long press, drags it by [dx] and lifts
  /// it.
  Future<void> holdAndDrag(WidgetTester tester, Offset from, double dx) async {
    final finger = await tester.startGesture(from);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    for (var i = 0; i < 4; i++) {
      await finger.moveBy(Offset(dx / 4, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pump();
  }

  testWidgets('a long press picks a bar up', (tester) async {
    final h = await pumpTimeline(tester);
    await holdAndDrag(tester, at(DateTime(2026, 1, 8), 0), 28 * 3);
    expect(h.log, ['changed 0 2026-01-08 2026-01-14']);
    expect(h.scroll.offset, 0);
  });

  testWidgets('a long press draws a bar in a row without one', (tester) async {
    final h = await pumpTimeline(tester);
    await holdAndDrag(tester, at(DateTime(2026, 1, 3), 1), 28 * 4);
    expect(h.log, ['created 1 2026-01-03 2026-01-07']);
  });

  testWidgets("a bar's end is a finger wide", (tester) async {
    final h = await pumpTimeline(tester);
    // Row 0's bar ends at the start of 12 Jan; 10 pixels inside it is
    // the bar's body to a mouse, its end to a finger.
    final end = at(DateTime(2026, 1, 12), 0, dx: -10);
    await holdAndDrag(tester, end, 28 * 2);
    expect(h.log, ['changed 0 2026-01-05 2026-01-13']);
    // A quick tap there still taps the bar.
    await tester.tapAt(end);
    await tester.pump(kDoubleTapTimeout);
    expect(h.log.last, 'tap 0');
  });

  testWidgets('touchDrag immediate drags at once', (tester) async {
    final h = await pumpTimeline(
      tester,
      touchDrag: MzTimelineTouchDrag.immediate,
    );
    await swipe(tester, at(DateTime(2026, 1, 8), 0), 28 * 3);
    expect(h.log, ['changed 0 2026-01-08 2026-01-14']);
    expect(h.scroll.offset, 0);
  });

  testWidgets('touch tap reveals link dots and allows dragging a dependency', (
    tester,
  ) async {
    final h = await pumpTimeline(
      tester,
      rows: [
        TimelineRow(0, DateTime(2026, 1, 5), DateTime(2026, 1, 11)),
        TimelineRow(1, null, null),
        TimelineRow(2, DateTime(2026, 1, 13), DateTime(2026, 1, 19)),
      ],
    );
    // Tap row 0's bar by touch to select it and reveal its link dots.
    await tester.tapAt(at(DateTime(2026, 1, 8), 0));
    await tester.pump(kDoubleTapTimeout);

    // Drag from row 0's revealed end link dot (just past the bar's right edge)
    // down to row 2's bar with long-press touch drag.
    final dot = at(DateTime(2026, 1, 12), 0, dx: 6);
    final finger = await tester.startGesture(dot);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await finger.moveTo(at(DateTime(2026, 1, 15), 2));
    await tester.pump();
    await finger.up();
    await tester.pump();
    expect(h.log, contains('link 0 2'), reason: 'log: ${h.log}');
  });
}
