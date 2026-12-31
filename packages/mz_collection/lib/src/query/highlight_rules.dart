// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Conditional formatting rules and incremental column statistics for
/// [HighlightRules].
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../controller/collection_controller.dart';
import '../core/core.dart';
import 'running_sum.dart';
import 'value_filter.dart';

/// Predicate evaluated against a field value (and optionally field-wide
/// statistics) to determine whether a [HighlightRule] applies.
///
/// Most conditions wrap a [ValueFilter] via [HighlightCondition.value]; the
/// remaining variants evaluate dates relative to today
/// ([HighlightCondition.withinDays]) or numeric rankings and averages over all
/// visible items ([HighlightCondition.top], [HighlightCondition.bottom],
/// [HighlightCondition.aboveAverage], and [HighlightCondition.belowAverage]).
///
/// See also:
///
/// * [HighlightRule], which pairs a [HighlightCondition] with a style payload.
/// * [HighlightRules], which evaluates rules and maintains field statistics
///   incrementally as items change.
@immutable
sealed class HighlightCondition {
  /// Creates a [HighlightCondition] for const subclasses.
  const HighlightCondition();

  /// Creates a condition satisfied when the cell value matches [filter].
  ///
  /// For text filters ([ValueFilter.contains], [ValueFilter.startsWith],
  /// [ValueFilter.endsWith]), [HighlightRules.textOf] is queried when
  /// supplied.
  const factory HighlightCondition.value(ValueFilter filter) = ValueCondition;

  /// Creates a condition satisfied when a [DateTime] value falls within [days]
  /// calendar days of today.
  ///
  /// Positive [days] covers today through [days] ahead; negative [days] covers
  /// [days] in the past through today (both endpoints inclusive by calendar
  /// date).
  const factory HighlightCondition.withinDays(int days) = WithinDaysCondition;

  /// Creates a condition satisfied when a numeric value ranks among the
  /// [count] highest values in its field (ties included).
  ///
  /// When [percent] is `true`, [count] is interpreted as a percentage of the
  /// field's numeric values (at least one value).
  const factory HighlightCondition.top(int count, {bool percent}) =
      RankCondition.top;

  /// Creates a condition satisfied when a numeric value ranks among the
  /// [count] lowest values in its field (ties included).
  ///
  /// When [percent] is `true`, [count] is interpreted as a percentage of the
  /// field's numeric values (at least one value).
  const factory HighlightCondition.bottom(int count, {bool percent}) =
      RankCondition.bottom;

  /// Creates a condition satisfied when a numeric value is strictly greater
  /// than its field's arithmetic mean.
  const factory HighlightCondition.aboveAverage() = AverageCondition.above;

  /// Creates a condition satisfied when a numeric value is strictly less than
  /// its field's arithmetic mean.
  const factory HighlightCondition.belowAverage() = AverageCondition.below;

  /// Deserializes a [HighlightCondition] from [json] produced by [toJson], or
  /// returns `null` when [json] is unrecognized.
  ///
  /// Also accepts legacy highlight-condition JSON formats. [names] resolves
  /// named [ValueFilter.where] tests as in [ValueFilter.fromJson].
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

  /// Serializes this condition to a JSON map, or returns `null` when the
  /// underlying condition cannot be represented as JSON.
  Map<String, Object?>? toJson();

  // Whether the condition reads field-wide statistics.
  bool get _readsField => false;
}

/// A [HighlightCondition] delegating to a [ValueFilter].
final class ValueCondition extends HighlightCondition {
  /// Creates a [ValueCondition] backed by [filter].
  const ValueCondition(this.filter);

  /// The [ValueFilter] that cell values must satisfy.
  final ValueFilter filter;

  @override
  Map<String, Object?>? toJson() => filter.toJson();

  @override
  bool operator ==(Object other) =>
      other is ValueCondition && other.filter == filter;

  @override
  int get hashCode => Object.hash(ValueCondition, filter);
}

/// A [HighlightCondition] matching dates within [days] calendar days of today.
final class WithinDaysCondition extends HighlightCondition {
  /// Creates a [WithinDaysCondition] covering [days] calendar days from today.
  const WithinDaysCondition(this.days);

  /// Signed number of calendar days from today (ahead when positive, back when
  /// negative).
  final int days;

  @override
  Map<String, Object?> toJson() => {'withinDays': days};

  @override
  bool operator ==(Object other) =>
      other is WithinDaysCondition && other.days == days;

  @override
  int get hashCode => Object.hash(WithinDaysCondition, days);
}

/// A [HighlightCondition] matching the highest or lowest ranked numeric values
/// in a field.
final class RankCondition extends HighlightCondition {
  /// Creates a [RankCondition] matching the [count] highest values (or highest
  /// [count] percent when [percent] is `true`).
  const RankCondition.top(this.count, {this.percent = false}) : top = true;

