// The time axis of a timeline: whole days, the calendar units drawn in the
// header (day, week, month, quarter, year) and the zoom levels that pick
// how many pixels a day takes and which units show.
//
// Dates are whole days counted from 1970-01-01 ([mzDayOf]), so the axis
// has no time zones or daylight-saving gaps: a day is always the same
// width.

import 'package:flutter/foundation.dart';

const Object _unset = Object();

/// Pure integer civil-to-days conversion (Howard Hinnant's algorithm):
/// returns the day count since 1970-01-01 with zero `DateTime` allocations.
int _daysFromCivil(int year, int month, int day) {
  final yr = month <= 2 ? year - 1 : year;
  final era = (yr >= 0 ? yr : yr - 399) ~/ 400;
  final yoe = yr - era * 400;
  final doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) ~/ 5 + day - 1;
  final doe = yoe * 365 + yoe ~/ 4 - yoe ~/ 100 + doy;
  return era * 146097 + doe - 719468;
}

/// Pure integer days-to-civil conversion (Howard Hinnant's algorithm):
/// inverse of [_daysFromCivil], returning `(year, month, day)` with zero
/// allocations.
(int year, int month, int day) _civilFromDays(int z) {
  final shifted = z + 719468;
  final era = (shifted >= 0 ? shifted : shifted - 146096) ~/ 146097;
  final doe = shifted - era * 146097;
  final yoe = (doe - doe ~/ 1460 + doe ~/ 36524 - doe ~/ 146096) ~/ 365;
  final y = yoe + era * 400;
  final doy = doe - (365 * yoe + yoe ~/ 4 - yoe ~/ 100);
  final mp = (5 * doy + 2) ~/ 153;
  final d = doy - (153 * mp + 2) ~/ 5 + 1;
  final m = mp + (mp < 10 ? 3 : -9);
  return (m <= 2 ? y + 1 : y, m, d);
}

/// The day number of [date]'s calendar day (its year, month and day; the
/// time and zone are ignored), counted from 1970-01-01.
int mzDayOf(DateTime date) => _daysFromCivil(date.year, date.month, date.day);

/// The calendar date (a UTC midnight) of [day] ([mzDayOf]'s inverse).
DateTime mzDateOfDay(int day) {
  final (year, month, dom) = _civilFromDays(day);
  return DateTime.utc(year, month, dom);
}

/// The weekday of [day], [DateTime.monday] (1) to [DateTime.sunday] (7).
int mzWeekdayOf(int day) => (day + 3) % 7 + 1;

/// The ISO 8601 week number of [day] (weeks start on Monday; week 1 holds
/// the year's first Thursday).
int mzIsoWeekOf(int day) {
  final thursday = day - mzWeekdayOf(day) + DateTime.thursday;
  final (year, _, _) = _civilFromDays(thursday);
  final first = _daysFromCivil(year, 1, 1);
  return (thursday - first) ~/ 7 + 1;
}

/// A calendar unit of the time axis.
enum MzTimeUnit {
  /// One day.
  day,

  /// Seven days from [MzTimeScale.weekStart].
  week,

  /// A calendar month.
  month,

  /// Three calendar months from January, April, July or October.
  quarter,

  /// Six calendar months from January or July.
  half,

  /// A calendar year.
  year;

  /// The first day of the unit holding [day]; weeks start on [weekStart]
  /// ([DateTime.monday] to [DateTime.sunday]).
  int startOf(int day, {int weekStart = DateTime.monday}) {
    assert(
      weekStart >= DateTime.monday && weekStart <= DateTime.sunday,
      'weekStart must be DateTime.monday to DateTime.sunday, got $weekStart',
    );
    switch (this) {
      case MzTimeUnit.day:
        return day;
      case MzTimeUnit.week:
        return day - (mzWeekdayOf(day) - weekStart) % 7;
      case MzTimeUnit.month:
      case MzTimeUnit.quarter:
      case MzTimeUnit.half:
      case MzTimeUnit.year:
        final (year, m, _) = _civilFromDays(day);
        final month = switch (this) {
          MzTimeUnit.month => m,
          MzTimeUnit.quarter => (m - 1) ~/ 3 * 3 + 1,
          MzTimeUnit.half => m <= 6 ? 1 : 7,
          _ => 1,
        };
        return _daysFromCivil(year, month, 1);
    }
  }

