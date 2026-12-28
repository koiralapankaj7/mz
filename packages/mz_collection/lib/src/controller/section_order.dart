/// The order of the sections of a grouped collection.
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../query/group_manager.dart';
import '../structure/group_build.dart';
import '../structure/node.dart';
import '../utils/list_utils.dart';
import 'collection_change.dart';
import 'item_order.dart';
import 'source_items.dart';

/// Most items a patch reports one by one as they leave or come (or sections
/// as they move); one that moves more reports a rebuild, which a reader
/// handles in one pass.
const maxReportedMoves = 16;

/// A section's smallest own source rank, valid for the section's
/// [Node.version] and the [SourceItems.rankEpoch] it was read at.
@internal
final class FirstRank {
  FirstRank._(this._version, this._epoch, this._rank);

  int _version;
  int _epoch;

  /// The rank.
  int get rank => _rank;
  int _rank;
}

// What decides the place of [section] among its siblings: the source rank of
// its first item in source order, or on a sorted level its first item in
// display order with the group value that gives it.
typedef _SectionPlace<T> = ({
  Node<T> section,
  int rank,
  (T,)? first,
  Object? value,
});

/// Nodes that are not in the structure yet, by id, for each parent they go
/// under.
typedef OpenedSections<T> = Map<Node<T>, Map<String, Node<T>>>;

/// The new order of the sections of a parent, and which of them may have moved.
typedef SectionOrders<T> =
    Map<Node<T>, ({Set<Node<T>> moved, List<Node<T>> order})>;

/// The order of the sections of a grouped collection among their siblings, as a
/// rebuild has it: on a level with a group sort by their first items, on
/// another one the declared ones as they were declared, then the others by
/// which appears first in source order ([goesByAppearance]).
///
/// It keeps the first rank of the sections that had to look for it.
@internal
final class SectionOrder<T> {
  SectionOrder(this._source, this._order);

  final SourceItems<T> _source;
  final ItemOrder<T> _order;

  // The smallest source rank among each section's own items under a local
  // sort (the items are in sort order, so finding it reads them all), kept
  // while the section changes only through the patches that update it
  // ([keepFirstRank]); null until [firstRankOf] first needs one.
  Expando<FirstRank>? _firstRanks;

  /// The order of the sections on the levels with a group sort, by parent, once
  /// the nodes of [firsts] have those first items of their own and the [opened]
  /// ones are below their parents; only where it changes.
  ///
  /// It asks the group sorts, so it comes before the change it is for: one that
  /// cannot read a group value throws while everything is as it was.
  SectionOrders<T> sortedOrders(
    Map<Node<T>, (T,)?> firsts, [
    OpenedSections<T> opened = const {},
  ]) {
    final byParent = LinkedHashMap<Node<T>, Set<Node<T>>>.identity();
    void place(Node<T> section, Node<T> parent) {
      if (isSortedSection(section)) {
        (byParent[parent] ??= Set.identity()).add(section);
      }
    }

    for (final node in firsts.keys.followedBy(opened.keys)) {
      for (final section in sectionsUpFrom(node)) {
        place(section, section.parent!);
      }
    }
    opened.forEach((parent, sections) {
      for (final section in sections.values) {
        place(section, parent);
      }
    });

    final firstItems = Map<Node<T>, (T,)?>.identity();
    (T,)? firstOf(Node<T> section) => firstItems.putIfAbsent(
      section,
      () => _firstItemOf(section, firsts, opened),
    );
    final orders = SectionOrders<T>.identity();
    byParent.forEach((parent, moved) {
      final option = moved.first.extra! as GroupOption<T, dynamic>;
      final order = _settledOrder(
        parent,
        [
          for (final section in parent.children)
            if (!moved.contains(section) || firstOf(section) != null) section,
          ...?opened[parent]?.values,
        ],
        moved,
        (section) {
          final first = firstOf(section);
          return (
            section: section,
            rank: -1,
            first: first,
            value: first == null
                ? null
                : _groupValueOf(parent, section, option, first.$1),
          );
        },
      );
      if (order != null) orders[parent] = (moved: moved, order: order);
    });
    return orders;
  }

