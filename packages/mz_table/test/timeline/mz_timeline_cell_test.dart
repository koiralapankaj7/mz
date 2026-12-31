// The editable timeline cell's pointer edits: the legacy
// test/legacy/timeline/mz_timeline_test.dart "editing" group on the new
// core (the edits reported with the cell; the harness logs its row's id).
// Its dependency-line and wheel-zoom cases are with the lines and the
// wheel zoom.

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/timeline_harness.dart';

void main() {
  const at = TimelineHarness.at;

  Future<void> drag(WidgetTester tester, Offset from, double dx) async {
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(Offset(dx.sign * 20, 0));
    await tester.pump();
    await gesture.moveBy(Offset(dx - dx.sign * 20, 0));
    await tester.pump();
    await gesture.up();
    await tester.pump();
  }

  testWidgets('dragging a bar moves it by whole days', (tester) async {
    final h = await pumpTimeline(tester, exactDates: true);
    await drag(tester, at(DateTime(2026, 1, 8), 0), 28 * 3 + 5);
    // The bar's dates were local midnights: the new ones are too.
    expect(h.log, [
      'changed 0 2026-01-08 00:00:00.000 2026-01-14 00:00:00.000',
    ]);
  });

  testWidgets('dragging an end changes one date', (tester) async {
    final h = await pumpTimeline(tester, exactDates: true);
    // The end edge of Jan 11 is at the start of Jan 12.
    await drag(tester, at(DateTime(2026, 1, 12), 0, dx: -1), 28 * 2);
    await drag(tester, at(DateTime(2026, 1, 5), 0, dx: 1), 28 * 10);
    expect(h.log, [
      'changed 0 2026-01-05 00:00:00.000 2026-01-13 00:00:00.000',
      // Not past the other end.
      'changed 0 2026-01-11 00:00:00.000 2026-01-11 00:00:00.000',
    ]);
  });

  testWidgets('a moved edge keeps its time of day and zone; the other '
      'edge is reported as it was', (tester) async {
    final start = DateTime(2026, 1, 5, 9, 30);
    final h = await pumpTimeline(
      tester,
      exactDates: true,
      rows: [
        TimelineRow(0, start, DateTime.utc(2026, 1, 11, 17)),
        ...defaultTimelineRows().skip(1),
      ],
    );
    await drag(tester, at(DateTime(2026, 1, 12), 0, dx: -1), 28 * 2);
    expect(h.log, ['changed 0 $start 2026-01-13 17:00:00.000Z']);
  });

  testWidgets('drawing and clicking in a row without a bar', (tester) async {
    final h = await pumpTimeline(tester, exactDates: true);
    await drag(tester, at(DateTime(2026, 1, 3), 1), 28 * 4);
    await tester.tapAt(at(DateTime(2026, 1, 20), 1));
    await tester.pump(kDoubleTapTimeout);
    expect(h.log, [
      'created 1 2026-01-03 00:00:00.000Z 2026-01-07 00:00:00.000Z',
      'created 1 2026-01-20 00:00:00.000Z 2026-01-26 00:00:00.000Z',
    ]);
  });

  testWidgets('a click on a bar reports it', (tester) async {
    final h = await pumpTimeline(tester);
    await tester.tapAt(at(DateTime(2026, 1, 8), 0));
    await tester.pump(kDoubleTapTimeout);
    expect(h.log, ['tap 0']);
  });

  testWidgets('a dependency is drawn from a bar dot onto a bar', (
    tester,
  ) async {
    final h = await pumpTimeline(
      tester,
      rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    // The dot 10 after row 0's end.
    final dot = at(DateTime(2026, 1, 12), 0, dx: 10);
    await mouse.addPointer(location: at(DateTime(2026, 1, 8), 0));
    await tester.pump();
    await mouse.moveTo(dot);
    await tester.pump();
    await mouse.down(dot);
    await tester.pump();
    await mouse.moveBy(const Offset(20, 20));
    await tester.pump();
    // The lines follow the draft, the controller's screen state.
    expect(h.timeline.linkDraft.value?.from, 0);
    await mouse.moveTo(at(DateTime(2026, 1, 16), 2));
    await tester.pump();
    await mouse.up();
    await tester.pump();
    expect(h.log, ['link 0 2']);
    expect(h.timeline.linkDraft.value, isNull);
  });

  testWidgets('a drag held at the edge scrolls the timeline', (tester) async {
    final h = await pumpTimeline(tester);
    final gesture = await tester.startGesture(
      at(DateTime(2026, 1, 8), 0),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();
    // Into the last 40 pixels of the view.
    await gesture.moveTo(Offset(790, at(DateTime(2026), 0).dy));
    await tester.pump();
    expect(h.scroll.offset, 0);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final scrolled = h.scroll.offset;
    expect(scrolled, greaterThan(100));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 100));
    // It stops with the drag, and the bar moved with the scroll.
    expect(h.scroll.offset, scrolled);
    final days = ((790 - at(DateTime(2026, 1, 8), 0).dx + scrolled) / 28)
        .round();
    final moved = ymd(DateTime(2026, 1, 5 + days));
    expect(h.log, ['changed 0 $moved ${ymd(DateTime(2026, 1, 11 + days))}']);
  });

  testWidgets('canEdit keeps a bar in place', (tester) async {
    final h = await pumpTimeline(tester, canEdit: (r) => r.id != 0);
    await drag(tester, at(DateTime(2026, 1, 8), 0), 28 * 3);
    expect(h.log, isEmpty);
  });

  testWidgets('hovering shows the dates and the off-screen arrow', (
    tester,
  ) async {
    final h = await pumpTimeline(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: at(DateTime(2026, 1, 8), 0));
    await tester.pump();
    await mouse.moveTo(at(DateTime(2026, 1, 9), 0));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('5 Jan 2026 – 11 Jan 2026 · 7 days'), findsOneWidget);

    // Row 2's bar is in November, off to the right: its arrow is at the
    // right edge.
    const arrow = Offset(800 - 4 - 12, 92 + 80);
    await mouse.moveTo(arrow);
    await tester.pump();
    expect(find.text('5 Jan 2026 – 11 Jan 2026 · 7 days'), findsNothing);
    await tester.tapAt(arrow, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(h.timeline.visibleExtent!.start, greaterThan(28 * 290));
  });

  testWidgets('a bar drag shows its preview to the lines (the bar draft)', (
    tester,
  ) async {
    final h = await pumpTimeline(tester);
    final gesture = await tester.startGesture(
      at(DateTime(2026, 1, 8), 0),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(h.timeline.barDraft.value?.key, 0);
    await gesture.up();
    await tester.pump();
    expect(h.timeline.barDraft.value, isNull);
  });
}
