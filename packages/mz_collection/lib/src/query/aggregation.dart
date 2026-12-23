// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// {@template mz_collection.aggregation_library}
/// Group-level summary aggregations and incremental accumulators.
///
/// Provides [Aggregation], [AggregateAccumulator], [AggregateResult], and
/// [AggregationManager] for computing counts, sums, averages, extrema,
/// percentages, and custom summaries over item lists or grouped
/// [CollectionProjection] sections.
///
/// See also:
///
/// * [Aggregation], which defines a single summary computation.
/// * [AggregateAccumulator], which updates an aggregation incrementally.
/// * [AggregateResult], which stores computed aggregate values by ID.
/// * [AggregationManager], which manages a collection of [Aggregation]s.
/// {@endtemplate}
///
/// @docImport '../controller/collection_projection.dart';
library;

import 'package:meta/meta.dart';

import '../core/core.dart';

/// {@template mz_collection.aggregate_function}
/// A function that computes an aggregate value from a list of items.
///
/// Returns the aggregated result of type [R] from the input [items].
/// {@endtemplate}
typedef AggregateFunction<T, R> = R Function(List<T> items);

/// {@template mz_collection.value_getter}
/// A function that extracts a numeric value from an item.
///
/// Used by built-in aggregations like [Aggregation.sum] and
/// [Aggregation.average].
/// {@endtemplate}
typedef NumericValueGetter<T> = num? Function(T item);

/// {@template mz_collection.comparable_value_getter}
/// A function that extracts a comparable value from an item.
///
/// Used by [Aggregation.min] and [Aggregation.max].
/// {@endtemplate}
typedef ComparableValueGetter<T, V extends Comparable<V>> = V? Function(T item);

/// {@template mz_collection.aggregation}
/// Definition of a summary computation over a group of items of type [T]
/// producing a value of type [R].
///
/// Built-in static helpers cover [count], [sum], [average], [min], [max],
/// [first], [last], [distinct], and [percentage]. Supplying an optional
/// [accumulator] factory allows [CollectionProjection] to update section
/// aggregates incrementally on item inserts, updates, and removals.
///
/// ```dart
/// final customAgg = Aggregation<Task, String>(
///   id: 'status_summary',
///   label: 'Status',
///   aggregate: (items) {
///     final open = items.where((t) => t.status == 'open').length;
///     final closed = items.where((t) => t.status == 'closed').length;
///     return '$open open, $closed closed';
///   },
/// );
/// ```
///
/// See also:
///
/// * [AggregateAccumulator], which maintains aggregates incrementally in O(1).
/// * [AggregationManager], which registers and evaluates [Aggregation]s.
/// {@endtemplate}
@immutable
class Aggregation<T, R> {
  /// Creates a custom [Aggregation] identified by [id] and computed by
  /// [aggregate].
  ///
  /// When [accumulator] is provided, [CollectionProjection] updates per-section
  /// aggregates incrementally instead of recomputing over the full section on
  /// every item change.
  const Aggregation({
    required this.id,
    required this.aggregate,
    this.label,
    this.initialValue,
    this.accumulator,
  });

  /// Creates a count aggregation.
  ///
  /// Returns the number of items in the group.
  ///
  /// ```dart
  /// Aggregation.count<Task>(id: 'count', label: 'Tasks')
  /// ```
  static Aggregation<T, int> count<T>({
    required String id,
    String? label,
  }) {
    return Aggregation<T, int>(
      id: id,
      label: label,
      initialValue: 0,
      aggregate: (items) => items.length,
      accumulator: _CountAccumulator<T>.new,
    );
  }

  /// Creates a sum aggregation.
  ///
  /// Sums the numeric values extracted by [valueGetter].
  /// Null values are treated as 0.
  ///
  /// ```dart
  /// Aggregation.sum<Task>(
  ///   id: 'total_hours',
  ///   label: 'Hours',
  ///   valueGetter: (task) => task.hours,
  /// )
  /// ```
  static Aggregation<T, double> sum<T>({
    required String id,
    required NumericValueGetter<T> valueGetter,
    String? label,
  }) {
    return Aggregation<T, double>(
      id: id,
      label: label,
      initialValue: 0,
      aggregate: (items) {
        var total = 0.0;
        for (final item in items) {
          total += valueGetter(item) ?? 0;
        }
        return total;
      },
      accumulator: () => _SumAccumulator<T>(valueGetter),
    );
  }