  // The first item in display order under [node] (a rebuild sorts groups
  // by it), or null when it holds none, once the nodes of [firsts] have those
  // first items of their own and the [opened] ones are below their parents.
  (T,)? _firstItemOf(
    Node<T> node,
    Map<Node<T>, (T,)?> firsts,
    OpenedSections<T> opened,
  ) {
    var first = firsts.containsKey(node)
        ? firsts[node]
        : node.isEmpty
        ? null
        : (node.at(0),);
    for (final child in node.children.followedBy(
      opened[node]?.values ?? const [],
    )) {
      final candidate = _firstItemOf(child, firsts, opened);
      if (candidate != null &&
          (first == null || _order.compare(candidate.$1, first.$1) < 0)) {
        first = candidate;
      }
    }
    return first;
  }

  // Orders two sections of the level [option] under one parent as a rebuild
  // does. A sorted level goes by the group values of the sections' first items
  // in display order, then by those items; another one by which section
  // appears first in source order. Sections one item opens go in the order of
  // its keys, sections without items last.
  int _compare(
    Node<T> parent,
    GroupOption<T, dynamic> option,
    _SectionPlace<T> a,
    _SectionPlace<T> b,
  ) {
    final int result;
    if (option.sortOption case final sort?) {
      if (a.first == null || b.first == null) {
        return (a.first == null ? 1 : 0) - (b.first == null ? 1 : 0);
      }
      final byValue = sort.compare(a.value, b.value);
      result = byValue != 0
          ? byValue
          : _order.compare(a.first!.$1, b.first!.$1);
    } else {
      result = a.rank.compareTo(b.rank);
    }
    if (result != 0 || !option.isMultiValue || a.rank == _source.nextRank) {
      return result;
    }
    final opener = a.first == null
        ? _source.items[_source.indexOfRank(a.rank)]
        : a.first!.$1;
    for (final key in option.groupKeysFor(opener)) {
      final id = groupNodeId(parent, option, key);
      if (id == a.section.id) return -1;
      if (id == b.section.id) return 1;
    }
    return 0;
  }

  // The group value of [section], below [parent] on the level [option], as its
  // [first] item gives it.
  Object? _groupValueOf(
    Node<T> parent,
    Node<T> section,
    GroupOption<T, dynamic> option,
    T first,
  ) {
    if (!option.isMultiValue) return option.valueBuilder(first);
    for (final (key, value) in option.groupEntriesFor(first)) {
      if (groupNodeId(parent, option, key) == section.id) return value;
    }
    return null;
  }

  /// Puts the sections of [sorted] in their order and the [unsorted] ones,
  /// which go by first ranks that may have changed, where a rebuild puts them
  /// among their siblings (which are in order), deepest first. Returns the
  /// moves, or null when they are too many to report ([maxReportedMoves]).
  List<CollectionChange>? settle(
    SectionOrders<T> sorted, [
    Iterable<Node<T>> unsorted = const [],
  ]) {
    final byParent = LinkedHashMap<Node<T>, Set<Node<T>>>.identity();
    for (final section in unsorted) {
      if (section.parent case final parent? when parent.childCount > 1) {
        (byParent[parent] ??= Set.identity()).add(section);
      }
    }
    final orders = SectionOrders<T>.identity()..addAll(sorted);
    byParent.forEach((parent, moved) {
      final declared = [
        for (final section in parent.children)
          if (!goesByAppearance(section)) section,
      ];
      final order = _settledOrder(
        parent,
        parent.children.skip(declared.length).toList(),
        moved,
        (section) => (
          section: section,
          rank: firstRankOf(section),
          first: null,
          value: null,
        ),
      );
      if (order != null) {
        orders[parent] = (moved: moved, order: [...declared, ...order]);
      }
    });
    final parents = orders.keys.toList()
      ..sort((a, b) => b.depth.compareTo(a.depth));
    final moves = <CollectionChange>[];
    var reported = true;
    for (final parent in parents) {
      final (:moved, :order) = orders[parent]!;
      final siblings = parent.children.toList();
      if (moved.length > maxReportedMoves) {
        final position = Map<Node<T>, int>.identity();
        for (var i = 0; i < order.length; i++) {
          position[order[i]] = i;
        }
        parent.sortChildren(
          compare: (a, b) => position[a]!.compareTo(position[b]!),
          notify: false,
        );
        reported = false;
        continue;
      }
      // Each goes next to the one before it, which is in its place by then.
      for (var i = 0; i < order.length; i++) {
        final section = order[i];
        if (!moved.contains(section)) continue;
        final from = siblings.indexOf(section);
        siblings.removeAt(from);
        final to = i == 0 ? 0 : siblings.indexOf(order[i - 1]) + 1;
        siblings.insert(to, section);
        if (parent.reorderChild(from, to, notify: false)) {
          moves.add(CollectionSectionMoved.inSection(section, from, to));
        }
      }
    }
    return reported ? moves : null;
  }

