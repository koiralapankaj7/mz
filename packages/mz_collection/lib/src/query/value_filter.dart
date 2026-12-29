// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Typed value filters, expression parser, and distinct-value extraction for
/// single-field predicates.
///
/// @docImport 'filter_manager.dart';
library;

import 'dart:collection';

import 'package:meta/meta.dart';

import 'sort_manager.dart' show compareSortValues;

/// Predicate signature for [ValueFilter.where], receiving the field [value]
/// and its owning [item].
typedef ValueTest = bool Function(Object? value, Object? item);

/// Comparison operator used by [ValueFilter.compare].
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

  /// Operator symbol as typed in a filter expression.
  final String symbol;

  /// Returns whether a three-way [comparison] result satisfies this operator.
  bool accepts(int comparison) => switch (this) {
    equals => comparison == 0,
    notEquals => comparison != 0,
    lessThan => comparison < 0,
    lessOrEqual => comparison <= 0,
    greaterThan => comparison > 0,
    greaterOrEqual => comparison >= 0,
  };
}

/// Substring match position used by [ValueTextFilter].
enum TextMatch {
  /// Matches anywhere within the value's text.
  contains,

  /// Matches at the beginning of the value's text.
  startsWith,

  /// Matches at the end of the value's text.
  endsWith,
}

/// Sealed predicate evaluated against a single field value (and optionally its
/// owning domain item for [ValueFilter.where]).
///
/// Comparisons ([ValueFilter.compare] and [ValueFilter.range]) compare numbers
/// with numbers, strings case-insensitively, dates with dates, and matching
/// [Comparable] types. Values that cannot be compared against the operand (for
/// example `null` or mismatched types) fail to match except for
/// [ValueOperator.notEquals].
///
/// Date operands without a time of day (midnight in local time or UTC) match
/// by calendar date: date-only values match their own year/month/day, while
/// timestamp values match their local calendar date. Operands with a non-zero
/// time of day compare as exact instants.
///
/// Integrates with [FilterManager] through [FieldFilter], serializes via
/// [toJson], and deserializes via [ValueFilter.fromJson].
///
/// ```dart
/// final filter = ValueFilter.all([
///   const ValueFilter.compare(ValueOperator.greaterOrEqual, 100),
///   const ValueFilter.range(max: 500),
/// ]);
/// filter.matches(250); // true
/// ```
///
/// See also:
///
/// * [ValueFilterParser], which parses typed filter-box strings into
///   [ValueFilter] instances and formats them back.
/// * [FieldFilter], which applies a [ValueFilter] to a field inside a
///   [FilterManager].
@immutable
sealed class ValueFilter {
  /// Creates a [ValueFilter] for const subclasses.
  const ValueFilter();

  /// Creates a case-insensitive substring filter matching values containing
  /// [text].
  ///
  /// Empty [text] matches every value.
  factory ValueFilter.contains(String text) = ValueTextFilter;

  /// Creates a case-insensitive prefix filter matching values starting with
  /// [text].
  factory ValueFilter.startsWith(String text) = ValueTextFilter.startsWith;

  /// Creates a case-insensitive suffix filter matching values ending with
  /// [text].
  factory ValueFilter.endsWith(String text) = ValueTextFilter.endsWith;

  /// Creates a filter matching blank values (`null`, whitespace-only strings,
  /// or empty iterables).
  const factory ValueFilter.blank() = ValueBlankFilter.blank;

  /// Creates a filter matching non-blank values.
  const factory ValueFilter.notBlank() = ValueBlankFilter.notBlank;

  /// Creates a membership filter matching any value contained in [values].
  factory ValueFilter.values(Set<Object?> values) = ValueSetFilter;

  /// Creates an inclusive range filter matching values between [min] and
  /// [max].
  ///
  /// A `null` bound leaves that side open.
  const factory ValueFilter.range({Object? min, Object? max}) =
      ValueRangeFilter;

