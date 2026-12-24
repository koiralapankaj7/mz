part of '../../../pagination.dart';

// =============================================================================
// Page Tokens
// =============================================================================

/// {@template mz_collection.page_token}
/// Represents a position in paginated data.
///
/// Tokens are immutable identifiers that tell a data source where to fetch the
/// next page from.
///
/// Built-in tokens:
///
/// * [EmptyToken]: initial state before any pagination has occurred.
/// * [OffsetToken]: offset-based pagination (offset plus optional total).
/// * [CursorToken]: cursor-based pagination (opaque string cursor).
/// * [EndToken]: sentinel indicating no more data is available.
///
/// Subclasses can extend [PageToken] for custom pagination schemes:
///
/// ```dart
/// class GridToken extends PageToken {
///   const GridToken(this.row, this.column);
///   final int row;
///   final int column;
/// }
/// ```
/// {@endtemplate}
abstract class PageToken {
  /// Creates a [PageToken] for const subclasses.
  const PageToken();

  /// Creates an [OffsetToken] at [offset] with an optional [total] count.
  const factory PageToken.offset(int offset, {int? total}) = OffsetToken;

  /// Creates a [CursorToken] wrapping [cursor].
  const factory PageToken.cursor(String cursor) = CursorToken;

  /// The initial empty token before any page has been fetched.
  static const PageToken empty = EmptyToken();

  /// The terminal token indicating that no further pages exist.
  static const PageToken end = EndToken();

  /// Whether this token represents the end of data.
  bool get isEnd => this is EndToken;

  /// Whether this token is empty (initial state).
  bool get isEmpty => this is EmptyToken;

  /// Whether this token points to a subsequent page to load.
  bool get hasMore => !isEnd && !isEmpty;
}

/// The initial empty [PageToken] before any pagination has occurred.
@immutable
class EmptyToken extends PageToken {
  /// Creates an [EmptyToken].
  const EmptyToken();

  @override
  bool operator ==(Object other) => other is EmptyToken;

  @override
  int get hashCode => (EmptyToken).hashCode;

  @override
  String toString() => 'EmptyToken';
}

/// The terminal [PageToken] indicating that no more pages are available.
@immutable
class EndToken extends PageToken {
  /// Creates an [EndToken].
  const EndToken();

  @override
  bool operator ==(Object other) => other is EndToken;

  @override
  int get hashCode => (EndToken).hashCode;

  @override
  String toString() => 'EndToken';
}

/// An offset-based [PageToken] for offset/limit pagination APIs.
///
/// ```dart
/// const first = OffsetToken(0);
/// const second = OffsetToken(20, total: 100);
/// ```
@immutable
class OffsetToken extends PageToken {
  /// Creates an [OffsetToken] at [offset] with an optional [total] item count.
  const OffsetToken(this.offset, {this.total});

  /// The zero-based offset position.
  final int offset;

  /// The total number of items if known by the server, or `null` otherwise.
  final int? total;

  /// Returns whether more items remain after loading [currentCount] items from
  /// [offset].
  ///
  /// Returns `true` when [total] is `null`.
  bool hasMoreItems(int currentCount) {
    final t = total;
    if (t == null) return true;
    return offset + currentCount < t;
  }

  @override
  bool operator ==(Object other) =>
      other is OffsetToken && other.offset == offset && other.total == total;

  @override
  int get hashCode => Object.hash(offset, total);

  @override
  String toString() =>
      'OffsetToken($offset${total != null ? ', total: $total' : ''})';
}

/// A cursor-based [PageToken] wrapping an opaque server cursor string.
///
/// ```dart
/// const token = CursorToken('eyJpZCI6MTIzfQ==');
/// ```
@immutable
class CursorToken extends PageToken {
  /// Creates a [CursorToken] wrapping [cursor].
  const CursorToken(this.cursor);

  /// The opaque cursor string returned by the server.
  final String cursor;

  @override
  bool operator ==(Object other) =>
      other is CursorToken && other.cursor == cursor;

  @override
  int get hashCode => cursor.hashCode;

  @override
  String toString() => 'CursorToken($cursor)';
}

// =============================================================================
// Pagination Edge
// =============================================================================

