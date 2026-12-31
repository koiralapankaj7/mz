/// Shares with the engine the admission of one event: the manager, the batches
/// and the saves all run their events through `_QueuedEvent`.
part of 'event_engine.dart';

/// What an event needs from being accepted by a manager to its end.
abstract interface class _EventRun<T> {
  /// The event is accepted.
  void begin();

  /// Completes when the events outside of its batch that it comes after have
  /// ended, or `null` when there are none.
  Future<void>? get turn;

  /// Runs [action] when all events that it comes after have ended.
  FutureOr<Object?> inTurn(FutureOr<Object?> Function() action);

  /// The admission ends, in [state] unless the event was canceled directly or
  /// its lifecycle failed.
  void end(EventState? state);

  /// The state it ended in is known to those who watch the event.
  void ended();
}

// A [BaseEvent.keylessLane] among the keys, where it equals none of these.
@immutable
class _Lane {
  const _Lane(this.lane);

  final Object lane;

  @override
  bool operator ==(Object other) => other is _Lane && other.lane == lane;

  @override
  int get hashCode => lane.hashCode;
}

// Wraps an event for queue processing with lifecycle management.
// Handles the full event lifecycle: queue -> run -> complete/error/cancel.
// Optimized to keep synchronous events synchronous (no Future overhead).
class _QueuedEvent<T, E extends BaseEvent<T>>
    extends EventAdmission<EventManager<T>, EventState, BaseError>
    implements EventQueueKeyedWork, EventQueueOrderedWork {
  _QueuedEvent({
    required E event,
    this.onDone,
    this.onError,
    this.batch,
    this.isAgain = false,
    int? order,
  }) : _event = event,
       order = order ?? _accepted++,
       _attemptCount = 0,
       super(initiallyTerminated: !event.canRetry) {
    if (!isTerminated) {
      final ctrl = event._stateControllerField;
      if (ctrl != null) {
        if (ctrl.isTerminal) {
          ctrl._state.reset();
          event._clearStateRecords();
        }
        event._setAdmissionOwner(this);
        _observingState = true;
        ctrl.addListener(_onStateChange);
      } else {
        if (event._inlineState?.isTerminal ?? false) {
          event
            .._inlineState = null
            .._clearStateRecords();
        }
        event._setAdmissionOwner(this);
      }
    }
  }

  _QueuedEvent._fromRunningFast({
    required E event,
    required this.onDone,
    required this.onError,
    required EventManager<T> manager,
    required bool alreadyTerminated,
  }) : _event = event,
       batch = null,
       isAgain = false,
       order = _accepted++,
       _attemptCount = 1,
       super(initiallyTerminated: alreadyTerminated) {
    if (alreadyTerminated) {
      giveUpSlot();
    } else {
      event._setAdmissionOwner(this);
      if (event._stateControllerField case final ctrl?) {
        ctrl.addListener(_onStateChange);
        _observingState = true;
      }
      try {
        if (!attach(manager) && !isTerminated) {
          terminate(manager);
        }
      } on Object {
        if (!isTerminated) {
          final owned = identical(event._currentAdmissionOwner, this);
          try {
            terminate(manager);
          } on Object {
            // Preserve lifecycle failure during teardown.
          }
          if (owned && !event.isUsed) {
            manager._cancelFastEventSafe(
              event,
              'Event lifecycle failed',
              retriable: false,
            );
          }
        }
        rethrow;
      }
    }
  }

  final E _event;
  final OnDone<T, E>? onDone;
  final OnError<T>? onError;

  /// The batch it runs in, beside the queue.
  final _BatchRun<T, BaseEvent<T>>? batch;

  /// Whether the event was added again because it failed.
  bool isAgain;

  /// The admission of the batch around all batches, or this one.
  _QueuedEvent<T, BaseEvent<T>> get outermost =>
      batch?._admission.outermost ?? this;
  _EventRun<T>? _run;
  bool _observingState = false;
  EventManager<T>? _owningManager;
  _UndoableEvents<T>? _undoTurn;
  bool _superseded = false;
  bool _detached = false;
  Object? _detachedPumpKey;
  List<_QueuedEvent<T, BaseEvent<T>>>? _extraWaiters;
  List<_QueuedEvent<T, BaseEvent<T>>>? _syncWakees;
  int _attemptCount;
  BaseError? _lastFailure;
  late EventError _errorState;

  late final Object? _initialPumpKey =
      _key ??
      switch (_event.keylessLane) {
        final lane? => _Lane(lane),
        null => null,
      };

  @override
  Object? get concurrencyKey => _detachedPumpKey ?? _initialPumpKey;

  // The key it was accepted with, which its operation has as well.
  late final Object? _key = _event.concurrencyKey;

  void _addWaiter(_QueuedEvent<T, BaseEvent<T>> earlier) {
    if (earlier.isTerminated) return;
    final waiters = _extraWaiters ??= <_QueuedEvent<T, BaseEvent<T>>>[];
    if (!waiters.contains(earlier)) waiters.add(earlier);
  }

  void _detachForLedger(_DetachedLedger<T> detached) {
    _detached = true;
    final key = _initialPumpKey;
    if (key != null) {
      _detachedPumpKey = _DetachedKey(detached.ledger, key);
    }
    if (_key case final publicKey?) {
      if (detached.preDetachWaiters[publicKey] case final waiters?) {
        waiters.removeWhere((w) => w.isTerminated);
        if (waiters.isEmpty) {
          detached.preDetachWaiters.remove(publicKey);
        } else {
          waiters.forEach(_addWaiter);
        }
      }
    }
  }

  static int _accepted = 0;

  /// When it was accepted or, in a batch, its place there.
  final int order;

  List<int> get _places => [...?batch?._admission._places, order];

  /// Whether the turn of this comes before that of [other].
  bool precedes(_QueuedEvent<T, BaseEvent<T>> other) {
    if (batch == null && other.batch == null) return order < other.order;
    final places = _places;
    final others = other._places;
    for (var i = 0; i < places.length && i < others.length; i++) {
      if (places[i] != others[i]) return places[i] < others[i];
    }
    return false;
  }

  Completer<void>? _ended;

  /// Completes when this has ended.
  Future<void> get whenEnded => isTerminated
      ? Future<void>.value()
      : (_ended ??= Completer<void>()).future;

  /// Registers [waiter] for an O(1) synchronous queue wake when this ends and
  /// returns [whenEnded].
  Future<void> waitFor(_QueuedEvent<T, BaseEvent<T>> waiter) {
    if (!isTerminated && waiter.batch == null) {
      final wakees = _syncWakees ??= <_QueuedEvent<T, BaseEvent<T>>>[];
      if (!wakees.contains(waiter)) wakees.add(waiter);
    }
    return whenEnded;
  }

  @override
  Future<void>? get turn {
    if (_extraWaiters case final waiters?) {
      waiters.removeWhere((w) => w.isTerminated);
      if (waiters.isEmpty) {
        _extraWaiters = null;
      } else {
        for (final w in waiters) {
          if (!w.isPaused || w.isRunning) {
            return w.waitFor(this);
          }
        }
      }
    }
    return _undoTurn?.turn ?? _run?.turn;
  }

  /// Whether its action has started and it has not ended.
  bool get isRunning => _attemptCount > 0 && !isTerminated;

  /// Whether it has ended, with everything it started.
  bool get isSettled =>
      isTerminated &&
      switch (_run) {
        _BatchRun(:final isSettled) => isSettled,
        _ => true,
      };

  /// Why the event has failed or timed out for good, or `null`.
  BaseError? get failure => _failure ??= hasTimedOut
      ? _event.buildError(
          TimeoutException('Event timed out', _event.timeout),
          StackTrace.current,
          _owningManager!,
        )
      : null;
  BaseError? _failure;
  @override
  bool get isPaused => _event.isPaused;
  @override
  int get priority => _event.priority;
  @override
  EventToken? get token => _event.token;
  @override
  bool get isCancelled => _event.isCancelled;
  @override
  bool get needsCancelState => !_event.isUsed;
  @override
  Duration? get timeout => _event.timeout;
  @override
  RetryPolicy? get retryPolicy => _event.retryPolicy;
  @override
  bool isManagerClosed(EventManager<T> manager) => manager._closed;
  @override
  bool isManagerPaused(EventManager<T> manager) => manager._isPaused;
  @override
  void onRetryDeferred(EventManager<T> manager) {
    manager._deferredRetries.add(this);
  }

  @override
  void onRetryCleared(EventManager<T>? manager) {
    manager?._deferredRetries.remove(this);
  }

  @override
  void attachToOwner(EventManager<T> manager) {
    _owningManager = manager;
    manager._ownership.attach(this, _event.token);
    if (batch == null && _event._isUndoable) {
      if (manager.undoManager case final history?) {
        _undoTurn = history._newest..add(this);
      }
    }
    if (identical(manager._addedAgain, _event)) isAgain = true;
    (_run = _event._accept(this, manager))?.begin();
  }

  @override
  void ending(EventState? state) {
    if (state is EventError) _failure = state.error;
    if (state is EventError || hasTimedOut) batch?.hasFailed = true;
    _run?.end(state);
  }

  void _leaveUndoTurn() {
    _undoTurn?.remove(this);
    batch?.settle();
  }

  void _recordUndo(UndoableEvent<T> event, EventManager<T> manager) {
    if (batch case final batch?) {
      batch._undoable.add(event);
    } else {
      manager.undoManager?.record(event);
    }
  }

  @override
  void detachFromOwner(EventManager<T>? manager, {required bool wasQueued}) {
    try {
      if (wasQueued) manager?._pump.remove(this);
      manager?._ownership.detach(this);
    } finally {
      _ended?.complete();
      _wakeDirectWaiters(manager, clearAll: true);
      if (isSettled) _leaveUndoTurn();
      if (identical(_event._currentAdmissionOwner, this)) {
        _event._setAdmissionOwner(null);
      }
    }
  }

  void _wakeDirectWaiters(EventManager<T>? manager, {required bool clearAll}) {
    final wakees = _syncWakees;
    if (wakees == null) return;
    if (clearAll) _syncWakees = null;
    if (manager == null) return;
    List<_QueuedEvent<T, BaseEvent<T>>>? remaining;
    for (final waiter in wakees) {
      if (waiter.turn == null) {
        manager._pump.resumeWaiting(waiter);
      } else if (!clearAll) {
        (remaining ??= <_QueuedEvent<T, BaseEvent<T>>>[]).add(waiter);
      }
    }
    if (!clearAll) _syncWakees = remaining;
  }

  @override
  void removeStateObserver() {
    if (_observingState) {
      _observingState = false;
      _event._stateControllerField?.removeListener(_onStateChange);
    }
  }

  @override
  void publishState(EventState state) {
    final ctrl = _event._stateControllerField;
    final alreadyTerminal =
        state.isTerminal &&
        (ctrl != null
            ? ctrl.isTerminal
            : (_event._inlineState?.isTerminal ?? false));
    Object? firstError;
    StackTrace? firstStack;
    if (!alreadyTerminal) {
      if (ctrl != null) {
        try {
          ctrl.value = state;
        } on Object catch (error, stackTrace) {
          firstError = error;
          firstStack = stackTrace;
        }
      } else {
        _event._inlineState = state;
      }
      if (EventManager._isDebug) _event._recordState(state);
    }
    switch (state) {
      case EventStart():
        try {
          if (!isTerminated && !isCancelled) {
            _attemptCount++;
            // Who hears it can cancel this, so it is told before the action
            // starts.
            if (!_detached) {
              if (_key case final key?) {
                _owningManager!.operations._markRunning(
                  key,
                  this,
                  attempt: _attemptCount,
                );
              }
            }
          }
        } on Object catch (error, stackTrace) {
          firstError ??= error;
          firstStack ??= stackTrace;
        }
      case EventRetry(:final attempt):
        try {
          if (!isTerminated && !isCancelled) {
            if (!_detached) {
              if (_key case final key?) {
                _owningManager!.operations._markRetrying(
                  key,
                  this,
                  attempt: attempt,
                  error: _lastFailure,
                );
              }
            }
          }
        } on Object catch (error, stackTrace) {
          firstError ??= error;
          firstStack ??= stackTrace;
        }
      case EventCancel():
        if (!_detached) {
          if (_key case final key?) {
            try {
              _owningManager?._operations?._markCancelled(key, this);
            } on Object catch (error, stackTrace) {
              firstError ??= error;
              firstStack ??= stackTrace;
            }
          }
        }
        try {
          _run?.ended();
        } on Object catch (error, stackTrace) {
          firstError ??= error;
          firstStack ??= stackTrace;
        }
      case _:
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStack!);
    }
  }

  @override
  EventState startState() => EventState.start();
  @override
  EventState completeState(Object? data) => EventState.complete(data: data);
  @override
  EventState errorState(BaseError failure) => _errorState = EventError(failure);
  @override
  EventState cancelState({Object? reason, bool retriable = true}) =>
      EventState.cancel(reason: reason, retriable: retriable);
  @override
  EventState retryState(int attempt, Duration delay) =>
      EventState.retry(attempt: attempt, delay: delay);

  void _onStateChange(EventState? state) {
    if (isTerminated) return;
    if (state is EventCancel) {
      EventCallbackErrors()
        ..invoke(() => terminate(attachedManager))
        ..invoke(() {
          if (!_detached) {
            if (_key case final key?) {
              _owningManager?._operations?._markCancelled(key, this);
            }
          }
        })
        ..invoke(() => _run?.ended())
        ..rethrowIfPresent();
    }
  }

  void _onPaused() {
    if (!isTerminated && !isRunning) {
      _wakeDirectWaiters(attachedManager, clearAll: false);
    }
  }

  void _onResumed() {
    if (!isTerminated) attachedManager?._onEventResumed();
  }

  bool _checkCancellation(EventManager<T> manager) =>
      checkCancellation(manager);

  @override
  void prepareQueue(EventManager<T> manager) {
    final pausedBeforeAdmission = _event._stateControllerField != null
        ? _event._stateControllerField!.isPaused
        : (_event._inlineState?.isPaused ?? false);
    if (batch == null) manager.logger?.addEvent(_event);
    publishState(EventState.queue());
    if (!isTerminated && !isCancelled) {
      if (!_detached) {
        if (_key case final key?) {
          manager.operations._markQueued(key, this);
        }
      }
      if (pausedBeforeAdmission) _event._stateController._onPause();
    }
  }

  @override
  void insertIntoQueue(EventManager<T> manager) {
    if (batch == null) manager._pump.add(this);
  }

  @override
  Future<Object?> physicalCompletion(Future<Object?> action) =>
      _event.physicalCompletion(action);

  @override
  Future<void> trackAction(EventManager<T> manager, Future<Object?> action) =>
      batch == null
      ? manager._actions.track(action)
      : super.trackAction(manager, action);

  @override
  bool beginInlineAction(EventManager<T> manager) {
    if (batch == null) manager._actions.beginInline();
    return true;
  }

  @override
  void endInlineAction(EventManager<T> manager) {
    if (batch == null) manager._actions.endInline();
  }

  @override
  FutureOr<Object?> buildAction(EventManager<T> manager) {
    if (_undoTurn != null && manager.undoManager!.isDisposed) {
      throw StateError('Undo history is disposed');
    }
    if (_event case final UndoableEvent<T> undoableEvent
        when _attemptCount == 1 &&
            !(manager.undoManager?._containsInUndo(undoableEvent) ?? false)) {
      undoableEvent._capture(manager, isAgain: isAgain);
    }
    return _event.buildAction(manager);
  }

  @override
  void recordCompletion(EventManager<T> manager) {
    if (_event case final UndoableEvent<T> undoableEvent) {
      _recordUndo(undoableEvent, manager);
    }
  }

  @override
  BaseError buildFailure(
    Object error,
    StackTrace stackTrace,
    EventManager<T> manager,
  ) {
    final failure = error is BaseError
        ? error
        : _event.buildError(error, stackTrace, manager);
    _lastFailure = failure;
    return failure;
  }

  @override
  void completed(Object? data) {
    EventCallbackErrors()
      ..invoke(() => _track((ops, key) => ops._markCompleted(key, this)))
      ..invoke(() => _run?.ended())
      ..invoke(() => onDone?.call(_event, data))
      ..rethrowIfPresent();
  }

  @override
  void failed(BaseError failure) {
    final attempt = math.max(_attemptCount, 1);
    EventCallbackErrors()
      ..invoke(
        () => _track(
          (ops, key) =>
              ops._markFailed(key, this, _errorState, attempt: attempt),
        ),
      )
      ..invoke(() => _run?.ended())
      ..invoke(
        () => _owningManager!._deliverFailure(_event, _errorState, onError),
      )
      ..rethrowIfPresent();
  }

  /// Tells the operations of the manager how this ended.
  void _track(void Function(OperationTracker<T> operations, Object key) mark) {
    final manager = _owningManager;
    if (_superseded || _detached || manager == null || manager._closed) return;
    if (manager._operations case final operations?) {
      if (_key case final key?) mark(operations, key);
    }
  }
}
