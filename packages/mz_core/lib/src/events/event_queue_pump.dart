// Nominal single-member protocol interfaces keep optional pump capabilities
// explicit without detaching their documentation comments.
// ignore_for_file: one_member_abstracts

import 'dart:async';
import 'dart:collection';

import 'package:meta/meta.dart';

import 'package:mz_core/src/events/event_ownership.dart'
    show EventCallbackErrors;
import 'package:mz_core/src/events/execution_mode.dart';
import 'package:mz_core/src/scheduling/event_turn.dart';

/// Adapter protocol for an attached event admission.
abstract interface class EventQueueWork {
  /// Whether admission is paused.
  bool get isPaused;

  /// Larger priorities start earlier; equal priorities keep insertion order.
  ///
  /// It is read once, when the work is accepted.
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

  // Where all queued work is, in the order it was added.
  final _places = LinkedHashMap<E, _Place<E>>.identity();

  // The queued work to look at. What cannot start before other work of its lane
  // is in the lane instead, so that work with much to wait for costs no more
  // than other work.
  late final _queue = _PriorityQueue<E>(_places);
  final bool _hasCustomStopwatch;
  final bool _isRateLimited;
  final bool _isKeyed;
  final bool _allowKeylessSyncBypass;
  bool _removesByAge = false;

  // The lane of each key that has work, queued or running.
  final _lanes = HashMap<_Key, _Lane<E>>();

  // The lane of the work without a key in a [Keyed] queue, and of all work in a
  // [Sequential] one.
  late final _keyless = _Lane<E>(const _Key.none(), _places);

  // The order of the last work added, and of the last one added first.
  int _lastOrder = 0;
  int _firstOrder = 0;
  int _changes = 0;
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

  /// Has [removeOldest] evict the oldest admitted item regardless of priority
  /// order.
  void enableInsertionOrderTracking() => _removesByAge = true;

  /// Removes and returns the oldest queued item by insertion order, or the
  /// front item when insertion-order tracking is disabled.
  E removeOldest() {
    final oldest = _removesByAge ? _places.keys.first : queue.first;
    remove(oldest);
    return oldest;
  }

  /// Removes a specific admission by identity.
  bool remove(E work) {
    final place = _places[work];
    if (place == null) return false;
    final _Place(:lane, :ofKey, :queue) = place;
    queue?.remove(work);
    lane?.waiting.remove(work);
    if (ofKey != null) {
      ofKey.work.remove(work);
      _dropIfUnused(ofKey);
    }
    _places.remove(work);
    _changes++;
    if (lane == null || identical(queue, lane.held)) return true;
    _lookAtNext(lane);
    if (queue == null) _scheduleNextBasedOnMode();
    return true;
  }

  void _dropIfUnused(_Lane<E> lane) {
    if (!lane.isBusy && lane.work.isEmpty) _lanes.remove(lane.key);
  }

  /// Returns the currently executing work for [key] in [Keyed] mode, if any.
  E? activeForKey(Object key) => _lanes[_Key(key)]?.active;

  /// Returns whether [key] currently has active or queued work.
  bool hasKey(Object key) => _lanes.containsKey(_Key(key));

  /// Returns the first queued admission whose
  /// [EventQueueKeyedWork.concurrencyKey] equals [key], optionally skipping
  /// [exclude] or any item rejected by [where].
  E? firstQueuedForKey(
    Object key, {
    E? exclude,
    bool Function(E work)? where,
  }) => _lanes[_Key(key)]?.work
      .where(
        (queued) =>
            !identical(queued, exclude) && (where == null || where(queued)),
      )
      .firstOrNull;

