// A date column whose text names a period (a week, a month, a quarter, a year)
// shows the period of the day the user gives, whatever zone it shows its dates
// in, also at the days where one period ends and the next begins.

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';

import '../support/edit_routes.dart';

/// Whole days since a Monday.
int _dayNumber(DateTime day) => DateTime.utc(
  day.year,
  day.month,
  day.day,
).difference(DateTime.utc(2024)).inDays;

/// The periods, each with a text for a day and what the column reads in it.
final _periods =
    <String, (String Function(DateTime), DateTime? Function(String)?)>{
      'week': ((day) => 'week ${(_dayNumber(day) / 7).floor()}', null),
      'month': ((day) => MzColumnType.isoDate(day).substring(0, 7), null),
      'month, read as its first day': (
        (day) => MzColumnType.isoDate(day).substring(0, 7),
        (text) =>
            MzColumnType.parseIsoDate(text.length == 7 ? '$text-01' : text),
      ),
      'quarter': ((day) => 'Q${(day.month + 2) ~/ 3} ${day.year}', null),
      'year': ((day) => '${day.year}', null),
    };

/// The zones from Hawaii to New Zealand in its summer, by their distance to
/// UTC.
final List<Duration> _zones = [
  for (var hours = -10; hours <= 13; hours++) Duration(hours: hours),
  const Duration(hours: -3, minutes: -30),
  const Duration(hours: 5, minutes: 45),
  const Duration(hours: 12, minutes: 45),
];

/// Days around the ends of the periods, and any others.
List<DateTime> _days(Random random) => [
  for (final (month, day) in const [
    (1, 1),
    (3, 31),
    (4, 1),
    (6, 7),
    (6, 8),
    (6, 30),
    (12, 31),
  ])
    DateTime(2026, month, day),
  for (var i = 0; i < 5; i++) DateTime(2026, 1, 1 + random.nextInt(365)),
];

void main() {
  for (final MapEntry(key: name, value: (write, read)) in _periods.entries) {
    test('a day given to a column that shows the $name, in any zone', () {
      const seed = 11;
      final random = Random(seed);
      final wrong = <String>[];
      for (final zone in _zones) {
        for (final make in [DateTime.new, DateTime.utc]) {
          final held = make(
            2026,
            1 + random.nextInt(12),
            1 + random.nextInt(28),
            random.nextInt(24),
            random.nextInt(60),
          );
          String show(DateTime date) => write(date.toUtc().add(zone));
          final column = typedColumn(
            MzColumnType.date(
              value: (_) => held,
              format: show,
              parse: read,
              editable: true,
            ),
          );
          for (final day in _days(random)) {
            for (final typed in [false, true]) {
              final date = MzTableEditScope.dateFor(
                column,
                0,
                null,
                day,
                typed: typed,
                isDay: !typed,
              );
              if (show(date) == write(day)) continue;
              wrong.add('$held at $zone, given $day: $date, ${show(date)}');
            }
          }
        }
      }
      expect(
        wrong,
        isEmpty,
        reason:
            'seed $seed: ${wrong.length} wrong\n'
            '${wrong.take(10).join('\n')}',
      );
    });
  }
}
