/// Builds the sections of a grouped collection.
library;

import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../query/group_manager.dart';
import '../query/sort_manager.dart';
import 'expansion_state.dart';
import 'group_id.dart';
import 'node.dart';

/// A section that exists whether it holds items or not
/// (`CollectionController.declareSections`).
@immutable
final class SectionDeclaration {
  /// Creates a declaration of the section that [values] name.
  const SectionDeclaration(this.values, {this.totalCount})
    : assert(totalCount == null || totalCount >= 0, 'A negative totalCount.');

  /// The group values of the section, one per level, outermost first.
  final List<Object?> values;

  /// How many items the section has where they come from, or `null` when that
  /// is not known.
  final int? totalCount;

  @override
  String toString() => 'SectionDeclaration($values, totalCount: $totalCount)';
}

/// The id of the section of [parent] for the group [key] of [option]. A section
/// has its option as its extra, also before it is part of the structure.
@internal
String groupNodeId(
  Node<Object?> parent,
  GroupOption<Object?, dynamic> option,
  String key,
) => groupIdOf(parent.extra == null ? null : parent.id, option.id, key);

/// How the groups of [option] read the open ones from [state].
@internal
NodeExpansion groupExpansionOf(
  ExpansionState state,
  GroupOption<Object?, dynamic> option,
) => NodeExpansion(
  state,
  .group,
  startsExpanded: !(option.collapsed && option.collapsible),
);

/// Builds grouped sections from items in local sort order, one grouping
/// level at a time, in bounded [step]s (synchronous rebuilds run it to the
/// end; sliced rebuilds yield between steps).
///
/// Groups of an option with a `sortOption` are ordered by it, and groups it
/// ties by their first item in [items] (display) order. The [declared] ones of
/// another option come first, in declaration order, and the others follow by
/// their first appearance in source order ([source] when the items are
/// sorted, otherwise the order of [items]). Items with no key at a level
/// stay at that level as direct items. Multi-value options put an item in
/// each of its groups. [declared] sections exist even without items.
@internal
final class GroupBuild<T> {
  GroupBuild({
    required this.items,
    required this.options,
    required this.keyOf,
    required this.source,
    required this.include,
    required this.expansion,
    this.declared = const [],
  }) : root = GroupedRoot<T>(
         keyOf: keyOf,
         levels: options,
         expansion: NodeExpansion(expansion, .root),
       ),
       _expansions = [
         for (final option in options) groupExpansionOf(expansion, option),
       ] {
    final n = items.length;
    _indices = List<int>.generate(n, (i) => i);
    _at = List<Node<T>>.filled(n, root);
    _startLevel();
  }

  // Items in local sort order.
  final List<T> items;

  // Grouping levels, outermost first.
  final List<GroupOption<T, dynamic>> options;

  // Item identity.
  final String Function(T item) keyOf;

  // All items in source order when [items] are sorted; null when [items]
  // are in source order.
  final List<T>? source;

  // Which [source] items [items] holds (the local filter), or null for all.
  final bool Function(T item)? include;

  // The declared sections, in declaration order.
  final List<SectionDeclaration> declared;

  // The collection's record of open groups.
  final ExpansionState expansion;

  // How the groups of each level read [expansion].
  final List<NodeExpansion> _expansions;

  // The structure being built.
  final GroupedRoot<T> root;

  // Placements (item index, section) still descending, in item order.
  late List<int> _indices;
  late List<Node<T>> _at;
  int _level = 0;
  int _cursor = 0;
  bool _done = false;

  // Per-level state.
  List<int> _nextIndices = [];
  List<Node<T>> _nextAt = [];
  final _buckets = <Node<T>, Map<String, _Bucket<T>>>{};
  final _direct = <Node<T>, List<T>>{};
  Node<T>? _lastParent;
  Map<String, _Bucket<T>>? _lastChildren;

  // Does all work that is left.
  void finish() {
    while (!step(1 << 30)) {}
  }

