// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// {@template mz_collection.filter_manager_library}
/// A pure Dart filtering system with multi-value filters and boolean
/// composition.
///
/// ## Why FilterManager?
///
/// Traditional filtering approaches fall short when applications need:
///
/// - **Multi-value selection** - Users select multiple values per filter
///   (e.g., show tickets assigned to Alice OR Bob)
/// - **Dynamic composition** - Combine filters with AND/OR/NOT logic at
///   runtime without rebuilding filter structures
/// - **Independent reactivity** - Each filter notifies its own listeners
///   without coupling to a specific state management solution
/// - **Framework independence** - Filter logic that works in Flutter, CLI
///   tools, servers, or any Dart environment
///
/// FilterManager combines what typically requires separate filtering,
/// composition, and state management packages into a unified solution.
///
/// ## Key Features
///
/// ```text
/// ┌───────────────────────────┬──────────────────────────────────────┐
/// │          Feature          │            Description               │
/// ├───────────────────────────┼──────────────────────────────────────┤
/// │ Multi-value filters       │ Each filter holds Set<V> of values   │
/// │ FilterMode (any/all)      │ OR/AND logic within a single filter  │
/// │ CompositionMode (and/or)  │ OR/AND logic between filters         │
/// │ Expression composition    │ Complex (A & B) | ~C expressions     │
/// │ Pure Dart ChangeListenable      │ No Flutter dependency required       │
/// │ Single/multi select       │ Radio button or checkbox behavior    │
/// │ Type-safe predicates      │ FilterPredicate<T, V> per filter     │
/// └───────────────────────────┴──────────────────────────────────────┘
/// ```
///
/// ## System Architecture
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────────┐
/// │                       FilterManager<T>                            │
/// │                                                                   │
/// │  ┌─────────────────────────────────────────────────────────────┐  │
/// │  │                     Filter Registry                         │  │
/// │  │                                                             │  │
/// │  │  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐       │  │
/// │  │  │ Filter<T,V1> │  │ Filter<T,V2> │  │ Filter<T,V3> │       │  │
/// │  │  │  id: status  │  │ id: assignee │  │ id: priority │       │  │
/// │  │  │  values: {…} │  │  values: {…} │  │  values: {…} │       │  │
/// │  │  │  mode: any   │  │  mode: all   │  │  mode: any   │       │  │
/// │  │  └──────┬───────┘  └──────┬───────┘  └──────┬───────┘       │  │
/// │  │         │                 │                 │               │  │
/// │  └─────────┼─────────────────┼─────────────────┼───────────────┘  │
/// │            │                 │                 │                  │
/// │            ▼                 ▼                 ▼                  │
/// │  ┌─────────────────────────────────────────────────────────────┐  │
/// │  │                   Composition Engine                        │  │
/// │  │                                                             │  │
/// │  │  Default: FilterAnd([status, assignee, priority])           │  │
/// │  │     -or-                                                    │  │
/// │  │  Custom:  (status & assignee) | ~priority                   │  │
/// │  │                                                             │  │
/// │  └─────────────────────────────────────────────────────────────┘  │
/// │                              │                                    │
/// │                              ▼                                    │
/// │                   ┌─────────────────────┐                         │
/// │                   │   apply(T item)     │ ← Single evaluation     │
/// │                   │   filter(items)     │   point for all items   │
/// │                   └─────────────────────┘                         │
/// └───────────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Filter Evaluation Flow
///
/// ```text
///                         Item to evaluate
///                                │
///                                ▼
///             ┌──────────────────────────────────────────┐
///             │         Filter.apply(item)               │
///             │                                          │
///             │  values.isEmpty? ───yes───► return true. │
///             │         │                                │
///             │        no                                │
///             │         ▼                                │
///             │  ┌───────────────────────────────┐       │
///             │  │       FilterMode check        │       │
///             │  │                               │       │
///             │  │  any: values.any(test)        │       │
///             │  │  all: values.every(test)      │       │
///             │  └───────────────────────────────┘       │
///             └──────────────────────────────────────────┘
///                                │
///                                ▼
///                          true / false
/// ```
///
/// ## Expression Composition
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────────┐
/// │                   FilterExpression Hierarchy                      │
/// │                                                                   │
/// │                     FilterExpression<T>                           │
/// │                            │                                      │
/// │        ┌───────────────────┼───────────────────┐                  │
/// │        │                   │                   │                  │
/// │        ▼                   ▼                   ▼                  │
/// │  FilterRef<T,V>      FilterAnd<T>        FilterOr<T>              │
/// │  (wraps Filter)      (all must pass)     (any must pass)          │
/// │                            │                   │                  │
/// │                            └─────────┬─────────┘                  │
/// │                                      │                            │
/// │                                      ▼                            │
/// │                              FilterNot<T>                         │
/// │                            (inverts result)                       │
/// │                                                                   │
/// │  Operators:  a & b  →  FilterAnd([a, b])                          │
/// │              a | b  →  FilterOr([a, b])                           │
/// │              ~a     →  FilterNot(a)                               │
/// └───────────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Quick Start
///
/// Basic filtering with multiple values:
///
/// ```dart
/// // Define a filter for ticket status
/// final statusFilter = Filter<Ticket, Status>(
///   id: 'status',
///   label: 'Status',
///   test: (ticket, status) => ticket.status == status,
/// );
///
/// // Select multiple statuses (OR logic by default)
/// statusFilter.add(Status.open);
/// statusFilter.add(Status.inProgress);
///
/// // Filter tickets - passes if status is open OR inProgress
/// final filtered = tickets.where(statusFilter.apply).toList();
/// ```
///
/// Managing multiple filters together:
///
/// ```dart
/// final manager = FilterManager<Ticket>(
///   filters: [statusFilter, assigneeFilter, priorityFilter],
///   mode: CompositionMode.and, // All filters must pass
/// );
///
/// // Add filter values
/// manager['status']?.add(Status.open);
/// manager.getFilter<User>('assignee')?.add(currentUser);
///
/// // Apply all filters at once
/// final results = tickets.where(manager.apply).toList();
/// ```
///
/// Complex filter expressions using the `.ref` extension:
///
/// ```dart
/// // Use .ref to convert filters to expressions
/// final expression = (statusFilter.ref & assigneeFilter.ref)
///     | priorityFilter.ref;
///
/// manager.setExpression(expression);
///
/// // Now apply uses the custom expression
/// final results = tickets.where(manager.apply).toList();
/// ```
///
/// See also:
///
/// * [Filter], which represents an individual multi-value filter with change
///   notifications.
/// * [FilterExpression], which provides the base class for composing filter
///   trees.
/// * [FilterManager], which coordinates multiple filters with unified
///   evaluation.
/// * [ChangeListenable], which provides pure-Dart change notifications.
/// {@endtemplate}
library;

import 'dart:collection';

import 'package:meta/meta.dart';

import '../core/core.dart';
import '../core/query_string.dart';
import 'value_filter.dart';

export '../core/core.dart'
    show ChangeListenable, ChangeListener, TransformSource, ValueListener;

const Object _unset = Object();

/// {@template mz_collection.filter_predicate}
/// A function type that tests if an item matches a filter value.
///
/// The predicate receives the [item] being tested and the filter [value]
/// to test against. Returns `true` if the item matches, `false` otherwise.
///
/// Common predicate patterns:
///
/// ```dart
/// // Direct equality
/// FilterPredicate<Ticket, Status> statusTest =
///     (ticket, status) => ticket.status == status;
///
/// // Property comparison
/// FilterPredicate<Ticket, User> assigneeTest =
///     (ticket, user) => ticket.assignee?.id == user.id;
///
/// // Collection membership
/// FilterPredicate<Ticket, String> tagTest =
///     (ticket, tag) => ticket.tags.contains(tag);
///
/// // Range check
/// FilterPredicate<Product, PriceRange> priceTest =
///     (product, range) =>
///         product.price >= range.min && product.price <= range.max;
/// ```
/// {@endtemplate}
typedef FilterPredicate<T, V> = bool Function(T item, V value);

/// {@template mz_collection.filter_mode}
/// How multiple values within a single [Filter] are combined.
///
/// When a filter has multiple selected values (e.g., filtering by colors
/// `[red, blue]`), FilterMode determines the matching logic:
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────┐
/// │                   FilterMode Comparison                       │
/// │                                                               │
/// │  FilterMode.any (default)       FilterMode.all                │
/// │  ────────────────────────       ───────────────               │
/// │                                                               │
/// │  values: [red, blue]            values: [urgent, bug]         │
/// │                                                               │
/// │  Item passes if:                Item passes if:               │
/// │  color == red OR blue           tags.contains(urgent)         │
/// │                                 AND tags.contains(bug)        │
/// │                                                               │
/// │  Use for:                       Use for:                      │
/// │  • Single-value properties      • Multi-value properties      │
/// │  • "Show any of these"          • "Must have all of these"    │
/// │  • Status, assignee, type       • Tags, labels, categories    │
/// └───────────────────────────────────────────────────────────────┘
/// ```
/// {@endtemplate}
enum FilterMode {
  /// {@template mz_collection.filter_mode_any}
  /// Item passes if it matches ANY selected value (OR logic).
  ///
  /// This is the default mode, suited for filtering single-value properties
  /// where an item passes if it matches at least one selected value.
  ///
  /// Filtering tickets by multiple statuses:
  ///
  /// ```dart
  /// final statusFilter = Filter<Ticket, Status>(
  ///   id: 'status',
  ///   test: (ticket, status) => ticket.status == status,
  ///   mode: FilterMode.any, // Default
  /// );
  ///
  /// statusFilter.add(Status.open);
  /// statusFilter.add(Status.inProgress);
  ///
  /// // Ticket passes if status is open OR inProgress
  /// final passes = statusFilter.apply(ticket);
  /// ```
  /// {@endtemplate}
  any,

  /// {@template mz_collection.filter_mode_all}
  /// Item passes if it matches ALL selected values (AND logic).
  ///
  /// Suited for multi-value properties where an item must satisfy every
  /// selected filter value to pass.
  ///
  /// Filtering tickets by required tags:
  ///
  /// ```dart
  /// final tagFilter = Filter<Ticket, String>(
  ///   id: 'tags',
  ///   test: (ticket, tag) => ticket.tags.contains(tag),
  ///   mode: FilterMode.all,
  /// );
  ///
  /// tagFilter.add('urgent');
  /// tagFilter.add('bug');
  ///
  /// // Ticket passes only if it has BOTH urgent AND bug tags
  /// final passes = tagFilter.apply(ticket);
  /// ```
  /// {@endtemplate}
  all,
}