  // The [siblings] below [parent], which are in order but for the [moved] ones,
  // in order by what [read] says of each; null when they are.
  List<Node<T>>? _settledOrder(
    Node<T> parent,
    List<Node<T>> siblings,
    Set<Node<T>> moved,
    _SectionPlace<T> Function(Node<T> section) read,
  ) {
    final option = moved.first.extra! as GroupOption<T, dynamic>;
    final orders = Map<Node<T>, _SectionPlace<T>>.identity();
    int compare(Node<T> a, Node<T> b) => _compare(
      parent,
      option,
      orders[a] ??= read(a),
      orders[b] ??= read(b),
    );
    // Usually they stay: their neighbours tell.
    var settled = true;
    for (var i = 1; settled && i < siblings.length; i++) {
      final (before, after) = (siblings[i - 1], siblings[i]);
      settled =
          !moved.contains(before) && !moved.contains(after) ||
          compare(before, after) <= 0;
    }
    if (settled) return null;
    final order = [
      for (final node in siblings)
        if (!moved.contains(node)) node,
    ];
    mergeOrdered(
      order,
      siblings.where(moved.contains).toList()..sort(compare),
      compare,
    );
    return order;
  }

  /// Smallest source rank among the items under [node].
  int firstRankOf(Node<T> node) {
    var first = _source.nextRank;
    if (_order.sort?.isEmpty ?? true) {
      // Without a sort (patches run only with local ones) items are in rank
      // order: each section's first item is its smallest.
      if (node.isNotEmpty) first = _source.rankOf(node.at(0));
      for (final child in node.children) {
        final rank = firstRankOf(child);
        if (rank < first) first = rank;
      }
      return first;
    }
    first = _ownFirstRank(node);
    for (final child in node.children) {
      final rank = firstRankOf(child);
      if (rank < first) first = rank;
    }
    return first;
  }

  // Smallest source rank among [node]'s own items (not its children's),
  // under a local sort: read once, then kept by the patches.
  int _ownFirstRank(Node<T> node) {
    // After every item, which is another rank once there are more of them.
    if (node.isEmpty) return _source.nextRank;
    final ranks = _firstRanks ??= Expando<FirstRank>('first rank');
    final entry = ranks[node];
    if (entry != null &&
        entry._version == node.version &&
        entry._epoch == _source.rankEpoch) {
      return entry.rank;
    }
    final first = _sourceFirstRank(node) ?? _readFirstRank(node);
    if (entry == null) {
      ranks[node] = FirstRank._(node.version, _source.rankEpoch, first);
    } else {
      entry
        .._version = node.version
        .._epoch = _source.rankEpoch
        .._rank = first;
    }
    return first;
  }

  // The rank of [node]'s first own item in source order, found among the
  // first source items (ranks follow source order): for a section of k of
  // n items about n / k reads, not k. Null when it is not among as many
  // source items as [node] holds ([_readFirstRank] then costs no more).
  int? _sourceFirstRank(Node<T> node) {
    final limit = math.min(node.length, _source.items.length);
    for (var i = 0; i < limit; i++) {
      final key = _source.keyOf(_source.items[i]);
      if (node.containsKey(key)) {
        debugCountScans(i + 1);
        return _source.rankOfKey(key);
      }
    }
    debugCountScans(limit);
    return null;
  }

  // The smallest rank among [node]'s own items, read from all of them.
  int _readFirstRank(Node<T> node) {
    var first = _source.nextRank;
    for (var i = 0; i < node.length; i++) {
      final rank = _source.rankOf(node.at(i));
      if (rank < first) first = rank;
    }
    debugCountScans(node.length);
    return first;
  }

