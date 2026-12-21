// Port of test/legacy/timeline/mz_timeline_controller_fit_test.dart: a
// timeline whose range fits the rows' bars keeps the dates on screen
// where they are when the bars change the range, also when the column
// keeps its width (a short range at a wide zoom, where the column is
// MzTimelineController.minContentWidth wide and the axis runs on past the
// range).
//
// Rewritten to the contract: the app owns the rows, so it fits the range
// to them (MzTimelineController.fit, explicit) where the legacy column
// read its rows as the table laid out.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/timeline/mz_timeline_cell.dart'
    show RenderMzTimelineRowCell;
import 'package:mz_table/timeline.dart';

@immutable
class _Task {
  const _Task(this.id, this.start, this.end);

  final int id;
  final DateTime start;
  final DateTime end;
}

Future<ScrollController> _pump(
  WidgetTester tester,
  MzTimelineController timeline,
  List<_Task> tasks, {
  required TextDirection direction,
  required bool editing,
  ScrollController? scroll,
}) async {
  final controller = scroll ?? ScrollController();
  if (scroll == null) addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 800,
            height: 300,
            child: MzTimeline(
              controller: timeline,
              child: Builder(
                builder: (context) => MzTable.builder(
                  controller: timeline,
                  rowCount: tasks.length,
                  rowKey: (i) => tasks[i].id,
                  horizontalDetails: ScrollableDetails.horizontal(
                    controller: controller,
                  ),
                  columns: [
                    MzColumn(
                      id: 'name',
                      width: const MzColumnWidth.fixed(100),
                      pin: MzColumnPin.leading,
                      text: (i) => 'Task ${tasks[i].id}',
                    ),
                    MzTimeline.column(
                      controller: MzTimeline.of(context),
                      barOf: (i) => MzTimelineBar(
                        start: tasks[i].start,
                        end: tasks[i].end,
                      ),
                      editing: editing ? const MzTimelineEditing() : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return controller;
}

void _fit(MzTimelineController timeline, List<_Task> tasks) => timeline.fit(
  tasks.length,
  (i) => MzTimelineBar(start: tasks[i].start, end: tasks[i].end),
);

void main() {
  for (final direction in TextDirection.values) {
    for (final editing in [false, true]) {
      testWidgets('a bar that moves the start of a fitted range keeps the '
          'dates on screen, at the narrowest width '
          '(${direction.name}${editing ? ', editable' : ''})', (tester) async {
        // Quarters: 3.5 pixels a day, so a few months take far less than
        // the 2560 pixels the column is at least.
        final timeline = MzTimelineController(
          zoom: MzTimeZoom.quarters,
          today: DateTime(2026, 5, 4),
        );
        addTearDown(timeline.dispose);
        var tasks = [
          _Task(0, DateTime(2026, 4, 6), DateTime(2026, 4, 20)),
          _Task(1, DateTime(2026, 5, 4), DateTime(2026, 5, 29)),
        ];
        _fit(timeline, tasks);
        final scroll = await _pump(
          tester,
          timeline,
          tasks,
          direction: direction,
          editing: editing,
        );
        await timeline.scrollToDate(DateTime(2026, 7));
        await tester.pump();
        final width = timeline.contentWidth;
        expect(width, timeline.minContentWidth);
        final center = timeline.centerDate;
        expect(center, DateTime.utc(2026, 7));

        // A task two months earlier: the range starts two months earlier.
        final start = timeline.startDay;
        tasks = [
          _Task(0, DateTime(2026, 2, 2), DateTime(2026, 2, 16)),
          tasks[1],
        ];
        _fit(timeline, tasks);
        await _pump(
          tester,
          timeline,
          tasks,
          direction: direction,
          editing: editing,
          scroll: scroll,
        );
        expect(timeline.startDay, lessThan(start));
        expect(timeline.contentWidth, width);
        expect(timeline.centerDate, center);
        // Every row shows the bars where their dates are.
        final table = tester
            .renderObject<RenderBox>(find.byType(MzTable))
            .localToGlobal(Offset.zero);
        final visible = timeline.visibleExtent!;
        double xOf(DateTime date) =>
            table.dx +
            timeline.bodyStart +
            timeline.xOfDate(date) -
            visible.start;
        final cell = tester.allRenderObjects
            .whereType<RenderMzTimelineRowCell>()
            .firstWhere((cell) => cell.cell.row == 1);
        final rect = MatrixUtils.transformRect(
          cell.getTransformTo(null),
          cell.barRect!,
        );
        expect(rect.left, moreOrLessEquals(xOf(DateTime(2026, 5, 4))));

        // A later layout of the rows (a scroll) does not move them again.
        final offset = scroll.offset;
        timeline.scrollBy(1);
        await tester.pump();
        expect(
          scroll.offset,
          moreOrLessEquals(
            direction == TextDirection.rtl ? offset - 1 : offset + 1,
          ),
        );
      });
    }
  }

  for (final direction in TextDirection.values) {
    testWidgets('a range set to fit the bars from code fits them at once, '
        'keeping the dates on screen (${direction.name})', (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026, 3),
        end: DateTime(2026, 6, 30),
        today: DateTime(2026, 4),
      );
      addTearDown(timeline.dispose);
      final tasks = [
        _Task(0, DateTime(2026, 4, 6), DateTime(2026, 4, 20)),
        _Task(1, DateTime(2026, 11, 2), DateTime(2026, 11, 20)),
      ];
      await _pump(
        tester,
        timeline,
        tasks,
        direction: direction,
        editing: false,
      );
      _fit(timeline, tasks);
      await timeline.scrollToDate(DateTime(2026, 5, 10));
      await tester.pump();
      final center = timeline.centerDate;

      // Open at the end: the range runs to a month after the last bar's
      // month (November), not after today's (April).
      timeline.setRange(DateTime(2026, 3), null);
      expect(timeline.endDay, mzDayOf(DateTime(2027)));
      await tester.pump();
      expect(timeline.endDay, mzDayOf(DateTime(2027)));
      expect(timeline.centerDate, center);

      // Open at both ends: from a month before the first bar's month.
      timeline.setRange(null, null);
      expect(timeline.startDay, mzDayOf(DateTime(2026, 3)));
      expect(timeline.endDay, mzDayOf(DateTime(2027)));
      await tester.pump();
      expect(timeline.centerDate, center);
    });
  }
}