  /// Creates a [RankCondition] matching the [count] lowest values (or lowest
  /// [count] percent when [percent] is `true`).
  const RankCondition.bottom(this.count, {this.percent = false}) : top = false;

  /// Whether the highest values match (`true`) or the lowest values match
  /// (`false`).
  final bool top;

  /// Number of ranked values, or percentage when [percent] is `true`.
  final int count;

  /// Whether [count] is interpreted as a percentage rather than an item count.
  ///
  /// Defaults to `false`.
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

/// A [HighlightCondition] comparing numeric values against their field's mean.
final class AverageCondition extends HighlightCondition {
  /// Creates an [AverageCondition] satisfied by values strictly above the
  /// field average.
  const AverageCondition.above() : above = true;

  /// Creates an [AverageCondition] satisfied by values strictly below the
  /// field average.
  const AverageCondition.below() : above = false;

  /// Whether values above the average match (`true`) or values below the
  /// average match (`false`).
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

/// Conditional formatting rule pairing a [HighlightCondition] with a style
/// payload of type [S].
///
/// Applies [style] to cells of [field] (or every cell in the row when
/// [wholeRow] is `true`) whenever [condition] is satisfied. A rule whose
/// [field] is `null` passes a `null` cell value alongside the domain item
/// (typically paired with [ValueFilter.where]) and styles the entire row.
@immutable
final class HighlightRule<S> {
  /// Creates a [HighlightRule] applying [style] when [condition] is satisfied.
  const HighlightRule({
    required this.condition,
    required this.style,
    this.field,
    this.wholeRow = false,
    this.stopIfTrue = false,
    this.enabled = true,
    this.label,
  });

  /// Identifier of the field whose value [condition] tests, or `null` for a
  /// row-level rule.
  final Object? field;

  /// Predicate determining whether this rule applies.
  final HighlightCondition condition;

  /// Style payload returned for cells matching this rule.
  final S style;

  /// Whether this rule styles every cell in a matching row.
  ///
  /// Defaults to `false`. Ignored when [field] is `null`, which always styles
  /// the whole row.
  final bool wholeRow;

  /// Whether matching this rule stops evaluating lower-priority rules for the
  /// same cell.
  ///
  /// Defaults to `false`.
  final bool stopIfTrue;

  /// Whether this rule participates in evaluation.
  ///
  /// Defaults to `true`.
  final bool enabled;

  /// Optional human-readable name shown in a rules editor.
  ///
  /// Defaults to `null`.
  final String? label;

  // Whether the rule styles the cells of field (a row rule styles all).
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

/// Evaluates conditional formatting [HighlightRule]s and data-bar fractions
/// across items of type [T].
///
/// [rulesAt] returns the enabled rules satisfied by a cell in priority order
/// (first rule highest priority). Field-wide conditions such as
/// [HighlightCondition.top], [HighlightCondition.aboveAverage], and
/// [barFraction] lazily build sorted numeric statistics per field; when
/// attached via [HighlightRules.collection], those statistics update
/// incrementally on single-item inserts, updates, and removals, and recompute
/// lazily after filter rebuilds.
///
/// Instances created with [HighlightRules.collection] subscribe to the
/// collection and must be released with [dispose] when no longer needed.
///
/// ```dart
/// final highlights = HighlightRules<Order, String>.collection(
///   controller,
///   valueOf: (order, field) => order.total,
///   rules: const [
///     HighlightRule<String>(
///       field: 'total',
///       condition: HighlightCondition.aboveAverage(),
///       style: 'high-value',
///     ),
///   ],
/// );
/// final matched = highlights.rulesAt(order, 'total');
/// highlights.dispose();
/// ```
///
/// See also:
///
/// * [HighlightRule], which pairs a condition with a style payload.
/// * [HighlightCondition], which defines the sealed set of supported
///   predicates.
class HighlightRules<T, S> with ChangeListenable {
  /// Creates a [HighlightRules] evaluator over the items returned by [rows].
  ///
  /// When the items returned by [rows] change externally, calling [refresh]
  /// invalidates cached field statistics.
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

  /// Creates a [HighlightRules] evaluator subscribed to [collection]'s visible
  /// items.
  ///
  /// Calling [dispose] unsubscribes from [collection] and clears cached
  /// statistics.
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

  /// Callback that extracts the typed value of a field from an item.
  final Object? Function(T item, Object field) valueOf;

  /// Optional callback that extracts display text for text-based conditions.
  ///
  /// If `null`, text conditions stringify the value returned by [valueOf].
  final String? Function(T item, Object field)? textOf;

  /// Optional clock callback supplying the reference date for
  /// [HighlightCondition.withinDays].
  ///
  /// If `null`, defaults to [DateTime.now].
  final DateTime Function()? today;

