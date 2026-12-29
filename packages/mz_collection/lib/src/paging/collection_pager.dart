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

  /// Whether the collection has child nodes or group sections that can be paged
  /// separately from top-level edges.
  bool get hasNodes;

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

  // Whether the top-level rows are stale: an edge was reset (by a refresh or
  // [restore]) and no first page has replaced them since. Every edge's next
  // first page then replaces them; the first to land wins and the others
  // extend it.
  bool _edgesStale = false;

  // Nodes reset by a refresh or [restore] whose first page has not replaced
  // their children yet (it is in flight or failed): their next load starts
  // from the first page and must replace what they hold. Each entry stores the
  // monotonic [_staleSeq] when it was marked stale so an outer page apply
  // never clears a newer re-entrant [refreshChildren].
  final Map<String, int> _staleNodes = {};
  int _staleSeq = 0;

  void _markStaleNode(String id) => _staleNodes[id] = ++_staleSeq;
  bool _isStaleNode(String id) => _staleNodes.containsKey(id);

  // The group sections whose own pages start at their first row: they were
  // empty when the first page came. The pages of the others continue after
  // rows that came with a page of an edge or from the app.
  final Set<String> _wholeSectionIds = {};

  // Node state ids observed while the collection had nodes (or loaded via
  // [loadChildren] / [refreshChildren]), so transitioning to a flat collection
  // (ungrouping or `setTree(null)`) never reclassifies them as top-level edges.
  final Set<String> _knownNodeIds = {};

  // Built-in top-level edge identifiers (matches [PaginationEdge._common]).
  // [PaginationEdge.node] prefixes any node sharing these names with `'node:'`,
  // so no node state id can ever collide with them.
  static const Set<String> _commonEdgeIds = {
    'leading',
    'trailing',
    'top',
    'bottom',
    'left',
    'right',
    'none',
  };

  // Monotonic generation bumped whenever paging resets, restores, refreshes,
  // or disposes, so an in-flight skipEmptyPages chain cannot continue after it.
  int _epoch = 0;

  static String _stateIdOf(String nodeId) => PaginationEdge.node(nodeId).id;

  // Whether [id] identifies a top-level pagination edge rather than a node.
  //
  // `'node:'`-prefixed ids are reserved for [PaginationEdge.node], common edges
  // are never reused for nodes, custom edges are recorded in [_edgeAdapters]
  // (which is retained across [reset] and [_replacing]), and in a flat
  // collection without nodes every id outside [_nodeAdapters] and
  // [_knownNodeIds] is a top-level edge.
  bool _isEdgeId(String id) =>
      !id.startsWith('node:') &&
      (_edgeAdapters.containsKey(id) ||
          _commonEdgeIds.contains(id) ||
          (!_items.hasNodes &&
              !_nodeAdapters.containsKey(id) &&
              !_knownNodeIds.contains(id)));

  /// Records non-edge ids currently present in [_pagination] as known nodes
  /// while the collection has nodes (or when [force] is `true`, as the
  /// collection leaves grouped mode), so they are not reclassified as
  /// top-level edges after ungrouping or leaving tree mode.
  void recordKnownNodes({bool force = false}) {
    if (!force && !_items.hasNodes) return;
    for (final id in _pagination.ids) {
      if (!id.startsWith('node:') &&
          !_edgeAdapters.containsKey(id) &&
          !_commonEdgeIds.contains(id)) {
        _knownNodeIds.add(id);
      }
    }
  }

  void _requireOpen() {
    if (!_items.isOpen) throw StateError('CollectionController is disposed');
  }

  /// Starts all paging again and gives up what loads.
  void reset() {
    _epoch++;
    _emptyPageChains.clear();
    for (final adapter in [..._edgeAdapters.values]) {
      adapter.reset();
    }
    final nodeAdapters = _nodeAdapters.values.toList(growable: false);
    _nodeAdapters.clear();
    for (final adapter in nodeAdapters) {
      adapter.dispose();
    }
    _wholeSectionIds.clear();
    _knownNodeIds.clear();
    _pagination.resetAll();
    _edgesStale = false;
    _staleNodes.clear();
  }

  /// Takes the state of the pages from [snapshot].
  void restore(PaginationSnapshot snapshot) {
    _epoch++;
    _emptyPageChains.clear();
    final loaded = {
      for (final id in _pagination.ids)
        if (!_pagination.getToken(id).isEmpty) id,
    };
    _pagination.batch(() {
      for (final adapter in [..._edgeAdapters.values]) {
        adapter.reset();
      }
      for (final adapter in [..._nodeAdapters.values]) {
        adapter.reset();
      }
      recordKnownNodes();
      _pagination.restoreState(snapshot);
      recordKnownNodes();
      // An edge or node reset to its first page replaces what it holds on
      // its next load, as after a failed refresh.
      for (final id in loaded) {
        if (!_pagination.getToken(id).isEmpty) continue;
        if (_isEdgeId(id)) {
          _edgesStale = true;
        } else if (_isStaleNodeAfterReset(id)) {
          _markStaleNode(id);
        }
      }
      if (_edgesStale) _resetEdges();
      for (final stateId in _staleNodes.keys) {
        if (!_pagination.getToken(stateId).isEmpty) {
          _pagination.reset(stateId);
        }
      }
    });
  }

  Future<void> _loadEdge(
    PaginationEdge edge,
    CollectionPaginationAdapter<T> adapter,
    Map<String, dynamic>? extra,
  ) {
    if (_edgesStale &&
        !_pagination.isLoading(edge.id) &&
        !_pagination.getToken(edge.id).isEmpty) {
      return _pagination.batch(() {
        _pagination.reset(edge.id);
        return adapter.load(replace: true, extra: extra);
      });
    }
    return adapter.load(replace: _edgesStale, extra: extra);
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
      await _loadEdge(edge, adapter, extra);
      return;
    }
    if (_emptyPageChains[edge.id] case final running?) return running;
    final epoch = _epoch;
    final chain = _loadPastEmptyPages(edge, adapter, extra, epoch);
    if (epoch == _epoch) _emptyPageChains[edge.id] = chain;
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
    int epoch,
  ) async {
    await _loadEdge(edge, adapter, extra);
    // The edge as this chain's last page left it: any other change (a
    // refresh, a reset, another load) takes over.
    var landed = _pagination.getState(edge.id);
    bool goesOn() =>
        _items.isOpen &&
        _loader != null &&
        epoch == _epoch &&
        _items.isEmpty &&
        identical(_pagination.getState(edge.id), landed) &&
        _pagination.canLoad(edge.id) &&
        !_pagination.hasError(edge.id);
    while (goesOn()) {
      // A new event-loop turn: an empty page answered from memory would
      // otherwise be followed by the next in the same microtask chain.
      await Future<void>(() {});
      if (!goesOn()) return;
      await _loadEdge(edge, adapter, extra);
      landed = _pagination.getState(edge.id);
    }
  }

  // Resets the paging of every edge: once one edge's rows are stale, the
  // rows the others loaded go with them.
  void _resetEdges() {
    for (final adapter in [..._edgeAdapters.values]) {
      adapter.reset();
      _pagination.reset(adapter.id);
    }
    for (final stateId in [..._pagination.ids]) {
      if (!_edgeAdapters.containsKey(stateId) && _isEdgeId(stateId)) {
        _pagination.reset(stateId);
      }
    }
  }

  /// Loads the first page of [edge] in place of all items.
  Future<void> refresh(
    PaginationEdge edge, {
    Map<String, dynamic>? extra,
  }) async {
    _requireOpen();
    if (_loader == null) return;
    _epoch++;
    _emptyPageChains.clear();
    final adapter = _adapter(edge.id, edge);
    final waiting = [
      for (final edgeAdapter in [..._edgeAdapters.values])
        ?edgeAdapter.handOver(),
      for (final nodeAdapter in [..._nodeAdapters.values])
        ?nodeAdapter.handOver(),
    ];
    // One change for the paging's listeners: every edge reset with the
    // first page loading (a listener that loads when nothing does never
    // sees the edge idle in between).
    final load = _pagination.batch(() {
      final resetNodes = {
        ..._nodeAdapters.keys,
        for (final id in _pagination.ids)
          if (!_isEdgeId(id) && !_pagination.getToken(id).isEmpty) id,
      };
      _pagination.resetAll(keepHints: true);
      _edgesStale = true;
      for (final id in resetNodes) {
        if (_isStaleNodeAfterReset(id)) _markStaleNode(id);
      }
      return adapter.load(replace: true, extra: extra);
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
    if (nodeId == null) {
      _staleNodes.remove(stateId);
      _knownNodeIds.remove(stateId);
    } else if (!stateId.startsWith('node:')) {
      _knownNodeIds.add(stateId);
    }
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
            _staleNodes.remove(stateId);
            _wholeSectionIds.remove(stateId);
            _nodeAdapters.remove(stateId)?.dispose();
            _pagination.reset(stateId);
            return;
          }
          final epoch = _epoch;
          final staleSeqBefore = _staleSeq;
          // Apply hints silently first so a tree build shows hinted branches
          // without firing synchronous listeners before item validation or
          // leaving leaked hints on failure.
          Map<String, bool>? mappedHints;
          Map<String, bool?>? priorHints;
          if (response.childHints case final hints? when hints.isNotEmpty) {
            mappedHints = {
              for (final MapEntry(:key, :value) in hints.entries)
                _stateIdOf(key): value,
            };
            for (final MapEntry(:key, :value) in mappedHints.entries) {
              final existing = _pagination.getHint(key);
              if (existing != value) {
                (priorHints ??= <String, bool?>{})[key] = existing;
              }
            }
            if (priorHints != null) {
              _pagination.applyConfigured(
                () => _pagination.setHints(mappedHints!),
              );
            }
          }
          var committed = false;
          try {
            if (nodeId != null) {
              final replace =
                  response.application == PageApplication.replace ||
                  mode == PageApplication.replace;
              final wasTree = _items.isTree;
              final dropped = replace
                  ? _items.keysBelow(nodeId)
                  : const <String>{};
              final belowIds = replace
                  ? [
                      ...?(wasTree ? dropped : _items.nodesBelow(nodeId))?.map(
                        _stateIdOf,
                      ),
                    ]
                  : const <String>[];
              final wasEmpty =
                  !wasTree &&
                  !replace &&
                  initial &&
                  _items.keysBelow(nodeId).isEmpty;
              _items.putChildren(nodeId, response.items, dropped: dropped);
              committed = true;
              if (epoch == _epoch && _items.isOpen) {
                if (!wasTree && !_items.isTree && (replace || wasEmpty)) {
                  _wholeSectionIds.add(stateId);
                }
                if (replace) {
                  if (_staleNodes[stateId] case final seq?
                      when seq <= staleSeqBefore) {
                    _staleNodes.remove(stateId);
                  }
                  _replacing(
                    belowIds,
                    except: stateId,
                    maxStaleSeq: staleSeqBefore,
                    epoch: epoch,
                  );
                }
              }
            } else {
              var application = response.application ?? mode;
              if (response.application == null &&
                  mode == PageApplication.replace &&
                  !_edgesStale) {
                // Another edge's first page already replaced the stale rows:
                // extend it instead of dropping it.
                application =
                    id == PaginationEdge.leading.id ||
                        id == PaginationEdge.top.id
                    ? PageApplication.prepend
                    : PageApplication.append;
              }
              switch (application) {
                case PageApplication.replace:
                  _items.replaceAll(response.items);
                  committed = true;
                  if (epoch == _epoch && _items.isOpen) {
                    _edgesStale = false;
                    _staleNodes.removeWhere((_, seq) => seq <= staleSeqBefore);
                    _replacing(
                      {
                        ..._nodeAdapters.keys,
                        for (final stateId in _pagination.ids)
                          if (!_isEdgeId(stateId)) stateId,
                      },
                      maxStaleSeq: staleSeqBefore,
                      epoch: epoch,
                    );
                  }
                case PageApplication.prepend:
                  _items.prepend(response.items);
                  committed = true;
                  if (mode == PageApplication.replace &&
                      epoch == _epoch &&
                      _items.isOpen) {
                    _edgesStale = false;
                  }
                case PageApplication.append:
                  _items.append(response.items);
                  committed = true;
                  if (mode == PageApplication.replace &&
                      epoch == _epoch &&
                      _items.isOpen) {
                    _edgesStale = false;
                  }
              }
            }
          } catch (_) {
            if (!committed &&
                priorHints != null &&
                epoch == _epoch &&
                _items.isOpen &&
                !_pagination.isDisposed) {
              _pagination.applyConfigured(() {
                for (final MapEntry(:key, :value) in priorHints!.entries) {
                  if (value == null) {
                    _pagination.clearHint(key);
                  } else {
                    _pagination.setHint(key, hasMore: value);
                  }
                }
              });
            }
            rethrow;
          }
          if (priorHints != null &&
              epoch == _epoch &&
              _items.isOpen &&
              !_pagination.isDisposed &&
              !_pagination.isRegistered(stateId)) {
            final changedKey = priorHints.keys.first;
            final current = _pagination.getHint(changedKey);
            if (current != null) {
              _pagination
                ..applyConfigured(() => _pagination.clearHint(changedKey))
                ..setHint(changedKey, hasMore: current);
            }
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
    if (!stateId.startsWith('node:')) _knownNodeIds.add(stateId);
    if (_loader == null || !_pagination.canLoad(stateId)) return;
    await _adapter(nodeId, edge, nodeId: nodeId).load(
      replace: _isStaleNode(stateId),
      extra: extra == null ? null : {...extra, 'nodeId': nodeId},
    );
  }

  // Whether the node with state [id] replaces what it holds on its next first
  // page after its paging was reset: every tree node, and group sections whose
  // rows all came from their own pages.
  bool _isStaleNodeAfterReset(String id) =>
      _items.isTree || _wholeSectionIds.contains(id);

  // A replacing page drops the children of the nodes with [ids]: none of them
  // is stale any more, and their paging starts again, since pages they
  // loaded meanwhile (after the refresh began) are gone. Only a first page
  // in flight is kept: it lands after the replacement.
  void _replacing(
    Iterable<String> ids, {
    required int maxStaleSeq,
    required int epoch,
    String? except,
  }) {
    for (final id in [...ids]) {
      if (epoch != _epoch || !_items.isOpen) return;
      if (id == except) continue;
      if (_staleNodes[id] case final seq? when seq > maxStaleSeq) {
        continue;
      }
      _staleNodes.remove(id);
      _wholeSectionIds.remove(id);
      if (_pagination.isLoading(id) && _pagination.getToken(id).isEmpty) {
        continue;
      }
      final adapter = _nodeAdapters.remove(id);
      adapter?.dispose();
      final state = _pagination.getState(id);
      if (adapter != null || (state != null && state != const EdgeState())) {
        _pagination.reset(id);
      }
    }
  }

  /// Loads the first page of the children of [nodeId] in place of all of them.
  Future<void> refreshChildren(
    String nodeId,
    PaginationEdge edge, {
    Map<String, dynamic>? extra,
  }) async {
    _requireOpen();
    final below = _items.nodesBelow(nodeId)?.toList(growable: false);
    if (_loader == null || below == null) return;
    final waiting = <Completer<void>>[];
    // One change for the paging's listeners, as in [refresh]: the node and
    // its descendants reset with the node's first page loading.
    final load = _pagination.batch(() {
      for (final nested in below) {
        final nestedStateId = _stateIdOf(nested);
        if (!nestedStateId.startsWith('node:')) {
          _knownNodeIds.add(nestedStateId);
        }
        final wasLoaded = !_pagination.getToken(nestedStateId).isEmpty;
        _pagination.reset(nestedStateId);
        if (_nodeAdapters[nestedStateId] case final adapter?) {
          if (adapter.handOver() case final completer?) waiting.add(completer);
          if (_isStaleNodeAfterReset(nestedStateId)) {
            _markStaleNode(nestedStateId);
          }
        } else if (wasLoaded && _isStaleNodeAfterReset(nestedStateId)) {
          _markStaleNode(nestedStateId);
        }
      }
      final adapter = _adapter(nodeId, edge, nodeId: nodeId);
      if (adapter.handOver() case final completer?) waiting.add(completer);
      final stateId = _stateIdOf(nodeId);
      _pagination.reset(stateId);
      _markStaleNode(stateId);
      return adapter.load(
        replace: true,
        extra: extra == null ? null : {...extra, 'nodeId': nodeId},
      );
    });
    await _settleWith(load, waiting);
  }

  /// Gives up what loads, for good.
  void dispose() {
    _epoch++;
    _emptyPageChains.clear();
    final edgeAdapters = [..._edgeAdapters.values];
    final nodeAdapters = [..._nodeAdapters.values];
    _edgeAdapters.clear();
    _nodeAdapters.clear();
    for (final adapter in edgeAdapters) {
      adapter.dispose();
    }
    for (final adapter in nodeAdapters) {
      adapter.dispose();
    }
    _wholeSectionIds.clear();
    _knownNodeIds.clear();
    _edgesStale = false;
    _staleNodes.clear();
    _loader = null;
  }
}