  /// Creates an average aggregation.
  ///
  /// Computes the average of numeric values extracted by [valueGetter].
  /// Null values are excluded from the calculation.
  /// Returns `null` if no valid values exist.
  ///
  /// ```dart
  /// Aggregation.average<Task>(
  ///   id: 'avg_score',
  ///   label: 'Avg Score',
  ///   valueGetter: (task) => task.score,
  /// )
  /// ```
  static Aggregation<T, double?> average<T>({
    required String id,
    required NumericValueGetter<T> valueGetter,
    String? label,
  }) {
    return Aggregation<T, double?>(
      id: id,
      label: label,
      aggregate: (items) {
        if (items.isEmpty) return null;
        var sum = 0.0;
        var count = 0;
        for (final item in items) {
          final value = valueGetter(item);
          if (value != null) {
            sum += value;
            count++;
          }
        }
        return count > 0 ? sum / count : null;
      },
      accumulator: () => _AverageAccumulator<T>(valueGetter),
    );
  }

  /// Creates a minimum aggregation.
  ///
  /// Finds the minimum value extracted by [valueGetter].
  /// Null values are excluded.
  /// Returns `null` if no valid values exist.
  ///
  /// ```dart
  /// Aggregation.min<Task, DateTime>(
  ///   id: 'earliest',
  ///   label: 'Earliest',
  ///   valueGetter: (task) => task.createdAt,
  /// )
  /// ```
  static Aggregation<T, V?> min<T, V extends Comparable<V>>({
    required String id,
    required ComparableValueGetter<T, V> valueGetter,
    String? label,
  }) {
    return Aggregation<T, V?>(
      id: id,
      label: label,
      aggregate: (items) {
        V? minValue;
        for (final item in items) {
          final value = valueGetter(item);
          if (value != null) {
            if (minValue == null || value.compareTo(minValue) < 0) {
              minValue = value;
            }
          }
        }
        return minValue;
      },
      accumulator: () => _ExtremeAccumulator<T, V>(valueGetter, -1),
    );
  }

  /// Creates a maximum aggregation.
  ///
  /// Finds the maximum value extracted by [valueGetter].
  /// Null values are excluded.
  /// Returns `null` if no valid values exist.
  ///
  /// ```dart
  /// Aggregation.max<Task, num>(
  ///   id: 'highest_priority',
  ///   label: 'Highest',
  ///   valueGetter: (task) => task.priority,
  /// )
  /// ```
  static Aggregation<T, V?> max<T, V extends Comparable<V>>({
    required String id,
    required ComparableValueGetter<T, V> valueGetter,
    String? label,
  }) {
    return Aggregation<T, V?>(
      id: id,
      label: label,
      aggregate: (items) {
        V? maxValue;
        for (final item in items) {
          final value = valueGetter(item);
          if (value != null) {
            if (maxValue == null || value.compareTo(maxValue) > 0) {
              maxValue = value;
            }
          }
        }
        return maxValue;
      },
      accumulator: () => _ExtremeAccumulator<T, V>(valueGetter, 1),
    );
  }

  /// Creates a first-value aggregation.
  ///
  /// Returns the value from the first item in the group.
  /// Returns `null` if the group is empty.
  ///
  /// ```dart
  /// Aggregation.first<Task, String>(
  ///   id: 'first_status',
  ///   valueGetter: (task) => task.status,
  /// )
  /// ```
  static Aggregation<T, V?> first<T, V>({
    required String id,
    required V? Function(T item) valueGetter,
    String? label,
  }) {
    return Aggregation<T, V?>(
      id: id,
      label: label,
      aggregate: (items) => items.isEmpty ? null : valueGetter(items.first),
    );
  }

