// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Highlight rules (conditional formatting): which rules a cell meets.
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../controller/collection_controller.dart';
import '../core/core.dart';
import 'value_filter.dart';

/// When a [HighlightRule] applies, tested against the value of the rule's
/// field.
///
/// Most conditions are [ValueFilter]s ([HighlightCondition.value]); the
/// others look at today's date or at the whole field: its values over the
/// items shown ([HighlightRules] keeps those statistics as items change).
@immutable
sealed class HighlightCondition {
  const HighlightCondition();

  /// The value passes [filter]. A text filter ([ValueFilter.contains],
  /// [ValueFilter.startsWith], [ValueFilter.endsWith]) reads the cell's
  /// text when the rules have a `textOf`.
  const factory HighlightCondition.value(ValueFilter filter) = ValueCondition;

  /// The value is a date within [days] days from today: today to [days]
  /// days ahead or, when [days] is negative, that many days back to today
  /// (both ends included, by calendar date).
  const factory HighlightCondition.withinDays(int days) = WithinDaysCondition;

  /// The value is among the [count] highest of the field (ties included),
  /// or the highest [count] percent with [percent].
  const factory HighlightCondition.top(int count, {bool percent}) =
      RankCondition.top;

  /// The value is among the [count] lowest of the field (ties included),
  /// or the lowest [count] percent with [percent].
  const factory HighlightCondition.bottom(int count, {bool percent}) =
      RankCondition.bottom;

  /// The value is above the field's average.
  const factory HighlightCondition.aboveAverage() = AverageCondition.above;

  /// The value is below the field's average.
  const factory HighlightCondition.belowAverage() = AverageCondition.below;

  /// The condition [json] ([toJson] output, or legacy highlight
  /// condition JSON) describes, or null when it does not read; [names]
  /// as for [ValueFilter.fromJson].
  static HighlightCondition? fromJson(
    Object? json, {
    Map<String, ValueTest> names = const {},
  }) => switch (json) {
    {'withinDays': final int days} => WithinDaysCondition(days),
    {'top': final int count} => RankCondition.top(
      count,
      percent: json['percent'] == true,
    ),
    {'bottom': final int count} => RankCondition.bottom(
      count,
      percent: json['percent'] == true,
    ),
    {'average': 'above'} => const AverageCondition.above(),
    {'average': 'below'} => const AverageCondition.below(),
    _ => switch (ValueFilter.fromJson(json, names: names)) {
      final filter? => ValueCondition(filter),
      null => null,
    },
  };

  /// This condition as JSON, or null when it has none.
  Map<String, Object?>? toJson();

  /// Whether the condition reads the field's statistics.
  bool get _readsField => false;
}

/// The condition of [HighlightCondition.value].
final class ValueCondition extends HighlightCondition {
  /// Met by values that pass [filter].
  const ValueCondition(this.filter);

  /// The filter values must pass.
  final ValueFilter filter;

  @override
  Map<String, Object?>? toJson() => filter.toJson();

  @override
  bool operator ==(Object other) =>
      other is ValueCondition && other.filter == filter;

  @override
  int get hashCode => Object.hash(ValueCondition, filter);
}

/// The condition of [HighlightCondition.withinDays].
final class WithinDaysCondition extends HighlightCondition {
  /// Met by dates within [days] days from today.
  const WithinDaysCondition(this.days);

  /// The days ahead (or back, when negative).
  final int days;

  @override
  Map<String, Object?> toJson() => {'withinDays': days};

  @override
  bool operator ==(Object other) =>
      other is WithinDaysCondition && other.days == days;

  @override
  int get hashCode => Object.hash(WithinDaysCondition, days);
}

/// The condition of [HighlightCondition.top] and
/// [HighlightCondition.bottom].
final class RankCondition extends HighlightCondition {
  /// Met by the [count] highest values.
  const RankCondition.top(this.count, {this.percent = false}) : top = true;

  /// Met by the [count] lowest values.
  const RankCondition.bottom(this.count, {this.percent = false}) : top = false;

  /// Whether the highest values meet it (or the lowest).
  final bool top;

  /// How many values (or percent of them, with [percent]).
  final int count;

  /// Whether [count] is a percentage.
  final bool percent;

  @override
  bool get _readsField => true;

  @override
  Map<String, Object?> toJson() => {
    top ? 'top' : 'bottom': count,
    if (percent) 'percent': true,
  };

  @override
  bool operator ==(Object other) =>
      other is RankCondition &&
      other.top == top &&
      other.count == count &&
      other.percent == percent;

  @override
  int get hashCode => Object.hash(RankCondition, top, count, percent);
}

