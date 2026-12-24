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
import '../structure/item_forest.dart';
import '../structure/node.dart';
import '../utils/list_utils.dart';
import 'collection_overlay.dart';
import 'collection_stream.dart';
import 'row_walk.dart';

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

/// Signature of the listeners of [CollectionController.addKeyListener]: the
/// item that was keyed [oldKey] is keyed [newKey] from now on.
typedef KeyChangeListener = void Function(String oldKey, String newKey);

/// The items given to a [CollectionController] and the ones nested in them, as
/// [CollectionController.flatten] tells them.
typedef CollectionFlatItems<T> = ({
  /// Each item given, followed by the ones nested in it.
  Iterable<T> items,

  /// The key of the stored item that a new one goes before, by the key of the
  /// new one. One that is not in here goes after all that are stored.
  Map<String, String> nextOf,

  /// Whether an item that is stored is nested in another one than before.
  bool movesStored,
});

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
  /// - [keyOf] - The unique key of an item (required). Read often: it has to
  ///   answer the same whenever it is asked for an item, and not throw.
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
    _isOutdated = true;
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

  // Whether the structure is not the one of the current queries and settings:
  // the rebuild for them runs in slices, or threw.
  bool _isOutdated = false;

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
  /// by its item key; [setExpanded] opens and closes it).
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
    _isOutdated = true;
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
    return parentKeyOf(item) ??
        (_loadedParents.isEmpty ? null : _loadedParents[keyOf(item)]);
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
    if (root.multiValue) return null;
    Node<T> node = root;
    for (final option in root.levels) {
      if (!node.hasChildren) break;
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

  /// Selects the items the filters let through, next to the ones selected
  /// before; with [where] only those it accepts (the rows that are not
  /// disabled, say).
  ///
  /// An item that comes later is not selected. For every row of the query,
  /// loaded or not, see [SelectionManager.selectAllExcept].
  ///
  /// Without a [where], and while the filters let every item through, this
  /// reads no item.
  void selectAll({bool Function(T item)? where, Object? scope}) {
    _requireOpen();
    if (_parentKeyOf == null && _localFilterTest == null && !isRebuilding) {
      _selection.selectHeld(
        _heldItems,
        except: [
          if (where != null)
            for (final item in _items)
              if (!where(item)) keyOf(item),
        ],
        scope: scope,
      );
    } else {
      _selection.selectAll([
        for (final item in items)
          if (where?.call(item) ?? true) keyOf(item),
      ], scope: scope);
    }
  }

  // For the selection, which keeps "every item held but these" as these.
  Map<String, T> _heldItems() => _itemIndex;

  /// The keys of the items held that [scope] of the [selection] does not
  /// select, where it keeps those instead of the selected ones; `null` where
  /// it keeps the selected keys ([SelectionManager.allSelectedIn]).
  ///
  /// After [selectAll] the keys left out are the few. A view of the items
  /// (a table) takes its selection from them without a key per row.
  Set<String>? keysLeftOut({Object? scope}) =>
      _selection.keysLeftOutOf(_heldItems, scope: scope);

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

  // How far apart neighbours are ranked: an item that goes between two takes a
  // rank between theirs, and no stored item needs another one.
  static const int _rankStep = 1 << 16;

  // The rank of the next item appended.
  int _nextSequence = 0;

  // The lowest rank given.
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
    if (filtersChanged) _selection.queryChanged();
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
          // Follows the item change that made it, unless a source move that
          // left every item at its index in its section did ([move]).
          CollectionSectionMoved()
              when list.every((c) => c is CollectionSectionMoved) =>
            CollectionRebuildCause.moved,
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

  // What loads the pages of the edges and those of the children of the nodes,
  // by the id of their state ([_stateIdOf] for a node).
  final Map<String, CollectionPaginationAdapter<T>> _edgeAdapters = {};
  final Map<String, CollectionPaginationAdapter<T>> _nodeAdapters = {};

  // Edges and nodes reset by a refresh whose first page has not replaced
  // their items yet (it is in flight or failed): their next load starts
  // from the first page and must replace what they hold.
  final Set<String> _staleIds = {};

  /// Read-only live source order, independent of filtering/grouping.
  List<T> get sourceItems => UnmodifiableListView(_items);

  /// The items shown, in display order: the [items] without those of collapsed
  /// sections and branches.
  Iterable<T> get visibleItems =>
      _isDisposed ? const [] : WalkedItems(this, _root, all: false);

  /// The items in [section] and everything below it, in display order, those of
  /// collapsed sections and branches as well.
  @internal
  Iterable<T> itemsIn(Node<T> section) =>
      section.hasChildren || structureIsGroupedTree
      ? WalkedItems(this, section, all: true)
      : section;

  /// The item tree that [section] of a grouped tree ([isGroupedTree]) shows. An
  /// item whose parent is not in the section shows as a root.
  @internal
  ItemForest forestOf(Node<T> section) => ItemForest(section.length, (index) {
    final parent = parentKeyOf(section.at(index));
    return parent == null ? -1 : section.indexOfKey(parent);
  });

  /// Whether the item with children at [index] of [section] of a grouped tree
  /// is open, at its [level] in the [forestOf] the section, or was by the
  /// [earlier] record.
  @internal
  bool isOpenIn(
    Node<T> section,
    int index,
    int level, {
    ExpansionState? earlier,
  }) => (earlier ?? _expansion).isBranchExpanded(
    section.keyOf(section.at(index)),
    () => (groups: section.depth, branches: level + 1),
  );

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

  // [_prepare] for what is given to this collection: [input], and what is
  // nested in it.
  Map<String, T> _prepareGiven(
    Iterable<T> input, {
    bool replaceDuplicates = true,
    bool replaces = false,
  }) {
    _requireOpen();
    if (flatten != null && _items.isEmpty) onReplacing?.call();
    return _prepare(
      _flatten(input, replaces: replaces),
      replaceDuplicates: replaceDuplicates,
    );
  }

  // The key of the stored item that each new one of the items given last goes
  // before. The others go after all.
  Map<String, String> _nextOf = const {};

  // Whether an item that is stored was nested in another one since the
  // structure was built, which then does not say where the item is.
  bool _isNestedAnew = false;

  Iterable<T> _flatten(Iterable<T> input, {required bool replaces}) {
    final given = flatten?.call(input, replaces: replaces);
    _nextOf = given?.nextOf ?? const {};
    if (given == null) return input;
    _isNestedAnew |= given.movesStored;
    return given.items;
  }

  // Runs [store], which stores [item], and stores what is nested in it.
  void _withNested(T item, void Function() store) {
    final nested = flatten == null
        ? const <Never>[]
        : _flatten([item], replaces: false).skip(1).toList();
    if (nested.isEmpty) return store();
    batch(() {
      store();
      _applyDiff(_lay(_prepare(nested)), const {});
    });
  }

  /// What to store for the items given to this collection, when they hold
  /// others.
  ///
  /// An owner of such items sets it, and says with `parentKeyOf` ([setTree])
  /// where they were nested. It is asked before the keys are read, whatever
  /// brings the items: a call, a page or a stream. With `replaces` they take
  /// the place of all that is stored. [setTree] does not ask for the items it
  /// reads again.
  CollectionFlatItems<T> Function(Iterable<T> items, {required bool replaces})?
  flatten;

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

  // Calls [onReplacing] before others take the place of the stored items.
  bool _readsAnew() {
    final readsAnew = onReplacing?.call() ?? false;
    if (readsAnew) _isOutdated = true;
    return readsAnew;
  }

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

  void _commitItems(
    List<T> next,
    CollectionRebuildCause cause, {
    bool keepSelection = false,
  }) {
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
      ranks[key] = index * _rankStep;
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
    final removed = {
      for (final MapEntry(:key, value: item) in _itemIndex.entries)
        if (!keys.containsKey(key)) key: item,
    };
    final previousIndex = _itemIndex;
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
    _ranked();
    _cachedFilteredItems = filtered;
    _root = root;
    _structureBuilt();
    _dataVersion++;
    final superseded = _slicedVersion != null;
    if (superseded) {
      _rebuildVersion++;
      _slicedVersion = null;
    }
    if (_loadedParents.isNotEmpty) removed.keys.forEach(_loadedParents.remove);
    _selection
      ..itemsJoined(
        _heldItems,
        keys.keys.where((key) => !previousIndex.containsKey(key)),
      )
      ..itemsLeft(_heldItems, removed, keep: keepSelection);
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
  /// patch cannot keep a rebuild's structure (as for [insertInSection]).
  bool insert(int index, T item) {
    _requireOpen();
    RangeError.checkValueInInterval(index, 0, _items.length, 'index');
    final key = _prepareSingle(item);
    if (_itemIndex.containsKey(key)) return false;
    final laid = _layOne(key, item);
    if (laid == null) return false;
    _withNested(item, () {
      if (_patchInsert(laid.item, at: index)) return;
      _commitItems([..._items]..insert(index, laid.item), .added);
    });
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
  /// neighbors' ([sourceRankOf]); without one between them, a few items around
  /// it are ranked anew (ranks keep their order). Rebuilt when a patch cannot
  /// keep a rebuild's structure (remote filters or sorts, declared sections it
  /// would reorder). An unsorted group the item now appears first in moves
  /// among its siblings.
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
    _withNested(item, () => _insertInSection(nodeId, index, laid.item));
    return true;
  }

  void _insertInSection(String nodeId, int index, T item) {
    final place = _placesOf(item).first;
    final node = _nodeAtPlace(place);
    final id = place.lastOrNull ?? _root.id;
    if (id != nodeId) {
      throw ArgumentError.value(nodeId, 'nodeId', 'the item belongs in $id');
    }
    RangeError.checkValueInInterval(index, 0, node?.length ?? 0, 'index');
    if (node == null || index == node.length) return _append(item);
    final position = _sourceIndexOf(node.at(index));
    if (!_patchInsert(item, at: position)) {
      _commitItems([..._items]..insert(position, item), .added);
    }
  }

  // A free source rank for an item that goes at [position] of the source
  // list (before the item there), between the ranks of its neighbours. Without
  // one, the items around it are ranked anew: the fewest that can get ranks as
  // far apart as they are many, so that the next inserts there find room. The
  // cost of many inserts at one place grows with the logarithm of their number.
  //
  // With [skip], the source list holds at that index an item that is not
  // counted (one that moves there: [_patchMove]); [position] counts the
  // others.
  int _rankBefore(int position, {int skip = -1}) {
    final length = skip < 0 ? _items.length : _items.length - 1;
    String keyAt(int index) =>
        keyOf(_items[skip < 0 || index < skip ? index : index + 1]);
    int rankAt(int index) => _sequence[keyAt(index)]!;
    var low = position;
    var high = position;
    while (true) {
      final count = high - low + 1;
      final before = low == 0 ? null : rankAt(low - 1);
      final after = high == length ? null : rankAt(high);
      var step = _rankStep;
      if (before != null && after != null) {
        step = (after - before) ~/ (count + 1);
        if (step < count) {
          low = math.max(low - count, 0);
          high = math.min(high + count, length);
          continue;
        }
      }
      final first = before != null
          ? before + step
          : after != null
          ? after - count * step
          : 0;
      if (count > 1) {
        // Stored items take new ranks: no kept first rank holds.
        _rankEpoch++;
        for (var i = low; i < high; i++) {
          final place = i < position ? i - low : i - low + 1;
          _sequence[keyAt(i)] = first + place * step;
        }
      }
      _firstSequence = math.min(_firstSequence, first);
      _nextSequence = math.max(_nextSequence, first + count * step);
      return first + (position - low) * step;
    }
  }

  // Free source ranks for items that go before the source positions [places],
  // which ascend; null when there are too few between the ones there.
  List<int>? _ranksBefore(List<int> places) {
    final last = _items.length;
    if (places.length == 1 && places.single < last) {
      return [_rankBefore(places.single)];
    }
    int rankAt(int index) => _sequence[keyOf(_items[index])]!;
    final ranks = <int>[];
    while (ranks.length < places.length) {
      final place = places[ranks.length];
      final count = places
          .skip(ranks.length)
          .takeWhile((p) => p == place)
          .length;
      var step = _rankStep;
      final int first;
      if (place == last) {
        first = _nextSequence;
      } else if (place == 0) {
        first = _firstSequence - count * step;
      } else {
        final previous = rankAt(place - 1);
        step = (rankAt(place) - previous) ~/ (count + 1);
        if (step == 0) return null;
        first = previous + step;
      }
      for (var i = 0; i < count; i++) {
        ranks.add(first + i * step);
      }
    }
    return ranks;
  }

  /// Prepends new [items] (skipping existing keys) before existing source
  /// items and returns how many were added.
  ///
  /// Patched in place like [insert]; from a quarter as many as are stored on,
  /// the structure is rebuilt instead.
  int prependAll(Iterable<T> items) {
    final fresh = _layNew(items).values.toList();
    _prepend(fresh);
    return fresh.length;
  }

  void _prepend(List<T> fresh) {
    if (fresh.isEmpty && !_isNestedAnew || _patchPrepend(fresh)) return;
    _commitItems([...fresh, ..._items], .added);
  }

  /// Moves a source-order item to its final index after removal.
  ///
  /// Patched in place like [remove] and [insert]: the item leaves its section
  /// or branch and joins it again at the place its new source rank gives
  /// it (O(log n) to find it, plus the shift of the source list),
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
  // moves within its sections (and the sorted items) to where that rank
  // puts it, shifting only the items in between, O(|to - from|) plus the
  // sections' moves. Returns false, changing nothing, when a rebuild is
  // needed.
  bool _patchMove(int from, int to) {
    if (!_canPatch) return false;
    final item = _items[from];
    final key = keyOf(item);
    final rank = _sequence[key]!;
    final shown = _shownIn(item);
    if (shown == null) return false;
    // The unsorted groups above it, with their first ranks: they go in the
    // order of their first-appearing items, which it may stop or start
    // being.
    final ranks = LinkedHashMap<Node<T>, int>.identity();
    if (!isTree) {
      for (final (node, _) in shown) {
        _readFirstRanks(node, ranks);
      }
    }
    final sorted = _sortedItems;
    final sortedIndex = sorted == null
        ? -1
        : _sortedIndexOf((i) => sorted[i], sorted.length, item);
    int appended() {
      final rank = _nextSequence;
      _nextSequence += _rankStep;
      return rank;
    }

    int put(int from, int to) {
      moveWithin(_items, from, to, item);
      _rankEpoch++;
      if (_positionsReady) {
        for (var i = math.min(from, to); i <= math.max(from, to); i++) {
          _positions[keyOf(_items[i])] = i;
        }
      }
      return _sequence[key] = to == _items.length - 1
          ? appended()
          : _rankBefore(to, skip: to);
    }

    final moved = put(from, to);
    final edit = _Edit<T>();
    for (final (node, index) in shown) {
      edit.stay(node, index, item, item);
    }
    final _Orders<T> orders;
    try {
      orders = _sortedOrdersAfter(edit);
    } catch (_) {
      put(to, from);
      rethrow;
    }
    if (sorted != null) {
      if (sortedIndex < 0) {
        _sortedItems = null;
      } else {
        moveWithin(
          sorted,
          sortedIndex,
          _movedIndex((i) => sorted[i], sorted.length, sortedIndex, item),
          item,
        );
      }
    }
    final changes = <CollectionChange>[];
    for (final (node, index) in shown) {
      final at = _movedIndex(node.at, node.length, index, item);
      if (at != index) {
        node.moveUnique(index, at, item);
        changes
          ..add(CollectionItemRemoved.inSection(node, index, key, item))
          ..add(CollectionItemInserted.inSection(node, at, item, isNew: false));
      }
    }
    // The sections it was the first of, and those it is the first of now. The
    // ranks around it can be other ones than before ([_rankBefore]).
    final settled = _settle(orders, [
      for (final MapEntry(key: section, value: first) in ranks.entries)
        if (first == rank || moved == _firstRank(section)) section,
    ]);
    _commitPatch(
      settled == null
          ? const [CollectionRebuilt(cause: CollectionRebuildCause.moved)]
          : [...changes, ...settled],
    );
    return true;
  }

  // Puts the stored items in the order of [next], which differs from theirs
  // only in where the ones with the [moved] keys are. One edit, whatever their
  // number: it reads each section once, and those that are out of order now
  // take their moved items out and merge them in again. Returns false, changing
  // nothing, when a rebuild is needed.
  bool _patchOrder(List<T> next, Set<String> moved) {
    if (!_canPatch) return false;
    final ranked = _Edit<T>();
    void find(Node<T> node) {
      for (var i = 0; i < node.length; i++) {
        final item = node.at(i);
        if (moved.contains(keyOf(item))) ranked.stay(node, i, item, item);
      }
      node.children.forEach(find);
    }

    find(_root);
    final ranks = _sequence;
    _sequence = {
      for (final (i, item) in next.indexed) keyOf(item): i * _rankStep,
    };
    final edit = _Edit<T>();
    final _Orders<T> orders;
    try {
      ranked.staying.forEach((node, items) {
        final place = [
          for (final section in _sectionsUpFrom(node).reversed) section.id,
        ];
        edit.reordered.add(place);
        if (items.every((e) => _fitsAt(node.at, node.length, e.$1, e.$2))) {
          return;
        }
        for (final (index, item, _) in items) {
          edit
            ..leave(node, index, item)
            ..join(place, item);
        }
      });
      _checkOrder(edit);
      orders = _sortedOrdersAfter(ranked);
      if (_sortedItems case final sorted?) {
        final again = <T>[];
        sorted.removeWhere((item) {
          if (!moved.contains(keyOf(item))) return false;
          again.add(item);
          return true;
        });
        mergeOrdered(sorted, _sortBySection(again), _sectionCompare);
      }
    } catch (_) {
      _sequence = ranks;
      _sortedItems = null;
      rethrow;
    }
    _items.setAll(0, next);
    _ranked();
    final changes = _applyEdit(edit, orders, const {}, isNew: (_) => false);
    _commitPatch(
      changes ?? const [CollectionRebuilt(cause: CollectionRebuildCause.moved)],
    );
    return true;
  }

  // The items took ranks of their own, in steps from zero.
  void _ranked() {
    _rankEpoch++;
    _nextSequence = _items.length * _rankStep;
    _firstSequence = 0;
    _positions.clear();
    _positionsReady = false;
  }

  /// Atomically replaces source order; last duplicate identity wins.
  ///
  /// An item that is no longer there is no longer selected, unless the
  /// [selection] keeps it itself ([SelectionManager.select]). With
  /// [keepSelection] it keeps every selected item: for [items] that answer
  /// another question than the ones before (a search on the server), where a
  /// missing item was not deleted.
  void replaceAll(Iterable<T> items, {bool keepSelection = false}) {
    _requireOpen();
    _readsAnew();
    _commitItems(
      _lay(
        _prepareGiven(items, replaces: true),
        replaces: true,
      ).values.toList(),
      .replaced,
      keepSelection: keepSelection,
    );
    _answered = _asked;
  }

  // What the server was asked last: its filters and its sorts.
  (int?, int?) get _asked => (_lastRemoteFilterState, _lastRemoteSortState);

  // The question the items held answer.
  (int?, int?) _answered = (null, null);

  /// Applies removals and keyed upserts in one coherent notification.
  ///
  /// An item that is the very object held already counts as unchanged, as the
  /// same widget does for Flutter. Tell of one that was changed in place with
  /// [update].
  ///
  /// When a callback throws on an item (a filter, a sort, a group value or a
  /// group sort), nothing changes.
  void applyDiff({
    Iterable<T> upserts = const [],
    Iterable<String> removals = const [],
  }) {
    final prepared = _prepareGiven(upserts);
    final removeKeys = removals.toSet();
    _requireOpen();
    // An item that is removed and comes back begins anew.
    final anew = {...removeKeys.where(prepared.containsKey)};
    final laid = _lay(
      anew.isEmpty
          ? prepared
          : ({...prepared}..removeWhere((key, _) => anew.contains(key))),
    );
    _deleting(
      removeKeys,
      () => _applyDiff(
        anew.isEmpty
            ? laid
            : {
                for (final MapEntry(:key, value: item) in prepared.entries)
                  if (anew.contains(key))
                    key: item
                  else if (laid.containsKey(key))
                    key: laid[key] as T,
              },
        removeKeys,
      ),
    );
  }

  // Applies [upserts] and [removals], by key, with one notification. Returns
  // how many of the items are new.
  int _applyDiff(Map<String, T> upserts, Set<String> removals) {
    _requireOpen();
    final removed = [
      for (final key in removals)
        if (_itemIndex.containsKey(key)) _itemIndex[key] as T,
    ];
    final fresh = <T>[];
    final updates = <(T, T)>[];
    var reenters = false;
    for (final MapEntry(:key, value: item) in upserts.entries) {
      if (!_itemIndex.containsKey(key)) {
        fresh.add(item);
      } else if (removals.contains(key)) {
        // Comes back as the last item: leave it to a rebuild.
        reenters = true;
        fresh.add(item);
      } else if (_itemIndex[key] as T case final stored
          when !identical(stored, item)) {
        updates.add((stored, item));
      }
    }
    if (removed.isEmpty && fresh.isEmpty && updates.isEmpty && !_isNestedAnew) {
      return 0;
    }
    final (added, at) = _placed(fresh);
    if (!reenters &&
        _patchMany(removed: removed, updates: updates, added: added, at: at)) {
      return fresh.length;
    }
    final changed = {
      for (final (_, item) in updates) _positionOf(keyOf(item))!: item,
    };
    final gone = {for (final item in removed) _positionOf(keyOf(item))!};
    final next = <T>[];
    var joined = 0;
    for (var i = 0; i < _items.length; i++) {
      while (at != null && joined < at.length && at[joined] == i) {
        next.add(added[joined++]);
      }
      if (gone.contains(i)) continue;
      next.add(changed.containsKey(i) ? changed[i] as T : _items[i]);
    }
    next.addAll(added.skip(joined));
    _commitItems(
      next,
      upserts.keys.every(_itemIndex.containsKey)
          ? removed.isEmpty
                ? .updated
                : .removed
          : .added,
    );
    return fresh.length;
  }

  // The new items [fresh] in source order, and the source position each is put
  // before: null when all go after the ones there.
  (List<T>, List<int>?) _placed(List<T> fresh) {
    if (_nextOf.isEmpty) return (fresh, null);
    final places = [
      for (final item in fresh)
        switch (_nextOf[keyOf(item)]) {
          final next? when _itemIndex.containsKey(next) => sourceIndexOf(next),
          _ => _items.length,
        },
    ];
    final order = List<int>.generate(fresh.length, (i) => i)
      ..sort((a, b) => places[a] == places[b] ? a - b : places[a] - places[b]);
    return (
      [for (final i in order) fresh[i]],
      [for (final i in order) places[i]],
    );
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
  /// For one that a filter hides, and a group that is not loaded, returns what
  /// it is once it shows. For an item that is not loaded, returns what
  /// [setExpanded] or [restoreState] decided for it, else `false`. Where an
  /// item has the id of a group as its key, [nodeId] names the group, as in
  /// [setExpanded].
  bool isExpanded(String nodeId) {
    if (nodeId == _root.id && !_itemIndex.containsKey(nodeId)) return true;
    if (_namesBranch(nodeId)) return isBranchExpanded(nodeId);
    if (_groupAt(nodeId) case final node?) return node.isExpanded;
    if (!isGroupId(nodeId)) return false;
    final optionIds = groupOptionsOf(nodeId);
    final option = _group?[optionIds.last];
    return option == null
        ? _expansion.groupChoice(nodeId) ?? false
        : _groupExpansion(
            _expansion,
            option,
          ).isExpanded(nodeId, optionIds.length);
  }

  /// Whether the item [key] of an item tree or grouped tree shows its
  /// children; in a grouped tree ([isGroupedTree]) those in the group
  /// [section], by default the first group that holds the item. An item in
  /// several groups can start open in one and closed in another, where it has
  /// another level.
  ///
  /// For an item that a filter hides, or without children, returns what it is
  /// once they show. For a [key] that is not loaded, returns what was decided
  /// for it, else `false`.
  bool isBranchExpanded(String key, {Node<T>? section}) {
    if (_branchAt(key) case final node?) return node.isExpanded;
    final item = _itemIndex[key];
    if (item == null || _parentKeyOf == null) {
      return _expansion.branchChoice(key) ?? false;
    }
    return _expansion.isBranchExpanded(key, () {
      final holder = structureIsGroupedTree
          ? section ?? _sectionHolding(key)
          : null;
      return holder == null
          ? _levelsOf(item)
          : (
              groups: holder.depth,
              branches: _parentsIn(holder, key).length + 1,
            );
    }, inFilter: false);
  }

  // The groups around [item] while no filter hides it, and its level among the
  // items there; of several places the first.
  ({int groups, int branches}) _levelsOf(T item) {
    final place = groupPathOf(item);
    bool isThere(T other) =>
        isTree ||
        _placesOf(other).any((path) => path.lastOrNull == place.lastOrNull);
    final above = _ancestorsOf(
      item,
      (key) => switch (_stored(key)) {
        final found? when isThere(found.$1) => found,
        _ => null,
      },
    );
    // A parent cycle in a group shows from a root.
    return (groups: place.length, branches: (above?.length ?? 0) + 1);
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
    final forest = forestOf(section);
    return [
      for (
        var i = forest.parentOf(section.indexOfKey(key));
        i >= 0;
        i = forest.parentOf(i)
      )
        section.keyOf(section.at(i)),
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
    final before = _expansion.copy();
    change();
    if (_isShownOpenAsIn(before)) return;
    _notify(const [CollectionRebuilt(cause: .expansion)]);
  }

  // Whether every group and branch of the structure shown is open or closed as
  // [before] has it.
  bool _isShownOpenAsIn(ExpansionState before) {
    final isGroupedTree = structureIsGroupedTree;
    for (final node in _root.descendants()) {
      if (!node.isExpandedAsIn(before)) return false;
      if (!isGroupedTree) continue;
      final forest = forestOf(node);
      final walk = forest.walk();
      while (walk.moveNext()) {
        final ItemForestWalk(:index, :level) = walk;
        if (forest.hasChildren(index) &&
            isOpenIn(node, index, level) !=
                isOpenIn(node, index, level, earlier: before)) {
          return false;
        }
      }
    }
    return true;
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
    for (final adapter in _edgeAdapters.values.followedBy(
      _nodeAdapters.values,
    )) {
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

  /// The state of the pages of each edge, by [PaginationEdge.id]: those of the
  /// collection, such as [PaginationEdge.trailing], and the one of each node
  /// whose children load, [PaginationEdge.node].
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

  /// The items the filters let through, in display order.
  ///
  /// Those of collapsed sections and branches count as well ([visibleItems]
  /// leaves them out). The items of the sections come before those without a
  /// group, and the children of an item in a tree right after it. With a
  /// multi-value group option an item shown in several sections is listed once
  /// per section (so is [length]).
  ///
  /// Reads the items as they are asked for and copies none: `items.first` does
  /// not read the others. As with a [List], changing the collection while an
  /// iteration runs throws a [ConcurrentModificationError]; iterate over
  /// `items.toList()` to change it on the way.
  Iterable<T> get items => itemsIn(_root);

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
    _answered = _asked;
    _sort?.addChangeListener(_onSortChanged);
    _group?.addChangeListener(_onGroupChanged);
    _selection.addChangeListener(notifyChanged);
    _pagination.addChangeListener(_onPaginationChanged);
  }

  // Hinted keys the current tree structure was built with.
  Set<String> _builtHints = const {};

  static String _stateIdOf(String nodeId) => PaginationEdge.node(nodeId).id;

  // Whether a paging hint says that the node with [nodeId] has more children.
  bool _isHinted(String nodeId) => _pagination.hasHint(_stateIdOf(nodeId));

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
      _selection.queryChanged();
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
        _isOutdated = false;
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
    _isOutdated = true;
    final sort = _sort;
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
          for (var i = 0; i < node.length; i++) _sequence[keyOf(node.at(i))]!,
        ];
        final order = List<int>.generate(node.length, (i) => i)
          ..sort((a, b) => ranks[a] - ranks[b]);
        final byRank = [for (final i in order) node.at(i)];
        sorted[node] = sort == null ? byRank : sort.sort(byRank);
      }
    }
    // Sections that tie under their group sort follow their new first items.
    final orders = _sortedOrders({
      for (final MapEntry(key: node, value: items) in sorted.entries)
        node: items.isEmpty ? null : (items.first,),
    });
    sorted.forEach((node, items) => node.reorderUnique(items));
    _settle(orders);
    _isOutdated = false;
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
    _withNested(item, () => _append(laid.item));
    return true;
  }

  void _append(T item) {
    if (!_patchInsert(item)) _commitItems([..._items, item], .added);
  }

  /// Adds multiple items to the collection.
  int addAll(Iterable<T> items) => _applyDiff(_layNew(items), const {});

  // Those of [items] that are not stored yet, as they are to be stored.
  Map<String, T> _layNew(Iterable<T> items) {
    final prepared = _prepareGiven(
      // What is nested in one that is not stored is not stored either.
      flatten == null || _items.isEmpty
          ? items
          : items.where((item) => !_itemIndex.containsKey(keyOf(item))),
      replaceDuplicates: false,
    );
    if (_items.isNotEmpty) {
      prepared.removeWhere((key, _) => _itemIndex.containsKey(key));
    }
    return _lay(prepared);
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

  // An item that [edit] deletes takes along its tick, but for one the app gave
  // to the selection, and what is laid over it. After an edit that throws
  // nothing is deleted.
  R _deleting<R>(Set<String> keys, R Function() edit) {
    if (_selection.isEmpty && overlay == null) return edit();
    final tells = keys.any(_itemIndex.containsKey);
    return batch(() {
      final result = edit();
      _selection.itemsDeleted([
        for (final key in keys)
          if (!_itemIndex.containsKey(key)) key,
      ], notify: !tells);
      overlay?.removed(keys);
      return result;
    });
  }

  /// Removes an item by key, and [key] from the [selection] unless it was
  /// selected together with its item ([SelectionManager.select]).
  T? remove(String key) {
    _requireOpen();
    return _deleting({key}, () => _remove(key));
  }

  T? _remove(String key) {
    final index = _positionOf(key);
    if (index == null) return null;
    final item = _items[index];
    if (_patchRemove(item)) return item;
    final next = [..._items]..removeAt(index);
    _commitItems(next, .removed);
    return item;
  }

  /// Replaces the item with [key] by `updater(item)`; does nothing when
  /// [key] is absent. An [updater] that changes the item in place returns it.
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
    final laid = _layOne(key, newItem);
    if (laid == null) return;
    _withNested(newItem, () => _replace(index, laid.item));
  }

  void _replace(int index, T item) {
    if (_patchReplace(_items[index], item)) return;
    _commitItems([..._items]..[index] = item, .updated);
  }

  /// Puts [item] in the place of the item keyed [key], which goes on under the
  /// key of [item].
  ///
  /// For an item that was shown under a key of its own until its server gave it
  /// another. It is still the same one to all that know items by their key: it
  /// stays selected in each scope, its branch open or closed, and the
  /// [addKeyListener] listeners are told, such as the steps of a
  /// `CollectionEdits`. An item that has the new key already gives way to it.
  ///
  /// Returns `false`, changing nothing, when no item is keyed [key].
  ///
  /// ```dart
  /// controller.add((id: 'draft-1', title: 'New'));
  /// final created = await api.create(title: 'New');
  /// controller.rekey('draft-1', created);
  /// ```
  bool rekey(String key, T item) {
    if (_tellsNewKey) {
      throw StateError('A key listener cannot give an item another key');
    }
    final newKey = _prepareSingle(item);
    if (!_itemIndex.containsKey(key)) return false;
    if (newKey == key) {
      update(key, (_) => item);
      return true;
    }
    final hasNew = _itemIndex.containsKey(newKey);
    batch(() {
      final parent = _loadedParents[key];
      final isThere = _selection.rekey(key, newKey, item, hasNew: hasNew, () {
        remove(newKey);
        final index = sourceIndexOf(key);
        remove(key);
        if (parent != null) _loadedParents[newKey] = parent;
        _expansion.renameBranch(key, newKey);
        return insert(index, item);
      });
      if (isThere) _tellNewKey(key, newKey);
    });
    return true;
  }

  // Tells all, also when one of them throws: each keeps something by the key.
  void _tellNewKey(String key, String newKey) {
    _tellsNewKey = true;
    for (final listener in [..._keyListeners]) {
      try {
        listener(key, newKey);
      } on Object catch (error, stack) {
        Zone.current.handleUncaughtError(error, stack);
      }
    }
    _tellsNewKey = false;
  }

  bool _tellsNewKey = false;

  final _keyListeners = <KeyChangeListener>[];

  /// Registers [listener] to be called when an item goes on under another key
  /// ([rekey]), before the listeners of the change hear of it.
  ///
  /// It cannot call [rekey]: the listeners after it do not know the key yet
  /// that it would change.
  ///
  /// Whoever keeps something by the key of an item keeps it by the new one from
  /// then on. The same listener can be added more than once, and is then called
  /// once per registration.
  ///
  /// See also:
  ///
  ///  * [removeKeyListener], which stops calling [listener].
  void addKeyListener(KeyChangeListener listener) {
    if (_isDisposed) throw StateError('Owner has been disposed');
    _keyListeners.add(listener);
  }

  /// Removes one registration of a [listener] added with [addKeyListener], if
  /// there is one. May be called after [dispose].
  void removeKeyListener(KeyChangeListener listener) =>
      _keyListeners.remove(listener);

  /// Clears all items from the collection.
  ///
  /// They are no longer selected, unless the [selection] keeps an item itself
  /// ([SelectionManager.select]). What else it selects stays.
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
    if (flatten != null) {
      final isNew = !_itemIndex.containsKey(key);
      upsertAll([item]);
      return isNew && _itemIndex.containsKey(key);
    }
    final laid = _layOne(key, item);
    return laid != null && _upsert(key, laid.item);
  }

  bool _upsert(String key, T item) {
    final index = _positionOf(key);
    if (index != null) {
      _replace(index, item);
      return false;
    }
    _append(item);
    return true;
  }

  /// Adds or updates multiple items in the collection.
  ///
  /// For each item, if an item with the same key exists, it is replaced.
  /// Otherwise, the item is added. When a callback throws on an item (a filter,
  /// a sort, a group value or a group sort), nothing changes. The very object
  /// held already counts as unchanged, as in [applyDiff].
  ///
  /// Returns the count of newly added items (not updates).
  int upsertAll(Iterable<T> items) =>
      _applyDiff(_lay(_prepareGiven(items)), const {});

  /// Removes multiple items by their keys.
  ///
  /// Returns the list of removed items.
  List<T> removeAll(Iterable<String> keys) {
    _requireOpen();
    final removedKeys = keys.toSet();
    _requireOpen();
    return _deleting(removedKeys, () => _removeAll(removedKeys));
  }

  List<T> _removeAll(Set<String> removedKeys) {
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
    final removedKeys = {for (final item in removed) keyOf(item)};
    _deleting(removedKeys, () {
      if (!_patchRemoveMany(removed)) _commitItems(next, .removed);
    });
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
      // cannot place go in one rebuild together, not one each.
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
          if (isTree || flatten != null) {
            update(key, (_) => queuedItem);
            applied++;
            continue;
          }
          final laid = _layOne(key, queuedItem);
          if (laid == null) continue;
          final item = laid.item;
          applied++;
          if (replaced == null && _patchReplace(stored, item)) continue;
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
  bool get _edgesStale => _staleIds.any((id) => !_nodeAdapters.containsKey(id));

  // Resets the paging of every edge: once one edge's rows are stale, the
  // rows the others loaded go with them.
  void _resetEdges() {
    for (final MapEntry(key: stateId, value: adapter)
        in _edgeAdapters.entries) {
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
      for (final adapter in _edgeAdapters.values) ?adapter.handOver(),
      for (final adapter in _nodeAdapters.values) ?adapter.handOver(),
    ];
    // One change for the paging's listeners: every edge reset with the
    // first page loading (a listener that loads when nothing does never
    // sees the edge idle in between).
    final load = _pagination.batch(() {
      _pagination.resetAll(keepHints: true);
      _staleIds
        ..add(edge.id)
        ..addAll(_staleAfterReset(_nodeAdapters.keys));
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

  CollectionPaginationAdapter<T> _adapter(
    String id,
    PaginationEdge edge, {
    String? nodeId,
  }) {
    final stateId = nodeId != null ? _stateIdOf(nodeId) : id;
    return (nodeId != null ? _nodeAdapters : _edgeAdapters).putIfAbsent(
      stateId,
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
            _nodeAdapters[stateId]?.reset();
            _pagination.reset(stateId);
            return;
          }
          // Hints first, so a tree's structure shows hinted branches.
          if (response.childHints case final hints?) {
            _pagination.setHints({
              for (final MapEntry(:key, :value) in hints.entries)
                _stateIdOf(key): value,
            });
          }
          if (nodeId != null) {
            final replace =
                response.application == PageApplication.replace ||
                mode == PageApplication.replace;
            final dropped = replace ? _keysBelow(nodeId) : const <String>{};
            if (replace) {
              _staleIds.remove(stateId);
              _replacing(dropped.map(_stateIdOf));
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
              _replacing(_nodeAdapters.keys);
              _staleIds.clear();
              // A row that is missing from the answer to another question was
              // not deleted.
              replaceAll(response.items, keepSelection: _answered != _asked);
            case PageApplication.prepend:
              final additions = _lay(
                _prepareGiven(response.items, replaceDuplicates: false),
              );
              if (!additions.keys.any(_itemIndex.containsKey)) {
                _prepend(additions.values.toList());
                return;
              }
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
    if (node == null) return isTree && _isHinted(nodeId);

    if (node.children.isNotEmpty || node.isNotEmpty) return true;
    return _isHinted(nodeId);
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
    final stateId = _stateIdOf(nodeId);
    if (_dataLoader == null || !_pagination.canLoad(stateId)) return;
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
      isTree ? ids : ids.where((id) => !_nodeAdapters.containsKey(id));

  // A replacing page drops the children of the nodes with [ids]: none of them
  // is stale any more, and their paging starts again, since pages they
  // loaded meanwhile (after the refresh began) are gone. Only a first page
  // in flight is kept: it lands after the replacement.
  void _replacing(Iterable<String> ids) {
    for (final id in [...ids]) {
      _staleIds.remove(id);
      final adapter = _nodeAdapters[id];
      if (adapter == null) continue;
      if (_pagination.isLoading(id) && _pagination.getToken(id).isEmpty) {
        continue;
      }
      adapter.reset();
      _pagination.reset(id);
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
        final nestedStateId = _stateIdOf(nested.id);
        _pagination.reset(nestedStateId);
        if (_nodeAdapters[nestedStateId] case final adapter?) {
          if (adapter.handOver() case final completer?) waiting.add(completer);
          _staleIds.add(nestedStateId);
        }
      }
      final adapter = _adapter(nodeId, edge, nodeId: nodeId);
      if (adapter.handOver() case final completer?) waiting.add(completer);
      final stateId = _stateIdOf(nodeId);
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
    if (_dataLoader != null || _items.isEmpty || snapshot.inverted) {
      return snapshot;
    }
    return SelectionSnapshot.fromKeys({
      for (final key in snapshot.keys)
        if (_itemIndex.containsKey(key)) key,
    });
  }

  // ===========================================================================
  // In-place edits - Internal
  // ===========================================================================
  //
  // add, insert, remove, update and move, of one item or many, change the
  // structure in place instead of rebuilding it: an edit costs what it changes
  // and not what is stored. It leaves exactly the structure a rebuild builds.
  //
  // Every shape goes through the same steps. An item has places: the ids of the
  // nodes from the top level down to the section (or tree branch) that holds
  // it. There is one in a flat or grouped collection and in a tree, one per
  // group with a multi-value option, and none while a filter hides the item.
  // [_groupEdit] and [_treeEdit] find the places an edit takes items from and
  // puts them in, before anything changes; [_patch] then does it.

  // Whether an edit can change the structure in place now. Not one of earlier
  // queries, settings or parents, not while a query is evaluated remotely, and
  // not for declared sections on a sorted level: the ones without items go by
  // their declared value there.
  bool get _canPatch {
    if (_isOutdated || _isNestedAnew || _builtAsTree != isTree) return false;
    if (_filter?.remoteFilters.isNotEmpty ?? false) return false;
    if (_sort?.remoteSorts.isNotEmpty ?? false) return false;
    if (isTree) return _builtFiltered == (_filter?.isNotEmpty ?? false);
    // The structure is grouped as the group manager says.
    final levels = structureGrouping;
    var level = 0;
    for (final option in _group?.options ?? <GroupOption<T, dynamic>>[]) {
      if (level == levels.length || !identical(levels[level], option)) {
        return false;
      }
      level++;
    }
    return level == levels.length &&
        !(_hasDeclared && levels.any((option) => option.sortOption != null));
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
  List<String> groupPathOf(T item) => isTree ? const [] : _placesOf(item).first;

  // The places a rebuild gives [item] while no filter hides it, when the
  // collection is not a tree: one per combination of its group keys, level by
  // level, until a level gives none (the item then stays at that level).
  List<List<String>> _placesOf(T item) {
    var places = [const <String>[]];
    for (final option in _group?.options ?? <GroupOption<T, dynamic>>[]) {
      final keys = option.isMultiValue
          ? option.groupKeysFor(item)
          : [?option.groupKeyFor(item)];
      if (keys.isEmpty) break;
      places = [
        for (final place in places)
          for (final key in keys)
            [...place, groupIdOf(place.lastOrNull, option.id, key)],
      ];
    }
    return places;
  }

  // The keys of the items above [item] in the tree, topmost first, as [find]
  // finds them (by default, as they are stored); null when they form a cycle.
  List<String>? _ancestorsOf(T item, [(T,)? Function(String key)? find]) {
    final above = <String>[];
    final seen = {keyOf(item)};
    var current = item;
    while (true) {
      final parent = parentKeyOf(current);
      if (parent == null) break;
      final found = find == null ? _stored(parent) : find(parent);
      if (found == null) break;
      if (!seen.add(parent)) return null;
      above.add(parent);
      current = found.$1;
    }
    return above.reversed.toList(growable: false);
  }

  (T,)? _stored(String key) => switch (_itemIndex[key]) {
    final item? => (item,),
    null => _storesNullAt(key) ? (null as T,) : null,
  };

  // The node at [place], or null when there is none.
  Node<T>? _nodeAtPlace(List<String> place) {
    var node = _root;
    for (final id in place) {
      final child = node.child(id);
      if (child == null) return null;
      node = child;
    }
    return node;
  }

  // The nodes that show the stored [item], each with its index there: none
  // when the filter hides it. Null when it is not where it belongs (it changed
  // in place, say), which only a rebuild finds.
  List<(Node<T>, int)>? _shownIn(T item) {
    final passes = _passesLocalFilter(item);
    final shown = <(Node<T>, int)>[];
    if (isTree) {
      final place = _ancestorsOf(item);
      final node = place == null ? null : _nodeAtPlace(place);
      // A filter keeps the items above a match.
      if (!passes && !(node?.child(keyOf(item))?.isNotEmpty ?? false)) {
        return shown;
      }
      final index = node == null ? -1 : _sectionIndexOf(node, item);
      return index < 0 ? null : [(node!, index)];
    }
    if (!passes) return shown;
    for (final place in _placesOf(item)) {
      final node = _nodeAtPlace(place);
      final index = node == null ? -1 : _sectionIndexOf(node, item);
      if (index < 0) return null;
      shown.add((node!, index));
    }
    return shown;
  }

  // The first item in display order under [node] (a rebuild sorts groups
  // by it), or null when it holds none, once the nodes of [firsts] have those
  // first items of their own and the [opened] ones are below their parents.
  (T,)? _firstItemOf(
    Node<T> node,
    Map<Node<T>, (T,)?> firsts,
    _Opened<T> opened,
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
          (first == null || _sectionCompare(candidate.$1, first.$1) < 0)) {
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
  int _compareSections(
    Node<T> parent,
    GroupOption<T, dynamic> option,
    _SectionOrder<T> a,
    _SectionOrder<T> b,
  ) {
    final int result;
    if (option.sortOption case final sort?) {
      if (a.first == null || b.first == null) {
        return (a.first == null ? 1 : 0) - (b.first == null ? 1 : 0);
      }
      final byValue = sort.compare(a.value, b.value);
      result = byValue != 0
          ? byValue
          : _sectionCompare(a.first!.$1, b.first!.$1);
    } else {
      result = a.rank.compareTo(b.rank);
    }
    if (result != 0 || !option.isMultiValue || a.rank == _nextSequence) {
      return result;
    }
    final opener = a.first == null
        ? _items[_sourceIndexOfRank(a.rank)]
        : a.first!.$1;
    for (final key in option.groupKeysFor(opener)) {
      final id = _childId(parent, option, key);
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
      if (_childId(parent, option, key) == section.id) return value;
    }
    return null;
  }

  // The order of the sections on the levels with a group sort, by parent, once
  // the nodes of [firsts] have those first items of their own and the [opened]
  // ones are below their parents; only where it changes.
  //
  // It asks the group sorts, so it comes before the change it is for: one that
  // cannot read a group value throws while everything is as it was.
  _Orders<T> _sortedOrders(
    Map<Node<T>, (T,)?> firsts, [
    _Opened<T> opened = const {},
  ]) {
    final byParent = LinkedHashMap<Node<T>, Set<Node<T>>>.identity();
    void place(Node<T> section, Node<T> parent) {
      if (_isSorted(section)) {
        (byParent[parent] ??= Set.identity()).add(section);
      }
    }

    for (final node in firsts.keys.followedBy(opened.keys)) {
      for (final section in _sectionsUpFrom(node)) {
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
    final orders = _Orders<T>.identity();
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

  // Puts the sections of [sorted] in their order and the [unsorted] ones, whose
  // first ranks may have changed, where a rebuild puts them among their
  // siblings (which are in order), deepest first. Returns the moves, or null
  // when they are too many to report ([_maxReportedMoves]).
  List<CollectionChange>? _settle(
    _Orders<T> sorted, [
    Iterable<Node<T>> unsorted = const [],
  ]) {
    final byParent = LinkedHashMap<Node<T>, Set<Node<T>>>.identity();
    for (final section in unsorted) {
      if (section.parent case final parent? when parent.childCount > 1) {
        (byParent[parent] ??= Set.identity()).add(section);
      }
    }
    final orders = _Orders<T>.identity()..addAll(sorted);
    byParent.forEach((parent, moved) {
      final order = _settledOrder(
        parent,
        parent.children.toList(),
        moved,
        (section) => (
          section: section,
          rank: _firstRank(section),
          first: null,
          value: null,
        ),
      );
      if (order != null) orders[parent] = (moved: moved, order: order);
    });
    final parents = orders.keys.toList()
      ..sort((a, b) => b.depth.compareTo(a.depth));
    final moves = <CollectionChange>[];
    var reported = true;
    for (final parent in parents) {
      final (:moved, :order) = orders[parent]!;
      final siblings = parent.children.toList();
      if (moved.length > _maxReportedMoves) {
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
    _SectionOrder<T> Function(Node<T> section) read,
  ) {
    final option = moved.first.extra! as GroupOption<T, dynamic>;
    final orders = Map<Node<T>, _SectionOrder<T>>.identity();
    int compare(Node<T> a, Node<T> b) => _compareSections(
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
  // changed in place (the one at [from]), or one whose rank changed, moves
  // too.
  int _movedIndex(T Function(int index) at, int length, int from, T item) =>
      _placeIn((i) => at(i < from ? i : i + 1), length - 1, item);

  // Gives each `(index, stored, new)` of [changed] its place among the [length]
  // items read through [at] (ordered by [_sectionCompare]), one [move] at a
  // time (of the entry `i`), so the cost is the items moved past rather than
  // the whole list. Returns false, changing nothing, when several moves would
  // shift more items than [length] in all (one merge is cheaper).
  bool _moveEach(
    T Function(int index) at,
    int length,
    List<(int, T, T)> changed,
    void Function(int i, int from, int to) move,
  ) {
    if (changed.length > 1) {
      var shifts = 0;
      for (final (index, _, item) in changed) {
        shifts += (_movedIndex(at, length, index, item) - index).abs();
        if (shifts > length) return false;
      }
    }
    for (var i = 0; i < changed.length; i++) {
      final (index, stored, item) = changed[i];
      var from = index;
      if (i > 0) {
        // The items moved so far sit at their sorted places among the stored
        // ones, so the order still finds each stored item.
        from = _sortedIndexOf(at, length, stored);
        if (from < 0) {
          from = 0;
          while (!identical(at(from), stored)) {
            from++;
          }
        }
      }
      move(
        i,
        from,
        _fitsAt(at, length, from, item)
            ? from
            : _movedIndex(at, length, from, item),
      );
    }
    return true;
  }

  // Gives the [changed] items of [node], `(index, stored, new)`, their new
  // values and places, and tells [moved] where the entry `i` was and is at that
  // time. Returns false, telling nothing, when it merged them in instead.
  bool _changeIn(
    Node<T> node,
    List<(int, T, T)> changed,
    void Function(int i, int from, int to) moved,
  ) {
    if (changed.length > 1 && _fitInPlace(node, changed)) {
      for (var i = 0; i < changed.length; i++) {
        final (index, _, item) = changed[i];
        node.replaceAtUnique(index, item);
        moved(i, index, index);
      }
      return true;
    }
    if (_moveEach(node.at, node.length, changed, (i, from, to) {
      final item = changed[i].$3;
      if (from == to) {
        node.replaceAtUnique(from, item);
      } else {
        node.moveUnique(from, to, item);
      }
      moved(i, from, to);
    })) {
      return true;
    }
    node
      ..removeIndicesUnique(
        [for (final (index, _, _) in changed) index]..sort(),
      )
      ..mergeUnique(
        _sortBySection([for (final (_, _, item) in changed) item]),
        _sectionCompare,
      );
    return false;
  }

  // Whether every one of [changed] still sorts at its index in [node] with the
  // others applied.
  bool _fitInPlace(Node<T> node, List<(int, T, T)> changed) {
    final replaced = <int, T>{
      for (final (index, _, item) in changed) index: item,
    };
    T at(int i) => replaced.containsKey(i) ? replaced[i] as T : node.at(i);
    return changed.every((e) => _fitsAt(at, node.length, e.$1, e.$3));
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
    // After every item, which is another rank once there are more of them.
    if (node.isEmpty) return _nextSequence;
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
  // changed only [node]'s items, but did not take the first one: [joined] is
  // the smallest rank of the items added. Without [entry] the node reads its
  // items again when next asked.
  void _keepFirstRank(Node<T> node, _FirstRank? entry, {int? joined}) {
    if (entry == null) return;
    if (joined != null && joined < entry.rank) entry.rank = joined;
    entry.version = node.version;
  }

  // The id of [parent]'s section for the group [key] of [option]. A section has
  // its option as its extra, also before it is part of the structure.
  static String _childId(
    Node<Object?> parent,
    GroupOption<Object?, dynamic> option,
    String key,
  ) => groupIdOf(parent.extra == null ? null : parent.id, option.id, key);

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
  /// gap until a rebuild ranks every item anew. Neighbors are ranked apart, so
  /// that an item put between two takes a rank between theirs; after many at
  /// one place a few neighbors are ranked anew, in their order. For the
  /// zero-based position, see [sourceIndexOf]. Runs in O(1).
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

  // Most items a patch reports one by one as they leave or come (or sections
  // as they move); one that moves more reports a rebuild, which a reader
  // handles in one pass.
  static const _maxReportedMoves = 16;

  // Applies one edit in place: the [removed] items leave, each
  // `(stored, new)` of [updates] takes its new value, and the [added] ones (new
  // keys) join, each before its source position in [at], which ascend. By
  // default they join last. Returns the changes to report, or null, changing
  // nothing, when only a rebuild can do it.
  //
  // The callbacks are asked before anything changes: when one throws, the
  // collection is as it was.
  List<CollectionChange>? _patch({
    List<T> removed = const [],
    List<(T, T)> updates = const [],
    List<T> added = const [],
    List<int>? at,
  }) {
    if (!_canPatch) return null;
    final changedAt = [
      for (final (stored, _) in updates) _sourceIndexOf(stored),
    ];
    for (var i = 0; i < updates.length; i++) {
      final index = changedAt[i];
      if (index == _items.length || !identical(_items[index], updates[i].$1)) {
        return null;
      }
    }
    final edit = isTree
        ? _treeEdit(removed, updates, added)
        : _groupEdit(removed, updates, added);
    if (edit == null) return null;
    final fresh = [for (final item in added) keyOf(item)];
    final places = at ?? List.filled(added.length, _items.length);
    final last = places.every((place) => place == _items.length);
    final joining = _ranksBefore(places);
    if (joining == null) return null;
    for (var i = 0; i < fresh.length; i++) {
      _sequence[fresh[i]] = joining[i];
    }
    final _Orders<T> sorted;
    try {
      _checkOrder(edit);
      _resort(removed, updates, added);
      sorted = _sortedOrdersAfter(edit);
    } catch (_) {
      _sortedItems = null;
      fresh.forEach(_sequence.remove);
      rethrow;
    }
    final ranks = isTree
        ? const <Never, int>{}
        : _firstRanksAround(edit, {
            for (var i = 0; i < fresh.length; i++)
              if (places[i] == _items.length) fresh[i],
          });
    for (var i = 0; i < updates.length; i++) {
      final item = updates[i].$2;
      _items[changedAt[i]] = item;
      _itemIndex[keyOf(item)] = item;
    }
    if (removed.isNotEmpty || !last) {
      _positions.clear();
      _positionsReady = false;
    }
    for (var i = 0; i < fresh.length; i++) {
      _itemIndex[fresh[i]] = added[i];
      if (_positionsReady) _positions[fresh[i]] = _items.length + i;
    }
    insertEach(_items, places, added);
    if (removed.isNotEmpty) {
      compactRemove(
        _items,
        [for (final item in removed) _sourceIndexOf(item)]..sort(),
      );
    }
    if (_knownWaiting case final waiting?) edit.waits.forEach(waiting.put);
    if (fresh.isNotEmpty) {
      _selection.itemsJoined(_heldItems, fresh);
      _firstSequence = math.min(_firstSequence, joining.first);
      _nextSequence = math.max(_nextSequence, joining.last + _rankStep);
    }
    final changes = _applyEdit(
      edit,
      sorted,
      ranks,
      isNew: fresh.toSet().contains,
    );
    if (removed.isNotEmpty) {
      final left = {for (final item in removed) keyOf(item): item};
      for (final key in left.keys) {
        _itemIndex.remove(key);
        _loadedParents.remove(key);
        _sectionOfKey.remove(key);
        _sequence.remove(key);
      }
      _selection.itemsLeft(_heldItems, left);
    }
    return changes ??
        (added.isNotEmpty
            ? const [_rebuiltAdded]
            : removed.isNotEmpty
            ? const [_rebuiltRemoved]
            : const [_rebuiltUpdated]);
  }

  // Keeps [_sortedItems] in step with an edit, or drops it.
  void _resort(List<T> removed, List<(T, T)> updates, List<T> added) {
    final sorted = _sortedItems;
    if (sorted == null) return;
    // Sections hold their own items in order: do not shift the whole list for
    // each item that comes or goes.
    if (removed.length + added.length == 1 &&
        (_group?.hasActiveGroups ?? false)) {
      _sortedItems = null;
      return;
    }
    T at(int index) => sorted[index];
    int indexOf(T item) => _sortedIndexOf(at, sorted.length, item);
    final changed = [
      for (final (stored, item) in updates) (indexOf(stored), stored, item),
    ];
    if (changed.any((e) => e.$1 < 0)) {
      _sortedItems = null;
      return;
    }
    if (!_moveEach(
      at,
      sorted.length,
      changed,
      (i, from, to) => moveWithin(sorted, from, to, changed[i].$3),
    )) {
      compactRemove(
        sorted,
        [for (final (index, _, _) in changed) index]..sort(),
      );
      mergeOrdered(
        sorted,
        _sortBySection([for (final (_, item) in updates) item]),
        _sectionCompare,
      );
    }
    final gone = [for (final item in removed) indexOf(item)]..sort();
    if (gone.isNotEmpty && gone.first < 0) {
      _sortedItems = null;
      return;
    }
    compactRemove(sorted, gone);
    mergeOrdered(sorted, _sortBySection([...added]), _sectionCompare);
  }

  // What an edit changes in the sections of a collection that is not a tree;
  // null when only a rebuild finds it.
  _Edit<T>? _groupEdit(List<T> removed, List<(T, T)> updates, List<T> added) {
    final edit = _Edit<T>();
    for (final item in removed) {
      final shown = _shownIn(item);
      if (shown == null) return null;
      for (final (node, index) in shown) {
        edit.leave(node, index, item);
      }
    }
    for (final (stored, item) in updates) {
      final shown = _shownIn(stored);
      if (shown == null) return null;
      if (isGroupedTree && parentKeyOf(stored) != parentKeyOf(item)) {
        edit.reparented.add(keyOf(item));
      }
      final places = {
        if (_passesLocalFilter(item))
          for (final place in _placesOf(item)) place.lastOrNull: place,
      };
      // Sections it opens go by the order of its groups, on every level: the
      // ones above a section it leaves can change places as well.
      if (places.length > 1 &&
          (places.length != shown.length ||
              places.keys.indexed.any(
                (place) => place.$2 != _Edit.idOf(shown[place.$1].$1),
              ))) {
        edit.reordered.addAll(places.values);
      }
      for (final (node, index) in shown) {
        if (places.remove(_Edit.idOf(node)) == null) {
          edit.leave(node, index, stored);
        } else {
          edit.stay(node, index, stored, item);
        }
      }
      for (final place in places.values) {
        edit.join(place, item);
      }
    }
    for (final item in added) {
      if (!_passesLocalFilter(item)) continue;
      for (final place in _placesOf(item)) {
        edit.join(place, item);
      }
    }
    return _hasDeclared && _movesDeclared(edit) ? null : edit;
  }

  // Whether [edit] opens a section or leaves one without items while there are
  // declared ones: those without items go after the others, in the order they
  // were declared in.
  bool _movesDeclared(_Edit<T> edit) =>
      edit.joining.values.any((join) {
        final node = _nodeAtPlace(join.$1);
        return node == null || node.hasParent && !_holdsItems(node);
      }) ||
      edit.leaving.entries.any(
        (left) =>
            left.key.hasParent &&
            left.value.length == left.key.length &&
            !left.key.children.any(_holdsItems),
      );

  // What an edit changes in the branches of the item tree; null when only a
  // rebuild finds it (or finds the parent cycle it makes).
  //
  // The children of an item that is removed become roots, and the items that
  // waited for an added one among the roots go under it. With a filter the
  // tree shows the items that pass and the ones above them, so an item can
  // show or hide the ones above it: deeper items are decided first.
  _Edit<T>? _treeEdit(List<T> removed, List<(T, T)> updates, List<T> added) {
    final edit = _Edit<T>();
    final gone = {for (final item in removed) keyOf(item)};
    final next = <String, T>{
      for (final (_, item) in updates) keyOf(item): item,
      for (final item in added) keyOf(item): item,
    };
    // The key names the root node: a rebuild refuses it.
    if (next.containsKey('root')) return null;
    (T,)? find(String key) => next.containsKey(key)
        ? (next[key] as T,)
        : gone.contains(key)
        ? null
        : _stored(key);

    // Only an item that is added ends the wait of another one.
    final waiting = added.isNotEmpty ? _readWaiting() : _knownWaiting;

    // Where the items that may move are shown now, as they are stored.
    final shown = <String, (Node<T>, int, T)?>{};
    bool look(String key, T stored) {
      final at = _shownIn(stored);
      if (at == null) return false;
      shown[key] = at.isEmpty ? null : (at.single.$1, at.single.$2, stored);
      return true;
    }

    for (final item in removed) {
      if (!look(keyOf(item), item)) return null;
    }
    for (final (stored, item) in updates) {
      if (!look(keyOf(item), stored)) return null;
    }
    for (final item in added) {
      shown[keyOf(item)] = null;
    }

    final places = <String, List<String>>{};
    final byDepth = <Set<String>>[];
    // How many more children each branch has after the edit.
    final growth = <String?, int>{};
    var broken = false;

    // Decides on the item with [key], which may move or hide.
    void place(String key) {
      if (broken || places.containsKey(key)) return;
      final item = find(key)!.$1;
      if (!shown.containsKey(key) && !look(key, item)) {
        broken = true;
        return;
      }
      final above = _ancestorsOf(item, find);
      if (above == null) {
        broken = true;
        return;
      }
      places[key] = above;
      if (waiting != null) {
        edit.waits[key] = above.isEmpty ? parentKeyOf(item) : null;
      }
      while (byDepth.length <= above.length) {
        byDepth.add({});
      }
      byDepth[above.length].add(key);
    }

    // A filter hides or shows the item of a branch with its children.
    void grow(String? branch, int by) {
      growth[branch] = (growth[branch] ?? 0) + by;
      if (_builtFiltered && branch != null && find(branch) != null) {
        place(branch);
      }
    }

    void leave((Node<T>, int, T) at) {
      edit.leave(at.$1, at.$2, at.$3);
      grow(_Edit.idOf(at.$1), -1);
    }

    for (final key in gone) {
      final at = shown[key];
      if (at == null) continue;
      leave(at);
      final branch = at.$1.child(key);
      for (var i = 0; branch != null && i < branch.length; i++) {
        final child = keyOf(branch.at(i));
        if (gone.contains(child)) continue;
        shown[child] ??= (branch, i, branch.at(i));
        place(child);
      }
    }
    for (final parent in next.keys) {
      for (final key in waiting?.byParent[parent] ?? const <String>{}) {
        if (!gone.contains(key)) place(key);
      }
    }
    for (final key in gone) {
      edit.waits[key] = null;
    }
    next.keys.forEach(place);
    // The branch an item leaves for another one loses it, shown or not.
    for (final key in [...places.keys]) {
      final at = shown[key];
      if (at == null || _Edit.idOf(at.$1) == places[key]!.lastOrNull) continue;
      leave(at);
    }
    for (var depth = byDepth.length - 1; depth >= 0; depth--) {
      for (final key in byDepth[depth]) {
        final item = find(key)!.$1;
        final above = places[key]!;
        final at = shown[key];
        final stays = at != null && _Edit.idOf(at.$1) == above.lastOrNull;
        if (_builtFiltered && !_passesLocalFilter(item)) {
          final children = at?.$1.child(key)?.length ?? 0;
          if (children + (growth[key] ?? 0) == 0) {
            if (stays) leave(at);
            continue;
          }
        }
        if (!stays) {
          edit.join(above, item);
          grow(above.lastOrNull, 1);
        } else if (!identical(at.$3, item)) {
          edit.stay(at.$1, at.$2, at.$3, item);
        }
      }
    }
    return broken ? null : edit;
  }

  // The items among the roots whose parent is not stored, read on the first
  // edit that adds an item and then kept by the edits until the tree is
  // built anew.
  _Waiting<T>? _waiting;

  _Waiting<T>? get _knownWaiting =>
      identical(_waiting?.root, _root) ? _waiting : null;

  _Waiting<T> _readWaiting() {
    if (_knownWaiting case final waiting?) return waiting;
    final waiting = _Waiting<T>(_root);
    for (var i = 0; i < _root.length; i++) {
      final item = _root.at(i);
      if (parentKeyOf(item) case final parent?) {
        waiting.put(keyOf(item), parent);
      }
    }
    return _waiting = waiting;
  }

  // Compares each item that moves in [edit] with one it goes next to, and sorts
  // the ones that join a node: a sort value that cannot be compared shows now.
  void _checkOrder(_Edit<T> edit) {
    for (final (place, items) in edit.joining.values) {
      _sortBySection(items);
      final node = _nodeAtPlace(place);
      if (node == null || node.isEmpty) {
        _sectionCompare(items.first, items.first);
      } else {
        _insertionIndex(node, items.first);
      }
    }
    for (final MapEntry(key: node, value: changed) in edit.staying.entries) {
      for (final (index, _, item) in changed) {
        _fitsAt(node.at, node.length, index, item);
      }
    }
  }

  // [_sortedOrders] once [edit], whose joining items are in order, is applied.
  _Orders<T> _sortedOrdersAfter(_Edit<T> edit) {
    if (isTree || structureGrouping.every((o) => o.sortOption == null)) {
      return const {};
    }
    final joining = LinkedHashMap<Node<T>, List<T>>.identity();
    for (final (place, items) in edit.joining.values) {
      joining[_openNode(place, edit.opened)] = items;
    }
    final firsts = LinkedHashMap<Node<T>, (T,)?>.identity();
    for (final node
        in LinkedHashSet<Node<T>>.identity()
          ..addAll(edit.leaving.keys)
          ..addAll(edit.staying.keys)
          ..addAll(joining.keys)) {
      final staying = edit.staying[node] ?? const [];
      final changed = {
        for (final (index, _) in edit.leaving[node] ?? <(int, T)>[]) index,
        for (final (index, _, _) in staying) index,
      };
      var index = 0;
      while (changed.contains(index)) {
        index++;
      }
      // Of the items that neither leave nor change.
      var first = index < node.length ? (node.at(index),) : null;
      var isOther = index > 0;
      for (final item in [
        for (final (_, _, item) in staying) item,
        ...?joining[node]?.take(1),
      ]) {
        if (first == null || _sectionCompare(item, first.$1) < 0) {
          first = (item,);
          isOther = true;
        }
      }
      if (isOther) firsts[node] = first;
    }
    return _sortedOrders(firsts, edit.opened);
  }

  // The first ranks of the unsorted sections that may appear elsewhere in
  // source order after [edit]: those an item leaves, and those one joins that
  // is not among [newest], the keys of items that come after every stored one.
  Map<Node<T>, int> _firstRanksAround(_Edit<T> edit, Set<String> newest) {
    final ranks = LinkedHashMap<Node<T>, int>.identity();
    for (final node in edit.leaving.keys) {
      _readFirstRanks(node, ranks);
    }
    for (final (place, items) in edit.joining.values) {
      if (items.every((item) => newest.contains(keyOf(item)))) continue;
      // The part of the place that exists.
      var node = _root;
      for (final id in place) {
        node = node.child(id) ?? node;
      }
      _readFirstRanks(node, ranks);
    }
    return ranks;
  }

  // Reads the first ranks of [node] and the sections above it, where the level
  // goes by them, into [ranks].
  void _readFirstRanks(Node<T> node, Map<Node<T>, int> ranks) {
    for (final section in _sectionsUpFrom(node)) {
      if (!_isSorted(section)) ranks[section] ??= _firstRank(section);
    }
  }

  // [node] and the sections above it.
  static List<Node<T>> _sectionsUpFrom<T>(Node<T> node) => [
    for (var level = node; level.hasParent; level = level.parent!) level,
  ];

  // Whether [section] is on a level with a group sort.
  static bool _isSorted(Node<Object?> section) => switch (section.extra) {
    GroupOption<Object?, dynamic>(:final sortOption) => sortOption != null,
    _ => false,
  };

  // Applies [edit] to the structure and returns the changes to report, each at
  // the index it had or has once the ones before it are applied, or null when
  // these are more than a reader follows one by one ([_maxReportedMoves]) or a
  // section or branch came or went. [sorted] ([_sortedOrdersAfter]) and [ranks]
  // ([_firstRanksAround]) are from before the edit; [isNew] tells the keys of
  // added items.
  List<CollectionChange>? _applyEdit(
    _Edit<T> edit,
    _Orders<T> sorted,
    Map<Node<T>, int> ranks, {
    required bool Function(String key) isNew,
  }) {
    var rebuilt = edit.moves > _maxReportedMoves;

    // The branches of the items that leave: each goes where its item goes.
    final branches = <String, Node<T>>{};
    final removals = <CollectionChange>[];
    for (final MapEntry(key: node, value: items) in edit.leaving.entries) {
      items.sort((a, b) => a.$1.compareTo(b.$1));
      final firstRank = _firstRankBefore(node);
      final keepsFirst =
          firstRank != null &&
          !items.any((e) => _sequence[keyOf(e.$2)] == firstRank.rank);
      node.removeIndicesUnique([for (final (index, _) in items) index]);
      if (keepsFirst) _keepFirstRank(node, firstRank);
      if (rebuilt && !isTree) continue;
      for (final (index, item) in items.reversed) {
        final key = keyOf(item);
        removals.add(CollectionItemRemoved.inSection(node, index, key, item));
        if (!isTree) continue;
        if (node.removeChild(key, notify: false) case final branch?) {
          branches[key] = branch;
          rebuilt = true;
        }
      }
    }

    final joined = [
      for (final (place, items) in edit.joining.values)
        (_openNode(place, edit.opened, branches), items),
    ];
    if (edit.opened.isNotEmpty) rebuilt = true;
    edit.opened.forEach((parent, nodes) {
      for (final node in nodes.values) {
        parent.addChild(node, notify: false);
      }
    });
    for (final (node, items) in joined) {
      // Rows that come to a node without any have no index to follow.
      if (node.isEmpty && items.length > 1) rebuilt = true;
      final firstRank = _firstRankBefore(node);
      node.mergeUnique(items, _sectionCompare);
      if (firstRank != null) {
        final ranks = [for (final item in items) _sequence[keyOf(item)]!];
        _keepFirstRank(node, firstRank, joined: ranks.reduce(math.min));
      }
    }
    if (isTree && _attachBranches(joined, branches)) rebuilt = true;
    for (var node in edit.leaving.keys) {
      while (_isLeftOver(node)) {
        final parent = node.parent!..removeChild(node.id, notify: false);
        node.dispose();
        node = parent;
        rebuilt = true;
      }
    }
    // In display order, so each index also counts the rows that come before it
    // in other sections.
    if (joined.length > 1 && !rebuilt) {
      joined.sort((a, b) => _compareDisplayOrder(a.$1, b.$1));
    }
    final insertions = <CollectionChange>[
      if (!rebuilt)
        for (final (node, items) in joined)
          for (final item in items)
            CollectionItemInserted.inSection(
              node,
              _sectionIndexOf(node, item),
              item,
              isNew: isNew(keyOf(item)),
            ),
    ];

    final moves = <CollectionChange>[];
    final updated = <(Node<T>, T, T)>[];
    for (final MapEntry(key: node, value: items) in edit.staying.entries) {
      final shifted =
          edit.leaving.containsKey(node) ||
          joined.any((join) => identical(join.$1, node));
      final firstRank = _firstRankBefore(node);
      final followed = _changeIn(
        node,
        shifted
            ? [
                for (final (_, stored, item) in items)
                  (_sectionIndexOf(node, stored), stored, item),
              ]
            : items,
        (i, from, to) {
          final (_, stored, item) = items[i];
          if (from == to && !edit.isReparented(item, keyOf)) {
            updated.add((node, stored, item));
            return;
          }
          final key = keyOf(item);
          moves
            ..add(CollectionItemRemoved.inSection(node, from, key, stored))
            ..add(
              CollectionItemInserted.inSection(node, to, item, isNew: false),
            );
        },
      );
      if (!followed) rebuilt = true;
      _keepFirstRank(node, firstRank);
    }

    final sections = _settle(
      sorted,
      isTree ? const [] : _unsettled(edit, ranks),
    );
    if (rebuilt || sections == null || moves.length > 2 * _maxReportedMoves) {
      return null;
    }
    return [
      ...removals,
      ...insertions,
      ...moves,
      ...sections,
      for (final (node, stored, item) in updated)
        CollectionItemUpdated.inSection(
          node,
          _sectionIndexOf(node, item),
          stored,
          item,
        ),
    ];
  }

  // The sections on the levels without a group sort that may go elsewhere among
  // their siblings now that [edit] is applied: the ones it opened, those with
  // another first rank than in [ranks], and those of an item that names its
  // groups in another order.
  Set<Node<T>> _unsettled(_Edit<T> edit, Map<Node<T>, int> ranks) {
    final sections = LinkedHashSet<Node<T>>.identity();
    for (final nodes in edit.opened.values) {
      sections.addAll(nodes.values);
    }
    for (final place in edit.reordered) {
      sections.addAll(_sectionsUpFrom(_nodeAtPlace(place)!));
    }
    sections.removeWhere(_isSorted);
    ranks.forEach((section, rank) {
      if (section.hasParent && _firstRank(section) != rank) {
        sections.add(section);
      }
    });
    return sections;
  }

  // The node at [place]. The ones that are missing are added to [opened], after
  // the others there: a branch of [branches] when one has the id, else a new
  // one.
  Node<T> _openNode(
    List<String> place,
    _Opened<T> opened, [
    Map<String, Node<T>>? branches,
  ]) {
    final levels = structureGrouping;
    var node = _root;
    for (var level = 0; level < place.length; level++) {
      final id = place[level];
      node =
          node.child(id) ??
          ((opened[node] ??= {})[id] ??=
              branches?.remove(id) ??
              Node<T>(
                id: id,
                keyOf: keyOf,
                extra: isTree ? null : levels[level],
                expansion: isTree
                    ? _branchExpansion
                    : _groupExpansion(_expansion, levels[level]),
              ));
    }
    return node;
  }

  // Puts the [branches] of the items that [joined] a node next to them, opens
  // the ones a paging hint asks for and drops the others, which are empty.
  // Returns whether it opened one.
  bool _attachBranches(
    List<(Node<T>, List<T>)> joined,
    Map<String, Node<T>> branches,
  ) {
    var opened = false;
    for (final (node, items) in joined) {
      for (final item in items) {
        final key = keyOf(item);
        final hinted = _isHinted(key);
        if (node.child(key) != null) continue;
        final branch = branches.remove(key);
        if (branch == null && !hinted) continue;
        if (branch != null && branch.isEmpty && !hinted) {
          branch.dispose();
          continue;
        }
        node.addChild(
          branch ?? Node<T>(id: key, keyOf: keyOf, expansion: _branchExpansion),
          notify: false,
        );
        opened = true;
      }
    }
    for (final branch in branches.values) {
      branch.dispose();
    }
    return opened;
  }

  // Whether a rebuild would not build [node]: it holds nothing and no paging
  // hint asks for it.
  bool _isLeftOver(Node<T> node) =>
      node.hasParent &&
      node.isEmpty &&
      !node.hasChildren &&
      !(isTree && _isHinted(node.id));

  bool _commitEdit(List<CollectionChange>? changes) {
    if (changes == null) return false;
    _commitPatch(changes);
    return true;
  }

  bool _patchInsert(T item, {int? at}) =>
      _commitEdit(_patch(added: [item], at: at == null ? null : [at]));

  // [_patch] for several items; a rebuild is cheaper from a quarter of them on.
  bool _patchMany({
    List<T> removed = const [],
    List<(T, T)> updates = const [],
    List<T> added = const [],
    List<int>? at,
  }) {
    final count = removed.length + updates.length + added.length;
    return count * 4 <= _items.length &&
        _commitEdit(
          _patch(removed: removed, updates: updates, added: added, at: at),
        );
  }

  bool _patchPrepend(List<T> fresh) =>
      _patchMany(added: fresh, at: List.filled(fresh.length, 0));

  bool _patchRemove(T item) => _commitEdit(_patch(removed: [item]));

  bool _patchRemoveMany(List<T> removed) => _patchMany(removed: removed);

  bool _patchReplace(T previous, T item) {
    // An item that changed in place does not tell where it was: only one that
    // is still shown in the one section it names can be there.
    if (identical(previous, item) &&
        (_parentKeyOf != null ||
            hasMultiValueSections ||
            !_passesLocalFilter(item))) {
      return false;
    }
    return _commitEdit(_patch(updates: [(previous, item)]));
  }

  // ===========================================================================
  // Tree Building - Internal
  // ===========================================================================

  void _invalidateFilteredCache() {
    _cachedFilteredItems = null;
  }

  void _rebuildRoot() {
    if (_isDisposed) return;
    _isOutdated = true;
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
    _isOutdated = false;
    _isNestedAnew = false;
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
      hasHint: _isHinted,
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
    final prepared = _prepareGiven(items);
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
    _keyListeners.clear();
    _flushRequestListeners = null;
    _queued = null;
    _spareQueue = null;
    _cancelStreamBindings();
    _dataVersion++;
    _rebuildVersion++;
    for (final adapters in [_edgeAdapters, _nodeAdapters]) {
      for (final adapter in adapters.values) {
        adapter.dispose();
      }
      adapters.clear();
    }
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
    } else {
      _selection.release(_heldItems);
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
    final readsAnew = _readsAnew();
    final deduped = _lay(_prepareGiven(items, replaces: true), replaces: true);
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
    if (_followSnapshot(deduped, upsertsByKey, toRemove)) return;
    _commitItems(
      deduped.values.toList(growable: false),
      upsertsByKey.keys.any((k) => !_itemIndex.containsKey(k))
          ? .added
          : toRemove.isNotEmpty
          ? .removed
          : .moved,
    );
  }

  // Applies the [changed] items of [snapshot] and drops the [gone] ones, then
  // moves only the items that are not in its order yet. Returns false, changing
  // nothing, when there are so many that a rebuild is cheaper.
  bool _followSnapshot(
    Map<String, T> snapshot,
    Map<String, T> changed,
    List<String> gone,
  ) {
    final keys = snapshot.keys.toList(growable: false);
    // New items join as the last ones, in the order of the snapshot.
    final stays = longestIncreasing([
      for (final (i, key) in keys.indexed) _sequence[key] ?? _nextSequence + i,
    ]);
    final misplaced = {
      for (final (i, key) in keys.indexed)
        if (!stays[i]) key,
    };
    void apply() {
      if (gone.isEmpty && changed.length == 1) {
        _upsert(changed.keys.first, changed.values.first);
      } else if (changed.isEmpty && gone.length == 1) {
        _remove(gone.first);
      } else {
        _applyDiff(changed, gone.toSet());
      }
    }

    if (misplaced.isEmpty) {
      apply();
      return true;
    }
    final count = changed.length + gone.length + misplaced.length;
    if (!_canPatch || (count > 1 && count * 4 > _items.length)) return false;
    batch(() {
      apply();
      // One row shifts only the rows it passes: no need to read them all.
      if (misplaced.length == 1) {
        final key = misplaced.single;
        return move(sourceIndexOf(key), keys.indexOf(key));
      }
      final next = [for (final key in keys) _itemIndex[key] as T];
      if (!_patchOrder(next, misplaced)) _commitItems(next, .moved);
    });
    return true;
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

  /// This snapshot with what changed between two others: [from], and the later
  /// [to]. So a stored state that arrives late is restored without undoing what
  /// a user did meanwhile.
  ///
  /// What is changed by name is taken by that name: a filter by its id, with
  /// all its values (the text of a search is those of its filter), and a group
  /// or branch that was opened or closed by its key. What is set as one choice
  /// is taken as one: the selection, the sort, the grouping and the pages.
  ///
  /// A value that was changed and changed back is no change.
  CollectionSnapshot withChanges({
    required CollectionSnapshot from,
    required CollectionSnapshot to,
  }) => CollectionSnapshot(
    filter: switch ((filter, from.filter, to.filter)) {
      (final mine?, final from, final to?) => mine.withChanges(
        from ?? const FilterSnapshot.empty(),
        to,
      ),
      (_, final from, final to) => from == to ? filter : to,
    },
    sort: from.sort == to.sort ? sort : to.sort,
    group: from.group == to.group ? group : to.group,
    selection: from.selection == to.selection ? selection : to.selection,
    collapse: switch ((collapse, from.collapse, to.collapse)) {
      (final mine?, final from?, final to?) => mine.withChanges(from, to),
      (_, final from, final to) => from == to ? collapse : to,
    },
    pagination: from.pagination == to.pagination ? pagination : to.pagination,
  );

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

// What decides the place of [section] among its siblings: the source rank of
// its first item in source order, or on a sorted level its first item in
// display order with the group value that gives it.
typedef _SectionOrder<T> = ({
  Node<T> section,
  int rank,
  (T,)? first,
  Object? value,
});

// Nodes that are not in the structure yet, by id, for each parent they go
// under.
typedef _Opened<T> = Map<Node<T>, Map<String, Node<T>>>;

// The new order of the sections of a parent, and which of them may have moved.
typedef _Orders<T> = Map<Node<T>, ({Set<Node<T>> moved, List<Node<T>> order})>;

// The items among the roots of the tree under [root] whose parent is not
// stored.
final class _Waiting<T> {
  _Waiting(this.root);

  final Node<T> root;
  final _parents = <String, String>{};
  final byParent = <String, Set<String>>{};

  // Notes that the item with [key] waits for [parent], or no longer waits.
  void put(String key, String? parent) {
    if (_parents.remove(key) case final before?) {
      final others = byParent[before]!..remove(key);
      if (others.isEmpty) byParent.remove(before);
    }
    if (parent == null) return;
    _parents[key] = parent;
    (byParent[parent] ??= {}).add(key);
  }
}

// What an edit changes in the structure: the items that leave a node, by their
// index there, the ones that stay in it with another value, and the ones that
// join a place, by the id of its node (null for the root).
final class _Edit<T> {
  final leaving = LinkedHashMap<Node<T>, List<(int, T)>>.identity();
  final staying = LinkedHashMap<Node<T>, List<(int, T, T)>>.identity();
  final joining = <String?, (List<String>, List<T>)>{};

  // The nodes [joining] names that are missing.
  final _Opened<T> opened = LinkedHashMap.identity();

  // The places of the items that name their groups in another order now.
  final reordered = <List<String>>[];

  // The items of a grouped tree that get another parent. In the tree their
  // section shows they move, also when they keep their index in the section.
  final reparented = <String>{};

  bool isReparented(T item, String Function(T item) keyOf) =>
      reparented.isNotEmpty && reparented.contains(keyOf(item));

  // In a tree, the missing parent each item waits for now, null for none.
  final waits = <String, String?>{};

  // How many items leave or join a node.
  int get moves =>
      leaving.values.fold(0, (sum, items) => sum + items.length) +
      joining.values.fold(0, (sum, join) => sum + join.$2.length);

  static String? idOf(Node<Object?> node) => node.hasParent ? node.id : null;

  void leave(Node<T> node, int index, T item) =>
      (leaving[node] ??= []).add((index, item));

  void stay(Node<T> node, int index, T stored, T item) =>
      (staying[node] ??= []).add((index, stored, item));

  void join(List<String> place, T item) =>
      (joining[place.lastOrNull] ??= (place, [])).$2.add(item);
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
