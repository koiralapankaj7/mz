# Event Engine, Batch Execution & Undo/Redo Guide

Import `package:mz_core/mz_core.dart`.

## `EventManager<T>` Configuration

```dart
final manager = EventManager<AppState>(
  mode: const Sequential(), // or Concurrent(maxConcurrency: 4) / Keyed(...) / RateLimited(limit: 60, window: Duration(minutes: 1))
  maxBatchSize: 50,
  frameBudget: const Duration(milliseconds: 8),
  maxQueueSize: 500,
  overflowPolicy: OverflowPolicy.dropOldest, // dropNewest | dropOldest | error
  undoManager: UndoRedoManager<AppState>(maxHistorySize: 100),
  logger: null, // opt-in: pass EventLogger<AppState>(...) when audit logs are needed
  debugLabel: 'app-events',
);
```

- **Priority & pausing**: Higher `BaseEvent.priority` starts first; equal priorities keep FIFO order. Paused events (or events whose `EventToken` is paused) are skipped in place without losing their priority slot.
- **Backpressure**: When `maxQueueSize` is reached:
  - `OverflowPolicy.dropNewest` rejects the incoming event (`null`).
  - `OverflowPolicy.dropOldest` cancels and evicts the oldest admitted queued event by insertion order regardless of priority.
  - `OverflowPolicy.error` throws `QueueOverflowError`.
- **Streams**: `manager.addEventStream(stream, onDone:, onError:, onStreamError:, onStreamDone:, cancelOnError:)` subscribes to a stream and cancels it automatically on `dispose()` / `disposeAsync()`. When `onStreamError` is null, stream errors propagate to `Zone.current.handleUncaughtError`.
- **Shutdown**: Call `manager.dispose()` for synchronous cancellation of queued events, tokens, and timers, or `await manager.disposeAsync()` to also wait for active physical `Future`s and stream cancellation.

## `BaseEvent<T>`, `EventState`, `EventToken`, Timeouts & Retries

- Override `buildAction(EventManager<T> manager)` (`FutureOr<Object?>`), and optionally `priority`, `timeout`, `retryPolicy`, `concurrencyKey`, `conflictPolicy`, `cloneForRetry()`, `isEnabled(manager)`, `buildError(error, stackTrace, manager)`.
- `BaseEvent.buildError` wires `onRetry` to `manager.enqueue(cloneForRetry())`. Override `cloneForRetry()` when retries need a fresh instance (e.g. a new `EventToken`).
- Call `reportProgress(double value, {String? message})` while running; reports outside the running state are ignored.
- `final unsubscribe = event.listen(onQueue:, onPause:, onStart:, onProgress:, onRetry:, onDone:, onError:, onCancel:)` automatically unsubscribes on the first terminal state and returns an idempotent early-unsubscribe callback.
- **Timeout vs action `TimeoutException`**: `BaseEvent.timeout` cancels the attempt (`EventCancel('Event timed out')`) without consulting `retryPolicy` and immediately cancels its internal timer on completion or external cancellation. A `TimeoutException` thrown by caller code inside `buildAction` IS passed to `retryPolicy`.
- **`RetryPolicy` & `RetryBackoff`**: `RetryBackoff.constant(delay)`, `.linear(initial:, increment:, maxDelay:)`, `.exponential(initial:, maxDelay:, multiplier:)`. All backoffs clamp huge attempt counts safely without int/double overflow on VM or JS. If the event, its token, or the manager is paused when a retry timer elapses, the retry is deferred and resumes automatically upon resume.
- **`EventToken`**: `pause()`, `resume()`, `cancel({reason, retriable = true})`, `isPaused`, `isCancelled`, `cancelData`, `whenCancel`, `addStateListener`, `removeStateListener`. Cancelling clears listeners and stays permanently cancelled.

## `Keyed` Execution Mode & `KeyConflictPolicy`

```dart
final manager = EventManager<AppState>(
  mode: const ExecutionMode.keyed(
    maxConcurrency: 8, // null for unlimited distinct keys
    defaultConflict: KeyConflictPolicy.queue, // queue | supersede | drop
    allowKeylessSyncBypass: true, // 0-Future keyless sync bypass
  ),
);
```

- **Distinct keys run concurrently** up to `maxConcurrency`; events sharing the same non-null `BaseEvent.concurrencyKey` obey `BaseEvent.conflictPolicy ?? defaultConflict`:
  - `KeyConflictPolicy.queue`: strict FIFO per key while other keys run in parallel.
  - `KeyConflictPolicy.supersede`: cancels queued and active events for that key (including their `EventToken`s unless shared with the incoming event), frees the slot early, and starts the latest event immediately.
  - `KeyConflictPolicy.drop`: returns `null` immediately without firing `onError` when that key is already active or queued.
