/// The nodes that show the items of a collection.
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../paging/pagination.dart';
import '../query/group_manager.dart';
import '../structure/expansion_state.dart';
import '../structure/group_build.dart';
import '../structure/node.dart';
import '../structure/tree_build.dart';
import '../utils/list_utils.dart';
import 'item_order.dart';
import 'item_places.dart';
import 'section_order.dart';
import 'source_items.dart';

/// A structure for items that the collection does not have yet: the ones it
/// shows, all of them in the order of the local sorts if there are any, and the
/// nodes.
typedef BuiltItems<T> = ({List<T> kept, List<T>? sorted, Node<T> root});

/// The structure of a collection: the nodes that hold the items its filters let
/// through, by its groups or as a tree, each in order.
///
/// It builds them, at once or in slices, and knows what they were built for:
/// the queries of the collection can be ahead of it.
@internal
final class BuiltStructure<T> {
  BuiltStructure(
    this._source,
    this._places,
    this._order,
    this._sections,
    this.expansion,
    this._paging,
  );

  final SourceItems<T> _source;
  final ItemPlaces<T> _places;
  final ItemOrder<T> _order;
  final SectionOrder<T> _sections;
  final PaginationState _paging;

  /// Which nodes are open: they read it.
  final ExpansionState expansion;

  late final _rootExpansion = NodeExpansion(expansion, .root);

  /// What the branches of a tree read.
  late final branchExpansion = NodeExpansion(expansion, .branch);

  /// The node with all others.
  Node<T> get root => _root;
  late Node<T> _root = Node<T>(
    id: 'root',
    keyOf: _source.keyOf,
    expansion: _rootExpansion,
  );

  /// Whether it is not the one of the current queries and settings: the rebuild
  /// for them runs in slices, or threw.
  bool isOutdated = false;

  /// Whether an item that is stored was nested in another one since the
  /// structure was built, which then does not say where the item is.
  bool isNestedAnew = false;

  /// Whether it is an item tree.
  bool get isTree => _isTree;
  bool _isTree = false;

  /// Whether it was built with an active filter.
  bool get isFiltered => _isFiltered;
  bool _isFiltered = false;

  /// Whether it has sections.
  bool get isGrouped => !_isTree && _root is GroupedRoot<T>;

  /// The options of its sections by level, outermost first.
  List<GroupOption<T, dynamic>> get levels => switch (_root) {
    GroupedRoot<T>(:final levels) when !_isTree => levels,
    _ => const [],
  };

  /// Whether an item can be in several sections.
  bool get isMultiValue => switch (_root) {
    GroupedRoot<T>(:final multiValue) => !_isTree && multiValue,
    _ => false,
  };

  Map<String, int> get _declaredCounts => switch (_root) {
    GroupedRoot<T>(:final declaredCounts) when !_isTree => declaredCounts,
    _ => const {},
  };

  /// Whether some section has a declared count that [totalCountOf] goes by: not
  /// while a local filter hides items, which nobody counted without the others.
  bool get goesByDeclaredCounts =>
      _declaredCounts.isNotEmpty && _places.filterTest == null;

  /// How many items [section] has, with those that are not loaded as far as
  /// they were declared.
  int totalCountOf(Node<T> section) =>
      goesByDeclaredCounts ? _countOf(section).count : section.flattenedLength;

  // How many items [section] has as far as is known, and whether that is all.
  ({int count, bool isAll}) _countOf(Node<T> section) {
    final declared = _declaredCounts[section.id];
    var count = section.length;
    var isAll = !_lacksPages(section, isCounted: declared != null);
    for (final child in section.children) {
      final below = _countOf(child);
      count += below.count;
      isAll &= below.isAll;
    }
    debugCountScans(section.childCount);
    return isAll || declared == null
        ? (count: count, isAll: isAll)
        : (count: math.max(count, declared), isAll: true);
  }

  // Whether pages of [section] are to come. One that [isCounted] lacks items
  // also while nobody has said a word about its pages. One whose paging starts
  // again holds the items from before until others take their place.
  bool _lacksPages(Node<T> section, {required bool isCounted}) {
    final id = PaginationEdge.node(section.id).id;
    final state = _paging.getState(id);
    if (state == null) return _paging.getHint(id) ?? isCounted;
    if (state.isExhausted) return false;
    if (_paging.hasHint(id) || state.token.hasMore) return true;
    return isCounted && section.isEmpty && section.children.isEmpty;
  }

  // The items it was built from, in order, until one changes.
  List<T>? _items;

  // The hinted keys it was built with, in a tree.
  Set<String> _hints = const {};

  /// Whether a paging hint says that the node with [nodeId] has more children.
  bool isHinted(String nodeId) =>
      _paging.hasHint(PaginationEdge.node(nodeId).id);