  final Iterable<T> Function() _rows;
  final CollectionController<T>? _collection;
  int _serial = 0;
  bool _pendingNotify = false;
  final List<HighlightRule<S>> _initial;
  List<HighlightRule<S>> _rules;

  // Cached numeric statistics keyed by field.
  final _stats = HashMap<Object, _FieldStats>();

  // Enabled rules grouped by field (each list includes row rules in priority
  // order), plus enabled row rules alone for fields without field rules.
  final _rulesByField = HashMap<Object, List<HighlightRule<S>>>();
  List<HighlightRule<S>> _rowRules = const [];
  Set<Object?> _activeFields = const {};

  /// Unmodifiable list of rules in priority order (index `0` has highest
  /// priority).
  ///
  /// Setting this property replaces the rule list, clears cached statistics,
  /// and notifies listeners when the list changes.
  List<HighlightRule<S>> get rules => _rules;

  /// Unmodifiable set of non-`null` field identifiers referenced by enabled
  /// rules.
  Set<Object?> get activeFields => _activeFields;

  /// Whether any enabled rule applies to whole rows.
  bool get hasRowRules => _rowRules.isNotEmpty;

  set rules(List<HighlightRule<S>> value) {
    ensureActive();
    if (_listEquals(value, _rules)) return;
    _rules = List.unmodifiable(value);
    _indexRules();
    _stats.clear();
    _rowItem = _noItem;
    _pendingNotify = false;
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
    ensureActive();
    if (from == to) return;
    final list = [..._rules];
    rules = list..insert(to, list.removeAt(from));
  }

  /// Restores the initial rules supplied to the constructor.
  void reset() => rules = _initial;

  /// Invalidates cached field statistics and notifies listeners.
  ///
  /// Needed after external mutations to the iterable returned by `rows` when
  /// not using [HighlightRules.collection].
  void refresh() {
    ensureActive();
    _stats.clear();
    _rowItem = _noItem;
    _pendingNotify = false;
    notifyChanged();
  }

  static const Object _noItem = Object();

  // Cached item whose row rules (no HighlightRule.field) are stored in
  // _rowHits so subsequent cells in the same row avoid re-testing them.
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

  /// Returns the enabled rules satisfied by [item]'s cell for [field] in
  /// priority order.
  ///
  /// Evaluation stops after the first matching rule with
  /// [HighlightRule.stopIfTrue] set to `true`. Returns an empty list after
  /// [dispose].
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

  /// Returns the normalized data-bar fraction in `[0.0, 1.0]` for [item]'s
  /// value of [field], or `null` if the value is not numeric.
  ///
  /// Scales the value between `min(0, fieldMin)` and `max(0, fieldMax)`.
  /// Supports finite `num`, [DateTime], and [Duration] values.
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

  /// Serializes [rules] to a JSON list using [styleToJson] for each style.
  ///
  /// Rules whose [HighlightRule.field] is neither `null`, `String`, nor `int`,
  /// or whose condition produces `null` JSON, are omitted.
  List<Map<String, Object?>> toJson(Object? Function(S style) styleToJson) =>
      rulesToJson(_rules, styleToJson: styleToJson);

  /// Serializes [rules] to a JSON list using [styleToJson] for each style.
  ///
  /// Rules whose [HighlightRule.field] is neither `null`, `String`, nor `int`,
  /// or whose condition produces `null` JSON, are omitted.
  static List<Map<String, Object?>> rulesToJson<S>(
    List<HighlightRule<S>> rules, {
    required Object? Function(S style) styleToJson,
  }) => [
    for (final rule in rules) ?_ruleToJson(rule, styleToJson),
  ];

  /// Deserializes a list of [HighlightRule]s from [json] using
  /// [styleFromJson] and optional named tests in [names].
  ///
  /// Accepts output from [toJson] as well as legacy highlight-rule JSON
  /// formats. Unrecognized entries are omitted.
  static List<HighlightRule<S>> rulesFromJson<S>(
    Object? json, {
    required S Function(Object? json) styleFromJson,
    Map<String, ValueTest> names = const {},
  }) => [
    if (json is List)
      for (final rule in json) ?_ruleFromJson(rule, styleFromJson, names),
  ];

  bool _disposed = false;

  /// Permanently closes this evaluator via [close], detaches from the observed
  /// [CollectionController], clears cached distribution statistics, and removes
  /// all listeners.
  ///
  /// Idempotent when called more than once; the observed [CollectionController]
  /// remains open for its owner.
  @override
  void dispose() {
    if (!isDisposed) {
      close();
      return;
    }
    if (_disposed) return;
    _disposed = true;
    _pendingNotify = false;
    _collection?.removeChangeListener(_catchUp);
    _stats.clear();
    _rowItem = _noItem;
    _rowHits.clear();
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
        if (stats.sorted.isEmpty || stats.min == stats.max) return false;
        final average = stats.average;
        final tol = math.max(average.abs(), number.abs()) * 1e-12;
        return above ? number > average + tol : number < average - tol;
    }
  }

