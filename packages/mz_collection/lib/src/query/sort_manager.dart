// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

// SortOption and SortValue use == and hashCode for identity in collections.
// ignore_for_file: avoid_equals_and_hash_code_on_mutable_classes

/// {@template mz_collection.sort_manager_library}
/// A pure Dart sorting system with multi-level sorting and composition.
///
/// ## Why SortManager?
///
/// Traditional sorting approaches fall short when applications need:
///
/// - **Multi-level sorting** - Sort by name, then by date, then by id
///   (priority chain)
/// - **Dynamic sort direction** - Toggle between ascending, descending,
///   and no sorting with tri-state support
/// - **Sort composition** - Combine sorts using ThenBy chains
/// - **Framework independence** - Sort logic that works in Flutter, CLI
///   tools, servers, or any Dart environment
///
/// SortManager combines what typically requires separate sorting and
/// state management packages into a unified solution.
///
/// ## Key Features
///
/// ```text
/// ┌───────────────────────────┬──────────────────────────────────────┐
/// │          Feature          │            Description               │
/// ├───────────────────────────┼──────────────────────────────────────┤
/// │ Multi-level sorting       │ Priority chain of sort options       │
/// │ SortOrder (asc/desc/none) │ Tri-state direction control          │
/// │ Sort composition          │ SortThenBy for chained sorting       │
/// │ Pure Dart ChangeListenable      │ No Flutter dependency required       │
/// │ Type-safe comparators     │ SortOption<T, SortBy> per sort       │
/// │ API sort strings          │ 'name:asc,date:desc' for backends    │
/// └───────────────────────────┴──────────────────────────────────────┘
/// ```
///
/// ## System Architecture
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────────┐
/// │                        SortManager<T>                             │
/// │                                                                   │
/// │  ┌─────────────────────────────────────────────────────────────┐  │
/// │  │                     Sort Registry                           │  │
/// │  │                                                             │  │
/// │  │  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐       │  │
/// │  │  │ SortOption   │  │ SortOption   │  │ SortOption   │       │  │
/// │  │  │  id: name    │  │ id: date     │  │ id: priority │       │  │
/// │  │  └──────────────┘  └──────────────┘  └──────────────┘       │  │
/// │  └─────────────────────────────────────────────────────────────┘  │
/// │                                                                   │
/// │  ┌─────────────────────────────────────────────────────────────┐  │
/// │  │                   Active Sort Chain                         │  │
/// │  │                                                             │  │
/// │  │  [0] name:asc  →  [1] date:desc  →  [2] priority:asc        │  │
/// │  │  (primary)        (secondary)        (tertiary)             │  │
/// │  └─────────────────────────────────────────────────────────────┘  │
/// │                              │                                    │
/// │                              ▼                                    │
/// │                   ┌─────────────────────┐                         │
/// │                   │  compare(T a, T b)  │ ← Applies full chain    │
/// │                   │  sortString getter  │   in priority order     │
/// │                   └─────────────────────┘                         │
/// └───────────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Sort Evaluation Flow
///
/// ```text
///                    Items to compare (a, b)
///                              │
///                              ▼
///           ┌──────────────────────────────────────────┐
///           │        SortManager.compare(a, b)         │
///           │                                          │
///           │  _activeSorts.isEmpty? ──yes──► return 0 │
///           │         │                                │
///           │        no                                │
///           │         ▼                                │
///           │  ┌───────────────────────────────┐       │
///           │  │   For each sort in chain:     │       │
///           │  │                               │       │
///           │  │   result = sort.compare(a, b) │       │
///           │  │   if (result != 0) return it  │       │
///           │  │   else continue to next       │       │
///           │  └───────────────────────────────┘       │
///           └──────────────────────────────────────────┘
///                              │
///                              ▼
///                        -1 / 0 / 1
/// ```
///
/// ## Quick Start
///
/// {@tool snippet}
/// Basic sorting with single option:
///
/// ```dart
/// // Define sort options
/// final nameSort = SortOption<User, String>(
///   id: 'name',
///   label: 'Name',
///   sortIdentifier: (user) => user.name,
/// );
///
/// // Create manager with options
/// final sortManager = SortManager<User>(
///   options: [nameSort, dateSort, prioritySort],
/// );
///
/// // Set active sort
/// sortManager.setCurrent(nameSort);
///
/// // Sort a list
/// users.sort(sortManager.compare);
/// ```
/// {@end-tool}
///
/// {@tool snippet}
/// Multi-level sorting (sort by name, then by date):
///
/// ```dart
/// final sortManager = SortManager<User>(
///   options: [nameSort, dateSort, prioritySort],
/// );
///
/// // Set primary sort
/// sortManager.setCurrent(nameSort);
///
/// // Add secondary sort
/// sortManager.add(dateSort, order: SortOrder.descending);
///
/// // Sort string for API: 'name:asc,date:desc'
/// final apiParam = sortManager.sortString;
///
/// // Compare function applies full chain
/// users.sort(sortManager.compare);
/// ```
/// {@end-tool}
///
/// {@tool snippet}
/// Toggle sort direction:
///
/// ```dart
/// // Tri-state toggle: ascending → descending → none → ascending
/// sortManager.toggleOrder();
///
/// // Two-state toggle: ascending ↔ descending
/// sortManager.toggleOrder(triState: false);
///
/// // Set specific order
/// sortManager.setOrder(SortOrder.descending);
/// ```
/// {@end-tool}
///
/// See also:
///
/// * [SortOption] - Individual sort option with type-safe value extraction.
/// * [SortOrder] - Ascending, descending, or none.
/// * [SortManager] - Coordinates multiple sorts with priority chain.
/// * [ChangeListenable] - Pure Dart change notification mixin.
/// {@endtemplate}
library;

import 'dart:typed_data';
import 'package:meta/meta.dart';

import '../core/core.dart';
import '../core/query_string.dart';

export '../core/core.dart'
    show ChangeListenable, ChangeListener, TransformSource;

/// {@template mz_collection.sort_identifier}
/// A function type that extracts a comparable value from an item.
///
/// The identifier receives the [item] being sorted and returns the value
/// to compare against other items.
///
/// {@tool snippet}
/// Common identifier patterns:
///
/// ```dart
/// // Direct property
/// SortIdentifier<User, String> nameSort = (user) => user.name;
///
/// // Nested property
/// SortIdentifier<Ticket, String?> assigneeSort =
///     (ticket) => ticket.assignee?.name;
///
/// // Computed value
/// SortIdentifier<Order, double> totalSort =
///     (order) => order.items.fold(0.0, (sum, i) => sum + i.price);
/// ```
/// {@end-tool}
/// {@endtemplate}
typedef SortIdentifier<T, SortBy> = SortBy Function(T item);

/// {@template mz_collection.comparables_getter}
/// A function type for retrieving a list of comparable values from an item.
///
/// Used by [ComparableSortOption] for multi-field sorting.
/// {@endtemplate}
typedef ComparablesGetter<T> = List<Comparable<Object>?> Function(T item);

/// {@template mz_collection.sort_comparator}
/// A function type that compares two items for sorting.
///
/// Returns a negative number if [a] should come before [b],
/// a positive number if [a] should come after [b],
/// or zero if they are equal.
/// {@endtemplate}
typedef SortComparator<T> = int Function(T a, T b);

/// {@template mz_collection.sort_order}
/// The direction in which items should be sorted.
///
/// ```text
/// ┌─────────────────────────────────────────────────────────────────┐
/// │                     SortOrder Values                            │
/// │                                                                 │
/// │  ascending   →  A to Z, 0 to 9, oldest to newest                │
/// │  descending  →  Z to A, 9 to 0, newest to oldest                │
/// │  none        →  No sorting applied (original order)             │
/// │                                                                 │
/// │  Tri-state toggle cycle:                                        │
/// │  ascending  ──►  descending  ──►  none  ──►  ascending          │
/// │                                                                 │
/// │  Two-state toggle cycle:                                        │
/// │  ascending  ◄──►  descending                                    │
/// └─────────────────────────────────────────────────────────────────┘
/// ```
/// {@endtemplate}
enum SortOrder {
  /// {@template mz_collection.sort_order_ascending}
  /// Ascending order (A to Z, 0 to 9, oldest to newest).
  /// {@endtemplate}
  ascending('asc'),

  /// {@template mz_collection.sort_order_descending}
  /// Descending order (Z to A, 9 to 0, newest to oldest).
  /// {@endtemplate}
  descending('desc'),

  /// {@template mz_collection.sort_order_none}
  /// No sorting applied, items maintain original order.
  /// {@endtemplate}
  none('');

  /// Creates a [SortOrder] with the given API [code].
  const SortOrder(this.code);

  /// The API code for this sort order ('asc', 'desc', or '').
  final String code;

  /// Whether this is ascending order.
  bool get isAscending => this == ascending;

  /// Whether this is descending order.
  bool get isDescending => this == descending;

  /// Whether sorting is disabled.
  bool get isNone => this == none;

  /// {@template mz_collection.sort_order_toggle}
  /// Returns the next sort order in the toggle cycle.
  ///
  /// If [triState] is true (default), cycles through all three states:
  /// ascending → descending → none → ascending
  ///
  /// If [triState] is false, toggles between ascending and descending only.
  /// {@endtemplate}
  SortOrder toggle({bool triState = true}) {
    if (!triState) {
      return this == ascending ? descending : ascending;
    }
    return switch (this) {
      ascending => descending,
      descending => none,
      none => ascending,
    };
  }
}

/// {@template mz_collection.sort_value}
/// A selectable sort value for [CustomSortOption].
///
/// Used when a sort option can sort by different fields that the user
/// can choose between at runtime.
///
/// {@tool snippet}
/// Creating sort values:
///
/// ```dart
/// final values = [
///   SortValue<Task>(id: 'created', label: 'Created', value: (t) => t.created),
///   SortValue<Task>(id: 'updated', label: 'Updated', value: (t) => t.updated),
/// ];
/// ```
/// {@end-tool}
/// {@endtemplate}
@immutable
class SortValue<T> {
  /// Creates a sort value.
  const SortValue({
    required this.id,
    required this.value,
    this.label,
  });

  /// Unique identifier for this sort value.
  final String id;

  /// Optional display label.
  final String? label;

  /// Function to extract the comparable value from an item.
  final Comparable<dynamic>? Function(T item) value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is SortValue<T> && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'SortValue(id: $id)';
}

