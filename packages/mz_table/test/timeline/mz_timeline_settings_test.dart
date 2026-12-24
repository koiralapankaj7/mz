// A timeline needs no controller from the app: MzTimeline makes one from
// its settings (start, end, today, initialDate, initialZoom), the table's
// header attaches the table's scroll to it, and the header grows to fit
// it. Port of test/legacy/timeline/mz_timeline_settings_test.dart, the
// column's settings moved to MzTimeline (st8 rulings). Rewritten to the
// contract: the range fits the rows when the app calls
// MzTimelineController.fit (mz_timeline_controller_fit_test.dart), not
// as the table builds; "built again with the same settings" is
// mz_timeline_rebuild_test.dart (R13).

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

class _Task {
  const _Task(this.id, this.start, this.end);
  final int id;
  final DateTime start;
  final DateTime end;
}

final List<_Task> _tasks = [
  for (var i = 0; i < 10; i++)
    _Task(
      i,
      DateTime(2026, 3).add(Duration(days: i * 3)),
      DateTime(2026, 3).add(Duration(days: i * 3 + 9)),
    ),
];

MzTimelineBar? _barOf(int i) =>
    MzTimelineBar(start: _tasks[i].start, end: _tasks[i].end, label: 'Task $i');

const _name = MzColumn(
  id: 'name',
  title: 'Name',
  width: MzColumnWidth.fixed(200),
  pin: MzColumnPin.leading,
  text: _nameOf,
);

String _nameOf(int i) => 'Task $i';

DateTime _utc(DateTime date) => DateTime.utc(date.year, date.month, date.day);

