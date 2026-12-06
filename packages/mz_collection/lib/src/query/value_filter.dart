// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Filters over one value (a table column's cell value): text, a set of
/// values, a range, a comparison, a truth test, a named test and their
/// combinations, with typed text parsing and JSON.
library;

import 'package:meta/meta.dart';

import 'sort_manager.dart' show compareSortValues;

/// A test of a [ValueFilter.where] filter, given the value and its item.
typedef ValueTest = bool Function(Object? value, Object? item);

/// How [ValueFilter.compare] compares a value with its operand.
enum ValueOperator {
  /// Equal to the operand (`=x`).
  equals('='),

  /// Not equal to the operand (`!=x`).
  notEquals('!='),

  /// Less than the operand (`<x`).
  lessThan('<'),

  /// Less than or equal to the operand (`<=x`).
  lessOrEqual('<='),

  /// Greater than the operand (`>x`).
  greaterThan('>'),

  /// Greater than or equal to the operand (`>=x`).
  greaterOrEqual('>=');

  const ValueOperator(this.symbol);

  /// The operator as typed in a filter box.
  final String symbol;

  /// Whether a comparison result (of the value with the operand) passes.
  bool accepts(int comparison) => switch (this) {
    equals => comparison == 0,
    notEquals => comparison != 0,
    lessThan => comparison < 0,
    lessOrEqual => comparison <= 0,
    greaterThan => comparison > 0,
    greaterOrEqual => comparison >= 0,
  };
}

/// Where [ValueTextFilter] looks for its text.
enum TextMatch {
  /// Anywhere in the value's text.
  contains,

  /// At the start of the value's text.
  startsWith,

  /// At the end of the value's text.
  endsWith,
}

/// A test of one value: the value of one field of an item (a table
/// column's cell), with the item at hand for [ValueFilter.where].
///
/// Comparisons ([ValueFilter.compare], [ValueFilter.range]) take numbers
/// with numbers, text with text (ignoring case), dates with dates and other
/// [Comparable] values of one type; a value that does not compare with the
/// operand (text in a number field, a null) does not match, except for
/// [ValueOperator.notEquals].
///
/// Dates follow one rule: an operand without a time of day (midnight, in
/// local time or UTC) is a calendar date, and a value matches it by its
/// calendar date: a date-only value by its own year, month and day (so a
/// UTC date matches its own day west of Greenwich too), a value with a
/// time by its local date. An operand with a time compares as an instant.
///
/// Use it in a `FilterManager` through `FieldFilter`; save it with
/// [toJson] and read it back with [ValueFilter.fromJson].
@immutable
sealed class ValueFilter {
  const ValueFilter();

  /// The value's text contains [text], ignoring case; empty text matches
  /// every value.
  factory ValueFilter.contains(String text) = ValueTextFilter;

  /// The value's text starts with [text], ignoring case.
  factory ValueFilter.startsWith(String text) = ValueTextFilter.startsWith;

  /// The value's text ends with [text], ignoring case.
  factory ValueFilter.endsWith(String text) = ValueTextFilter.endsWith;

  /// The value is blank: null, blank text or an empty collection.
  const factory ValueFilter.blank() = ValueBlankFilter.blank;

  /// The value is not blank.
  const factory ValueFilter.notBlank() = ValueBlankFilter.notBlank;

  /// The value is one of [values].
  factory ValueFilter.values(Set<Object?> values) = ValueSetFilter;

  /// The value lies within [min]..[max], both included; a null bound is
  /// open.
  const factory ValueFilter.range({Object? min, Object? max}) =
      ValueRangeFilter;

  /// The value compares to [operand] by [operator].
  const factory ValueFilter.compare(ValueOperator operator, Object operand) =
      ValueCompareFilter;

  /// The value is truthy ([value] true) or not: `true` and non-zero
  /// numbers are true; `false`, zero and null are false.
  const factory ValueFilter.boolean({required bool value}) = ValueBoolFilter;

  /// Any [test] of the value and its item.
  ///
  /// Code has no JSON: [toJson] writes the filter only when it has a
  /// [name], and [ValueFilter.fromJson] rebuilds it from the test its
  /// `names` give under that name. Two named filters are equal when their
  /// names and tests are; unnamed ones only when identical.
  const factory ValueFilter.where(ValueTest test, {String? name}) =
      ValueWhereFilter;

