// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// {@template mz_collection.node_library}
/// A pure Dart tree node system for hierarchical collection management.
///
/// ## Why Node?
///
/// Traditional list-based collections fall short when applications need:
///
/// - **Hierarchical organization** - Items naturally form parent-child
///   relationships (folders, categories, org charts, nested menus)
/// - **O(1) key lookups** - Fast access to items by unique key without
///   scanning the entire collection
/// - **Collapse/expand state** - Tree views need to track visibility of
///   subtrees independently of data structure
/// - **Flexible traversal** - BFS or DFS iteration, visible-only filtering,
///   path queries, and ancestor/descendant navigation
/// - **Framework independence** - Tree logic that works in Flutter, CLI
///   tools, servers, or any Dart environment
///
/// Node combines what typically requires separate tree, map, and state
/// management packages into a unified solution.
///
/// ## Key Features
///
/// ```text
/// +---------------------------+--------------------------------------+
/// |          Feature          |            Description               |
/// +---------------------------+--------------------------------------+
/// | Generic items (T)         | No interface requirements on items   |
/// | O(1) key lookups          | Internal Map for fast access by key  |
/// | Iterable<T> support       | Use where(), map(), for-in directly  |
/// | Collapse/expand state     | Built-in visibility for tree views   |
/// | BFS/DFS traversal         | descendants(), visibleDescendants()  |
/// | Tree manipulation         | moveTo(), detach(), replaceWith()    |
/// | Path navigation           | pathFromRoot, parents, siblings      |
/// | Pure Dart                 | No Flutter dependency required       |
/// +---------------------------+--------------------------------------+
/// ```
///
/// ## Tree Structure
///
/// ```text
/// +-------------------------------------------------------------------+
/// |                          Node<T>                                  |
/// |                                                                   |
/// |  |   List<T>         |     |  Map<String, T>   |                  |
/// |  | (ordered storage) |     | (O(1) lookup)     |                  |
/// |  +-------------------+     +-------------------+                  |
/// |                                                                   |
/// |                    +-------------------+                          |
/// |                    |    _children      |                          |
/// |                    | Map<String, Node> |                          |
/// |                    +--------+----------+                          |
/// |                             |                                     |
/// |         +-------------------+-------------------+                 |
/// |         |                   |                   |                 |
/// |         v                   v                   v                 |
/// |  +------------+      +------------+      +------------+           |
/// |  | Node 'a'   |      | Node 'b'   |      | Node 'c'   |           |
/// |  | depth: 1   |      | depth: 1   |      | depth: 1   |           |
/// |  +-----+------+      +------------+      +-----+------+           |
/// |        |                                       |                  |
/// |        v                                       v                  |
/// |  +------------+                         +------------+            |
/// |  | Node 'a1'  |                         | Node 'c1'  |            |
/// |  | depth: 2   |                         | depth: 2   |            |
/// |  +------------+                         +------------+            |
/// +-------------------------------------------------------------------+
/// ```
///
/// ## Quick Start
///
/// Basic tree operations:
///
/// ```dart
/// // Create a root node with User items
/// final root = Node<User>(
///   id: 'users',
///   keyOf: (user) => user.id,
/// );
///
/// // Add items to the node
/// root.add(User(id: '1', name: 'Alice'));
/// root.add(User(id: '2', name: 'Bob'));
///
/// // O(1) lookup by key
/// final alice = root['1'];
///
/// // Iterate directly (Iterable<T>)
/// for (final user in root) {
///   print(user.name);
/// }
///
/// // Use Iterable methods
/// final admins = root.where((u) => u.isAdmin);
/// ```
///
/// Building hierarchical structures:
///
/// ```dart
/// final root = Node<Task>(id: 'root', keyOf: (t) => t.id);
///
/// // Create child nodes
/// final inbox = Node<Task>(id: 'inbox', keyOf: (t) => t.id);
/// final work = Node<Task>(id: 'work', keyOf: (t) => t.id);
///
/// root.addChild(inbox);
/// root.addChild(work);
///
/// // Add items to children
/// inbox.add(Task(id: 't1', title: 'Review PR'));
/// work.add(Task(id: 't2', title: 'Write docs'));
///
/// // Traverse all nodes (BFS by default)
/// for (final node in root.descendants()) {
///   print('${node.id}: ${node.length} items');
/// }
///
/// // Get all items across the tree
/// final allTasks = root.flattenedItems.toList();
/// ```
///
/// Collapse and expand for tree views:
///
/// ```dart
/// // Collapse a node (hides children in visibleDescendants)
/// inbox.collapse(state: Tristate.yes);
///
/// // Only visible nodes (respects collapse state)
/// for (final node in root.visibleDescendants()) {
///   renderNode(node);
/// }
///
/// // Expand to reveal a specific node
/// deeplyNestedNode.expandToThis();
///
/// // Collapse everything beyond level 2
/// root.collapseToLevel(2);
/// ```
///
/// See also:
///
/// * [KeyOf], which defines the callback signature for extracting item keys.
/// * [Tristate], which specifies set, clear, or toggle collapse operations.
/// * [ChangeListenable], which provides pure-Dart change notifications.
/// {@endtemplate}
library;

import 'dart:collection' show Queue;
import 'package:meta/meta.dart';
import '../core/core.dart';
import '../core/query_string.dart';
import '../utils/list_utils.dart';

export '../core/core.dart' show ChangeListenable, ChangeListener, Tristate;

const Object _unset = Object();

/// Extracts a unique string key from an item.
typedef KeyOf<T> = String Function(T item);

/// {@template mz_collection.node}
/// A tree node that stores items and child nodes.
///
/// Implements [Iterable<T>] for direct iteration over items.
///
/// ## Storage
///
/// Items are stored in both a [List] (for ordering) and a [Map] (for O(1)
/// lookup by key). This trades memory for speed.
///
/// ## Example
///
/// ```dart
/// final root = Node<Task>(id: 'root', keyOf: (t) => t.id);
///
/// // Add items
/// root.add(Task(id: '1', title: 'Buy milk'));
/// root.addAll([task2, task3]);
///
/// // Create hierarchy
/// final inbox = Node<Task>(id: 'inbox', keyOf: (t) => t.id);
/// root.addChild(inbox);
///
/// // Iterate (Iterable<T>)
/// for (final task in root) { }
/// root.where((t) => t.isDone);
/// root.map((t) => t.title);
///
/// // O(1) lookup
/// final task = root['1'];
/// ```
/// {@endtemplate}
class Node<T> with ChangeListenable, Iterable<T> {
  /// Creates a [Node] with unique [id] and item key extractor [keyOf].
  ///
  /// Optional [items] and [children] are added without firing change
  /// notifications.
  Node({
    required this.id,
    required this.keyOf,
    this.extra,
    this.sectionValue,
    Iterable<T>? items,
    Iterable<Node<T>>? children,
  }) {
    if (items != null) addAll(items, notify: false);
    if (children != null) {
      for (final child in children) {
        addChild(child, notify: false);
      }
    }
  }

  /// Unique identifier for this node.
  final String id;

  /// Callback that extracts a unique string key from an item.
  final KeyOf<T> keyOf;

  /// Additional data associated with this node.
  final Object? extra;

  /// The group value of a section known without an item to read it from
  /// (a declared section, `CollectionController.declareSection`); `null`
  /// otherwise.
  final Object? sectionValue;

  // ===========================================================================
  // Storage
  // ===========================================================================

  List<T> _items = [];

  // Key index built lazily on first keyed access (skipped by bulk builds).
  Map<String, T>? _keyMap;
  Map<String, T> get _byKey =>
      _keyMap ??= {for (final item in _items) keyOf(item): item};

  // Position per key for indexOfKey, valid while _version == _positionsVersion.
  Map<String, int>? _positions;
  int _positionsVersion = -1;
  final Map<String, Node<T>> _children = {};
  Node<T>? _parent;
  int _depth = 0;
  int _version = 0;
  bool _isCollapsed = false;
  int? _cachedHeight;
  int? _cachedFlattenedLength;

  // Lazy ID -> strict descendant Node<T> (or List<Node<T>> when duplicate IDs
  // exist) maintained on the root node so findNode runs in O(1).
  Map<String, Object>? _nodeIndex;
  bool _nodeIndexHasDuplicates = false;

  // ---------------------------------------------------------------------------
  // Recursion Safety
  // ---------------------------------------------------------------------------
  // HYBRID RECURSION STRATEGY: Tree methods use recursion for readability and
  // performance, but switch to iterative approach when depth exceeds threshold.
  // This prevents stack overflow on deep trees (10,000+ nodes in a chain) while
  // maintaining optimal performance for typical trees (depth < 100).
  //
  // Methods using this pattern: findNode, findNodeByKey, flattenedLength,
  // leaves, clone, deepEquals.
  //
  // See: memory_benchmark.dart for deep tree test cases.
  static const _recursionThreshold = 100;

  // ===========================================================================
  // Iterable<T> Implementation
  // ===========================================================================

  @override
  Iterator<T> get iterator => _items.iterator;

  @override
  int get length => _items.length;

  @override
  bool get isEmpty => _items.isEmpty;

  @override
  bool get isNotEmpty => _items.isNotEmpty;

  // ===========================================================================
  // Item Operations
  // ===========================================================================

  /// Adds [item] to this node.
  ///
  /// Returns `true` if added, or `false` if an item with the same key already
  /// exists.
  bool add(T item, {bool notify = true}) {
    ensureActive();
    final key = keyOf(item);
    ensureActive();
    if (_byKey.containsKey(key)) return false;

    _items.add(item);
    _byKey[key] = item;
    _version++;
    _invalidateFlattenedLength();

    if (notify) notifyChanged();
    return true;
  }

  /// Adds multiple [items] to this node and returns the number added.
  int addAll(Iterable<T> items, {bool notify = true}) {
    ensureActive();
    var count = 0;
    for (final item in items) {
      if (add(item, notify: false)) count++;
    }
    if (notify && count > 0) notifyChanged();
    return count;
  }

  /// Inserts [item] at [index] in this node.
  ///
  /// Returns `false` if an item with the same key already exists.
  bool insert(int index, T item, {bool notify = true}) {
    ensureActive();
    final key = keyOf(item);
    if (_byKey.containsKey(key)) return false;

    _items.insert(index, item);
    _byKey[key] = item;
    _version++;
    _invalidateFlattenedLength();

    if (notify) notifyChanged();
    return true;
  }

