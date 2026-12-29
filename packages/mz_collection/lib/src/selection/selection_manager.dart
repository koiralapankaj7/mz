// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// {@template mz_collection.selection_manager_library}
/// A pure Dart selection management system with flat storage and optional
/// scopes.
///
/// ## Why This Design?
///
/// Traditional selection managers store selections by group key. This breaks
/// when UI grouping changes dynamically (e.g., user switches from grouping
/// by "Status" to "Priority"). Selections tied to old group keys become stale.
///
/// This manager uses **flat storage** as the source of truth:
/// - Selections persist across regrouping
/// - Consumer provides current group membership at query time
/// - Optional scopes for truly independent selection sets (tabs, etc.)
///
/// ## Key Features
///
/// ```text
/// ┌───────────────────────────┬──────────────────────────────────────┐
/// │          Feature          │            Description               │
/// ├───────────────────────────┼──────────────────────────────────────┤
/// │ Flat storage              │ Selections stored by key, not group  │
/// │ Query-time grouping       │ Pass keys[] to get group state       │
/// │ Optional scopes           │ Independent selection sets (tabs)    │
/// │ Tri-state aggregation     │ none/partial/all for checkbox UI     │
/// │ O(1) lookups              │ Set-based storage for fast access    │
/// │ Pure Dart ChangeListenable      │ No Flutter dependency required       │
/// └───────────────────────────┴──────────────────────────────────────┘
/// ```
///
/// ## Architecture
///
/// ```text
/// ┌───────────────────────────────────────────────────────────────────┐
/// │                      SelectionManager                             │
/// │                                                                   │
/// │  ┌─────────────────────────────────────────────────────────────┐  │
/// │  │                 scope ──► selected keys                     │  │
/// │  │                                                             │  │
/// │  │  null (default) ──► {key1, key2, key3}  // Main selections  │  │
/// │  │  'tabA' ──► {key4, key5}                // Tab A scope      │  │
/// │  │  'tabB' ──► {key1, key6}                // Tab B scope      │  │
/// │  └─────────────────────────────────────────────────────────────┘  │
/// │                                                                   │
/// │  Query-time grouping (consumer provides keys):                    │
/// │  ┌─────────────────────────────────────────────────────────────┐  │
/// │  │  stateOf(['key1', 'key2', 'key3'])  // "Active" group       │  │
/// │  │  stateOf(['key1', 'key4'])          // "High Priority"      │  │
/// │  │                                                             │  │
/// │  │  Same keys, different groupings - selections persist!       │  │
/// │  └─────────────────────────────────────────────────────────────┘  │
/// └───────────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Basic Usage (Flat Storage)
///
/// Selections persist across dynamic regrouping:
///
/// ```dart
/// final selection = SelectionManager();
///
/// // Select items (stored flat)
/// selection.select('task1');
/// selection.select('task2');
/// selection.select('task3');
///
/// // Query by current grouping (user grouped by Status)
/// final activeItems = ['task1', 'task2', 'task4', 'task5'];
/// final completedItems = ['task3', 'task6'];
///
/// selection.stateOf(activeItems);     // partial (2 of 4)
/// selection.stateOf(completedItems);  // partial (1 of 2)
///
/// // User changes grouping to Priority
/// final highPriority = ['task1', 'task3'];
/// final lowPriority = ['task2', 'task4', 'task5', 'task6'];
///
/// // Same selections, different grouping - still works!
/// selection.stateOf(highPriority);    // all (2 of 2)
/// selection.stateOf(lowPriority);     // partial (1 of 4)
/// ```
///
/// ## Scoped Selections (Independent Sets)
///
/// Scopes provide independent selection sets:
///
/// ```dart
/// final selection = SelectionManager();
///
/// // Tab A has its own selections
/// selection.select('item1', scope: 'tabA');
/// selection.select('item2', scope: 'tabA');
///
/// // Tab B has independent selections
/// selection.select('item1', scope: 'tabB');  // Same item, different scope
/// selection.select('item3', scope: 'tabB');
///
/// // Query within scope
/// selection.isSelected('item1', scope: 'tabA');  // true
/// selection.isSelected('item1', scope: 'tabB');  // true
/// selection.isSelected('item2', scope: 'tabB');  // false
///
/// // Clear only Tab A
/// selection.clear(scope: 'tabA');
/// selection.isSelected('item1', scope: 'tabB');  // still true
/// ```
///
/// ## Tree Aggregation
///
/// For tree structures, flatten to get all keys:
///
/// ```dart
/// final selection = SelectionManager();
///
/// // Select some files
/// selection.select('src/main.dart');
/// selection.select('src/utils.dart');
///
/// // Get all files in a folder (consumer knows the tree)
/// final filesInSrc = ['src/main.dart', 'src/utils.dart', 'src/app.dart'];
///
/// selection.stateOf(filesInSrc);  // partial (2 of 3)
///
/// // For nested folders, flatten the tree
/// final allFilesInProject = getAllFilesRecursively('project');
/// selection.stateOf(allFilesInProject);
/// ```
///
/// See also:
///
/// * [SelectionState], which represents the tri-state checkbox selection enum.
/// * [Tristate], which specifies set, clear, or toggle selection operations.
/// {@endtemplate}
library;

import 'dart:collection';

import 'package:meta/meta.dart';

import '../core/core.dart';
import '../core/query_string.dart';

export '../core/core.dart'
    show ChangeListenable, ChangeListener, TriStateX, Tristate;

/// {@template mz_collection.selection_state}
/// Represents the aggregated selection state of a set of items.
///
/// Used for checkbox tri-state UI where a parent's checkbox should
/// reflect the selection state of its children.
///
/// ```text
/// ┌─────────────────────────────────────────────────────────────────┐
/// │                    SelectionState Values                        │
/// │                                                                 │
/// │  ┌─────────┐  ┌─────────┐  ┌─────────┐                          │
/// │  │  none   │  │ partial │  │   all   │                          │
/// │  │   [ ]   │  │   [-]   │  │   [✓]   │                          │
/// │  │         │  │         │  │         │                          │
/// │  │ 0 of N  │  │ K of N  │  │ N of N  │                          │
/// │  │selected │  │selected │  │selected │                          │
/// │  └─────────┘  └─────────┘  └─────────┘                          │
/// └─────────────────────────────────────────────────────────────────┘
/// ```
/// {@endtemplate}
enum SelectionState {
  /// No items are selected.
  none,

