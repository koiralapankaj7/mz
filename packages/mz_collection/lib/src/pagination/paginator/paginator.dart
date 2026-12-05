part of '../../../pagination.dart';

/// A function type for fetching a page of paginated data.
///
/// Receives a [PaginationRequest] and returns a [Future] that completes with a
/// [PageResponse] of items. The token on the [PaginationRequest] can carry
/// arbitrary consumer-defined data (e.g., a node token, a cursor) — the
/// paginator itself doesn't inspect it.
///
/// [T] is the type of the items in the page response.
typedef PageLoader<T> =
    Future<PageResponse<T>> Function(PaginationRequest request);

/// Base class for pagination state machines.
///
/// A [Paginator] owns:
///   * A [PageStore] of accumulated items.
///   * Per-edge loading / error state for **flat** pagination (leading
///     and trailing scroll edges).
///   * A [PaginationState] of per-**trigger** state for trigger-scoped
///     pagination — see [triggers]. Triggers are opaque ids; the
///     paginator does not interpret them.
///
/// Subclasses ([InfinitePaginator], [ManualPaginator]) parametrize the
/// flat-edge driver. Trigger-scoped pagination is always available via
/// [triggers] regardless of subclass.
///
/// {@template mz_collection.Paginator.singleFlight}
/// With `singleFlight: true` the paginator loads one page at a time,
/// whatever its key: [onStart] while any request is in flight is ignored
/// (it returns `null` and changes nothing), and [onComplete], [onError] or
/// [invalidate] for any key ends the request in flight. Use it when every
/// edge shares one loader, so a second request must wait for the first.
/// {@endtemplate}
abstract class Paginator<T> with ChangeListenable {
  /// Creates a paginator backed by [store] (or a fresh empty
  /// [PageStore] when omitted). Subclasses ([InfinitePaginator],
  /// [ManualPaginator]) are typically instantiated via the factory
  /// constructors rather than this base constructor.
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

  /// Convenience factory for a [ManualPaginator] — flat-edge
  /// pagination only fires when the consumer explicitly requests it.
  factory Paginator.manual({
    PageStore<T>? store,
    PaginationState? triggers,
    bool singleFlight,
  }) = ManualPaginator<T>;

  /// Convenience factory for an [InfinitePaginator] — flat-edge
  /// pagination fires automatically at the scrollable's edges.
  factory Paginator.infinite({
    PageStore<T>? store,
    PaginationState? triggers,
    bool singleFlight,
  }) = InfinitePaginator<T>;

  /// Whether one request at a time is in flight across every key.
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

  /// If `true`, pagination errors are not handled inside [Paginator];
  /// the caller is responsible for catching them and invoking
  /// [onError] once the error has been processed.
  ///
  /// Defaults to `false` — errors flow through the paginator's own
  /// error-state machine and reach [error] / [hasError].
  bool ignoreError = false;

  /// Keys with a request in flight; [isLoading] is true while any remains.
  final _loadingKeys = <Object?>{};

  /// Recorded errors, most recently recorded last.
  final _errors = <Object?, PageError>{};

  /// Per-key generation identities. Each [onStart] (or explicit
  /// [bumpGeneration]) assigns a monotonic identity that reset cannot reuse.
  /// Later
  /// [onComplete]/[onError] calls that pass an out-of-date generation
  /// are dropped as stale.
  final _generations = <Object?, int>{};

  /// Per-trigger pagination state machine — tracks `canLoad`,
  /// `isLoading`, `getToken`, `hasError`, `isExhausted`, hints, etc.
  /// for each registered trigger id.
  final PaginationState _triggers;
  final bool _ownsTriggers;

  /// Per-trigger pagination state.
  ///
  /// Each pagination trigger ID in the widget tree has a corresponding
  /// [EdgeState] inside this [PaginationState]. Consumers register
  /// triggers (often implicitly on first paginate) and watch their
  /// state to render loading/error UI.
  PaginationState get triggers => _triggers;

  int? _offset;
  int? _maxOffset;