/// {@template mz_collection.sort_option}
/// A sort option that defines how to extract and compare values.
///
/// A [SortOption] represents a single sorting criterion (like "name" or
/// "date") with a type-safe value extractor. Sort options can be mutable
/// (tracking their own sort order) or used with [SortManager] for
/// centralized state management.
///
/// ## Architecture
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────┐
/// │                   SortOption<User, String>                    │
/// │                                                               │
/// │  id: 'name'           label: 'Name'                           │
/// │  sortOrder: ascending (mutable)                               │
/// │                                                               │
/// │  sortBy: (user) => user.name                                  │
/// │                                                               │
/// │  ┌─────────────────────────────────────────────────────────┐  │
/// │  │             compare(a, b)                               │  │
/// │  │                                                         │  │
/// │  │  1. Extract: valueA = sortBy(a), valueB = sortBy(b)     │  │
/// │  │  2. Handle nulls: null < non-null                       │  │
/// │  │  3. Compare: valueA.compareTo(valueB)                   │  │
/// │  │  4. Apply order: negate if descending                   │  │
/// │  └─────────────────────────────────────────────────────────┘  │
/// └───────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Factory Constructors
///
/// ```text
/// ┌────────────────────┬────────────────────────────────────────────┐
/// │     Constructor    │              Use Case                      │
/// ├────────────────────┼────────────────────────────────────────────┤
/// │ SortOption()       │ Single value extraction (most common)      │
/// │ .withComparable()  │ Multi-field comparison (name, then date)   │
/// │ .withComparator()  │ Custom comparator function                 │
/// │ .custom()          │ Multiple sort values to choose from        │
/// └────────────────────┴────────────────────────────────────────────┘
/// ```
///
/// ## Basic Usage
///
/// {@tool snippet}
/// Creating sort options:
///
/// ```dart
/// // Simple value extraction
/// final nameSort = SortOption<User, String>(
///   id: 'name',
///   label: 'Name',
///   sortIdentifier: (user) => user.name,
/// );
///
/// // Nullable values handled automatically
/// final assigneeSort = SortOption<Ticket, String?>(
///   id: 'assignee',
///   label: 'Assignee',
///   sortIdentifier: (ticket) => ticket.assignee?.name,
/// );
///
/// // Sort a list
/// users.sort(nameSort.compare);
/// ```
/// {@end-tool}
///
/// See also:
///
/// * [SortManager] - Manages multiple sort options.
/// * [SortOrder] - Direction of sorting.
/// {@endtemplate}
abstract class SortOption<T, SortBy> with ChangeListenable {
  /// Creates a sort option with a value extractor.
  ///
  /// The [id] is used for API sort strings and identifying the option.
  /// The [sortIdentifier] function extracts the comparable value from items.
  factory SortOption({
    required String id,
    required SortIdentifier<T, SortBy?> sortIdentifier,
    String? label,
    SortOrder? sortOrder,
    TransformSource source,
    bool enabled,
  }) = ValueSortOption<T, SortBy>;

  /// Creates a sort option using multiple comparable values.
  ///
  /// The [comparables] function returns a list of comparable values
  /// that are compared in order until a non-zero result is found.
  ///
  /// {@tool snippet}
  /// Multi-field sorting:
  ///
  /// ```dart
  /// final multiSort = SortOption<User, Never>.withComparable(
  ///   id: 'name_date',
  ///   label: 'Name, then Date',
  ///   comparables: (user) => [user.lastName, user.firstName, user.joinDate],
  /// );
  /// ```
  /// {@end-tool}
  factory SortOption.withComparable({
    required String id,
    required ComparablesGetter<T> comparables,
    String? label,
    SortOrder? sortOrder,
    TransformSource source,
    bool enabled,
  }) = ComparableSortOption<T>;

  /// Creates a sort option using a custom comparator.
  ///
  /// The [comparator] function directly compares two items.
  /// Optionally, a [secondaryComparator] can be provided for tie-breaking.
  ///
  /// {@tool snippet}
  /// Custom comparison logic:
  ///
  /// ```dart
  /// final customSort = SortOption<User, Never>.withComparator(
  ///   id: 'custom',
  ///   label: 'Custom Order',
  ///   comparator: (a, b) => a.priority.compareTo(b.priority),
  ///   secondaryComparator: (a, b) => a.name.compareTo(b.name),
  /// );
  /// ```
  /// {@end-tool}
  factory SortOption.withComparator({
    required String id,
    required SortComparator<T> comparator,
    String? label,
    SortOrder? sortOrder,
    TransformSource source,
    String secondaryId,
    SortOrder? secondarySortOrder,
    SortComparator<T>? secondaryComparator,
    bool enabled,
  }) = ComparatorSortOption<T>;

  /// Creates a sort option with multiple selectable sort values.
  ///
  /// Use this when the user can choose between different sort fields
  /// for the same option (e.g., a dropdown with "Sort by: Name / Date").
  ///
  /// {@tool snippet}
  /// Selectable sort values:
  ///
  /// ```dart
  /// final flexibleSort = SortOption<Ticket, Never>.custom(
  ///   id: 'flexible',
  ///   values: [
  ///     SortValue(id: 'created', label: 'Created', value: (t) => t.created),
  ///     SortValue(id: 'updated', label: 'Updated', value: (t) => t.updated),
  ///     SortValue(id: 'due', label: 'Due Date', value: (t) => t.dueDate),
  ///   ],
  /// );
  /// ```
  /// {@end-tool}
  factory SortOption.custom({
    required String id,
    required List<SortValue<T>> values,
    String? label,
    int initialIndex,
    SortOrder? sortOrder,
    TransformSource source,
    bool enabled,
  }) = CustomSortOption<T>;

  SortOption._({
    required this.id,
    this.label,
    this.enabled = true,
    this.source = TransformSource.local,
    this.nullsLast = false,
    this.caseSensitive = false,
    SortOrder? sortOrder,
  }) : _sortOrder = sortOrder ?? SortOrder.ascending;

  /// Whether null values sort after non-null ones when ascending (and so
  /// before them when descending). By default nulls are the smallest
  /// values: first when ascending.
  final bool nullsLast;

  /// Whether strings compare with their letter case ('B' before 'a'). By
  /// default they compare ignoring case.
  final bool caseSensitive;

  /// {@template mz_collection.sort_option_none}
  /// A sentinel sort option representing no sorting.
  ///
  /// The [compare] method always returns 0 (equal).
  /// {@endtemplate}
  static final SortOption<Never, Never> none = _NoSort();

  /// Unique identifier for this sort option.
  ///
  /// Used in API sort strings and for option lookup.
  final String id;

  /// Optional display label for UI presentation.
  ///
  /// If null, the [id] can be used as a fallback.
  final String? label;

  /// Whether this sort option is enabled.
  final bool enabled;

  /// Determines where this sort's processing occurs.
  ///
  /// The controller uses this to decide whether to:
  /// - Apply the sort locally via [compare]
  /// - Send sort parameters to the remote data source
  /// - Do both
  ///
  /// See [TransformSource] for details on each mode.
  final TransformSource source;

  /// Whether this sort requires server processing.
  ///
  /// True for [TransformSource.remote] and [TransformSource.combined].
  bool get isRemote =>
      source == TransformSource.remote || source == TransformSource.combined;

  /// Whether this sort processes locally.
  ///
  /// True for [TransformSource.local] and [TransformSource.combined].
  bool get isLocal =>
      source == TransformSource.local || source == TransformSource.combined;

  SortOrder _sortOrder;

  /// The current sort order for this option.
  SortOrder get sortOrder => _sortOrder;
  set sortOrder(SortOrder value) {
    ensureActive();
    if (value == _sortOrder) return;
    _sortOrder = value;
    notifyChanged();
  }

  /// Whether the sorting is in ascending order.
  bool get ascending => _sortOrder.isAscending;

  /// Silently updates the sort order without notifying listeners.
  void silentUpdate(SortOrder? value) {
    ensureActive();
    if (value == null || value == _sortOrder) return;
    _sortOrder = value;
  }

  /// Toggles the sort order to the next state.
  ///
  /// See [SortOrder.toggle] for the toggle cycle.
  void toggle({bool triState = true}) {
    ensureActive();
    sortOrder = _sortOrder.toggle(triState: triState);
  }

  /// {@template mz_collection.sort_option_sort_string}
  /// Returns the sort string for API calls (e.g., 'name:asc').
  ///
  /// Returns empty string if sort order is [SortOrder.none] or id is empty.
  /// {@endtemplate}
  String get sortString {
    if (_sortOrder.isNone || id.trim().isEmpty) return '';
    return '$id:${_sortOrder.code}';
  }

  /// {@template mz_collection.sort_option_compare}
  /// Compares two items using this sort option.
  ///
  /// Returns:
  /// - Negative number if [a] should come before [b]
  /// - Positive number if [a] should come after [b]
  /// - Zero if [a] and [b] are equal
  ///
  /// If sort order is [SortOrder.none], always returns 0.
  /// {@endtemplate}
  int compare(T? a, T? b);

  /// The value [compare] orders [item] by, for the sorts that read each
  /// item's value once ([sortPositions]); null for an option that compares
  /// items itself ([ComparatorSortOption]).
  @internal
  Object? sortKeyOf(T item) => null;

  /// Creates a copy of this option with optional overrides.
  SortOption<T, SortBy> copyWith({
    String? id,
    String? label,
    SortOrder? sortOrder,
    TransformSource? source,
    bool? enabled,
  });

  // Equality based on id and sort order for use in collections.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SortOption<T, SortBy> &&
          id == other.id &&
          _sortOrder == other._sortOrder;

  @override
  int get hashCode => Object.hash(id, _sortOrder);
}

/// {@template mz_collection.value_sort_option}
/// A sort option that extracts a single comparable value from each item.
///
/// This is the most common sort option type, using a [sortIdentifier]
/// function to extract the value to compare.
///
/// ## Architecture
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────┐
/// │                 ValueSortOption<User, String>                 │
/// │                                                               │
/// │  id: 'name'           sortOrder: ascending                    │
/// │                                                               │
/// │  sortIdentifier: (user) => user.name                          │
/// │                                                               │
/// │  ┌─────────────────────────────────────────────────────────┐  │
/// │  │             compare(a, b)                               │  │
/// │  │                                                         │  │
/// │  │  1. Extract: valueA = sortIdentifier(a)                 │  │
/// │  │  2. Extract: valueB = sortIdentifier(b)                 │  │
/// │  │  3. Compare: valueA.compareTo(valueB)                   │  │
/// │  │  4. Apply order: negate if descending                   │  │
/// │  └─────────────────────────────────────────────────────────┘  │
/// └───────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Basic Usage
///
/// {@tool snippet}
/// Creating a value-based sort:
///
/// ```dart
/// final nameSort = ValueSortOption<User, String>(
///   id: 'name',
///   sortIdentifier: (user) => user.name,
/// );
///
/// // Sort a list
/// users.sort(nameSort.compare);
///
/// // Toggle direction
/// nameSort.toggle();
/// ```
/// {@end-tool}
///
/// See also:
///
/// * [SortOption] - Base class and factory constructors.
/// * [ComparableSortOption] - For multi-field sorting within one option.
/// {@endtemplate}
class ValueSortOption<T, SortBy> extends SortOption<T, SortBy> {
  /// Creates a value-based sort option.
  ValueSortOption({
    required super.id,
    required this.sortIdentifier,
    super.label,
    super.sortOrder,
    super.source,
    super.enabled,
    super.nullsLast,
    super.caseSensitive,
  }) : super._();

  /// The function that extracts the sort value from an item.
  final SortIdentifier<T, SortBy?> sortIdentifier;

  @override
  @internal
  Object? sortKeyOf(T item) => sortIdentifier(item);

  @override
  @pragma('vm:prefer-inline')
  int compare(T? a, T? b) {
    if (_sortOrder.isNone) return 0;
    final valueA = a != null
        ? sortIdentifier(a)
        : (null is T ? sortIdentifier(null as T) : null);
    final valueB = b != null
        ? sortIdentifier(b)
        : (null is T ? sortIdentifier(null as T) : null);
    final result = compareSortValues(
      valueA,
      valueB,
      nullsLast: nullsLast,
      caseSensitive: caseSensitive,
    );
    return ascending ? result : -result;
  }

  @override
  SortOption<T, SortBy> copyWith({
    String? id,
    String? label,
    SortOrder? sortOrder,
    TransformSource? source,
    bool? enabled,
    SortIdentifier<T, SortBy?>? sortIdentifier,
  }) {
    return ValueSortOption<T, SortBy>(
      id: id ?? this.id,
      label: label ?? this.label,
      sortOrder: sortOrder ?? this.sortOrder,
      source: source ?? this.source,
      nullsLast: nullsLast,
      caseSensitive: caseSensitive,
      enabled: enabled ?? this.enabled,
      sortIdentifier: sortIdentifier ?? this.sortIdentifier,
    );
  }

  @override
  String toString() => 'ValueSortOption(id: $id, sortOrder: $_sortOrder)';
}

