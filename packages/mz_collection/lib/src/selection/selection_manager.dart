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
/// │  │           _byScope: Map<Object?, Set<String>>               │  │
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
/// │  _byScope: Map<Object?, Set<K>>                                 │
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
/// {@endtemplate}
class SelectionManager with ChangeListenable {
  /// Creates a selection manager with flat storage.
  SelectionManager();

  // Storage: scope → `Set<String>`
  //
  // The null key represents the default scope.
  //
  // In an inverted scope ([selectAllExcept]) the set holds the keys left
  // out instead.
  final Map<Object?, Set<String>> _byScope = {};

  // The scopes that select every key except the ones they hold.
  final Set<Object?> _inverted = {};

  int _version = 0;

  /// A number bumped once by every change to any scope's selection (also
  /// by [removeKeys] with `notify: false`); a call that changes nothing
  /// leaves it as it was.
  ///
  /// Readers cache answers derived from the selection against it (such as
  /// selected counts per section).
  int get version => _version;

  /// The keys the change that made the current [version] selected and
  /// deselected, or `null` when that change is not described key by key
  /// ([clearAll] over several scopes, [removeKeys], [restoreState]).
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
  /// Returns the new selection state of the key.
  ///
  /// ```dart
  /// selection.select('item1');                          // Toggle in default
  /// selection.select('item2', state: Tristate.yes);     // Force select
  /// selection.select('item3', scope: 'tabA');           // Toggle in tabA
  /// ```
  /// {@endtemplate}
  bool select(String key, {Object? scope, Tristate state = Tristate.toggle}) {
    ensureActive();
    final inverted = _inverted.contains(scope);
    final wasSelected = (_byScope[scope]?.contains(key) ?? false) != inverted;

    final shouldSelect = switch (state) {
      Tristate.yes => true,
      Tristate.no => false,
      Tristate.toggle => !wasSelected,
    };

    // A scope exists only while it holds keys.
    if (shouldSelect == wasSelected) return wasSelected;
    final set = _byScope.putIfAbsent(scope, () => <String>{});

    if (shouldSelect != inverted) {
      set.add(key);
    } else {
      set.remove(key);
      if (set.isEmpty) _byScope.remove(scope);
    }

    _changed(
      shouldSelect
          ? SelectionChange(scope: scope, selected: [key])
          : SelectionChange(scope: scope, deselected: [key]),
    );
    return shouldSelect;
  }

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
    final inverted = _inverted.contains(scope);
    final set = _byScope.putIfAbsent(scope, () => <String>{});

    for (final key in keyList) {
      final wasSelected = set.contains(key) != inverted;

      final shouldSelect = switch (state) {
        Tristate.yes => true,
        Tristate.no => false,
        Tristate.toggle => !wasSelected,
      };

      if (shouldSelect != wasSelected) {
        if (shouldSelect != inverted) {
          set.add(key);
        } else {
          set.remove(key);
        }
        if (shouldSelect) {
          if (!deselected.remove(key)) selected.add(key);
        } else {
          if (!selected.remove(key)) deselected.add(key);
        }
      }
    }

    if (set.isEmpty) _byScope.remove(scope);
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
  bool isSelected(String key, {Object? scope}) {
    return (_byScope[scope]?.contains(key) ?? false) !=
        _inverted.contains(scope);
  }

  /// Selects every key of [scope], also keys not loaded yet, except
  /// [except]: "select all" over a collection that is not all in memory.
  ///
  /// The scope is then inverted ([isInverted]): it keeps the keys left out
  /// ([excludedKeys]) instead of the selected ones, [select] and
  /// [selectAll] add and remove exceptions, and [isSelected], [countIn],
  /// [selectedIn] and [stateOf] answer as usual. Its selected keys cannot
  /// be listed ([allSelectedIn], [selectedKeys], [countAllIn], [count] and
  /// [allSelected] throw a [StateError]); count them with [selectedCount].
  /// [clear] ends the inversion.
  void selectAllExcept({Iterable<String> except = const [], Object? scope}) {
    ensureActive();
    final excluded = except.toSet();
    if (_inverted.contains(scope) && _sameKeys(_byScope[scope], excluded)) {
      return;
    }
    _inverted.add(scope);
    if (excluded.isEmpty) {
      _byScope.remove(scope);
    } else {
      _byScope[scope] = excluded;
    }
    _changed(null);
  }

