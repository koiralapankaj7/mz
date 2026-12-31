// The timeline column on the table. Port of
// test/legacy/timeline/mz_timeline_table_test.dart: the cases it shares
// with the legacy mz_timeline_test "in a table" group (the width, opening
// on initialDate, a jump before the rows lay out, zoom, dates and pages,
// the bars read out, the table going) are in mz_timeline_test.dart; here
// the header the rows start under, and the foreground finding the
// timeline with the lines following the rows' scroll. "rows built after a
// row scroll" has no successor (one sideways position, no row scrollers).

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

import '../support/table_harness.dart';
import '../support/timeline_harness.dart';

void main() {
  // Moved from mz_table's mz_column_resizing_handles_test (ported there
  // from test/legacy/columns/mz_column_resizing_test.dart).
  testWidgets('a finger takes a resize zone all down a header a timeline '
      'made taller', (tester) async {
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 12, 31),
      initialDate: DateTime(2026),
    );
    addTearDown(timeline.dispose);
    var columns = <MzColumnNode>[
      for (final id in ['a', 'b'])
        MzColumn(
          id: id,
          title: id.toUpperCase(),
          width: const MzColumnWidth.resizable(
            100,
            minExtent: 40,
            maxExtent: 400,
          ),
          text: (i) => '$id$i',
        ),
      MzTimeline.column(
        controller: timeline,
        barOf: (i) => MzTimelineBar(
          start: DateTime(2026, 1, 1 + i),
          end: DateTime(2026, 1, 5 + i),
        ),
      ),
    ];
    await pumpTable(
      tester,
      StatefulBuilder(
        builder: (context, setState) => MzTable.builder(
          controller: timeline,
          rowCount: 30,
          rowKey: (i) => i,
          columns: columns,
          columnResizing: MzColumnResizing(
            onResize: (event) {
              if (event is MzColumnResizeEnd) {
                setState(() => columns = event.applyTo(columns));
              }
            },
          ),
        ),
      ),
    );
    // The timeline's rows of units make the header taller than the
    // theme's header height: a press low in it is still the header's.
    final header = tester.getRect(headerRow());
    expect(header.height, greaterThan(60));
    // A finger (startGesture's default kind).
    final gesture = await tester.startGesture(Offset(197, header.bottom - 4));
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(10, 0));
    await tester.pump();
    await gesture.up();
    await tester.pump(kDoubleTapTimeout);
    final b = columns.whereType<MzColumn>().firstWhere((c) => c.id == 'b');
    expect((b.width as MzResizableColumnWidth).initial, 130);
  });

  testWidgets('the rows start under the timeline rows and the lanes', (
    tester,
  ) async {
    final timeline = MzTimelineController(
      start: DateTime(2026),
      end: DateTime(2026, 12, 31),
    );
    addTearDown(timeline.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 800,
            height: 500,
            child: MzTable.builder(
              controller: timeline,
              rowCount: 20,
              rowKey: (i) => i,
              itemExtent: 40,
              columns: [
                MzTimeline.column(
                  controller: timeline,
                  barOf: (i) => MzTimelineBar(
                    start: DateTime(2026, 3, 1 + i),
                    end: DateTime(2026, 3, 9 + i),
                  ),
                  lanes: [
                    MzTimelineLane(
                      label: 'Sprints',
                      spans: [
                        MzTimelineSpan(
                          start: DateTime(2026, 3, 2),
                          end: DateTime(2026, 3, 15),
                          label: 'Sprint 1',
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // The three rows of units (months, weeks, days) and one lane, each a
    // header row extent tall: the first row starts under them.
    expect(
      tester.getTopLeft(dataRow(0)).dy,
      closeTo(4 * MzTimeline.headerRowExtent, 0.5),
    );
  });

  testWidgets('widgets over the rows find the timeline, and the lines '
      'follow the rows scroll', (tester) async {
    MzTimelineController? found;
    final rows = [
      ...defaultTimelineRows(lastStart: DateTime(2026, 1, 14)),
      for (var i = 3; i < 20; i++) TimelineRow(i, null, null),
    ];
    final h = await pumpTimeline(
      tester,
      rows: rows,
      links: const [MzTimelineLink(from: 0, to: 2)],
      around: (table) => Builder(
        builder: (context) {
          found = MzTimeline.maybeOf(context);
          return table;
        },
      ),
    );
    expect(found, same(h.timeline));
    // Down the line past row 1, which has no bar, then 30 higher once
    // the rows scroll by 30.
    final x = TimelineHarness.at(DateTime(2026, 1, 12), 0, dx: 0).dx + 8;
    final y = TimelineHarness.at(DateTime(2026), 1).dy;
    h.vertical.jumpTo(30);
    await tester.pump();
    await tester.tapAt(Offset(x, y - 30), kind: PointerDeviceKind.mouse);
    await tester.pump(kDoubleTapTimeout);
    expect(h.log, ['tap link 0']);
    expect(tester.takeException(), isNull);
  });
}
