// fillSeries: ported from mz_table's mz_fill_series_test and
// mz_fill_series_long_test, plus monthly steps by calendar month (review
// M8: Jan 15, Feb 15 went on to Mar 17).

import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

/// A date in a zone six hours behind UTC, and five from March to November.
class _Zoned extends DateTime {
  factory _Zoned.at(DateTime instant) {
    final behind = instant.month > 3 && instant.month < 11 ? 5 : 6;
    final (at, shown) = (instant, instant.subtract(Duration(hours: behind)));
    return _Zoned._(at, shown);
  }

  _Zoned._(this.instant, DateTime shown)
    : super.utc(shown.year, shown.month, shown.day, shown.hour, shown.minute);

  final DateTime instant;

  @override
  DateTime add(Duration duration) => _Zoned.at(instant.add(duration));
}

/// A date that says it is a holiday.
class _Holiday extends DateTime {
  _Holiday(super.year, super.month, super.day);
}

void main() {
  test('numbers continue their step and precision', () {
    expect(fillSeries(['1', '2'], 3), ['3', '4', '5']);
    expect(fillSeries(['10', '20', '30'], 2), ['40', '50']);
    expect(fillSeries(['1.5', '2.0'], 2), ['2.5', '3.0']);
    expect(fillSeries(['7'], 2), ['7', '7']);
  });

  test('dates of a class that has a time zone continue in it', () {
    _Zoned on(int month, int day) => _Zoned.at(
      DateTime.utc(2026, month, day, month > 3 && month < 11 ? 14 : 15),
    );
    for (final (source, expected) in [
      ([on(3, 30)], [on(3, 31), on(4, 1), on(4, 2)]),
      ([on(10, 27), on(10, 29)], [on(10, 31), on(11, 2), on(11, 4)]),
      ([on(1, 15), on(2, 15)], [on(3, 15), on(4, 15), on(5, 15)]),
    ]) {
      for (final next in [
        fillSeries<_Zoned>(source, 3),
        fillSeries<DateTime>(source, 3),
        fillSeries<Object?>(source, 3),
      ]) {
        expect(
          [
            for (final date in next) (date! as _Zoned).instant,
          ],
          [for (final date in expected) date.instant],
        );
        expect({for (final date in next) (date! as _Zoned).hour}, {9});
      }
    }
  });

  test('a time that the clocks skip on a day is the one behind it, in dates '
      'of any class', () {
    // The clocks go from 18:00 to 19:00 on 31 March.
    final skipped = DateTime.utc(2026, 4, 1, 0, 30);
    for (final source in [
      [
        _Zoned.at(skipped.subtract(const Duration(days: 2))),
        _Zoned.at(skipped.subtract(const Duration(days: 1))),
      ],
      [
        _Zoned.at(skipped.add(const Duration(days: 2, hours: -1))),
        _Zoned.at(skipped.add(const Duration(days: 1, hours: -1))),
      ],
    ]) {
      expect({for (final date in source) (date.hour, date.minute)}, {(18, 30)});
      final [next, after] = fillSeries<_Zoned>(source, 2);
      expect(next.instant, skipped);
      expect((next.day, next.hour, next.minute), (31, 19, 30));
      expect((after.hour, after.minute), (18, 30));
    }
  });

  test('dates of a class that cannot make another repeat', () {
    final source = [_Holiday(2026, 12, 25), _Holiday(2026, 12, 26)];
    final repeated = [source.first, source.last, source.first];
    expect(fillSeries<_Holiday>(source, 3), repeated);
    expect(fillSeries<Object?>(source, 3), repeated);
  });

  test('dates continue their day step', () {
    expect(fillSeries(['2026-01-30'], 3), [
      '2026-01-31',
      '2026-02-01',
      '2026-02-02',
    ]);
    expect(fillSeries(['2026-03-01', '2026-03-08'], 1), ['2026-03-15']);
    // Across a daylight saving change: still whole days.
    expect(fillSeries(['2026-03-07', '2026-03-08'], 2), [
      '2026-03-09',
      '2026-03-10',
    ]);
  });

  test('a text of a day that does not exist is no date to go on from', () {
    expect(fillSeries(['2026-02-30'], 2), ['2026-02-31', '2026-02-32']);
  });

  test('dates a month apart continue by calendar month (review M8)', () {
    expect(fillSeries(['2026-01-15', '2026-02-15'], 3), [
      '2026-03-15',
      '2026-04-15',
      '2026-05-15',
    ]);
    // Month ends stay month ends; a day past a short month's end clamps.
    expect(fillSeries(['2026-01-31', '2026-02-28'], 3), [
      '2026-03-31',
      '2026-04-30',
      '2026-05-31',
    ]);
    expect(fillSeries(['2025-12-31', '2026-01-31'], 2), [
      '2026-02-28',
      '2026-03-31',
    ]);
    expect(fillSeries(['2026-01-30', '2026-03-30'], 1), ['2026-05-30']);
    // Yearly: twelve months.
    expect(fillSeries(['2024-02-29', '2025-02-28'], 2), [
      '2026-02-28',
      '2027-02-28',
    ]);
    expect(fillSeries(['2023-06-01', '2024-06-01'], 1), ['2025-06-01']);
    // Uneven month gaps step by days.
    expect(fillSeries(['2026-01-15', '2026-02-15', '2026-04-15'], 1), [
      '2026-05-30',
    ]);
  });

  test('weekdays and months cycle in the source case', () {
    expect(fillSeries(['Friday'], 3), ['Saturday', 'Sunday', 'Monday']);
    expect(fillSeries(['NOV'], 2), ['DEC', 'JAN']);
    expect(fillSeries(['jan', 'mar'], 2), ['may', 'jul']);
  });

  test('text with a trailing number continues it', () {
    expect(fillSeries(['Item 9'], 2), ['Item 10', 'Item 11']);
    expect(fillSeries(['A-007'], 2), ['A-008', 'A-009']);
  });

  test('other text repeats the source', () {
    expect(fillSeries(['x', 'y'], 3), ['x', 'y', 'x']);
    expect(fillSeries(['x'], 0), isEmpty);
  });

  test('a trailing number longer than an int continues exactly', () {
    expect(fillSeries(['INV-123456789012345678901'], 2), [
      'INV-123456789012345678902',
      'INV-123456789012345678903',
    ]);
    expect(fillSeries(['A99999999999999999999', 'A99999999999999999998'], 1), [
      'A99999999999999999997',
    ]);
  });

  test('whole numbers longer than an int step exactly', () {
    expect(fillSeries(['12345678901234567890', '12345678901234567891'], 2), [
      '12345678901234567892',
      '12345678901234567893',
    ]);
  });

  test('numbers with thousands groups fill as numbers, grouped', () {
    expect(fillSeries(['1,000'], 2), ['1,000', '1,000']);
    expect(fillSeries(['1,000', '2,000'], 2), ['3,000', '4,000']);
    expect(fillSeries(['999', '1,000'], 2), ['1,001', '1,002']);
    expect(fillSeries(['-1,500.25', '-1,000.25'], 2), ['-500.25', '-0.25']);
    expect(fillSeries(['1,000,000', '2,000,000'], 1), ['3,000,000']);
  });

  test('a comma that is not a thousands group stays text', () {
    expect(fillSeries(['1,00'], 1), ['1,01']);
    expect(fillSeries(['a,b'], 2), ['a,b', 'a,b']);
  });

  test('hex-prefixed strings do not crash or parse as decimal numbers', () {
    expect(fillSeries(['0xFE', '0xFF'], 3), ['0xFE', '0xFF', '0xFE']);
    expect(fillSeries(['0xBEEF', '0xCAFE'], 3), ['0xBEEF', '0xCAFE', '0xBEEF']);
    expect(fillSeries(['0x0E', '0x0F'], 3), ['0x0E', '0x0F', '0x0E']);
    expect(fillSeries(['-0xFE', '-0xFF'], 3), ['-0xFE', '-0xFF', '-0xFE']);
    expect(fillSeries(['0xFE'], 2), ['0xFE', '0xFE']);
    // Trailing-digit hex strings stay prefixed text rather than decimal 48, 64.
    expect(fillSeries(['0x10', '0x20'], 2), ['0x30', '0x40']);
    expect(fillSeries(['0X10', '0X20'], 2), ['0X30', '0X40']);
  });

  test('extreme scientific exponents repeat cleanly without throwing', () {
    expect(fillSeries(['1e-99999999999999999999', '2'], 3), [
      '1e-99999999999999999999',
      '2',
      '1e-99999999999999999999',
    ]);
    expect(fillSeries(['1e+99999999999999999999', '2'], 3), [
      '1e+99999999999999999999',
      '2',
      '1e+99999999999999999999',
    ]);
    expect(fillSeries(['0e+99999999999999999999', '2'], 3), [
      '0e+99999999999999999999',
      '2',
      '0e+99999999999999999999',
    ]);
    expect(fillSeries(['1e-9223372036854775808', '2'], 3), [
      '1e-9223372036854775808',
      '2',
      '1e-9223372036854775808',
    ]);
  });

  test(
    'valid scientific notation, decimals and grouped numbers still fill',
    () {
      expect(fillSeries(['1e-2', '2e-2'], 2), ['0.03', '0.04']);
      expect(fillSeries(['1.5E-3', '2.0E-3'], 2), ['0.0025', '0.0030']);
      expect(fillSeries(['.5', '1.0'], 2), ['1.5', '2.0']);
      expect(fillSeries([' 1.5 ', ' 2.5 '], 2), ['3.5', '4.5']);
      expect(fillSeries(['1,250.5', '1,500.5'], 2), ['1,750.5', '2,000.5']);
    },
  );

  group('values', () {
    test('integers continue their step as integers', () {
      expect(fillSeries([1, 2], 3), [3, 4, 5]);
      expect(fillSeries([30, 20], 3), [10, 0, -10]);
      expect(fillSeries([7], 2), [7, 7]);
      final uneven = fillSeries<Object?>([1, 2, 4], 3);
      expect(uneven, everyElement(isA<int>()));
      expect(uneven, [6, 7, 9]);
    });

    test('integers past the last int repeat instead of wrapping', () {
      const last = 0x7fffffffffffffff;
      expect(fillSeries([last - 1, last], 2), [last - 1, last]);
    }, testOn: 'vm');

    test('decimals continue without binary noise', () {
      expect(fillSeries([0.1, 0.2], 3), [0.3, 0.4, 0.5]);
      expect(fillSeries([1.1, 2.2], 2), [3.3, 4.4]);
      expect(fillSeries([0.45, 0.46], 1), [0.47]);
      expect(fillSeries([1, 1.5], 2), [2.0, 2.5]);
      expect(fillSeries([1.0, 2.0], 1).single, isA<double>());
      expect(fillSeries([1e-7, 2e-7], 1), [3e-7]);
      expect(fillSeries([1.5e-7, 2e-7], 1), [2.5e-7]);
      expect(fillSeries([1e21, 2e21], 1), [3e21]);
    });

    test('numbers without a series repeat', () {
      expect(fillSeries([1e-25, 2e-25], 3), [1e-25, 2e-25, 1e-25]);
      expect(fillSeries([1.0, double.infinity], 1), [1.0]);
      expect(fillSeries([1, null], 3), [1, null, 1]);
      expect(fillSeries<Object>([1, '2'], 2), [1, '2']);
    });

    test('dates keep their time of day', () {
      expect(fillSeries([DateTime(2026, 3, 4, 15, 30, 12, 5, 6)], 2), [
        DateTime(2026, 3, 5, 15, 30, 12, 5, 6),
        DateTime(2026, 3, 6, 15, 30, 12, 5, 6),
      ]);
      expect(
        fillSeries([DateTime(2026, 1, 31, 9), DateTime(2026, 2, 28, 9)], 2),
        [DateTime(2026, 3, 31, 9), DateTime(2026, 4, 30, 9)],
      );
      expect(
        fillSeries([DateTime(2024, 2, 29, 9), DateTime(2025, 2, 28, 9)], 1),
        [DateTime(2026, 2, 28, 9)],
      );
    });

    test('UTC dates stay UTC', () {
      expect(fillSeries([DateTime.utc(2026, 3, 7, 23, 30)], 2), [
        DateTime.utc(2026, 3, 8, 23, 30),
        DateTime.utc(2026, 3, 9, 23, 30),
      ]);
    });

    test('dates on different times of day continue their elapsed step', () {
      expect(
        fillSeries([DateTime(2026, 5, 1, 22), DateTime(2026, 5, 1, 23)], 2),
        [DateTime(2026, 5, 2), DateTime(2026, 5, 2, 1)],
      );
    });

    test('local dates keep the clock across every offset change', () {
      final days = fillSeries([DateTime(2026, 1, 1, 12, 30)], 400);
      for (final (i, day) in days.indexed) {
        expect(day, DateTime(2026, 1, 2 + i, 12, 30));
      }
    });

    test('other values repeat', () {
      expect(fillSeries([true, null], 3), [true, null, true]);
      expect(fillSeries([Duration.zero], 2), [Duration.zero, Duration.zero]);
    });

    test('random series match exact decimal and calendar arithmetic', () {
      for (final seed in fuzzSeeds(300)) {
        final random = Random(seed);
        final length = 2 + random.nextInt(3);
        final count = 1 + random.nextInt(8);

        final digits = random.nextInt(7);
        final start = random.nextInt(200000) - 100000;
        final step = random.nextInt(2000) - 1000;
        num at(int i) {
          final whole = start + step * i;
          return digits == 0 ? whole : double.parse('${whole}e-$digits');
        }

        expect(
          fillSeries([for (var i = 0; i < length; i++) at(i)], count),
          [for (var i = 0; i < count; i++) at(length + i)],
          reason: 'numbers, seed $seed',
        );

        final utc = random.nextBool();
        final day = 1 + random.nextInt(28);
        final days = 1 + random.nextInt(20);
        final minutes = random.nextInt(24 * 60);
        DateTime on(int i) => (utc ? DateTime.utc : DateTime.new)(
          2026,
          1 + seed % 12,
          day + days * i,
          minutes ~/ 60,
          minutes % 60,
        );
        final dates = [for (var i = 0; i < length; i++) on(i)];
        // A time the clocks skip that day becomes another one: such dates are
        // on no common time of day, so they are no series.
        if (dates.any((date) => date.hour * 60 + date.minute != minutes)) {
          continue;
        }
        expect(fillSeries(dates, count), [
          for (var i = 0; i < count; i++) on(length + i),
        ], reason: 'dates, seed $seed');
      }
    });
  });
}
