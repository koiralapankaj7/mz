// What the timeline column costs on the new core: a sideways scroll and a
// scroll to a date build no row and no timeline cell and read no bar (the
// cells repaint at the new offset); a change of today repaints without a
// build of the rows.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/perf_harness.dart';
import '../support/table_harness.dart';

void main() {
  late int reads;
  MzTimelineBar barOf(int i) {
    reads++;
    final start = DateTime(2026, 1, 1 + (i * 3) % 300);
    return MzTimelineBar(start: start, end: start.add(const Duration(days: 9)));
  }

  Future<({MzTimelineController timeline, ScrollController scroll})> pump(
    WidgetTester tester,
  ) async {
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 12, 31),
      today: DateTime(2026, 3, 10),
    );
    addTearDown(timeline.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 1200,
            height: 800,
            child: MzTimeline(
              controller: timeline,
              child: Builder(
                builder: (context) => MzTable.builder(
                  controller: timeline,
                  rowCount: 1000,
                  rowKey: (i) => i,
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: scroll,
                  ),
                  columns: [
                    const MzColumn(
                      id: 'name',
                      width: MzColumnWidth.fixed(200),
                      pin: MzColumnPin.leading,
                      text: nameOf,
                    ),
                    MzTimeline.column(
                      controller: MzTimeline.of(context),
                      barOf: barOf,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return (timeline: timeline, scroll: scroll);
  }

  testWidgets('a sideways scroll builds no row or cell and reads no bar', (
    tester,
  ) async {
    reads = 0;
    final (timeline: _, :scroll) = await pump(tester);
    expect(reads, greaterThan(0));
    reads = 0;
    final p = await measureFrames(tester, 20, (i) async {
      scroll.jumpTo(scroll.offset + 40);
    }, rows: tableRows);
    await unmount(tester);
    expect(p.rowBuilds, 0);
    expect(p.top(p.buildTypes), isNot(contains('Timeline')));
    expect(reads, 0);
  });

  testWidgets('scrolling to a date and a new today build no row', (
    tester,
  ) async {
    reads = 0;
    final (:timeline, scroll: _) = await pump(tester);
    reads = 0;
    final p = await measureFrame(tester, () async {
      await timeline.scrollToDate(DateTime(2026, 6));
      timeline.today = DateTime(2026, 6, 2);
    }, rows: tableRows);
    await unmount(tester);
    expect(p.rowBuilds, 0);
    expect(reads, 0);
  });
}