/// {@template mz_collection.pagination_edge}
/// Identifies a direction or edge where pagination occurs.
///
/// Built-in edges:
///
/// * Vertical lists: [PaginationEdge.leading] / [PaginationEdge.top] for older
///   or previous items, and [PaginationEdge.trailing] / [PaginationEdge.bottom]
///   for newer or next items.
/// * Horizontal lists: [PaginationEdge.left] and [PaginationEdge.right].
/// * Node- or group-scoped loads: [PaginationEdge.none].
///
/// Custom edges can be constructed for specialized layouts such as graphs:
///
/// ```dart
/// const ancestorsEdge = PaginationEdge('ancestors');
/// const descendantsEdge = PaginationEdge('descendants');
/// ```
/// {@endtemplate}
@immutable
class PaginationEdge {
  /// Creates a [PaginationEdge] with the given [id].
  ///
  /// A custom edge needs an [id] that no group and no item of a tree has: the
  /// state of their pages is kept next to it ([PaginationEdge.node]).
  const PaginationEdge(this.id);

  /// Creates the [PaginationEdge] that the pages below the group or the item
  /// with [nodeId] have in a [PaginationState].
  ///
  /// Its [id] is [nodeId], or another one if that names a common edge, such as
  /// `'trailing'`.
  ///
  /// ```dart
  /// final edge = PaginationEdge.node(nodeId);
  /// if (controller.pagination.isLoading(edge.id)) {
  ///   // Show that the children of the node are loading.
  /// }
  /// ```
  factory PaginationEdge.node(String nodeId) => PaginationEdge(
    _common.contains(nodeId) || nodeId.startsWith(_nodePrefix)
        ? '$_nodePrefix$nodeId'
        : nodeId,
  );

  static const _nodePrefix = 'node:';

  static const _common = {
    'leading',
    'trailing',
    'top',
    'bottom',
    'left',
    'right',
    'none',
  };

  /// The unique identifier for this edge.
  final String id;

  // ---------------------------------------------------------------------------
  // Common edges
  // ---------------------------------------------------------------------------

  /// The leading edge (top in vertical, left in horizontal LTR layouts).
  static const leading = PaginationEdge('leading');

  /// The trailing edge (bottom in vertical, right in horizontal LTR layouts).
  static const trailing = PaginationEdge('trailing');

  /// The top edge (vertical alias for [leading]).
  static const top = PaginationEdge('top');

  /// The bottom edge (vertical alias for [trailing]).
  static const bottom = PaginationEdge('bottom');

  /// The left edge for horizontal or 2D grid layouts.
  static const left = PaginationEdge('left');

  /// The right edge for horizontal or 2D grid layouts.
  static const right = PaginationEdge('right');

  /// Sentinel edge for node- or group-scoped pagination without a scroll
  /// direction.
  ///
  /// Loaders dispatching on edge should treat [none] as indicating that the
  /// scope is carried in request metadata rather than a list edge.
  static const none = PaginationEdge('none');

  @override
  bool operator ==(Object other) => other is PaginationEdge && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'PaginationEdge($id)';
}

// =============================================================================
// Edge State
// =============================================================================

/// The loading lifecycle status of a single pagination edge or trigger.
enum LoadingStatus {
  /// Ready to load, with no request currently in flight.
  idle,

  /// Actively loading a page.
  loading,

  /// The most recent load attempt failed with an error.
  error,

  /// All available pages have been loaded.
  exhausted,
}

/// {@template mz_collection.edge_state}
/// Immutable pagination state for a single edge or trigger identifier.
///
/// Tracks the next [token], current [status], last [error], and [retryCount].
/// {@endtemplate}
@immutable
class EdgeState {
  /// Creates an [EdgeState].
  ///
  /// Defaults to [token] of `const EmptyToken()`, [status] of
  /// [LoadingStatus.idle], `null` [error], and [retryCount] of `0`.
  const EdgeState({
    this.token = const EmptyToken(),
    this.status = LoadingStatus.idle,
    this.error,
    this.retryCount = 0,
  });

  /// The token used for the next page request.
  ///
  /// Defaults to `const EmptyToken()`.
  final PageToken token;

  /// The current loading status.
  ///
  /// Defaults to [LoadingStatus.idle].
  final LoadingStatus status;

  /// The error from the most recent failed load attempt, or `null` if none.
  final Object? error;

