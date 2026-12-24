import 'package:meta/meta.dart';

import '../core/query_string.dart';
import 'node.dart';

/// {@template mz_collection.collapse_snapshot}
/// Serializable snapshot of which groups and tree branches are open.
///
/// A snapshot a collection captured (`CollectionController.captureState`)
/// records what was decided: for all groups at once ([base]) and for single
/// groups and branches, also ones that are hidden or have not loaded. While a
/// filter opens the branches of its matches, it also records which of them
/// were opened or closed by hand ([decidedInFilter]), so that restoring it
/// under that filter shows the same rows. One made from ids
/// ([CollapseSnapshot.fromIds], [Node.captureCollapseState]) lists the closed
/// nodes; every other node is open.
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
  const CollapseSnapshot._({
    int? base,
    this.groups = const {},
    this.branches = const {},
    this.unversioned = const {},
    this.unversionedGrouping = const [],
    this.decidedInFilter = const {},
    bool versioned = true,
    bool othersOpen = false,
  }) : _versioned = versioned,
       base = othersOpen ? allLevels : base;

  /// Creates an empty collapse snapshot (all nodes at default expansion).
  const CollapseSnapshot.empty() : this._(versioned: false);

  /// Creates a snapshot of a collection's own record.
  @internal
  CollapseSnapshot.recorded({
    required int? base,
    required Map<String, bool> groups,
    required Map<String, bool> branches,
    required Map<String, bool> unversioned,
    required List<String> unversionedGrouping,
    required Set<String>? decidedInFilter,
  }) : this._(
         base: base,
         groups: Map.unmodifiable(groups),
         branches: Map.unmodifiable(branches),
         unversioned: Map.unmodifiable(unversioned),
         unversionedGrouping: List.unmodifiable(unversionedGrouping),
         decidedInFilter: decidedInFilter == null
             ? null
             : Set.unmodifiable(decidedInFilter),
       );

  /// Creates a collapse snapshot from node ids: [Node.id]s of groups or item
  /// keys of tree branches.
  ///
  /// Without [expandedIds] every node that [collapsedIds] does not list is
  /// open: all of them when it is empty. With them, a node in neither set
  /// has its default expansion.
  factory CollapseSnapshot.fromIds(
    Set<String> collapsedIds, {
    Set<String>? expandedIds,
  }) => CollapseSnapshot._(
    versioned: false,
    othersOpen: expandedIds == null,
    unversioned: Map.unmodifiable(_choices(collapsedIds, expandedIds)),
  );

  /// Creates a snapshot from a JSON map ([toJson]).
  ///
  /// Malformed values are skipped instead of throwing.
  factory CollapseSnapshot.fromJson(Map<String, dynamic> json) =>
      CollapseSnapshot._read(
        versioned: json.containsKey('version'),
        base: json['base'],
        matchesOpen: json['matchesOpen'],
        idsOf: (name) {
          final ids = json[name];
          return ids is List ? ids.whereType<String>() : null;
        },
      );

  /// Creates a snapshot from a URL query string ([toQueryString]).
  factory CollapseSnapshot.fromQueryString(String queryString) {
    if (queryString.isEmpty) return const CollapseSnapshot.empty();
    final params = rawQueryParameters(queryString);
    return CollapseSnapshot._read(
      versioned: params.containsKey('expansion'),
      base: params['expandedLevels'],
      matchesOpen: params['matchesOpen'],
      idsOf: (name) => switch (params[_parameters[name]]) {
        null => null,
        '' => const [],
        final value => decodeQueryList(value),
      },
    );
  }

  factory CollapseSnapshot._read({
    required bool versioned,
    required Object? base,
    required Object? matchesOpen,
    required Iterable<String>? Function(String name) idsOf,
  }) {
    final collapsed = idsOf('collapsedIds');
    final expanded = idsOf('expandedIds');
    if (!versioned) {
      return collapsed == null && expanded == null
          ? const CollapseSnapshot.empty()
          : CollapseSnapshot.fromIds({
              ...?collapsed,
            }, expandedIds: expanded?.toSet());
    }
    final levels = base == _all ? allLevels : int.tryParse('$base');
    return CollapseSnapshot.recorded(
      base: levels != null && levels >= 0 ? levels : null,
      groups: _choices(idsOf('collapsedGroups'), idsOf('expandedGroups')),
      branches: _choices(idsOf('collapsedItems'), idsOf('expandedItems')),
      unversioned: _choices(collapsed, expanded),
      unversionedGrouping: [...?idsOf('idsGroupedBy')],
      decidedInFilter: '$matchesOpen' == 'false'
          ? null
          : {...?idsOf('itemsInFilter')},
    );
  }

  /// The [base] of a snapshot that opened every level.
  static const int allLevels = 0x7fffffff;

  static const _version = 1;
  static const _all = 'all';

  // The query parameter of each list of ids in the JSON form.
  static const _parameters = {
    'collapsedGroups': 'collapsedGroups',
    'expandedGroups': 'expandedGroups',
    'collapsedItems': 'collapsedItems',
    'expandedItems': 'expandedItems',
    'itemsInFilter': 'itemsInFilter',
    'collapsedIds': 'collapsed',
    'expandedIds': 'expanded',
    'idsGroupedBy': 'idsGroupedBy',
  };

  static Map<String, bool> _choices(
    Iterable<String>? collapsed,
    Iterable<String>? expanded,
  ) => {
    for (final id in expanded ?? const <String>[]) id: true,
    for (final id in collapsed ?? const <String>[]) id: false,
  };

  /// How many levels were opened, all deeper ones being closed, by the last
  /// "expand all" ([allLevels]), "collapse all" (0) or "collapse to level";
  /// null when nodes have their default expansion.
  final int? base;

  /// Whether each group that was opened or closed by itself is open, by
  /// group id.
  @internal
  final Map<String, bool> groups;

  /// Whether each tree branch that was opened or closed by itself is open,
  /// by item key.
  @internal
  final Map<String, bool> branches;

  /// Whether each node is open, by an id without a version: a group id, the
  /// id the group had in 0.1, or an item key.
  @internal
  final Map<String, bool> unversioned;

  /// The ids of the grouping options the groups of [unversioned] are of,
  /// outermost first; empty until the collection was grouped.
  @internal
  final List<String> unversionedGrouping;

  /// The item keys of the tree branches opened or closed by themselves while
  /// the filter opened the branches of its matches, which it does for all
  /// but these; null when all were opened or closed at once.
  @internal
  final Set<String>? decidedInFilter;

  // Whether [groups] and [branches] were told apart.
  final bool _versioned;

  /// This snapshot with the nodes that were opened or closed between [from]
  /// and [to]; all of [to] where all nodes were opened or closed at once.
  @internal
  CollapseSnapshot withChanges(CollapseSnapshot from, CollapseSnapshot to) {
    if (from == to) return this;
    if (from.base != to.base) return to;
    Map<String, bool> changed(
      Map<String, bool> mine,
      Map<String, bool> from,
      Map<String, bool> to,
    ) => {
      for (final MapEntry(:key, :value) in mine.entries)
        if (to.containsKey(key) || !from.containsKey(key)) key: value,
      for (final MapEntry(:key, :value) in to.entries)
        if (from[key] != value) key: value,
    };
    final decided = _sameKeys(from.decidedInFilter, to.decidedInFilter)
        ? decidedInFilter
        : to.decidedInFilter;
    return CollapseSnapshot.recorded(
      base: base,
      groups: changed(groups, from.groups, to.groups),
      branches: changed(branches, from.branches, to.branches),
      unversioned: changed(unversioned, from.unversioned, to.unversioned),
      unversionedGrouping: unversionedGrouping,
      // A filter opens every other branch again.
      decidedInFilter: decided == null
          ? null
          : {
              ...decided,
              for (final MapEntry(:key, :value) in to.branches.entries)
                if (from.branches[key] != value) key,
            },
    );
  }

  Iterable<MapEntry<String, bool>> get _entries => groups.entries
      .followedBy(branches.entries)
      .followedBy(
        unversioned.entries,
      );

  /// The ids of the nodes this snapshot records as closed one by one.
  Set<String> get collapsedIds => Set.unmodifiable({
    for (final entry in _entries)
      if (!entry.value) entry.key,
  });

  /// The ids of the nodes this snapshot records as open one by one.
  Set<String> get expandedIds => Set.unmodifiable({
    for (final entry in _entries)
      if (entry.value) entry.key,
  });

  /// Whether this snapshot lists no node and no [base] a collection captured.
  ///
  /// One made from ids is also empty when it says that every node is open
  /// ([base] is [allLevels]).
  bool get isEmpty => _entries.isEmpty && (base == null || !_versioned);

  /// Whether this snapshot records anything.
  bool get isNotEmpty => !isEmpty;

  /// Number of [collapsedIds].
  int get length => collapsedIds.length;

  /// Returns whether [nodeId] is one of the [collapsedIds].
  bool isCollapsed(String nodeId) => _isRecorded(nodeId, open: false);

  /// Returns whether [nodeId] is one of the [expandedIds].
  bool isExpanded(String nodeId) => _isRecorded(nodeId, open: true);

  bool _isRecorded(String id, {required bool open}) =>
      groups[id] == open || branches[id] == open || unversioned[id] == open;

  /// Whether the node [id], [depth] levels below the root, is closed when
  /// nodes start open.
  @internal
  bool closes(String id, int depth) =>
      isCollapsed(id) || (depth > (base ?? allLevels) && !isExpanded(id));

  // The lists of ids of the serialized forms that hold any.
  Map<String, List<String>> get _lists {
    List<String> ids(Map<String, bool> choices, {required bool open}) => [
      for (final MapEntry(:key, :value) in choices.entries)
        if (value == open) key,
    ];
    return {
      'collapsedGroups': ids(groups, open: false),
      'expandedGroups': ids(groups, open: true),
      'collapsedItems': ids(branches, open: false),
      'expandedItems': ids(branches, open: true),
      'itemsInFilter': [...?decidedInFilter],
      'collapsedIds': ids(unversioned, open: false),
      'expandedIds': ids(unversioned, open: true),
      'idsGroupedBy': unversionedGrouping,
    }..removeWhere((_, ids) => ids.isEmpty);
  }

  // Whether an unversioned form has to say which nodes are open: leaving
  // them out opens every node it does not list.
  bool get _listsExpanded => !_versioned && base == null;

  /// Converts this snapshot to a JSON-serializable map.
  ///
  /// The resulting map can be encoded with `jsonEncode` and stored or
  /// transmitted.
  Map<String, dynamic> toJson() => {
    if (_versioned) 'version': _version,
    if (_versioned && base != null) 'base': base == allLevels ? _all : base,
    if (decidedInFilter == null) 'matchesOpen': false,
    if (!_versioned) 'collapsedIds': <String>[],
    if (_listsExpanded) 'expandedIds': <String>[],
    ..._lists,
  };

  /// Converts this snapshot to a URL query string.
  ///
  /// Format: `collapsed={id1},{id2}` for a snapshot made from ids; one a
  /// collection captured also carries its version, its [base]
  /// (`expandedLevels`) and its groups and items apart. Ids are URL-encoded.
  /// A snapshot that leaves every node at its default expansion produces an
  /// empty string.
  String toQueryString() {
    if (isEmpty && base == null) return '';
    final lists = _lists;
    return [
      if (_versioned) 'expansion=$_version',
      if (_versioned && base != null)
        'expandedLevels=${base == allLevels ? _all : base}',
      if (decidedInFilter == null) 'matchesOpen=false',
      if (!_versioned && lists.isEmpty) 'collapsed=',
      if (_listsExpanded && !lists.containsKey('expandedIds')) 'expanded=',
      for (final MapEntry(key: name, value: ids) in lists.entries)
        '${_parameters[name]}=${ids.map(Uri.encodeComponent).join(',')}',
    ].join('&');
  }

  static bool _same(Map<String, bool> a, Map<String, bool> b) =>
      a.length == b.length && a.keys.every((id) => a[id] == b[id]);

  static bool _sameKeys(Set<String>? a, Set<String>? b) =>
      a == null || b == null
      ? a == b
      : a.length == b.length && a.containsAll(b);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CollapseSnapshot &&
          base == other.base &&
          _same(groups, other.groups) &&
          _same(branches, other.branches) &&
          _same(unversioned, other.unversioned) &&
          unversionedGrouping.join('/') ==
              other.unversionedGrouping.join('/') &&
          _sameKeys(decidedInFilter, other.decidedInFilter);

  // Unordered: == compares the ids as sets.
  @override
  int get hashCode => Object.hash(
    base,
    Object.hashAllUnordered(collapsedIds),
    Object.hashAllUnordered(expandedIds),
  );

  @override
  String toString() {
    final expanded = expandedIds;
    return expanded.isEmpty
        ? 'CollapseSnapshot($collapsedIds)'
        : 'CollapseSnapshot(collapsed: $collapsedIds, expanded: $expanded)';
  }
}
