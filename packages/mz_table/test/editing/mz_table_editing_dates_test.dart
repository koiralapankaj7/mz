// The day a user gives to a date cell, typed or picked, is the day the cell
// then shows, whatever zone the column stores and shows and wherever the
// clocks change. The rest of the stored value stays: its zone and its time of
// day. A column whose text names no day shows the month or year of that day.
//
// The made-up zone has its clock change wherever this runs. The local zone's
// bite in the zone that has them: run this file with TZ=America/Chicago,
// Asia/Kathmandu, UTC and America/Santiago (where the clocks change at
// midnight).

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_harness.dart';
import '../support/edit_routes.dart';

/// The zone a column shows its dates in.
enum _Zone {
  stored,
  local,
  utc,

  /// Six hours behind UTC, and five in the summer of 2026.
  madeUp;

  DateTime of(DateTime d) => switch (this) {
    stored => d,
    local => d.toLocal(),
    utc => d.toUtc(),
    madeUp => d.toUtc().subtract(
      Duration(
        hours:
            d.isBefore(DateTime.utc(2026, 3, 8, 8)) ||
                !d.isBefore(DateTime.utc(2026, 11, 1, 7))
            ? 6
            : 5,
      ),
    ),
  };
}

/// How a column writes a date in its cells.
enum _Style {
  /// `2026-03-05`, in the editor too.
  day(formatInEditor: true),

  /// `2026-03-05`.
  dayInCell,

  /// `5 of 3, 2026`, which the column cannot read back.
  wordsInCell(reads: false),

  /// `2026-03-05 14:30`.
  timeInCell,

  /// `2026-03`, read as the first of the month, in the editor too.
  month(formatInEditor: true, namesDay: false),

  /// `2026-03`, read as the first of the month.
  monthInCell(namesDay: false),

  /// `month 3 of 2026`, which the column cannot read back.
  monthWordsInCell(namesDay: false, reads: false),

  /// `2026`, read as the first of the year.
  yearInCell(namesDay: false);

  const _Style({
    this.formatInEditor = false,
    this.namesDay = true,
    this.reads = true,
  });

  final bool formatInEditor;
  final bool namesDay;
  final bool reads;

  String write(DateTime d) => switch (this) {
    day || dayInCell => MzColumnType.isoDate(d),
    wordsInCell => '${d.day} of ${d.month}, ${d.year}',
    timeInCell => d.toString().substring(0, 16),
    month || monthInCell => MzColumnType.isoDate(d).substring(0, 7),
    monthWordsInCell => 'month ${d.month} of ${d.year}',
    yearInCell => '${d.year}',
  };

  /// What [write] says of the day of [d].
  String writeDay(DateTime d) =>
      write(d).substring(0, this == timeInCell ? 'yyyy-MM-dd'.length : null);

  DateTime? read(String text) =>
      MzColumnType.parseIsoDate(switch (text.length) {
        4 => '$text-01-01',
        7 => '$text-01',
        _ => text,
      });
}

/// The days a cell held and is given: over the changes of the clocks, and for a
/// text that names no day over the ends of months.
final List<(DateTime, DateTime)> _days = _dates([
  ('2026-03-05', '2026-03-05'),
  ('2026-03-05', '2026-03-10'),
  ('2026-03-06', '2026-03-08'),
  ('2026-03-10', '2026-03-08'),
  ('2026-10-30', '2026-11-01'),
  ('2026-11-05', '2026-11-01'),
  ('2026-04-03', '2026-04-05'),
  ('2026-09-04', '2026-09-06'),
]);
final List<(DateTime, DateTime)> _months = _dates([
  ('2026-03-05', '2026-03-10'),
  ('2026-03-02', '2026-04-01'),
  ('2026-03-02', '2026-04-30'),
  ('2026-03-31', '2026-02-28'),
  ('2026-01-01', '2025-12-31'),
  ('2025-12-31', '2026-01-02'),
]);

List<(DateTime, DateTime)> _dates(List<(String, String)> days) => [
  for (final (from, to) in days) (DateTime.parse(from), DateTime.parse(to)),
];

const _times = [(0, 0), (0, 30), (5, 30), (12, 0), (23, 45)];