  /// Removes [item] from this node and returns the removed item, or `null` if
  /// not found.
  T? remove(T item, {bool notify = true}) {
    ensureActive();
    final key = keyOf(item);
    final existing = _byKey.remove(key);
    if (existing == null && !_listsNull(key)) return null;

    _items.removeAt(
      _items.indexWhere((candidate) => keyOf(candidate) == key),
    );
    _version++;
    _invalidateFlattenedLength();

    if (notify) notifyChanged();
    return existing;
  }

  /// Removes the item identified by [key] and returns it, or `null` if not
  /// found.
  T? removeByKey(String key, {bool notify = true}) {
    ensureActive();
    final item = _byKey.remove(key);
    if (item == null && !_listsNull(key)) return null;

    _items.removeAt(_items.indexWhere((item) => keyOf(item) == key));
    _version++;
    _invalidateFlattenedLength();

    if (notify) notifyChanged();
    return item;
  }

  // Returns whether this node stores a nullable T's null item under key.
  bool _listsNull(String key) {
    if (null is! T) return false;
    for (final item in _items) {
      if (item == null && keyOf(item) == key) return true;
    }
    return false;
  }

  /// Removes items matching [test] and returns the removed items.
  List<T> removeWhere(bool Function(T) test, {bool notify = true}) {
    ensureActive();
    final removed = <T>[];
    _items.removeWhere((item) {
      if (test(item)) {
        _keyMap?.remove(keyOf(item));
        removed.add(item);
        return true;
      }
      return false;
    });

    if (removed.isNotEmpty) {
      _version++;
      _invalidateFlattenedLength();
      if (notify) notifyChanged();
    }
    return removed;
  }

  /// Replaces an item with the same key, or adds if not found.
  ///
  /// Returns `true` if replaced, `false` if added new.
  bool replace(T item, {bool notify = true}) {
    ensureActive();
    final key = keyOf(item);

    // O(1) map lookup to check existence first
    if (!_byKey.containsKey(key)) {
      // Key doesn't exist - add new item without scanning
      add(item, notify: notify);
      return false;
    }

    // Key exists - look up index via cached position map
    final index = indexOfKey(key);
    if (index != -1) {
      _items[index] = item;
    }
    _byKey[key] = item;
    final positionsValid = _positionsVersion == _version;
    _version++;
    if (positionsValid) _positionsVersion = _version;
    if (notify) notifyChanged();
    return true;
  }

  /// Replaces the item at [oldKey] with [item], updating its stored key when
  /// the key changes.
  bool replaceByKey(String oldKey, T item, {bool notify = true}) {
    ensureActive();
    // O(1) map lookup to check existence first
    if (!_byKey.containsKey(oldKey)) {
      return false;
    }

    // Key exists - find index for list update
    final index = _items.indexWhere((e) => keyOf(e) == oldKey);
    if (index == -1) return false;

    final newKey = keyOf(item);
    if (newKey != oldKey && _byKey.containsKey(newKey)) {
      throw ArgumentError('Identity collision: $newKey');
    }
    _byKey.remove(oldKey);
    _items[index] = item;
    _byKey[newKey] = item;
    _version++;

    if (notify) notifyChanged();
    return true;
  }

  /// Clears all items from this node and returns `true` if any were removed.
  bool clear({bool notify = true}) {
    ensureActive();
    if (_items.isEmpty) return false;

    _items.clear();
    _keyMap?.clear();
    _keyMap = null;
    _positions = null;
    _positionsVersion = -1;
    _version++;
    _invalidateFlattenedLength();

    if (notify) notifyChanged();
    return true;
  }

  /// Adds or updates an item based on key existence.
  ///
  /// Returns `true` if the item was added (new), `false` if updated (replaced).
  bool upsert(T item, {bool notify = true}) {
    ensureActive();
    final key = keyOf(item);
    final isNew = !_byKey.containsKey(key);

    if (isNew) {
      final index = _items.length;
      _items.add(item);
      if (_positions != null && _positionsVersion == _version) {
        _positions![key] = index;
        _version++;
        _positionsVersion = _version;
      } else {
        _version++;
      }
      _byKey[key] = item;
      _invalidateFlattenedLength();
    } else {
      final index = indexOfKey(key);
      if (index != -1) _items[index] = item;
      _byKey[key] = item;
      final positionsValid = _positionsVersion == _version;
      _version++;
      if (positionsValid) _positionsVersion = _version;
    }

    if (notify) notifyChanged();
    return isNew;
  }

  /// Adds or updates multiple items based on key existence.
  ///
  /// Returns the count of newly added items (not updates).
  int upsertAll(Iterable<T> items, {bool notify = true}) {
    ensureActive();
    var addedCount = 0;
    var any = false;

    for (final item in items) {
      any = true;
      final key = keyOf(item);
      final isNew = !_byKey.containsKey(key);

      if (isNew) {
        final index = _items.length;
        _items.add(item);
        if (_positions != null && _positionsVersion == _version) {
          _positions![key] = index;
        }
        addedCount++;
      } else {
        final index = indexOfKey(key);
        if (index != -1) _items[index] = item;
      }

      _byKey[key] = item;
    }

    if (any) {
      final positionsValid =
          _positions != null && _positionsVersion == _version;
      _version++;
      if (positionsValid) _positionsVersion = _version;
      if (addedCount > 0) _invalidateFlattenedLength();
      if (notify) notifyChanged();
    }
    return addedCount;
  }

  /// Updates all items using the provided transform function.
  ///
  /// The transform receives each item and should return the updated item.
  /// Keys must remain the same after transformation.
  void updateAll(T Function(T item) transform, {bool notify = true}) {
    ensureActive();
    if (_items.isEmpty) return;

    for (var i = 0; i < _items.length; i++) {
      final oldItem = _items[i];
      final newItem = transform(oldItem);
      final oldKey = keyOf(oldItem);
      final newKey = keyOf(newItem);

      assert(
        oldKey == newKey,
        'updateAll transform must not change item key: $oldKey -> $newKey',
      );

      _items[i] = newItem;
      _keyMap?[newKey] = newItem;
    }

    _version++;
    if (notify) notifyChanged();
  }

  /// Sorts items in place using [compare].
  ///
  /// When [compare] is `null`, items must implement [Comparable].
  void sort([Comparator<T>? compare]) {
    ensureActive();
    _items.sort(compare);
    _version++;
    notifyChanged();
  }

  // ===========================================================================
  // Item Navigation
  // ===========================================================================

  /// Returns the item after [item], or `null` if at end or not found.
  T? next(T item) {
    final index = indexOf(item);
    if (index == -1 || index >= _items.length - 1) return null;
    return _items[index + 1];
  }

  /// Returns the item before [item], or `null` if at start or not found.
  T? prev(T item) {
    final index = indexOf(item);
    if (index <= 0) return null;
    return _items[index - 1];
  }

  // ===========================================================================
  // Item Queries
  // ===========================================================================

  /// Returns the item identified by [key] in O(1) time, or `null` if absent.
  T? operator [](String key) => _byKey[key];

  /// Returns item at index.
  T at(int index) => _items[index];

  /// Returns item at index, or `null` if out of bounds.
  T? atOrNull(int index) =>
      index >= 0 && index < _items.length ? _items[index] : null;

  /// Returns index of item by key, or -1 if not found.
  ///
  /// Uses [keyOf] to match items, providing O(n) lookup by key comparison
  /// rather than relying on item equality.
  int indexOf(T item) {
    final key = keyOf(item);
    for (var i = 0; i < _items.length; i++) {
      if (keyOf(_items[i]) == key) return i;
    }
    return -1;
  }

  /// Returns the position of the item with [key] among this node's own
  /// items (as [at] counts), or -1 when this node holds no item with that
  /// key.
  ///
  /// O(1) per call. The positions are read once per [version]: the first
  /// call after a change reads every item of this node again (O(n)), later
  /// calls look the key up. A loop that reads positions while changing the
  /// node pays that read on every call, so read first and change after.
  ///
  /// ```dart
  /// final inbox = Node<Task>(id: 'inbox', keyOf: (t) => t.id)
  ///   ..addAll([a, b, c]);
  /// inbox.indexOfKey(c.id); // 2
  /// inbox.indexOfKey('missing'); // -1
  /// ```
  int indexOfKey(String key) {
    var positions = _positions;
    if (positions == null || _positionsVersion != _version) {
      positions = _positions = <String, int>{
        for (var i = 0; i < _items.length; i++) keyOf(_items[i]): i,
      };
      _positionsVersion = _version;
    }
    return positions[key] ?? -1;
  }

  /// Appends [items] whose keys are guaranteed unique and absent from this
  /// node without duplicate checks or eagerly building the key index.
  ///
  /// Intended for internal collection builders that guarantee key uniqueness.
  @internal
  void adoptUnique(List<T> items, {bool takeOwnership = false}) {
    final map = _keyMap;
    if (map != null) {
      for (final item in items) {
        map[keyOf(item)] = item;
      }
    }
    if (takeOwnership && _items.isEmpty) {
      _items = items;
    } else {
      _items.addAll(items);
    }
    _version++;
    if (items.isNotEmpty) _invalidateFlattenedLength();
  }

  /// Replaces all direct items in place with [items] (guaranteed unique keys),
  /// avoiding Node disposal/recreation on ungrouped sort flips.
  @internal
  void replaceItemsUnique(List<T> items, {bool takeOwnership = false}) {
    _keyMap = null;
    _positions = null;
    _positionsVersion = -1;
    if (takeOwnership) {
      _items = items;
    } else {
      _items
        ..clear()
        ..addAll(items);
    }
    _version++;
    _invalidateFlattenedLength();
  }

  /// Fast-path child attachment for fresh, unattached [child] nodes built by
  /// `_GroupBuild` / `_TreeBuild` (skips cycle and ancestor-height walks).
  @internal
  void attachFreshChild(Node<T> child) {
    assert(
      child._parent == null && child._children.isEmpty,
      'attachFreshChild requires an unattached leaf Node',
    );
    child
      .._parent = this
      .._depth = _depth + 1;
    _children[child.id] = child;
    _indexSubtreeAdded(child);
    _cachedHeight = null;
    _invalidateFlattenedLength();
    _version++;
  }