  Set<String> _hintsNow() => {
    for (final id in _paging.hintedIds)
      if (_paging.hasHint(id)) id,
  };

  /// Whether other items than those it was built with have a paging hint.
  bool get hintsChanged {
    final hints = _hintsNow();
    return hints.length != _hints.length || !hints.containsAll(_hints);
  }

  /// Whether an edit can change the structure in place now. Not one of earlier
  /// queries, settings or parents, not while a query is evaluated remotely, and
  /// not for declared sections on a sorted level: the ones without items go by
  /// their declared value there.
  bool get canPatch {
    if (isOutdated || isNestedAnew || _isTree != _places.isTree) return false;
    if (_places.filter?.remoteFilters.isNotEmpty ?? false) return false;
    if (_order.sort?.remoteSorts.isNotEmpty ?? false) return false;
    if (_places.isTree) return _isFiltered == _places.isFiltered;
    // The structure is grouped as the group manager says.
    final levels = this.levels;
    var level = 0;
    for (final option
        in _places.group?.options ?? <GroupOption<T, dynamic>>[]) {
      if (level == levels.length || !identical(levels[level], option)) {
        return false;
      }
      level++;
    }
    return level == levels.length &&
        !(levels.any((option) => option.sortOption != null) &&
            _places.declared.isNotEmpty);
  }

  /// The node at [place], or null when there is none.
  Node<T>? nodeAt(List<String> place) {
    var node = _root;
    for (final id in place) {
      final child = node.child(id);
      if (child == null) return null;
      node = child;
    }
    return node;
  }

  /// The nodes that show the stored [item], each with its index there: none
  /// when the filter hides it. Null when it is not where it belongs (it changed
  /// in place, say), which only a rebuild finds.
  List<(Node<T>, int)>? shownIn(T item) {
    final passes = _places.passes(item);
    final shown = <(Node<T>, int)>[];
    if (_places.isTree) {
      final place = _places.ancestorsOf(item);
      final node = place == null ? null : nodeAt(place);
      // A filter keeps the items above a match.
      if (!passes && !(node?.child(_source.keyOf(item))?.isNotEmpty ?? false)) {
        return shown;
      }
      final index = node == null ? -1 : _order.indexOf(node, item);
      return index < 0 ? null : [(node!, index)];
    }
    if (!passes) return shown;
    for (final place in _places.placesOf(item)) {
      final node = nodeAt(place);
      final index = node == null ? -1 : _order.indexOf(node, item);
      if (index < 0) return null;
      shown.add((node!, index));
    }
    return shown;
  }

  // The section last found for each key ([sectionOf]); checked on read,
  // cleared with the structure and when a key leaves.
  final Map<String, Node<T>> _sectionOfKey = {};

  /// The node that shows the item with [key]; null when there is none or it can
  /// be in several.
  Node<T>? sectionOf(String key) {
    final cached = _sectionOfKey[key];
    if (cached != null && cached.containsKey(key) && _holds(cached)) {
      return cached;
    }
    final node = _source.containsKey(key) ? sectionFor(key) : null;
    if (node == null || !node.containsKey(key)) {
      _sectionOfKey.remove(key);
      return null;
    }
    return _sectionOfKey[key] = node;
  }

  /// Forgets where the item with [key] was: it left.
  void forgetSectionOf(String key) => _sectionOfKey.remove(key);

  // Whether [node] is part of the current structure (reaches [_root]).
  bool _holds(Node<T> node) {
    for (Node<T>? level = node; level != null; level = level.parent) {
      if (identical(level, _root)) return true;
    }
    return false;
  }

  /// The node where the stored item with [key] belongs, whether a filter hides
  /// it or not; null when there is none or it can be in several.
  Node<T>? sectionFor(String key) {
    final found = _source.find(key);
    if (found == null) return null;
    final (item,) = found;
    if (!_isTree) return _sectionFor(item);
    final parent = _places.parentOf(item);
    return parent == null ? _root : (_root.findNode(parent) ?? _root);
  }

  // The section the structure holds [item] in by its group path, each
  // level read by the option the structure was built with:
  // the structure's own grouping, also while a sliced rebuild runs. Null
  // when a level has no section for the item, or with multi-value
  // grouping (an item may be in several sections). O(depth).
  Node<T>? _sectionFor(T item) {
    final root = _root;
    if (root is! GroupedRoot<T>) return root;
    if (root.multiValue) return null;
    Node<T> node = root;
    for (final option in root.levels) {
      if (!node.hasChildren) break;
      final key = option.groupKeyFor(item);
      if (key == null) break;
      final child = node.child(groupNodeId(node, option, key));
      if (child == null) return null;
      node = child;
    }
    return node;
  }

  /// Forgets the items it was built from: they or their order changed.
  void forgetItems() => _items = null;