  /// Moves active and queued work matching [where] out of their current keyed
  /// lanes into private lanes keyed by [detachedKeyOf], preserving relative
  /// ordering across split boundaries via [onCrossLaneWait] and returning
  /// every public lane key whose lane was modified.
  ///
  /// Running work whose lane moves keeps running undisturbed and releases its
  /// moved lane upon completion. Never starts queued work synchronously.
  Set<Object> detachMatching({
    required bool Function(E work) where,
    required bool Function(Object key) isPublicKey,
    required Object Function(Object key) detachedKeyOf,
    required void Function(E work, Object newKey) onMoved,
    required void Function(E waiter, E after) onCrossLaneWait,
    required void Function(Object key, List<E> nonMatching) onNonMatchingKey,
  }) {
    final touched = <Object>{};
    var queuedAny = false;
    for (final oldLane in _lanes.values.toList(growable: false)) {
      final publicKey = oldLane.key.key;
      if (publicKey == null || !isPublicKey(publicKey)) continue;
      final active = oldLane.isBusy ? oldLane.active : null;
      final queued = oldLane.work.toList(growable: false);
      final all = <E>[?active, ...queued];
      if (all.isEmpty) continue;

      final moved = <E>[];
      final stayed = <E>[];
      for (final w in all) {
        if (where(w)) {
          moved.add(w);
        } else {
          stayed.add(w);
        }
      }
      if (stayed.isNotEmpty) {
        onNonMatchingKey(publicKey, stayed);
      }
      if (moved.isEmpty) continue;
      touched.add(publicKey);

      final detachedKey = detachedKeyOf(publicKey);
      final newLaneKey = _Key(detachedKey);

      // Fast path: every admission on this lane belongs to the detached set.
      // Rename the lane in place so running work and held/waiting queues stay
      // completely untouched.
      if (stayed.isEmpty && !_lanes.containsKey(newLaneKey)) {
        _lanes.remove(oldLane.key);
        oldLane.key = newLaneKey;
        _lanes[newLaneKey] = oldLane;
        for (final w in moved) {
          onMoved(w, detachedKey);
        }
        continue;
      }

      // Mixed lane: record cross-lane waits strictly in acceptance order
      // (active first, then ascending queue order), never priority order.
      // Because every cross-lane wait points strictly backward in acceptance
      // order, cross-lane waits form a DAG and cannot deadlock with ledger or
      // undo waits.
      final movedSet = Set<E>.identity()..addAll(moved);
      final byAcceptance = <E>[
        ?active,
        ...queued
          ..sort((a, b) => _places[a]!.order.compareTo(_places[b]!.order)),
      ];
      for (var i = 0; i < byAcceptance.length; i++) {
        final w = byAcceptance[i];
        final wMoved = movedSet.contains(w);
        for (var j = 0; j < i; j++) {
          if (movedSet.contains(byAcceptance[j]) != wMoved) {
            onCrossLaneWait(w, byAcceptance[j]);
          }
        }
      }

      final activeMoved = active != null && movedSet.contains(active);
      final _Lane<E> stayLane;
      final _Lane<E> movedLane;
      final List<E> toTransfer;
      final _Lane<E> targetLane;

      if (activeMoved) {
        // Keep [oldLane] bound to the running [active] admission and rename it
        // to [newLaneKey]; move the queued non-matching work onto a fresh
        // [stayLane] at [oldLane.key].
        final stayKey = oldLane.key;
        _lanes.remove(stayKey);
        oldLane.key = newLaneKey;
        _lanes[newLaneKey] = oldLane;
        movedLane = oldLane;
        stayLane = _Lane<E>(stayKey, _places);
        _lanes[stayKey] = stayLane;
        toTransfer = stayed;
        targetLane = stayLane;
      } else {
        stayLane = oldLane;
        movedLane = _laneFor(newLaneKey);
        toTransfer = [
          for (final w in moved)
            if (!identical(w, active)) w,
        ];
        targetLane = movedLane;
      }

      for (final w in moved) {
        onMoved(w, detachedKey);
      }

      final wasWaitingByWork = <E, bool>{};
      for (final w in toTransfer) {
        oldLane.work.remove(w);
        wasWaitingByWork[w] = oldLane.waiting.remove(w);
        final place = _places[w]!;
        if (_isKeyed) {
          place.queue?.remove(w);
          place
            ..queue = null
            ..lane = targetLane;
        }
        place.ofKey = targetLane;
        targetLane.work.add(w);
      }

      if (_isKeyed) {
        for (final w in toTransfer) {
          if (wasWaitingByWork[w]!) {
            targetLane.waiting.add(w);
          } else {
            _move(w, targetLane.held);
          }
        }
        if (_promoteLaneFront(targetLane)) queuedAny = true;
        if (_promoteLaneFront(oldLane)) queuedAny = true;
      }

      _dropIfUnused(stayLane);
      _dropIfUnused(movedLane);
    }
    if (queuedAny && _queue.isNotEmpty && !_isPaused && !_closed) {
      _scheduleNextBasedOnMode();
    }
    return touched;
  }