  /// Some but not all items are selected.
  partial,

  /// All items are selected.
  all,
}

/// {@template mz_collection.children_of_callback}
/// Returns the child keys for a given key.
///
/// Used for tree traversal operations.
/// {@endtemplate}
typedef ChildrenOf = Iterable<String> Function(String key);

/// {@template mz_collection.selection_manager}
/// Manages selection state with flat storage and optional scopes.
///
/// ## Design Principles
///
/// 1. **Flat Storage** - Selections stored by key, not by group
/// 2. **Query-Time Grouping** - Consumer provides keys for group queries
/// 3. **Optional Scopes** - Independent selection sets when needed
/// 4. **Persist Across Regrouping** - Selections survive UI grouping changes
///
/// ## Storage Model
///
/// ```text
/// ┌─────────────────────────────────────────────────────────────────┐
/// │                  Scope-Based Storage                            │
/// │                                                                 │
/// │  ┌──────────────────────────────────────────────────────────┐   │
/// │  │  null (default scope)                                    │   │
/// │  │    └── {key1, key2, key3}                                │   │
/// │  │                                                          │   │
/// │  │  'tabA' (custom scope)                                   │   │
/// │  │    └── {key4, key5}                                      │   │
/// │  │                                                          │   │
/// │  │  'tabB' (custom scope)                                   │   │
/// │  │    └── {key1, key6}  // key1 can be in multiple scopes   │   │
/// │  └──────────────────────────────────────────────────────────┘   │
/// └─────────────────────────────────────────────────────────────────┘
/// ```
///
/// ## Scope vs Group
///
/// - **Scope**: Isolation mechanism for independent selection sets
/// - **Group**: UI presentation that changes dynamically
///
/// Scopes are stable (tabs, sections). Groups are fluid (sort/filter).
///
/// ## All, and all but a few
///
/// A scope selects its keys, or every row of the query, loaded or not, but a
/// few ([selectAllExcept], [isInverted]). An item that comes later belongs to
/// the second only.
///
/// ## Items
///
/// A key goes with its item when the collection no longer holds that. A key
/// selected together with its item ([select]) belongs to whoever gave the item:
/// it stays whatever becomes of the rows, and [itemOf] gives the item. So a
/// dropdown shows what was picked while its app lists other options.
/// {@endtemplate}
class SelectionManager with ChangeListenable {
  /// Creates a selection manager with flat storage.
  SelectionManager();

  // By scope; the null key is the default scope. A scope exists only while it
  // selects something.
  final Map<Object?, _Ticks> _byScope = {};

  // The items the selection keeps itself, by key, each selected in some scope.
  // The keeper is who it is kept for: the app that gave it, a collection that
  // no longer held it, or null once that collection has gone.
  final Map<String, ({Object? item, Object? keeper})> _items = {};

  static const Object _app = Object();

  // Active rekey operations whose in-flight remove/insert lifecycle hooks for
  // `(oldKey, newKey)` are deferred and discarded once the rekey succeeds.
  final List<_RekeyGuard> _rekeyGuards = [];

  _RekeyGuard? _rekeyGuardFor(HeldItems held, String key) {
    for (var i = _rekeyGuards.length - 1; i >= 0; i--) {
      final guard = _rekeyGuards[i];
      if (guard.held == held && guard.matches(key)) return guard;
    }
    return null;
  }

  _RekeyGuard? _rekeyGuardForKey(String key) {
    for (var i = _rekeyGuards.length - 1; i >= 0; i--) {
      final guard = _rekeyGuards[i];
      if (guard.matches(key)) return guard;
    }
    return null;
  }

  /// Number of lifecycle callbacks currently deferred by the active rekey
  /// guard for [held], or `0` if none is active.
  @internal
  int rekeyDeferredCount(HeldItems held) {
    for (var i = _rekeyGuards.length - 1; i >= 0; i--) {
      if (_rekeyGuards[i].held == held) {
        return _rekeyGuards[i].deferred.length;
      }
    }
    return 0;
  }

  /// Discards deferred lifecycle callbacks recorded for [held] at or after
  /// [count] (used when rolling back a transient insert whose overlay hid it).
  @internal
  void truncateRekeyDeferred(HeldItems held, int count) {
    for (var i = _rekeyGuards.length - 1; i >= 0; i--) {
      final guard = _rekeyGuards[i];
      if (guard.held == held) {
        if (count < guard.deferred.length) {
          guard.deferred.length = count;
        }
        return;
      }
    }
  }

  int _version = 0;

  /// A number bumped once by every change to any scope's selection (also
  /// by [removeKeys] with `notify: false`); a call that changes nothing
  /// leaves it as it was.
  ///
  /// Readers cache answers derived from the selection against it (such as
  /// selected counts per section).
  int get version => _version;

  /// The keys the change that made the current [version] selected and
  /// deselected, or `null` when that change is not described key by key: a
  /// "select all" ([selectAllExcept]) and the end of one, [clearAll] over
  /// several scopes, [removeKeys], [restoreState], and items that joined or
  /// left a collection.
  ///
  /// A reader that mirrors the selection elsewhere (a table's row
  /// selection) applies it in O(changed) when the last version it saw is
  /// `version - 1`, and reads the whole selection otherwise.
  SelectionChange? get lastChange => _lastChange;
  SelectionChange? _lastChange;

  // Records change, increments version, and optionally notifies listeners.
  void _changed(SelectionChange? change, {bool notify = true}) {
    _version++;
    _lastChange = change;
    if (notify) notifyChanged();
  }

  // Drops the scopes that select nothing any more, and the kept items of
  // [keys] (of any key without them) that no scope selects.
  void _tidy([Iterable<String>? keys]) {
    _byScope.removeWhere((_, ticks) => ticks.isEmpty);
    if (_items.isEmpty) return;
    for (final key in keys ?? _items.keys.toList()) {
      if (_items.containsKey(key) && !_isSelectedAnywhere(key)) {
        _items.remove(key);
      }
    }
  }

  bool _isSelectedAnywhere(String key) =>
      _byScope.values.any((ticks) => ticks.contains(key));

