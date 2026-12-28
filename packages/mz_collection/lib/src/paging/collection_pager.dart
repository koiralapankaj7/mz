/// Loads the pages of a collection.
library;

import 'dart:async';

import 'package:meta/meta.dart';

import 'page_request.dart';
import 'pagination.dart';
import 'pagination_adapter.dart';

/// The items that pages are loaded for ([CollectionPager]).
@internal
abstract interface class PagedItems<T> {
  /// Whether the collection is not disposed.
  bool get isOpen;

  /// Whether the items are a tree.
  bool get isTree;

  /// Whether there are none.
  bool get isEmpty;

  /// Whether there is an item with [key].
  bool containsKey(String key);

  /// The ids of the nodes below the one with [nodeId], or null when there is no
  /// such node.
  Iterable<String>? nodesBelow(String nodeId);

  /// The keys of the items below the node with [nodeId].
  Set<String> keysBelow(String nodeId);

  /// The request for a page of [edge], or of the children of [nodeId].
  PageRequest requestFor(
    PaginationEdge edge,
    PageToken token,
    int limit,
    String? nodeId,
  );

  /// Called when a request is sent; the result is called with what stores the
  /// page ([CollectionPaginationAdapter]).
  void Function(void Function() store)? startLoad();

  /// Puts [items] in place of all.
  void replaceAll(List<T> items);

  /// Puts [items] before the others.
  void prepend(List<T> items);

  /// Puts [items] after the others; one that is stored already takes the place
  /// of what is stored.
  void append(List<T> items);

  /// Puts [items] under the node with [nodeId], after those with the [dropped]
  /// keys left it.
  void putChildren(
    String nodeId,
    List<T> items, {
    required Set<String> dropped,
  });
}

/// Loads the pages of the edges of a collection and those of the children of
/// its nodes, and knows which of them hold items that the next first page
/// replaces.
@internal
final class CollectionPager<T> {
  CollectionPager(
    this._items,
    this._pagination, {
    required DataLoader<T>? loader,
    required this.pageSize,
  }) : _loader = loader;

  final PagedItems<T> _items;
  final PaginationState _pagination;

  /// What loads a page; without one nothing is loaded.
  DataLoader<T>? get loader => _loader;
  DataLoader<T>? _loader;
  set loader(DataLoader<T>? loader) {
    if (identical(loader, _loader)) return;
    _loader = loader;
    if (loader == null) reset();
  }

  /// How many items to ask for, by the loads that start from then on.
  int pageSize;

  // What loads the pages of the edges and those of the children of the nodes,
  // by the id of their state ([_stateIdOf] for a node).
  final Map<String, CollectionPaginationAdapter<T>> _edgeAdapters = {};
  final Map<String, CollectionPaginationAdapter<T>> _nodeAdapters = {};

  /// Number of currently retained per-node adapters (for testing).
  @visibleForTesting
  int get debugNodeAdapterCount => _nodeAdapters.length;

  // Edges and nodes reset by a refresh whose first page has not replaced
  // their items yet (it is in flight or failed): their next load starts
  // from the first page and must replace what they hold.
  final Set<String> _staleIds = {};

  // The group sections whose own pages start at their first row: they were
  // empty when the first page came. The pages of the others continue after
  // rows that came with a page of an edge or from the app.
  final Set<String> _wholeSectionIds = {};

  static String _stateIdOf(String nodeId) => PaginationEdge.node(nodeId).id;

  void _requireOpen() {
    if (!_items.isOpen) throw StateError('CollectionController is disposed');
  }

  /// Starts all paging again and gives up what loads.
  void reset() {
    for (final adapter in _edgeAdapters.values) {
      adapter.reset();
    }
    final nodeAdapters = _nodeAdapters.values.toList(growable: false);
    _nodeAdapters.clear();
    for (final adapter in nodeAdapters) {
      adapter.dispose();
    }
    _wholeSectionIds.clear();
    _pagination.resetAll();
    _staleIds.clear();
  }

  /// Takes the state of the pages from [snapshot].
  void restore(PaginationSnapshot snapshot) {
    final loaded = {
      for (final id in _pagination.ids)
        if (!_pagination.getToken(id).isEmpty) id,
    };
    _pagination.restoreState(snapshot);
    // An edge or node reset to its first page replaces what it holds on
    // its next load, as after a failed refresh.
    final reset = loaded.where((id) => _pagination.getToken(id).isEmpty);
    _staleIds.addAll(_staleAfterReset(reset));
    if (_areEdgesStale) _resetEdges();
  }