  /// Inserts [item], whose key is not stored here, at [index] without a
  /// duplicate check (the key index is updated only if already built).
  @internal
  void insertUnique(int index, T item) {
    _keyMap?[keyOf(item)] = item;
    debugCountShifts(_items.length - index);
    _items.insert(index, item);
    _version++;
    _invalidateFlattenedLength();
  }

  /// Replaces the item at [from] by [item], which has the same key, and
  /// moves it to [to] (its index once moved), shifting only the items in
  /// between: O(|to - from|) instead of a remove and an insert, which each
  /// shift every item after them.
  @internal
  void moveUnique(int from, int to, T item) {
    _keyMap?[keyOf(item)] = item;
    moveWithin(_items, from, to, item);
    _version++;
  }

  /// Replaces the item at [index] by [item], which has the same key.
  @internal
  void replaceAtUnique(int index, T item) {
    _keyMap?[keyOf(item)] = item;
    _items[index] = item;
    // Same key at the same place: the positions stay valid.
    final positionsValid = _positionsVersion == _version;
    _version++;
    if (positionsValid) _positionsVersion = _version;
  }

  /// Replaces this node's items with [items]: the same items in another
  /// order (the key index stays valid).
  @internal
  void reorderUnique(List<T> items) {
    assert(items.length == _items.length, 'reorderUnique keeps the items');
    _items
      ..clear()
      ..addAll(items);
    _version++;
  }

  /// Merges [items], ordered by [compare] and not stored here yet, into
  /// this node's items (also ordered by [compare]) in one pass; on ties the
  /// existing items stay first.
  @internal
  void mergeUnique(List<T> items, int Function(T a, T b) compare) {
    if (items.isEmpty) return;
    final map = _keyMap;
    if (map != null) {
      for (final item in items) {
        map[keyOf(item)] = item;
      }
    }
    // Items before the first new item's position stay where they are.
    var low = 0;
    var high = _items.length;
    final first = items.first;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (compare(_items[mid], first) <= 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (low == _items.length) {
      _items.addAll(items);
    } else if (items.length * 32 < _items.length - low) {
      // A few items: find each place by binary search (O(k log n)
      // comparisons instead of one per item after the first place), then
      // insert from the last so each place stays valid.
      final places = List<int>.filled(items.length, low);
      var from = low;
      for (var j = 0; j < items.length; j++) {
        var high = _items.length;
        while (from < high) {
          final mid = (from + high) >> 1;
          if (compare(_items[mid], items[j]) <= 0) {
            from = mid + 1;
          } else {
            high = mid;
          }
        }
        places[j] = from;
      }
      final length = _items.length;
      debugCountShifts(length - low + items.length);
      // Grows the list (the new items as placeholders) for the shifts.
      _items.addAll(items);
      var end = length;
      for (var j = items.length - 1; j >= 0; j--) {
        final place = places[j];
        _items
          ..setRange(place + j + 1, end + j + 1, _items, place)
          ..[place + j] = items[j];
        end = place;
      }
    } else {
      final tail = _items.sublist(low);
      debugCountShifts(tail.length + items.length);
      _items.length = low;
      var i = 0;
      var j = 0;
      while (i < tail.length && j < items.length) {
        _items.add(
          compare(tail[i], items[j]) <= 0 ? tail[i++] : items[j++],
        );
      }
      while (i < tail.length) {
        _items.add(tail[i++]);
      }
      while (j < items.length) {
        _items.add(items[j++]);
      }
    }
    _version++;
    _invalidateFlattenedLength();
  }

  /// Removes the items at [indices] (ascending, distinct) in one pass (the
  /// key index is updated only if already built).
  @internal
  void removeIndicesUnique(List<int> indices) {
    if (indices.isEmpty) return;
    final map = _keyMap;
    if (map != null) {
      for (final index in indices) {
        map.remove(keyOf(_items[index]));
      }
    }
    compactRemove(_items, indices);
    _version++;
    _invalidateFlattenedLength();
  }

  /// Removes the item at [index] (the key index is updated only if already
  /// built).
  @internal
  T removeAtUnique(int index) {
    debugCountShifts(_items.length - index - 1);
    final item = _items.removeAt(index);
    _keyMap?.remove(keyOf(item));
    _version++;
    _invalidateFlattenedLength();
    return item;
  }

  /// Returns whether this node contains an item with [key] in O(1) time.
  bool containsKey(String key) => _byKey.containsKey(key);

  /// All keys in this node.
  Iterable<String> get keys => _byKey.keys;

  /// Version number, incremented on each modification.
  int get version => _version;

  // ===========================================================================
  // Child Operations
  // ===========================================================================

  // Throws ArgumentError if child is this node or one of its ancestors.
  void _checkCanAdopt(Node<T> child) {
    if (identical(child, this) || child.isAncestorOf(this)) {
      throw ArgumentError.value(
        child.id,
        'child',
        'Cannot add node $id or one of its ancestors as its child',
      );
    }
  }

  void _adopt(Node<T> child) => child
    .._parent = this
    .._updateDepthRecursive(_depth + 1);

  /// Adds a child node.
  ///
  /// Throws an [ArgumentError] when [child] is this node or one of its
  /// ancestors.
  ///
  /// A node attached elsewhere is not detached from its previous parent: it
  /// stays among that parent's [children] while its [parent] and [depth]
  /// become this node's, so it is listed under both. Detaching from the
  /// previous parent via [removeChild] or reparenting via [moveTo] avoids
  /// duplicate membership. The same holds for [addChildren], [insertChildAt],
  /// and the `children` constructor parameter.
  void addChild(Node<T> child, {bool notify = true}) {
    ensureActive();
    _checkCanAdopt(child);
    _detachExistingChild(child.id, child);
    _adopt(child);
    _children[child.id] = child;
    _indexSubtreeAdded(child);
    _version++;
    _invalidateHeight();
    _invalidateFlattenedLength();

    if (notify) notifyChanged();
  }

  void _detachExistingChild(String childId, Node<T> replacement) {
    final existing = _children[childId];
    if (existing != null && !identical(existing, replacement)) {
      _indexSubtreeRemoved(existing);
      existing
        .._parent = null
        .._updateDepthRecursive(0);
    }
  }

  /// Removes the child node identified by [childId] and returns it, or `null`
  /// if absent.
  Node<T>? removeChild(String childId, {bool notify = true}) {
    ensureActive();
    final child = _children.remove(childId);
    if (child == null) return null;

    _indexSubtreeRemoved(child);
    child
      .._parent = null
      .._updateDepthRecursive(0);
    _version++;
    _invalidateHeight();
    _invalidateFlattenedLength();

    if (notify) notifyChanged();
    return child;
  }

  /// Removes all child nodes and returns `true` if any were removed.
  bool clearChildren({bool notify = true}) {
    ensureActive();
    if (_children.isEmpty) return false;

    final r = root;
    r._nodeIndex = null;
    r._nodeIndexHasDuplicates = false;
    for (final child in _children.values) {
      child
        .._parent = null
        .._updateDepthRecursive(0);
    }
    _children.clear();
    _version++;
    _invalidateHeight();
    _invalidateFlattenedLength();

    if (notify) notifyChanged();
    return true;
  }

  /// Returns the direct child node identified by [childId] in O(1) time, or
  /// `null` if absent.
  Node<T>? child(String childId) => _children[childId];

  /// Immediate children.
  Iterable<Node<T>> get children => _children.values;

  /// Child ids.
  Iterable<String> get childIds => _children.keys;

  /// Number of immediate children.
  int get childCount => _children.length;

  /// Whether this node has children.
  bool get hasChildren => _children.isNotEmpty;

  /// Whether this node is a leaf (has no children).
  bool get isLeaf => _children.isEmpty;

  /// Whether this node is a branch (has children).
  bool get isBranch => _children.isNotEmpty;

  /// Index of this node in parent's children (-1 if root).
  int get childIndex {
    final p = _parent;
    if (p == null) return -1;
    // Use indexed access since we're iterating anyway
    final childKeys = p._children.keys.toList();
    return childKeys.indexOf(id);
  }

  /// Returns child at [index], or `null` if out of bounds.
  Node<T>? childAt(int index) {
    if (index < 0 || index >= _children.length) return null;
    return _children.values.elementAt(index);
  }

  /// Adds multiple child nodes, as [addChild] does; when one of them is
  /// this node or an ancestor, throws before adding any.
  ///
  /// Returns count of children added.
  int addChildren(Iterable<Node<T>> children, {bool notify = true}) {
    ensureActive();
    final adding = children.toList();
    adding.forEach(_checkCanAdopt);
    var count = 0;
    for (final child in adding) {
      _detachExistingChild(child.id, child);
      _adopt(child);
      _children[child.id] = child;
      _indexSubtreeAdded(child);
      count++;
    }
    if (count > 0) {
      _version++;
      _invalidateHeight();
      _invalidateFlattenedLength();
      if (notify) notifyChanged();
    }
    return count;
  }

  /// Removes multiple children by id.
  ///
  /// Returns list of removed nodes.
  List<Node<T>> removeChildren(
    Iterable<String> childIds, {
    bool notify = true,
  }) {
    ensureActive();
    final removed = <Node<T>>[];
    for (final childId in childIds) {
      final child = _children.remove(childId);
      if (child != null) {
        _indexSubtreeRemoved(child);
        child
          .._parent = null
          .._updateDepthRecursive(0);
        removed.add(child);
      }
    }
    if (removed.isNotEmpty) {
      _version++;
      _invalidateHeight();
      _invalidateFlattenedLength();
      if (notify) notifyChanged();
    }
    return removed;
  }

  /// Inserts a child at a specific index position.
  ///
  /// If [index] is out of bounds, the child is added at the end. Throws as
  /// [addChild] does.
  void insertChildAt(int index, Node<T> child, {bool notify = true}) {
    ensureActive();
    _checkCanAdopt(child);
    final existing = _children[child.id];
    if (existing != null && !identical(existing, child)) {
      _indexSubtreeRemoved(existing);
      existing
        .._parent = null
        .._updateDepthRecursive(0);
    }
    final alreadyChild = identical(existing, child);
    _adopt(child);

    final entries = [
      for (final entry in _children.entries)
        if (entry.key != child.id) entry,
    ];
    final clampedIndex = index.clamp(0, entries.length);

    // Rebuild map with child inserted at position
    final newChildren = <String, Node<T>>{};
    var i = 0;
    for (final entry in entries) {
      if (i == clampedIndex) {
        newChildren[child.id] = child;
      }
      newChildren[entry.key] = entry.value;
      i++;
    }
    // Handle append case
    if (clampedIndex >= entries.length) {
      newChildren[child.id] = child;
    }

    _children
      ..clear()
      ..addAll(newChildren);
    if (!alreadyChild) {
      _indexSubtreeAdded(child);
    } else {
      final r = root;
      if (r._nodeIndexHasDuplicates) r._nodeIndex = null;
    }

    _version++;
    _invalidateHeight();
    _invalidateFlattenedLength();
    if (notify) notifyChanged();
  }

  /// Moves a child from one index to another.
  ///
  /// Returns `true` if reordered, `false` if indices are invalid or same.
  bool reorderChild(int fromIndex, int toIndex, {bool notify = true}) {
    ensureActive();
    if (fromIndex == toIndex) return false;
    if (fromIndex < 0 || fromIndex >= _children.length) return false;
    if (toIndex < 0 || toIndex >= _children.length) return false;

    // The map keeps insertion order: take out the moved child and the ones
    // that go after it, then add them back in order. The children before
    // its new place stay put.
    final moved = _children.values.elementAt(fromIndex);
    final after = _children.values
        .skip(toIndex < fromIndex ? toIndex : toIndex + 1)
        .toList();
    _children.remove(moved.id);
    for (final child in after) {
      _children.remove(child.id);
    }
    _children[moved.id] = moved;
    for (final child in after) {
      if (!identical(child, moved)) _children[child.id] = child;
    }

    final r = root;
    if (r._nodeIndexHasDuplicates) r._nodeIndex = null;
    _version++;
    if (notify) notifyChanged();
    return true;
  }

  /// Swaps two children by their ids.
  ///
  /// Returns `true` if swapped, `false` if either child not found.
  bool swapChildren(String childId1, String childId2, {bool notify = true}) {
    ensureActive();
    if (childId1 == childId2) return false;
    if (!_children.containsKey(childId1)) return false;
    if (!_children.containsKey(childId2)) return false;

    final entries = _children.entries.toList();
    final index1 = entries.indexWhere((e) => e.key == childId1);
    final index2 = entries.indexWhere((e) => e.key == childId2);

    final temp = entries[index1];
    entries[index1] = entries[index2];
    entries[index2] = temp;

    _children
      ..clear()
      ..addEntries(entries);

    final r = root;
    if (r._nodeIndexHasDuplicates) r._nodeIndex = null;
    _version++;
    if (notify) notifyChanged();
    return true;
  }

  /// Removes a child at the specified index.
  ///
  /// Returns the removed node, or `null` if index is out of bounds.
  Node<T>? removeChildAtIndex(int index, {bool notify = true}) {
    ensureActive();
    if (index < 0 || index >= _children.length) return null;
    final child = childAt(index);
    if (child == null) return null;
    return removeChild(child.id, notify: notify);
  }

  /// Sorts direct children using [compare], or by node ID alphabetically when
  /// [compare] is `null`.
  ///
  /// When [recursive] is `true`, sorts all descendant levels as well.
  void sortChildren({
    Comparator<Node<T>>? compare,
    bool recursive = false,
    bool notify = true,
  }) {
    ensureActive();
    if (_children.isEmpty) return;

    final entries = _children.entries.toList();
    entries.sort((a, b) {
      if (compare != null) {
        return compare(a.value, b.value);
      }
      return a.key.compareTo(b.key);
    });

    _children
      ..clear()
      ..addEntries(entries);

    if (recursive) {
      final stack = <Node<T>>[..._children.values];
      while (stack.isNotEmpty) {
        final node = stack.removeLast();
        node.ensureActive();
        if (node._children.length >= 2) {
          final nodeEntries = node._children.entries.toList()
            ..sort((a, b) {
              if (compare != null) return compare(a.value, b.value);
              return a.key.compareTo(b.key);
            });
          node._children
            ..clear()
            ..addEntries(nodeEntries);
          node._version++;
        }
        stack.addAll(node._children.values);
      }
    }

    final r = root;
    if (r._nodeIndexHasDuplicates) r._nodeIndex = null;
    _version++;
    if (notify) notifyChanged();
  }

  // ===========================================================================
  // Tree Navigation
  // ===========================================================================

  /// Parent node, or `null` if root.
  Node<T>? get parent => _parent;

  /// Whether this node has a parent.
  bool get hasParent => _parent != null;

  /// Depth in tree (root = 0).
  int get depth => _depth;

  /// Height of the subtree (0 for leaf nodes).
  ///
  /// Height is the length of the longest path from this node to a leaf.
  /// This value is cached and only recomputed when the tree structure changes.
  ///
  /// ```dart
  /// // Leaf node: height = 0
  /// // Node with only leaf children: height = 1
  /// // Node with grandchildren: height >= 2
  /// ```
  int get height {
    if (_cachedHeight != null) return _cachedHeight!;
    if (_children.isEmpty) return _cachedHeight = 0;

    final order = <Node<T>>[];
    final stack = <Node<T>>[this];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (node._cachedHeight != null) continue;
      order.add(node);
      for (final child in node._children.values) {
        if (child._cachedHeight == null) stack.add(child);
      }
    }
    for (var i = order.length - 1; i >= 0; i--) {
      final node = order[i];
      if (node._children.isEmpty) {
        node._cachedHeight = 0;
        continue;
      }
      var maxChildHeight = 0;
      for (final child in node._children.values) {
        final childHeight = child._cachedHeight!;
        if (childHeight > maxChildHeight) maxChildHeight = childHeight;
      }
      node._cachedHeight = maxChildHeight + 1;
    }
    return _cachedHeight!;
  }