/// {@template mz_collection.composition_mode}
/// How filters in a [FilterManager] are combined by default.
///
/// This determines the boolean logic between different filters when no
/// custom [FilterExpression] is set.
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────┐
/// │                 CompositionMode Comparison                    │
/// │                                                               │
/// │  CompositionMode.and (default)  CompositionMode.or            │
/// │  ────────────────────────────   ─────────────────             │
/// │                                                               │
/// │  Filters: [status, assignee]    Filters: [status, assignee]   │
/// │                                                               │
/// │  Item passes if:                Item passes if:               │
/// │  status.apply(item) == true     status.apply(item) == true    │
/// │  AND                            OR                            │
/// │  assignee.apply(item) == true   assignee.apply(item) == true  │
/// │                                                               │
/// │  Typical use:                   Typical use:                  │
/// │  • Narrow down results          • Expand search               │
/// │  • Intersection filtering       • Union filtering             │
/// │  • "Match all criteria"         • "Match any criterion"       │
/// └───────────────────────────────────────────────────────────────┘
/// ```
/// {@endtemplate}
enum CompositionMode {
  /// {@template mz_collection.composition_mode_and}
  /// All filters must pass (AND logic between filters).
  ///
  /// This is the default mode. An item passes the [FilterManager] only
  /// if it passes ALL active filters. Empty filters are skipped.
  /// {@endtemplate}
  and,

  /// {@template mz_collection.composition_mode_or}
  /// Any filter must pass (OR logic between filters).
  ///
  /// An item passes the [FilterManager] if it passes ANY active filter.
  /// Empty filters are skipped.
  /// {@endtemplate}
  or,
}

/// {@template mz_collection.filter}
/// A filter that tests items against multiple selectable values.
///
/// A [Filter] represents a single filtering criterion (like "assignee" or
/// "status") that can have multiple active values. Users can add or remove
/// values, and the filter determines how to combine them using [FilterMode].
///
/// ## Architecture
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────┐
/// │                     Filter<Ticket, User>                      │
/// │                                                               │
/// │  id: 'assignee'           label: 'Assignee'                   │
/// │  mode: FilterMode.any     singleSelect: false                 │
/// │                                                               │
/// │  ┌─────────────────────────────────────────────────────────┐  │
/// │  │             _values: Set<User>                          │  │
/// │  │                                                         │  │
/// │  │  [User(alice)]  [User(bob)]  [User(carol)]              │  │
/// │  └─────────────────────────────────────────────────────────┘  │
/// │                            │                                  │
/// │                      apply(ticket)                            │
/// │                            │                                  │
/// │                            ▼                                  │
/// │   mode == any ? values.any(test) : values.every(test)         │
/// │                            │                                  │
/// │                            ▼                                  │
/// │                      true / false                             │
/// └───────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Single vs Multi Select
///
/// ```text
/// ┌───────────────────────────────┬───────────────────────────────┐
/// │     singleSelect: false       │      singleSelect: true       │
/// │     (checkbox behavior)       │      (radio button behavior)  │
/// ├───────────────────────────────┼───────────────────────────────┤
/// │  filter.add(a)  → {a}         │  filter.add(a)  → {a}         │
/// │  filter.add(b)  → {a, b}      │  filter.add(b)  → {b}         │
/// │  filter.add(c)  → {a, b, c}   │  filter.add(c)  → {c}         │
/// └───────────────────────────────┴───────────────────────────────┘
/// ```
///
/// A filter holds its state, the selected [values], as a `ScrollController`
/// holds its offset. Make one for each [FilterManager] or controller: those
/// that share a filter share what is selected.
///
/// ## Basic Usage
///
/// Creating and using a status filter:
///
/// ```dart
/// final statusFilter = Filter<Ticket, Status>(
///   id: 'status',
///   label: 'Status',
///   test: (ticket, status) => ticket.status == status,
/// );
///
/// // Add values to filter by
/// statusFilter.add(Status.open);
/// statusFilter.add(Status.inProgress);
///
/// // Check if a ticket passes (matches Status.open OR Status.inProgress)
/// final passes = statusFilter.apply(ticket);
///
/// // Filter a list
/// final openOrInProgress = tickets.where(statusFilter.apply).toList();
/// ```
///
/// ## Listening to Changes
///
/// React to filter value changes:
///
/// ```dart
/// final filter = Filter<Ticket, Status>(
///   id: 'status',
///   test: (ticket, status) => ticket.status == status,
///   onChanged: (f) => print('Filter changed: ${f.values}'),
/// );
///
/// // Also supports ChangeListenable pattern
/// filter.addChangeListener(() {
///   print('Values: ${filter.values}');
///   refilterData();
/// });
///
/// filter.add(Status.open); // Both callbacks fire
/// ```
///
/// ## Toggle Behavior
///
/// Toggle values for chip-based UIs:
///
/// ```dart
/// // In a filter chip onTap handler
/// void onChipTap(Status status) {
///   final isNowSelected = statusFilter.toggle(status);
///   // UI will update via listener
/// }
/// ```
///
/// See also:
///
/// * [FilterMode], which controls AND/OR logic within a filter.
/// * [FilterManager], which coordinates multiple filters together.
/// * [FilterRef], which wraps a [Filter] for use in expressions.
/// {@endtemplate}
@immutable
class Filter<T, V> with ChangeListenable {
  /// {@template mz_collection.filter_constructor}
  /// Creates a new filter.
  ///
  /// The [id] is a unique identifier used to retrieve this filter from
  /// a [FilterManager].
  ///
  /// The [test] predicate determines if an item matches a value.
  ///
  /// The optional [label] provides a display name for UI presentation.
  ///
  /// The [mode] determines how multiple values are combined:
  /// - [FilterMode.any] (default): item passes if it matches ANY value
  /// - [FilterMode.all]: item passes if it matches ALL values
  ///
  /// If [singleSelect] is `true`, adding a new value clears existing values
  /// first, enforcing radio-button behavior.
  ///
  /// Initial [values] can be provided to pre-select values.
  ///
  /// Pass [valueFromJson] when the values are neither text, numbers, booleans
  /// nor [DateTime]s and the filter is saved and restored.
  ///
  /// The [onChanged] callback is called whenever values change.
  ///
  /// The [source] determines where filtering is processed:
  /// - [TransformSource.local] (default): filter locally via [apply]
  /// - [TransformSource.remote]: send to server, no local filtering
  /// - [TransformSource.combined]: both local and remote
  /// {@endtemplate}
  Filter({
    required this.id,
    required FilterPredicate<T, V> test,
    String? label,
    this.mode = FilterMode.any,
    this.singleSelect = false,
    this.source = TransformSource.local,
    Iterable<V>? values,
    V? Function(Object? saved)? valueFromJson,
    ValueListener<Filter<T, V>>? onChanged,
  }) : label = label ?? id,
       _closures = _FilterClosures(test, valueFromJson, onChanged),
       _values = _initialValues(values, singleSelect: singleSelect);

  static Set<V> _initialValues<V>(
    Iterable<V>? values, {
    required bool singleSelect,
  }) {
    if (values == null) return <V>{};
    if (!singleSelect) return {...values};
    final list = values is List<V> ? values : values.toList();
    return list.isEmpty ? <V>{} : <V>{list.last};
  }

  /// Unique identifier for this filter.
  ///
  /// Used by [FilterManager] to store and retrieve filters.
  final String id;

  /// Display label for UI presentation.
  ///
  /// Defaults to [id] when not specified or `null`.
  final String label;

  /// The predicate function to test items against values.
  ///
  /// Called once per selected value when [apply] is called.
  FilterPredicate<T, V> get test => _closures.test;

  /// How to combine multiple selected values.
  ///
  /// See [FilterMode] for details on each mode.
  final FilterMode mode;

  /// Whether only one value can be selected at a time.
  ///
  /// When `true`, [add] clears existing values before adding the new one.
  final bool singleSelect;

  /// Execution location controlling where this filter's processing occurs.
  ///
  /// Determines whether the controller applies the filter locally via [apply],
  /// sends filter parameters to a remote data source, or both. Defaults to
  /// [TransformSource.local].
  final TransformSource source;

  /// Whether this filter requires server processing.
  ///
  /// `true` for [TransformSource.remote] and [TransformSource.combined].
  bool get isRemote =>
      source == TransformSource.remote || source == TransformSource.combined;

  /// Whether this filter processes locally.
  ///
  /// `true` for [TransformSource.local] and [TransformSource.combined].
  bool get isLocal =>
      source == TransformSource.local || source == TransformSource.combined;

  /// Reads one saved value back when [FilterManager.restoreState] restores a
  /// snapshot, or returns `null` for a value that no longer exists.
  ///
  /// Receives what [FilterSnapshot.toJson] wrote: an enum value as its
  /// `toString()`, an object as its `toJson()`. From a query string, text that
  /// reads as a number or a boolean arrives as one. The values of a snapshot
  /// that was not read from JSON or a URL are taken as they are, and so is
  /// `null` when [V] allows it.
  ///
  /// Text, numbers, booleans and [DateTime]s restore without it. Restoring any
  /// other type without it throws a [StateError]. A filter whose [V] is
  /// `Object` or `dynamic` takes any saved value as it was written, so it
  /// needs this as well for enums, objects and [DateTime]s.
  ///
  /// ```dart
  /// final statuses = {for (final s in Status.values) '$s': s};
  /// final filter = Filter<Ticket, Status>(
  ///   id: 'status',
  ///   test: (ticket, status) => ticket.status == status,
  ///   valueFromJson: (saved) => statuses[saved],
  /// );
  /// ```
  V? Function(Object? saved)? get valueFromJson => _closures.valueFromJson;

  /// Optional callback called whenever selected values change.
  ///
  /// Receives this filter as its argument after any modification.
  ValueListener<Filter<T, V>>? get onChanged => _closures.onChanged;

  final _FilterClosures<T, V> _closures;

  /// Takes over [test], [valueFromJson] and [onChanged] of [other].
  ///
  /// For a filter that is declared again with new closures, as in the build of
  /// a widget. This filter stays the one that listeners, expressions and its
  /// manager know, with the values selected in it.
  ///
  /// Tells nobody: the items were tested with the old closure until they are
  /// all tested again, so call this before items are replaced, or call
  /// `CollectionController.reevaluate` after it.
  void adoptClosuresOf(Filter<T, V> other) {
    ensureActive();
    _closures
      ..test = other.test
      ..valueFromJson = other.valueFromJson
      ..onChanged = other.onChanged;
  }

  final Set<V> _values;

  /// Unmodifiable snapshot of the currently selected values.
  ///
  /// Cannot be mutated directly; selected values are updated through [add],
  /// [remove], [toggle], or [clear].
  Set<V> get values => Set.unmodifiable(_values);

  /// A live, read-only view of the selected values in the order they were
  /// added.
  ///
  /// Unlike [values], which copies, the view follows later changes and
  /// costs nothing to read.
  Set<V> get valuesView => UnmodifiableSetView<V>(_values);

  /// Number of currently selected values.
  int get count => _values.length;

  /// Whether no values are currently selected.
  ///
  /// An empty filter passes all items in [apply].
  bool get isEmpty => _values.isEmpty;

