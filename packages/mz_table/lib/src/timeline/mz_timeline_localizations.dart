// The words a timeline shows and reads out: month and weekday names, the
// header's unit labels, dates on hover cards and in semantics, and the
// toolbar words. English by default; apps add a delegate for other
// locales.

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/timeline/mz_time_scale.dart';
import 'package:mz_table/src/timeline/mz_timeline_links.dart'
    show MzTimelineLinkType;

/// Strings of the timeline column, its header and its hover cards.
///
/// Look them up with [MzTimelineLocalizations.of]; without a delegate in
/// scope the English [DefaultMzTimelineLocalizations] are used. Provide
/// translations by adding a [LocalizationsDelegate] of a subclass to the
/// app's `localizationsDelegates`, or pass an instance to the timeline's
/// widgets (`labels`). Extend [DefaultMzTimelineLocalizations] rather than
/// implementing this class: strings added in later versions then fall
/// back to English instead of breaking the build.
///
/// See also:
///
///  * `MzTableLocalizations`, the same pattern for the table's own words.
abstract class MzTimelineLocalizations {
  /// Const constructor for subclasses.
  const MzTimelineLocalizations();

  /// Loads the English strings for `en` locales. Optional: [of] falls
  /// back to them without a delegate.
  static const LocalizationsDelegate<MzTimelineLocalizations> delegate =
      _MzTimelineLocalizationsDelegate();

  /// The strings in scope, or the English defaults.
  static MzTimelineLocalizations of(BuildContext context) =>
      Localizations.of<MzTimelineLocalizations>(
        context,
        MzTimelineLocalizations,
      ) ??
      const DefaultMzTimelineLocalizations();

  /// The full name of [month] (1 to 12).
  String monthName(int month);

  /// The short name of [month] (1 to 12).
  String monthShort(int month);

  /// The short name of [weekday] ([DateTime.monday] to [DateTime.sunday]).
  String weekdayShort(int weekday);

  /// Full label for an ISO week number in wide week headers (e.g. "Week 32").
  String weekLabel(int weekNumber);

  /// Compact label for an ISO week number in narrow week headers (e.g. "W32").
  String weekShortLabel(int weekNumber);

  /// Header label for calendar [quarter] (1 to 4), with optional [year].
  String quarterLabel(int quarter, int? year);

  /// Header label for calendar [half] (1 or 2) of [year].
  String halfYearLabel(int half, int year);

  /// Word describing a milestone bar in [barSemantics].
  String get milestoneLabel;

  /// The header label of the [unit] starting on day [start] ([mzDayOf]),
  /// given its [width] in pixels (shorter forms when narrow).
  String unitLabel(MzTimeUnit unit, int start, double width);

  /// The second line under a day's number, when the scale shows days.
  String daySubLabel(int day);

  /// The combined weekday and day-of-month label shown in wide day headers.
  String dayHeaderLabel(int day);

  /// A date as shown on hover cards and read out by screen readers.
  String date(DateTime date);

  /// A span of dates from [start] to [end], both included.
  String dateRange(DateTime start, DateTime end);

  /// A length of [count] days.
  String days(int count);

  /// The hover card's line under a bar's label: [dates] (a [dateRange],
  /// or one [date] for a milestone) and, for bars, the [days] they span.
  String barSummary(String dates, String? days);

  /// What screen readers hear for a row's bar: its [label] (null when it
  /// has none), its [dates] ([dateRange] or [date]) and whether it is a
  /// [milestone].
  String barSemantics(String? label, String dates, {required bool milestone});

  /// Full screen-reader description for a bar including optional progress,
  /// baseline dates, estimated (striped) styling, and offscreen direction.
  String barDetailsSemantics(
    String? label,
    String dates, {
    required bool milestone,
    int? progressPercent,
    String? baselineDates,
    bool striped = false,
    bool? offscreenForward,
  });

  /// What screen readers hear for a timeline cell that has no bar.
  String get emptyCell;

  /// What screen readers hear for a bar's completion percentage (0 to 100).
  String progressLabel(int percent);

  /// What screen readers hear for a bar's planned baseline [dates].
  String baselineLabel(String dates);

  /// What screen readers hear for a striped (estimated) bar.
  String get estimatedBar;

  /// What screen readers hear when a row's bar is scrolled offscreen.
  String offscreenBar({required bool forward});