  /// Creates a comparison filter testing values against [operand] using
  /// [operator].
  const factory ValueFilter.compare(ValueOperator operator, Object operand) =
      ValueCompareFilter;

  /// Creates a truthiness filter matching truthy values when [value] is `true`
  /// or falsy values when [value] is `false`.
  ///
  /// `true` and non-zero numbers are truthy; `false`, `0`, `null`, and other
  /// values are falsy.
  const factory ValueFilter.boolean({required bool value}) = ValueBoolFilter;

  /// Creates a custom predicate filter delegating to [test].
  ///
  /// [toJson] serializes this filter only when [name] is non-`null`, and
  /// [ValueFilter.fromJson] reconstructs it from its `names` lookup table.
  /// Named filters compare equal by [name] and [test]; unnamed filters compare
  /// by identity.
  const factory ValueFilter.where(ValueTest test, {String? name}) =
      ValueWhereFilter;

  /// Creates a conjunction filter requiring every filter in [filters] to pass.
  ///
  /// An empty [filters] list matches every value.
  factory ValueFilter.all(List<ValueFilter> filters) = ValueAllFilter;

  /// Creates a disjunction filter requiring at least one filter in [filters]
  /// to pass.
  ///
  /// An empty [filters] list matches no values.
  factory ValueFilter.any(List<ValueFilter> filters) = ValueAnyFilter;

  /// Creates a negation filter matching values for which [filter] returns
  /// `false`.
  const factory ValueFilter.not(ValueFilter filter) = ValueNotFilter;

  /// Deserializes a [ValueFilter] from [json] produced by [toJson], or returns
  /// `null` when [json] is unrecognized.
  ///
  /// [names] maps serialized names back to [ValueTest] functions for named
  /// [ValueFilter.where] filters; unknown names return `null`. Also accepts
  /// legacy column-filter and highlight-condition JSON formats.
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

  /// Returns whether [value] (optionally alongside its owning [item]) matches
  /// this filter.
  bool matches(Object? value, [Object? item]);

  /// Serializes this filter to a JSON map, or returns `null` when it cannot be
  /// represented as JSON (such as an unnamed [ValueFilter.where] filter or
  /// non-JSON operands other than [DateTime]).
  Map<String, Object?>? toJson();

  static final Map<String, ValueOperator> _operators = ValueOperator.values
      .asNameMap();
}

/// A [ValueFilter] performing case-insensitive substring matching.
final class ValueTextFilter extends ValueFilter {
  /// Creates a [ValueTextFilter] matching values whose text contains [text].
  ValueTextFilter(this.text)
    : match = TextMatch.contains,
      _needle = text.toLowerCase(),
      _needleIsAscii = _isAscii(text);

  /// Creates a [ValueTextFilter] matching values whose text starts with
  /// [text].
  ValueTextFilter.startsWith(this.text)
    : match = TextMatch.startsWith,
      _needle = text.toLowerCase(),
      _needleIsAscii = _isAscii(text);

  /// Creates a [ValueTextFilter] matching values whose text ends with [text].
  ValueTextFilter.endsWith(this.text)
    : match = TextMatch.endsWith,
      _needle = text.toLowerCase(),
      _needleIsAscii = _isAscii(text);

  /// Substring matched against each value's text.
  final String text;

  /// Position mode controlling where [text] must appear.
  final TextMatch match;

  // Lowercased text computed once at construction.
  final String _needle;

  // Whether _needle contains only ASCII code units.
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

/// A [ValueFilter] matching blank or non-blank values.
final class ValueBlankFilter extends ValueFilter {
  /// Creates a [ValueBlankFilter] matching blank values.
  const ValueBlankFilter.blank() : blank = true;

  /// Creates a [ValueBlankFilter] matching non-blank values.
  const ValueBlankFilter.notBlank() : blank = false;