/// {@template mz_collection.comparable_sort_option}
/// A sort option that compares multiple values in sequence.
///
/// The [comparables] function returns a list of comparable values that are
/// compared in order until a non-zero result is found. This enables
/// multi-field sorting within a single option (e.g., sort by last name,
/// then first name, then date).
///
/// ## Architecture
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────┐
/// │              ComparableSortOption<User>                       │
/// │                                                               │
/// │  id: 'full_name'      sortOrder: ascending                    │
/// │                                                               │
/// │  comparables: (user) => [user.lastName, user.firstName]       │
/// │                                                               │
/// │  ┌─────────────────────────────────────────────────────────┐  │
/// │  │             compare(a, b)                               │  │
/// │  │                                                         │  │
/// │  │  1. Extract: listA = comparables(a)                     │  │
/// │  │  2. Extract: listB = comparables(b)                     │  │
/// │  │  3. Compare each pair until result != 0                 │  │
/// │  │  4. Apply order: negate if descending                   │  │
/// │  └─────────────────────────────────────────────────────────┘  │
/// └───────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Basic Usage
///
/// {@tool snippet}
/// Creating a multi-field sort:
///
/// ```dart
/// final nameSort = ComparableSortOption<User>(
///   id: 'full_name',
///   comparables: (user) => [user.lastName, user.firstName, user.joinDate],
/// );
///
/// // Users sorted by lastName, then firstName, then joinDate
/// users.sort(nameSort.compare);
/// ```
/// {@end-tool}
///
/// See also:
///
/// * [ValueSortOption] - For single-value sorting.
/// * [ComparatorSortOption] - For custom comparison logic.
/// {@endtemplate}
class ComparableSortOption<T> extends SortOption<T, Never> {
  /// Creates a comparable-based sort option.
  ComparableSortOption({
    required super.id,
    required this.comparables,
    super.label,
    super.sortOrder,
    super.source,
    super.enabled,
    super.nullsLast,
    super.caseSensitive,
  }) : super._();

  /// The function that extracts multiple comparable values from an item.
  final ComparablesGetter<T> comparables;

  @override
  @internal
  Object? sortKeyOf(T item) => comparables(item);

  @override
  int compare(T? a, T? b) {
    if (_sortOrder.isNone) return 0;
    final listA = a != null
        ? comparables(a)
        : (null is T ? comparables(null as T) : const <Comparable<Object>?>[]);
    final listB = b != null
        ? comparables(b)
        : (null is T ? comparables(null as T) : const <Comparable<Object>?>[]);
    final result = compareSortValueLists(
      listA,
      listB,
      nullsLast: nullsLast,
      caseSensitive: caseSensitive,
    );
    return ascending ? result : -result;
  }

  @override
  SortOption<T, Never> copyWith({
    String? id,
    String? label,
    SortOrder? sortOrder,
    TransformSource? source,
    bool? enabled,
    ComparablesGetter<T>? comparables,
  }) {
    return ComparableSortOption<T>(
      id: id ?? this.id,
      label: label ?? this.label,
      sortOrder: sortOrder ?? this.sortOrder,
      source: source ?? this.source,
      nullsLast: nullsLast,
      caseSensitive: caseSensitive,
      enabled: enabled ?? this.enabled,
      comparables: comparables ?? this.comparables,
    );
  }

  @override
  String toString() => 'ComparableSortOption(id: $id, sortOrder: $_sortOrder)';
}

/// {@template mz_collection.comparator_sort_option}
/// A sort option that uses a custom comparator function.
///
/// Use this when you need full control over the comparison logic,
/// or when comparing values that aren't directly [Comparable].
/// Optionally supports a secondary comparator for tie-breaking.
///
/// ## Architecture
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────┐
/// │              ComparatorSortOption<Task>                       │
/// │                                                               │
/// │  id: 'priority'       sortOrder: descending                   │
/// │  secondaryId: 'name'  secondarySortOrder: ascending           │
/// │                                                               │
/// │  comparator: (a, b) => a.priority.compareTo(b.priority)       │
/// │  secondaryComparator: (a, b) => a.name.compareTo(b.name)      │
/// │                                                               │
/// │  ┌─────────────────────────────────────────────────────────┐  │
/// │  │             compare(a, b)                               │  │
/// │  │                                                         │  │
/// │  │  1. result = comparator(a, b)                           │  │
/// │  │  2. Apply primary order                                 │  │
/// │  │  3. If result == 0 && hasSecondary:                     │  │
/// │  │     result = secondaryComparator(a, b)                  │  │
/// │  │     Apply secondary order                               │  │
/// │  └─────────────────────────────────────────────────────────┘  │
/// └───────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Basic Usage
///
/// {@tool snippet}
/// Creating a custom comparator sort:
///
/// ```dart
/// final prioritySort = ComparatorSortOption<Task>(
///   id: 'priority',
///   comparator: (a, b) => a.priority.index.compareTo(b.priority.index),
///   secondaryId: 'name',
///   secondaryComparator: (a, b) => a.name.compareTo(b.name),
/// );
///
/// // Tasks sorted by priority, then by name for same priority
/// tasks.sort(prioritySort.compare);
/// ```
/// {@end-tool}
///
/// See also:
///
/// * [ValueSortOption] - For simple value extraction.
/// * [ComparableSortOption] - For multi-field sorting with comparable values.
/// {@endtemplate}
class ComparatorSortOption<T> extends SortOption<T, Never> {
  /// Creates a comparator-based sort option.
  ComparatorSortOption({
    required super.id,
    required this.comparator,
    super.label,
    super.sortOrder,
    super.source,
    super.enabled,
    this.secondaryId = '',
    this.secondaryComparator,
    SortOrder? secondarySortOrder,
  }) : _secondarySortOrder = secondarySortOrder ?? SortOrder.ascending,
       super._();

  /// The primary comparator function.
  final SortComparator<T> comparator;

  /// The id for the secondary sort (used in sort string).
  final String secondaryId;

  /// Optional secondary comparator for tie-breaking.
  final SortComparator<T>? secondaryComparator;

  SortOrder _secondarySortOrder;

  /// The sort order for the secondary comparator.
  SortOrder get secondarySortOrder => _secondarySortOrder;
  set secondarySortOrder(SortOrder value) {
    ensureActive();
    if (value == _secondarySortOrder) return;
    _secondarySortOrder = value;
    notifyChanged();
  }

  /// Whether the secondary sort is ascending.
  bool get secondaryAscending => _secondarySortOrder.isAscending;

  /// Whether a secondary comparator is available.
  bool get hasSecondary => secondaryComparator != null;

  @override
  int compare(T? a, T? b) {
    if (_sortOrder.isNone) return 0;
    if (a != null && b != null) return _compareItems(a, b);
    // A null item is a missing one unless the item type allows null.
    if (null is! T) return 0;
    return _compareItems(a as T, b as T);
  }

  int _compareItems(T a, T b) => compareWithComparators(
    a,
    b,
    comparator,
    ascending: ascending,
    secondary: hasSecondary && !_secondarySortOrder.isNone
        ? secondaryComparator
        : null,
    secondaryAscending: secondaryAscending,
  );

  @override
  String get sortString {
    final buffer = StringBuffer();
    if (!_sortOrder.isNone && id.trim().isNotEmpty) {
      buffer.write('$id:${_sortOrder.code}');
    }
    if (!_secondarySortOrder.isNone && secondaryId.trim().isNotEmpty) {
      if (buffer.isNotEmpty) buffer.write(',');
      buffer.write('$secondaryId:${_secondarySortOrder.code}');
    }
    return buffer.toString();
  }

  @override
  SortOption<T, Never> copyWith({
    String? id,
    String? label,
    SortOrder? sortOrder,
    TransformSource? source,
    bool? enabled,
    SortComparator<T>? comparator,
    String? secondaryId,
    SortOrder? secondarySortOrder,
    SortComparator<T>? secondaryComparator,
  }) {
    return ComparatorSortOption<T>(
      id: id ?? this.id,
      label: label ?? this.label,
      sortOrder: sortOrder ?? this.sortOrder,
      source: source ?? this.source,
      enabled: enabled ?? this.enabled,
      comparator: comparator ?? this.comparator,
      secondaryId: secondaryId ?? this.secondaryId,
      secondarySortOrder: secondarySortOrder ?? this.secondarySortOrder,
      secondaryComparator: secondaryComparator ?? this.secondaryComparator,
    );
  }

  @override
  String toString() => 'ComparatorSortOption(id: $id, sortOrder: $_sortOrder)';
}

/// {@template mz_collection.custom_sort_option}
/// A sort option with multiple selectable sort values.
///
/// Use this when the user can choose between different sort fields
/// at runtime (e.g., a dropdown with "Sort by: Name / Date / Priority").
///
/// ## Architecture
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────┐
/// │              CustomSortOption<Ticket>                         │
/// │                                                               │
/// │  id: 'flexible'       sortOrder: ascending                    │
/// │  currentIndex: 0                                              │
/// │                                                               │
/// │  values: [                                                    │
/// │    SortValue(id: 'created', value: (t) => t.createdAt),       │
/// │    SortValue(id: 'updated', value: (t) => t.updatedAt),       │
/// │    SortValue(id: 'due', value: (t) => t.dueDate),             │
/// │  ]                                                            │
/// │                                                               │
/// │  ┌─────────────────────────────────────────────────────────┐  │
/// │  │             compare(a, b)                               │  │
/// │  │                                                         │  │
/// │  │  1. Get current SortValue                               │  │
/// │  │  2. Extract: valueA = current.value(a)                  │  │
/// │  │  3. Extract: valueB = current.value(b)                  │  │
/// │  │  4. Compare and apply order                             │  │
/// │  └─────────────────────────────────────────────────────────┘  │
/// └───────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Basic Usage
///
/// {@tool snippet}
/// Creating a selectable sort:
///
/// ```dart
/// final dateSort = CustomSortOption<Ticket>(
///   id: 'date',
///   values: [
///     SortValue(id: 'created', label: 'Created', value: (t) => t.createdAt),
///     SortValue(id: 'updated', label: 'Updated', value: (t) => t.updatedAt),
///   ],
/// );
///
/// // Change which field to sort by
/// dateSort.current = dateSort.values[1]; // Sort by updated
///
/// // Or by index
/// dateSort.setCurrentIndex(0); // Sort by created
/// ```
/// {@end-tool}
///
/// See also:
///
/// * [SortValue] - Represents a single selectable sort field.
/// * [ValueSortOption] - For fixed single-value sorting.
/// {@endtemplate}
class CustomSortOption<T> extends SortOption<T, Never> {
  /// Creates a custom sort option with selectable values.
  CustomSortOption({
    required super.id,
    required List<SortValue<T>> values,
    super.label,
    super.sortOrder,
    super.source,
    super.enabled,
    super.nullsLast,
    super.caseSensitive,
    int initialIndex = 0,
  }) : _values = List.unmodifiable(values),
       _currentIndex = values.isEmpty
           ? -1
           : initialIndex.clamp(0, values.length - 1),
       super._();

  final List<SortValue<T>> _values;
  int _currentIndex;

  /// The list of available sort values.
  List<SortValue<T>> get values => _values;

  /// The currently selected sort value, or null if no values.
  SortValue<T>? get current =>
      _currentIndex >= 0 && _currentIndex < _values.length
      ? _values[_currentIndex]
      : null;

  /// Sets the current sort value.
  set current(SortValue<T>? value) {
    ensureActive();
    if (value == null) return;
    final index = _values.indexOf(value);
    if (index >= 0 && index != _currentIndex) {
      _currentIndex = index;
      notifyChanged();
    }
  }

  /// Sets the current sort value by index, clamped to the values; does
  /// nothing without values.
  void setCurrentIndex(int index) {
    ensureActive();
    if (_values.isEmpty) return;
    final clamped = index.clamp(0, _values.length - 1);
    if (clamped != _currentIndex) {
      _currentIndex = clamped;
      notifyChanged();
    }
  }

  @override
  String get sortString {
    if (_sortOrder.isNone || current == null) return '';
    return '${current!.id}:${_sortOrder.code}';
  }