- **Keyless lane (`concurrencyKey == null`)**: serializes async keyless events in priority/FIFO order while allowing synchronous keyless events (including synchronous `UndoableEvent`s) to bypass in-flight keyed work with 0 Futures when `allowKeylessSyncBypass` is `true` and the keyless lane is idle.

## `OptimisticEvent<T>`

Subclass `OptimisticEvent<T>` for 0ms optimistic local writes with sync or async commit, confirmation, and terminal-failure rollback:

- `Object? applyOptimistic(EventManager<T> manager)`: runs synchronously at T=0ms and returns an optional rollback snapshot.
- `FutureOr<Object?> commit(EventManager<T> manager)`: returning a synchronous value finishes with 0 Futures; returning a `Future` commits asynchronously.
- `void onConfirmed(EventManager<T> manager, Object? result)`: runs on non-cancelled, non-superseded completion.
- `void rollback(EventManager<T> manager, Object? snapshot, BaseError error)`: runs only on terminal failure (after `retryPolicy` retries exhaust), skipped if superseded (`isSuperseded`) or if `applyOptimistic` threw (`!isOptimisticApplied`).
- **Retry safety**: `isOptimisticApplied` prevents `applyOptimistic` from re-running under `RetryPolicy` or `manager.operations.retryKey(key)`. When overriding `cloneForRetry()` to build a fresh instance, call `copyOptimisticStateTo(clone)` to preserve `isOptimisticApplied` and the original snapshot.

## `OperationTracker<T>` (`EventManager.operations`)

- Lazily allocated only when `manager.operations` is accessed or a keyed event (`concurrencyKey != null`) runs — zero overhead when unused.
- Implements `Listenable` for global status banners/toolbars and offers O(1) scoped per-key listeners (`addKeyListener(key, listener)` / `removeKeyListener(key, listener)`).
- Inspect status via `statusOf(key)` (`OperationSnapshot` with `OperationStatus` `idle | queued | running | retrying | failed`, `attempt`, `error`, `event`, `isBusy`, `hasError`), `isKeyBusy(key)`, `hasErrorFor(key)`, `activeKeys`, `failedOperations`, `hasActive`, and `hasFailed`.
- Recover or cancel via `retryKey(key)`, `retryAllFailed()`, `cancelKey(key, {reason})`, and `dismissKey(key)`. Automatically disposed when `EventManager.dispose()` / `disposeAsync()` runs.

## `BatchEvent` & `EventBatchExecution`

- `BatchEvent<T, E>(events, {bool eagerError = true, bool concurrent = false, super.debugKey, super.token})` executes a group of sub-events sequentially or concurrently and aggregates failures into `BatchError<T, E>` (with unmodifiable `pendingEvents` and `onRetry`).
- Its events run beside the queue, each with its own `retryPolicy`, `timeout`, token and listeners, and end with the batch: canceled with it, or when it fails before they started. A retried batch only runs what has not succeeded.
- All undoable events of a batch are one step in the undo history, also when the batch failed half-way.
- `EventBatchExecution<E, F>` provides the same sequential/concurrent batch execution over plain caller objects `E` without creating `BaseEvent` subclasses.

## `UndoableEvent`, `UndoRedoManager` & `UndoHistoryStore`

- Extend `UndoableEvent<T>` implementing `captureState(manager)`, `buildAction(manager)`, `undo(manager)` (and optional `redo(manager)`, `undoDescription`, `canMergeWith`, `mergeWith`).
- `UndoRedoManager<T>` exposes `canUndo`, `canRedo`, `undoCount`, `redoCount`, `undoHistory`, `redoHistory`, `undoDescription`, `redoDescription`, `undo(manager, count:)`, `redo(manager, count:)`, `clear()`, `clearRedo()`, `dispose()`.
- `undo` and `redo` take their turn: they wait for the undoable events that were added before them, and undoable events that are added later wait for them. `isBusy` tells that one is running or waiting.
- `UndoHistoryStore<E>` provides the standalone bounded, fairness-yielding async undo/redo store without `EventManager`.

## `EventLogger<T>` (Opt-In)

Pass `EventLogger<T>(output:, maxHistorySize: 256)` to `EventManager(logger:)` to emit grouped lifecycle logs (`Queued`, `Paused`, `Started`, `Completed`, `Error`, `Cancelled`) with monotonic execution durations across both debug and release builds. Always dispose caller-owned `EventLogger` instances explicitly.