DateTime _dayOf(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// The day a cell that holds [date] shows; when its text names none, the day
/// [date] has unless it shows the month or the year of another.
DateTime _shownDay(DateTime date, _Style style, _Zone zone) =>
    style.namesDay || style.write(date) != style.write(zone.of(date))
    ? zone.of(date)
    : date;

/// Says what is wrong with [now], in a cell that held [start] and was given
/// the day [to]; null when nothing is.
///
/// Nothing changes when it showed [to] already. Else the cell shows [to], in
/// the zone of [start] and at its time of day; an hour from that where the
/// clocks change so that no moment at that time shows [to]. Where [to] itself
/// does, among others (a text that names no day), it is [to].
String? _wrong(
  DateTime now,
  DateTime start,
  DateTime to,
  _Style style,
  _Zone zone,
) {
  if (_dayOf(to) == _dayOf(_shownDay(start, style, zone))) {
    return sameStored(now, start) ? null : 'is another date';
  }
  bool shows(DateTime d) => style.writeDay(zone.of(d)) == style.writeDay(to);
  if (!shows(now)) return 'shows ${style.writeDay(zone.of(now))}';
  if (now.isUtc != start.isUtc) return 'is in another zone';
  final atItsTime = [
    for (final days in const [0, -1, 1])
      start.copyWith(year: to.year, month: to.month, day: to.day + days),
  ].where((d) => d.hour == start.hour && d.minute == start.minute && shows(d));
  final right = atItsTime.isEmpty
      ? now.minute == start.minute && (now.hour - start.hour).abs() % 22 == 1
      : sameStored(now, atItsTime.first);
  return right ? null : 'is not ${atItsTime.firstOrNull ?? 'an hour away'}';
}

void main() {
  for (final zone in _Zone.values) {
    for (final style in _Style.values) {
      // Nothing tells the days of a text that is not read in a zone that is
      // neither local time nor UTC.
      if (zone == .madeUp && !style.reads) continue;
      for (final picks in [false, true]) {
        // A column that shows a time takes a picked date as it stands.
        if (picks && style == .timeInCell) continue;
        testWidgets('${picks ? 'picked' : 'typed'} dates stay the day given '
            '(shown ${zone.name}, ${style.name})', (tester) async {
          late Completer<DateTime?> picked;
          final asked = <DateTime>[];
          final page = EditPage(
            tester,
            (read) => typedColumn(
              MzColumnType.date(
                value: (r) => read(r) as DateTime?,
                format: (d) => style.write(zone.of(d)),
                parse: style.read,
                formatInEditor: style.formatInEditor,
                editable: true,
              ),
            ),
            picker: !picks
                ? null
                : (_, details) {
                    asked.add(details.initialDate);
                    return (picked = Completer()).future;
                  },
          );
          await page.pump();
          final wrong = <String>[];
          for (final (from, to) in style.namesDay ? _days : _months) {
            for (final (hour, minute) in _times) {
              for (final make in [DateTime.new, DateTime.utc]) {
                final start = make(
                  from.year,
                  from.month,
                  from.day,
                  hour,
                  minute,
                );
                page.rows[2]['x'] = start;
                await page.rebuild();
                await page.open(WayIn.f2);
                if (picks) {
                  picked.complete(to);
                } else {
                  await page.type(MzColumnType.isoDate(to));
                  await page.key(LogicalKeyboardKey.enter);
                }
                await tester.pump();
                final now = page.valueAt(2)! as DateTime;
                if (_wrong(now, start, to, style, zone) case final how?) {
                  wrong.add(
                    '$start shown ${style.write(zone.of(start))}, given '
                    '${MzColumnType.isoDate(to)}: $now $how',
                  );
                }
                if (!picks) continue;
                if (_dayOf(asked.last) !=
                    _dayOf(_shownDay(start, style, zone))) {
                  wrong.add('$start: the picker opened on ${asked.last}');
                }
              }
            }
          }
          await page.close();
          expect(
            wrong,
            isEmpty,
            reason: '${wrong.length} wrong\n${wrong.take(20).join('\n')}',
          );
        });
      }
    }
  }

  testWidgets('a picker opens on the day of a date that shows as a month and a '
      'time', (tester) async {
    late Completer<DateTime?> picked;
    final asked = <DateTime>[];
    final page = EditPage(
      tester,
      (read) => typedColumn(
        MzColumnType.date(
          value: (r) => read(r) as DateTime?,
          format: (d) => '$d'.replaceRange(7, 10, '').substring(0, 13),
          parse: (text) => DateTime.tryParse(text.replaceFirst(' ', '-01 ')),
          editable: true,
        ),
      ),
      picker: (_, details) {
        asked.add(details.initialDate);
        return (picked = Completer()).future;
      },
    );
    addTearDown(page.close);
    await page.pump();
    for (final day in [1, 2, 3, 31]) {
      page.rows[2]['x'] = DateTime(2026, 3, day, 10, 30);
      await page.rebuild();
      await page.open(WayIn.f2);
      expect(asked.last, DateTime(2026, 3, day));
      picked.complete();
      await tester.pump();
    }
  });

  // A column that writes its cells itself: only the text tells which day it
  // shows, when that is the day of its date in local time or in UTC.
  for (final (name, write, namesDay) in [
    ('days', MzColumnType.isoDate, true),
    ('months', _Style.month.write, false),
  ]) {
    for (final zone in [_Zone.stored, _Zone.local, _Zone.utc]) {
      testWidgets('typed dates stay the day given in cells with a text of '
          'their own ($name, shown ${zone.name})', (tester) async {
        final page = EditPage(
          tester,
          (read) => MzColumn(
            id: 'x',
            title: 'X',
            width: const MzColumnWidth.fixed(150),
            value: read,
            text: (r) => switch (read(r)) {
              final DateTime date => write(zone.of(date)),
              _ => '',
            },
            parse: _Style.month.read,
            editor: textEditor,
          ),
        );
        await page.pump();
        for (final (hour, minute) in _times) {
          final start = DateTime(2026, 3, 17, hour, minute);
          page.rows[2]['x'] = start;
          await page.rebuild();
          await page.open(WayIn.f2);
          await page.type('2026-04-10');
          await page.key(LogicalKeyboardKey.enter);
          final now = page.valueAt(2)! as DateTime;
          expect((now.hour, now.minute), (hour, minute));
          expect(
            _dayOf(namesDay ? zone.of(now) : now),
            DateTime.utc(2026, 4, 10),
            reason: '$start',
          );
        }
        await page.close();
      });
    }
  }
}