  // ===========================================================================
  // Selection Operations
  // ===========================================================================

  /// {@template mz_collection.selection_manager_select}
  /// Modifies the selection state of [key].
  ///
  /// The [scope] parameter specifies which selection set to use.
  /// If `null`, uses the default scope.
  ///
  /// The [state] parameter controls the operation:
  /// - [Tristate.yes] - Select the key
  /// - [Tristate.no] - Deselect the key
  /// - [Tristate.toggle] - Toggle current state (default)
  ///
  /// With an [item], the selection keeps the item of [key] as long as the key
  /// is selected ([itemOf]), and the key stays selected when a collection loses
  /// the item: when it is replaced by others, cleared or deleted.
  ///
  /// Returns the new selection state of the key.
  ///
  /// ```dart
  /// selection.select('item1');                          // Toggle in default
  /// selection.select('item2', state: Tristate.yes);     // Force select
  /// selection.select('item3', scope: 'tabA');           // Toggle in tabA
  /// ```
  /// {@endtemplate}
  bool select(
    String key, {
    Object? item,
    Object? scope,
    Tristate state = Tristate.toggle,
  }) {
    ensureActive();
    final wasSelected = isSelected(key, scope: scope);

    final shouldSelect = switch (state) {
      Tristate.yes => true,
      Tristate.no => false,
      Tristate.toggle => !wasSelected,
    };

    if (shouldSelect && item != null) {
      _items[key] = (item: item, keeper: _app);
    }
    if (shouldSelect == wasSelected) return wasSelected;
    _ticksOf(scope).set(key, selected: shouldSelect);
    if (!shouldSelect) _tidy([key]);

    _changed(
      shouldSelect
          ? SelectionChange(scope: scope, selected: [key])
          : SelectionChange(scope: scope, deselected: [key]),
    );
    return shouldSelect;
  }

  _Ticks _ticksOf(Object? scope) =>
      _byScope.putIfAbsent(scope, () => _Ticks(<String>{}));

  /// {@template mz_collection.selection_manager_select_all}
  /// Selects or deselects all [keys].
  ///
  /// The [state] parameter controls the operation:
  /// - [Tristate.yes] - Select all keys (default)
  /// - [Tristate.no] - Deselect all keys
  /// - [Tristate.toggle] - Toggle each key individually
  ///
  /// Notifies listeners once after all changes.
  ///
  /// ```dart
  /// selection.selectAll(['a', 'b', 'c']);                    // Select all
  /// selection.selectAll(['a', 'b'], state: Tristate.no);     // Deselect
  /// selection.selectAll(['a', 'b'], scope: 'tabA');          // In scope
  /// ```
  /// {@endtemplate}
  void selectAll(
    Iterable<String> keys, {
    Object? scope,
    Tristate state = Tristate.yes,
  }) {
    ensureActive();
    final keyList = keys is List<String> ? keys : keys.toList(growable: false);
    final selected = <String>{};
    final deselected = <String>{};
    final ticks = _ticksOf(scope);

    for (final key in keyList) {
      final wasSelected = ticks.contains(key);

      final shouldSelect = switch (state) {
        Tristate.yes => true,
        Tristate.no => false,
        Tristate.toggle => !wasSelected,
      };

      if (shouldSelect != wasSelected) {
        ticks.set(key, selected: shouldSelect);
        if (shouldSelect) {
          if (!deselected.remove(key)) selected.add(key);
        } else {
          if (!selected.remove(key)) deselected.add(key);
        }
      }
    }

    _tidy(deselected);
    if (selected.isNotEmpty || deselected.isNotEmpty) {
      _changed(
        SelectionChange(
          scope: scope,
          selected: selected.toList(),
          deselected: deselected.toList(),
        ),
      );
    }
  }

  /// {@template mz_collection.selection_manager_is_selected}
  /// Returns whether [key] is selected.
  ///
  /// If [scope] is provided, checks within that scope.
  /// If [scope] is `null`, checks the default scope.
  /// {@endtemplate}
  bool isSelected(String key, {Object? scope}) =>
      _byScope[scope]?.contains(key) ?? false;

  /// The item the selection keeps for the selected [key], or `null` when it
  /// was given none ([select]).
  ///
  /// The collection's own item, where it holds one, is the newer of the two.
  Object? itemOf(String key) => _items[key]?.item;

  /// Selects every row of the query in [scope], also rows not loaded yet,
  /// except [except]: "select all" over a collection that is not all in
  /// memory.
  ///
  /// The scope is then inverted ([isInverted]): it keeps the keys left out
  /// ([excludedKeys]) instead of the selected ones, [select] and
  /// [selectAll] add and remove exceptions, and [isSelected], [countIn],
  /// [selectedIn] and [stateOf] answer as usual. Its selected keys cannot
  /// be listed ([allSelectedIn], [selectedKeys], [countAllIn], [count] and
  /// [allSelected] throw a [StateError]); count them with [selectedCount].
  /// [clear] ends the inversion, and so does another query: a collection
  /// whose remote filter changes clears the inverted scopes.
  void selectAllExcept({Iterable<String> except = const [], Object? scope}) {
    ensureActive();
    final excluded = except.toSet();
    if (_byScope[scope] case final ticks? when ticks.isQuery) {
      if (_sameKeys(ticks.keys, excluded)) return;
    }
    _byScope[scope] = _Ticks(excluded, leavesOut: true);
    _changed(null);
  }

  /// Returns whether [scope] selects every row of the query, loaded or not,
  /// except its [excludedKeys] ([selectAllExcept]).
  bool isInverted({Object? scope}) => _byScope[scope]?.isQuery ?? false;

  /// The keys an inverted [scope] leaves out; none for another scope.
  Set<String> excludedKeys({Object? scope}) => switch (_byScope[scope]) {
    final ticks? when ticks.isQuery => Set.unmodifiable(ticks.keys),
    _ => const {},
  };

  /// The keys [scope] leaves out of the items of [held], where it keeps those
  /// instead of the selected ones; `null` where it does not, or keeps the ones
  /// left out of the items of another collection.
  @internal
  Set<String>? keysLeftOutOf(HeldItems held, {Object? scope}) =>
      switch (_byScope[scope]) {
        final ticks? when ticks.isQuery || ticks.isHeldBy(held) =>
          Set.unmodifiable(ticks.keys),
        _ => null,
      };

