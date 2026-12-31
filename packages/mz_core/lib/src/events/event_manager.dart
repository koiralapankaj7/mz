/// Shares with the engine the state that a [BaseEvent] keeps inline while the
/// manager runs it at once, and the admissions of all other events.
part of 'event_engine.dart';

/// {@template mz_core.EventManager}
/// A manager for handling synchronous/asynchronous events in a
/// FIFO (First In, First Out) queue.
///
/// The [EventManager] provides functionality to:
/// * Queue and process events in order
/// * Pause and resume event processing
/// * Handle both synchronous and asynchronous events
/// * Support event cancellation and error handling
/// * Manage event listeners and callbacks
///
/// ## Basic Usage
///
/// Define a custom event and process it:
///
/// ```dart
/// class CustomEvent extends BaseEvent<String> {
///   CustomEvent({super.debugKey, super.token});
///
///   @override
///   FutureOr<Object?> buildAction(EventManager<String> manager) async {
///     await Future.delayed(Duration(seconds: 1));
///     return 'Hello, World!';
///   }
/// }
///
/// // Create an event manager
/// final manager = EventManager<String>();
///
/// // Add event with callbacks
/// final event = CustomEvent(debugKey: 'greeting');
/// manager.addEventToQueue(
///   event,
///   onDone: (event, result) => print('Completed: $result'),
///   onError: (error) => print('Failed: $error'),
/// );
/// ```
///
/// ## Pause and Resume
///
/// Controlling event processing:
///
/// ```dart
/// final manager = EventManager<String>();
///
/// // Queue events while paused
/// manager.pauseEvents();
/// manager.addEventToQueue(event1);
/// manager.addEventToQueue(event2);
///
/// // Resume processing
/// manager.resumeEvents();
/// ```
///
/// ## Token-Based Cancellation
///
/// Cancel events using tokens:
///
/// ```dart
/// final token = EventToken();
/// final cancellableEvent = CustomEvent(
///   debugKey: 'cancellable',
///   token: token,
/// );
/// manager.addEventToQueue(cancellableEvent);
///
/// // Cancel all events with this token
/// token.cancel();
/// ```
///
/// ## Backpressure Configuration
///
/// Configuring queue limits and overflow handling:
///
/// ```dart
/// final manager = EventManager<AppState>(
///   maxQueueSize: 1000,
///   overflowPolicy: OverflowPolicy.dropOldest,
///   frameBudget: Duration(milliseconds: 8),
/// );
/// ```
///
/// ## Undo/Redo Support
///
/// Enable undo/redo for undoable events:
///
/// ```dart
/// final undoManager = UndoRedoManager<AppState>(maxHistorySize: 50);
/// final manager = EventManager<AppState>(undoManager: undoManager);
///
/// // Later...
/// await manager.undoManager?.undo(manager);
/// await manager.undoManager?.redo(manager);
/// ```
///
/// ## Use Cases
///
/// The [EventManager] is particularly useful for workloads that need to:
/// * Ensure events are processed in order
/// * Handle a mix of sync and async operations
/// * Implement cancellable operations
/// * Manage state transitions with proper error handling
///
/// See also:
///
/// * [BaseEvent], which is the abstract base class for custom events.
/// * [EventToken], which groups and cancels related events.
/// * [UndoRedoManager], which manages undo and redo history.
/// * [EventLogger], which tracks event lifecycle transitions with logging.
/// {@endtemplate}
class EventManager<T> {
  /// Creates a new event manager.
  ///
  /// Logging is opt-in: supplying [logger] records event lifecycle entries,
  /// while leaving it `null` avoids logging overhead.
  ///
  /// **Parameters:**
  ///
  /// - [logger]: Optional event logger to track event processing (defaults to
  ///   `null`).
  /// - [debugLabel]: Optional label used for debugging purposes.
  /// - [maxBatchSize]: Maximum sync events before yielding to the event loop
  ///   (defaults to `50`).
  /// - [maxQueueSize]: Maximum queue size for backpressure (defaults to `null`
  ///   for unbounded).
  /// - [overflowPolicy]: Policy for queue overflow (defaults to
  ///   [OverflowPolicy.dropNewest]).
  /// - [frameBudget]: Time budget per batch before yielding (defaults to 8ms).
  /// - [undoManager]: Optional manager for undo/redo functionality.
  /// - [mode]: Execution mode — [Sequential] (default), [Concurrent], [Keyed],
  ///   or [RateLimited].
  /// - [onUnhandledError]: Optional manager-level fallback invoked when an
  ///   event fails with no per-call `onError` handler. When `null`, a failure
  ///   that nobody received is reported via [BaseError.onError].
  EventManager({
    this.logger,
    this.debugLabel,
    this.maxBatchSize = 50,
    this.maxQueueSize,
    this.overflowPolicy = OverflowPolicy.dropNewest,
    this.frameBudget = const Duration(milliseconds: 8),
    this.undoManager,
    this.mode = const Sequential(),
    this.onUnhandledError,
    this.turnScheduler,
    this.batchStopwatch,
    this.elapsedTime,
  }) {
    if (maxBatchSize <= 0) {
      throw ArgumentError.value(maxBatchSize, 'maxBatchSize');
    }
    if (maxQueueSize case final limit? when limit <= 0) {
      throw ArgumentError.value(limit, 'maxQueueSize');
    }
    if (frameBudget <= Duration.zero) {
      throw ArgumentError.value(frameBudget, 'frameBudget');
    }
    switch (mode) {
      case Sequential():
        break;
      case Concurrent(:final maxConcurrency):
        if (maxConcurrency != null && maxConcurrency <= 0) {
          throw ArgumentError.value(maxConcurrency, 'maxConcurrency');
        }
      case Keyed(:final maxConcurrency):
        if (maxConcurrency != null && maxConcurrency <= 0) {
          // coverage:ignore-start
          // Guarded by Keyed's const assert in debug/test builds.
          throw ArgumentError.value(maxConcurrency, 'maxConcurrency');
          // coverage:ignore-end
        }
      case RateLimited(:final limit, :final window):
        if (limit <= 0 || window <= Duration.zero) {
          throw ArgumentError.value(mode, 'mode');
        }
    }
  }

  /// Optional label used for debugging and diagnostics.
  final String? debugLabel;

  /// Optional manager-level handler for event failures when no `onError`
  /// callback was supplied to [enqueue] / [addEventToQueue].
  ///
  /// When `null`, [BaseError.onError] reports the failures nobody received.
  final OnError<T>? onUnhandledError;

  /// Hands a published failure to its handler, or reports it when nobody who
  /// was registered at this moment received it.
  void _deliverFailure(
    BaseEvent<T> event,
    EventError state,
    OnError<T>? onError,
  ) {
    if (onError ?? onUnhandledError case final handler?) {
      handler(state.error);
    } else if (!state._wasReceived) {
      BaseError.onError?.call(event, state.error);
    }
  }

  /// Publishes [state] and hands it to its handler, also when a listener of the
  /// state throws. Rethrows the first exception.
  void _publishFailure(
    BaseEvent<T> event,
    EventError state,
    OnError<T>? onError, {
    void Function()? publish,
  }) {
    EventCallbackErrors()
      ..invoke(publish ?? () => _setFinalState(event, state))
      ..invoke(() => _deliverFailure(event, state, onError))
      ..rethrowIfPresent();
  }

  void _setFinalState(BaseEvent<T> event, EventState state) {
    if (event._stateControllerField case final ctrl?) {
      ctrl.value = state;
    } else {
      event._inlineState = state;
    }
    if (_isDebug) event._recordState(state);
  }

  static bool get _isDebug {
    var inDebugMode = false;
    assert(inDebugMode = true, '');
    return inDebugMode;
  }

  /// The maximum number of synchronous events to process consecutively
  /// before yielding to the event loop.
  ///
  /// This value balances between processing efficiency and UI responsiveness:
  /// - Higher values (50-100) improve throughput for sync-heavy workloads
  ///   but may delay UI updates
  /// - Lower values (10-20) yield more frequently but add scheduling
  ///   overhead
  ///
  /// Typical usage scenarios:
  /// - **Data processing**: Use higher values (50-100)
  /// - **UI-driven apps**: Use lower values (10-30)
  /// - **Mixed workloads**: Default 50 is a good balance
  ///
  /// Defaults to `50`. Callback cost must be measured for each workload;
  /// a command count is not a guaranteed amount of frame work.
  final int maxBatchSize;

