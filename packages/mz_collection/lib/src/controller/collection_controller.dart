// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// {@template mz_collection.collection_controller_library}
/// A reactive controller that orchestrates data loading, filtering, sorting,
/// grouping, and state management.
///
/// ## Design Philosophy
///
/// [CollectionController] is a **coordination layer** that:
///
/// - **Owns data directly** - items stored in flat list with O(1) key lookup
/// - **Fetches via DataLoader** - optional function for external sources
/// - **Applies transformations** via managers (filter, sort, search, group)
/// - **Exposes structure** as [Node] tree for consumption
/// - **Manages reactivity** - responds to changes and notifies listeners
///
/// ## Architecture
///
/// ```text
/// +---------------------------------------------------------------------+
/// |                     CollectionController                             |
/// |  - Owns items directly (_items list + _itemIndex map)                 |
/// |  - Uses DataLoader to fetch from external sources                     |
/// |  - Builds Node<T> structure from items                                 |
/// |  - Applies local filter/sort via managers                             |
/// |  - Exposes root Node for consumption                                 |
/// +---------------------------------------------------------------------+
///                                |
///              +-----------------+-----------------+
///              v                 v                 v
///       DataLoader<T>       Managers          Node<T>
///       (fetch data)     (transformations)    (output)
/// ```
///
/// ## Basic Usage
///
/// Creating a controller with a dataLoader:
///
/// ```dart
/// final controller = CollectionController<Task>(
///   keyOf: (task) => task.id,
///   dataLoader: (request) async {
///     final token = request.token;
///     final response = await api.fetchTasks(
///       offset: token is OffsetToken ? token.offset : 0,
///       limit: request.limit,
///       filters: request.filters,
///     );
///     return PageResponse(
///       items: response.tasks,
///       nextToken: PageToken.offset(response.nextOffset),
///     );
///   },
///   filter: myFilterManager,
///   sort: mySortManager,
/// );
///
/// // Load initial data
/// await controller.load();
///
/// // Change filter - automatically rebuilds
/// controller.filter?['status']?.add('active');
///
/// // Access structured data
/// for (final task in controller.root) {
///   print(task.title);
/// }
/// ```
///
/// ## With Grouping
///
/// Using grouping to organize items hierarchically:
///
/// ```dart
/// final controller = CollectionController<Task>(
///   keyOf: (task) => task.id,
///   group: GroupManager(options: [
///     GroupOption<Task, String>(id: 'status', valueBuilder: (t) => t.status),
///   ]),
/// );
///
/// await controller.load();
///
/// // Root contains group nodes
/// for (final groupNode in controller.root.children) {
///   print('${groupNode.id}: ${groupNode.length} items');
/// }
/// ```
/// {@endtemplate}
library;

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:meta/meta.dart';
import '../../pagination.dart' as paging;

import '../paging/pagination.dart';
import '../paging/pagination_adapter.dart';
import '../query/filter_manager.dart';
import '../query/group_manager.dart';
import '../query/sort_manager.dart';
import '../selection/selection_manager.dart';
import '../structure/expansion_state.dart';
import '../structure/group_id.dart';
import '../structure/group_id.dart' as group_id show groupKeysOf;
import '../structure/node.dart';
import '../utils/list_utils.dart';
import 'collection_overlay.dart';
import 'collection_stream.dart';

const Object _unset = Object();

// =============================================================================
// Data Loader
// =============================================================================

/// Signature for loading a page of items for [CollectionController].
///
/// Supplied to [CollectionController.new] via `dataLoader` to fetch pages from
/// external APIs, databases, or repositories.
///
/// ## Example
///
/// ```dart
/// final controller = CollectionController<User>(
///   keyOf: (user) => user.id,
///   dataLoader: (request) async {
///     final response = await api.fetchUsers(
///       offset: request.token is OffsetToken
///           ? (request.token as OffsetToken).offset
///           : 0,
///       limit: request.limit,
///     );
///     return PageResponse(
///       items: response.users,
///       nextToken: response.hasMore
///           ? PageToken.offset(response.nextOffset)
///           : PageToken.end,
///     );
///   },
/// );
/// ```
typedef DataLoader<T> = Future<PageResponse<T>> Function(PageRequest request);

/// Signature of the listeners of
/// [CollectionController.addRemoteRefreshListener]: called with the
/// [refresh] that a change to the remote filters or sorts starts.
typedef RemoteRefreshListener = void Function(Future<void> refresh);

// =============================================================================
// CollectionController
// =============================================================================

/// How a [CollectionController]'s structure changed, for the notification
/// in progress ([CollectionController.changes]).
@immutable
sealed class CollectionChange {
  const CollectionChange();
}

/// What made a [CollectionController] rebuild its structure
/// ([CollectionRebuilt.cause]): a listener that reacts to some changes and
/// not others (rows that arrived, an expansion, a sort) reads it instead of
/// guessing from the items.
enum CollectionRebuildCause {
  /// Unspecified cause for a [CollectionRebuilt] created outside the
  /// controller.
  ///
  /// The controller itself always reports a specific cause.
  other,

  /// Items came into the collection ([CollectionController.add],
  /// [CollectionController.addAll], an insert or prepend, an upsert of new
  /// keys, a page of the data loader that adds rows), maybe with updates
  /// or removals of others in the same call
  /// ([CollectionController.applyDiff], [CollectionController.upsertAll]).
  added,

  /// Items left the collection, and none came
  /// ([CollectionController.remove], [CollectionController.removeAll],
  /// [CollectionController.clear], an update that empties a group).
  removed,

  /// Items were replaced by new versions of themselves that moved (their
  /// sort, group or tree parent placed them elsewhere); none came or left.
  updated,

  /// Items were moved in the source order ([CollectionController.move]).
  moved,

  /// Every item was replaced ([CollectionController.replaceAll], a
  /// refresh's first page).
  replaced,

  /// Groups or tree branches were expanded or collapsed together
  /// ([CollectionController.setAllExpanded],
  /// [CollectionController.collapseToLevel], or with other changes in one
  /// [CollectionController.batch]).
  expansion,

  /// The sort changed.
  sort,

  /// The filters (search included) changed.
  filter,

  /// The grouping, or its declared sections, changed.
  group,

  /// Paging told items they have children (or no longer): they became, or
  /// stopped being, tree branches.
  paging,

  /// [CollectionController.restoreState] restored a captured state.
  restored,
}

/// Structural rebuild notification requiring readers to re-read positions.
///
/// [cause] identifies what triggered the rebuild. A
/// [CollectionController.batch] merging changes of several causes reports one
/// rebuild per cause.
final class CollectionRebuilt extends CollectionChange {
  /// Creates a [CollectionRebuilt] change with the given [cause] (defaults to
  /// [CollectionRebuildCause.other]).
  const CollectionRebuilt({this.cause = CollectionRebuildCause.other});

  /// Cause that triggered the rebuild.
  final CollectionRebuildCause cause;
}

/// Change emitted when an item is inserted at [index] in section [nodeId].
final class CollectionItemInserted extends CollectionChange {
  /// Creates a [CollectionItemInserted] change for section [nodeId] at [index].
  ///
  /// [isNew] defaults to `true`.
  const CollectionItemInserted(this.nodeId, this.index, {this.isNew = true})
    : section = null,
      entry = null;

  /// Creates an internal [CollectionItemInserted] for [item] in [section].
  ///
  /// [isNew] defaults to `true`.
  @internal
  CollectionItemInserted.inSection(
    Node<Object?> this.section,
    this.index,
    Object? item, {
    this.isNew = true,
  }) : nodeId = section.id,
       entry = (item,);

  /// Whether the item newly entered the collection with this change (such as
  /// from an add or page load).
  ///
  /// `false` when an existing item moved to a new section or index (following
  /// a [CollectionItemRemoved] from its previous position) or became visible
  /// after an update.
  final bool isNew;

  /// The inserted item, when the controller reported the change (a record,
  /// as the item may be `null`): readers follow it without a pass over the
  /// section, where later changes may have moved it from [index].
  final (Object?,)? entry;

  /// Id of the section ([Node.id]); `'root'` for top-level items.
  final String nodeId;

  /// The section itself, when the controller reported the change: ids can
  /// repeat (a tree branch keyed `'root'` has the root's id), sections cannot.
  @internal
  final Node<Object?>? section;

  /// Index among the section's items after the insertion.
  final int index;
}

/// The item at [index] among the items of section [nodeId] was removed.
final class CollectionItemRemoved extends CollectionChange {
  /// Creates a removal.
  const CollectionItemRemoved(this.nodeId, this.index, [this.key])
    : section = null,
      entry = null;

  /// Creates an internal [CollectionItemRemoved] for [item] from [section].
  @internal
  CollectionItemRemoved.inSection(
    Node<Object?> this.section,
    this.index,
    this.key,
    Object? item,
  ) : nodeId = section.id,
      entry = (item,);

  /// The removed item, when the controller reported the change (a record,
  /// as the item may be `null`).
  @internal
  final (Object?,)? entry;

  /// Id of the section ([Node.id]); `'root'` for top-level items.
  final String nodeId;

  /// The section itself, when the controller reported the change: ids can
  /// repeat (a tree branch keyed `'root'` has the root's id), sections cannot.
  @internal
  final Node<Object?>? section;

  /// Index among the section's items before the removal.
  final int index;

  /// Key of the removed item, or `null` when unavailable.
  ///
  /// Provided so listeners tracking per-key state can react even though the
  /// item is no longer present in its section.
  final String? key;
}

/// Change emitted when the item at [index] in section [nodeId] is replaced in
/// place by a new version with the same key.
final class CollectionItemUpdated extends CollectionChange {
  /// Creates an in-place [CollectionItemUpdated] change.
  const CollectionItemUpdated(this.nodeId, this.index)
    : section = null,
      replacement = null;

  /// Creates an internal [CollectionItemUpdated] in [section] replacing
  /// [previous] with [item].
  @internal
  CollectionItemUpdated.inSection(
    Node<Object?> this.section,
    this.index,
    Object? previous,
    Object? item,
  ) : nodeId = section.id,
      replacement = (previous, item);

  /// The item before and after the update, when the controller reported
  /// the change: readers follow it without a pass over the section, where
  /// later changes may have moved it from [index]. The same object twice when
  /// it was changed in place.
  final (Object?, Object?)? replacement;

  /// Id of the section ([Node.id]); `'root'` for top-level items.
  final String nodeId;

  /// The section itself, when the controller reported the change: ids can
  /// repeat (a tree branch keyed `'root'` has the root's id), sections cannot.
  @internal
  final Node<Object?>? section;

  /// Index among the section's items (unchanged by the update).
  final int index;
}

/// Change emitted when section [nodeId] moves from [from] to [to] among its
/// parent's children without altering its descendant items or subsections.
///
/// Reported after an item mutation when sections tied under their group sort
/// reorder according to their first items.
final class CollectionSectionMoved extends CollectionChange {
  /// Creates a [CollectionSectionMoved] change.
  const CollectionSectionMoved(this.nodeId, this.from, this.to)
    : section = null;

  /// Creates an internal [CollectionSectionMoved] for [section].
  @internal
  CollectionSectionMoved.inSection(
    Node<Object?> this.section,
    this.from,
    this.to,
  ) : nodeId = section.id;

  /// Id of the section ([Node.id]).
  final String nodeId;

  /// The section itself, when the controller reported the change: ids can
  /// repeat (a tree branch keyed `'root'` has the root's id), sections cannot.
  @internal
  final Node<Object?>? section;

  /// Index among its parent's children before the move.
  final int from;

  /// Index among its parent's children after the move.
  final int to;
}

/// Loading state, tokens or child hints changed (the structure did not).
final class CollectionPagingChanged extends CollectionChange {
  /// Creates a paging change.
  const CollectionPagingChanged();
}

/// Section [nodeId] was expanded or collapsed.
final class CollectionExpansionChanged extends CollectionChange {
  /// Creates an expansion change.
  const CollectionExpansionChanged(this.nodeId) : section = null;

  /// Creates an internal [CollectionExpansionChanged] for [section].
  @internal
  CollectionExpansionChanged.inSection(Node<Object?> this.section)
    : nodeId = section.id;

  /// Id of the section ([Node.id]).
  final String nodeId;

  /// The section itself, when the controller reported the change: ids can
  /// repeat (a tree branch keyed `'root'` has the root's id), sections cannot.
  @internal
  final Node<Object?>? section;
}

/// {@template mz_collection.collection_controller}
/// A reactive controller that coordinates data, managers, and tree structure.
///
/// {@macro mz_collection.collection_controller_library}
/// {@endtemplate}
class CollectionController<T> with ChangeListenable {
  /// Creates a collection controller.
  ///
  /// - [keyOf] - Function to extract unique key from item (required)
  /// - [dataLoader] - Optional function to fetch data from external source.
  ///   Its [PageRequest] lists every active filter, search and sort,
  ///   local ones included; skip the ids the server does not handle.
  /// - [filter], [sort], [group], [selection] - Optional managers
  /// - [parentKeyOf] - Makes this an item tree: the key of an item's parent,
  ///   or `null` for a root. Every item is a row; an item with children is an
  ///   expandable branch (see [isTree]). Grouping is ignored in a tree. The
  ///   key `'root'` is reserved for the root node. A change that would make
  ///   an item its own ancestor (a parent cycle) throws an [ArgumentError]
  ///   named `parentKeyOf` and leaves the collection unchanged.
  /// - [initiallyExpanded] - Whether tree branches start expanded.
  /// - [initialExpandDepth] - How many levels of tree branches start expanded
  ///   instead: 0 none, 1 the roots, and so on. Like [initiallyExpanded] it
  ///   is what a branch is, whenever it loads, until it or everything is
  ///   opened or closed; levels are those of the items, not of their groups.
  /// - [treeInGroups] - With [parentKeyOf], an active grouping groups the
  ///   items instead of being ignored, and each section shows its items
  ///   as a tree: an item whose parent is in the same section shows under
  ///   it (see [isGroupedTree]). Without a grouping the collection is an
  ///   item tree as usual.
  /// - [sliceThreshold] - From this many items, filter, sort and grouping
  ///   changes rebuild in slices of at most [sliceBudget] of work, yielding
  ///   ([yieldSlice], next event loop turn by default) between them, so no
  ///   single frame blocks; the structure updates when the rebuild
  ///   completes. Null (default) rebuilds synchronously.
  /// - [revisionOf] - The revision of an item, for [queueUpdate]: a queued
  ///   update older than one queued before it for the same key, or than
  ///   the stored item when the queue is flushed, is dropped.
  /// - [overlay] - What to lay over the items before they are stored, such as
  ///   edits that are not saved yet.
  CollectionController({
    required String Function(T item) keyOf,
    DataLoader<T>? dataLoader,
    FilterManager<T>? filter,
    SortManager<T>? sort,
    GroupManager<T>? group,
    SelectionManager? selection,
    int defaultPageSize = 20,
    String? Function(T item)? parentKeyOf,
    bool initiallyExpanded = false,
    int? initialExpandDepth,
    bool treeInGroups = false,
    this.sliceThreshold,
    this.sliceBudget = const Duration(milliseconds: 4),
    Future<void> Function()? yieldSlice,
    this.revisionOf,
    this.overlay,
  }) : _keyOf = keyOf,
       yieldSlice = yieldSlice ?? _nextTurn,
       _parentKeyOf = parentKeyOf,
       _expansion = ExpansionState(
         branchesStartOpenTo:
             initialExpandDepth ??
             (initiallyExpanded ? CollapseSnapshot.allLevels : 0),
       ),
       _treeInGroups = treeInGroups,
       _dataLoader = dataLoader,
       _filter = filter,
       _sort = sort,
       _group = group,
       _selection = selection ?? SelectionManager(),
       _defaultPageSize = defaultPageSize,
       _ownsSelection = selection == null {
    if (defaultPageSize <= 0) {
      throw ArgumentError.value(defaultPageSize, 'defaultPageSize');
    }
    if (initialExpandDepth != null && initialExpandDepth < 0) {
      throw ArgumentError.value(initialExpandDepth, 'initialExpandDepth');
    }
    _setupListeners();
    _initRoot();
  }

  // Function to extract a unique string key from an item.
  String Function(T item)? _keyOf;

  /// The live identity callback; terminal cleanup releases its captures.
  ///
  /// Keys must remain unique and stable while an object is stored. Stateful
  /// callbacks may count, throw or reenter; changing stored identity requires
  /// removal/upsert through collection APIs, rather than an external mutation.
  String Function(T item) get keyOf {
    _requireOpen();
    return _keyOf!;
  }

  // ===========================================================================
  // Configuration
  // ===========================================================================

  int _defaultPageSize;

  // ===========================================================================
  // Sliced rebuilds
  // ===========================================================================

  /// Item count from which query changes rebuild in slices; `null` for never.
  int? sliceThreshold;

  /// Most work done between two yields of a sliced rebuild.
  Duration sliceBudget;

  /// Waits between two slices of a rebuild.
  Future<void> Function() yieldSlice;

  static Future<void> _nextTurn() => Future<void>.delayed(Duration.zero);

  bool get _slices {
    final threshold = sliceThreshold;
    return threshold != null && _items.length >= threshold;
  }

  // Rebuilds the structure for the current queries in slices of at most
  // [sliceBudget], restarting when the data changes meanwhile and giving
  // up when a newer rebuild starts.
  Future<void> _rebuildSliced(CollectionRebuildCause cause) async {
    _slicedCauses.add(cause);
    final version = ++_rebuildVersion;
    _slicedVersion = version;
    try {
      await _runSliced(version);
    } catch (error, stack) {
      if (_isDisposed) return;
      if (version == _rebuildVersion) {
        _slicedCauses.clear();
        // whenSettled callers get the failure; otherwise report it like a
        // synchronous rebuild would.
        final reported = _settledWaiters.isNotEmpty;
        _releaseWaiters(error, stack);
        if (!reported) rethrow;
        return;
      }
    }
    // Superseded by a synchronous rebuild (no newer sliced one): settled.
    if (!_isDisposed && version != _rebuildVersion && !isRebuilding) {
      _releaseWaiters();
    }
  }