  /// Whether at least one value is currently selected.
  bool get isNotEmpty => _values.isNotEmpty;

  /// Returns whether [value] is currently selected.
  bool contains(V value) => _values.contains(value);

  /// {@template mz_collection.filter_apply}
  /// Returns whether [item] passes this filter.
  ///
  /// When [source] is [TransformSource.remote], always returns `true`
  /// (remote-only filters do not filter locally).
  ///
  /// When no values are selected, returns `true` (an empty filter passes all
  /// items).
  ///
  /// Otherwise, uses [mode] to combine the selected values:
  /// - [FilterMode.any]: passes if item matches ANY value (OR)
  /// - [FilterMode.all]: passes if item matches ALL values (AND)
  /// {@endtemplate}
  bool apply(T item) {
    // Remote-only filters don't filter locally
    if (source == TransformSource.remote) return true;
    if (_values.isEmpty) return true;
    // Runs per item on every filter pass: index a list, not the set.
    final values = _valueList.list ??= List<V>.of(_values, growable: false);
    final any = mode == FilterMode.any;
    final test = this.test;
    for (var i = 0; i < values.length; i++) {
      if (test(item, values[i]) == any) return any;
    }
    return !any;
  }

  // Cached fixed-length list copy of _values for fast apply iteration.
  final _valueList = _ValueList<V>();

  /// {@template mz_collection.filter_add}
  /// Adds [value] to the selected values.
  ///
  /// If [singleSelect] is `true`, clears existing values first.
  ///
  /// Returns `true` if the value was added (was not already present).
  /// Returns `false` if the value was already selected (no change made).
  ///
  /// Notifies listeners only when the value set actually changes.
  /// {@endtemplate}
  bool add(V value) {
    ensureActive();
    final typed = _typed(value);
    if (singleSelect) {
      if (_values.length == 1 && _values.first == typed) return false;
      _values.clear();
    }
    if (_values.add(typed)) {
      _notify();
      return true;
    }
    return false;
  }

  /// {@template mz_collection.filter_remove}
  /// Removes [value] from the selected values.
  ///
  /// Returns `true` if the value was removed (was present).
  /// Returns `false` if the value wasn't selected (no change made).
  ///
  /// Notifies listeners only when the value set actually changes.
  /// {@endtemplate}
  bool remove(V value) {
    ensureActive();
    if (_values.remove(value)) {
      _notify();
      return true;
    }
    return false;
  }

  /// {@template mz_collection.filter_toggle}
  /// Toggles [value] in the selected values.
  ///
  /// If present, removes it. If absent, adds it.
  ///
  /// Returns `true` if value is now selected, `false` if now unselected.
  ///
  /// Always notifies listeners since the state always changes.
  /// {@endtemplate}
  bool toggle(V value) {
    ensureActive();
    if (_values.contains(value)) {
      _values.remove(value);
    } else {
      // A single-select filter keeps one value.
      final typed = _typed(value);
      if (singleSelect) _values.clear();
      _values.add(typed);
    }
    _notify();
    return _values.contains(value);
  }

  // A value given to a filter without the type of its values, as a manager
  // gives it out, is checked here: a release build for the web leaves out the
  // checks of parameters.
  V _typed(Object? value) => value as V;

  /// {@template mz_collection.filter_clear}
  /// Clears all selected values.
  ///
  /// After clearing, [apply] will return `true` for all items.
  ///
  /// Notifies listeners only if there were values to clear.
  /// {@endtemplate}
  void clear() {
    ensureActive();
    if (_values.isEmpty) return;
    _values.clear();
    _notify();
  }

  // Selects [values], or the last one if [singleSelect], as one change.
  //
  // They are checked one by one: a manager gives its filters out without the
  // type of their values, and a list made for such a filter has none either.
  bool _select(Iterable<Object?> values, {bool alwaysNotify = false}) {
    ensureActive();
    // Read before the selected values change, which they may be a view of.
    final typed = [...values.map(_typed)];
    final next = <V>{
      if (!singleSelect) ...typed else if (typed.isNotEmpty) typed.last,
    };
    final changes = next.length != _values.length || !next.containsAll(_values);
    if (!changes && !alwaysNotify) return false;
    _values
      ..clear()
      ..addAll(next);
    _notify();
    return changes;
  }

  // The values of a snapshot as V. All that was [written] as JSON or in a URL
  // goes through [valueFromJson]. Without it, text is what was written,
  // DateTimes are read from ISO-8601 text, and numbers and booleans from text a
  // URL spells another way ('007', '1.50', 'TRUE').
  List<V> _read(List<dynamic> saved, {required List<dynamic>? written}) {
    final decode = valueFromJson;
    final isText = '' is V && 0 is! V;
    return [
      for (final Object? value
          in isText && decode == null ? written ?? saved : saved)
        // The null of a nullable filter needs no reader, and one that returns
        // null says that a value is gone.
        if (value is V && (value == null || decode == null || written == null))
          value
        else if (decode != null)
          ?decode(value)
        else
          ?_readPlain(value),
    ];
  }

  V? _readPlain(Object? saved) {
    final isDate = DateTime.utc(0) is V;
    if (!isDate && '' is! V && 0 is! V && 0.5 is! V && true is! V) {
      throw StateError(
        'The filter "$id" cannot read its saved value "$saved" as $V. '
        'Pass valueFromJson to the filter.',
      );
    }
    if (saved is String && isDate) return DateTime.tryParse(saved) as V?;
    final value = saved is String ? FilterSnapshot._parseLenient(saved) : saved;
    if (value is V) return value;
    if (value is num && 0.5 is V) return value.toDouble() as V;
    if ((value is num || value is bool) && '' is V) return '$value' as V;
    return null;
  }

  void _notify() {
    _valueList.list = null;
    onChanged?.call(this);
    notifyChanged();
  }