  // Invalidates cached height and propagates up to ancestors.
  void _invalidateHeight() {
    Node<T>? node = this;
    while (node != null && node._cachedHeight != null) {
      node._cachedHeight = null;
      node = node._parent;
    }
  }

  // Invalidates cached flattened length and propagates up to ancestors.
  void _invalidateFlattenedLength() {
    Node<T>? node = this;
    while (node != null && node._cachedFlattenedLength != null) {
      node._cachedFlattenedLength = null;
      node = node._parent;
    }
  }

  /// Root node of the tree.
  Node<T> get root {
    var node = this;
    while (node._parent != null) {
      node = node._parent!;
    }
    return node;
  }

  /// Parents from immediate to root.
  Iterable<Node<T>> get parents sync* {
    var p = _parent;
    while (p != null) {
      yield p;
      p = p._parent;
    }
  }

  // ===========================================================================
  // Tree Search
  // ===========================================================================

  /// Finds the node with [nodeId] within this subtree in amortized O(1) time
  /// using a lazily maintained ID-to-node index on the root, or returns `null`
  /// if absent.
  ///
  /// A node below this one with [nodeId] wins over this node: a
  /// collection's section keyed `'root'` is found under its root, whose id
  /// is also `'root'`.
  Node<T>? findNode(String nodeId) {
    if (_children.isEmpty) return id == nodeId ? this : null;
    if (_parent == null) {
      final index = _nodeIndex ??= _buildNodeIndex();
      final entry = index[nodeId];
      if (entry is Node<T>) return entry;
      if (entry is List<Node<T>> && entry.isNotEmpty) return entry.first;
      return id == nodeId ? this : null;
    }
    final r = root;
    final index = r._nodeIndex ??= r._buildNodeIndex();
    final entry = index[nodeId];
    if (entry == null) return id == nodeId ? this : null;
    if (entry is Node<T>) {
      if (isAncestorOf(entry)) return entry;
      return id == nodeId ? this : null;
    }
    for (final child in _children.values) {
      final found = child._findNode(nodeId, 1);
      if (found != null) return found;
    }
    return id == nodeId ? this : null;
  }