  /// The number of consecutive failed attempts since the last success or reset.
  ///
  /// Defaults to `0`.
  final int retryCount;

  /// Whether this edge can start another load.
  bool get canLoad =>
      status != LoadingStatus.loading &&
      status != LoadingStatus.exhausted &&
      !token.isEnd;

  /// Whether this edge is currently loading.
  bool get isLoading => status == LoadingStatus.loading;

  /// Whether this edge is in [LoadingStatus.error].
  bool get hasError => status == LoadingStatus.error;

  /// Whether this edge has no more data to load.
  bool get isExhausted => status == LoadingStatus.exhausted || token.isEnd;

  /// Returns a copy of this state with the given fields replaced.
  ///
  /// When [clearError] is `true`, [error] is cleared to `null`.
  EdgeState copyWith({
    PageToken? token,
    LoadingStatus? status,
    Object? error,
    int? retryCount,
    bool clearError = false,
  }) {
    return EdgeState(
      token: token ?? this.token,
      status: status ?? this.status,
      error: clearError ? null : (error ?? this.error),
      retryCount: retryCount ?? this.retryCount,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EdgeState &&
          token == other.token &&
          status == other.status &&
          error == other.error &&
          retryCount == other.retryCount;

  @override
  int get hashCode => Object.hash(EdgeState, token, status, error, retryCount);

  @override
  String toString() {
    final errorPart = error != null ? ', error: $error' : '';
    return 'EdgeState(token: $token, status: $status$errorPart)';
  }
}

// =============================================================================
// Pagination State
// =============================================================================

/// {@template mz_collection.pagination_state}
/// Manages pagination state for one or more string-identified contexts.
///
/// Each pagination context is keyed by an opaque string identifier, supporting:
///
/// * Simple lists: `'trailing'`, `'leading'`.
/// * Tree nodes or groups: `'folder_1'`, `'folder_1/subfolder'`.
/// * Grids: `'row_5'`, `'column_3'`.
/// * Any custom identifier scheme.
///
/// ```dart
/// final state = PaginationState();
/// state.register('trailing');
/// state.startLoading('trailing');
/// state.complete('trailing', nextToken: const PageToken.offset(20));
/// if (state.canLoad('trailing')) {
///   // Ready for the next page.
/// }
/// ```
///
/// See also:
///
/// * [EdgeState], which holds the per-ID token, status, and error.
/// * [PaginationSnapshot], which serializes offset-based state.
/// * [Paginator], which pairs flat-edge state with a [PaginationState] of
///   per-trigger contexts.
/// {@endtemplate}
class PaginationState with ChangeListenable {
  /// Creates a [PaginationState], optionally registering [ids].
  PaginationState({Iterable<String>? ids}) {
    if (ids != null) {
      ids.forEach(register);
    }
  }

  bool _disposed = false;

  @override
  void addListener(ChangeListener listener) {
    if (isDisposed) return;
    super.addListener(listener);
  }

  /// Delivers a change notification, coalescing calls inside [batch] until
  /// the outermost batch finishes.
  @override
  void notifyChanged() {
    if (_batchDepth > 0) {
      _batchChanged = true;
      return;
    }
    super.notifyChanged();
  }

  int _batchDepth = 0;

  // Whether the batch in progress changed anything.
  bool _batchChanged = false;

  /// Runs [changes] as a single coalesced notification batch.
  ///
  /// Listeners are notified at most once after [changes] returns if anything
  /// changed, preventing intermediate states (such as idle between reset and
  /// startLoading during a refresh) from being observed. Nested batches
  /// coalesce into the outermost batch.
  R batch<R>(R Function() changes) {
    _batchDepth++;
    try {
      return changes();
    } finally {
      if (--_batchDepth == 0 && _batchChanged) {
        _batchChanged = false;
        super.notifyChanged();
      }
    }
  }

  // ---------------------------------------------------------------------------
  // State Storage
  // ---------------------------------------------------------------------------

  // Unified state map: ID -> EdgeState.
  final Map<String, EdgeState> _states = {};

  // Hints for IDs that may have more data (for example, nodes with children).
  final Map<String, bool> _hints = {};

  // ---------------------------------------------------------------------------
  // Registration
  // ---------------------------------------------------------------------------

  /// Registers a pagination context for [id].
  ///
  /// The registered ID starts idle with [initialToken] (or [EmptyToken]).
  /// Registering an already-registered ID replaces its token, loading status,
  /// error, and retry count while keeping its hint; [isRegistered] can be
  /// checked first to preserve existing state.
  ///
  /// [initialToken] is not stored separately, so [reset], [resetAll], and
  /// [restoreState] do not revert to it.
  void register(String id, {PageToken? initialToken}) {
    if (isDisposed) return;
    _states[id] = EdgeState(token: initialToken ?? PageToken.empty);
    notifyChanged();
  }

  /// Registers every ID in [ids] as idle with [EmptyToken] and notifies once.
  ///
  /// As with [register], an already-registered ID has its state replaced while
  /// its hint is preserved.
  void registerAll(Iterable<String> ids) {
    if (isDisposed) return;
    for (final id in ids) {
      _states[id] = const EdgeState();
    }
    notifyChanged();
  }

  /// Removes the pagination state and any hint for [id].
  void unregister(String id) {
    final hadState = _states.remove(id) != null;
    final hadHint = _hints.remove(id) != null;
    if (hadState || hadHint) {
      notifyChanged();
    }
  }

  /// Returns whether [id] is registered.
  bool isRegistered(String id) => _states.containsKey(id);

  /// All registered pagination context identifiers.
  Iterable<String> get ids => _states.keys;

  /// The number of registered pagination contexts.
  int get count => _states.length;

  // ---------------------------------------------------------------------------
  // Loading Lifecycle
  // ---------------------------------------------------------------------------

  /// Marks [id] as loading and returns whether loading started.
  ///
  /// Auto-registers [id] if it is not yet registered. Returns `false` if
  /// disposed, already loading, or exhausted.
  bool startLoading(String id) {
    if (isDisposed) return false;
    var state = _states[id];

    // Auto-register if not exists
    if (state == null) {
      state = const EdgeState();
      _states[id] = state;
    }

    if (!state.canLoad) return false;

    _states[id] = state.copyWith(
      status: LoadingStatus.loading,
      clearError: true,
    );
    notifyChanged();
    return true;
  }

  /// Marks [id] as having completed a page load.
  ///
  /// When [nextToken] is `null` or an [EndToken], [id] is marked
  /// [LoadingStatus.exhausted] and its hint is cleared.
  ///
  /// [id] does not need to be in [LoadingStatus.loading]: a completion that
  /// arrives after [reset], [resetAll], or a repeated [register] still
  /// applies. Callers whose requests may outlive a reset should check
  /// [isLoading] or generation tracking before calling [complete].
  void complete(String id, {PageToken? nextToken}) {
    if (isDisposed) return;
    final state = _states[id];
    if (state == null) return;

    final isExhausted = nextToken == null || nextToken.isEnd;
    _states[id] = state.copyWith(
      token: nextToken ?? PageToken.end,
      status: isExhausted ? LoadingStatus.exhausted : LoadingStatus.idle,
      retryCount: 0,
      clearError: true,
    );

    // If exhausted, clear hint
    if (isExhausted) {
      _hints.remove(id);
    }

    notifyChanged();
  }

  /// Marks [id] as failed with [error] and increments its retry count.
  void fail(String id, Object error) {
    if (isDisposed) return;
    final state = _states[id];
    if (state == null) return;

    _states[id] = state.copyWith(
      status: LoadingStatus.error,
      error: error,
      retryCount: state.retryCount + 1,
    );
    notifyChanged();
  }

  /// Resets a registered [id] to idle with [token] (or [EmptyToken]), clearing
  /// its error and retry count.
  ///
  /// Does nothing if [id] is not registered or this state is disposed. Because
  /// `initialToken` passed to [register] is not remembered, supply [token]
  /// explicitly when restarting from a non-empty token.
  ///
  /// Unlike [resetAll], hints are kept by default ([keepHint] defaults to
  /// `true`); setting [keepHint] to `false` removes the hint for [id].
  void reset(String id, {PageToken? token, bool keepHint = true}) {
    if (isDisposed) return;
    if (!_states.containsKey(id)) return;

    _states[id] = EdgeState(token: token ?? PageToken.empty);
    if (!keepHint) {
      _hints.remove(id);
    }
    notifyChanged();
  }

  /// Resets every registered ID to idle with [EmptyToken], clearing all errors
  /// and retry counts.
  ///
  /// Initial tokens previously passed to [register] are not restored. Unlike
  /// [reset], hints are cleared by default ([keepHints] defaults to `false`);
  /// setting [keepHints] to `true` preserves existing hints.
  void resetAll({bool keepHints = false}) {
    if (isDisposed) return;
    for (final id in _states.keys) {
      _states[id] = const EdgeState();
    }
    if (!keepHints) {
      _hints.clear();
    }
    notifyChanged();
  }

  /// Permanently closes this state via [close] and releases tokens, errors,
  /// and hints without notifying listeners.
  ///
  /// A [Paginator] disposes only state it created internally; caller-supplied
  /// state remains open until its owner disposes it. Idempotent when called
  /// more than once; after disposal mutating calls are ignored and new
  /// listener registrations are not added.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _states.clear();
    _hints.clear();
    super.dispose();
    close();
  }

  // ---------------------------------------------------------------------------
  // Queries
  // ---------------------------------------------------------------------------

  /// Returns the [EdgeState] for [id], or `null` if [id] is not registered.
  EdgeState? getState(String id) => _states[id];

  /// Returns the current [PageToken] for [id], or [PageToken.empty] if
  /// unregistered.
  PageToken getToken(String id) => _states[id]?.token ?? PageToken.empty;

  /// Returns whether [id] can load more data.
  ///
  /// Returns `true` when [id] is registered and neither loading nor exhausted,
  /// or when [id] is unregistered but has a `true` hint.
  bool canLoad(String id) {
    final state = _states[id];
    if (state != null) return state.canLoad;
    // Not registered but has hint - can start loading
    return _hints[id] ?? false;
  }

  /// Returns whether [id] is currently loading.
  bool isLoading(String id) => _states[id]?.isLoading ?? false;

  /// Returns whether [id] is currently in an error state.
  bool hasError(String id) => _states[id]?.hasError ?? false;

  /// Returns whether [id] is exhausted (no more data).
  bool isExhausted(String id) => _states[id]?.isExhausted ?? false;

  /// Returns the recorded error for [id], or `null` if none.
  Object? getError(String id) => _states[id]?.error;

  /// Whether any registered ID is currently loading.
  bool get isAnyLoading => _states.values.any((e) => e.isLoading);

  /// Whether at least one ID is registered and every registered ID is
  /// exhausted.
  bool get isAllExhausted =>
      _states.isNotEmpty && _states.values.every((e) => e.isExhausted);

  /// The registered IDs that can currently load more data.
  Iterable<String> get loadableIds =>
      _states.entries.where((e) => e.value.canLoad).map((e) => e.key);

  // ---------------------------------------------------------------------------
  // Hints (for lazy loading, e.g., "has children")
  // ---------------------------------------------------------------------------

  /// Sets a lazy-loading hint for [id].
  ///
  /// Indicates whether [id] may have unloaded data even before registration
  /// (for example, marking tree nodes that have unloaded children).
  void setHint(String id, {required bool hasMore}) {
    if (isDisposed) return;
    if (_hints[id] != hasMore) {
      _hints[id] = hasMore;
      notifyChanged();
    }
  }

  /// Sets lazy-loading hints for multiple IDs in [hints] with at most one
  /// notification.
  void setHints(Map<String, bool> hints) {
    if (isDisposed) return;
    var changed = false;
    for (final entry in hints.entries) {
      if (_hints[entry.key] != entry.value) {
        _hints[entry.key] = entry.value;
        changed = true;
      }
    }
    if (changed) notifyChanged();
  }

  /// Returns the hint for [id], or `null` if no hint is set.
  bool? getHint(String id) => _hints[id];

  /// Returns whether [id] has a `true` "has more" hint.
  bool hasHint(String id) => _hints[id] ?? false;

  /// Clears any hint stored for [id].
  void clearHint(String id) {
    if (_hints.remove(id) != null) {
      notifyChanged();
    }
  }

  /// All IDs that currently have a hint set, whether `true` or `false`.
  ///
  /// [clearHint] removes an ID from this iterable. Filtering with [hasHint]
  /// (`hintedIds.where(hasHint)`) yields only IDs hinted to have more data.
  Iterable<String> get hintedIds => _hints.keys;

  // ---------------------------------------------------------------------------
  // Convenience for PaginationEdge compatibility
  // ---------------------------------------------------------------------------

  /// Registers [edge] by its [PaginationEdge.id].
  void addEdge(PaginationEdge edge, {PageToken? initialToken}) {
    register(edge.id, initialToken: initialToken);
  }

  /// Registers all edges in [edges] by their identifiers.
  void addEdges(Iterable<PaginationEdge> edges) {
    registerAll(edges.map((e) => e.id));
  }

  /// Unregisters [edge] by its [PaginationEdge.id].
  void removeEdge(PaginationEdge edge) => unregister(edge.id);

  /// Returns whether [edge] is registered.
  bool hasEdge(PaginationEdge edge) => isRegistered(edge.id);

  // ---------------------------------------------------------------------------
  // toString
  // ---------------------------------------------------------------------------

  @override
  String toString() {
    final buffer = StringBuffer('PaginationState(')
      ..write(
        _states.entries
            .map((e) => '${e.key}: ${e.value.status.name}')
            .join(', '),
      );
    if (_hints.isNotEmpty) {
      buffer.write(', hints: ${_hints.length}');
    }
    buffer.write(')');
    return buffer.toString();
  }

  // ---------------------------------------------------------------------------
  // State Serialization
  // ---------------------------------------------------------------------------

  /// Captures a [PaginationSnapshot] of the current offset-based tokens.
  ///
  /// Only [OffsetToken] values are serializable; cursor-based tokens are
  /// typically session-specific and are omitted.
  PaginationSnapshot captureState() {
    final offsets = <String, int>{};

    for (final entry in _states.entries) {
      final token = entry.value.token;
      if (token is OffsetToken) {
        offsets[entry.key] = token.offset;
      }
    }

    return PaginationSnapshot.fromOffsets(offsets);
  }

  /// Restores offset-based pagination state from [snapshot].
  ///
  /// Registered IDs absent from [snapshot] are reset to an idle [EdgeState],
  /// and IDs present in [snapshot] are restored (or auto-registered) with
  /// their saved [OffsetToken]. Ignored after [dispose].
  void restoreState(PaginationSnapshot snapshot) {
    if (isDisposed) return;
    // Reset existing IDs not in snapshot
    for (final id in _states.keys) {
      if (!snapshot.offsets.containsKey(id)) {
        _states[id] = const EdgeState();
      }
    }

    // Restore/register IDs from snapshot
    for (final entry in snapshot.offsets.entries) {
      _states[entry.key] = EdgeState(token: OffsetToken(entry.value));
    }

    notifyChanged();
  }
}

// =============================================================================
// Pagination Snapshot (Serialization)
// =============================================================================

/// {@template mz_collection.pagination_snapshot}
/// A serializable snapshot of offset-based pagination state.
///
/// Persists per-edge offsets for deep linking or restoring scroll position.
/// Only [OffsetToken] values are serializable; cursor-based tokens are
/// typically session-specific and are omitted.
///
/// ```dart
/// final snapshot = pagination.captureState();
/// final json = snapshot.toJson();
/// final fromJson = PaginationSnapshot.fromJson(json);
///
/// final query = snapshot.toQueryString();
/// final fromQuery = PaginationSnapshot.fromQueryString(query);
/// ```
///
/// See also:
///
/// * [PaginationState.captureState], which captures a snapshot from live
///   state.
/// * [PaginationState.restoreState], which restores state from a snapshot.
/// {@endtemplate}
@immutable
class PaginationSnapshot {
  const PaginationSnapshot._(this._offsets);