  /// Label for the offscreen arrow button that scrolls to a row's bar.
  String scrollToBarDirection({required bool forward});

  /// Summary label for the timeline column header.
  String headerSemantics({
    required String title,
    required String zoom,
    String? visibleRange,
    String? todayDate,
  });

  /// Label for a header lane container.
  String laneSemantics(String label);

  /// Label for a header lane span or single-day marker.
  String spanSemantics(String label, String dates, {required bool singleDay});

  /// Readable name of a dependency [type].
  String linkTypeName(MzTimelineLinkType type);

  /// Container label for the dependency lines overlay.
  String get linksOverlayLabel;

  /// Status label for a critical-path dependency.
  String get criticalLink;

  /// Status label for a conflicting dependency.
  String get conflictLink;

  /// Full screen-reader label for a dependency line from [from] to [to].
  String linkSemantics({
    required String from,
    required String to,
    required MzTimelineLinkType type,
    bool critical = false,
    bool conflict = false,
  });

  /// The timeline column's default title.
  String get columnTitle;

  /// The "Today" button.
  String get today;

  /// The name of [zoom] in the zoom switcher.
  String zoomName(MzTimeZoom zoom);

  /// Semantics action: zoom the timeline in.
  String get zoomIn;

  /// Semantics action: zoom the timeline out.
  String get zoomOut;

  /// Semantics action: reset timeline zoom to default.
  String get resetZoom;

  /// Semantics action: scroll the timeline to today.
  String get jumpToToday;

  /// Semantics action of an editable bar: move it a day earlier.
  String get moveBarEarlier;

  /// Semantics action of an editable bar: move it a day later.
  String get moveBarLater;

  /// Semantics action of an editable bar: its end a day later.
  String get extendBar;

  /// Semantics action of an editable bar: its end a day earlier.
  String get shortenBar;

  /// Semantics action of an editable bar: its start a day earlier.
  String get startBarEarlier;

  /// Semantics action of an editable bar: its start a day later.
  String get startBarLater;

  /// Semantics action of a bar: scroll the timeline to it.
  String get showBar;

  /// Semantics action of a row without a bar: draw one.
  String get addBar;

  /// Semantics action of a bar: start a dependency from it, to finish on
  /// another bar ([linkFrom]).
  String get startLink;

  /// Semantics action of a bar while a dependency started on the bar
  /// labelled [label]: finish it here.
  String linkFrom(String? label);

  /// Semantics action of the bar a dependency started from: drop it.
  String get cancelLink;

  /// Screen-reader announcement after moving a bar to [dates].
  String barMovedAnnouncement(String? label, String dates);

  /// Screen-reader announcement after resizing a bar to [dates].
  String barResizedAnnouncement(String? label, String dates);

  /// Screen-reader announcement after creating a bar spanning [dates].
  String barCreatedAnnouncement(String dates);

  /// Screen-reader announcement when a resize hits the minimum bar length.
  String get barMinimumLengthAnnouncement;

  /// Screen-reader announcement when an edit or drag is cancelled.
  String get editCancelledAnnouncement;

  /// Screen-reader announcement when starting a keyboard dependency link.
  String linkStartedAnnouncement(String? label);

  /// Screen-reader announcement after creating a dependency from [from] to
  /// [to].
  String linkCreatedAnnouncement(String? from, String? to);

  /// Screen-reader announcement when a keyboard dependency link is cancelled.
  String get linkCancelledAnnouncement;

  /// Screen-reader announcement after changing the zoom level to [zoom].
  String zoomChangedAnnouncement(String zoom);

  /// Screen-reader announcement after jumping the viewport to [date].
  String scrolledToDateAnnouncement(String date);

  /// A whole number (a day of the month, a week, a year, a count of
  /// days): every default string that says a number writes it with this,
  /// so overriding it alone localizes the digits.
  String formatCount(int count) => '$count';
}

