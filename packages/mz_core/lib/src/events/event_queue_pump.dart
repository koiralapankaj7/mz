// Nominal single-member protocol interfaces keep optional pump capabilities
// explicit without detaching their documentation comments.
// ignore_for_file: one_member_abstracts

import 'dart:async';
import 'dart:collection';

import 'package:meta/meta.dart';

import 'package:mz_core/src/events/event_engine.dart'
    show Concurrent, ExecutionMode, Keyed, RateLimited, Sequential;
import 'package:mz_core/src/events/event_ownership.dart'
    show EventCallbackErrors;
import 'package:mz_core/src/scheduling/event_turn.dart';

/// Adapter protocol for an attached event admission.
abstract interface class EventQueueWork {
  /// Whether admission is paused.
  bool get isPaused;

  /// Larger priorities start earlier; equal priorities keep insertion order.
  int get priority;

  /// Updates the adapter's membership flag before lifecycle callbacks run.
  void setQueued({required bool value});

  /// Executes through the adapter's event lifecycle and result semantics.
  FutureOr<Object?> execute();

  /// Cancels a pending admission using the adapter's state and ownership rules.
  void cancelQueued(Object? reason);
}

/// A membership transition and its attempted restoration both failed.
///
/// Queue storage has already been reconciled. A faulty adapter must repair its
/// own flag before further use; neither failure is discarded.
class EventQueueMembershipException implements Exception {
  /// Creates an [EventQueueMembershipException] preserving both failures and
  /// their original stack traces.
  const EventQueueMembershipException({
    required this.operationError,
    required this.operationStack,
    required this.restorationError,
    required this.restorationStack,
  });

  /// Failure that prevented the membership transition.
  final Object operationError;

  /// Original transition stack.
  final StackTrace operationStack;

  /// Failure while restoring the adapter's flag.
  final Object restorationError;

  /// Original restoration stack.
  final StackTrace restorationStack;

  @override
  String toString() =>
      'Event queue membership transition and restoration failed';
}

/// Optional owner boundary for asynchronous execution failures.
abstract interface class EventQueueErrorHandler {
  /// Delivers an execution failure after the physical queue slot is released.
  void handleAsyncError(Object error, StackTrace stackTrace);
}

/// Optional protocol allowing an admission to release its active queue slot
/// once both its logical lifecycle and physical settlement are idle.
abstract interface class EventQueueSlotAware {
  /// Registers an idempotent slot-release callback for the current execution.
  void attachSlotRelease(void Function() release);
}

/// Optional protocol for admissions that settle their own asynchronous
/// execution, releasing the pump slot once and handling async errors without
/// an extra wrapper Future or closure per dispatch.
abstract interface class EventQueueSelfSettling {
  /// Runs the admission and reports whether execution is asynchronous.
  ///
  /// Returns `true` if execution is asynchronous (in which case the admission
  /// guarantees calling [onSlotComplete] exactly once), or `false` if it
  /// completed synchronously.
  bool executeSelfSettling(void Function() onSlotComplete);
}

/// Optional protocol exposing an event's concurrency lane key for [Keyed]
/// scheduling.
abstract interface class EventQueueKeyedWork {
  /// Optional lane key for serialized execution.
  ///
  /// Work sharing the same non-null key never overlaps. It is read once, when
  /// the work is accepted.
  Object? get concurrencyKey;
}

/// Optional protocol for work that may wait for work accepted before it.
///
/// Where the [ExecutionMode] runs work one after the other, in a [Sequential]
/// queue or for one key of a [Keyed] one, what was accepted later waits with
/// it. Work that was accepted earlier goes on, even with a lower priority.
abstract interface class EventQueueOrderedWork {
  /// Completes when the work that this waits for has ended, or `null` when it
  /// may start.
  ///
  /// It is read again after that, because there can be more to wait for.
  Future<void>? get turn;

  /// The place in the order of acceptance.
  int get order;
}

/// Optional protocol allowing an admission to abort and report a synchronous
/// failure encountered while inspecting its queued state (such as
/// [EventQueueWork.isPaused]).
abstract interface class EventQueueFailureHandler {
  /// Fails and detaches a queued admission after [error] prevented dispatch.
  void failQueued(Object error, StackTrace stackTrace);
}