  /// How many keys [scope] selects out of [total] keys: [total] less the
  /// excluded ones in an inverted scope ([selectAllExcept]).
  int selectedCount({required int total, Object? scope}) {
    RangeError.checkNotNegative(total, 'total');
    final ticks = _byScope[scope];
    if (ticks == null) return 0;
    if (!ticks.isQuery) return ticks.length;
    final remaining = total - ticks.keys.length;
    return remaining < 0 ? 0 : remaining;
  }

  static bool _sameKeys(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  // The ticks of [scope], throwing when their keys cannot be listed.
  _Ticks? _listable(Object? scope) {
    final ticks = _byScope[scope];
    if (ticks?.isQuery ?? false) {
      throw StateError(
        'Scope $scope selects every key but its excluded keys '
        '(selectAllExcept): its selected keys cannot be listed.',
      );
    }
    return ticks;
  }

  /// {@template mz_collection.selection_manager_clear}
  /// Clears selections in [scope] (or the default scope when [scope] is
  /// `null`).
  ///
  /// To clear every scope at once, see [clearAll].
  /// {@endtemplate}
  void clear({Object? scope}) {
    ensureActive();
    final removed = _byScope.remove(scope);
    if (removed == null) return;
    _tidy();
    _changed(_clearedChange(scope, removed));
  }

  /// Clears all selections across all scopes.
  ///
  /// With [keepGiven] the keys selected together with their item ([select])
  /// stay: for a collection that is filled from another source, whose rows say
  /// nothing about what was given. Defaults to `false`.
  void clearAll({bool keepGiven = false}) {
    ensureActive();
    if (_byScope.isEmpty) return;
    final given = [
      if (keepGiven)
        for (final MapEntry(:key, :value) in _items.entries)
          if (value.keeper == _app) key,
    ];
    if (given.isNotEmpty) {
      var changed = false;
      _byScope.updateAll((_, ticks) {
        final left = _Ticks({
          if (!ticks.isQuery) ...given.where(ticks.contains),
        });
        changed = changed || ticks.leavesOut || left.length < ticks.length;
        return left;
      });
      if (!changed) return;
      _tidy();
      _changed(null);
      return;
    }
    final only = _byScope.length == 1 ? _byScope.entries.single : null;
    _byScope.clear();
    _items.clear();
    _changed(only == null ? null : _clearedChange(only.key, only.value));
  }

  static SelectionChange? _clearedChange(Object? scope, _Ticks ticks) =>
      ticks.leavesOut
      ? null
      : SelectionChange(scope: scope, deselected: ticks.keys);

  // ===========================================================================
  // Query Operations (Consumer provides keys)
  // ===========================================================================

  /// {@template mz_collection.selection_manager_count_in}
  /// Returns how many of the given [keys] are selected.
  ///
  /// Suited for dynamic grouping where group membership changes.
  ///
  /// ```dart
  /// final activeItems = ['task1', 'task2', 'task3'];
  /// final selectedCount = selection.countIn(activeItems);
  /// ```
  /// {@endtemplate}
  int countIn(Iterable<String> keys, {Object? scope}) {
    final ticks = _byScope[scope];
    if (ticks == null) return 0;
    // Direct loop avoids iterator allocation from .where()
    var count = 0;
    for (final k in keys) {
      if (ticks.contains(k)) count++;
    }
    return count;
  }

  /// {@template mz_collection.selection_manager_selected_in}
  /// Returns which of the given [keys] are selected.
  ///
  /// ```dart
  /// final activeItems = ['task1', 'task2', 'task3'];
  /// final selected = selection.selectedIn(activeItems);
  /// // Returns subset of activeItems that are selected
  /// ```
  /// {@endtemplate}
  Set<String> selectedIn(Iterable<String> keys, {Object? scope}) {
    final ticks = _byScope[scope];
    if (ticks == null) return const {};
    // Build result directly without intermediate where() iterator
    final result = <String>{};
    for (final k in keys) {
      if (ticks.contains(k)) result.add(k);
    }
    return result;
  }

  /// {@template mz_collection.selection_manager_state_of}
  /// Returns the selection state for the given [keys].
  ///
  /// Returns:
  /// - [SelectionState.none] if no keys are selected
  /// - [SelectionState.all] if all keys are selected
  /// - [SelectionState.partial] otherwise
  ///
  /// ```dart
  /// final activeItems = ['task1', 'task2', 'task3'];
  /// final state = selection.stateOf(activeItems);
  /// // Use for checkbox tri-state rendering
  /// ```
  /// {@endtemplate}
  SelectionState stateOf(Iterable<String> keys, {Object? scope}) {
    final ticks = _byScope[scope];
    if (ticks == null) return SelectionState.none;

    // Single pass with early exit for partial state detection
    var hasSelected = false;
    var hasUnselected = false;

    for (final k in keys) {
      if (ticks.contains(k)) {
        hasSelected = true;
      } else {
        hasUnselected = true;
      }
      // Early exit: if we have both, it's partial
      if (hasSelected && hasUnselected) {
        return SelectionState.partial;
      }
    }

    if (!hasSelected && !hasUnselected) return SelectionState.none;
    if (hasSelected && !hasUnselected) return SelectionState.all;
    return SelectionState.none;
  }

  // ===========================================================================
  // Scope-Wide Queries
  // ===========================================================================

  /// Returns all selected keys in the given [scope].
  ///
  /// If [scope] is `null`, returns selections from the default scope.
  Set<String> allSelectedIn({Object? scope}) {
    final ticks = _listable(scope);
    return ticks != null ? Set.unmodifiable(ticks.selected) : const {};
  }

  /// Returns the count of all selections in the given [scope].
  int countAllIn({Object? scope}) => _listable(scope)?.length ?? 0;

  /// The selected keys in [scope], as a live view without a copy (unlike
  /// [allSelectedIn]): it reflects later changes and must not be iterated
  /// while the selection changes.
  Iterable<String> selectedKeys({Object? scope}) {
    final ticks = _listable(scope);
    if (ticks == null) return const <String>[];
    return ticks.leavesOut
        ? ticks.selected
        : UnmodifiableSetView<String>(ticks.keys);
  }

  // ===========================================================================
  // Global Queries (All Scopes)
  // ===========================================================================

  /// Whether no items are selected in any scope.
  bool get isEmpty => _byScope.isEmpty;

  /// Whether at least one item is selected in any scope.
  bool get isNotEmpty => !isEmpty;

  /// Total selection count across all scopes.
  int get count =>
      _byScope.keys.fold(0, (sum, scope) => sum + countAllIn(scope: scope));

  /// All selected keys across all scopes.
  ///
  /// A key selected in multiple scopes appears once in the returned set.
  Set<String> get allSelected {
    final result = <String>{};
    for (final scope in _byScope.keys) {
      result.addAll(_listable(scope)!.selected);
    }
    return result;
  }

  /// All scopes that currently have selections.
  Iterable<Object?> get scopes => _byScope.keys.toSet();

  // ===========================================================================
  // Tree Operations
  // ===========================================================================

  /// {@template mz_collection.selection_manager_count_in_tree}
  /// Returns the selection count for a tree rooted at [root].
  ///
  /// The [keysIn] callback returns the selectable keys at each node.
  /// The [childrenOf] callback returns child nodes for traversal.
  ///
  /// ```dart
  /// final count = selection.countInTree(
  ///   'src',
  ///   scope: scope,
  ///   keysIn: (folder) => filesInFolder[folder] ?? [],
  ///   childrenOf: (folder) => subfolders[folder] ?? [],
  /// );
  /// ```
  /// {@endtemplate}
  int countInTree(
    String root, {
    required Iterable<String> Function(String node) keysIn,
    required ChildrenOf childrenOf,
    Object? scope,
  }) {
    var total = 0;
    final visited = <String>{root};
    final stack = <String>[root];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      total += countIn(keysIn(node), scope: scope);
      for (final child in childrenOf(node)) {
        if (visited.add(child)) stack.add(child);
      }
    }
    return total;
  }