  /// Ensures an idle keyed [lane] has its highest-priority unblocked item ready
  /// in [_queue] (setting aside any item whose turn has not yet arrived, and
  /// skipping paused items without blocking what follows).
  bool _promoteLaneFront(_Lane<E> lane) {
    if (lane.isBusy) return false;
    var promotedAny = false;
    while (!lane.isBusy) {
      E? candidate;
      for (final w in lane.work) {
        if (identical(_places[w]!.queue, _queue) && !w.isPaused) {
          candidate = w;
          break;
        }
      }
      if (candidate == null) {
        if (lane.held.isEmpty) break;
        var next = lane.held.first;
        while (_isBlocked(next, lane)) {
          final lower = lane.held.firstBelow(
            _places[next]!.priority,
            orAt: false,
          );
          if (lower == null) return promotedAny;
          next = lower;
        }
        _move(next, _queue);
        candidate = next;
      }
      if (_isBlocked(candidate, lane)) {
        final priority = _places[candidate]!.priority;
        _move(candidate, lane.held);
        _lookAtNext(lane, below: priority);
        continue;
      }
      if (_setAside(candidate, lane)) continue;
      if (candidate.isPaused) {
        _lookAtNext(lane, from: _places[candidate]!.priority);
        continue;
      }
      promotedAny = true;
      break;
    }
    return promotedAny;
  }

  /// Removes and returns all queued admissions whose
  /// [EventQueueKeyedWork.concurrencyKey] equals [key], updating their queued
  /// membership flag to `false`.
  List<E> removeQueuedForKey(Object key) {
    final removed = [...?_lanes[_Key(key)]?.work];
    for (final work in removed) {
      remove(work);
      work.setQueued(value: false);
    }
    return removed;
  }

  /// Whether [work] cannot start before other work of its [lane], which runs
  /// or waits for its turn.
  bool _isBlocked(E work, _Lane<E> lane) {
    if (lane.isBusy) return true;
    final _Place(:priority, :order) = _places[work]!;
    return lane.waiting.any((other) {
      final first = _places[other]!;
      return first.order < order && first.priority >= priority;
    });
  }

  /// Takes [work] out of the way when it is not its turn yet. Returns whether
  /// it did.
  bool _setAside(E work, _Lane<E>? lane) {
    if (work is! EventQueueOrderedWork) return false;
    final turn = (work as EventQueueOrderedWork).turn;
    if (turn == null) return false;
    if (!_places.containsKey(work)) return true;
    _move(work, null);
    if (lane != null) {
      lane.waiting.add(work);
      _lookAtNext(lane, from: _places[work]!.priority);
    }
    unawaited(turn.then((_) => _resume(work)));
    return true;
  }

  /// Moves [work] that was set aside for its [EventQueueOrderedWork.turn] back
  /// into the ready queue immediately in O(1) time.
  void resumeWaiting(E work) => _resume(work);

  /// Looks at [work] again, unless it was removed.
  void _resume(E work) {
    final place = _places[work];
    if (place == null || place.queue != null || _closed) return;
    place.lane?.waiting.remove(work);
    _move(work, _queue);
    _scheduleNextBasedOnMode();
  }

  void _move(E work, _PriorityQueue<E>? queue) {
    final place = _places[work]!;
    place.queue?.remove(work);
    place.queue = queue?..add(work);
  }

  /// Has the first work that [lane] holds looked at, as nothing before it is in
  /// its way any more. After work that cannot start, only what has a priority
  /// [from] or [below] its own is left to look at.
  void _lookAtNext(_Lane<E> lane, {int? from, int? below}) {
    if (lane.isBusy) return;
    final next = lane.held.firstBelow(from ?? below, orAt: from != null);
    if (next != null) _move(next, _queue);
  }