  /// Maximum number of events allowed in the queue.
  ///
  /// When `null` (default), the queue can grow unbounded; setting a positive
  /// limit prevents unbounded memory growth in high-throughput scenarios.
  ///
  /// When the limit is reached, behavior is determined by [overflowPolicy].
  ///
  /// **Example:**
  /// ```dart
  /// final manager = EventManager<AppState>(
  ///   maxQueueSize: 1000,
  ///   overflowPolicy: OverflowPolicy.dropOldest,
  /// );
  /// ```
  final int? maxQueueSize;

  /// Policy for handling new events when queue is full.
  ///
  /// Defaults to [OverflowPolicy.dropNewest]. Only applies when [maxQueueSize]
  /// is set.
  final OverflowPolicy overflowPolicy;

  /// Time budget for processing sync events before yielding to UI thread.
  ///
  /// The processor will yield after this duration even if [maxBatchSize]
  /// hasn't been reached. This ensures UI remains responsive.
  ///
  /// Defaults to 8ms. This excludes layout/raster work and cannot preempt
  /// an individual callback; tune it against measured application frame work.
  final Duration frameBudget;

  /// Optional manager for undo/redo functionality.
  ///
  /// When provided, [UndoableEvent]s will automatically be tracked and
  /// can be undone/redone through this manager.
  ///
  /// **Example:**
  /// ```dart
  /// final manager = EventManager<AppState>(
  ///   undoManager: UndoRedoManager(maxHistorySize: 50),
  /// );
  ///
  /// // Later...
  /// manager.undoManager?.undo(manager);
  /// ```
  final UndoRedoManager<T>? undoManager;

  /// The execution mode for queue processing.
  ///
  /// Controls how events are processed from the queue:
  ///
  /// * [Sequential] (default): Processes one event at a time in order.
  /// * [Concurrent]: Processes multiple events simultaneously, optionally
  ///   bounded by [Concurrent.maxConcurrency].
  /// * [Keyed]: Processes events with distinct [BaseEvent.concurrencyKey]
  ///   values concurrently while applying [Keyed.defaultConflict] (or
  ///   [BaseEvent.conflictPolicy]) on matching keys.
  /// * [RateLimited]: Caps event dispatch to [RateLimited.limit] events per
  ///   [RateLimited.window].
  ///
  /// Priority still determines **start order**, not completion order.
  /// Higher priority events start first, but multiple events may run
  /// concurrently.
  ///
  /// **Example:**
  /// ```dart
  /// // Process up to 5 events concurrently
  /// final manager = EventManager<AppState>(
  ///   mode: const Concurrent(maxConcurrency: 5),
  /// );
  ///
  /// // These can all run concurrently (up to the limit)
  /// manager.addEventToQueue(UpdateCellEvent('A1', value1));
  /// manager.addEventToQueue(UpdateCellEvent('B2', value2));
  /// manager.addEventToQueue(UpdateCellEvent('C3', value3));
  /// ```
  final ExecutionMode mode;

  final _actions = EventActionLifetime();
  final _shutdown = EventShutdown();
  final _deferredRetries =
      LinkedHashSet<_QueuedEvent<T, BaseEvent<T>>>.identity();
  OperationTracker<T>? _operations;
  BaseEvent<T>? _addedAgain;
  final _detachedLedgers = Expando<_DetachedLedger<T>>();

  bool _isLedgerDetached(OptimisticLedger<Object?, Object?> ledger) =>
      _detachedLedgers[ledger] != null;

  Object _effectivePumpKeyForSave(
    OptimisticLedger<Object?, Object?> ledger,
    Object key,
  ) => _detachedLedgers[ledger] != null ? _DetachedKey(ledger, key) : key;

  bool _hasPreDetachWaiter(
    OptimisticLedger<Object?, Object?> ledger,
    Object key,
  ) {
    final detached = _detachedLedgers[ledger];
    if (detached == null) return false;
    final waiters = detached.preDetachWaiters[key];
    if (waiters == null) return false;
    waiters.removeWhere((w) => w.isTerminated);
    if (waiters.isEmpty) {
      detached.preDetachWaiters.remove(key);
      return false;
    }
    return true;
  }

  /// Detaches every active, queued, or future [OptimisticEvent] bound to
  /// [ledger] from [operations] and frees their public
  /// [BaseEvent.concurrencyKey] lanes for new events, while keeping those saves
  /// running in their original order, retry policy, timeouts, pauses,
  /// cancellations, and cross-event waits.
  ///
  /// Calling this more than once for the same [ledger] or after [dispose] has
  /// no effect.
  void detachLedger(OptimisticLedger<Object?, Object?> ledger) {
    if (_closed || _detachedLedgers[ledger] != null) return;
    final detached = _DetachedLedger<T>(ledger);
    _detachedLedgers[ledger] = detached;

    bool belongs(_QueuedEvent<T, BaseEvent<T>> admission) =>
        switch (admission._event) {
          final OptimisticEvent<T, Object?, Object?> save => identical(
            save.ledger,
            ledger,
          ),
          _ => false,
        };

    final touchedKeys = _pump.detachMatching(
      where: belongs,
      isPublicKey: (key) => key is! _DetachedKey && key is! _Lane,
      detachedKeyOf: (key) => _DetachedKey(ledger, key),
      onMoved: (admission, newKey) {
        admission
          .._detached = true
          .._detachedPumpKey = newKey;
      },
      onCrossLaneWait: (waiter, after) => waiter._addWaiter(after),
      onNonMatchingKey: (key, nonMatching) {
        detached.preDetachWaiters[key] = List.of(nonMatching);
      },
    );

    for (final admission in _ownership.admissions) {
      if (belongs(admission)) {
        admission._detached = true;
        if (admission._key case final key?) {
          touchedKeys.add(key);
        }
      }
    }

    _operations?._detachLedger(ledger, touchedKeys);
  }

  /// Adds [event] because it, or the event it was cloned from, has failed.
  FutureOr<Object?> _addAgain(BaseEvent<T> event) {
    final outer = _addedAgain;
    _addedAgain = event;
    try {
      return enqueue(event);
    } finally {
      _addedAgain = outer;
    }
  }

  /// Lazily initialized reactive per-key tracker for keyed operations.
  ///
  /// Nothing is allocated until this getter is accessed or an event with a
  /// non-null [BaseEvent.concurrencyKey] is enqueued.
  OperationTracker<T> get operations =>
      _operations ??= OperationTracker<T>._(this);

  /// The optional event logger used to track event processing, or `null` when
  /// logging is disabled (the default).
  ///
  /// Setting it logs events added from then on to the new logger; events
  /// already queued stay with the logger they were added to. Callers own
  /// any [EventLogger] they attach and are responsible for disposing it.
  EventLogger<T>? logger;

  /// Optional deferred event-turn scheduler; `null` preserves platform
  /// yielding.
  ///
  /// Custom schedulers return an idempotent canceler. Timer injection supports
  /// deterministic fake-clock tests while browser defaults use posted messages.
  final void Function() Function(void Function())? turnScheduler;

  /// Borrowed stopwatch reset/started/stopped by each dispatch batch.
  ///
  /// When `null`, uses the original real stopwatch. A fake clock can supply
  /// its own stopwatch without changing the configured frame budget.
  final Stopwatch? batchStopwatch;

  /// Nondecreasing elapsed clock for [RateLimited] windows.
  ///
  /// When `null`, uses the original real monotonic stopwatch. A fake clock
  /// (for example `() => fakeAsync.elapsed`) makes rate windows deterministic
  /// in tests without changing [mode].
  final Duration Function()? elapsedTime;