  /// Returns whether [scope] selects every key except its [excludedKeys]
  /// ([selectAllExcept]).
  bool isInverted({Object? scope}) => _inverted.contains(scope);

  /// The keys an inverted [scope] leaves out; none for another scope.
  Set<String> excludedKeys({Object? scope}) => _inverted.contains(scope)
      ? Set.unmodifiable(_byScope[scope] ?? const <String>{})
      : const {};

  /// How many keys [scope] selects out of [total] keys: [total] less the
  /// excluded ones in an inverted scope ([selectAllExcept]).
  int selectedCount({required int total, Object? scope}) {
    RangeError.checkNotNegative(total, 'total');
    if (!_inverted.contains(scope)) {
      return _byScope[scope]?.length ?? 0;
    }
    final remaining = total - (_byScope[scope]?.length ?? 0);
    return remaining < 0 ? 0 : remaining;
  }

  static bool _sameKeys(Set<String>? a, Set<String> b) =>
      (a?.length ?? 0) == b.length && (b.isEmpty || a!.containsAll(b));

  // Returns the backing key set for scope, throwing when scope is inverted.
  Set<String>? _listable(Object? scope) {
    if (_inverted.contains(scope)) {
      throw StateError(
        'Scope $scope selects every key but its excluded keys '
        '(selectAllExcept): its selected keys cannot be listed.',
      );
    }
    return _byScope[scope];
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
    if (_inverted.remove(scope)) {
      _changed(null);
    } else if (removed != null && removed.isNotEmpty) {
      _changed(SelectionChange(scope: scope, deselected: removed));
    }
  }