  Map<String, Object> _buildNodeIndex() {
    _nodeIndexHasDuplicates = false;
    final index = <String, Object>{};
    final stack = <Node<T>>[];
    final top = _children.values.toList(growable: false);
    for (var i = top.length - 1; i >= 0; i--) {
      stack.add(top[i]);
    }
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      final existing = index[node.id];
      if (existing == null) {
        index[node.id] = node;
      } else if (existing is List<Node<T>>) {
        existing.add(node);
        _nodeIndexHasDuplicates = true;
      } else {
        index[node.id] = <Node<T>>[existing as Node<T>, node];
        _nodeIndexHasDuplicates = true;
      }
      if (node._children.isNotEmpty) {
        final children = node._children.values.toList(growable: false);
        for (var i = children.length - 1; i >= 0; i--) {
          stack.add(children[i]);
        }
      }
    }
    return index;
  }

  void _indexSubtreeAdded(Node<T> child) {
    child._nodeIndex = null;
    child._nodeIndexHasDuplicates = false;
    final r = root;
    final index = r._nodeIndex;
    if (index == null) return;
    if (child._children.isEmpty) {
      if (index.containsKey(child.id)) {
        // Invalidate so duplicate-ID DFS order stays exact.
        r._nodeIndex = null;
        r._nodeIndexHasDuplicates = false;
      } else {
        index[child.id] = child;
      }
      return;
    }
    final stack = <Node<T>>[child];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (index.containsKey(node.id)) {
        r._nodeIndex = null;
        r._nodeIndexHasDuplicates = false;
        return;
      }
      index[node.id] = node;
      if (node._children.isNotEmpty) {
        node._children.values.forEach(stack.add);
      }
    }
  }

  void _indexSubtreeRemoved(Node<T> child) {
    final r = root;
    final index = r._nodeIndex;
    if (index == null) return;
    if (child._children.isEmpty) {
      _removeFromNodeIndex(index, child);
      return;
    }
    final stack = <Node<T>>[child];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      _removeFromNodeIndex(index, node);
      if (node._children.isNotEmpty) {
        node._children.values.forEach(stack.add);
      }
    }
  }

  static void _removeFromNodeIndex<T>(
    Map<String, Object> index,
    Node<T> node,
  ) {
    final entry = index[node.id];
    if (identical(entry, node)) {
      index.remove(node.id);
    } else if (entry is List<Node<T>>) {
      entry.removeWhere((n) => identical(n, node));
      if (entry.isEmpty) {
        index.remove(node.id);
      } else if (entry.length == 1) {
        index[node.id] = entry.first;
      }
    }
  }

  Node<T>? _findNode(String nodeId, int depth) {
    if (id == nodeId) return this;

    // Switch to iterative if we're too deep (prevents stack overflow)
    if (depth > _recursionThreshold) {
      return _findNodeIterative(nodeId);
    }

    for (final child in _children.values) {
      final found = child._findNode(nodeId, depth + 1);
      if (found != null) return found;
    }
    return null;
  }

  Node<T>? _findNodeIterative(String nodeId) {
    final stack = <Node<T>>[this];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (node.id == nodeId) return node;
      final children = node._children.values.toList(growable: false);
      for (var i = children.length - 1; i >= 0; i--) {
        stack.add(children[i]);
      }
    }
    return null;
  }

  /// Finds node containing key in subtree.
  ///
  /// Uses hybrid recursion: recursive for shallow trees, iterative for deep.
  Node<T>? findNodeByKey(String key) => _findNodeByKey(key, 0);

  Node<T>? _findNodeByKey(String key, int depth) {
    if (_byKey.containsKey(key)) return this;

    // Switch to iterative if we're too deep (prevents stack overflow)
    if (depth > _recursionThreshold) {
      return _findNodeByKeyIterative(key);
    }

    for (final child in _children.values) {
      final found = child._findNodeByKey(key, depth + 1);
      if (found != null) return found;
    }
    return null;
  }

  Node<T>? _findNodeByKeyIterative(String key) {
    final stack = <Node<T>>[this];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (node._byKey.containsKey(key)) return node;
      final children = node._children.values.toList(growable: false);
      for (var i = children.length - 1; i >= 0; i--) {
        stack.add(children[i]);
      }
    }
    return null;
  }

  /// Finds node containing item in subtree.
  Node<T>? findNodeByItem(T item) => findNodeByKey(keyOf(item));

  // ===========================================================================
  // Tree Manipulation
  // ===========================================================================

  /// Detaches this node from its parent.
  ///
  /// Does nothing if already detached.
  ///
  /// ```dart
  /// final child = parent.child('child1');
  /// child?.detach(); // Now child has no parent
  /// ```
  void detach({bool notify = true}) {
    ensureActive();
    final p = _parent;
    if (p == null) return;

    p._children.remove(id);
    p._indexSubtreeRemoved(this);
    p._version++;
    _parent = null;
    _updateDepthRecursive(0);
    p
      .._invalidateHeight()
      .._invalidateFlattenedLength();

    if (notify) p.notifyChanged();
  }

  /// Moves this node to a new parent.
  ///
  /// Detaches from current parent (if any) and attaches to [newParent].
  /// Returns `true` if move was successful.
  ///
  /// ```dart
  /// folder.moveTo(anotherFolder);
  /// ```
  bool moveTo(Node<T> newParent, {bool notify = true}) {
    ensureActive();
    newParent.ensureActive();
    // Prevent moving to self or descendant
    if (identical(newParent, this) || isAncestorOf(newParent)) return false;

    final oldParent = _parent;
    final changed = oldParent != null || _parent != newParent;

    // Detach from old parent
    if (oldParent != null) {
      oldParent._children.remove(id);
      oldParent._indexSubtreeRemoved(this);
      oldParent._version++;
      oldParent
        .._invalidateHeight()
        .._invalidateFlattenedLength();
    }

    // Attach to new parent
    newParent._detachExistingChild(id, this);
    _parent = newParent;
    newParent._children[id] = this;
    newParent._indexSubtreeAdded(this);
    newParent._version++;
    _updateDepthRecursive(newParent._depth + 1);
    newParent
      .._invalidateHeight()
      .._invalidateFlattenedLength();

    if (notify && changed) {
      oldParent?.notifyChanged();
      newParent.notifyChanged();
    }
    return true;
  }

  /// Replaces this node with [other] in the tree.
  ///
  /// This node is detached and [other] takes its place in the parent.
  /// Returns `true` if replacement was successful.
  ///
  /// ```dart
  /// oldNode.replaceWith(newNode);
  /// // newNode is now in oldNode's position
  /// ```
  bool replaceWith(Node<T> other, {bool notify = true}) {
    ensureActive();
    other.ensureActive();
    final p = _parent;
    if (p == null) return false;
    p._checkCanAdopt(other);

    // Remove this node
    p._children.remove(id);
    p._indexSubtreeRemoved(this);
    _parent = null;
    _updateDepthRecursive(0);

    // Add other node
    p._detachExistingChild(other.id, other);
    other._parent = p;
    p._children[other.id] = other;
    p._indexSubtreeAdded(other);
    other._updateDepthRecursive(p._depth + 1);
    p._version++;
    p
      .._invalidateHeight()
      .._invalidateFlattenedLength();

    if (notify) p.notifyChanged();
    return true;
  }

  // Updates depth for this node and all descendants iteratively.
  void _updateDepthRecursive(int newDepth) {
    final stack = <(Node<T>, int)>[(this, newDepth)];
    while (stack.isNotEmpty) {
      final (node, depth) = stack.removeLast();
      node._depth = depth;
      final nextDepth = depth + 1;
      for (final child in node._children.values) {
        stack.add((child, nextDepth));
      }
    }
  }

  // ===========================================================================
  // Collapse State
  // ===========================================================================

  /// Whether this node is collapsed.
  ///
  /// Collapsed nodes hide their children in tree views.
  bool get isCollapsed => _isCollapsed;

  /// Whether this node is expanded (not collapsed).
  bool get isExpanded => !_isCollapsed;

  /// Toggles the collapse state.
  ///
  /// Returns the new collapse state.
  bool toggle({bool notify = true}) {
    return collapse(notify: notify);
  }

  /// Modifies the collapse state.
  ///
  /// The [state] parameter controls the operation:
  /// - [Tristate.yes] - Collapse the node
  /// - [Tristate.no] - Expand the node
  /// - [Tristate.toggle] - Toggle current state (default)
  ///
  /// Returns the new collapse state.
  bool collapse({Tristate state = Tristate.toggle, bool notify = true}) {
    ensureActive();
    final shouldCollapse = switch (state) {
      Tristate.yes => true,
      Tristate.no => false,
      Tristate.toggle => !_isCollapsed,
    };

    if (shouldCollapse == _isCollapsed) return _isCollapsed;

    _isCollapsed = shouldCollapse;
    _version++;

    if (notify) notifyChanged();
    return _isCollapsed;
  }

  /// Expands all ancestors so this node becomes visible.
  ///
  /// Useful for "reveal in tree" functionality.
  void expandToThis({bool notify = true}) {
    ensureActive();
    var changed = false;
    for (final ancestor in parents) {
      if (ancestor._isCollapsed) {
        ancestor._isCollapsed = false;
        ancestor._version++;
        changed = true;
      }
    }
    if (notify && changed) {
      // Notify from root down (reverse iteration without extra allocation)
      final ancestorList = parents.toList();
      for (var i = ancestorList.length - 1; i >= 0; i--) {
        ancestorList[i].notifyChanged();
      }
    }
  }

  /// Collapses nodes beyond [level] depth from this node.
  ///
  /// - Level 0: This node is collapsed
  /// - Level 1: This node expanded, children collapsed
  /// - Level 2: This + children expanded, grandchildren collapsed
  ///
  /// ```dart
  /// // Expand first 2 levels, collapse everything deeper
  /// root.collapseToLevel(2);
  /// ```
  void collapseToLevel(int level, {bool notify = true}) {
    ensureActive();
    final changed = <Node<T>>[];
    final stack = <(Node<T>, int)>[(this, 0)];
    while (stack.isNotEmpty) {
      final (node, currentLevel) = stack.removeLast();
      final shouldCollapse = currentLevel >= level;
      if (node._isCollapsed != shouldCollapse) {
        node._isCollapsed = shouldCollapse;
        node._version++;
        changed.add(node);
      }
      final children = node._children.values.toList(growable: false);
      final nextLevel = currentLevel + 1;
      for (var i = children.length - 1; i >= 0; i--) {
        stack.add((children[i], nextLevel));
      }
    }

    if (notify && changed.isNotEmpty) {
      for (final node in changed) {
        node.notifyChanged();
      }
    }
  }

  /// Expands all nodes in the subtree.
  void expandAll({bool notify = true}) {
    ensureActive();
    final changed = <Node<T>>[];

    for (final node in descendants()) {
      if (node._isCollapsed) {
        node._isCollapsed = false;
        node._version++;
        changed.add(node);
      }
    }

    if (notify && changed.isNotEmpty) {
      for (final node in changed) {
        node.notifyChanged();
      }
    }
  }

  /// Collapses all nodes in the subtree.
  void collapseAll({bool notify = true}) {
    ensureActive();
    final changed = <Node<T>>[];

    for (final node in descendants()) {
      if (!node._isCollapsed) {
        node._isCollapsed = true;
        node._version++;
        changed.add(node);
      }
    }

    if (notify && changed.isNotEmpty) {
      for (final node in changed) {
        node.notifyChanged();
      }
    }
  }

  // ===========================================================================
  // Tree Iteration
  // ===========================================================================

  /// Returns all nodes in this subtree, including this node.
  ///
  /// Defaults to breadth-first (BFS) traversal; when [depthFirst] is `true`,
  /// traverses in depth-first (DFS) pre-order instead.
  ///
  /// ```dart
  /// // BFS: root, child1, child2, grandchild1, grandchild2
  /// for (final node in root.descendants()) { }
  ///
  /// // DFS: root, child1, grandchild1, child2, grandchild2
  /// for (final node in root.descendants(depthFirst: true)) { }
  /// ```
  Iterable<Node<T>> descendants({bool depthFirst = false}) sync* {
    if (depthFirst) {
      // DFS pre-order using stack
      final stack = <Node<T>>[this];
      while (stack.isNotEmpty) {
        final node = stack.removeLast();
        yield node;
        // Add children in reverse so first child is processed first
        final children = node._children.values.toList();
        for (var i = children.length - 1; i >= 0; i--) {
          stack.add(children[i]);
        }
      }
    } else {
      // BFS using queue
      final queue = Queue<Node<T>>()..add(this);
      while (queue.isNotEmpty) {
        final node = queue.removeFirst();
        yield node;
        queue.addAll(node._children.values);
      }
    }
  }

  /// Returns visible nodes in this subtree, skipping children of collapsed
  /// nodes.
  ///
  /// Useful for rendering tree views where collapsed nodes hide their
  /// descendants. Defaults to breadth-first (BFS) traversal; when [depthFirst]
  /// is `true`, traverses in depth-first (DFS) pre-order instead.
  Iterable<Node<T>> visibleDescendants({bool depthFirst = false}) sync* {
    if (depthFirst) {
      final stack = <Node<T>>[this];
      while (stack.isNotEmpty) {
        final node = stack.removeLast();
        yield node;
        if (!node._isCollapsed) {
          final children = node._children.values.toList();
          for (var i = children.length - 1; i >= 0; i--) {
            stack.add(children[i]);
          }
        }
      }
      return;
    }

    final queue = Queue<Node<T>>()..add(this);
    while (queue.isNotEmpty) {
      final node = queue.removeFirst();
      yield node;
      if (!node._isCollapsed) {
        queue.addAll(node._children.values);
      }
    }
  }

  /// All items in subtree.
  Iterable<T> get flattenedItems sync* {
    for (final node in descendants()) {
      yield* node._items;
    }
  }

  /// All keys in subtree.
  Iterable<String> get flattenedKeys sync* {
    for (final node in descendants()) {
      for (final item in node._items) {
        yield node.keyOf(item);
      }
    }
  }

  /// Total item count in subtree.
  ///
  /// Cached and invalidated on structural or item-count mutations.
  /// Uses hybrid recursion: recursive for shallow trees, iterative for deep.
  int get flattenedLength => _cachedFlattenedLength ?? _flattenedLength(0);

  int _flattenedLength(int depth) {
    final cached = _cachedFlattenedLength;
    if (cached != null) return cached;

    // Switch to iterative if we're too deep (prevents stack overflow)
    if (depth > _recursionThreshold) {
      return _flattenedLengthIterative();
    }

    var count = _items.length;
    for (final child in _children.values) {
      count += child._flattenedLength(depth + 1);
    }
    return _cachedFlattenedLength = count;
  }

  int _flattenedLengthIterative() {
    final order = <Node<T>>[];
    final stack = <Node<T>>[this];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (node._cachedFlattenedLength != null) continue;
      order.add(node);
      node._children.values.forEach(stack.add);
    }
    for (var i = order.length - 1; i >= 0; i--) {
      final node = order[i];
      var count = node._items.length;
      for (final child in node._children.values) {
        count += child._cachedFlattenedLength!;
      }
      node._cachedFlattenedLength = count;
    }
    return _cachedFlattenedLength!;
  }

  /// Leaf nodes (nodes with no children).
  ///
  /// Uses hybrid recursion: recursive for shallow trees, iterative for deep.
  Iterable<Node<T>> get leaves => _leaves(0);

  Iterable<Node<T>> _leaves(int depth) sync* {
    // Switch to iterative if we're too deep (prevents stack overflow)
    if (depth > _recursionThreshold) {
      yield* _leavesIterative();
      return;
    }

    if (_children.isEmpty) {
      yield this;
    } else {
      for (final child in _children.values) {
        yield* child._leaves(depth + 1);
      }
    }
  }

  Iterable<Node<T>> _leavesIterative() sync* {
    final stack = <Node<T>>[this];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (node._children.isEmpty) {
        yield node;
      } else {
        final children = node._children.values.toList(growable: false);
        for (var i = children.length - 1; i >= 0; i--) {
          stack.add(children[i]);
        }
      }
    }
  }

  /// Nodes at specific depth from this node.
  Iterable<Node<T>> nodesAtDepth(int targetDepth) sync* {
    if (targetDepth < 0) return;
    final stack = <(Node<T>, int)>[(this, 0)];
    while (stack.isNotEmpty) {
      final (node, depth) = stack.removeLast();
      if (depth == targetDepth) {
        yield node;
        continue;
      }
      final children = node._children.values.toList(growable: false);
      final nextDepth = depth + 1;
      for (var i = children.length - 1; i >= 0; i--) {
        stack.add((children[i], nextDepth));
      }
    }
  }

  // ===========================================================================
  // Item Iteration
  // ===========================================================================

  /// Items in this node in reverse order.
  Iterable<T> get reversedItems => _items.reversed;

  /// All items in subtree, with option to traverse depth-first.
  ///
  /// By default uses breadth-first traversal.
  Iterable<T> flattenedItemsDfs({bool depthFirst = false}) sync* {
    for (final node in descendants(depthFirst: depthFirst)) {
      yield* node._items;
    }
  }

  // ===========================================================================
  // Tree Utilities
  // ===========================================================================

  /// Sibling nodes (nodes with the same parent), excluding this node.
  ///
  /// Returns empty if this is a root node.
  Iterable<Node<T>> get siblings sync* {
    final p = _parent;
    if (p == null) return;
    for (final child in p._children.values) {
      if (child.id != id) yield child;
    }
  }

  /// Path from root to this node (inclusive).
  ///
  /// Useful for breadcrumb navigation.
  ///
  /// ```dart
  /// // For node at path: root > folder > subfolder
  /// final path = subfolder.pathFromRoot;
  /// // Returns: [root, folder, subfolder]
  /// ```
  List<Node<T>> get pathFromRoot {
    final path = <Node<T>>[this];
    var p = _parent;
    while (p != null) {
      path.add(p);
      p = p._parent;
    }
    // Reverse in place instead of creating new list
    for (var i = 0; i < path.length ~/ 2; i++) {
      final j = path.length - 1 - i;
      final temp = path[i];
      path[i] = path[j];
      path[j] = temp;
    }
    return path;
  }

  /// Returns whether this node is an ancestor of [other].
  ///
  /// Returns `false` if [other] is this node.
  bool isAncestorOf(Node<T> other) {
    var p = other._parent;
    while (p != null) {
      if (identical(p, this)) return true;
      p = p._parent;
    }
    return false;
  }

  /// Returns whether this node is a descendant of [other].
  ///
  /// Returns `false` if [other] is this node.
  bool isDescendantOf(Node<T> other) => other.isAncestorOf(this);

  /// Returns whether this node is a sibling of [other].
  bool isSiblingOf(Node<T> other) =>
      _parent != null &&
      identical(_parent, other._parent) &&
      !identical(this, other);

  /// Lowest common ancestor of this node and [other].
  ///
  /// Returns `null` if nodes are in different trees.
  Node<T>? commonAncestorWith(Node<T> other) {
    final thisAncestors = Set<Node<T>>.identity()
      ..add(this)
      ..addAll(parents);

    if (thisAncestors.contains(other)) return other;
    for (final p in other.parents) {
      if (thisAncestors.contains(p)) return p;
    }
    return null;
  }

  // ===========================================================================
  // Search Utilities
  // ===========================================================================

  /// Finds first item matching [test] in this node and descendants.
  ///
  /// Returns `null` if no match found.
  ///
  /// ```dart
  /// final task = root.findFirstItem((t) => t.id == 'task-123');
  /// ```
  T? findFirstItem(bool Function(T item) test, {bool depthFirst = false}) {
    for (final node in descendants(depthFirst: depthFirst)) {
      for (final item in node._items) {
        if (test(item)) return item;
      }
    }
    return null;
  }

  /// Finds all items matching [test] in this node and descendants.
  ///
  /// ```dart
  /// final completedTasks = root.findAllItems((t) => t.isDone);
  /// ```
  Iterable<T> findAllItems(
    bool Function(T item) test, {
    bool depthFirst = false,
  }) sync* {
    for (final node in descendants(depthFirst: depthFirst)) {
      for (final item in node._items) {
        if (test(item)) yield item;
      }
    }
  }

  /// Finds first node matching [test] in this node and descendants.
  ///
  /// Returns `null` if no match found.
  ///
  /// ```dart
  /// final inboxNode = root.findFirstNode((n) => n.id == 'inbox');
  /// final nodeWithItems = root.findFirstNode((n) => n.isNotEmpty);
  /// ```
  Node<T>? findFirstNode(
    bool Function(Node<T> node) test, {
    bool depthFirst = false,
  }) {
    for (final node in descendants(depthFirst: depthFirst)) {
      if (test(node)) return node;
    }
    return null;
  }

  /// Finds all nodes matching [test] in this node and descendants.
  ///
  /// ```dart
  /// final emptyNodes = root.findAllNodes((n) => n.isEmpty);
  /// final expandedNodes = root.findAllNodes((n) => n.isExpanded);
  /// ```
  Iterable<Node<T>> findAllNodes(
    bool Function(Node<T> node) test, {
    bool depthFirst = false,
  }) sync* {
    for (final node in descendants(depthFirst: depthFirst)) {
      if (test(node)) yield node;
    }
  }

  /// Returns whether any item in this subtree matches [test].
  bool anyItem(bool Function(T item) test, {bool depthFirst = false}) {
    // Not through findFirstItem: a nullable T's null item may be the match.
    for (final node in descendants(depthFirst: depthFirst)) {
      for (final item in node._items) {
        if (test(item)) return true;
      }
    }
    return false;
  }

  /// Returns whether all items in this subtree match [test].
  ///
  /// Returns `true` for an empty subtree.
  bool everyItem(bool Function(T item) test, {bool depthFirst = false}) {
    for (final node in descendants(depthFirst: depthFirst)) {
      for (final item in node._items) {
        if (!test(item)) return false;
      }
    }
    return true;
  }

  /// Returns shallow nodes matching [test].
  ///
  /// "Shallow" means if a node matches, its children are not explored,
  /// even if they also match. Only the top-most matching node in each
  /// branch is included.
  ///
  /// ```dart
  /// // Find top-level folders that are empty (not their empty subfolders)
  /// final topEmptyFolders = root.findShallowNodes((n) => n.isEmpty);
  /// ```
  Iterable<Node<T>> findShallowNodes(bool Function(Node<T> node) test) sync* {
    final stack = <Node<T>>[this];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (test(node)) {
        yield node;
        // Don't explore children - this is the "shallow" behavior
      } else {
        // Add children in reverse for pre-order traversal
        final children = node._children.values.toList();
        for (var i = children.length - 1; i >= 0; i--) {
          stack.add(children[i]);
        }
      }
    }
  }

  /// Finds the first child node at the specified depth level.
  ///
  /// [level] is relative to this node (0 = this node, 1 = children, etc.).
  ///
  /// ```dart
  /// //         A (level 0)
  /// //        / \
  /// //       B   E (level 1)
  /// //      /   / \
  /// //     C   F   G (level 2)
  /// //    /
  /// //   D (level 3)
  /// //
  /// // root.firstNodeAtLevel(2) => C
  /// ```
  Node<T>? firstNodeAtLevel(int level) {
    if (level < 0) return null;
    final stack = <(Node<T>, int)>[(this, 0)];
    while (stack.isNotEmpty) {
      final (node, depth) = stack.removeLast();
      if (depth == level) return node;
      final children = node._children.values.toList(growable: false);
      final nextDepth = depth + 1;
      for (var i = children.length - 1; i >= 0; i--) {
        stack.add((children[i], nextDepth));
      }
    }
    return null;
  }

  /// Finds the last child node at the specified depth level.
  ///
  /// [level] is relative to this node (0 = this node, 1 = children, etc.).
  ///
  /// ```dart
  /// //         A (level 0)
  /// //        / \
  /// //       B   E (level 1)
  /// //      /   / \
  /// //     C   F   G (level 2)
  /// //    /
  /// //   D (level 3)
  /// //
  /// // root.lastNodeAtLevel(2) => G
  /// ```
  Node<T>? lastNodeAtLevel(int level) {
    if (level < 0) return null;
    final stack = <(Node<T>, int)>[(this, 0)];
    while (stack.isNotEmpty) {
      final (node, depth) = stack.removeLast();
      if (depth == level) return node;
      final nextDepth = depth + 1;
      for (final child in node._children.values) {
        stack.add((child, nextDepth));
      }
    }
    return null;
  }

  /// Counts nodes from root to the first node matching [test].
  ///
  /// Returns -1 if no matching node is found.
  ///
  /// When [includeCollapsed] is `false`, collapsed nodes' children are skipped.
  ///
  /// ```dart
  /// // Useful for scrolling to a node in a virtual list
  /// final index = root.countNodesToMatch((n) => n.id == 'target');
  /// if (index >= 0) scrollController.jumpToIndex(index);
  /// ```
  int countNodesToMatch(
    bool Function(Node<T> node) test, {
    bool includeCollapsed = true,
  }) {
    var count = 0;
    final iterator = includeCollapsed ? descendants() : visibleDescendants();

    for (final node in iterator) {
      if (test(node)) return count;
      count++;
    }
    return -1;
  }

  /// Filters the tree and returns new root nodes matching [test].
  ///
  /// Creates a new tree structure containing only nodes that match [test].
  /// If a parent matches, all its descendants are included in the copy.
  /// If a parent doesn't match but a child does, the child becomes a new root.
  ///
  /// Items are preserved in matching nodes.
  ///
  /// ```dart
  /// // Filter to only nodes containing items
  /// final nonEmptyRoots = root.filterNodes((n) => n.isNotEmpty);
  ///
  /// // Filter to specific category
  /// final workNodes = root.filterNodes((n) => n.id.startsWith('work'));
  /// ```
  List<Node<T>> filterNodes(bool Function(Node<T> node) test) {
    final result = <Node<T>>[];
    final stack = <Node<T>>[this];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (test(node)) {
        // Node matches - include it with all its descendants
        result.add(node.clone());
        continue;
      }
      final children = node._children.values.toList(growable: false);
      for (var i = children.length - 1; i >= 0; i--) {
        stack.add(children[i]);
      }
    }
    return result;
  }

  // ===========================================================================
  // Clone and Copy
  // ===========================================================================

  /// Creates a copy of this node.
  ///
  /// Defaults to a deep copy including all descendants; when [deep] is `false`,
  /// returns a shallow copy with only this node's items and no children.
  ///
  /// The [newId] parameter allows specifying a different id for the clone.
  ///
  /// Uses hybrid recursion: recursive for shallow trees, iterative for deep.
  ///
  /// ```dart
  /// // Deep copy - includes all children
  /// final copy = node.clone();
  ///
  /// // Shallow copy - only items, no children
  /// final shallow = node.clone(deep: false);
  ///
  /// // Clone with new id
  /// final renamed = node.clone(newId: 'copy-of-node');
  /// ```
  Node<T> clone({bool deep = true, String? newId}) {
    if (deep) {
      return _cloneDeep(newId, 0);
    }
    return _cloneShallow(newId);
  }

  Node<T> _cloneShallow(String? newId) {
    return Node<T>(
      id: newId ?? id,
      keyOf: keyOf,
      extra: extra,
      sectionValue: sectionValue,
      items: _items,
    ).._isCollapsed = _isCollapsed;
  }

  Node<T> _cloneDeep(String? newId, int depth) {
    // Switch to iterative if we're too deep (prevents stack overflow)
    if (depth > _recursionThreshold) {
      return _cloneDeepIterative(newId);
    }

    final cloned = _cloneShallow(newId);
    for (final child in _children.values) {
      final childClone = child._cloneDeep(null, depth + 1);
      cloned.addChild(childClone, notify: false);
    }
    return cloned;
  }

  Node<T> _cloneDeepIterative(String? newId) {
    // Clone tree iteratively using parallel stacks for original and
    // cloned nodes
    final cloned = _cloneShallow(newId);

    // Stack of (original, clonedParent) pairs to process (pushed in reverse so
    // LIFO popping preserves original child insertion order).
    final stack = <(Node<T>, Node<T>)>[];
    final rootChildren = _children.values.toList();
    for (var i = rootChildren.length - 1; i >= 0; i--) {
      stack.add((rootChildren[i], cloned));
    }

    while (stack.isNotEmpty) {
      final (original, clonedParent) = stack.removeLast();
      final childClone = original._cloneShallow(null);
      clonedParent.addChild(childClone, notify: false);

      final grandchildren = original._children.values.toList();
      for (var i = grandchildren.length - 1; i >= 0; i--) {
        stack.add((grandchildren[i], childClone));
      }
    }

    return cloned;
  }

  /// Creates a new node with optionally modified properties.
  ///
  /// All unspecified properties are copied from this node. Pass `null`
  /// explicitly for [extra] to clear it; omit it to preserve the existing
  /// value. Items and children can be optionally replaced.
  ///
  /// ```dart
  /// final modified = node.copyWith(
  ///   id: 'new-id',
  ///   extra: {'label': 'Modified'},
  /// );
  /// ```
  Node<T> copyWith({
    String? id,
    KeyOf<T>? keyOf,
    Object? extra = _unset,
    Iterable<T>? items,
    Iterable<Node<T>>? children,
    bool? isCollapsed,
  }) {
    return Node<T>(
      id: id ?? this.id,
      keyOf: keyOf ?? this.keyOf,
      extra: identical(extra, _unset) ? this.extra : extra,
      sectionValue: sectionValue,
      items: items ?? _items,
      children:
          children ?? [for (final child in _children.values) child.clone()],
    ).._isCollapsed = isCollapsed ?? _isCollapsed;
  }

  // ===========================================================================
  // Comparison
  // ===========================================================================

  /// Compares only this node's items with [other]'s items (shallow comparison).
  ///
  /// Does not compare children. Uses [keyOf] to compare item identity.
  ///
  /// ```dart
  /// if (node1.shallowEquals(node2)) {
  ///   print('Same items in this level');
  /// }
  /// ```
  bool shallowEquals(Node<T> other) {
    if (length != other.length) return false;

    for (var i = 0; i < _items.length; i++) {
      if (keyOf(_items[i]) != other.keyOf(other._items[i])) return false;
    }
    return true;
  }

  /// Compares this node and all descendants with [other] (deep comparison).
  ///
  /// Compares structure, items, and collapse state.
  ///
  /// Uses hybrid recursion: recursive for shallow trees, iterative for deep.
  bool deepEquals(Node<T> other) => _deepEquals(other, 0);

  bool _deepEquals(Node<T> other, int depth) {
    if (id != other.id) return false;
    if (!shallowEquals(other)) return false;
    if (_isCollapsed != other._isCollapsed) return false;
    if (childCount != other.childCount) return false;

    // Switch to iterative if we're too deep (prevents stack overflow)
    if (depth > _recursionThreshold) {
      return _deepEqualsIterative(other);
    }

    for (final child in _children.values) {
      final otherChild = other._children[child.id];
      if (otherChild == null) return false;
      if (!child._deepEquals(otherChild, depth + 1)) return false;
    }
    return true;
  }

  bool _deepEqualsIterative(Node<T> other) {
    // Stack of (thisNode, otherNode) pairs to compare
    final stack = <(Node<T>, Node<T>)>[(this, other)];

    while (stack.isNotEmpty) {
      final (a, b) = stack.removeLast();

      if (a.id != b.id) return false;
      if (!a.shallowEquals(b)) return false;
      if (a._isCollapsed != b._isCollapsed) return false;
      if (a.childCount != b.childCount) return false;

      for (final child in a._children.values) {
        final otherChild = b._children[child.id];
        if (otherChild == null) return false;
        stack.add((child, otherChild));
      }
    }
    return true;
  }

  // ===========================================================================
  // State Serialization
  // ===========================================================================

  /// Returns a [CollapseSnapshot] containing the IDs of all collapsed nodes
  /// in the subtree rooted at this node.
  ///
  /// Suitable for persisting expand/collapse state across sessions or URLs.
  ///
  /// Capturing and restoring collapse state:
  ///
  /// ```dart
  /// // Capture current collapse state
  /// final snapshot = root.captureCollapseState();
  ///
  /// // Serialize to JSON for storage
  /// final json = snapshot.toJson();
  /// localStorage.setItem('collapse', jsonEncode(json));
  ///
  /// // Or convert to URL query string
  /// final url = '/tree?${snapshot.toQueryString()}';
  ///
  /// // Later, restore the state
  /// final savedJson = jsonDecode(localStorage.getItem('collapse'));
  /// final restored = CollapseSnapshot.fromJson(savedJson);
  /// root.restoreCollapseState(restored);
  /// ```
  CollapseSnapshot captureCollapseState() {
    final collapsedIds = <String>{};

    for (final node in descendants()) {
      if (node._isCollapsed) {
        collapsedIds.add(node.id);
      }
    }

    return CollapseSnapshot._(Set.unmodifiable(collapsedIds));
  }

  /// Restores collapse state from a [CollapseSnapshot].
  ///
  /// Nodes with IDs in the snapshot are collapsed; all others are expanded.
  /// Node IDs in the snapshot that don't exist in this tree are ignored.
  ///
  /// Restoring collapse state from a URL:
  ///
  /// ```dart
  /// // From URL query string
  /// final fromUrl = CollapseSnapshot.fromQueryString(
  ///   Uri.parse(url).query,
  /// );
  /// root.restoreCollapseState(fromUrl);
  ///
  /// // From stored JSON
  /// final fromJson = CollapseSnapshot.fromJson(savedJson);
  /// root.restoreCollapseState(fromJson);
  /// ```
  void restoreCollapseState(CollapseSnapshot snapshot, {bool notify = true}) {
    ensureActive();
    final changed = <Node<T>>[];

    for (final node in descendants()) {
      final shouldCollapse = snapshot._collapsedIds.contains(node.id);
      if (node._isCollapsed != shouldCollapse) {
        node._isCollapsed = shouldCollapse;
        node._version++;
        changed.add(node);
      }
    }

    if (notify && changed.isNotEmpty) {
      for (final node in changed) {
        node.notifyChanged();
      }
    }
  }

  // ===========================================================================
  // Lifecycle
  // ===========================================================================

  /// Iteratively clears items, caches, child references, parent links, and
  /// listeners across this node and all of its descendants without permanently
  /// closing them.
  ///
  /// Uses an explicit stack rather than recursion so deep trees do not overflow
  /// the call stack. For terminal disposal that rejects subsequent writes and
  /// listener registrations, call [close].
  @override
  void dispose() {
    // IMPORTANT: Use iterative (not recursive) disposal to avoid stack
    // overflow.
    // Deep trees (e.g., 10,000+ nodes in a linear chain) will overflow the call
    // stack with recursive dispose. See memory_benchmark.dart for test cases.
    final stack = <Node<T>>[this];

    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      node._items.clear();
      node._keyMap?.clear();
      node._keyMap = null;
      node._positions = null;
      node._positionsVersion = -1;
      node._cachedHeight = null;
      node._cachedFlattenedLength = null;
      node._nodeIndex = null;
      node._nodeIndexHasDuplicates = false;

      // Add children to stack for processing
      node._children.values.forEach(stack.add);
      node._children.clear();
      node._parent = null;
      node._disposeListeners();
    }

    super.dispose();
  }

  void _disposeListeners() => super.dispose();

  @override
  String toString() => 'Node($id, items: $length, children: $childCount)';
}