/// Shared Dart scheduling for canonical and Flutter-compatible event managers.
///
/// The owner attaches admissions and handles active cancellation/stream
/// lifetime.
/// This pump owns queue ordering, dispatch turns, concurrency and rate windows.
class EventQueuePump<E extends EventQueueWork> {
  /// Creates a pump with validated limits before its first admission.
  ///
  /// [elapsedTime] must be nondecreasing; the default uses a Stopwatch.
  /// Supplying an elapsed clock supports deterministic rate-window tests.
  /// If the clock pauses or closes this pump, dispatch respects that change
  /// before starting another action or scheduling a timer. Clock failures
  /// propagate to the caller; pending work remains available for retry.
  ///
  /// [batchStopwatch] is borrowed and reset/started/stopped by dispatch. A fake
  /// clock can supply it without changing [frameBudget]. When `null`, uses
  /// [Stopwatch]. A `null` [frameBudget] leaves only [maxBatchSize] to end a
  /// turn and never
  /// reads the stopwatch.
  EventQueuePump({
    this.maxBatchSize = 50,
    this.frameBudget = const Duration(milliseconds: 8),
    this.mode = const Sequential(),
    Duration Function()? elapsedTime,
    this.turnScheduler,
    Stopwatch? batchStopwatch,
  }) : _elapsedTime = elapsedTime,
       _batchStopwatch = batchStopwatch,
       _hasCustomStopwatch = batchStopwatch != null,
       _isRateLimited = mode is RateLimited,
       _isKeyed = mode is Keyed,
       _allowKeylessSyncBypass = mode is Keyed && mode.allowKeylessSyncBypass {
    if (maxBatchSize <= 0) {
      throw ArgumentError.value(maxBatchSize, 'maxBatchSize');
    }
    if (frameBudget case final budget? when budget <= Duration.zero) {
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

  /// Maximum admissions per dispatch turn.
  final int maxBatchSize;

  /// Elapsed budget checked between callbacks, without preempting callbacks;
  /// `null` for none.
  final Duration? frameBudget;

  // Compared as an int so the per-admission check allocates no Duration.
  late final int? _frameBudgetMicroseconds = frameBudget?.inMicroseconds;

  /// Scheduling policy shared by both manager APIs.
  final ExecutionMode mode;

  /// Optional cancellable event-turn scheduler.
  ///
  /// When `null`, retains real platform yielding; custom callbacks must be
  /// deferred
  /// and return an idempotent canceler. Timer injection enables fake clocks.
  final void Function() Function(void Function())? turnScheduler;

  final _queue = _PriorityQueue<E>();
  final bool _hasCustomStopwatch;
  final bool _isRateLimited;
  final bool _isKeyed;
  final bool _allowKeylessSyncBypass;
  Map<Object, E>? _activeByKey;
  int _keylessActiveCount = 0;
  LinkedHashSet<E>? _insertionOrder;

  // The queued work of each key, and the one of them that each work is in, so
  // that no search has to go through all work. Work without a key is only here,
  // under `null`, in a [Keyed] queue.
  final _queuedByKey = HashSet<_QueuedOfKey<E>>();
  final _queuedWith = HashMap<E, _QueuedOfKey<E>>.identity();

  _PriorityQueue<E>? _queuedFor(Object? key) =>
      _queuedByKey.lookup(_QueuedOfKey<E>(key))?.work;

  // The queued work whose turn has not come. It is not looked at until then,
  // so that work with much to wait for costs no more than other work.
  final _waiting = HashMap<E, ({int priority, Object? lane})>.identity();
  final _waitingInLane = <Object, LinkedHashSet<E>>{};

  int get _keylessQueuedCount => _queuedFor(null)?.length ?? 0;
  int _scanCursor = 0;
  bool _isProcessing = false;
  bool _dispatching = false;
  int _admitting = 0;
  bool _isPaused = false;
  bool _closed = false;
  void Function()? _cancelQueueTurn;
  int _activeCount = 0;
  Completer<void>? _idle;
  Duration Function()? _elapsedTime;
  final _executionTimestamps = ListQueue<Duration>();
  Duration? _lastRateLimitSample;
  Timer? _rateLimitTimer;

  Duration _readElapsedTime() => (_elapsedTime ??= _monotonicTime())();

  /// Enables O(1) insertion-order tracking so [removeOldest] evicts the oldest
  /// admitted item regardless of priority order.
  void enableInsertionOrderTracking() {
    if (_insertionOrder != null) return;
    _insertionOrder = LinkedHashSet<E>.identity()..addAll(_queue);
  }

  /// Removes and returns the oldest queued item by insertion order, or the
  /// front item when insertion-order tracking is disabled.
  E removeOldest() {
    final order = _insertionOrder;
    if (order != null) {
      while (order.isNotEmpty) {
        final oldest = order.first;
        order.remove(oldest);
        if (_removeIdentical(oldest)) {
          _onQueuedRemoved(oldest);
          _scanCursor = 0;
          return oldest;
        }
      }
    }
    _scanCursor = 0;
    final oldest = queue.first;
    _removeIdentical(oldest);
    _onQueuedRemoved(oldest);
    return oldest;
  }

  /// Removes a specific admission by identity and keeps insertion order synced.
  bool remove(E work) {
    _insertionOrder?.remove(work);
    final removed = _removeIdentical(work);
    if (removed) {
      _onQueuedRemoved(work);
      _scanCursor = 0;
    }
    return removed;
  }

  /// Returns the currently executing work for [key] in [Keyed] mode, if any.
  E? activeForKey(Object key) => _activeByKey?[key];

  /// Returns whether [key] currently has active or queued work.
  bool hasKey(Object key) =>
      (_activeByKey?.containsKey(key) ?? false) || _queuedFor(key) != null;

  /// Returns the first queued admission whose
  /// [EventQueueKeyedWork.concurrencyKey] equals [key], optionally skipping
  /// [exclude] or any item rejected by [where].
  E? firstQueuedForKey(
    Object key, {
    E? exclude,
    bool Function(E work)? where,
  }) => _queuedFor(key)
      ?.where(
        (queued) =>
            !identical(queued, exclude) && (where == null || where(queued)),
      )
      .firstOrNull;

  /// Removes and returns all queued admissions whose
  /// [EventQueueKeyedWork.concurrencyKey] equals [key], updating their queued
  /// membership flag to `false`.
  List<E> removeQueuedForKey(Object key) {
    final removed = [...?_queuedFor(key)];
    for (final work in removed) {
      remove(work);
      work.setQueued(value: false);
    }
    return removed;
  }

  /// What runs its work one after the other, for work with [key].
  Object? _laneOf(Object? key) => switch (mode) {
    Sequential() => this,
    Keyed() => key ?? this,
    Concurrent() || RateLimited() => null,
  };

  /// Whether [work] comes after work of its [lane] that waits.
  bool _isBehindWaiting(E work, Object? lane) =>
      _waitingInLane[lane]?.any(
        (first) =>
            _orderOf(first) < _orderOf(work) &&
            _waiting[first]!.priority >= work.priority,
      ) ??
      false;

  int _orderOf(E work) => (work as EventQueueOrderedWork).order;

  /// Takes [work] out of the way when it is not its turn yet. Returns whether
  /// it did.
  bool _setAside(E work, Object? lane) {
    if (work is! EventQueueOrderedWork) return false;
    final turn = (work as EventQueueOrderedWork).turn;
    if (turn == null) return false;
    final priority = _queue.priorityOf(work);
    if (priority == null) return true;
    _queue.removeIdentical(work);
    _waiting[work] = (priority: priority, lane: lane);
    if (lane != null) {
      (_waitingInLane[lane] ??= LinkedHashSet<E>.identity()).add(work);
    }
    unawaited(turn.then((_) => _resume(work)));
    return true;
  }

  /// Looks at [work] again, unless it was removed.
  void _resume(E work) {
    final place = _stopWaiting(work);
    if (place == null || _closed) return;
    _queue.insertInOrder(
      work,
      place.priority,
      (other) => _orderOf(other) < _orderOf(work),
    );
    _scanCursor = 0;
    _scheduleNextBasedOnMode();
  }

  ({int priority, Object? lane})? _stopWaiting(E work) {
    final place = _waiting.remove(work);
    if (place?.lane case final lane?) {
      final others = _waitingInLane[lane]!..remove(work);
      if (others.isEmpty) _waitingInLane.remove(lane);
    }
    return place;
  }

  void _onQueued(E work, Object? key, {required bool first}) {
    if (key == null && !_isKeyed) return;
    var others = _QueuedOfKey<E>(key);
    if (!_queuedByKey.add(others)) others = _queuedByKey.lookup(others)!;
    final priority = _queue.priorityOf(work)!;
    first
        ? others.work.insertInOrder(work, priority, (_) => false)
        : others.work.addWithPriority(work, priority);
    _queuedWith[work] = others;
  }

  void _onQueuedRemoved(E work) {
    final others = _queuedWith.remove(work);
    if (others == null) return;
    others.work.removeIdentical(work);
    if (others.work.isEmpty) _queuedByKey.remove(others);
  }

  Iterable<E> get _members => _queue.followedBy(_waiting.keys);

  /// The queued work, in the order it starts.
  Iterable<E> get queue => _waiting.isEmpty
      ? _queue
      : ([..._members]..sort((a, b) {
          final byPriority = _priorityOf(b).compareTo(_priorityOf(a));
          return byPriority != 0 ? byPriority : _orderOf(a) - _orderOf(b);
        }));

  int _priorityOf(E work) =>
      _queue.priorityOf(work) ?? _waiting[work]!.priority;

  /// How much work is queued.
  int get queueLength => _queue.length + _waiting.length;

  /// Whether nothing is queued.
  bool get hasNoWork => _queue.isEmpty && _waiting.isEmpty;

  /// Whether dispatch is running or awaiting active work.
  bool get isProcessing => _isProcessing;

  /// Whether dispatch is paused.
  bool get isPaused => _isPaused;

  /// Whether the pump has stopped accepting work.
  bool get isClosed => _closed;

  /// Waits for active dispatches after the owner has stopped admission.
  Future<void> get whenIdle => _activeCount == 0
      ? Future<void>.value()
      : (_idle ??= Completer<void>()).future;

  void _releaseActive() {
    _activeCount--;
    if (_activeCount == 0) {
      _idle?.complete();
      _idle = null;
    }
  }

  /// Whether scheduling policy permits another active admission.
  bool get canStartMore {
    if (_closed) return false;
    final canStart = _canStartMore;
    return !_closed && canStart;
  }

  /// Inserts an already-attached admission without executing it.
  ///
  /// Failed membership updates remove only this admission and restore its flag.
  /// Reentrant dispatch during attachment waits for a later dispatch request.
  void add(E work) => _admit(work, first: false);

  /// Inserts an already-attached admission ahead of every queued one,
  /// whatever the priorities, without executing it.
  ///
  /// Later [add] calls still order by priority from the back of the queue,
  /// so a jumped admission stays ahead of equal or lower priorities.
  void addFirst(E work) => _admit(work, first: true);

  void _admit(E work, {required bool first}) {
    if (_closed) throw StateError('Event queue pump is closed');
    _admitting++;
    var inserted = false;
    try {
      final key = work is EventQueueKeyedWork
          ? (work as EventQueueKeyedWork).concurrencyKey
          : null;
      first ? _queue.addFirst(work) : _insertByPriority(work);
      inserted = true;
      _insertionOrder?.add(work);
      _onQueued(work, key, first: first);
      _scanCursor = 0;
      work.setQueued(value: true);
    } on Object catch (error, stack) {
      if (inserted) {
        _insertionOrder?.remove(work);
        if (_removeIdentical(work)) _onQueuedRemoved(work);
        _restoreMembership(work, false, (error, stack));
      }
      rethrow;
    } finally {
      _admitting--;
    }
  }

  /// Requests an event-loop turn if more dispatch is permitted.
  ///
  /// When a [RateLimited] window is full, arms the timer that dispatches
  /// once the window expires instead.
  void scheduleNext() => _scheduleNextBasedOnMode();

  /// Stops dispatch turns and timers.
  ///
  /// The owner releases admissions separately.
  void close() {
    if (_closed) return;
    _closed = true;
    final cancelTurn = _cancelQueueTurn;
    _cancelQueueTurn = null;
    cancelTurn?.call();
    _rateLimitTimer?.cancel();
    _rateLimitTimer = null;
    if (_activeCount == 0) _isProcessing = false;
  }

  // Whether more events can be started based on mode.
  bool get _canStartMore => switch (mode) {
    Sequential() => _canStartSequential,
    Concurrent(:final maxConcurrency) => _canStartConcurrent(maxConcurrency),
    Keyed(:final maxConcurrency) => _canStartConcurrent(maxConcurrency),
    RateLimited(:final limit, :final window) => _canStartRateLimited(
      limit,
      window,
    ),
  };

  /// Returns whether newly admitted work in [Keyed] mode can begin
  /// synchronously in the current turn.
  bool canStartImmediately({required bool isKeyless}) =>
      !_closed &&
      !_isPaused &&
      !_dispatching &&
      _admitting == 0 &&
      (isKeyless
          ? _keylessActiveCount == 0 &&
                (_canStartMore || _allowKeylessSyncBypass)
          : _canStartMore);

  bool get _canBypassKeylessNow =>
      _allowKeylessSyncBypass &&
      _keylessActiveCount == 0 &&
      _keylessQueuedCount > 0;

  bool get _canStartSequential => _activeCount < 1;

  bool _canStartConcurrent(int? maxConcurrency) =>
      maxConcurrency == null || _activeCount < maxConcurrency;

  bool _canStartRateLimited(int limit, Duration window) {
    final now = _readElapsedTime();
    if (_closed || _isPaused) return false;
    _lastRateLimitSample = now;
    _pruneRateLimitWindow(window, now);
    return _executionTimestamps.length < limit;
  }

  void _pruneRateLimitWindow(Duration window, Duration now) {
    while (_executionTimestamps.isNotEmpty &&
        (now - _executionTimestamps.first) >= window) {
      _executionTimestamps.removeFirst();
    }
  }

  void _recordExecution() {
    if (mode is RateLimited) {
      final now = _lastRateLimitSample ?? _readElapsedTime();
      _lastRateLimitSample = null;
      _executionTimestamps.addLast(now);
    }
  }

  /// Number of events currently executing.
  int get activeEventCount => _activeCount;

  // Stopwatch for time-based batching (reused to avoid allocations).
  Stopwatch? _batchStopwatch;
  bool _batchClockRunning = false;

  void _stopBatchClock() {
    if (_batchClockRunning) {
      _batchClockRunning = false;
      _batchStopwatch?.stop();
    }
  }

  /// Whether an idle, non-rate-limited pump can execute a single synchronous
  /// event inline without queue insertion or stopwatch overhead.
  bool get canRunFastSync =>
      !_closed &&
      !_isPaused &&
      !_dispatching &&
      _admitting == 0 &&
      !_isRateLimited &&
      (_allowKeylessSyncBypass
          ? _keylessActiveCount == 0 && _keylessQueuedCount == 0
          : !_isProcessing && _activeCount == 0 && hasNoWork);

  /// Enters the inline synchronous execution slot.
  void enterFastSync() {
    _isProcessing = true;
    _dispatching = true;
    _activeCount++;
    if (_isKeyed) _keylessActiveCount++;
  }

  /// Exits the inline synchronous execution slot, draining any work enqueued
  /// re-entrantly during the action or its completion callback.
  void exitFastSync({required bool failed}) {
    if (_isKeyed && _keylessActiveCount > 0) _keylessActiveCount--;
    _releaseActive();
    if (failed) {
      _dispatching = false;
      _scheduleNextBasedOnMode();
      return;
    }
    if (_queue.isEmpty || _closed || _isPaused) {
      _dispatching = false;
      if (_activeCount == 0) _isProcessing = false;
      return;
    }
    if (maxBatchSize <= 1) {
      _dispatching = false;
      _scheduleNextBasedOnMode();
      return;
    }
    try {
      _processBatch(alreadyStarted: 1);
    } on Object {
      if (_activeCount == 0) _isProcessing = false;
      rethrow;
    } finally {
      _stopBatchClock();
      _dispatching = false;
    }
  }

  /// Marks an inline fast-path attempt as awaiting an async [Future] without
  /// wrapping in an admission or `_settle` helper.
  ///
  /// The caller must call [finishFastAsync] once when the physical action
  /// settles.
  void beginFastAsync() {
    _dispatching = false;
    if (_queue.isNotEmpty && !_closed && !_isPaused) {
      _scheduleNextBasedOnMode();
    }
  }

  /// Releases the slot held by a fast-path async action started via
  /// [enterFastSync] + [beginFastAsync].
  void finishFastAsync() {
    if (_isKeyed) {
      _onKeylessEventComplete();
    } else {
      _onEventComplete();
    }
  }

  /// Promotes an inline fast-path attempt whose action returned a [Future] to
  /// normal asynchronous settlement without re-queuing.
  void promoteFastAsync(E work, Future<Object?> execution) {
    var released = false;
    void releaseSlot() {
      if (released) return;
      released = true;
      if (_isKeyed) {
        _onKeylessEventComplete();
      } else {
        _onEventComplete();
      }
    }

    if (work case final EventQueueSlotAware aware) {
      aware.attachSlotRelease(releaseSlot);
    }
    unawaited(_settle(execution, work, releaseSlot));
    _dispatching = false;
    if (_queue.isNotEmpty && !_closed && !_isPaused) {
      _scheduleNextBasedOnMode();
    }
  }

  /// Dispatches until capacity, count or elapsed budget ends this turn.
  void processQueue() {
    if (_dispatching || _admitting != 0) return;
    _dispatching = true;
    try {
      _processBatch();
    } on Object {
      if (_activeCount == 0) _isProcessing = false;
      rethrow;
    } finally {
      _stopBatchClock();
      _dispatching = false;
    }
  }

  void _processBatch({int alreadyStarted = 0}) {
    final cancelTurn = _cancelQueueTurn;
    _cancelQueueTurn = null;
    cancelTurn?.call();
    if (_closed || _queue.isEmpty || _isPaused) {
      // Only mark as not processing if no active events
      if (_activeCount == 0) _isProcessing = false;
      return;
    }
    _isProcessing = true;

    // Time-based batching for UI responsiveness. Skip stopwatch syscalls for
    // the common 1-item queue unless a custom (e.g. fake) stopwatch was passed.
    final budget = _frameBudgetMicroseconds;
    Stopwatch? stopwatch;
    if (budget != null && (_hasCustomStopwatch || _queue.length > 1)) {
      stopwatch = (_batchStopwatch ??= Stopwatch())
        ..reset()
        ..start();
      _batchClockRunning = true;
    }

    var started = alreadyStarted;
    var cursor = _scanCursor < _queue.length ? _scanCursor : 0;
    _scanCursor = 0;
    var skippedInTurn = 0;
    var wrapped = false;

    while (!_closed &&
        _queue.isNotEmpty &&
        !_isPaused &&
        started < maxBatchSize &&
        skippedInTurn < _queue.length &&
        (started == alreadyStarted ||
            budget == null ||
            stopwatch == null ||
            stopwatch.elapsedMicroseconds < budget) &&
        (_canStartMore || _canBypassKeylessNow)) {
      if (stopwatch == null && budget != null && started > alreadyStarted) {
        stopwatch = (_batchStopwatch ??= Stopwatch())
          ..reset()
          ..start();
        _batchClockRunning = true;
      }
      // The supplied elapsed clock may pause or close the owner.
      if (_closed || _isPaused || _queue.isEmpty) break;
      if (cursor >= _queue.length) {
        if (wrapped) break;
        cursor = 0;
        wrapped = true;
      }
      final completer = cursor == 0 ? _queue.first : _queue.elementAt(cursor);

      // Skip paused events in place so priority and FIFO order are preserved.
      final bool paused;
      final Object? itemKey;
      try {
        itemKey = _isKeyed ? _queuedWith[completer]?.key : null;
        final lane = _laneOf(itemKey);
        final isBehind = _isBehindWaiting(completer, lane);
        if (!isBehind && _setAside(completer, lane)) continue;
        paused = isBehind || completer.isPaused;
      } on Object catch (error, stackTrace) {
        if (completer case final EventQueueFailureHandler handler) {
          _failQueuedWork(completer, handler, error, stackTrace);
          if (_closed || _isPaused) break;
          cursor = 0;
          skippedInTurn = 0;
          wrapped = false;
          continue;
        }
        rethrow;
      }
      if (_closed || _isPaused) break;
      if (cursor >= _queue.length ||
          !identical(
            cursor == 0 ? _queue.first : _queue.elementAt(cursor),
            completer,
          )) {
        cursor = 0;
        skippedInTurn = 0;
        wrapped = false;
        continue;
      }
      final blockedByKeyless =
          _isKeyed && itemKey == null && _keylessActiveCount > 0;
      final blockedByCapacity = itemKey != null && !_canStartMore;
      if (paused ||
          blockedByKeyless ||
          blockedByCapacity ||
          (itemKey != null && (_activeByKey?.containsKey(itemKey) ?? false))) {
        cursor++;
        skippedInTurn++;
        continue;
      }

      // Not paused - transition membership before removing and starting.
      try {
        completer.setQueued(value: false);
      } on Object catch (error, stack) {
        if (_containsIdentical(completer)) {
          _restoreMembership(completer, true, (error, stack));
        }
        rethrow;
      }
      if (_closed ||
          _isPaused ||
          cursor >= _queue.length ||
          !identical(
            cursor == 0 ? _queue.first : _queue.elementAt(cursor),
            completer,
          )) {
        if (_containsIdentical(completer)) {
          _restoreMembership(completer, true, null);
        }
        if (_closed || _isPaused) break;
        cursor = 0;
        skippedInTurn = 0;
        wrapped = false;
        continue;
      }
      if (cursor == 0) {
        _queue.removeFirst();
        _insertionOrder?.remove(completer);
      } else {
        _insertionOrder?.remove(completer);
        _removeIdentical(completer);
      }
      _onQueuedRemoved(completer);
      cursor = 0;
      skippedInTurn = 0;
      wrapped = false;
      started++;
      _activeCount++;
      if (_isKeyed) {
        if (itemKey != null) {
          (_activeByKey ??= <Object, E>{})[itemKey] = completer;
        } else {
          _keylessActiveCount++;
        }
      }
      _recordExecution();

      try {
        if (completer case final EventQueueSelfSettling selfSettling) {
          final activeKey = itemKey;
          final onSlotComplete = !_isKeyed
              ? _onEventCompleteRef
              : activeKey != null
              ? () => _onKeyedEventComplete(activeKey, completer)
              : _onKeylessEventCompleteRef;
          if (!selfSettling.executeSelfSettling(onSlotComplete)) {
            _releaseWorkSlot(itemKey, completer);
          }
        } else {
          final result = completer.execute();
          if (result is Future<Object?>) {
            var released = false;
            void releaseSlot() {
              if (released) return;
              released = true;
              _completeWorkSlot(itemKey, completer);
            }

            if (completer case final EventQueueSlotAware aware) {
              aware.attachSlotRelease(releaseSlot);
            }
            unawaited(_settle(result, completer, releaseSlot));
          } else {
            _releaseWorkSlot(itemKey, completer);
          }
        }
      } on Object {
        _releaseWorkSlot(itemKey, completer);
        _stopBatchClock();
        _scheduleNextBasedOnMode();
        rethrow;
      }
    }

    _stopBatchClock();

    // Track if all remaining events are paused without mutating queue order.
    var allPaused = false;
    if (_queue.isNotEmpty) {
      if (skippedInTurn >= _queue.length) {
        allPaused = true;
      } else if (started == 0 && skippedInTurn > 0) {
        allPaused = _areRemainingPaused(from: cursor);
        if (!allPaused) {
          _scanCursor = cursor < _queue.length ? cursor : 0;
        }
      }
    }

    // Schedule next batch based on mode
    if (started > 0 || (_queue.isNotEmpty && !allPaused)) {
      _scheduleNextBasedOnMode();
    } else if (_activeCount == 0) {
      // No active events and nothing started - stop processing
      _isProcessing = false;
    }
    // else: active events running, they'll trigger next batch on complete
  }

  bool _isWorkBlocked(E completer) {
    final key = _isKeyed ? _queuedWith[completer]?.key : null;
    if (_isBehindWaiting(completer, _laneOf(key)) || completer.isPaused) {
      return true;
    }
    if (_isKeyed) {
      if (key == null) return _keylessActiveCount > 0;
      if (_activeByKey?.containsKey(key) ?? false) return true;
    }
    return false;
  }

  // Checks whether every remaining queued item starting at from is paused or
  // waiting on a busy concurrency key, without mutating queue order.
  bool _areRemainingPaused({required int from}) {
    final queue = _queue;
    final maxFailures = queue.length;
    var failures = 0;
    // By index: a paused flag read may change the queue.
    for (var index = from; index < queue.length; index++) {
      final completer = queue.elementAt(index);
      try {
        if (!_isWorkBlocked(completer)) return false;
      } on Object catch (error, stackTrace) {
        if (completer case final EventQueueFailureHandler handler) {
          _failQueuedWork(completer, handler, error, stackTrace);
          if (_closed || _isPaused) return true;
          if (++failures > maxFailures) return false;
          index--;
          continue;
        }
        rethrow;
      }
    }
    for (var index = 0; index < from && index < queue.length; index++) {
      final completer = queue.elementAt(index);
      try {
        if (!_isWorkBlocked(completer)) return false;
      } on Object catch (error, stackTrace) {
        if (completer case final EventQueueFailureHandler handler) {
          _failQueuedWork(completer, handler, error, stackTrace);
          if (_closed || _isPaused) return true;
          if (++failures > maxFailures) return false;
          index--;
          continue;
        }
        rethrow;
      }
    }
    return true;
  }

  void _failQueuedWork(
    E completer,
    EventQueueFailureHandler handler,
    Object error,
    StackTrace stackTrace,
  ) {
    final removed = remove(completer);
    if (removed) {
      try {
        completer.setQueued(value: false);
      } on Object catch (flagError, flagStack) {
        Zone.current.handleUncaughtError(flagError, flagStack);
      }
    }
    try {
      handler.failQueued(error, stackTrace);
    } on Object catch (failError, failStack) {
      Zone.current.handleUncaughtError(failError, failStack);
    }
  }

  // Awaits rather than registering then/onError callbacks: zones that wrap
  // registered callbacks (stack-chain capture in tests) would otherwise pay
  // for every asynchronous admission. The slot is freed before the work's
  // error handler runs, matching the order a then/onError pair would give.
  Future<void> _settle(
    Future<Object?> result,
    E completer,
    void Function() releaseSlot,
  ) async {
    try {
      await result;
    } on Object catch (error, stackTrace) {
      releaseSlot();
      if (completer case final EventQueueErrorHandler handler) {
        handler.handleAsyncError(error, stackTrace);
      } else {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
      return;
    }
    releaseSlot();
  }

  void _releaseWorkSlot(Object? itemKey, E completer) {
    if (_isKeyed) {
      if (itemKey != null) {
        final active = _activeByKey;
        if (active != null && identical(active[itemKey], completer)) {
          active.remove(itemKey);
        }
      } else if (_keylessActiveCount > 0) {
        _keylessActiveCount--;
      }
    }
    _releaseActive();
  }

  void _completeWorkSlot(Object? itemKey, E completer) {
    if (_isKeyed) {
      if (itemKey != null) {
        _onKeyedEventComplete(itemKey, completer);
        return;
      }
      _onKeylessEventComplete();
      return;
    }
    _onEventComplete();
  }

  void _onKeyedEventComplete(Object key, E completer) {
    final active = _activeByKey;
    if (active != null && identical(active[key], completer)) {
      active.remove(key);
    }
    _onEventComplete();
  }

  void _onKeylessEventComplete() {
    if (_keylessActiveCount > 0) _keylessActiveCount--;
    _onEventComplete();
  }

  late final void Function() _onKeylessEventCompleteRef =
      _onKeylessEventComplete;

  // Called when an async event completes to potentially start more events.
  void _onEventComplete() {
    _releaseActive();

    // Try to start more events if queue has items
    if (_queue.isNotEmpty && !_isPaused) {
      // Use mode-aware scheduling to respect throttle/rate-limit timings
      _scheduleNextBasedOnMode();
    } else if (_activeCount == 0) {
      _isProcessing = false;
    }
  }

  // Schedules next batch based on the execution mode.
  void _scheduleNextBasedOnMode() {
    if (_closed || _queue.isEmpty || _isPaused) {
      if (_activeCount == 0) _isProcessing = false;
      return;
    }

    switch (mode) {
      case Sequential():
      case Concurrent():
      case Keyed():
        _scheduleNext();
      case RateLimited(:final limit, :final window):
        _scheduleRateLimited(limit, window);
    }
  }

  void _scheduleRateLimited(int limit, Duration window) {
    _rateLimitTimer?.cancel();
    _rateLimitTimer = null;

    final canStart = _canStartMore;
    if (_closed || _isPaused) return;
    if (canStart) {
      _scheduleNext();
      return;
    }

    // Sliding window: the next slot opens when the oldest active timestamp
    // exits the window (oldest + window - now).
    final now = _readElapsedTime();
    if (_closed || _isPaused) return;
    _pruneRateLimitWindow(window, now);
    if (_executionTimestamps.length < limit) {
      _scheduleNext();
      return;
    }
    final remaining = window - (now - _executionTimestamps.first);

    // coverage:ignore-start
    // Race condition guard: window could expire between _canStartMore check
    // and the elapsed-time sample above.
    if (remaining <= Duration.zero) {
      _scheduleNext();
    } else {
      // coverage:ignore-end
      // Not actively processing - just waiting for timer
      if (_activeCount == 0) _isProcessing = false;
      _rateLimitTimer = Timer(remaining, processQueue);
    }
  }

  void _scheduleNext() {
    if (_closed ||
        _queue.isEmpty ||
        _isPaused ||
        (!_canStartMore && !_canBypassKeylessNow)) {
      if (_activeCount == 0) _isProcessing = false;
      return;
    }
    if (_closed || _isPaused || _cancelQueueTurn != null) return;
    _cancelQueueTurn = (turnScheduler ?? scheduleEventTurn)(_runTurn);
  }

  // One callback for every turn/slot, so scheduling allocates no closure.
  late final void Function() _runTurn = _onTurn;
  late final void Function() _onEventCompleteRef = _onEventComplete;

  void _onTurn() {
    _cancelQueueTurn = null;
    processQueue();
  }

  /// Pauses event processing.
  ///
  /// Events added while paused will be queued but not processed until
  /// [resumeEvents] (or [clearEvents], which resumes) is called.
  ///
  /// Any pending throttle or rate-limit timers are canceled while paused.
  void pauseEvents() {
    if (_closed || _isPaused) return;
    _isPaused = true;
    final cancelTurn = _cancelQueueTurn;
    _cancelQueueTurn = null;
    cancelTurn?.call();
    if (_activeCount == 0) _isProcessing = false;
    // Cancel any pending throttle/rate-limit timer
    _rateLimitTimer?.cancel();
    _rateLimitTimer = null;
  }

  /// Resumes processing of queued events.
  ///
  /// If there are events in the queue when resumed, they will be processed
  /// respecting the current [mode] settings (throttle intervals, rate limits).
  void resumeEvents() {
    if (_closed || !_isPaused) return;
    _isPaused = false;
    _scanCursor = 0;

    // Process immediately - processQueue internally respects mode constraints
    // and schedules appropriately if events can't start yet
    processQueue();
  }

  /// Clears all pending events from the queue and resumes dispatch when
  /// [pauseEvents] paused it.
  ///
  /// The optional [reason] is forwarded to canceled events. Any pending
  /// throttle or rate-limit timers are canceled.
  void clearEvents([Object? reason]) {
    // Cancel any pending throttle/rate-limit timer
    _rateLimitTimer?.cancel();
    _rateLimitTimer = null;

    final cancelTurn = _cancelQueueTurn;
    _cancelQueueTurn = null;
    cancelTurn?.call();
    _isPaused = false;
    _scanCursor = 0;
    final pending = queue.toList();
    _queue.clear();
    _waiting.clear();
    _waitingInLane.clear();
    _insertionOrder?.clear();
    _queuedByKey.clear();
    _queuedWith.clear();
    final errors = EventCallbackErrors();
    for (final completer in pending) {
      errors
        ..invoke(() => completer.setQueued(value: false))
        ..invoke(
          () => completer.cancelQueued(reason ?? 'Event manager cleared'),
        );
    }
    errors
      ..invoke(_scheduleNextBasedOnMode)
      ..rethrowIfPresent();
  }

  // Inserts this admission into the queue based on priority in O(log k) time
  // (where k is the number of distinct active priorities; O(1) when uniform).
  // Higher priority events are placed earlier; equal priorities keep FIFO.
  void _insertByPriority(E work) {
    final versionBefore = _queue.version;
    final priority = work.priority;
    if (_closed) throw StateError('Event queue pump is closed');
    if (_queue.version != versionBefore) {
      throw StateError('Queue changed during priority lookup');
    }

    // Fast path: empty queue
    if (_queue.isEmpty) {
      _queue.addWithPriority(work, priority);
      return;
    }

    // Preserve reentrancy guard on boundary priority lookups.
    final last = _queue.last;
    final lastPriority = last.priority;
    if (_closed) throw StateError('Event queue pump is closed');
    if (_queue.version != versionBefore ||
        _queue.isEmpty ||
        !identical(_queue.last, last)) {
      throw StateError('Queue changed during priority lookup');
    }
    if (lastPriority >= priority) {
      _queue.addWithPriority(work, priority);
      return;
    }

    final first = _queue.first;
    final firstPriority = first.priority;
    if (_closed) throw StateError('Event queue pump is closed');
    if (_queue.version != versionBefore ||
        _queue.isEmpty ||
        !identical(_queue.first, first)) {
      throw StateError('Queue changed during priority lookup');
    }
    if (firstPriority < priority) {
      _queue.addWithPriority(work, priority);
      return;
    }

    _queue.addWithPriority(work, priority);
  }

  bool _containsIdentical(E work) => _queue.containsIdentical(work);

  bool _removeIdentical(E work) {
    if (_queue.removeIdentical(work)) return true;
    final place = _stopWaiting(work);
    if (place?.lane != null) _scheduleNextBasedOnMode();
    return place != null;
  }

  void _restoreMembership(E work, bool value, (Object, StackTrace)? failure) {
    try {
      work.setQueued(value: value);
    } on Object catch (error, stack) {
      if (failure case final original?) {
        throw EventQueueMembershipException(
          operationError: original.$1,
          operationStack: original.$2,
          restorationError: error,
          restorationStack: stack,
        );
      }
      rethrow;
    }
  }
}

/// Priority-bucketed [Queue] delivering higher priorities first and FIFO within
/// equal priorities in O(log k) time (where k is the number of distinct active
/// priority levels, O(1) when uniform).
/// The queued work of one key, in the order of the queue.
///
/// The key belongs to the application and can change while the work waits, so
/// it is asked for its hash only once.
@immutable
final class _QueuedOfKey<E extends EventQueueWork> {
  _QueuedOfKey(this.key) : hashCode = key.hashCode;

  final Object? key;
  late final work = _PriorityQueue<E>();

  @override
  final int hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is _QueuedOfKey<E> && other.key == key;
}

final class _PriorityQueue<E extends EventQueueWork> extends IterableBase<E>
    implements Queue<E> {
  final SplayTreeMap<int, ListQueue<E>> _buckets =
      SplayTreeMap<int, ListQueue<E>>((a, b) => b.compareTo(a));
  final HashMap<E, int> _itemBucket = HashMap<E, int>.identity();
  int _length = 0;
  int _version = 0;

  int get version => _version;

  @override
  int get length => _length;

  @override
  bool get isEmpty => _length == 0;

  @override
  bool get isNotEmpty => _length != 0;

  @override
  E get first {
    if (_length == 0) throw StateError('No element');
    return _buckets[_buckets.firstKey()!]!.first;
  }

  @override
  E get last {
    if (_length == 0) throw StateError('No element');
    return _buckets[_buckets.lastKey()!]!.last;
  }

  @override
  E elementAt(int index) {
    RangeError.checkValidIndex(index, this);
    var offset = index;
    for (final bucket in _buckets.values) {
      final len = bucket.length;
      if (offset < len) return bucket.elementAt(offset);
      offset -= len;
    }
    throw RangeError.index(index, this);
  }

  /// The priority that [work] was added with, if it is in this queue.
  int? priorityOf(E work) => _itemBucket[work];

  /// Adds [value] behind all with [priority] that come before it.
  void insertInOrder(
    E value,
    int priority,
    bool Function(E other) isBefore,
  ) {
    final bucket = _buckets.putIfAbsent(priority, ListQueue<E>.new);
    final before = <E>[];
    while (bucket.isNotEmpty && isBefore(bucket.first)) {
      before.add(bucket.removeFirst());
    }
    bucket.addFirst(value);
    before.reversed.forEach(bucket.addFirst);
    _itemBucket[value] = priority;
    _length++;
    _version++;
  }

  void addWithPriority(E value, int priority) {
    _buckets.putIfAbsent(priority, ListQueue<E>.new).addLast(value);
    _itemBucket[value] = priority;
    _length++;
    _version++;
  }

  @override
  void add(E value) => addWithPriority(value, value.priority);

  @override
  void addLast(E value) => add(value);

  @override
  void addFirst(E value) {
    final key = _buckets.isEmpty ? value.priority : _buckets.firstKey()!;
    _buckets.putIfAbsent(key, ListQueue<E>.new).addFirst(value);
    _itemBucket[value] = key;
    _length++;
    _version++;
  }

  @override
  void addAll(Iterable<E> iterable) => iterable.forEach(add);

  @override
  E removeFirst() {
    if (_length == 0) throw StateError('No element');
    final key = _buckets.firstKey()!;
    final bucket = _buckets[key]!;
    final item = bucket.removeFirst();
    if (bucket.isEmpty) _buckets.remove(key);
    _itemBucket.remove(item);
    _length--;
    _version++;
    return item;
  }

  @override
  E removeLast() {
    if (_length == 0) throw StateError('No element');
    final key = _buckets.lastKey()!;
    final bucket = _buckets[key]!;
    final item = bucket.removeLast();
    if (bucket.isEmpty) _buckets.remove(key);
    _itemBucket.remove(item);
    _length--;
    _version++;
    return item;
  }

  bool containsIdentical(E work) => _itemBucket.containsKey(work);

  bool removeIdentical(E work) {
    final key = _itemBucket.remove(work);
    if (key == null) return false;
    final bucket = _buckets[key];
    if (bucket == null) return false;
    var removed = false;
    if (bucket.isNotEmpty && identical(bucket.first, work)) {
      bucket.removeFirst();
      removed = true;
    } else if (bucket.isNotEmpty && identical(bucket.last, work)) {
      bucket.removeLast();
      removed = true;
    } else {
      final len = bucket.length;
      for (var i = 0; i < len; i++) {
        final item = bucket.removeFirst();
        if (!removed && identical(item, work)) {
          removed = true;
        } else {
          bucket.addLast(item);
        }
      }
    }
    if (bucket.isEmpty) _buckets.remove(key);
    if (removed) {
      _length--;
      _version++;
    }
    return removed;
  }

  @override
  bool remove(Object? value) {
    if (value is E && removeIdentical(value)) return true;
    for (final entry in _buckets.entries.toList()) {
      if (entry.value.remove(value)) {
        if (entry.value.isEmpty) _buckets.remove(entry.key);
        if (value is E) _itemBucket.remove(value);
        _length--;
        _version++;
        return true;
      }
    }
    return false;
  }

  @override
  void removeWhere(bool Function(E element) test) {
    final emptyKeys = <int>[];
    for (final MapEntry(:key, :value) in _buckets.entries) {
      final before = value.length;
      value.removeWhere((element) {
        final shouldRemove = test(element);
        if (shouldRemove) _itemBucket.remove(element);
        return shouldRemove;
      });
      final delta = before - value.length;
      if (delta > 0) {
        _length -= delta;
        _version++;
      }
      if (value.isEmpty) emptyKeys.add(key);
    }
    emptyKeys.forEach(_buckets.remove);
  }

  @override
  void retainWhere(bool Function(E element) test) =>
      removeWhere((element) => !test(element));

  @override
  void clear() {
    if (_length == 0) return;
    _buckets.clear();
    _itemBucket.clear();
    _length = 0;
    _version++;
  }

  @override
  Queue<R> cast<R>() => Queue.castFrom<E, R>(this);

  @override
  Iterator<E> get iterator => _PriorityQueueIterator<E>(this);
}

final class _PriorityQueueIterator<E extends EventQueueWork>
    implements Iterator<E> {
  _PriorityQueueIterator(this._queue)
    : _expectedVersion = _queue._version,
      _bucketIterator = _queue._buckets.values.iterator;

  final _PriorityQueue<E> _queue;
  final int _expectedVersion;
  final Iterator<ListQueue<E>> _bucketIterator;
  Iterator<E>? _itemIterator;
  E? _current;

  @override
  E get current => _current!;

  @override
  bool moveNext() {
    if (_queue._version != _expectedVersion) {
      throw ConcurrentModificationError(_queue);
    }
    while (true) {
      final items = _itemIterator;
      if (items != null && items.moveNext()) {
        _current = items.current;
        return true;
      }
      if (!_bucketIterator.moveNext()) {
        _current = null;
        return false;
      }
      _itemIterator = _bucketIterator.current.iterator;
    }
  }
}

Duration Function() _monotonicTime() {
  final stopwatch = Stopwatch()..start();
  return () => stopwatch.elapsed;
}