  @override
  @internal
  Object? sortKeyOf(T item) => current?.value(item);

  @override
  int compare(T? a, T? b) {
    if (_sortOrder.isNone || current == null) return 0;
    final value = current!.value;
    final valueA = a != null ? value(a) : (null is T ? value(null as T) : null);
    final valueB = b != null ? value(b) : (null is T ? value(null as T) : null);
    final result = compareSortValues(
      valueA,
      valueB,
      nullsLast: nullsLast,
      caseSensitive: caseSensitive,
    );
    return ascending ? result : -result;
  }

  @override
  SortOption<T, Never> copyWith({
    String? id,
    String? label,
    SortOrder? sortOrder,
    TransformSource? source,
    bool? enabled,
    List<SortValue<T>>? values,
    int? initialIndex,
  }) {
    return CustomSortOption<T>(
      id: id ?? this.id,
      label: label ?? this.label,
      sortOrder: sortOrder ?? this.sortOrder,
      source: source ?? this.source,
      nullsLast: nullsLast,
      caseSensitive: caseSensitive,
      enabled: enabled ?? this.enabled,
      values: values ?? _values,
      initialIndex: initialIndex ?? _currentIndex,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CustomSortOption<T> &&
          id == other.id &&
          _sortOrder == other._sortOrder &&
          _currentIndex == other._currentIndex;

  @override
  int get hashCode => Object.hash(id, _sortOrder, _currentIndex);

  @override
  String toString() =>
      'CustomSortOption('
      'id: $id, sortOrder: $_sortOrder, current: ${current?.id})';
}

/// Sentinel sort option representing no sorting.
class _NoSort extends SortOption<Never, Never> {
  _NoSort() : super._(id: '', label: null, enabled: false);

  @override
  set sortOrder(SortOrder value) {
    ensureActive();
  }

  @override
  int compare(Object? a, Object? b) => 0;

  @override
  SortOption<Never, Never> copyWith({
    String? id,
    String? label,
    SortOrder? sortOrder,
    TransformSource? source,
    bool? enabled,
  }) => _NoSort();

  @override
  String toString() => 'SortOption.none';
}

/// {@template mz_collection.sort_manager}
/// Manages multiple sort options with multi-level sorting support.
///
/// A [SortManager] holds a collection of sort options and maintains an
/// active sort chain for multi-level sorting. Users can set a primary sort,
/// add secondary/tertiary sorts, and toggle sort directions.
///
/// ## Architecture
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────────┐
/// │                       SortManager<User>                           │
/// │                                                                   │
/// │  triState: true        onSortChanged: callback                   │
/// │                                                                   │
/// │  ┌─────────────────────────────────────────────────────────────┐  │
/// │  │              _options: Map<String, SortOption>              │  │
/// │  │                                                             │  │
/// │  │  'name' ──► SortOption(id: name, sortBy: (u) => u.name)    │  │
/// │  │  'date' ──► SortOption(id: date, sortBy: (u) => u.date)    │  │
/// │  │  'age'  ──► SortOption(id: age,  sortBy: (u) => u.age)     │  │
/// │  └─────────────────────────────────────────────────────────────┘  │
/// │                                                                   │
/// │  ┌─────────────────────────────────────────────────────────────┐  │
/// │  │           _activeSorts: List<SortOption>                    │  │
/// │  │                                                             │  │
/// │  │  [0] SortOption(name, ascending)   ← primary               │  │
/// │  │  [1] SortOption(date, descending)  ← secondary             │  │
/// │  └─────────────────────────────────────────────────────────────┘  │
/// │                              │                                    │
/// │                    compare(a, b)                                  │
/// │                              │                                    │
/// │                              ▼                                    │
/// │              Applies sorts in priority order                      │
/// └───────────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Sort Chain Lifecycle
///
/// ```text
///  add(opt, reset: true)      add(opt)              clearSorts()
///          │                      │                      │
///          ▼                      ▼                      ▼
///   ┌─────────────┐       ┌─────────────┐       ┌─────────────┐
///   │  Clear all  │       │  Append to  │       │  Clear all  │
///   │  Set as [0] │       │  chain      │       │  active     │
///   └──────┬──────┘       └──────┬──────┘       └──────┬──────┘
///          │                     │                     │
///          └─────────────────────┼─────────────────────┘
///                                ▼
///                        notifyChanged()
/// ```
///
/// ## Basic Usage
///
/// {@tool snippet}
/// Creating and using a sort manager:
///
/// ```dart
/// // Create sort options
/// final nameSort = SortOption<User, String>(
///   id: 'name',
///   sortIdentifier: (u) => u.name,
/// );
/// final ageSort = SortOption<User, int>(
///   id: 'age',
///   sortIdentifier: (u) => u.age,
/// );
///
/// // Create manager and add sorts
/// final manager = SortManager<User>();
/// manager.add(nameSort);  // Primary sort
///
/// // Sort a list
/// users.sort(manager.compare);
///
/// // Get sort string for API
/// final param = manager.sortString; // 'name:asc'
/// ```
/// {@end-tool}
///
/// ## Multi-Level Sorting
///
/// {@tool snippet}
/// Sort by multiple fields:
///
/// ```dart
/// // Build a sort chain
/// manager.add(nameSort);                              // Primary
/// manager.add(dateSort, order: SortOrder.descending); // Secondary
/// manager.add(idSort);                                // Tertiary
///
/// // Sort string: 'name:asc,date:desc,id:asc'
/// print(manager.sortString);
///
/// // Reset and start new chain
/// manager.add(prioritySort, reset: true);  // Clears chain, sets as primary
///
/// // Users sorted by name, then by date within same name
/// users.sort(manager.compare);
/// ```
/// {@end-tool}
///
/// ## Listening to Changes
///
/// {@tool snippet}
/// React to sort changes:
///
/// ```dart
/// manager.addChangeListener(() {
///   setState(() {
///     _sortedItems = items.toList()..sort(manager.compare);
///   });
/// });
///
/// // Or use callback
/// final withCallback = SortManager<User>(
///   options: [...],
///   onSortChanged: (option) => print('Sort changed: ${option?.sortString}'),
/// );
/// ```
/// {@end-tool}
///
/// See also:
///
/// * [SortOption] - Individual sort option definition.
/// * [SortOrder] - Ascending, descending, or none.
/// {@endtemplate}
class SortManager<T> with ChangeListenable {
  /// {@template mz_collection.sort_manager_constructor}
  /// Creates a new sort manager.
  ///
  /// Initial [options] can be provided and will be registered immediately.
  ///
  /// If [currentOptionIndex] is provided and valid, sets that option as the
  /// initial primary sort.
  ///
  /// If [triState] is true (default), sort order toggles through all
  /// three states. If false, toggles only between ascending/descending.
  ///
  /// The [onSortChanged] callback is invoked when the active sort changes.
  /// {@endtemplate}
  SortManager({
    Iterable<SortOption<T, dynamic>>? options,
    int currentOptionIndex = 0,
    this.triState = true,
    this.onSortChanged,
  }) {
    if (options == null) return;
    for (final (index, option) in options.indexed) {
      _options[option.id] = option;
      if (index == currentOptionIndex) {
        setCurrent(option, silent: true);
      }
    }
  }

  /// Whether sort order toggles through all three states.
  ///
  /// If true: ascending → descending → none → ascending
  /// If false: ascending ↔ descending
  final bool triState;

  /// Optional callback invoked when the active sort changes.
  final void Function(SortOption<T, dynamic>? option)? onSortChanged;

  final Map<String, SortOption<T, dynamic>> _options = {};
  final List<SortOption<T, dynamic>> _activeSorts = [];
  final Map<String, ChangeListener> _optionListeners = {};

  /// All registered options including those not in the active chain.
  ///
  /// Returns options in insertion order.
  Iterable<SortOption<T, dynamic>> get allOptions => _options.values;

  /// The number of registered options.
  int get length => _options.length;

  /// Returns the list of active sort options.
  ///
  /// The list is ordered by priority (index 0 is primary sort).
  List<SortOption<T, dynamic>> get activeSorts =>
      List.unmodifiable(_activeSorts);

  /// Returns active sorts that should be processed remotely.
  ///
  /// Includes sorts with [TransformSource.remote] or
  /// [TransformSource.combined]. Use this when building API requests.
  List<SortOption<T, dynamic>> get remoteSorts =>
      _activeSorts.where((s) => s.isRemote).toList();

  /// Returns active sorts that should be processed locally.
  ///
  /// Includes sorts with [TransformSource.local] or [TransformSource.combined].
  List<SortOption<T, dynamic>> get localSorts =>
      _activeSorts.where((s) => s.isLocal).toList();

  /// Returns the number of active sorts in the chain.
  int get activeSortCount => _activeSorts.length;

  /// Returns true if there are no active sorts.
  bool get isEmpty => _activeSorts.isEmpty;

  /// Returns true if there is at least one active sort.
  bool get isNotEmpty => _activeSorts.isNotEmpty;

  /// Returns the option with the given [id], or null if not found.
  SortOption<T, dynamic>? operator [](String id) => _options[id];

  /// Returns the option with the given [id], or null if not found.
  SortOption<T, dynamic>? getOptionById(String id) => _options[id];

  /// Returns the option with the given [id] cast to [SortOption<T, V>].
  SortOption<T, V>? getOption<V>(String id) =>
      _options[id] as SortOption<T, V>?;

  /// {@template mz_collection.sort_manager_current}
  /// The primary (first) active sort option.
  ///
  /// With no active sort (for example after [clearSorts]) this falls back to
  /// the first registered option, which is not in the chain; it is null only
  /// when no option is registered.
  /// {@endtemplate}
  SortOption<T, dynamic>? get current =>
      _activeSorts.isNotEmpty ? _activeSorts[0] : _options.values.firstOrNull;

  /// The sort order of [current], or [SortOrder.ascending] when no option is
  /// registered.
  SortOrder get currentOrder => current?.sortOrder ?? SortOrder.ascending;

  void _onOptionChanged(SortOption<T, dynamic> option) {
    onSortChanged?.call(option);
    notifyChanged();
  }

  void _addOptionListener(SortOption<T, dynamic> option) {
    void listener() => _onOptionChanged(option);
    _optionListeners[option.id] = listener;
    option.addChangeListener(listener);
  }

  void _removeOptionListener(SortOption<T, dynamic> option) {
    final listener = _optionListeners.remove(option.id);
    if (listener != null) {
      option.removeChangeListener(listener);
    }
  }

  /// {@template mz_collection.sort_manager_add}
  /// Adds a sort option to the active chain.
  ///
  /// This is the primary method for building sort chains:
  ///
  /// ```dart
  /// manager.add(nameSort);                    // Primary sort
  /// manager.add(ageSort);                     // Secondary sort
  /// manager.add(dateSort, order: SortOrder.descending);  // Tertiary
  ///
  /// // Reset and start new chain
  /// manager.add(prioritySort, reset: true);   // Clears, sets as primary
  /// ```
  ///
  /// ## Parameters
  ///
  /// - [reset]: If true, clears the existing chain before adding.
  ///   When the same option is added with `reset: true` and no [order]
  ///   specified, toggles the sort order instead (like clicking a column
  ///   header repeatedly).
  ///
  /// - [order]: Sets the sort order for this option. If not specified,
  ///   uses the option's current sort order.
  ///
  /// - [triState]: Overrides the manager's [triState] for toggle behavior.
  ///   Only applies when toggling (same option with `reset: true`).
  ///
  /// - [silent]: If true, suppresses change notifications.
  ///
  /// ## Behavior
  ///
  /// - If option is already in chain: updates its sort order (if specified)
  /// - If option is not in chain: appends to the chain
  /// - Always registers the option for lookup via `operator[]`
  ///
  /// Returns `true` if the option was added or updated.
  /// {@endtemplate}
  bool add(
    SortOption<T, dynamic> option, {
    bool reset = false,
    SortOrder? order,
    bool? triState,
    bool silent = false,
  }) {
    ensureActive();
    if (reset) {
      // Toggle behavior: same option with reset and no explicit order
      if (_activeSorts.isNotEmpty &&
          _activeSorts[0].id == option.id &&
          order == null) {
        final activeOpt = _activeSorts[0];
        if (silent) {
          // Use silentUpdate to avoid triggering option's listeners
          final newOrder = activeOpt.sortOrder.toggle(
            triState: triState ?? this.triState,
          );
          activeOpt.silentUpdate(newOrder);
        } else {
          // The option's listener reports the change.
          activeOpt.toggle(triState: triState ?? this.triState);
        }
        return true;
      }
      // Clear existing chain
      _clearActive();
    }

    // Check if already in chain
    final existingIndex = _activeSorts.indexWhere((o) => o.id == option.id);
    if (existingIndex >= 0) {
      // Update order if specified
      if (order != null) {
        if (silent) {
          _activeSorts[existingIndex].silentUpdate(order);
        } else {
          _activeSorts[existingIndex].sortOrder = order;
        }
      }
      return true;
    }

    // Add to registry and chain
    _options.putIfAbsent(option.id, () => option);
    if (order != null) option.silentUpdate(order);
    _activeSorts.add(option);
    _addOptionListener(option);
    if (!silent) {
      onSortChanged?.call(option);
      notifyChanged();
    }
    return true;
  }

  /// Registers multiple [options] in this manager.
  void addAll(
    Iterable<SortOption<T, dynamic>?>? options, {
    bool silent = false,
  }) {
    ensureActive();
    if (options == null) return;
    for (final option in options.nonNulls) {
      final activeIndex = _activeSorts.indexWhere((o) => o.id == option.id);
      if (activeIndex >= 0 && !identical(_activeSorts[activeIndex], option)) {
        final previous = _activeSorts[activeIndex];
        option.silentUpdate(previous.sortOrder);
        _removeOptionListener(previous);
        _activeSorts[activeIndex] = option;
        _addOptionListener(option);
      } else if (option.id == current?.id) {
        option.silentUpdate(current?.sortOrder);
      }
      _options[option.id] = option;
    }
    if (!silent) notifyChanged();
  }

  /// {@template mz_collection.sort_manager_remove}
  /// Removes a sort option by ID.
  ///
  /// Returns the removed option, or null if not found.
  ///
  /// Also removes the option from active sorts if present.
  /// {@endtemplate}
  SortOption<T, dynamic>? remove(String id) {
    ensureActive();
    final option = _options.remove(id);
    if (option != null) {
      _removeFromActive(id);
      notifyChanged();
    }
    return option;
  }

  /// Removes all given [options] from the manager.
  void removeAll(
    Iterable<SortOption<T, dynamic>> options, {
    bool silent = false,
  }) {
    ensureActive();
    var removedSome = false;
    for (final option in options) {
      // Check if this is the current option BEFORE removing
      final wasCurrent = option.id == current?.id;
      final result = _options.remove(option.id);
      if (result != null) {
        _removeFromActive(option.id);
        if (wasCurrent) {
          onSortChanged?.call(null);
        }
        removedSome = true;
      }
    }
    if (removedSome && !silent) notifyChanged();
  }

  /// Removes all registered options in a single batch.
  ///
  /// This clears both the options registry and the active sort chain.
  /// More efficient than calling [remove] for each option as it only
  /// triggers a single notification.
  void clear() {
    ensureActive();
    if (_options.isEmpty) return;
    _clearActive();
    _options.clear();
    onSortChanged?.call(null);
    notifyChanged();
  }

  void _removeFromActive(String id) {
    final index = _activeSorts.indexWhere((o) => o.id == id);
    if (index >= 0) {
      final removed = _activeSorts.removeAt(index);
      _removeOptionListener(removed);
    }
  }

  /// {@template mz_collection.sort_manager_set_current}
  /// Sets [option] as the primary sort, clearing any existing chain.
  ///
  /// This is a convenience method equivalent to `add(option, reset: true)`.
  ///
  /// If the same option is passed again, toggles its sort order instead.
  /// If [option] is null, this is a no-op.
  /// {@endtemplate}
  void setCurrent(
    SortOption<T, dynamic>? option, {
    bool silent = false,
    bool? triState,
  }) {
    ensureActive();
    if (option == null) return;
    add(option, reset: true, silent: silent, triState: triState);
  }

  /// {@template mz_collection.sort_manager_set_current_by_id}
  /// Sets the option with [id] as the primary sort.
  ///
  /// Does nothing if no option with that id exists.
  /// {@endtemplate}
  void setCurrentById(String id, {bool silent = false}) {
    ensureActive();
    final option = _options[id];
    if (option != null) setCurrent(option, silent: silent);
  }

  /// {@template mz_collection.sort_manager_remove_from_chain}
  /// Removes the sort with [id] from the active chain.
  /// {@endtemplate}
  void removeFromChain(String id) {
    ensureActive();
    final index = _activeSorts.indexWhere((o) => o.id == id);
    if (index >= 0) {
      final removed = _activeSorts.removeAt(index);
      _removeOptionListener(removed);
      onSortChanged?.call(current);
      notifyChanged();
    }
  }

  void _clearActive() {
    _activeSorts
      ..forEach(_removeOptionListener)
      ..clear();
  }

  /// {@template mz_collection.sort_manager_clear_sorts}
  /// Clears all active sorts.
  ///
  /// After clearing, [compare] returns 0 for all comparisons.
  /// {@endtemplate}
  void clearSorts() {
    ensureActive();
    if (_activeSorts.isEmpty) return;
    _clearActive();
    onSortChanged?.call(null);
    notifyChanged();
  }

  /// {@template mz_collection.sort_manager_set_sort_order}
  /// Sets the sort order of [current].
  ///
  /// Does nothing when no option is registered or the order is unchanged.
  /// With no active sort, [current] is the first registered option: its
  /// order changes but it stays out of the chain, so nothing is re-sorted
  /// and neither listeners nor [onSortChanged] are notified.
  /// {@endtemplate}
  void setSortOrder(SortOrder order) {
    ensureActive();
    if (current == null || current!.sortOrder == order) return;
    current!.sortOrder = order;
  }

  /// {@template mz_collection.sort_manager_toggle_order}
  /// Toggles the sort order for the primary sort.
  ///
  /// Uses [triState] to determine the toggle cycle if provided;
  /// otherwise uses the manager's default [triState] setting.
  /// Does nothing when no option is registered. With no active sort it
  /// toggles the first registered option without adding it to the chain
  /// (see [setSortOrder]).
  /// {@endtemplate}
  void toggleOrder({bool? triState}) {
    ensureActive();
    current?.toggle(triState: triState ?? this.triState);
  }

  /// {@template mz_collection.sort_manager_compare}
  /// Compares two items using the active sort chain.
  ///
  /// Applies each sort in the chain in order until a non-zero
  /// result is found.
  ///
  /// Returns 0 if no active sorts or all sorts return 0.
  ///
  /// {@tool snippet}
  /// Sorting a list:
  ///
  /// ```dart
  /// users.sort(manager.compare);
  ///
  /// // Or use as comparator
  /// final sorted = users.toList()..sort(manager.compare);
  /// ```
  /// {@end-tool}
  /// {@endtemplate}
  int compare(T a, T b) {
    for (final option in _activeSorts) {
      final result = option.compare(a, b);
      if (result != 0) return result;
    }
    return 0;
  }

  /// Compares with the locally applied sorts only, as [sort] orders items.
  int compareLocal(T a, T b) {
    for (final option in _activeSorts) {
      if (!option.isLocal) continue;
      final result = option.compare(a, b);
      if (result != 0) return result;
    }
    return 0;
  }

  /// {@template mz_collection.sort_manager_sort}
  /// Sorts [items] using the active sort chain and returns a new sorted list.
  ///
  /// This is the recommended way to sort a collection. The manager
  /// encapsulates all sorting logic including multi-level sorting and
  /// performance optimizations.
  ///
  /// Returns the original [items] unchanged if no sorts are active.
  ///
  /// Only sorts with [TransformSource.local] or [TransformSource.combined]
  /// are applied locally. Sorts with [TransformSource.remote] are skipped.
  ///
  /// Each sort value is read once per item, not once or twice per
  /// comparison: the sort's values (lowercased for text) are extracted
  /// first, then compared. Equal items keep their order.
  ///
  /// {@tool snippet}
  /// Sorting a collection:
  ///
  /// ```dart
  /// final manager = SortManager<User>(options: [...]);
  /// manager.setCurrent(manager['name']!);
  ///
  /// // Sort returns a new sorted list
  /// final sorted = manager.sort(users);
  ///
  /// // Chain with filtering
  /// final result = sortManager.sort(filterManager.filter(items).toList());
  /// ```
  /// {@end-tool}
  /// {@endtemplate}
  List<T> sort(List<T> items) {
    final localSorts = _orderingLocalSorts;
    if (localSorts.isEmpty || items.length < 2) return items;
    final positions = sortPositions(items, localSorts);
    return List<T>.generate(positions.length, (i) => items[positions[i]]);
  }

  /// The positions of [items] in the order [sort] puts them in: in order
  /// when no local sort orders them.
  @internal
  List<int> sortedPositions(List<T> items) =>
      sortPositions(items, _orderingLocalSorts);

  /// The local sorts that order items: a sort set to [SortOrder.none]
  /// compares every pair as equal, so it is left out (the typed fast paths
  /// would otherwise read it as descending).
  List<SortOption<T, dynamic>> get _orderingLocalSorts => [
    for (final sort in _activeSorts)
      if (sort.isLocal && !sort.sortOrder.isNone) sort,
  ];

  /// From this many items, [sortSliced] slices a one-level sort.
  static const _sliceThreshold = 1000;

  /// Whether [reverseOrder] can turn a list sorted by the current chain into
  /// one sorted with every direction flipped: false when a
  /// [ComparatorSortOption] in the chain has a secondary comparator, whose
  /// order does not flip with its primary order.
  bool get canReverseOrder => _orderingLocalSorts.every(
    (sort) =>
        sort is! ComparatorSortOption<T> ||
        !sort.hasSecondary ||
        sort.secondarySortOrder.isNone,
  );

  /// [sorted] (ordered by the current sort chain with every direction
  /// flipped) re-ordered for the current directions: runs of equal items
  /// reverse, each run keeping its order. O(n), each sort value read once
  /// per item. Only valid while [canReverseOrder]; otherwise sort again.
  List<T> reverseOrder(List<T> sorted) {
    final localSorts = _orderingLocalSorts;
    final n = sorted.length;
    if (n == 0) return <T>[];
    if (localSorts.isEmpty || n < 2) return List<T>.of(sorted);
    final result = List<T>.filled(n, sorted[0], growable: true);
    var out = 0;
    // Fast path for a single sort level with typed numeric or string keys:
    // avoids per-element closure hops and SubListIterable allocations.
    if (localSorts.length == 1) {
      final option = localSorts[0];
      if (option is! ComparatorSortOption) {
        final rawKeys = List<Object?>.generate(
          n,
          (i) => option.sortKeyOf(sorted[i]),
          growable: false,
        );
        final typed = _typedKeys(
          rawKeys,
          descending: false,
          caseSensitive: option.caseSensitive,
        );
        if (typed is Float64List) {
          var end = n;
          while (end > 0) {
            var start = end - 1;
            final v = typed[start];
            while (start > 0 && typed[start - 1] == v) {
              start--;
            }
            for (var k = start; k < end; k++) {
              result[out++] = sorted[k];
            }
            end = start;
          }
          return result;
        }
        if (typed case (final List<String> strings, _)) {
          var end = n;
          while (end > 0) {
            var start = end - 1;
            final v = strings[start];
            while (start > 0 && strings[start - 1] == v) {
              start--;
            }
            for (var k = start; k < end; k++) {
              result[out++] = sorted[k];
            }
            end = start;
          }
          return result;
        }
      }
    }
    final levels = [
      for (final option in localSorts) _levelComparator(sorted, option),
    ];
    bool equal(int a, int b) {
      for (final compare in levels) {
        if (compare(a, b) != 0) return false;
      }
      return true;
    }

    var end = n;
    while (end > 0) {
      var start = end - 1;
      while (start > 0 && equal(start - 1, end - 1)) {
        start--;
      }
      for (var k = start; k < end; k++) {
        result[out++] = sorted[k];
      }
      end = start;
    }
    return result;
  }

  /// Like [sort], in slices: [keepGoing] is awaited between bounded steps
  /// (key extraction chunks and merge passes) and returns false to abandon
  /// the sort, which then returns null. Sorts that cannot be sliced (several
  /// levels, keys that are not all numbers or all text, small lists) run in
  /// one step.
  Future<List<T>?> sortSliced(
    List<T> items,
    Future<bool> Function() keepGoing,
  ) async {
    final localSorts = _orderingLocalSorts;
    if (localSorts.isEmpty || items.length < 2) return items;
    if (localSorts.length != 1 ||
        items.length < _sliceThreshold ||
        localSorts.single is ComparatorSortOption) {
      return sort(items);
    }
    final option = localSorts.single;
    final n = items.length;
    final keys = List<Object?>.filled(n, null);
    for (var i = 0; i < n; i++) {
      keys[i] = option.sortKeyOf(items[i]);
      if (i & 4095 == 4095 && !await keepGoing()) return null;
    }
    final values = _typedKeys(
      keys,
      descending: !option.ascending,
      caseSensitive: option.caseSensitive,
    );
    if (values == null) {
      return [
        for (final index in _orderBy(n, [
          _keyComparator(items, option, keys),
        ]))
          items[index],
      ];
    }
    var order = Int32List(n);
    for (var i = 0; i < n; i++) {
      order[i] = i;
    }
    var buffer = Int32List(n);
    for (var width = 1; width < n; width *= 2) {
      _mergePass(order, buffer, values, width);
      final swap = order;
      order = buffer;
      buffer = swap;
      if (!await keepGoing()) return null;
    }
    return [for (final index in order) items[index]];
  }

  /// {@template mz_collection.sort_manager_comparator}
  /// Returns a comparator function for use with sorting methods.
  ///
  /// Equivalent to using [compare] directly.
  /// {@endtemplate}
  int Function(T, T) get comparator => compare;

  /// {@template mz_collection.sort_manager_sort_string}
  /// Returns the sort string for API calls.
  ///
  /// Combines all active sorts in the format 'id:order,id:order'.
  ///
  /// {@tool snippet}
  /// Using sort string for API:
  ///
  /// ```dart
  /// final response = await api.fetchUsers(
  ///   sortBy: manager.sortString, // 'name:asc,date:desc'
  /// );
  /// ```
  /// {@end-tool}
  /// {@endtemplate}
  String get sortString {
    final parts = <String>[];
    for (final option in _activeSorts) {
      final str = option.sortString;
      if (str.isNotEmpty) parts.add(str);
    }
    return parts.join(',');
  }

  @override
  void dispose() {
    _clearActive();
    _options.clear();
    super.dispose();
  }

  @override
  String toString() =>
      'SortManager('
      'options: ${_options.length}, active: ${_activeSorts.length})';

  // ===========================================================================
  // State Serialization
  // ===========================================================================

  /// Captures the current sort state for serialization.
  ///
  /// Returns a [SortSnapshot] containing all active sort options that can be
  /// serialized to JSON or a query string for persistence, deep linking,
  /// or sharing.
  ///
  /// {@tool snippet}
  /// Capturing and restoring sort state:
  ///
  /// ```dart
  /// // Capture current state
  /// final snapshot = manager.captureState();
  ///
  /// // Serialize to JSON for storage
  /// final json = snapshot.toJson();
  /// localStorage.setItem('sort', jsonEncode(json));
  ///
  /// // Or convert to URL query string
  /// final url = '/items?${snapshot.toQueryString()}';
  ///
  /// // Later, restore the state
  /// final savedJson = jsonDecode(localStorage.getItem('sort'));
  /// final restored = SortSnapshot.fromJson(savedJson);
  /// manager.restoreState(restored);
  /// ```
  /// {@end-tool}
  SortSnapshot captureState() {
    // Sorts in the chain without an order are kept too, so restoring the
    // snapshot keeps them in the chain.
    return SortSnapshot._([
      for (final option in _activeSorts)
        SortEntry(id: option.id, order: option.sortOrder),
    ]);
  }

  /// Restores sort state from a [SortSnapshot].
  ///
  /// Only restores sorts for options that exist in this manager.
  /// Existing sorts are cleared before restoring.
  /// Sort IDs in the snapshot that don't exist in this manager are ignored.
  ///
  /// {@tool snippet}
  /// Restoring sort state from a URL:
  ///
  /// ```dart
  /// // From URL query string
  /// final fromUrl = SortSnapshot.fromQueryString(
  ///   Uri.parse(url).query,
  /// );
  /// manager.restoreState(fromUrl);
  ///
  /// // From stored JSON
  /// final fromJson = SortSnapshot.fromJson(savedJson);
  /// manager.restoreState(fromJson);
  /// ```
  /// {@end-tool}
  void restoreState(SortSnapshot snapshot) {
    ensureActive();
    _clearActive();

    for (final entry in snapshot._entries) {
      final option = _options[entry.id];
      if (option != null) {
        option.silentUpdate(entry.order);
        if (!_optionListeners.containsKey(entry.id)) {
          _activeSorts.add(option);
          _addOptionListener(option);
        }
      }
    }

    notifyChanged();
  }
}

// ============================================================================
// Helper Classes
// ============================================================================

// ============================================================================
// Helper Functions
// ============================================================================

/// The positions of [items] in the order [sorts] (first one first) put
/// them; equal items keep their order. A sort set to [SortOrder.none] is
/// skipped, and with none left the positions are in order.
///
/// Each sort reads the value of each item once ([SortOption.sortKeyOf]):
/// the values are extracted first, numbers and text into typed lists
/// (text lowercased once unless [SortOption.caseSensitive]), then the
/// positions are sorted by comparing them, never by calling the value
/// getters per comparison. A [ComparatorSortOption] compares the items
/// themselves. The order is the one [SortOption.compare] gives.
@internal
List<int> sortPositions<T>(
  List<T> items,
  Iterable<SortOption<T, dynamic>> sorts,
) {
  final n = items.length;
  if (n < 2) return List<int>.generate(n, (i) => i);
  if (n == 2) {
    // One comparison reads each value once.
    for (final sort in sorts) {
      if (sort.sortOrder.isNone) continue;
      final result = sort.compare(items[0], items[1]);
      if (result != 0) return result < 0 ? [0, 1] : [1, 0];
    }
    return [0, 1];
  }
  final levels = [
    for (final sort in sorts)
      if (!sort.sortOrder.isNone) sort,
  ];
  if (levels.isEmpty) return List<int>.generate(n, (i) => i);
  if (n <= _smallSort) return _insertionOrder(items, levels);
  if (levels.length == 1 && levels.single is! ComparatorSortOption) {
    final option = levels.single;
    final keys = [for (final item in items) option.sortKeyOf(item)];
    final values = _typedKeys(
      keys,
      descending: !option.ascending,
      caseSensitive: option.caseSensitive,
    );
    if (values != null) return _typedOrder(values, n);
    return _orderBy(n, [_keyComparator(items, option, keys)]);
  }
  return _orderBy(n, [
    for (final option in levels) _levelComparator(items, option),
  ]);
}

/// Up to this many items, [sortPositions] sorts by insertion over the
/// extracted values: on a few items (a tree branch's children) typed lists
/// cost more than they save.
const _smallSort = 16;

/// Positions of [items] ordered by [levels] (each with an order), by
/// insertion: stable, each value read once per item.
List<int> _insertionOrder<T>(
  List<T> items,
  List<SortOption<T, dynamic>> levels,
) {
  final n = items.length;
  final int Function(int a, int b) compare;
  if (levels.length == 1) {
    compare = _plainComparator(items, levels.single);
  } else {
    final comparators = [
      for (final option in levels) _plainComparator(items, option),
    ];
    compare = (a, b) {
      for (final compare in comparators) {
        final result = compare(a, b);
        if (result != 0) return result;
      }
      return 0;
    };
  }
  final order = List<int>.generate(n, (i) => i);
  for (var i = 1; i < n; i++) {
    final current = order[i];
    var j = i - 1;
    while (j >= 0 && compare(order[j], current) > 0) {
      order[j + 1] = order[j];
      j--;
    }
    order[j + 1] = current;
  }
  return order;
}

/// A comparator of positions in [items] for [option] over its values read
/// once per item, compared as [SortOption.compare] compares the items.
int Function(int a, int b) _plainComparator<T>(
  List<T> items,
  SortOption<T, dynamic> option,
) {
  if (option is ComparatorSortOption) {
    return (a, b) => option.compare(items[a], items[b]);
  }
  final keys = [for (final item in items) option.sortKeyOf(item)];
  final ascending = option.ascending;
  final nullsLast = option.nullsLast;
  final caseSensitive = option.caseSensitive;
  return (a, b) => _compareKeys(
    keys[a],
    keys[b],
    ascending,
    nullsLast: nullsLast,
    caseSensitive: caseSensitive,
  );
}

/// Positions 0 to [n] - 1 ordered by [comparators], first one first, then
/// by position (a stable order; `List.sort` alone is not stable).
List<int> _orderBy(int n, List<int Function(int a, int b)> comparators) {
  final order = List<int>.generate(n, (index) => index);
  if (comparators.length == 1) {
    final compare = comparators.single;
    return order..sort((a, b) {
      final result = compare(a, b);
      return result != 0 ? result : a - b;
    });
  }
  return order..sort((a, b) {
    for (final compare in comparators) {
      final result = compare(a, b);
      if (result != 0) return result;
    }
    return a - b;
  });
}

/// Doubles represent integers exactly only up to 2^53.
const _maxExactDouble = 9007199254740992;

/// Typed sort keys (negated for descending numbers), or null when the
/// keys are not all exact numbers (NaN and -0.0 excluded) or all strings.
Object? _typedKeys(
  List<Object?> keys, {
  required bool descending,
  bool caseSensitive = false,
}) {
  var allNum = true;
  var allString = true;
  for (final key in keys) {
    if (key is num) {
      allString = false;
      // -0.0 sorts before 0.0 (num.compareTo); the typed merge would take
      // them as equal.
      if ((key is int && key.abs() > _maxExactDouble) ||
          key.isNaN ||
          (key == 0 && key.isNegative)) {
        allNum = false;
      }
    } else if (key is String) {
      allNum = false;
    } else {
      return null;
    }
    if (!allNum && !allString) return null;
  }
  if (allNum) {
    final values = Float64List(keys.length);
    for (var i = 0; i < keys.length; i++) {
      final value = (keys[i]! as num).toDouble();
      values[i] = descending ? -value : value;
    }
    return values;
  }
  return (
    List<String>.generate(
      keys.length,
      caseSensitive
          ? (i) => keys[i]! as String
          : (i) => _toLowerAsciiFast(keys[i]! as String),
      growable: false,
    ),
    descending ? -1 : 1,
  );
}

/// Returns [s] unchanged when it is already lowercase ASCII (avoiding a new
/// String allocation), otherwise falls back to [String.toLowerCase].
String _toLowerAsciiFast(String s) {
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if ((c >= 65 && c <= 90) || c >= 128) return s.toLowerCase();
  }
  return s;
}

/// Base run width for insertion sort in [_typedOrder].
const _insertionRunWidth = 16;

/// Positions 0 to [n] - 1 ordered by typed [values] ([_typedKeys]) with a
/// stable bottom-up merge sort seeded by insertion-sorted runs of width
/// [_insertionRunWidth] (no comparator closure per comparison).
Int32List _typedOrder(Object values, int n) {
  var order = Int32List(n);
  for (var i = 0; i < n; i++) {
    order[i] = i;
  }
  if (n < 2) return order;
  _insertionSortRuns(order, values, n, _insertionRunWidth);
  if (n <= _insertionRunWidth) return order;
  var buffer = Int32List(n);
  for (var width = _insertionRunWidth; width < n; width *= 2) {
    _mergePass(order, buffer, values, width);
    final swap = order;
    order = buffer;
    buffer = swap;
  }
  return order;
}

/// Stable insertion sort on each contiguous chunk of [runWidth] in [order].
void _insertionSortRuns(
  Int32List order,
  Object values,
  int n,
  int runWidth,
) {
  if (values is Float64List) {
    for (var start = 0; start < n; start += runWidth) {
      final end = start + runWidth < n ? start + runWidth : n;
      for (var i = start + 1; i < end; i++) {
        final idx = order[i];
        final key = values[idx];
        var j = i - 1;
        while (j >= start && values[order[j]] > key) {
          order[j + 1] = order[j];
          j--;
        }
        order[j + 1] = idx;
      }
    }
    return;
  }
  final (strings, sign) = values as (List<String>, int);
  if (sign > 0) {
    for (var start = 0; start < n; start += runWidth) {
      final end = start + runWidth < n ? start + runWidth : n;
      for (var i = start + 1; i < end; i++) {
        final idx = order[i];
        final key = strings[idx];
        var j = i - 1;
        while (j >= start && strings[order[j]].compareTo(key) > 0) {
          order[j + 1] = order[j];
          j--;
        }
        order[j + 1] = idx;
      }
    }
  } else {
    for (var start = 0; start < n; start += runWidth) {
      final end = start + runWidth < n ? start + runWidth : n;
      for (var i = start + 1; i < end; i++) {
        final idx = order[i];
        final key = strings[idx];
        var j = i - 1;
        while (j >= start && strings[order[j]].compareTo(key) < 0) {
          order[j + 1] = order[j];
          j--;
        }
        order[j + 1] = idx;
      }
    }
  }
}

/// One bottom-up merge pass of [width] from [order] into [buffer]; stable.
void _mergePass(Int32List order, Int32List buffer, Object values, int width) {
  final n = order.length;
  final numbers = values is Float64List ? values : null;
  final texts = numbers == null ? values as (List<String>, int) : null;
  for (var low = 0; low < n; low += 2 * width) {
    final mid = low + width < n ? low + width : n;
    final high = low + 2 * width < n ? low + 2 * width : n;
    if (mid >= high) {
      for (var k = low; k < mid; k++) {
        buffer[k] = order[k];
      }
      continue;
    }
    var i = low;
    var j = mid;
    var k = low;
    if (numbers != null) {
      if (numbers[order[mid - 1]] <= numbers[order[mid]]) {
        for (var p = low; p < high; p++) {
          buffer[p] = order[p];
        }
        continue;
      }
      while (i < mid && j < high) {
        if (numbers[order[i]] <= numbers[order[j]]) {
          buffer[k++] = order[i++];
        } else {
          buffer[k++] = order[j++];
        }
      }
    } else {
      final (strings, sign) = texts!;
      if (sign > 0) {
        if (strings[order[mid - 1]].compareTo(strings[order[mid]]) <= 0) {
          for (var p = low; p < high; p++) {
            buffer[p] = order[p];
          }
          continue;
        }
        while (i < mid && j < high) {
          if (strings[order[i]].compareTo(strings[order[j]]) <= 0) {
            buffer[k++] = order[i++];
          } else {
            buffer[k++] = order[j++];
          }
        }
      } else {
        if (strings[order[mid - 1]].compareTo(strings[order[mid]]) >= 0) {
          for (var p = low; p < high; p++) {
            buffer[p] = order[p];
          }
          continue;
        }
        while (i < mid && j < high) {
          if (strings[order[i]].compareTo(strings[order[j]]) >= 0) {
            buffer[k++] = order[i++];
          } else {
            buffer[k++] = order[j++];
          }
        }
      }
    }
    while (i < mid) {
      buffer[k++] = order[i++];
    }
    while (j < high) {
      buffer[k++] = order[j++];
    }
  }
}

/// A comparator of positions in [items] for one sort level, equivalent to
/// [SortOption.compare] on the items, reading each item's value once.
int Function(int a, int b) _levelComparator<T>(
  List<T> items,
  SortOption<T, dynamic> option,
) {
  if (option is ComparatorSortOption) {
    return (a, b) => option.compare(items[a], items[b]);
  }
  return _keyComparator(items, option, [
    for (final item in items) option.sortKeyOf(item),
  ]);
}

/// A comparator of positions by [keys], the [SortOption.sortKeyOf] values
/// of [items] for [option] (not a [ComparatorSortOption]): typed for all
/// numbers or all text, else by the rule of [compareSortValues].
int Function(int a, int b) _keyComparator<T>(
  List<T> items,
  SortOption<T, dynamic> option,
  List<Object?> keys,
) {
  final ascending = option.ascending;
  var allNum = true;
  var allString = true;
  var anyNull = false;
  for (final key in keys) {
    if (key == null) {
      anyNull = true;
    } else {
      if (key is! num || (key is int && key.abs() > _maxExactDouble)) {
        allNum = false;
      }
      if (key is! String) allString = false;
    }
  }
  if (!anyNull && allNum && keys.isNotEmpty) {
    final values = Float64List(keys.length);
    for (var i = 0; i < keys.length; i++) {
      values[i] = (keys[i]! as num).toDouble();
    }
    return ascending
        ? (a, b) => values[a].compareTo(values[b])
        : (a, b) => values[b].compareTo(values[a]);
  }
  if (!anyNull && allString && keys.isNotEmpty) {
    final values = [
      for (final key in keys)
        if (option.caseSensitive)
          key! as String
        else
          _toLowerAsciiFast(key! as String),
    ];
    return ascending
        ? (a, b) => values[a].compareTo(values[b])
        : (a, b) => values[b].compareTo(values[a]);
  }
  final nullsLast = option.nullsLast;
  final caseSensitive = option.caseSensitive;
  return (a, b) => _compareKeys(
    keys[a],
    keys[b],
    ascending,
    nullsLast: nullsLast,
    caseSensitive: caseSensitive,
  );
}

/// Compares two extracted keys as [SortOption.compare] compares their
/// items: nulls first (last with [nullsLast]), lists element by element,
/// then the order flips unless [ascending].
int _compareKeys(
  Object? a,
  Object? b,
  bool ascending, {
  bool nullsLast = false,
  bool caseSensitive = false,
}) {
  final int result;
  if (a is List && b is List) {
    result = compareSortValueLists(
      a,
      b,
      nullsLast: nullsLast,
      caseSensitive: caseSensitive,
    );
  } else {
    result = compareSortValues(
      a,
      b,
      nullsLast: nullsLast,
      caseSensitive: caseSensitive,
    );
  }
  return ascending ? result : -result;
}

/// Compares two sort values in ascending order by the rule the value,
/// comparable and custom sort options use.
///
/// Null is the smallest value (the largest with [nullsLast]); two strings
/// compare ignoring case unless [caseSensitive]; two numbers by value;
/// two lists element by element ([compareSortValueLists]); other
/// [Comparable] values use `compareTo`; anything else compares by
/// `toString()`. Negate the result for descending order.
///
/// Values of different kinds (a column of JSON data that mixes numbers and
/// text, say) do not meet in `compareTo`, which would throw: numbers come
/// before text, and text before other values. Other values whose
/// `compareTo` does not take each other (a [DateTime] and a [Duration])
/// order by their type's name, then by `toString()`. So any mix sorts in
/// one order, whatever order the values come in.
@pragma('vm:prefer-inline')
int compareSortValues(
  Object? a,
  Object? b, {
  bool nullsLast = false,
  bool caseSensitive = false,
}) {
  if (a == null && b == null) return 0;
  if (a == null) return nullsLast ? 1 : -1;
  if (b == null) return nullsLast ? -1 : 1;
  // Strings first: the most common sort value, and the cheapest test on
  // the web (a JavaScript string needs no interface check).
  if (a is String && b is String) {
    return caseSensitive ? a.compareTo(b) : _compareAsciiIgnoreCase(a, b);
  }
  if (a is num && b is num) return a.compareTo(b);
  // Dates: the most common other sort value.
  if (a is DateTime && b is DateTime) return a.compareTo(b);
  // Two values of one type: its own order, as before mixed kinds.
  if (a is Comparable && a.runtimeType == b.runtimeType) {
    return a.compareTo(b);
  }
  return _compareMixedSortValues(a, b, nullsLast, caseSensitive);
}

/// Compares two strings ignoring ASCII case without allocating lowercased
/// copies; falls back to [String.toLowerCase] when either string has a
/// non-ASCII code unit.
int _compareAsciiIgnoreCase(String a, String b) {
  final aLen = a.length;
  final bLen = b.length;
  final minLen = aLen < bLen ? aLen : bLen;
  for (var i = 0; i < minLen; i++) {
    var ca = a.codeUnitAt(i);
    var cb = b.codeUnitAt(i);
    if (ca >= 0x80 || cb >= 0x80) {
      return a.toLowerCase().compareTo(b.toLowerCase());
    }
    if (ca >= 0x41 && ca <= 0x5A) ca |= 0x20;
    if (cb >= 0x41 && cb <= 0x5A) cb |= 0x20;
    if (ca != cb) return ca < cb ? -1 : 1;
  }
  if (aLen == bLen) return 0;
  return aLen < bLen ? -1 : 1;
}

/// [compareSortValues] for the other pairs: lists, and values of different
/// kinds or types. Kept apart (it catches), so the common pairs stay
/// inlinable.
int _compareMixedSortValues(
  Object a,
  Object b,
  bool nullsLast,
  bool caseSensitive,
) {
  // Element by element, as a sort's extracted keys compare (a sort of
  // more than two items): by `toString()`, [10] would come before [9].
  if (a is List && b is List) {
    return compareSortValueLists(
      a,
      b,
      nullsLast: nullsLast,
      caseSensitive: caseSensitive,
    );
  }
  final kinds = _sortKind(a) - _sortKind(b);
  if (kinds != 0) return kinds;
  if (a is Comparable && b is Comparable) {
    try {
      return a.compareTo(b);
      // Comparables of types that do not compare with each other (a
      // DateTime and a Duration): ordered by type below.
      // ignore: avoid_catching_errors
    } on TypeError {
      // Falls through.
    }
  }
  if (a.runtimeType != b.runtimeType) {
    final types = a.runtimeType.toString().compareTo(
      b.runtimeType.toString(),
    );
    if (types != 0) return types;
  }
  return a.toString().compareTo(b.toString());
}

/// The rank of [value]'s kind in [compareSortValues]: numbers, text, then
/// anything else.
@pragma('vm:prefer-inline')
int _sortKind(Object value) => switch (value) {
  num() => 0,
  String() => 1,
  _ => 2,
};

/// Compares two lists of sort values element by element with
/// [compareSortValues], in ascending order; the first difference decides.
///
/// Only the elements both lists have are compared: lists equal over that
/// length compare as equal.
int compareSortValueLists(
  List<Object?> a,
  List<Object?> b, {
  bool nullsLast = false,
  bool caseSensitive = false,
}) {
  final length = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < length; i++) {
    final result = compareSortValues(
      a[i],
      b[i],
      nullsLast: nullsLast,
      caseSensitive: caseSensitive,
    );
    if (result != 0) return result;
  }
  return 0;
}