  /// Creates an empty [PaginationSnapshot].
  const PaginationSnapshot.empty() : _offsets = const {};

  /// Creates a [PaginationSnapshot] from per-edge [offsets].
  factory PaginationSnapshot.fromOffsets(Map<String, int> offsets) {
    if (offsets.isEmpty) return const PaginationSnapshot.empty();
    return PaginationSnapshot._(Map.unmodifiable(offsets));
  }

  /// Creates a [PaginationSnapshot] from a JSON map.
  ///
  /// Expects an `'offsets'` map of string edge IDs to integer offsets. As with
  /// [PaginationSnapshot.fromQueryString], malformed input is skipped rather
  /// than throwing: a missing or non-map `'offsets'` entry yields an empty
  /// snapshot, and entries with non-string keys or non-integer values are
  /// ignored.
  factory PaginationSnapshot.fromJson(Map<String, dynamic> json) {
    final offsetsMap = json['offsets'];
    if (offsetsMap is! Map || offsetsMap.isEmpty) {
      return const PaginationSnapshot.empty();
    }

    final offsets = <String, int>{};
    for (final MapEntry(:key, :value) in offsetsMap.entries) {
      if (key is String && value is int) offsets[key] = value;
    }

    if (offsets.isEmpty) return const PaginationSnapshot.empty();
    return PaginationSnapshot._(Map.unmodifiable(offsets));
  }