  int _compare(E a, E b) {
    final one = _places[a]!;
    final other = _places[b]!;
    return one.priority == other.priority
        ? one.order - other.order
        : other.priority.compareTo(one.priority);
  }

  /// The queued work, in the order it starts.
  Iterable<E> get queue => _queue.length == _places.length
      ? _queue
      : ([..._places.keys]..sort(_compare));

  /// How much work is queued.
  int get queueLength => _places.length;

  /// Whether nothing is queued.
  bool get hasNoWork => _places.isEmpty;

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
    try {
      final key = work is EventQueueKeyedWork
          ? (work as EventQueueKeyedWork).concurrencyKey
          : null;
      _insert(
        work,
        key,
        priority: first && !hasNoWork
            ? _places[queue.first]!.priority
            : _readPriority(work),
        order: first ? --_firstOrder : ++_lastOrder,
      );
      work.setQueued(value: true);
    } on Object catch (error, stack) {
      if (remove(work)) _restoreMembership(work, false, (error, stack));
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
          ? !_keyless.isBusy && (_canStartMore || _allowKeylessSyncBypass)
          : _canStartMore);

  bool get _canBypassKeylessNow =>
      _allowKeylessSyncBypass && !_keyless.isBusy && _keyless.work.isNotEmpty;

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
          ? !_keyless.isBusy && _keyless.work.isEmpty
          : !_isProcessing && _activeCount == 0 && hasNoWork);

  /// Enters the inline synchronous execution slot.
  void enterFastSync() {
    _isProcessing = true;
    _dispatching = true;
    _activeCount++;
    if (_isKeyed) _keyless.isBusy = true;
  }

  /// Exits the inline synchronous execution slot, draining any work enqueued
  /// re-entrantly during the action or its completion callback.
  void exitFastSync({required bool failed}) {
    if (_isKeyed) _leave(_keyless);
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
    // What was looked at in this turn and cannot start comes before it.
    var cursor = 0;
    var isDone = false;

    while (!_closed &&
        _queue.isNotEmpty &&
        !_isPaused &&
        started < maxBatchSize &&
        (started == alreadyStarted ||
            budget == null ||
            stopwatch == null ||
            stopwatch.elapsedMicroseconds < budget)) {
      // Without capacity only the work without a key needs a look.
      final hasCapacity = _canStartMore;
      if (!hasCapacity && !_canBypassKeylessNow) break;
      if (stopwatch == null && budget != null && started > alreadyStarted) {
        stopwatch = (_batchStopwatch ??= Stopwatch())
          ..reset()
          ..start();
        _batchClockRunning = true;
      }
      // The supplied elapsed clock may pause or close the owner.
      if (_closed || _isPaused) break;
      final looked = hasCapacity ? _queue : _keyless.work;
      if (cursor >= looked.length) {
        isDone = true;
        break;
      }
      final completer = looked.elementAt(cursor);
      final _Place(:lane, :priority, :queue) = _places[completer]!;

      // Skip paused events in place so priority and FIFO order are preserved.
      final bool paused;
      try {
        if (lane != null && (queue == null || _isBlocked(completer, lane))) {
          if (hasCapacity) {
            _move(completer, lane.held);
            _lookAtNext(lane, below: priority);
          } else {
            cursor++;
          }
          continue;
        }
        if (_setAside(completer, lane)) continue;
        paused = completer.isPaused;
      } on Object catch (error, stackTrace) {
        if (completer case final EventQueueFailureHandler handler) {
          _failQueuedWork(completer, handler, error, stackTrace);
          if (_closed || _isPaused) break;
          cursor = 0;
          continue;
        }
        rethrow;
      }
      if (_closed || _isPaused) break;
      if (!looked.has(completer, at: cursor)) {
        cursor = 0;
        continue;
      }
      if (paused) {
        if (lane != null) _lookAtNext(lane, from: priority);
        cursor++;
        continue;
      }

      // Not paused - transition membership before removing and starting.
      try {
        completer.setQueued(value: false);
      } on Object catch (error, stack) {
        if (_places.containsKey(completer)) {
          _restoreMembership(completer, true, (error, stack));
        }
        rethrow;
      }
      if (_closed || _isPaused || !looked.has(completer, at: cursor)) {
        if (_places.containsKey(completer)) {
          _restoreMembership(completer, true, null);
        }
        if (_closed || _isPaused) break;
        cursor = 0;
        continue;
      }
      final running = _isKeyed ? lane : null;
      if (running != null) {
        running
          ..isBusy = true
          ..active = completer;
      }
      remove(completer);
      cursor = 0;
      started++;
      _activeCount++;
      _recordExecution();

      try {
        if (completer case final EventQueueSelfSettling selfSettling) {
          final onSlotComplete = running == null
              ? _onEventCompleteRef
              : identical(running, _keyless)
              ? _onKeylessEventCompleteRef
              : () => _completeWorkSlot(running);
          if (!selfSettling.executeSelfSettling(onSlotComplete)) {
            _releaseWorkSlot(running);
          }
        } else {
          final result = completer.execute();
          if (result is Future<Object?>) {
            var released = false;
            void releaseSlot() {
              if (released) return;
              released = true;
              _completeWorkSlot(running);
            }

            if (completer case final EventQueueSlotAware aware) {
              aware.attachSlotRelease(releaseSlot);
            }
            unawaited(_settle(result, completer, releaseSlot));
          } else {
            _releaseWorkSlot(running);
          }
        }
      } on Object {
        _releaseWorkSlot(running);
        _stopBatchClock();
        _scheduleNextBasedOnMode();
        rethrow;
      }
    }

    _stopBatchClock();

    // Schedule next batch based on mode
    if (started > 0 || (_queue.isNotEmpty && !isDone)) {
      _scheduleNextBasedOnMode();
    } else if (_activeCount == 0) {
      // No active events and nothing started - stop processing
      _isProcessing = false;
    }
    // else: active events running, they'll trigger next batch on complete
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

  void _leave(_Lane<E> lane) {
    lane
      ..isBusy = false
      ..active = null;
    _dropIfUnused(lane);
    _lookAtNext(lane);
  }

  void _releaseWorkSlot(_Lane<E>? lane) {
    if (lane != null) _leave(lane);
    _releaseActive();
  }

  void _completeWorkSlot(_Lane<E>? lane) {
    if (lane != null) _leave(lane);
    _onEventComplete();
  }

  void _onKeylessEventComplete() => _completeWorkSlot(_keyless);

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
    final pending = queue.toList();
    _queue.clear();
    _places.clear();
    _changes++;
    for (final lane in [_keyless, ..._lanes.values]) {
      lane.clear();
    }
    _lanes.removeWhere((_, lane) => !lane.isBusy);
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

  // The application tells the priority, and may do more than that.
  int _readPriority(E work) {
    final changes = _changes;
    final priority = work.priority;
    if (_closed) throw StateError('Event queue pump is closed');
    if (_changes != changes) {
      throw StateError('Queue changed during priority lookup');
    }
    return priority;
  }

  void _insert(
    E work,
    Object? key, {
    required int priority,
    required int order,
  }) {
    final ofKey = switch (key) {
      null => _isKeyed ? _keyless : null,
      _ => _laneFor(_Key(key)),
    };
    final lane = switch (mode) {
      Sequential() => _keyless,
      Keyed() => ofKey,
      Concurrent() || RateLimited() => null,
    };
    _places[work] = _Place(priority, order, ofKey: ofKey, lane: lane);
    _changes++;
    // Behind other work of its key it needs no look.
    final first = ofKey?.work.firstOrNull;
    final isHeld =
        _isKeyed &&
        (lane!.isBusy || first != null && _compare(first, work) < 0);
    _move(work, isHeld ? lane.held : _queue);
    ofKey?.work.add(work);
  }

  _Lane<E> _laneFor(_Key key) => _lanes[key] ??= _Lane<E>(key, _places);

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

/// Where queued work is.
final class _Place<E extends EventQueueWork> {
  _Place(this.priority, this.order, {required this.ofKey, required this.lane});

  /// Work with a larger one comes first.
  final int priority;

  /// Of the work with one priority, that with the lowest one comes first.
  final int order;

  /// The lane of its key, whether or not that work goes one after the other.
  _Lane<E>? ofKey;

  /// The lane where it goes after other work, if any.
  _Lane<E>? lane;

  /// The queue it is in, or null while it waits for its turn.
  _PriorityQueue<E>? queue;
}

/// The key of a lane.
///
/// It belongs to the application and can change while the work waits, so it is
/// asked for its hash only once.
@immutable
final class _Key {
  _Key(Object this.key) : hashCode = key.hashCode;

  const _Key.none() : key = null, hashCode = 0;

  final Object? key;

  @override
  final int hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is _Key && other.key == key;
}

/// The work of one key.
final class _Lane<E extends EventQueueWork> {
  _Lane(this.key, Map<E, _Place<E>> places)
    : work = _PriorityQueue<E>(places),
      held = _PriorityQueue<E>(places);

  _Key key;

  /// All that is queued.
  final _PriorityQueue<E> work;

  /// What needs no look before other work of the lane has started or left.
  final _PriorityQueue<E> held;

  /// The work whose turn has not come.
  late final waiting = LinkedHashSet<E>.identity();

  /// Whether some of it runs, so that the rest cannot.
  bool isBusy = false;

  /// What runs, if it came from the queue.
  E? active;

  /// Forgets what is queued.
  void clear() {
    work.clear();
    held.clear();
    waiting.clear();
  }
}

/// Work with its places, higher priorities first and then by order, in
/// O(log k) time (where k is the number of distinct priorities) at both ends.
final class _PriorityQueue<E extends EventQueueWork> extends IterableBase<E> {
  _PriorityQueue(this._places);

  final Map<E, _Place<E>> _places;

  late final _buckets = SplayTreeMap<int, ListQueue<E>>(
    (a, b) => b.compareTo(a),
  );

  @override
  int get length => _length;
  int _length = 0;

  @override
  bool get isEmpty => _length == 0;

  @override
  E get first {
    if (_length == 0) throw StateError('No element');
    return _buckets[_buckets.firstKey()!]!.first;
  }

  /// Whether [work] is [at] this index.
  bool has(E work, {required int at}) =>
      at < _length && identical(elementAt(at), work);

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

  /// The first work, or the first with a priority below [priority], or [orAt]
  /// it.
  E? firstBelow(int? priority, {required bool orAt}) {
    if (_length == 0) return null;
    final key = priority == null
        ? _buckets.firstKey()
        : orAt && _buckets.containsKey(priority)
        ? priority
        : _buckets.firstKeyAfter(priority);
    return _buckets[key]?.first;
  }

  void add(E work) {
    final _Place(:priority, :order) = _places[work]!;
    final bucket = _buckets.putIfAbsent(priority, ListQueue<E>.new);
    bool isBefore(E other) => _places[other]!.order < order;
    if (bucket.isEmpty || isBefore(bucket.last)) {
      bucket.addLast(work);
    } else {
      final before = <E>[];
      while (isBefore(bucket.first)) {
        before.add(bucket.removeFirst());
      }
      bucket.addFirst(work);
      before.reversed.forEach(bucket.addFirst);
    }
    _length++;
  }

  /// Removes [work], which is in this queue.
  void remove(E work) {
    final priority = _places[work]!.priority;
    final bucket = _buckets[priority]!;
    if (identical(bucket.first, work)) {
      bucket.removeFirst();
    } else if (identical(bucket.last, work)) {
      bucket.removeLast();
    } else {
      bucket.removeWhere((other) => identical(other, work));
    }
    if (bucket.isEmpty) _buckets.remove(priority);
    _length--;
  }

  void clear() {
    if (_length == 0) return;
    _buckets.clear();
    _length = 0;
  }

  @override
  Iterator<E> get iterator =>
      _buckets.values.expand((bucket) => bucket).iterator;
}

Duration Function() _monotonicTime() {
  final stopwatch = Stopwatch()..start();
  return () => stopwatch.elapsed;
}
