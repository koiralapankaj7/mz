/// Shares with the engine how an event is accepted and run: `_accept`,
/// `_EventRun` and `_QueuedEvent`.
part of 'event_engine.dart';

/// {@template mz_core.BatchEvent}
/// An event that processes multiple sub-events as a batch.
///
/// [BatchEvent] groups related events and processes them together.
/// It can be configured to fail fast on the first error or collect all errors.
///
/// ## Basic Usage
///
/// Process multiple events as a batch:
///
/// <!-- not checked: SaveItemEvent is the app's own event -->
/// ```dart
/// final events = [
///   SaveItemEvent(item1),
///   SaveItemEvent(item2),
///   SaveItemEvent(item3),
/// ];
///
/// manager.addEventToQueue(
///   BatchEvent(events),
///   onDone: (event, results) => print('All saved: $results'),
///   onError: (error) => print('Batch failed: $error'),
/// );
/// ```
///
/// ## Eager vs Lazy Error Handling
///
/// Controlling error handling behavior:
///
/// ```dart
/// // Fail fast - stop on first error (default)
/// final failFast = BatchEvent(events, eagerError: true);
///
/// // Collect all errors - process all events, then report failures
/// final collectAll = BatchEvent(events, eagerError: false);
/// ```
///
/// ## The Events of a Batch
///
/// They run beside the queue, each with its own [BaseEvent.retryPolicy],
/// [BaseEvent.timeout], token and listeners. A canceled one gives the result
/// `null`. They end with the batch: a batch that is canceled or times out
/// cancels them, and a batch that fails cancels the ones it never started. When
/// its own [BaseEvent.retryPolicy] runs it again, it leaves out the events that
/// have succeeded, also those of a batch in it, and waits for what still runs.
///
/// What its [UndoableEvent]s have done is one step for the [UndoRedoManager].
///
/// ## Handling Batch Errors
///
/// Access failed events from [BatchError]:
///
/// ```dart
/// manager.addEventToQueue(
///   BatchEvent(events, eagerError: false),
///   onError: (error) {
///     if (error is BatchError) {
///       for (final pending in error.pendingEvents) {
///         print('Failed: ${pending.event} - ${pending.error}');
///       }
///       // Retry failed events
///       error.onRetry?.call();
///     }
///   },
/// );
/// ```
///
/// See also:
///
/// * [BaseEvent], which defines individual queued events.
/// * [BatchError], which collects failed batch events.
/// {@endtemplate}
class BatchEvent<T, E extends BaseEvent<T>> extends BaseEvent<T> {
  /// Creates a new batch event.
  ///
  /// [events] is the collection of events to process.
  /// [eagerError] determines if the batch should fail on first error or
  /// collect all errors.
  /// [concurrent] determines whether all events start simultaneously (`true`)
  /// or run one at a time (`false`, the default).
  BatchEvent(
    this.events, {
    this.eagerError = true,
    this.concurrent = false,
    super.debugKey,
    super.token,
  });

  /// The collection of events to process in this batch.
  final Iterable<E> events;

  /// Whether to fail immediately on the first error.
  ///
  /// If `true`, remaining events are not processed after an error.
  /// If `false`, all events are processed and errors are collected.
  final bool eagerError;

  /// Whether to execute events concurrently.
  ///
  /// If `true`, all events start simultaneously using [Future.wait].
  /// If `false` (default), events run one at a time in order.
  final bool concurrent;

  @override
  bool isEnabled(EventManager<T> manager) =>
      events.isNotEmpty && events.any((e) => e.isEnabled(manager));

  @override
  bool get _isUndoable => events.any((event) => event._isUndoable);

  @override
  bool get _needsAdmission => true;

  /// Whether [events] have failed in another batch, and are added again.
  bool _hasFailedEvents = false;

  _BatchRun<T, E>? _lastRun;

  @override
  _BatchRun<T, E> _accept(
    _QueuedEvent<T, BaseEvent<T>> admission,
    EventManager<T> manager,
  ) => _lastRun = _BatchRun<T, E>(
    this,
    admission,
    manager,
    admission.isAgain ? _lastRun : null,
  );

  @override
  FutureOr<List<Object?>> buildAction(EventManager<T> manager) {
    final admission = _currentAdmissionOwner;
    if (admission is! _QueuedEvent<T, BaseEvent<T>>) {
      throw StateError('A batch only runs when it is added to a manager');
    }
    final run = (admission._run! as _BatchRun<T, E>)..hasFailed = false;
    final attempt = EventBatchExecution<_BatchChild<T, E>, BaseError>(
      events: run.children,
      eagerError: eagerError,
      concurrent: concurrent,
      action: (child) => child.run(manager),
      physicalCompletion: (child, action) => child.physicalEnd ?? action,
      failure: (child, error, stackTrace) => error is BaseError
          ? error
          : child.event.buildError(error, stackTrace, manager),
      batchFailure: (failed) {
        final known = {for (final (:event, error: _) in failed) event};
        final pending = List<PendingEvent<T, E>>.unmodifiable([
          for (final (event: child, :error) in failed)
            if (error != null || child.isDue)
              (event: child.event, error: error),
          if (concurrent && eagerError)
            for (final child in run.children)
              if (child.isDue && !known.contains(child))
                (event: child.event, error: child.failure),
        ]);
        return BatchError<T, E>(
          pendingEvents: pending,
          onRetry: () => manager.addEventToQueue(
            BatchEvent<T, E>(
              pending.map((item) => item.event),
              eagerError: eagerError,
              concurrent: concurrent,
              token: token,
              debugKey: debugKey,
            ).._hasFailedEvents = true,
          ),
        );
      },
    );
    final action = attempt.run();
    _settlement.completion = attempt.completionFor(action);
    return action;
  }