  /// {@template mz_collection.selection_manager_state_of_tree}
  /// Returns the selection state for a tree rooted at [root].
  ///
  /// The [totalKeys] parameter is the total number of selectable keys
  /// in the entire subtree.
  ///
  /// ```dart
  /// final state = selection.stateOfTree(
  ///   'src',
  ///   totalKeys: 50,
  ///   scope: scope,
  ///   keysIn: (folder) => filesInFolder[folder] ?? [],
  ///   childrenOf: (folder) => subfolders[folder] ?? [],
  /// );
  /// ```
  /// {@endtemplate}
  SelectionState stateOfTree(
    String root, {
    required int totalKeys,
    required Iterable<String> Function(String node) keysIn,
    required ChildrenOf childrenOf,
    Object? scope,
  }) {
    if (totalKeys <= 0) return SelectionState.none;

    final ticks = _byScope[scope];
    if (ticks == null) return SelectionState.none;

    var hasSelected = false;
    var hasUnselected = false;
    var selectedCount = 0;

    final visited = <String>{root};
    final stack = <String>[root];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      for (final k in keysIn(node)) {
        if (ticks.contains(k)) {
          hasSelected = true;
          selectedCount++;
        } else {
          hasUnselected = true;
        }
        if (hasSelected && hasUnselected) {
          return SelectionState.partial;
        }
      }
      for (final child in childrenOf(node)) {
        if (visited.add(child)) stack.add(child);
      }
    }