  late final _pump = EventQueuePump<_QueuedEvent<T, BaseEvent<T>>>(
    maxBatchSize: maxBatchSize,
    frameBudget: frameBudget,
    mode: mode,
    elapsedTime: elapsedTime,
    turnScheduler: turnScheduler,
    batchStopwatch: batchStopwatch,
  );
  late final EventAdmissionGate<_QueuedEvent<T, BaseEvent<T>>> _admissionGate =
      EventAdmissionGate(
        pump: _pump,
        maxQueueSize: maxQueueSize,
        overflowPolicy: overflowPolicy,
        overflowError: (candidate, pendingCount, limit) => QueueOverflowError(
          queueSize: pendingCount,
          maxQueueSize: limit,
          event: candidate as BaseEvent<T>,
        ),
      );
  bool get _isProcessing => _pump.isProcessing;
  bool get _isPaused => _pump.isPaused;
  bool get _closed => _pump.isClosed;
  late final _ownership = EventOwnership<_QueuedEvent<T, BaseEvent<T>>>(
    onCancelled: (admission) => admission._checkCancellation(this),
    onPaused: (admission) => admission._onPaused(),
    onChanged: _onEventResumed,
  );
  final _streams = EventStreamPool();
  BaseEvent<T>? _fastActiveEvent;
  int _fastRunGen = 0;
  int _fastActiveRunGen = 0;
  Completer<Object?>? _fastActiveCompleter;
  _FastLoggedRun<T>? _fastLoggedRun;

  @pragma('vm:prefer-inline')
  bool _stillOwnsFastRun(BaseEvent<T> event, int runGen) =>
      identical(_fastActiveEvent, event) && _fastActiveRunGen == runGen;

  @pragma('vm:prefer-inline')
  void _clearFastActiveRun() {
    _fastActiveEvent = null;
    _fastActiveRunGen = 0;
  }

  /// Ends the run of an [event] that was canceled while it ran, unless it has
  /// ended already.
  void _endCancelledFastRun(BaseEvent<T> event, int runGen) {
    if (!_stillOwnsFastRun(event, runGen)) return;
    _clearFastActiveRun();
    _finalizeFastCancellation(event);
    if (identical(event._currentAdmissionOwner, this)) {
      event._setAdmissionOwner(null);
    }
  }

  void _forgetFastLoggedRun(_FastLoggedRun<T> run) {
    if (identical(_fastLoggedRun, run)) _fastLoggedRun = null;
  }

  @pragma('vm:prefer-inline')
  bool _isFastActiveEvent(BaseEvent<T> event) =>
      identical(_fastActiveEvent, event);

  bool _isFastAdmittedController(EventController controller) {
    final fast = _fastActiveEvent;
    return fast != null && identical(fast._stateControllerField, controller);
  }

  void Function()? _leadingFastCancelObserver(
    EventController controller,
    EventCancel cancelState,
  ) {
    final run = _fastLoggedRun;
    if (run == null ||
        !identical(run.event._stateControllerField, controller)) {
      return null;
    }
    _fastLoggedRun = null;
    if (!run.isTracked) return null;
    return () => run.log._logFastSyncCancel(
      run,
      cancelState.reason,
      cTs: cancelState.timeStamp,
      durationMicros: run.elapsedMicros,
    );
  }

  /// Physical actions executing, including logically canceled pending Futures.
  int get activeEventCount => _pump.activeEventCount;

  /// Pending physical asynchronous actions, including direct execution.
  int get physicalActionCount => _actions.activeCount;

  /// Logically owned admissions, including retry waits.
  int get ownedAdmissionCount =>
      _ownership.admissionCount + (_fastActiveEvent != null ? 1 : 0);

  /// Owned token registrations shared across admissions.
  int get ownedTokenCount => _ownership.tokenCount;

  /// Stream subscriptions retained until completion or cancellation.
  int get ownedStreamCount => _streams.subscriptionCount;

  // Called when an individual event or token is resumed.
  void _onEventResumed() {
    final errors = EventCallbackErrors();
    if (_deferredRetries.isNotEmpty) {
      for (final admission in _deferredRetries.toList()) {
        errors.invoke(admission.resumeDeferredRetry);
      }
    }
    if (!_closed && hasEvents && !_isPaused) {
      errors.invoke(_isProcessing ? _scheduleNext : _processQueue);
    }
    errors.rethrowIfPresent();
  }

  /// Enqueues an event through the engine's admission and lifecycle rules.
  ///
  /// Synchronous actions may return synchronously. Queued or asynchronous
  /// actions return a Future; rejected, canceled, and **failed** actions
  /// resolve to `null` (failures transition the event to [EventError] and
  /// invoke `onError` if supplied, or else [onUnhandledError]; a failure that
  /// nobody received is reported via [BaseError.onError]).
  ///
  /// **Re-entrancy note:** Non-awaited `enqueue` from inside an action on the
  /// same manager is supported. Do **not** `await enqueue(...)` from inside a
  /// running action on the same [Sequential] manager, as the active event
  /// holds the single sequential slot and will deadlock.
  FutureOr<Object?> enqueue<E extends BaseEvent<T>>(
    E event, {
    OnDone<T, E>? onDone,
    OnError<T>? onError,
  }) =>
      _enqueue(event, onDone == null ? null : _ofEvent(event, onDone), onError);

  /// Adds an [event] to the queue and starts processing when ready.
  ///
  /// Shares identical semantics with [enqueue], which is the preferred entry
  /// point in new code.
  ///
  /// Returns a [FutureOr] that completes with the event result, or `null` if:
  /// - Event is disabled via [BaseEvent.isEnabled]
  /// - Event was canceled or timed out
  /// - Event failed (errors are delivered to [onError], event listeners,
  ///   [onUnhandledError], or [BaseError.onError])
  /// - Queue is full and [overflowPolicy] is [OverflowPolicy.dropNewest]
  ///
  /// Do **not** `await addEventToQueue(...)` from inside a running action on
  /// the same [Sequential] manager (this self-deadlocks; non-awaited
  /// re-entrant enqueue is supported).
  ///
  /// Throws [QueueOverflowError] if queue is full and [overflowPolicy] is
  /// [OverflowPolicy.error].
  FutureOr<Object?> addEventToQueue<E extends BaseEvent<T>>(
    E event, {
    OnDone<T, E>? onDone,
    OnError<T>? onError,
  }) =>
      _enqueue(event, onDone == null ? null : _ofEvent(event, onDone), onError);

  // Only the callback knows the type of its event: nothing below needs a type
  // argument, which would cost more than this closure.
  static OnDone<T, BaseEvent<T>> _ofEvent<T, E extends BaseEvent<T>>(
    E event,
    OnDone<T, E> onDone,
  ) =>
      (_, data) => onDone(event, data);

  FutureOr<Object?> _enqueue(
    BaseEvent<T> event,
    OnDone<T, BaseEvent<T>>? onDone,
    OnError<T>? onError,
  ) {
    if (_closed || event._currentAdmissionOwner != null) return null;
    final log = logger;
    if (log == null) {
      if (_canRunFastSyncCore(event)) return _runFast(event, onDone, onError);
      return _addEventGeneral(event, onDone, onError);
    }
    if (log._isDefaultEventLogger && _canRunFastSyncCore(event)) {
      if (!log.isEnabled || log.isDisposed) {
        return _runFast(event, onDone, onError);
      }
      if (onDone == null &&
          maxQueueSize == null &&
          _fastLoggedRun == null &&
          log._canStartFastLogSync) {
        return _runFastLoggedNoDone(event, log, onError);
      }
    }
    return _addEventGeneral(event, onDone, onError);
  }

  @pragma('vm:prefer-inline')
  bool _hasNoFastToken(BaseEvent<T> event) {
    try {
      return event.token == null && !_closed;
    } on Object {
      return false;
    }
  }

  @pragma('vm:prefer-inline')
  bool _isNotFastPaused(BaseEvent<T> event) {
    try {
      return !event.isPaused && !_closed;
    } on Object {
      return false;
    }
  }

  @pragma('vm:prefer-inline')
  bool _isNotFastCancelledPreEnter(BaseEvent<T> event) {
    try {
      return !event.isCancelled && !_closed;
    } on Object {
      return false;
    }
  }

  @pragma('vm:prefer-inline')
  bool _isFastStateTerminal(BaseEvent<T> event) =>
      event._stateControllerField != null
      ? event._stateControllerField!.isTerminal
      : (event._inlineState?.isTerminal ?? false);

  @pragma('vm:prefer-inline')
  bool _isFastCancelled(
    BaseEvent<T> event, {
    required int runGen,
    _FastLoggedRun<T>? logged,
    Future<Object?>? pendingAction,
    Future<Object?>? pendingSettlement,
    bool requireActive = true,
    bool enteredPump = true,
  }) {
    try {
      final cancelled = event.isCancelled;
      return cancelled ||
          _closed ||
          (requireActive && !_stillOwnsFastRun(event, runGen));
    } on Object catch (hookError, hookStack) {
      _ignoreFutureSafe(pendingAction);
      if (pendingSettlement != null &&
          !identical(pendingSettlement, pendingAction)) {
        _ignoreFutureSafe(pendingSettlement);
      }
      _abortFastSyncLifecycle(
        event,
        hookError,
        hookStack,
        runGen: runGen,
        logged: logged,
        enteredPump: enteredPump,
      );
    }
  }

