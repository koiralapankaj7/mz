// fillSeries: ported from mz_table's mz_fill_series_test and
// mz_fill_series_long_test, plus monthly steps by calendar month (review
// M8: Jan 15, Feb 15 went on to Mar 17).

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

void main() {
  test('numbers continue their step and precision', () {
    expect(fillSeries(['1', '2'], 3), ['3', '4', '5']);
    expect(fillSeries(['10', '20', '30'], 2), ['40', '50']);
    expect(fillSeries(['1.5', '2.0'], 2), ['2.5', '3.0']);
    expect(fillSeries(['7'], 2), ['7', '7']);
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
}