  Future<void> _runSliced(int version) async {
    while (true) {
      final data = _dataVersion;
      final watch = Stopwatch()..start();
      bool current() =>
          !_isDisposed && version == _rebuildVersion && data == _dataVersion;
      Future<bool> keepGoing() async {
        if (watch.elapsed < sliceBudget) return current();
        await yieldSlice();
        watch
          ..reset()
          ..start();
        return current();
      }

      if (isTree) {
        final job = _treeJob(_items, filtered: true);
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
          if (_isDisposed || version != _rebuildVersion) return;
          continue;
        }
        _cachedFilteredItems = job.kept;
        final previous = _root;
        _root = job.root;
        _structureBuilt();
        previous.dispose();
        _sliceDone();
        return;
      }
      var sorted = _sortedItems;
      if (sorted == null) {
        final sort = _sort;
        final result = sort == null
            ? _items
            : await sort.sortSliced(_items, keepGoing);
        if (result == null || !current()) {
          if (_isDisposed || version != _rebuildVersion) return;
          continue;
        }
        sorted = result;
        if (!identical(sorted, _items)) {
          _sortedItems = sorted;
          _sortedBy = _localSortChain();
        }
      }
      final filter = _filter;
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
          if (_isDisposed || version != _rebuildVersion) return;
          continue;
        }
      }
      if (!await keepGoing()) {
        if (_isDisposed || version != _rebuildVersion) return;
        continue;
      }
      final group = _group;
      Node<T>? built;
      if (group != null && group.hasActiveGroups) {
        final job = _GroupBuild<T>(
          items: filtered,
          options: group.options.toList(),
          keyOf: keyOf,
          source: (_sort?.isNotEmpty ?? false) ? _items : null,
          include: _localFilterTest,
          declared: [..._declared],
          expansion: _expansion,
        );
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
          if (_isDisposed || version != _rebuildVersion) return;
          continue;
        }
        built = job.root;
      }
      _cachedFilteredItems = filtered;
      final previous = _root;
      _root = built ?? _buildWithRanks(filtered);
      _structureBuilt();
      previous.dispose();
      _sliceDone();
      return;
    }
  }

  // Version of the sliced rebuild in progress, if any.
  int? _slicedVersion;

  // The causes of the sliced rebuilds started since the structure was
  // last rebuilt: the rebuild that ends them reports them.
  final _slicedCauses = <CollectionRebuildCause>{};

  static const _rebuiltAdded = CollectionRebuilt(
    cause: CollectionRebuildCause.added,
  );
  static const _rebuiltRemoved = CollectionRebuilt(
    cause: CollectionRebuildCause.removed,
  );
  static const _rebuiltUpdated = CollectionRebuilt(
    cause: CollectionRebuildCause.updated,
  );

  // The changes a rebuild of the whole structure reports: one
  // [CollectionRebuilt] for [cause] and one for each sliced rebuild it
  // ended ([_slicedCauses], which it clears). A const list for one cause.
  List<CollectionChange> _takeRebuilt(CollectionRebuildCause? cause) {
    if (_slicedCauses.isEmpty ||
        (_slicedCauses.length == 1 && _slicedCauses.first == cause)) {
      _slicedCauses.clear();
      return _rebuiltBy(cause ?? CollectionRebuildCause.other);
    }
    final causes = {..._slicedCauses, ?cause};
    _slicedCauses.clear();
    return [for (final cause in causes) CollectionRebuilt(cause: cause)];
  }

  static List<CollectionChange> _rebuiltBy(CollectionRebuildCause cause) =>
      switch (cause) {
        .other => const [CollectionRebuilt()],
        .added => const [_rebuiltAdded],
        .removed => const [_rebuiltRemoved],
        .updated => const [_rebuiltUpdated],
        .moved => const [CollectionRebuilt(cause: .moved)],
        .replaced => const [CollectionRebuilt(cause: .replaced)],
        .expansion => const [CollectionRebuilt(cause: .expansion)],
        .sort => const [CollectionRebuilt(cause: .sort)],
        .filter => const [CollectionRebuilt(cause: .filter)],
        .group => const [CollectionRebuilt(cause: .group)],
        .paging => const [CollectionRebuilt(cause: .paging)],
        .restored => const [CollectionRebuilt(cause: .restored)],
      };

  // Whether [flushUpdates] left the queue for the end of the rebuild.
  bool _flushWaits = false;
  final List<Completer<void>> _settledWaiters = [];

  /// Whether a sliced rebuild ([sliceThreshold]) is still in progress: the
  /// structure does not reflect the latest filter, sort or grouping yet.
  bool get isRebuilding =>
      _slicedVersion != null && _slicedVersion == _rebuildVersion;

  /// Returns a [Future] that completes once no sliced rebuild is in progress.
  ///
  /// Resolves when the active sliced rebuild finishes, is superseded by a
  /// synchronous rebuild, or the controller is disposed. Completes with an
  /// error if the rebuild throws (for example from a throwing comparator or
  /// filter predicate).
  Future<void> whenSettled() {
    if (!isRebuilding) return Future<void>.value();
    final waiter = Completer<void>();
    _settledWaiters.add(waiter);
    return waiter.future;
  }

  /// Finishes a sliced rebuild in progress now, in one synchronous step
  /// (for example before an edit that must see the final structure).
  ///
  /// When the rebuild throws, the error is rethrown here and pending
  /// [whenSettled] futures complete with it.
  void settle() {
    if (!isRebuilding) return;
    _rebuildVersion++;
    try {
      _invalidateFilteredCache();
      _rebuildRoot();
    } catch (error, stack) {
      _slicedCauses.clear();
      _releaseWaiters(error, stack);
      rethrow;
    }
    _sliceDone();
  }

  void _sliceDone() {
    _slicedVersion = null;
    _notify(_takeRebuilt(null));
    // A listener may have started another sliced rebuild: keep waiting.
    if (!isRebuilding) _releaseWaiters();
  }

  // Ends the sliced rebuild and completes [whenSettled] futures (with
  // [error] when it failed).
  void _releaseWaiters([Object? error, StackTrace? stack]) {
    _slicedVersion = null;
    if (_flushWaits && !_isDisposed) {
      _flushWaits = false;
      if (queuedUpdateCount > 0) _requestFlush();
    }
    if (_settledWaiters.isEmpty) return;
    final waiters = [..._settledWaiters];
    _settledWaiters.clear();
    for (final waiter in waiters) {
      if (error == null) {
        waiter.complete();
      } else {
        waiter.completeError(error, stack);
      }
    }
  }

  // ===========================================================================
  // Item Tree
  // ===========================================================================

  String? Function(T item)? _parentKeyOf;
  bool _treeInGroups;

  // The one record of which groups and tree branches are open: nodes read
  // it, and it outlives them.
  final ExpansionState _expansion;

  late final _rootExpansion = NodeExpansion(_expansion, .root);
  late final _branchExpansion = NodeExpansion(_expansion, .branch);

  static NodeExpansion _groupExpansion(
    ExpansionState state,
    GroupOption<Object?, dynamic> option,
  ) => NodeExpansion(
    state,
    .group,
    startsExpanded: !(option.collapsed && option.collapsible),
  );

  // Whether the current structure was built as an item tree.
  bool _builtAsTree = false;

  // Whether the current structure was built with an active filter.
  bool _builtFiltered = false;

  // Parents recorded for children loaded through [loadChildren] whose
  // [parentKeyOf] is null.
  final Map<String, String> _loadedParents = {};

  /// Whether this controller holds an item tree ([parentKeyOf] was given).
  ///
  /// In a tree every item is a row. Each item with children (or a child hint
  /// from [loadChildren]) owns a child [Node] whose id is the item's key and
  /// whose items are its children; expansion is that node's collapse state,
  /// keyed by item key. Filters keep the ancestors of matching items and
  /// expand them; sorting orders siblings within each level.
  ///
  /// False while a collection made with `treeInGroups` groups its items
  /// ([isGroupedTree]).
  bool get isTree => _parentKeyOf != null && !isGroupedTree;

  /// Whether this collection groups an item tree (made with [parentKeyOf]
  /// and `treeInGroups`, with an active grouping).
  ///
  /// The structure is grouped as without [parentKeyOf]: filters keep the
  /// matching items only, and sections hold their items flat, in sort
  /// order. A projection shows each section's items as a tree: an item
  /// whose parent ([parentKeyOf]) is in the same section shows under it,
  /// and a parent shows its children while expanded ([isExpanded], keyed
  /// by its item key; [setExpanded] opens and closes it). Edits rebuild the
  /// structure.
  bool get isGroupedTree =>
      _treeInGroups &&
      _parentKeyOf != null &&
      (_group?.hasActiveGroups ?? false);

  /// Whether the currently built [_root] structure is an item tree (stays
  /// consistent with [_root] while a sliced rebuild runs).
  @internal
  bool get structureIsTree => !_isDisposed && _builtAsTree;

  /// Whether the currently built [_root] structure is a grouped tree (stays
  /// consistent with [_root] while a sliced rebuild runs).
  @internal
  bool get structureIsGroupedTree =>
      !_isDisposed &&
      _treeInGroups &&
      _parentKeyOf != null &&
      !_builtAsTree &&
      _root is _GroupedRoot<T>;

  /// Whether all tree branches start expanded.
  bool get initiallyExpanded =>
      initialExpandDepth == CollapseSnapshot.allLevels;

  /// Makes this an item tree by [parentKeyOf], or without it a collection of
  /// flat or grouped items again.
  ///
  /// Reads the keys and the parents of all items again; [treeInGroups] is as
  /// for the constructor. The items stay the ones they are, with what is laid
  /// over them ([overlay]). So do the selection, the expansion, the paging and
  /// the loads that are running.
  ///
  /// Give all [items] when some join or leave with the tree. Those that this
  /// collection does not hold yet come in as with [upsertAll].
  void setTree(
    String? Function(T item)? parentKeyOf, {
    bool? treeInGroups,
    Iterable<T>? items,
  }) {
    _requireOpen();
    _parentKeyOf = parentKeyOf;
    _treeInGroups = treeInGroups ?? _treeInGroups;
    final next = _prepare(items ?? _items);
    final joining = {
      for (final MapEntry(:key, value: item) in next.entries)
        if (items != null && !_itemIndex.containsKey(key)) key: item,
    };
    final laid = _lay(joining);
    _commitItems([
      for (final MapEntry(:key, value: item) in next.entries)
        if (!joining.containsKey(key))
          item
        else if (laid.containsKey(key))
          laid[key] as T,
    ], .replaced);
  }

  /// How many levels of tree branches start expanded:
  /// [CollapseSnapshot.allLevels] for all of them.
  ///
  /// A new value holds for every branch that was not opened or closed, by
  /// itself or with all others.
  int get initialExpandDepth => _expansion.branchesStartOpenTo;
  set initialExpandDepth(int value) {
    if (value < 0) throw ArgumentError.value(value, 'initialExpandDepth');
    if (value == initialExpandDepth) return;
    _changeAll(() => _expansion.branchesStartOpenTo = value);
  }

  /// The parent key of [item] in a tree, or `null` for a root (or when this is
  /// not a tree).
  String? parentKeyOf(T item) {
    final parentKeyOf = _parentKeyOf;
    if (parentKeyOf == null) return null;
    return parentKeyOf(item) ?? _loadedParents[keyOf(item)];
  }

  /// Returns the section ([Node]) currently holding the item keyed [key], or
  /// `null` when absent, filtered out, or under multi-value grouping.
  ///
  /// Runs in O(depth) when cached by [sectionIdOf], falling back to a section
  /// scan when needed.
  Node<T>? sectionOf(String key) {
    final found = _itemIndex[key];
    final T item;
    if (found != null) {
      item = found;
      if (sectionIdOf(key) == null) return null;
      final node = _sectionOfKey[key]!;
      if (identical(node[key], item)) return node;
    } else if (_storesNullAt(key)) {
      item = null as T;
    } else {
      return null;
    }
    final node = sectionCandidate(key);
    return node != null && _indexIn(node, item) >= 0 ? node : null;
  }

  /// Returns the ID of the section ([Node]) currently holding the item keyed
  /// [key], or `null` when absent, filtered out, under multi-value grouping,
  /// or disposed.
  ///
  /// Amortized O(1): results are cached per key and validated against the
  /// structure on read; only moved keys re-resolve their group path.
  ///
  /// ```dart
  /// final controller = CollectionController<Task>(
  ///   keyOf: (t) => t.id,
  ///   group: GroupManager(options: [
  ///     GroupOption<Task, String>(
  ///       id: 'status',
  ///       valueBuilder: (t) => t.status,
  ///     ),
  ///   ]),
  /// )..addAll(tasks);
  ///
  /// controller.sectionIdOf(task.id); // 'status:open'
  /// ```
  String? sectionIdOf(String key) {
    if (_isDisposed) return null;
    final cached = _sectionOfKey[key];
    if (cached != null && cached.containsKey(key) && _inStructure(cached)) {
      return cached.id;
    }
    final node = _itemIndex.containsKey(key) ? sectionCandidate(key) : null;
    if (node == null || !node.containsKey(key)) {
      _sectionOfKey.remove(key);
      return null;
    }
    _sectionOfKey[key] = node;
    return node.id;
  }

  /// The position of the item with [key] among the own items of its
  /// section ([sectionIdOf]), as [Node.at] counts; -1 when it has none.
  ///
  /// O(log n) comparisons (a binary search by the section's order: local
  /// sort, then source rank), falling back to a scan of the section when
  /// the item no longer sorts where it is (it changed in place). Unlike
  /// [Node.indexOfKey], it costs no read of the section after each change,
  /// so it suits one-off lookups between edits.
  ///
  /// ```dart
  /// controller.addAll([a, b, c]); // ungrouped, unsorted
  /// controller.sectionIndexOf(c.id); // 2
  /// ```
  int sectionIndexOf(String key) {
    if (sectionIdOf(key) == null) return -1;
    final node = _sectionOfKey[key]!;
    final item = _itemIndex[key] as T;
    // Tree levels keep their own order: scan.
    return structureIsTree ? _indexIn(node, item) : _sectionIndexOf(node, item);
  }

  // The section last found for each key ([sectionIdOf]); checked on read,
  // cleared with the structure and when a key leaves.
  final Map<String, Node<T>> _sectionOfKey = {};

  // Whether [node] is part of the current structure (reaches [_root]).
  bool _inStructure(Node<T> node) {
    for (Node<T>? level = node; level != null; level = level.parent) {
      if (identical(level, _root)) return true;
    }
    return false;
  }

  /// Returns [item]'s index among the own items of [node] via binary search in
  /// section order, or `-1` when absent or in an item tree.
  ///
  /// Runs in O(log n) using local sort order followed by source rank, avoiding
  /// a per-section key index. [key] must be `keyOf(item)`.
  @internal
  int orderedIndexIn(Node<T> node, T item, String key) {
    final rank = _sequence[key];
    if (structureIsTree || rank == null) return -1;
    final sort = _sort;
    var low = 0;
    var high = node.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      final other = node.at(mid);
      var result = sort?.compareLocal(other, item) ?? 0;
      if (result == 0) {
        // A key that changed since the item was stored: not found so.
        final otherRank = _sequence[keyOf(other)];
        if (otherRank == null) return -1;
        result = otherRank.compareTo(rank);
      }
      if (result < 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low < node.length && identical(node.at(low), item) ? low : -1;
  }

  /// Returns the section [Node] that [key] maps to by its built group path or
  /// tree parent without checking filter membership, or `null` when absent or
  /// under multi-value grouping.
  ///
  /// Uses the grouping captured when the current structure was built so
  /// results remain consistent while a sliced rebuild ([isRebuilding]) runs.
  @internal
  Node<T>? sectionCandidate(String key) {
    final found = _itemIndex[key];
    final T item;
    if (found != null) {
      item = found;
    } else if (_storesNullAt(key)) {
      item = null as T;
    } else {
      return null;
    }
    final Node<T>? node;
    if (structureIsTree) {
      final parent = parentKeyOf(item);
      node = parent == null ? _root : (_root.findNode(parent) ?? _root);
    } else {
      node = _builtSectionOf(item);
    }
    return node;
  }

  /// The grouping levels the structure was built with, outermost first;
  /// empty when it is not grouped (and in item trees).
  ///
  /// Read from the structure, not from the group manager: while a sliced
  /// rebuild runs ([isRebuilding]) the manager already holds the grouping
  /// the structure takes when it ends. O(1).
  List<GroupOption<T, dynamic>> get structureGrouping => switch (_root) {
    _GroupedRoot<T>(:final levels) when !structureIsTree && !_isDisposed =>
      levels,
    _ => const [],
  };

  /// Whether the structure groups by a multi-value option at some level
  /// ([GroupOption.multi]: an item may show in several sections).
  ///
  /// Read from the structure (the grouping its root was built with, every
  /// level, whatever sections it holds: a first section without
  /// sub-sections, seeded empty ones), not from the group manager: while a
  /// sliced rebuild runs ([isRebuilding]) the manager already holds the
  /// grouping the structure takes when it ends. False in item trees. O(1).
  bool get hasMultiValueSections =>
      !structureIsTree &&
      !_isDisposed &&
      switch (_root) {
        _GroupedRoot<T>(:final multiValue) => multiValue,
        _ => false,
      };

  // The section the structure holds [item] in by its group path, each
  // level read by the option the structure was built with:
  // the structure's own grouping, also while a sliced rebuild runs. Null
  // when a level has no section for the item, or with multi-value
  // grouping (an item may be in several sections). O(depth).
  Node<T>? _builtSectionOf(T item) {
    final root = _root;
    if (root is! _GroupedRoot<T>) return root;
    Node<T> node = root;
    for (final option in root.levels) {
      if (!node.hasChildren) break;
      if (option.isMultiValue) return null;
      final key = option.groupKeyFor(item);
      if (key == null) break;
      final child = node.child(_childId(node, option, key));
      if (child == null) return null;
      node = child;
    }
    return node;
  }

  /// Keys of the direct children of the item with [key] in the current
  /// (filtered) tree, in display order; empty for leaves and non-trees.
  Iterable<String> childKeysOf(String key) => structureIsTree
      ? (_root.findNode(key)?.keys ?? const <String>[])
      : const [];

  /// Keys of every descendant of the item with [key] in the current tree.
  Iterable<String> descendantKeysOf(String key) => structureIsTree
      ? (_root.findNode(key)?.flattenedKeys ?? const <String>[])
      : const [];

  /// Selects the item with [key] together with every descendant in the
  /// current tree.
  ///
  /// [state] defaults to [Tristate.yes] (select); [Tristate.no] deselects them
  /// and [Tristate.toggle] selects all unless all are already selected.
  void selectTree(String key, {Tristate state = Tristate.yes, Object? scope}) {
    _requireOpen();
    final keys = [key, ...descendantKeysOf(key)];
    final effective = state != Tristate.toggle
        ? state
        : _selection.stateOf(keys, scope: scope) == SelectionState.all
        ? Tristate.no
        : Tristate.yes;
    _selection.selectAll(keys, scope: scope, state: effective);
  }

  /// Selection state of the item with [key] and its descendants: none,
  /// partial or all (for a tri-state checkbox).
  SelectionState treeSelectionStateOf(String key, {Object? scope}) {
    final first = _selection.isSelected(key, scope: scope);
    for (final descendant in descendantKeysOf(key)) {
      if (_selection.isSelected(descendant, scope: scope) != first) {
        return SelectionState.partial;
      }
    }
    return first ? SelectionState.all : SelectionState.none;
  }

  // ===========================================================================
  // Data Storage
  // ===========================================================================

  DataLoader<T>? _dataLoader;
  final List<T> _items = [];
  Map<String, T> _itemIndex = {};
  final Map<String, int> _positions = {};

  // Whether null is a T: a nullable T can store a null item, which a read
  // by key returns as it returns an absent key.
  final bool _nullItems = null is T;

  // Whether the item stored with [key] is a nullable T's null item. Asked
  // only after a read by [key] gave null, so a non-null T pays one field
  // read on a miss and nothing on a hit.
  bool _storesNullAt(String key) => _nullItems && _itemIndex.containsKey(key);

  // The item [replacements] holds for [item]'s key, or [item] when it holds
  // none (a null item of a nullable T is a replacement too).
  T _replaced(Map<String, T> replacements, T item) {
    final key = keyOf(item);
    final replacement = replacements[key];
    if (replacement != null) return replacement;
    return _nullItems && replacements.containsKey(key) ? null as T : item;
  }

  bool _positionsReady = false;

  // Source-order rank of every key: ties in sorted sections break by it,
  // so single-item patches order items exactly like a rebuild.
  Map<String, int> _sequence = {};
  int _nextSequence = 0;

  // Rank given to the next prepended item minus one (ranks below every
  // committed item's).
  int _firstSequence = 0;

  List<CollectionChange> _changes = const [];

  /// Structural changes associated with the notification currently in progress.
  ///
  /// Empty for non-structural notifications (selection or pagination state);
  /// holds [CollectionRebuilt] after a rebuild, or granular item, section, and
  /// expansion patches so listeners such as `CollectionProjection` can update
  /// incrementally.
  List<CollectionChange> get changes => _changes;

  /// Monotonic counter incremented before every structural notification that
  /// reports [changes].
  ///
  /// Listeners coordinating with other owners compare this value against their
  /// last-handled serial to detect whether an in-progress controller update
  /// has already reached them.
  int get changeSerial => _changeSerial;
  int _changeSerial = 0;

  void _notify(List<CollectionChange> changes) {
    if (_batchDepth > 0) {
      if (changes.isNotEmpty) (_batched ??= []).add(changes);
      _batchNotified = true;
      return;
    }
    _changeSerial++;
    final unmodifiable = changes.isEmpty
        ? const <CollectionChange>[]
        : List<CollectionChange>.unmodifiable(changes);
    if (isConfiguring) {
      // Configured state ([configure]): recorded for the readers, told to
      // no one ([notifyChanged] only moves [changeVersion] now).
      _logConfigured(unmodifiable);
      notifyChanged();
      return;
    }
    final telling = _telling;
    final previousChanges = _changes;
    _telling = _changeSerial;
    _changes = unmodifiable;
    try {
      notifyChanged();
    } finally {
      _changes = previousChanges;
      _telling = telling;
      // Every listener heard the configured changes before this one with
      // it ([changesSince]).
      if (telling < 0) {
        _configuredLog.clear();
        _logBase = _changeSerial;
        _callAfterBatch();
      }
    }
  }

  // The [changeSerial] of the notification being told, or -1.
  int _telling = -1;

  // The structural changes of each [configure] since the last told
  // notification, oldest first: entry `i` made serial `_logBase + i + 1`.
  final List<List<CollectionChange>> _configuredLog = [];

  // The [changeSerial] before the first entry of [_configuredLog].
  int _logBase = 0;

  // Most [configure] changes kept for readers that have not read them: a
  // reader further behind reads everything again.
  static const _maxConfiguredLog = 16;

  void _logConfigured(List<CollectionChange> changes) {
    final log = _configuredLog;
    if (log.isEmpty) _logBase = _changeSerial - 1;
    log.add(changes);
    if (log.length > _maxConfiguredLog) {
      log.removeAt(0);
      _logBase++;
    }
  }

  /// The structural changes since the collection's [changeSerial] was
  /// [serial], in the form [changes] reports them (merged as a [batch]
  /// merges its changes), or `null` when the collection no longer has them:
  /// the reader reads the structure again.
  ///
  /// It has the changes made by [configure] since the last notification it
  /// told (at most 16 of them), and, while it tells one, that one too. A
  /// reader that is not told of configured changes (a
  /// `CollectionProjection` read as a view builds) applies them as it reads
  /// next; a listener that hears the next notification first applies them
  /// with it. An empty list means nothing structural changed.
  List<CollectionChange>? changesSince(int serial) {
    if (serial == _changeSerial) return const [];
    if (serial > _changeSerial || serial < _logBase) return null;
    final log = _configuredLog;
    final logEnd = _logBase + log.length;
    final lists = <List<CollectionChange>>[
      if (serial < logEnd) ...log.sublist(serial - _logBase),
    ];
    final after = _changeSerial - (serial > logEnd ? serial : logEnd);
    if (after == 1 && _telling == _changeSerial) {
      lists.add(_changes);
    } else if (after != 0) {
      return null;
    }
    if (lists.length == 1) return lists.first;
    final changed = [
      for (final list in lists)
        if (list.isNotEmpty) list,
    ];
    if (changed.isEmpty) return const [];
    if (changed.length == 1) {
      return List<CollectionChange>.unmodifiable(changed.first);
    }
    return List<CollectionChange>.unmodifiable(_mergeBatch(changed));
  }

  // ===========================================================================
  // Configured state
  // ===========================================================================

  /// Runs [edits] as configured state: what a widget hands over as it
  /// builds (its items, sorts, filters, grouping, the first page it asks
  /// for), when no listener may be told.
  ///
  /// When this returns, the structure, query, selection and paging show
  /// the edits and [changeSerial] and every `changeVersion` moved, but no
  /// listener of the collection or of the owners it holds (its [filter],
  /// [sort] and [group] managers, its [selection] and [pagination]) was
  /// called. The edits run as one [batch]; the collection then follows the
  /// owners whose `changeVersion` moved (filters, sorts, grouping, paging),
  /// as its listeners of them would have, also as configured state, and a
  /// remote query the edits changed starts its refresh (its loading state
  /// is configured too; the page lands later and tells everyone).
  ///
  /// Readers follow by version: a `CollectionProjection` applies the
  /// changes ([changesSince]) as it is read next, readers of the selection
  /// compare `SelectionManager.version`, readers of paging and managers
  /// their `changeVersion`. As `ScrollPosition.absorb` and
  /// `RestorationMixin.restoreState` write state without notifying, so a
  /// widget's settings reach the collection without telling a listener
  /// during the build that gives them.
  ///
  /// A manager shared with another collection is held too: that collection
  /// follows at its next change of the manager, so callers should configure
  /// only what the configuring owner owns. Changes made outside [configure]
  /// notify as usual; calls nest and return the value returned by [edits].
  R configure<R>(R Function() edits) {
    _requireOpen();
    final filter = _filter;
    final sort = _sort;
    final group = _group;
    final filterVersion = filter?.changeVersion;
    final sortVersion = sort?.changeVersion;
    final groupVersion = group?.changeVersion;
    final pagingVersion = _pagination.changeVersion;
    R run() => batch(() {
      try {
        return edits();
      } finally {
        if (!_isDisposed) {
          // The listeners of the held owners were not called: follow them.
          if (filter != null &&
              identical(filter, _filter) &&
              filter.changeVersion != filterVersion) {
            _onQueryChanged();
          }
          if (sort != null &&
              identical(sort, _sort) &&
              sort.changeVersion != sortVersion) {
            _onSortChanged();
          }
          if (group != null &&
              identical(group, _group) &&
              group.changeVersion != groupVersion) {
            _onGroupChanged();
          }
          if (_pagination.changeVersion != pagingVersion) {
            _onPaginationChanged();
          }
        }
      }
    });
    return super.applyConfigured(
      () => _selection.applyConfigured(
        () => _pagination.applyConfigured(
          () => _held(filter, () => _held(sort, () => _held(group, run))),
        ),
      ),
    );
  }

  static R _held<R>(ChangeListenable? owner, R Function() changes) =>
      owner == null ? changes() : owner.applyConfigured(changes);

  /// Runs [changes] as configured state of the collection: see [configure],
  /// which it is.
  @override
  R applyConfigured<R>(R Function() changes) => configure(changes);

  // ===========================================================================
  // Batches
  // ===========================================================================

  int _batchDepth = 0;

  // Structural change lists held by the [batch] in progress, in order.
  List<List<CollectionChange>>? _batched;

  // Whether anything notified during the [batch] in progress.
  bool _batchNotified = false;

  /// Runs [edits] as one change: listeners are called once, after [edits]
  /// returns, instead of once per mutation, and a `CollectionProjection`
  /// updates its positions once.
  ///
  /// Each mutation inside still updates the structure right away (reads
  /// such as [root], [items] or [sectionIdOf] inside [edits] see every
  /// edit made so far); only the notifications wait. Selection and paging
  /// notifications are held too. When [edits] made changes, the single
  /// notification reports them in [changes]:
  ///
  /// - one mutation's changes, as that mutation would have reported them;
  /// - in-place updates only ([CollectionItemUpdated], from [update] or
  ///   `CollectionEdits`), each position once, in order;
  /// - in a grouped or flat collection (not an item tree), edits that
  ///   insert, remove or move items without adding or dropping a section:
  ///   every mutation's changes, mutation after mutation (each one's
  ///   indexes count the structure the ones before it left, so a listener
  ///   that applies them in order ends at the final structure), as long as
  ///   they move few items (at most 256, and a quarter of the items);
  /// - otherwise a [CollectionRebuilt]: listeners re-read once.
  ///
  /// Batches nest: only the outermost one notifies. When [edits] throws,
  /// the changes made before the error are still notified (the structure
  /// already shows them), then the error propagates. Nothing is notified
  /// when [edits] changed nothing, or disposed the controller.
  ///
  /// A change of the remote filters or remote sorts reloads once, after the
  /// batch, when the query the batch leaves differs from the one the server
  /// last saw: the server is not asked for the queries in between, nor
  /// again for the one it has (a batch that clears and adds back the same
  /// remote sort asks nothing).
  ///
  /// Only the synchronous part of [edits] is batched: an `async` callback
  /// notifies normally after its first `await`. Listeners, and views that
  /// follow them, show the collection as of the last notification until
  /// the batch ends (see [hasPendingChanges]).
  ///
  /// Returns what [edits] returns.
  ///
  /// ```dart
  /// controller.batch(() {
  ///   controller
  ///     ..remove(done.id)
  ///     ..update(task.id, (t) => (id: t.id, status: 'done'))
  ///     ..add(created);
  /// }); // One notification, one projection update.
  /// ```
  R batch<R>(R Function() edits) {
    _requireOpen();
    _batchDepth++;
    try {
      return edits();
    } finally {
      if (--_batchDepth == 0) {
        try {
          _grouped(settled: true);
          _flushBatch();
          _checkRemoteQuery();
        } finally {
          _callAfterBatch();
        }
      }
    }
  }

  final _afterBatch = <void Function()>[];

  /// Calls [callback] when every listener knows the items: now, or, while a
  /// [batch] is in progress or listeners are being told of a change, once the
  /// outermost of them has ended.
  ///
  /// Use it to tell others of something that goes with a change of this
  /// collection. They can read its rows then; the views of a collection do not
  /// know those of a change that they were not told of yet.
  ///
  /// An error of a [callback] that had to wait is handled like one of a
  /// listener.
  void afterBatch(void Function() callback) =>
      _isTellable ? callback() : _afterBatch.add(callback);

  // Whether every listener has been told of all changes.
  bool get _isTellable => !isBatching && _telling < 0;

  void _callAfterBatch() {
    if (!_isTellable) return;
    final callbacks = [..._afterBatch];
    _afterBatch.clear();
    for (final callback in callbacks) {
      try {
        callback();
      } on Object catch (error, stackTrace) {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }
  }

  // Whether the [batch] in progress changed the remote filters or sorts:
  // [_checkRemoteQuery] compares the final query when it ends.
  bool _remoteQueryChanged = false;

  // Reloads once when the remote query a [batch] leaves differs from the
  // one the server last saw.
  void _checkRemoteQuery() {
    if (!_remoteQueryChanged || _isDisposed) return;
    _remoteQueryChanged = false;
    final filters = _remoteFilterState();
    final sorts = _remoteSortState();
    final filtersChanged = filters != _lastRemoteFilterState;
    final sortsChanged = sorts != _lastRemoteSortState;
    _lastRemoteFilterState = filters;
    _lastRemoteSortState = sorts;
    if (sortsChanged || filtersChanged) _refreshInBackground();
  }

  /// Whether a [batch] is in progress.
  bool get isBatching => _batchDepth > 0;

  /// Whether the active [batch] has accumulated structural changes that have
  /// not yet been notified to listeners.
  ///
  /// Coordinated listeners such as `CollectionProjection` defer rebuilds while
  /// this is `true`.
  bool get hasPendingChanges => _batched != null;

  void _flushBatch() {
    final lists = _batched;
    final notified = _batchNotified;
    _batched = null;
    _batchNotified = false;
    if (!notified || _isDisposed) return;
    _notify(_mergeBatch(lists));
  }

  // Most items a batch's merged notification moves (inserts, removes or
  // moves sections) one by one; a batch that moves more reports a
  // rebuild, which a reader handles in one pass.
  static const _maxMergedMoves = 256;

  // The rebuilds that stand for a batch's change [lists]: one per cause
  // of the changes they merge, in the order the causes came. An item the
  // batch added counts as added, one removed as removed, one updated (in
  // place, or moved by its sort, group or tree parent) as updated, a
  // group or branch expanded or collapsed as expansion. O(changes).
  static List<CollectionChange> _mergedRebuilt(
    List<List<CollectionChange>> lists,
  ) {
    final causes = <CollectionRebuildCause>{};
    for (final list in lists) {
      for (var i = 0; i < list.length; i++) {
        final cause = switch (list[i]) {
          CollectionRebuilt(:final cause) => cause,
          CollectionItemInserted(:final isNew) =>
            isNew
                ? CollectionRebuildCause.added
                : CollectionRebuildCause.updated,
          // The first half of a move: the insertion after it tells.
          CollectionItemRemoved() when _movesOn(list, i) => null,
          CollectionItemRemoved() => CollectionRebuildCause.removed,
          CollectionItemUpdated() => CollectionRebuildCause.updated,
          CollectionExpansionChanged() => CollectionRebuildCause.expansion,
          // Follows the item change that made it.
          CollectionSectionMoved() || CollectionPagingChanged() => null,
        };
        if (cause != null) causes.add(cause);
      }
    }
    if (causes.isEmpty) causes.add(CollectionRebuildCause.updated);
    if (causes.length == 1) return _rebuiltBy(causes.single);
    return [for (final cause in causes) CollectionRebuilt(cause: cause)];
  }

  // Whether the change after [list]'s change at [i] (a removal) is the
  // insertion that ends its move.
  static bool _movesOn(List<CollectionChange> list, int i) =>
      i + 1 < list.length &&
      switch (list[i + 1]) {
        CollectionItemInserted(:final isNew) => !isNew,
        _ => false,
      };

  // The changes one notification reports for a batch's change [lists].
  List<CollectionChange> _mergeBatch(List<List<CollectionChange>>? lists) {
    if (lists == null) return const [];
    if (lists.length == 1) return lists.single;
    var paging = false;
    var moves = 0;
    var rebuild = false;
    for (final list in lists) {
      for (final change in list) {
        switch (change) {
          case CollectionItemUpdated():
            break;
          case CollectionPagingChanged():
            paging = true;
          case CollectionItemInserted() ||
                  CollectionItemRemoved() ||
                  CollectionSectionMoved()
              when !isTree:
            moves++;
          default:
            // A rebuild, an expansion (readers check it against the
            // final structure), or a tree edit (whose readers find
            // updated items in the final structure): re-read.
            rebuild = true;
        }
      }
    }
    if (rebuild ||
        moves > _maxMergedMoves ||
        (moves > 0 && moves * 4 > _items.length)) {
      return _mergedRebuilt(lists);
    }
    if (moves > 0) {
      // Each edit's indexes count the structure the edits before it left,
      // as the changes of one edit count the ones before them: a reader
      // that applies them in order ends at the final structure. Sections
      // came and went in none of them (that reports a rebuild).
      return [
        for (final list in lists)
          for (final change in list)
            if (change is! CollectionPagingChanged) change,
        if (paging) const CollectionPagingChanged(),
      ];
    }
    // Updates move nothing, so their indexes hold in the final structure.
    // A position updated twice reports one update, from the first version
    // to the last.
    // Positions are told apart by section (ids can repeat).
    final at = <(Object, int), int>{};
    final merged = <CollectionChange>[];
    for (final list in lists) {
      for (final change in list) {
        if (change is! CollectionItemUpdated) continue;
        final slot = (change.section ?? change.nodeId, change.index);
        final first = at[slot];
        if (first == null) {
          at[slot] = merged.length;
          merged.add(change);
          continue;
        }
        final earlier = merged[first] as CollectionItemUpdated;
        if (earlier.replacement case (
          final from,
          final mid,
        ) when identical(from, mid)) {
          // Keep an in-place mutation event separate from a later replacement
          // so downstream tallies see `identical(from, mid)` and invalidate.
          merged.add(change);
          continue;
        }
        merged[first] = switch ((earlier, change)) {
          (
            CollectionItemUpdated(
              :final section?,
              replacement: (final from, _),
            ),
            CollectionItemUpdated(replacement: (_, final to)),
          ) =>
            CollectionItemUpdated.inSection(section, earlier.index, from, to),
          // The controller reports every update with its section.
          _ => earlier,
        };
      }
    }
    return [...merged, if (paging) const CollectionPagingChanged()];
  }

  @override
  void notifyChanged() {
    if (_batchDepth > 0) {
      _batchNotified = true;
      return;
    }
    super.notifyChanged();
  }

  bool _isDisposed = false;
  int _dataVersion = 0;
  final Map<String, CollectionPaginationAdapter<T>> _pageAdapters = {};

  // Ids of the adapters that load a node's children.
  final Set<String> _nodeAdapterIds = {};

  // Edges and nodes reset by a refresh whose first page has not replaced
  // their items yet (it is in flight or failed): their next load starts
  // from the first page and must replace what they hold.
  final Set<String> _staleIds = {};

  /// Read-only live source order, independent of filtering/grouping.
  List<T> get sourceItems => UnmodifiableListView(_items);

  /// Visible direct objects in on-screen display order, excluding collapsed
  /// sections and branches.
  List<T> get visibleItems {
    if (_isDisposed) return const [];
    if (!_root.hasChildren) return List.unmodifiable(_root);
    final result = <T>[];
    if (structureIsTree) {
      _collectTreeItems(_root, result, visibleOnly: true);
    } else {
      _collectGroupedItems(_root, result, visibleOnly: true);
    }
    return List.unmodifiable(result);
  }

  void _collectTreeItems(
    Node<T> root,
    List<T> out, {
    required bool visibleOnly,
  }) {
    final stack = <({Node<T> node, int index})>[(node: root, index: 0)];
    while (stack.isNotEmpty) {
      final frame = stack.removeLast();
      final node = frame.node;
      var i = frame.index;
      if (!node.hasChildren) {
        for (; i < node.length; i++) {
          out.add(node.at(i));
        }
        continue;
      }
      while (i < node.length) {
        final item = node.at(i);
        out.add(item);
        i++;
        final branch = node.child(keyOf(item));
        if (branch != null && (!visibleOnly || !branch.isCollapsed)) {
          if (i < node.length) stack.add((node: node, index: i));
          stack.add((node: branch, index: 0));
          break;
        }
      }
    }
  }

  void _collectGroupedItems(
    Node<T> root,
    List<T> out, {
    required bool visibleOnly,
  }) {
    // Match CollectionProjection._appendChildren: child sections first, then
    // own ungrouped items last.
    final stack = <({Node<T> node, bool items})>[
      (node: root, items: true),
      if (root.hasChildren)
        for (final child in root.children.toList(growable: false).reversed)
          (node: child, items: false),
    ];
    while (stack.isNotEmpty) {
      final frame = stack.removeLast();
      final node = frame.node;
      if (frame.items) {
        if (structureIsGroupedTree) {
          visitSectionTree(
            node,
            (i, _, {isOpen}) => out.add(node.at(i)),
            all: !visibleOnly,
          );
        } else {
          out.addAll(node);
        }
        continue;
      }
      if (visibleOnly && node.isCollapsed) continue;
      stack.add((node: node, items: true));
      if (node.hasChildren) {
        final children = node.children.toList(growable: false);
        for (var i = children.length - 1; i >= 0; i--) {
          stack.add((node: children[i], items: false));
        }
      }
    }
  }

  /// Visits the items of [section] of a grouped tree ([isGroupedTree]) as the
  /// tree they form there, those under a closed branch only with [all]: the
  /// index in [section], the level (0 for a root) and, for an item with
  /// children there, whether it is open.
  ///
  /// Siblings keep the section's order. Items whose parents in [section] form a
  /// cycle show as roots. O(items of [section]).
  @internal
  void visitSectionTree(
    Node<T> section,
    void Function(int index, int level, {bool? isOpen}) visit, {
    bool all = false,
  }) {
    final count = section.length;
    if (count == 0) return;
    final (:parents, :children) = _sectionTree(section);
    final groups = section.depth;
    final stack = [
      for (var i = count - 1; i >= 0; i--)
        if (parents[i] < 0) (i, 0),
    ];
    while (stack.isNotEmpty) {
      final (i, level) = stack.removeLast();
      final kids = children[i];
      final isOpen = kids == null
          ? null
          : _expansion.isBranchExpanded(
              section.keyOf(section.at(i)),
              () => (groups: groups, branches: level + 1),
            );
      visit(i, level, isOpen: isOpen);
      if (kids == null || !(all || isOpen!)) continue;
      for (final child in kids.reversed) {
        stack.add((child, level + 1));
      }
    }
  }

  // The item tree that [section] of a grouped tree shows, by index in it: the
  // parent of each item, -1 for a root, and the children of those with any.
  ({List<int> parents, Map<int, List<int>> children}) _sectionTree(
    Node<T> section,
  ) {
    final count = section.length;
    final local = <String, int>{};
    for (var i = 0; i < count; i++) {
      local[section.keyOf(section.at(i))] = i;
    }
    final children = <int, List<int>>{};
    final parents = List<int>.filled(count, -1);
    for (var i = 0; i < count; i++) {
      final parentKey = parentKeyOf(section.at(i));
      final parent = parentKey == null ? null : local[parentKey];
      if (parent == null || parent == i) continue;
      parents[i] = parent;
      (children[parent] ??= <int>[]).add(i);
    }
    // The items reached from a root; the rest sit on parent cycles: the
    // first of each cycle shows as a root.
    final reached = List<bool>.filled(count, false);
    void reach(int from) {
      final stack = [from];
      while (stack.isNotEmpty) {
        final i = stack.removeLast();
        if (reached[i]) continue;
        reached[i] = true;
        stack.addAll(children[i] ?? const <int>[]);
      }
    }

    for (var i = 0; i < count; i++) {
      if (parents[i] < 0) reach(i);
    }
    for (var i = 0; i < count; i++) {
      if (reached[i]) continue;
      // Not a child of its parent any more: the cycle ends above it.
      final siblings = children[parents[i]]!..remove(i);
      if (siblings.isEmpty) children.remove(parents[i]);
      parents[i] = -1;
      reach(i);
    }
    return (parents: parents, children: children);
  }

  /// Whether this owner has permanently released its resources.
  @override
  bool get isDisposed => _isDisposed;

  void _requireOpen() {
    if (_isDisposed) throw StateError('CollectionController is disposed');
  }

  String _prepareSingle(T item) {
    _requireOpen();
    if (_items.isEmpty) onReplacing?.call();
    final revision = _dataVersion;
    final key = keyOf(item);
    _requireOpen();
    if (revision != _dataVersion) {
      throw StateError('Collection changed during preparation');
    }
    return key;
  }

  Map<String, T> _prepare(Iterable<T> input, {bool replaceDuplicates = true}) {
    _requireOpen();
    if (_items.isEmpty) onReplacing?.call();
    final revision = _dataVersion;
    final prepared = <String, T>{};
    for (final item in input) {
      final key = keyOf(item);
      if (replaceDuplicates || !prepared.containsKey(key)) prepared[key] = item;
    }
    _requireOpen();
    if (revision != _dataVersion) {
      throw StateError('Collection changed during preparation');
    }
    return prepared;
  }

  /// What is laid over the items before they are stored, if anything.
  ///
  /// Another one is asked about what comes from then on. What is stored stays
  /// as it is.
  CollectionOverlay<T>? overlay;

  /// Called before the first items are read, or others that take the place of
  /// all: a list for [replaceAll], a page that replaces the rows, a snapshot of
  /// a stream.
  ///
  /// An owner that gets other closures all the time, as a widget does with
  /// every build, puts the last ones to use here. So no two items are ever read
  /// by different ones. Returns whether they may answer differently for the
  /// same items. Must not change the items.
  bool Function()? onReplacing;

  // What to store for [items], a map of the caller's.
  Map<String, T> _lay(Map<String, T> items, {bool replaces = false}) {
    final overlay = this.overlay;
    if (overlay == null || overlay.isEmpty) return items;
    if (items.isEmpty && !replaces) return items;
    final revision = _dataVersion;
    final laid = overlay.lay(items, replaces: replaces);
    _requireOpen();
    if (revision != _dataVersion) {
      throw StateError('Collection changed during preparation');
    }
    return laid;
  }

  // What to store for [item], or null when it is hidden.
  ({T item})? _layOne(String key, T item) {
    if (overlay?.isEmpty ?? true) return (item: item);
    final laid = _lay({key: item});
    return laid.isEmpty ? null : (item: laid.values.single);
  }

  // Runs [store], which stores what a stream brought.
  void _storeFromStream(void Function() store) {
    final overlay = this.overlay;
    if (overlay == null) return store();
    batch(() => overlay.startLoad()(store));
  }

  Map<String, T>? _buildKeys;

  void _commitItems(List<T> next, CollectionRebuildCause cause) {
    _requireOpen();
    final revision = _dataVersion;
    final keys = <String, T>{};
    final ranks = <String, int>{};
    for (var index = 0; index < next.length; index++) {
      final item = next[index];
      final key = keyOf(item);
      if (keys.containsKey(key)) {
        throw ArgumentError('Duplicate identity: $key');
      }
      keys[key] = item;
      ranks[key] = index;
    }
    _lastSorted = null;
    _buildKeys = keys;
    final Node<T> root;
    final List<T> filtered;
    try {
      final filteredSource = _structureItems(next);
      filtered = filteredSource is List<T>
          ? filteredSource
          : filteredSource.toList();
      _buildSource = next;
      root = _buildNodeStructure(filtered);
    } finally {
      _buildSource = null;
      _buildKeys = null;
    }
    _requireOpen();
    if (revision != _dataVersion) {
      root.dispose();
      throw StateError('Collection changed during preparation');
    }
    final removed = _itemIndex.keys
        .where((key) => !keys.containsKey(key))
        .toSet();
    final previousRoot = _root;
    _items
      ..clear()
      ..addAll(next);
    _itemIndex = keys;
    _sectionOfKey.clear();
    _sortedItems = _lastSorted;
    _sortedBy = _sortedItems == null ? null : _localSortChain();
    _lastSorted = null;
    _sequence = ranks;
    _rankEpoch++;
    _nextSequence = next.length;
    _firstSequence = 0;
    _positions.clear();
    _positionsReady = false;
    _cachedFilteredItems = filtered;
    _root = root;
    _structureBuilt();
    _dataVersion++;
    final superseded = _slicedVersion != null;
    if (superseded) {
      _rebuildVersion++;
      _slicedVersion = null;
    }
    if (_loadedParents.isNotEmpty) removed.forEach(_loadedParents.remove);
    _selection.removeKeys(removed, notify: false);
    previousRoot.dispose();
    _notify(_takeRebuilt(cause));
    if (superseded && !isRebuilding) _releaseWaiters();
  }

  /// Inserts a new identity at source-order [index], returning `false` if its
  /// key already exists.
  ///
  /// Patched in place like [add] and [insertInSection] (O(log n) to find
  /// its place, plus the shift of the source list): the item takes a source
  /// rank between its neighbors' ([sourceRankOf]), so an insert at the top
  /// of 100,000 items reports one [CollectionItemInserted]. Rebuilt when a
  /// patch cannot keep a rebuild's structure (as for [insertInSection]),
  /// and in an item tree unless it goes last.
  bool insert(int index, T item) {
    _requireOpen();
    RangeError.checkValueInInterval(index, 0, _items.length, 'index');
    final key = _prepareSingle(item);
    if (_itemIndex.containsKey(key)) return false;
    final laid = _layOne(key, item);
    if (laid == null) return false;
    if (_patchInsert(key, laid.item, at: index)) return true;
    _commitItems([..._items]..insert(index, laid.item), .added);
    return true;
  }

  /// Inserts a new [item] so it appears at [index] among the own items of
  /// section [nodeId], returning `false` if its key already exists.
  ///
  /// Places [item] immediately before the item currently at [index] (or after
  /// the section's last item when [index] equals the section's length).
  /// [item] must belong in [nodeId] (by its group values; the root id
  /// while ungrouped). A section that does not
  /// exist yet takes only [index] 0 (the item creates it, as [add] does).
  /// Within a section items keep source order, so this needs a collection
  /// without a local sort; it throws a [StateError] with one, or in an item
  /// tree.
  ///
  /// Patched in place like [add] (O(log n) to find the position, plus the
  /// shift of the source list): the item takes a source rank between its
  /// neighbors' ([sourceRankOf]); when they are consecutive, the shorter
  /// run of consecutive ranks next to it moves up or down by one (ranks
  /// keep their order). Rebuilt when a patch cannot keep a rebuild's
  /// structure (multi-value or remote options, a new unsorted group that
  /// would not go last, declared sections it would reorder). An unsorted
  /// group the item now appears first in moves among its siblings.
  ///
  /// ```dart
  /// // Sections by status; insert a task second among the open ones.
  /// controller.insertInSection(controller.groupIdFor(['open']), 1, task);
  /// ```
  bool insertInSection(String nodeId, int index, T item) {
    _requireOpen();
    if (isTree) {
      throw StateError('insertInSection is not available in an item tree');
    }
    if (!(_sort?.isEmpty ?? true)) {
      throw StateError('insertInSection needs a collection without a sort');
    }
    final key = _prepareSingle(item);
    if (_itemIndex.containsKey(key)) return false;
    final laid = _layOne(key, item);
    if (laid == null) return false;
    return _insertInSection(nodeId, index, key, laid.item);
  }

  bool _insertInSection(String nodeId, int index, String key, T item) {
    final path = _groupPath(item);
    final node = _sectionFor(path, create: false);
    final id = path.isEmpty ? _root.id : _pathId(path);
    if (id != nodeId) {
      throw ArgumentError.value(nodeId, 'nodeId', 'the item belongs in $id');
    }
    RangeError.checkValueInInterval(index, 0, node?.length ?? 0, 'index');
    if (node == null || index == node.length) {
      _append(key, item);
      return true;
    }
    final next = node.at(index);
    final position = _sourceIndexOf(next);
    if (!_canPatch) {
      _commitItems([..._items]..insert(position, item), .added);
      return true;
    }
    final rank = _rankBefore(position);
    final visible = _passesLocalFilter(item);
    final leads = <Node<T>>[];
    if (visible && !_pathKeepsOrder(path, rank, newest: false, leads: leads)) {
      _commitItems([..._items]..insert(position, item), .added);
      return true;
    }
    _sequence[key] = rank;
    _items.insert(position, item);
    _itemIndex[key] = item;
    _positions.clear();
    _positionsReady = false;
    _commitPatch([if (visible) ..._attach(path, item, leads: leads)]);
    return true;
  }

  // A free source rank for an item that goes at [position] of the source
  // list (before the item there): between its neighbours' ranks; when
  // they are consecutive, the shorter run of consecutive ranks on either
  // side moves outward by one to make room.
  //
  // With [skip], the source list holds at that index an item that is not
  // counted (one that moves there: [_patchMove]); [position] counts the
  // others.
  int _rankBefore(int position, {int skip = -1}) {
    final length = skip < 0 ? _items.length : _items.length - 1;
    T itemAt(int index) => _items[skip < 0 || index < skip ? index : index + 1];
    int rankAt(int index) => _sequence[keyOf(itemAt(index))]!;
    final next = rankAt(position);
    if (position == 0) {
      final rank = next - 1;
      if (rank < _firstSequence) _firstSequence = rank;
      return rank;
    }
    final previous = rankAt(position - 1);
    if (next - previous > 1) return previous + ((next - previous) >> 1);
    var up = position;
    var down = position - 1;
    // Stored items take new ranks: no kept first rank holds.
    _rankEpoch++;
    while (true) {
      if (up + 1 >= length || rankAt(up + 1) - rankAt(up) > 1) {
        for (var i = up; i >= position; i--) {
          final shifted = keyOf(itemAt(i));
          _sequence[shifted] = _sequence[shifted]! + 1;
        }
        final last = rankAt(up);
        if (last >= _nextSequence) _nextSequence = last + 1;
        return next;
      }
      if (down == 0 || rankAt(down) - rankAt(down - 1) > 1) {
        for (var i = down; i < position; i++) {
          final shifted = keyOf(itemAt(i));
          _sequence[shifted] = _sequence[shifted]! - 1;
        }
        final first = rankAt(down);
        if (first < _firstSequence) _firstSequence = first;
        return previous;
      }
      up++;
      down--;
    }
  }

  /// Prepends new [items] (skipping existing keys) before existing source
  /// items and returns how many were added.
  ///
  /// Patched in place when ungrouped or grouped only by sorted options into
  /// existing sections; triggers a rebuild otherwise.
  int prependAll(Iterable<T> items) {
    final fresh = _layNew(items);
    if (fresh.isEmpty) return 0;
    if (!_patchPrepend(fresh)) _commitItems([...fresh, ..._items], .added);
    return fresh.length;
  }

  bool _patchPrepend(List<T> fresh) {
    if (!_canPatch || _items.isEmpty || fresh.length * 4 > _items.length) {
      return false;
    }
    // Unsorted groups order by first appearance, which a prepend changes.
    if (_group?.options.any((o) => o.sortOption == null) ?? false) {
      return false;
    }
    final targets = <Node<T>?>[];
    for (final item in fresh) {
      if (!_passesLocalFilter(item)) {
        targets.add(null);
        continue;
      }
      final path = _groupPath(item);
      final node = _sectionFor(path, create: false);
      // A new sorted section needs a rebuild to find its place, and so does
      // a declared section that held no items.
      if (node == null ||
          (_hasDeclared && path.isNotEmpty && !_holdsItems(node))) {
        return false;
      }
      targets.add(node);
    }
    final startRank = _firstSequence - fresh.length;
    final freshKeys = [for (final item in fresh) keyOf(item)];
    // Assign temporary ranks and validate sort comparisons before mutating
    // _items, _itemIndex, _firstSequence, or _root so a throwing sortIdentifier
    // leaves the controller intact.
    final List<T>? nextSorted;
    final bySection = LinkedHashMap<Node<T>, List<T>>.identity();
    final sortedBySection = LinkedHashMap<Node<T>, List<T>>.identity();
    for (var i = 0; i < fresh.length; i++) {
      _sequence[freshKeys[i]] = startRank + i;
    }
    try {
      final sorted = _sortedItems;
      if (sorted != null) {
        nextSorted = _mergeSorted(sorted, _sortBySection([...fresh]));
      } else {
        nextSorted = null;
      }
      for (var i = 0; i < fresh.length; i++) {
        if (targets[i] case final node?) {
          (bySection[node] ??= <T>[]).add(fresh[i]);
        }
      }
      for (final MapEntry(key: node, value: items) in bySection.entries) {
        final ordered = _sortBySection(items);
        if (node.isNotEmpty && ordered.isNotEmpty) {
          // Validate comparison between new items and existing section items.
          _sectionCompare(ordered.first, node.first);
        }
        sortedBySection[node] = ordered;
      }
    } catch (_) {
      freshKeys.forEach(_sequence.remove);
      rethrow;
    }
    _firstSequence = startRank;
    for (var i = 0; i < fresh.length; i++) {
      _itemIndex[freshKeys[i]] = fresh[i];
    }
    _items.insertAll(0, fresh);
    _positions.clear();
    _positionsReady = false;
    if (nextSorted != null) _sortedItems = nextSorted;
    for (final MapEntry(key: node, value: items) in sortedBySection.entries) {
      node.mergeUnique(items, _sectionCompare);
    }
    // A prepended item may now be a section's first: it moves among the
    // sections it ties with.
    _commitPatch(_insertions(sortedBySection, settle: true, report: true));
    return true;
  }

  /// Moves a source-order item to its final index after removal.
  ///
  /// Patched in place like [remove] and [insertInSection]: the item leaves
  /// its section and joins it again at the place its new source rank
  /// gives it (O(log n) to find it, plus the shift of the source list),
  /// reported as a removal and an insertion. Rebuilt when a patch cannot
  /// keep a rebuild's structure (as for [insertInSection]).
  void move(int oldIndex, int newIndex) {
    _requireOpen();
    RangeError.checkValidIndex(oldIndex, _items, 'oldIndex');
    RangeError.checkValidIndex(newIndex, _items, 'newIndex');
    if (oldIndex == newIndex) return;
    if (_patchMove(oldIndex, newIndex)) return;
    final next = [..._items];
    final item = next.removeAt(oldIndex);
    next.insert(newIndex, item);
    _commitItems(next, .moved);
  }

  // Moves the item at [from] of the source list to [to] (its index after
  // removal) in place: it takes the source rank of its new place and
  // moves within its section (and the sorted items) to where that rank
  // puts it, shifting only the items in between, O(|to - from|) plus the
  // sections' moves. Returns false, changing nothing, when a rebuild is
  // needed.
  bool _patchMove(int from, int to) {
    if (isTree) return _patchTreeMove(from, to);
    if (_canPatchMultiValue) return _patchMultiMove(from, to);
    if (!_canPatch) return false;
    final item = _items[from];
    final key = keyOf(item);
    final rank = _sequence[key]!;
    final node = _passesLocalFilter(item)
        ? _sectionFor(_groupPath(item), create: false)
        : null;
    final index = node == null ? -1 : _sectionIndexOf(node, item);
    if (node != null && index < 0) return false;
    // The unsorted groups above it, with their first ranks: they go in the
    // order of their first-appearing items, which it may stop or start
    // being.
    final unsorted = <(Node<T>, int)>[];
    var level = node;
    while (level != null && level.hasParent) {
      final option = level.extra;
      if (option is GroupOption<T, dynamic> && option.sortOption == null) {
        unsorted.add((level, _firstRank(level)));
      }
      level = level.parent;
    }
    // Declared sections keep their own places among them: rebuild.
    if (unsorted.isNotEmpty && _hasDeclared) return false;
    final sorted = _sortedItems;
    final sortedIndex = sorted == null
        ? -1
        : _sortedIndexOf((i) => sorted[i], sorted.length, item);
    moveWithin(_items, from, to, item);
    final moved = to == _items.length - 1
        ? _nextSequence++
        : _rankBefore(to, skip: to);
    _sequence[key] = moved;
    _rankEpoch++;
    if (_positionsReady) {
      for (var i = math.min(from, to); i <= math.max(from, to); i++) {
        _positions[keyOf(_items[i])] = i;
      }
    }
    if (sorted != null) {
      if (sortedIndex < 0) {
        _sortedItems = null;
      } else {
        moveWithin(
          sorted,
          sortedIndex,
          _placeAmongOthers((i) => sorted[i], sorted.length, sortedIndex, item),
          item,
        );
      }
    }
    final changes = <CollectionChange>[];
    if (node != null) {
      final at = _placeAmongOthers(node.at, node.length, index, item);
      if (at != index) {
        node.moveUnique(index, at, item);
        changes
          ..add(CollectionItemRemoved.inSection(node, index, key, item))
          ..add(CollectionItemInserted.inSection(node, at, item, isNew: false));
        if (index == 0 || at == 0) changes.addAll(_settleUp(node));
      }
      // Deepest first: a group's rank counts only the items under it.
      for (final (level, first) in unsorted) {
        if (first == rank || moved < first) {
          if (_moveByFirstRank(level) case final move?) changes.add(move);
        }
      }
    }
    _commitPatch(changes);
    return true;
  }

  // Where [item], stored at [index] of [length] items read through [at]
  // but no longer in order there (its rank changed), goes among the others
  // (ordered by [_sectionCompare]): its index once moved.
  int _placeAmongOthers(
    T Function(int index) at,
    int length,
    int index,
    T item,
  ) => _placeIn((i) => at(i < index ? i : i + 1), length - 1, item);

  /// Atomically replaces source order; last duplicate identity wins.
  void replaceAll(Iterable<T> items) {
    _requireOpen();
    onReplacing?.call();
    _commitItems(
      _lay(_prepare(items), replaces: true).values.toList(),
      .replaced,
    );
  }

  /// Applies removals and keyed upserts in one coherent notification.
  void applyDiff({
    Iterable<T> upserts = const [],
    Iterable<String> removals = const [],
  }) {
    final prepared = _prepare(upserts);
    final removeKeys = removals.toSet();
    _requireOpen();
    overlay?.removed(removeKeys);
    _applyDiff(_lay(prepared), removeKeys);
  }

  void _applyDiff(Map<String, T> prepared, Set<String> removeKeys) {
    if (_applyDiffInPlace(prepared, removeKeys)) return;
    final next = {for (final item in _items) keyOf(item): item}
      ..removeWhere((key, item) => removeKeys.contains(key));
    next.addAll(prepared);
    _commitItems(
      next.values.toList(),
      prepared.keys.any((key) => !_itemIndex.containsKey(key))
          ? .added
          : removeKeys.any(_itemIndex.containsKey)
          ? .removed
          : .updated,
    );
  }

  // [applyDiff] as in-place patches with one notification; false, changing
  // nothing, when a rebuild is needed.
  bool _applyDiffInPlace(Map<String, T> prepared, Set<String> removeKeys) {
    // A key both removed and upserted re-enters last: leave it to a rebuild.
    if (removeKeys.any(prepared.containsKey)) return false;
    final List<T> removed;
    if (removeKeys.isEmpty) {
      removed = const [];
    } else {
      removed = [
        for (final key in removeKeys)
          if (_itemIndex.containsKey(key)) _itemIndex[key] as T,
      ];
      if (removed.length > 1) {
        removed.sort(
          (a, b) => _sequence[keyOf(a)]!.compareTo(_sequence[keyOf(b)]!),
        );
      }
    }
    final fresh = <T>[];
    final updates = <(T, T)>[];
    for (final MapEntry(:key, value: item) in prepared.entries) {
      final previous = _itemIndex[key];
      if (previous != null) {
        if (!identical(previous, item)) updates.add((previous, item));
      } else if (_storesNullAt(key)) {
        if (item != null) updates.add((null as T, item));
      } else {
        fresh.add(item);
      }
    }
    if (removed.isEmpty && fresh.isEmpty && updates.isEmpty) return true;
    final versionBefore = _dataVersion;
    if (removed.isNotEmpty && !_patchRemoveMany(removed, notify: false)) {
      return false;
    }
    List<CollectionChange>? updated;
    try {
      updated = _patchUpdateMany(updates);
    } catch (_) {
      if (removed.isNotEmpty && _dataVersion == versionBefore) {
        _commitPatch(const [_rebuiltRemoved]);
      }
      rethrow;
    }
    if (updated == null) {
      // Removals already applied, unannounced: rebuild from here.
      try {
        _commitItems(
          [for (final item in _items) _replaced(prepared, item), ...fresh],
          fresh.isNotEmpty
              ? .added
              : removed.isNotEmpty
              ? .removed
              : .updated,
        );
      } catch (_) {
        if (removed.isNotEmpty && _dataVersion == versionBefore) {
          _commitPatch(const [_rebuiltRemoved]);
        }
        rethrow;
      }
      return true;
    }
    try {
      if (fresh.isEmpty ||
          !_patchAppend(fresh, alone: removed.isEmpty && updated.isEmpty)) {
        if (fresh.isEmpty) {
          _commitPatch(removed.isEmpty ? updated : const [_rebuiltRemoved]);
        } else {
          _commitItems([..._items, ...fresh], .added);
        }
      }
    } catch (_) {
      if (_dataVersion == versionBefore) {
        if (removed.isNotEmpty) {
          _commitPatch(const [_rebuiltRemoved]);
        } else if (updates.isNotEmpty) {
          _commitPatch(updated);
        }
      }
      rethrow;
    }
    return true;
  }

  /// Opens or closes the group or tree branch [nodeId], whether it is shown,
  /// hidden by a filter or not loaded yet; it keeps that until this, another
  /// expansion call or [restoreState] changes it.
  ///
  /// In an item tree ([isTree]) [nodeId] is the key of an item. In a grouped
  /// collection it is a group id ([Node.id], [groupIdFor]), also of a grouping
  /// that is not active now; in a grouped tree ([isGroupedTree]) either. Where
  /// an item there has the id of a group as its key, [nodeId] names the group;
  /// [setBranchExpanded] opens the item. Throws an [ArgumentError] for a
  /// [nodeId] that cannot name anything in this collection.
  ///
  /// ```dart
  /// // Grouped by status, then by priority.
  /// controller.setExpanded(
  ///   controller.groupIdFor([Status.open, 'high']),
  ///   expanded: false,
  /// );
  /// ```
  void setExpanded(String nodeId, {required bool expanded}) {
    _requireOpen();
    if (nodeId == _root.id && !_itemIndex.containsKey(nodeId)) {
      return; // The root is always open.
    } else if (_namesBranch(nodeId)) {
      setBranchExpanded(nodeId, expanded: expanded);
    } else if (_groupAt(nodeId) case final node?) {
      if (_setNodeExpanded(node, expanded)) {
        _notify([CollectionExpansionChanged.inSection(node)]);
      }
    } else if (isGroupId(nodeId)) {
      _expansion.setGroup(nodeId, expanded: expanded);
    } else {
      throw ArgumentError.value(
        nodeId,
        'nodeId',
        'is not a group id (see groupIdFor)',
      );
    }
  }

  /// Opens or closes the tree branch of the item [key], as [setExpanded] does
  /// but never a group.
  ///
  /// For callers that know they hold an item: in a grouped tree
  /// ([isGroupedTree]) its key can be the id of a group.
  void setBranchExpanded(String key, {required bool expanded}) {
    _requireOpen();
    if (_parentKeyOf == null) throw StateError('Not an item tree');
    if (_branchAt(key) case final node?) {
      if (_setNodeExpanded(node, expanded)) {
        _notify([CollectionExpansionChanged.inSection(node)]);
      }
      return;
    }
    // It can be open in one group and closed in another.
    final isChange = _sectionsHolding(key).any(
      (section) => isBranchExpanded(key, section: section) != expanded,
    );
    _expansion.setBranch(key, expanded: expanded);
    if (isChange) {
      _notify(const [CollectionRebuilt(cause: .expansion)]);
    }
  }

  // The group [id] in the structure shown, and the branch of the item [key].
  Node<T>? _groupAt(String id) => structureIsTree ? null : _nodeAt(id);
  Node<T>? _branchAt(String key) => structureIsTree ? _nodeAt(key) : null;

  Node<T>? _nodeAt(String id) {
    final node = _root.findNode(id);
    return node != null && node.hasParent ? node : null;
  }

  // Whether [id] is an item key and not the id of a group. It can only be a
  // group's when it is made of grouping options, active or not; an item with
  // that key is then meant unless the items are grouped and there is such a
  // group: one shown, or one some item is in.
  bool _namesBranch(String id) {
    if (_parentKeyOf == null) return false;
    if (!_treeInGroups || !isGroupId(id)) return true;
    final keys = group_id.groupKeysOf(id);
    final options = [for (final o in groupOptionsOf(id)) _group?[o]];
    if (options.contains(null)) return true;
    if (!_itemIndex.containsKey(id)) return false;
    if (!isGroupedTree) return true;
    return _groupAt(id) == null &&
        !_items.any((item) {
          for (var i = 0; i < keys.length; i++) {
            if (!options[i]!.groupKeysFor(item).contains(keys[i])) return false;
          }
          return true;
        });
  }

  // Opens or closes [node] without a notification; returns whether that
  // changed what it shows.
  bool _setNodeExpanded(Node<T> node, bool expanded) {
    final before = node.isExpanded;
    node.collapse(state: expanded ? Tristate.no : Tristate.yes, notify: false);
    return node.isExpanded != before;
  }

  /// The id of the group for the group [values] (one per grouping level,
  /// outermost first, as [declareSection] takes them) under the current
  /// grouping, whether or not it is loaded.
  ///
  /// ```dart
  /// controller.groupIdFor([Status.open]); // 'status:Status.open'
  /// ```
  String groupIdFor(List<Object?> values) {
    final options = _group?.options.toList() ?? const [];
    if (values.isEmpty || values.length > options.length) {
      throw ArgumentError.value(
        values,
        'values',
        'must have one value for each of 1 to ${options.length} levels',
      );
    }
    String? id;
    for (var i = 0; i < values.length; i++) {
      final key = options[i].groupKeyForValue(values[i]);
      if (key == null) {
        throw ArgumentError.value(values, 'values', 'must not hold null');
      }
      id = groupIdOf(id, options[i].id, key);
    }
    return id!;
  }

  /// The group keys the group id [groupId] is made of, outermost first: what
  /// a loader for the rows of one section sends to its server.
  ///
  /// ```dart
  /// CollectionController.groupKeysOf('status:open/priority:high');
  /// // ['open', 'high']
  /// ```
  static List<String> groupKeysOf(String groupId) =>
      group_id.groupKeysOf(groupId);

  /// Returns whether group or tree branch [nodeId] is expanded.
  ///
  /// For a [nodeId] that is not loaded, returns what [setExpanded] or
  /// [restoreState] decided for it, else `false`. Where an item has the id of
  /// a group as its key, [nodeId] names the group, as in [setExpanded].
  bool isExpanded(String nodeId) {
    if (nodeId == _root.id && !_itemIndex.containsKey(nodeId)) return true;
    if (_namesBranch(nodeId)) return isBranchExpanded(nodeId);
    return _groupAt(nodeId)?.isExpanded ??
        _expansion.groupChoice(nodeId) ??
        false;
  }

  /// Whether the item [key] of an item tree or grouped tree shows its
  /// children; in a grouped tree ([isGroupedTree]) those in the group
  /// [section], by default the first group that holds the item. An item in
  /// several groups can start open in one and closed in another, where it has
  /// another level.
  ///
  /// For a [key] that is not loaded, returns what was decided for it, else
  /// `false`.
  bool isBranchExpanded(String key, {Node<T>? section}) {
    if (!structureIsGroupedTree || !_itemIndex.containsKey(key)) {
      return _branchAt(key)?.isExpanded ??
          _expansion.branchChoice(key) ??
          false;
    }
    return _expansion.isBranchExpanded(key, () {
      final holder = section ?? _sectionHolding(key);
      return holder == null
          ? (groups: structureGrouping.length, branches: 1)
          : (
              groups: holder.depth,
              branches: _parentsIn(holder, key).length + 1,
            );
    });
  }

  // The section that shows the item with [key]: the first of several.
  Node<T>? _sectionHolding(String key) => _sectionsHolding(key).firstOrNull;

  Iterable<Node<T>> _sectionsHolding(String key) => hasMultiValueSections
      ? _root.descendants().where((node) => node.containsKey(key))
      : [?sectionOf(key)];

  // The keys of the items above the one with [key] in the item tree that
  // [section] of a grouped tree shows, nearest first.
  List<String> _parentsIn(Node<T> section, String key) {
    if (!section.containsKey(key)) return const [];
    final above = <String>{};
    var child = key;
    while (true) {
      final parent = parentKeyOf(section[child] as T);
      if (parent == null || parent == child || !section.containsKey(parent)) {
        return [...above];
      }
      if (parent == key || !above.add(parent)) break;
      child = parent;
    }
    // On or below a parent cycle, which the tree cuts somewhere.
    final (:parents, children: _) = _sectionTree(section);
    final keys = [for (final item in section) section.keyOf(item)];
    return [
      for (var i = parents[keys.indexOf(key)]; i >= 0; i = parents[i]) keys[i],
    ];
  }

  /// Expands or collapses every group and branch, as one change: the ones
  /// shown, the ones a filter hides and the ones that load later.
  ///
  /// Listeners hear of it when one that is shown opens or closes.
  void setAllExpanded({required bool expanded}) =>
      collapseToLevel(expanded ? CollapseSnapshot.allLevels : 0);

  /// Expands the outermost [level] levels of groups and branches and
  /// collapses the deeper ones, as one change; 0 collapses everything.
  ///
  /// Like [setAllExpanded] it holds for groups that load later too.
  void collapseToLevel(int level) =>
      _changeAll(() => _expansion.setAll(math.max(level, 0)));

  void _changeAll(void Function() change) {
    _requireOpen();
    final before = _openNow();
    change();
    final after = _openNow();
    for (var i = 0; i < before.length; i++) {
      if (before[i] == after[i]) continue;
      _notify(const [CollectionRebuilt(cause: .expansion)]);
      return;
    }
  }

  // Whether each group and branch of the structure shown is open, in its
  // order.
  List<bool> _openNow() {
    final open = <bool>[];
    final isGroupedTree = structureIsGroupedTree;
    for (final node in _root.descendants()) {
      open.add(node.isExpanded);
      if (!isGroupedTree) continue;
      visitSectionTree(node, (_, _, {isOpen}) {
        if (isOpen != null) open.add(isOpen);
      }, all: true);
    }
    return open;
  }

  /// Expands every collapsed ancestor section or tree branch enclosing [key]
  /// in a single notification.
  ///
  /// Returns `true` if any ancestor was expanded, or `false` if [key] is
  /// absent, filtered out, or already visible.
  bool expandToKey(String key) {
    _requireOpen();
    if (!_itemIndex.containsKey(key)) return false;
    final node = _sectionHolding(key);
    if (node == null) return false;

    final opened = <Node<T>>[];
    for (
      Node<T>? ancestor = node;
      ancestor != null && ancestor.hasParent;
      ancestor = ancestor.parent
    ) {
      if (ancestor.isCollapsed && _setNodeExpanded(ancestor, true)) {
        opened.add(ancestor);
      }
    }

    var branchOpened = false;
    if (structureIsGroupedTree) {
      for (final parent in _parentsIn(node, key)) {
        if (isBranchExpanded(parent, section: node)) continue;
        _expansion.setBranch(parent, expanded: true);
        branchOpened = true;
      }
    }

    if (opened.isEmpty && !branchOpened) return false;
    _notify(
      !branchOpened && opened.length == 1
          ? [CollectionExpansionChanged.inSection(opened.single)]
          : const [CollectionRebuilt(cause: .expansion)],
    );
    return true;
  }

  /// Optional function to load data from external source.
  ///
  /// Another one is used by the page loads that start from then on; a load
  /// already running finishes with the one it started with. Without one the
  /// running loads end, and paging starts again with the next one.
  DataLoader<T>? get dataLoader => _dataLoader;
  set dataLoader(DataLoader<T>? loader) {
    _requireOpen();
    if (identical(loader, _dataLoader)) return;
    _dataLoader = loader;
    if (loader == null) _resetPaging();
  }

  void _resetPaging() {
    for (final adapter in _pageAdapters.values) {
      adapter.reset();
    }
    _pagination.resetAll();
    _staleIds.clear();
  }

  // Loads a page with the current [dataLoader].
  Future<PageResponse<T>> _loadWithCurrent(PageRequest request) =>
      _dataLoader!(request);

  // The listeners run once the overlay is done with the page.
  void Function(void Function() store)? _startLoad() {
    final end = overlay?.startLoad();
    if (end == null) return null;
    return (store) => _isDisposed ? end(store) : batch(() => end(store));
  }

  // ===========================================================================
  // Managers
  // ===========================================================================

  FilterManager<T>? _filter;
  SortManager<T>? _sort;
  GroupManager<T>? _group;
  final SelectionManager _selection;
  final bool _ownsSelection;

  /// Filter manager for applying filters ([attachFilter] gives one later).
  FilterManager<T>? get filter => _filter;

  /// Sort manager for sorting items ([attachSort] gives one later).
  SortManager<T>? get sort => _sort;

  /// Group manager for hierarchical grouping ([attachGroup] gives one
  /// later).
  GroupManager<T>? get group => _group;

  /// Gives a collection made without a [filter] manager the [manager],
  /// as if it had been made with it: its filters apply from now on.
  ///
  /// The manager stays the caller's, as one given to the constructor.
  /// Throws a [StateError] when the collection already has one.
  void attachFilter(FilterManager<T> manager) {
    _requireOpen();
    if (_filter != null) throw StateError('The collection has filters');
    _filter = manager..addChangeListener(_onQueryChanged);
    _lastRemoteFilterState = _remoteFilterState();
    if (manager.isNotEmpty) _onQueryChanged();
  }

  /// Gives a collection made without a [sort] manager the [manager], as
  /// if it had been made with it: its sorts apply from now on.
  ///
  /// The manager stays the caller's, as one given to the constructor.
  /// Throws a [StateError] when the collection already has one.
  void attachSort(SortManager<T> manager) {
    _requireOpen();
    if (_sort != null) throw StateError('The collection has sorts');
    _sort = manager..addChangeListener(_onSortChanged);
    _lastRemoteSortState = _remoteSortState();
    if (manager.isNotEmpty) _onSortChanged();
  }

  /// Gives a collection made without a [group] manager the [manager], as
  /// if it had been made with it: its grouping applies from now on.
  ///
  /// The manager stays the caller's, as one given to the constructor.
  /// Throws a [StateError] when the collection already has one.
  void attachGroup(GroupManager<T> manager) {
    _requireOpen();
    if (_group != null) throw StateError('The collection has groups');
    _group = manager..addChangeListener(_onGroupChanged);
    if (manager.isNotEmpty) _onGroupChanged();
  }

  /// Selection manager for tracking selected items.
  SelectionManager get selection => _selection;

  // ===========================================================================
  // Pagination State
  // ===========================================================================

  final PaginationState _pagination = PaginationState();

  /// Pagination state for tracking loading status per edge.
  PaginationState get pagination => _pagination;

  // ===========================================================================
  // Tree Building State
  // ===========================================================================

  late Node<T> _root;
  List<T>? _cachedFilteredItems;

  // Every stored item in local sort order (ties in source order), kept
  // while the sort and the items are unchanged so filter and grouping
  // changes never re-sort. Null when it must be recomputed.
  List<T>? _sortedItems;

  // The sorted list computed by the last [_structureItems] call.
  List<T>? _lastSorted;

  // The local sort chain [_sortedItems] was ordered by:
  // (option, order, customValue).
  List<(SortOption<T, dynamic>, SortOrder, Object?)>? _sortedBy;

  List<(SortOption<T, dynamic>, SortOrder, Object?)> _localSortChain() => [
    for (final option in _sort?.activeSorts ?? <SortOption<T, dynamic>>[])
      if (option.isLocal)
        (
          option,
          option.sortOrder,
          option is CustomSortOption<T> ? option.current : null,
        ),
  ];

  // [sorted] re-ordered for the same sort chain with every direction
  // flipped: runs of equal items reverse, each run keeps source order.
  List<T> _flipSorted(List<T> sorted) => _sort!.reverseOrder(sorted);

  // The items in source order while building the structure (orders
  // unsorted groups by first appearance).
  List<T>? _buildSource;
  int _rebuildVersion = 0;

  /// The root node containing the controller-managed structure.
  ///
  /// Treat this node and its descendants as a read-only view owned by this
  /// controller. Mutating [root] directly (`add`, `remove`, `detach`,
  /// `dispose`, etc.) bypasses controller indices, sequence ranks, and change
  /// notifications; use [CollectionController] mutation methods instead.
  Node<T> get root => _root;

  // ===========================================================================
  // Public API - Root Node (Output)
  // ===========================================================================

  /// Convenience getter for flat iteration over root items.
  ///
  /// Grouped collections and item trees list the items of every section in
  /// on-screen pre-order (child sections before ungrouped own items; tree
  /// parents immediately followed by their descendants); with a multi-value
  /// group option an item shown in several sections is listed once per section
  /// (so is [length]).
  Iterable<T> get items {
    if (!_root.hasChildren) return _root;
    final result = <T>[];
    if (structureIsTree) {
      _collectTreeItems(_root, result, visibleOnly: false);
    } else {
      _collectGroupedItems(_root, result, visibleOnly: false);
    }
    return result;
  }

  /// Total number of items (after filtering); see [items] for multi-value
  /// grouping.
  int get length => _root.hasChildren ? _root.flattenedLength : _root.length;

  /// Whether the collection is empty (after filtering).
  ///
  /// Stops at the first item: in a grouped collection or a tree it does
  /// not count the items as [length] does.
  bool get isEmpty =>
      _root.hasChildren ? _root.flattenedItems.isEmpty : _root.isEmpty;

  /// Whether the collection has items (after filtering); see [isEmpty].
  bool get isNotEmpty => !isEmpty;

  /// Returns the item with [key], or `null` if absent.
  T? operator [](String key) => _itemIndex[key];

  /// Returns whether an item with [key] exists in this collection.
  bool containsKey(String key) => _itemIndex.containsKey(key);

  /// Default page size for pagination, used by the loads that start from then
  /// on.
  int get defaultPageSize => _defaultPageSize;
  set defaultPageSize(int value) {
    if (value <= 0) throw ArgumentError.value(value, 'defaultPageSize');
    _defaultPageSize = value;
  }

  // ===========================================================================
  // Initialization
  // ===========================================================================

  void _initRoot() {
    _root = Node<T>(id: 'root', keyOf: keyOf, expansion: _rootExpansion);
    _rebuildRoot();
  }

  void _setupListeners() {
    _filter?.addChangeListener(_onQueryChanged);
    _lastRemoteFilterState = _remoteFilterState();
    _lastRemoteSortState = _remoteSortState();
    _sort?.addChangeListener(_onSortChanged);
    _group?.addChangeListener(_onGroupChanged);
    _selection.addChangeListener(notifyChanged);
    _pagination.addChangeListener(_onPaginationChanged);
  }

  // Hinted keys the current tree structure was built with.
  Set<String> _builtHints = const {};

  Set<String> _activeHints() => {
    for (final id in _pagination.hintedIds)
      if (_pagination.hasHint(id)) id,
  };

  void _onPaginationChanged() {
    if (_isDisposed) return;
    if (isTree) {
      final hints = _activeHints();
      if (hints.length != _builtHints.length ||
          !hints.containsAll(_builtHints)) {
        // Hinted items become (or stop being) expandable branches.
        final superseded = _slicedVersion != null;
        if (superseded) {
          _rebuildVersion++;
          _slicedVersion = null;
        }
        _rebuildRoot();
        _notify(_takeRebuilt(.paging));
        if (superseded && !isRebuilding) _releaseWaiters();
        return;
      }
    }
    _notify(const [CollectionPagingChanged()]);
  }

  // ===========================================================================
  // Change Handlers
  // ===========================================================================

  /// Filters, sorts and groups all items again, and reads the parents of an
  /// item tree again.
  ///
  /// The managers report what they are told, not what the closures given to
  /// them read. Call this when such a closure answers differently now for the
  /// same items: the test of a filter compares with another limit, a sort
  /// reads another field. Keys are not read again, see [setTree]. Selection and
  /// expansion stay.
  ///
  /// Reports one [CollectionRebuilt] with [CollectionRebuildCause.filter], and
  /// works in slices above [sliceThreshold], as a change of a filter does.
  void reevaluate() {
    _requireOpen();
    _sortedItems = null;
    _sortedBy = null;
    _filterAnew();
  }

  void _onQueryChanged() {
    if (_isDisposed) return;
    _expansion.filterChanged();
    _filterAnew();
  }

  void _filterAnew() {
    _invalidateFilteredCache();
    if (_slices) {
      unawaited(_rebuildSliced(.filter));
    } else {
      final superseded = _slicedVersion != null;
      if (superseded) {
        _rebuildVersion++;
        _slicedVersion = null;
      }
      _rebuildRoot();
      _notify(_takeRebuilt(.filter));
      if (superseded && !isRebuilding) _releaseWaiters();
    }

    // Only a change to a remote filter's values asks the server again.
    final remote = _remoteFilterState();
    if (remote != _lastRemoteFilterState) {
      // In a batch, the query it leaves is compared when it ends.
      if (_batchDepth > 0) {
        _remoteQueryChanged = true;
        return;
      }
      _lastRemoteFilterState = remote;
      _refreshInBackground();
    }
  }

  final List<RemoteRefreshListener> _remoteRefreshListeners =
      <RemoteRefreshListener>[];

  /// Registers [listener] to be called with the refresh that a change to
  /// the remote filters or remote sorts starts, as it starts.
  ///
  /// Nobody awaits that refresh: its failure is left in [pagination]
  /// (`hasError`) and does not escape as an uncaught error. An owner that
  /// reports its loads (logs them, shows their errors, keeps state such as
  /// a highlight in step with the items) listens here, and observes that
  /// refresh as it would one it started itself.
  ///
  /// Several owners can listen at once (two screens over one shared
  /// controller, say). Like [addChangeListener], the same listener can be
  /// added more than once and is then called once per registration.
  ///
  /// See also:
  ///
  ///  * [removeRemoteRefreshListener], which stops calling [listener].
  void addRemoteRefreshListener(RemoteRefreshListener listener) {
    if (_isDisposed) throw StateError('Owner has been disposed');
    _remoteRefreshListeners.add(listener);
  }

  /// Removes a [listener] added with [addRemoteRefreshListener].
  ///
  /// If it was added more than once, only one registration is removed.
  /// Returns silently when it was not registered, and may be called after
  /// [dispose].
  void removeRemoteRefreshListener(RemoteRefreshListener listener) {
    _remoteRefreshListeners.remove(listener);
  }

  // Refreshes after a remote query change and hands the refresh to the
  // [addRemoteRefreshListener] listeners.
  void _refreshInBackground() {
    final refreshing = refresh();
    unawaited(refreshing.catchError((Object _) {}));
    if (_remoteRefreshListeners.isEmpty) return;
    // A snapshot: a listener may add, remove listeners, or dispose.
    for (final listener in List.of(_remoteRefreshListeners)) {
      if (_isDisposed || !_remoteRefreshListeners.contains(listener)) continue;
      listener(refreshing);
    }
  }

  // The remote filters' ids and values when the server last saw them.
  int? _lastRemoteFilterState;

  // What the server sees of the remote filters: those with values (a
  // request leaves out a filter without values), so adding one without
  // values asks nothing, and removing one with values asks again.
  int _remoteFilterState() => Object.hashAll([
    for (final filter in _filter?.remoteFilters ?? <Filter<T, dynamic>>[])
      if (filter.isNotEmpty)
        Object.hash(filter.id, Object.hashAllUnordered(filter.values)),
  ]);

  // The remote sorts' ids and directions when the server last saw them.
  int? _lastRemoteSortState;

  int _remoteSortState() => Object.hashAll([
    for (final sort in _sort?.remoteSorts ?? <SortOption<T, dynamic>>[])
      Object.hash(sort.id, sort.sortString),
  ]);

  static bool _isFlippedChain<T>(
    List<(SortOption<T, dynamic>, SortOrder, Object?)> chain,
    List<(SortOption<T, dynamic>, SortOrder, Object?)> previous,
  ) {
    for (var i = 0; i < chain.length; i++) {
      if (!identical(chain[i].$1, previous[i].$1) ||
          !identical(chain[i].$3, previous[i].$3) ||
          chain[i].$2.isNone ||
          previous[i].$2.isNone ||
          chain[i].$2 == previous[i].$2) {
        return false;
      }
    }
    return true;
  }

  void _onSortChanged() {
    if (_isDisposed) return;
    final previous = _sortedItems;
    final previousChain = _sortedBy;
    _sortedItems = null;
    _sortedBy = null;
    final chain = _localSortChain();
    // Toggling the direction of the same sort reverses the cached order in
    // O(n) instead of sorting again (sliced rebuilds sort in slices instead,
    // so no single block runs long).
    final canFlip =
        !_slices &&
        previousChain != null &&
        chain.isNotEmpty &&
        _sort!.canReverseOrder &&
        chain.length == previousChain.length &&
        _isFlippedChain(chain, previousChain);
    final willResortSections =
        !_slices && !isTree && (_group?.hasActiveGroups ?? false) && _canPatch;
    if (canFlip && !willResortSections && previous != null) {
      _sortedItems = _flipSorted(previous);
      _sortedBy = chain;
    }
    // Only a change to the remote sorts (added, removed, reordered or a new
    // direction) asks the server again.
    final remote = _remoteSortState();
    if (remote != _lastRemoteSortState) {
      final localUnchanged =
          previous != null &&
          previousChain != null &&
          chain.length == previousChain.length &&
          [
            for (var i = 0; i < chain.length; i++)
              identical(chain[i].$1, previousChain[i].$1) &&
                  identical(chain[i].$3, previousChain[i].$3) &&
                  chain[i].$2 == previousChain[i].$2,
          ].every((same) => same);
      if (_batchDepth == 0) {
        _lastRemoteSortState = remote;
        _refreshInBackground();
        if (localUnchanged || (chain.isEmpty && previousChain == null)) {
          if (localUnchanged) {
            _sortedItems = previous;
            _sortedBy = previousChain;
          }
          return;
        }
      } else {
        // In a batch, the query it leaves is compared when it ends; the local
        // order is applied now when it changed, as it would be after a
        // remote change undone in the same batch.
        _remoteQueryChanged = true;
        if (localUnchanged) {
          _sortedItems = previous;
          _sortedBy = previousChain;
          return;
        }
      }
    }
    if (_slices) {
      unawaited(_rebuildSliced(.sort));
      return;
    }
    // Synchronous like filter and group changes: the structure is sorted
    // when setSortOrder / setCurrent return.
    final superseded = _slicedVersion != null;
    _rebuildVersion++;
    if (superseded) _slicedVersion = null;
    _invalidateFilteredCache();
    if (_resortSections(flip: canFlip)) {
      _sortedBy = chain.isEmpty ? null : chain;
    } else {
      final sorted = _sortedItems;
      final filter = _filter;
      if (!isTree &&
          !(_group?.hasActiveGroups ?? false) &&
          !_root.hasChildren &&
          _root is! _GroupedRoot<T> &&
          sorted != null &&
          (filter == null || filter.isEmpty)) {
        _root.replaceItemsUnique(List<T>.of(sorted), takeOwnership: true);
        _cachedFilteredItems = sorted;
      } else {
        _rebuildRoot();
      }
    }
    _notify(_takeRebuilt(.sort));
    if (superseded && !isRebuilding) _releaseWaiters();
  }

  // Re-sorts the items of each existing section in place (a sort never
  // changes which section an item is in), without grouping again. False
  // for item trees and ungrouped collections, which rebuild.
  bool _resortSections({bool flip = false}) {
    final group = _group;
    if (isTree || group == null || group.isEmpty || !_canPatch) return false;
    final sort = _sort;
    for (final node in _root.descendants()) {
      if (node.length < 2) continue;
      if (flip && sort != null) {
        final sectionItems = List<T>.generate(
          node.length,
          node.at,
          growable: false,
        );
        node.reorderUnique(sort.reverseOrder(sectionItems));
      } else {
        // Source-rank order first, so equal sort keys keep rank order.
        final ranks = [
          for (var i = 0; i < node.length; i++) _sequence[keyOf(node.at(i))]!,
        ];
        final order = List<int>.generate(node.length, (i) => i)
          ..sort((a, b) => ranks[a] - ranks[b]);
        final byRank = [for (final i in order) node.at(i)];
        node.reorderUnique(sort == null ? byRank : sort.sort(byRank));
      }
    }
    // Sections that tie under their group sort follow their new first items.
    _settleRuns(_root.descendants());
    return true;
  }

  void _onGroupChanged() {
    if (_isDisposed) return;
    _grouped(settled: _batchDepth == 0);
    if (_builtAsTree != isTree) _invalidateFilteredCache();
    if (_slices) {
      unawaited(_rebuildSliced(.group));
      return;
    }
    final superseded = _slicedVersion != null;
    if (superseded) {
      _rebuildVersion++;
      _slicedVersion = null;
    }
    _rebuildRoot();
    _notify(_takeRebuilt(.group));
    if (superseded && !isRebuilding) _releaseWaiters();
  }

  // ===========================================================================
  // Declared sections
  // ===========================================================================

  // Sections declared by the caller (group values per level, outermost
  // first), in declaration order.
  final List<List<Object?>> _declared = [];

  bool get _hasDeclared => _declared.isNotEmpty;

  /// Declares the section for the group [values] (one per grouping level,
  /// outermost first): it exists, and stays, while it holds no items.
  ///
  /// A section holding items takes its place among its siblings as usual
  /// (by the level's group sort, or by first appearance). A section that
  /// holds no items takes its place by its declared value under the
  /// level's group sort (a board whose columns sort by a user order keeps
  /// an empty column in its place); without a group sort it follows its
  /// siblings, in declaration order. Values
  /// beyond the grouping levels are ignored, as are the values after a
  /// `null` one; declarations have no effect in an item tree or while the
  /// collection is ungrouped. Returns whether [values] were newly declared.
  ///
  /// ```dart
  /// // A board keeps its columns while they are empty.
  /// controller
  ///   ..declareSection([Status.todo])
  ///   ..declareSection([Status.doing])
  ///   ..declareSection([Status.done]);
  /// ```
  bool declareSection(List<Object?> values) {
    _requireOpen();
    if (values.isEmpty || values.first == null) {
      throw ArgumentError.value(values, 'values', 'must name a section');
    }
    for (final declared in _declared) {
      if (_sameValues(declared, values)) return false;
    }
    _declared.add(List<Object?>.unmodifiable(values));
    if (!_sectionExists(values)) _restructure();
    return true;
  }

  /// Removes the declared section for [values] and returns whether it was
  /// declared.
  ///
  /// Sections that still hold items remain in the structure until emptied.
  bool undeclareSection(List<Object?> values) {
    _requireOpen();
    final index = _declared.indexWhere((e) => _sameValues(e, values));
    if (index < 0) return false;
    _declared.removeAt(index);
    // A section holding items stays where it is.
    final node = _sectionAt(values);
    if (node == null || !_holdsItems(node)) _restructure();
    return true;
  }

  /// Removes every declaration; sections that hold no items go.
  void clearDeclaredSections() {
    _requireOpen();
    if (_declared.isEmpty) return;
    _declared.clear();
    _restructure();
  }

  /// The declared sections' group values, in declaration order.
  List<List<Object?>> get declaredSections =>
      List<List<Object?>>.unmodifiable(_declared);

  static bool _sameValues(List<Object?>? a, List<Object?>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // Whether the section for [values] (cut to the grouping levels) exists.
  bool _sectionExists(List<Object?> values) => _sectionAt(values) != null;

  // The section for [values] (cut to the grouping levels), or null when it
  // does not exist; the root in an item tree or while ungrouped.
  Node<T>? _sectionAt(List<Object?> values) {
    final group = _group;
    if (isTree || group == null || group.isEmpty) return _root;
    final options = group.options.toList();
    final levels = math.min(values.length, options.length);
    var node = _root;
    for (var i = 0; i < levels; i++) {
      final key = options[i].groupKeyForValue(values[i]);
      if (key == null) break;
      final child = node.child(_childId(node, options[i], key));
      if (child == null) return null;
      node = child;
    }
    return node;
  }

  // Rebuilds the structure after a declaration change (in slices from
  // [sliceThreshold]).
  void _restructure() {
    final group = _group;
    if (isTree || group == null || group.isEmpty) return;
    _dataVersion++;
    if (_slices) {
      unawaited(_rebuildSliced(.group));
      return;
    }
    final superseded = _slicedVersion != null;
    _rebuildVersion++;
    if (superseded) _slicedVersion = null;
    _rebuildRoot();
    _notify(_takeRebuilt(.group));
    if (superseded && !isRebuilding) _releaseWaiters();
  }

  // Whether [node] or a section below it holds items.
  static bool _holdsItems(Node<Object?> node) =>
      node.isNotEmpty || node.children.any(_holdsItems);

  // ===========================================================================
  // Public API - CRUD Operations
  // ===========================================================================

  /// Adds an item to the collection.
  bool add(T item) {
    final key = _prepareSingle(item);
    if (_itemIndex.containsKey(key)) return false;
    final laid = _layOne(key, item);
    if (laid == null) return false;
    _append(key, laid.item);
    return true;
  }

  void _append(String key, T item) {
    if (!_patchInsert(key, item)) _commitItems([..._items, item], .added);
  }

  /// Adds multiple items to the collection.
  int addAll(Iterable<T> items) {
    final fresh = _layNew(items);
    if (fresh.isEmpty) return 0;
    if (!_patchAppend(fresh)) {
      _commitItems(_items.isEmpty ? fresh : [..._items, ...fresh], .added);
    }
    return fresh.length;
  }

  // Those of [items] that are not stored yet, as they are to be stored.
  List<T> _layNew(Iterable<T> items) {
    final prepared = _prepare(items, replaceDuplicates: false);
    if (_items.isNotEmpty) {
      prepared.removeWhere((key, _) => _itemIndex.containsKey(key));
    }
    return _lay(prepared).values.toList();
  }

  int? _positionOf(String key) {
    final found = _itemIndex[key];
    final T item;
    if (found != null) {
      item = found;
    } else if (_storesNullAt(key)) {
      item = null as T;
    } else {
      return null;
    }
    if (_positionsReady) return _positions[key];
    // Source order is rank order: binary search by rank.
    if (_sequence.containsKey(key)) {
      final index = _sourceIndexOf(item);
      if (index < _items.length && identical(_items[index], item)) {
        return index;
      }
    }
    for (var index = 0; index < _items.length; index++) {
      if (identical(_items[index], item)) return index;
    }
    return null;
  }

  /// Removes an item by key.
  T? remove(String key) {
    _requireOpen();
    overlay?.removed([key]);
    return _remove(key);
  }

  T? _remove(String key) {
    final index = _positionOf(key);
    if (index == null) return null;
    final item = _items[index];
    if (_patchRemove(key, item, index)) return item;
    final next = [..._items]..removeAt(index);
    _commitItems(next, .removed);
    return item;
  }

  /// Replaces the item with [key] by `updater(item)`; does nothing when
  /// [key] is absent.
  ///
  /// Throws an [ArgumentError] when the new item has another key, and, in an
  /// item tree, when its new parent is the item itself or one of its
  /// descendants (a parent cycle); the collection is unchanged then.
  void update(String key, T Function(T item) updater) {
    _requireOpen();
    final index = _positionOf(key);
    if (index == null) return;
    final revision = _dataVersion;
    final newItem = updater(_items[index]);
    final newKey = keyOf(newItem);
    _requireOpen();
    if (revision != _dataVersion) {
      throw StateError('Collection changed during updater');
    }
    if (newKey != key) {
      throw ArgumentError('update must preserve identity: $key -> $newKey');
    }
    if (_layOne(key, newItem) case (:final item)) _replace(key, item, index);
  }

  void _replace(String key, T item, int index) {
    if (_patchReplace(key, _items[index], item, index)) return;
    _commitItems([..._items]..[index] = item, .updated);
  }

  /// Clears all items from the collection.
  void clear() {
    _requireOpen();
    _resetPaging();
    _loadedParents.clear();
    // Nothing is stored, whatever would be laid over no items.
    _lay({}, replaces: true);
    if (_items.isNotEmpty) _commitItems([], .removed);
  }

  /// Adds or updates an item in the collection.
  ///
  /// If an item with the same key exists, it is replaced. Otherwise, the item
  /// is added to the collection.
  ///
  /// Returns `true` if the item was added (new), `false` if updated (replaced).
  bool upsert(T item) {
    final key = _prepareSingle(item);
    final laid = _layOne(key, item);
    return laid != null && _upsert(key, laid.item);
  }

  bool _upsert(String key, T item) {
    final index = _positionOf(key);
    if (index != null) {
      _replace(key, item, index);
      return false;
    }
    _append(key, item);
    return true;
  }

  /// Adds or updates multiple items in the collection.
  ///
  /// For each item, if an item with the same key exists, it is replaced.
  /// Otherwise, the item is added.
  ///
  /// Returns the count of newly added items (not updates).
  int upsertAll(Iterable<T> items) {
    final prepared = _lay(_prepare(items));
    if (prepared.isEmpty) return 0;
    final fresh = <T>[];
    final updates = <(T, T)>[];
    for (final MapEntry(:key, value: item) in prepared.entries) {
      final previous = _itemIndex[key];
      if (previous != null) {
        if (!identical(previous, item)) updates.add((previous, item));
      } else if (_storesNullAt(key)) {
        if (item != null) updates.add((null as T, item));
      } else {
        fresh.add(item);
      }
    }
    if (_patchUpdateMany(updates) case final updated?) {
      // One notification: the append reports it, or the updates alone.
      if (fresh.isEmpty) {
        if (updates.isNotEmpty) _commitPatch(updated);
      } else {
        final versionBefore = _dataVersion;
        try {
          if (!_patchAppend(fresh, alone: updated.isEmpty)) {
            _commitItems([..._items, ...fresh], .added);
          }
        } catch (_) {
          if (updates.isNotEmpty && _dataVersion == versionBefore) {
            _commitPatch(updated);
          }
          rethrow;
        }
      }
      return fresh.length;
    }
    // In source order (the index's own order is when keys came).
    final merged = {for (final item in _items) keyOf(item): item}
      ..addAll(prepared);
    _commitItems(merged.values.toList(), fresh.isEmpty ? .updated : .added);
    return fresh.length;
  }

  /// Removes multiple items by their keys.
  ///
  /// Returns the list of removed items.
  List<T> removeAll(Iterable<String> keys) {
    _requireOpen();
    final removedKeys = keys.toSet();
    _requireOpen();
    overlay?.removed(removedKeys);
    if (removedKeys.isEmpty || _items.isEmpty) return <T>[];
    final presentKeys = <String>[];
    for (final key in removedKeys) {
      if (_itemIndex.containsKey(key)) presentKeys.add(key);
    }
    if (presentKeys.isEmpty) return <T>[];
    if (presentKeys.length > 1) {
      presentKeys.sort((a, b) => _sequence[a]!.compareTo(_sequence[b]!));
    }
    final removed = <T>[
      for (final key in presentKeys)
        if (_itemIndex[key] case final item?) item else null as T,
    ];
    if (_patchRemoveMany(removed)) return removed;
    final next = <T>[
      for (final item in _items)
        if (!removedKeys.contains(keyOf(item))) item,
    ];
    _commitItems(next, .removed);
    return removed;
  }

  /// Removes all items matching the predicate.
  ///
  /// Returns the count of removed items.
  int removeWhere(bool Function(T item) test) {
    _requireOpen();
    final revision = _dataVersion;
    final next = <T>[];
    final removed = <T>[];
    for (var i = 0; i < _items.length; i++) {
      final item = _items[i];
      (test(item) ? removed : next).add(item);
      _requireOpen();
      if (revision != _dataVersion) {
        throw StateError('Collection changed during predicate');
      }
    }
    if (removed.isEmpty) return 0;
    overlay?.removed([for (final item in removed) keyOf(item)]);
    if (!_patchRemoveMany(removed)) _commitItems(next, .removed);
    return removed.length;
  }

  /// Returns the items that exist for [keys] in iteration order.
  ///
  /// Keys that do not exist in this collection are omitted from the result.
  List<T> getAll(Iterable<String> keys) {
    final result = <T>[];
    for (final key in keys) {
      final item = _itemIndex[key];
      if (item != null) {
        result.add(item);
      } else if (_storesNullAt(key)) {
        result.add(null as T);
      }
    }
    return result;
  }

  // ===========================================================================
  // Public API - Queued Updates
  // ===========================================================================

  /// The revision of an item, newer comparing greater (a sequence number,
  /// a timestamp), for [queueUpdate]; `null` to let the last queued update
  /// win.
  ///
  /// A queued update older than the one already queued for its key is
  /// dropped, and so is one older than the stored item when [flushUpdates]
  /// applies it: an update that arrives late never overwrites a newer one,
  /// even one stored meanwhile by [update], a page load or [replaceAll].
  Comparable<Object?> Function(T item)? revisionOf;

  // The latest queued update of each key, until [flushUpdates]; null
  // until the first [queueUpdate].
  Map<String, T>? _queued;

  // The emptied map of the last flush, reused by the next queued update.
  Map<String, T>? _spareQueue;

  List<void Function()>? _flushRequestListeners;

  /// The number of items with a queued update ([queueUpdate]).
  int get queuedUpdateCount => _queued?.length ?? 0;

  /// Queues [item] to replace the stored item with its key at the next
  /// [flushUpdates], merged with the other updates queued for that key.
  ///
  /// For updates that come faster than they can be shown (live prices,
  /// sensor feeds): ten updates of one item before the flush apply as
  /// one, and the flush applies every queued item as one change ([batch]).
  /// Until then the collection is unchanged: use [update] to read the new
  /// item right after the call.
  ///
  /// The last update queued for a key wins, unless [revisionOf] says it is
  /// older than the one queued before it. At the flush, an update whose key
  /// is not stored then is skipped.
  ///
  /// When the queue was empty, [addFlushRequestListener] listeners are called
  /// so the owner can schedule a flush (for example immediately before its
  /// next frame builds). Nothing else runs per queued update.
  void queueUpdate(T item) {
    _requireOpen();
    final key = keyOf(item);
    _requireOpen();
    final queued = _queued ??= _spareQueue ?? <String, T>{};
    _spareQueue = null;
    final requests = queued.isEmpty;
    _merge(queued, key, item);
    if (requests) _requestFlush();
  }

  /// Queues each of [items] as [queueUpdate] does, asking for one flush.
  ///
  /// When [items] (or [keyOf]) throws midway, the error propagates and the
  /// updates queued before it stay queued, with their flush asked for.
  void queueUpdates(Iterable<T> items) {
    _requireOpen();
    final queued = _queued ??= _spareQueue ?? <String, T>{};
    _spareQueue = null;
    final requests = queued.isEmpty;
    try {
      for (final item in items) {
        final key = keyOf(item);
        _requireOpen();
        _merge(queued, key, item);
      }
    } finally {
      // Also when [items] or [keyOf] throws midway: the updates queued
      // before it would otherwise wait for a flush nobody asked for, and
      // every later one with them (a queue that is not empty asks no
      // more).
      if (requests && queued.isNotEmpty && !_isDisposed) _requestFlush();
    }
  }

  // Keeps [item] as the queued update of [key] unless the one queued
  // already is newer.
  void _merge(Map<String, T> queued, String key, T item) {
    if (revisionOf case final revision?
        when queued.containsKey(key) &&
            revision(item).compareTo(revision(queued[key] as T)) < 0) {
      return;
    }
    queued[key] = item;
  }

  /// Applies all queued updates from [queueUpdate] as a single batch, empties
  /// the queue, and returns the number of items replaced.
  ///
  /// Each queued item replaces the stored item with its key, as [update]
  /// does, inside one [batch]: listeners are called once, and a view
  /// rebuilds only the rows of the replaced items. Skipped: keys not
  /// stored, the stored item itself, and (with [revisionOf]) updates older
  /// than the stored item. With nothing to apply, nothing is notified.
  ///
  /// Updates queued while it applies (by a listener) wait for the next
  /// flush, and ask for it. When an update throws (a parent cycle in a
  /// tree, see [update]), the error propagates, the updates before it
  /// stay applied and the rest are dropped.
  ///
  /// While a sliced rebuild is in progress ([isRebuilding]), nothing is
  /// applied: the queue waits for the rebuild, and its flush is requested
  /// again ([addFlushRequestListener]) when the rebuild ends. Calling [settle]
  /// first lets the updates apply immediately.
  int flushUpdates() {
    _requireOpen();
    final queued = _queued;
    if (queued == null || queued.isEmpty) return 0;
    if (isRebuilding) {
      // A data change restarts the rebuild: a feed faster than the rebuild
      // would restart it forever, and the new query would never show.
      _flushWaits = true;
      return 0;
    }
    _queued = null;
    var applied = 0;
    try {
      final revision = revisionOf;
      // Item patches while the structure takes them; the updates a patch
      // cannot place (remote queries, a section order only a rebuild
      // finds) go in one rebuild together, not one each.
      Map<String, T>? replaced;
      batch(() {
        for (final MapEntry(:key, value: queuedItem) in queued.entries) {
          final found = _itemIndex[key];
          final T stored;
          if (found != null) {
            stored = found;
          } else if (_storesNullAt(key)) {
            stored = null as T;
          } else {
            continue;
          }
          if (identical(stored, queuedItem)) continue;
          if (revision != null &&
              revision(queuedItem).compareTo(revision(stored)) < 0) {
            continue;
          }
          if (isTree) {
            update(key, (_) => queuedItem);
            applied++;
            continue;
          }
          final laid = _layOne(key, queuedItem);
          if (laid == null) continue;
          final item = laid.item;
          applied++;
          if (replaced == null) {
            final index = _positionOf(key);
            if (index != null &&
                (_canPatch || _canPatchMultiValue) &&
                _patchReplace(key, stored, item, index)) {
              continue;
            }
          }
          (replaced ??= <String, T>{})[key] = item;
        }
        if (replaced case final replaced? when replaced.isNotEmpty) {
          _commitItems([
            for (final item in _items) _replaced(replaced, item),
          ], .updated);
        }
      });
    } finally {
      queued.clear();
      if (!_isDisposed) _spareQueue = queued;
    }
    return applied;
  }

  /// Registers [listener] to be called when an update is queued
  /// ([queueUpdate]) while none is: once per [flushUpdates], so the owner
  /// can schedule the flush.
  ///
  /// The collection does not know about frames: a Flutter owner schedules
  /// the flush immediately before its next frame builds, so the updates show
  /// in that frame and the ones that arrive before it merge. Like
  /// [addChangeListener], the same listener can be added more than once
  /// and is then called once per registration.
  ///
  /// See also:
  ///
  ///  * [removeFlushRequestListener], which stops calling [listener].
  void addFlushRequestListener(void Function() listener) {
    if (_isDisposed) throw StateError('Owner has been disposed');
    (_flushRequestListeners ??= []).add(listener);
  }

  /// Removes a [listener] added with [addFlushRequestListener].
  ///
  /// If it was added more than once, only one registration is removed.
  /// Returns silently when it was not registered, and may be called after
  /// [dispose].
  void removeFlushRequestListener(void Function() listener) {
    _flushRequestListeners?.remove(listener);
  }

  void _requestFlush() {
    final listeners = _flushRequestListeners;
    if (listeners == null || listeners.isEmpty) return;
    // A snapshot: a listener may add, remove listeners, or dispose.
    for (final listener in List.of(listeners)) {
      if (_isDisposed ||
          _flushRequestListeners == null ||
          !_flushRequestListeners!.contains(listener)) {
        continue;
      }
      listener();
    }
  }

  // ===========================================================================
  // Public API - Data Loading
  // ===========================================================================

  /// Loads data from the data loader.
  ///
  /// Automatically determines whether this is an initial load or a "load more":
  /// - **Initial load**: Clears existing items and fetches from the beginning
  /// - **Load more**: Appends to existing items using the current
  ///   pagination token
  ///
  /// Does nothing if:
  /// - No data loader is configured
  /// - Already loading
  /// - No more data available (pagination exhausted)
  ///
  /// Basic usage:
  ///
  /// ```dart
  /// // First call - initial load
  /// await controller.load();
  ///
  /// // Subsequent calls - loads more
  /// await controller.load();
  /// await controller.load();
  ///
  /// // Force fresh reload
  /// await controller.refresh();
  /// ```
  ///
  /// With [skipEmptyPages], a page that leaves the collection empty while
  /// [edge] has more after it is followed by the next one, until a page
  /// brings items, the edge ends or fails, or another load (a refresh)
  /// takes over; the returned future completes after the last of them. A
  /// view whose rows ask for the next page when the last one shows has no
  /// row to ask while nothing came, so it asks once for all of them. Each
  /// next page is asked for in a new event-loop turn, so a loader that
  /// answers empty pages from memory never holds up input or frames, and
  /// a [skipEmptyPages] load asked for while such a chain runs (by a
  /// listener that hears a page land) joins it instead of starting another.
  /// [edge] defaults to [PaginationEdge.trailing] and [skipEmptyPages]
  /// defaults to `false`.
  Future<void> load({
    PaginationEdge edge = PaginationEdge.trailing,
    Map<String, dynamic>? extra,
    bool skipEmptyPages = false,
  }) async {
    _requireOpen();
    if (_dataLoader == null) return;
    final adapter = _adapter(edge.id, edge);
    if (!skipEmptyPages) {
      await adapter.load(replace: _edgesStale, extra: extra);
      return;
    }
    if (_emptyPageChains[edge.id] case final running?) return running;
    final chain = _loadPastEmptyPages(edge, adapter, extra);
    _emptyPageChains[edge.id] = chain;
    try {
      await chain;
    } finally {
      // Awaited above: removing it drops nothing.
      if (identical(_emptyPageChains[edge.id], chain)) {
        unawaited(_emptyPageChains.remove(edge.id));
      }
    }
  }

  // The [load]s with `skipEmptyPages` running, by edge id.
  final Map<String, Future<void>> _emptyPageChains = {};

  // Loads pages of [edge] while they leave the collection empty and the
  // edge has more ([load]'s `skipEmptyPages`).
  Future<void> _loadPastEmptyPages(
    PaginationEdge edge,
    CollectionPaginationAdapter<T> adapter,
    Map<String, dynamic>? extra,
  ) async {
    await adapter.load(replace: _edgesStale, extra: extra);
    // The edge as this chain's last page left it: any other change (a
    // refresh, a reset, another load) takes over.
    var landed = _pagination.getState(edge.id);
    bool goesOn() =>
        !_isDisposed &&
        _items.isEmpty &&
        identical(_pagination.getState(edge.id), landed) &&
        _pagination.canLoad(edge.id) &&
        !_pagination.hasError(edge.id);
    while (goesOn()) {
      // A new event-loop turn: an empty page answered from memory would
      // otherwise be followed by the next in the same microtask chain.
      await Future<void>(() {});
      if (!goesOn()) return;
      await adapter.load(replace: _edgesStale, extra: extra);
      landed = _pagination.getState(edge.id);
    }
  }

  // Whether the top-level rows are stale: an edge was reset (by a refresh
  // or [restoreState]) and no first page has replaced them since. Every
  // edge's next first page then replaces them, the first to land wins and
  // the others extend it.
  bool get _edgesStale => _staleIds.any((id) => !_nodeAdapterIds.contains(id));

  // Resets the paging of every edge: once one edge's rows are stale, the
  // rows the others loaded go with them.
  void _resetEdges() {
    for (final MapEntry(key: adapterKey, value: adapter)
        in _pageAdapters.entries) {
      if (_isNodeAdapterKey(adapterKey)) continue;
      final stateId = adapter.id;
      adapter.reset();
      _pagination.reset(stateId);
      _staleIds.add(stateId);
    }
  }

  /// Refreshes the collection by reloading from the beginning.
  ///
  /// The first page replaces every item, so the pagination state of every
  /// edge, group and node is reset (child hints are kept) and requests in
  /// flight are retired: [loadChildren] then starts again from the first
  /// page, and a late page never lands.
  ///
  /// If the refresh fails, the items stay as they were and the next [load]
  /// of [edge] (defaults to [PaginationEdge.trailing]) or [loadChildren] of an
  /// item tree node replaces them with its first page instead of appending.
  Future<void> refresh({
    PaginationEdge edge = PaginationEdge.trailing,
    Map<String, dynamic>? extra,
  }) async {
    _requireOpen();
    if (_dataLoader == null) return;
    final waiting = [
      for (final adapter in _pageAdapters.values) ?adapter.handOver(),
    ];
    // One change for the paging's listeners: every edge reset with the
    // first page loading (a listener that loads when nothing does never
    // sees the edge idle in between).
    final load = _pagination.batch(() {
      _pagination.resetAll(keepHints: true);
      _staleIds
        ..add(edge.id)
        ..addAll(_staleAfterReset(_nodeAdapterIds));
      return _adapter(edge.id, edge).load(replace: true, extra: extra);
    });
    await _settleWith(load, waiting);
  }

  // [load], completing the futures of the loads it superseded ([waiting],
  // from [CollectionPaginationAdapter.handOver]) once it settles: a
  // refresh while another load is in flight starts over, and whoever
  // awaits the earlier load waits for the rows that replace its page. The
  // failure, if any, is reported by [load] alone.
  Future<void> _settleWith(Future<void> load, List<Completer<void>> waiting) {
    if (waiting.isEmpty) return load;
    void settle() {
      for (final completer in waiting) {
        if (!completer.isCompleted) completer.complete();
      }
    }

    return load.then(
      (_) => settle(),
      onError: (Object error, StackTrace s) {
        settle();
        Error.throwWithStackTrace(error, s);
      },
    );
  }

  void _addItemsInternal(Iterable<T> items) {
    addAll(items);
  }

  // ===========================================================================
  // Public API - Lazy Loading Children
  // ===========================================================================

  static const _edgeKeyPrefix = 'edge:';
  static const _nodeKeyPrefix = 'node:';

  static String _edgeAdapterKey(String edgeId) => '$_edgeKeyPrefix$edgeId';
  static String _nodeAdapterKey(String nodeId) => '$_nodeKeyPrefix$nodeId';
  static bool _isNodeAdapterKey(String key) => key.startsWith(_nodeKeyPrefix);

  // PaginationState ID for a node's child paging: uses [nodeId] directly unless
  // an edge adapter with the same ID is registered in this controller.
  String _nodePaginationId(String nodeId) =>
      _pageAdapters.containsKey(_edgeAdapterKey(nodeId))
      ? _nodeAdapterKey(nodeId)
      : nodeId;

  CollectionPaginationAdapter<T> _adapter(
    String id,
    PaginationEdge edge, {
    String? nodeId,
  }) {
    final adapterKey = nodeId != null
        ? _nodeAdapterKey(nodeId)
        : _edgeAdapterKey(id);
    final stateId = nodeId != null ? _nodePaginationId(nodeId) : id;
    if (nodeId != null) _nodeAdapterIds.add(stateId);
    return _pageAdapters.putIfAbsent(
      adapterKey,
      () => CollectionPaginationAdapter<T>(
        id: stateId,
        state: _pagination,
        pageSize: _defaultPageSize,
        loader: _loadWithCurrent,
        startLoad: _startLoad,
        requestBuilder: (token) => _buildRequest(
          edge: edge,
          token: token,
          extra: nodeId == null ? null : {'nodeId': nodeId},
        ),
        apply: (response, mode, {required initial}) {
          _requireOpen();
          if (nodeId != null &&
              isTree &&
              nodeId != 'root' &&
              !_itemIndex.containsKey(nodeId)) {
            // The node left the collection while its page was loading:
            // drop the page and its hints, and start its paging again.
            _pageAdapters[_nodeAdapterKey(nodeId)]?.reset();
            _pagination.reset(stateId);
            return;
          }
          // Hints first, so a tree's structure shows hinted branches.
          if (response.childHints case final hints?) {
            _pagination.setHints(hints);
          }
          if (nodeId != null) {
            final replace =
                response.application == PageApplication.replace ||
                mode == PageApplication.replace;
            final dropped = replace ? _keysBelow(nodeId) : const <String>{};
            if (replace) {
              _staleIds.remove(stateId);
              _replacing(dropped);
            }
            _applyChildPage(nodeId, response.items, dropped: dropped);
            return;
          }
          var application = response.application ?? mode;
          if (response.application == null &&
              mode == PageApplication.replace &&
              !_edgesStale) {
            // Another edge's first page already replaced the stale rows:
            // extend it instead of dropping it.
            application =
                id == PaginationEdge.leading.id || id == PaginationEdge.top.id
                ? PageApplication.prepend
                : PageApplication.append;
          }
          switch (application) {
            case PageApplication.replace:
              _replacing(_nodeAdapterIds);
              _staleIds.clear();
              replaceAll(response.items);
            case PageApplication.prepend:
              final prepared = _prepare(
                response.items,
                replaceDuplicates: false,
              );
              if (!prepared.keys.any(_itemIndex.containsKey)) {
                prependAll(prepared.values);
                return;
              }
              final additions = _lay(prepared);
              _commitItems([
                ...additions.values,
                ..._items.where((item) => !additions.containsKey(keyOf(item))),
              ], .added);
            case PageApplication.append:
              _addItemsInternal(response.items);
          }
        },
      ),
    );
  }

  /// Returns whether the node with [nodeId] may have unloaded children.
  bool mayHaveChildren(String nodeId) {
    final node = _root.findNode(nodeId);
    if (node == null) return isTree && _pagination.hasHint(nodeId);

    if (node.children.isNotEmpty || node.isNotEmpty) return true;
    return _pagination.hasHint(nodeId);
  }

  /// Loads children for a specific node.
  ///
  /// Automatically handles both initial load and "load more":
  /// - **Initial load**: Fetches first page of children
  /// - **Load more**: Appends additional children using current token
  ///
  /// Does nothing if already loading or no more data available.
  ///
  /// The request's `extra` always includes `{'nodeId': nodeId}`, merged with
  /// any [extra] given here. [edge] defaults to [PaginationEdge.trailing].
  /// For a group, a loader reads the group's keys with [groupKeysOf].
  Future<void> loadChildren(
    String nodeId, {
    PaginationEdge edge = PaginationEdge.trailing,
    Map<String, dynamic>? extra,
  }) async {
    _requireOpen();
    final stateId = _nodePaginationId(nodeId);
    final canLoad =
        _pagination.getState(stateId)?.canLoad ??
        (_pagination.hasHint(nodeId) || _pagination.hasHint(stateId));
    if (_dataLoader == null || !canLoad) return;
    await _adapter(nodeId, edge, nodeId: nodeId).load(
      replace: _staleIds.contains(stateId),
      extra: extra == null ? null : {...extra, 'nodeId': nodeId},
    );
  }

  // The edges and nodes among [ids] whose next first page replaces what
  // they hold after their paging was reset: edges and item tree nodes. A
  // group section's rows partly come from the top-level pages (its own
  // pages continue after them), so its first page does not replace them.
  Iterable<String> _staleAfterReset(Iterable<String> ids) =>
      isTree ? ids : ids.where((id) => !_nodeAdapterIds.contains(id));

  // A replacing page drops the children of the nodes [ids]: none of them
  // is stale any more, and their paging starts again, since pages they
  // loaded meanwhile (after the refresh began) are gone. Only a first page
  // in flight is kept: it lands after the replacement.
  void _replacing(Iterable<String> ids) {
    for (final id in [...ids]) {
      final stateId = _nodeAdapterIds.contains(id) ? id : _nodePaginationId(id);
      _staleIds.remove(stateId);
      if (!_nodeAdapterIds.contains(stateId)) continue;
      if (_pagination.isLoading(stateId) &&
          _pagination.getToken(stateId).isEmpty) {
        continue;
      }
      final nodeKey = stateId.startsWith(_nodeKeyPrefix)
          ? stateId
          : _nodeAdapterKey(stateId);
      _pageAdapters[nodeKey]?.reset();
      _pagination.reset(stateId);
    }
  }

  /// Refreshes children for a node.
  ///
  /// The first page replaces the node's loaded descendants, so the
  /// pagination of nested nodes below it is reset too (child hints are
  /// kept) and their requests in flight are retired. [extra] works as in
  /// [loadChildren], and [edge] defaults to [PaginationEdge.trailing]. If the
  /// refresh fails, the next [loadChildren] of the node replaces its children
  /// instead of appending to them.
  Future<void> refreshChildren(
    String nodeId, {
    PaginationEdge edge = PaginationEdge.trailing,
    Map<String, dynamic>? extra,
  }) async {
    _requireOpen();
    final node = _root.findNode(nodeId);
    if (_dataLoader == null || node == null) return;
    final waiting = <Completer<void>>[];
    // One change for the paging's listeners, as in [refresh]: the node and
    // its descendants reset with the node's first page loading.
    final load = _pagination.batch(() {
      for (final nested in node.descendants()) {
        final nestedStateId = _nodePaginationId(nested.id);
        if (_pageAdapters[_nodeAdapterKey(nested.id)]?.handOver()
            case final completer?) {
          waiting.add(completer);
        }
        _pagination.reset(nestedStateId);
        if (_nodeAdapterIds.contains(nestedStateId)) {
          _staleIds.add(nestedStateId);
        }
      }
      final adapter = _adapter(nodeId, edge, nodeId: nodeId);
      if (adapter.handOver() case final completer?) waiting.add(completer);
      final stateId = _nodePaginationId(nodeId);
      _pagination.reset(stateId);
      _staleIds.add(stateId);
      return adapter.load(
        replace: true,
        extra: extra == null ? null : {...extra, 'nodeId': nodeId},
      );
    });
    await _settleWith(load, waiting);
  }

  // ===========================================================================
  // Public API - State Serialization
  // ===========================================================================

  /// Returns a [CollectionSnapshot] containing all serializable state.
  CollectionSnapshot captureState() {
    return CollectionSnapshot(
      filter: _filter?.captureState(),
      sort: _sort?.captureState(),
      group: _group?.captureState(),
      selection: _selection.captureState(),
      collapse: _expansion.capture(filtered: _filter?.isNotEmpty ?? false),
      pagination: _pagination.captureState(),
    );
  }

  /// Restores collection state from a [CollectionSnapshot].
  ///
  /// Components that are `null` in [snapshot] are left as they are (all of
  /// them for [CollectionSnapshot.empty]). Under the filter it was captured
  /// under, a snapshot shows the groups and branches open that were open then.
  ///
  /// Selected keys whose items are not in the collection are dropped, as
  /// removing an item drops its key; they are kept while the collection is
  /// empty or has a [dataLoader], since their items may not have loaded yet.
  ///
  /// A [PaginationSnapshot] holds offsets only: an edge or node restored
  /// without one (an exhausted or cursor-paged one, or one missing from
  /// the snapshot) starts again from its first page, which replaces the
  /// rows an edge or item tree node holds instead of appending to them.
  ///
  /// Throws what [FilterManager.restoreState] throws for a filter whose saved
  /// values cannot be read, once everything else is restored.
  void restoreState(CollectionSnapshot snapshot) {
    _requireOpen();
    (Object, StackTrace)? failure;
    // One change: a restored remote query reloads once, with all of it.
    batch(() {
      if (snapshot.filter != null) {
        try {
          _filter?.restoreState(snapshot.filter!);
        } on Object catch (error, stack) {
          failure = (error, stack);
        }
      }
      if (snapshot.sort != null) {
        _sort?.restoreState(snapshot.sort!);
      }
      if (snapshot.group != null) {
        _group?.restoreState(snapshot.group!);
      }
    });
    if (snapshot.selection case final selection?) {
      _selection.restoreState(_knownSelection(selection));
    }
    if (snapshot.collapse case final collapse?) {
      _expansion.restore(
        collapse,
        groups: _parentKeyOf == null || _treeInGroups,
        branches: _parentKeyOf != null,
        filtered: _filter?.isNotEmpty ?? false,
      );
      _grouped(settled: true);
    }
    if (snapshot.pagination case final pagination?) {
      final loaded = {
        for (final id in _pagination.ids)
          if (!_pagination.getToken(id).isEmpty) id,
      };
      _pagination.restoreState(pagination);
      // An edge or node reset to its first page replaces what it holds on
      // its next load, as after a failed refresh.
      final reset = loaded.where((id) => _pagination.getToken(id).isEmpty);
      _staleIds.addAll(_staleAfterReset(reset));
      if (_edgesStale) _resetEdges();
    }
    if (isRebuilding) {
      _slicedCauses.add(.restored);
    } else {
      _notify(_takeRebuilt(.restored));
    }
    if (failure case (final error, final stack)) {
      Error.throwWithStackTrace(error, stack);
    }
  }

  SelectionSnapshot _knownSelection(SelectionSnapshot snapshot) {
    if (_dataLoader != null || _items.isEmpty) return snapshot;
    if (snapshot.keys.every(_itemIndex.containsKey)) return snapshot;
    final known = snapshot.keys.where(_itemIndex.containsKey).toSet();
    return snapshot.inverted
        ? SelectionSnapshot.allExcept(known)
        : SelectionSnapshot.fromKeys(known);
  }

  // ===========================================================================
  // Single-item patches - Internal
  // ===========================================================================
  //
  // add / remove / update / upsert of one item change the structure in place
  // (O(log n) to find the position plus list shifting) instead of rebuilding
  // it (O(n log n)). Each patch produces exactly the structure a rebuild
  // would; when that cannot be guaranteed cheaply it returns false and the
  // caller rebuilds.

  // Whether single-item patches are supported in the current state.
  bool get _canPatch {
    // Ungrouped item trees use dedicated tree patch methods; grouped trees
    // store flat sorted sections in `_root` (projection renders per-section
    // trees) and can patch in place like ordinary grouped collections.
    if (isTree || isRebuilding) return false;
    if (_filter?.remoteFilters.isNotEmpty ?? false) return false;
    if (_sort?.remoteSorts.isNotEmpty ?? false) return false;
    final group = _group;
    if (group != null && group.options.any((o) => o.isMultiValue)) {
      return false;
    }
    // Declared sections without items sit among sorted ones by their
    // declared value: a rebuild places them.
    if (_hasDeclared &&
        group != null &&
        group.options.any((o) => o.sortOption != null)) {
      return false;
    }
    return true;
  }

  bool _passesLocalFilter(T item) {
    final filter = _filter;
    return filter == null || filter.isEmpty || filter.apply(item);
  }

  // Orders items within a section: local sort, then source order.
  int _sectionCompare(T a, T b) {
    final result = _sort?.compareLocal(a, b) ?? 0;
    if (result != 0) return result;
    return _sequence[keyOf(a)]!.compareTo(_sequence[keyOf(b)]!);
  }

  // Sorts [items] (stored items) in place in [_sectionCompare] order,
  // reading each sort value once per item instead of once per comparison.
  // Returns [items].
  List<T> _sortBySection(List<T> items) {
    if (items.length < 2) return items;
    final sorted = [for (final i in _sectionOrder(items)) items[i]];
    return items..setAll(0, sorted);
  }

  // The positions of [items] (stored items) in [_sectionCompare] order.
  List<int> _sectionOrder(List<T> items) {
    // Source order first: the sort keeps the order of equal items.
    final ranks = [for (final item in items) _sequence[keyOf(item)]!];
    final byRank = List<int>.generate(items.length, (i) => i)
      ..sort((a, b) => ranks[a].compareTo(ranks[b]));
    final sort = _sort;
    if (sort == null) return byRank;
    final positions = sort.sortedPositions([for (final i in byRank) items[i]]);
    return [for (final p in positions) byRank[p]];
  }

  /// Returns the section IDs (outermost first) that [item] maps to under the
  /// current grouping, or an empty list when ungrouped or in an item tree.
  ///
  /// Uses the first group value per level for multi-value options, regardless
  /// of whether [item] is currently stored in the collection.
  List<String> groupPathOf(T item) {
    if (isTree) return const [];
    final ids = <String>[];
    for (final (option, key) in _groupPath(item)) {
      ids.add(groupIdOf(ids.lastOrNull, option.id, key));
    }
    return ids;
  }

  // The section path of [item]: one group key per level until an option
  // gives none (the item then stays at that level).
  List<(GroupOption<T, dynamic>, String)> _groupPath(T item) {
    final group = _group;
    if (group == null || group.isEmpty) return const [];
    final path = <(GroupOption<T, dynamic>, String)>[];
    for (final option in group.options) {
      final key = option.groupKeyFor(item);
      if (key == null) break;
      path.add((option, key));
    }
    return path;
  }

  // The node for [path], or null when a level does not exist. With
  // [create], missing levels are created for [item]: an unsorted group at
  // the end of its siblings (a rebuild orders them by first appearance),
  // a sorted one at its place by the group sort ([_sortedSlot]).
  Node<T>? _sectionFor(
    List<(GroupOption<T, dynamic>, String)> path, {
    required bool create,
    T? item,
  }) {
    var node = _root;
    for (var level = 0; level < path.length; level++) {
      final (option, key) = path[level];
      final id = _childId(node, option, key);
      var child = node.child(id);
      if (child == null) {
        if (!create) return null;
        final slot = option.sortOption == null
            ? node.childCount
            : _sortedSlot(node, option, item as T);
        child = Node<T>(
          id: id,
          keyOf: keyOf,
          extra: option,
          expansion: _groupExpansion(_expansion, option),
        );
        if (slot == node.childCount) {
          node.addChild(child, notify: false);
        } else {
          node.insertChildAt(slot, child, notify: false);
        }
      }
      node = child;
    }
    return node;
  }

  // Where a new section of the sorted [option] whose first item is [item]
  // goes among [parent]'s children, as a rebuild puts it: by the group
  // sort of the sections' first items' values, sections that tie by their
  // first items in display order ([_sectionCompare]), before declared
  // sections that hold no items. [siblings] are [parent]'s children
  // without the one at [skip] (when it is one of them): the index is among
  // the others.
  int _sortedSlot(
    Node<T> parent,
    GroupOption<T, dynamic> option,
    T item, {
    List<Node<T>>? siblings,
    int skip = -1,
  }) {
    final nodes = siblings ?? parent.children.toList(growable: false);
    final count = skip < 0 ? nodes.length : nodes.length - 1;
    if (count == 0) return 0;
    final value = option.valueBuilder(item);
    // The others are in order, so binary search (O(log n) first items).
    var low = 0;
    var high = count;
    while (low < high) {
      final mid = (low + high) >> 1;
      final sibling = nodes[skip >= 0 && mid >= skip ? mid + 1 : mid];
      if (_goesBefore(sibling, option, value, item)) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  // Whether a rebuild puts [section] before a section of [option] whose
  // first item is [item] and group value [value]: when its
  // own first item's value sorts before, or ties and its first item comes
  // first. Declared sections without items go after.
  bool _goesBefore(
    Node<T> section,
    GroupOption<T, dynamic> option,
    Object? value,
    T item,
  ) {
    final first = _firstItemOf(section);
    if (first == null) return false;
    final result = option.sortOption!.compare(
      option.valueBuilder(first.$1),
      value,
    );
    return result < 0 || (result == 0 && _sectionCompare(first.$1, item) < 0);
  }

  // The first item in display order under [node] (a rebuild sorts groups
  // by it), or null when it holds none.
  (T,)? _firstItemOf(Node<T> node) {
    var first = node.isEmpty ? null : (node.at(0),);
    for (final child in node.children) {
      final candidate = _firstItemOf(child);
      if (candidate != null &&
          (first == null || _sectionCompare(candidate.$1, first.$1) < 0)) {
        first = candidate;
      }
    }
    return first;
  }

  // Moves [section], whose first item changed (no other section's did),
  // to where its new first item puts it among its siblings, as a rebuild
  // would (only among the sections its group sort ties it with: the
  // others are in order and its group value did not change); returns the
  // move, or null when it stays. Sections of unsorted levels stay (their
  // patches check the order beforehand).
  CollectionSectionMoved? _moveAmongTies(Node<T> section) {
    final parent = section.parent;
    final option = section.extra;
    if (parent == null ||
        parent.childCount < 2 ||
        option is! GroupOption<T, dynamic> ||
        option.sortOption == null) {
      return null;
    }
    final first = _firstItemOf(section);
    if (first == null) return null;
    final siblings = parent.children.toList(growable: false);
    final from = siblings.indexWhere((node) => identical(node, section));
    final value = option.valueBuilder(first.$1);
    // Usually it stays: check its neighbours before searching.
    if ((from == 0 ||
            _goesBefore(siblings[from - 1], option, value, first.$1)) &&
        (from == siblings.length - 1 ||
            !_goesBefore(siblings[from + 1], option, value, first.$1))) {
      return null;
    }
    final to = _sortedSlot(
      parent,
      option,
      first.$1,
      siblings: siblings,
      skip: from,
    );
    if (to == from) return null;
    parent.reorderChild(from, to, notify: false);
    return CollectionSectionMoved.inSection(section, from, to);
  }

  // [_moveAmongTies] for [node] and each of its ancestors (whose first
  // item changes with it); returns the moves, deepest first.
  List<CollectionChange> _settleUp(Node<T> node) => [
    for (Node<T>? level = node; level != null; level = level.parent)
      ?_moveAmongTies(level),
  ];

  // Re-sorts by their first items each run of tied sections on a sorted
  // level that holds one of [sections] or of their ancestors, after an
  // edit that changed several sections' first items at once.
  void _settleRuns(Iterable<Node<T>> sections) {
    final changed = LinkedHashMap<Node<T>, Set<Node<T>>>.identity();
    for (final section in sections) {
      for (var level = section; level.hasParent; level = level.parent!) {
        final option = level.extra;
        if (option is GroupOption<T, dynamic> && option.sortOption != null) {
          (changed[level.parent!] ??= Set<Node<T>>.identity()).add(level);
        }
      }
    }
    for (final MapEntry(key: parent, value: touched) in changed.entries) {
      if (parent.childCount < 2) continue;
      if (touched.length == 1) {
        // One section's first item changed: move it among its ties (by
        // binary search, instead of reading every sibling's first item).
        _moveAmongTies(touched.single);
        continue;
      }
      final option = touched.first.extra! as GroupOption<T, dynamic>;
      final sort = option.sortOption!;
      final siblings = parent.children.toList(growable: false);
      final firsts = [for (final sibling in siblings) _firstItemOf(sibling)];
      final values = [
        for (final first in firsts)
          if (first == null) null else (option.valueBuilder(first.$1),),
      ];
      var order = List<int>.generate(siblings.length, (i) => i);
      var reordered = false;
      var start = 0;
      if (!_inGroupOrder(values, sort)) {
        // A section's group value changed with its first item (values of
        // one key that the group sort tells apart, as 1 and '1'): sort
        // them all, as a rebuild does, sections without items last.
        order = _sortedSections(values, firsts, sort);
        reordered = true;
        start = siblings.length;
      }
      while (start < siblings.length) {
        var end = start + 1;
        if (values[start] case final value?) {
          while (end < siblings.length &&
              values[end] != null &&
              sort.compare(values[end]!.$1, value.$1) == 0) {
            end++;
          }
        }
        if (end - start > 1 &&
            siblings.getRange(start, end).any(touched.contains)) {
          final run = [
            for (final i in _sectionOrder([
              for (var i = start; i < end; i++) firsts[i]!.$1,
            ]))
              start + i,
          ];
          for (var i = 0; i < run.length; i++) {
            if (run[i] != start + i) reordered = true;
            order[start + i] = run[i];
          }
        }
        start = end;
      }
      if (reordered) {
        final position = Map<Node<T>, int>.identity();
        for (var i = 0; i < order.length; i++) {
          position[siblings[order[i]]] = i;
        }
        parent.sortChildren(
          compare: (a, b) => position[a]!.compareTo(position[b]!),
          notify: false,
        );
      }
    }
  }

  // Whether the group [values] of a level's sections (null for one that
  // holds no items) are in [sort]'s order.
  static bool _inGroupOrder(
    List<(Object?,)?> values,
    SortOption<Object?, dynamic> sort,
  ) {
    (Object?,)? previous;
    for (final value in values) {
      if (value == null) continue;
      if (previous != null && sort.compare(previous.$1, value.$1) > 0) {
        return false;
      }
      previous = value;
    }
    return true;
  }

  // The positions of a level's sections in the order a rebuild gives
  // them: by [sort] of their group [values], ties by their first items
  // ([firsts]) in display order, sections without items last.
  List<int> _sortedSections(
    List<(Object?,)?> values,
    List<(T,)?> firsts,
    SortOption<Object?, dynamic> sort,
  ) {
    final held = [
      for (var i = 0; i < values.length; i++)
        if (values[i] != null) i,
    ];
    final ranks = _sectionOrder([for (final i in held) firsts[i]!.$1]);
    final rank = List<int>.filled(values.length, 0);
    for (var i = 0; i < ranks.length; i++) {
      rank[held[ranks[i]]] = i;
    }
    held.sort((a, b) {
      final result = sort.compare(values[a]!.$1, values[b]!.$1);
      return result != 0 ? result : rank[a] - rank[b];
    });
    return [
      ...held,
      for (var i = 0; i < values.length; i++)
        if (values[i] == null) i,
    ];
  }

  // Insertion index of [item] among [node]'s items (after equal items).
  int _insertionIndex(Node<T> node, T item) =>
      _placeIn(node.at, node.length, item);

  // Where [item] goes among [length] items ordered by [_sectionCompare]
  // (read through [at]): after the items it ties with.
  int _placeIn(T Function(int index) at, int length, T item) {
    var low = 0;
    var high = length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (_sectionCompare(at(mid), item) <= 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  // The index [item] takes when it replaces the item at [from] among
  // [length] items ordered by [_sectionCompare] (read through [at]) and
  // moves to its sorted place: its place among the others, so an item
  // changed in place (the one at [from]) moves too.
  int _movedIndex(T Function(int index) at, int length, int from, T item) =>
      _placeIn((i) => at(i < from ? i : i + 1), length - 1, item);

  // Re-places each `(previous, item)` of [updates] among the [length]
  // items read through [at] (ordered by [_sectionCompare], each previous
  // stored there), one [move] at a time, so the cost is the items moved
  // past rather than the whole list. Returns false, changing nothing,
  // when a previous item is not where the order puts it or the moves
  // would shift more items than [length] in all (one merge is cheaper).
  bool _moveEach(
    T Function(int index) at,
    int length,
    List<(T, T)> updates,
    void Function(int from, int to, T item) move,
  ) {
    var shifts = 0;
    for (final (previous, item) in updates) {
      final from = _sortedIndexOf(at, length, previous);
      if (from < 0) return false;
      shifts += (_movedIndex(at, length, from, item) - from).abs();
      if (shifts > length) return false;
    }
    for (final (previous, item) in updates) {
      // The items moved so far sit at their sorted places among the stored
      // ones, so the order still finds each previous item.
      var from = _sortedIndexOf(at, length, previous);
      if (from < 0) {
        from = 0;
        while (!identical(at(from), previous)) {
          from++;
        }
      }
      move(from, _movedIndex(at, length, from, item), item);
    }
    return true;
  }

  // Smallest source rank among the items under [node].
  int _firstRank(Node<T> node) {
    var first = _nextSequence;
    if (_sort?.isEmpty ?? true) {
      // Without a sort (patches run only with local ones) items are in rank
      // order: each section's first item is its smallest.
      if (node.isNotEmpty) first = _sequence[keyOf(node.at(0))]!;
      for (final child in node.children) {
        final rank = _firstRank(child);
        if (rank < first) first = rank;
      }
      return first;
    }
    first = _ownFirstRank(node);
    for (final child in node.children) {
      final rank = _firstRank(child);
      if (rank < first) first = rank;
    }
    return first;
  }

  // The smallest source rank among each section's own items under a local
  // sort (the items are in sort order, so finding it reads them all), kept
  // while the section changes only through the patches that update it
  // ([_keepFirstRank]); null until [_firstRank] first needs one.
  Expando<_FirstRank>? _firstRanks;

  // Changes whenever the ranks of stored items change, which drops every
  // [_firstRanks] entry.
  int _rankEpoch = 0;

  // Smallest source rank among [node]'s own items (not its children's),
  // under a local sort: read once, then kept by the patches.
  int _ownFirstRank(Node<T> node) {
    final ranks = _firstRanks ??= Expando<_FirstRank>('first rank');
    final entry = ranks[node];
    if (entry != null &&
        entry.version == node.version &&
        entry.epoch == _rankEpoch) {
      return entry.rank;
    }
    final first = _sourceFirstRank(node) ?? _readFirstRank(node);
    if (entry == null) {
      ranks[node] = _FirstRank(node.version, _rankEpoch, first);
    } else {
      entry
        ..version = node.version
        ..epoch = _rankEpoch
        ..rank = first;
    }
    return first;
  }

  // The rank of [node]'s first own item in source order, found among the
  // first source items (ranks follow source order): for a section of k of
  // n items about n / k reads, not k. Null when it is not among as many
  // source items as [node] holds ([_readFirstRank] then costs no more).
  int? _sourceFirstRank(Node<T> node) {
    final limit = math.min(node.length, _items.length);
    for (var i = 0; i < limit; i++) {
      final key = keyOf(_items[i]);
      if (node.containsKey(key)) {
        debugCountScans(i + 1);
        return _sequence[key];
      }
    }
    debugCountScans(limit);
    return null;
  }

  // The smallest rank among [node]'s own items, read from all of them.
  int _readFirstRank(Node<T> node) {
    var first = _nextSequence;
    for (var i = 0; i < node.length; i++) {
      final rank = _sequence[keyOf(node.at(i))]!;
      if (rank < first) first = rank;
    }
    debugCountScans(node.length);
    return first;
  }

  // [node]'s [_firstRanks] entry while it is valid, read before a patch
  // changes the node's items, to hand to [_keepFirstRank] after it. Null
  // (one check) when no first rank was ever read.
  _FirstRank? _firstRankBefore(Node<T> node) {
    final entry = _firstRanks?[node];
    if (entry == null ||
        entry.version != node.version ||
        entry.epoch != _rankEpoch) {
      return null;
    }
    return entry;
  }

  // Keeps [entry] (from [_firstRankBefore]) valid after a patch that
  // changed only [node]'s items: [joined] is the smallest rank of the
  // items added, [left] the rank of the item removed. Without [entry] the
  // node reads its items again when next asked.
  void _keepFirstRank(
    Node<T> node,
    _FirstRank? entry, {
    int? joined,
    int? left,
  }) {
    if (entry == null) return;
    // The removed item was the first: the next one is unknown.
    if (left != null && left == entry.rank) return;
    if (joined != null && joined < entry.rank) entry.rank = joined;
    entry.version = node.version;
  }

  // Whether placing an item of [rank] in [path] keeps a rebuild's group
  // order: an existing unsorted level that appears only after [rank]
  // moves before the siblings that appear after it ([_attach]; added to
  // [leads], top level first), unless declared sections fix the order; a
  // missing unsorted level is only allowed for the newest item (it goes
  // last). Sorted levels find their place ([_sortedSlot],
  // [_moveAmongTies]). Levels below a missing one are new and alone.
  bool _pathKeepsOrder(
    List<(GroupOption<T, dynamic>, String)> path,
    int rank, {
    required bool newest,
    List<Node<T>>? leads,
  }) {
    var node = _root;
    for (var level = 0; level < path.length; level++) {
      final (option, key) = path[level];
      final child = node.child(_childId(node, option, key));
      if (child == null) {
        // A new section goes before the empty declared ones: rebuild.
        if (_hasDeclared) return false;
        return option.sortOption != null || newest;
      }
      // An existing group already holds older items than the newest one.
      if (!newest && option.sortOption == null && _firstRank(child) > rank) {
        if (_hasDeclared || leads == null) return false;
        leads.add(child);
      }
      node = child;
    }
    // A declared section without items moves among its siblings once it
    // holds one: rebuild.
    return !_hasDeclared || path.isEmpty || _holdsItems(node);
  }

  // The id of [parent]'s section for the group [key] of [option].
  static String _childId(
    Node<Object?> parent,
    GroupOption<Object?, dynamic> option,
    String key,
  ) => groupIdOf(parent.hasParent ? parent.id : null, option.id, key);

  // Appends [fresh] (new keys, in order) in place: each visible item is
  // merged into its section at its sorted position, with new unsorted
  // sections last. Returns false, changing nothing, when a rebuild is
  // needed or cheaper.
  //
  // Reports the insertions ([_insertions]) when the append is [alone] in
  // its notification (no other change made with it) and created no
  // section; a rebuild otherwise.
  bool _patchAppend(List<T> fresh, {bool alone = true}) {
    if (!_canPatch || _items.isEmpty || fresh.length * 4 > _items.length) {
      return false;
    }
    final paths = [for (final item in fresh) _groupPath(item)];
    final visible = [for (final item in fresh) _passesLocalFilter(item)];
    // New sections with a sorted level: one section for the whole batch
    // (each place is found against the sections that exist now).
    String? created;
    for (var i = 0; i < fresh.length; i++) {
      if (!visible[i]) continue;
      if (!_pathKeepsOrder(paths[i], 0, newest: true)) return false;
      if (_newSortedSection(paths[i]) case final id?) {
        if ((created ??= id) != id) return false;
      }
    }
    final freshKeys = [for (final item in fresh) keyOf(item)];
    final baseRank = _nextSequence;
    for (var i = 0; i < fresh.length; i++) {
      _sequence[freshKeys[i]] = baseRank + i;
    }
    final List<T>? nextSorted;
    final sortedPerItem = <T>[];
    try {
      final sorted = _sortedItems;
      if (sorted != null) {
        final added = _sortBySection([...fresh]);
        nextSorted = _mergeSorted(sorted, added);
      } else {
        nextSorted = null;
      }
      // Validate sort keys before mutating _items, _itemIndex, or _root.
      final hasLocalSort = !(_sort?.isEmpty ?? true);
      if (hasLocalSort) {
        sortedPerItem.addAll(_sortBySection([...fresh]));
        if (sortedPerItem.isNotEmpty && _items.isNotEmpty) {
          _sectionCompare(sortedPerItem.first, _items.first);
        }
      }
    } catch (_) {
      freshKeys.forEach(_sequence.remove);
      rethrow;
    }
    final start = _items.length;
    _nextSequence = baseRank + fresh.length;
    for (var i = 0; i < fresh.length; i++) {
      final key = freshKeys[i];
      _itemIndex[key] = fresh[i];
      if (_positionsReady) _positions[key] = start + i;
    }
    _items.addAll(fresh);
    if (nextSorted != null) _sortedItems = nextSorted;
    final bySection = LinkedHashMap<Node<T>, List<T>>.identity();
    var sectionsCreated = false;
    for (var i = 0; i < fresh.length; i++) {
      if (!visible[i]) continue;
      final existing = _sectionFor(paths[i], create: false);
      if (existing == null) sectionsCreated = true;
      final node =
          existing ?? _sectionFor(paths[i], create: true, item: fresh[i])!;
      (bySection[node] ??= <T>[]).add(fresh[i]);
    }
    for (final MapEntry(key: node, value: items) in bySection.entries) {
      final firstRank = _firstRankBefore(node);
      node.mergeUnique(_sortBySection(items), _sectionCompare);
      // Appended items rank after every stored one.
      _keepFirstRank(node, firstRank);
    }
    // With a local sort an added item may be a section's first.
    final changes = _insertions(
      bySection,
      settle: !(_sort?.isEmpty ?? true),
      report: alone && !sectionsCreated,
    );
    _commitPatch(changes);
    return true;
  }

  // Orders sections as their items are displayed: depth first, a
  // section's children before its own items.
  static int _compareDisplayOrder<T>(Node<T> a, Node<T> b) {
    final pathA = _childPath(a);
    final pathB = _childPath(b);
    for (var i = 0; i < pathA.length && i < pathB.length; i++) {
      if (pathA[i] != pathB[i]) return pathA[i] - pathB[i];
    }
    return pathB.length - pathA.length;
  }

  // The child indices from the root down to [node].
  static List<int> _childPath<T>(Node<T> node) {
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

  // Most items a patch reports one by one ([CollectionItemInserted]); a
  // patch that adds more reports a rebuild, which a reader handles in one
  // pass.
  static const _maxReportedInsertions = 16;

  // The changes to report for [bySection]'s items, merged into their
  // sections: one [CollectionItemInserted] per item, in order of its index
  // (each index counts the items inserted before it), then the moves of
  // the section whose first item it became ([_settleUp]). With [settle],
  // sections whose first item changed are moved among the sections they
  // tie with first. A rebuild when not [report], when more items than
  // [_maxReportedInsertions] were added, or when several sections' first
  // items changed and that moved a section.
  List<CollectionChange> _insertions(
    Map<Node<T>, List<T>> bySection, {
    required bool settle,
    required bool report,
  }) {
    const rebuilt = [_rebuiltAdded];
    var count = 0;
    for (final items in bySection.values) {
      count += items.length;
    }
    if (!report || count > _maxReportedInsertions) {
      if (settle) _settleRuns(bySection.keys);
      return rebuilt;
    }
    final changes = <CollectionChange>[];
    final firsts = <Node<T>>[];
    // In display order, so each index also counts the rows inserted before
    // it in other sections.
    final sections = bySection.length < 2
        ? bySection.keys
        : (bySection.keys.toList()..sort(_compareDisplayOrder));
    for (final node in sections) {
      final items = bySection[node]!;
      final indices = [for (final item in items) _sectionIndexOf(node, item)]
        ..sort();
      if (indices.first < 0) {
        if (settle) _settleRuns(bySection.keys);
        return rebuilt;
      }
      if (indices.first == 0) firsts.add(node);
      for (final index in indices) {
        changes.add(
          CollectionItemInserted.inSection(node, index, node.at(index)),
        );
      }
    }
    if (!settle || firsts.isEmpty) return changes;
    if (firsts.length == 1) return [...changes, ..._settleUp(firsts.single)];
    // Several sections got a new first item: report a rebuild when that
    // moved a section among its siblings.
    final parents = LinkedHashSet<Node<T>>.identity();
    for (final section in bySection.keys) {
      for (var level = section; level.hasParent; level = level.parent!) {
        parents.add(level.parent!);
      }
    }
    final before = [
      for (final parent in parents) parent.children.toList(growable: false),
    ];
    _settleRuns(bySection.keys);
    var index = 0;
    for (final parent in parents) {
      final was = before[index++];
      var at = 0;
      for (final child in parent.children) {
        if (!identical(child, was[at++])) return rebuilt;
      }
    }
    return changes;
  }

  // The id of the section [path] leads to; empty for the root.
  static String _pathId<T>(List<(GroupOption<T, dynamic>, String)> path) {
    String? id;
    for (final (option, key) in path) {
      id = groupIdOf(id, option.id, key);
    }
    return id ?? '';
  }

  // The id of the section [path] leads to when it creates sections and
  // one of them is sorted; null otherwise.
  String? _newSortedSection(List<(GroupOption<T, dynamic>, String)> path) {
    var node = _root;
    for (var level = 0; level < path.length; level++) {
      final (option, key) = path[level];
      final child = node.child(_childId(node, option, key));
      if (child == null) {
        for (var i = level; i < path.length; i++) {
          if (path[i].$1.sortOption != null) {
            return _pathId(path);
          }
        }
        return null;
      }
      node = child;
    }
    return null;
  }

  // [sorted] and [added] (both ordered by [_sectionCompare]) as one list;
  // an added item goes after the items it ties with.
  List<T> _mergeSorted(List<T> sorted, List<T> added) {
    debugCountShifts(sorted.length + added.length);
    if (added.length * 32 < sorted.length) {
      // A few items: find each place by binary search (O(k log n)
      // comparisons instead of O(n)), then copy the runs between them in
      // blocks.
      final places = List<int>.filled(added.length, 0);
      var low = 0;
      for (var j = 0; j < added.length; j++) {
        var high = sorted.length;
        while (low < high) {
          final mid = (low + high) >> 1;
          if (_sectionCompare(sorted[mid], added[j]) <= 0) {
            low = mid + 1;
          } else {
            high = mid;
          }
        }
        places[j] = low;
      }
      if (added.length == 1) {
        return List<T>.of(sorted)..insert(places[0], added[0]);
      }
      final merged = List<T>.filled(
        sorted.length + added.length,
        added[0],
        growable: true,
      );
      var from = 0;
      for (var j = 0; j < added.length; j++) {
        final place = places[j];
        merged
          ..setRange(from + j, place + j, sorted, from)
          ..[place + j] = added[j];
        from = place;
      }
      merged.setRange(from + added.length, merged.length, sorted, from);
      return merged;
    }
    final merged = <T>[];
    var i = 0;
    var j = 0;
    while (i < sorted.length && j < added.length) {
      merged.add(
        _sectionCompare(sorted[i], added[j]) <= 0 ? sorted[i++] : added[j++],
      );
    }
    while (i < sorted.length) {
      merged.add(sorted[i++]);
    }
    while (j < added.length) {
      merged.add(added[j++]);
    }
    return merged;
  }

  // Replaces each `(previous, item)` pair in place when every item keeps
  // its visibility and section (re-sorted within it); its source position
  // and rank stay. Does not notify. Returns the changes to report, or
  // null, changing nothing, when a rebuild is needed or cheaper: one
  // [CollectionItemUpdated] per visible item when every item keeps its
  // index in its section, otherwise [CollectionRebuilt].
  List<CollectionChange>? _patchUpdateMany(List<(T, T)> updates) {
    if (updates.isEmpty) return const [];
    if (isTree) return _patchTreeUpdateMany(updates);
    if (_canPatchMultiValue) return _patchMultiUpdateMany(updates);
    if (!_canPatch || updates.length * 4 > _items.length) return null;
    final bySection = LinkedHashMap<Node<T>, List<(int, T)>>.identity();
    final sourceIndices = <int>[];
    for (final (previous, item) in updates) {
      final visible = _passesLocalFilter(previous);
      if (visible != _passesLocalFilter(item)) return null;
      final source = _sourceIndexOf(previous);
      if (source >= _items.length || !identical(_items[source], previous)) {
        return null;
      }
      sourceIndices.add(source);
      if (!visible) continue;
      final path = _groupPath(previous);
      if (!_samePath(path, _groupPath(item))) return null;
      final node = _sectionFor(path, create: false);
      final index = node == null ? -1 : _sectionIndexOf(node, previous);
      if (node == null || index < 0) return null;
      (bySection[node] ??= <(int, T)>[]).add((index, item));
    }
    for (var i = 0; i < updates.length; i++) {
      final item = updates[i].$2;
      _items[sourceIndices[i]] = item;
      _itemIndex[keyOf(item)] = item;
    }
    if (_updatesFitInPlace(bySection)) {
      final changes = <CollectionChange>[];
      final firsts = <Node<T>>[];
      for (final MapEntry(key: node, value: entries) in bySection.entries) {
        for (final (index, item) in entries) {
          final previous = node.at(index);
          node.replaceAtUnique(index, item);
          changes.add(
            CollectionItemUpdated.inSection(node, index, previous, item),
          );
          if (index == 0) firsts.add(node);
        }
      }
      if (updates.length <= 8) {
        for (final (previous, item) in updates) {
          _replaceSorted(previous, item);
        }
      } else {
        _resortUpdated(updates);
      }
      // A section's first item may sort differently now.
      if (firsts.length == 1) return [...changes, ..._settleUp(firsts.single)];
      if (firsts.isEmpty) return changes;
      _settleRuns(firsts);
      return const [_rebuiltUpdated];
    }
    for (final MapEntry(key: node, value: entries) in bySection.entries) {
      // Items that move a short way (past the items they tie with, say)
      // move one by one, shifting only the items they pass.
      final moves = [
        for (final (index, item) in entries) (node.at(index), item),
      ];
      if (_moveEach(node.at, node.length, moves, node.moveUnique)) continue;
      node.removeIndicesUnique(
        [for (final (index, _) in entries) index]..sort(),
      );
      node.mergeUnique(
        _sortBySection([for (final (_, item) in entries) item]),
        _sectionCompare,
      );
    }
    // A section's first item may be another one now.
    _settleRuns(bySection.keys);
    _resortUpdated(updates);
    return const [_rebuiltUpdated];
  }

  // Whether every `(index, item)` of [bySection] still sorts at its index
  // with the other updates of its section applied.
  bool _updatesFitInPlace(Map<Node<T>, List<(int, T)>> bySection) {
    for (final MapEntry(key: node, value: entries) in bySection.entries) {
      final replaced = <int, T>{
        for (final (index, item) in entries) index: item,
      };
      T at(int i) => replaced.containsKey(i) ? replaced[i] as T : node.at(i);
      for (final (index, item) in entries) {
        if (!_fitsAt(at, node.length, index, item)) return false;
      }
    }
    return true;
  }

  // Keeps [_sortedItems] in step with many in-place [updates].
  void _resortUpdated(List<(T, T)> updates) {
    final sorted = _sortedItems;
    if (sorted == null) return;
    if (_moveEach(
      (i) => sorted[i],
      sorted.length,
      updates,
      (from, to, item) => moveWithin(sorted, from, to, item),
    )) {
      return;
    }
    final indices = [
      for (final (previous, _) in updates)
        _sortedIndexOf((i) => sorted[i], sorted.length, previous),
    ];
    if (indices.any((i) => i < 0)) {
      _sortedItems = null;
      return;
    }
    compactRemove(sorted, indices..sort());
    _sortedItems = _mergeSorted(
      sorted,
      _sortBySection([for (final (_, item) in updates) item]),
    );
  }

  // Removes [removed] (present items, in source order) in place. Returns
  // false, changing nothing, when a rebuild is needed or cheaper: when a
  // group whose first-appearing item goes would move among its siblings.
  bool _patchRemoveMany(List<T> removed, {bool notify = true}) {
    if (!_canPatch || removed.length * 4 > _items.length) return false;
    final bySection = LinkedHashMap<Node<T>, List<int>>.identity();
    for (final item in removed) {
      if (!_passesLocalFilter(item)) continue;
      final node = _sectionFor(_groupPath(item), create: false);
      final index = node == null
          ? -1
          : _sortedIndexOf(node.at, node.length, item);
      // The structure must hold every visible item.
      if (node == null || index < 0) return false;
      (bySection[node] ??= <int>[]).add(index);
    }
    // A section left without items moves after its siblings when a
    // declaration keeps it (or its parent): rebuild.
    if (_hasDeclared &&
        bySection.entries.any(
          (e) =>
              e.key.hasParent &&
              e.value.length == e.key.length &&
              !e.key.children.any(_holdsItems),
        )) {
      return false;
    }
    final gone = Set<T>.identity()..addAll(removed);
    if (!_removalKeepsGroupOrder(bySection.keys, gone)) return false;
    final sorted = _sortedItems;
    final sortedIndices = sorted == null
        ? null
        : [
            for (final item in removed)
              _sortedIndexOf((i) => sorted[i], sorted.length, item),
          ];
    if (sortedIndices != null && sortedIndices.any((i) => i < 0)) {
      _sortedItems = null;
    }
    final remaining = <Node<T>>[];
    for (final MapEntry(key: node, value: indices) in bySection.entries) {
      node.removeIndicesUnique(indices..sort());
      var level = node;
      while (level.hasParent && level.isEmpty && !level.hasChildren) {
        final parent = level.parent!;
        parent.removeChild(level.id, notify: false);
        level.dispose();
        level = parent;
      }
      // Its first item may have gone (sections dropped by a later pass have
      // no parent and are skipped).
      if (indices.first == 0) remaining.add(level);
    }
    _settleRuns(remaining);
    if (_sortedItems != null) compactRemove(sorted!, sortedIndices!..sort());
    // Source order is rank order.
    final sourceIndices = [for (final item in removed) _sourceIndexOf(item)];
    compactRemove(_items, sourceIndices..sort());
    final keys = [for (final item in removed) keyOf(item)];
    for (final key in keys) {
      _itemIndex.remove(key);
      _sectionOfKey.remove(key);
      _sequence.remove(key);
    }
    _positions.clear();
    _positionsReady = false;
    if (_selection.isNotEmpty) _selection.removeKeys(keys, notify: false);
    if (notify) _commitPatch(const [_rebuiltRemoved]);
    return true;
  }

  // Index of [item] among [length] items ordered by [_sectionCompare]
  // (read through [at]), or -1.
  int _sortedIndexOf(T Function(int index) at, int length, T item) {
    var low = 0;
    var high = length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (_sectionCompare(at(mid), item) < 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low < length && identical(at(low), item) ? low : -1;
  }

  /// Returns the source-order rank of the item with [key], or `null` when
  /// absent.
  ///
  /// Ranks order items as [sourceItems] lists them (lower first) and break
  /// ties in sorted sections. They are not positions: a prepended page gets
  /// ranks below every other item's (negative ones), and a removal leaves a
  /// gap until a rebuild ranks every item by its position again; an
  /// [insertInSection] may shift a few neighbors' ranks by one while keeping
  /// their order. For the zero-based position, see [sourceIndexOf]. Runs in
  /// O(1).
  ///
  /// ```dart
  /// controller.addAll([a, b]);
  /// controller.sourceRankOf(a.id)! < controller.sourceRankOf(b.id)!; // true
  /// ```
  int? sourceRankOf(String key) => _sequence[key];

  /// Returns the zero-based position of the item keyed [key] in [sourceItems],
  /// or `-1` when absent.
  ///
  /// Runs in O(log n) via binary search over [sourceRankOf].
  int sourceIndexOf(String key) {
    // By rank, not by item: a nullable T's null item is stored too.
    final rank = _sequence[key];
    return rank == null ? -1 : _sourceIndexOfRank(rank);
  }

  // Index of [item] in the source list (ordered by source rank).
  int _sourceIndexOf(T item) => _sourceIndexOfRank(_sequence[keyOf(item)]!);

  // Index of the item with source rank [rank] in the source list.
  int _sourceIndexOfRank(int rank) {
    var low = 0;
    var high = _items.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (_sequence[keyOf(_items[mid])]! < rank) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  // Whether removing [gone] from [sections] keeps a rebuild's order of
  // unsorted groups (by first appearance) among their siblings.
  bool _removalKeepsGroupOrder(Iterable<Node<T>> sections, Set<T> gone) {
    final parents = LinkedHashSet<Node<T>>.identity();
    for (final section in sections) {
      for (var level = section; level.hasParent; level = level.parent!) {
        final option = level.extra;
        if (option is GroupOption<T, dynamic> &&
            option.sortOption == null &&
            level.parent!.children.length > 1) {
          parents.add(level.parent!);
        }
      }
    }
    for (final parent in parents) {
      int? previous;
      for (final child in parent.children) {
        int? first;
        for (final item in child.flattenedItems) {
          if (gone.contains(item)) continue;
          final rank = _sequence[keyOf(item)]!;
          if (first == null || rank < first) first = rank;
        }
        // Emptied groups disappear.
        if (first == null) continue;
        if (previous != null && first < previous) return false;
        previous = first;
      }
    }
    return true;
  }

  // Keeps [_sortedItems] in step with a patch: drops [removed] and adds
  // [added] at its sorted position (ties by source rank).
  void _patchSorted({(T,)? removed, (T,)? added}) {
    final sorted = _sortedItems;
    if (sorted == null) return;
    // Grouped views store sorted items per section Node and never read
    // _sortedItems during patches or _resortSections; drop the cache instead
    // of shifting up to N items on every single add/remove.
    if (_group?.hasActiveGroups ?? false) {
      _sortedItems = null;
      return;
    }
    if (removed case (final removedItem,)) {
      // Sort order plus source rank is total: binary search finds it.
      var low = 0;
      var high = sorted.length;
      while (low < high) {
        final mid = (low + high) >> 1;
        if (_sectionCompare(sorted[mid], removedItem) < 0) {
          low = mid + 1;
        } else {
          high = mid;
        }
      }
      if (low >= sorted.length || !identical(sorted[low], removedItem)) {
        _sortedItems = null;
        return;
      }
      debugCountShifts(sorted.length - low - 1);
      sorted.removeAt(low);
    }
    if (added case (final addedItem,)) {
      var low = 0;
      var high = sorted.length;
      while (low < high) {
        final mid = (low + high) >> 1;
        if (_sectionCompare(sorted[mid], addedItem) <= 0) {
          low = mid + 1;
        } else {
          high = mid;
        }
      }
      debugCountShifts(sorted.length - low);
      sorted.insert(low, addedItem);
    }
  }

  void _commitPatch(List<CollectionChange> changes) {
    _cachedFilteredItems = null;
    _dataVersion++;
    _notify(changes);
  }

  // [item]'s index among [node]'s items (by reference), or -1: a binary
  // search when [node] is ordered by [_sectionCompare] and [item] still
  // sorts where it was, otherwise a scan.
  int _sectionIndexOf(Node<T> node, T item) {
    final index = _sortedIndexOf(node.at, node.length, item);
    return index >= 0 ? index : _indexIn(node, item);
  }

  // Whether [item] can take index [index] among [length] items ordered by
  // [_sectionCompare] (read through [at]) without breaking the order.
  bool _fitsAt(T Function(int index) at, int length, int index, T item) =>
      (index == 0 || _sectionCompare(at(index - 1), item) < 0) &&
      (index == length - 1 || _sectionCompare(item, at(index + 1)) < 0);

  // Keeps [_sortedItems] in step with replacing [previous] by [item]: in
  // place when [item] sorts where [previous] was.
  void _replaceSorted(T previous, T item) {
    final sorted = _sortedItems;
    if (sorted == null) return;
    final index = _sortedIndexOf((i) => sorted[i], sorted.length, previous);
    if (index < 0) {
      _sortedItems = null;
      return;
    }
    final to = _fitsAt((i) => sorted[i], sorted.length, index, item)
        ? index
        : _movedIndex((i) => sorted[i], sorted.length, index, item);
    moveWithin(sorted, index, to, item);
  }

  // Keeps [_sortedItems] in step with replacing [previous] by [item],
  // moving it to its sorted place (shifting only the items in between).
  void _moveSorted(T previous, T item) {
    final sorted = _sortedItems;
    if (sorted == null) return;
    final index = _sortedIndexOf((i) => sorted[i], sorted.length, previous);
    if (index < 0) {
      _sortedItems = null;
      return;
    }
    moveWithin(
      sorted,
      index,
      _movedIndex((i) => sorted[i], sorted.length, index, item),
      item,
    );
  }

  // [item]'s index among [node]'s items (by reference), or -1.
  static int _indexIn<T>(Node<T> node, T item) {
    for (var i = 0; i < node.length; i++) {
      if (identical(node.at(i), item)) {
        debugCountScans(i + 1);
        return i;
      }
    }
    debugCountScans(node.length);
    return -1;
  }

  // Inserts visible [item] into the section for [path] at its sorted
  // position; reports the insertion and the moves of the sections whose
  // first item it becomes among the sections they tie with, and of the
  // unsorted groups it now appears first in ([leads], from
  // [_pathKeepsOrder]), or a rebuild when sections were created.
  List<CollectionChange> _attach(
    List<(GroupOption<T, dynamic>, String)> path,
    T item, {
    List<Node<T>>? leads,
    bool isNew = true,
  }) {
    final existing = _sectionFor(path, create: false);
    final node = existing ?? _sectionFor(path, create: true, item: item)!;
    final index = _insertionIndex(node, item);
    final firstRank = _firstRankBefore(node);
    node.insertUnique(index, item);
    _keepFirstRank(node, firstRank, joined: _sequence[keyOf(item)]);
    final moves = [
      if (index == 0) ..._settleUp(node),
      // Deepest first: a group's rank counts only the items under it.
      if (leads != null)
        for (var i = leads.length - 1; i >= 0; i--) ?_moveByFirstRank(leads[i]),
    ];
    if (existing == null) {
      return isNew ? const [_rebuiltAdded] : const [_rebuiltUpdated];
    }
    return [
      CollectionItemInserted.inSection(node, index, item, isNew: isNew),
      ...moves,
    ];
  }

  bool _patchInsert(String key, T item, {int? at}) {
    final last = at == null || at == _items.length;
    if (isTree) return last && _patchTreeInsert(key, item);
    if (!_canPatch) return false;
    // Before the item at [at]: a rank between its neighbours'.
    final rank = last ? _nextSequence : _rankBefore(at);
    final path = _groupPath(item);
    final visible = _passesLocalFilter(item);
    final leads = last ? null : <Node<T>>[];
    if (visible && !_pathKeepsOrder(path, rank, newest: last, leads: leads)) {
      return false;
    }
    _sequence[key] = rank;
    // Validate sort keys and compute insertion points BEFORE mutating _items,
    // _itemIndex, _nextSequence, or _root so a throwing sortIdentifier leaves
    // the collection completely unchanged.
    try {
      final sorted = _sortedItems;
      if (sorted != null) {
        _placeIn((i) => sorted[i], sorted.length, item);
      }
      if (visible) {
        final existing = _sectionFor(path, create: false);
        if (existing != null) {
          _insertionIndex(existing, item);
        } else if (!(_sort?.isEmpty ?? true)) {
          _sort!.compareLocal(item, item);
        }
      }
    } catch (_) {
      _sequence.remove(key);
      rethrow;
    }
    if (last) {
      _nextSequence++;
      _items.add(item);
      if (_positionsReady) _positions[key] = _items.length - 1;
    } else {
      _items.insert(at, item);
      _positions.clear();
      _positionsReady = false;
    }
    _itemIndex[key] = item;
    _patchSorted(added: (item,));
    _commitPatch([if (visible) ..._attach(path, item, leads: leads)]);
    return true;
  }

  // Removes [key] from its section, dropping sections left empty; a
  // section whose first item it was moves among the sections it ties with,
  // and an unsorted group whose first-appearing item it was moves after
  // the groups that appear before its next one. Returns the change (none
  // when the item was filtered out), or null, changing nothing, when a
  // rebuild would order the sections differently.
  // [path] is the item's section path when it is not its current one; the
  // top [kept] levels of it are the ones the item goes back into (an
  // update that changes only its deeper groups): they keep their order.
  List<CollectionChange>? _detach(
    String key,
    T item, {
    List<(GroupOption<T, dynamic>, String)>? path,
    int kept = 0,
    bool leaves = true,
  }) {
    final node = _sectionFor(path ?? _groupPath(item), create: false);
    // Filtered out: not in the structure. Asked before a scan, which would
    // visit every shown item of the section to find nothing.
    if (node == null) return _passesLocalFilter(item) ? null : const [];
    var index = _sortedIndexOf(node.at, node.length, item);
    if (index < 0) {
      if (!_passesLocalFilter(item)) return const [];
      index = _indexIn(node, item);
      if (index < 0) return null;
    }
    // A section left without items moves after its siblings when a
    // declaration keeps it (or its parent): rebuild.
    if (_hasDeclared &&
        node.hasParent &&
        node.length == 1 &&
        !node.children.any(_holdsItems)) {
      return null;
    }
    final rank = _sequence[key]!;
    // Removing the first-appearing item of an unsorted group can move the
    // group among its siblings in a rebuild (a group it leaves empty goes
    // with it, which reports a rebuild).
    List<Node<T>>? firstOf;
    for (var level = node; level.depth > kept; level = level.parent!) {
      final option = level.extra;
      if (option is GroupOption<T, dynamic> &&
          option.sortOption == null &&
          level.flattenedLength > 1 &&
          _firstRank(level) == rank) {
        // Declared sections keep their own places among them: rebuild.
        if (_hasDeclared) return null;
        (firstOf ??= []).add(level);
      }
    }
    final firstRank = _firstRankBefore(node);
    node.removeAtUnique(index);
    _keepFirstRank(node, firstRank, left: rank);
    var sectionsRemoved = false;
    var level = node;
    while (level.hasParent && level.isEmpty && !level.hasChildren) {
      final parent = level.parent!;
      parent.removeChild(level.id, notify: false);
      level.dispose();
      level = parent;
      sectionsRemoved = true;
    }
    final moves = [
      if (index == 0) ..._settleUp(level),
      // Deepest first: a group's rank counts only the items under it. (The
      // groups it was first in hold other items: none was dropped.)
      for (final section in firstOf ?? const <Node<Never>>[])
        ?_moveByFirstRank(section),
    ];
    if (sectionsRemoved) {
      return leaves ? const [_rebuiltRemoved] : const [_rebuiltUpdated];
    }
    return [CollectionItemRemoved.inSection(node, index, key, item), ...moves];
  }

  // Moves [section] of an unsorted level, whose first-appearing item
  // changed (it left, or an older one joined), to where that item puts it
  // among its siblings, as a rebuild orders them; returns the move, or
  // null when it stays. The siblings are in order, so the search stops at
  // the first one that stays on the same side.
  CollectionSectionMoved? _moveByFirstRank(Node<T> section) {
    final parent = section.parent!;
    final rank = _firstRank(section);
    final siblings = parent.children.toList(growable: false);
    final from = siblings.indexWhere((node) => identical(node, section));
    var to = from;
    while (to + 1 < siblings.length && _firstRank(siblings[to + 1]) < rank) {
      to++;
    }
    if (to == from) {
      while (to > 0 && _firstRank(siblings[to - 1]) > rank) {
        to--;
      }
    }
    if (to == from) return null;
    parent.reorderChild(from, to, notify: false);
    return CollectionSectionMoved.inSection(section, from, to);
  }

  bool _patchRemove(String key, T item, int index) {
    if (isTree) return _patchTreeRemove(key, item, index);
    if (!_canPatch) return false;
    final changes = _detach(key, item);
    if (changes == null) return false;
    _patchSorted(removed: (item,));
    _items.removeAt(index);
    _itemIndex.remove(key);
    _loadedParents.remove(key);
    _sectionOfKey.remove(key);
    _sequence.remove(key);
    _positions.clear();
    _positionsReady = false;
    if (_selection.isNotEmpty) _selection.removeKey(key, notify: false);
    _commitPatch(changes);
    return true;
  }

  bool _patchReplace(String key, T previous, T item, int index) {
    // An in-place mutation returns the same instance, so `previous` already
    // reflects the new state; fall back to a rebuild when the item is now
    // filtered out, multi-value grouped, or in an item tree (where old
    // membership/parent cannot be read from `previous`).
    if (identical(previous, item) &&
        (!_passesLocalFilter(item) || _canPatchMultiValue || isTree)) {
      return false;
    }
    if (isTree) return _patchTreeReplace(key, previous, item, index);
    if (_canPatchMultiValue) {
      return _patchMultiReplace(key, previous, item, index);
    }
    if (!_canPatch) return false;
    final rank = _sequence[key]!;
    final visible = _passesLocalFilter(item);
    final oldPath = _groupPath(previous);
    final newPath = _groupPath(item);
    // The item keeps its group's order only when it stays visible in the
    // same group; otherwise it leaves or joins groups like a remove / add.
    final stays =
        visible && _passesLocalFilter(previous) && _samePath(oldPath, newPath);
    if (stays) {
      // Same section: re-position the item within it.
      final node = _sectionFor(newPath, create: false);
      final from = node == null ? -1 : _sectionIndexOf(node, previous);
      if (node == null || from < 0) return false;
      final firstRank = _firstRankBefore(node);
      if (_fitsAt(node.at, node.length, from, item)) {
        // Still between its neighbours: replace it where it is.
        node.replaceAtUnique(from, item);
        _keepFirstRank(node, firstRank);
        _items[index] = item;
        _itemIndex[key] = item;
        _replaceSorted(previous, item);
        _commitPatch([
          CollectionItemUpdated.inSection(node, from, previous, item),
          // Its section's first item may sort differently now.
          if (from == 0) ..._settleUp(node),
        ]);
        return true;
      }
      // Shifts only the items between its old and new place.
      final to = _movedIndex(node.at, node.length, from, item);
      node.moveUnique(from, to, item);
      _keepFirstRank(node, firstRank);
      _items[index] = item;
      _itemIndex[key] = item;
      _moveSorted(previous, item);
      // Its section's first item may be another one now.
      _commitPatch([
        CollectionItemRemoved.inSection(node, from, key, previous),
        CollectionItemInserted.inSection(node, to, item, isNew: false),
        if (from == 0 || to == 0) ..._settleUp(node),
      ]);
      return true;
    }
    final leads = <Node<T>>[];
    if (visible &&
        !_pathKeepsOrder(newPath, rank, newest: false, leads: leads)) {
      return false;
    }
    // The groups it stays in (an update of a deeper group only) keep it,
    // and with it their order among their siblings.
    var kept = 0;
    if (visible) {
      while (kept < oldPath.length &&
          kept < newPath.length &&
          oldPath[kept].$2 == newPath[kept].$2) {
        kept++;
      }
    }
    final removed = _detach(key, previous, kept: kept, leaves: false);
    if (removed == null) return false;
    _items[index] = item;
    _itemIndex[key] = item;
    // Leaving moved no section of the new path unless it dropped sections.
    if (visible &&
        removed.any((change) => change is CollectionRebuilt) &&
        !_pathKeepsOrder(newPath, rank, newest: false)) {
      // Leaving emptied an unsorted group on the new path: where it goes
      // back among its siblings needs a rebuild (from the updated items).
      _commitItems(List<T>.of(_items), .updated);
      return true;
    }
    _moveSorted(previous, item);
    _commitPatch([
      ...removed,
      if (visible) ..._attach(newPath, item, leads: leads, isNew: false),
    ]);
    return true;
  }

  // ---------------------------------------------------------------------------
  // Multi-value patches: an update of an item a multi-value grouping shows
  // in several sections ([GroupOption.multi]) re-places it in the sections
  // its new values name, each as a single-value update does in its one.

  // Whether an update can patch a structure grouped by a multi-value
  // option: local queries only, and the structure built with the group
  // manager's grouping (no sliced rebuild toward another one).
  bool get _canPatchMultiValue {
    if (isTree || isRebuilding) return false;
    if (_filter?.remoteFilters.isNotEmpty ?? false) return false;
    if (_sort?.remoteSorts.isNotEmpty ?? false) return false;
    final root = _root;
    if (root is! _GroupedRoot<T> || !root.multiValue) return false;
    // A sorted multi-value level orders its sections by their first
    // items' values (as a rebuild reads them): an update can move them.
    if (root.levels.any((o) => o.isMultiValue && o.sortOption != null)) {
      return false;
    }
    final group = _group;
    if (group == null) return false;
    var level = 0;
    for (final option in group.options) {
      if (level >= root.levels.length ||
          !identical(root.levels[level], option)) {
        return false;
      }
      level++;
    }
    return level == root.levels.length;
  }

  // Every section path of [item] under a multi-value grouping: one per
  // combination of its keys, level by level, until a level gives none
  // (the item then stays at that level, as a rebuild places it).
  List<List<(GroupOption<T, dynamic>, String)>> _groupPaths(T item) {
    var paths = [<(GroupOption<T, dynamic>, String)>[]];
    for (final option in _group!.options) {
      final keys = option.isMultiValue
          ? option.groupKeysFor(item).toSet()
          : {?option.groupKeyFor(item)};
      if (keys.isEmpty) break;
      paths = [
        for (final path in paths)
          for (final key in keys) [...path, (option, key)],
      ];
    }
    return paths;
  }

  // [_patchReplace] under a multi-value grouping: in each section the item
  // stays in, it is replaced or moved to its sorted place; it leaves the
  // sections its new values no longer name and joins the ones they name
  // now, when that changes no section's place among its siblings (an
  // unsorted level orders its sections by their first items, and
  // sections an item opens together tie: the order they were opened in,
  // which only a rebuild finds). Returns false, changing nothing, when a
  // rebuild is needed.
  bool _patchMultiReplace(String key, T previous, T item, int index) {
    final rank = _sequence[key]!;
    final oldPaths = {
      if (_passesLocalFilter(previous))
        for (final path in _groupPaths(previous)) _pathId(path): path,
    };
    final newPaths = {
      if (_passesLocalFilter(item))
        for (final path in _groupPaths(item)) _pathId(path): path,
    };
    // Sections an item is the first of keep the order of its keys: a
    // change of that order is a rebuild's to place.
    final kept = [
      for (final id in oldPaths.keys)
        if (newPaths.containsKey(id)) id,
    ];
    var at = 0;
    for (final id in newPaths.keys) {
      if (!oldPaths.containsKey(id)) continue;
      if (kept[at++] != id) return false;
    }
    // Found and checked before anything changes.
    final stays = <(Node<T>, int)>[];
    final leaves = <List<(GroupOption<T, dynamic>, String)>>[];
    final joins = <List<(GroupOption<T, dynamic>, String)>>[];
    for (final MapEntry(key: id, value: path) in oldPaths.entries) {
      final node = _sectionFor(path, create: false);
      if (node == null) return false;
      if (newPaths.containsKey(id)) {
        final from = _sectionIndexOf(node, previous);
        if (from < 0) return false;
        stays.add((node, from));
        continue;
      }
      // It leaves a section that keeps other items and was not first in
      // it, nor in a section above it.
      if (_hasDeclared || node.length < 2) return false;
      for (var level = node; level.hasParent; level = level.parent!) {
        if (_firstRank(level) == rank) return false;
      }
      leaves.add(path);
    }
    for (final MapEntry(key: id, value: path) in newPaths.entries) {
      if (oldPaths.containsKey(id)) continue;
      // It joins a section that exists, after its first item, in sections
      // that hold older items all the way up.
      if (_hasDeclared) return false;
      final node = _sectionFor(path, create: false);
      if (node == null || path.isEmpty) return false;
      for (var level = node; level.hasParent; level = level.parent!) {
        if (_firstRank(level) > rank) return false;
      }
      joins.add(path);
    }
    final changes = <CollectionChange>[];
    for (final (node, from) in stays) {
      final firstRank = _firstRankBefore(node);
      if (_fitsAt(node.at, node.length, from, item)) {
        node.replaceAtUnique(from, item);
        _keepFirstRank(node, firstRank);
        changes.add(
          CollectionItemUpdated.inSection(node, from, previous, item),
        );
        if (from == 0) changes.addAll(_settleUp(node));
      } else {
        final to = _movedIndex(node.at, node.length, from, item);
        node.moveUnique(from, to, item);
        _keepFirstRank(node, firstRank);
        changes.addAll([
          CollectionItemRemoved.inSection(node, from, key, previous),
          CollectionItemInserted.inSection(node, to, item, isNew: false),
          if (from == 0 || to == 0) ..._settleUp(node),
        ]);
      }
    }
    for (final path in leaves) {
      changes.addAll(_detach(key, previous, path: path, leaves: false)!);
    }
    _replaceSorted(previous, item);
    _items[index] = item;
    _itemIndex[key] = item;
    for (final path in joins) {
      changes.addAll(_attach(path, item, isNew: false));
    }
    _commitPatch(changes);
    return true;
  }

  // Batch update patch for multi-value grouped collections: patches each item
  // in place when it stays in the same multi-value sections (re-sorted within
  // each) without triggering a full O(N) rebuild.
  List<CollectionChange>? _patchMultiUpdateMany(List<(T, T)> updates) {
    if (!_canPatchMultiValue || updates.length * 4 > _items.length) return null;
    final planned = <(String, T, T, int)>[];
    for (final (previous, item) in updates) {
      final key = keyOf(item);
      final source = _sourceIndexOf(previous);
      if (source >= _items.length || !identical(_items[source], previous)) {
        return null;
      }
      final visible = _passesLocalFilter(previous);
      if (visible != _passesLocalFilter(item)) return null;
      if (visible) {
        final oldIds = {
          for (final path in _groupPaths(previous)) _pathId(path),
        };
        final newIds = {
          for (final path in _groupPaths(item)) _pathId(path),
        };
        if (oldIds.length != newIds.length || !oldIds.containsAll(newIds)) {
          return null;
        }
      }
      planned.add((key, previous, item, source));
    }
    final changes = <CollectionChange>[];
    for (final (key, previous, item, source) in planned) {
      final paths = _passesLocalFilter(previous)
          ? _groupPaths(previous)
          : <List<(GroupOption<T, dynamic>, String)>>[];
      final stays = <(Node<T>, int)>[];
      for (final path in paths) {
        final node = _sectionFor(path, create: false);
        if (node == null) return null;
        final from = _sectionIndexOf(node, previous);
        if (from < 0) return null;
        stays.add((node, from));
      }
      _items[source] = item;
      _itemIndex[key] = item;
      _replaceSorted(previous, item);
      for (final (node, from) in stays) {
        final firstRank = _firstRankBefore(node);
        if (_fitsAt(node.at, node.length, from, item)) {
          node.replaceAtUnique(from, item);
          _keepFirstRank(node, firstRank);
          changes.add(
            CollectionItemUpdated.inSection(node, from, previous, item),
          );
          if (from == 0) changes.addAll(_settleUp(node));
        } else {
          final to = _movedIndex(node.at, node.length, from, item);
          node.moveUnique(from, to, item);
          _keepFirstRank(node, firstRank);
          changes.addAll([
            CollectionItemRemoved.inSection(node, from, key, previous),
            CollectionItemInserted.inSection(node, to, item, isNew: false),
            if (from == 0 || to == 0) ..._settleUp(node),
          ]);
        }
      }
    }
    return changes;
  }

  // In-place source-order move for multi-value grouped collections.
  bool _patchMultiMove(int from, int to) {
    if (!_canPatchMultiValue || _hasDeclared) return false;
    final item = _items[from];
    final key = keyOf(item);
    final rank = _sequence[key]!;
    final visible = _passesLocalFilter(item);
    final sections = <(Node<T>, int)>[];
    final unsorted = <(Node<T>, int)>[];
    final seenUnsorted = <Node<T>>{};
    if (visible) {
      final seen = <Node<T>>{};
      for (final path in _groupPaths(item)) {
        final node = _sectionFor(path, create: false);
        if (node == null) return false;
        if (!seen.add(node)) continue;
        final index = _sectionIndexOf(node, item);
        if (index < 0) return false;
        for (var level = node; level.hasParent; level = level.parent!) {
          final option = level.extra;
          if (option is GroupOption<T, dynamic> &&
              option.sortOption == null &&
              seenUnsorted.add(level)) {
            unsorted.add((level, _firstRank(level)));
          }
        }
        sections.add((node, index));
      }
    }
    final sorted = _sortedItems;
    final sortedIndex = sorted == null
        ? -1
        : _sortedIndexOf((i) => sorted[i], sorted.length, item);
    moveWithin(_items, from, to, item);
    final nextRank = to == _items.length - 1
        ? _nextSequence++
        : _rankBefore(to, skip: to);
    _sequence[key] = nextRank;
    _rankEpoch++;
    if (_positionsReady) {
      for (var i = math.min(from, to); i <= math.max(from, to); i++) {
        _positions[keyOf(_items[i])] = i;
      }
    }
    if (sorted != null) {
      if (sortedIndex < 0) {
        _sortedItems = null;
      } else {
        moveWithin(
          sorted,
          sortedIndex,
          _placeAmongOthers((i) => sorted[i], sorted.length, sortedIndex, item),
          item,
        );
      }
    }
    final changes = <CollectionChange>[];
    for (final (node, index) in sections) {
      final at = _placeAmongOthers(node.at, node.length, index, item);
      if (at != index) {
        node.moveUnique(index, at, item);
        changes
          ..add(CollectionItemRemoved.inSection(node, index, key, item))
          ..add(CollectionItemInserted.inSection(node, at, item, isNew: false));
        if (index == 0 || at == 0) changes.addAll(_settleUp(node));
      }
    }
    // Deepest first: reorder any unsorted sections whose first rank changed.
    for (final (level, first) in unsorted) {
      if (first == rank || nextRank < first) {
        if (_moveByFirstRank(level) case final move?) changes.add(move);
      }
    }
    _commitPatch(changes);
    return true;
  }

  // ---------------------------------------------------------------------------
  // Item-tree patches: the same contract as above for trees without an
  // active filter (a filter keeps ancestors of matches, which a rebuild
  // recomputes).

  bool get _canPatchTree =>
      !isRebuilding &&
      !_builtFiltered &&
      !(_filter?.isNotEmpty ?? false) &&
      !(_sort?.remoteSorts.isNotEmpty ?? false);

  // The node holding [item]'s siblings: the root, or its parent's branch.
  // With [create], a missing branch of an existing parent item is created
  // Null when the tree is out of step.
  Node<T>? _treeHolder(T item, {required bool create}) {
    final chain = <String>[];
    var current = item;
    final visited = <String>{keyOf(item)};
    while (true) {
      final parent = parentKeyOf(current);
      if (parent == null) break;
      // A cycle (including self-cycle): let a rebuild decide.
      if (!visited.add(parent)) return null;
      final found = _itemIndex[parent];
      final T parentItem;
      if (found != null) {
        parentItem = found;
      } else if (_storesNullAt(parent)) {
        parentItem = null as T;
      } else {
        break;
      }
      chain.add(parent);
      current = parentItem;
    }
    var node = _root;
    for (var i = chain.length - 1; i >= 0; i--) {
      final child = node.child(chain[i]);
      if (child != null) {
        node = child;
        continue;
      }
      if (i != 0 || !create) return null;
      final branch = Node<T>(
        id: chain[i],
        keyOf: keyOf,
        expansion: _branchExpansion,
      );
      node.addChild(branch, notify: false);
      node = branch;
    }
    return node;
  }

  // Drops [node] when it is a branch left with no children and no hint
  // (a rebuild would not create it).
  bool _pruneBranch(Node<T> node) {
    if (!node.hasParent || node.isNotEmpty || node.hasChildren) return false;
    if (_pagination.hasHint(node.id)) return false;
    node.parent!.removeChild(node.id, notify: false);
    node.dispose();
    return true;
  }

  bool _patchTreeInsert(String key, T item) {
    if (!_canPatchTree || key == 'root') return false;
    // Orphans waiting for this item move under it: a rebuild re-parents.
    for (final root in _root) {
      if (parentKeyOf(root) == key) return false;
    }
    final existing = _treeHolder(item, create: false);
    final holder = existing ?? _treeHolder(item, create: true);
    if (holder == null) return false;
    final rank = _nextSequence;
    _sequence[key] = rank;
    final int index;
    try {
      final sorted = _sortedItems;
      if (sorted != null) {
        _placeIn((i) => sorted[i], sorted.length, item);
      }
      index = _insertionIndex(holder, item);
    } catch (_) {
      _sequence.remove(key);
      if (existing == null) _pruneBranch(holder);
      rethrow;
    }
    _nextSequence++;
    _items.add(item);
    _itemIndex[key] = item;
    if (_positionsReady) _positions[key] = _items.length - 1;
    _patchSorted(added: (item,));
    holder.insertUnique(index, item);
    final hinted = _pagination.hasHint(key);
    if (hinted) {
      holder.addChild(
        Node<T>(id: key, keyOf: keyOf, expansion: _branchExpansion),
        notify: false,
      );
    }
    // A new branch row (for the parent or a hinted item) changes row kinds.
    _commitPatch([
      if (existing == null || hinted)
        _rebuiltAdded
      else
        CollectionItemInserted.inSection(holder, index, item),
    ]);
    return true;
  }

  bool _patchTreeRemove(String key, T item, int index) {
    if (!_canPatchTree) return false;
    final holder = _treeHolder(item, create: false);
    if (holder == null) return false;
    final branch = holder.child(key);
    // Its children would become orphans (roots): a rebuild re-parents.
    if (branch != null && (branch.isNotEmpty || branch.hasChildren)) {
      return false;
    }
    final at = _indexIn(holder, item);
    if (at < 0) return false;
    holder.removeAtUnique(at);
    if (branch != null) {
      holder.removeChild(key, notify: false);
      branch.dispose();
    }
    final pruned = _pruneBranch(holder);
    _patchSorted(removed: (item,));
    _items.removeAt(index);
    _itemIndex.remove(key);
    _loadedParents.remove(key);
    _sectionOfKey.remove(key);
    _sequence.remove(key);
    _positions.clear();
    _positionsReady = false;
    if (_selection.isNotEmpty) _selection.removeKey(key, notify: false);
    _commitPatch([
      if (branch != null || pruned)
        _rebuiltRemoved
      else
        CollectionItemRemoved.inSection(holder, at, key, item),
    ]);
    return true;
  }

  bool _patchTreeReplace(String key, T previous, T item, int index) {
    if (!_canPatchTree) return false;
    final from = _treeHolder(previous, create: false);
    if (from == null) return false;
    final at = _sectionIndexOf(from, previous);
    if (at < 0) return false;
    final moving = parentKeyOf(previous) != parentKeyOf(item);
    if (!moving && _fitsAt(from.at, from.length, at, item)) {
      // Same parent, still between its siblings: replace it where it is
      // (its branch, keyed by its key, stays).
      from.replaceAtUnique(at, item);
      _items[index] = item;
      _itemIndex[key] = item;
      _replaceSorted(previous, item);
      _commitPatch([CollectionItemUpdated.inSection(from, at, previous, item)]);
      return true;
    }
    if (!moving) {
      // Same parent, re-sorted among its siblings: shifts only the items
      // between its old and new place.
      final position = _movedIndex(from.at, from.length, at, item);
      from.moveUnique(at, position, item);
      _items[index] = item;
      _itemIndex[key] = item;
      _moveSorted(previous, item);
      // The row moves, a branch row with the rows under it (its branch,
      // keyed by its key, stays): a projection moves them together.
      _commitPatch([
        CollectionItemRemoved.inSection(from, at, key, previous),
        CollectionItemInserted.inSection(from, position, item, isNew: false),
      ]);
      return true;
    }
    // Another parent. It must not sit under the item itself (or in a
    // cycle).
    final seen = <String>{};
    for (
      var ancestor = parentKeyOf(item);
      ancestor != null;
      ancestor = switch (_itemIndex[ancestor]) {
        final parent? => parentKeyOf(parent),
        null => _storesNullAt(ancestor) ? parentKeyOf(null as T) : null,
      }
    ) {
      if (ancestor == key || !seen.add(ancestor)) return false;
    }
    from.removeAtUnique(at);
    final branch = from.removeChild(key, notify: false);
    _items[index] = item;
    _itemIndex[key] = item;
    final to = _treeHolder(item, create: true);
    if (to == null) {
      // Out of step: rebuild from the updated items.
      branch?.dispose();
      _commitItems(List<T>.of(_items), .updated);
      return true;
    }
    _moveSorted(previous, item);
    to.insertUnique(_insertionIndex(to, item), item);
    if (branch != null) to.addChild(branch, notify: false);
    _pruneBranch(from);
    // Another parent re-reads the tree.
    _commitPatch(const [_rebuiltUpdated]);
    return true;
  }

  // Batch update patch for ungrouped item trees: patches items staying under
  // the same parent without triggering a full O(N) rebuild.
  List<CollectionChange>? _patchTreeUpdateMany(List<(T, T)> updates) {
    if (!_canPatchTree || updates.length * 4 > _items.length) return null;
    final planned = <(String, T, T, int, Node<T>)>[];
    for (final (previous, item) in updates) {
      if (parentKeyOf(previous) != parentKeyOf(item)) return null;
      final key = keyOf(item);
      final source = _sourceIndexOf(previous);
      if (source >= _items.length || !identical(_items[source], previous)) {
        return null;
      }
      final from = _treeHolder(previous, create: false);
      if (from == null) return null;
      planned.add((key, previous, item, source, from));
    }
    final changes = <CollectionChange>[];
    for (final (key, previous, item, source, from) in planned) {
      final at = _sectionIndexOf(from, previous);
      if (at < 0) return null;
      if (_fitsAt(from.at, from.length, at, item)) {
        from.replaceAtUnique(at, item);
        _items[source] = item;
        _itemIndex[key] = item;
        _replaceSorted(previous, item);
        changes.add(CollectionItemUpdated.inSection(from, at, previous, item));
      } else {
        final position = _movedIndex(from.at, from.length, at, item);
        from.moveUnique(at, position, item);
        _items[source] = item;
        _itemIndex[key] = item;
        _moveSorted(previous, item);
        changes
          ..add(CollectionItemRemoved.inSection(from, at, key, previous))
          ..add(
            CollectionItemInserted.inSection(
              from,
              position,
              item,
              isNew: false,
            ),
          );
      }
    }
    return changes;
  }

  // In-place source-order move for ungrouped item trees.
  bool _patchTreeMove(int from, int to) {
    if (!_canPatchTree) return false;
    final item = _items[from];
    final key = keyOf(item);
    final holder = _treeHolder(item, create: false);
    if (holder == null) return false;
    final index = _sectionIndexOf(holder, item);
    if (index < 0) return false;
    final sorted = _sortedItems;
    final sortedIndex = sorted == null
        ? -1
        : _sortedIndexOf((i) => sorted[i], sorted.length, item);
    moveWithin(_items, from, to, item);
    final moved = to == _items.length - 1
        ? _nextSequence++
        : _rankBefore(to, skip: to);
    _sequence[key] = moved;
    _rankEpoch++;
    if (_positionsReady) {
      for (var i = math.min(from, to); i <= math.max(from, to); i++) {
        _positions[keyOf(_items[i])] = i;
      }
    }
    if (sorted != null) {
      if (sortedIndex < 0) {
        _sortedItems = null;
      } else {
        moveWithin(
          sorted,
          sortedIndex,
          _placeAmongOthers((i) => sorted[i], sorted.length, sortedIndex, item),
          item,
        );
      }
    }
    final at = _placeAmongOthers(holder.at, holder.length, index, item);
    final changes = <CollectionChange>[];
    if (at != index) {
      holder.moveUnique(index, at, item);
      changes
        ..add(CollectionItemRemoved.inSection(holder, index, key, item))
        ..add(CollectionItemInserted.inSection(holder, at, item, isNew: false));
    }
    _commitPatch(changes);
    return true;
  }

  static bool _samePath<T>(
    List<(GroupOption<T, dynamic>, String)> a,
    List<(GroupOption<T, dynamic>, String)> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].$2 != b[i].$2) return false;
    }
    return true;
  }

  // ===========================================================================
  // Tree Building - Internal
  // ===========================================================================

  void _invalidateFilteredCache() {
    _cachedFilteredItems = null;
  }

  void _rebuildRoot() {
    if (_isDisposed) return;
    final previous = _root;
    if (_cachedFilteredItems != null) {
      _root = _buildWithRanks(_cachedFilteredItems!);
      _structureBuilt();
      previous.dispose();
      return;
    }

    final filteredItems = _structureItems(_items);
    final filteredList = filteredItems is List<T>
        ? filteredItems
        : filteredItems.toList();
    _cachedFilteredItems = filteredList;

    _root = _buildWithRanks(filteredList);
    _structureBuilt();
    previous.dispose();
  }

  Node<T> _buildWithRanks(List<T> items) {
    _buildSource = _items;
    try {
      return _buildNodeStructure(items);
    } finally {
      _buildSource = null;
    }
  }

  // The local filter's test when it removes anything, else null.
  bool Function(T item)? get _localFilterTest {
    final filter = _filter;
    return filter != null && filter.hasActiveLocalFilters ? filter.apply : null;
  }

  Iterable<T> _applyLocalFilter(List<T> items) {
    final filterMgr = _filter;
    if (filterMgr == null || !filterMgr.hasActiveLocalFilters) return items;
    // A plain loop: no lazy iterator or growth copies on 100k-item passes.
    final kept = <T>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (filterMgr.apply(item)) kept.add(item);
    }
    return kept;
  }

  // The items the structure holds: filtered items, or in a tree the items
  // that pass the filter plus their ancestors.
  Iterable<T> _structureItems(Iterable<T> items) {
    if (isTree) return _treeKept(items);
    final list = items is List<T> ? items : items.toList();
    var sorted = identical(list, _items) ? _sortedItems : null;
    if (sorted == null) {
      sorted = _sortItems(list);
      // Without a local sort the source list is the order: keep no copy
      // (and never alias the source list).
      if (identical(sorted, list)) {
        _lastSorted = null;
        return _applyLocalFilter(list);
      }
      if (identical(list, _items)) {
        _sortedItems = sorted;
        _sortedBy = _localSortChain();
      }
    }
    _lastSorted = sorted;
    return _applyLocalFilter(sorted);
  }

  // [_root] was built anew for the items and queries of now.
  void _structureBuilt() {
    _builtAsTree = isTree;
    _builtFiltered = _filter?.isNotEmpty ?? false;
    _expansion.structureBuilt(
      filtered: _builtFiltered,
      opensMatches: isTree && _builtFiltered,
    );
  }

  // Tells [_expansion] what the collection is grouped by.
  void _grouped({required bool settled}) {
    if (_isDisposed) return;
    _expansion.groupedBy(
      _group?.options.map((option) => option.id) ?? const [],
      settled: settled,
    );
  }

  // A tree built by [_treeKept] for the [_buildTreeNodes] call that follows.
  Node<T>? _pendingTree;

  _TreeBuild<T> _treeJob(List<T> items, {required bool filtered}) {
    _builtHints = _activeHints();
    final filter = _filter;
    final prebuilt = _buildKeys;
    return _TreeBuild<T>(
      items: items,
      keyOf: keyOf,
      prebuiltIndex: prebuilt != null && prebuilt.length == items.length
          ? prebuilt
          : null,
      parentKeyOf: parentKeyOf,
      filter: filtered && filter != null && filter.isNotEmpty ? filter : null,
      sortItems: _sortItems,
      hasHint: _pagination.hasHint,
      rootExpansion: _rootExpansion,
      branchExpansion: _branchExpansion,
    );
  }

  // Items passing the filter plus every ancestor of a passing item, in
  // source order (orphans count as roots); builds the tree on the way.
  List<T> _treeKept(Iterable<T> items) {
    final job = _treeJob(
      items is List<T> ? items : items.toList(),
      filtered: true,
    );
    while (!job.step(1 << 30)) {}
    _pendingTree?.dispose();
    _pendingTree = job.root;
    return job.kept;
  }

  // Builds the item tree: roots in the root node; each item with children
  // (or a child hint) owns a node keyed by its key holding its children.
  // Siblings are sorted per level.
  Node<T> _buildTreeNodes(List<T> items) {
    final pending = _pendingTree;
    if (pending != null) {
      _pendingTree = null;
      return pending;
    }
    final job = _treeJob(items, filtered: false);
    while (!job.step(1 << 30)) {}
    return job.root;
  }

  Node<T> _buildNodeStructure(Iterable<T> items) {
    if (isTree) {
      return _buildTreeNodes(items is List<T> ? items : items.toList());
    }
    final groupMgr = _group;

    // Items arrive in local sort order (see _structureItems).
    if (groupMgr == null || !groupMgr.isNotEmpty) {
      final itemList = items is List<T> ? items : items.toList();
      return Node<T>(
        id: 'root',
        keyOf: keyOf,
        expansion: _rootExpansion,
      )..adoptUnique(itemList);
    }

    return _buildGroupedNodes(items, groupMgr);
  }

  Node<T> _buildGroupedNodes(Iterable<T> items, GroupManager<T> groupMgr) {
    final job = _GroupBuild<T>(
      items: items is List<T> ? items : items.toList(),
      options: groupMgr.options.toList(),
      keyOf: keyOf,
      source: (_sort?.isNotEmpty ?? false) ? _buildSource : null,
      include: _localFilterTest,
      declared: [..._declared],
      expansion: _expansion,
    );
    while (!job.step(1 << 30)) {}
    return job.root;
  }

  List<T> _sortItems(List<T> items) {
    final sortMgr = _sort;
    if (sortMgr == null) return items;
    return sortMgr.sort(items);
  }

  // Keys of the rows below [nodeId]: in a tree its stored descendants,
  // hidden ones included; otherwise the rows its section shows.
  Set<String> _keysBelow(String nodeId) {
    if (!isTree || nodeId == 'root') {
      return _root.findNode(nodeId)?.flattenedKeys.toSet() ?? <String>{};
    }
    final children = <String, List<String>>{};
    for (final item in _items) {
      if (parentKeyOf(item) case final parent?) {
        (children[parent] ??= []).add(keyOf(item));
      }
    }
    final below = <String>{};
    final pending = [nodeId];
    while (pending.isNotEmpty) {
      for (final child in children[pending.removeLast()] ?? const <String>[]) {
        if (below.add(child)) pending.add(child);
      }
    }
    return below;
  }

  // Applies a page of children loaded for [nodeId]: upserts them once in
  // source order (structure comes from the rebuild, so nothing is added
  // twice) after dropping the rows [dropped] (what a replacing page
  // replaces). In a tree, children without their own parent key are
  // recorded under [nodeId].
  void _applyChildPage(
    String nodeId,
    List<T> items, {
    required Set<String> dropped,
  }) {
    final prepared = _prepare(items);
    final additions = _lay(prepared);
    Map<String, String?>? priorParents;
    if (isTree && nodeId != 'root') {
      for (final MapEntry(:key, :value) in prepared.entries) {
        if (key != nodeId && _parentKeyOf!(value) == null) {
          (priorParents ??= <String, String?>{})[key] = _loadedParents[key];
          _loadedParents[key] = nodeId;
        }
      }
    }
    // A replacing page takes the place of the rows it drops, in its own
    // order; rows stored elsewhere are updated where they are.
    final block = <T>[
      for (final MapEntry(:key, :value) in additions.entries)
        if (dropped.contains(key) || !_itemIndex.containsKey(key)) value,
    ];
    var blockPlaced = false;
    final next = <T>[];
    for (final item in _items) {
      final key = keyOf(item);
      if (dropped.contains(key)) {
        if (!blockPlaced) {
          next.addAll(block);
          blockPlaced = true;
        }
        continue;
      }
      next.add(_replaced(additions, item));
    }
    if (!blockPlaced) next.addAll(block);
    try {
      _commitItems(
        next,
        dropped.isNotEmpty
            ? .replaced
            : block.isEmpty
            ? .updated
            : .added,
      );
    } catch (_) {
      if (priorParents != null) {
        for (final MapEntry(:key, :value) in priorParents.entries) {
          if (value == null) {
            _loadedParents.remove(key);
          } else {
            _loadedParents[key] = value;
          }
        }
      }
      rethrow;
    }
  }

  // ===========================================================================
  // Request Building - Internal
  // ===========================================================================

  PageRequest _buildRequest({
    required PaginationEdge edge,
    required PageToken token,
    Map<String, dynamic>? extra,
  }) {
    String? searchTerm;
    final searchFilter = _filter?.filters
        .whereType<SearchFilter<T>>()
        .firstOrNull;
    if (searchFilter != null && searchFilter.isNotEmpty) {
      searchTerm = searchFilter.query;
    }

    return PageRequest(
      edge: edge,
      token: token,
      limit: _defaultPageSize,
      extra: extra,
      search: searchTerm,
      filters: _filter?.filters
          .where((f) => f.isNotEmpty && f is! SearchFilter<T>)
          .map(
            (f) => FilterCriteria(id: f.id, values: f.values.cast<Object?>()),
          )
          .toList(),
      sort: _sort?.activeSorts
          .map((s) => SortCriteria(id: s.id, order: s.sortOrder))
          .toList(),
      groups: _group?.options
          .map((option) => GroupCriteria(id: option.id, order: option.order))
          .toList(),
    );
  }

  // ===========================================================================
  // Disposal
  // ===========================================================================

  @override
  void addChangeListener(ChangeListener listener) {
    if (_isDisposed) throw StateError('Owner has been disposed');
    super.addChangeListener(listener);
  }

  /// Permanently disposes this controller and closes it via [close].
  ///
  /// Idempotent when called more than once. Completes pending [settle]
  /// waiters, cancels bound streams, disposes page adapters, detaches borrowed
  /// `filter`, `sort`, `group`, and `selection` managers (closing an
  /// internally created [SelectionManager] while leaving a caller-supplied one
  /// open), unregisters and closes [pagination], disposes the node tree and
  /// cached item lists, and removes all listeners. Subsequent mutations and
  /// listener registrations throw a [StateError].
  @override
  void dispose() {
    for (final waiter in _settledWaiters) {
      waiter.complete();
    }
    _settledWaiters.clear();
    _slicedVersion = null;
    _slicedCauses.clear();
    _configuredLog.clear();
    if (_isDisposed) return;
    _isDisposed = true;
    _remoteRefreshListeners.clear();
    _flushRequestListeners = null;
    _queued = null;
    _spareQueue = null;
    _cancelStreamBindings();
    _dataVersion++;
    _rebuildVersion++;
    for (final adapter in _pageAdapters.values) {
      adapter.dispose();
    }
    _pageAdapters.clear();
    _nodeAdapterIds.clear();
    _staleIds.clear();
    _cachedFilteredItems = null;
    _positions.clear();
    _filter?.removeChangeListener(_onQueryChanged);
    _sort?.removeChangeListener(_onSortChanged);
    _group?.removeChangeListener(_onGroupChanged);
    _selection.removeChangeListener(notifyChanged);
    _pagination.removeChangeListener(_onPaginationChanged);

    if (_ownsSelection) {
      _selection.close();
    }

    final contexts = {..._pagination.ids, ..._pagination.hintedIds};
    contexts.forEach(_pagination.unregister);
    _pagination.close();
    _root.dispose();
    _root = Node<T>(id: 'root', keyOf: _disposedKey)..close();
    _dataLoader = null;
    _keyOf = null;
    _parentKeyOf = null;
    _builtAsTree = false;
    _loadedParents.clear();
    _declared.clear();

    _items.clear();
    _itemIndex.clear();
    _sectionOfKey.clear();
    // Derived lists hold domain objects too: drop them with the source.
    _sortedItems = null;
    _sortedBy = null;
    _lastSorted = null;
    _buildSource = null;
    _pendingTree?.dispose();
    _pendingTree = null;
    _sequence.clear();

    super.dispose();
    close();
  }

  // ===========================================================================
  // Reactive Stream Bindings
  // ===========================================================================

  final Set<StreamSubscription<Object?>> _streamSubscriptions = {};
  final Map<Object, StreamSubscription<Object?>> _namedStreams = {};
  final Set<Timer> _streamTimers = {};

  /// Number of active stream subscriptions bound via [bindStream] or
  /// [bindEvents].
  int get activeStreamCount => _streamSubscriptions.length;

  /// Cancels the stream binding registered with [id] (if any) and returns
  /// `true` if an active binding was removed.
  bool unbindStream(Object id) {
    final existing = _namedStreams.remove(id);
    if (existing == null) return false;
    unawaited(existing.cancel());
    return true;
  }

  /// Cancels all active stream subscriptions and pending coalesce timers bound
  /// via [bindStream] or [bindEvents], without disposing this controller.
  void unbindStreams() => _cancelStreamBindings();

  void _cancelStreamBindings() {
    _namedStreams.clear();
    if (_streamTimers.isNotEmpty) {
      final timers = List<Timer>.of(_streamTimers);
      _streamTimers.clear();
      for (final timer in timers) {
        timer.cancel();
      }
    }
    if (_streamSubscriptions.isNotEmpty) {
      final subs = List<StreamSubscription<Object?>>.of(_streamSubscriptions);
      _streamSubscriptions.clear();
      for (final sub in subs) {
        unawaited(sub.cancel());
      }
    }
  }

  void _applySnapshotDiff(
    Iterable<T> items, {
    bool Function(T previous, T next)? equals,
  }) {
    if (_isDisposed) return;
    final readsAnew = onReplacing?.call() ?? false;
    final deduped = _lay(_prepare(items), replaces: true);
    if (readsAnew) {
      _commitItems(deduped.values.toList(), .replaced);
      return;
    }
    final upsertsByKey = <String, T>{};
    for (final MapEntry(:key, value: item) in deduped.entries) {
      if (_itemIndex.containsKey(key)) {
        final previous = _itemIndex[key] as T;
        final same = equals != null ? equals(previous, item) : previous == item;
        if (same) continue;
      }
      upsertsByKey[key] = item;
    }
    final toRemove = <String>[
      for (final key in _itemIndex.keys)
        if (!deduped.containsKey(key)) key,
    ];
    // Check whether the snapshot's key order matches what applyDiff produces
    // (surviving existing items in their current relative order, followed by
    // brand-new items at the tail). If not (e.g. a query with ORDER BY moved a
    // row or inserted a new row ahead of existing rows), replace in exact
    // snapshot order.
    var orderMatches = true;
    var existingIdx = 0;
    final existingCount = _items.length;
    for (final key in deduped.keys) {
      while (existingIdx < existingCount &&
          !deduped.containsKey(keyOf(_items[existingIdx]))) {
        existingIdx++;
      }
      if (existingIdx < existingCount) {
        if (key != keyOf(_items[existingIdx])) {
          orderMatches = false;
          break;
        }
        existingIdx++;
      } else if (_itemIndex.containsKey(key)) {
        orderMatches = false;
        break;
      }
    }
    if (!orderMatches) {
      _commitItems(
        deduped.values.toList(growable: false),
        upsertsByKey.keys.any((k) => !_itemIndex.containsKey(k))
            ? .added
            : toRemove.isNotEmpty
            ? .removed
            : .moved,
      );
      return;
    }
    if (upsertsByKey.isEmpty && toRemove.isEmpty) return;
    if (toRemove.isEmpty && upsertsByKey.length == 1) {
      _upsert(upsertsByKey.keys.first, upsertsByKey.values.first);
    } else if (upsertsByKey.isEmpty && toRemove.length == 1) {
      _remove(toRemove.first);
    } else {
      _applyDiff(upsertsByKey, toRemove.toSet());
    }
  }

  void _applyStreamEvent(
    CollectionStreamEvent<T> event, {
    bool Function(T previous, T next)? equals,
  }) {
    if (_isDisposed) return;
    switch (event) {
      case CollectionStreamReplace(:final items, :final diff):
        if (diff) {
          _applySnapshotDiff(items, equals: equals);
        } else {
          replaceAll(items);
        }
      case CollectionStreamUpsert(:final items):
        final list = items is List<T> ? items : items.toList(growable: false);
        if (list.isEmpty) return;
        if (list.length == 1) {
          upsert(list[0]);
        } else {
          upsertAll(list);
        }
      case CollectionStreamRemove(:final keys):
        final list = keys is List<String> ? keys : keys.toList(growable: false);
        if (list.isEmpty) return;
        if (list.length == 1) {
          remove(list[0]);
        } else {
          removeAll(list);
        }
      case CollectionStreamDiff(:final upsert, :final remove):
        applyDiff(upserts: upsert, removals: remove);
      case CollectionStreamClear():
        clear();
    }
  }

  /// Binds a snapshot [stream] (for example a Drift `.watch()` query,
  /// Firestore snapshot stream, or repository list stream) to this controller.
  ///
  /// When [diff] is `true` (default), each emitted snapshot is diffed by
  /// [keyOf] against the current items so only changed, added, or removed
  /// items are patched — preserving expansion, scroll position, and 120 FPS
  /// incremental updates (and performing a no-op if nothing changed). An
  /// optional [equals] callback customizes change detection; by default `==`
  /// is used.
  ///
  /// When [diff] is `false`, each emission calls [replaceAll] in exact stream
  /// order.
  ///
  /// When [coalesce] is non-null and positive, rapid emissions within that
  /// window are collapsed so only the latest snapshot is applied when the
  /// window closes.
  ///
  /// When [id] is provided, any previous binding registered with the same [id]
  /// (and its pending coalesce timer) is automatically canceled before
  /// attaching [stream] — preventing stale emissions when switching queries
  /// (for example re-binding a Drift `.watch()` query).
  ///
  /// The returned [StreamSubscription] is tracked and automatically canceled
  /// when [dispose] is called; callers may also cancel it early or call
  /// [unbindStream] / [unbindStreams].
  StreamSubscription<Iterable<T>> bindStream(
    Stream<Iterable<T>> stream, {
    Object? id,
    bool diff = true,
    bool Function(T previous, T next)? equals,
    Duration? coalesce,
    void Function(Object error, StackTrace stackTrace)? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    _requireOpen();
    if (id != null) unbindStream(id);
    final useCoalesce = coalesce != null && coalesce > Duration.zero;
    Iterable<T>? pending;
    var hasPending = false;
    Timer? timer;

    void cancelTimer() {
      final active = timer;
      if (active != null) {
        active.cancel();
        _streamTimers.remove(active);
        timer = null;
      }
      pending = null;
      hasPending = false;
    }

    void apply(Iterable<T> snapshot) {
      if (_isDisposed) return;
      _storeFromStream(() {
        if (diff) {
          _applySnapshotDiff(snapshot, equals: equals);
        } else {
          replaceAll(snapshot);
        }
      });
    }

    void flushPending() {
      final active = timer;
      if (active != null) {
        active.cancel();
        _streamTimers.remove(active);
        timer = null;
      }
      if (!hasPending) return;
      final snapshot = pending!;
      pending = null;
      hasPending = false;
      apply(snapshot);
    }

    final shouldCancelOnError = cancelOnError ?? false;
    late final _TrackedStreamSubscription<Iterable<T>> tracked;

    void handleError(Object error, StackTrace stackTrace) {
      if (shouldCancelOnError) {
        cancelTimer();
        _streamSubscriptions.remove(tracked);
        if (id != null && identical(_namedStreams[id], tracked)) {
          _namedStreams.remove(id);
        }
        tracked._cancelled = true;
      }
      final callback = tracked._onError;
      if (callback != null) {
        if (!_isDisposed) {
          _invokeErrorCallback(callback, error, stackTrace);
        }
      } else if (!_isDisposed) {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }

    tracked = _TrackedStreamSubscription<Iterable<T>>(
      onCancel: () {
        cancelTimer();
        _streamSubscriptions.remove(tracked);
        if (id != null && identical(_namedStreams[id], tracked)) {
          _namedStreams.remove(id);
        }
      },
      handleError: handleError,
      cancelOnError: shouldCancelOnError,
      onError: onError,
      onDone: onDone,
    );
    _streamSubscriptions.add(tracked);
    if (id != null) _namedStreams[id] = tracked;
    try {
      tracked._attach(
        stream.listen(
          (snapshot) {
            if (_isDisposed) return;
            if (!useCoalesce) {
              apply(snapshot);
              return;
            }
            pending = snapshot;
            hasPending = true;
            if (timer == null) {
              late final Timer created;
              created = Timer(coalesce, () {
                _streamTimers.remove(created);
                if (identical(timer, created)) timer = null;
                flushPending();
              });
              timer = created;
              _streamTimers.add(created);
            }
          },
          onError: onError != null || shouldCancelOnError ? handleError : null,
          onDone: () {
            _streamSubscriptions.remove(tracked);
            if (id != null && identical(_namedStreams[id], tracked)) {
              _namedStreams.remove(id);
            }
            tracked._cancelled = true;
            if (!_isDisposed) {
              flushPending();
              if (!_isDisposed) tracked._onDone?.call();
            } else {
              cancelTimer();
            }
          },
          cancelOnError: cancelOnError,
        ),
      );
    } catch (_) {
      tracked._detachWithoutInner();
      rethrow;
    }
    return tracked;
  }

  /// Binds an action/delta [stream] (for example a repository action stream,
  /// WebSocket feed, or database change stream) to this controller.
  ///
  /// When [id] is provided, any previous binding registered with the same [id]
  /// (and its pending coalesce timer) is automatically canceled before
  /// attaching [stream].
  ///
  /// When [coalesce] is non-null and positive, events arriving within that
  /// window are buffered and applied together inside a single [batch] so
  /// high-frequency bursts emit one notification.
  ///
  /// The returned [StreamSubscription] is tracked and automatically canceled
  /// when [dispose] is called; callers may also cancel it early or call
  /// [unbindStream] / [unbindStreams].
  StreamSubscription<CollectionStreamEvent<T>> bindEvents(
    Stream<CollectionStreamEvent<T>> stream, {
    Object? id,
    bool Function(T previous, T next)? equals,
    Duration? coalesce,
    void Function(Object error, StackTrace stackTrace)? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    _requireOpen();
    if (id != null) unbindStream(id);
    final useCoalesce = coalesce != null && coalesce > Duration.zero;
    final buffer = <CollectionStreamEvent<T>>[];
    Timer? timer;

    void cancelTimer() {
      final active = timer;
      if (active != null) {
        active.cancel();
        _streamTimers.remove(active);
        timer = null;
      }
      buffer.clear();
    }

    void flushBuffer() {
      final active = timer;
      if (active != null) {
        active.cancel();
        _streamTimers.remove(active);
        timer = null;
      }
      if (buffer.isEmpty || _isDisposed) {
        buffer.clear();
        return;
      }
      final events = List<CollectionStreamEvent<T>>.of(buffer);
      buffer.clear();
      if (events.length == 1) {
        _storeFromStream(() => _applyStreamEvent(events[0], equals: equals));
      } else {
        batch(
          () => _storeFromStream(() {
            for (final event in events) {
              if (_isDisposed) break;
              _applyStreamEvent(event, equals: equals);
            }
          }),
        );
      }
    }

    final shouldCancelOnError = cancelOnError ?? false;
    late final _TrackedStreamSubscription<CollectionStreamEvent<T>> tracked;

    void handleError(Object error, StackTrace stackTrace) {
      if (shouldCancelOnError) {
        cancelTimer();
        _streamSubscriptions.remove(tracked);
        if (id != null && identical(_namedStreams[id], tracked)) {
          _namedStreams.remove(id);
        }
        tracked._cancelled = true;
      }
      final callback = tracked._onError;
      if (callback != null) {
        if (!_isDisposed) {
          _invokeErrorCallback(callback, error, stackTrace);
        }
      } else if (!_isDisposed) {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }

    tracked = _TrackedStreamSubscription<CollectionStreamEvent<T>>(
      onCancel: () {
        cancelTimer();
        _streamSubscriptions.remove(tracked);
        if (id != null && identical(_namedStreams[id], tracked)) {
          _namedStreams.remove(id);
        }
      },
      handleError: handleError,
      cancelOnError: shouldCancelOnError,
      onError: onError,
      onDone: onDone,
    );
    _streamSubscriptions.add(tracked);
    if (id != null) _namedStreams[id] = tracked;
    try {
      tracked._attach(
        stream.listen(
          (event) {
            if (_isDisposed) return;
            if (!useCoalesce) {
              _storeFromStream(() => _applyStreamEvent(event, equals: equals));
              return;
            }
            buffer.add(event);
            if (timer == null) {
              late final Timer created;
              created = Timer(coalesce, () {
                _streamTimers.remove(created);
                if (identical(timer, created)) timer = null;
                flushBuffer();
              });
              timer = created;
              _streamTimers.add(created);
            }
          },
          onError: onError != null || shouldCancelOnError ? handleError : null,
          onDone: () {
            _streamSubscriptions.remove(tracked);
            if (id != null && identical(_namedStreams[id], tracked)) {
              _namedStreams.remove(id);
            }
            tracked._cancelled = true;
            if (!_isDisposed) {
              flushBuffer();
              if (!_isDisposed) tracked._onDone?.call();
            } else {
              cancelTimer();
            }
          },
          cancelOnError: cancelOnError,
        ),
      );
    } catch (_) {
      tracked._detachWithoutInner();
      rethrow;
    }
    return tracked;
  }
}

void _invokeErrorCallback(
  Function callback,
  Object error,
  StackTrace stackTrace,
) {
  if (callback is void Function(Object, StackTrace)) {
    callback(error, stackTrace);
  } else if (callback is void Function(Object)) {
    callback(error);
  } else {
    throw ArgumentError.value(
      callback,
      'handleError',
      'Error handler must accept one Object or one Object and a StackTrace',
    );
  }
}

final class _TrackedStreamSubscription<E> implements StreamSubscription<E> {
  _TrackedStreamSubscription({
    required void Function() onCancel,
    required void Function(Object error, StackTrace stackTrace) handleError,
    required bool cancelOnError,
    Function? onError,
    void Function()? onDone,
  }) : _onCancel = onCancel,
       _handleError = handleError,
       _cancelOnError = cancelOnError,
       _onError = onError,
       _onDone = onDone;

  StreamSubscription<E>? _inner;
  final void Function() _onCancel;
  final void Function(Object error, StackTrace stackTrace) _handleError;
  final bool _cancelOnError;
  Function? _onError;
  void Function()? _onDone;
  bool _cancelled = false;

  void _attach(StreamSubscription<E> inner) {
    _inner = inner;
    if (_cancelled) {
      unawaited(inner.cancel());
    }
  }

  void _detachWithoutInner() {
    if (!_cancelled) {
      _cancelled = true;
      _onCancel();
    }
  }

  @override
  Future<void> cancel() {
    if (!_cancelled) {
      _cancelled = true;
      _onCancel();
    }
    return _inner?.cancel() ?? Future<void>.value();
  }

  @override
  void onData(void Function(E data)? handleData) => _inner?.onData(handleData);

  @override
  void onError(Function? handleError) {
    if (handleError != null &&
        handleError is! void Function(Object, StackTrace) &&
        handleError is! void Function(Object)) {
      throw ArgumentError.value(
        handleError,
        'handleError',
        'Error handler must accept one Object or one Object and a StackTrace',
      );
    }
    _onError = handleError;
    _inner?.onError(
      handleError != null || _cancelOnError ? _handleError : null,
    );
  }

  @override
  void onDone(void Function()? handleDone) {
    _onDone = handleDone;
  }

  @override
  void pause([Future<void>? resumeSignal]) => _inner?.pause(resumeSignal);

  @override
  void resume() => _inner?.resume();

  @override
  bool get isPaused => _inner?.isPaused ?? false;

  @override
  Future<R> asFuture<R>([R? futureValue]) {
    final completer = Completer<R>();
    onDone(() {
      if (!completer.isCompleted) {
        completer.complete(futureValue as R);
      }
    });
    onError((Object error, StackTrace stackTrace) {
      if (!completer.isCompleted) {
        unawaited(
          cancel().whenComplete(() {
            if (!completer.isCompleted) {
              completer.completeError(error, stackTrace);
            }
          }),
        );
      }
    });
    return completer.future;
  }
}

// =============================================================================
// Collection Snapshot (Serialization)
// =============================================================================

/// {@template mz_collection.collection_snapshot}
/// A combined snapshot of all collection state components.
///
/// Aggregates snapshots from:
/// - [FilterSnapshot] - Active filter values
/// - [SortSnapshot] - Active sort options and orders
/// - [GroupSnapshot] - Active grouping configuration
/// - [SelectionSnapshot] - Selected item keys
/// - [CollapseSnapshot] - Collapsed node IDs
/// - [PaginationSnapshot] - Current page/offset positions
///
/// Suitable for complete state persistence or deep linking.
/// {@endtemplate}
@immutable
class CollectionSnapshot {
  /// Creates a collection snapshot with the given components.
  const CollectionSnapshot({
    this.filter,
    this.sort,
    this.group,
    this.selection,
    this.collapse,
    this.pagination,
  });

  /// Creates an empty [CollectionSnapshot] with all components set to `null`.
  ///
  /// Restoring an empty snapshot leaves existing controller state unchanged;
  /// resetting a controller requires restoring a snapshot captured from a
  /// clean controller (or `CollectionSnapshot.fromQueryString('')`).
  const CollectionSnapshot.empty()
    : filter = null,
      sort = null,
      group = null,
      selection = null,
      collapse = null,
      pagination = null;

  /// Creates a snapshot from a JSON map.
  ///
  /// Like [CollectionSnapshot.fromQueryString], malformed component values
  /// (non-maps) are skipped instead of throwing, and maps without `String`
  /// type arguments are accepted by keeping their `String`-keyed entries.
  factory CollectionSnapshot.fromJson(Map<String, dynamic> json) {
    final filter = _snapshotJsonMap(json['filter']);
    final sort = _snapshotJsonMap(json['sort']);
    final group = _snapshotJsonMap(json['group']);
    final selection = _snapshotJsonMap(json['selection']);
    final collapse = _snapshotJsonMap(json['collapse']);
    final pagination = _snapshotJsonMap(json['pagination']);
    return CollectionSnapshot(
      filter: filter != null ? FilterSnapshot.fromJson(filter) : null,
      sort: sort != null ? SortSnapshot.fromJson(sort) : null,
      group: group != null ? GroupSnapshot.fromJson(group) : null,
      selection: selection != null
          ? SelectionSnapshot.fromJson(selection)
          : null,
      collapse: collapse != null ? CollapseSnapshot.fromJson(collapse) : null,
      pagination: pagination != null
          ? PaginationSnapshot.fromJson(pagination)
          : null,
    );
  }

  /// Creates a snapshot from a URL query string.
  ///
  /// Every component is parsed, so state missing from the query (all of it
  /// for an empty query) restores as empty, the way [toQueryString] leaves
  /// empty state out.
  factory CollectionSnapshot.fromQueryString(String queryString) {
    return CollectionSnapshot(
      filter: FilterSnapshot.fromQueryString(queryString),
      sort: SortSnapshot.fromQueryString(queryString),
      group: GroupSnapshot.fromQueryString(queryString),
      selection: SelectionSnapshot.fromQueryString(queryString),
      collapse: CollapseSnapshot.fromQueryString(queryString),
      pagination: PaginationSnapshot.fromQueryString(queryString),
    );
  }

  static Map<String, dynamic>? _snapshotJsonMap(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return {
        for (final MapEntry(:key, :value) in raw.entries)
          if (key is String) key: value,
      };
    }
    return null;
  }

  /// Filter state snapshot.
  final FilterSnapshot? filter;

  /// Sort state snapshot.
  final SortSnapshot? sort;

  /// Group state snapshot.
  final GroupSnapshot? group;

  /// Selection state snapshot.
  final SelectionSnapshot? selection;

  /// Collapse state snapshot.
  final CollapseSnapshot? collapse;

  /// Pagination state snapshot.
  final PaginationSnapshot? pagination;

  /// Whether all components are empty/`null`.
  bool get isEmpty =>
      (filter?.isEmpty ?? true) &&
      (sort?.isEmpty ?? true) &&
      (group?.isEmpty ?? true) &&
      (selection?.isEmpty ?? true) &&
      (collapse?.isEmpty ?? true) &&
      (pagination?.isEmpty ?? true);

  /// Whether any component has state.
  bool get isNotEmpty => !isEmpty;

  /// Converts this snapshot to a JSON-serializable map.
  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{};

    // An empty filter map is kept: restoring it clears the filters.
    final filterJson = filter?.toJson();
    if (filterJson != null) {
      json['filter'] = filterJson;
    }

    final sortJson = sort?.toJson();
    if (sortJson != null) {
      json['sort'] = sortJson;
    }

    final groupJson = group?.toJson();
    if (groupJson != null) {
      json['group'] = groupJson;
    }

    final selectionJson = selection?.toJson();
    if (selectionJson != null) {
      json['selection'] = selectionJson;
    }

    final collapseJson = collapse?.toJson();
    if (collapseJson != null) {
      json['collapse'] = collapseJson;
    }

    final paginationJson = pagination?.toJson();
    if (paginationJson != null) {
      json['pagination'] = paginationJson;
    }

    return json;
  }

  /// Converts this snapshot to a URL query string.
  String toQueryString() {
    final parts = <String>[];

    final filterQuery = filter?.toQueryString();
    if (filterQuery != null && filterQuery.isNotEmpty) {
      parts.add(filterQuery);
    }

    final sortQuery = sort?.toQueryString();
    if (sortQuery != null && sortQuery.isNotEmpty) {
      parts.add(sortQuery);
    }

    final groupQuery = group?.toQueryString();
    if (groupQuery != null && groupQuery.isNotEmpty) {
      parts.add(groupQuery);
    }

    final selectionQuery = selection?.toQueryString();
    if (selectionQuery != null && selectionQuery.isNotEmpty) {
      parts.add(selectionQuery);
    }

    final collapseQuery = collapse?.toQueryString();
    if (collapseQuery != null && collapseQuery.isNotEmpty) {
      parts.add(collapseQuery);
    }

    final paginationQuery = pagination?.toQueryString();
    if (paginationQuery != null && paginationQuery.isNotEmpty) {
      parts.add(paginationQuery);
    }

    return parts.join('&');
  }

  /// Creates a copy with modified components.
  ///
  /// Pass `null` explicitly for any component to clear it; omit it to preserve
  /// the existing component.
  CollectionSnapshot copyWith({
    Object? filter = _unset,
    Object? sort = _unset,
    Object? group = _unset,
    Object? selection = _unset,
    Object? collapse = _unset,
    Object? pagination = _unset,
  }) {
    return CollectionSnapshot(
      filter: identical(filter, _unset)
          ? this.filter
          : filter as FilterSnapshot?,
      sort: identical(sort, _unset) ? this.sort : sort as SortSnapshot?,
      group: identical(group, _unset) ? this.group : group as GroupSnapshot?,
      selection: identical(selection, _unset)
          ? this.selection
          : selection as SelectionSnapshot?,
      collapse: identical(collapse, _unset)
          ? this.collapse
          : collapse as CollapseSnapshot?,
      pagination: identical(pagination, _unset)
          ? this.pagination
          : pagination as PaginationSnapshot?,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! CollectionSnapshot) return false;
    return filter == other.filter &&
        sort == other.sort &&
        group == other.group &&
        selection == other.selection &&
        collapse == other.collapse &&
        pagination == other.pagination;
  }

  @override
  int get hashCode =>
      Object.hash(filter, sort, group, selection, collapse, pagination);

  @override
  String toString() {
    final parts = <String>[];
    if (filter?.isNotEmpty ?? false) parts.add('filter');
    if (sort?.isNotEmpty ?? false) parts.add('sort');
    if (group?.isNotEmpty ?? false) parts.add('group');
    if (selection?.isNotEmpty ?? false) parts.add('selection');
    if (collapse?.isNotEmpty ?? false) parts.add('collapse');
    if (pagination?.isNotEmpty ?? false) parts.add('pagination');
    return 'CollectionSnapshot(${parts.join(', ')})';
  }
}

// =============================================================================
// Page Request
// =============================================================================

/// {@template mz_collection.page_request}
/// Request for fetching a page of data.
///
/// Contains all context needed for the fetch: edge, token, limit, and
/// optional filter/sort/group criteria.
///
/// The controller fills the criteria from every active filter, sort and
/// grouping option, whatever its [TransformSource]: local ones are listed
/// too (they only differ in that changing them does not refresh). A loader
/// that forwards criteria to a server should skip the ids it does not
/// handle there.
/// {@endtemplate}
@immutable
class PageRequest implements paging.PaginationRequest {
  /// Creates a [PageRequest].
  ///
  /// Defaults to [PaginationEdge.trailing], [PageToken.empty], and a [limit]
  /// of `20`.
  const PageRequest({
    this.edge = PaginationEdge.trailing,
    this.token = PageToken.empty,
    this.limit = 20,
    this.search,
    this.filters,
    this.sort,
    this.group,
    this.groups,
    this.extra,
  }) : assert(group == null || groups == null, 'Use group or groups, not both');

  /// Creates a page request from query parameters.
  factory PageRequest.fromQueryParams(
    Map<String, String> params, {
    PaginationEdge edge = PaginationEdge.trailing,
  }) {
    final PageToken token;
    if (int.tryParse(params['offset'] ?? '') case final int offset
        when offset >= 0) {
      token = PageToken.offset(offset);
    } else if (params['cursor'] case final String cursor
        when cursor.isNotEmpty) {
      token = PageToken.cursor(cursor);
    } else {
      token = PageToken.empty;
    }
    final parsedLimit = int.tryParse(params['limit'] ?? '');
    final rawSearch = params['search'];

    return PageRequest(
      edge: edge,
      token: token,
      limit: parsedLimit != null && parsedLimit > 0 ? parsedLimit : 20,
      search: rawSearch != null && rawSearch.isNotEmpty ? rawSearch : null,
      filters: FilterCriteria.fromQueryParams(params),
      sort: SortCriteria.fromQueryParams(params),
      group:
          params['group'] != null &&
              !params['group']!.contains(':') &&
              !params['group']!.contains(',')
          ? GroupCriteria.fromQueryParams(params)
          : null,
      groups:
          params['group'] != null &&
              (params['group']!.contains(':') || params['group']!.contains(','))
          ? GroupCriteria.listFromQueryParams(params)
          : null,
    );
  }

  /// The edge being paginated.
  @override
  final PaginationEdge edge;

  /// Current pagination token.
  @override
  final PageToken token;

  /// Maximum number of items to fetch.
  @override
  final int limit;

  /// Active search term: the query of the first [SearchFilter], local or
  /// remote.
  final String? search;

  /// Active filter criteria: every filter with values except search
  /// filters, including local ones (see [PageRequest]).
  final List<FilterCriteria>? filters;

  /// Active sort criteria: the whole sort chain, including local sorts.
  final List<SortCriteria>? sort;

  /// Active grouping criteria in nesting order.
  ///
  /// List position (or each criterion's [GroupCriteria.order]) determines
  /// nesting depth.
  final List<GroupCriteria>? groups;

  /// Legacy single-level grouping criterion.
  final GroupCriteria? group;

  /// Whether the legacy single-level grouping criterion is present.
  bool get hasGroup => group != null;

  /// Opaque caller-supplied metadata forwarded from the originating trigger or
  /// programmatic call site into the consumer's `dataLoader`.
  ///
  /// Carries context the framework does not interpret, such as a group key for
  /// per-group item fetches, parent node IDs for tree pagination, scope
  /// markers, or custom server-side flags. Keys form a contract between the
  /// trigger emission point and the loader; the controller does not inspect
  /// them.
  @override
  final Map<String, dynamic>? extra;

  /// Whether this is an initial load (empty token).
  bool get isInitialLoad => token.isEmpty;

  /// Whether there are any active filters.
  bool get hasFilters => filters != null && filters!.isNotEmpty;

  /// Whether there is any active sorting.
  bool get hasSort => sort != null && sort!.any((s) => s.isActive);

  /// Whether there is any active grouping.
  bool get hasGroups => groups != null && groups!.isNotEmpty;

  /// Whether there is an active search.
  bool get hasSearch => search != null && search!.isNotEmpty;

  /// Converts this request to query parameters.
  Map<String, String> toQueryParams() {
    final params = <String, String>{};

    params['limit'] = limit.toString();
    if (token is OffsetToken) {
      params['offset'] = (token as OffsetToken).offset.toString();
    } else if (token is CursorToken) {
      params['cursor'] = (token as CursorToken).cursor;
    }

    if (search != null && search!.isNotEmpty) {
      params['search'] = search!;
    }

    if (filters != null) {
      for (final filter in filters!) {
        params.addAll(filter.toQueryParams());
      }
    }

    if (sort != null) {
      params.addAll(SortCriteria.listToQueryParams(sort!));
    }

    if (group case final criterion?) {
      params.addAll(criterion.toQueryParams());
    }

    if (groups != null) {
      params.addAll(GroupCriteria.listToQueryParams(groups!));
    }

    return params;
  }

  /// Creates a copy with modified values.
  PageRequest copyWith({
    PaginationEdge? edge,
    PageToken? token,
    int? limit,
    String? search,
    List<FilterCriteria>? filters,
    List<SortCriteria>? sort,
    GroupCriteria? group,
    List<GroupCriteria>? groups,
    Map<String, dynamic>? extra,
    bool clearSearch = false,
    bool clearFilters = false,
    bool clearSort = false,
    bool clearGroup = false,
    bool clearGroups = false,
    bool clearExtra = false,
  }) {
    assert(group == null || groups == null, 'Use group or groups, not both');
    return PageRequest(
      edge: edge ?? this.edge,
      token: token ?? this.token,
      limit: limit ?? this.limit,
      search: clearSearch ? null : (search ?? this.search),
      filters: clearFilters ? null : (filters ?? this.filters),
      sort: clearSort ? null : (sort ?? this.sort),
      group: clearGroup || groups != null ? null : (group ?? this.group),
      groups: clearGroups || group != null ? null : (groups ?? this.groups),
      extra: clearExtra ? null : (extra ?? this.extra),
    );
  }

  @override
  String toString() {
    final parts = <String>[
      'edge: ${edge.id}',
      'token: $token',
      'limit: $limit',
    ];
    if (hasSearch) parts.add('search: $search');
    if (hasFilters) parts.add('filters: ${filters!.length}');
    if (hasSort) parts.add('sort: ${sort!.length}');
    if (hasGroups) parts.add('groups: ${groups!.length}');
    if (extra != null && extra!.isNotEmpty) {
      parts.add('extra: ${extra!.length}');
    }
    return 'PageRequest(${parts.join(', ')})';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PageRequest &&
          group == other.group &&
          edge == other.edge &&
          token == other.token &&
          limit == other.limit &&
          search == other.search &&
          _listEquals(filters, other.filters) &&
          _listEquals(sort, other.sort) &&
          _listEquals(groups, other.groups) &&
          _mapEquals(extra, other.extra);

  @override
  int get hashCode => Object.hash(
    group,
    edge,
    token,
    limit,
    search,
    filters != null ? Object.hashAll(filters!) : null,
    sort != null ? Object.hashAll(sort!) : null,
    groups != null ? Object.hashAll(groups!) : null,
    extra != null ? _deepHash(extra) : null,
  );

  static bool _deepEquals(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_deepEquals(a[i], b[i])) return false;
      }
      return true;
    }
    if (a is Map && b is Map) {
      return _mapEquals(a, b);
    }
    if (a is Set && b is Set) {
      if (a.length != b.length) return false;
      if (a.isEmpty) return true;
      final bList = b.toList(growable: false);
      final matched = List<bool>.filled(bList.length, false);
      for (final x in a) {
        var found = false;
        for (var i = 0; i < bList.length; i++) {
          if (!matched[i] && _deepEquals(x, bList[i])) {
            matched[i] = true;
            found = true;
            break;
          }
        }
        if (!found) return false;
      }
      return true;
    }
    return a == b;
  }

  static int _deepHash(Object? value) {
    if (value is List) {
      return Object.hashAll(value.map(_deepHash));
    }
    if (value is Map) {
      return Object.hashAllUnordered(
        value.entries.map((e) => Object.hash(e.key, _deepHash(e.value))),
      );
    }
    if (value is Set) {
      return Object.hashAllUnordered(value.map(_deepHash));
    }
    return value.hashCode;
  }

  static bool _mapEquals<K, V>(Map<K, V>? a, Map<K, V>? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) ||
          !_deepEquals(entry.value, b[entry.key])) {
        return false;
      }
    }
    return true;
  }

  static bool _listEquals<E>(List<E>? a, List<E>? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

String _disposedKey<T>(T _) =>
    throw StateError('CollectionController identity has been released');

// A section's smallest own source rank, valid for the section's
// [Node.version] and the controller's rank epoch it was read at.
final class _FirstRank {
  _FirstRank(this.version, this.epoch, this.rank);

  int version;
  int epoch;
  int rank;
}

// Builds grouped sections from items in local sort order, one grouping
// level at a time, in bounded [step]s (synchronous rebuilds run it to the
// end; sliced rebuilds yield between steps).
//
// Groups of an option with a `sortOption` are ordered by it, and groups it
// ties by their first item in [items] (display) order; other groups keep
// their first appearance in source order ([source] when the items are
// sorted, otherwise the order of [items]). Items with no key at a level
// stay at that level as direct items. Multi-value options put an item in
// each of its groups. [declared] sections exist even without items;
// those that hold none follow their siblings, in declaration order.
final class _GroupBuild<T> {
  _GroupBuild({
    required this.items,
    required this.options,
    required this.keyOf,
    required this.source,
    required this.include,
    required this.expansion,
    this.declared = const [],
  }) : root = _GroupedRoot<T>(
         keyOf: keyOf,
         levels: options,
         expansion: NodeExpansion(expansion, .root),
       ),
       _expansions = [
         for (final option in options)
           CollectionController._groupExpansion(expansion, option),
       ] {
    final n = items.length;
    _indices = List<int>.generate(n, (i) => i);
    _at = List<Node<T>>.filled(n, root);
    if (options.isEmpty) _level = options.length;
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

  // Declared sections' group values, in declaration order.
  final List<List<Object?>> declared;

  // The collection's record of open groups.
  final ExpansionState expansion;

  // How the groups of each level read [expansion].
  final List<NodeExpansion> _expansions;

  // The structure being built.
  final Node<T> root;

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
          id: _idFor(parent, option, key),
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

  static String _idFor(
    Node<Object?> parent,
    GroupOption<Object?, dynamic> option,
    String key,
  ) => CollectionController._childId(parent, option, key);

  // Sets each bucket's [_Bucket.first] to the source position of its first
  // item, scanning [source] only until every bucket is seen (instead of a
  // rank lookup per placed item).
  void _markFirstAppearances(List<T> source) {
    var unseen = 0;
    for (final children in _buckets.values) {
      unseen += children.length;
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
          if (bucket != null && bucket.first < 0) {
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
        final child = node.child(_idFor(node, option, key));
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

  // Adds a bucket without items for each declared section at this level
  // that no item entered (placed by the level's group sort, else after
  // the others in declaration order).
  void _seedDeclared(GroupOption<T, dynamic> option) {
    for (final values in declared) {
      if (values.length <= _level) continue;
      var parent = root;
      for (var i = 0; i < _level; i++) {
        final key = options[i].groupKeyForValue(values[i]);
        final child = key == null
            ? null
            : parent.child(_idFor(parent, options[i], key));
        if (child == null) break;
        parent = child;
      }
      if (parent.depth != _level) continue;
      final key = option.groupKeyForValue(values[_level]);
      if (key == null) continue;
      final children = _buckets[parent] ??= {};
      children.putIfAbsent(
        key,
        () => _Bucket<T>.seeded(
          Node<T>(
            id: _idFor(parent, option, key),
            keyOf: keyOf,
            extra: option,
            expansion: _expansions[_level],
            sectionValue: values[_level],
          ),
          values[_level],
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
    if (sortOption == null && source != null) _markFirstAppearances(source);
    if (declared.isNotEmpty) _seedDeclared(option);
    for (final MapEntry(key: parent, value: children) in _buckets.entries) {
      final all = children.values;
      // With a group sort, declared sections that hold no items take their
      // place among the others by their declared value.
      var entries = [
        for (final entry in all)
          if (sortOption != null || !entry.seeded) entry,
      ];
      if (sortOption != null) {
        // Each group's value read once; ties keep the order of entry (of
        // their first items in [items]).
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
        // first of in the order of its keys, as without a sort.
        entries.sort(
          (a, b) => a.first != b.first
              ? a.first.compareTo(b.first)
              : a.firstKey.compareTo(b.firstKey),
        );
      }
      if (entries.length != all.length) {
        entries.addAll([
          for (final entry in all)
            if (entry.seeded) entry,
        ]);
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

// The root of a grouped structure: it records the grouping it was built
// with, so the structure states its own shape (O(1) to read) whatever
// sections it holds (a first section without sub-sections, seeded empty
// ones) and whatever the group manager holds while a sliced rebuild runs.
final class _GroupedRoot<T> extends Node<T> {
  _GroupedRoot({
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
}

// One group being built by [_GroupBuild].
final class _Bucket<T> {
  _Bucket(this.node, T sample, {this.hasValue = false, this.value})
    : _sample = sample,
      seeded = false;

  // A declared section no item entered, of the group [value].
  _Bucket.seeded(this.node, this.value)
    : _sample = null,
      seeded = true,
      hasValue = true;

  final Node<T> node;

  // Whether it was declared and no item entered it.
  final bool seeded;

  // Whether [value] holds the bucket's explicit group value (seeded or
  // multi-value).
  final bool hasValue;

  // The explicit group value when [hasValue] is true.
  final Object? value;

  // Source position of its first item (-1 until known).
  int first = -1;

  // Where its key is among its first item's keys at its level (a
  // multi-value option gives an item several): sections an item is the
  // first of keep the order of its keys, as without a sort.
  int firstKey = 0;

  final Object? _sample;

  // Its first item in sort order (for the option's group sort); not for
  // [seeded] buckets.
  T get sample => _sample as T;

  // Its items when it is at the last level, in sort order.
  final List<T> items = [];
}

// Builds an item tree in bounded [step]s: indexes items by key, keeps
// filter matches with their ancestors (when [filter] is given), collects
// children by parent key, then builds sections level by level with
// siblings sorted by [sortItems]. Orphans count as roots.
final class _TreeBuild<T> {
  _TreeBuild({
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

  // Items whose parent chain loops back to them are never reached from
  // the root: reports them instead of dropping them.
  void _checkAllPlaced() {
    if (_placed == _kept.length) return;
    final placed = <String>{};
    final stack = <Node<T>>[root];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      for (final item in node) {
        placed.add(keyOf(item));
      }
      stack.addAll(node.children);
    }
    final unreachable = [
      for (final item in _kept)
        if (!placed.contains(keyOf(item))) item,
    ];
    // Following parents from an unreachable item ends in the cycle.
    final path = <String>[];
    var current = unreachable.first;
    while (true) {
      final key = keyOf(current);
      final seen = path.indexOf(key);
      if (seen >= 0) {
        path
          ..removeRange(0, seen)
          ..add(key);
        break;
      }
      path.add(key);
      final parent = parentKeyOf(current);
      // By presence: a nullable T's null item reads as null.
      if (parent == null || !_byKey.containsKey(parent)) break;
      current = _byKey[parent] as T;
    }
    throw ArgumentError(
      'Item tree has a parent cycle: ${path.join(' -> ')} '
          '(items unreachable from the root: ${unreachable.length})',
      'parentKeyOf',
    );
  }
}