  /// Creates a copy of this filter with optional overrides.
  ///
  /// The new filter has its own value set and listeners. Pass `null`
  /// explicitly for [label] to reset it to [id]; omit it to keep the
  /// existing label.
  Filter<T, V> copyWith({
    String? id,
    Object? label = _unset,
    FilterPredicate<T, V>? test,
    FilterMode? mode,
    bool? singleSelect,
    TransformSource? source,
    Iterable<V>? values,
  }) {
    return Filter<T, V>(
      id: id ?? this.id,
      label: identical(label, _unset) ? this.label : label as String?,
      test: test ?? this.test,
      mode: mode ?? this.mode,
      singleSelect: singleSelect ?? this.singleSelect,
      source: source ?? this.source,
      values: values ?? _values,
      valueFromJson: valueFromJson,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Filter<T, V> && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Filter(id: $id, values: ${_values.length})';
}

/// {@template mz_collection.filter_expression}
/// Base class for filter expressions that enable complex composition.
///
/// Filter expressions combine filters with AND, OR, and NOT operators to build
/// boolean logic beyond the default composition modes of [FilterManager].
///
/// ## Expression Tree
///
/// ```text
///                    FilterExpression<T>
///                           │
///        ┌──────────────────┼──────────────────┐
///        │                  │                  │
///        ▼                  ▼                  ▼
///   FilterRef<T,V>    FilterAnd<T>       FilterOr<T>
///   wraps Filter      all must pass      any must pass
///        │                  │                  │
///        │                  └────────┬─────────┘
///        │                           │
///        │                           ▼
///        │                    FilterNot<T>
///        │                   inverts result
///        │
///        └──► Special: FilterAlways<T>, FilterNever<T>
/// ```
///
/// ## Operator Support
///
/// Expressions can be composed using Dart operators:
///
/// ```text
/// ┌────────────┬─────────────────────┬─────────────────────────┐
/// │  Operator  │      Result         │        Meaning          │
/// ├────────────┼─────────────────────┼─────────────────────────┤
/// │   a & b    │  FilterAnd([a, b])  │  Both must pass         │
/// │   a | b    │  FilterOr([a, b])   │  Either can pass        │
/// │    ~a      │  FilterNot(a)       │  Inverts the result     │
/// └────────────┴─────────────────────┴─────────────────────────┘
/// ```
///
/// ## Building Complex Expressions
///
/// Compose filters with boolean logic using the `.ref` extension:
///
/// ```dart
/// // Simple AND
/// final expr1 = statusFilter.ref & assigneeFilter.ref;
///
/// // Simple OR
/// final expr2 = statusFilter.ref | priorityFilter.ref;
///
/// // NOT
/// final expr3 = ~priorityFilter.ref;
///
/// // Complex: (status AND assignee) OR (NOT priority)
/// final expr4 = (statusFilter.ref & assigneeFilter.ref) | ~priorityFilter.ref;
///
/// // Apply to FilterManager
/// manager.setExpression(expr4);
/// ```
///
/// See also:
///
/// * [FilterRef], which wraps a [Filter] for use in expressions.
/// * [FilterAnd], which passes only when all sub-expressions pass.
/// * [FilterOr], which passes when any sub-expression passes.
/// * [FilterNot], which inverts the result of an expression.
/// {@endtemplate}
abstract class FilterExpression<T> {
  /// Creates a filter expression.
  const FilterExpression();

  /// Evaluates this expression against [item].
  ///
  /// Returns `true` if the item passes this expression, `false` otherwise.
  bool apply(T item);

  /// Creates an AND expression combining this with [other].
  ///
  /// The resulting expression passes only if both this AND [other] pass.
  FilterExpression<T> operator &(FilterExpression<T> other) =>
      FilterAnd<T>([this, other]);

  /// Creates an OR expression combining this with [other].
  ///
  /// The resulting expression passes if either this OR [other] passes.
  FilterExpression<T> operator |(FilterExpression<T> other) =>
      FilterOr<T>([this, other]);

  /// Creates a NOT expression inverting this expression.
  ///
  /// The resulting expression passes if this expression fails,
  /// and fails if this expression passes.
  // ignore: use_to_and_as_if_applicable
  FilterExpression<T> operator ~() => FilterNot<T>(this);
}

/// {@template mz_collection.filter_ref}
/// A filter expression that wraps a [Filter].
///
/// This allows filters to be used in complex expressions while maintaining
/// their individual state and listener notifications.
///
/// Wrapping filters for expression composition:
///
/// ```dart
/// final statusFilter = Filter<Ticket, Status>(
///   id: 'status',
///   test: (ticket, status) => ticket.status == status,
/// );
/// final assigneeFilter = Filter<Ticket, User>(
///   id: 'assignee',
///   test: (ticket, user) => ticket.assignee == user,
/// );
///
/// // Wrap in FilterRef for expression composition
/// final status = FilterRef(statusFilter);
/// final assignee = FilterRef(assigneeFilter);
///
/// // Now use operators
/// final expression = status & assignee;
/// ```
///
/// **Tip:** Use the [FilterToExpression.ref] extension for a more concise
/// syntax: `statusFilter.ref & assigneeFilter.ref`.
/// {@endtemplate}
class FilterRef<T, V> extends FilterExpression<T> {
  /// Creates a reference to [filter].
  const FilterRef(this.filter);

  /// The filter being referenced.
  final Filter<T, V> filter;

  @override
  bool apply(T item) => filter.apply(item);

  @override
  String toString() => 'FilterRef(${filter.id})';
}

/// {@template mz_collection.filter_and}
/// A filter expression where ALL sub-expressions must pass.
///
/// Evaluates sub-expressions in order and short-circuits on the first
/// failure (returns `false` immediately without evaluating remaining
/// expressions).
///
/// Creating AND expressions:
///
/// ```dart
/// // Using constructor
/// final expr = FilterAnd([
///   FilterRef(statusFilter),
///   FilterRef(assigneeFilter),
///   FilterRef(priorityFilter),
/// ]);
///
/// // Using operator (creates nested structure for multiple)
/// final expr2 = status & assignee & priority;
/// // Equivalent to: FilterAnd([FilterAnd([status, assignee]), priority])
/// ```
/// {@endtemplate}
class FilterAnd<T> extends FilterExpression<T> {
  /// Creates an AND expression from [expressions].
  ///
  /// All expressions in the list must pass for the AND to pass.
  const FilterAnd(this.expressions);

  /// The sub-expressions that must all pass.
  final List<FilterExpression<T>> expressions;

  @override
  bool apply(T item) {
    for (var i = 0; i < expressions.length; i++) {
      if (!expressions[i].apply(item)) return false;
    }
    return true;
  }

  @override
  String toString() => 'FilterAnd(${expressions.length})';
}

/// {@template mz_collection.filter_or}
/// A filter expression where ANY sub-expression must pass.
///
/// Evaluates sub-expressions in order and short-circuits on the first
/// success (returns `true` immediately without evaluating remaining
/// expressions).
///
/// Creating OR expressions:
///
/// ```dart
/// // Using constructor
/// final expr = FilterOr([
///   FilterRef(statusFilter),
///   FilterRef(priorityFilter),
/// ]);
///
/// // Using operator
/// final expr2 = status | priority;
/// ```
/// {@endtemplate}
class FilterOr<T> extends FilterExpression<T> {
  /// Creates an OR expression from [expressions].
  ///
  /// At least one expression must pass for the OR to pass.
  const FilterOr(this.expressions);

  /// The sub-expressions where at least one must pass.
  final List<FilterExpression<T>> expressions;

  @override
  bool apply(T item) {
    for (var i = 0; i < expressions.length; i++) {
      if (expressions[i].apply(item)) return true;
    }
    return false;
  }

  @override
  String toString() => 'FilterOr(${expressions.length})';
}

/// {@template mz_collection.filter_not}
/// A filter expression that inverts another expression.
///
/// Returns `true` when the wrapped expression returns `false`, and vice versa.
///
/// Creating NOT expressions:
///
/// ```dart
/// // Using constructor
/// final notPriority = FilterNot(FilterRef(priorityFilter));
///
/// // Using operator
/// final notPriority2 = ~FilterRef(priorityFilter);
///
/// // Complex: items that pass status but NOT priority
/// final expr = status & ~priority;
/// ```
/// {@endtemplate}
class FilterNot<T> extends FilterExpression<T> {
  /// Creates a NOT expression for [expression].
  const FilterNot(this.expression);

  /// The expression to invert.
  final FilterExpression<T> expression;

  @override
  bool apply(T item) => !expression.apply(item);

  @override
  String toString() => 'FilterNot($expression)';
}

/// {@template mz_collection.filter_always}
/// A filter expression that always passes.
///
/// Useful as a default expression or identity element in filter chains.
///
/// This is what [FilterManager] uses internally when no filters are active.
/// {@endtemplate}
class FilterAlways<T> extends FilterExpression<T> {
  /// Creates an always-pass expression.
  const FilterAlways();

  @override
  bool apply(T item) => true;

  @override
  String toString() => 'FilterAlways';
}

/// {@template mz_collection.filter_never}
/// A filter expression that never passes.
///
/// Useful for testing or as an explicit "no results" filter.
/// {@endtemplate}
class FilterNever<T> extends FilterExpression<T> {
  /// Creates a never-pass expression.
  const FilterNever();

  @override
  bool apply(T item) => false;

  @override
  String toString() => 'FilterNever';
}

/// Changes several values of a [Filter] at once.
///
/// The values have the type of the filter as the caller knows it, so a wrong
/// one is an error of the analyzer. A filter read from a [FilterManager] takes
/// any values, and throws a [TypeError] for one that is not of its type.
///
/// ```dart
/// statusFilter.setAll([Status.open, Status.inProgress]);
/// manager['status']!.addAll([Status.closed]);
/// ```
extension FilterValues<T, V> on Filter<T, V> {
  /// {@template mz_collection.filter_set_all}
  /// Replaces all selected values with [values].
  ///
  /// This is equivalent to calling [Filter.clear] followed by adding each
  /// value, but only notifies listeners once.
  ///
  /// If [Filter.singleSelect] is `true`, only the last value in [values] is
  /// kept.
  /// {@endtemplate}
  void setAll(Iterable<V> values) => _select(values, alwaysNotify: true);

  /// Adds each of [values] that is not selected yet, as one change.
  ///
  /// If [Filter.singleSelect] is `true`, only the last of [values] is kept, as
  /// with [setAll].
  ///
  /// Notifies listeners once, and only when the selected values changed.
  /// Returns whether they changed.
  bool addAll(Iterable<V> values) => _select(
    singleSelect && values.isNotEmpty ? values : [..._values, ...values],
  );

  /// Removes each of [values] that is selected, as one change.
  ///
  /// Notifies listeners once, and only when the selected values changed.
  /// Returns whether they changed.
  bool removeAll(Iterable<V> values) {
    final removed = values.toSet();
    return _select(_values.where((value) => !removed.contains(value)));
  }

  /// Replaces the selected values with [values] as one change, keeping
  /// their order; does nothing when they are already the selected values
  /// (in any order).
  ///
  /// If [Filter.singleSelect] is `true`, only the last of [values] is kept, as
  /// with [setAll]. Unlike [setAll], listeners are notified only when the
  /// values changed. Returns whether they changed.
  bool replaceAll(Iterable<V> values) => _select(values);
}

/// Extension to convert [Filter] to [FilterRef] for expression composition.
///
/// This extension provides a convenient way to create filter expressions
/// without manually wrapping filters in [FilterRef].
///
/// Using the ref extension for composition:
///
/// ```dart
/// final statusFilter = Filter<Ticket, Status>(
///   id: 'status',
///   test: (ticket, status) => ticket.status == status,
/// );
/// final assigneeFilter = Filter<Ticket, User>(
///   id: 'assignee',
///   test: (ticket, user) => ticket.assignee == user,
/// );
/// final priorityFilter = Filter<Ticket, Priority>(
///   id: 'priority',
///   test: (ticket, priority) => ticket.priority == priority,
/// );
///
/// // Instead of verbose FilterRef wrapping:
/// final expr1 = FilterRef(statusFilter) & FilterRef(assigneeFilter);
///
/// // Use the concise .ref getter:
/// final expr2 = statusFilter.ref & assigneeFilter.ref;
///
/// // Complex expressions become readable:
/// final expr3 = (statusFilter.ref & assigneeFilter.ref) | ~priorityFilter.ref;
/// ```
extension FilterToExpression<T, V> on Filter<T, V> {
  /// A [FilterRef] wrapping this filter for composition in [FilterExpression]s.
  ///
  /// Enables boolean composition operators (`&`, `|`, `~`) directly on filter
  /// instances.
  FilterRef<T, V> get ref => FilterRef<T, V>(this);
}

// ============================================================================
// Field Filter
// ============================================================================

/// A filter over one field of an item (a table column): its values are
/// [ValueFilter]s, tested against the value `valueOf` reads from each
/// item.
///
/// A field usually holds one filter at a time (what its filter box or
/// value checklist says): set it with `replaceAll([filter])`, clear it
/// with `clear()`. Several filters must all pass ([FilterMode.all]) unless
/// [mode] says otherwise. Rules across fields are [FilterExpression]s of
/// field filters ([FilterManager.setExpression]).
///
/// Its values save as their JSON ([ValueFilter.toJson]) in a
/// [FilterSnapshot] and restore through [ValueFilter.fromJson], with the
/// named tests of [names]; a filter without JSON (an unnamed
/// [ValueFilter.where]) is not saved.
///
/// ```dart
/// final amount = FieldFilter<Line>(id: 'amount', valueOf: (l) => l.amount);
/// amount.replaceAll([?ValueFilterParser.number('>100')]);
/// ```
class FieldFilter<T> extends Filter<T, ValueFilter> {
  /// Creates a [FieldFilter] evaluating [ValueFilter] predicates against the
  /// field extracted by [valueOf].
  FieldFilter({
    required super.id,
    required Object? Function(T item) valueOf,
    this.names = const {},
    super.label,
    super.mode = FilterMode.all,
    super.source,
    super.values,
    super.onChanged,
  }) : super(test: (item, filter) => filter.matches(valueOf(item), item));

  /// The tests of named [ValueFilter.where] filters, by name, for
  /// [FilterManager.restoreState].
  final Map<String, ValueTest> names;

  @override
  List<ValueFilter> _read(
    List<dynamic> saved, {
    required List<dynamic>? written,
  }) => [
    for (final value in saved)
      if (value is ValueFilter)
        value
      else
        ?ValueFilter.fromJson(value, names: names),
  ];
}

// ============================================================================
// Search Filter
// ============================================================================

/// {@template mz_collection.values_retriever}
/// A function type that retrieves searchable string values from an item.
///
/// The retriever receives the [item] being searched and returns an iterable
/// of string values to search within.
///
/// Common retriever patterns:
///
/// ```dart
/// // Single field
/// ValuesRetriever<User> nameRetriever = (user) => [user.name];
///
/// // Multiple fields
/// ValuesRetriever<User> multiRetriever = (user) => [
///   user.name,
///   user.email,
///   user.department,
/// ];
///
/// // Nested/computed values
/// ValuesRetriever<Ticket> ticketRetriever = (ticket) => [
///   ticket.title,
///   ticket.description,
///   ticket.assignee?.name,
///   ...ticket.tags,
/// ];
/// ```
/// {@endtemplate}
typedef ValuesRetriever<T> = Iterable<String?> Function(T item);

/// {@template mz_collection.search_filter}
/// A specialized filter for text-based searching.
///
/// Unlike regular filters that test against a set of discrete values,
/// a [SearchFilter] tests items against a text query using substring
/// matching across multiple searchable fields.
///
/// ## Architecture
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────┐
/// │                    SearchFilter<Ticket>                       │
/// │                                                               │
/// │  id: 'search'          query: 'bug fix'                       │
/// │  source: TransformSource.local                                │
/// │                                                               │
/// │  valuesRetriever: (ticket) => [                               │
/// │    ticket.title,                                              │
/// │    ticket.description,                                        │
/// │    ticket.assignee?.name,                                     │
/// │  ]                                                            │
/// │                                                               │
/// │  ┌─────────────────────────────────────────────────────────┐  │
/// │  │             apply(ticket)                               │  │
/// │  │                                                         │  │
/// │  │  1. Extract: values = valuesRetriever(ticket)           │  │
/// │  │  2. Match: values.any(v => v.contains(query))           │  │
/// │  │  3. Return: true if any value contains query            │  │
/// │  └─────────────────────────────────────────────────────────┘  │
/// └───────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Search Modes
///
/// ```text
/// ┌──────────────────────┬────────────────────────────────────────────┐
/// │        Mode          │              Behavior                      │
/// ├──────────────────────┼────────────────────────────────────────────┤
/// │ TransformSource.local  │ Filters locally using valuesRetriever      │
/// │ TransformSource.remote │ Query sent to server, no local filtering   │
/// │ TransformSource.combined│ Both local filtering and remote query     │
/// └──────────────────────┴────────────────────────────────────────────┘
/// ```
///
/// ## Basic Usage
///
/// Creating a search filter:
///
/// ```dart
/// final searchFilter = SearchFilter<Ticket>(
///   id: 'search',
///   valuesRetriever: (ticket) => [
///     ticket.title,
///     ticket.description,
///     ticket.assignee?.name,
///   ],
/// );
///
/// // Set search query
/// searchFilter.query = 'urgent bug';
///
/// // Filter items
/// final matches = tickets.where(searchFilter.apply).toList();
///
/// // Or add to FilterManager
/// final manager = FilterManager<Ticket>(
///   filters: [statusFilter, searchFilter],
/// );
/// ```
///
/// See also:
///
/// * [Filter], which provides the base class for discrete value filtering.
/// * [FilterManager], which coordinates multiple filters including search.
/// {@endtemplate}
class SearchFilter<T> extends Filter<T, String> {
  /// Creates a search filter.
  ///
  /// The [valuesRetriever] extracts searchable strings from each item.
  /// For [TransformSource.remote], valuesRetriever can be a no-op since
  /// filtering happens server-side.
  ///
  /// The [source] determines where filtering occurs:
  /// - [TransformSource.local]: Client-side filtering only
  /// - [TransformSource.remote]: Server-side filtering, no local apply
  /// - [TransformSource.combined]: Both client and server filtering
  ///
  /// With [matchEmptyValues], items with no searchable text match every
  /// query; otherwise they match only an empty query.
  SearchFilter({
    required ValuesRetriever<T> valuesRetriever,
    super.id = 'search',
    super.source = TransformSource.local,
    String? query,
    super.label,
    super.onChanged,
    bool matchEmptyValues = false,
  }) : super(
         test: _createSearchTest(
           valuesRetriever,
           matchEmptyValues: matchEmptyValues,
         ),
         singleSelect: true,
       ) {
    if (query != null && query.isNotEmpty) {
      add(query);
    }
  }

  /// Creates a remote-only search filter.
  ///
  /// This filter always returns `true` from [apply] because filtering runs
  /// server-side; [query] exposes the search string for API requests.
  factory SearchFilter.remote({
    String id = 'search',
    String? query,
    String? label,
    ValueListener<Filter<T, String>>? onChanged,
  }) {
    return SearchFilter<T>(
      id: id,
      valuesRetriever: noOpRetriever,
      source: TransformSource.remote,
      query: query,
      label: label,
      onChanged: onChanged,
    );
  }

  /// No-op values retriever for remote-only filters.
  @visibleForTesting
  static Iterable<String?> noOpRetriever(dynamic _) => const [];

  static FilterPredicate<T, String> _createSearchTest<T>(
    ValuesRetriever<T> valuesRetriever, {
    required bool matchEmptyValues,
  }) {
    String? cachedRawQuery;
    var queryLower = '';
    var queryIsAscii = true;
    return (item, query) {
      if (query.isEmpty) return true;
      if (!identical(query, cachedRawQuery) && query != cachedRawQuery) {
        cachedRawQuery = query;
        queryLower = query.toLowerCase();
        queryIsAscii = _isAscii(queryLower);
      }
      return _matchesPrepared(
        valuesRetriever(item),
        queryLower,
        queryIsAscii: queryIsAscii,
        matchEmptyValues: matchEmptyValues,
      );
    };
  }

  /// Returns whether any value in [values] contains [query], ignoring case.
  ///
  /// An empty [query] matches everything; when [matchEmptyValues] is `true`,
  /// items without non-null text values also match.
  static bool matches(
    Iterable<String?> values,
    String query, {
    bool matchEmptyValues = false,
  }) {
    if (query.isEmpty) return true;
    final queryLower = query.toLowerCase();
    return _matchesPrepared(
      values,
      queryLower,
      queryIsAscii: _isAscii(queryLower),
      matchEmptyValues: matchEmptyValues,
    );
  }

  static bool _matchesPrepared(
    Iterable<String?> values,
    String queryLower, {
    required bool queryIsAscii,
    required bool matchEmptyValues,
  }) {
    var hasAnyString = false;
    if (values is List<String?>) {
      for (var i = 0; i < values.length; i++) {
        final value = values[i];
        if (value == null) continue;
        hasAnyString = true;
        if (_containsIgnoreCase(
          value,
          queryLower,
          queryIsAscii: queryIsAscii,
        )) {
          return true;
        }
      }
    } else {
      for (final value in values) {
        if (value == null) continue;
        hasAnyString = true;
        if (_containsIgnoreCase(
          value,
          queryLower,
          queryIsAscii: queryIsAscii,
        )) {
          return true;
        }
      }
    }
    return matchEmptyValues && !hasAnyString;
  }

  static bool _isAscii(String text) {
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) >= 0x80) return false;
    }
    return true;
  }

  static bool _containsIgnoreCase(
    String haystack,
    String needleLower, {
    required bool queryIsAscii,
  }) {
    final needleLen = needleLower.length;
    if (needleLen == 0) return true;
    if (!queryIsAscii) return haystack.toLowerCase().contains(needleLower);
    final haystackLen = haystack.length;
    if (haystackLen < needleLen) {
      for (var i = 0; i < haystackLen; i++) {
        if (haystack.codeUnitAt(i) >= 0x80) {
          return haystack.toLowerCase().contains(needleLower);
        }
      }
      return false;
    }
    final first = needleLower.codeUnitAt(0);
    final lastStart = haystackLen - needleLen;
    for (var i = 0; i < haystackLen; i++) {
      var c = haystack.codeUnitAt(i);
      if (c >= 0x80) return haystack.toLowerCase().contains(needleLower);
      if (i > lastStart) continue;
      if (c >= 0x41 && c <= 0x5A) c |= 0x20;
      if (c != first) continue;
      var j = 1;
      for (; j < needleLen; j++) {
        var hc = haystack.codeUnitAt(i + j);
        if (hc >= 0x80) return haystack.toLowerCase().contains(needleLower);
        if (hc >= 0x41 && hc <= 0x5A) hc |= 0x20;
        if (hc != needleLower.codeUnitAt(j)) break;
      }
      if (j == needleLen) return true;
    }
    return false;
  }

  /// Returns whether [item]'s text values contain [query], using [matches].
  ///
  /// A `null` or empty [query] matches without reading values. This is the
  /// rule an item-level search applies when it holds a retriever and a query
  /// rather than a [SearchFilter].
  static bool matchesItem<T>(
    T item,
    ValuesRetriever<T> valuesRetriever,
    String? query, {
    bool matchEmptyValues = false,
  }) {
    if (query == null || query.isEmpty) return true;
    return matches(
      valuesRetriever(item),
      query,
      matchEmptyValues: matchEmptyValues,
    );
  }

  /// The current search query.
  ///
  /// Setting this replaces any existing query value, as one change (none
  /// when the query is the same).
  String get query => values.firstOrNull ?? '';
  set query(String value) {
    ensureActive();
    // One change: clearing first would notify for an empty query, and a
    // remote search would ask the server for every item in between.
    replaceAll([if (value.isNotEmpty) value]);
  }

  @override
  String toString() => 'SearchFilter(id: $id, query: $query, mode: $source)';
}

