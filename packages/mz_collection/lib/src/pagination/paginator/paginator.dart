part of '../../../pagination.dart';

/// Signature for a callback that fetches one page of paginated items.
///
/// Receives a [PaginationRequest] and returns a [Future] completing with a
/// [PageResponse] of items of type [T]. The token on [request] can carry
/// arbitrary consumer-defined state such as a cursor or node identifier.
typedef PageLoader<T> =
    Future<PageResponse<T>> Function(PaginationRequest request);

/// Base class for pagination state machines.
///
/// A [Paginator] coordinates:
///
/// * A [PageStore] of accumulated items.
/// * Per-edge loading, generation, and error state for flat pagination
///   (leading and trailing scroll edges).
/// * A [PaginationState] of per-trigger state for trigger-scoped pagination
///   (see [triggers]).
///
/// Subclasses ([InfinitePaginator] and [ManualPaginator]) select the flat-edge
/// driving policy. Trigger-scoped pagination is always available through
/// [triggers].
///
/// ```dart
/// final paginator = Paginator<String>.manual();
/// const request = BasicPaginationRequest(limit: 20);
/// final generation = paginator.onStart(request);
/// if (generation != null) {
///   paginator.onComplete(
///     request,
///     const PageResponse(items: ['a', 'b'], nextToken: EndToken()),
///     generation: generation,
///   );
/// }
/// ```
///
/// {@template mz_collection.Paginator.singleFlight}
/// When [singleFlight] is `true`, only one request is in flight at a time
/// across every key: [onStart] returns `null` without changing state while any
/// request is active, and [onComplete], [onError], or [invalidate] for any key
/// ends the active request. Single-flight mode suits loaders shared across
/// edges where concurrent requests must be serialized.
/// {@endtemplate}
///
/// See also:
///
/// * [InfinitePaginator], which drives automatic scroll-edge loading.
/// * [ManualPaginator], which loads only on explicit request.
/// * [PageStore], which stores accumulated page items.
/// * [PaginationState], which tracks per-trigger pagination state.
abstract class Paginator<T> with ChangeListenable {
  /// Creates a [Paginator] backed by [store] and [triggers].
  ///
  /// When [store] or [triggers] is omitted, this paginator creates and owns an
  /// internal instance that is disposed in [dispose]. [singleFlight] defaults
  /// to `false`. Subclasses are typically created through [Paginator.manual]
  /// or [Paginator.infinite].
  ///
  /// {@macro mz_collection.Paginator.singleFlight}
  Paginator({
    PageStore<T>? store,
    PaginationState? triggers,
    this.singleFlight = false,
  }) : _store = store ?? PageStore<T>(),
       _offset = store?.itemCount,
       _ownsStore = store == null,
       _triggers = triggers ?? PaginationState(),
       _ownsTriggers = triggers == null;

  /// Creates a [ManualPaginator] whose flat-edge loads run only on explicit
  /// request.
  factory Paginator.manual({
    PageStore<T>? store,
    PaginationState? triggers,
    bool singleFlight,
  }) = ManualPaginator<T>;

  /// Creates an [InfinitePaginator] intended for automatic scroll-edge
  /// pagination.
  factory Paginator.infinite({
    PageStore<T>? store,
    PaginationState? triggers,
    bool singleFlight,
  }) = InfinitePaginator<T>;

  /// Whether one request at a time is in flight across every key.
  ///
  /// Defaults to `false`.
  ///
  /// {@macro mz_collection.Paginator.singleFlight}
  final bool singleFlight;

  final PageStore<T> _store;
  final bool _ownsStore;
  bool _disposed = false;
  int _generation = 0;
  int _retirementEpoch = 0;

  @override
  void addListener(ChangeListener listener) {
    if (isDisposed) return;
    super.addListener(listener);
  }

  /// Notifies all registered listeners that this paginator has changed.
  ///
  /// Useful after mutating with `isDirty: false` to deliver a single
  /// notification when bulk updates finish. Ignored after [dispose].
  void notifyListeners() => notifyChanged();

  /// Whether pagination errors bypass this [Paginator]'s internal error state.
  ///
  /// When `true`, the caller is responsible for catching failures and calling
  /// [onError] after processing them. Defaults to `false`, routing errors
  /// through [error] and [hasError].
  bool ignoreError = false;

  // Keys with a request in flight; isLoading is true while any remains.
  final _loadingKeys = <Object?>{};

  // Recorded errors, most recently recorded last.
  final _errors = <Object?, PageError>{};

  // Per-key generation identities. Each onStart (or explicit bumpGeneration)
  // assigns a monotonic identity that reset cannot reuse. Later
  // onComplete/onError calls that pass an out-of-date generation are dropped
  // as stale.
  final _generations = <Object?, int>{};