// =============================================================================
// Collapse Snapshot (Serialization)
// =============================================================================

/// {@template mz_collection.collapse_snapshot}
/// Serializable snapshot of tree collapse/expand state.
///
/// Supports JSON and URL query-string serialization for persisting and
/// restoring tree expansion configurations.
///
/// ## JSON Serialization
///
/// Serialize collapse state to JSON:
///
/// ```dart
/// final snapshot = root.captureCollapseState();
///
/// // To JSON
/// final json = snapshot.toJson();
/// // Result: {'collapsedIds': ['folder-1', 'folder-2']}
///
/// // From JSON
/// final restored = CollapseSnapshot.fromJson(json);
/// ```
///
/// ## URL Query String
///
/// Serialize collapse state to URL query string:
///
/// ```dart
/// final snapshot = root.captureCollapseState();
///
/// // To query string
/// final query = snapshot.toQueryString();
/// // Result: 'collapsed=folder-1,folder-2'
///
/// // Build URL
/// final url = '/tree?$query';
///
/// // From query string
/// final restored = CollapseSnapshot.fromQueryString(query);
/// ```
///
/// See also:
///
/// * [Node.captureCollapseState], which creates a snapshot from live state.
/// * [Node.restoreCollapseState], which restores state from a snapshot.
/// {@endtemplate}
@immutable
class CollapseSnapshot {
  const CollapseSnapshot._(this._collapsedIds, [this._expandedIds]);