/// The condition of [HighlightCondition.aboveAverage] and
/// [HighlightCondition.belowAverage].
final class AverageCondition extends HighlightCondition {
  /// Met by values above the average.
  const AverageCondition.above() : above = true;

  /// Met by values below the average.
  const AverageCondition.below() : above = false;

  /// Whether values above the average meet it (or below).
  final bool above;

  @override
  bool get _readsField => true;

  @override
  Map<String, Object?> toJson() => {'average': above ? 'above' : 'below'};

  @override
  bool operator ==(Object other) =>
      other is AverageCondition && other.above == above;

  @override
  int get hashCode => Object.hash(AverageCondition, above);
}

/// A highlight rule: cells of [field] (or their whole rows, with
/// [wholeRow]) that meet [condition] take [style].
///
/// A rule without a [field] tests its condition with a null value and the
/// item (a [ValueFilter.where] condition) and styles whole rows.
@immutable
final class HighlightRule<S> {
  /// A rule styling [field]'s cells that meet [condition] with [style].
  const HighlightRule({
    required this.condition,
    required this.style,
    this.field,
    this.wholeRow = false,
    this.stopIfTrue = false,
    this.enabled = true,
    this.label,
  });

  /// The field whose value [condition] tests; null for a row rule.
  final Object? field;

  /// When the rule applies.
  final HighlightCondition condition;

  /// How a cell that meets it looks (a cell style object, say).
  final S style;

  /// Whether the rule styles every cell of the row.
  final bool wholeRow;

  /// Whether a cell that meets this rule skips the rules after it.
  final bool stopIfTrue;

  /// Whether the rule applies at all.
  final bool enabled;

  /// A name for the rule in a rules editor.
  final String? label;

  /// Whether the rule styles the cells of [field] (a row rule styles all).
  bool _styles(Object field) => _row || this.field == field;

  bool get _row => wholeRow || field == null;

  @override
  bool operator ==(Object other) =>
      other is HighlightRule<S> &&
      other.field == field &&
      other.condition == condition &&
      other.style == style &&
      other.wholeRow == wholeRow &&
      other.stopIfTrue == stopIfTrue &&
      other.enabled == enabled &&
      other.label == label;

  @override
  int get hashCode => Object.hash(
    field,
    condition,
    style,
    wholeRow,
    stopIfTrue,
    enabled,
    label,
  );
}

/// Highlight rules (conditional formatting) over items: [rulesAt] gives
/// the rules a cell meets, the first with the highest priority; the view
/// merges their styles.
///
/// Conditions over a whole field ([HighlightCondition.top], averages) and
/// data bars ([barFraction]) read the field's statistics: its numeric
/// values sorted, and their sum. They are worked out once, when first
/// needed; over a collection ([HighlightRules.collection]) they then
/// follow its changes item by item (an insert, removal or update moves one
/// value), so an edit does not read every row again. A rebuild that
/// changes which items are shown (a filter) works them out again when
/// next needed. The listeners hear of new rules, and of a collection
/// change that moved the statistics a rule reads (other cells may restyle).
class HighlightRules<T, S> with ChangeListenable {
  /// Rules over the items [rows] returns: call [refresh] after they
  /// change.
  HighlightRules({
    required Iterable<T> Function() rows,
    required this.valueOf,
    List<HighlightRule<S>> rules = const [],
    this.textOf,
    this.today,
  }) : _rows = rows,
       _collection = null,
       _initial = List.unmodifiable(rules),
       _rules = List.unmodifiable(rules) {
    _indexRules();
  }

  /// Rules over [collection]'s shown items that follow its changes;
  /// [dispose] stops following.
  HighlightRules.collection(
    CollectionController<T> collection, {
    required this.valueOf,
    List<HighlightRule<S>> rules = const [],
    this.textOf,
    this.today,
  }) : _rows = (() => collection.items),
       _collection = collection,
       _serial = collection.changeSerial,
       _initial = List.unmodifiable(rules),
       _rules = List.unmodifiable(rules) {
    _indexRules();
    collection.addChangeListener(_catchUp);
  }

  /// The value of an item's `field`.
  final Object? Function(T item, Object field) valueOf;

  /// The text an item's `field` shows, for text conditions; they read
  /// [valueOf]'s value's text when null.
  final String? Function(T item, Object field)? textOf;

  /// Today, for [HighlightCondition.withinDays]; the clock's when null.
  final DateTime Function()? today;

  final Iterable<T> Function() _rows;
  final CollectionController<T>? _collection;
  int _serial = 0;
  final List<HighlightRule<S>> _initial;
  List<HighlightRule<S>> _rules;