  /// Creates a last-value aggregation.
  ///
  /// Returns the value from the last item in the group.
  /// Returns `null` if the group is empty.
  ///
  /// ```dart
  /// Aggregation.last<Task, DateTime>(
  ///   id: 'last_updated',
  ///   valueGetter: (task) => task.updatedAt,
  /// )
  /// ```
  static Aggregation<T, V?> last<T, V>({
    required String id,
    required V? Function(T item) valueGetter,
    String? label,
  }) {
    return Aggregation<T, V?>(
      id: id,
      label: label,
      aggregate: (items) => items.isEmpty ? null : valueGetter(items.last),
    );
  }

  /// Creates a distinct count aggregation.
  ///
  /// Counts the number of distinct values extracted by [valueGetter].
  /// Null values are excluded.
  ///
  /// ```dart
  /// Aggregation.distinct<Task, String>(
  ///   id: 'unique_assignees',
  ///   label: 'Assignees',
  ///   valueGetter: (task) => task.assigneeId,
  /// )
  /// ```
  static Aggregation<T, int> distinct<T, V>({
    required String id,
    required V? Function(T item) valueGetter,
    String? label,
  }) {
    return Aggregation<T, int>(
      id: id,
      label: label,
      initialValue: 0,
      aggregate: (items) {
        final seen = <V>{};
        for (final item in items) {
          final value = valueGetter(item);
          if (value != null) {
            seen.add(value);
          }
        }
        return seen.length;
      },
    );
  }

  /// Creates a percentage aggregation.
  ///
  /// Computes the percentage of items matching the [predicate].
  ///
  /// ```dart
  /// Aggregation.percentage<Task>(
  ///   id: 'completion_rate',
  ///   label: 'Complete',
  ///   predicate: (task) => task.isComplete,
  /// )
  /// ```
  static Aggregation<T, double> percentage<T>({
    required String id,
    required bool Function(T item) predicate,
    String? label,
  }) {
    return Aggregation<T, double>(
      id: id,
      label: label,
      initialValue: 0,
      aggregate: (items) {
        if (items.isEmpty) return 0.0;
        final matching = items.where(predicate).length;
        return (matching / items.length) * 100;
      },
      accumulator: () => _PercentageAccumulator<T>(predicate),
    );
  }

  /// Unique identifier for this aggregation.
  final String id;

  /// Optional display label for UI.
  final String? label;

  /// The function that computes the aggregate value.
  final AggregateFunction<T, R> aggregate;

  /// Initial value for empty groups.
  final R? initialValue;

  /// Optional factory producing an [AggregateAccumulator] that maintains this
  /// aggregation incrementally as items are added or removed.
  ///
  /// If `null`, the value is recomputed from scratch via [aggregate]. The
  /// built-in [count], [sum], [average], [min], [max], and [percentage]
  /// aggregations supply accumulators automatically.
  final AggregateAccumulator<T, R> Function()? accumulator;

  /// Computes the aggregate value for [items], returning [initialValue] when
  /// [items] is empty and [initialValue] is non-`null`.
  R compute(List<T> items) {
    if (items.isEmpty && initialValue != null) return initialValue!;
    return aggregate(items);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Aggregation<T, R> && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Aggregation(id: $id)';
}

/// Stateful accumulator that maintains an [Aggregation] value incrementally as
/// items are added and removed.
///
/// [CollectionProjection] creates one accumulator per section via
/// [Aggregation.accumulator], calls [add] for existing and inserted items, and
/// handles in-place updates by calling [remove] on the previous item followed
/// by [add] on the replacement. [value] must match [Aggregation.aggregate]
/// over the same multiset of items (up to floating-point summation order).
///
/// ```dart
/// class OpenCount extends AggregateAccumulator<Task, int> {
///   @override
///   int value = 0;
///
///   @override
///   void add(Task item) {
///     if (item.isOpen) value++;
///   }
///
///   @override
///   bool remove(Task item) {
///     if (item.isOpen) value--;
///     return true;
///   }
/// }
///
/// final open = Aggregation<Task, int>(
///   id: 'open',
///   aggregate: (items) => items.where((t) => t.isOpen).length,
///   accumulator: OpenCount.new,
/// );
/// ```
abstract class AggregateAccumulator<T, R> {
  /// Creates an [AggregateAccumulator].
  AggregateAccumulator();