  /// Builds it anew for the current queries.
  void rebuild() {
    isOutdated = true;
    final items = _source.items;
    if (_items case final kept?) return _replace(_build(kept, items)).dispose();
    if (_places.isTree) {
      final build = _treeBuild(items, filtered: true)..finish();
      _items = build.kept;
      return _replace(build.root).dispose();
    }
    final kept = _items = _itemsToShow(items).kept;
    _replace(_build(kept, items)).dispose();
  }

  /// The structure for [items] in source order, by [index] when it is known,
  /// before the collection has them ([take]).
  BuiltItems<T> buildFor(List<T> items, Map<String, T> index) {
    if (_places.isTree) {
      final build = _treeBuild(items, filtered: true, index: index)
        ..finish()
        ..checkHidden();
      return (kept: build.kept, sorted: null, root: build.root);
    }
    final (:kept, :sorted) = _itemsToShow(items);
    return (kept: kept, sorted: sorted, root: _build(kept, items));
  }

  /// Puts [built] in place, now that the collection has the items it is for,
  /// and returns the root before it.
  Node<T> take(BuiltItems<T> built) {
    _sectionOfKey.clear();
    _order.keep(built.sorted);
    _items = built.kept;
    return _replace(built.root);
  }

  // Puts [root], which was built for the items and queries of now, in place of
  // the one it returns.
  Node<T> _replace(Node<T> root) {
    final previous = _root;
    _root = root;
    isOutdated = false;
    isNestedAnew = false;
    _isTree = _places.isTree;
    _isFiltered = _places.isFiltered;
    expansion.structureBuilt(
      filtered: _isFiltered,
      opensMatches: _isTree && _isFiltered,
    );
    return previous;
  }

  // Those of [items] that the filter lets through, in order, and all of them in
  // the order of the local sorts if there are any. Not for a tree, which shows
  // the items above those as well.
  ({List<T> kept, List<T>? sorted}) _itemsToShow(List<T> items) {
    final isStored = identical(items, _source.items);
    final known = isStored ? _order.sorted : null;
    final sorted = known ?? _order.sortAll(items);
    // Without a local sort the source list is the order: keep no copy (and
    // never alias the source list).
    if (identical(sorted, items)) {
      return (kept: _places.filtered(items), sorted: null);
    }
    if (isStored && known == null) _order.keep(sorted);
    return (kept: _places.filtered(sorted), sorted: sorted);
  }

  TreeBuild<T> _treeBuild(
    List<T> items, {
    required bool filtered,
    Map<String, T>? index,
  }) {
    _hints = _hintsNow();
    final filter = _places.filter;
    return TreeBuild<T>(
      items: items,
      keyOf: _source.keyOf,
      prebuiltIndex: index != null && index.length == items.length
          ? index
          : null,
      parentKeyOf: _places.parentOf,
      filter: filtered && filter != null && filter.isNotEmpty ? filter : null,
      sortItems: _order.sortAll,
      hasHint: isHinted,
      rootExpansion: _rootExpansion,
      branchExpansion: branchExpansion,
    );
  }

  // The nodes for [items], those to show in order, of [source].
  Node<T> _build(List<T> items, List<T> source) {
    if (_places.isTree) {
      return (_treeBuild(items, filtered: false)..finish()).root;
    }
    final group = _places.group;
    if (group == null || group.isEmpty) {
      return Node<T>(
        id: 'root',
        keyOf: _source.keyOf,
        expansion: _rootExpansion,
      )..adoptUnique(items);
    }
    return (_groupBuild(group, items, source)..finish()).root;
  }

  // Unsorted groups go by which appears first in [source].
  GroupBuild<T> _groupBuild(
    GroupManager<T> group,
    List<T> items,
    List<T> source,
  ) => GroupBuild<T>(
    items: items,
    options: group.options.toList(),
    keyOf: _source.keyOf,
    source: (_order.sort?.isNotEmpty ?? false) ? source : null,
    include: _places.filterTest,
    declared: _places.declared,
    expansion: expansion,
  );