  /// The statistics of each field a rule reads them for.
  final _stats = HashMap<Object, _FieldStats>();

  /// Enabled rules grouped by field (each list includes row rules in priority
  /// order), plus enabled row rules alone for fields without field rules.
  final _rulesByField = HashMap<Object, List<HighlightRule<S>>>();
  List<HighlightRule<S>> _rowRules = const [];
  Set<Object?> _activeFields = const {};

  /// The rules in priority order, the first with the highest priority.
  List<HighlightRule<S>> get rules => _rules;

  /// The fields referenced by enabled rules.
  Set<Object?> get activeFields => _activeFields;

  /// Whether any enabled rule applies to whole rows.
  bool get hasRowRules => _rowRules.isNotEmpty;

  /// Replaces the rules; notifies when they differ.
  set rules(List<HighlightRule<S>> value) {
    ensureActive();
    if (_listEquals(value, _rules)) return;
    _rules = List.unmodifiable(value);
    _indexRules();
    _stats.clear();
    _rowItem = _noItem;
    notifyChanged();
  }

  void _indexRules() {
    final rowRules = <HighlightRule<S>>[];
    final fields = <Object?>{};
    final fieldOnlyFields = <Object>{};
    for (final rule in _rules) {
      if (!rule.enabled) continue;
      if (rule.field != null) fields.add(rule.field);
      if (rule._row) {
        rowRules.add(rule);
      } else {
        fieldOnlyFields.add(rule.field!);
      }
    }
    _rowRules = rowRules.isEmpty ? const [] : List.unmodifiable(rowRules);
    _activeFields = fields.isEmpty ? const {} : Set.unmodifiable(fields);
    _rulesByField.clear();
    for (final field in fieldOnlyFields) {
      _rulesByField[field] = [
        for (final rule in _rules)
          if (rule.enabled && rule._styles(field)) rule,
      ];
    }
  }

  /// Adds [rule] with the lowest priority.
  void add(HighlightRule<S> rule) => rules = [..._rules, rule];

  /// Inserts [rule] at [index] (0 for the highest priority).
  void insert(int index, HighlightRule<S> rule) =>
      rules = [..._rules]..insert(index, rule);

  /// Replaces the rule at [index] with [rule].
  void replace(int index, HighlightRule<S> rule) =>
      rules = [..._rules]..[index] = rule;

  /// Removes and returns the rule at [index].
  HighlightRule<S> removeAt(int index) {
    final rule = _rules[index];
    rules = [..._rules]..removeAt(index);
    return rule;
  }

  /// Moves the rule at [from] to [to], shifting the rules between.
  void move(int from, int to) {
    if (from == to) return;
    final list = [..._rules];
    rules = list..insert(to, list.removeAt(from));
  }

  /// Goes back to the rules first given.
  void reset() => rules = _initial;

  /// Works the statistics out again when next needed, after the rows
  /// changed (not needed over a collection).
  void refresh() {
    ensureActive();
    _stats.clear();
    _rowItem = _noItem;
    notifyChanged();
  }

  static const Object _noItem = Object();

  /// The item whose row rules (no [HighlightRule.field]) [_rowHits] holds:
  /// a row's cells test them once, for its first cell, as long as the item
  /// is the same object (an update makes a new one; [refresh] after a
  /// change in place).
  Object? _rowItem = _noItem;
  final _rowHits = HashMap<HighlightRule<S>, bool>.identity();

  bool _meetsInRow(HighlightRule<S> rule, T item) {
    if (rule.field != null) return _meets(rule, item);
    if (!identical(item, _rowItem)) {
      _rowItem = item;
      _rowHits.clear();
    }
    return _rowHits[rule] ??= _meets(rule, item);
  }

  /// The enabled rules that [item]'s cell of [field] meets, in priority
  /// order, up to the first that meets it with [HighlightRule.stopIfTrue].
  List<HighlightRule<S>> rulesAt(T item, Object field) {
    if (_disposed) return const [];
    _catchUpIfBehind();
    final candidates = _rulesByField[field] ?? _rowRules;
    if (candidates.isEmpty) return const [];
    List<HighlightRule<S>>? out;
    for (var i = 0; i < candidates.length; i++) {
      final rule = candidates[i];
      if (!_meetsInRow(rule, item)) continue;
      (out ??= []).add(rule);
      if (rule.stopIfTrue) break;
    }
    return out ?? const [];
  }