  // Generation that recorded the current settled error for each key, so
  // invalidateGeneration can clear its own error once while the retired
  // generation still rejects late onComplete / duplicate onError callbacks.
  final _errorGenerations = <Object?, int>{};

  // Per-trigger pagination state machine tracking canLoad, isLoading,
  // getToken, hasError, isExhausted, and hints for each registered trigger ID.
  final PaginationState _triggers;
  final bool _ownsTriggers;

  /// The per-trigger pagination state managed alongside flat-edge loads.
  ///
  /// Each trigger identifier maps to an [EdgeState] inside this
  /// [PaginationState].
  PaginationState get triggers => _triggers;

  int? _offset;
  int? _maxOffset;

  // Whether the last completed response of each edge had a next page.
  final _hasMoreByEdge = <PaginationEdge, bool>{};

  /// Returns the generation and error bucket key for [request].
  ///
  /// Defaults to [PaginationRequest.edge]; subclasses may override this for
  /// finer-grained keying.
  @protected
  Object? keyFor(PaginationRequest request) => request.edge;

  /// Increments and returns the in-flight generation for [key].
  @protected
  int bumpGeneration(Object? key) {
    final next = ++_generation;
    _generations[key] = next;
    _errorGenerations.remove(key);
    return next;
  }

  /// Returns whether [generation] is no longer the latest for [key].
  @protected
  bool isStale(Object? key, int generation) => _generations[key] != generation;

  /// Marks any in-flight request for [key] (or all keys when [key] is `null`)
  /// as stale.
  ///
  /// [isLoading] remains `true` while a request for another key is still in
  /// flight.
  void cancel({Object? key}) {
    if (isDisposed) return;
    if (key == null) {
      _retirementEpoch++;
      _generations.clear();
      _errorGenerations.clear();
      _loadingKeys.clear();
    } else {
      _generations.remove(key);
      _errorGenerations.remove(key);
      _loadingKeys.remove(key);
    }
    notifyListeners();
  }

  /// Marks a new pagination request as starting and returns its generation
  /// token.
  ///
  /// Supplying the returned token to [onComplete] or [onError] ensures the
  /// result is dropped if a newer request for the same key supersedes it.
  /// Returns `null` after disposal, or when [singleFlight] is `true` and
  /// another request is already in flight.
  int? onStart(PaginationRequest request) {
    if (isDisposed || (singleFlight && isLoading)) return null;
    final key = keyFor(request);
    final gen = bumpGeneration(key);
    _loadingKeys.add(key);
    _errors.remove(key);
    notifyListeners();
    return gen;
  }

  /// Records a successful flat-pagination completion.
  ///
  /// When [generation] is supplied and does not match the latest generation
  /// for [request]'s key, the completion is dropped as stale. When [response]
  /// is non-null, its items are applied via [applyResponse] (appended by
  /// default, or prepended for [PaginationEdge.leading]).
  void onComplete(
    PaginationRequest request,
    PageResponse<T>? response, {
    int? generation,
    bool isDirty = true,
  }) {
    if (isDisposed) return;
    final key = keyFor(request);
    if (generation != null && isStale(key, generation)) return;
    if (response != null) {
      final epoch = _retirementEpoch;
      final applyingGeneration = _generations[key];
      applyResponse(request, response, isDirty: isDirty);
      if (isDisposed ||
          epoch != _retirementEpoch ||
          applyingGeneration != _generations[key]) {
        return;
      }
      _hasMoreByEdge[request.edge] = response.hasMore;
      _offset = _loadedOffset(request, response);
      _maxOffset ??= response.totalCount;
    }
    _endLoading(key, retireKey: true);
    _errors.remove(key);
    _errorGenerations.remove(key);
    if (isDirty && !isDisposed) notifyListeners();
  }

  // Ends the request in flight for key (with singleFlight, the one in
  // flight for any key). Returns whether one was in flight.
  // When [retireKey] is true, removes [key]'s active generation so late or
  // duplicate callbacks for the completed/invalidated generation are dropped.
  // In singleFlight mode, any other keys whose in-flight requests were cleared
  // are retired too so their stale callbacks cannot disturb a newer load.
  bool _endLoading(Object? key, {required bool retireKey}) {
    if (!singleFlight) {
      if (retireKey) _generations.remove(key);
      return _loadingKeys.remove(key);
    }
    final wasLoading = _loadingKeys.isNotEmpty;
    for (final activeKey in _loadingKeys) {
      if (retireKey || activeKey != key) {
        _generations.remove(activeKey);
      }
    }
    if (retireKey) _generations.remove(key);
    _loadingKeys.clear();
    return wasLoading;
  }

  // End offset of the loaded range after response for request.
  // A trailing request with an OffsetToken loads from that offset; any
  // other request extends the range by the number of items received.
  int _loadedOffset(PaginationRequest request, PageResponse<T> response) {
    final token = request.token;
    final count = response.items.length;
    if (request.edge != PaginationEdge.leading && token is OffsetToken) {
      return token.offset + count;
    }
    return (_offset ?? 0) + count;
  }