void main() {
  late StateSetter rebuild;
  late ScrollController scroll;

  /// A table under [timeline] whose columns are built in its parent's
  /// build, as apps do.
  Future<void> pump(
    WidgetTester tester, {
    required MzTimeline Function(Widget child) timeline,
    List<MzColumnNode> Function(BuildContext context)? columns,
    WidgetBuilder? foregroundBuilder,
    double textScale = 1,
    MzTableThemeData? style,
    bool wheelZoom = false,
  }) async {
    scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 500,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  // The table gets the app's controller, or none (then
                  // the one MzTimeline makes, as its own).
                  late final MzTimeline shown;
                  return shown = timeline(
                    Builder(
                      builder: (context) {
                        final table = MzTableTheme.merge(
                          data: style ?? const MzTableThemeData(),
                          child: MzTable.builder(
                            controller: shown.controller,
                            rowCount: _tasks.length,
                            rowKey: (i) => _tasks[i].id,
                            itemExtent: 40,
                            horizontalDetails: ScrollableDetails.horizontal(
                              controller: scroll,
                            ),
                            columns:
                                columns?.call(context) ??
                                [
                                  _name,
                                  MzTimeline.column(
                                    controller: MzTimeline.of(context),
                                    barOf: _barOf,
                                  ),
                                ],
                            foregroundBuilder: foregroundBuilder,
                          ),
                        );
                        return wheelZoom
                            ? MzTimelineWheelZoom(child: table)
                            : table;
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  MzTimelineController timelineOf(WidgetTester tester) =>
      MzTimeline.of(tester.element(find.byType(MzTimelineHeader)));

  group('without a controller', () {
    testWidgets('opens on today and sizes the header in the first frame', (
      tester,
    ) async {
      await pump(
        tester,
        timeline: (child) => MzTimeline(
          start: DateTime(2026, 2),
          end: DateTime(2026, 5, 31),
          today: DateTime(2026, 3, 10),
          child: child,
        ),
      );
      final timeline = timelineOf(tester);
      expect(mzDateOfDay(timeline.startDay), DateTime.utc(2026, 2));
      expect(mzDateOfDay(timeline.endDay), DateTime.utc(2026, 6));
      expect(timeline.centerDate, DateTime.utc(2026, 3, 10));
      // Three rows of units (the weeks zoom), 24 pixels each.
      expect(tester.getSize(find.byType(MzTimelineHeader)).height, 72);
      expect(tester.takeException(), isNull);
    });

    testWidgets('initialDate and initialZoom open the timeline', (
      tester,
    ) async {
      await pump(
        tester,
        timeline: (child) => MzTimeline(
          today: DateTime(2026, 3, 10),
          initialDate: DateTime(2026, 4),
          initialZoom: MzTimeZoom.days,
          child: child,
        ),
      );
      final timeline = timelineOf(tester);
      expect(timeline.zoom, MzTimeZoom.days);
      expect(timeline.centerDate, DateTime.utc(2026, 4));
    });

    testWidgets('start and end bound the range; a new start keeps the dates '
        'on screen in the same frame', (tester) async {
      var start = DateTime(2026);
      await pump(
        tester,
        timeline: (child) => MzTimeline(
          start: start,
          end: DateTime(2026, 12, 31),
          today: DateTime(2026, 6, 15),
          child: child,
        ),
      );
      final timeline = timelineOf(tester);
      expect(mzDateOfDay(timeline.startDay), DateTime.utc(2026));
      expect(mzDateOfDay(timeline.endDay), DateTime.utc(2027));
      expect(timeline.centerDate, DateTime.utc(2026, 6, 15));
      rebuild(() => start = DateTime(2025, 7));
      await tester.pump();
      expect(mzDateOfDay(timeline.startDay), DateTime.utc(2025, 7));
      expect(timeline.centerDate, DateTime.utc(2026, 6, 15));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a zoom from code survives the column built again', (
      tester,
    ) async {
      await pump(
        tester,
        timeline: (child) =>
            MzTimeline(today: DateTime(2026, 3, 10), child: child),
        columns: (context) => [
          _name,
          MzTimeline.column(
            controller: MzTimeline.of(context),
            // A closure made in every build.
            barOf: (i) =>
                MzTimelineBar(start: _tasks[i].start, end: _tasks[i].end),
          ),
        ],
      );
      final timeline = timelineOf(tester)..zoom = MzTimeZoom.months;
      await tester.pump();
      rebuild(() {});
      await tester.pump();
      expect(identical(timelineOf(tester), timeline), isTrue);
      expect(timeline.zoom, MzTimeZoom.months);
      expect(timeline.centerDate, DateTime.utc(2026, 3, 10));
    });

    testWidgets('the header grows with the lanes and the text scale, never '
        'shorter than the theme', (tester) async {
      final lane = MzTimelineLane(
        label: 'Sprints',
        spans: [
          MzTimelineSpan(
            start: DateTime(2026, 3, 2),
            end: DateTime(2026, 3, 15),
            label: 'Sprint 1',
          ),
        ],
      );
      await pump(
        tester,
        timeline: (child) => MzTimeline(child: child),
        columns: (context) => [
          _name,
          MzTimeline.column(
            controller: MzTimeline.of(context),
            barOf: _barOf,
            lanes: [lane, lane],
          ),
        ],
        textScale: 1.5,
      );
      expect(tester.getSize(find.byType(MzTimelineHeader)).height, 5 * 36);
      await pump(
        tester,
        timeline: (child) => MzTimeline(child: child),
        style: const MzTableThemeData(
          headerTheme: MzTableRowThemeData(height: 100),
        ),
      );
      expect(tester.getSize(find.byType(MzTimelineHeader)).height, 100);
    });

    testWidgets('a timeline column has its width in the first layout', (
      tester,
    ) async {
      await pump(
        tester,
        timeline: (child) => MzTimeline(
          start: DateTime(2026),
          end: DateTime(2026, 12, 31),
          child: child,
        ),
      );
      expect(scroll.position.maxScrollExtent, 365 * 28 - 600);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dependency lines and the wheel zoom find the timeline', (
      tester,
    ) async {
      await pump(
        tester,
        timeline: (child) =>
            MzTimeline(today: DateTime(2026, 3, 10), child: child),
        foregroundBuilder: (_) => const MzTimelineLinks(
          links: [MzTimelineLink(from: 0, to: 1)],
          rowExtent: 40,
        ),
        wheelZoom: true,
      );
      final timeline = timelineOf(tester);
      expect(tester.takeException(), isNull);
      final before = timeline.dayExtent;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(500, 300)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(timeline.dayExtent, greaterThan(before));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the timeline lets the table go with its column, and goes '
        'with its MzTimeline', (tester) async {
      // Rewritten: the controller is MzTimeline's (as a TextField's), so
      // it goes with the MzTimeline; its column going detaches it.
      var shown = true;
      var timelined = true;
      await pump(
        tester,
        timeline: (child) => MzTimeline(
          key: timelined ? null : const ValueKey('other'),
          child: child,
        ),
        columns: (context) => [
          _name,
          if (shown)
            MzTimeline.column(
              controller: MzTimeline.of(context),
              barOf: _barOf,
            ),
        ],
      );
      final timeline = timelineOf(tester);
      rebuild(() => shown = false);
      await tester.pump();
      expect(timeline.hasColumn, isFalse);
      rebuild(() => timelined = false);
      await tester.pump();
      expect(() => timeline.addListener(() {}), throwsFlutterError);
    });

    testWidgets('a setting from code holds until MzTimeline changes it', (
      tester,
    ) async {
      var end = DateTime(2026, 12, 31);
      await pump(
        tester,
        timeline: (child) => MzTimeline(
          start: DateTime(2026),
          end: end,
          today: DateTime(2026, 6, 15),
          child: child,
        ),
      );
      final timeline = timelineOf(tester);
      expect(mzDateOfDay(timeline.endDay), DateTime.utc(2027));
      timeline.setRange(DateTime(2026), DateTime(2027, 6, 30));
      rebuild(() {});
      await tester.pump();
      expect(mzDateOfDay(timeline.endDay), DateTime.utc(2027, 7));
      rebuild(() => end = DateTime(2026, 10, 31));
      await tester.pump();
      expect(mzDateOfDay(timeline.endDay), DateTime.utc(2026, 11));
    });
  });

  group('with a controller', () {
    testWidgets('the table hands it its scroll', (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026, 6, 15),
      );
      addTearDown(timeline.dispose);
      await pump(
        tester,
        timeline: (child) => MzTimeline(controller: timeline, child: child),
      );
      expect(identical(timelineOf(tester), timeline), isTrue);
      expect(timeline.centerDate, DateTime.utc(2026, 6, 15));
      await timeline.scrollToDate(DateTime(2026, 9));
      await tester.pump();
      expect(timeline.centerDate, DateTime.utc(2026, 9));
    });

    testWidgets('a toolbar beside the table follows it', (tester) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        initialDate: DateTime(2026, 6, 15),
      );
      addTearDown(timeline.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              ListenableBuilder(
                listenable: Listenable.merge([timeline, timeline.scroll]),
                builder: (context, _) =>
                    Text('${timeline.zoom} ${timeline.centerDate}'),
              ),
              Expanded(
                child: MzTable.builder(
                  controller: timeline,
                  rowCount: _tasks.length,
                  rowKey: (i) => _tasks[i].id,
                  columns: [
                    _name,
                    MzTimeline.column(controller: timeline, barOf: _barOf),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      // The toolbar built before the table shows where it opens.
      expect(find.textContaining('2026-06-15'), findsOneWidget);
      expect(_utc(timeline.centerDate!), DateTime.utc(2026, 6, 15));
      timeline.setRange(DateTime(2025, 7), DateTime(2026, 12, 31));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_utc(timeline.centerDate!), DateTime.utc(2026, 6, 15));
      timeline.zoom = MzTimeZoom.days;
      await tester.pump();
      expect(find.textContaining('MzTimeZoom.days'), findsOneWidget);
    });
  });
}