  final _settlement = EventBatchSettlement();

  @override
  Future<Object?> physicalCompletion(Future<Object?> action) =>
      _settlement.completionFor(action);
}

/// The events of one admission of a [BatchEvent].
///
/// They are accepted with the batch and run as part of it, each with its own
/// retries, timeout and listeners.
class _BatchRun<T, E extends BaseEvent<T>> implements _EventRun<T> {
  /// Goes on where [earlier] has failed, if there is one.
  _BatchRun(
    BatchEvent<T, E> batch,
    this._admission,
    this._manager,
    _BatchRun<T, E>? earlier,
  ) : _isEager = batch.eagerError {
    children = [
      if (earlier == null)
        for (final (index, event) in batch.events.indexed)
          _BatchChild(this, event, index, isAgain: batch._hasFailedEvents)
      else
        for (final child in earlier.children)
          if (child.isDone)
            child
          else
            _BatchChild(this, child.event, child.index, isAgain: true),
    ];
  }

  final _QueuedEvent<T, BaseEvent<T>> _admission;
  final EventManager<T> _manager;

  final bool _isEager;
  late final List<_BatchChild<T, E>> children;

  /// What to undo as one step, in the order it was done.
  final _undoable = <UndoableEvent<T>>[];
  bool _hasEnded = false;

  /// Whether an event has failed in this attempt of the batch.
  bool hasFailed = false;

  /// Whether the events that still wait for others do not start any more.
  bool get isStopped => _isEager && hasFailed;

  /// Whether the batch and all its events have ended.
  bool isSettled = false;

  @override
  void begin() {
    for (final child in children) {
      if (!child.isDone) child.accept(_manager);
    }
  }

  @override
  Future<void>? get turn =>
      children.any((child) => child.turn != null) ? _turnOfAll() : null;

  Future<void> _turnOfAll() async {
    for (final child in children) {
      for (var turn = child.turn; turn != null; turn = child.turn) {
        await turn;
      }
    }
  }

  @override
  FutureOr<Object?> inTurn(FutureOr<Object?> Function() action) => action();

  @override
  void end(EventState? state) {
    final errors = EventCallbackErrors();
    for (final child in children) {
      errors.invoke(() => child.endWith(_admission, state, _manager));
    }
    _hasEnded = true;
    errors
      ..invoke(settle)
      ..rethrowIfPresent();
  }

  @override
  void ended() {}

  /// Makes one undo step of what was done, once nothing runs any more.
  void settle() {
    if (!_hasEnded || isSettled || !children.every((c) => c.isSettled)) return;
    isSettled = true;
    try {
      if (_undoable.isNotEmpty) {
        _admission._recordUndo(
          _undoable.length == 1 ? _undoable.single : _UndoableBatch(_undoable),
          _manager,
        );
      }
    } finally {
      _admission._leaveUndoTurn();
    }
  }
}

/// An event of a [_BatchRun], across the attempts of the batch.
class _BatchChild<T, E extends BaseEvent<T>> {
  _BatchChild(this._batch, this.event, this.index, {required this.isAgain});

  final _BatchRun<T, E> _batch;
  final E event;
  final int index;

  /// Whether [event] is added again because it failed.
  bool isAgain;
  _QueuedEvent<T, BaseEvent<T>>? _admission;
  _RunElsewhere<T>? _elsewhere;
  bool _isStarted = false;

  /// Completes when the action of [event] has ended, while it runs or waits for
  /// its turn.
  Future<void>? physicalEnd;

  Future<void>? get turn => _admission?._run?.turn;

  bool get isSettled => _admission?.isSettled ?? true;

  /// Why [event] gave no result, once it has ended.
  BaseError? get failure => _elsewhere?.failure ?? _admission?.failure;

  /// Whether [event] has not run yet, and was not canceled either.
  bool get isDue =>
      !_isStarted && (failure != null || !(_admission?.isTerminated ?? false));

  /// Whether a batch that goes on where it failed has nothing to do for it.
  bool get isDone =>
      failure == null &&
      (_admission?.isTerminated ?? _elsewhere?._outcome.isCompleted ?? false);

  /// Readies [event] or, when it is under way elsewhere, joins that run.
  void accept(EventManager<T> manager) {
    _isStarted = false;
    physicalEnd = null;
    _admission = null;
    _elsewhere = null;
    if (event._currentAdmissionOwner case final owner?) {
      _elsewhere = _RunElsewhere(_batch, event, owner);
      return;
    }
    manager._beginAccepting();
    try {
      _admission = _QueuedEvent<T, E>(
        event: event,
        batch: _batch,
        order: index,
        isAgain: isAgain,
        onError: _ignore,
      )..enqueue(manager);
    } finally {
      manager._endAccepting();
    }
  }