/// {@template mz_collection.filter_manager}
/// Manages multiple filters with composition support.
///
/// A [FilterManager] holds a collection of filters and determines how to
/// combine them when evaluating items. It supports both simple composition
/// (AND/OR all filters via [CompositionMode]) and complex custom expressions
/// (via [setExpression]).
///
/// ## Architecture
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────────┐
/// │                     FilterManager<Ticket>                         │
/// │                                                                   │
/// │  mode: CompositionMode.and                                        │
/// │  _customExpression: null (uses mode)                              │
/// │                                                                   │
/// │  ┌─────────────────────────────────────────────────────────────┐  │
/// │  │                _filters: Map<String, Filter>                │  │
/// │  │                                                             │  │
/// │  │  'status' ──► Filter<Ticket, Status>                        │  │
/// │  │                 └─► addChangeListener(_onFilterChanged)     │  │
/// │  │                                                             │  │
/// │  │  'assignee' ──► Filter<Ticket, User>                        │  │
/// │  │                  └─► addChangeListener(_onFilterChanged)    │  │
/// │  │                                                             │  │
/// │  │  'priority' ──► Filter<Ticket, Priority>                    │  │
/// │  │                  └─► addChangeListener(_onFilterChanged)    │  │
/// │  └─────────────────────────────────────────────────────────────┘  │
/// │                              │                                    │
/// │                     _onFilterChanged(filter)                      │
/// │                              │                                    │
/// │                              ▼                                    │
/// │                     notifyChanged()  ──► UI updates               │
/// └───────────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Filter Lifecycle
///
/// ```text
///    add(filter)              filter.add(value)          remove(id)
///         │                         │                         │
///         ▼                         ▼                         ▼
///  ┌─────────────┐          ┌─────────────┐          ┌─────────────┐
///  │   Register  │          │   Filter    │          │  Unregister │
///  │   listener  │          │   notifies  │          │   listener  │
///  └──────┬──────┘          └──────┬──────┘          └──────┬──────┘
///         │                        │                        │
///         ▼                        ▼                        ▼
///  notifyChanged()        _onFilterChanged()        notifyChanged()
///         │                        │                        │
///         └────────────────────────┼────────────────────────┘
///                                  ▼
///                           UI rebuilds
/// ```
///
/// ## Basic Usage
///
/// Creating and using a filter manager:
///
/// ```dart
/// final manager = FilterManager<Ticket>(
///   filters: [
///     Filter(
///       id: 'status',
///       test: (t, s) => t.status == s,
///     ),
///     Filter(
///       id: 'assignee',
///       test: (t, u) => t.assignee?.id == u.id,
///     ),
///   ],
///   mode: CompositionMode.and,
/// );
///
/// // Add values through the manager
/// manager['status']?.add(Status.open);
/// manager.getFilter<User>('assignee')?.add(currentUser);
///
/// // Filter a list
/// final filtered = tickets.where(manager.apply).toList();
/// ```
///
/// ## Custom Expressions
///
/// Custom expressions can override the default composition:
///
/// ```dart
/// // Default: status AND assignee AND priority (all must pass)
///
/// // Custom: (status AND assignee) OR priority using .ref extension
/// manager.setExpression(
///   (manager['status']!.ref & manager['assignee']!.ref)
///       | manager['priority']!.ref,
/// );
///
/// // Revert to default composition
/// manager.setExpression(null);
/// ```
///
/// ## Listening to Changes
///
/// React to any filter change:
///
/// ```dart
/// // Via constructor callback
/// final manager = FilterManager<Ticket>(
///   filters: [...],
///   onChanged: (filter) {
///     print('Filter ${filter.id} changed');
///   },
/// );
///
/// // Via ChangeListenable pattern
/// manager.addChangeListener(() {
///   setState(() {
///     _filteredItems = items.where(manager.apply).toList();
///   });
/// });
/// ```
///
/// See also:
///
/// * [Filter], which defines an individual filter registered in this manager.
/// * [CompositionMode], which controls default AND/OR logic between filters.
/// * [FilterExpression], which composes custom boolean filter trees.
/// * [setExpression], which overrides default composition with custom logic.
/// {@endtemplate}
class FilterManager<T> with ChangeListenable {
  /// {@template mz_collection.filter_manager_constructor}
  /// Creates a new filter manager.
  ///
  /// Initial [filters] can be provided and will be added immediately.
  ///
  /// The [mode] determines how filters are combined when no custom
  /// expression is set:
  /// - [CompositionMode.and] (default): all filters must pass
  /// - [CompositionMode.or]: any filter must pass
  ///
  /// The [onChanged] callback is called when any managed filter changes.
  /// {@endtemplate}
  FilterManager({
    Iterable<Filter<T, dynamic>>? filters,
    this.mode = CompositionMode.and,
    this.onChanged,
  }) {
    filters?.forEach(add);
  }