  /// Clears all selections across all scopes.
  void clearAll() {
    ensureActive();
    if (_byScope.isNotEmpty || _inverted.isNotEmpty) {
      final only = _byScope.length == 1 && _inverted.isEmpty
          ? _byScope.entries.single
          : null;
      _byScope.clear();
      _inverted.clear();
      _changed(
        only == null
            ? null
            : SelectionChange(scope: only.key, deselected: only.value),
      );
    }
  }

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
    final set = _byScope[scope] ?? const <String>{};
    final inverted = _inverted.contains(scope);
    if (set.isEmpty && !inverted) return 0;
    // Direct loop avoids iterator allocation from .where()
    var count = 0;
    for (final k in keys) {
      if (set.contains(k) != inverted) count++;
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
    final set = _byScope[scope] ?? const <String>{};
    final inverted = _inverted.contains(scope);
    if (set.isEmpty && !inverted) return const {};
    // Build result directly without intermediate where() iterator
    final result = <String>{};
    for (final k in keys) {
      if (set.contains(k) != inverted) result.add(k);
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
    final set = _byScope[scope] ?? const <String>{};
    final inverted = _inverted.contains(scope);
    if (set.isEmpty && !inverted) return SelectionState.none;

    // Single pass with early exit for partial state detection
    var hasSelected = false;
    var hasUnselected = false;

    for (final k in keys) {
      if (set.contains(k) != inverted) {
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
    final set = _listable(scope);
    return set != null ? Set.unmodifiable(set) : const {};
  }

  /// Returns the count of all selections in the given [scope].
  int countAllIn({Object? scope}) => _listable(scope)?.length ?? 0;

  /// The selected keys in [scope], as a live view without a copy (unlike
  /// [allSelectedIn]): it reflects later changes and must not be iterated
  /// while the selection changes.
  Iterable<String> selectedKeys({Object? scope}) {
    final set = _listable(scope);
    return set == null ? const <String>[] : UnmodifiableSetView<String>(set);
  }

  // ===========================================================================
  // Global Queries (All Scopes)
  // ===========================================================================

  /// Whether no items are selected in any scope.
  bool get isEmpty => _byScope.isEmpty && _inverted.isEmpty;

  /// Whether at least one item is selected in any scope.
  bool get isNotEmpty => !isEmpty;

  /// Total selection count across all scopes.
  int get count {
    if (_inverted.isNotEmpty) _listable(_inverted.first);
    return _byScope.values.fold(0, (sum, set) => sum + set.length);
  }

  /// All selected keys across all scopes.
  ///
  /// A key selected in multiple scopes appears once in the returned set.
  Set<String> get allSelected {
    if (_inverted.isNotEmpty) _listable(_inverted.first);
    final result = <String>{};
    _byScope.values.forEach(result.addAll);
    return result;
  }

  /// All scopes that currently have selections.
  Iterable<Object?> get scopes => {..._byScope.keys, ..._inverted};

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

    final set = _byScope[scope] ?? const <String>{};
    final inverted = _inverted.contains(scope);
    if (set.isEmpty && !inverted) return SelectionState.none;

    var hasSelected = false;
    var hasUnselected = false;
    var selectedCount = 0;

    final visited = <String>{root};
    final stack = <String>[root];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      for (final k in keysIn(node)) {
        if (set.contains(k) != inverted) {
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

  /// Clears all selection scopes, inverted-selection markers, and last-change
  /// state, and removes all listeners from this manager without permanently
  /// closing it.
  ///
  /// For terminal disposal that rejects subsequent writes and listener
  /// registrations, call [close].
  @override
  void dispose() {
    _byScope.clear();
    _inverted.clear();
    _lastChange = null;
    super.dispose();
  }

  @override
  String toString() {
    if (_inverted.isEmpty) {
      return 'SelectionManager(scopes: ${_byScope.length}, selected: $count)';
    }
    final scopeCount = scopes.length;
    return 'SelectionManager(scopes: $scopeCount, '
        'inverted: ${_inverted.length})';
  }

  // ===========================================================================
  // State Serialization
  // ===========================================================================

  /// Removes a single retired entity [key] from every scope, preserving other
  /// selections.
  void removeKey(String key, {bool notify = true}) {
    ensureActive();
    if (_byScope.isEmpty) return;

    var changed = false;
    var hasEmptyScope = false;
    Object? firstEmptyScope;
    List<Object?>? extraEmptyScopes;

    _byScope.forEach((scope, selected) {
      if (selected.remove(key)) {
        changed = true;
        if (selected.isEmpty) {
          if (!hasEmptyScope) {
            hasEmptyScope = true;
            firstEmptyScope = scope;
          } else {
            (extraEmptyScopes ??= <Object?>[]).add(scope);
          }
        }
      }
    });

    if (hasEmptyScope) {
      _byScope.remove(firstEmptyScope);
      if (extraEmptyScopes case final extra?) {
        extra.forEach(_byScope.remove);
      }
    }

    if (changed) _changed(null, notify: notify);
  }

  /// Removes retired entity keys from every scope, preserving other selections.
  void removeKeys(Iterable<String> keys, {bool notify = true}) {
    ensureActive();
    final retired = keys.toSet();
    var changed = false;
    for (final scope in _byScope.keys.toList()) {
      final selected = _byScope[scope]!;
      final before = selected.length;
      selected.removeAll(retired);
      changed = changed || before != selected.length;
      if (selected.isEmpty) _byScope.remove(scope);
    }
    if (changed) _changed(null, notify: notify);
  }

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
    final defaultSelection = _byScope[null] ?? const <String>{};
    if (_inverted.contains(null)) {
      return SelectionSnapshot.allExcept(defaultSelection);
    }
    if (defaultSelection.isEmpty) return const SelectionSnapshot.empty();
    return SelectionSnapshot._(Set.unmodifiable(defaultSelection));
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

    if (snapshot.inverted) {
      _inverted.add(null);
    } else {
      _inverted.remove(null);
    }
    if (snapshot._keys.isEmpty) {
      _byScope.remove(null);
    } else {
      _byScope[null] = Set<String>.from(snapshot._keys);
    }
    _changed(null);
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
        excluded.isEmpty ? const [] : decodeQueryList(excluded),
      );
    }
    final selectedValue = parameters['selected'];
    if (selectedValue == null || selectedValue.isEmpty) {
      return const SelectionSnapshot.empty();
    }

    final keys = decodeQueryList(selectedValue).toSet();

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
    final encodedKeys = _keys.map(Uri.encodeComponent).join(',');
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
