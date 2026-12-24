// The timeline on the new core: MzTimeline making the controller when
// the app gives none; the column in a table (as wide as the range, its
// header attaching the table's sideways position), scrolling to dates,
// paging, a zoom keeping the middle date, and the bars read out to
// screen readers.
//
// Ports of test/legacy/timeline/mz_timeline_test.dart's "in a table"
// group (rows by index; the controller's sideways position is the
// table's, read through the table's ScrollController); its controller
// group is in mz_timeline_controller_test.dart, its editing group in
// mz_timeline_cell_test.dart, its dependency lines in
// mz_timeline_links_test.dart and its wheel zoom in
// mz_timeline_wheel_zoom_test.dart.

import 'package:flutter/foundation.dart';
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
  for (var i = 0; i < 20; i++)
    _Task(i, DateTime(2026, 3, 1 + i * 3), DateTime(2026, 3, 10 + i * 3)),
];

MzTimelineBar _barOf(int i) {
  final t = _tasks[i];
  return MzTimelineBar(
    start: t.start,
    end: t.end,
    label: 'Task ${t.id}',
    progress: t.id.isEven ? 0.5 : null,
    striped: t.id % 3 == 0,
  );
}

String _name(int i) => 'Task $i';

void main() {
  group('MzTimeline', () {
    testWidgets('makes a controller when given none, and disposes it', (
      tester,
    ) async {
      MzTimelineController? seen;
      Widget app(DateTime end) => MzTimeline(
        start: DateTime(2026),
        end: end,
        child: Builder(
          builder: (context) {
            seen = MzTimeline.of(context);
            return const SizedBox();
          },
        ),
      );
      await tester.pumpWidget(app(DateTime(2026, 3, 31)));
      final made = seen!;
      expect(mzDateOfDay(made.endDay), DateTime.utc(2026, 4));
      // A new end sets the range of the same controller.
      await tester.pumpWidget(app(DateTime(2026, 5, 31)));
      expect(seen, same(made));
      expect(mzDateOfDay(made.endDay), DateTime.utc(2026, 6));

      // The app's controller from now on.
      final given = MzTimelineController();
      addTearDown(given.dispose);
      await tester.pumpWidget(
        MzTimeline(
          controller: given,
          child: Builder(
            builder: (context) {
              seen = MzTimeline.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(seen, same(given));
      expect(() => made.addListener(() {}), throwsFlutterError);
    });

    testWidgets('the controller it makes takes its week, and a new week '
        'sets it', (tester) async {
      MzTimelineController? seen;
      Widget app(int weekStart, Set<int>? workingDays) => MzTimeline(
        weekStart: weekStart,
        workingDays: workingDays,
        child: Builder(
          builder: (context) {
            seen = MzTimeline.of(context);
            return const SizedBox();
          },
        ),
      );
      await tester.pumpWidget(app(DateTime.sunday, null));
      final made = seen!;
      expect(made.weekStart, DateTime.sunday);
      expect(made.workingDays, MzTimeScale.mondayToFriday);
      const everyDay = {1, 2, 3, 4, 5, 6, 7};
      await tester.pumpWidget(app(DateTime.monday, everyDay));
      expect(seen, same(made));
      expect(made.weekStart, DateTime.monday);
      expect(made.workingDays, everyDay);
      await tester.pumpWidget(app(DateTime.monday, null));
      expect(made.workingDays, MzTimeScale.mondayToFriday);
    });

    testWidgets('builds what reads it again when the timeline changes', (
      tester,
    ) async {
      var builds = 0;
      final timeline = MzTimelineController();
      addTearDown(timeline.dispose);
      await tester.pumpWidget(
        MzTimeline(
          controller: timeline,
          child: Builder(
            builder: (context) {
              MzTimeline.of(context);
              builds++;
              return const SizedBox();
            },
          ),
        ),
      );
      timeline.zoom = MzTimeZoom.days;
      await tester.pump();
      expect(builds, 2);
    });
  });

  group('in a table', () {
    Future<({MzTimelineController timeline, ScrollController scroll})> pump(
      WidgetTester tester, {
      List<MzTimelineLane> lanes = const [],
      DateTime? initialDate,
      ValueListenable<double>? width,
    }) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026, 3, 10),
        // At the start unless asked (it opens on today by default).
        initialDate: initialDate ?? DateTime(2026),
      );
      addTearDown(timeline.dispose);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final fixed = ValueNotifier<double>(800);
      addTearDown(fixed.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: ValueListenableBuilder(
              valueListenable: width ?? fixed,
              builder: (context, width, child) =>
                  SizedBox(width: width, height: 500, child: child),
              child: MzTimeline(
                controller: timeline,
                child: Builder(
                  builder: (context) => MzTable.builder(
                    controller: timeline,
                    rowCount: _tasks.length,
                    rowKey: (i) => i,
                    horizontalDetails: ScrollableDetails.horizontal(
                      controller: scroll,
                    ),
                    columns: [
                      const MzColumn(
                        id: 'name',
                        title: 'Name',
                        width: MzColumnWidth.fixed(200),
                        pin: MzColumnPin.leading,
                        text: _name,
                      ),
                      MzTimeline.column(
                        controller: MzTimeline.of(context),
                        lanes: lanes,
                        barOf: _barOf,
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

    testWidgets('a new table width tells what reads the part on screen', (
      tester,
    ) async {
      final width = ValueNotifier<double>(800);
      addTearDown(width.dispose);
      final (:timeline, scroll: _) = await pump(tester, width: width);
      var told = 0;
      void count() => told++;
      timeline.scroll.addListener(count);
      addTearDown(() => timeline.scroll.removeListener(count));
      final before = timeline.visibleExtent;
      width.value = 600;
      await tester.pump();
      await tester.pump();
      expect(timeline.visibleExtent, isNot(before));
      expect(told, greaterThan(0));
    });

    testWidgets('lays out as wide as the range and paints', (tester) async {
      final (:timeline, :scroll) = await pump(
        tester,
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
      );
      expect(timeline.hasColumn, isTrue);
      expect(scroll.position.maxScrollExtent, 365 * 28 - 600);
      expect(timeline.visibleExtent, (start: 0.0, end: 600.0));
      // The header grows to the units and the lane, with no setting.
      expect(
        tester.getSize(find.byType(MzTimelineHeader)).height,
        MzTimeline.headerRowExtent * 4,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('opens on initialDate in the first frame', (tester) async {
      final (:timeline, scroll: _) = await pump(
        tester,
        initialDate: DateTime(2026, 6, 15),
      );
      expect(timeline.centerDate, DateTime.utc(2026, 6, 15));
      // A scroll afterwards is the user's.
      await timeline.scrollToDate(DateTime(2026, 9));
      await tester.pump();
      expect(timeline.centerDate, DateTime.utc(2026, 9));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a jump before the rows lay out wins over initialDate', (
      tester,
    ) async {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        initialDate: DateTime(2026, 6, 15),
      );
      addTearDown(timeline.dispose);
      final scroll = ScrollController(initialScrollOffset: 280);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 800,
            child: MzTable.builder(
              controller: timeline,
              rowCount: 3,
              rowKey: (i) => i,
              horizontalDetails: ScrollableDetails.horizontal(
                controller: scroll,
              ),
              columns: [MzTimeline.column(controller: timeline, barOf: _barOf)],
            ),
          ),
        ),
      );
      expect(scroll.offset, 280);
    });

    testWidgets('the header detaches as the table goes', (tester) async {
      final (:timeline, scroll: _) = await pump(tester);
      expect(timeline.hasColumn, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(timeline.hasColumn, isFalse);
    });

    testWidgets('scrolls to dates and keeps the middle date on zoom', (
      tester,
    ) async {
      final (:timeline, :scroll) = await pump(tester);
      await timeline.scrollToToday();
      await tester.pump();
      expect(timeline.centerDate, DateTime.utc(2026, 3, 10));

      timeline.zoom = MzTimeZoom.days;
      await tester.pump();
      expect(timeline.centerDate, DateTime.utc(2026, 3, 10));
      expect(
        scroll.offset,
        closeTo(timeline.xOfDay(timeline.todayDay) + 28 - 300, 1),
      );

      // Near the start there is no room to keep it in the middle.
      await timeline.scrollToDate(DateTime(2026, 7));
      timeline.zoom = MzTimeZoom.quarters;
      await tester.pump();
      expect(timeline.centerDate, DateTime.utc(2026, 7));
    });

    testWidgets('a zoom keeps the middle date in the same frame', (
      tester,
    ) async {
      final (:timeline, :scroll) = await pump(tester);
      await timeline.scrollToDate(DateTime(2026, 6, 15));
      await tester.pump();
      expect(timeline.centerDate, DateTime.utc(2026, 6, 15));
      // Two zooms before a frame: the second starts where the first put
      // the rows.
      timeline
        ..zoomBy(2)
        ..zoomBy(1.5);
      await tester.pump();
      expect(timeline.centerDate, DateTime.utc(2026, 6, 15));
      // Zooming out near the start keeps the rows within the range.
      timeline.zoom = MzTimeZoom.years;
      await tester.pump();
      expect(scroll.offset, lessThanOrEqualTo(scroll.position.maxScrollExtent));
      // A range that starts earlier keeps the dates on screen in place.
      timeline.zoom = MzTimeZoom.weeks;
      await tester.pump();
      final middle = timeline.centerDate;
      timeline.setRange(DateTime(2025), DateTime(2026, 12, 31));
      await tester.pump();
      expect(timeline.centerDate, middle);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a zoom out at the end keeps the scroll in range in the '
        'same frame', (tester) async {
      // As legacy's offset, clamped at once (no spring back over frames).
      final (:timeline, :scroll) = await pump(tester);
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      timeline.zoom = MzTimeZoom.months;
      await tester.pump();
      expect(scroll.offset, scroll.position.maxScrollExtent);
      expect(timeline.visibleExtent!.end, timeline.contentWidth);
    });

    testWidgets('page moves by most of a screen', (tester) async {
      final (:timeline, :scroll) = await pump(tester);
      await timeline.page(1, duration: null);
      await tester.pump();
      expect(scroll.offset, 480);
      await timeline.page(-5, duration: null);
      expect(scroll.offset, 0);
    });

    testWidgets('a controller change repaints the rows only', (tester) async {
      final (:timeline, scroll: _) = await pump(tester);
      timeline.today = DateTime(2026, 2, 2);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('bars are read out with their label and dates', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await pump(tester);
        expect(
          find.semantics.byLabel(RegExp('Task 0, 1 Mar 2026 – 10 Mar 2026')),
          findsOneWidget,
        );
      } finally {
        handle.dispose();
      }
    });
  });

  group('review fixes', () {
    testWidgets('a range change right before dispose does not throw', (
      tester,
    ) async {
      MzTimelineController(start: DateTime(2026, 3), end: DateTime(2026, 4))
        ..setRange(DateTime(2026), DateTime(2026, 4))
        ..dispose();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    test('the timeline column shows dates as its text', () {
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
      );
      addTearDown(timeline.dispose);
      final column = MzTimeline.column(
        controller: timeline,
        barOf: (i) => MzTimelineBar(
          start: DateTime(2026, 3, 1 + i),
          end: DateTime(2026, 3, 3 + i),
        ),
      );
      expect(column.format!(column.value!(0)), '1 Mar 2026 – 3 Mar 2026');
      expect(column.width, MzColumnWidth.fixed(timeline.contentWidth));
    });

    test('a bar must not end before it starts', () {
      expect(
        () => MzTimelineBar(start: DateTime(2026, 2), end: DateTime(2026)),
        throwsAssertionError,
      );
    });

    test("the app's column changes keep it a timeline column", () {
      // The legacy pin, hide and minimize events: the app owns the
      // columns, so a pin change applies and hiding and minimizing are
      // the column's copies.
      final timeline = MzTimelineController();
      addTearDown(timeline.dispose);
      MzColumn column() => MzTimeline.column(
        controller: timeline,
        barOf: (i) => MzTimelineBar(start: DateTime(2026), end: DateTime(2026)),
      );
      final pinned = const MzColumnPinChange({
        MzTimeline.columnId: MzColumnPin.leading,
      }).applyTo([column()]);
      final result = (pinned.single as MzColumn).copyWith(
        hidden: true,
        minimized: true,
      );
      expect(result.id, MzTimeline.columnId);
      expect(result.pin, MzColumnPin.leading);
      expect(result.hidden, isTrue);
      expect(result.minimized, isTrue);
      expect(result.width, column().width);
      expect(result.maintainHeaderState, isTrue);
      expect(result.headerExtent, column().headerExtent);
    });

    testWidgets(
      'updating MzTimeline range/today with a descendant ListenableBuilder '
      'does not throw setState during build',
      (tester) async {
        var end = DateTime(2026, 4);
        var today = DateTime(2026, 2);
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, setState) {
                rebuild = setState;
                return MzTimeline(
                  start: DateTime(2026),
                  end: end,
                  today: today,
                  child: Builder(
                    builder: (context) {
                      final ctrl = MzTimeline.of(context);
                      return ListenableBuilder(
                        listenable: ctrl,
                        builder: (_, _) => Text('${ctrl.endDay}'),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();
        rebuild(() {
          end = DateTime(2026, 6);
          today = DateTime(2026, 3);
        });
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'disposing external MzTimelineController before widget unmount and '
      'far-left lane spans do not throw; inverted lane spans assert',
      (tester) async {
        expect(
          () => MzTimelineSpan(
            start: DateTime(2026, 3, 20),
            end: DateTime(2026, 3, 5),
            label: 'Inverted',
          ),
          throwsAssertionError,
        );
        final ctrl = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 6),
          today: DateTime(2026, 3),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 800,
              height: 300,
              child: MzTimeline(
                controller: ctrl,
                child: MzTable.builder(
                  controller: ctrl,
                  rowCount: 2,
                  rowKey: (i) => i,
                  itemExtent: 40,
                  foregroundBuilder: (_) => MzTimelineLinks(
                    controller: ctrl,
                    rowExtent: 40,
                    links: const [MzTimelineLink(from: 0, to: 1)],
                  ),
                  columns: [
                    MzTimeline.column(
                      controller: ctrl,
                      lanes: [
                        MzTimelineLane(
                          label: 'Milestones',
                          spans: [
                            MzTimelineSpan(
                              start: DateTime(2026, 3, 5),
                              end: DateTime(2026, 3, 20),
                              label: 'Sprint',
                            ),
                            MzTimelineSpan(
                              start: DateTime(2025),
                              end: DateTime(2025),
                              label: 'FarLeft',
                            ),
                          ],
                        ),
                      ],
                      barOf: (i) => MzTimelineBar(
                        start: DateTime(2026, 1, 5 + i),
                        end: DateTime(2026, 1, 10 + i),
                      ),
                      editing: MzTimelineEditing(onChanged: (_) {}),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Dispose controller BEFORE unmounting the table!
        ctrl.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'custom columnId works with owned controller and pinned column asserts',
      (tester) async {
        expect(
          () => MzTimeline.column(
            controller: MzTimelineController()..dispose(),
            pin: MzColumnPin.leading,
            barOf: (_) => null,
          ),
          throwsAssertionError,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 800,
              height: 300,
              child: MzTimeline(
                columnId: 'gantt',
                start: DateTime(2026),
                end: DateTime(2026, 3, 31),
                child: Builder(
                  builder: (context) => MzTable.builder(
                    rowCount: 1,
                    rowKey: (i) => i,
                    columns: [
                      MzTimeline.column(
                        id: 'gantt',
                        controller: MzTimeline.of(context),
                        barOf: (_) => MzTimelineBar(
                          start: DateTime(2026, 1, 5),
                          end: DateTime(2026, 1, 10),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'unrelated nested horizontal ScrollMetricsNotification does not notify '
      'controller.scroll',
      (tester) async {
        final ctrl = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 6),
          today: DateTime(2026, 1, 10),
        );
        addTearDown(ctrl.dispose);
        final nestedWidth = ValueNotifier<double>(100);
        addTearDown(nestedWidth.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 800,
              height: 400,
              child: MzTimeline(
                controller: ctrl,
                child: Column(
                  children: [
                    SizedBox(
                      height: 40,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ValueListenableBuilder<double>(
                          valueListenable: nestedWidth,
                          builder: (_, w, _) => SizedBox(width: w, height: 40),
                        ),
                      ),
                    ),
                    Expanded(
                      child: MzTable.builder(
                        controller: ctrl,
                        rowCount: 1,
                        rowKey: (i) => i,
                        columns: [
                          MzTimeline.column(
                            controller: ctrl,
                            barOf: (_) => MzTimelineBar(
                              start: DateTime(2026, 1, 5),
                              end: DateTime(2026, 1, 10),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        var notifications = 0;
        void onScroll() => notifications++;
        ctrl.scroll.addListener(onScroll);
        addTearDown(() => ctrl.scroll.removeListener(onScroll));

        nestedWidth.value = 1200;
        await tester.pump();
        await tester.pump();
        expect(notifications, 0);
      },
    );

    testWidgets(
      'updating today/weekStart/workingDays on owned MzTimeline notifies '
      'listeners, and ambient localizations drive MzTimeline.column title/format',
      (tester) async {
        late MzTimelineController owned;
        var notified = 0;
        var today = DateTime(2026, 3, 10);
        late MzColumn builtColumn;

        Widget buildApp() => MaterialApp(
          localizationsDelegates: const [_SpanishTimelineDelegate()],
          home: SizedBox(
            width: 600,
            height: 300,
            child: MzTimeline(
              start: DateTime(2026),
              end: DateTime(2026, 6),
              today: today,
              child: Builder(
                builder: (context) {
                  owned = MzTimeline.of(context);
                  builtColumn = MzTimeline.column(
                    controller: owned,
                    barOf: (_) => MzTimelineBar(
                      start: DateTime(2026, 3, 2),
                      end: DateTime(2026, 3, 6),
                    ),
                  );
                  return MzTable.builder(
                    rowCount: 1,
                    rowKey: (i) => i,
                    columns: [builtColumn],
                  );
                },
              ),
            ),
          ),
        );

        await tester.pumpWidget(buildApp());
        await tester.pump();
        expect(builtColumn.title, 'Cronograma');
        owned.addListener(() => notified++);

        today = DateTime(2026, 3, 15);
        await tester.pumpWidget(buildApp());
        await tester.pump();
        expect(notified, greaterThan(0));
      },
    );
  });
}

class _SpanishTimelineLocalizations extends DefaultMzTimelineLocalizations {
  const _SpanishTimelineLocalizations();

  @override
  String get columnTitle => 'Cronograma';

  @override
  String weekLabel(int weekNumber) => 'Semana ${formatCount(weekNumber)}';

  @override
  String get milestoneLabel => 'hito';
}

class _SpanishTimelineDelegate
    extends LocalizationsDelegate<MzTimelineLocalizations> {
  const _SpanishTimelineDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MzTimelineLocalizations> load(Locale locale) async =>
      const _SpanishTimelineLocalizations();

  @override
  bool shouldReload(_SpanishTimelineDelegate old) => false;
}