  /// The first day of the unit after the one holding [start].
  int nextStart(int start) {
    switch (this) {
      case MzTimeUnit.day:
        return start + 1;
      case MzTimeUnit.week:
        return start + 7;
      case MzTimeUnit.month:
      case MzTimeUnit.quarter:
      case MzTimeUnit.half:
      case MzTimeUnit.year:
        final (year, m, _) = _civilFromDays(start);
        final (alignedMonth, step) = switch (this) {
          MzTimeUnit.month => (m, 1),
          MzTimeUnit.quarter => ((m - 1) ~/ 3 * 3 + 1, 3),
          MzTimeUnit.half => (m <= 6 ? 1 : 7, 6),
          _ => (1, 12),
        };
        final total = alignedMonth - 1 + step;
        return _daysFromCivil(year + total ~/ 12, total % 12 + 1, 1);
    }
  }

  /// The typical number of days in the unit (for choosing grid lines).
  double get typicalDays => switch (this) {
    MzTimeUnit.day => 1,
    MzTimeUnit.week => 7,
    MzTimeUnit.month => 30.44,
    MzTimeUnit.quarter => 91.31,
    MzTimeUnit.half => 182.62,
    MzTimeUnit.year => 365.25,
  };
}

/// The zoom levels of a timeline, from the closest to the widest view.
enum MzTimeZoom {
  /// Days with their weekday; a month above.
  days,

  /// Day numbers with weekday letters, the week and the month above.
  weeks,

  /// Weeks under their month.
  months,

  /// Months under their quarter.
  quarters,

  /// Quarters under their year.
  years,
}

const List<MzTimeUnit> _kDaysTiers = [MzTimeUnit.month, MzTimeUnit.day];
const List<MzTimeUnit> _kWeeksTiers = [
  MzTimeUnit.month,
  MzTimeUnit.week,
  MzTimeUnit.day,
];
const List<MzTimeUnit> _kMonthsTiers = [MzTimeUnit.month, MzTimeUnit.week];
const List<MzTimeUnit> _kQuartersTiers = [MzTimeUnit.quarter, MzTimeUnit.month];
const List<MzTimeUnit> _kYearsTiers = [MzTimeUnit.year, MzTimeUnit.quarter];

/// How a timeline lays out time: how wide a day is and which units the
/// header shows, top to bottom.
@immutable
class MzTimeScale with Diagnosticable {
  /// Creates a scale, copying [tiers] and [workingDays] into unmodifiable
  /// collections so later caller mutations cannot break immutability.
  MzTimeScale({
    required this.dayExtent,
    required List<MzTimeUnit> tiers,
    this.zoom,
    this.weekStart = DateTime.monday,
    Set<int> workingDays = mondayToFriday,
  }) : assert(dayExtent > 0 && dayExtent < double.infinity, 'dayExtent'),
       assert(tiers.isNotEmpty, 'a scale needs at least one tier'),
       assert(
         weekStart >= DateTime.monday && weekStart <= DateTime.sunday,
         'weekStart must be DateTime.monday to DateTime.sunday',
       ),
       assert(
         workingDays.every((d) => d >= DateTime.monday && d <= DateTime.sunday),
         'workingDays must contain weekdays DateTime.monday..DateTime.sunday',
       ),
       tiers = _freezeTiers(tiers),
       workingDays = identical(workingDays, mondayToFriday)
           ? mondayToFriday
           : Set<int>.unmodifiable(workingDays);

