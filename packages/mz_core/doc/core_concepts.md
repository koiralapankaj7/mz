# Core Concepts

`mz_core` provides composable, pure-Dart primitives built around four
design principles:

1. **Zero framework coupling**: only `package:listen` and `package:meta` as
   runtime dependencies; `mz_core.dart` never imports Flutter or
   `dart:io`.
2. **Direct domain objects**: controllers, caches, and event queues operate
   directly on caller objects `T` without wrapper types.
3. **Explicit ownership**: whoever creates a resource, subscription, or output
   disposes it; package helpers never silently take over caller-owned objects.
4. **Bounded work and deterministic teardown**: queues, caches, log buffers,
   and sanitizers expose explicit bounds and safe disposal semantics.

## Contents

- [Controllers and Keyed Notifications](#controllers-and-keyed-notifications)
- [DisposalScope and Subscription Ownership](#disposalscope-and-subscription-ownership)
- [Event Engine Architecture](#event-engine-architecture)
- [Undo/Redo History](#undoredo-history)
- [Scheduling and Memoization](#scheduling-and-memoization)
- [Structured Logging and Sanitization](#structured-logging-and-sanitization)

---

## Controllers and Keyed Notifications

### Type-Safe Listener Shapes and Zero-Allocation Steady State

`Controller` (`mixin class Controller implements Listenable`) provides a lean,
type-safe notification bus with two explicit callback shapes:

- **Void callbacks (`NotificationCallback = void Function()`)**: registered via
  `addListener(listener, {key, predicate})`, removed via
  `removeListener(listener, {key})`, or managed via
  `listen(listener, {key, predicate})` returning an attached
  `ListenerSubscription`.
- **Payload callbacks (`KeyValueCallback = void Function(Object? key, Object? value)`)**:
  registered via `addPayloadListener(listener, {key, predicate})`, removed via
  `removePayloadListener(listener, {key})`, or managed via
  `listenPayload(listener, {key, predicate})` returning an attached
  `ListenerSubscription`.

Storage is optimized for the common hot path:

- Plain global and keyed `NotificationCallback` registrations (without a
  predicate) store a single callback directly (zero list allocation) and
  upgrade to a list at 2+ listeners, delivering with zero allocations on
  steady-state `notifyListeners` calls.
- Payload and predicate-filtered registrations live in lazy side tables that
  remain `null` unless used.

### Keyed Routing, Predicates, Deduplication & Reentrancy

- **Keyed & multi-key routing**: `key:` accepts `null` (global), a single key,
  or a flat `Iterable<Object?>` of keys (non-null elements deduplicated).
  Global listeners run on every `notifyListeners` call, including keyed
  notifications.
- **Single delivery per notification**: plain callbacks (without `predicate`)
  deduplicate per scope (global or a specific key). Within a single
  `notifyListeners` call, a listener matching multiple notified keys — or both
  global and a notified key — runs at most once.
- **Dynamic predicates**: pass `predicate: (key, value) => ...`
  (`NotificationPredicate`) to filter delivery before invocation.
- **Subscription handles**: `listen(...)` and `listenPayload(...)` freeze the
  scope key snapshot and return an attached `ListenerSubscription` whose
  `dispose()` removes only that registration.
- **Reentrant safety & error isolation**: removals during active dispatch take
  effect immediately (tombstoned and compacted once the outermost notification
  exits); additions apply to subsequent notifications; `dispose()` halts
  further delivery immediately. Listener and predicate exceptions are isolated
  through `notificationErrorHandler` (configured via
  `Controller.withErrorHandler(onError)` or protected setter), defaulting to
  `Zone.current.handleUncaughtError`.

### Configured State (`changeVersion` and `applyConfigured`)

When initializing or syncing external configuration onto a controller without
broadcasting change notifications, wrap writes in `applyConfigured`:

```dart
controller.applyConfigured(() {
  controller.update(initialValue); // advances changeVersion; notifies nobody
});
```

`changeVersion` increments on every `notifyListeners` call (including inside
`applyConfigured`), so readers that bypass listener callbacks can still detect
whether state moved.

### ValueController and ValueState

`ValueController<T>` extends `Controller` and implements `ValueListenable<T>`
over `ValueState<T>` (usable standalone when notifications are unnecessary):

- Updates check equality before writing or notifying.
- `hasPreviousValue` distinguishes "never updated" from "previous value was
  `null`". Call `clearPreviousValue()` to release retained references.
- Re-entrant equality checks are guarded by revision tracking: if a custom
  `operator ==` disposes the controller or commits a nested update, the outer
  `update` returns `false` and preserves the newer state.
- `addValueListener(void Function(T) listener, {key, predicate})` returns an
  idempotent unsubscribe function.
- After `dispose()`, `ValueController` freezes its last value and history.

---

## DisposalScope and Subscription Ownership

`DisposalScope` owns cleanup callbacks and listener subscriptions without
claiming ownership of the underlying sources:

- `add(FutureOr<void> Function() cleanup)` returns a `DisposalRegistration`
  handle for optional early release.
- `listen(Listenable source, void Function() listener)` and `subscribe(...)`
  install a distinct `ListenerSubscription` so partial-add failures roll back
  cleanly without disturbing other registrations of the same callback.
- `dispose()` invokes every synchronous cleanup start in **reverse registration
  order (LIFO)** before returning, awaits all async cleanups, and aggregates
  every failure into a single `DisposalException` (preserving original errors
  and stack traces in LIFO order).
- `disposeSync()` runs all cleanups synchronously and throws `StateError` if
  any registered cleanup returns a `Future` (while still completing async work
  safely).
- Internal completion bookkeeping is isolated from zone unary/binary callback
  registration hooks while cleanup itself runs in the caller's exact `Zone`.
- Repeated `dispose()` calls share the same completion `Future`.

---

## Event Engine Architecture

`EventManager<T>` processes `BaseEvent<T>` instances through a transactional
priority queue pump:

### Admission & Identity

- Each `BaseEvent` instance has at most one live logical admission across all
  managers (including while paused or waiting for a retry). Submitting an
  already-admitted instance returns `null` before capacity checks.
- Pending queue bounds (`maxQueueSize`) account for in-flight admission
  reservations so re-entrant `enqueue()` calls from callbacks cannot exceed the
  configured limit.
- Overflow is controlled by `OverflowPolicy.dropNewest` (default),
  `OverflowPolicy.dropOldest`, or `OverflowPolicy.error` (throws
  `QueueOverflowError`).

### Execution Modes & Pacing

- `const Sequential()` (default) — runs one event at a time in priority/FIFO
  order.
- `const Concurrent(maxConcurrency: n)` — runs up to `n` events concurrently
  (or unbounded when `maxConcurrency` is `null`).
- `const RateLimited(limit: n, window: d)` — bounds event starts per monotonic
  sliding window (`elapsedTime` is injectable for deterministic tests).
- `maxBatchSize` and `frameBudget` yield between dispatch turns through
  cancellable event-loop turns so long synchronous queues stay responsive.

### Lifecycle States & Physical Completion

Events transition through `EventQueue`, `EventPause`, `EventStart`,
`EventProgress`, `EventRetry`, and one terminal state (`EventComplete`,
`EventError`, or `EventCancel`):

- `BaseEvent.listen(...)` delivers the first terminal callback at most once,
  automatically unregisters at termination, and returns an idempotent early
  unsubscribe callback.
- `EventToken` groups related events for collective `pause()`, `resume()`, and
  `cancel(reason:, retriable:)`. Subscribe to token transitions via
  `addStateListener` / `removeStateListener`. A cancelled token stays
  cancelled; retry with a fresh token.
- **Unhandled failures**: a failure is received by the event's `onError` (or
  else `EventManager.onUnhandledError`), a `listen(onError:)` listener, a
  listener of `EventManager.operations` for its key, or an `EventLogger` whose
  output has written it. An output that writes later (`LogOutput.isBuffered`:
  the queued and the file outputs) can still lose it and does not count. A
  failure nobody received when it happened goes once to `BaseError.onError`,
  which prints it to the console and can be replaced, like
  `FlutterError.onError`. It never reaches the zone, so it cannot end a
  program.
- **Timeouts vs retries**: `BaseEvent.timeout` cancels the attempt
  (`EventCancel` with `retriable: true`) without consulting `RetryPolicy`.
  Action failures consult `RetryPolicy` (`constant`, `linear`, or `exponential`
  backoff). Pausing an event or token during a retry wait defers the next
  attempt until resumed.
- **Logical vs physical lifetime**: a cancel or timeout resolves the caller's
  `Future` and lets the next event of the key or queue start at once. Dart
  cannot abort the running action, so `physicalActionCount` still counts it
  until its `Future` settles. `await manager.disposeAsync()` stops admission
  and waits for owned streams (`addEventStream`) and in-flight physical actions.
- **Batches**: `BatchEvent<T>` and standalone `EventBatchExecution<E, F>`
  support sequential and concurrent execution with `eagerError`, preserving
  input result order and physical settlement of all started children. The events
  of a `BatchEvent` run beside the queue, each with its own `retryPolicy`,
  `timeout`, token and listeners. They end with the batch: a batch that is
  canceled or times out cancels them, and the ones it never started are canceled
  when it fails. A batch that is tried again only runs what has not succeeded.
  All its undoable events together are one step to undo.
- **Optional logging**: `EventManager()` has `logger: null` by default. Attach
  an `EventLogger<T>()` (bounded to 256 retained admissions by default;
  caller-owned) when you want lifecycle history or output.

---

## Undo/Redo History

- `UndoHistoryStore<E>` is a standalone bounded, asynchronous undo/redo stack
  with optional entry merging. Callback failures retain their entry instead of
  silently losing history, and disposal clears history without cancelling
  caller-owned actions.
- `UndoRedoManager<T>` layers `UndoableEvent<T>` recording and execution on top
  of `UndoHistoryStore`. Undo and redo take their turn: they wait for the
  undoable events that were added before them, and those that are added later
  wait for them.

---

## Scheduling and Memoization

- **`Debouncer`**: delays execution until calls stop for `duration`.
  - **Owner-scoped instance (preferred)**: construct `Debouncer(duration)`,
    invoke via `debouncer(action)`, inspect `isPending` / `isDisposed`, cancel
    without disposing via `cancelPending()`, and tear down cleanly via
    `dispose()` (register `debouncer.dispose` in a `DisposalScope`).
  - **Static tag registry**: `Debouncer.debounce`, typed
    `Debouncer.debounceAsync`, `fire`, `flush`, `fireAsync`, `cancel(tag)`,
    `cancelAll()`, `count()`, and `isActive(tag)` coordinate by string tag
    across call sites. Cancel owned tags with `Debouncer.cancel(tag)` during
    owner cleanup; avoid `cancelAll()` inside an individual object's dispose.
- **`Throttler`**: runs a callback at most once per interval (leading by
  default, coalescing intermediate calls into at most one trailing run that
  starts a fresh interval).
  - **Owner-scoped instance (preferred)**: construct
    `Throttler(duration, {bool immediateCall = true})`, invoke via
    `throttler(action, {bool? immediateCall})`, inspect `isPending` /
    `isDisposed`, cancel via `cancelPending()`, and tear down via `dispose()`.
  - **Static tag registry**: `Throttler.throttle`, `cancel(tag)`,
    `cancelAll()`, `count()`, `isActive(tag)`, and `isBusy(tag)`.
- **`scheduleEventTurn`**: schedules a cancellable zero-delay event-loop turn.
- **`MemoizationCache<K, V>`**: owner-scoped bounded LRU cache (`maxEntries`
  includes pending entries) with in-flight request deduplication and monotonic
  post-completion TTL (accepts an injectable `clock:` for deterministic tests).
  Errors are not cached unless `cacheErrors: true`. Disposing or evicting an
  entry never cancels caller-owned work.
- **`Memoizer`**: static tag-based memoization helper sharing the same
  monotonic post-completion TTL contract.

---

## Structured Logging and Sanitization

- **`MZLogger` and `AsyncLogger`**: support six levels (`trace`, `debug`,
  `info`, `warning`, `error`, `fatal`), sampling (`sampleRate` in `(0, 1]`),
  custom `filter`, `observer`, `onError`, and `LogGroup` lifecycles.
  Entries join a group explicitly via `groupId:`. Configure `maxActiveGroups`,
  `maxBufferedEntries`, and `maxEntriesPerGroup` to bound in-memory group
  buffers.
- **`MZLoggerX`**: convenience methods (`logger.info(...)`, etc.) accepting
  `name:`, `groupId:`, `id:`, `duration:`, and `metadata:`.
- **`LogSanitizer`**: iteratively sanitizes strings and structured metadata
  maps without mutating caller data. A key is sensitive when it contains a
  secret name (`token`, `password`, `key`, ...) in any casing and joining,
  except a few harmless names (`tokenCount`, `keyboardHeight`, `primaryKey`);
  where the end of a value in text is uncertain, the rest of its line is
  masked. Extend the names with
  `{...LogSanitizer.defaultSensitiveFields, 'salary'}`. Bounds `maxDepth`
  (64), `maxNodes` (10,000), `maxStringCodeUnits` (65,536), and
  `maxTotalCodeUnits` (1,048,576), rejecting cycles, opaque objects, non-string
  keys, non-finite numbers, or limit violations with
  `LogSanitizationException` (reason code only, never leaking rejected
  payloads).
- **Outputs**:
  - `ConsoleOutput` + `LogFormatter` (entry lines unwrapped; group frames
    wrapped cleanly to `frameLength >= 11`).
  - `JsonOutput` (compact JSON Lines or ANSI-colored pretty-printed tokens).
  - `MultiOutput` (fans out to every destination, collecting multiple failures
    into `MultiOutputException`; destinations remain caller-owned).
  - `QueuedLogOutput` (bounded FIFO batching that yields an event-loop turn
    between batches; it writes as soon as the destination is free, or after
    `flushInterval` for fewer and larger batches; after a destination failure it keeps the batch and tries
    again after `retryDelay`, or waits for `flush()` or `close()` when that is
    `null`).
  - `logging_io.dart` (`FileOutput`, `BufferedFileOutput`,
    `RotatingFileOutput`) — Dart VM only, strictly separated from web bundles.

## See Also

- [Getting Started](getting_started.md)
- [Troubleshooting](troubleshooting.md)
- [Package README](../README.md)