  /// Every one of [filters] passes (always for an empty list).
  factory ValueFilter.all(List<ValueFilter> filters) = ValueAllFilter;

  /// At least one of [filters] passes (never for an empty list).
  factory ValueFilter.any(List<ValueFilter> filters) = ValueAnyFilter;

  /// [filter] does not pass.
  const factory ValueFilter.not(ValueFilter filter) = ValueNotFilter;

  /// The filter that [json] ([toJson] output) describes, or null when it
  /// does not read. [names] gives the tests of named [ValueFilter.where]
  /// filters; a name it does not have does not read.
  ///
  /// Also reads legacy column-filter and highlight-condition JSON formats,
  /// so saved views keep their filters.
  static ValueFilter? fromJson(
    Object? json, {
    Map<String, ValueTest> names = const {},
  }) {
    List<ValueFilter>? parts(List<Object?> json) {
      final filters = [for (final part in json) fromJson(part, names: names)];
      return filters.contains(null) ? null : filters.cast();
    }

    return switch (json) {
      {'all': final List<Object?> list} => switch (parts(list)) {
        final filters? => ValueAllFilter(filters),
        null => null,
      },
      {'any': final List<Object?> list} => switch (parts(list)) {
        final filters? => ValueAnyFilter(filters),
        null => null,
      },
      {'not': final Object? part} => switch (fromJson(part, names: names)) {
        final filter? => ValueNotFilter(filter),
        null => null,
      },
      {'where': final String name} || {'named': final String name}
          when names[name] != null =>
        ValueWhereFilter(names[name]!, name: name),
      {'contains': final String text} => ValueTextFilter(text),
      {'startsWith': final String text} => ValueTextFilter.startsWith(text),
      {'endsWith': final String text} => ValueTextFilter.endsWith(text),
      {'blank': final bool blank} =>
        blank
            ? const ValueBlankFilter.blank()
            : const ValueBlankFilter.notBlank(),
      {'values': final List<Object?> values} => ValueSetFilter(values.toSet()),
      {'minDate': final String? min, 'maxDate': final String? max}
          when (min == null || _date(min) != null) &&
              (max == null || _date(max) != null) =>
        _dateRange(_date(min), _date(max)),
      {'compare': final String name, 'date': final String date}
          when _operators[name] != null && _date(date) != null =>
        ValueCompareFilter(_operators[name]!, _date(date)!),
      {'compare': final String name, 'value': final Object value}
          when _operators[name] != null && _operand(value) != null =>
        ValueCompareFilter(_operators[name]!, _operand(value)!),
      {'between': [final Object? min, final Object? max]}
          when _operand(min) != null && _operand(max) != null =>
        ValueRangeFilter(min: _operand(min), max: _operand(max)),
      {'boolean': final bool value} => ValueBoolFilter(value: value),
      {'min': final Object? min, 'max': final Object? max}
          when _isJsonValue(min) && _isJsonValue(max) =>
        ValueRangeFilter(min: min, max: max),
      _ => null,
    };
  }

  /// Whether [value] (of [item]) passes.
  bool matches(Object? value, [Object? item]);

  /// This filter as JSON, or null when it has none: an unnamed
  /// [ValueFilter.where] filter, or values that are not JSON (other than
  /// dates).
  Map<String, Object?>? toJson();

  static final Map<String, ValueOperator> _operators = ValueOperator.values
      .asNameMap();
}

/// The filter of [ValueFilter.contains], [ValueFilter.startsWith] and
/// [ValueFilter.endsWith].
final class ValueTextFilter extends ValueFilter {
  /// Matches values whose text contains [text].
  ValueTextFilter(this.text)
    : match = TextMatch.contains,
      _needle = text.toLowerCase(),
      _needleIsAscii = _isAscii(text);

  /// Matches values whose text starts with [text].
  ValueTextFilter.startsWith(this.text)
    : match = TextMatch.startsWith,
      _needle = text.toLowerCase(),
      _needleIsAscii = _isAscii(text);

  /// Matches values whose text ends with [text].
  ValueTextFilter.endsWith(this.text)
    : match = TextMatch.endsWith,
      _needle = text.toLowerCase(),
      _needleIsAscii = _isAscii(text);