  /// The first rank of [node]'s own items that is known, read before a patch
  /// changes the items, to hand to [keepFirstRank] after it. Null (one check)
  /// when no first rank was ever read.
  FirstRank? keptFirstRank(Node<T> node) {
    final entry = _firstRanks?[node];
    if (entry == null ||
        entry._version != node.version ||
        entry._epoch != _source.rankEpoch) {
      return null;
    }
    return entry;
  }

  /// Keeps [entry] (from [keptFirstRank]) valid after a patch that
  /// changed only [node]'s items, but did not take the first one: [joined] is
  /// the smallest rank of the items added. Without [entry] the node reads its
  /// items again when next asked.
  void keepFirstRank(Node<T> node, FirstRank? entry, {int? joined}) {
    if (entry == null) return;
    if (joined != null && joined < entry.rank) entry._rank = joined;
    entry._version = node.version;
  }

  /// Reads the first ranks of [node] and the sections above it, of those that
  /// go by them ([goesByAppearance]), into [ranks].
  void readFirstRanks(Node<T> node, Map<Node<T>, int> ranks) {
    for (final section in sectionsUpFrom(node)) {
      if (goesByAppearance(section)) ranks[section] ??= firstRankOf(section);
    }
  }
}

/// Orders sections as their items are displayed: depth first, a
/// section's children before its own items.
int compareDisplayOrder<T>(Node<T> a, Node<T> b) =>
    _compareDisplayPaths(_childPath(a), _childPath(b));

/// Sorts [entries] in place by the display order of their nodes
/// ([compareDisplayOrder]), indexing each parent's children at most once.
void sortByDisplayOrder<T, E>(
  List<E> entries,
  Node<T> Function(E entry) nodeOf,
) {
  if (entries.length < 2) return;
  final childIndices = Map<Node<T>, Map<Node<T>, int>>.identity();
  Map<Node<T>, int> indicesOf(Node<T> parent) => childIndices[parent] ??= () {
    final map = Map<Node<T>, int>.identity();
    var index = 0;
    for (final child in parent.children) {
      map[child] = index++;
    }
    return map;
  }();
  final paths = Map<Node<T>, List<int>>.identity();
  List<int> pathOf(Node<T> node) {
    if (paths[node] case final cached?) return cached;
    final reversed = <int>[];
    for (var level = node; level.hasParent; level = level.parent!) {
      final parent = level.parent!;
      reversed.add(indicesOf(parent)[level] ?? parent.childCount);
    }
    return paths[node] = reversed.length <= 1
        ? reversed
        : reversed.reversed.toList(growable: false);
  }

  final keyed = [for (final entry in entries) (pathOf(nodeOf(entry)), entry)]
    ..sort((a, b) => _compareDisplayPaths(a.$1, b.$1));
  for (var i = 0; i < keyed.length; i++) {
    entries[i] = keyed[i].$2;
  }
}

int _compareDisplayPaths(List<int> pathA, List<int> pathB) {
  final len = pathA.length < pathB.length ? pathA.length : pathB.length;
  for (var i = 0; i < len; i++) {
    if (pathA[i] != pathB[i]) return pathA[i] - pathB[i];
  }
  return pathB.length - pathA.length;
}

// The child indices from the root down to [node].
List<int> _childPath<T>(Node<T> node) {
  final path = <int>[];
  for (var level = node; level.hasParent; level = level.parent!) {
    final siblings = level.parent!.children;
    var index = 0;
    for (final sibling in siblings) {
      if (identical(sibling, level)) break;
      index++;
    }
    path.add(index);
  }
  return path.reversed.toList();
}

/// [node] and the sections above it.
List<Node<T>> sectionsUpFrom<T>(Node<T> node) => [
  for (var level = node; level.hasParent; level = level.parent!) level,
];

/// Whether [section] is on a level with a group sort.
bool isSortedSection(Node<Object?> section) => switch (section.extra) {
  GroupOption<Object?, dynamic>(:final sortOption) => sortOption != null,
  _ => false,
};

/// Whether [section] stands where it first appears in source order: its level
/// has no group sort, and nobody declared it, which gives it a place before
/// those that appear.
bool goesByAppearance(Node<Object?> section) =>
    section.sectionValue == null && !isSortedSection(section);