  /// Creates an empty collapse snapshot (all nodes at default expansion).
  const CollapseSnapshot.empty()
    : _collapsedIds = const {},
      _expandedIds = null;

  /// Creates a collapse snapshot from a set of collapsed node IDs and optional
  /// explicitly expanded node IDs (used by trees with
  /// `initiallyExpanded: false` and grouped trees).
  factory CollapseSnapshot.fromIds(
    Set<String> collapsedIds, {
    Set<String>? expandedIds,
  }) {
    if (collapsedIds.isEmpty && expandedIds == null) {
      return const CollapseSnapshot.empty();
    }
    return CollapseSnapshot._(
      collapsedIds.isEmpty ? const {} : Set.unmodifiable(collapsedIds),
      expandedIds == null
          ? null
          : (expandedIds.isEmpty ? const {} : Set.unmodifiable(expandedIds)),
    );
  }

  /// Creates a snapshot from a JSON map.
  ///
  /// Reads `'collapsedIds'` and optional `'expandedIds'`. Malformed values are
  /// skipped instead of throwing.
  factory CollapseSnapshot.fromJson(Map<String, dynamic> json) {
    final idsList = json['collapsedIds'];
    final collapsed = idsList is List
        ? idsList.whereType<String>().toSet()
        : const <String>{};
    final hasExpanded = json.containsKey('expandedIds');
    final expList = json['expandedIds'];
    final expanded = hasExpanded && expList is List
        ? expList.whereType<String>().toSet()
        : null;
    if (collapsed.isEmpty && expanded == null) {
      return const CollapseSnapshot.empty();
    }
    return CollapseSnapshot._(
      collapsed.isEmpty ? const {} : Set.unmodifiable(collapsed),
      expanded == null
          ? null
          : (expanded.isEmpty ? const {} : Set.unmodifiable(expanded)),
    );
  }