  /// Creates a [PaginationSnapshot] from a URL query string.
  ///
  /// Parses `page.<edgeId>=<offset>` parameters. Parameters that are malformed
  /// or whose value is not a valid integer are skipped.
  factory PaginationSnapshot.fromQueryString(String queryString) {
    if (queryString.isEmpty) return const PaginationSnapshot.empty();

    final offsets = <String, int>{};
    for (final pair in queryString.split('&')) {
      final separator = pair.indexOf('=');
      if (separator < 0) continue;
      final key = _decodeQueryComponent(pair.substring(0, separator));
      final value = _decodeQueryComponent(pair.substring(separator + 1));
      if (key == null || value == null || !key.startsWith('page.')) continue;

      final edgeId = key.substring(5); // Remove 'page.' prefix
      if (edgeId.isEmpty) continue;

      final offset = int.tryParse(value);
      if (offset != null) {
        offsets[edgeId] = offset;
      }
    }

    if (offsets.isEmpty) return const PaginationSnapshot.empty();
    return PaginationSnapshot._(Map.unmodifiable(offsets));
  }

  // ASCII text whose every `%` starts a two-digit hex escape.
  static final _wellFormedComponent = RegExp(
    r'^(?:[\x00-\x24\x26-\x7F]|%[0-9A-Fa-f]{2})*$',
  );