/// Compares [a] and [b] by the rule of [ComparatorSortOption]: with
/// [comparator] (arguments swapped unless [ascending]), then, on a tie,
/// with [secondary] (arguments swapped unless [secondaryAscending]).
@pragma('vm:prefer-inline')
int compareWithComparators<T>(
  T a,
  T b,
  int Function(T a, T b) comparator, {
  bool ascending = true,
  int Function(T a, T b)? secondary,
  bool secondaryAscending = true,
}) {
  final result = ascending ? comparator(a, b) : comparator(b, a);
  if (result != 0 || secondary == null) return result;
  return secondaryAscending ? secondary(a, b) : secondary(b, a);
}

// ============================================================================
// Type Aliases for Common Sort Types
// ============================================================================

/// {@template mz_collection.sort_by_string}
/// Type alias for sorting by String values.
///
/// {@tool snippet}
/// ```dart
/// final nameSort = SortByString<User>(
///   id: 'name',
///   sortIdentifier: (user) => user.name,
/// );
/// ```
/// {@end-tool}
/// {@endtemplate}
typedef SortByString<T> = SortOption<T, String>;

/// {@template mz_collection.sort_by_num}
/// Type alias for sorting by num values.
/// {@endtemplate}
typedef SortByNum<T> = SortOption<T, num>;