  /// Applies a non-stale [response] to the backing store.
  ///
  /// Subclasses may override this method together with [clearStore] to write
  /// responses directly into caller-owned storage. [onComplete] calls this
  /// only after disposal and generation checks pass. [isDirty] defaults to
  /// `true` and forwards to [PageStore.addResponse].
  @protected
  void applyResponse(
    PaginationRequest request,
    PageResponse<T> response, {
    bool isDirty = true,
  }) {
    _store.addResponse(
      response,
      prepend: request.edge == PaginationEdge.leading,
      isDirty: isDirty,
    );
  }

  /// Records a flat-pagination failure for [error]'s request.
  ///
  /// When [generation] is supplied and is no longer the latest for the
  /// request's key, the error is dropped as stale. Recorded failures are
  /// exposed via [hasError] and [error] until cleared by [invalidate] or
  /// [reset].
  void onError(PageError error, {int? generation}) {
    final key = keyFor(error.request);
    if (error == _errors[key] || isDisposed) return;
    if (generation != null && isStale(key, generation)) return;
    final settledGeneration = generation ?? _generations[key];
    _errors
      ..remove(key)
      ..[key] = error;
    // Retire [key]'s active generation so late onComplete or duplicate onError
    // callbacks for this failed request are rejected as stale, while recording
    // the settled error's generation for a one-shot invalidateGeneration.
    _endLoading(key, retireKey: true);
    if (settledGeneration != null) {
      _errorGenerations[key] = settledGeneration;
    } else {
      _errorGenerations.remove(key);
    }
    notifyListeners();
  }

  /// Clears the loading and error state for [request]'s key without modifying
  /// the store.
  ///
  /// Notifies listeners when state changed unless [isDirty] (which defaults to
  /// `true`) is `false`. Ignored after [dispose].
  void invalidate(PaginationRequest request, {bool isDirty = true}) {
    if (isDisposed) return;
    final key = keyFor(request);
    final wasLoading = _endLoading(key, retireKey: false);
    final hadError = _errors.remove(key) != null;
    _errorGenerations.remove(key);
    if (isDirty && (wasLoading || hadError)) notifyListeners();
  }

  /// Clears the loading and error state for [request]'s key only if
  /// [generation] is still current.
  ///
  /// Unlike [invalidate], this method leaves a newer request for the same key
  /// untouched when a caller handles its own failure (see [ignoreError]).
  /// Returns `true` if [generation] was current and state was cleared, or
  /// `false` once a newer [onStart], [cancel], [reset], or [dispose] retired
  /// it.
  bool invalidateGeneration(PaginationRequest request, int generation) {
    if (isDisposed) return false;
    final key = keyFor(request);
    if (isStale(key, generation) && _errorGenerations[key] != generation) {
      return false;
    }
    invalidate(request);
    return true;
  }

  /// Returns whether [request]'s edge is currently eligible to start a load.
  ///
  /// Returns `true` only when this paginator is not disposed, [hasMoreFor] is
  /// `true` for [request]'s edge, [isLoading] is `false`, and no error is
  /// recorded for [request]'s key.
  bool isEnabled(PaginationRequest request) {
    if (isDisposed) return false;
    final he = _errors.containsKey(keyFor(request));
    return hasMoreFor(request.edge) && !isLoading && !he;
  }

  /// The number of items currently held by the backing [PageStore].
  int get currentOffset => _store.itemCount;

  /// The total item count reported by the first response with a non-null
  /// [PageResponse.totalCount], or `null` if unknown.
  int? get maxOffset => _maxOffset;

  /// Whether no items have been loaded yet (the loaded range ends at `0`).
  ///
  /// The loaded range ends at the trailing request's [OffsetToken] plus the
  /// items received, or grows by the items received for other requests, even
  /// when [applyResponse] bypasses the store.
  bool get isFirstOffset => _offset == null || _offset == 0;

  /// Whether the loaded range has reached [maxOffset].
  ///
  /// See [isFirstOffset] for how the loaded range is tracked.
  bool get isLastOffset {
    final offset = _offset;
    final max = _maxOffset;
    return offset != null && max != null && offset >= max;
  }

  /// Whether any edge's most recent [onComplete] reported more pages
  /// available.
  ///
  /// Returns `false` until the first successful response and again after
  /// [reset]. For a single edge, see [hasMoreFor].
  bool get hasMore => _hasMoreByEdge.values.any((more) => more);

  /// Returns whether the most recent [onComplete] for [edge] reported more
  /// pages available.
  ///
  /// Returns `false` until [edge] completes a response and again after [reset]
  /// (unless [edge] was passed in `reopen`).
  bool hasMoreFor(PaginationEdge edge) => _hasMoreByEdge[edge] ?? false;