  /// Whether blank values match (`true`) or non-blank values match (`false`).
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

/// Whether [a] and [b] are one entry in a list of values: `==`, and NaN is one
/// too.
@internal
bool isSameValue(Object? a, Object? b) =>
    a == b || a is double && b is double && a.isNaN && b.isNaN;

/// The hash code that goes with [isSameValue].
@internal
int valueHash(Object? value) =>
    value is double && value.isNaN ? 0 : value.hashCode;

/// A [ValueFilter] matching membership in a fixed set of [values].
final class ValueSetFilter extends ValueFilter {
  /// Creates a [ValueSetFilter] matching any value contained in [values].
  ///
  /// Values are compared with `==`, and NaN equals NaN.
  ValueSetFilter(Set<Object?> values)
    : values = UnmodifiableSetView(
        LinkedHashSet(equals: isSameValue, hashCode: valueHash)..addAll(values),
      );

  /// Unmodifiable set of accepted values.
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
  int get hashCode => Object.hashAllUnordered(values.map(valueHash));

  @override
  String toString() => 'ValueFilter.values($values)';
}

/// A [ValueFilter] matching values within an inclusive `[min, max]` range.
final class ValueRangeFilter extends ValueFilter {
  /// Creates a [ValueRangeFilter] bounded inclusively by [min] and [max].
  const ValueRangeFilter({this.min, this.max});

  /// Inclusive lower bound, or `null` when unbounded below.
  final Object? min;

  /// Inclusive upper bound, or `null` when unbounded above.
  final Object? max;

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

/// A [ValueFilter] comparing values against [operand] via [operator].
final class ValueCompareFilter extends ValueFilter {
  /// Creates a [ValueCompareFilter] comparing values to [operand] using
  /// [operator].
  const ValueCompareFilter(this.operator, this.operand);

  /// Comparison operator applied between the tested value and [operand].
  final ValueOperator operator;

  /// Target operand compared against each tested value.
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

/// A [ValueFilter] matching values by boolean truthiness.
final class ValueBoolFilter extends ValueFilter {
  /// Creates a [ValueBoolFilter] matching values whose truthiness equals
  /// [value].
  const ValueBoolFilter({required this.value});

  /// Whether truthy values pass (`true`) or falsy values pass (`false`).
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

/// A [ValueFilter] delegating evaluation to a custom [ValueTest] callback.
final class ValueWhereFilter extends ValueFilter {
  /// Creates a [ValueWhereFilter] running [test], optionally registered for
  /// JSON serialization under [name].
  const ValueWhereFilter(this.test, {this.name});

  /// Predicate callback called for each value and item.
  final ValueTest test;

  /// Optional registry name written by [toJson] and resolved by
  /// [ValueFilter.fromJson].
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

/// A [ValueFilter] requiring every filter in [filters] to match.
final class ValueAllFilter extends ValueFilter {
  /// Creates a [ValueAllFilter] matching values that pass every filter in
  /// [filters].
  ValueAllFilter(List<ValueFilter> filters)
    : filters = List.unmodifiable(filters);

  /// Unmodifiable list of filters that must all pass.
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

/// A [ValueFilter] requiring at least one filter in [filters] to match.
final class ValueAnyFilter extends ValueFilter {
  /// Creates a [ValueAnyFilter] matching values that pass at least one filter
  /// in [filters].
  ValueAnyFilter(List<ValueFilter> filters)
    : filters = List.unmodifiable(filters);

  /// Unmodifiable list of filters of which at least one must pass.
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

/// A [ValueFilter] negating another [ValueFilter].
final class ValueNotFilter extends ValueFilter {
  /// Creates a [ValueNotFilter] matching values rejected by [filter].
  const ValueNotFilter(this.filter);