  /// Default composition mode when no custom expression is set.
  ///
  /// See [CompositionMode] for available modes.
  final CompositionMode mode;

  /// Optional callback called whenever any managed filter changes.
  ///
  /// Receives the modified filter as its argument.
  final ValueListener<Filter<T, dynamic>>? onChanged;

  final Map<String, Filter<T, dynamic>> _filters = {};
  final Map<String, ChangeListener> _filterListeners = {};

  FilterExpression<T>? _customExpression;

  // Cached default expression invalidated on filter additions, removals, or
  // value changes to avoid rebuilding on every apply call.
  FilterExpression<T>? _cachedDefaultExpression;

  /// Read-only iterable of all filters managed by this manager.
  Iterable<Filter<T, dynamic>> get filters => _filters.values;

  /// Filters configured for remote processing ([TransformSource.remote] or
  /// [TransformSource.combined]).
  Iterable<Filter<T, dynamic>> get remoteFilters =>
      _filters.values.where((f) => f.isRemote);

  /// Filters configured for local processing ([TransformSource.local] or
  /// [TransformSource.combined]).
  Iterable<Filter<T, dynamic>> get localFilters =>
      _filters.values.where((f) => f.isLocal);

  /// Total number of filters registered in this manager.
  int get filterCount => _filters.length;

  /// Total number of selected values across all registered filters.
  int get selectedCount => _filters.values.fold(0, (sum, f) => sum + f.count);

  /// Whether every managed filter has no selected values.
  ///
  /// When `true`, [apply] passes all items.
  bool get isEmpty => _filters.values.every((f) => f.isEmpty);

  /// Whether at least one managed filter has selected values.
  bool get isNotEmpty => _filters.values.any((f) => f.isNotEmpty);

  /// Returns the filter with the given [id], or `null` if not found.
  ///
  /// For type-safe access with a specific value type, see [getFilter].
  Filter<T, dynamic>? operator [](String id) => _filters[id];

  /// Returns the filter with the given [id] cast to [Filter<T, V>].
  ///
  /// Returns `null` if not found.
  ///
  /// Throws [TypeError] if the filter exists but has a different value type.
  Filter<T, V>? getFilter<V>(String id) => _filters[id] as Filter<T, V>?;

  /// Returns whether a filter with [id] exists in this manager.
  bool contains(String id) => _filters.containsKey(id);

  int _batchDepth = 0;
  bool _batchDirty = false;

  void _onFilterChanged(Filter<T, dynamic> filter) {
    _cachedDefaultExpression = null; // Invalidate cache
    if (_batchDepth > 0) {
      _batchDirty = true;
      onChanged?.call(filter);
      return;
    }
    onChanged?.call(filter);
    notifyChanged();
  }

  /// {@template mz_collection.filter_manager_add}
  /// Adds [filter] to this manager.
  ///
  /// If a filter with the same id already exists, it is replaced and
  /// its listener is removed.
  ///
  /// The manager automatically listens to filter changes and notifies
  /// its own listeners when any filter changes.
  /// {@endtemplate}
  void add(Filter<T, dynamic> filter) {
    ensureActive();
    final oldListener = _filterListeners[filter.id];
    if (oldListener != null) {
      _filters[filter.id]?.removeChangeListener(oldListener);
    }
    _filters[filter.id] = filter;
    void listener() => _onFilterChanged(filter);
    _filterListeners[filter.id] = listener;
    filter.addChangeListener(listener);
    _cachedDefaultExpression = null; // Invalidate cache
    notifyChanged();
  }

  /// Adds multiple [filters] to this manager.
  ///
  /// Equivalent to calling [add] for each filter, but only notifies
  /// listeners once at the end.
  void addAll(Iterable<Filter<T, dynamic>> filters) {
    ensureActive();
    for (final filter in filters) {
      final oldListener = _filterListeners[filter.id];
      if (oldListener != null) {
        _filters[filter.id]?.removeChangeListener(oldListener);
      }
      _filters[filter.id] = filter;
      void listener() => _onFilterChanged(filter);
      _filterListeners[filter.id] = listener;
      filter.addChangeListener(listener);
    }
    _cachedDefaultExpression = null; // Invalidate cache
    notifyChanged();
  }

  /// {@template mz_collection.filter_manager_remove}
  /// Removes the filter with the given [id].
  ///
  /// Returns the removed filter, or `null` if no filter with that id exists.
  ///
  /// The filter's listener is removed before returning.
  /// {@endtemplate}
  Filter<T, dynamic>? remove(String id) {
    ensureActive();
    final filter = _filters.remove(id);
    final listener = _filterListeners.remove(id);
    if (filter != null && listener != null) {
      filter.removeChangeListener(listener);
      _cachedDefaultExpression = null; // Invalidate cache
      notifyChanged();
    }
    return filter;
  }

  void _endBatch() {
    _batchDepth--;
    if (_batchDepth == 0 && _batchDirty) {
      _batchDirty = false;
      if (!isDisposed) notifyChanged();
    }
  }

  /// {@template mz_collection.filter_manager_clear}
  /// Clears all selected values in all filters.
  ///
  /// The filters themselves remain in the manager; only their values
  /// are cleared.
  ///
  /// After clearing, [apply] returns `true` for all items.
  /// {@endtemplate}
  void clear() {
    ensureActive();
    _batchDepth++;
    try {
      for (final filter in List<Filter<T, dynamic>>.of(_filters.values)) {
        filter.clear();
      }
    } finally {
      _endBatch();
    }
  }

  /// Removes all filters from this manager.
  ///
  /// Unlike [clear], this removes the filter instances themselves.
  /// Listeners are removed from all filters before removal.
  void clearAll() {
    ensureActive();
    for (final entry in _filters.entries) {
      final listener = _filterListeners[entry.key];
      if (listener != null) {
        entry.value.removeChangeListener(listener);
      }
    }
    _filters.clear();
    _filterListeners.clear();
    _cachedDefaultExpression = null; // Invalidate cache
    notifyChanged();
  }

  /// {@template mz_collection.filter_manager_set_expression}
  /// Sets a custom filter [expression] for complex logic.
  ///
  /// When set, this expression is used instead of [mode] for
  /// combining filters.
  ///
  /// The expression is the whole local filter: a filter it does not name
  /// (for example one registered later) is ignored by [apply] and
  /// [filter], whatever its values, until the expression names it or is
  /// cleared. A named filter without values passes every item, so in an
  /// OR it makes the expression pass (the default composition skips empty
  /// filters instead), and its negation passes none. The expression
  /// applies even while no filter has values. Remote filters still reach
  /// the server (a controller's `PageRequest` lists every filter with
  /// values).
  ///
  /// Passing `null` reverts to default composition via [mode].
  ///
  /// Example custom expressions using the `.ref` extension:
  ///
  /// ```dart
  /// // All filters must pass (same as CompositionMode.and)
  /// manager.setExpression(
  ///   statusFilter.ref & assigneeFilter.ref,
  /// );
  ///
  /// // Complex logic: (A AND B) OR NOT C
  /// manager.setExpression(
  ///   (filterA.ref & filterB.ref) | ~filterC.ref,
  /// );
  ///
  /// // Revert to default
  /// manager.setExpression(null);
  /// ```
  /// {@endtemplate}
  void setExpression(FilterExpression<T>? expression) {
    ensureActive();
    _customExpression = expression;
    _cachedDefaultExpression = null; // Invalidate cache (relevant if reverting)
    notifyChanged();
  }

  FilterExpression<T> get _defaultExpression {
    // Single loop instead of where().map().toList() chain
    final activeFilters = <FilterRef<T, dynamic>>[];
    for (final f in _filters.values) {
      if (f.isNotEmpty && f.isLocal) activeFilters.add(f.ref);
    }
    if (activeFilters.isEmpty) return FilterAlways<T>();
    if (activeFilters.length == 1) return activeFilters.first;
    return switch (mode) {
      CompositionMode.and => FilterAnd<T>(activeFilters),
      CompositionMode.or => FilterOr<T>(activeFilters),
    };
  }

  /// {@template mz_collection.filter_manager_apply}
  /// Returns whether [item] passes all active filters.
  ///
  /// If a custom expression was set via [setExpression], uses that.
  /// Otherwise, combines active filters using [mode].
  ///
  /// Empty filters (no selected values) are skipped in the default
  /// expression.
  /// {@endtemplate}
  bool apply(T item) {
    final expression =
        _customExpression ?? (_cachedDefaultExpression ??= _defaultExpression);
    return expression.apply(item);
  }