  /// The text looked for.
  final String text;

  /// Where it is looked for.
  final TextMatch match;

  /// [text] lowercased once, not per value.
  final String _needle;

  /// Whether [_needle] is pure ASCII.
  final bool _needleIsAscii;

  @override
  bool matches(Object? value, [Object? item]) {
    if (_needle.isEmpty) return true;
    if (value == null) return false;
    final haystack = value is String ? value : value.toString();
    if (!_needleIsAscii) {
      final lower = haystack.toLowerCase();
      return switch (match) {
        TextMatch.contains => lower.contains(_needle),
        TextMatch.startsWith => lower.startsWith(_needle),
        TextMatch.endsWith => lower.endsWith(_needle),
      };
    }
    return switch (match) {
      TextMatch.contains => _containsAsciiIgnoreCase(haystack, _needle),
      TextMatch.startsWith => _startsWithAsciiIgnoreCase(haystack, _needle),
      TextMatch.endsWith => _endsWithAsciiIgnoreCase(haystack, _needle),
    };
  }

  @override
  Map<String, Object?> toJson() => {match.name: text};

  @override
  bool operator ==(Object other) =>
      other is ValueTextFilter && other.match == match && other.text == text;

  @override
  int get hashCode => Object.hash(match, text);

  @override
  String toString() => 'ValueFilter.${match.name}("$text")';
}

/// The filter of [ValueFilter.blank] and [ValueFilter.notBlank].
final class ValueBlankFilter extends ValueFilter {
  /// Matches blank values.
  const ValueBlankFilter.blank() : blank = true;

  /// Matches values that are not blank.
  const ValueBlankFilter.notBlank() : blank = false;

  /// Whether blank values pass (or the others).
  final bool blank;

  @override
  bool matches(Object? value, [Object? item]) =>
      switch (value) {
        null => true,
        final String text => text.trim().isEmpty,
        final Iterable<Object?> values => values.isEmpty,
        _ => false,
      } ==
      blank;

  @override
  Map<String, Object?> toJson() => {'blank': blank};

  @override
  bool operator ==(Object other) =>
      other is ValueBlankFilter && other.blank == blank;

  @override
  int get hashCode => Object.hash(ValueBlankFilter, blank);

  @override
  String toString() => blank ? 'ValueFilter.blank()' : 'ValueFilter.notBlank()';
}

/// The filter of [ValueFilter.values].
final class ValueSetFilter extends ValueFilter {
  /// Matches any of [values].
  ValueSetFilter(Set<Object?> values) : values = Set.unmodifiable(values);

  /// The values that pass.
  final Set<Object?> values;

  @override
  bool matches(Object? value, [Object? item]) => values.contains(value);

  @override
  Map<String, Object?>? toJson() => values.every(_isJsonValue)
      ? {
          'values': [...values],
        }
      : null;

  @override
  bool operator ==(Object other) =>
      other is ValueSetFilter &&
      other.values.length == values.length &&
      other.values.containsAll(values);

  @override
  int get hashCode => Object.hashAllUnordered(values);

  @override
  String toString() => 'ValueFilter.values($values)';
}

/// The filter of [ValueFilter.range].
final class ValueRangeFilter extends ValueFilter {
  /// Matches values from [min] to [max].
  const ValueRangeFilter({this.min, this.max});

  /// The lowest value that passes; null leaves the range open below.
  final Object? min;

  /// The highest value that passes; null leaves the range open above.
  final Object? max;

  /// Whether [value] lies within the range; a value that does not compare
  /// with a bound does not.
  @override
  bool matches(Object? value, [Object? item]) {
    if (value == null) return false;
    if (min case final low?) {
      final comparison = compareToOperand(value, low);
      if (comparison == null || comparison < 0) return false;
    }
    if (max case final high?) {
      final comparison = compareToOperand(value, high);
      if (comparison == null || comparison > 0) return false;
    }
    return min != null || max != null || value is Comparable<Object>;
  }

