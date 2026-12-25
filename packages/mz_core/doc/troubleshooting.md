# Troubleshooting

Common issues, error messages, and solutions when working with `mz_core`.

## Contents

- [Controllers & DisposalScope](#controllers--disposalscope)
- [EventManager & Tokens](#eventmanager--tokens)
- [Scheduling & Memoization](#scheduling--memoization)
- [Logging, Sanitization & Web Builds](#logging-sanitization--web-builds)

---

## Controllers & DisposalScope

### `ValueController` did not notify listeners

- **Equal value**: `ValueController` skips updates when `newValue == value`.
  Verify `operator ==` on your domain type, or pass `notify: true` only when
  state actually changed.
- **Inside `applyConfigured`**: calls inside `controller.applyConfigured(...)`
  advance `changeVersion` without notifying listeners. Check
  `controller.isConfiguring` or move user-visible updates outside the block.
- **Already disposed**: after `dispose()`, `addListener` / `addPayloadListener`
  are no-ops, `listen` / `listenPayload` return an already-disposed
  `ListenerSubscription`, and `ValueController.update` returns `false`. Check
  `controller.isDisposed`.

### Need `(key, value)` payload in a `Controller` listener

`Controller.addListener` and `Controller.listen` accept strictly typed
`NotificationCallback` (`void Function()`). When you need the notified key and
payload, use `addPayloadListener((key, value) { ... })` or
`listenPayload((key, value) { ... })`. For strongly typed `ValueController<T>`
updates, use `addValueListener((T value) { ... })`.

### `DisposalScope.disposeSync()` throws `StateError`

One or more registered cleanups returned a `Future<void>`. Use
`await scope.dispose()` when any registered cleanup is asynchronous, and
reserve `disposeSync()` for scopes where every callback is strictly
synchronous.

### `DisposalException` thrown on teardown

`DisposalScope.dispose()` and `disposeSync()` run every cleanup in reverse
registration order even when earlier cleanups fail, then report all failures
together in `DisposalException.failures`. Inspect each `DisposalFailure`'s
`error` and `stackTrace` to diagnose each failing cleanup.

### Circular wait during `DisposalScope.dispose()`

Never await `scope.dispose()` or `registration.dispose()` from inside a cleanup
callback registered on that same scope — the scope is waiting on the callback
to finish.

---

## EventManager & Tokens

### `manager.enqueue(event)` returns `null` immediately

`enqueue()` returns `null` when an event is not admitted:

1. **Manager is disposed** (`manager.isDisposed`).
2. **Duplicate live admission**: the same `BaseEvent` instance is already
   queued, paused, running, or waiting for a retry (even in another manager).
   Wait for ownership to release or create a new event instance.
3. **Disabled event**: `event.isEnabled(manager)` returned `false`.
4. **Already-cancelled token**: `event.token?.isCancelled == true`. A cancelled
   `EventToken` stays cancelled permanently; construct a new `EventToken` for a
   fresh attempt.
5. **Queue overflow**: `maxQueueSize` was reached under
   `OverflowPolicy.dropNewest` (default). Switch to `OverflowPolicy.dropOldest`
   or `OverflowPolicy.error` if you want eviction or a `QueueOverflowError`.

### Event timed out but did not retry

`BaseEvent.timeout` cancels the attempt (`EventCancel` with reason
`'Event timed out'` and `retriable: true`). Timeouts are cancellations, not
errors, so `RetryPolicy` is intentionally not consulted. Handle retries
explicitly on `onCancel` (with a new admission) or raise `timeout`.

### `manager.disposeAsync()` hangs

`disposeAsync()` waits for all owned stream cancellations (`addEventStream`)
and all physically running action `Future`s (`physicalActionCount`) to settle:

- Logical cancellation or timeout resolves the caller's `Future`, but Dart
  cannot forcibly abort a running `Future`. Make sure your `buildAction`
  observes `token.whenCancel` or completes promptly.
- Never await `manager.disposeAsync()` from inside an event's `buildAction` or
  a stream cleanup callback owned by that same manager.

### Events stay paused after `token.pause()` or `manager.pauseEvents()`

- Call `token.resume()` for token-level pauses and `manager.resumeEvents()` for
  queue-level pauses.
- Note that `manager.clearEvents()` cancels pending admissions and resumes a
  paused queue.

### `EventManager` has no logs

`EventManager()` is unlogged by default (`logger: null`). Pass an explicit
`EventLogger<T>()` to record event lifecycle history, and dispose that
`EventLogger` yourself when done (managers do not dispose caller-supplied
loggers).

---

## Scheduling & Memoization

### `Debouncer.cancelAll()` / `Throttler.cancelAll()` cancelled unrelated timers

Static `Debouncer.debounce` / `Throttler.throttle` share an isolate-wide
registry keyed by tag string. Prefer owner-scoped `Debouncer(duration)` and
`Throttler(duration)` instances whenever a single owner controls the lifetime:
call `cancelPending()` to clear a pending timer without disposing, and
`dispose()` (or register it in a `DisposalScope`) on teardown. When using the
static tag APIs, scope tags uniquely per owner (for example `'search:$ownerId'`)
and cancel only your own tags with `Debouncer.cancel(tag)` /
`Throttler.cancel(tag)`.

### `MemoizationCache.run` hangs forever on the same key

A computation must not await `cache.run(sameKey, ...)` for its own pending key
— concurrent callers join the pending `Completer`, which creates a deadlock.

### Failed computation is retried or cached unexpectedly

By default `MemoizationCache.run` does **not** cache errors (`cacheErrors:
false`), so the next call retries immediately. Pass `cacheErrors: true` (with
an optional `ttl:`) if you want negative caching.

---

## Logging, Sanitization & Web Builds

### Web / WASM build fails with `dart:io` error

Check your imports:

- Never import `package:mz_core/logging_io.dart` in web or shared
  cross-platform libraries.
- Use `package:mz_core/mz_core.dart` everywhere and isolate
  `FileOutput` / `BufferedFileOutput` / `RotatingFileOutput` behind conditional
  imports or VM-only entry points.

### Entries logged inside `logger.group(...)` are not inside the group

`MZLogger` does not use implicit zone-scoped group context. Pass `groupId:`
explicitly on every entry that belongs to the group:

```dart
await logger.group('sync', 'Sync', () async {
  logger.info('Fetched page 1', groupId: 'sync');
});
```

Starting a group with an already-active `id` replaces the active group and
discards its old buffered entries.

### `LogSanitizationException` thrown during logging

`LogSanitizer` rejects unsupported or oversized structured payloads with a safe
typed reason code (without leaking payload contents):

- **Opaque objects / cycles / non-string keys / `NaN` or `Infinity`**: convert
  custom objects to plain `Map<String, Object?>` / `List` / primitive values
  before passing them in `metadata:`.
- **Depth, node, or string length limits**: trim oversized payloads or raise
  `maxDepth`, `maxNodes`, `maxStringCodeUnits`, or `maxTotalCodeUnits` on your
  `LogSanitizer`.

### `QueuedLogOutput` or `RotatingFileOutput` stopped writing after an error

When a destination fails, `QueuedLogOutput`, `BufferedFileOutput` and
`RotatingFileOutput` keep the failed batch and try again after `retryDelay`,
each time later; with a `retryDelay` of `null` they wait. After fixing the
underlying destination, call `await output.flush()` (or `await output.close()`
/ `await output.dispose()`) to retry delivery at once. An output that is full
drops entries, see its `droppedCount`.

### `ArgumentError` on `MZLogger(sampleRate: ...)` or `LogFormatter(frameLength: ...)`

- `sampleRate` must be in `(0.0, 1.0]` (validated in release builds too).
- `LogFormatter.frameLength` must be at least `11` UTF-16 code units and wide
  enough for the configured progress symbols.
- `JsonOutput.frameLength` must be positive when `prettyPrint: true`.

## See Also

- [Getting Started](getting_started.md)
- [Core Concepts](core_concepts.md)
- [Package README](../README.md)
