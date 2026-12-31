// The timeline tests' harness: an editable timeline in a table (the
// legacy test/legacy/support/timeline_harness.dart on the new core: rows
// by index, the edits reported with the cell, the timeline's sideways
// position the table's, read through its ScrollController, and the
// timeline's controller the table's).

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

/// A row of [pumpTimeline]'s table: a bar people can move, or none.
class TimelineRow {
  TimelineRow(this.id, this.start, this.end);

  final int id;
  DateTime? start;
  DateTime? end;
}

/// The day of [date] as `yyyy-mm-dd`, as [TimelineHarness.log] writes it.
String ymd(DateTime date) =>
    '${date.year}-${'${date.month}'.padLeft(2, '0')}-'
    '${'${date.day}'.padLeft(2, '0')}';

/// An editable timeline in an 800 by 300 table ([pumpTimeline]).
///
/// A 100 wide pinned name column comes first, then the timeline from
/// 1 Jan 2026 at 28 pixels a day; rows are 40 high under a 72 high
/// header (the timeline's three rows of units).
class TimelineHarness {
  TimelineHarness(
    this.timeline,
    this.table,
    this.scroll,
    this.vertical,
    this.rows,
    this.log, {
    required this.rtl,
  });

  final MzTimelineController timeline;
  final MzTableController table;

  /// The table's sideways position.
  final ScrollController scroll;

  /// The rows' scroll.
  final ScrollController vertical;
  final List<TimelineRow> rows;

  /// What the editing callbacks reported, such as
  /// `changed 0 2026-01-08 2026-01-14`.
  final List<String> log;

  /// Whether the table is laid out right to left.
  final bool rtl;

  /// How far the timeline scrolled toward later days.
  double get dayScroll => rtl ? -scroll.offset : scroll.offset;

  /// The point [dx] into [day] in [row] on screen, before any scroll.
  static Offset at(DateTime day, int row, {double dx = 14}) => Offset(
    100 + (mzDayOf(day) - mzDayOf(DateTime(2026))) * 28 + dx,
    92 + 40.0 * row,
  );
}

/// The three rows of the default table: a bar from 5 to 11 Jan 2026, an
/// empty row, and a bar of 7 days from [lastStart] (2 Nov 2026).
List<TimelineRow> defaultTimelineRows({DateTime? lastStart}) {
  final last = lastStart ?? DateTime(2026, 11, 2);
  return [
    TimelineRow(0, DateTime(2026, 1, 5), DateTime(2026, 1, 11)),
    TimelineRow(1, null, null),
    TimelineRow(2, last, last.add(const Duration(days: 6))),
  ];
}

/// Pumps [rows] ([defaultTimelineRows] when null) in an editable timeline
/// with [links] over it (keyed by row index without [rowOf]), laid out in
/// [direction] (or in what [directions] holds, which a test can change);
/// see [TimelineHarness] for the geometry (left to right).
Future<TimelineHarness> pumpTimeline(
  WidgetTester tester, {
  List<TimelineRow>? rows,
  bool Function(TimelineRow)? canEdit,
  MzTimelineTouchDrag touchDrag = MzTimelineTouchDrag.longPress,
  TextDirection direction = TextDirection.ltr,
  ValueListenable<TextDirection>? directions,
  MzTableNavigation? navigation,
  Duration hoverCardWaitDuration = const Duration(milliseconds: 350),
  Widget Function(Widget table)? around,
  bool exactDates = false,
  List<MzTimelineLink> links = const [],
  MzTimelineRowOf? rowOf,
  bool onLinkTap = true,
}) async {
  final items = rows ?? defaultTimelineRows();
  final log = <String>[];
  final timeline = MzTimelineController(
    start: DateTime(2026),
    end: DateTime(2026, 12, 31),
    today: DateTime(2026),
    initialDate: DateTime(2026),
  );
  addTearDown(timeline.dispose);
  // One controller: the timeline's is the table's.
  final MzTableController table = timeline;
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  final vertical = ScrollController();
  addTearDown(vertical.dispose);
  int id(MzTableVicinity cell) => items[cell.row].id;
  String dates(DateTime s, DateTime e) =>
      exactDates ? '$s $e' : '${ymd(s)} ${ymd(e)}';
  final editing = MzTimelineEditing(
    canEdit: canEdit == null ? null : (row) => canEdit(items[row]),
    touchDrag: touchDrag,
    onLinkCreated: (link) => log.add('link ${link.from} ${link.to}'),
    newBarDays: 7,
    hoverCardWaitDuration: hoverCardWaitDuration,
    onChanged: (b) => log.add('changed ${id(b.cell)} ${dates(b.start, b.end)}'),
    onCreated: (b) => log.add('created ${id(b.cell)} ${dates(b.start, b.end)}'),
    onTap: (c) => log.add('tap ${id(c)}'),
  );
  MzTimelineBar? barOf(int i) => switch (items[i]) {
    TimelineRow(:final start?, :final end?, :final id) => MzTimelineBar(
      start: start,
      end: end,
      label: 'B$id',
    ),
    _ => null,
  };
  Widget table0(BuildContext context) => MzTable.builder(
    rowCount: items.length,
    rowKey: (i) => items[i].id,
    itemExtent: 40,
    controller: timeline,
    navigation: navigation,
    verticalDetails: ScrollableDetails.vertical(controller: vertical),
    horizontalDetails: ScrollableDetails.horizontal(controller: scroll),
    foregroundBuilder: (context) => MzTimelineLinks(
      links: links,
      rowOf: rowOf,
      rowExtent: 40,
      onLinkTap: onLinkTap
          ? (link, _) => log.add('tap link ${link.from}')
          : null,
    ),
    columns: [
      MzColumn(
        id: 'name',
        width: const MzColumnWidth.fixed(100),
        pin: MzColumnPin.leading,
        text: (i) => 'Row ${items[i].id}',
      ),
      MzTimeline.column(
        controller: MzTimeline.of(context),
        barOf: barOf,
        editing: editing,
      ),
    ],
  );
  final body = MzTimeline(
    controller: timeline,
    child: Builder(
      // The wheel zoom finds the MzTimeline around it.
      builder: (context) => MzTimelineWheelZoom(
        child: around?.call(table0(context)) ?? table0(context),
      ),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: _Directions(
        direction: direction,
        directions: directions,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 800, height: 300, child: body),
        ),
      ),
    ),
  );
  return TimelineHarness(
    timeline,
    table,
    scroll,
    vertical,
    items,
    log,
    rtl: direction == TextDirection.rtl,
  );
}

/// The dates on the hover card (a bar's drag preview while dragged), or
/// null when no card shows.
String? cardDates(WidgetTester tester) {
  final texts = find.textContaining(' – ');
  if (texts.evaluate().isEmpty) return null;
  return tester.widget<Text>(texts.first).data;
}

/// [direction], or what [directions] holds as it changes.
class _Directions extends StatelessWidget {
  const _Directions({
    required this.direction,
    required this.directions,
    required this.child,
  });

  final TextDirection direction;
  final ValueListenable<TextDirection>? directions;
  final Widget child;

  @override
  Widget build(BuildContext context) => switch (directions) {
    final directions? => ValueListenableBuilder(
      valueListenable: directions,
      builder: (context, direction, child) =>
          Directionality(textDirection: direction, child: child!),
      child: child,
    ),
    null => Directionality(textDirection: direction, child: child),
  };
}