  @override
  Map<String, Object?>? toJson() => switch ((min, max)) {
    (final DateTime? low, final DateTime? high) => {
      'minDate': low?.toIso8601String(),
      'maxDate': high?.toIso8601String(),
    },
    (final low, final high) when _isJsonValue(low) && _isJsonValue(high) => {
      'min': low,
      'max': high,
    },
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is ValueRangeFilter && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(ValueRangeFilter, min, max);

  @override
  String toString() => 'ValueFilter.range($min..$max)';
}

/// The filter of [ValueFilter.compare].
final class ValueCompareFilter extends ValueFilter {
  /// Matches values that compare to [operand] by [operator].
  const ValueCompareFilter(this.operator, this.operand);

  /// How the value must compare to [operand].
  final ValueOperator operator;

  /// The operand the values are compared to.
  final Object operand;

  @override
  bool matches(Object? value, [Object? item]) {
    final comparison = value == null ? null : compareToOperand(value, operand);
    if (comparison == null) return operator == ValueOperator.notEquals;
    return operator.accepts(comparison);
  }

  @override
  Map<String, Object?>? toJson() => switch (operand) {
    final DateTime date => {
      'compare': operator.name,
      'date': date.toIso8601String(),
    },
    final value when _isJsonValue(value) => {
      'compare': operator.name,
      'value': value,
    },
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is ValueCompareFilter &&
      other.operator == operator &&
      other.operand == operand;

  @override
  int get hashCode => Object.hash(operator, operand);

  @override
  String toString() => 'ValueFilter.compare(${operator.symbol} $operand)';
}

/// The filter of [ValueFilter.boolean].
final class ValueBoolFilter extends ValueFilter {
  /// Matches values whose truth is [value].
  const ValueBoolFilter({required this.value});

  /// Whether truthy values pass (true) or falsy ones (false).
  final bool value;

  @override
  bool matches(Object? value, [Object? item]) =>
      switch (value) {
        final bool b => b,
        final num n => n != 0,
        _ => false,
      } ==
      this.value;

  @override
  Map<String, Object?> toJson() => {'boolean': value};

  @override
  bool operator ==(Object other) =>
      other is ValueBoolFilter && other.value == value;

  @override
  int get hashCode => Object.hash(ValueBoolFilter, value);

  @override
  String toString() => 'ValueFilter.boolean($value)';
}

/// The filter of [ValueFilter.where].
final class ValueWhereFilter extends ValueFilter {
  /// Matches values that pass [test]; saved under [name] when given.
  const ValueWhereFilter(this.test, {this.name});

  /// The test.
  final ValueTest test;

  /// The name [toJson] writes and [ValueFilter.fromJson] reads back.
  final String? name;

  @override
  bool matches(Object? value, [Object? item]) => test(value, item);

  @override
  Map<String, Object?>? toJson() => switch (name) {
    final name? => {'where': name},
    null => null,
  };

  // Unnamed filters keep identity equality.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (name != null &&
          other is ValueWhereFilter &&
          other.name == name &&
          other.test == test);

  @override
  int get hashCode =>
      name == null ? identityHashCode(this) : Object.hash(name, test);

  @override
  String toString() => 'ValueFilter.where(${name ?? test})';
}

/// The filter of [ValueFilter.all].
final class ValueAllFilter extends ValueFilter {
  /// Matches values that pass every one of [filters].
  ValueAllFilter(List<ValueFilter> filters)
    : filters = List.unmodifiable(filters);

  /// The filters that must all pass.
  final List<ValueFilter> filters;

  @override
  bool matches(Object? value, [Object? item]) {
    for (final filter in filters) {
      if (!filter.matches(value, item)) return false;
    }
    return true;
  }

  @override
  Map<String, Object?>? toJson() => switch (_partsToJson(filters)) {
    final parts? => {'all': parts},
    null => null,
  };

  @override
  bool operator ==(Object other) =>
      other is ValueAllFilter && _listEquals(other.filters, filters);

  @override
  int get hashCode => Object.hash(ValueAllFilter, Object.hashAll(filters));

  @override
  String toString() => 'ValueFilter.all($filters)';
}

/// The filter of [ValueFilter.any].
final class ValueAnyFilter extends ValueFilter {
  /// Matches values that pass one of [filters].
  ValueAnyFilter(List<ValueFilter> filters)
    : filters = List.unmodifiable(filters);

  /// The filters of which one must pass.
  final List<ValueFilter> filters;

  @override
  bool matches(Object? value, [Object? item]) {
    for (final filter in filters) {
      if (filter.matches(value, item)) return true;
    }
    return false;
  }