  // Processes up to [budget] placements; true when the structure is done.
  bool step(int budget) {
    if (_done) return true;
    var left = budget;
    while (left > 0) {
      if (_level < options.length) {
        if (_cursor < _indices.length) {
          final option = options[_level];
          final end = math.min(_indices.length, _cursor + left);
          for (var k = _cursor; k < end; k++) {
            _place(_indices[k], _at[k], option);
          }
          left -= end - _cursor;
          _cursor = end;
          continue;
        }
        _finishLevel(options[_level]);
        _level++;
        _cursor = 0;
        _startLevel();
        continue;
      }
      // Leaves: the remaining placements, grouped by section in item order.
      final leaves = <Node<T>, List<T>>{};
      for (var k = 0; k < _indices.length; k++) {
        (leaves[_at[k]] ??= <T>[]).add(items[_indices[k]]);
      }
      for (final MapEntry(key: node, value: list) in leaves.entries) {
        node.adoptUnique(list);
      }
      _done = true;
      return true;
    }
    return false;
  }

  // Without a group sort the declared sections are there before the items, so
  // that their place does not depend on what they hold.
  void _startLevel() {
    if (_level == options.length) return;
    final option = options[_level];
    if (option.sortOption == null) _seedDeclared(option);
  }

  void _place(int index, Node<T> parent, GroupOption<T, dynamic> option) {
    final item = items[index];
    if (option.isMultiValue) {
      final entries = option.groupEntriesFor(item);
      if (entries.isEmpty) {
        (_direct[parent] ??= <T>[]).add(item);
        return;
      }
      for (final (key, value) in entries) {
        _enter(index, item, parent, option, key, hasValue: true, value: value);
      }
      return;
    }
    final key = option.groupKeyFor(item);
    if (key == null) {
      (_direct[parent] ??= <T>[]).add(item);
    } else {
      _enter(index, item, parent, option, key);
    }
  }

  void _enter(
    int index,
    T item,
    Node<T> parent,
    GroupOption<T, dynamic> option,
    String key, {
    bool hasValue = false,
    Object? value,
  }) {
    var children = _lastChildren;
    if (!identical(parent, _lastParent) || children == null) {
      children = _lastChildren = _buckets[parent] ??= {};
      _lastParent = parent;
    }
    var entry = children[key];
    if (entry == null) {
      entry = _Bucket(
        Node<T>(
          id: groupNodeId(parent, option, key),
          keyOf: keyOf,
          extra: option,
          expansion: _expansions[_level],
        ),
        item,
        hasValue: hasValue,
        value: value,
      );
      children[key] = entry;
    }
    if (_level == options.length - 1) {
      // Last level: the item ends in this group.
      entry.items.add(item);
    } else {
      _nextIndices.add(index);
      _nextAt.add(entry.node);
    }
  }

  // Sets the [_Bucket.first] of each bucket nobody declared to the source
  // position of its first item, scanning [source] only until every one is seen
  // (instead of a rank lookup per placed item).
  void _markFirstAppearances(List<T> source) {
    var unseen = 0;
    for (final children in _buckets.values) {
      for (final bucket in children.values) {
        if (bucket.first == null) unseen++;
      }
    }
    final level = _level;
    final include = this.include;
    void visit(T item, int position, Node<T> node, int depth) {
      final option = options[depth];
      if (depth == level) {
        final children = _buckets[node];
        if (children == null) return;
        var at = 0;
        void mark(String key) {
          final bucket = children[key];
          if (bucket != null && bucket.first == null) {
            bucket
              ..first = position
              ..firstKey = at;
            unseen--;
          }
          at++;
        }

        _keysAt(item, option, depth, mark);
        return;
      }
      void descend(String key) {
        final child = node.child(groupNodeId(node, option, key));
        if (child != null) visit(item, position, child, depth + 1);
      }

      _keysAt(item, option, depth, descend);
    }

    for (var i = 0; i < source.length && unseen > 0; i++) {
      final item = source[i];
      if (include != null && !include(item)) continue;
      visit(item, i, root, 0);
    }
  }

  // Calls [visit] with [item]'s group keys at [level] ([option]'s level).
  void _keysAt(
    T item,
    GroupOption<T, dynamic> option,
    int level,
    void Function(String key) visit,
  ) {
    if (option.isMultiValue) {
      option.groupKeysFor(item).forEach(visit);
    } else if (option.groupKeyFor(item) case final key?) {
      visit(key);
    }
  }

