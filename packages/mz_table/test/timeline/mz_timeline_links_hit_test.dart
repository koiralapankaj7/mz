// Port of test/legacy/timeline/mz_timeline_links_hit_test.dart.

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

void main() {
  const at = TimelineHarness.at;

  // Row 0's bar runs from 5 to 11 Jan (it ends at the start of 12 Jan, x
  // 408); row 2's from 14 Jan. The line from row 0 to row 2 leaves row
  // 0's end and turns down 8 pixels after it, through the bar's dot.
  Future<TimelineHarness> pump(WidgetTester tester) => pumpTimeline(
    tester,
    rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
    links: const [MzTimelineLink(from: 0, to: 2)],
  );

  Future<void> drag(WidgetTester tester, Offset from, Offset by) async {
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(by / 2);
    await tester.pump();
    await gesture.moveBy(by / 2);
    await tester.pump();
    await gesture.up();
    await tester.pump();
  }

  testWidgets("a bar's end under a line still stretches the bar", (
    tester,
  ) async {
    final h = await pump(tester);
    await tester.pump();
    await drag(
      tester,
      at(DateTime(2026, 1, 12), 0, dx: -1),
      const Offset(28 * 2, 0),
    );
    expect(h.log, ['changed 0 2026-01-05 2026-01-13']);
  });

  testWidgets("a bar's dot under a line still draws a dependency", (
    tester,
  ) async {
    final h = await pump(tester);
    await tester.pump();
    final dot = at(DateTime(2026, 1, 12), 0, dx: 10);
    await drag(tester, dot, at(DateTime(2026, 1, 16), 2) - dot);
    expect(h.log, ['link 0 2']);
  });

  testWidgets('the mouse over a bar end under a line shows the resize '
      'cursor; the line elsewhere stays clickable', (tester) async {
    final h = await pump(tester);
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: at(DateTime(2026, 1, 8), 0));
    await tester.pump();
    await mouse.moveTo(at(DateTime(2026, 1, 12), 0, dx: -1));
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.resizeLeftRight,
    );
    // Down the line past row 1, which has no bar.
    final x = at(DateTime(2026, 1, 12), 0, dx: 0).dx + 8;
    await tester.tapAt(Offset(x, at(DateTime(2026), 1).dy));
    await tester.pump(kDoubleTapTimeout);
    expect(h.log, ['tap link 0']);
  });

  testWidgets(
    'touch tap on a bar touch-resize handle near an attached link is not '
    'stolen by the link overlay (#20 P1-6)',
    (tester) async {
      final h = await pump(tester);
      await tester.pump();
      // Row 0 bar ends at x = 408; touch resize handle extends 12 px inside
      // (x = 396..408) and outside (touch dot around x = 418, radius 22 px).
      // Touch-tapping 10 px inside the bar end (x = 398, well within the 22 px
      // link touch band from x = 408) must go to the bar, not the link!
      await tester.tapAt(at(DateTime(2026, 1, 12), 0, dx: -10));
      await tester.pump(kDoubleTapTimeout);
      expect(h.log, ['tap 0']);
    },
  );
}