  /// Whether the last completed response of each edge had a next page.
  final _hasMoreByEdge = <PaginationEdge, bool>{};

  /// Generation key derived from the request — used as the per-key
  /// bucket in [_generations] and [_errors]. Default uses
  /// [PaginationRequest.edge]; subclasses can override for more specific
  /// keying.
  @protected
  Object? keyFor(PaginationRequest request) => request.edge;

  /// Bumps the in-flight generation for [key] and returns the new value.
  @protected
  int bumpGeneration(Object? key) {
    final next = ++_generation;
    _generations[key] = next;
    return next;
  }

  /// Whether [generation] is no longer the latest for [key].
  @protected
  bool isStale(Object? key, int generation) => _generations[key] != generation;

  /// Marks any in-flight request for [key] (or all keys if [key] is
  /// null) as stale.
  ///
  /// [isLoading] stays true while a request for another key is in flight.
  void cancel({Object? key}) {
    if (isDisposed) return;
    if (key == null) {
      _retirementEpoch++;
      _generations.clear();
      _loadingKeys.clear();
    } else {
      _generations.remove(key);
      _loadingKeys.remove(key);
    }
    notifyListeners();
  }

  /// Marks a new pagination request as starting.
  ///
  /// Returns a generation token; pass it to a matching [onComplete] /
  /// [onError] so the result is dropped when a newer request for the
  /// same key has been started. Returns `null` after disposal, and with
  /// [singleFlight] while another request is in flight.
  int? onStart(PaginationRequest request) {
    if (isDisposed || (singleFlight && isLoading)) return null;
    final key = keyFor(request);
    final gen = bumpGeneration(key);
    _loadingKeys.add(key);
    _errors.remove(key);
    notifyListeners();
    return gen;
  }

