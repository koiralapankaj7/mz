import 'package:flutter/widgets.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

class Task {
  const Task(this.id, this.title, this.start, this.end);
  final int id;
  final String title;
  final DateTime start;
  final DateTime end;
}

final tasks = [
  Task(1, 'Design', DateTime(2026, 1, 5), DateTime(2026, 1, 16)),
  Task(2, 'Build', DateTime(2026, 1, 19), DateTime(2026, 2, 13)),
  Task(3, 'Ship', DateTime(2026, 2, 16), DateTime(2026, 2, 16)),
];

/// A task's bar: its dates, read by index as the table's columns read
/// their rows. Use [MzTimelineBar.milestone] (or `milestone: true`) for a
/// milestone diamond; a bar with `start == end` and `milestone: false` draws
/// a single-day bar.
MzTimelineBar barOf(int row) {
  final task = tasks[row];
  if (task.start == task.end) {
    return MzTimelineBar.milestone(task.start, label: task.title);
  }
  return MzTimelineBar(start: task.start, end: task.end, label: task.title);
}

/// MzTimeline makes the controller: the table, given none, shows it as
/// its own (its drafts go as their rows and columns leave). The column
/// reads it with MzTimeline.of, and the table builds again when the
/// timeline's width changes (a zoom).
Widget taskTimeline({required ValueChanged<MzTimelineBarChange> onChanged}) =>
    MzTimeline(
      start: DateTime(2026),
      end: DateTime(2026, 3, 31),
      child: MzTimelineWheelZoom(
        child: Builder(
          builder: (context) => MzTable.builder(
            rowCount: tasks.length,
            rowKey: (row) => tasks[row].id,
            itemExtent: 40,
            columns: [
              MzColumn(
                id: 'title',
                title: 'Task',
                pin: MzColumnPin.leading,
                text: (row) => tasks[row].title,
              ),
              MzTimeline.column(
                controller: MzTimeline.of(context),
                barOf: barOf,
                // The app writes the new dates to its tasks.
                editing: MzTimelineEditing(onChanged: onChanged),
              ),
            ],
          ),
        ),
      ),
    );

/// A controller of the app's, to drive the timeline from code: give it to
/// MzTimeline and to the table (one controller per table), and dispose
/// it after both unmount.
Widget drivenTimeline(MzTimelineController timeline) => MzTimeline(
  controller: timeline,
  child: Builder(
    builder: (context) => MzTable.builder(
      controller: timeline,
      rowCount: tasks.length,
      rowKey: (row) => tasks[row].id,
      itemExtent: 40,
      columns: [
        MzTimeline.column(controller: MzTimeline.of(context), barOf: barOf),
      ],
    ),
  ),
);

void main() {
  assert(barOf(2).milestone, 'Ship is a milestone');
  assert(
    taskTimeline(onChanged: (change) {}) is MzTimeline,
    'a timeline around its table',
  );
  // Days are whole numbers: day arithmetic without time zones.
  assert(
    mzDayOf(DateTime(2026, 1, 16)) - mzDayOf(DateTime(2026, 1, 5)) == 11,
    'Design takes twelve days, both ends included',
  );
}
