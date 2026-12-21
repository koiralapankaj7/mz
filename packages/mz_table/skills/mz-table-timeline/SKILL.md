---
name: mz-table-timeline
description: >-
  Use when showing tasks over a calendar with mz_table's opt-in timeline
  barrel (`package:mz_table/timeline.dart`): a timeline (Gantt) column in an
  MzTable or MzSliverTable (MzTimeline, MzTimeline.column, MzTimelineBar,
  MzTimelineController), zoom (presets, MzTimelineWheelZoom), lanes, editable
  bars (MzTimelineEditing), dependency lines (MzTimelineLinks), lazy semantics
  (MzTimelineSemantics), theming (MzTimelineTheme, MzMaterialTimelineTheme)
  and localization.
---

# mz_table timelines

Import `package:mz_table/timeline.dart` beside `package:mz_table/mz_table.dart`
(the timeline is an opt-in column of `MzTable` / `MzSliverTable` with zero
overhead for tables that do not import it); Material defaults are in
`package:mz_table/timeline_material.dart`. The package README is the reference;
the `mz-table-tables` skill covers the core table.

## The one rule: the table renders, the app owns the data

The timeline is a column: it reads each row's bar by index
(`barOf: (row) => MzTimelineBar(start:, end:, label:)`), as the table's
columns read their rows. It never moves a bar or writes a date: editing
reports each change (`MzTimelineEditing(onChanged:)`, an
`MzTimelineBarChange` with the row's cell and the new dates) and the app
writes it to its data and rebuilds.

## Guidelines

- One controller per table. `MzTimeline` around the table holds the
  timeline's `MzTimelineController`, which is the table's controller too
  (it extends `MzTableController`; pass `tableController:` to bind to an
  external `MzTableController` when the table already has one).
  - Without a controller of yours, `MzTimeline` makes one from `start`,
    `end`, `initialZoom`, `initialDate`, `today`, `weekStart` and
    `workingDays` (as `DefaultTabController` makes its `TabController`).
    Give the table no controller: it shows the timeline's as its own
    (matched by `columnId`, defaulting to `MzTimeline.columnId`).
    Passing that controller to the table is caught in debug mode.
  - To drive it from code (`zoom`, `zoomBy`, `setScale`, `scrollToDate`,
    `scrollToToday`, `fit`), make an `MzTimelineController`, give it to
    `MzTimeline` and to the table, and dispose it after both unmount.
- Scale and day arithmetic: `MzTimeScale` combines `dayExtent`, header
  `MzTimeUnit` tiers (`day`, `week`, `month`, `quarter`, `half`, `year`),
  and preset `MzTimeZoom` levels (`days`, `weeks`, `months`, `quarters`,
  `years`). Use `mzDayOf`, `mzDateOfDay`, `mzWeekdayOf`, and `mzIsoWeekOf`
  for timezone-free whole-day calculations.
- The column and header: `MzTimeline.column(controller: MzTimeline.of(context),
  barOf:, lanes:, editing:, style:, semantics:, semanticsId:)`. Build the
  table in a `Builder` under `MzTimeline`: it builds again when the
  timeline's width changes (a zoom, a new range), and the column takes its
  new width. `MzTimelineHeader` renders the calendar tiers and optional
  `MzTimelineLane` rows containing `MzTimelineSpan` intervals or
  single-day markers.
- `MzTimelineWheelZoom` around the table zooms with Ctrl (Cmd) and the
  wheel, a trackpad pinch, `Ctrl/Cmd` + `+`/`-`/`0` keyboard shortcuts, or
  semantics actions, keeping the day under the pointer in place.
- `MzTimelineEditing(onChanged:, onCreated:, onLinkCreated:, onTap:,
  canEdit:, hoverCardBuilder:, touchDrag:)` (`MzTimelineTouchDrag`,
  `MzTimelineHoverCardBuilder`, `MzTimelineLinkChange`) makes bars
  draggable and resizable (and the keys: Enter activates/focuses a bar,
  Alt+arrows move it, Alt+L starts or ends a dependency, Escape cancels).
  Editing needs `rowKey` on the table.
- Dependency lines: `MzTimelineLinks(links:, rowExtent:, rowOf:, onLinkTap:)` in
  the table's `foregroundBuilder` (`MzTimelineLink(from:, to:, type:)` with
  `MzTimelineLinkType`, `MzTimelineRowOf`, and `MzTimelineLinkCallback`).
- Lazy accessibility & automation semantics: `MzTimelineSemantics` and
  `MzTimelineSemanticsResolver` (alias of `MzSemanticsResolver` over
  sealed `MzTimelineSemanticTarget`) attach semantic identifiers and
  properties lazily only when semantics are active. Pattern-match on
  `MzTimelineRootTarget`, `MzTimelineHeaderTarget`, `MzTimelineLaneTarget`,
  `MzTimelineSpanTarget`, `MzTimelineCellTarget`, `MzTimelineBarTarget`,
  `MzTimelineOffscreenArrowTarget`, `MzTimelineLinksOverlayTarget`,
  `MzTimelineLinkTarget`, and `MzTimelineHoverCardTarget`.
- Look: `MzTimelineThemeData` through the column's `style`, then the
  nearest `MzTimelineTheme`, then `MzTableTokens`. In a Material app
  add `MzMaterialTimelineTheme` (from `package:mz_table/timeline_material.dart`)
  next to `MzMaterialTableTheme` (its `builder` in `MaterialApp.builder`): it
  bridges Material `ThemeData` directly and layers any
  `MzTimelineThemeExtension`. `MzMaterialTimelineTheme.fromTheme(theme)` gives
  a full style.
- Strings come from `MzTimelineLocalizations` (with
  `DefaultMzTimelineLocalizations` as the English fallback when no
  delegate is in scope).

## Example

```dart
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
```

## Pitfalls

- `hasClients` is the table controller's (a table shows it);
  `hasColumn` tells whether a timeline column shows the controller.
- A timeline column must be shown by a table of its controller
  (asserted). Under `MzTimeline` with no controller, give the table none:
  it takes the timeline's by the column's id (`MzTimeline.columnId`, the
  default), and other tables below keep their own. With your own
  controller, give `MzTimeline` and the table the same one (or bind via
  `tableController:`). A table of another controller draws the bars but
  its keys do not edit them.
- Give the table a header: the timeline's units are its header cell.
- Timeline columns cannot be pinned (`pin` must stay `MzColumnPin.none`).
- Days are whole numbers (`mzDayOf`, `mzDateOfDay`): a bar's end day is
  included.