  /// Current aggregate value across all added and unremoved items.
  R get value;

  /// Incorporates [item] into the accumulated value.
  void add(T item);

  /// Removes a previously added [item] from the accumulated value.
  ///
  /// Returns `false` when the aggregate cannot be updated incrementally
  /// without a full rescan (for example removing the current minimum or
  /// maximum), signaling the caller to rebuild a fresh accumulator.
  bool remove(T item);
}

final class _CountAccumulator<T> extends AggregateAccumulator<T, int> {
  @override
  int value = 0;

  @override
  void add(T item) => value++;

  @override
  bool remove(T item) {
    value--;
    return true;
  }
}

final class _SumAccumulator<T> extends AggregateAccumulator<T, double> {
  _SumAccumulator(this._valueOf);

  final NumericValueGetter<T> _valueOf;

  double _sum = 0;
  double _comp = 0;

  @override
  double get value => _sum + _comp;

  void _addDelta(double delta) {
    final next = _sum + delta;
    if (_sum.abs() >= delta.abs()) {
      _comp += (_sum - next) + delta;
    } else {
      _comp += (delta - next) + _sum;
    }
    _sum = next;
  }

  @override
  void add(T item) => _addDelta((_valueOf(item) ?? 0).toDouble());

  @override
  bool remove(T item) {
    final delta = (_valueOf(item) ?? 0).toDouble();
    if (!delta.isFinite || !_sum.isFinite || !_comp.isFinite) return false;
    _addDelta(-delta);
    final current = value;
    if (!current.isFinite) return false;
    // Recover exact sum on extreme multi-scale cancellation.
    if (delta.abs() > 1e8 * (current.abs() + 1.0)) return false;
    return true;
  }
}

final class _AverageAccumulator<T> extends AggregateAccumulator<T, double?> {
  _AverageAccumulator(this._valueOf);

  final NumericValueGetter<T> _valueOf;
  double _sum = 0;
  double _comp = 0;
  int _count = 0;

  @override
  double? get value => _count > 0 ? (_sum + _comp) / _count : null;

  void _addDelta(double delta) {
    final next = _sum + delta;
    if (_sum.abs() >= delta.abs()) {
      _comp += (_sum - next) + delta;
    } else {
      _comp += (delta - next) + _sum;
    }
    _sum = next;
  }

  @override
  void add(T item) {
    final value = _valueOf(item);
    if (value == null) return;
    _addDelta(value.toDouble());
    _count++;
  }

  @override
  bool remove(T item) {
    final value = _valueOf(item);
    if (value == null) return true;
    final delta = value.toDouble();
    if (!delta.isFinite || !_sum.isFinite || !_comp.isFinite) return false;
    _addDelta(-delta);
    _count--;
    final total = _sum + _comp;
    if (!total.isFinite) return false;
    if (delta.abs() > 1e8 * (total.abs() + 1.0)) return false;
    return true;
  }
}

final class _ExtremeAccumulator<T, V extends Comparable<V>>
    extends AggregateAccumulator<T, V?> {
  _ExtremeAccumulator(this._valueOf, this._sign);

  final ComparableValueGetter<T, V> _valueOf;

  // -1 for minimum, 1 for maximum.
  final int _sign;

  @override
  V? value;

  @override
  void add(T item) {
    final candidate = _valueOf(item);
    if (candidate == null) return;
    final current = value;
    if (current == null || candidate.compareTo(current) * _sign > 0) {
      value = candidate;
    }
  }

  @override
  bool remove(T item) {
    final gone = _valueOf(item);
    final current = value;
    // The extreme itself (or one that ties with it) goes: which is next
    // needs a pass.
    return gone == null || current == null || gone.compareTo(current) != 0;
  }
}

final class _PercentageAccumulator<T> extends AggregateAccumulator<T, double> {
  _PercentageAccumulator(this._test);

  final bool Function(T item) _test;
  int _matching = 0;
  int _count = 0;

  @override
  double get value => _count == 0 ? 0.0 : (_matching / _count) * 100;

