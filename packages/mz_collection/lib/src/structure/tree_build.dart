/// Builds the branches of an item tree.
library;

import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../query/filter_manager.dart';
import 'expansion_state.dart';
import 'node.dart';

/// Builds an item tree in bounded [step]s: indexes items by key, keeps
/// filter matches with their ancestors (when [filter] is given), collects
/// children by parent key, then builds sections level by level with
/// siblings sorted by [sortItems]. Orphans count as roots.
@internal
final class TreeBuild<T> {
  TreeBuild({
    required this.items,
    required this.keyOf,
    required this.parentKeyOf,
    required this.filter,
    required this.sortItems,
    required this.hasHint,
    required this.branchExpansion,
    required NodeExpansion rootExpansion,
    Map<String, T>? prebuiltIndex,
  }) : root = Node<T>(id: 'root', keyOf: keyOf, expansion: rootExpansion),
       _byKey = prebuiltIndex ?? <String, T>{},
       _hasPrebuiltIndex = prebuiltIndex != null;

  final List<T> items;
  final String Function(T item) keyOf;
  final String? Function(T item) parentKeyOf;
  final FilterManager<T>? filter;
  final List<T> Function(List<T> items) sortItems;
  final bool Function(String key) hasHint;
  final NodeExpansion branchExpansion;

  // The tree.
  final Node<T> root;

  // The items in the tree, in source order.
  List<T> get kept => _kept;

  final Map<String, T> _byKey;
  final bool _hasPrebuiltIndex;
  Set<String>? _keptKeys;
  final _kept = <T>[];
  final _childrenOf = <String?, List<T>>{};
  final _pending = <(Node<T>, List<T>)>[];
  int _placed = 0;
  int _stage = 0;
  int _cursor = 0;

  // Does all work that is left.
  void finish() {
    while (!step(1 << 30)) {}
  }

  // Does up to about [budget] units of work; true when the tree is done.
  bool step(int budget) {
    var left = budget;
    while (left > 0) {
      switch (_stage) {
        case 0: // Index by key.
          if (!_hasPrebuiltIndex) {
            final end = math.min(items.length, _cursor + left);
            for (var i = _cursor; i < end; i++) {
              final item = items[i];
              _byKey[keyOf(item)] = item;
            }
            left -= end - _cursor;
            _cursor = end;
            if (_cursor < items.length) continue;
          }
          if (_byKey.containsKey('root')) {
            throw ArgumentError(
              "Item key 'root' is reserved for the tree's root node",
              'parentKeyOf',
            );
          }
          _stage = filter == null ? 2 : 1;
          _cursor = 0;
          if (filter != null) _keptKeys = <String>{};
        case 1: // Matches and their ancestors.
          final kept = _keptKeys!;
          final end = math.min(items.length, _cursor + left);
          for (var i = _cursor; i < end; i++) {
            final item = items[i];
            if (!filter!.apply(item)) continue;
            String? key = keyOf(item);
            var current = item;
            while (key != null && kept.add(key)) {
              final parent = parentKeyOf(current);
              if (parent == null) break;
              final found = _byKey[parent];
              final T parentItem;
              if (found != null) {
                parentItem = found;
              } else if (null is T && _byKey.containsKey(parent)) {
                // A nullable T's null item.
                parentItem = null as T;
              } else {
                break;
              }
              key = parent;
              current = parentItem;
            }
          }
          left -= end - _cursor;
          _cursor = end;
          if (_cursor < items.length) continue;
          _stage = 2;
          _cursor = 0;
        case 2: // Children by parent.
          final kept = _keptKeys;
          final end = math.min(items.length, _cursor + left);
          for (var i = _cursor; i < end; i++) {
            final item = items[i];
            if (kept != null && !kept.contains(keyOf(item))) continue;
            _kept.add(item);
            final parent = parentKeyOf(item);
            final known =
                parent != null &&
                _byKey.containsKey(parent) &&
                (kept == null || kept.contains(parent));
            (_childrenOf[known ? parent : null] ??= <T>[]).add(item);
          }
          left -= end - _cursor;
          _cursor = end;
          if (_cursor < items.length) continue;
          _pending.add((root, _childrenOf[null] ?? <T>[]));
          _stage = 3;
        case 3: // Sections, one sibling list at a time.
          if (_pending.isEmpty) {
            _checkAllPlaced();
            return true;
          }
          final (node, children) = _pending.removeLast();
          final sorted = sortItems(children);
          _placed += sorted.length;
          node.adoptUnique(sorted, takeOwnership: true);
          for (final item in sorted) {
            final key = keyOf(item);
            final grandchildren = _childrenOf[key];
            if (grandchildren == null && !hasHint(key)) continue;
            final branch = Node<T>(
              id: key,
              keyOf: keyOf,
              expansion: branchExpansion,
            );
            node.attachFreshChild(branch);
            if (grandchildren != null) _pending.add((branch, grandchildren));
          }
          left -= children.length + 1;
      }
    }
    if (_stage != 3 || _pending.isNotEmpty) return false;
    _checkAllPlaced();
    return true;
  }

  void _checkAllPlaced() {
    if (_placed != _kept.length) _checkParents(_kept, {});
  }

  // Checks the items that the filter hides too, once the tree is done: they
  // could not be shown without it.
  void checkHidden() {
    if (_keptKeys case final kept?) _checkParents(items, kept);
  }

  // Items whose parent chain loops back to them are never reached from the
  // root: reports them instead of dropping them. [rooted] has keys of items
  // that are reached, and gets the others.
  void _checkParents(List<T> items, Set<String> rooted) {
    final looped = <String>{};
    final cycle = <String>[];
    final path = <String>{};
    for (final item in items) {
      var key = keyOf(item);
      var current = item;
      var loops = false;
      while (!rooted.contains(key)) {
        loops = looped.contains(key) || !path.add(key);
        if (loops) {
          if (cycle.isEmpty) {
            cycle
              ..addAll(path.skipWhile((above) => above != key))
              ..add(key);
          }
          break;
        }
        final parent = parentKeyOf(current);
        // By presence: a nullable T's null item reads as null.
        if (parent == null || !_byKey.containsKey(parent)) break;
        key = parent;
        current = _byKey[parent] as T;
      }
      (loops ? looped : rooted).addAll(path);
      path.clear();
    }
    if (cycle.isEmpty) return;
    throw ArgumentError(
      'Item tree has a parent cycle: ${cycle.join(' -> ')} '
          '(items unreachable from the root: ${looped.length})',
      'parentKeyOf',
    );
  }
}