  // Adds a bucket without items for each declared section at this level that
  // has none.
  void _seedDeclared(GroupOption<T, dynamic> option) {
    for (final SectionDeclaration(:values, :totalCount) in declared) {
      if (values.length <= _level) continue;
      Node<T> parent = root;
      for (var i = 0; i < _level; i++) {
        final key = options[i].groupKeyForValue(values[i]);
        final child = key == null
            ? null
            : parent.child(groupNodeId(parent, options[i], key));
        if (child == null) break;
        parent = child;
      }
      if (parent.depth != _level) continue;
      final key = option.groupKeyForValue(values[_level]);
      if (key == null) continue;
      final id = groupNodeId(parent, option, key);
      if (totalCount != null && values.length == _level + 1) {
        root.declaredCounts[id] = totalCount;
      }
      final children = _buckets[parent] ??= {};
      children.putIfAbsent(
        key,
        () => _Bucket<T>.declared(
          Node<T>(
            id: id,
            keyOf: keyOf,
            extra: option,
            expansion: _expansions[_level],
            sectionValue: values[_level],
          ),
          values[_level],
          children.length,
        ),
      );
    }
  }

  void _finishLevel(GroupOption<T, dynamic> option) {
    for (final MapEntry(key: parent, value: list) in _direct.entries) {
      parent.adoptUnique(list);
    }
    final sortOption = option.sortOption;
    final source = this.source;
    if (sortOption != null) {
      _seedDeclared(option);
    } else if (source != null) {
      _markFirstAppearances(source);
    }
    for (final MapEntry(key: parent, value: children) in _buckets.entries) {
      var entries = [...children.values];
      if (sortOption != null) {
        // Each group's value read once; ties keep the order of entry (of
        // their first items in [items], those without any last).
        final values = [
          for (final entry in entries)
            if (entry.hasValue)
              entry.value
            else
              option.valueBuilder(entry.sample),
        ];
        entries = [
          for (final i in sortPositions(values, [sortOption])) entries[i],
        ];
      } else if (source != null) {
        // First appearance in source order; the sections one item is the
        // first of in the order of its keys, as without a sort. Last those
        // whose items [include] hides by now: its test can read what nobody
        // told of.
        int firstOf(_Bucket<T> entry) => entry.first ?? source.length;
        entries.sort((a, b) {
          final order = firstOf(a).compareTo(firstOf(b));
          return order != 0 ? order : a.firstKey.compareTo(b.firstKey);
        });
      }
      for (final entry in entries) {
        if (entry.items.isNotEmpty) {
          entry.node.adoptUnique(entry.items, takeOwnership: true);
        }
        parent.attachFreshChild(entry.node);
      }
    }
    _buckets.clear();
    _direct.clear();
    _lastParent = null;
    _lastChildren = null;
    _indices = _nextIndices;
    _at = _nextAt;
    _nextIndices = [];
    _nextAt = [];
  }
}

/// The root of a grouped structure: it records the grouping it was built
/// with, so the structure states its own shape (O(1) to read) whatever
/// sections it holds (a first section without sub-sections, seeded empty
/// ones) and whatever the group manager holds while a sliced rebuild runs.
@internal
final class GroupedRoot<T> extends Node<T> {
  GroupedRoot({
    required super.keyOf,
    required super.expansion,
    required List<GroupOption<T, dynamic>> levels,
  }) : levels = List.unmodifiable(levels),
       multiValue = levels.any((option) => option.isMultiValue),
       super(id: 'root');

  // The grouping levels the structure was built with, outermost first.
  final List<GroupOption<T, dynamic>> levels;

  // Whether some level is a multi-value option ([GroupOption.multi]).
  final bool multiValue;

  // How many items the declared sections have where they come from, by id: of
  // those that say it.
  final declaredCounts = <String, int>{};
}

// One group being built by [GroupBuild].
final class _Bucket<T> {
  _Bucket(this.node, T sample, {this.hasValue = false, this.value})
    : _sample = sample;

  // The declared section of the group [value], before every section that has
  // to appear and after [firstKey] declared ones.
  _Bucket.declared(this.node, this.value, this.firstKey)
    : _sample = null,
      hasValue = true,
      first = -1;

  final Node<T> node;

  // Whether [value] holds the bucket's explicit group value (declared or
  // multi-value).
  final bool hasValue;

  // The explicit group value when [hasValue] is true.
  final Object? value;

  // Source position of its first item (null until known).
  int? first;

  // Where its key is among its first item's keys at its level (a
  // multi-value option gives an item several): sections an item is the
  // first of keep the order of its keys, as without a sort.
  int firstKey = 0;

  final Object? _sample;

  // Its first item in sort order (for the option's group sort); not for
  // [_Bucket.declared] ones.
  T get sample => _sample as T;

  // Its items when it is at the last level, in sort order.
  final List<T> items = [];
}