  @override
  void add(T item) {
    _count++;
    if (_test(item)) _matching++;
  }

  @override
  bool remove(T item) {
    _count--;
    if (_test(item)) _matching--;
    return true;
  }
}

/// Internal tally maintaining per-section [Aggregation] values incrementally.
@internal
final class AggregateTally<T> {
  /// Creates an [AggregateTally] initialized with [aggregations] over [items].
  AggregateTally(List<Aggregation<T, dynamic>> aggregations, List<T> items)
    : _aggregations = aggregations,
      _accumulators = List.filled(aggregations.length, null),
      _computed = List.filled(aggregations.length, null),
      _stale = List.filled(aggregations.length, true),
      _length = items.length {
    _refresh(items);
  }

  final List<Aggregation<T, dynamic>> _aggregations;
  final List<AggregateAccumulator<T, dynamic>?> _accumulators;
  final List<Object?> _computed;
  final List<bool> _stale;
  int _length;
  var _anyStale = true;
  AggregateResult? _result;

  /// Takes [item] in.
  void add(T item) {
    _length++;
    _result = null;
    for (var i = 0; i < _aggregations.length; i++) {
      if (_stale[i]) continue;
      final accumulator = _accumulators[i];
      if (accumulator == null) {
        _stale[i] = true;
        _anyStale = true;
      } else {
        accumulator.add(item);
      }
    }
  }

  /// Takes [item], held before, out.
  void remove(T item) {
    _length--;
    _result = null;
    for (var i = 0; i < _aggregations.length; i++) {
      if (_stale[i]) continue;
      final accumulator = _accumulators[i];
      if (accumulator == null || !accumulator.remove(item)) {
        _stale[i] = true;
        _anyStale = true;
      }
    }
  }

  /// Replaces [previous] by [item].
  void replace(T previous, T item) {
    _result = null;
    for (var i = 0; i < _aggregations.length; i++) {
      if (_stale[i]) continue;
      final accumulator = _accumulators[i];
      if (accumulator == null || !accumulator.remove(previous)) {
        _stale[i] = true;
        _anyStale = true;
      } else {
        accumulator.add(item);
      }
    }
  }

  /// Marks non-accumulator aggregations (such as `first`, `last`, or custom
  /// order-sensitive aggregations) stale after section reordering.
  void markOrderStale() {
    var changed = false;
    for (var i = 0; i < _aggregations.length; i++) {
      if (_accumulators[i] == null && !_stale[i]) {
        _stale[i] = true;
        _anyStale = true;
        changed = true;
      }
    }
    if (changed) _result = null;
  }

  /// The aggregates, computing the stale ones over [items] (the items
  /// held now).
  AggregateResult result(Iterable<T> Function() items) {
    if (_anyStale) {
      _refresh(items().toList());
      _result = null;
    }
    return _result ??= AggregateResult({
      for (var i = 0; i < _aggregations.length; i++)
        _aggregations[i].id: _value(i),
    });
  }

  Object? _value(int i) {
    final accumulator = _accumulators[i];
    if (accumulator == null) return _computed[i];
    // An empty group shows the initial value, as [Aggregation.compute]
    // does.
    final initial = _aggregations[i].initialValue;
    return _length == 0 && initial != null ? initial : accumulator.value;
  }

  void _refresh(List<T> items) {
    assert(items.length == _length, 'The tally missed a change');
    _length = items.length;
    for (var i = 0; i < _aggregations.length; i++) {
      if (!_stale[i]) continue;
      final aggregation = _aggregations[i];
      final make = aggregation.accumulator;
      if (make == null) {
        _computed[i] = aggregation.compute(items);
      } else {
        final accumulator = make();
        items.forEach(accumulator.add);
        _accumulators[i] = accumulator;
      }
      _stale[i] = false;
    }
    _anyStale = false;
  }
}

/// {@template mz_collection.aggregate_result}
/// Immutable container of computed aggregate values keyed by [Aggregation.id].
///
/// ```dart
/// final result = manager.aggregate(items);
/// final count = result.get<int>('count');
/// final total = result['total'];
/// ```
/// {@endtemplate}
@immutable
class AggregateResult {
  /// Creates an [AggregateResult] backed by a map of values.
  const AggregateResult(this._values);