  // The batch reports it.
  static void _ignore(BaseError error) {}

  /// Runs [event], unless an earlier attempt of the batch has done so or still
  /// does, or it was under way already.
  FutureOr<Object?> run(EventManager<T> manager) {
    if (_isStarted && failure != null) {
      isAgain = true;
      accept(manager);
    }
    if (_elsewhere case final run?) {
      _isStarted = true;
      return run.outcome;
    }
    final admission = _admission!;
    if (!admission.isTerminated && physicalEnd == null) {
      FutureOr<Object?> start() {
        _isStarted = true;
        return admission.execute();
      }

      final action = switch (admission._run) {
        final run? => run.inTurn(start),
        null => start(),
      };
      if (action is Future<Object?>) {
        late final Future<void> end;
        end = physicalEnd = action
            .then<void>((_) {}, onError: admission.handleAsyncError)
            .whenComplete(() {
              if (identical(physicalEnd, end)) physicalEnd = null;
            });
      }
    }
    Object? outcome(Object? data) => switch (admission.failure) {
      final failure? => throw failure,
      null => data,
    };
    final result = admission.result;
    if (result is Future<Object?>) return result.then(outcome);
    // The batch asks for the physical end of what returns a future.
    return physicalEnd == null
        ? outcome(result)
        : Future.sync(() => outcome(result));
  }

  /// Ends [event] when its batch ends, unless the batch only failed and the
  /// event has started.
  void endWith(
    _QueuedEvent<T, BaseEvent<T>> batch,
    EventState? state,
    EventManager<T> manager,
  ) {
    final admission = _admission;
    if (admission == null || admission.isTerminated) return;
    if (!_isStarted && batch.failure != null) {
      admission._failure = BaseError(
        asyncError: AsyncError(
          StateError('Event batch failed'),
          StackTrace.current,
        ),
        debugKey: event.debugKey,
      );
    }
    // A batch that was canceled itself stays so, also when one that hears of it
    // closes the manager.
    final own = batch._event.state;
    switch (own is EventCancel ? own : state) {
      case EventCancel() when batch.hasTimedOut && _isStarted:
        admission.timeOut(manager);
      case EventCancel(:final reason, :final retriable):
        admission.cancel(reason, manager, retriable: retriable);
      case _ when !_isStarted:
        admission.cancel('Event batch failed', manager);
      case _:
        break;
    }
  }
}

/// A run of an event that was under way when a batch with it began.
class _RunElsewhere<T> {
  _RunElsewhere(this._batch, this._event, this._owner) {
    _event._stateController.addListener(_onState);
  }

  final _BatchRun<T, BaseEvent<T>> _batch;
  final BaseEvent<T> _event;
  final Object _owner;
  final _outcome = Completer<Object?>();
  bool _isAwaited = false;

  /// Why it gave no result, once it has ended.
  BaseError? failure;

  /// What it returns.
  Future<Object?> get outcome {
    if (_owner case _QueuedEvent(
      isRunning: false,
      isTerminated: false,
      :final batch,
    ) when !identical(batch, _batch)) {
      throw StateError('$_event is waiting in a queue');
    }
    _isAwaited = true;
    return _outcome.future;
  }

  void _onState(EventState? state) {
    if (_outcome.isCompleted) return;
    switch (state) {
      case EventComplete(:final data):
        _outcome.complete(data);
      case EventError(:final error):
        // The batch reports what it waits for.
        if (_isAwaited) state._markReceived();
        failure = error;
      case EventCancel():
        if (_owner case _QueuedEvent(failure: final reason?)) failure = reason;
        if (failure == null) _outcome.complete();
      case _:
        return;
    }
    if (failure case final failure?) {
      _batch.hasFailed = true;
      _outcome
        ..future.ignore()
        ..completeError(failure);
    }
    _event._stateController.removeListener(_onState);
  }
}

/// The undoable events that one batch has done.
class _UndoableBatch<T> extends UndoableEvent<T> {
  _UndoableBatch(this.events) : _done = events.length;

  final List<UndoableEvent<T>> events;

  /// How many of [events] are in effect, so that an undo or redo that failed
  /// goes on where it stopped.
  int _done;

  @override
  void captureState(EventManager<T> manager) {}

  @override
  FutureOr<Object?> buildAction(EventManager<T> manager) => redo(manager);

  @override
  Future<void> undo(EventManager<T> manager) async {
    while (_done > 0) {
      final undone = events[_done - 1].undo(manager);
      if (undone is Future<void>) await undone;
      _done--;
    }
  }

  @override
  Future<void> redo(EventManager<T> manager) async {
    while (_done < events.length) {
      final redone = events[_done].redo(manager);
      if (redone is Future<void>) await redone;
      _done++;
    }
  }

  @override
  String get undoDescription =>
      {for (final event in events) event.undoDescription}.join(', ');
}
