// Dates of an application's class, such as one with a time zone: whatever the
// table makes of them has their class and their time of day.
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column_type.dart' show mzOnClock;
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';
import 'package:mz_table/src/timeline/mz_timeline_editing.dart';

import '../support/edit_routes.dart';

/// A date in a zone nine hours east of UTC, and ten from 8 March to 1 November
/// 2026. Its clocks go from 2:00 to 3:00, and from 2:00 back to 1:00.
@immutable
class _Zoned implements DateTime {
  /// The date that shows these at the first of the two times that do.
  factory _Zoned(int month, int day, int hour, [int minute = 0]) {
    final clock = DateTime.utc(2026, month, day, hour, minute);
    return [
      for (final hours in const [10, 9])
        _Zoned.at(clock.subtract(Duration(hours: hours))),
    ].firstWhere((date) => date._clock == clock);
  }

  const _Zoned.at(this.instant);

  static final DateTime _start = DateTime.utc(2026, 3, 7, 17);
  static final DateTime _end = DateTime.utc(2026, 10, 31, 16);

  final DateTime instant;

  DateTime get _clock => instant.add(
    Duration(
      hours: instant.isBefore(_start) || !instant.isBefore(_end) ? 9 : 10,
    ),
  );

  @override
  int get year => _clock.year;
  @override
  int get month => _clock.month;
  @override
  int get day => _clock.day;
  @override
  int get hour => _clock.hour;
  @override
  int get minute => _clock.minute;
  @override
  int get second => _clock.second;
  @override
  int get millisecond => _clock.millisecond;
  @override
  int get microsecond => _clock.microsecond;
  @override
  bool get isUtc => false;
  @override
  DateTime toUtc() => instant;
  @override
  _Zoned add(Duration duration) => _Zoned.at(instant.add(duration));
  @override
  bool isAfter(DateTime other) => instant.isAfter(other.toUtc());
  @override
  bool isBefore(DateTime other) => instant.isBefore(other.toUtc());
  @override
  bool operator ==(Object other) =>
      other is DateTime && other.toUtc() == instant;
  @override
  int get hashCode => instant.hashCode;
  @override
  String toString() => '$_clock there';
  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A date that cannot make another of its class.
class _Holiday extends DateTime {
  _Holiday(super.year, super.month, super.day, super.hour);
}

void main() {
  group('A day that is picked for a date', () {
    DateTime pick(DateTime held, DateTime day) => MzTableEditScope.dateFor(
      typedColumn(
        MzColumnType.date(
          value: (_) => held,
          format: MzColumnType.isoDate,
          editable: true,
        ),
      ),
      0,
      null,
      day,
      isDay: true,
    );

    test('is one of its class at its time', () {
      for (final (held, day) in [
        (_Zoned(3, 4, 10), 5),
        (_Zoned(3, 4, 10), 9), // The clocks change in between.
        (_Zoned(3, 20, 10), 2),
        (_Zoned(3, 4, 23, 30), 9),
        (_Zoned(3, 20, 0), 5),
      ]) {
        final picked = pick(held, DateTime(2026, 3, day));
        expect(picked, isA<_Zoned>());
        expect(picked, _Zoned(3, day, held.hour, held.minute));
      }
    });

    test('has no time the clocks of its zone skip', () {
      final picked = pick(_Zoned(3, 4, 2, 30), DateTime(2026, 3, 8));
      expect(picked, _Zoned(3, 8, 3, 30));
    });

    test('is a plain one when the class makes no other', () {
      final picked = pick(_Holiday(2026, 3, 4, 10), DateTime(2026, 3, 9));
      expect(picked, DateTime(2026, 3, 9, 10));
    });
  });

  test('a bar is moved by days in the zone of its dates', () {
    expect(MzTimelineEdits.onDay(_Zoned(3, 4, 10), 5), _Zoned(3, 9, 10));
    expect(MzTimelineEdits.onDay(_Zoned(10, 31, 10), 1), _Zoned(11, 1, 10));
    expect(MzTimelineEdits.onDay(_Zoned(3, 20, 10), -15), _Zoned(3, 5, 10));
  });

  test('a date goes to each hour of the year that its zone has', () {
    final first = DateTime.utc(2026);
    for (var hours = 0; hours < 365 * 24; hours += 1) {
      final clock = first.add(Duration(hours: hours));
      final skipped = clock == DateTime.utc(2026, 3, 8, 2);
      for (final from in [_Zoned(1, 1, 5), _Zoned(6, 1, 5), _Zoned(12, 1, 5)]) {
        final there = mzOnClock(from, clock);
        expect(
          there.copyWith(isUtc: true),
          skipped ? clock.add(const Duration(hours: 1)) : clock,
          reason: '$clock from $from',
        );
      }
    }
  });
}