/// {@template mz_collection.sort_by_int}
/// Type alias for sorting by int values.
/// {@endtemplate}
typedef SortByInt<T> = SortOption<T, int>;

/// {@template mz_collection.sort_by_double}
/// Type alias for sorting by double values.
/// {@endtemplate}
typedef SortByDouble<T> = SortOption<T, double>;

/// {@template mz_collection.sort_by_bool}
/// Type alias for sorting by bool values.
/// {@endtemplate}
typedef SortByBool<T> = SortOption<T, bool>;

/// {@template mz_collection.sort_by_date}
/// Type alias for sorting by DateTime values.
/// {@endtemplate}
typedef SortByDate<T> = SortOption<T, DateTime>;

// =============================================================================
// Sort Snapshot (Serialization)
// =============================================================================

/// {@template mz_collection.sort_entry}
/// A single sort entry representing an active sort option and its order.
///
/// Used by [SortSnapshot] to represent the sort state.
/// {@endtemplate}
@immutable
class SortEntry {
  /// Creates a sort entry.
  const SortEntry({required this.id, required this.order});

  /// Creates a sort entry from a JSON map.
  factory SortEntry.fromJson(Map<String, dynamic> json) {
    return SortEntry(
      id: json['id'] as String,
      order: _parseOrder(json['order'] as String?),
    );
  }

