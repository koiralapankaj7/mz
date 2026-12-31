// The 1:1 port of test/legacy/timeline/mz_time_scale_test.dart (the values are the same
// in the new tree, lib/src/timeline/).

// The time axis counts whole days from 1970-01-01; calendar units find
// their starts and the next ones; a scale picks its grid unit from the day
// width, and the zoom presets fix the width and the header tiers.

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/timeline.dart';

int _day(int year, int month, int day) =>
    mzDayOf(DateTime.utc(year, month, day));

void main() {
  test('days count from 1970-01-01, ignoring the time and zone', () {
    expect(mzDayOf(DateTime.utc(1970)), 0);
    expect(mzDayOf(DateTime(2024, 3, 1, 23, 59)), _day(2024, 3, 1));
    expect(mzDayOf(DateTime.utc(1969, 12, 31)), -1);
    expect(mzDateOfDay(_day(2024, 2, 29)), DateTime.utc(2024, 2, 29));
    // 1970-01-01 was a Thursday.
    expect(mzWeekdayOf(0), DateTime.thursday);
    expect(mzWeekdayOf(_day(2024, 6, 2)), DateTime.sunday);
    expect(mzWeekdayOf(-1), DateTime.wednesday);
  });

  test('ISO weeks start on Monday, week 1 holding the first Thursday', () {
    expect(mzIsoWeekOf(_day(2021, 1, 3)), 53);
    expect(mzIsoWeekOf(_day(2021, 1, 4)), 1);
    expect(mzIsoWeekOf(_day(2024, 12, 30)), 1);
    expect(mzIsoWeekOf(_day(2024, 6, 12)), 24);
  });

  test('each unit finds its start and the next one', () {
    final day = _day(2024, 8, 14); // a Wednesday
    expect(MzTimeUnit.day.startOf(day), day);
    expect(MzTimeUnit.day.nextStart(day), day + 1);
    expect(MzTimeUnit.week.startOf(day), _day(2024, 8, 12));
    expect(
      MzTimeUnit.week.startOf(day, weekStart: DateTime.sunday),
      _day(2024, 8, 11),
    );
    expect(MzTimeUnit.week.nextStart(_day(2024, 8, 12)), _day(2024, 8, 19));
    expect(MzTimeUnit.month.startOf(day), _day(2024, 8, 1));
    expect(MzTimeUnit.month.nextStart(_day(2024, 12, 1)), _day(2025, 1, 1));
    expect(MzTimeUnit.quarter.startOf(day), _day(2024, 7, 1));
    expect(MzTimeUnit.quarter.nextStart(_day(2024, 7, 1)), _day(2024, 10, 1));
    expect(MzTimeUnit.half.startOf(day), _day(2024, 7, 1));
    expect(MzTimeUnit.half.startOf(_day(2024, 6, 30)), _day(2024, 1, 1));
    expect(MzTimeUnit.half.nextStart(_day(2024, 7, 1)), _day(2025, 1, 1));
    expect(MzTimeUnit.year.startOf(day), _day(2024, 1, 1));
    expect(MzTimeUnit.year.nextStart(_day(2024, 1, 1)), _day(2025, 1, 1));
  });

  test('the zoom presets fix the day width and the tiers', () {
    final weeks = MzTimeScale.forZoom(MzTimeZoom.weeks);
    expect(weeks.dayExtent, 28);
    expect(weeks.tiers, [MzTimeUnit.month, MzTimeUnit.week, MzTimeUnit.day]);
    expect(weeks.zoom, MzTimeZoom.weeks);
    expect(weeks.weekStart, DateTime.monday);
    expect(weeks.workingDays, MzTimeScale.mondayToFriday);
    final years = MzTimeScale.forZoom(
      MzTimeZoom.years,
      dayExtent: 2,
      weekStart: DateTime.sunday,
      workingDays: const {DateTime.saturday},
    );
    expect(years.dayExtent, 2);
    expect(years.tiers, [MzTimeUnit.year, MzTimeUnit.quarter]);
    expect(years.weekStart, DateTime.sunday);
    expect(years.workingDays, {DateTime.saturday});
  });

  test('the grid unit is the narrowest tier at least 6 pixels wide', () {
    expect(MzTimeScale.forZoom(MzTimeZoom.days).gridUnit, MzTimeUnit.day);
    // Days of 3.5 pixels: the months are the grid.
    expect(MzTimeScale.forZoom(MzTimeZoom.quarters).gridUnit, MzTimeUnit.month);
    final tiny = MzTimeScale(dayExtent: 0.01, tiers: const [MzTimeUnit.week]);
    expect(tiny.gridUnit, isNull);
    expect(MzTimeScale.forZoom(MzTimeZoom.months).shadesDays, isTrue);
    expect(MzTimeScale.forZoom(MzTimeZoom.quarters).shadesDays, isFalse);
  });

  test('a scale is equal by value and copies with any field', () {
    final scale = MzTimeScale.forZoom(MzTimeZoom.months);
    expect(MzTimeScale.forZoom(MzTimeZoom.months), scale);
    expect(MzTimeScale.forZoom(MzTimeZoom.months).hashCode, scale.hashCode);
    expect(scale.copyWith(), scale);
    expect(scale.copyWith(dayExtent: 12).dayExtent, 12);
    expect(scale.copyWith(dayExtent: 12), isNot(scale));
    expect(scale.copyWith(tiers: const [MzTimeUnit.month]), isNot(scale));
    expect(scale.copyWith(zoom: MzTimeZoom.days), isNot(scale));
    expect(scale.copyWith(weekStart: DateTime.sunday), isNot(scale));
    expect(scale.copyWith(workingDays: const {1}), isNot(scale));
    // Working days compare as a set.
    expect(scale.copyWith(workingDays: const {5, 4, 3, 2, 1}), scale);
    expect(
      scale.toString(),
      'MzTimeScale(months, 10.0 px/day, '
      '[MzTimeUnit.month, MzTimeUnit.week])',
    );
  });

  test('a scale asserts its day width, tiers and week start', () {
    expect(
      () => MzTimeScale(dayExtent: 0, tiers: const [MzTimeUnit.day]),
      throwsAssertionError,
    );
    expect(
      () => MzTimeScale(dayExtent: 1, tiers: const []),
      throwsAssertionError,
    );
    expect(
      () => MzTimeScale(
        dayExtent: 1,
        tiers: const [MzTimeUnit.day],
        weekStart: 0,
      ),
      throwsAssertionError,
    );
    expect(
      () => MzTimeScale(
        dayExtent: 1,
        tiers: const [MzTimeUnit.day],
        workingDays: const {0, 8},
      ),
      throwsAssertionError,
    );
    expect(
      () => MzTimeUnit.week.startOf(0, weekStart: 8),
      throwsAssertionError,
    );
  });

  test(
    'civil-date arithmetic matches DateTime.utc across centuries and leaps',
    () {
      for (final date in [
        DateTime.utc(1899, 12, 31),
        DateTime.utc(1900, 2, 28),
        DateTime.utc(1900, 3),
        DateTime.utc(1969, 12, 31),
        DateTime.utc(1970),
        DateTime.utc(2000, 2, 29),
        DateTime.utc(2000, 3),
        DateTime.utc(2024, 2, 29),
        DateTime.utc(2099, 12, 31),
        DateTime.utc(2100, 3),
      ]) {
        final expected =
            date.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
        expect(mzDayOf(date), expected, reason: '$date');
        expect(mzDateOfDay(expected), date, reason: '$date');
      }
      // nextStart handles unaligned inputs cleanly.
      expect(MzTimeUnit.month.nextStart(_day(2024, 2, 15)), _day(2024, 3, 1));
      expect(MzTimeUnit.quarter.nextStart(_day(2024, 5, 20)), _day(2024, 7, 1));
      expect(MzTimeUnit.half.nextStart(_day(2024, 9, 10)), _day(2025, 1, 1));
      expect(MzTimeUnit.year.nextStart(_day(2024, 6, 15)), _day(2025, 1, 1));
    },
  );

  test('scale collections are immutable and copyWith clears nullable zoom', () {
    final tiers = [MzTimeUnit.month, MzTimeUnit.day];
    final working = {DateTime.monday, DateTime.tuesday};
    final scale = MzTimeScale(
      dayExtent: 20,
      tiers: tiers,
      zoom: MzTimeZoom.days,
      workingDays: working,
    );
    tiers.add(MzTimeUnit.year);
    working.add(DateTime.sunday);
    expect(scale.tiers, [MzTimeUnit.month, MzTimeUnit.day]);
    expect(scale.workingDays, {DateTime.monday, DateTime.tuesday});
    expect(() => scale.tiers.add(MzTimeUnit.week), throwsUnsupportedError);
    expect(() => scale.workingDays.add(3), throwsUnsupportedError);
    expect(scale.copyWith(zoom: null).zoom, isNull);
  });
}
