// ValueFilter, ValueFilterParser, FieldFilter and distinctValues: ported
// from mz_table's filter tests (mz_filter_spec_test,
// mz_filter_matching_review_test, mz_table_core_test's mzCompareValues),
// plus the one date rule (review M8) and JSON written by mz_table.

import 'dart:convert';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _P = ({String name, String city, int age, DateTime joined});

final _people = <_P>[
  (name: 'Ada', city: 'Oslo', age: 36, joined: DateTime(2024, 1, 15, 9)),
  (name: 'Grace', city: 'Rome', age: 45, joined: DateTime(2024, 2)),
  (name: 'Bo', city: 'Oslo', age: 20, joined: DateTime(2024, 3, 3, 17)),
];

void main() {
  group('compareSortValues (mzCompareValues)', () {
    int compare(Object? a, Object? b) =>
        compareSortValues(a, b, caseSensitive: true);

    test('values of mixed types sort in one order, whatever order the '
        'rows come in', () {
      final values = <Object?>[
        10,
        '9',
        9.5,
        null,
        'b',
        const Duration(hours: 2),
        DateTime(2026),
        'A',
        true,
        const Duration(hours: 10),
        -3,
        '1:5',
      ];
      final sorted = [...values]..sort(compare);
      expect(sorted, [
        null,
        -3,
        9.5,
        10,
        '1:5',
        '9',
        'A',
        'b',
        DateTime(2026),
        const Duration(hours: 2),
        const Duration(hours: 10),
        true,
      ]);
      for (var shift = 1; shift < values.length; shift++) {
        final rotated = [...values.skip(shift), ...values.take(shift)]
          ..sort(compare);
        expect(rotated, sorted, reason: 'rotated by $shift');
      }
    });

    test('values of one type keep their own order', () {
      expect(compare(2, 10.5), lessThan(0));
      expect(compare('B', 'a'), lessThan(0));
      expect(
        compare(const Duration(hours: 2), const Duration(hours: 10)),
        lessThan(0),
      );
      expect(compare(false, true), lessThan(0));
      expect(compare(null, null), 0);
      expect(compare(null, 1), lessThan(0));
      expect(compare(1, 'a'), lessThan(0));
    });
  });

  group('ValueFilterParser', () {
    test('number text parses to comparisons and ranges', () {
      ValueFilter? parse(String text) => ValueFilterParser.number(text);
      expect(parse(''), isNull);
      expect(
        parse('>10'),
        const ValueFilter.compare(ValueOperator.greaterThan, 10),
      );
      expect(
        parse('<= 5'),
        const ValueFilter.compare(ValueOperator.lessOrEqual, 5),
      );
      expect(
        parse('!=3'),
        const ValueFilter.compare(ValueOperator.notEquals, 3),
      );
      expect(
        parse('<>3'),
        const ValueFilter.compare(ValueOperator.notEquals, 3),
      );
      expect(parse('5..20'), const ValueFilter.range(min: 5, max: 20));
      expect(parse('..20'), const ValueFilter.range(max: 20));
      expect(() => parse('abc'), throwsFormatException);
      expect(() => parse('..'), throwsFormatException);
      for (final text in ['>10', '<=5', '!=3', '7', '5..20', '..20', '5..']) {
        expect(ValueFilterParser.describe(parse(text)), text);
      }
      // Text that read before reads the same.
      expect(parse('1...5'), const ValueFilter.range(min: 1, max: 0.5));
    });

    test('a number parser reads grouped numbers', () {
      num? grouped(String text) => num.tryParse(text.replaceAll(',', ''));
      expect(
        ValueFilterParser.number('1,000', parse: grouped),
        const ValueFilter.compare(ValueOperator.equals, 1000),
      );
    });

    test('a number filter shows the numbers it holds, not rounded ones', () {
      for (final typed in ['>0.001', '5.449..12', '=1.5', '<-0.125', '!=7']) {
        final filter = ValueFilterParser.number(typed);
        expect(
          ValueFilterParser.number(ValueFilterParser.describe(filter)),
          filter,
          reason: typed,
        );
      }
    });

    test('date text covers whole days', () {
      final day = ValueFilterParser.date('2024-01-15')!;
      expect(day.matches(DateTime(2024, 1, 15, 23, 59)), isTrue);
      expect(day.matches(DateTime(2024, 1, 16)), isFalse);
      expect(ValueFilterParser.describe(day), '2024-01-15');
      final range = ValueFilterParser.date('2024-01-01..2024-02-01')!;
      expect(range.matches(DateTime(2024, 2, 1, 12)), isTrue);
      expect(range.matches(DateTime(2024, 2, 2)), isFalse);
      expect(ValueFilterParser.describe(range), '2024-01-01..2024-02-01');
      final after = ValueFilterParser.date('>2024-02-01')!;
      expect(after.matches(DateTime(2024, 3)), isTrue);
      expect(after.matches(DateTime(2024, 2, 1, 18)), isFalse);
      expect(after.matches(DateTime(2024)), isFalse);
      expect(ValueFilterParser.describe(after), '>2024-02-01');
    });

    test('a date that no calendar has is refused, not counted on from', () {
      for (final text in [
        '2026-02-30',
        '20260230',
        '2026-02-29',
        '2026-13-01',
        '2026-00-10',
        '2026-04-31T10:00',
        '2026-03-07T25:00',
        '>2026-02-30',
        '2026-01-01..2026-02-30',
      ]) {
        expect(
          () => ValueFilterParser.date(text),
          throwsFormatException,
          reason: text,
        );
      }
      for (final (text, day) in [
        ('2024-02-29', DateTime(2024, 2, 29)),
        ('20240229', DateTime(2024, 2, 29)),
        ('2026-12-31T23:59', DateTime(2026, 12, 31)),
        ('2026-12-31 10:30:15.5', DateTime(2026, 12, 31)),
      ]) {
        expect(
          ValueFilterParser.date(text),
          ValueFilter.compare(ValueOperator.equals, day),
          reason: text,
        );
      }
    });

    test('out-of-range years, 10-digit numbers and boundary dates never throw '
        'ArgumentError', () {
      for (final text in [
        '4155550199',
        '9001230101',
        '2757610101',
        '999999-01-01',
        '-999999-01-01',
        '+275761-01-01',
        '-271822-01-01',
        '300000-01-01',
        '584942-01-01',
        '+275760-09-14',
        '-271821-04-19',
        '+275760-09-13T01:00:00+05:00',
        '-271821-04-19T23:00:00-02:00',
        '2026-02-31',
        '2026-01-00',
        '2026-03-07T24:00',
        '4155550199..2026-01-01',
        '2026-01-01..4155550199',
        '+275761-01-01..2026-01-01',
        '999999-01-01..2026-01-01',
        '>4155550199',
        '<=999999-01-01',
      ]) {
        expect(
          () => ValueFilterParser.date(text),
          throwsFormatException,
          reason: text,
        );
      }

      // Exact UTC min/max endpoints may or may not fit in local midnight
      // depending on the host time zone, but must never throw ArgumentError.
      for (final text in [
        '+275760-09-13T00:00:00Z',
        '-271821-04-20T00:00:00Z',
      ]) {
        try {
          expect(ValueFilterParser.date(text), isNotNull, reason: text);
        } on FormatException {
          // Expected when local time zone shifts the endpoint out of range.
        }
      }

      for (final (text, day) in [
        ('2026-01-15', DateTime(2026, 1, 15)),
        ('20260115', DateTime(2026, 1, 15)),
        ('+002026-01-01', DateTime(2026)),
        ('-000100-01-01', DateTime(-100)),
        ('+275760-09-12', DateTime(275760, 9, 12)),
        ('-271821-04-21', DateTime(-271821, 4, 21)),
        ('2026-01-15T23:30:00Z', DateTime(2026, 1, 15)),
        ('2026-01-15T10:30:00+02:00', DateTime(2026, 1, 15)),
      ]) {
        expect(
          ValueFilterParser.date(text),
          ValueFilter.compare(ValueOperator.equals, day),
          reason: text,
        );
      }
    });

    test('a date range reads in a format whose dates end in a dot', () {
      const months = ['янв.', 'февр.', 'мар.'];
      String format(Object? value) => switch (value) {
        final DateTime d => '${d.day} ${months[d.month - 1]} ${d.year} г.',
        _ => '$value',
      };
      DateTime read(String text) {
        final match = RegExp(
          r'^(\d+) (\S+) (\d+) г\.$',
        ).firstMatch(text.trim());
        final month = months.indexOf(match?[2] ?? '');
        if (match == null || month < 0) {
          throw FormatException('Not a date: $text');
        }
        return DateTime(int.parse(match[3]!), month + 1, int.parse(match[1]!));
      }

      final picked = ValueFilter.range(
        min: DateTime(2026),
        max: DateTime(2026, 3, 31),
      );
      final text = ValueFilterParser.describe(picked, format: format);
      expect(text, '1 янв. 2026 г...31 мар. 2026 г.');
      expect(ValueFilterParser.date(text, parse: read), picked);
      expect(
        () => ValueFilterParser.date('1 мая 2026 г...2', parse: read),
        throwsFormatException,
      );
    });

    test('text, set and boolean filters describe themselves', () {
      expect(ValueFilterParser.text('  Oslo '), ValueFilter.contains('Oslo'));
      expect(ValueFilterParser.text(' '), isNull);
      expect(
        ValueFilterParser.describe(ValueFilter.values({'Oslo', 3, 2.5})),
        'Oslo, 3, 2.5',
      );
      expect(ValueFilterParser.describe(ValueFilter.values(const {})), '');
      String yesNo(Object? value) => switch (value) {
        true => 'Ja',
        false => 'Nein',
        _ => ValueFilterParser.formatValue(value),
      };
      expect(
        ValueFilterParser.describe(
          const ValueFilter.boolean(value: true),
          format: yesNo,
        ),
        'Ja',
      );
      expect(ValueFilterParser.describe(null), '');
    });
  });

  group('ValueFilter', () {
    test('compare and boolean filters match values', () {
      const lt = ValueFilter.compare(ValueOperator.lessThan, 10);
      expect(lt.matches(5), isTrue);
      expect(lt.matches(15), isFalse);
      expect(lt.matches(null), isFalse);
      expect(lt.matches('x'), isFalse);
      const ne = ValueFilter.compare(ValueOperator.notEquals, 10);
      expect(ne.matches(null), isTrue);
      const yes = ValueFilter.boolean(value: true);
      expect(yes.matches(true), isTrue);
      expect(yes.matches(1), isTrue);
      expect(yes.matches(0), isFalse);
      expect(yes.matches(null), isFalse);
      expect(const ValueFilter.boolean(value: false).matches(null), isTrue);
    });

    test('a range filter does not match a value of another type', () {
      const filter = ValueFilter.range(min: 5);
      expect(filter.matches('abc'), isFalse);
      expect(filter.matches(DateTime(2026)), isFalse);
      expect(filter.matches(7), isTrue);
    });

    test('text filters ignore case; blank filters', () {
      expect(ValueFilter.contains('SLO').matches('Oslo'), isTrue);
      expect(ValueFilter.contains('').matches(null), isTrue);
      expect(ValueFilter.contains('x').matches(null), isFalse);
      expect(ValueFilter.startsWith('os').matches('Oslo'), isTrue);
      expect(ValueFilter.endsWith('LO').matches('Oslo'), isTrue);
      expect(ValueFilter.endsWith('os').matches('Oslo'), isFalse);
      const blank = ValueFilter.blank();
      expect(blank.matches(null), isTrue);
      expect(blank.matches('  '), isTrue);
      expect(blank.matches(const <int>[]), isTrue);
      expect(blank.matches(0), isFalse);
      expect(const ValueFilter.notBlank().matches('x'), isTrue);
    });

    test('composites and a where test with its item', () {
      final filter = ValueFilter.all([
        const ValueFilter.range(min: 10, max: 40),
        ValueFilter.not(ValueFilter.values(const {20})),
      ]);
      expect(filter.matches(30), isTrue);
      expect(filter.matches(20), isFalse);
      expect(filter.matches(50), isFalse);
      expect(ValueFilter.all(const []).matches(1), isTrue);
      expect(ValueFilter.any(const []).matches(1), isFalse);
      final where = ValueFilter.where(
        (value, item) => (item! as _P).city == 'Oslo' && value == 36,
      );
      expect(where.matches(36, _people[0]), isTrue);
      expect(where.matches(36, _people[1]), isFalse);
    });

    test('dates are calendar dates: one rule (review M8)', () {
      final day = ValueFilterParser.date('2024-01-15')!;
      // A date-only UTC value is its own day, wherever the clock is.
      expect(day.matches(DateTime.utc(2024, 1, 15)), isTrue);
      expect(day.matches(DateTime.utc(2024, 1, 14)), isFalse);
      expect(day.matches(DateTime.utc(2024, 1, 16)), isFalse);
      // A value with a time matches by its local date.
      final local = DateTime.utc(2024, 1, 15, 12).toLocal();
      expect(day.matches(local), local.day == 15);
      final range = ValueFilterParser.date('2024-01-10..2024-01-15')!;
      expect(range.matches(DateTime.utc(2024, 1, 15)), isTrue);
      expect(range.matches(DateTime.utc(2024, 1, 10)), isTrue);
      expect(range.matches(DateTime.utc(2024, 1, 9)), isFalse);
      // An operand with a time compares as an instant.
      final at = ValueFilter.compare(
        ValueOperator.greaterThan,
        DateTime(2024, 1, 15, 12),
      );
      expect(at.matches(DateTime(2024, 1, 15, 13)), isTrue);
      expect(at.matches(DateTime(2024, 1, 15, 11)), isFalse);
    });

    test('JSON round trip', () {
      final filters = <ValueFilter>[
        ValueFilter.contains('a'),
        ValueFilter.startsWith('b'),
        ValueFilter.endsWith('c'),
        const ValueFilter.blank(),
        const ValueFilter.notBlank(),
        ValueFilter.values(const {'x', 1, null, true}),
        const ValueFilter.range(min: 1, max: 5),
        ValueFilter.range(min: DateTime(2024), max: DateTime(2024, 2)),
        const ValueFilter.compare(ValueOperator.greaterThan, 30),
        ValueFilter.compare(ValueOperator.lessThan, DateTime(2024)),
        const ValueFilter.boolean(value: false),
        ValueFilter.all([
          ValueFilter.any([ValueFilter.contains('x')]),
          const ValueFilter.not(ValueFilter.blank()),
        ]),
      ];
      for (final filter in filters) {
        final json = jsonDecode(jsonEncode(filter.toJson()));
        expect(ValueFilter.fromJson(json), filter, reason: '$filter');
      }
      bool test(Object? value, Object? item) => value == 1;
      final named = ValueFilter.where(test, name: 'one');
      expect(
        ValueFilter.fromJson(named.toJson(), names: {'one': test}),
        named,
      );
      expect(ValueFilter.fromJson(named.toJson()), isNull);
      expect(ValueFilter.where(test).toJson(), isNull);
      expect(ValueFilter.values({const Duration(seconds: 1)}).toJson(), null);
      expect(
        ValueFilter.all([ValueFilter.where(test)]).toJson(),
        isNull,
        reason: 'a part without JSON',
      );
      expect(ValueFilter.fromJson({'nope': 1}), isNull);
    });

    test("reads the JSON mz_table's saved views and highlight rules wrote", () {
      // MzTableViewState: a parsed date range ended on its day's last
      // microsecond; one day was a range of that day.
      final range = ValueFilter.fromJson({
        'minDate': DateTime(2024).toIso8601String(),
        'maxDate': DateTime(2024, 2, 1, 23, 59, 59, 999, 999).toIso8601String(),
      });
      expect(range, ValueFilterParser.date('2024-01-01..2024-02-01'));
      final day = ValueFilter.fromJson({
        'minDate': DateTime(2024, 1, 15).toIso8601String(),
        'maxDate': DateTime(
          2024,
          1,
          15,
          23,
          59,
          59,
          999,
          999,
        ).toIso8601String(),
      });
      expect(day, ValueFilterParser.date('2024-01-15'));
      expect(
        ValueFilter.fromJson({'compare': 'greaterThan', 'value': 30}),
        const ValueFilter.compare(ValueOperator.greaterThan, 30),
      );
      // MzHighlightRules conditions.
      expect(
        ValueFilter.fromJson({
          'compare': 'lessThan',
          'value': {'date': DateTime(2024).toIso8601String()},
        }),
        ValueFilter.compare(ValueOperator.lessThan, DateTime(2024)),
      );
      expect(
        ValueFilter.fromJson({
          'between': [1, 5],
        }),
        const ValueFilter.range(min: 1, max: 5),
      );
      expect(
        ValueFilter.fromJson({'blank': true}),
        const ValueFilter.blank(),
      );
      bool test(Object? value, Object? item) => true;
      expect(
        ValueFilter.fromJson({'named': 'x'}, names: {'x': test}),
        ValueFilter.where(test, name: 'x'),
      );
    });

    test('a range from JSON ends where it did', () {
      ValueFilter? read(Object? json) =>
          ValueFilter.fromJson(jsonDecode(jsonEncode(json)));
      final utc = ValueFilter.range(
        min: DateTime.utc(2024),
        max: DateTime.utc(2024, 1, 2, 23, 59, 59, 999, 999),
      );
      expect(read(utc.toJson()), utc);
      // What an older version wrote for a day of the calendar.
      final day = ValueFilter.range(
        min: DateTime(2024),
        max: DateTime(2024, 1, 2, 23, 59, 59, 999, 999),
      );
      expect(
        read(day.toJson()),
        ValueFilter.range(min: DateTime(2024), max: DateTime(2024, 1, 2)),
      );
    });
  });

  group('FieldFilter', () {
    test('filters a FilterManager by one field', () {
      final age = FieldFilter<_P>(id: 'age', valueOf: (p) => p.age);
      final manager = FilterManager<_P>(filters: [age]);
      addTearDown(manager.dispose);
      expect(manager.filter(_people), _people);
      age.replaceAll([?ValueFilterParser.number('>=30')]);
      expect(manager.filter(_people).map((p) => p.name), ['Ada', 'Grace']);
      // Several filters of one field must all pass.
      age.add(const ValueFilter.compare(ValueOperator.lessThan, 40));
      expect(manager.filter(_people).map((p) => p.name), ['Ada']);
    });

    test('a FilterSnapshot saves and restores its filters as JSON', () {
      bool oslo(Object? value, Object? item) => (item! as _P).city == 'Oslo';
      FieldFilter<_P> joined() => FieldFilter<_P>(
        id: 'joined',
        valueOf: (p) => p.joined,
        names: {'oslo': oslo},
      );
      final saved = joined();
      final manager = FilterManager<_P>(filters: [saved]);
      addTearDown(manager.dispose);
      saved.replaceAll([
        ValueFilterParser.date('2024-01-01..2024-02-01')!,
        ValueFilter.where(oslo, name: 'oslo'),
      ]);
      final json = jsonDecode(jsonEncode(manager.captureState().toJson()));

      final restored = joined();
      final other = FilterManager<_P>(filters: [restored]);
      addTearDown(other.dispose);
      other.restoreState(FilterSnapshot.fromJson(json as Map<String, dynamic>));
      expect(restored.values, saved.values);
      expect(other.filter(_people).map((p) => p.name), ['Ada']);
    });

    test('a set of values takes NaN as one of them', () {
      const values = [0 / 0, 2.0, 0 / 0, 1.0];
      final filter = ValueFilter.values({0 / 0, 2.0});
      expect(filter.matches(0 / 0), isTrue);
      expect(filter.matches(1.0), isFalse);
      expect(filter, ValueFilter.values({2.0, double.nan}));
      expect(
        filter.hashCode,
        ValueFilter.values({2.0, double.nan}).hashCode,
      );
      expect(filter, isNot(ValueFilter.values({2.0, 1.0})));
      expect(
        distinctValues(values, (v) => v, limit: 3)?.map((v) => '$v'),
        unorderedEquals(['1.0', '2.0', 'NaN']),
      );
    });

    test('value counts and distinct values for a checklist', () {
      final city = FieldFilter<_P>(id: 'city', valueOf: (p) => p.city);
      final age = FieldFilter<_P>(id: 'age', valueOf: (p) => p.age);
      final manager = FilterManager<_P>(filters: [city, age]);
      addTearDown(manager.dispose);
      city.replaceAll([
        ValueFilter.values(const {'Oslo'}),
      ]);
      age.replaceAll([const ValueFilter.range(min: 30)]);
      expect(
        manager.countValues(_people, (p) => p.city, except: 'city'),
        {'Oslo': 1, 'Rome': 1},
      );
      expect(distinctValues(_people, (p) => p.city), ['Oslo', 'Rome']);
      expect(distinctValues(_people, (p) => p.city, limit: 1), isNull);
      expect(distinctValues(_people, (p) => p.age), [20, 36, 45]);
    });
  });
}