  @override
  Map<String, Object?>? toJson() => switch (_partsToJson(filters)) {
    final parts? => {'any': parts},
    null => null,
  };

  @override
  bool operator ==(Object other) =>
      other is ValueAnyFilter && _listEquals(other.filters, filters);

  @override
  int get hashCode => Object.hash(ValueAnyFilter, Object.hashAll(filters));

  @override
  String toString() => 'ValueFilter.any($filters)';
}

/// The filter of [ValueFilter.not].
final class ValueNotFilter extends ValueFilter {
  /// Matches values that do not pass [filter].
  const ValueNotFilter(this.filter);

  /// The filter that must fail.
  final ValueFilter filter;

  @override
  bool matches(Object? value, [Object? item]) => !filter.matches(value, item);

  @override
  Map<String, Object?>? toJson() => switch (filter.toJson()) {
    final part? => {'not': part},
    null => null,
  };

  @override
  bool operator ==(Object other) =>
      other is ValueNotFilter && other.filter == filter;

  @override
  int get hashCode => Object.hash(ValueNotFilter, filter);

  @override
  String toString() => 'ValueFilter.not($filter)';
}

/// Turns the text typed in a filter box into a [ValueFilter] and back.
///
/// Number and date input accepts `>x`, `>=x`, `<x`, `<=x`, `=x`, `!=x` (or
/// `<>x`), ranges `a..b` (open ends `..b`, `a..`) and a plain value (a
/// number equals it, a date matches its whole day). Dates are calendar
/// dates ([ValueFilter]'s date rule): the typed date's time of day is
/// dropped.
abstract final class ValueFilterParser {
  /// A case-insensitive contains filter of [input]; null when blank.
  static ValueFilter? text(String input) {
    final trimmed = input.trim();
    return trimmed.isEmpty ? null : ValueTextFilter(trimmed);
  }

  /// The number filter [input] describes, or null when blank. [parse]
  /// reads a number (`num.tryParse` when null; pass a locale-aware one).
  /// Throws a [FormatException] when a number does not read.
  static ValueFilter? number(
    String input, {
    num? Function(String text)? parse,
  }) => _parse(
    input,
    (text) =>
        (parse ?? num.tryParse)(text) ??
        (throw FormatException('Not a number: $text')),
  );

  /// The date filter [input] describes, or null when blank. [parse] reads
  /// a date (`DateTime.tryParse`, ISO `yyyy-MM-dd`, when null). Throws a
  /// [FormatException] when a date does not read.
  static ValueFilter? date(
    String input, {
    DateTime? Function(String text)? parse,
  }) => _parse(input, (text) {
    final date =
        (parse ?? DateTime.tryParse)(text) ??
        (throw FormatException('Not a date: $text'));
    return DateTime(date.year, date.month, date.day);
  });

  /// The text a filter box shows for [filter], the inverse of [text],
  /// [number] and [date]: values joined by commas, booleans and operands
  /// through [format] ([formatValue] when null); empty for null or a
  /// filter these do not describe.
  static String describe(
    ValueFilter? filter, {
    String Function(Object? value)? format,
  }) {
    final show = format ?? formatValue;
    return switch (filter) {
      ValueTextFilter(:final text) => text,
      ValueCompareFilter(operator: ValueOperator.equals, :final operand) =>
        show(
          operand,
        ),
      ValueCompareFilter(:final operator, :final operand) =>
        '${operator.symbol}${show(operand)}',
      ValueRangeFilter(:final min, :final max) =>
        '${min == null ? '' : show(min)}..${max == null ? '' : show(max)}',
      ValueSetFilter(:final values) => values.map(show).join(', '),
      ValueBoolFilter(:final value) => show(value),
      _ => '',
    };
  }

  /// [value] as [describe] shows it by default: a date-only date as
  /// `yyyy-MM-dd`, another date in ISO 8601, a whole double without its
  /// `.0`, anything else by `toString()` (null as empty text).
  static String formatValue(Object? value) => switch (value) {
    null => '',
    final DateTime date when isDateOnly(date) =>
      '${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}',
    final DateTime date => date.toIso8601String(),
    final double n
        when n.isFinite &&
            n == n.truncateToDouble() &&
            n.abs() <= 9007199254740992 =>
      '${n.toInt()}',
    _ => '$value',
  };

