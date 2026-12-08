---
name: mz-core-events
description: >-
  Use when building, scheduling, or debugging pure-Dart event queues, priority
  dispatch, execution modes, keyed per-entity concurrency, optimistic mutations
  with rollback, lazy per-key operation tracking, retries, timeouts, token
  cancellation, batch execution, event lifecycle logging, or undo/redo history
  with package:mz_core/mz_core.dart:
  EventManager, BaseEvent, OptimisticEvent, UndoableEvent, BatchEvent,
  EventBatchExecution, EventToken, RetryPolicy, RetryBackoff, ExecutionMode
  (Sequential, Concurrent, Keyed, RateLimited), KeyConflictPolicy,
  OperationTracker, OperationStatus, OperationSnapshot, OverflowPolicy,
  QueueOverflowError, EventState (EventQueue, EventPause, EventStart,
  EventProgress, EventRetry, EventComplete, EventError, EventCancel),
  EventController, BaseError, BatchError, UndoRedoManager, UndoHistoryStore,
  HistoryEntry, PropertyStore, and EventLogger.
---

# `mz_core` — Event Engine, Keyed Concurrency, Optimistic Events & Undo/Redo

Import `package:mz_core/mz_core.dart` for `EventManager`, `BaseEvent`,
`OptimisticEvent`, `UndoableEvent`, `BatchEvent`, `EventBatchExecution`,
`EventToken`, `RetryPolicy`, `ExecutionMode` (`Sequential`, `Concurrent`,
`Keyed`, `RateLimited`), `KeyConflictPolicy`, `OperationTracker`,
`OperationStatus`, `OperationSnapshot`, `OverflowPolicy`, `UndoRedoManager`,
`UndoHistoryStore`, and `EventLogger`.

For controllers, disposal scopes, debouncing/throttling, memoization, and
general logging, see the companion skill `mz-core`.

## Quick Decision Guide

| Goal | Use | Deep Guide |
|---|---|---|
| Ordered sync/async command queue | `EventManager<T>(mode: const Sequential())` + `BaseEvent<T>` | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| Parallel I/O with concurrency cap | `EventManager<T>(mode: const Concurrent(maxConcurrency: 4))` | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| Parallel distinct keys + per-key conflict policy | `EventManager<T>(mode: const ExecutionMode.keyed(maxConcurrency: 8, defaultConflict: KeyConflictPolicy.supersede))` + `BaseEvent.concurrencyKey` | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| Optimistic 0ms local write + async commit + rollback | Subclass `OptimisticEvent<T>` (`applyOptimistic`, `commit`, `onConfirmed`, `rollback`) | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| Reactive per-key busy/retry/error status | Lazy `manager.operations` (`OperationTracker`: `statusOf`, `addKeyListener`, `retryKey`, `retryAllFailed`, `cancelKey`, `dismissKey`) | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| API throttling / rate windows | `EventManager<T>(mode: const RateLimited(limit: 60, window: Duration(minutes: 1)))` | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| Bounded queue backpressure | `maxQueueSize: N` + `OverflowPolicy.dropNewest` / `.dropOldest` / `.error` | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| Group pause, resume, or cancel | `EventToken()` shared across related events (`token.pause()`, `.resume()`, `.cancel()`) | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| Automatic retries with backoff | Override `BaseEvent.retryPolicy` with `RetryPolicy` + `RetryBackoff.constant`/`.linear`/`.exponential` | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| Per-attempt timeout & progress | Override `BaseEvent.timeout`, call `reportProgress(0.0..1.0, message:)` | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| Multi-event sequential or concurrent batch | `BatchEvent<T, E>(events, eagerError:, concurrent:)` or low-level `EventBatchExecution` | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| Reversible commands with merging | `UndoableEvent<T>` + `UndoRedoManager<T>` attached to `EventManager` | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| Standalone bounded async undo/redo | `UndoHistoryStore<E>` (standalone, without `EventManager`) | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |
| Opt-in lifecycle audit logging | `EventLogger<T>(maxHistorySize: 256)` passed to `EventManager(logger:)` | [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) |

## 10 Golden Rules & Production Pitfalls ("Never Do This")

1. **Prefer `manager.enqueue(event)` and always check for `null` on cancellation/drop**:
   Synchronous actions can return synchronously (`FutureOr<Object?>`); queued,
   async, or retried actions return a `Future`. Disabled, cancelled, or
   dropped events resolve to `null` (or throw `QueueOverflowError` under
   `OverflowPolicy.error`).
2. **Logging is opt-in — pass `logger: EventLogger(...)` only when needed**:
   `EventManager()` defaults to `logger: null` for zero allocation and console
   overhead. Callers who attach an `EventLogger` own it and must call
   `logger.dispose()` separately when finished.
3. **Never confuse event `timeout` with an action's own `TimeoutException`**:
   When `BaseEvent.timeout` elapses, the event is cancelled (`EventCancel` with
   reason `'Event timed out'`) and `retryPolicy` is NOT consulted. A
   `TimeoutException` thrown inside `buildAction` (e.g., an HTTP client timeout)
   IS treated as an action error and passed to `retryPolicy`.
4. **Always await `manager.disposeAsync()` when draining streams or active work**:
   `manager.dispose()` cancels queued events, timers, and tokens immediately;
   `disposeAsync()` additionally awaits upstream stream cancellation and active
   physical `Future` settlement. Never await `disposeAsync()` from inside an
   event currently running on that same manager.