  /// Inner filter whose result is negated.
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

/// Parses typed filter-box expressions into [ValueFilter]s and formats them
/// back to human-readable text.
///
/// Numeric and date expressions accept comparison prefixes (`>x`, `>=x`, `<x`,
/// `<=x`, `=x`, `!=x`, `<>x`), inclusive ranges (`a..b`, `..b`, `a..`), and
/// bare values (exact equality for numbers, calendar-day equality for dates).
///
/// ```dart
/// final filter = ValueFilterParser.number('10..50');
/// final text = ValueFilterParser.describe(filter); // '10..50'
/// ```
///
/// See also:
///
/// * [ValueFilter], which defines the predicate hierarchy produced by this
///   parser.
abstract final class ValueFilterParser {
  /// Parses [input] into a case-insensitive [ValueFilter.contains] filter, or
  /// returns `null` when [input] is blank.
  static ValueFilter? text(String input) {
    final trimmed = input.trim();
    return trimmed.isEmpty ? null : ValueTextFilter(trimmed);
  }

  /// Parses numeric filter expression [input] into a [ValueFilter], or returns
  /// `null` when [input] is blank.
  ///
  /// Uses [parse] to decode individual numbers (defaulting to [num.tryParse]
  /// when `null`). Throws a [FormatException] when an operand cannot be parsed.
  static ValueFilter? number(
    String input, {
    num? Function(String text)? parse,
  }) => _parse(
    input,
    (text) =>
        (parse ?? num.tryParse)(text) ??
        (throw FormatException('Not a number: $text')),
  );

  /// Parses date filter expression [input] into a [ValueFilter], or returns
  /// `null` when [input] is blank.
  ///
  /// Uses [parse] to decode individual dates (defaulting to the ISO 8601 dates
  /// that [DateTime.tryParse] reads when `null`) and normalizes parsed dates to
  /// calendar days. Throws a [FormatException] when an operand cannot be parsed
  /// or, without [parse], names a day that does not exist, such as
  /// `2026-02-30`.
  static ValueFilter? date(
    String input, {
    DateTime? Function(String text)? parse,
  }) => _parse(input, (text) {
    final date =
        (parse ?? readIsoDate)(text) ??
        (throw FormatException('Not a date: $text'));
    return _localCalendarDay(date) ??
        (throw FormatException('Not a date: $text'));
  });

  /// Formats [filter] back into filter-box text (the inverse of [text],
  /// [number], and [date]).
  ///
  /// Formats operands using [format] (defaulting to [formatValue] when `null`).
  /// Returns an empty string for `null` or composite filter types that have no
  /// single-box text representation.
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

  /// Formats [value] using the default representation for [describe].
  ///
  /// Formats date-only [DateTime] values as `yyyy-MM-dd`, other [DateTime]
  /// values as ISO 8601 strings, whole finite `double`s without `.0`, `null`
  /// as an empty string, and all other values via [Object.toString].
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