  static ValueFilter? _parse(String input, Object Function(String) operand) {
    final text = input.trim();
    if (text.isEmpty) return null;
    var split = text.indexOf('..');
    if (split >= 0) {
      // A format may end its dates in a dot (`16 окт. 1940 г.`): the range
      // splits at the first `..` both of whose sides read.
      FormatException? error;
      while (split >= 0) {
        final low = text.substring(0, split).trim();
        final high = text.substring(split + 2).trim();
        if (low.isEmpty && high.isEmpty) {
          throw FormatException('Empty range: $text');
        }
        try {
          return ValueRangeFilter(
            min: low.isEmpty ? null : operand(low),
            max: high.isEmpty ? null : operand(high),
          );
        } on FormatException catch (e) {
          error ??= e;
          split = text.indexOf('..', split + 1);
        }
      }
      throw error!;
    }
    if (text.startsWith('<>')) {
      return ValueCompareFilter(
        ValueOperator.notEquals,
        operand(text.substring(2).trim()),
      );
    }
    for (final operator in _bySymbolLength) {
      if (text.startsWith(operator.symbol)) {
        final value = operand(text.substring(operator.symbol.length).trim());
        return ValueCompareFilter(operator, value);
      }
    }
    return ValueCompareFilter(ValueOperator.equals, operand(text));
  }

  /// Longest symbols first, so `<=` is not read as `<`.
  static final List<ValueOperator> _bySymbolLength = [...ValueOperator.values]
    ..sort((a, b) => b.symbol.length - a.symbol.length);
}

/// The distinct values [valueOf] reads from [items], in sort order
/// ([compareSortValues], case-sensitive), or null when there are more than
/// [limit]: the values of a value checklist. Count them with
/// `FilterManager.countValues`.
List<Object?>? distinctValues<T>(
  Iterable<T> items,
  Object? Function(T item) valueOf, {
  int limit = 200,
}) {
  final distinct = <Object?>{};
  for (final item in items) {
    distinct.add(valueOf(item));
    if (distinct.length > limit) return null;
  }
  return distinct.toList()
    ..sort((a, b) => compareSortValues(a, b, caseSensitive: true));
}

/// [value] compared to [operand]: numbers by value, text ignoring case,
/// dates by [ValueFilter]'s date rule, other [Comparable]s of one type by
/// `compareTo`; null when they do not compare.
@internal
int? compareToOperand(Object value, Object operand) {
  if (value is num && operand is num) {
    if (value.isNaN || operand.isNaN) return null;
    return value.compareTo(operand);
  }
  if (value is String && operand is String) {
    return compareSortValues(value, operand);
  }
  if (value is DateTime && operand is DateTime) {
    return isDateOnly(operand)
        ? calendarDay(value).compareTo(calendarDay(operand))
        : value.compareTo(operand);
  }
  if (value is Comparable<Object> && value.runtimeType == operand.runtimeType) {
    return value.compareTo(operand);
  }
  return null;
}

/// Whether [date] has no time of day: a calendar date.
@internal
bool isDateOnly(DateTime date) =>
    date.hour == 0 &&
    date.minute == 0 &&
    date.second == 0 &&
    date.millisecond == 0 &&
    date.microsecond == 0;

/// Days since 1970-01-01 for the proleptic Gregorian calendar date
/// ([year], [month], [day]), computed with pure integer arithmetic.
@internal
int civilDayNumber(int year, int month, int day) {
  final y = month <= 2 ? year - 1 : year;
  final era = (y >= 0 ? y : y - 399) ~/ 400;
  final yoe = y - era * 400;
  final doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) ~/ 5 + day - 1;
  final doe = yoe * 365 + yoe ~/ 4 - yoe ~/ 100 + doy;
  return era * 146097 + doe - 719468;
}

/// The calendar date of [date] as a day number (days since 1970-01-01): a
/// date-only date's own date, another's local date. The one date rule of
/// filters, highlight rules and fill series.
@internal
int calendarDay(DateTime date) {
  final day = isDateOnly(date) ? date : date.toLocal();
  return civilDayNumber(day.year, day.month, day.day);
}

bool _isAscii(String text) {
  for (var i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) >= 0x80) return false;
  }
  return true;
}