5. **Cancelled `EventToken`s stay permanently cancelled**:
   Re-enqueuing an event holding a cancelled token immediately cancels it again,
   even if `retriable: true`. To retry work, construct fresh events with a new
   `EventToken` (or no token).
6. **Store and invoke the unsubscribe function returned by `event.listen(...)`**:
   `BaseEvent.listen(...)` automatically unsubscribes on the first terminal
   state (`EventComplete`, `EventError`, `EventCancel`), and returns an
   idempotent `void Function()` for early manual unsubscription.
7. **Paused high-priority events preserve their priority slot**:
   Pausing an individual event or its `EventToken` skips it in place without
   demoting it behind lower-priority events. Similarly,
   `OverflowPolicy.dropOldest` evicts the oldest admitted event by insertion
   order rather than dropping a newly added high-priority event.
8. **Never run `undoManager.undo(manager)` while events are active**:
   `UndoRedoManager.undo` and `.redo` reject overlapping work with `StateError`
   if `manager.isDisposed`, `manager.activeEventCount > 0`, or
   `manager.physicalActionCount > 0`. Wait for `await manager.enqueue(...)` to
   settle first (the active slot is released before the returned `Future`
   completes).
9. **Inject `turnScheduler`, `elapsedTime`, and `batchStopwatch` in `FakeAsync` tests**:
   Pass `turnScheduler: (cb) => Timer(Duration.zero, cb).cancel` and
   `elapsedTime: () => clock.elapsed` so `RateLimited` windows, batch yields,
   and retries stay 100% deterministic on both Dart VM and Chrome.
10. **Keep `captureState` fast and synchronous on `UndoableEvent`**:
    `captureState(manager)` runs immediately before `buildAction(manager)`.
    Only completed actions are recorded in `UndoRedoManager`; failed or
    cancelled actions never pollute the undo stack.
11. **Override `cloneForRetry()` and call `copyOptimisticStateTo(clone)` when cloning `OptimisticEvent`s**:
    Retrying via `RetryPolicy`, `BaseError.onRetry`, or
    `manager.operations.retryKey(key)` calls `BaseEvent.cloneForRetry()`
    (default `this`). Calling `copyOptimisticStateTo(clone)` preserves
    `isOptimisticApplied` and the original rollback snapshot so
    `applyOptimistic` never runs twice on retry.

## Progressive-Disclosure References

- [`references/events-and-undo-guide.md`](references/events-and-undo-guide.md) —
  Detailed guide to `EventManager` configuration, execution modes (including
  `Keyed` & `KeyConflictPolicy`), `OptimisticEvent`, `OperationTracker`,
  priority & backpressure, `EventToken`, `RetryPolicy`/`RetryBackoff`,
  `BatchEvent`, `UndoableEvent` + `UndoRedoManager` merging,
  `UndoHistoryStore`, and `EventLogger`.

## Runnable Example

```dart
import 'dart:async';

import 'package:mz_core/mz_core.dart';

class CounterState {
  int value = 0;
}

class AddDeltaEvent extends UndoableEvent<CounterState> {
  AddDeltaEvent(this.counter, this.delta, {super.token, this.failOnce = false});

  final CounterState counter;
  final int delta;
  final bool failOnce;
  int _previous = 0;
  int _attempts = 0;

  @override
  RetryPolicy? get retryPolicy => const RetryPolicy(
    maxAttempts: 2,
    backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
  );

  @override
  void captureState(EventManager<CounterState> manager) {
    _previous = counter.value;
  }

  @override
  FutureOr<int> buildAction(EventManager<CounterState> manager) {
    _attempts++;
    if (failOnce && _attempts == 1) {
      throw StateError('Transient failure');
    }
    counter.value += delta;
    return counter.value;
  }

  @override
  void undo(EventManager<CounterState> manager) {
    counter.value = _previous;
  }
}

Future<void> main() async {
  final state = CounterState();
  final undo = UndoRedoManager<CounterState>(maxHistorySize: 20);
  final manager = EventManager<CounterState>(
    undoManager: undo,
    maxQueueSize: 16,
    overflowPolicy: OverflowPolicy.dropOldest,
  );
  final token = EventToken();

  try {
    manager.pauseEvents();
    final cancelled = manager.enqueue(AddDeltaEvent(state, 99, token: token));
    token.cancel(reason: 'Superseded', retriable: false);

    final first = manager.enqueue(AddDeltaEvent(state, 10));
    final retried = manager.enqueue(AddDeltaEvent(state, 5, failOnce: true));
    manager.resumeEvents();

    final results = await Future.wait([
      Future<Object?>.value(cancelled),
      Future<Object?>.value(first),
      Future<Object?>.value(retried),
    ]);

    if (results[0] != null || results[1] != 10 || results[2] != 15 || state.value != 15) {
      throw StateError('Unexpected event results: $results, value=${state.value}');
    }

    await undo.undo(manager);
    if (state.value != 10 || !undo.canRedo) {
      throw StateError('Expected undo to restore value to 10');
    }
    await undo.redo(manager);
    if (state.value != 15) {
      throw StateError('Expected redo to restore value to 15');
    }
  } finally {
    await manager.disposeAsync();
    undo.dispose();
  }
}
```