  _FieldStats _statsOf(Object field) => _stats[field] ??= _FieldStats.of([
    for (final item in _rows()) ?_number(valueOf(item, field)),
  ]);

  // Converts value to a finite double for ranking, averaging, or data bars.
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
      if (_apply(collection)) _pendingNotify = true;
    }
  }

  void _catchUp() {
    if (_disposed) return;
    final collection = _collection!;
    final changed = collection.changeSerial != _serial && _apply(collection);
    final notify = _pendingNotify || changed;
    _pendingNotify = false;
    if (notify && _rules.any((r) => r.enabled && r.condition._readsField)) {
      notifyChanged();
    }
  }

  // Maximum incremental stat updates before falling back to a lazy rebuild.
  static const _maxIncrementalChanges = 32;

  // Advances cached statistics using collection's changes since _serial;
  // returns whether any statistics changed.
  bool _apply(CollectionController<T> collection) {
    final changes = collection.changesSince(_serial);
    _serial = collection.changeSerial;
    _rowItem = _noItem;
    if (_stats.isEmpty) return false;
    if (changes == null) {
      _stats.clear();
      return true;
    }
    var dataChanges = 0;
    Set<Object>? removed;
    var hasInsert = false;
    for (final change in changes) {
      switch (change) {
        case CollectionRebuilt(
          cause: CollectionRebuildCause.sort ||
              CollectionRebuildCause.expansion,
        ):
        case CollectionSectionMoved():
        case CollectionExpansionChanged():
        case CollectionPagingChanged():
          break;
        case CollectionItemRemoved(entry: (final Object? item,)):
          if (++dataChanges > _maxIncrementalChanges) {
            _stats.clear();
            return true;
          }
          if (item != null) {
            (removed ??= Set<Object>.identity()).add(item);
          }
        case CollectionItemInserted(entry: (final Object? item,)):
          if (++dataChanges > _maxIncrementalChanges) {
            _stats.clear();
            return true;
          }
          if (item != null) {
            if (removed != null && removed.contains(item)) {
              _stats.clear();
              return true;
            }
            hasInsert = true;
          }
        case CollectionItemUpdated(replacement: (final before, final after)):
          if (++dataChanges > _maxIncrementalChanges ||
              identical(before, after)) {
            _stats.clear();
            return true;
          }
        case CollectionRebuilt() ||
            CollectionItemRemoved() ||
            CollectionItemInserted() ||
            CollectionItemUpdated():
          _stats.clear();
          return true;
      }
    }
    if (dataChanges == 0) return false;
    if (removed != null && hasInsert) {
      for (final change in changes) {
        if (change case CollectionItemInserted(
          entry: (final Object? item,),
        ) when item != null && removed.contains(item)) {
          _stats.clear();
          return true;
        }
      }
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

    for (final change in changes) {
      switch (change) {
        case CollectionItemRemoved(entry: (final Object? item,)):
          move(item, _noItem);
        case CollectionItemInserted(entry: (final Object? item,)):
          move(_noItem, item);
        case CollectionItemUpdated(replacement: (final before, final after)):
          move(before, after);
        case CollectionRebuilt() ||
            CollectionItemRemoved() ||
            CollectionItemInserted() ||
            CollectionItemUpdated() ||
            CollectionSectionMoved() ||
            CollectionExpansionChanged() ||
            CollectionPagingChanged():
          break;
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

// One field's sorted numeric values and running sum, updated incrementally.
final class _FieldStats {
  _FieldStats.of(List<double> values) : sorted = values..sort() {
    _sumUp();
  }

  final List<double> sorted;
  var _sum = RunningSum();

  double get min => sorted.isEmpty ? 0 : sorted.first;
  double get max => sorted.isEmpty ? 0 : sorted.last;

  double get average {
    final count = sorted.length;
    if (count == 0) return 0;
    final sum = _sum.value;
    if (sum.isFinite) return sum / count;
    var mean = 0.0;
    for (final v in sorted) {
      mean += v / count;
    }
    return mean;
  }

  void add(double value) {
    sorted.insert(_lowerBound(value), value);
    _sum.add(value);
  }

  void remove(double value) {
    final at = _lowerBound(value);
    if (at < sorted.length && sorted[at] == value) {
      sorted.removeAt(at);
      if (!_sum.remove(value)) _sumUp();
    }
  }

  void _sumUp() {
    _sum = RunningSum();
    sorted.forEach(_sum.add);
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