  /// Records a successful flat-pagination completion. If [generation]
  /// is supplied and doesn't match the latest generation for this
  /// request's key, the completion is treated as stale and dropped
  /// (a newer [onStart] superseded it).
  ///
  /// When [response] is non-null its items are appended to the store
  /// (or prepended when the request's edge is [PaginationEdge.leading]).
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
    _endLoading(key);
    _errors.remove(key);
    if (isDirty) notifyListeners();
  }

  /// Ends the request in flight for [key] (with [singleFlight], the one in
  /// flight for any key). Returns whether one was in flight.
  bool _endLoading(Object? key) {
    if (!singleFlight) return _loadingKeys.remove(key);
    final wasLoading = _loadingKeys.isNotEmpty;
    _loadingKeys.clear();
    return wasLoading;
  }

  /// End offset of the loaded range after [response] for [request].
  ///
  /// A trailing request with an [OffsetToken] loads from that offset; any
  /// other request extends the range by the number of items received.
  int _loadedOffset(PaginationRequest request, PageResponse<T> response) {
    final token = request.token;
    final count = response.items.length;
    if (request.edge != PaginationEdge.leading && token is OffsetToken) {
      return token.offset + count;
    }
    return (_offset ?? 0) + count;
  }

  /// Applies a non-stale response to the original direct-object store.
  ///
  /// Override to apply the exact response to caller-owned collection storage
  /// (and [clearStore] to empty it on [reset]).
  /// Completion invokes this only after its disposed/generation checks.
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

  /// Records a flat-pagination failure for [error]'s request. If
  /// [generation] is supplied and is no longer the latest for the
  /// request's key, the error is treated as stale and dropped.
  ///
  /// Subsequent calls to [hasError] / [error] reflect the recorded
  /// failure; clearing happens via [invalidate] or [reset].
  void onError(PageError error, {int? generation}) {
    final key = keyFor(error.request);
    if (error == _errors[key] || isDisposed) return;
    if (generation != null && isStale(key, generation)) return;
    _errors
      ..remove(key)
      ..[key] = error;
    _endLoading(key);
    notifyListeners();
  }

  /// Clears the loading and error state for [request]'s key without
  /// touching the store. Used as a soft reset when the caller plans
  /// to retry but doesn't want to wipe the accumulated items.
  ///
  /// Notifies listeners when something was cleared, unless [isDirty] is
  /// `false` (e.g. when the caller starts the retry right away and lets that
  /// notify). Ignored after disposal.
  void invalidate(PaginationRequest request, {bool isDirty = true}) {
    if (isDisposed) return;
    final key = keyFor(request);
    final wasLoading = _endLoading(key);
    final hadError = _errors.remove(key) != null;
    if (isDirty && (wasLoading || hadError)) notifyListeners();
  }

  /// Like [invalidate], but only while [generation] (returned by [onStart]
  /// for [request]) is still the latest for [request]'s key.
  ///
  /// [invalidate] clears the key's state whichever request set it, so a
  /// caller that handles its own failure (see [ignoreError]) would also
  /// clear the loading flag of a newer request for the same key. Returns
  /// whether the generation was current, i.e. whether this call cleared its
  /// state; it is `false` once a newer [onStart], [cancel], [reset] or
  /// [dispose] retired the generation.
  bool invalidateGeneration(PaginationRequest request, int generation) {
    if (isDisposed || isStale(keyFor(request), generation)) return false;
    invalidate(request);
    return true;
  }

  /// Whether the paginator is currently in a state where [request]'s
  /// edge can fire — i.e., [request]'s edge has more data to load
  /// ([hasMoreFor]), nothing is in flight, and no error is recorded for
  /// this request's key.
  bool isEnabled(PaginationRequest request) {
    final he = _errors.containsKey(keyFor(request));
    return hasMoreFor(request.edge) && !isLoading && !he;
  }

  /// Current offset/page
  int get currentOffset => _store.itemCount;

  /// Max offset/page
  int? get maxOffset => _maxOffset;

  /// Whether nothing has been loaded yet: the end of the loaded range is
  /// still offset 0.
  ///
  /// The loaded range ends at the trailing request's [OffsetToken] plus the
  /// items received, or grows by the items received for other requests. It
  /// follows completions even when [applyResponse] bypasses the store.
  bool get isFirstOffset => _offset == null || _offset == 0;

  /// Whether the loaded range has reached [maxOffset] (the first reported
  /// [PageResponse.totalCount]). See [isFirstOffset] for the loaded range.
  bool get isLastOffset {
    final offset = _offset;
    final max = _maxOffset;
    return offset != null && max != null && offset >= max;
  }

  /// Whether any edge's most recent [onComplete] indicated more pages are
  /// available — for single-edge pagination, that edge. `false` until the
  /// first successful response and again after [reset]. Use [hasMoreFor]
  /// to query one edge.
  bool get hasMore => _hasMoreByEdge.values.any((more) => more);

  /// Whether the most recent [onComplete] for [edge] indicated more pages
  /// are available. `false` until that edge completes a response and again
  /// after [reset].
  bool hasMoreFor(PaginationEdge edge) => _hasMoreByEdge[edge] ?? false;

  /// Recorded error for [key], or `null` if none. [key] defaults to
  /// `null`, which matches the single-edge bucket: the most recently
  /// recorded error of any key (or the error recorded for a `null` key
  /// when [keyFor] returns one). Pass [PaginationEdge.leading] /
  /// [PaginationEdge.trailing] to query a specific edge.
  PageError? error({Object? key}) {
    if (key != null || _errors.containsKey(null)) return _errors[key];
    return _errors.isEmpty ? null : _errors.values.last;
  }

  /// Whether [error] reports an error for [key]; with the default `null`
  /// key, whether any error is recorded.
  bool hasError({Object? key}) => error(key: key) != null;

  /// Whether a request for any key is in flight (between [onStart] and its
  /// [onComplete], [onError], [cancel] or [invalidate]).
  bool get isLoading => _loadingKeys.isNotEmpty;

  /// Resets flat state and storage.
  ///
  /// Default-owned trigger state resets all IDs. Injected state is left intact
  /// unless [triggerIds] explicitly scopes the reset to caller-selected IDs.
  ///
  /// Every edge reports no more pages afterwards ([hasMoreFor] is `false`
  /// until it completes again), except the edges in [reopen]: they report
  /// more pages, so [isEnabled] admits the first page of the new run from
  /// them. A list that loads its first page through the same gate as the
  /// following ones passes its edge here.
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
    _loadingKeys.clear();
    _errors.clear();
    if (triggerIds != null) {
      triggerIds.forEach(_triggers.reset);
    } else if (_ownsTriggers) {
      _triggers.resetAll();
    }
    _offset = null;
    _maxOffset = null;
    _hasMoreByEdge.clear();
    for (final edge in reopen) {
      _hasMoreByEdge[edge] = true;
    }
    clearStore();
    if (isDirty) {
      notifyListeners();
    }
  }

  /// Empties the stored items on [reset], without notifying.
  ///
  /// The default clears this paginator's [PageStore]. Override together with
  /// [applyResponse] when responses go to caller-owned storage, so a reset
  /// empties that storage before [reset] notifies listeners.
  @protected
  void clearStore() => _store.clear(isDirty: false);

  @override
  @mustCallSuper
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _loadingKeys.clear();
    _errors.clear();
    _generations.clear();
    if (_ownsTriggers) _triggers.dispose();
    if (_ownsStore) _store.dispose();
    super.dispose();
    close();
  }
}

