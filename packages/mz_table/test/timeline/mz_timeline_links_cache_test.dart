// Port of test/legacy/timeline/mz_timeline_links_cache_test.dart.

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/timeline.dart';

import '../support/timeline_harness.dart';

void main() {
  /// Whether a press at [position] goes to the dependency lines.
  bool onLine(WidgetTester tester, Offset position) {
    final result = HitTestResult();
    tester.binding.hitTestInView(result, position, tester.view.viewId);
    final links = tester.renderObject(find.byType(MzTimelineLinks));
    return result.path.any((entry) => entry.target == links);
  }

  group('a thousand rows, each waiting for the one above', () {
    // Row i's bar runs from 5 + i % 20 to 11 + i % 20 Jan 2026.
    final rows = [
      for (var i = 0; i < 1000; i++)
        TimelineRow(
          i,
          DateTime(2026, 1, 5 + i % 20),
          DateTime(2026, 1, 11 + i % 20),
        ),
    ];
    final links = [
      for (var i = 0; i < 999; i++) MzTimelineLink(from: i, to: i + 1),
    ];

    Future<(TimelineHarness, List<Object>)> pump(WidgetTester tester) async {
      final asked = <Object>[];
      final h = await pumpTimeline(
        tester,
        rows: rows,
        links: links,
        rowOf: (key) {
          asked.add(key);
          final row = rows[key as int];
          return (index: key, start: row.start!, end: row.end!);
        },
      );
      await tester.pump();
      return (h, asked);
    }

    testWidgets('a scroll frame asks rowOf only about rows that came or '
        'went', (tester) async {
      final (h, asked) = await pump(tester);
      asked.clear();
      h.vertical.jumpTo(400);
      await tester.pump();
      // Ten rows scrolled out of view and as many into it.
      expect(asked.length, lessThan(30));
      asked.clear();
      h.scroll.jumpTo(200);
      await tester.pump();
      expect(asked, isEmpty);
    });

    testWidgets('lines follow the scroll', (tester) async {
      final (h, _) = await pump(tester);
      h.vertical.jumpTo(400);
      h.scroll.jumpTo(200);
      await tester.pump();
      // The line from row 12 leaves its bar's end (the start of 24 Jan)
      // and turns down 8 pixels after it, to halfway to row 13.
      const point = Offset(
        100 + (11 + 12) * 28 + 8 - 200,
        72 + 12 * 40 + 35 - 400,
      );
      expect(onLine(tester, point), isTrue);
      expect(onLine(tester, point + const Offset(30, 0)), isFalse);
      await tester.tapAt(point);
      await tester.pump(kDoubleTapTimeout);
      expect(h.log, ['tap link 12']);
    });
  });

  testWidgets('lines follow a dragged bar and the zoom', (tester) async {
    final h = await pumpTimeline(
      tester,
      rows: defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
      links: const [MzTimelineLink(from: 0, to: 2)],
    );
    await tester.pump();
    // Row 0's bar ends at x 408; the line turns down at 416, past row 1.
    final rowOne = TimelineHarness.at(DateTime(2026), 1).dy;
    expect(onLine(tester, Offset(416, rowOne - 15)), isTrue);
    final gesture = await tester.startGesture(
      TimelineHarness.at(DateTime(2026, 1, 8), 0),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(28 * 3, 0));
    await tester.pump();
    // Three days later, the line turns down at 500 (and around row 2's
    // start, now before it).
    expect(onLine(tester, Offset(416, rowOne - 15)), isFalse);
    expect(onLine(tester, Offset(500, rowOne - 15)), isTrue);
    await gesture.up();
    await tester.pump();
    expect(onLine(tester, Offset(416, rowOne - 15)), isTrue);

    h.timeline.zoom = MzTimeZoom.days;
    await tester.pump();
    final end = h.timeline.xOfDay(mzDayOf(DateTime(2026, 1, 12)));
    final x = 100 + end - h.timeline.visibleExtent!.start + 8;
    expect(onLine(tester, Offset(x, rowOne - 15)), isTrue);
  });
}