  /// Creates a snapshot from a URL query string.
  ///
  /// Parses the `collapsed` and optional `expanded` parameters with
  /// comma-separated node IDs.
  factory CollapseSnapshot.fromQueryString(String queryString) {
    if (queryString.isEmpty) return const CollapseSnapshot.empty();

    final params = rawQueryParameters(queryString);
    final collapsedValue = params['collapsed'];
    final collapsed = (collapsedValue == null || collapsedValue.isEmpty)
        ? const <String>{}
        : decodeQueryList(collapsedValue).toSet();
    final hasExpanded = params.containsKey('expanded');
    final expandedValue = params['expanded'];
    final expanded = !hasExpanded
        ? null
        : (expandedValue == null || expandedValue.isEmpty)
        ? const <String>{}
        : decodeQueryList(expandedValue).toSet();
    if (collapsed.isEmpty && expanded == null) {
      return const CollapseSnapshot.empty();
    }
    return CollapseSnapshot._(
      collapsed.isEmpty ? const {} : Set.unmodifiable(collapsed),
      expanded == null
          ? null
          : (expanded.isEmpty ? const {} : Set.unmodifiable(expanded)),
    );
  }

  final Set<String> _collapsedIds;
  final Set<String>? _expandedIds;

  /// All collapsed node IDs recorded in this snapshot.
  Set<String> get collapsedIds => _collapsedIds;

  /// Whether this snapshot explicitly carries branch expansion state (e.g.
  /// from an item tree or grouped tree controller).
  bool get hasExpandedIds => _expandedIds != null;

  /// Node IDs explicitly recorded as expanded in this snapshot (for example
  /// opened branches in a tree whose default is collapsed).
  Set<String> get expandedIds => _expandedIds ?? const {};

  /// Whether this snapshot records neither collapsed nor expanded node IDs.
  bool get isEmpty => _collapsedIds.isEmpty && (_expandedIds?.isEmpty ?? true);

  /// Whether this snapshot records at least one node ID.
  bool get isNotEmpty => !isEmpty;

  /// Number of collapsed node IDs in this snapshot.
  int get length => _collapsedIds.length;

  /// Returns whether [nodeId] is collapsed in this snapshot.
  bool isCollapsed(String nodeId) => _collapsedIds.contains(nodeId);

  /// Returns whether [nodeId] is explicitly recorded as expanded in this
  /// snapshot.
  bool isExpanded(String nodeId) => _expandedIds?.contains(nodeId) ?? false;

  /// Converts this snapshot to a JSON-serializable map.
  ///
  /// The resulting map can be encoded with `jsonEncode` and stored or
  /// transmitted.
  Map<String, dynamic> toJson() {
    return {
      'collapsedIds': _collapsedIds.toList(),
      if (_expandedIds case final expanded?) 'expandedIds': expanded.toList(),
    };
  }

  /// Converts this snapshot to a URL query string.
  ///
  /// Format: `collapsed={id1},{id2}` (and `&expanded={id3}` when expanded IDs
  /// are present). IDs are URL-encoded. Empty snapshots produce an empty
  /// string.
  String toQueryString() {
    if (isEmpty) return '';
    final parts = <String>[
      if (_collapsedIds.isNotEmpty)
        'collapsed=${_collapsedIds.map(Uri.encodeComponent).join(',')}',
      if (_expandedIds case final expanded? when expanded.isNotEmpty)
        'expanded=${expanded.map(Uri.encodeComponent).join(',')}',
    ];
    return parts.join('&');
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! CollapseSnapshot) return false;
    if (_collapsedIds.length != other._collapsedIds.length) return false;
    final a = expandedIds;
    final b = other.expandedIds;
    if (a.length != b.length) return false;
    return _collapsedIds.containsAll(other._collapsedIds) && a.containsAll(b);
  }

  // Unordered: == compares the ids as sets.
  @override
  int get hashCode => expandedIds.isEmpty
      ? Object.hashAllUnordered(_collapsedIds)
      : Object.hash(
          Object.hashAllUnordered(_collapsedIds),
          Object.hashAllUnordered(expandedIds),
        );

  @override
  String toString() => expandedIds.isEmpty
      ? 'CollapseSnapshot($_collapsedIds)'
      : 'CollapseSnapshot(collapsed: $_collapsedIds, expanded: $expandedIds)';
}