  // Longest symbols first so `<=` is matched before `<`.
  static final List<ValueOperator> _bySymbolLength = [...ValueOperator.values]
    ..sort((a, b) => b.symbol.length - a.symbol.length);
}

/// Returns the sorted distinct values extracted by [valueOf] from [items], or
/// `null` when more than [limit] distinct values exist.
///
/// Values are compared with `==`, and NaN equals NaN.
///
/// Sorts values case-sensitively via [compareSortValues]. [limit] defaults to
/// `200`. For per-value counts, see [FilterManager.countValues].
List<Object?>? distinctValues<T>(
  Iterable<T> items,
  Object? Function(T item) valueOf, {
  int limit = 200,
}) {
  final distinct = LinkedHashSet<Object?>(
    equals: isSameValue,
    hashCode: valueHash,
  );
  for (final item in items) {
    distinct.add(valueOf(item));
    if (distinct.length > limit) return null;
  }
  return distinct.toList()
    ..sort((a, b) => compareSortValues(a, b, caseSensitive: true));
}

/// Compares [value] to [operand] using [ValueFilter] comparison rules, or
/// returns `null` when the two values are not comparable.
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

final RegExp _isoDay = RegExp(
  r'^([+-]?\d{4,6})-?(\d\d)-?(\d\d)(?:[T ](\d\d))?',
);

const int _maxDateTimeDayNumber = 100000000;

int _daysInMonth(int year, int month) => switch (month) {
  4 || 6 || 9 || 11 => 30,
  2 => year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28,
  _ => 31,
};

// Normalizes date to local midnight, returning null when that calendar day
// falls outside the local representable range of DateTime at the ±100,000,000
// day endpoints.
DateTime? _localCalendarDay(DateTime date) {
  final dayNumber = civilDayNumber(date.year, date.month, date.day);
  if (dayNumber.abs() < _maxDateTimeDayNumber) {
    return DateTime(date.year, date.month, date.day);
  }
  if (dayNumber == _maxDateTimeDayNumber) {
    return DateTime.tryParse('+275760-09-13');
  }
  if (dayNumber == -_maxDateTimeDayNumber) {
    return DateTime.tryParse('-271821-04-20');
  }
  return null;
}

/// Returns the date [text] holds in ISO 8601, or `null`.
///
/// Unlike [DateTime.tryParse], which counts on from a day or an hour that does
/// not exist (2026-02-30 is 2 March to it), it reads no date in such a text.
@internal
DateTime? readIsoDate(String text) {
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  final parts = _isoDay.firstMatch(text);
  if (parts == null) return null;
  int at(int group) => int.parse(parts.group(group) ?? '0');
  final year = at(1);
  final month = at(2);
  final dayOfMonth = at(3);
  final hour = at(4);
  // Dart's DateTime spans -271821-04-20 to +275760-09-13 UTC (±100,000,000
  // days). Validate calendar and range bounds explicitly so out-of-range
  // 6-digit years (which can wrap on 64-bit VMs) and boundary offsets never
  // pass or throw ArgumentError.
  if (year < -271821 ||
      year > 275760 ||
      month < 1 ||
      month > 12 ||
      dayOfMonth < 1 ||
      dayOfMonth > _daysInMonth(year, month) ||
      hour < 0 ||
      hour > 23) {
    return null;
  }
  final dayNumber = civilDayNumber(year, month, dayOfMonth);
  if (dayNumber < -_maxDateTimeDayNumber ||
      dayNumber > _maxDateTimeDayNumber ||
      (dayNumber == _maxDateTimeDayNumber && hour > 0)) {
    return null;
  }
  return parsed;
}

/// Returns whether [date] has a zero time-of-day component (calendar date).
@internal
bool isDateOnly(DateTime date) =>
    date.hour == 0 &&
    date.minute == 0 &&
    date.second == 0 &&
    date.millisecond == 0 &&
    date.microsecond == 0;

/// Returns the proleptic Gregorian day number since `1970-01-01` for
/// ([year], [month], [day]).
@internal
int civilDayNumber(int year, int month, int day) {
  final y = month <= 2 ? year - 1 : year;
  final era = (y >= 0 ? y : y - 399) ~/ 400;
  final yoe = y - era * 400;
  final doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) ~/ 5 + day - 1;
  final doe = yoe * 365 + yoe ~/ 4 - yoe ~/ 100 + doy;
  return era * 146097 + doe - 719468;
}

/// Returns the calendar day number since `1970-01-01` for [date].
///
/// Preserves date-only values' own year/month/day and converts timestamp
/// values to local time, matching [ValueFilter]'s calendar-date rule.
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

// Normalizes a date range read from legacy JSON where a day's end was written
// as 23:59:59.999999 local time into a calendar-date bound or equals filter.
ValueFilter _dateRange(DateTime? min, DateTime? max) {
  if (max == null ||
      max.isUtc ||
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

// Decodes an operand in highlight-condition JSON (primitive or {'date': iso}).
Object? _operand(Object? json) => switch (json) {
  {'date': final String date} => DateTime.tryParse(date),
  final String _ || final num _ || final bool _ => json,
  _ => null,
};

// Whether value is a finite JSON primitive.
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
