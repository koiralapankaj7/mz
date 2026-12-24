import 'dart:async';

import 'package:mz_core/src/events/event_engine.dart' show EventToken;
import 'package:mz_core/src/events/event_ownership.dart'
    show EventCallbackErrors;
import 'package:mz_core/src/events/event_queue_pump.dart';
import 'package:mz_core/src/events/retry_policy.dart' show RetryPolicy;

// Private sentinel distinguishing an event's own timeout from a
// TimeoutException thrown by caller code inside buildAction.
final class _EventAttemptTimeout {
  const _EventAttemptTimeout();
  static const _instance = _EventAttemptTimeout();
}

/// Shared execution and resource lifecycle for typed event adapters.
///
/// Adapters supply state values, owner bookkeeping, actions, and callbacks.
/// Synchronous actions retain synchronous results. Logical cancellation
/// releases ownership without canceling caller-owned physical Futures.
abstract class EventAdmission<M, S, F extends Object>
    implements
        EventQueueWork,
        EventQueueErrorHandler,
        EventQueueFailureHandler,
        EventQueueSlotAware,
        EventQueueSelfSettling {
  /// Creates an admission, optionally rejecting a non-retriable event.
  EventAdmission({bool initiallyTerminated = false})
    : _isTerminated = initiallyTerminated;

  /// Owner while attached, including retry waits.
  M? get attachedManager => _manager;
  M? _manager;
  Completer<Object?>? _completer;
  Object? _result;
  bool _isTerminated;
  int _retryAttempt = 0;
  Timer? _retryTimer;
  Timer? _timeoutTimer;
  Completer<Object?>? _timeoutCompleter;
  void Function()? _releaseSlot;
  bool _isSlotGivenUp = false;
  bool _retryDeferred = false;
  bool _inQueue = false;
  bool _logicalFailureDelivered = false;
  Object? _terminalFailure;
  StackTrace? _terminalFailureStack;
  bool _deferFailureDelivery = false;
  bool _deferredQueuedFailure = false;
  int _physicalActive = 0;
  Completer<void>? _physicalIdle;

  /// Whether this logical admission has finished.
  bool get isTerminated => _isTerminated || (_completer?.isCompleted ?? false);

  /// Whether this admission aborted with a lifecycle failure rather than
  /// settling normally (including post-terminal callback exceptions).
  bool get hasLifecycleFailure =>
      _terminalFailure != null || _logicalFailureDelivered;

  /// Returns whether an owner rejects further work.
  bool isManagerClosed(M manager);

  /// Returns whether the owner has globally paused event dispatch.
  bool isManagerPaused(M manager) => false;

  /// Notifies the owner that a retry wait elapsed while paused.
  void onRetryDeferred(M manager) {}

  /// Notifies the owner that a deferred retry was resumed or canceled.
  void onRetryCleared(M? manager) {}

  @override
  void attachSlotRelease(void Function() release) {
    _releaseSlot = release;
    if (_isSlotGivenUp) _releaseSlotOnce();
  }

  void _releaseSlotOnce() {
    final release = _releaseSlot;
    if (release == null) return;
    _releaseSlot = null;
    release();
  }

  /// Frees the queue slot of a canceled admission now; its action may run on.
  void giveUpSlot() {
    _isSlotGivenUp = true;
    _releaseSlotOnce();
  }

  @override
  bool executeSelfSettling(void Function() onSlotComplete) {
    final manager = _manager;
    if (manager == null) return false;
    final res = _run(
      manager,
      waitForPhysical: true,
      onSlotComplete: onSlotComplete,
    );
    return res is Future<Object?>;
  }

  /// Shared cancellation token, if supplied.
  EventToken? get token;

  /// Whether the adapter's event state was directly canceled.
  bool get isCancelled;

  /// Whether a cancellation state still needs to be published when
  /// [isCancelled] reports `true` without an already-recorded terminal state.
  bool get needsCancelState => false;

  /// Per-attempt timeout, if supplied.
  Duration? get timeout;

  /// Automatic retry policy, if supplied.
  RetryPolicy? get retryPolicy;

  /// Whether its own [timeout] ended this admission.
  bool get hasTimedOut => _hasTimedOut;
  bool _hasTimedOut = false;

  /// Registers admission and token ownership.
  void attachToOwner(M manager);

  /// Called once when this ends, before its slot is free, [state] is published
  /// and the callbacks run.
  ///
  /// [state] is `null` when the event was canceled directly or its lifecycle
  /// failed.
  void ending(S? state) {}

  /// Releases admission/token ownership and optional pending membership.
  void detachFromOwner(M? manager, {required bool wasQueued});

  /// Removes the adapter's state observer.
  void removeStateObserver();

  /// Publishes a typed adapter state.
  void publishState(S state);

  /// Creates the adapter's starting state.
  S startState();

  /// Creates the adapter's completion state.
  S completeState(Object? data);

  /// Creates the adapter's error state.
  S errorState(F failure);

  /// Creates the adapter's cancellation state.
  S cancelState({Object? reason, bool retriable = true});

  /// Creates the adapter's retry-wait state.
  S retryState(int attempt, Duration delay);

  /// Logs admission and publishes the adapter's queued state.
  void prepareQueue(M manager);

  /// Inserts this attached admission into the owner's dispatch queue.
  void insertIntoQueue(M manager);

  /// Captures any undo state and runs the typed action.
  FutureOr<Object?> buildAction(M manager);

  /// Captures an attempt's physical completion independently of its result.
  Future<Object?> physicalCompletion(Future<Object?> action) => action;

  /// Observes physical settlement independently of logical cancellation.
  Future<void> trackAction(M manager, Future<Object?> action) => action
      .then<void>((_) {}, onError: (Object error, StackTrace stackTrace) {});

  /// Optional zero-allocation hook for inline-awaited actions where
  /// `identical(physicalCompletion(action), action)` and no timeout is set.
  ///
  /// Returns `true` if the owner accepted inline tracking (so [endInlineAction]
  /// will be called on settlement instead of [trackAction]).
  bool beginInlineAction(M manager) => false;

  /// Releases an inline action previously started with [beginInlineAction].
  void endInlineAction(M manager) {}

  /// Records an action's successful undo entry.
  void recordCompletion(M manager);

  /// Creates or preserves a typed action failure.
  F buildFailure(Object error, StackTrace stackTrace, M manager);

  /// Delivers the adapter's completion callback.
  void completed(Object? data);

  /// Delivers the adapter's error callback.
  void failed(F failure);

  /// Attaches an open admission to its owner.
  bool attach(M manager) {
    if (isTerminated || isManagerClosed(manager)) return false;
    _manager = manager;
    try {
      attachToOwner(manager);
      return !isTerminated;
    } on Object catch (error, stackTrace) {
      _abort(manager, error, stackTrace, reason: 'Event attachment failed');
    }
  }

  @override
  void setQueued({required bool value}) => _inQueue = value;

  @override
  FutureOr<Object?> execute() {
    if (_manager case final manager?) {
      return _run(manager, waitForPhysical: true);
    }
    return null;
  }

  void _releasePhysical() {
    _physicalActive--;
    if (_physicalActive == 0) {
      _physicalIdle?.complete();
      _physicalIdle = null;
    }
  }

  void _trackPhysicalFuture(Future<Object?> settlement) {
    _physicalActive++;
    var released = false;
    void release([Object? _, StackTrace? _]) {
      if (released) return;
      released = true;
      _releasePhysical();
    }

    try {
      unawaited(settlement.then<void>(release, onError: release));
    } on Object {
      release();
      rethrow;
    }
  }

  @override
  void cancelQueued(Object? reason) {
    if (_manager case final manager?) cancel(reason, manager);
  }

  /// Marks that the caller will dispatch synchronously and read [result]
  /// immediately afterward, deferring [failQueued] zone reporting until
  /// [result] is read (or [endSyncDispatch] reports it on early abort).
  void beginSyncDispatch() {
    _deferFailureDelivery = true;
  }

  /// Finishes [beginSyncDispatch].
  ///
  /// When [readingResult] is `false` (because synchronous dispatch threw
  /// another error before [result] could be read), forwards any failure
  /// deferred by [failQueued] to [handleAsyncError].
  void endSyncDispatch({required bool readingResult}) {
    _deferFailureDelivery = false;
    final hadDeferredQueued = _deferredQueuedFailure;
    _deferredQueuedFailure = false;
    if (!readingResult && hadDeferredQueued && !_logicalFailureDelivered) {
      if (_terminalFailure case final error?) {
        final stack = _terminalFailureStack ?? StackTrace.current;
        _terminalFailure = null;
        _terminalFailureStack = null;
        handleAsyncError(error, stack);
      }
    }
  }

  @override
  void failQueued(Object error, StackTrace stackTrace) {
    final manager = _manager;
    if (manager != null && !isTerminated) {
      try {
        _abort(manager, error, stackTrace);
      } on Object {
        // _abort always rethrows after terminating and failing the completer.
      }
    }
    if (_deferFailureDelivery && _terminalFailure != null) {
      _deferredQueuedFailure = true;
    } else {
      handleAsyncError(error, stackTrace);
    }
  }

  /// Finishes once, releases ownership, and resolves a requested result.
  ///
  /// The slot is free from then on, also while the action goes on. Only when
  /// the event [hasOutcome] it is held until the end of [physicalCompletion].
  void terminate(
    M? manager, {
    S? state,
    Object? failure,
    StackTrace? failureStack,
    bool hasOutcome = false,
  }) {
    if (_isTerminated) return;
    _isTerminated = true;
    Object? firstError;
    StackTrace? firstStack;
    try {
      removeStateObserver();
    } on Object catch (e, s) {
      firstError = e;
      firstStack = s;
    }
    _retryTimer?.cancel();
    _retryTimer = null;
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
    final timeoutCompleter = _timeoutCompleter;
    _timeoutCompleter = null;
    if (timeoutCompleter != null && !timeoutCompleter.isCompleted) {
      timeoutCompleter.complete(null);
    }
    if (_retryDeferred) {
      _retryDeferred = false;
      try {
        onRetryCleared(manager);
      } on Object catch (e, s) {
        firstError ??= e;
        firstStack ??= s;
      }
    }
    try {
      ending(state);
    } on Object catch (e, s) {
      firstError ??= e;
      firstStack ??= s;
    }
    final wasQueued = _inQueue;
    _inQueue = false;
    try {
      detachFromOwner(manager, wasQueued: wasQueued);
    } on Object catch (e, s) {
      firstError ??= e;
      firstStack ??= s;
    }
    _manager = null;
    try {
      if (!hasOutcome) {
        giveUpSlot();
      } else if (_physicalActive == 0) {
        _releaseSlotOnce();
      }
    } on Object catch (e, s) {
      firstError ??= e;
      firstStack ??= s;
    }
    if (state case final value?) {
      try {
        publishState(value);
      } on Object catch (e, s) {
        firstError ??= e;
        firstStack ??= s;
      }
    }
    if (_completer case final completer?) {
      if (failure case final error?) {
        _logicalFailureDelivered = true;
        completer.completeError(error, failureStack);
      } else {
        completer.complete(_result);
      }
    } else if (failure case final error?) {
      _terminalFailure = error;
      _terminalFailureStack = failureStack;
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStack!);
    }
  }

  /// Applies owner, token and direct cancellation before further execution.
  bool checkCancellation(M manager) {
    try {
      return _checkCancellation(manager);
    } on Object catch (error, stackTrace) {
      _abort(manager, error, stackTrace);
    }
  }

  bool _checkCancellation(M manager) {
    if (isTerminated) return true;
    if (isManagerClosed(manager)) {
      terminate(
        manager,
        state: cancelState(
          reason: 'Event manager disposed',
          retriable: false,
        ),
      );
      return true;
    }
    final cancel = token?.cancelData;
    if (isTerminated) return true;
    if (isManagerClosed(manager)) {
      terminate(
        manager,
        state: cancelState(
          reason: 'Event manager disposed',
          retriable: false,
        ),
      );
      return true;
    }
    if (cancel != null) {
      terminate(
        manager,
        state: cancelState(
          reason: cancel.reason,
          retriable: cancel.retriable,
        ),
      );
      return true;
    }
    final cancelled = isCancelled;
    if (isTerminated) return true;
    if (isManagerClosed(manager)) {
      terminate(
        manager,
        state: cancelState(
          reason: 'Event manager disposed',
          retriable: false,
        ),
      );
      return true;
    }
    if (cancelled) {
      terminate(
        manager,
        state: needsCancelState ? cancelState(reason: 'Event cancelled') : null,
      );
      return true;
    }
    return false;
  }

  /// Attaches, prepares and queues work through the adapter's typed hooks.
  bool enqueue(M manager) {
    if (checkCancellation(manager)) return false;
    if (!attach(manager)) {
      if (!isTerminated) terminate(manager);
      return false;
    }
    try {
      prepareQueue(manager);
      if (checkCancellation(manager)) return false;
      insertIntoQueue(manager);
      return true;
    } on Object catch (error, stackTrace) {
      _abort(manager, error, stackTrace, reason: 'Event admission failed');
    }
  }

  static void _ignoreFuture(Future<Object?> future) {
    try {
      future.ignore();
    } on Object {
      // Custom Future implementations whose .then() throws synchronously
      // cannot leak an unhandled async rejection through ignore().
    }
  }

  Future<Object?> _awaitWithPhysical(
    FutureOr<Object?> pending, {
    void Function()? onSlotComplete,
  }) async {
    if (onSlotComplete != null) attachSlotRelease(onSlotComplete);
    Object? uncaughtError;
    StackTrace? uncaughtStack;
    try {
      return await pending;
    } on Object catch (error, stackTrace) {
      uncaughtError = error;
      uncaughtStack = stackTrace;
    } finally {
      if (_physicalActive > 0) {
        await (_physicalIdle ??= Completer<void>()).future;
      }
      if (onSlotComplete != null) {
        _releaseSlotOnce();
        if (uncaughtError != null) {
          if (_deferFailureDelivery && _terminalFailure != null) {
            _deferredQueuedFailure = true;
          } else {
            handleAsyncError(uncaughtError, uncaughtStack!);
          }
        }
      }
    }
    if (onSlotComplete == null) {
      Error.throwWithStackTrace(uncaughtError, uncaughtStack);
    }
    return null;
  }

  /// Executes one attempt using the adapter's typed action and callbacks.
  FutureOr<Object?> run(M manager) => _run(manager, waitForPhysical: false);

  FutureOr<Object?> _run(
    M manager, {
    required bool waitForPhysical,
    void Function()? onSlotComplete,
  }) {
    if (checkCancellation(manager)) return null;
    S started;
    try {
      started = startState();
    } on Object catch (error, stackTrace) {
      if (isTerminated) rethrow;
      _completeError(error, stackTrace, manager, allowRetry: false);
      if (isTerminated) return null;
      return waitForPhysical
          ? _awaitWithPhysical(result, onSlotComplete: onSlotComplete)
          : result;
    }
    try {
      publishState(started);
    } on Object catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
    if (checkCancellation(manager)) return null;
    FutureOr<Object?> action;
    try {
      action = buildAction(manager);
    } on Object catch (error, stackTrace) {
      if (isTerminated) rethrow;
      _completeError(error, stackTrace, manager);
      if (isTerminated) return null;
      return waitForPhysical
          ? _awaitWithPhysical(result, onSlotComplete: onSlotComplete)
          : result;
    }
    if (action is Future<Object?>) {
      return _runAsync(
        action,
        manager,
        waitForPhysical: waitForPhysical,
        onSlotComplete: onSlotComplete,
      );
    }
    // Sync path - no Future overhead; completion errors do not retry a
    // buildAction that already succeeded.
    try {
      _complete(action, manager);
    } on Object catch (error, stackTrace) {
      if (isTerminated) rethrow;
      _completeError(error, stackTrace, manager, allowRetry: false);
      if (isTerminated) return null;
      return waitForPhysical
          ? _awaitWithPhysical(result, onSlotComplete: onSlotComplete)
          : result;
    }
    return _result;
  }

  /// Continues an inline fast-path attempt whose action returned a [Future].
  Future<Object?> runAlreadyBuiltAsync(
    Future<Object?> future,
    M manager, {
    required bool waitForPhysical,
    Future<Object?>? precomputedSettlement,
    Object? precomputedSettlementError,
    StackTrace? precomputedSettlementStack,
    Duration? precomputedTimeout,
    bool hasPrecomputedTimeout = false,
    Object? precomputedTimeoutError,
    StackTrace? precomputedTimeoutStack,
  }) => _runAsync(
    future,
    manager,
    waitForPhysical: waitForPhysical,
    precomputedSettlement: precomputedSettlement,
    precomputedSettlementError: precomputedSettlementError,
    precomputedSettlementStack: precomputedSettlementStack,
    precomputedTimeout: precomputedTimeout,
    hasPrecomputedTimeout: hasPrecomputedTimeout,
    precomputedTimeoutError: precomputedTimeoutError,
    precomputedTimeoutStack: precomputedTimeoutStack,
  );

  /// Handles a failure from an inline fast-path attempt, optionally reusing
  /// already-evaluated [precomputedFailure] and [precomputedPolicy] so hooks
  /// execute once in slow-path `[buildError, retryPolicy]` order.
  FutureOr<Object?> handleFastError(
    Object error,
    StackTrace stackTrace,
    M manager, {
    required bool waitForPhysical,
    F? precomputedFailure,
    RetryPolicy? precomputedPolicy,
    bool hasPrecomputedPolicy = false,
  }) {
    if (isTerminated) Error.throwWithStackTrace(error, stackTrace);
    _completeError(
      error,
      stackTrace,
      manager,
      precomputedFailure: precomputedFailure,
      precomputedPolicy: precomputedPolicy,
      hasPrecomputedPolicy: hasPrecomputedPolicy,
    );
    if (isTerminated) return null;
    return waitForPhysical ? _awaitWithPhysical(result) : result;
  }

  Future<Object?> _runAsync(
    Future<Object?> future,
    M manager, {
    required bool waitForPhysical,
    void Function()? onSlotComplete,
    Future<Object?>? precomputedSettlement,
    Object? precomputedSettlementError,
    StackTrace? precomputedSettlementStack,
    Duration? precomputedTimeout,
    bool hasPrecomputedTimeout = false,
    Object? precomputedTimeoutError,
    StackTrace? precomputedTimeoutStack,
  }) async {
    if (onSlotComplete != null) attachSlotRelease(onSlotComplete);
    Future<Object?> settlement;
    Object? settlementError;
    StackTrace? settlementStack;
    if (precomputedSettlementError != null) {
      settlement = future;
      settlementError = precomputedSettlementError;
      settlementStack = precomputedSettlementStack;
    } else if (precomputedSettlement != null) {
      settlement = precomputedSettlement;
    } else {
      try {
        settlement = physicalCompletion(future);
      } on Object catch (error, stackTrace) {
        settlement = future;
        settlementError = error;
        settlementStack = stackTrace;
      }
    }
    Object? uncaughtError;
    StackTrace? uncaughtStack;
    var inlinedOwnerTrack = false;
    var inlinePhysical = false;
    var futureHandled = false;
    var settlementTracked = false;
    try {
      var alreadyTerminated = isTerminated;
      if (!alreadyTerminated) {
        try {
          alreadyTerminated = checkCancellation(manager);
        } on Object {
          futureHandled = true;
          _ignoreFuture(future);
          unawaited(trackAction(manager, settlement));
          _trackPhysicalFuture(settlement);
          settlementTracked = true;
          rethrow;
        }
      }
      if (alreadyTerminated) {
        // Already terminated/disposed/cancelled (e.g. buildAction called
        // manager.dispose() or token.cancel() before returning a Future).
        // Track physical completion without arming any timeout Timer.
        futureHandled = true;
        _ignoreFuture(future);
        unawaited(trackAction(manager, settlement));
        _trackPhysicalFuture(settlement);
        settlementTracked = true;
        return null;
      }
      Duration? attemptTimeout;
      var allowErrorRetry = true;
      if (settlementError == null) {
        if (precomputedTimeoutError != null) {
          settlementError = precomputedTimeoutError;
          settlementStack = precomputedTimeoutStack;
          allowErrorRetry = false;
        } else if (hasPrecomputedTimeout) {
          attemptTimeout = precomputedTimeout;
        } else {
          try {
            attemptTimeout = timeout;
          } on Object catch (error, stackTrace) {
            settlementError = error;
            settlementStack = stackTrace;
            allowErrorRetry = false;
          }
        }
      }
      final useInlinePhysical =
          settlementError == null &&
          attemptTimeout == null &&
          identical(settlement, future);
      if (useInlinePhysical) {
        inlinedOwnerTrack = beginInlineAction(manager);
        if (!inlinedOwnerTrack) {
          unawaited(trackAction(manager, settlement));
        }
        _physicalActive++;
        inlinePhysical = true;
        settlementTracked = true;
      } else {
        unawaited(trackAction(manager, settlement));
        _trackPhysicalFuture(settlement);
        settlementTracked = true;
      }
      if (settlementError case final error?) {
        futureHandled = true;
        _ignoreFuture(future);
        _completeError(
          error,
          settlementStack!,
          manager,
          allowRetry: allowErrorRetry,
        );
        return isTerminated ? null : await result;
      }
      if (attemptTimeout != null) {
        var cancelledDuringTimeoutRead = isTerminated;
        if (!cancelledDuringTimeoutRead) {
          try {
            cancelledDuringTimeoutRead = checkCancellation(manager);
          } on Object {
            futureHandled = true;
            _ignoreFuture(future);
            rethrow;
          }
        }
        if (cancelledDuringTimeoutRead) {
          futureHandled = true;
          _ignoreFuture(future);
          return null;
        }
      }
      Object? data;
      try {
        if (attemptTimeout != null) {
          final completer = _timeoutCompleter = Completer<Object?>();
          late final Timer timer;
          timer = Timer(attemptTimeout, () {
            if (identical(_timeoutTimer, timer)) _timeoutTimer = null;
            if (identical(_timeoutCompleter, completer)) {
              _timeoutCompleter = null;
            }
            if (!completer.isCompleted) {
              completer.completeError(_EventAttemptTimeout._instance);
            }
          });
          _timeoutTimer = timer;
          futureHandled = true;
          try {
            unawaited(
              future.then(
                (value) {
                  timer.cancel();
                  if (identical(_timeoutTimer, timer)) _timeoutTimer = null;
                  if (identical(_timeoutCompleter, completer)) {
                    _timeoutCompleter = null;
                  }
                  if (!completer.isCompleted) completer.complete(value);
                },
                onError: (Object error, StackTrace stackTrace) {
                  timer.cancel();
                  if (identical(_timeoutTimer, timer)) _timeoutTimer = null;
                  if (identical(_timeoutCompleter, completer)) {
                    _timeoutCompleter = null;
                  }
                  if (!completer.isCompleted) {
                    completer.completeError(error, stackTrace);
                  }
                },
              ),
            );
            data = await completer.future;
          } finally {
            timer.cancel();
            if (identical(_timeoutTimer, timer)) _timeoutTimer = null;
            if (identical(_timeoutCompleter, completer)) {
              _timeoutCompleter = null;
            }
          }
        } else {
          futureHandled = true;
          data = await future;
        }
      } on _EventAttemptTimeout {
        try {
          if (!isTerminated) timeOut(manager);
        } on Object catch (error, stackTrace) {
          // The action can go on for long, so this does not wait for its end.
          handleAsyncError(error, stackTrace);
        }
        return null;
      } on Object catch (error, stackTrace) {
        try {
          if (inlinedOwnerTrack) {
            inlinedOwnerTrack = false;
            endInlineAction(manager);
          }
        } finally {
          if (inlinePhysical) {
            inlinePhysical = false;
            _releasePhysical();
          }
        }
        // A late action error cannot reopen a cancelled logical admission.
        if (isTerminated) return null;
        _completeError(error, stackTrace, manager);
        return isTerminated ? null : await result;
      }
      try {
        if (inlinedOwnerTrack) {
          inlinedOwnerTrack = false;
          endInlineAction(manager);
        }
      } finally {
        if (inlinePhysical) {
          inlinePhysical = false;
          _releasePhysical();
        }
      }
      try {
        _complete(data, manager);
      } on Object catch (error, stackTrace) {
        if (isTerminated) rethrow;
        _completeError(error, stackTrace, manager, allowRetry: false);
        return isTerminated ? null : await result;
      }
      return waitForPhysical ? data : _result;
    } on Object catch (error, stackTrace) {
      if (!futureHandled) {
        futureHandled = true;
        _ignoreFuture(future);
      }
      if (!settlementTracked && !identical(settlement, future)) {
        settlementTracked = true;
        _ignoreFuture(settlement);
      }
      if (!isTerminated) {
        try {
          _abort(manager, error, stackTrace);
        } on Object {
          // _abort always rethrows; continue so finally releases the slot.
        }
      }
      uncaughtError = error;
      uncaughtStack = stackTrace;
    } finally {
      if (waitForPhysical && _physicalActive > 0) {
        await (_physicalIdle ??= Completer<void>()).future;
      }
      if (onSlotComplete != null) {
        _releaseSlotOnce();
        if (uncaughtError != null) {
          if (_deferFailureDelivery && _terminalFailure != null) {
            _deferredQueuedFailure = true;
          } else {
            handleAsyncError(uncaughtError, uncaughtStack!);
          }
        }
      }
    }
    if (onSlotComplete == null) {
      Error.throwWithStackTrace(uncaughtError, uncaughtStack);
    }
    return null;
  }

  // ==================== Completion ====================

  void _complete(Object? data, M manager) {
    if (checkCancellation(manager)) return;

    recordCompletion(manager);
    if (checkCancellation(manager)) return;

    _result = data;
    _finish(manager, completeState(data), () => completed(data));
  }

  /// Ends in [state] and calls [deliver], also when a listener of the state
  /// throws. Rethrows the first exception.
  void _finish(M manager, S state, void Function() deliver) {
    EventCallbackErrors()
      ..invoke(() => terminate(manager, state: state, hasOutcome: true))
      ..invoke(deliver)
      ..rethrowIfPresent();
  }

  void _completeError(
    Object error,
    StackTrace stackTrace,
    M manager, {
    bool allowRetry = true,
    F? precomputedFailure,
    RetryPolicy? precomputedPolicy,
    bool hasPrecomputedPolicy = false,
  }) {
    try {
      if (checkCancellation(manager)) return;

      _result = null;
      final baseError =
          precomputedFailure ?? buildFailure(error, stackTrace, manager);
      if (checkCancellation(manager)) return;

      // Check for automatic retry
      if (allowRetry) {
        final policy = hasPrecomputedPolicy ? precomputedPolicy : retryPolicy;
        if (!hasPrecomputedPolicy && checkCancellation(manager)) return;
        if (policy != null && policy.shouldRetry(_retryAttempt, error)) {
          _scheduleRetry(policy, manager);
          return;
        }
      }

      if (checkCancellation(manager)) return;
      _finish(manager, errorState(baseError), () => failed(baseError));
    } on Object catch (hookError, hookStack) {
      _abort(manager, hookError, hookStack);
    }
  }

  void _scheduleRetry(RetryPolicy policy, M manager) {
    if (checkCancellation(manager)) return;
    final attempt = _retryAttempt;
    final delay = policy.getDelay(attempt);
    _retryAttempt++;

    if (checkCancellation(manager)) return;
    // Set state to indicate retry is pending
    publishState(retryState(attempt + 1, delay));

    if (checkCancellation(manager)) return;
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      _startRetry(manager);
    });
  }

  void _startRetry(M manager) {
    try {
      if (checkCancellation(manager)) return;
      if (isPaused || isManagerPaused(manager)) {
        if (!_retryDeferred) {
          _retryDeferred = true;
          onRetryDeferred(manager);
        }
        return;
      }
      final retry = run(manager);
      if (retry is Future<Object?>) {
        unawaited(retry.then<void>((_) {}, onError: handleAsyncError));
      }
    } on Object catch (error, stackTrace) {
      if (!isTerminated) {
        try {
          _abort(manager, error, stackTrace);
        } on Object {
          // _abort always rethrows after terminating and failing the completer.
        }
      }
      handleAsyncError(error, stackTrace);
    }
  }

  /// Whether a retry wait elapsed while paused and awaits a resume.
  bool get isRetryDeferred => _retryDeferred;

  /// Starts a retry that was held because the admission or manager was paused
  /// when its wait elapsed.
  ///
  /// Owners call this whenever the admission, its token, or the manager may
  /// have resumed. It does nothing unless a retry is held and neither the
  /// admission nor the manager is paused; the retry then starts on a later
  /// event-loop turn.
  void resumeDeferredRetry() {
    if (!_retryDeferred || isTerminated) return;
    final manager = _manager;
    if (manager == null) return;
    try {
      if (isPaused || isManagerPaused(manager)) return;
      _retryDeferred = false;
      onRetryCleared(manager);
      _retryTimer = Timer(Duration.zero, () {
        _retryTimer = null;
        _startRetry(manager);
      });
    } on Object catch (error, stackTrace) {
      if (!isTerminated) {
        try {
          _abort(manager, error, stackTrace);
        } on Object {
          // _abort always rethrows after terminating and failing the completer.
        }
      }
      handleAsyncError(error, stackTrace);
    }
  }

  /// Cancels this because it took too long.
  void timeOut(M manager) {
    _hasTimedOut = true;
    cancel('Event timed out', manager);
  }

  /// Cancels the logical admission through its typed state.
  void cancel(
    Object? reason,
    M manager, {
    bool retriable = true,
  }) {
    try {
      terminate(
        manager,
        state: cancelState(
          reason: reason ?? 'Event cancelled',
          retriable: retriable,
        ),
      );
    } on Object catch (error, stackTrace) {
      _abort(manager, error, stackTrace);
    }
  }

  Never _abort(
    M manager,
    Object error,
    StackTrace stackTrace, {
    String reason = 'Event lifecycle failed',
  }) {
    if (!isTerminated) {
      _result = null;
      try {
        terminate(manager, failure: error, failureStack: stackTrace);
      } on Object {
        // Preserve the lifecycle failure after attempting every release.
      }
      try {
        publishState(cancelState(reason: reason, retriable: false));
      } on Object {
        // Terminal notification must not replace the lifecycle failure.
      }
    }
    Error.throwWithStackTrace(error, stackTrace);
  }

  @override
  void handleAsyncError(Object error, StackTrace stackTrace) {
    if (!_logicalFailureDelivered) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }

  /// The synchronous result when already settled, or a [Future] resolving to
  /// the outcome when asynchronous.
  ///
  /// Preserves synchronous completion for synchronous events without
  /// allocating an unnecessary [Future] wrapper.
  FutureOr<Object?> get result {
    if (_isTerminated && _completer == null) {
      if (_terminalFailure case final failure?) {
        final stack = _terminalFailureStack;
        _terminalFailure = null;
        _terminalFailureStack = null;
        _logicalFailureDelivered = true;
        final completer = _completer = Completer<Object?>()
          ..completeError(failure, stack);
        return completer.future;
      }
      return _result;
    }
    _completer ??= Completer<Object?>();
    return _completer!.future;
  }
}