  @pragma('vm:prefer-inline')
  bool _canRunFastSyncCore(BaseEvent<T> event) =>
      _fastActiveEvent == null &&
      _pump.canRunFastSync &&
      isInitialized &&
      event.concurrencyKey == null &&
      event.keylessLane == null &&
      !event._needsAdmission &&
      _hasNoFastToken(event) &&
      event._stateControllerField == null &&
      (undoManager == null || !event._isUndoable) &&
      event._inlineState is! EventPause &&
      _isNotFastPaused(event) &&
      _isNotFastCancelledPreEnter(event) &&
      (event._inlineState is! EventCancel ||
          (event._inlineState! as EventCancel).retriable);

  bool get _hasActiveLogger {
    final log = logger;
    if (log == null) return false;
    return !log._isDefaultEventLogger || (log.isEnabled && !log.isDisposed);
  }

  FutureOr<Object?> _runFast(
    BaseEvent<T> event,
    OnDone<T, BaseEvent<T>>? onDone,
    OnError<T>? onError,
  ) {
    event._fastOwner = this;
    try {
      if (!event.isEnabled(this) || _closed) {
        event._setAdmissionOwner(null);
        return null;
      }
    } on Object {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      rethrow;
    }
    if (!_hasNoFastToken(event) ||
        !_isNotFastPaused(event) ||
        !_isNotFastCancelledPreEnter(event) ||
        event._stateControllerField != null ||
        _fastActiveEvent != null ||
        !_pump.canRunFastSync ||
        _hasActiveLogger ||
        !identical(event._fastOwner, this)) {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      return _addEventGeneral(event, onDone, onError, precheckedEnabled: true);
    }

    if (event._inlineState != null) {
      event
        .._inlineState = null
        .._clearStateRecords();
    }
    if (_isDebug) {
      event
        .._recordState(EventQueue.instance)
        .._recordState(EventStart.instance);
    }
    event._inlineState = EventStart.instance;
    final runGen = ++_fastRunGen;
    _fastActiveEvent = event;
    _fastActiveRunGen = runGen;
    _pump.enterFastSync();

    FutureOr<Object?> action;
    try {
      if (event case final UndoableEvent<T> undoable) {
        undoable._capture(this, isAgain: identical(_addedAgain, event));
      }
      action = event.buildAction(this);
    } on Object catch (error, stackTrace) {
      return _handleFastSyncThrow(
        event,
        error,
        stackTrace,
        onDone,
        onError,
        runGen: runGen,
      );
    }

    if (action is Future<Object?>) {
      return _promoteFastAsync(event, action, onDone, onError, runGen: runGen);
    }

    final stillOwned = _stillOwnsFastRun(event, runGen);
    if (!stillOwned || _closed || _isFastCancelled(event, runGen: runGen)) {
      _endCancelledFastRun(event, runGen);
      _pump.exitFastSync(failed: false);
      return null;
    }
    _clearFastActiveRun();
    event._setAdmissionOwner(null);
    final doneState = EventComplete(data: action);
    var callbackFailed = false;
    try {
      try {
        _setFinalState(event, doneState);
      } on Object {
        try {
          onDone?.call(event, action);
        } on Object {
          // The exception of the listener came first.
        }
        rethrow;
      }
      onDone?.call(event, action);
    } on Object {
      callbackFailed = true;
      rethrow;
    } finally {
      _pump.exitFastSync(failed: callbackFailed);
    }
    return action;
  }

  FutureOr<Object?> _runFastLoggedNoDone(
    BaseEvent<T> event,
    EventLogger<T> log,
    OnError<T>? onError,
  ) {
    event._fastOwner = this;
    try {
      if (!event.isEnabled(this) || _closed) {
        event._setAdmissionOwner(null);
        return null;
      }
    } on Object {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      rethrow;
    }
    if (!_hasNoFastToken(event) ||
        !_isNotFastPaused(event) ||
        !_isNotFastCancelledPreEnter(event) ||
        event._stateControllerField != null ||
        _fastActiveEvent != null ||
        !_pump.canRunFastSync ||
        _fastLoggedRun != null ||
        !identical(logger, log) ||
        !log._canStartFastLogSync ||
        !identical(event._fastOwner, this)) {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      return _addEventGeneral(event, null, onError, precheckedEnabled: true);
    }

    final _FastLoggedRun<T> logged;
    try {
      logged = _FastLoggedRun(log, event);
    } on Object {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      } else if (identical(event._fastOwner, this)) {
        event._fastOwner = null;
      }
      rethrow;
    }