  /// How far [item]'s value of [field] lies from the field's lowest value
  /// (or zero, whichever is lower) to its highest, from 0 to 1: the length
  /// of a data bar. Null for a value that is not a number, a date or a
  /// duration.
  double? barFraction(T item, Object field) {
    if (_disposed) return null;
    _catchUpIfBehind();
    final value = _number(valueOf(item, field));
    if (value == null) return null;
    final stats = _statsOf(field);
    final low = math.min(0, stats.min);
    final high = math.max(0, stats.max);
    if (high <= low) return 0;
    final span = high - low;
    final double ratio;
    if (span.isFinite) {
      ratio = (value - low) / span;
    } else {
      // Scale down to avoid Infinity / Infinity on wide finite ranges
      // (e.g. -1e308 .. 1e308).
      final halfLow = low * 0.5;
      final halfHigh = high * 0.5;
      ratio = (value * 0.5 - halfLow) / (halfHigh - halfLow);
    }
    return ratio.clamp(0.0, 1.0);
  }

  /// The rules as JSON, with each style through [styleToJson]. Fields
  /// must be strings or integers, and conditions must have JSON: other
  /// rules are left out.
  List<Map<String, Object?>> toJson(Object? Function(S style) styleToJson) =>
      rulesToJson(_rules, styleToJson: styleToJson);

  /// [rules] as JSON, with each style through [styleToJson]. Fields
  /// must be strings or integers, and conditions must have JSON: other
  /// rules are left out.
  static List<Map<String, Object?>> rulesToJson<S>(
    List<HighlightRule<S>> rules, {
    required Object? Function(S style) styleToJson,
  }) => [
    for (final rule in rules) ?_ruleToJson(rule, styleToJson),
  ];

  /// The rules of [json] ([toJson] output, or legacy highlight rules
  /// JSON), with each style through [styleFromJson] and named tests from
  /// [names]; a rule that does not read is left out.
  static List<HighlightRule<S>> rulesFromJson<S>(
    Object? json, {
    required S Function(Object? json) styleFromJson,
    Map<String, ValueTest> names = const {},
  }) => [
    if (json is List)
      for (final rule in json) ?_ruleFromJson(rule, styleFromJson, names),
  ];

  bool _disposed = false;

  @override
  void dispose() {
    if (!isDisposed) {
      close();
      return;
    }
    if (_disposed) return;
    _disposed = true;
    _collection?.removeChangeListener(_catchUp);
    _stats.clear();
    super.dispose();
  }

  bool _meets(HighlightRule<S> rule, T item) {
    final field = rule.field;
    final value = field == null ? null : valueOf(item, field);
    switch (rule.condition) {
      case ValueCondition(:final ValueTextFilter filter)
          when field != null && textOf != null:
        return filter.matches(textOf!(item, field) ?? '', item);
      case ValueCondition(:final filter):
        return filter.matches(value, item);
      case WithinDaysCondition(:final days):
        if (value is! DateTime) return false;
        final now = (today ?? DateTime.now)();
        final day = calendarDay(value);
        final first = calendarDay(now);
        final from = days >= 0 ? first : first + days;
        final to = days >= 0 ? first + days : first;
        return day >= from && day <= to;
      case RankCondition(:final top, :final count, :final percent):
        final number = _number(value);
        if (number == null || field == null || count <= 0) return false;
        final sorted = _statsOf(field).sorted;
        if (sorted.isEmpty) return false;
        final n = percent ? math.max(1, sorted.length * count ~/ 100) : count;
        return top
            ? number >= sorted[math.max(0, sorted.length - n)]
            : number <= sorted[math.min(sorted.length - 1, n - 1)];
      case AverageCondition(:final above):
        final number = _number(value);
        if (number == null || field == null) return false;
        final stats = _statsOf(field);
        if (stats.sorted.isEmpty) return false;
        final average = stats.average;
        return above ? number > average : number < average;
    }
  }

  _FieldStats _statsOf(Object field) => _stats[field] ??= _FieldStats.of([
    for (final item in _rows()) ?_number(valueOf(item, field)),
  ]);

  /// [value] as a number to rank, average or bar: numbers, dates and
  /// durations.
  static double? _number(Object? value) => switch (value) {
    final num n => n.isFinite ? n.toDouble() : null,
    final DateTime d => d.microsecondsSinceEpoch.toDouble(),
    final Duration d => d.inMicroseconds.toDouble(),
    _ => null,
  };

  void _catchUpIfBehind() {
    if (_disposed) return;
    final collection = _collection;
    if (collection != null && collection.changeSerial != _serial) {
      _apply(collection);
    }
  }

  void _catchUp() {
    final collection = _collection!;
    if (collection.changeSerial == _serial) return;
    if (_apply(collection) && _rules.any((r) => r.condition._readsField)) {
      notifyChanged();
    }
  }

