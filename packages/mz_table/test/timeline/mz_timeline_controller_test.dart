// MzTimelineController: the range in whole months, days to x and back,
// the width at a zoom, zoomBy's nearest level, fitting the open ends of
// the range to the rows when the app asks (fit), and the changes
// listeners hear. Ports the controller group of
// test/legacy/timeline/mz_timeline_test.dart; fit is the explicit form of
// legacy's fitting to the rows as the table built.

import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/timeline.dart';

MzTimelineBar _barOf(int i) {
  final start = DateTime(2026, 3, 1 + i * 3);
  return MzTimelineBar(start: start, end: DateTime(2026, 3, 10 + i * 3));
}

const _rows = 20;

void main() {
  group('MzTimelineController', () {
    MzTimelineController make({MzTimeZoom zoom = MzTimeZoom.weeks}) {
      final c = MzTimelineController(
        start: DateTime(2026, 2, 10),
        end: DateTime(2026, 11, 20),
        zoom: zoom,
        today: DateTime(2026, 6, 15),
      );
      addTearDown(c.dispose);
      return c;
    }

    test('the range grows to whole months', () {
      final c = make();
      expect(mzDateOfDay(c.startDay), DateTime.utc(2026, 2));
      expect(mzDateOfDay(c.endDay), DateTime.utc(2026, 12));
    });

    test('maps days to x and back', () {
      final c = make();
      final day = mzDayOf(DateTime(2026, 3));
      expect(c.xOfDay(day), 28 * 28);
      expect(c.dayAtX(c.xOfDay(day)), day);
      expect(c.dateAtX(c.xOfDay(day) + 5), DateTime.utc(2026, 3));
    });

    test('the width follows the zoom, at least minContentWidth', () {
      final c = make();
      final days = c.endDay - c.startDay;
      expect(c.contentWidth, days * 28);
      c.zoom = MzTimeZoom.years;
      expect(c.dayExtent, 1.2);
      expect(c.contentWidth, c.minContentWidth);
      expect(c.lastAxisDay, greaterThan(c.endDay));
    });

    test('zoomBy keeps the units of the closest level, which zoom says', () {
      final c = make()..zoomBy(0.5);
      expect(c.dayExtent, 14);
      // A zoom picker bound to it keeps its selection.
      expect(c.zoom, MzTimeZoom.months);
      expect(c.scale.tiers, MzTimeScale.forZoom(MzTimeZoom.months).tiers);
      // Picking that level snaps to its own day width.
      c.zoom = MzTimeZoom.months;
      expect(c.dayExtent, 10);
    });

    test('fit reads the rows only when called, and fits open ends', () {
      final c = MzTimelineController(today: DateTime(2026, 6, 15));
      addTearDown(c.dispose);
      // Before a fit: a month around today.
      expect(mzDateOfDay(c.startDay), DateTime.utc(2026, 5));
      var reads = 0;
      c.fit(_rows, (i) {
        reads++;
        return _barOf(i);
      });
      expect(reads, _rows);
      // A month before the first bar's month, a month after the last's.
      expect(mzDateOfDay(c.startDay), DateTime.utc(2026, 2));
      expect(mzDateOfDay(c.endDay), DateTime.utc(2026, 8));
      // A given range does not move.
      c
        ..setRange(DateTime(2025), DateTime(2025, 3))
        ..fit(
          1,
          (_) => MzTimelineBar(start: DateTime(2030), end: DateTime(2030)),
        );
      expect(mzDateOfDay(c.startDay), DateTime.utc(2025));
    });

    test('a change tells the listeners; settings set from code', () {
      final c = make();
      var told = 0;
      c
        ..addListener(() => told++)
        ..today = DateTime(2026, 7)
        ..zoom = MzTimeZoom.days
        ..setRange(DateTime(2026), DateTime(2026, 2));
      expect(told, 3);
      c.setWeek(weekStart: DateTime.sunday, workingDays: const {1, 2, 3});
      expect(c.weekStart, DateTime.sunday);
      expect(c.workingDays, {1, 2, 3});
      expect(told, 4);
    });

    test('double dispose and post-dispose calls do not throw', () {
      final c = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 3),
      );
      void noop() {}
      c
        ..dispose()
        ..dispose()
        ..removeListener(noop)
        ..setRange(DateTime(2025), DateTime(2027))
        ..zoomBy(1.5);
      expect(() => c.addListener(noop), throwsFlutterError);
    });

    test('rejects non-finite numeric parameters across controller, scale, '
        'theme, and wheel zoom', () {
      expect(
        () => MzTimelineController(minContentWidth: double.infinity),
        throwsAssertionError,
      );
      expect(
        () => MzTimelineController(minDayExtent: double.nan),
        throwsAssertionError,
      );
      expect(
        () => MzTimelineController(maxDayExtent: double.infinity),
        throwsAssertionError,
      );
      final c = make();
      expect(() => c.minContentWidth = double.infinity, throwsAssertionError);
      expect(
        () => c.setDayExtentBounds(1, double.infinity),
        throwsAssertionError,
      );
      expect(() => c.zoomBy(double.infinity), throwsAssertionError);
      expect(() => c.zoomBy(double.nan), throwsAssertionError);
      expect(
        () => MzTimeScale(
          dayExtent: double.infinity,
          tiers: const [MzTimeUnit.day],
        ),
        throwsAssertionError,
      );
      expect(
        () => MzTimelineThemeData(barHeight: double.infinity),
        throwsAssertionError,
      );
      expect(
        () => MzTimelineThemeData(barRadius: double.infinity),
        throwsAssertionError,
      );
      expect(
        () => MzTimelineThemeData(linkWidth: double.infinity),
        throwsAssertionError,
      );
    });

    test('same calendar day with earlier time-of-day is accepted; extreme '
        'ranges (100 years, leap day, DST) and inverted span fit safely', () {
      final sameDay = MzTimelineController(
        start: DateTime(2026, 3, 10, 18),
        end: DateTime(2026, 3, 10, 9),
      );
      addTearDown(sameDay.dispose);
      sameDay.setRange(DateTime(2026, 3, 10, 23), DateTime(2026, 3, 10, 1));
      expect(
        () => sameDay.setRange(DateTime(2026, 3, 11), DateTime(2026, 3, 10)),
        throwsAssertionError,
      );

      // 100-year range spanning leap days and DST transitions.
      final century = MzTimelineController(
        start: DateTime(1970),
        end: DateTime(2070, 12, 31),
        zoom: MzTimeZoom.years,
      );
      addTearDown(century.dispose);
      expect(century.contentWidth.isFinite, isTrue);
      expect(mzDayOf(DateTime(2024, 3)) - mzDayOf(DateTime(2024, 2, 28)), 2);
      // DST spring-forward and fall-back days remain 1 calendar day each.
      expect(mzDayOf(DateTime(2026, 3, 9)) - mzDayOf(DateTime(2026, 3, 8)), 1);
      expect(mzDayOf(DateTime(2026, 11, 2)) - mzDayOf(DateTime(2026, 11)), 1);

      // Inverted span dates assert; valid lane spans fit open range ends.
      expect(
        () => MzTimelineSpan(
          start: DateTime(2026, 8, 20),
          end: DateTime(2026, 2, 5),
          label: 'Flipped',
        ),
        throwsAssertionError,
      );
      final fitted = MzTimelineController(today: DateTime(2026, 6, 15));
      addTearDown(fitted.dispose);
      fitted.fit(
        0,
        (_) => null,
        lanes: [
          MzTimelineLane(
            label: 'Sprints',
            spans: [
              MzTimelineSpan(
                start: DateTime(2026, 2, 5),
                end: DateTime(2026, 8, 20),
                label: 'Span',
              ),
            ],
          ),
        ],
      );
      expect(fitted.startDay, lessThan(fitted.endDay));
      expect(mzDateOfDay(fitted.startDay), DateTime.utc(2026));
      expect(mzDateOfDay(fitted.endDay), DateTime.utc(2026, 10));

      // setScale rejects NaN, Infinity, and out-of-range anchor values.
      final scaleCtrl = MzTimelineController(today: DateTime(2026, 6, 15));
      addTearDown(scaleCtrl.dispose);
      final nextScale = MzTimeScale.forZoom(MzTimeZoom.days);
      for (final bad in [double.nan, double.infinity, -0.1, 1.1]) {
        expect(
          () => scaleCtrl.setScale(nextScale, anchor: bad),
          throwsAssertionError,
        );
      }
    });

    test('setDayExtentBounds clamps current scale & notifies; setScale/zoom '
        'clamp to bounds; setRange deduplicates by calendar day', () {
      final c = make();
      var calls = 0;
      c
        ..addListener(() => calls++)
        // Tightening bounds clamps current dayExtent (28) into [10, 20].
        ..setDayExtentBounds(10, 20);
      expect(c.dayExtent, 20);
      expect(calls, 1);

      // setScale and zoom= clamp to [minDayExtent, maxDayExtent].
      c.zoom = MzTimeZoom.days; // preset 56 -> clamped to 20
      expect(c.dayExtent, 20);
      c.setScale(MzTimeScale.forZoom(MzTimeZoom.years)); // 1.2 -> clamped to 10
      expect(c.dayExtent, 10);

      // Same calendar day with different time-of-day does not notify.
      final before = calls;
      c.setRange(DateTime(2026, 2, 10, 15, 30), DateTime(2026, 11, 20, 9, 45));
      expect(calls, before);

      // Negative duration asserts on scrollToDay and page.
      expect(
        () => c.scrollToDay(0, duration: const Duration(milliseconds: -1)),
        throwsAssertionError,
      );
      expect(
        () => c.page(1, duration: const Duration(milliseconds: -1)),
        throwsAssertionError,
      );
    });

    testWidgets('binds to an external MzTableController and respects '
        'disableAnimations', (tester) async {
      final tableController = MzTableController();
      addTearDown(tableController.dispose);
      final timeline = MzTimelineController(
        start: DateTime(2026),
        end: DateTime(2026, 12, 31),
        today: DateTime(2026, 1, 10),
        initialDate: DateTime(2026, 1, 10),
        tableController: tableController,
      );
      addTearDown(timeline.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: SizedBox(
              width: 600,
              height: 300,
              child: MzTimeline(
                controller: timeline,
                child: MzTable.builder(
                  controller: tableController,
                  rowCount: 2,
                  rowKey: (i) => i,
                  columns: [
                    MzTimeline.column(
                      controller: timeline,
                      barOf: (i) => MzTimelineBar(
                        start: DateTime(2026, 1, 5 + i),
                        end: DateTime(2026, 1, 10 + i),
                        label: 'Task $i',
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
      expect(timeline.hasColumn, isTrue);

      // With disableAnimations: true, scrollToDate jumps immediately (no
      // lingering animation frames).
      await timeline.scrollToDate(
        DateTime(2026, 6, 15),
        duration: const Duration(milliseconds: 400),
      );
      await tester.pump();
      expect(timeline.centerDate, DateTime.utc(2026, 6, 15));
    });

    testWidgets(
      'bound external MzTableController automatically clears dangling '
      'linkFrom when source row is deleted, and scroll listeners hear '
      'attach/openAttached',
      (tester) async {
        final tableController = MzTableController();
        addTearDown(tableController.dispose);
        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 12, 31),
          today: DateTime(2026, 1, 10),
          initialDate: DateTime(2026, 6, 15),
          tableController: tableController,
        );
        addTearDown(timeline.dispose);
        var scrollNotifications = 0;
        timeline.scroll.addListener(() => scrollNotifications++);

        var rows = ['a', 'b', 'c'];
        Widget buildTable() => MaterialApp(
          home: SizedBox(
            width: 600,
            height: 300,
            child: MzTimeline(
              controller: timeline,
              child: MzTable.builder(
                controller: tableController,
                rowCount: rows.length,
                rowKey: (i) => rows[i],
                columns: [
                  MzTimeline.column(
                    controller: timeline,
                    barOf: (i) => MzTimelineBar(
                      start: DateTime(2026, 6, 10 + i),
                      end: DateTime(2026, 6, 15 + i),
                      label: rows[i],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        await tester.pumpWidget(buildTable());
        await tester.pump();
        expect(scrollNotifications, greaterThan(0));
        expect(timeline.centerDate, DateTime.utc(2026, 6, 15));

        // Start a keyboard link on row 'b', then delete row 'b'.
        timeline.linkFrom.value = (
          cell: const MzTableVicinity(
            row: 1,
            column: MzTimeline.columnId,
            rowKey: 'b',
          ),
          label: 'b',
        );
        rows = ['a', 'c'];
        await tester.pumpWidget(buildTable());
        await tester.pump();
        expect(timeline.linkFrom.value, isNull);
      },
    );

    testWidgets(
      'attaching one MzTimelineController to two tables trips collision assert',
      (tester) async {
        final timeline = MzTimelineController(
          start: DateTime(2026),
          end: DateTime(2026, 6),
          today: DateTime(2026, 1, 10),
        );
        addTearDown(timeline.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Column(
              children: [
                Expanded(
                  child: MzTable.builder(
                    controller: timeline,
                    rowCount: 1,
                    rowKey: (i) => i,
                    columns: [
                      MzTimeline.column(
                        controller: timeline,
                        barOf: (_) => null,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: MzTable.builder(
                    controller: timeline,
                    rowCount: 1,
                    rowKey: (i) => i,
                    columns: [
                      MzTimeline.column(
                        controller: timeline,
                        barOf: (_) => null,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
        final error = tester.takeException();
        expect(error, isA<AssertionError>());
      },
      experimentalLeakTesting: LeakTesting.settings.withIgnoredAll(),
    );
  });
}