  /// Creates an empty [AggregateResult] with no entries.
  const AggregateResult.empty() : _values = const {};

  final Map<String, dynamic> _values;

  /// Returns the aggregate value stored under [id], or `null` if absent.
  dynamic operator [](String id) => _values[id];

  /// Returns the aggregate value stored under [id] cast to [V], or `null` if
  /// absent or of a different type.
  ///
  /// ```dart
  /// final count = result.get<int>('count');
  /// final total = result.get<double>('total');
  /// ```
  V? get<V>(String id) {
    final value = _values[id];
    return value is V ? value : null;
  }

  /// Returns whether this result contains an entry for [id].
  bool containsKey(String id) => _values.containsKey(id);

  /// All aggregation IDs in this result.
  Iterable<String> get keys => _values.keys;

  /// All values in this result.
  Iterable<dynamic> get values => _values.values;

  /// All key/value entries in this result.
  Iterable<MapEntry<String, dynamic>> get entries => _values.entries;

  /// Whether this result contains no entries.
  bool get isEmpty => _values.isEmpty;

  /// Whether this result contains at least one entry.
  bool get isNotEmpty => _values.isNotEmpty;

  /// Number of aggregations in this result.
  int get length => _values.length;

  /// Returns an unmodifiable [Map] view of all aggregate values.
  Map<String, dynamic> toMap() => Map.unmodifiable(_values);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AggregateResult) return false;
    if (_values.length != other._values.length) return false;
    for (final MapEntry(:key, :value) in _values.entries) {
      if (!other._values.containsKey(key) || other._values[key] != value) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    AggregateResult,
    Object.hashAllUnordered(
      _values.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );

  @override
  String toString() => 'AggregateResult($_values)';
}

/// {@template mz_collection.aggregation_manager}
/// Registry of [Aggregation] definitions that computes group summaries and
/// notifies listeners when definitions change.
///
/// Can be evaluated directly via [aggregate], [aggregateGroups], or
/// [computeOne], or attached to a [CollectionProjection] to keep per-section
/// aggregates updated automatically as items change.
///
/// ```dart
/// final manager = AggregationManager<Task>(
///   aggregations: [
///     Aggregation.count(id: 'count'),
///     Aggregation.sum(id: 'hours', valueGetter: (t) => t.hours),
///     Aggregation.average(id: 'score', valueGetter: (t) => t.score),
///   ],
/// );
///
/// final result = manager.aggregate(taskList);
/// final projection = CollectionProjection<Task>(
///   controller: controller,
///   aggregations: manager,
/// );
/// final sectionAggregates = projection.aggregatesAt(0);
/// ```
///
/// See also:
///
/// * [Aggregation], which defines individual summary calculations.
/// * [AggregateResult], which [aggregate] and [aggregateGroups] return.
/// {@endtemplate}
class AggregationManager<T> with ChangeListenable {
  /// Creates an [AggregationManager] optionally pre-populated with
  /// [aggregations].
  AggregationManager({
    Iterable<Aggregation<T, dynamic>>? aggregations,
  }) {
    if (aggregations != null) {
      for (final agg in aggregations) {
        _aggregations[agg.id] = agg;
      }
    }
  }

  final Map<String, Aggregation<T, dynamic>> _aggregations = {};

  /// Monotonic counter incremented whenever registered aggregations change,
  /// including silent updates made through [configure].
  ///
  /// Readers that cache section aggregates (such as [CollectionProjection])
  /// compare this value to detect definition updates.
  int get version => _version;
  int _version = 0;

  /// All registered aggregations.
  Iterable<Aggregation<T, dynamic>> get aggregations => _aggregations.values;

  /// Number of registered aggregations.
  int get length => _aggregations.length;

  /// Whether no aggregations are registered.
  bool get isEmpty => _aggregations.isEmpty;

  /// Whether at least one aggregation is registered.
  bool get isNotEmpty => _aggregations.isNotEmpty;

  /// Returns the aggregation registered under [id], or `null` if absent.
  Aggregation<T, dynamic>? operator [](String id) => _aggregations[id];

