// Port of test/legacy/timeline/mz_timeline_wheel_zoom_pinch_test.dart,
// with the legacy mz_timeline_test.dart's "Ctrl and the wheel zoom
// around the pointer": the wheel zoom finds the MzTimeline around it
// (MzTimeline.maybeOf) in place of a registration by the column.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

void main() {
  testWidgets('a trackpad pinch over the timeline zooms around the pointer', (
    tester,
  ) async {
    final h = await pumpTimeline(tester);
    final timeline = h.timeline;
    expect(timeline.dayExtent, 28);
    // The day under the pointer, 300 pixels into the timeline.
    double dayUnderPointer() => timeline.dayAtX(h.scroll.offset + 300);
    final day = dayUnderPointer();

    final pinch = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await pinch.panZoomStart(const Offset(400, 150));
    await pinch.panZoomUpdate(const Offset(400, 150), scale: 1.5);
    await tester.pump();
    expect(timeline.dayExtent, closeTo(42, 1e-9));
    await pinch.panZoomUpdate(const Offset(400, 150), scale: 2);
    await tester.pump();
    await pinch.panZoomEnd();
    await tester.pump();
    expect(timeline.dayExtent, closeTo(56, 1e-9));
    expect(dayUnderPointer(), closeTo(day, 0.05));

    // Pinching in again.
    await pinch.panZoomStart(const Offset(400, 150));
    await pinch.panZoomUpdate(const Offset(400, 150), scale: 0.5);
    await pinch.panZoomEnd();
    await tester.pump();
    expect(timeline.dayExtent, closeTo(28, 1e-9));
  });

  testWidgets('a two-finger scroll, or a pinch over another column, '
      'does not zoom', (tester) async {
    final h = await pumpTimeline(tester);
    final trackpad = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    await trackpad.panZoomStart(const Offset(400, 150));
    await trackpad.panZoomUpdate(
      const Offset(400, 150),
      pan: const Offset(-60, 0),
    );
    await trackpad.panZoomEnd();
    await tester.pump();
    expect(h.timeline.dayExtent, 28);

    // Over the pinned name column.
    await trackpad.panZoomStart(const Offset(50, 150));
    await trackpad.panZoomUpdate(const Offset(50, 150), scale: 2);
    await trackpad.panZoomEnd();
    await tester.pump();
    expect(h.timeline.dayExtent, 28);
  });

  testWidgets('Ctrl and the wheel zoom around the pointer', (tester) async {
    final h = await pumpTimeline(tester);
    final timeline = h.timeline;
    await tester.pump();
    final point = TimelineHarness.at(DateTime(2026, 1, 10), 0);
    final pointer = TestPointer(1, PointerDeviceKind.mouse)..hover(point);
    // Without Ctrl the wheel doesn't zoom.
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -50)));
    await tester.pump();
    expect(timeline.dayExtent, 28);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -50)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump();
    expect(timeline.dayExtent, closeTo(28 * 1.15, 0.01));
    // The day under the pointer stays under it.
    final x = point.dx - 100 + timeline.visibleExtent!.start;
    expect(timeline.dayAtX(x).floor(), mzDayOf(DateTime(2026, 1, 10)));
  });

  test('MzTimelineWheelZoom rejects non-finite step', () {
    expect(
      () => MzTimelineWheelZoom(step: double.infinity, child: const SizedBox()),
      throwsAssertionError,
    );
  });

  testWidgets('ignores non-finite and non-positive pinch/scale events', (
    tester,
  ) async {
    final h = await pumpTimeline(tester);
    final before = h.timeline.dayExtent;
    final pinch = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await pinch.panZoomStart(const Offset(400, 150));
    await pinch.panZoomUpdate(const Offset(400, 150), scale: double.nan);
    await pinch.panZoomUpdate(const Offset(400, 150), scale: double.infinity);
    await pinch.panZoomUpdate(const Offset(400, 150), scale: 0);
    await pinch.panZoomEnd();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(h.timeline.dayExtent, before);
  });

  testWidgets('converts coordinates across sidebars and scales fine trackpad '
      'deltas proportionally', (tester) async {
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 12, 31),
      today: DateTime(2026, 1, 10),
      initialDate: DateTime(2026, 1, 10),
    );
    addTearDown(timeline.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 800,
            height: 300,
            child: MzTimeline(
              controller: timeline,
              child: MzTimelineWheelZoom(
                child: Row(
                  children: [
                    const SizedBox(width: 200, height: 300),
                    Expanded(
                      child: Builder(
                        builder: (context) => MzTable.builder(
                          controller: timeline,
                          rowCount: 2,
                          rowKey: (i) => i,
                          columns: [
                            MzTimeline.column(
                              controller: MzTimeline.of(context),
                              barOf: (i) => MzTimelineBar(
                                start: DateTime(2026, 1, 5 + i),
                                end: DateTime(2026, 1, 10 + i),
                              ),
                            ),
                          ],
                        ),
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
    await tester.pump();

    // Pointer over the 200px sidebar must NOT zoom.
    final sidebarPointer = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(const Offset(100, 150));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(
      sidebarPointer.scroll(const Offset(0, -50)),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(timeline.dayExtent, 28);

    // Fine trackpad scroll delta (-5px) over the table (x=450) zooms smoothly
    // by a small fraction instead of slamming a full 1.15x step.
    final tablePointer = TestPointer(2, PointerDeviceKind.mouse)
      ..hover(const Offset(450, 150));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(tablePointer.scroll(const Offset(0, -5)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(timeline.dayExtent, greaterThan(28));
    expect(timeline.dayExtent, lessThan(28 * 1.05));
  });
}