    if (selectedCount == 0) return SelectionState.none;
    if (selectedCount >= totalKeys) return SelectionState.all;
    return SelectionState.partial;
  }

  // ===========================================================================
  // Lifecycle
  // ===========================================================================

  /// Clears all selection scopes, kept items, and last-change state, and
  /// removes all listeners from this manager without permanently closing it.
  ///
  /// For terminal disposal that rejects subsequent writes and listener
  /// registrations, call [close].
  @override
  void dispose() {
    _byScope.clear();
    _items.clear();
    _lastChange = null;
    super.dispose();
  }

  @override
  String toString() {
    final inverted = _byScope.values.where((ticks) => ticks.isQuery).length;
    return inverted == 0
        ? 'SelectionManager(scopes: ${_byScope.length}, selected: $count)'
        : 'SelectionManager(scopes: ${_byScope.length}, '
              'inverted: $inverted)';
  }

  // ===========================================================================
  // Deleted and replaced items
  // ===========================================================================

  /// Removes a single retired entity [key] from every scope, preserving other
  /// selections.
  void removeKey(String key, {bool notify = true}) =>
      removeKeys([key], notify: notify);

  /// Removes retired entity keys from every scope, preserving other selections.
  ///
  /// This is for deleted items: a kept item ([itemOf]) goes too, and so does
  /// the exception of an inverted scope.
  void removeKeys(Iterable<String> keys, {bool notify = true}) {
    ensureActive();
    if (_byScope.isEmpty) return;
    final retired = keys.toList(growable: false);
    var changed = false;
    for (final ticks in _byScope.values) {
      for (final key in retired) {
        if (ticks.isQuery) {
          changed = ticks.keys.remove(key) || changed;
        } else if (ticks.contains(key)) {
          ticks.set(key, selected: false);
          changed = true;
        }
      }
    }
    if (!changed) return;
    _tidy(retired);
    _changed(null, notify: notify);
  }

  /// Follows a collection whose items with [keys] were deleted, held or not.
  ///
  /// Their keys go too, but for those the app gave the item of.
  @internal
  void itemsDeleted(Iterable<String> keys, {required bool notify}) {
    ensureActive();
    if (_byScope.isEmpty) return;
    var active = keys;
    if (_rekeyGuards.isNotEmpty) {
      List<String>? remaining;
      Map<_RekeyGuard, List<String>>? suppressedByGuard;
      for (final key in keys) {
        final guard = _rekeyGuardForKey(key);
        if (guard != null) {
          ((suppressedByGuard ??= {})[guard] ??= []).add(key);
        } else {
          (remaining ??= []).add(key);
        }
      }
      if (suppressedByGuard != null) {
        suppressedByGuard.forEach((guard, suppressed) {
          guard.deferred.add(() => itemsDeleted(suppressed, notify: notify));
        });
        if (remaining == null) return;
        active = remaining;
      }
    }
    removeKeys([
      for (final key in active)
        if (_items[key]?.keeper != _app) key,
    ], notify: notify);
  }

  /// Selects the items of [held] but [except], next to the keys selected
  /// before.
  ///
  /// It is kept as the keys left out, so a "select all" costs what it leaves
  /// out; [itemsJoined] and [itemsLeft] keep that exact while the items
  /// change.
  @internal
  void selectHeld(
    HeldItems held, {
    Iterable<String> except = const [],
    Object? scope,
  }) {
    ensureActive();
    final items = held();
    final before = _byScope[scope];
    if (before != null &&
        !before.isHeldBy(held) &&
        (before.leavesOut || !before.keys.every(items.containsKey))) {
      // The keys of other items stay: only a list of keys holds both.
      final left = except.toSet();
      selectAll([
        for (final key in items.keys)
          if (!left.contains(key)) key,
      ], scope: scope);
      return;
    }
    final ticks = _Ticks(
      {
        for (final key in except)
          if (!(before?.contains(key) ?? false)) key,
      },
      leavesOut: true,
      held: held,
    );
    if (ticks.length == (before?.length ?? 0)) return;
    _byScope[scope] = ticks;
    _changed(null);
  }

  /// Follows a collection that now holds the items of [keys] too: none of
  /// them was there to be selected.
  @internal
  void itemsJoined(HeldItems held, Iterable<String> keys) {
    if (_byScope.isEmpty) return;
    var active = keys is List<String> ? keys : keys.toList(growable: false);
    if (active.isEmpty) return;
    if (_rekeyGuards.isNotEmpty) {
      List<String>? remaining;
      Map<_RekeyGuard, List<String>>? suppressedByGuard;
      for (final key in active) {
        final guard = _rekeyGuardFor(held, key);
        if (guard != null) {
          ((suppressedByGuard ??= {})[guard] ??= []).add(key);
        } else {
          (remaining ??= []).add(key);
        }
      }
      if (suppressedByGuard != null) {
        suppressedByGuard.forEach((guard, suppressed) {
          guard.deferred.add(() => itemsJoined(held, suppressed));
        });
        if (remaining == null) return;
        active = remaining;
      }
    }
    var joined = false;
    for (final ticks in _byScope.values) {
      if (!ticks.isHeldBy(held)) continue;
      ticks.keys.addAll(active);
      joined = true;
    }
    if (joined) _changed(null, notify: false);
  }

  /// Follows a collection that no longer holds [items], by key.
  ///
  /// Their keys go too, but for those the selection keeps an item of for the
  /// app or for another collection; with [keep] it keeps the items of all of
  /// them. A key left out of every row of the query stays out: its row may come
  /// again.
  @internal
  void itemsLeft(
    HeldItems held,
    Map<String, Object?> items, {
    bool keep = false,
  }) {
    if (items.isEmpty || _byScope.isEmpty) return;
    var active = items;
    if (_rekeyGuards.isNotEmpty) {
      Map<String, Object?>? remaining;
      Map<_RekeyGuard, Map<String, Object?>>? suppressedByGuard;
      for (final entry in items.entries) {
        final guard = _rekeyGuardFor(held, entry.key);
        if (guard != null) {
          ((suppressedByGuard ??= {})[guard] ??= {})[entry.key] = entry.value;
        } else {
          (remaining ??= {})[entry.key] = entry.value;
        }
      }
      if (suppressedByGuard != null) {
        suppressedByGuard.forEach((guard, suppressed) {
          guard.deferred.add(() => itemsLeft(held, suppressed, keep: keep));
        });
        if (remaining == null) return;
        active = remaining;
      }
    }
    var changed = false;
    for (final ticks in _byScope.values) {
      if (ticks.isQuery) continue;
      final isOwn = ticks.isHeldBy(held);
      final selected = [
        for (final key in active.keys)
          // [held] is without them by now, so its own scope cannot say: there
          // a key that was not left out was selected.
          if (isOwn ? !ticks.keys.remove(key) : ticks.contains(key)) key,
      ];
      for (final key in selected) {
        final keeper = _items[key]?.keeper;
        if (keep) {
          _items[key] = (
            item: active[key],
            keeper: keeper == _app ? _app : held,
          );
        }
        // An item kept for [held] had come back, or it could not go again.
        final stays = keep || keeper != null && keeper != held;
        if (stays || !isOwn) ticks.set(key, selected: stays);
        // A scope of its own that keeps a key lists them all from now on.
        if (isOwn || !stays) changed = true;
      }
    }
    if (!changed) return;
    _tidy(active.keys);
    _changed(null, notify: false);
  }

  /// Follows a collection ([held]) in which [edit] puts [item], keyed [newKey],
  /// in the place of the one keyed [key].
  ///
  /// It is selected where that one was, or where the one was that had its key
  /// before, if the collection [hasNew]. Held-items inverted scopes owned by
  /// other collections are left untouched. Returns what [edit] does: `false`
  /// when the item is not there.
  @internal
  bool rekey(
    HeldItems held,
    String key,
    String newKey,
    Object? item,
    bool Function() edit, {
    required bool hasNew,
  }) {
    if (isEmpty) return edit();
    final selected = <Object?, bool>{};
    var hadExcludedOld = false;
    for (final MapEntry(key: scope, value: ticks) in _byScope.entries) {
      if (ticks.leavesOut && !ticks.isQuery && !ticks.isHeldBy(held)) continue;
      if (ticks.leavesOut && ticks.keys.contains(key)) {
        hadExcludedOld = true;
      }
      selected[scope] =
          ticks.contains(key) ||
          (hasNew || !ticks.isQuery) && ticks.contains(newKey);
    }
    final kept = _items[key] ?? _items[newKey];
    final guard = _RekeyGuard(held, key, newKey);
    _rekeyGuards.add(guard);
    var succeeded = false;
    try {
      succeeded = edit();
    } finally {
      _rekeyGuards.removeLast();
      if (!succeeded && !isDisposed) {
        for (final replay in guard.deferred) {
          replay();
        }
      }
    }
    if (!succeeded || isDisposed) return succeeded;
    var changed = hadExcludedOld;
    var hasSelected = false;
    selected.forEach((scope, isSelected) {
      if (isSelected) hasSelected = true;
      if (!isSelected && !_byScope.containsKey(scope)) return;
      final ticks = _ticksOf(scope);
      if (ticks.leavesOut && !ticks.isQuery && !ticks.isHeldBy(held)) return;
      final removedOld = ticks.keys.remove(key);
      final hadNew = ticks.keys.contains(newKey);
      ticks.set(newKey, selected: isSelected);
      if (ticks.isHeldBy(held) ||
          removedOld ||
          ticks.keys.contains(newKey) != hadNew) {
        changed = true;
      }
    });
    if (kept != null && hasSelected) {
      final stored = held();
      final keptItem = stored.containsKey(newKey) ? stored[newKey] : item;
      if (_items.containsKey(key) ||
          !identical(_items[newKey]?.item, keptItem)) {
        changed = true;
      }
      _items[newKey] = (item: keptItem, keeper: kept.keeper);
    }
    _tidy([key, newKey]);
    if (changed) _changed(null);
    return true;
  }

  /// Follows a collection that asks another question of its server: every row
  /// of the query before is no longer a selection.
  @internal
  void queryChanged({bool keepDefault = false, bool onlyDefault = false}) {
    final before = _byScope.length;
    _byScope.removeWhere(
      (scope, ticks) =>
          ticks.isQuery &&
          !(keepDefault && scope == null) &&
          (!onlyDefault || scope == null),
    );
    if (_byScope.length == before) return;
    _tidy();
    _changed(null);
  }

  /// Lists the keys selected among the items of [held], which goes away.
  @internal
  void release(HeldItems held) {
    var listed = false;
    for (final ticks in _byScope.values) {
      if (!ticks.isHeldBy(held)) continue;
      ticks.list();
      listed = true;
    }
    _items.updateAll(
      (_, kept) => kept.keeper == held ? (item: kept.item, keeper: null) : kept,
    );
    // [keysLeftOutOf] answers otherwise now.
    if (listed) _changed(null, notify: false);
  }

  // ===========================================================================
  // State Serialization
  // ===========================================================================

  /// Returns a [SelectionSnapshot] containing selections from the default scope
  /// that can be serialized to JSON or a query string for persistence, deep
  /// linking, or sharing.
  ///
  /// Only the default scope (`null`) is serialized. Scoped selections are
  /// considered transient UI state and are not included.
  ///
  /// Capturing and restoring selection state:
  ///
  /// ```dart
  /// // Capture current state (default scope only)
  /// final snapshot = selection.captureState();
  ///
  /// // Serialize to JSON for storage
  /// final json = snapshot.toJson();
  /// localStorage.setItem('selection', jsonEncode(json));
  ///
  /// // Or convert to URL query string
  /// final url = '/items?${snapshot.toQueryString()}';
  ///
  /// // Later, restore the state
  /// final savedJson = jsonDecode(localStorage.getItem('selection'));
  /// final restored = SelectionSnapshot.fromJson(savedJson);
  /// selection.restoreState(restored);
  /// ```
  SelectionSnapshot captureState() {
    if (isInverted()) return SelectionSnapshot.allExcept(excludedKeys());
    return SelectionSnapshot.fromKeys(allSelectedIn());
  }

  /// Restores selection state from a [SelectionSnapshot].
  ///
  /// Only restores to the default scope. Existing selections in the default
  /// scope are replaced. Scoped selections are not affected.
  ///
  /// Restoring selection state from a URL:
  ///
  /// ```dart
  /// // From URL query string
  /// final fromUrl = SelectionSnapshot.fromQueryString(
  ///   Uri.parse(url).query,
  /// );
  /// selection.restoreState(fromUrl);
  ///
  /// // From stored JSON
  /// final fromJson = SelectionSnapshot.fromJson(savedJson);
  /// selection.restoreState(fromJson);
  /// ```
  void restoreState(SelectionSnapshot snapshot) {
    ensureActive();
    if (snapshot.isEmpty) {
      clear();
      return;
    }

    _byScope[null] = _Ticks({
      ...snapshot._keys,
    }, leavesOut: snapshot.inverted);
    _tidy();
    _changed(null);
  }
}