  /// Returns the aggregation registered under [id] typed as
  /// `Aggregation<T, R>`, or `null` if absent or of a different result type.
  Aggregation<T, R>? getAggregation<R>(String id) {
    final agg = _aggregations[id];
    return agg is Aggregation<T, R> ? agg : null;
  }

  /// Registers [aggregation], replacing any existing aggregation with the same
  /// [Aggregation.id].
  void add(Aggregation<T, dynamic> aggregation) {
    ensureActive();
    _aggregations[aggregation.id] = aggregation;
    _version++;
    notifyChanged();
  }

  /// Registers all [aggregations] in a single notification batch.
  void addAll(Iterable<Aggregation<T, dynamic>> aggregations) {
    ensureActive();
    var added = false;
    for (final agg in aggregations) {
      _aggregations[agg.id] = agg;
      added = true;
    }
    if (!added) return;
    _version++;
    notifyChanged();
  }

  /// Adds [add] and removes IDs in [remove] silently as configured state
  /// without notifying listeners.
  ///
  /// Advances [version] when any registration changes so readers recompute on
  /// next access. Returns `true` if at least one registration changed.
  bool configure({
    Iterable<Aggregation<T, dynamic>> add = const [],
    Iterable<String> remove = const [],
  }) {
    ensureActive();
    return applyConfigured(() {
      var changed = false;
      for (final id in remove) {
        if (_aggregations.remove(id) != null) changed = true;
      }
      for (final agg in add) {
        if (!identical(_aggregations[agg.id], agg)) {
          _aggregations[agg.id] = agg;
          changed = true;
        }
      }
      if (changed) {
        _version++;
        notifyChanged();
      }
      return changed;
    });
  }

  /// Removes an aggregation by [id].
  Aggregation<T, dynamic>? remove(String id) {
    ensureActive();
    final removed = _aggregations.remove(id);
    if (removed != null) {
      _version++;
      notifyChanged();
    }
    return removed;
  }

  /// Removes all aggregations.
  void clear() {
    ensureActive();
    if (_aggregations.isNotEmpty) {
      _aggregations.clear();
      _version++;
      notifyChanged();
    }
  }

  /// Computes all aggregates for a list of items.
  ///
  /// Returns an [AggregateResult] containing values for all registered
  /// aggregations.
  ///
  /// ```dart
  /// final result = manager.aggregate(items);
  /// print(result['count']); // 42
  /// ```
  AggregateResult aggregate(List<T> items) {
    if (_aggregations.isEmpty) {
      return const AggregateResult.empty();
    }

    final values = <String, dynamic>{};
    for (final agg in _aggregations.values) {
      values[agg.id] = agg.compute(items);
    }
    return AggregateResult(values);
  }

  /// Computes aggregates for multiple named groups.
  ///
  /// Returns a map of group id to [AggregateResult].
  ///
  /// ```dart
  /// final results = manager.aggregateGroups({
  ///   'active': activeItems,
  ///   'completed': completedItems,
  /// });
  /// print(results['active']?['count']); // Active count
  /// ```
  Map<String, AggregateResult> aggregateGroups(Map<String, List<T>> groups) {
    final results = <String, AggregateResult>{};
    for (final entry in groups.entries) {
      results[entry.key] = aggregate(entry.value);
    }
    return results;
  }

  /// Computes a single aggregation for items.
  ///
  /// More efficient than [aggregate] when only one value is needed.
  ///
  /// ```dart
  /// final count = manager.computeOne('count', items);
  /// ```
  R? computeOne<R>(String id, List<T> items) {
    final agg = _aggregations[id];
    if (agg == null) return null;
    final value = agg.compute(items);
    return value is R ? value : null;
  }

  /// Clears all registered [Aggregation] definitions and removes all listeners
  /// from this manager without permanently closing it.
  ///
  /// For terminal disposal that rejects subsequent writes and listener
  /// registrations, call [close].
  @override
  void dispose() {
    _aggregations.clear();
    super.dispose();
  }

  @override
  String toString() =>
      'AggregationManager(aggregations: ${_aggregations.length})';
}