bool _containsAsciiIgnoreCase(String haystack, String needleLower) {
  final nLen = needleLower.length;
  final hLen = haystack.length;
  if (hLen < nLen) {
    for (var i = 0; i < hLen; i++) {
      if (haystack.codeUnitAt(i) >= 0x80) {
        return haystack.toLowerCase().contains(needleLower);
      }
    }
    return false;
  }
  final first = needleLower.codeUnitAt(0);
  final lastStart = hLen - nLen;
  for (var i = 0; i < hLen; i++) {
    var c = haystack.codeUnitAt(i);
    if (c >= 0x80) return haystack.toLowerCase().contains(needleLower);
    if (i > lastStart) continue;
    if (c >= 0x41 && c <= 0x5A) c |= 0x20;
    if (c != first) continue;
    var j = 1;
    for (; j < nLen; j++) {
      var hc = haystack.codeUnitAt(i + j);
      if (hc >= 0x80) return haystack.toLowerCase().contains(needleLower);
      if (hc >= 0x41 && hc <= 0x5A) hc |= 0x20;
      if (hc != needleLower.codeUnitAt(j)) break;
    }
    if (j == nLen) return true;
  }
  return false;
}

bool _startsWithAsciiIgnoreCase(String haystack, String needleLower) {
  final nLen = needleLower.length;
  final hLen = haystack.length;
  if (hLen < nLen) {
    for (var i = 0; i < hLen; i++) {
      if (haystack.codeUnitAt(i) >= 0x80) {
        return haystack.toLowerCase().startsWith(needleLower);
      }
    }
    return false;
  }
  for (var i = 0; i < nLen; i++) {
    var c = haystack.codeUnitAt(i);
    if (c >= 0x80) return haystack.toLowerCase().startsWith(needleLower);
    if (c >= 0x41 && c <= 0x5A) c |= 0x20;
    if (c != needleLower.codeUnitAt(i)) return false;
  }
  return true;
}

bool _endsWithAsciiIgnoreCase(String haystack, String needleLower) {
  final nLen = needleLower.length;
  final hLen = haystack.length;
  if (hLen < nLen) {
    for (var i = 0; i < hLen; i++) {
      if (haystack.codeUnitAt(i) >= 0x80) {
        return haystack.toLowerCase().endsWith(needleLower);
      }
    }
    return false;
  }
  final offset = hLen - nLen;
  for (var i = nLen - 1; i >= 0; i--) {
    var c = haystack.codeUnitAt(offset + i);
    if (c >= 0x80) return haystack.toLowerCase().endsWith(needleLower);
    if (c >= 0x41 && c <= 0x5A) c |= 0x20;
    if (c != needleLower.codeUnitAt(i)) return false;
  }
  return true;
}

/// A date range read from JSON. mz_table wrote a day's end as its last
/// microsecond: such a bound is read as its calendar date, and a range of
/// one day as an equals filter, as the parser writes them now.
ValueFilter _dateRange(DateTime? min, DateTime? max) {
  if (max == null ||
      max.hour != 23 ||
      max.minute != 59 ||
      max.second != 59 ||
      max.millisecond != 999 ||
      max.microsecond != 999) {
    return ValueRangeFilter(min: min, max: max);
  }
  final day = DateTime(max.year, max.month, max.day);
  return min == day
      ? ValueCompareFilter(ValueOperator.equals, day)
      : ValueRangeFilter(min: min, max: day);
}

DateTime? _date(Object? json) =>
    json is String ? DateTime.tryParse(json) : null;

/// An operand in highlight-condition JSON: a JSON value or `{'date': iso}`.
Object? _operand(Object? json) => switch (json) {
  {'date': final String date} => DateTime.tryParse(date),
  final String _ || final num _ || final bool _ => json,
  _ => null,
};

/// Whether [value] is a JSON value: JSON has no infinities or NaN.
bool _isJsonValue(Object? value) =>
    value == null ||
    value is String ||
    (value is num && value.isFinite) ||
    value is bool;

List<Map<String, Object?>>? _partsToJson(List<ValueFilter> filters) {
  final parts = [for (final part in filters) part.toJson()];
  return parts.contains(null) ? null : parts.cast();
}

bool _listEquals(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