/// Flat-edge paginator that auto-fires at the leading and/or
/// trailing edges of the enclosing scrollable.
///
/// Used together with a Flutter pagination scope (which observes scroll
/// notifications and calls [onStart] / [onComplete] / [onError] on
/// the paginator) to drive infinite-scroll lists.
class InfinitePaginator<T> extends Paginator<T> {
  /// Creates an infinite paginator backed by [store] (or a fresh
  /// empty [PageStore] when omitted).
  ///
  /// {@macro mz_collection.Paginator.singleFlight}
  InfinitePaginator({super.store, super.triggers, super.singleFlight});

  bool _hasPrev = true;
  PaginationEdge _direction = PaginationEdge.trailing;

  /// Set externally to record which edge is currently being paginated.
  PaginationEdge get direction => _direction;
  set direction(PaginationEdge value) {
    if (_direction == value) return;
    _direction = value;
    notifyListeners();
  }

  @override
  void onComplete(
    PaginationRequest request,
    PageResponse<T>? response, {
    int? generation,
    bool isDirty = true,
  }) {
    if (isDisposed ||
        (generation != null && isStale(keyFor(request), generation))) {
      return;
    }
    if (request.edge == PaginationEdge.leading && response != null) {
      _hasPrev = response.hasMore;
    }
    super.onComplete(
      request,
      response,
      generation: generation,
      isDirty: isDirty,
    );
  }

  /// Reset the paginator state to default
  @override
  void reset({
    bool isDirty = true,
    String? debugKey,
    Iterable<String>? triggerIds,
    Iterable<PaginationEdge> reopen = const [],
  }) {
    _hasPrev = true;
    super.reset(
      isDirty: isDirty,
      debugKey: debugKey,
      triggerIds: triggerIds,
      reopen: reopen,
    );
  }

  /// Whether the leading edge still has more data to fetch. Set
  /// internally when a leading-edge request completes with no
  /// further token; cleared by [reset].
  bool get hasPrev => _hasPrev;
}

/// Flat-edge paginator that fires only when the consumer explicitly
/// invokes [onStart] / [onComplete] — no automatic scroll-edge
/// triggers.
///
/// Use when pagination is driven by a manual "Load more" button or
/// any other explicit user action rather than scroll proximity.
class ManualPaginator<T> extends Paginator<T> {
  /// Creates a manual paginator backed by [store] (or a fresh empty
  /// [PageStore] when omitted).
  ///
  /// {@macro mz_collection.Paginator.singleFlight}
  ManualPaginator({super.store, super.triggers, super.singleFlight});
}