  // Decodes one query component, or returns null when it is malformed.
  static String? _decodeQueryComponent(String component) {
    if (!_wellFormedComponent.hasMatch(component)) return null;
    try {
      return Uri.decodeQueryComponent(component);
    } on FormatException {
      return null;
    }
  }

  final Map<String, int> _offsets;

  /// Returns the saved offset for [edgeId], or `null` if absent.
  int? operator [](String edgeId) => _offsets[edgeId];

  /// The edge IDs that have offsets in this snapshot.
  Iterable<String> get edgeIds => _offsets.keys;

  /// An unmodifiable map of edge IDs to their saved offsets.
  Map<String, int> get offsets => _offsets;

  /// Whether this snapshot contains no edge offsets.
  bool get isEmpty => _offsets.isEmpty;

  /// Whether this snapshot contains at least one edge offset.
  bool get isNotEmpty => _offsets.isNotEmpty;

  /// The number of edges with offset state in this snapshot.
  int get length => _offsets.length;

  /// Converts this snapshot to a JSON-serializable map.
  ///
  /// The returned map can be encoded with `jsonEncode` and passed back to
  /// [PaginationSnapshot.fromJson].
  Map<String, dynamic> toJson() {
    return {'offsets': _offsets};
  }

  /// Converts this snapshot to a URL query string of the form
  /// `page.<edgeId>=<offset>`.
  ///
  /// Edge identifiers are URL-encoded. Empty snapshots return `''`.
  String toQueryString() {
    if (_offsets.isEmpty) return '';

    final parts = <String>[];
    for (final entry in _offsets.entries) {
      parts.add('page.${Uri.encodeComponent(entry.key)}=${entry.value}');
    }
    return parts.join('&');
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PaginationSnapshot) return false;
    if (_offsets.length != other._offsets.length) return false;
    for (final key in _offsets.keys) {
      if (_offsets[key] != other._offsets[key]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(
    _offsets.entries.map((e) => Object.hash(e.key, e.value)),
  );

  @override
  String toString() => 'PaginationSnapshot($_offsets)';
}