  /// The sort option ID.
  final String id;

  /// The sort order; [SortOrder.none] for a sort in the chain that does
  /// not order (written as an empty order code).
  final SortOrder order;

  /// Converts this entry to a JSON map.
  Map<String, dynamic> toJson() => {'id': id, 'order': order.code};

  static SortOrder _parseOrder(String? code) {
    return switch (code) {
      'asc' => SortOrder.ascending,
      'desc' => SortOrder.descending,
      '' || 'none' => SortOrder.none,
      _ => SortOrder.ascending,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SortEntry && id == other.id && order == other.order;

  @override
  int get hashCode => Object.hash(id, order);

  @override
  String toString() => 'SortEntry($id:${order.code})';
}

/// {@template mz_collection.sort_snapshot}
/// A serializable snapshot of sort state.
///
/// Use this to persist sort state, create shareable URLs, or restore
/// sort configurations.
///
/// ## JSON Serialization
///
/// {@tool snippet}
/// Serialize sort state to JSON:
///
/// ```dart
/// final snapshot = manager.captureState();
///
/// // To JSON
/// final json = snapshot.toJson();
/// // Result: {'sorts': [{'id': 'name', 'order': 'asc'}, {'id': 'date', 'order': 'desc'}]}
///
/// // From JSON
/// final restored = SortSnapshot.fromJson(json);
/// ```
/// {@end-tool}
///
/// ## URL Query String
///
/// {@tool snippet}
/// Serialize sort state to URL query string:
///
/// ```dart
/// final snapshot = manager.captureState();
///
/// // To query string
/// final query = snapshot.toQueryString();
/// // Result: 'sort=name:asc,date:desc'
///
/// // Build URL
/// final url = '/items?$query';
///
/// // From query string
/// final restored = SortSnapshot.fromQueryString(query);
/// ```
/// {@end-tool}
///
/// See also:
///
/// * [SortManager.captureState] - Creates a snapshot from current state.
/// * [SortManager.restoreState] - Restores state from a snapshot.
/// {@endtemplate}
@immutable
class SortSnapshot {
  const SortSnapshot._(this._entries);

  /// Creates an empty sort snapshot.
  const SortSnapshot.empty() : _entries = const [];

  /// Creates a sort snapshot from a list of sort entries.
  factory SortSnapshot.fromEntries(List<SortEntry> entries) {
    return SortSnapshot._(List.unmodifiable(entries));
  }

  /// Creates a snapshot from a JSON map.
  ///
  /// Malformed 'sorts' values or entries without a string 'id' are skipped
  /// instead of throwing.
  factory SortSnapshot.fromJson(Map<String, dynamic> json) {
    final sortsList = json['sorts'];
    if (sortsList is! List || sortsList.isEmpty) {
      return const SortSnapshot.empty();
    }
    final entries = <SortEntry>[];
    for (final raw in sortsList) {
      if (raw is! Map) continue;
      final id = raw['id'];
      if (id is! String) continue;
      final rawOrder = raw['order'];
      entries.add(
        SortEntry(
          id: id,
          order: SortEntry._parseOrder(rawOrder is String ? rawOrder : null),
        ),
      );
    }
    if (entries.isEmpty) return const SortSnapshot.empty();
    return SortSnapshot._(List.unmodifiable(entries));
  }

  /// Creates a snapshot from a URL query string.
  ///
  /// Parses the `sort` parameter with format `id:order,id:order`.
  factory SortSnapshot.fromQueryString(String queryString) {
    if (queryString.isEmpty) return const SortSnapshot.empty();

    final sortValue = rawQueryParameters(queryString)['sort'];
    if (sortValue == null || sortValue.isEmpty) {
      return const SortSnapshot.empty();
    }

    final entries = <SortEntry>[];
    final pairs = sortValue.split(',');
    for (final pair in pairs) {
      final parts = pair.split(':');
      final id = decodeQueryPart(parts[0]);
      if (id == null) continue;
      final orderCode = parts.length > 1 ? parts[1] : 'asc';
      final order = SortEntry._parseOrder(orderCode);
      entries.add(SortEntry(id: id, order: order));
    }

    return SortSnapshot._(List.unmodifiable(entries));
  }

  final List<SortEntry> _entries;

  /// Returns all sort entries in this snapshot.
  ///
  /// Entries are ordered by priority (first is primary sort).
  List<SortEntry> get entries => _entries;

  /// Whether this snapshot has any sorts.
  bool get isEmpty => _entries.isEmpty;

  /// Whether this snapshot has sorts.
  bool get isNotEmpty => _entries.isNotEmpty;

  /// The number of sorts in this snapshot.
  int get length => _entries.length;

  /// Converts this snapshot to a JSON-serializable map.
  ///
  /// The resulting map can be encoded with `jsonEncode` and stored or
  /// transmitted.
  Map<String, dynamic> toJson() {
    return {
      'sorts': _entries.map((e) => e.toJson()).toList(),
    };
  }

  /// Converts this snapshot to a URL query string.
  ///
  /// Format: `sort={id}:{order},{id}:{order}`
  ///
  /// Values are URL-encoded. Empty sorts are omitted.
  String toQueryString() {
    if (_entries.isEmpty) return '';

    final sortParts = _entries.map(
      (e) => '${Uri.encodeComponent(e.id)}:${e.order.code}',
    );
    return 'sort=${sortParts.join(',')}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SortSnapshot) return false;
    if (_entries.length != other._entries.length) return false;
    for (var i = 0; i < _entries.length; i++) {
      if (_entries[i] != other._entries[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_entries);

  @override
  String toString() => 'SortSnapshot($_entries)';
}

// =============================================================================
// Sort Criteria (Serializable)
// =============================================================================

/// {@template mz_collection.sort_criteria}
/// A serializable sort criterion for page requests.
///
/// Represents a sort field's ID and order without coupling to the
/// `SortOption` class.
///
/// ## Query Parameter Format
///
/// {@tool snippet}
/// Converting to query parameters:
///
/// ```dart
/// final criteria = SortCriteria(id: 'name', order: SortOrder.ascending);
/// final part = criteria.toQueryParam();
/// // Result: 'name:asc'
///
/// // A list of sorts:
/// final params = SortCriteria.listToQueryParams([
///   SortCriteria(id: 'priority', order: SortOrder.descending),
///   SortCriteria(id: 'name', order: SortOrder.ascending),
/// ]);
/// // Result: {'sort': 'priority:desc,name:asc'}
/// ```
/// {@end-tool}
/// {@endtemplate}
@immutable
class SortCriteria {
  /// Creates a sort criterion.
  const SortCriteria({required this.id, required this.order});

  /// Creates an ascending sort criterion.
  const SortCriteria.ascending(this.id) : order = SortOrder.ascending;

  /// Creates a descending sort criterion.
  const SortCriteria.descending(this.id) : order = SortOrder.descending;

  /// Creates a criterion from a JSON map.
  factory SortCriteria.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {'id': final String id, 'order': final String orderCode} => SortCriteria(
        id: id,
        order: SortOrder.values.firstWhere(
          (o) => o.code == orderCode,
          orElse: () => SortOrder.none,
        ),
      ),
      _ => throw FormatException('Invalid SortCriteria JSON: $json'),
    };
  }

  /// Creates a list of sort criteria from query parameters.
  ///
  /// Parses the `sort=field1:asc,field2:desc` format. The direction follows
  /// the last `:`, so an id may itself contain `:`; empty parts are skipped
  /// and an unknown direction reads as ascending.
  static List<SortCriteria> fromQueryParams(Map<String, String> params) {
    final sort = params['sort'];
    if (sort == null || sort.isEmpty) return [];
    return [
      for (final part in sort.split(',')) ?_fromQueryPart(part.trim()),
    ];
  }

  static SortCriteria? _fromQueryPart(String part) {
    final colon = part.lastIndexOf(':');
    final id = colon < 0 ? part : part.substring(0, colon);
    if (id.isEmpty) return null;
    final code = colon < 0 ? null : part.substring(colon + 1);
    final order = SortOrder.values.firstWhere(
      (o) => o.code == code,
      orElse: () => SortOrder.ascending,
    );
    return SortCriteria(id: id, order: order);
  }

  /// Converts multiple criteria to query parameters.
  ///
  /// Format: `sort=field1:asc,field2:desc`
  static Map<String, String> listToQueryParams(List<SortCriteria> criteria) {
    final active = criteria.where((c) => c.isActive).toList();
    if (active.isEmpty) return {};
    return {'sort': active.map((c) => c.toQueryParam()).join(',')};
  }

  /// The sort field identifier.
  final String id;

  /// The sort order.
  final SortOrder order;

  /// Whether this is an active sort (not none).
  bool get isActive => order != SortOrder.none;

  /// Converts this criterion to query parameter format.
  ///
  /// Format: `id:asc` or `id:desc`
  String toQueryParam() => '$id:${order.code}';

  /// Converts this criterion to a JSON-compatible map.
  Map<String, dynamic> toJson() => {'id': id, 'order': order.code};

  @override
  String toString() => 'SortCriteria($id: ${order.code})';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SortCriteria && id == other.id && order == other.order;

  @override
  int get hashCode => Object.hash(id, order);
}