  /// The preset scale of a zoom level. [dayExtent] overrides the level's
  /// day width; [workingDays] defaults to [mondayToFriday].
  factory MzTimeScale.forZoom(
    MzTimeZoom zoom, {
    double? dayExtent,
    int weekStart = DateTime.monday,
    Set<int>? workingDays,
  }) {
    final (width, tiers) = switch (zoom) {
      MzTimeZoom.days => (56.0, _kDaysTiers),
      MzTimeZoom.weeks => (28.0, _kWeeksTiers),
      MzTimeZoom.months => (10.0, _kMonthsTiers),
      MzTimeZoom.quarters => (3.5, _kQuartersTiers),
      MzTimeZoom.years => (1.2, _kYearsTiers),
    };
    return MzTimeScale(
      dayExtent: dayExtent ?? width,
      tiers: tiers,
      zoom: zoom,
      weekStart: weekStart,
      workingDays: workingDays ?? mondayToFriday,
    );
  }

  static List<MzTimeUnit> _freezeTiers(List<MzTimeUnit> tiers) =>
      identical(tiers, _kDaysTiers) ||
          identical(tiers, _kWeeksTiers) ||
          identical(tiers, _kMonthsTiers) ||
          identical(tiers, _kQuartersTiers) ||
          identical(tiers, _kYearsTiers)
      ? tiers
      : List<MzTimeUnit>.unmodifiable(tiers);

  /// The default [workingDays]: Monday to Friday.
  static const Set<int> mondayToFriday = {
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
    DateTime.friday,
  };

  /// Width of one day in logical pixels.
  final double dayExtent;

  /// The header's units, top (widest) to bottom (narrowest).
  final List<MzTimeUnit> tiers;

  /// The zoom level this scale was made for; null for a custom scale.
  final MzTimeZoom? zoom;

  /// The first day of a week, [DateTime.monday] to [DateTime.sunday].
  final int weekStart;

  /// The weekdays that are worked; the others are shaded.
  final Set<int> workingDays;

  /// The unit whose boundaries the rows draw as grid lines: the narrowest
  /// of [tiers] whose units are at least 6 pixels wide, or null when none
  /// is. The widest tier's boundaries are drawn as well, in the major grid
  /// colour.
  MzTimeUnit? get gridUnit {
    for (final unit in tiers.reversed) {
      if (unit.typicalDays * dayExtent >= 6) return unit;
    }
    return null;
  }

  /// Whether single days are wide enough to shade non-working ones.
  bool get shadesDays => dayExtent >= 6;

  /// A copy with the given fields replaced.
  ///
  /// Pass `zoom: null` explicitly to clear [zoom]; omit it to keep the current
  /// value.
  MzTimeScale copyWith({
    double? dayExtent,
    List<MzTimeUnit>? tiers,
    Object? zoom = _unset,
    int? weekStart,
    Set<int>? workingDays,
  }) => MzTimeScale(
    dayExtent: dayExtent ?? this.dayExtent,
    tiers: tiers ?? this.tiers,
    zoom: identical(zoom, _unset) ? this.zoom : zoom as MzTimeZoom?,
    weekStart: weekStart ?? this.weekStart,
    workingDays: workingDays ?? this.workingDays,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTimeScale &&
          other.dayExtent == dayExtent &&
          listEquals(other.tiers, tiers) &&
          other.zoom == zoom &&
          other.weekStart == weekStart &&
          setEquals(other.workingDays, workingDays);

  @override
  int get hashCode => Object.hash(
    dayExtent,
    Object.hashAll(tiers),
    zoom,
    weekStart,
    Object.hashAllUnordered(workingDays),
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('dayExtent', dayExtent, unit: 'px/day'))
      ..add(IterableProperty<MzTimeUnit>('tiers', tiers))
      ..add(EnumProperty<MzTimeZoom>('zoom', zoom, defaultValue: null))
      ..add(IntProperty('weekStart', weekStart, defaultValue: DateTime.monday))
      ..add(IterableProperty<int>('workingDays', workingDays));
  }

  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) =>
      'MzTimeScale(${zoom?.name ?? 'custom'}, $dayExtent px/day, $tiers)';
}