  /// Returns the recorded [PageError] for [key], or `null` if none.
  ///
  /// When [key] is `null` (the default), returns the error recorded for a
  /// `null` key if present, or otherwise the most recently recorded error of
  /// any key. Supplying [PaginationEdge.leading] or [PaginationEdge.trailing]
  /// queries that specific edge.
  PageError? error({Object? key}) {
    if (key != null || _errors.containsKey(null)) return _errors[key];
    return _errors.isEmpty ? null : _errors.values.last;
  }

  /// Returns whether an error is recorded for [key] (or for any key when [key]
  /// is `null`).
  bool hasError({Object? key}) => error(key: key) != null;

  /// Whether a request for any key is currently in flight.
  bool get isLoading => _loadingKeys.isNotEmpty;

  /// Resets flat pagination state and storage.
  ///
  /// Internally owned trigger state resets all IDs; injected trigger state is
  /// left intact unless [triggerIds] explicitly lists IDs to reset.
  ///
  /// Every edge reports no more pages afterwards ([hasMoreFor] returns
  /// `false`) except edges listed in [reopen] (defaults to `const []`), which
  /// immediately report more pages so [isEnabled] admits the first page of a
  /// new run. [isDirty] defaults to `true`.
  @mustCallSuper
  void reset({
    bool isDirty = true,
    String? debugKey,
    Iterable<String>? triggerIds,
    Iterable<PaginationEdge> reopen = const [],
  }) {
    if (isDisposed) return;
    _retirementEpoch++;
    _generations.clear();
    _errorGenerations.clear();
    _loadingKeys.clear();
    _errors.clear();
    _offset = null;
    _maxOffset = null;
    _hasMoreByEdge.clear();
    for (final edge in reopen) {
      _hasMoreByEdge[edge] = true;
    }
    clearStore();
    if (triggerIds != null) {
      triggerIds.forEach(_triggers.reset);
    } else if (_ownsTriggers) {
      _triggers.resetAll();
    }
    if (isDirty && !isDisposed) {
      notifyListeners();
    }
  }

  /// Empties the stored items during [reset] without notifying listeners.
  ///
  /// The default implementation clears the backing [PageStore]. Subclasses
  /// overriding [applyResponse] to write into caller-owned storage should
  /// override this method so [reset] empties that storage before notifying.
  @protected
  void clearStore() => _store.clear(isDirty: false);

  /// Permanently closes this paginator via [close] and disposes any internally
  /// owned [PageStore] or [PaginationState].
  ///
  /// Caller-supplied `store` and `triggers` instances remain open for their
  /// owners. Idempotent when called more than once; after disposal mutating
  /// operations are ignored and new listener registrations are not added.
  @override
  @mustCallSuper
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _loadingKeys.clear();
    _errors.clear();
    _generations.clear();
    _errorGenerations.clear();
    _hasMoreByEdge.clear();
    _offset = null;
    _maxOffset = null;
    if (_ownsTriggers) _triggers.dispose();
    if (_ownsStore) _store.dispose();
    super.dispose();
    close();
  }
}

/// A flat-edge [Paginator] designed for automatic loading at scroll edges.
///
/// Works with a scroll-observing pagination scope that calls [onStart],
/// [onComplete], and [onError] as the viewport approaches the leading or
/// trailing edge.
class InfinitePaginator<T> extends Paginator<T> {
  /// Creates an [InfinitePaginator] backed by [store] and [triggers].
  ///
  /// {@macro mz_collection.Paginator.singleFlight}
  InfinitePaginator({super.store, super.triggers, super.singleFlight});

  PaginationEdge _direction = PaginationEdge.trailing;

  /// The scroll edge currently being paginated.
  PaginationEdge get direction => _direction;
  set direction(PaginationEdge value) {
    if (isDisposed || _direction == value) return;
    _direction = value;
    notifyListeners();
  }

  /// Whether the leading edge still has more data to fetch.
  ///
  /// Defaults to `true` before the first leading-edge completion and after
  /// [reset], and returns `false` once disposed.
  bool get hasPrev =>
      !isDisposed && (_hasMoreByEdge[PaginationEdge.leading] ?? true);
}

/// A flat-edge [Paginator] that loads only on explicit caller requests.
///
/// Suited for pagination driven by an explicit user action (such as a "Load
/// more" button) rather than automatic scroll-edge triggers, where the caller
/// calls [onStart], [onComplete], and [onError] directly.
class ManualPaginator<T> extends Paginator<T> {
  /// Creates a [ManualPaginator] backed by [store] and [triggers].
  ///
  /// {@macro mz_collection.Paginator.singleFlight}
  ManualPaginator({super.store, super.triggers, super.singleFlight});
}