  /// {@template mz_collection.filter_manager_filter}
  /// Filters [items] and returns only those that pass all active filters.
  ///
  /// This is the recommended way to filter a collection. The manager
  /// encapsulates all filtering logic including custom expressions.
  ///
  /// Returns the original [items] unchanged if:
  /// - No filters are active (all empty)
  /// - All active filters are remote-only ([TransformSource.remote])
  ///
  /// Filtering a collection:
  ///
  /// ```dart
  /// final manager = FilterManager<Ticket>(filters: [...]);
  /// manager['status']?.add(Status.open);
  ///
  /// // Filter returns lazy Iterable
  /// final filtered = manager.filter(tickets);
  ///
  /// // Convert to list if needed
  /// final filteredList = manager.filter(tickets).toList();
  /// ```
  /// {@endtemplate}
  Iterable<T> filter(Iterable<T> items) {
    if (!hasActiveLocalFilters) return items;
    return items.where(apply);
  }

  /// Whether [filter] may remove anything locally: a custom expression is
  /// set ([setExpression]) or a local filter has values.
  bool get hasActiveLocalFilters =>
      _customExpression != null ||
      (!isEmpty && _filters.values.any((f) => f.isNotEmpty && f.isLocal));

  /// {@template mz_collection.filter_manager_count_values}
  /// How many of [items] pass the filters, by the value [valueOf] reads
  /// from each: the counts of an Excel-style value filter.
  ///
  /// With [except], the filter with that id is left out, as if it had no
  /// values: the counts of a column's values then follow every other
  /// filter but not the column's own, so a value the user unchecks keeps
  /// its count and stays in the list. In a custom expression
  /// ([setExpression]) the left-out filter passes every item, as an
  /// empty filter does there.
  ///
  /// Remote filters keep every item, as in [filter]. [valueOf] runs once
  /// per kept item; values are compared with `==`, and NaN equals NaN. It
  /// runs when asked (as a value list opens, say), never as part of filtering.
  ///
  /// ```dart
  /// // Status values among the rows the other filters keep.
  /// final counts = manager.countValues(
  ///   tickets,
  ///   (ticket) => ticket.status,
  ///   except: 'status',
  /// );
  /// ```
  /// {@endtemplate}
  Map<V, int> countValues<V>(
    Iterable<T> items,
    V Function(T item) valueOf, {
    String? except,
  }) {
    final passes = _testExcept(except);
    final counts = LinkedHashMap<V, int>(
      equals: isSameValue,
      hashCode: valueHash,
    );
    for (final item in items) {
      if (passes != null && !passes(item)) continue;
      final value = valueOf(item);
      counts[value] = (counts[value] ?? 0) + 1;
    }
    return counts;
  }

  // The test of every filter but the one with id [except] (every filter
  // when null), or null when it passes every item.
  bool Function(T item)? _testExcept(String? except) {
    final custom = _customExpression;
    if (custom != null) {
      final expression = except == null ? custom : _without(custom, except);
      return expression is FilterAlways<T> ? null : expression.apply;
    }
    final active = <Filter<T, dynamic>>[
      for (final f in _filters.values)
        if (f.isNotEmpty && f.isLocal && f.id != except) f,
    ];
    if (active.isEmpty) return null;
    if (active.length == 1) return active.first.apply;
    return switch (mode) {
      CompositionMode.and => (item) {
        for (var i = 0; i < active.length; i++) {
          if (!active[i].apply(item)) return false;
        }
        return true;
      },
      CompositionMode.or => (item) {
        for (var i = 0; i < active.length; i++) {
          if (active[i].apply(item)) return true;
        }
        return false;
      },
    };
  }

  // Rewrites expression replacing references to filter id with FilterAlways.
  static FilterExpression<T> _without<T>(
    FilterExpression<T> expression,
    String id,
  ) => switch (expression) {
    FilterRef<T, dynamic>(:final filter) when filter.id == id =>
      FilterAlways<T>(),
    FilterAnd<T>(:final expressions) => FilterAnd<T>([
      for (final part in expressions) _without(part, id),
    ]),
    FilterOr<T>(:final expressions) => FilterOr<T>([
      for (final part in expressions) _without(part, id),
    ]),
    FilterNot<T>(expression: final inner) => FilterNot<T>(_without(inner, id)),
    _ => expression,
  };

  /// Detaches listeners from every registered [Filter] (without disposing
  /// caller-owned filters), clears the filter registry and cached expressions,
  /// and removes all listeners from this manager without permanently closing
  /// it.
  ///
  /// For terminal disposal that rejects subsequent writes and listener
  /// registrations, call [close].
  @override
  void dispose() {
    for (final entry in _filters.entries) {
      final listener = _filterListeners[entry.key];
      if (listener != null) {
        entry.value.removeChangeListener(listener);
      }
    }
    _filters.clear();
    _filterListeners.clear();
    _batchDirty = false;
    _cachedDefaultExpression = null;
    _customExpression = null;
    super.dispose();
  }

  @override
  String toString() =>
      'FilterManager(filters: ${_filters.length}, '
      'selected: $selectedCount)';

  // ===========================================================================
  // State Serialization
  // ===========================================================================

  /// Captures the current filter state for serialization.
  ///
  /// Returns a [FilterSnapshot] containing all filter values that can be
  /// serialized to JSON or a query string for persistence, deep linking,
  /// or sharing.
  ///
  /// Capturing and restoring filter state:
  ///
  /// ```dart
  /// // Capture current state
  /// final snapshot = manager.captureState();
  ///
  /// // Serialize to JSON for storage
  /// final json = snapshot.toJson();
  /// localStorage.setItem('filters', jsonEncode(json));
  ///
  /// // Or convert to URL query string
  /// final url = '/items?${snapshot.toQueryString()}';
  ///
  /// // Later, restore the state
  /// final savedJson = jsonDecode(localStorage.getItem('filters'));
  /// final restored = FilterSnapshot.fromJson(savedJson);
  /// manager.restoreState(restored);
  /// ```
  FilterSnapshot captureState() {
    final values = <String, List<dynamic>>{};
    for (final filter in _filters.values) {
      if (filter.isNotEmpty) {
        values[filter.id] = List<dynamic>.unmodifiable(filter.values);
      }
    }
    return FilterSnapshot._(Map<String, List<dynamic>>.unmodifiable(values));
  }

  /// Restores filter state from a [FilterSnapshot].
  ///
  /// Only restores values for filters that exist in this manager.
  /// Filters not present in the snapshot are cleared.
  /// Filter IDs in the snapshot that don't exist in this manager are ignored.
  /// Values are read as [Filter.valueFromJson] describes. A filter whose
  /// values cannot be read is cleared, and its error thrown once the others
  /// are restored; with more than one, the first error.
  ///
  /// Restoring filter state from a URL:
  ///
  /// ```dart
  /// // From URL query string
  /// final fromUrl = FilterSnapshot.fromQueryString(
  ///   Uri.parse(url).query,
  /// );
  /// manager.restoreState(fromUrl);
  ///
  /// // From stored JSON
  /// final fromJson = FilterSnapshot.fromJson(savedJson);
  /// manager.restoreState(fromJson);
  /// ```
  void restoreState(FilterSnapshot snapshot) {
    ensureActive();
    (Object, StackTrace)? failure;
    _batchDepth++;
    try {
      for (final filter in _filters.values.toList()) {
        var values = const <Object?>[];
        try {
          values = filter._read(
            snapshot._values[filter.id] ?? const [],
            written: snapshot._written[filter.id],
          );
        } on Object catch (error, stack) {
          failure ??= (error, stack);
        }
        values.isEmpty ? filter.clear() : filter.setAll(values);
      }
    } finally {
      _endBatch();
    }
    if (failure case (final error, final stack)) {
      Error.throwWithStackTrace(error, stack);
    }
  }
}

// =============================================================================
// Filter Snapshot (Serialization)
// =============================================================================

/// {@template mz_collection.filter_snapshot}
/// Serializable snapshot of active filter state.
///
/// Supports JSON and URL query-string serialization for persistence, deep
/// linking, and restoring filter configurations.
///
/// ## JSON Serialization
///
/// Serialize filter state to JSON:
///
/// ```dart
/// final snapshot = manager.captureState();
///
/// // To JSON
/// final json = snapshot.toJson();
/// // Result: {'status': ['active', 'pending'], 'priority': ['high']}
///
/// // From JSON
/// final restored = FilterSnapshot.fromJson(json);
/// ```
///
/// ## URL Query String
///
/// Serialize filter state to URL query string:
///
/// ```dart
/// final snapshot = manager.captureState();
///
/// // To query string
/// final query = snapshot.toQueryString();
/// // Result: 'filter.status=active,pending&filter.priority=high'
///
/// // Build URL
/// final url = '/items?$query';
///
/// // From query string
/// final restored = FilterSnapshot.fromQueryString(query);
/// ```
///
/// See also:
///
/// * [FilterManager.captureState], which creates a snapshot from live state.
/// * [FilterManager.restoreState], which restores state from a snapshot.
/// {@endtemplate}
@immutable
class FilterSnapshot {
  const FilterSnapshot._(this._values, [this._written = const {}]);

  /// Creates an empty filter snapshot.
  const FilterSnapshot.empty() : this._(const {});

  /// Creates a filter snapshot from a map of filter values.
  ///
  /// The map keys are filter IDs, and values are lists of selected values.
  factory FilterSnapshot.fromValues(Map<String, List<dynamic>> values) {
    return FilterSnapshot._(
      Map<String, List<dynamic>>.unmodifiable({
        for (final entry in values.entries)
          entry.key: List<dynamic>.unmodifiable(entry.value),
      }),
    );
  }

  /// Creates a snapshot from a JSON map.
  ///
  /// The map should have filter IDs as keys and lists of values as values.
  /// Non-list values are skipped instead of throwing.
  factory FilterSnapshot.fromJson(Map<String, dynamic> json) {
    final values = <String, List<dynamic>>{};
    for (final entry in json.entries) {
      if (entry.value case final List<dynamic> list) {
        values[entry.key] = List<dynamic>.unmodifiable(list);
      }
    }
    final all = Map<String, List<dynamic>>.unmodifiable(values);
    return FilterSnapshot._(all, all);
  }

  /// Creates a snapshot from a URL query string.
  ///
  /// Parses parameters with `filter.` prefix.
  /// Reads what [toQueryString] wrote, also when a router has written it again.
  factory FilterSnapshot.fromQueryString(String queryString) {
    if (queryString.isEmpty) return const FilterSnapshot.empty();

    final values = <String, List<dynamic>>{};
    final texts = <String, List<dynamic>>{};
    final params = rawQueryParameters(queryString);

    for (final entry in params.entries) {
      if (!entry.key.startsWith('filter.')) continue;

      final filterId = entry.key.substring(7); // Remove 'filter.' prefix
      if (filterId.isEmpty) continue;

      final written = texts[filterId] = readQueryList(entry.value).toList();
      values[filterId] = List<dynamic>.unmodifiable([
        for (final text in written)
          if (text == null) null else _parseValue(text),
      ]);
    }

    return FilterSnapshot._(Map.unmodifiable(values), texts);
  }

  final Map<String, List<dynamic>> _values;

  // What JSON or a URL holds for the filters that were read from one: a URL has
  // the text of a value only, and '3.0' is the same number as '3'.
  final Map<String, List<dynamic>> _written;

