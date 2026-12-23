// The day a user gives to a date cell, typed or picked, is the day the cell
// then shows, whatever zone the column stores and shows and wherever the
// clocks change. The rest of the stored value stays: its zone and its time of
// day.
//
// The days near a clock change bite in the zone that has it: run this file
// with TZ=America/Chicago, Asia/Kathmandu, UTC and America/Santiago (where
// the clocks change at midnight).

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';

import '../support/edit_routes.dart';

/// The zone a column shows its dates in.
enum _Zone {
  stored,
  local,
  utc;

  DateTime of(DateTime d) => switch (this) {
    stored => d,
    local => d.toLocal(),
    utc => d.toUtc(),
  };
}

/// How a column writes a date in its cells.
enum _Style {
  /// `2026-03-05`, in the editor too.
  day(formatInEditor: true),

  /// `2026-03-05`.
  dayInCell,

  /// `5 of 3, 2026`, which the column cannot read back.
  wordsInCell,

  /// `2026-03-05 14:30`.
  timeInCell;

  const _Style({this.formatInEditor = false});

  final bool formatInEditor;

  String write(DateTime d) => switch (this) {
    day || dayInCell => MzColumnType.isoDate(d),
    wordsInCell => '${d.day} of ${d.month}, ${d.year}',
    timeInCell => d.toString().substring(0, 16),
  };
}

final _days = <(DateTime, DateTime)>[
  for (final (from, to) in [
    ('2026-03-05', '2026-03-05'),
    ('2026-03-05', '2026-03-10'),
    ('2026-03-06', '2026-03-08'),
    ('2026-03-10', '2026-03-08'),
    ('2026-10-30', '2026-11-01'),
    ('2026-11-05', '2026-11-01'),
    ('2026-04-03', '2026-04-05'),
    ('2026-09-04', '2026-09-06'),
  ])
    (DateTime.parse(from), DateTime.parse(to)),
];

const _times = [(0, 0), (0, 30), (5, 30), (12, 0), (23, 45)];

DateTime _dayOf(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// What the user leaves in a cell that holds [start] by giving it the day
/// [to]: the time of day it had, on the day that shows as [to].
///
/// Null where the clocks change so that no such moment shows as that day.
DateTime? _moved(DateTime start, DateTime to, _Zone zone) {
  final apart = _dayOf(start).difference(_dayOf(zone.of(start))).inDays;
  for (final days in [apart, 0, -1, 1]) {
    final at = start.copyWith(
      year: to.year,
      month: to.month,
      day: to.day + days,
    );
    if (_dayOf(zone.of(at)) == _dayOf(to)) return at;
  }
  return null;
}

void main() {
  for (final zone in _Zone.values) {
    for (final style in _Style.values) {
      for (final picks in [false, true]) {
        // A column that shows a time takes a picked date as it stands, and a
        // picker has no editor text.
        if (picks && (style == .timeInCell || style == .day)) continue;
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
          for (final (from, to) in _days) {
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
                final moved = _moved(start, to, zone);
                final kept = moved == null
                    ? _dayOf(zone.of(now)) == _dayOf(to) &&
                          now.isUtc == start.isUtc &&
                          (now.hour - start.hour).abs() % 22 == 1
                    : sameStored(now, moved);
                if (!kept) {
                  wrong.add(
                    '$start shown ${style.write(zone.of(start))}, given '
                    '${MzColumnType.isoDate(to)}: $now shown '
                    '${style.write(zone.of(now))}, not $moved',
                  );
                }
                if (picks && _dayOf(asked.last) != _dayOf(zone.of(start))) {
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
}