  /// Loads the next page of [edge]; with [skipEmptyPages] the ones after it too
  /// while they leave the collection empty.
  Future<void> load(
    PaginationEdge edge, {
    required bool skipEmptyPages,
    Map<String, dynamic>? extra,
  }) async {
    _requireOpen();
    if (_loader == null) return;
    final adapter = _adapter(edge.id, edge);
    if (!skipEmptyPages) {
      await adapter.load(replace: _areEdgesStale, extra: extra);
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
    await adapter.load(replace: _areEdgesStale, extra: extra);
    // The edge as this chain's last page left it: any other change (a
    // refresh, a reset, another load) takes over.
    var landed = _pagination.getState(edge.id);
    bool goesOn() =>
        _items.isOpen &&
        _items.isEmpty &&
        identical(_pagination.getState(edge.id), landed) &&
        _pagination.canLoad(edge.id) &&
        !_pagination.hasError(edge.id);
    while (goesOn()) {
      // A new event-loop turn: an empty page answered from memory would
      // otherwise be followed by the next in the same microtask chain.
      await Future<void>(() {});
      if (!goesOn()) return;
      await adapter.load(replace: _areEdgesStale, extra: extra);
      landed = _pagination.getState(edge.id);
    }
  }

  // Whether the top-level rows are stale: an edge was reset (by a refresh
  // or [restoreState]) and no first page has replaced them since. Every
  // edge's next first page then replaces them, the first to land wins and
  // the others extend it.
  bool get _areEdgesStale =>
      _staleIds.any((id) => !_nodeAdapters.containsKey(id));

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

  /// Loads the first page of [edge] in place of all items.
  Future<void> refresh(
    PaginationEdge edge, {
    Map<String, dynamic>? extra,
  }) async {
    _requireOpen();
    if (_loader == null) return;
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
        pageSize: pageSize,
        loader: (request) => _loader!(request),
        startLoad: _items.startLoad,
        requestBuilder: (token) =>
            _items.requestFor(edge, token, pageSize, nodeId),
        apply: (response, mode, {required initial}) {
          _requireOpen();
          if (nodeId != null &&
              _items.isTree &&
              nodeId != 'root' &&
              !_items.containsKey(nodeId)) {
            // The node left the collection while its page was loading:
            // drop the page and its hints, and start its paging again.
            _staleIds.remove(stateId);
            _wholeSectionIds.remove(stateId);
            _nodeAdapters.remove(stateId)?.dispose();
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
            final dropped = replace
                ? _items.keysBelow(nodeId)
                : const <String>{};
            if (replace) {
              _staleIds.remove(stateId);
              final below = _items.isTree ? dropped : _items.nodesBelow(nodeId);
              _replacing([...?below?.map(_stateIdOf)], except: stateId);
            }
            if (!_items.isTree &&
                (replace || initial && _items.keysBelow(nodeId).isEmpty)) {
              _wholeSectionIds.add(stateId);
            }
            _items.putChildren(nodeId, response.items, dropped: dropped);
            return;
          }
          var application = response.application ?? mode;
          if (response.application == null &&
              mode == PageApplication.replace &&
              !_areEdgesStale) {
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
              _items.replaceAll(response.items);
            case PageApplication.prepend:
              _items.prepend(response.items);
            case PageApplication.append:
              _items.append(response.items);
          }
        },
      ),
    );
  }

  /// Loads the next page of the children of [nodeId].
  Future<void> loadChildren(
    String nodeId,
    PaginationEdge edge, {
    Map<String, dynamic>? extra,
  }) async {
    _requireOpen();
    if (_items.isTree && nodeId != 'root' && !_items.containsKey(nodeId)) {
      return;
    }
    final stateId = _stateIdOf(nodeId);
    if (_loader == null || !_pagination.canLoad(stateId)) return;
    await _adapter(nodeId, edge, nodeId: nodeId).load(
      replace: _staleIds.contains(stateId),
      extra: extra == null ? null : {...extra, 'nodeId': nodeId},
    );
  }

  // The edges and nodes among [ids] whose next first page replaces what
  // they hold after their paging was reset: all but the group sections whose
  // pages continue after rows that did not come with them.
  Iterable<String> _staleAfterReset(Iterable<String> ids) => _items.isTree
      ? ids
      : ids.where(
          (id) =>
              !_nodeAdapters.containsKey(id) || _wholeSectionIds.contains(id),
        );

  // A replacing page drops the children of the nodes with [ids]: none of them
  // is stale any more, and their paging starts again, since pages they
  // loaded meanwhile (after the refresh began) are gone. Only a first page
  // in flight is kept: it lands after the replacement.
  void _replacing(Iterable<String> ids, {String? except}) {
    for (final id in [...ids]) {
      if (id == except) continue;
      _staleIds.remove(id);
      _wholeSectionIds.remove(id);
      final adapter = _nodeAdapters[id];
      if (adapter == null) continue;
      if (_pagination.isLoading(id) && _pagination.getToken(id).isEmpty) {
        continue;
      }
      _nodeAdapters.remove(id);
      adapter.dispose();
      _pagination.reset(id);
    }
  }

  /// Loads the first page of the children of [nodeId] in place of all of them.
  Future<void> refreshChildren(
    String nodeId,
    PaginationEdge edge, {
    Map<String, dynamic>? extra,
  }) async {
    _requireOpen();
    final below = _items.nodesBelow(nodeId);
    if (_loader == null || below == null) return;
    final waiting = <Completer<void>>[];
    // One change for the paging's listeners, as in [refresh]: the node and
    // its descendants reset with the node's first page loading.
    final load = _pagination.batch(() {
      for (final nested in below) {
        final nestedStateId = _stateIdOf(nested);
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

  /// Gives up what loads, for good.
  void dispose() {
    for (final adapters in [_edgeAdapters, _nodeAdapters]) {
      for (final adapter in adapters.values) {
        adapter.dispose();
      }
      adapters.clear();
    }
    _wholeSectionIds.clear();
    _staleIds.clear();
    _loader = null;
  }
}
