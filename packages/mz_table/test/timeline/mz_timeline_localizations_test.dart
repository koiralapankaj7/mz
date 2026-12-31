// The 1:1 port of test/legacy/timeline/mz_timeline_localizations_test.dart (the values are the same
// in the new tree, lib/src/timeline/).

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/timeline.dart';

void main() {
  group('week labels', () {
    const labels = DefaultMzTimelineLocalizations();
    String week(DateTime date, int weekStart) => labels.unitLabel(
      MzTimeUnit.week,
      MzTimeUnit.week.startOf(mzDayOf(date), weekStart: weekStart),
      70,
    );

    test('weeks from Monday take their ISO number', () {
      // Monday 3 Aug 2026 to Sunday 9 Aug: ISO week 32.
      expect(week(DateTime(2026, 8, 5), DateTime.monday), 'Week 32');
      expect(week(DateTime(2026, 8, 9), DateTime.monday), 'Week 32');
      expect(week(DateTime(2026), DateTime.monday), 'Week 1');
    });

    test('weeks from Sunday take the number of most of their days', () {
      // Sunday 2 Aug 2026 to Saturday 8 Aug: six of the days are in ISO
      // week 32.
      expect(week(DateTime(2026, 8, 2), DateTime.sunday), 'Week 32');
      expect(week(DateTime(2026, 8, 8), DateTime.sunday), 'Week 32');
      expect(
        labels.unitLabel(
          MzTimeUnit.week,
          MzTimeUnit.week.startOf(
            mzDayOf(DateTime(2026, 8, 5)),
            weekStart: DateTime.sunday,
          ),
          40,
        ),
        'W32',
      );
      // Sunday 27 Dec 2026 to Saturday 2 Jan 2027: ISO week 53 of 2026.
      expect(week(DateTime(2026, 12, 30), DateTime.sunday), 'Week 53');
      // Sunday 3 Jan 2027 to Saturday 9 Jan: week 1 of 2027.
      expect(week(DateTime(2027, 1, 3), DateTime.sunday), 'Week 1');
    });

    test('weeks from Saturday', () {
      // Saturday 1 Aug 2026 to Friday 7 Aug: five days in ISO week 32.
      expect(week(DateTime(2026, 8), DateTime.saturday), 'Week 32');
    });
  });

  test('every number the default strings say goes through formatCount', () {
    const words = _Bracketed();
    final day = mzDayOf(DateTime(2026, 2, 3));
    final said = [
      words.date(DateTime(2026, 2, 3)),
      words.days(1),
      words.days(5),
      words.dayHeaderLabel(day),
      words.progressLabel(45),
      words.barDetailsSemantics(
        'Alpha',
        words.dateRange(DateTime(2026, 2, 3), DateTime(2026, 2, 7)),
        milestone: false,
        progressPercent: 75,
        baselineDates: words.date(DateTime(2026, 2)),
        striped: true,
        offscreenForward: true,
      ),
      for (final unit in MzTimeUnit.values)
        for (final width in [20.0, 40.0, 100.0, 200.0])
          words.unitLabel(unit, day, width),
    ];
    expect(
      said.where((s) => RegExp(r'(?<![<\d])\d+(?![>\d])').hasMatch(s)),
      isEmpty,
    );
    expect(words.date(DateTime(2026, 2, 3)), '<3> Feb <2026>');
    expect(words.days(5), '<5> days');
    expect(words.dayHeaderLabel(day), 'Tu <3>');
    expect(words.progressLabel(45), '<45>% complete');
  });

  test(
    'monthShort honors overridden monthName and safely handles empty/emoji',
    () {
      const custom = _CustomMonths();
      expect(custom.monthShort(1), 'Ene');
      expect(custom.monthShort(2), '');
      expect(
        custom.unitLabel(MzTimeUnit.month, mzDayOf(DateTime(2026, 2)), 20),
        '',
      );
      expect(
        custom.unitLabel(MzTimeUnit.month, mzDayOf(DateTime(2026, 3)), 20),
        '🌸',
      );
      expect(() => custom.monthName(0), throwsAssertionError);
      expect(() => custom.monthShort(13), throwsAssertionError);
      expect(() => custom.weekdayShort(0), throwsAssertionError);
    },
  );

  test('new semantic and announcement localizations produce clear strings', () {
    const l = DefaultMzTimelineLocalizations();
    expect(l.emptyCell, isNotEmpty);
    expect(l.estimatedBar, isNotEmpty);
    expect(
      l.offscreenBar(forward: true),
      isNot(l.offscreenBar(forward: false)),
    );
    expect(
      l.scrollToBarDirection(forward: true),
      isNot(l.scrollToBarDirection(forward: false)),
    );
    expect(
      l.headerSemantics(
        title: 'Timeline',
        zoom: 'Weeks',
        visibleRange: '1 Jan – 31 Jan',
        todayDate: '10 Jan',
      ),
      contains('Timeline'),
    );
    expect(l.laneSemantics('Sprints'), 'Sprints');
    expect(
      l.spanSemantics('S1', '1 Jan – 7 Jan', singleDay: false),
      contains('S1'),
    );
    for (final t in MzTimelineLinkType.values) {
      expect(l.linkTypeName(t), isNotEmpty);
    }
    expect(
      l.linkSemantics(
        from: 'A',
        to: 'B',
        type: MzTimelineLinkType.finishToStart,
        critical: true,
        conflict: true,
      ),
      allOf(
        contains('A'),
        contains('B'),
        contains('critical'),
        contains('conflict'),
      ),
    );
    expect(l.linksOverlayLabel, isNotEmpty);
    expect(l.zoomIn, isNotEmpty);
    expect(l.zoomOut, isNotEmpty);
    expect(l.resetZoom, isNotEmpty);
    expect(l.jumpToToday, isNotEmpty);
    expect(l.barMovedAnnouncement('A', '2 Mar'), contains('A'));
    expect(l.barResizedAnnouncement(null, '2 Mar – 5 Mar'), isNotEmpty);
    expect(l.barCreatedAnnouncement('2 Mar – 5 Mar'), isNotEmpty);
    expect(l.barMinimumLengthAnnouncement, isNotEmpty);
    expect(l.editCancelledAnnouncement, isNotEmpty);
    expect(l.linkStartedAnnouncement('A'), contains('A'));
    expect(
      l.linkCreatedAnnouncement('A', 'B'),
      allOf(contains('A'), contains('B')),
    );
    expect(l.linkCancelledAnnouncement, isNotEmpty);
    expect(l.zoomChangedAnnouncement('Days'), contains('Days'));
    expect(l.scrolledToDateAnnouncement('10 Jan'), contains('10 Jan'));
  });

  test('weekLabel, weekShortLabel, quarterLabel, halfYearLabel, milestoneLabel '
      'override all English defaults in unitLabel and barSemantics', () {
    const fr = _FrenchTimelineLabels();
    final day = mzDayOf(DateTime(2026, 8, 3));
    expect(fr.unitLabel(MzTimeUnit.week, day, 70), 'Semaine 32');
    expect(fr.unitLabel(MzTimeUnit.week, day, 40), 'S32');
    expect(fr.unitLabel(MzTimeUnit.quarter, day, 90), 'T3 2026');
    expect(fr.unitLabel(MzTimeUnit.quarter, day, 40), 'T3');
    expect(fr.unitLabel(MzTimeUnit.half, day, 90), 'S2 2026');
    expect(
      fr.barSemantics('Lancement', '3 août', milestone: true),
      'Lancement, jalon, 3 août',
    );
  });
}

class _FrenchTimelineLabels extends DefaultMzTimelineLocalizations {
  const _FrenchTimelineLabels();

  @override
  String get milestoneLabel => 'jalon';

  @override
  String weekLabel(int week) => 'Semaine ${formatCount(week)}';

  @override
  String weekShortLabel(int week) => 'S${formatCount(week)}';

  @override
  String quarterLabel(int quarter, int? year) => year == null
      ? 'T${formatCount(quarter)}'
      : 'T${formatCount(quarter)} ${formatCount(year)}';

  @override
  String halfYearLabel(int half, int year) =>
      'S${formatCount(half)} ${formatCount(year)}';
}

class _Bracketed extends DefaultMzTimelineLocalizations {
  const _Bracketed();

  @override
  String formatCount(int count) => '<$count>';
}

class _CustomMonths extends DefaultMzTimelineLocalizations {
  const _CustomMonths();

  @override
  String monthName(int month) => switch (month) {
    1 => 'Enero',
    2 => '',
    3 => '🌸March',
    _ => super.monthName(month),
  };
}