  /// Moves the kept statistics with [collection]'s changes since
  /// [_serial]; whether any moved.
  bool _apply(CollectionController<T> collection) {
    final changes = collection.changesSince(_serial);
    _serial = collection.changeSerial;
    _rowItem = _noItem;
    if (_stats.isEmpty) return false;
    if (changes == null) {
      _stats.clear();
      return true;
    }
    var moved = false;
    void move(Object? before, Object? after) {
      for (final MapEntry(key: field, value: stats) in _stats.entries) {
        final old = !identical(before, _noItem) && before is T
            ? _number(valueOf(before, field))
            : null;
        final value = !identical(after, _noItem) && after is T
            ? _number(valueOf(after, field))
            : null;
        if (old == value) continue;
        if (old != null) stats.remove(old);
        if (value != null) stats.add(value);
        moved = true;
      }
    }

    Object? lastRemoved;
    for (final change in changes) {
      switch (change) {
        case CollectionRebuilt(
          cause: CollectionRebuildCause.sort ||
              CollectionRebuildCause.expansion,
        ):
        case CollectionSectionMoved():
        case CollectionExpansionChanged():
        case CollectionPagingChanged():
          lastRemoved = null;
        // A move takes an item from its place and inserts it again.
        case CollectionItemRemoved(entry: (final Object? item,)):
          lastRemoved = item;
          move(item, _noItem);
        case CollectionItemInserted(entry: (final Object? item,)):
          if (item != null && identical(lastRemoved, item)) {
            _stats.clear();
            return true;
          }
          lastRemoved = null;
          move(_noItem, item);
        case CollectionItemUpdated(replacement: (final before, final after)):
          lastRemoved = null;
          if (identical(before, after)) {
            _stats.clear();
            return true;
          }
          move(before, after);
        case CollectionRebuilt() ||
            CollectionItemRemoved() ||
            CollectionItemInserted() ||
            CollectionItemUpdated():
          _stats.clear();
          return true;
      }
    }
    return moved;
  }

  static Map<String, Object?>? _ruleToJson<S>(
    HighlightRule<S> rule,
    Object? Function(S style) styleToJson,
  ) {
    final field = rule.field;
    if (field != null && field is! String && field is! int) return null;
    final when = rule.condition.toJson();
    if (when == null) return null;
    return {
      'column': ?field,
      if (rule.wholeRow && field != null) 'row': true,
      if (rule.stopIfTrue) 'stop': true,
      if (!rule.enabled) 'off': true,
      'label': ?rule.label,
      'when': when,
      'style': styleToJson(rule.style),
    };
  }

  static HighlightRule<S>? _ruleFromJson<S>(
    Object? json,
    S Function(Object? json) styleFromJson,
    Map<String, ValueTest> names,
  ) {
    if (json is! Map<String, Object?>) return null;
    final field = json['column'];
    if (field != null && field is! String && field is! int) return null;
    final condition = HighlightCondition.fromJson(json['when'], names: names);
    if (condition == null) return null;
    final label = json['label'];
    return HighlightRule<S>(
      field: field,
      condition: condition,
      style: styleFromJson(json['style']),
      wholeRow: json['row'] == true,
      stopIfTrue: json['stop'] == true,
      enabled: json['off'] != true,
      label: label is String ? label : null,
    );
  }

  static bool _listEquals(List<Object?> a, List<Object?> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// One field's numeric values, sorted, and their sum; kept up to date one
/// value at a time.
final class _FieldStats {
  _FieldStats.of(List<double> values) : sorted = values..sort() {
    for (final value in values) {
      sum += value;
    }
  }

  final List<double> sorted;
  double sum = 0;

  double get min => sorted.isEmpty ? 0 : sorted.first;
  double get max => sorted.isEmpty ? 0 : sorted.last;

  double get average {
    final count = sorted.length;
    if (count == 0) return 0;
    if (sum.isFinite) return sum / count;
    var mean = 0.0;
    for (final v in sorted) {
      mean += v / count;
    }
    return mean;
  }

  void add(double value) {
    sorted.insert(_lowerBound(value), value);
    sum += value;
  }

  void remove(double value) {
    final at = _lowerBound(value);
    if (at < sorted.length && sorted[at] == value) {
      sorted.removeAt(at);
      sum -= value;
      if (!sum.isFinite) _recomputeSum();
    }
  }

  void _recomputeSum() {
    var total = 0.0;
    for (final v in sorted) {
      total += v;
    }
    sum = total;
  }

  int _lowerBound(double value) {
    var low = 0;
    var high = sorted.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (sorted[mid] < value) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }
}