  /// Returns the selected values for a filter by [id].
  ///
  /// Returns `null` if the filter has no selected values in this snapshot.
  List<dynamic>? operator [](String id) => _values[id];

  /// All filter IDs that have selected values in this snapshot.
  Iterable<String> get filterIds => _values.keys;

  /// Whether this snapshot contains no filter values.
  bool get isEmpty => _values.isEmpty;

  /// Whether this snapshot contains at least one filter value.
  bool get isNotEmpty => _values.isNotEmpty;

  /// This snapshot with the filters that changed between [from] and [to].
  @internal
  FilterSnapshot withChanges(FilterSnapshot from, FilterSnapshot to) {
    final changed = {
      for (final id in from._values.keys.followedBy(to._values.keys))
        if (!_sameValues(from[id], to[id])) id,
    };
    if (changed.isEmpty) return this;
    return FilterSnapshot._(
      Map.unmodifiable({
        for (final MapEntry(:key, :value) in _values.entries)
          if (!changed.contains(key)) key: value,
        for (final id in changed) id: ?to[id],
      }),
      {
        for (final MapEntry(:key, :value) in _written.entries)
          if (!changed.contains(key)) key: value,
        for (final id in changed) id: ?to._written[id],
      },
    );
  }

  static bool _sameValues(List<dynamic>? a, List<dynamic>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Converts this snapshot to a JSON-serializable map.
  ///
  /// The resulting map can be encoded with `jsonEncode` and stored or
  /// transmitted.
  ///
  /// Filter values must be JSON-serializable (strings, numbers, booleans, or
  /// objects with `toJson` methods).
  Map<String, dynamic> toJson() {
    return {
      for (final entry in _values.entries)
        entry.key: entry.value.map(_valueToJson).toList(),
    };
  }

  /// Converts this snapshot to a URL query string.
  ///
  /// Format: `filter.{id}={value1},{value2}&filter.{id2}={value}`
  ///
  /// Values are URL-encoded, with a backslash before a comma or backslash in
  /// them; `null` is written as `\0`. Empty filters are omitted.
  String toQueryString() {
    if (_values.isEmpty) return '';

    final parts = <String>[];
    for (final entry in _values.entries) {
      if (entry.value.isEmpty) continue;
      final encodedValues = writeQueryList(
        (_written[entry.key] ?? entry.value).map(
          (value) => value == null ? null : _valueToString(value),
        ),
      );
      parts.add('filter.${Uri.encodeComponent(entry.key)}=$encodedValues');
    }
    return parts.join('&');
  }

  // Converts a value to its JSON representation.
  static dynamic _valueToJson(dynamic value) {
    // JSON has no NaN and no infinity.
    if (value is double && !value.isFinite) return '$value';
    if (value == null ||
        value is String ||
        value is num ||
        value is bool ||
        value is List ||
        value is Map) {
      return value;
    }
    if (value is DateTime) return value.toIso8601String();
    if (value is Enum) return value.toString();
    // Try to call toJson if available.
    try {
      // Uses dynamic call because the value type is unknown at compile time
      // and may or may not have a toJson method.
      // ignore: avoid_dynamic_calls
      return value.toJson();
      // Catches NoSuchMethodError to fall back to toString() for types
      // without toJson().
      // ignore: avoid_catching_errors
    } on NoSuchMethodError {
      return value.toString();
    }
  }

  // Converts a value to a string for URL encoding.
  static String _valueToString(dynamic value) {
    if (value is String) return value;
    if (value is num || value is bool) return value.toString();
    if (value is DateTime) return value.toIso8601String();
    if (value is Enum) return value.toString();
    // Try to call toJson if available for complex objects.
    try {
      // Uses dynamic call because the value type is unknown at compile time
      // and may or may not have a toJson method.
      // ignore: avoid_dynamic_calls
      return value.toJson().toString();
      // Catches NoSuchMethodError to fall back to toString() for types
      // without toJson().
      // ignore: avoid_catching_errors
    } on NoSuchMethodError {
      return value.toString();
    }
  }

  // Parses a string value from URL query string.
  //
  // An int, a double or a bool when [value] is how [toQueryString] writes
  // one, else [value] itself: text such as '007', '1.50' or 'True' comes
  // back as written (a text filter restores it; a filter of numbers or
  // booleans still reads it, see `Filter`'s restore).
  static dynamic _parseValue(String value) {
    final parsed = _parseLenient(value);
    if (parsed is String || parsed.toString() == value) return parsed;
    if (parsed is double &&
        value.endsWith('.0') &&
        parsed.isFinite &&
        parsed == parsed.truncateToDouble() &&
        '${parsed.toInt()}.0' == value) {
      return parsed;
    }
    return value;
  }

  // [value] as an int, a double or a bool when it reads as one, else
  // [value] itself.
  static dynamic _parseLenient(String value) {
    if (value.isEmpty) return value;

    // Try int
    final intValue = int.tryParse(value);
    if (intValue != null) return intValue;

    // Try double
    final doubleValue = double.tryParse(value);
    if (doubleValue != null) return doubleValue;

    // Try bool
    if (value.toLowerCase() == 'true') return true;
    if (value.toLowerCase() == 'false') return false;

    // Return as string
    return value;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! FilterSnapshot) return false;
    if (_values.length != other._values.length) return false;
    return _values.keys.every((id) => _sameValues(this[id], other[id]));
  }

  // Unordered over the filters: == does not depend on their order.
  @override
  int get hashCode => Object.hashAllUnordered(
    _values.entries.map((e) => Object.hash(e.key, Object.hashAll(e.value))),
  );

  @override
  String toString() => 'FilterSnapshot($_values)';
}

// =============================================================================
// Filter Criteria (Serializable)
// =============================================================================

/// {@template mz_collection.filter_criteria}
/// A serializable filter criterion for page requests.
///
/// Represents a filter's ID and selected values without coupling to the
/// `Filter` class. This enables easy serialization to query parameters,
/// JSON, or any other format.
///
/// ## Query Parameter Format
///
/// Converting to query parameters:
///
/// ```dart
/// final criteria =
///     FilterCriteria(id: 'status', values: {'active', 'pending'});
/// final params = criteria.toQueryParams();
/// // Result: {'filter[status]': 'active,pending'}
/// ```
/// {@endtemplate}
@immutable
class FilterCriteria {
  /// Creates a filter criterion.
  const FilterCriteria({required this.id, required this.values});

  /// Creates a filter criterion from a single value.
  factory FilterCriteria.single(String id, Object? value) =>
      FilterCriteria(id: id, values: {value});

  /// Creates a criterion from a JSON map.
  factory FilterCriteria.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {'id': final String id, 'values': final List<dynamic> values} =>
        FilterCriteria(id: id, values: values.toSet()),
      _ => throw FormatException('Invalid FilterCriteria JSON: $json'),
    };
  }

  static final _queryParamKeyPattern = RegExp(r'^filter\[(.+)\]$');

  /// Creates a filter criterion from query parameters.
  ///
  /// Parses the `filter[id]` format used by [toQueryParams], decoding
  /// percent-escaped commas, percent signs, leading/trailing whitespace, and
  /// `null` sentinels.
  static List<FilterCriteria> fromQueryParams(Map<String, String> params) {
    final criteria = <FilterCriteria>[];
    for (final entry in params.entries) {
      final match = _queryParamKeyPattern.firstMatch(entry.key);
      if (match != null) {
        final id = match.group(1)!;
        final values = entry.value.split(',').map(_decodeParamValue).toSet();
        criteria.add(FilterCriteria(id: id, values: values));
      }
    }
    return criteria;
  }

  static const _nullSentinel = '%null';

  static String _encodeParamValue(Object? value) {
    if (value == null) return _nullSentinel;
    final text = value.toString();
    if (text.isEmpty) return '';
    final out = StringBuffer();
    var start = 0;
    while (start < text.length && _isWhitespace(text.codeUnitAt(start))) {
      out.write(Uri.encodeComponent(text[start]));
      start++;
    }
    var end = text.length;
    while (end > start && _isWhitespace(text.codeUnitAt(end - 1))) {
      end--;
    }
    for (var i = start; i < end; i++) {
      final ch = text[i];
      if (ch == '%') {
        out.write('%25');
      } else if (ch == ',') {
        out.write('%2C');
      } else {
        out.write(ch);
      }
    }
    for (var i = end; i < text.length; i++) {
      out.write(Uri.encodeComponent(text[i]));
    }
    return out.toString();
  }

  static final _escapes = RegExp('(?:%[0-9A-Fa-f]{2})+');

  // Decodes the escapes alone: _encodeParamValue leaves other text, such as
  // 'é', as it is. Escapes that are not UTF-8 stay as written.
  static Object? _decodeParamValue(String raw) {
    if (raw == _nullSentinel) return null;
    return raw.replaceAllMapped(_escapes, (match) {
      final escapes = match[0]!;
      try {
        return Uri.decodeComponent(escapes);
      } on FormatException {
        return escapes;
      }
    });
  }

  static bool _isWhitespace(int codeUnit) =>
      codeUnit == 0x20 ||
      codeUnit == 0x09 ||
      codeUnit == 0x0A ||
      codeUnit == 0x0D;

  /// The filter identifier.
  final String id;

  /// The selected values for this filter.
  final Set<Object?> values;

  /// Whether this criterion has any values.
  bool get isNotEmpty => values.isNotEmpty;

  /// Whether this criterion has no values.
  bool get isEmpty => values.isEmpty;

  /// Converts this criterion to query parameters.
  ///
  /// Format: `filter[id]=value1,value2,...`
  ///
  /// Commas, percent signs, and leading/trailing whitespace are
  /// percent-encoded so [fromQueryParams] round-trips them losslessly; `null`
  /// is encoded distinctly from `''` and `'null'`.
  Map<String, String> toQueryParams() {
    if (values.isEmpty) return {};
    return {'filter[$id]': values.map(_encodeParamValue).join(',')};
  }

  /// Converts this criterion to a JSON-compatible map.
  Map<String, dynamic> toJson() => {
    'id': id,
    'values': values.map((v) => v?.toString()).toList(),
  };

  @override
  String toString() => 'FilterCriteria($id: $values)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FilterCriteria &&
          id == other.id &&
          values.length == other.values.length &&
          values.containsAll(other.values);

  // Unordered: == compares the values as a set.
  @override
  int get hashCode => Object.hash(id, Object.hashAllUnordered(values));
}

// What a filter asks the app. A holder, because a [Filter] is equal by its id
// and so has only final fields.
class _FilterClosures<T, V> {
  _FilterClosures(this.test, this.valueFromJson, this.onChanged);

  FilterPredicate<T, V> test;
  V? Function(Object? saved)? valueFromJson;
  ValueListener<Filter<T, V>>? onChanged;
}

// Mutable slot holding Filter's cached value list.
final class _ValueList<V> {
  List<V>? list;
}