/// The items a collection holds now, by key.
@internal
typedef HeldItems = Map<String, Object?> Function();

/// Suppresses in-flight lifecycle hooks for the two keys being rekeyed while
/// [SelectionManager.rekey]'s `edit()` callback runs.
final class _RekeyGuard {
  _RekeyGuard(this.held, this.oldKey, this.newKey);

  final HeldItems held;
  final String oldKey;
  final String newKey;
  final List<void Function()> deferred = [];

  bool matches(String key) => key == oldKey || key == newKey;
}

/// What one scope of a [SelectionManager] selects.
final class _Ticks {
  _Ticks(this.keys, {this.leavesOut = false, HeldItems? held}) : _held = held;

  /// The selected keys, or with [leavesOut] the ones not selected.
  Set<String> keys;

  /// Whether everything is selected but [keys]: the items held, or every row
  /// of the query ([isQuery]).
  bool leavesOut;

  // What [keys] are left out of; null for every row of the query.
  HeldItems? _held;

  /// Whether this is every row of the query, loaded or not, but [keys].
  bool get isQuery => leavesOut && _held == null;

  /// Whether this is every item of [held] but [keys].
  bool isHeldBy(HeldItems held) => _held == held;

  bool contains(String key) => leavesOut
      ? !keys.contains(key) && (_held?.call().containsKey(key) ?? true)
      : keys.contains(key);

  /// The selected keys, but for [isQuery].
  Iterable<String> get selected =>
      leavesOut ? _held!().keys.where((key) => !keys.contains(key)) : keys;

  /// How many keys are selected, but for [isQuery].
  int get length => leavesOut ? _held!().length - keys.length : keys.length;

  bool get isEmpty => !isQuery && length == 0;

  void set(String key, {required bool selected}) {
    if (_held != null && !_held!().containsKey(key)) {
      if (!selected) return;
      list();
    }
    if (selected != leavesOut) {
      keys.add(key);
    } else {
      keys.remove(key);
    }
  }

  /// Keeps the selected keys themselves from now on.
  void list() {
    keys = {...selected};
    leavesOut = false;
    _held = null;
  }
}

/// The keys one change of a [SelectionManager] selected and deselected in
/// one [scope] ([SelectionManager.lastChange]).
@immutable
final class SelectionChange {
  /// Creates a description of a change in [scope].
  const SelectionChange({
    required this.scope,
    this.selected = const [],
    this.deselected = const [],
  });