    if (_closed) {
      if (event._inlineState != null) {
        event
          .._inlineState = null
          .._clearStateRecords();
      }
      _finalizeFastCancellation(event);
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      } else if (identical(event._fastOwner, this)) {
        event._fastOwner = null;
      }
      logged.finish();
      return null;
    }

    final runGen = ++_fastRunGen;
    _fastActiveEvent = event;
    _fastActiveRunGen = runGen;

    if (event._inlineState != null) {
      event._clearStateRecords();
    }
    final queued = EventQueue.instance;
    logged.queuedAt = queued.timeStamp;
    event._inlineState = queued;
    try {
      logged.describe();
    } on Object catch (error, stackTrace) {
      _abortFastSyncLifecycle(
        event,
        error,
        stackTrace,
        runGen: runGen,
        logged: logged,
        reason: 'Event admission failed',
        enteredPump: false,
      );
    }

    logged.startClock();
    if (logged.isTracked) log._recordFastQueuedAndStarted();
    _pump.enterFastSync();

    final started = EventStart.instance;
    logged.startedAt = started.timeStamp;
    if (_isDebug) {
      event
        .._recordState(queued)
        .._recordState(started);
    }
    event._inlineState = started;
    _fastLoggedRun = logged;

    FutureOr<Object?> action;
    try {
      if (event case final UndoableEvent<T> undoable) {
        undoable._capture(this, isAgain: identical(_addedAgain, event));
      }
      action = event.buildAction(this);
    } on Object catch (error, stackTrace) {
      return _handleFastSyncThrow(
        event,
        error,
        stackTrace,
        null,
        onError,
        runGen: runGen,
        logged: logged,
      );
    }

    if (action is Future<Object?>) {
      final isCancelled =
          !_stillOwnsFastRun(event, runGen) ||
          _closed ||
          _isFastCancelled(
            event,
            runGen: runGen,
            logged: logged,
            pendingAction: action,
          );
      final elapsedMicros = logged.elapsedMicros;
      if (isCancelled && _stillOwnsFastRun(event, runGen)) {
        _finalizeFastCancellation(event);
      }
      _forgetFastLoggedRun(logged);
      try {
        if (isCancelled) {
          _logFastCancellation(logged, elapsedMicros);
        } else {
          log._materializeFastToTracked(logged, manager: this, runGen: runGen);
        }
      } on Object catch (hookError, hookStack) {
        _ignoreFutureSafe(action);
        _abortFastSyncLifecycle(
          event,
          hookError,
          hookStack,
          runGen: runGen,
          logged: logged,
        );
      }
      return _promoteFastAsync(event, action, null, onError, runGen: runGen);
    }

    final elapsedMicros = logged.elapsedMicros;
    if (!_stillOwnsFastRun(event, runGen) ||
        _closed ||
        _isFastCancelled(event, runGen: runGen, logged: logged)) {
      _dropCancelledFastRun(event, runGen, logged, elapsedMicros);
      return null;
    }
    _clearFastActiveRun();
    _fastLoggedRun = null;

    event._setAdmissionOwner(null);
    final doneState = EventComplete(data: action);
    var callbackFailed = false;
    try {
      _setFinalLoggedState(
        logged,
        doneState,
        () => log._logFastSyncCompleted(
          logged,
          action,
          cTs: doneState.timeStamp,
          durationMicros: elapsedMicros,
        ),
      );
    } on Object {
      callbackFailed = true;
      rethrow;
    } finally {
      _pump.exitFastSync(failed: callbackFailed);
    }
    return action;
  }

  /// Sets the last [state] of a [logged] run. The [log] of it is written before
  /// a listener hears of the state.
  void _setFinalLoggedState(
    _FastLoggedRun<T> logged,
    EventState state,
    void Function() log,
  ) {
    final event = logged.event;
    final isTracked = logged.isTracked;
    if (_isDebug) event._recordState(state);
    if (event._stateControllerField case final ctrl?) {
      if (isTracked) {
        ctrl._setWithLeadingObserver(state, log);
      } else {
        ctrl.value = state;
      }
    } else {
      event._inlineState = state;
      if (isTracked) log();
    }
  }

  void _logFastCancellation(_FastLoggedRun<T> logged, int elapsedMicros) {
    if (!logged.isTracked) return;
    final state = logged.event.state;
    logged.log._logFastSyncCancel(
      logged,
      state is EventCancel ? state.reason : null,
      cTs: state?.timeStamp,
      durationMicros: elapsedMicros,
    );
  }

  /// Ends the run of an [event] that was canceled while it ran, logs that, and
  /// gives up its place.
  void _dropCancelledFastRun(
    BaseEvent<T> event,
    int runGen,
    _FastLoggedRun<T>? logged,
    int elapsedMicros,
  ) {
    _endCancelledFastRun(event, runGen);
    var callbackFailed = false;
    try {
      if (logged != null) {
        _forgetFastLoggedRun(logged);
        _logFastCancellation(logged, elapsedMicros);
      }
    } on Object {
      callbackFailed = true;
      rethrow;
    } finally {
      _pump.exitFastSync(failed: callbackFailed);
    }
  }

  FutureOr<Object?> _handleFastSyncThrow(
    BaseEvent<T> event,
    Object error,
    StackTrace stackTrace,
    OnDone<T, BaseEvent<T>>? onDone,
    OnError<T>? onError, {
    required int runGen,
    _FastLoggedRun<T>? logged,
  }) {
    final elapsedMicros = logged?.elapsedMicros ?? 0;
    if (!_stillOwnsFastRun(event, runGen) ||
        _closed ||
        _isFastStateTerminal(event)) {
      _endCancelledFastRun(event, runGen);
      if (logged != null) {
        _forgetFastLoggedRun(logged);
        try {
          _logFastCancellation(logged, elapsedMicros);
        } on Object {
          // The error of the action came first.
        }
      }
      _pump.exitFastSync(failed: true);
      Error.throwWithStackTrace(error, stackTrace);
    }
    if (_isFastCancelled(event, runGen: runGen, logged: logged)) {
      _dropCancelledFastRun(event, runGen, logged, elapsedMicros);
      return null;
    }
    final BaseError baseError;
    try {
      baseError = error is BaseError
          ? error
          : event.buildError(error, stackTrace, this);
    } on Object catch (hookError, hookStack) {
      _abortFastSyncLifecycle(
        event,
        hookError,
        hookStack,
        runGen: runGen,
        logged: logged,
      );
    }
    if (!_stillOwnsFastRun(event, runGen) ||
        _closed ||
        _isFastCancelled(event, runGen: runGen, logged: logged)) {
      _dropCancelledFastRun(event, runGen, logged, elapsedMicros);
      return null;
    }
    RetryPolicy? policy;
    try {
      policy = event.retryPolicy;
    } on Object catch (hookError, hookStack) {
      _abortFastSyncLifecycle(
        event,
        hookError,
        hookStack,
        runGen: runGen,
        logged: logged,
      );
    }
    if (!_stillOwnsFastRun(event, runGen) ||
        _closed ||
        _isFastCancelled(event, runGen: runGen, logged: logged)) {
      _dropCancelledFastRun(event, runGen, logged, elapsedMicros);
      return null;
    }
    if (logged != null) {
      _forgetFastLoggedRun(logged);
      if (policy != null) {
        try {
          logged.log._materializeFastToTracked(
            logged,
            manager: this,
            runGen: runGen,
          );
        } on Object catch (hookError, hookStack) {
          _abortFastSyncLifecycle(
            event,
            hookError,
            hookStack,
            runGen: runGen,
            logged: logged,
          );
        }
        if (!_stillOwnsFastRun(event, runGen) ||
            _closed ||
            _isFastCancelled(event, runGen: runGen)) {
          _dropCancelledFastRun(event, runGen, null, elapsedMicros);
          return null;
        }
      }
    }
    _clearFastActiveRun();
    if (policy != null) {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      final _QueuedEvent<T, BaseEvent<T>> queued;
      try {
        queued = _QueuedEvent<T, BaseEvent<T>>._fromRunningFast(
          event: event,
          onDone: onDone,
          onError: onError,
          manager: this,
          alreadyTerminated: false,
        );
      } on Object catch (hookError, hookStack) {
        _abortFastSyncLifecycle(event, hookError, hookStack, runGen: runGen);
      }
      FutureOr<Object?> res;
      try {
        res = queued.handleFastError(
          error,
          stackTrace,
          this,
          waitForPhysical: true,
          precomputedFailure: baseError,
          precomputedPolicy: policy,
          hasPrecomputedPolicy: true,
        );
      } on Object {
        _pump.exitFastSync(failed: true);
        rethrow;
      }
      if (res is Future<Object?>) {
        _pump.promoteFastAsync(queued, res);
        return queued.result;
      }
      _pump.exitFastSync(failed: false);
      return res;
    }
    try {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
      final errState = EventError(baseError);
      _publishFailure(
        event,
        errState,
        onError,
        publish: logged == null
            ? null
            : () => _setFinalLoggedState(
                logged,
                errState,
                () => logged.log._logFastSyncError(
                  logged,
                  errState,
                  durationMicros: elapsedMicros,
                ),
              ),
      );
    } on Object {
      try {
        logged?.finish();
      } finally {
        _pump.exitFastSync(failed: true);
      }
      rethrow;
    }
    _pump.exitFastSync(failed: false);
    return null;
  }

  FutureOr<Object?> _promoteFastAsync(
    BaseEvent<T> event,
    Future<Object?> action,
    OnDone<T, BaseEvent<T>>? onDone,
    OnError<T>? onError, {
    required int runGen,
  }) {
    final stillOwned = _stillOwnsFastRun(event, runGen);
    final alreadyCancelled =
        !stillOwned ||
        _closed ||
        _isFastCancelled(event, runGen: runGen, pendingAction: action);
    Future<Object?>? precomputedSettlement;
    Object? precomputedSettlementError;
    StackTrace? precomputedSettlementStack;
    Duration? precomputedTimeout;
    var hasPrecomputedTimeout = false;
    Object? precomputedTimeoutError;
    StackTrace? precomputedTimeoutStack;
    var canInlineFastAsync = false;
    if (onDone == null &&
        !alreadyCancelled &&
        event._stateControllerField == null) {
      try {
        precomputedTimeout = event.timeout;
        hasPrecomputedTimeout = true;
      } on Object catch (e, s) {
        precomputedTimeoutError = e;
        precomputedTimeoutStack = s;
      }
      if (precomputedTimeoutError == null &&
          precomputedTimeout == null &&
          _stillOwnsFastRun(event, runGen) &&
          event._stateControllerField == null &&
          !_closed &&
          !_isFastCancelled(event, runGen: runGen, pendingAction: action)) {
        canInlineFastAsync = true;
      }
    }
    if (canInlineFastAsync &&
        _stillOwnsFastRun(event, runGen) &&
        event._stateControllerField == null &&
        !_closed &&
        !_isFastCancelled(event, runGen: runGen, pendingAction: action)) {
      try {
        precomputedSettlement = event.physicalCompletion(action);
      } on Object catch (e, s) {
        precomputedSettlementError = e;
        precomputedSettlementStack = s;
      }
      if (precomputedSettlementError == null &&
          identical(precomputedSettlement, action) &&
          _stillOwnsFastRun(event, runGen) &&
          event._stateControllerField == null &&
          !_closed &&
          !_isFastCancelled(event, runGen: runGen, pendingAction: action)) {
        final completer = Completer<Object?>();
        _fastActiveEvent = event;
        _fastActiveRunGen = runGen;
        _fastActiveCompleter = completer;
        _actions.beginInline();
        _pump.beginFastAsync();
        unawaited(
          _driveFastAsyncNoDone(event, runGen, action, onError, completer),
        );
        return completer.future;
      }
    }
    final ownedNow = _stillOwnsFastRun(event, runGen);
    final terminatedNow =
        !ownedNow ||
        _closed ||
        _isFastCancelled(
          event,
          runGen: runGen,
          pendingAction: action,
          pendingSettlement: precomputedSettlement,
        );
    if (_stillOwnsFastRun(event, runGen)) {
      _clearFastActiveRun();
      if (terminatedNow) {
        _finalizeFastCancellation(event);
      }
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
    }
    final _QueuedEvent<T, BaseEvent<T>> queued;
    try {
      queued = _QueuedEvent<T, BaseEvent<T>>._fromRunningFast(
        event: event,
        onDone: onDone,
        onError: onError,
        manager: this,
        alreadyTerminated: terminatedNow,
      );
    } on Object catch (hookError, hookStack) {
      _ignoreFutureSafe(action);
      if (precomputedSettlement != null &&
          !identical(precomputedSettlement, action)) {
        _ignoreFutureSafe(precomputedSettlement);
      }
      _abortFastSyncLifecycle(event, hookError, hookStack, runGen: runGen);
    }
    final execution = queued.runAlreadyBuiltAsync(
      action,
      this,
      waitForPhysical: true,
      precomputedSettlement: precomputedSettlement,
      precomputedSettlementError: precomputedSettlementError,
      precomputedSettlementStack: precomputedSettlementStack,
      precomputedTimeout: precomputedTimeout,
      hasPrecomputedTimeout: hasPrecomputedTimeout,
      precomputedTimeoutError: precomputedTimeoutError,
      precomputedTimeoutStack: precomputedTimeoutStack,
    );
    _pump.promoteFastAsync(queued, execution);
    return queued.result;
  }

  void _onFastAsyncCancelledController(EventController controller) {
    final fast = _fastActiveEvent;
    if (fast == null || !identical(fast._stateControllerField, controller)) {
      return;
    }
    _clearFastActiveRun();
    final completer = _fastActiveCompleter;
    _fastActiveCompleter = null;
    if (identical(fast._currentAdmissionOwner, this)) {
      fast._setAdmissionOwner(null);
    }
    if (completer == null) return;
    _pump.finishFastAsync();
    if (!completer.isCompleted) completer.complete(null);
  }

  Future<void> _driveFastAsyncNoDone(
    BaseEvent<T> event,
    int runGen,
    Future<Object?> action,
    OnError<T>? onError,
    Completer<Object?> completer,
  ) async {
    // Ends the run, but keeps its slot in the queue.
    void endRun() {
      _clearFastActiveRun();
      _fastActiveCompleter = null;
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
    }

    // A canceled run has given up its slot already.
    void release() {
      if (!_stillOwnsFastRun(event, runGen)) return;
      endRun();
      _pump.finishFastAsync();
    }

    void deliverHookError(Object e, StackTrace s) {
      if (!completer.isCompleted) {
        completer.completeError(e, s);
      } else {
        Zone.current.handleUncaughtError(e, s);
      }
    }

    void failLifecycle(Object e, StackTrace s) {
      final owned = _stillOwnsFastRun(event, runGen);
      release();
      if (owned && !event.isUsed) {
        _cancelFastEventSafe(event, 'Event lifecycle failed', retriable: false);
      }
      deliverHookError(e, s);
    }

    // Ends the run if it was canceled, or if asking for that fails.
    bool endedByCancellation() {
      try {
        if (_stillOwnsFastRun(event, runGen) &&
            !_closed &&
            !event.isCancelled &&
            !_closed &&
            _stillOwnsFastRun(event, runGen)) {
          return false;
        }
      } on Object catch (e, s) {
        failLifecycle(e, s);
        return true;
      }
      final owned = _stillOwnsFastRun(event, runGen);
      release();
      if (owned) _finalizeFastCancellation(event);
      if (!completer.isCompleted) completer.complete(null);
      return true;
    }

    Object? data;
    var failed = false;
    Object? actionError;
    StackTrace? actionStack;
    try {
      data = await action;
    } on Object catch (e, s) {
      failed = true;
      actionError = e;
      actionStack = s;
    }
    _actions.endInline();

    if (endedByCancellation()) return;

    if (!failed) {
      release();
      final doneState = EventComplete(data: data);
      Object? listenerError;
      StackTrace? listenerStack;
      if (event._stateControllerField case final ctrl?) {
        try {
          ctrl.value = doneState;
        } on Object catch (e, s) {
          listenerError = e;
          listenerStack = s;
        }
        if (_isDebug) event._recordState(doneState);
      } else {
        event._inlineState = doneState;
        if (_isDebug) event._recordState(doneState);
      }
      if (!completer.isCompleted) completer.complete(data);
      if (listenerError != null) {
        Zone.current.handleUncaughtError(listenerError, listenerStack!);
      }
      return;
    }

    final BaseError baseError;
    try {
      baseError = actionError is BaseError
          ? actionError
          : event.buildError(actionError!, actionStack, this);
    } on Object catch (e, s) {
      return failLifecycle(e, s);
    }
    if (endedByCancellation()) return;
    final RetryPolicy? policy;
    try {
      policy = event.retryPolicy;
    } on Object catch (e, s) {
      return failLifecycle(e, s);
    }
    if (endedByCancellation()) return;
    if (policy != null) {
      endRun();
      final _QueuedEvent<T, BaseEvent<T>> queued;
      try {
        queued = _QueuedEvent<T, BaseEvent<T>>._fromRunningFast(
          event: event,
          onDone: null,
          onError: onError,
          manager: this,
          alreadyTerminated: false,
        );
      } on Object catch (e, s) {
        _pump.finishFastAsync();
        deliverHookError(e, s);
        return;
      }
      var slotReleased = false;
      void releaseSlot() {
        if (slotReleased) return;
        slotReleased = true;
        _pump.finishFastAsync();
      }

      queued.attachSlotRelease(releaseSlot);
      FutureOr<Object?> res;
      try {
        res = queued.handleFastError(
          actionError!,
          actionStack!,
          this,
          waitForPhysical: true,
          precomputedFailure: baseError,
          precomputedPolicy: policy,
          hasPrecomputedPolicy: true,
        );
      } on Object catch (e, s) {
        releaseSlot();
        if (!completer.isCompleted) {
          if (queued.hasLifecycleFailure) {
            completer.completeError(e, s);
          } else {
            completer.complete(null);
            Zone.current.handleUncaughtError(e, s);
          }
        }
        return;
      }
      if (res is Future<Object?>) {
        // Keep the concurrency slot occupied until physical completion (`res`),
        // while settling the caller's `completer` from logical completion
        // (`queued.result`) immediately on timeout or cancellation.
        unawaited(
          res.then<void>(
            (_) => releaseSlot(),
            onError: (Object _, StackTrace _) => releaseSlot(),
          ),
        );
        final logical = queued.result;
        if (logical is Future<Object?>) {
          unawaited(
            logical.then<void>(
              (value) {
                if (!completer.isCompleted) completer.complete(value);
              },
              onError: (Object e, StackTrace s) {
                if (!completer.isCompleted) completer.completeError(e, s);
              },
            ),
          );
        } else {
          if (!completer.isCompleted) completer.complete(logical);
        }
        return;
      }
      releaseSlot();
      if (!completer.isCompleted) completer.complete(res);
      return;
    }
    release();
    final errState = EventError(baseError);
    Object? listenerError;
    StackTrace? listenerStack;
    if (event._stateControllerField case final ctrl?) {
      try {
        ctrl.value = errState;
      } on Object catch (e, s) {
        listenerError = e;
        listenerStack = s;
      }
      if (_isDebug) event._recordState(errState);
    } else {
      event._inlineState = errState;
      if (_isDebug) event._recordState(errState);
    }
    if (!completer.isCompleted) completer.complete(null);
    if (listenerError != null) {
      Zone.current.handleUncaughtError(listenerError, listenerStack!);
    }
    try {
      _deliverFailure(event, errState, onError);
    } on Object catch (e, s) {
      Zone.current.handleUncaughtError(e, s);
    }
  }

  bool _reservePlace(BaseEvent<T> event) {
    if (_admissionGate.acquire(event)) {
      _beginAccepting();
      return true;
    }
    _operations?._markDropped(event);
    return false;
  }

  /// The event has its place in the queue, or was not accepted after all.
  void _leavePlace() {
    _admissionGate.release();
    _endAccepting();
  }

  /// How many events are being accepted: a batch and the ones in it.
  int _accepting = 0;

  /// The listeners of [operations] hear of nothing before [_endAccepting]. What
  /// they add comes after a batch, so all of it must have its place by then.
  void _beginAccepting() => _accepting++;

  void _endAccepting() {
    if (--_accepting == 0) _operations?._notifyHeld();
  }

  bool _resolveKeyConflict(BaseEvent<T> event) {
    if (event case final OptimisticEvent<T, dynamic, dynamic> save) {
      return !save._isRefusedBy(this);
    }
    final executionMode = mode;
    if (executionMode is! Keyed) return true;
    final key = event.concurrencyKey;
    if (key == null) return true;
    final policy = event.conflictPolicy ?? executionMode.defaultConflict;
    switch (policy) {
      case KeyConflictPolicy.queue:
        return true;
      case KeyConflictPolicy.drop:
        return !_pump.hasKey(key);
      case KeyConflictPolicy.supersede:
        _supersedeKey(key, incomingToken: event.token);
        return !_closed;
    }
  }

  void _supersedeKey(Object key, {EventToken? incomingToken}) => _supersede([
    ..._pump.removeQueuedForKey(key),
    ?_pump.activeForKey(key),
  ], incomingToken: incomingToken);

  void _supersede(
    List<_QueuedEvent<T, BaseEvent<T>>> affected, {
    EventToken? incomingToken,
  }) {
    for (final entry in affected) {
      entry._superseded = true;
      try {
        EventCallbackErrors()
          ..invoke(() {
            final token = entry._event.token;
            if (token != null &&
                !identical(token, incomingToken) &&
                !_ownership.hasOtherAdmissionsForToken(
                  token,
                  excluding: affected,
                )) {
              token.cancel(
                reason: 'Superseded by newer event',
                retriable: false,
              );
            }
          })
          ..invoke(() {
            entry.cancel('Superseded by newer event', this, retriable: false);
          })
          ..rethrowIfPresent();
      } on Object catch (error, stackTrace) {
        // What goes wrong with the old event must not keep the new one out.
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }
  }

  bool _cancelKey(Object key, {required Object reason}) {
    var cancelled = false;
    final queued = _pump.removeQueuedForKey(key);
    final active = _pump.activeForKey(key) ?? _operations?._owners[key];
    final affected = <_QueuedEvent<T, BaseEvent<T>>>[
      ...queued,
      if (active != null && !active.isTerminated) active,
    ];
    final errors = EventCallbackErrors();
    void cancelEntry(_QueuedEvent<T, BaseEvent<T>> entry) {
      cancelled = true;
      errors
        ..invoke(() {
          final token = entry._event.token;
          if (token != null &&
              !_ownership.hasOtherAdmissionsForToken(
                token,
                excluding: affected,
              )) {
            token.cancel(reason: reason, retriable: false);
          }
        })
        ..invoke(() => entry.cancel(reason, this, retriable: false))
        ..invoke(() => _operations?._markCancelled(key, entry));
    }

    queued.forEach(cancelEntry);
    if (active != null && !active.isTerminated) {
      cancelEntry(active);
    }
    errors.rethrowIfPresent();
    return cancelled;
  }

  FutureOr<Object?> _addEventGeneral(
    BaseEvent<T> event,
    OnDone<T, BaseEvent<T>>? onDone,
    OnError<T>? onError, {
    bool precheckedEnabled = false,
  }) {
    if (_closed || event._currentAdmissionOwner != null) return null;
    // Reserve identity before caller hooks can submit this event again.
    event._setAdmissionOwner(this);
    late final _QueuedEvent<T, BaseEvent<T>> queuedEvent;
    try {
      if ((!precheckedEnabled && !event.isEnabled(this)) || _closed) {
        return null;
      }
      if (!event.canRetry || _closed) return null;
      final tokenCancelled = event.token?.isCancelled ?? false;
      if (_closed) return null;
      final stateIsCancelled = event._stateControllerField != null
          ? event._stateControllerField!.isCancelled
          : (event._inlineState?.isCancelled ?? false);
      if (tokenCancelled || (!stateIsCancelled && event.isCancelled)) {
        if (!_closed) {
          final cancelled = _QueuedEvent<T, BaseEvent<T>>(
            event: event,
            onDone: onDone,
            onError: onError,
          );
          if (!cancelled.checkCancellation(this)) {
            cancelled.terminate(
              this,
              state: cancelled.needsCancelState
                  ? cancelled.cancelState(reason: 'Event cancelled')
                  : null,
            );
          }
        }
        return null;
      }
      if (_closed) return null;
      if (!_resolveKeyConflict(event)) return null;
      if (!_reservePlace(event)) return null;
      try {
        queuedEvent = _QueuedEvent<T, BaseEvent<T>>(
          event: event,
          onDone: onDone,
          onError: onError,
        );
        if (event case final OptimisticEvent<T, Object?, Object?> save) {
          if (_detachedLedgers[save.ledger] case final detached?) {
            queuedEvent._detachForLedger(detached);
          }
        }
        if (!queuedEvent.enqueue(this)) return null;
      } finally {
        _leavePlace();
      }
    } finally {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
    }
    if (isInitialized) {
      if (!_isProcessing ||
          (mode is Keyed &&
              _pump.canStartImmediately(
                isKeyless: queuedEvent.concurrencyKey == null,
              ))) {
        queuedEvent.beginSyncDispatch();
        var threw = false;
        try {
          _processQueue();
        } on Object {
          threw = true;
          rethrow;
        } finally {
          queuedEvent.endSyncDispatch(readingResult: !threw);
        }
      } else {
        // Already processing: start more if capacity allows, or wait for
        // the rate window to expire.
        _scheduleNext();
      }
    }
    return queuedEvent.result;
  }

  void _cancelFastEvent(
    BaseEvent<T> event,
    Object reason, {
    required bool retriable,
  }) {
    _setFinalState(
      event,
      EventState.cancel(reason: reason, retriable: retriable),
    );
  }

  void _cancelFastEventSafe(
    BaseEvent<T> event,
    Object reason, {
    required bool retriable,
  }) {
    try {
      _cancelFastEvent(event, reason, retriable: retriable);
    } on Object catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }

  void _finalizeFastCancellation(BaseEvent<T> event) {
    if (event.isUsed) return;
    final Object reason;
    final bool retriable;
    if (_closed) {
      reason = 'Event manager disposed';
      retriable = false;
    } else {
      TokenCancellation? cancelData;
      var failedRead = false;
      try {
        cancelData = event.token?.cancelData;
      } on Object catch (error, stackTrace) {
        failedRead = true;
        Zone.current.handleUncaughtError(error, stackTrace);
      }
      if (failedRead) {
        if (event.isUsed) return;
        reason = 'Event cancelled';
        retriable = false;
      } else if (_closed) {
        if (event.isUsed) return;
        reason = 'Event manager disposed';
        retriable = false;
      } else if (cancelData != null) {
        reason = cancelData.reason ?? 'Event cancelled';
        retriable = cancelData.retriable;
      } else {
        reason = 'Event cancelled';
        retriable = true;
      }
    }
    _cancelFastEventSafe(event, reason, retriable: retriable);
  }

  Never _abortFastSyncLifecycle(
    BaseEvent<T> event,
    Object hookError,
    StackTrace hookStack, {
    required int runGen,
    _FastLoggedRun<T>? logged,
    String reason = 'Event lifecycle failed',
    bool enteredPump = true,
  }) {
    final stillOwned = _stillOwnsFastRun(event, runGen);
    if (stillOwned) {
      _clearFastActiveRun();
      if (identical(_fastLoggedRun?.event, event)) _fastLoggedRun = null;
    }
    if (logged != null) _forgetFastLoggedRun(logged);
    try {
      if (stillOwned && !event.isUsed) {
        _cancelFastEventSafe(event, reason, retriable: false);
      }
    } finally {
      if (stillOwned) {
        if (identical(event._currentAdmissionOwner, this)) {
          event._setAdmissionOwner(null);
        } else if (identical(event._fastOwner, this)) {
          event._fastOwner = null;
        }
      }
      if (logged != null) {
        try {
          logged.finish();
        } on Object {
          // Preserve lifecycle failure during teardown.
        }
      }
      if (enteredPump) {
        _pump.exitFastSync(failed: true);
      }
    }
    Error.throwWithStackTrace(hookError, hookStack);
  }

  /// Subscribes to a stream of events, adding each to the queue as it arrives.
  ///
  /// Returns the [StreamSubscription] for manual cancellation.
  /// The subscription is automatically canceled when the manager is disposed.
  ///
  /// ## Basic Usage
  ///
  /// Subscribe to WebSocket events:
  ///
  /// ```dart
  /// final subscription = manager.addEventStream(
  ///   webSocket.messages.map((msg) => ProcessMessageEvent(msg)),
  ///   onDone: (event, result) => print('Processed: $result'),
  ///   onStreamError: (e, s) => print('Stream error: $e'),
  /// );
  ///
  /// // Later: manual cancellation
  /// subscription.cancel();
  /// ```
  ///
  /// ## Parameters
  ///
  /// * [stream] - The stream of events to subscribe to.
  /// * [onDone] - Optional callback for when each event completes.
  /// * [onError] - Optional callback for when an event fails.
  /// * [onStreamError] - Called when the stream itself produces an error.
  /// * [onStreamDone] - Called when the stream closes.
  /// * [cancelOnError] - If `true`, cancels subscription on first stream error.
  ///
  /// See also:
  ///
  /// * [addEventToQueue], which adds a single event to the queue.
  StreamSubscription<E> addEventStream<E extends BaseEvent<T>>(
    Stream<E> stream, {
    OnDone<T, E>? onDone,
    OnError<T>? onError,
    void Function(Object error, StackTrace stackTrace)? onStreamError,
    void Function()? onStreamDone,
    bool cancelOnError = false,
  }) {
    if (_closed) throw StateError('Event manager is disposed');
    return _streams.listen(
      stream,
      onData: (event) {
        final result = addEventToQueue(event, onDone: onDone, onError: onError);
        if (result is Future<Object?>) unawaited(result);
      },
      onError: onStreamError,
      onDone: onStreamDone,
      cancelOnError: cancelOnError,
    );
  }

  /// Processes an event instantly without entering the queue.
  ///
  /// [event] The event to execute.
  /// [onDone] Optional callback for when the event completes.
  /// [onError] Optional callback for when the event fails.
  @protected
  @visibleForTesting
  FutureOr<void> processEvent<E extends BaseEvent<T>>(
    E event, {
    OnDone<T, E>? onDone,
    OnError<T>? onError,
  }) {
    if (_closed || event._currentAdmissionOwner != null) return null;
    event._setAdmissionOwner(this);
    try {
      if (!event.isEnabled(this) || _closed) return null;
      final queuedEvent = _QueuedEvent<T, E>(
        event: event,
        onDone: onDone,
        onError: onError,
      );
      if (!queuedEvent.attach(this)) {
        queuedEvent.terminate(this);
        return null;
      }
      return queuedEvent.run(this);
    } finally {
      if (identical(event._currentAdmissionOwner, this)) {
        event._setAdmissionOwner(null);
      }
    }
  }

  void _processQueue() => _pump.processQueue();
  void _scheduleNext() => _pump.scheduleNext();

  /// Pauses dispatch and cancels owned dispatch timers/turns, until
  /// [resumeEvents] or [clearEvents].
  void pauseEvents() => _pump.pauseEvents();

  void _resumeDeferredRetries() {
    if (!_closed && !_isPaused && _deferredRetries.isNotEmpty) {
      final errors = EventCallbackErrors();
      for (final admission in _deferredRetries.toList()) {
        errors.invoke(admission.resumeDeferredRetry);
      }
      errors.rethrowIfPresent();
    }
  }

  /// Resumes dispatch using the configured concurrency/rate policy, including
  /// any retries whose wait elapsed while the manager was paused.
  void resumeEvents() {
    try {
      _pump.resumeEvents();
    } finally {
      _resumeDeferredRetries();
    }
  }

  /// Cancels a snapshot of queued admissions, preserving reentrant
  /// replacements, and resumes dispatch when [pauseEvents] paused it:
  /// events added afterwards run, and any retries deferred while paused resume.
  void clearEvents([Object? reason]) {
    try {
      _pump.clearEvents(reason);
    } finally {
      _resumeDeferredRetries();
    }
  }

  /// Whether this event manager has been disposed.
  /// Whether [dispose] has been called on this event manager.
  bool get isDisposed => _closed;

  /// Whether the event manager is initialized.
  bool get isInitialized => true;

  /// Whether there are any events in the queue.
  bool get hasEvents => !_pump.hasNoWork;

  /// Whether event processing is currently paused.
  bool get isPaused => _isPaused;

  /// The number of events currently in the queue.
  int get queueLength => _pump.queueLength;

  /// An unmodifiable snapshot of all events currently in the queue.
  ///
  /// Events are returned in the order they will be processed.
  Iterable<BaseEvent<T>> get pendingEvents => _pump.hasNoWork
      ? const []
      : List<BaseEvent<T>>.unmodifiable(_pump.queue.map((e) => e._event));

  /// Disposes of the event manager and its owned resources.
  ///
  /// Cancels pending events, closes managed stream subscriptions, and releases
  /// owned state. Caller-owned [logger] and [undoManager] instances are not
  /// disposed. Calling [dispose] more than once is safe and has no effect.
  void dispose() => _shutdown.start(
    _disposeResources,
    () => [_streams.close(), _actions.whenIdle, _pump.whenIdle],
  );

  /// Stops admissions immediately and waits for stream cleanup and actions.
  ///
  /// Caller-owned actions must settle; a timeout cannot cancel their futures.
  /// Awaiting this from an action that is itself being disposed deadlocks.
  Future<void> disposeAsync() => _shutdown.wait(dispose);

  void _disposeResources() {
    if (_closed) return;
    _pump.close();
    final errors = EventCallbackErrors();
    if (_fastActiveEvent case final fast?) {
      _clearFastActiveRun();
      final fastCompleter = _fastActiveCompleter;
      _fastActiveCompleter = null;
      if (!fast.isUsed) {
        errors.invoke(
          () => _cancelFastEvent(
            fast,
            'Event manager disposed',
            retriable: false,
          ),
        );
      }
      if (_fastLoggedRun case final run? when identical(run.event, fast)) {
        _fastLoggedRun = null;
        if (run.isTracked) {
          final cancelState = fast.state;
          final elapsedMicros = run.elapsedMicros;
          errors.invoke(
            () => run.log._logFastSyncCancel(
              run,
              cancelState is EventCancel
                  ? cancelState.reason
                  : 'Event manager disposed',
              cTs: cancelState?.timeStamp,
              durationMicros: elapsedMicros,
            ),
          );
        }
      }
      if (identical(fast._currentAdmissionOwner, this)) {
        fast._setAdmissionOwner(null);
      }
      if (fastCompleter != null) {
        _pump.finishFastAsync();
        if (!fastCompleter.isCompleted) fastCompleter.complete(null);
      }
    }
    errors
      ..invoke(
        () => _ownership.close(
          (owned) =>
              owned.cancel('Event manager disposed', this, retriable: false),
        ),
      )
      ..invoke(() => clearEvents('Event manager disposed'));
    _deferredRetries.clear();
    _operations?._dispose();
    errors.rethrowIfPresent();
  }
}

void _ignoreFutureSafe(Future<Object?>? future) {
  if (future == null) return;
  try {
    future.ignore();
  } on Object {
    // Custom Future implementations whose .then() throws synchronously
    // cannot leak an unhandled async rejection through ignore().
  }
}

final class _DetachedLedger<T> {
  _DetachedLedger(this.ledger);

  final OptimisticLedger<Object?, Object?> ledger;
  final Map<Object, List<_QueuedEvent<T, BaseEvent<T>>>> preDetachWaiters =
      <Object, List<_QueuedEvent<T, BaseEvent<T>>>>{};
}

@immutable
final class _DetachedKey {
  const _DetachedKey(this.ledger, this.key);

  final OptimisticLedger<Object?, Object?> ledger;
  final Object key;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _DetachedKey &&
          identical(other.ledger, ledger) &&
          other.key == key;

  @override
  int get hashCode => Object.hash(identityHashCode(ledger), key);
}