  /// Builds the structure for the current queries in slices of at most
  /// [budget], each after a [pause], and calls [onBuilt] in the same step that
  /// puts it in place. Starts again when the [dataVersion] changes meanwhile,
  /// and gives up once it no longer [goesOn].
  Future<void> rebuildInSlices({
    required bool Function() goesOn,
    required int Function() dataVersion,
    required Duration Function() budget,
    required Future<void> Function() pause,
    required void Function() onBuilt,
  }) async {
    while (true) {
      final data = dataVersion();
      final watch = Stopwatch()..start();
      bool current() => goesOn() && data == dataVersion();
      Future<bool> keepGoing() async {
        if (watch.elapsed < budget()) return current();
        await pause();
        watch
          ..reset()
          ..start();
        return current();
      }

      if (_places.isTree) {
        final job = _treeBuild(_source.items, filtered: true);
        var abandoned = false;
        try {
          while (!job.step(1024)) {
            if (!await keepGoing()) {
              abandoned = true;
              break;
            }
          }
        } catch (_) {
          job.root.dispose();
          rethrow;
        }
        if (abandoned || !current()) {
          job.root.dispose();
          if (!goesOn()) return;
          continue;
        }
        _items = job.kept;
        _replace(job.root).dispose();
        return onBuilt();
      }
      var sorted = _order.sorted;
      if (sorted == null) {
        final sort = _order.sort;
        final result = sort == null
            ? _source.items
            : await sort.sortSliced(_source.items, keepGoing);
        if (result == null || !current()) {
          if (!goesOn()) return;
          continue;
        }
        sorted = result;
        if (!identical(sorted, _source.items)) _order.keep(sorted);
      }
      final filter = _places.filter;
      var filtered = sorted;
      if (filter != null && filter.hasActiveLocalFilters) {
        filtered = <T>[];
        var aborted = false;
        for (var i = 0; i < sorted.length; i++) {
          final item = sorted[i];
          if (filter.apply(item)) filtered.add(item);
          if (i & 1023 == 1023 && !await keepGoing()) {
            aborted = true;
            break;
          }
        }
        if (aborted || !current()) {
          if (!goesOn()) return;
          continue;
        }
      }
      if (!await keepGoing()) {
        if (!goesOn()) return;
        continue;
      }
      final group = _places.group;
      Node<T>? built;
      if (group != null && group.hasActiveGroups) {
        final job = _groupBuild(group, filtered, _source.items);
        var abandoned = false;
        try {
          while (!job.step(1024)) {
            if (!await keepGoing()) {
              abandoned = true;
              break;
            }
          }
        } catch (_) {
          job.root.dispose();
          rethrow;
        }
        if (abandoned || !current()) {
          job.root.dispose();
          if (!goesOn()) return;
          continue;
        }
        built = job.root;
      }
      _items = filtered;
      _replace(built ?? _build(filtered, _source.items)).dispose();
      return onBuilt();
    }
  }

  /// Puts the items in the order of the local sorts of now, in the nodes there
  /// are if they can stay; [flip]: it is the reverse of the one before.
  void sortAnew({required bool flip}) {
    forgetItems();
    if (_resortSections(flip: flip)) return _order.sectionsSorted();
    final sorted = _order.sorted;
    if (_places.isTree ||
        _places.isGrouped ||
        _root.hasChildren ||
        _root is GroupedRoot<T> ||
        sorted == null ||
        _places.isFiltered) {
      return rebuild();
    }
    _root.replaceItemsUnique(List<T>.of(sorted), takeOwnership: true);
    _items = sorted;
    isOutdated = false;
  }

  // Re-sorts the items of each existing section in place (a sort never
  // changes which section an item is in), without grouping again. False
  // for item trees and ungrouped collections, which rebuild.
  bool _resortSections({bool flip = false}) {
    final group = _places.group;
    if (_places.isTree || group == null || group.isEmpty || !canPatch) {
      return false;
    }
    isOutdated = true;
    final sort = _order.sort;
    final sorted = LinkedHashMap<Node<T>, List<T>>.identity();
    for (final node in _root.descendants()) {
      if (flip && sort != null) {
        final sectionItems = List<T>.generate(
          node.length,
          node.at,
          growable: false,
        );
        sorted[node] = sort.reverseOrder(sectionItems);
      } else {
        // Source-rank order first, so equal sort keys keep rank order.
        final ranks = [
          for (var i = 0; i < node.length; i++) _source.rankOf(node.at(i)),
        ];
        final order = List<int>.generate(node.length, (i) => i)
          ..sort((a, b) => ranks[a] - ranks[b]);
        final byRank = [for (final i in order) node.at(i)];
        sorted[node] = sort == null ? byRank : sort.sort(byRank);
      }
    }
    // Sections that tie under their group sort follow their new first items.
    final orders = _sections.sortedOrders({
      for (final MapEntry(key: node, value: items) in sorted.entries)
        node: items.isEmpty ? null : (items.first,),
    });
    sorted.forEach((node, items) => node.reorderUnique(items));
    _sections.settle(orders);
    isOutdated = false;
    return true;
  }

  /// Drops all nodes and leaves an empty root that takes none.
  void dispose() {
    _items = null;
    _isTree = false;
    _sectionOfKey.clear();
    _root.dispose();
    _root = Node<T>(id: 'root', keyOf: _releasedKey)..close();
  }
}

String _releasedKey<T>(T _) =>
    throw StateError('CollectionController identity has been released');