/// The English [MzTimelineLocalizations]; extend it to change single
/// strings.
class DefaultMzTimelineLocalizations extends MzTimelineLocalizations {
  /// Creates the English strings.
  const DefaultMzTimelineLocalizations();

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  static const _weekdays = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];

  @override
  String monthName(int month) {
    assert(month >= 1 && month <= 12, 'month must be 1..12, got $month');
    return _months[month - 1];
  }

  @override
  String monthShort(int month) {
    assert(month >= 1 && month <= 12, 'month must be 1..12, got $month');
    final full = monthName(month);
    return full.isEmpty ? '' : full.characters.take(3).string;
  }

  @override
  String weekdayShort(int weekday) {
    assert(
      weekday >= DateTime.monday && weekday <= DateTime.sunday,
      'weekday must be 1..7, got $weekday',
    );
    return _weekdays[weekday - 1];
  }

  @override
  String weekLabel(int weekNumber) => 'Week ${formatCount(weekNumber)}';

  @override
  String weekShortLabel(int weekNumber) => 'W${formatCount(weekNumber)}';

  @override
  String quarterLabel(int quarter, int? year) => year == null
      ? 'Q${formatCount(quarter)}'
      : 'Q${formatCount(quarter)} ${formatCount(year)}';

  @override
  String halfYearLabel(int half, int year) =>
      'H${formatCount(half)} ${formatCount(year)}';

  @override
  String get milestoneLabel => 'milestone';

  @override
  String unitLabel(MzTimeUnit unit, int start, double width) {
    final date = mzDateOfDay(start);
    switch (unit) {
      case MzTimeUnit.day:
        return formatCount(date.day);
      case MzTimeUnit.week:
        // The ISO week of the middle day holds most of the week's days,
        // whichever day weeks start on (a week from Sunday would
        // otherwise take the number of the week before).
        final number = mzIsoWeekOf(start + 3);
        return width >= 64
            ? weekLabel(number)
            : width >= 28
            ? weekShortLabel(number)
            : formatCount(date.day);
      case MzTimeUnit.month:
        final full = monthName(date.month);
        return width >= 120
            ? '${full.toUpperCase()} ${formatCount(date.year)}'
            : width >= 48
            ? monthShort(date.month)
            : full.isEmpty
            ? ''
            : full.characters.take(1).string;
      case MzTimeUnit.quarter:
        final q = (date.month - 1) ~/ 3 + 1;
        return quarterLabel(q, width >= 80 ? date.year : null);
      case MzTimeUnit.half:
        return halfYearLabel(date.month <= 6 ? 1 : 2, date.year);
      case MzTimeUnit.year:
        return formatCount(date.year);
    }
  }

  @override
  String daySubLabel(int day) => weekdayShort(mzWeekdayOf(day));

  @override
  String dayHeaderLabel(int day) =>
      '${daySubLabel(day)} ${formatCount(mzDateOfDay(day).day)}';

  @override
  String date(DateTime date) =>
      '${formatCount(date.day)} ${monthShort(date.month)} '
      '${formatCount(date.year)}';

  @override
  String dateRange(DateTime start, DateTime end) =>
      '${date(start)} – ${date(end)}';

  @override
  String days(int count) =>
      '${formatCount(count)} ${count == 1 ? 'day' : 'days'}';

  @override
  String barSummary(String dates, String? days) =>
      days == null ? dates : '$dates · $days';

  @override
  String barSemantics(String? label, String dates, {required bool milestone}) =>
      [
        if (label != null && label.isNotEmpty) label,
        if (milestone) milestoneLabel,
        dates,
      ].join(', ');

  @override
  String barDetailsSemantics(
    String? label,
    String dates, {
    required bool milestone,
    int? progressPercent,
    String? baselineDates,
    bool striped = false,
    bool? offscreenForward,
  }) => [
    barSemantics(label, dates, milestone: milestone),
    if (progressPercent != null) progressLabel(progressPercent),
    if (baselineDates != null) baselineLabel(baselineDates),
    if (striped) estimatedBar,
    if (offscreenForward != null) offscreenBar(forward: offscreenForward),
  ].join(', ');

  @override
  String get emptyCell => 'No bar';

  @override
  String progressLabel(int percent) => '${formatCount(percent)}% complete';

  @override
  String baselineLabel(String dates) => 'baseline $dates';

  @override
  String get estimatedBar => 'estimated';

  @override
  String offscreenBar({required bool forward}) =>
      forward ? 'Bar is later off screen' : 'Bar is earlier off screen';

  @override
  String scrollToBarDirection({required bool forward}) =>
      forward ? 'Scroll forward to bar' : 'Scroll back to bar';

  @override
  String headerSemantics({
    required String title,
    required String zoom,
    String? visibleRange,
    String? todayDate,
  }) => [
    if (title.isNotEmpty) title,
    if (zoom.isNotEmpty) zoom,
    if (visibleRange != null && visibleRange.isNotEmpty) visibleRange,
    if (todayDate != null && todayDate.isNotEmpty) '$today: $todayDate',
  ].join(', ');

  @override
  String laneSemantics(String label) => label;

  @override
  String spanSemantics(String label, String dates, {required bool singleDay}) =>
      [if (label.isNotEmpty) label, dates].join(', ');

  @override
  String linkTypeName(MzTimelineLinkType type) => switch (type) {
    MzTimelineLinkType.finishToStart => 'finish to start',
    MzTimelineLinkType.startToStart => 'start to start',
    MzTimelineLinkType.finishToFinish => 'finish to finish',
    MzTimelineLinkType.startToFinish => 'start to finish',
  };

  @override
  String get linksOverlayLabel => 'Dependencies';

  @override
  String get criticalLink => 'critical path';

  @override
  String get conflictLink => 'conflict';

  @override
  String linkSemantics({
    required String from,
    required String to,
    required MzTimelineLinkType type,
    bool critical = false,
    bool conflict = false,
  }) => [
    'Dependency from $from to $to',
    linkTypeName(type),
    if (critical) criticalLink,
    if (conflict) conflictLink,
  ].join(', ');

  @override
  String get columnTitle => 'Timeline';

  @override
  String get zoomIn => 'Zoom in';

  @override
  String get zoomOut => 'Zoom out';

  @override
  String get resetZoom => 'Reset zoom';

  @override
  String get jumpToToday => 'Jump to today';

  @override
  String get moveBarEarlier => 'Move a day earlier';

  @override
  String get moveBarLater => 'Move a day later';

  @override
  String get extendBar => 'Extend by a day';

  @override
  String get shortenBar => 'Shorten by a day';

  @override
  String get startBarEarlier => 'Start a day earlier';

  @override
  String get startBarLater => 'Start a day later';

  @override
  String get showBar => 'Scroll to bar';

  @override
  String get addBar => 'Add bar';

  @override
  String get startLink => 'Start dependency';

  @override
  String linkFrom(String? label) =>
      label == null || label.isEmpty ? 'Add dependency' : 'Depend on $label';

  @override
  String get cancelLink => 'Cancel dependency';

  @override
  String get today => 'Today';

  @override
  String zoomName(MzTimeZoom zoom) => switch (zoom) {
    MzTimeZoom.days => 'Days',
    MzTimeZoom.weeks => 'Weeks',
    MzTimeZoom.months => 'Months',
    MzTimeZoom.quarters => 'Quarters',
    MzTimeZoom.years => 'Years',
  };

  @override
  String barMovedAnnouncement(String? label, String dates) =>
      label == null || label.isEmpty
      ? 'Bar moved to $dates'
      : '$label moved to $dates';

  @override
  String barResizedAnnouncement(String? label, String dates) =>
      label == null || label.isEmpty
      ? 'Bar resized to $dates'
      : '$label resized to $dates';

  @override
  String barCreatedAnnouncement(String dates) => 'Bar added for $dates';

  @override
  String get barMinimumLengthAnnouncement => 'Minimum bar length reached';

  @override
  String get editCancelledAnnouncement => 'Edit cancelled';

  @override
  String linkStartedAnnouncement(String? label) =>
      label == null || label.isEmpty
      ? 'Dependency started; choose target bar'
      : 'Dependency started from $label; choose target bar';

  @override
  String linkCreatedAnnouncement(String? from, String? to) =>
      from != null && from.isNotEmpty && to != null && to.isNotEmpty
      ? 'Dependency added from $from to $to'
      : 'Dependency added';

  @override
  String get linkCancelledAnnouncement => 'Dependency cancelled';

  @override
  String zoomChangedAnnouncement(String zoom) => 'Zoom changed to $zoom';

  @override
  String scrolledToDateAnnouncement(String date) => 'Scrolled to $date';
}

class _MzTimelineLocalizationsDelegate
    extends LocalizationsDelegate<MzTimelineLocalizations> {
  const _MzTimelineLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'en';

  @override
  Future<MzTimelineLocalizations> load(Locale locale) =>
      SynchronousFuture(const DefaultMzTimelineLocalizations());

  @override
  bool shouldReload(_MzTimelineLocalizationsDelegate old) => false;
}