  /// The scope the change was made in (`null` for the default scope).
  final Object? scope;

  /// The keys the change selected, each once.
  final Iterable<String> selected;

  /// The keys the change deselected, each once.
  final Iterable<String> deselected;

  @override
  String toString() =>
      'SelectionChange(scope: $scope, ${selected.length} selected, '
      '${deselected.length} deselected)';
}

// =============================================================================
// Selection Snapshot (Serialization)
// =============================================================================

/// {@template mz_collection.selection_snapshot}
/// Serializable snapshot of selection state for the default scope.
///
/// Supports JSON and URL query-string serialization for persistence, deep
/// linking, and restoring selection configurations. Non-default scopes are
/// treated as transient UI state (such as tabs) and are not serialized.
///
/// ## JSON Serialization
///
/// Serialize selection state to JSON:
///
/// ```dart
/// final snapshot = selection.captureState();
///
/// // To JSON
/// final json = snapshot.toJson();
/// // Result: {'keys': ['item1', 'item2', 'item3']}
///
/// // From JSON
/// final restored = SelectionSnapshot.fromJson(json);
/// ```
///
/// ## URL Query String
///
/// Serialize selection state to URL query string:
///
/// ```dart
/// final snapshot = selection.captureState();
///
/// // To query string
/// final query = snapshot.toQueryString();
/// // Result: 'selected=item1,item2,item3'
///
/// // Build URL
/// final url = '/items?$query';
///
/// // From query string
/// final restored = SelectionSnapshot.fromQueryString(query);
/// ```
///
/// See also:
///
/// * [SelectionManager.captureState], which creates a snapshot from live state.
/// * [SelectionManager.restoreState], which restores state from a snapshot.
/// {@endtemplate}
@immutable
class SelectionSnapshot {
  const SelectionSnapshot._(this._keys) : inverted = false;

  /// Creates an empty selection snapshot.
  const SelectionSnapshot.empty() : _keys = const {}, inverted = false;

  /// Creates an inverted [SelectionSnapshot] representing every key selected
  /// except [excluded] (matching [SelectionManager.selectAllExcept]).
  SelectionSnapshot.allExcept(Iterable<String> excluded)
    : _keys = Set.unmodifiable(excluded),
      inverted = true;

  /// Creates a selection snapshot from a set of keys.
  factory SelectionSnapshot.fromKeys(Set<String> keys) {
    if (keys.isEmpty) return const SelectionSnapshot.empty();
    return SelectionSnapshot._(Set.unmodifiable(keys));
  }

  /// Creates a snapshot from a JSON map.
  ///
  /// The map should have a 'keys' field with a list of key values, or
  /// `{'inverted': true, 'excluded': [...]}` for an inverted selection.
  /// Malformed values or non-string keys are skipped instead of throwing.
  factory SelectionSnapshot.fromJson(Map<String, dynamic> json) {
    if (json['inverted'] == true) {
      final excluded = json['excluded'];
      if (excluded is List) {
        return SelectionSnapshot.allExcept(excluded.whereType<String>());
      }
      return SelectionSnapshot.allExcept(const []);
    }
    final keysList = json['keys'];
    if (keysList is! List || keysList.isEmpty) {
      return const SelectionSnapshot.empty();
    }
    final keys = keysList.whereType<String>().toSet();
    if (keys.isEmpty) return const SelectionSnapshot.empty();
    return SelectionSnapshot._(Set.unmodifiable(keys));
  }

  /// Creates a snapshot from a URL query string.
  ///
  /// Parses the `selected` parameter with comma-separated keys.
  factory SelectionSnapshot.fromQueryString(String queryString) {
    if (queryString.isEmpty) return const SelectionSnapshot.empty();

    final parameters = rawQueryParameters(queryString);
    if (parameters['excluded'] case final excluded?) {
      return SelectionSnapshot.allExcept(
        excluded.isEmpty ? const [] : readQueryList(excluded).nonNulls,
      );
    }
    final selectedValue = parameters['selected'];
    if (selectedValue == null || selectedValue.isEmpty) {
      return const SelectionSnapshot.empty();
    }

    final keys = readQueryList(selectedValue).nonNulls.toSet();

    if (keys.isEmpty) return const SelectionSnapshot.empty();
    return SelectionSnapshot._(Set.unmodifiable(keys));
  }

  final Set<String> _keys;

  /// Whether every key is selected except [keys]
  /// ([SelectionSnapshot.allExcept]).
  final bool inverted;

  /// Selected keys in this snapshot, or the excluded keys when [inverted] is
  /// `true`.
  Set<String> get keys => _keys;

  /// Whether this snapshot contains no selections.
  bool get isEmpty => _keys.isEmpty && !inverted;

  /// Whether this snapshot contains at least one selection (or is inverted).
  bool get isNotEmpty => !isEmpty;

  /// Number of [keys] stored in this snapshot.
  int get length => _keys.length;

  /// Returns whether [key] is selected in this snapshot.
  bool contains(String key) => _keys.contains(key) != inverted;

  /// Converts this snapshot to a JSON-serializable map.
  ///
  /// The resulting map can be encoded with `jsonEncode` and stored or
  /// transmitted.
  ///
  Map<String, dynamic> toJson() => inverted
      ? {'inverted': true, 'excluded': _keys.toList()}
      : {'keys': _keys.toList()};

  /// Converts this snapshot to a URL query string.
  ///
  /// Format: `selected={key1},{key2},{key3}`
  ///
  /// Keys are URL-encoded. Empty selections are omitted.
  String toQueryString() {
    final encodedKeys = writeQueryList(_keys);
    if (inverted) return 'excluded=$encodedKeys';
    if (_keys.isEmpty) return '';
    return 'selected=$encodedKeys';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SelectionSnapshot) return false;
    if (inverted != other.inverted) return false;
    if (_keys.length != other._keys.length) return false;
    return _keys.containsAll(other._keys);
  }

  @override
  int get hashCode => Object.hash(inverted, Object.hashAllUnordered(_keys));

  @override
  String toString() => inverted
      ? 'SelectionSnapshot.allExcept($_keys)'
      : 'SelectionSnapshot($_keys)';
}
