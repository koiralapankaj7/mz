# Scheduling, Memoization & Lifecycle Disposal

## `DisposalScope` & `ListenerSubscription`

Import `package:mz_core/mz_core.dart`.

### `DisposalScope`
- `add(FutureOr<void> Function() cleanup)` returns a `DisposalRegistration` that can be released early via `registration.dispose()`.
- `listen(Listenable source, void Function() listener)` and `subscribe(addListener:, removeListener:, listener:)` wrap subscriptions in `ListenerSubscription` so partial-add failures roll back cleanly without disturbing other registrations of the same callback.
- `dispose()` executes synchronous cleanups in **reverse registration order (LIFO)** and awaits all async cleanups, aggregating failures into `DisposalException(List<DisposalFailure>)`. Repeated calls return the identical `Future`.
- `disposeSync()` runs all synchronous cleanups in LIFO order with zero `Future` allocation; throws `DisposalException` on sync failures or `StateError` if any cleanup returned a `Future` (which remains awaitable via `dispose()`).

### `ListenerSubscription`
- Default constructor wraps the callback in a unique closure so rollback/removal is exact even when the same user callback is registered multiple times.
- `ListenerSubscription.direct(...)` preserves callback identity when the source deduplicates by function identity.
- `isAttached` and `isDisposed` report subscription lifecycle state.

## `Debouncer`, `Throttler` & `scheduleEventTurn`

Import `package:mz_core/mz_core.dart`.

### `Debouncer` (`final class Debouncer`)
Supports both **owner-scoped instances** (preferred when one owner controls lifetime) and **static tag methods** (for cross-call-site coordination):

- **Owner-scoped instance**:
  - `Debouncer(Duration duration)` (throws `ArgumentError` on negative duration).
  - `debouncer(DebouncerCallback action)` (`call`): cancels any prior pending timer on this instance and schedules `action` after `duration` (`Duration.zero` runs immediately and synchronously; no-op when `isDisposed`).
  - `isPending`, `isDisposed`.
  - `cancelPending()`: cancels any pending callback without disposing.
  - `dispose()`: cancels any pending callback and prevents future calls (idempotent; register in `DisposalScope`).
- **Static tag registry**:
  - `Debouncer.debounce(tag, duration, callback)` cancels any previous sync or async timer for `tag` and runs `callback` after `duration` of silence (`Duration.zero` runs synchronously).
  - `Debouncer.fire(tag)` runs a pending sync callback immediately without cancelling its timer; `Debouncer.flush(tag)` runs it immediately and cancels its timer.
  - `Debouncer.debounceAsync<S, T>(tag, fn, {Duration? duration})` returns a `Debounceable<S, T>` (`Future<S?> Function(T)`). Superseded calls resolve to `null`.
  - `Debouncer.fireAsync<S, T>(tag)` returns a callable that triggers a pending async debounce immediately without cancelling its timer (resolving to `null` if no matching tag/type is pending).
  - `Debouncer.cancel(tag)`, `Debouncer.cancelAll()`, `Debouncer.isActive(tag)`, `Debouncer.count()`.

### `Throttler` (`final class Throttler`)
Supports both **owner-scoped instances** (preferred) and **static tag methods**:

- **Owner-scoped instance**:
  - `Throttler(Duration duration, {bool immediateCall = true})` (throws `ArgumentError` on negative duration).
  - `throttler(void Function() action, {bool? immediateCall})` (`call`): executes at most once per `duration` interval (leading edge by default) with trailing coalescing; no-op when `isDisposed`.
  - `isPending`, `isDisposed`.
  - `cancelPending()`: cancels any pending interval or trailing callback without disposing.
  - `dispose()`: cancels any pending interval and prevents future calls (idempotent; register in `DisposalScope`).
- **Static tag registry**:
  - `Throttler.throttle(tag, duration, action, {bool immediateCall = true})` executes at most once per `duration` interval with trailing coalescing.
  - `Throttler.cancel(tag)`, `Throttler.cancelAll()`, `Throttler.isActive(tag)`, `Throttler.isBusy(tag)`, `Throttler.count()`.

### `scheduleEventTurn`
- `void Function() scheduleEventTurn(void Function() callback)` schedules a macrotask turn beyond the microtask queue (`Timer.run` on Dart VM; `MessageChannel` with `Timer(Duration.zero)` fallback on Web/WASM) and returns an idempotent cancel function.

## `MemoizationCache<K, V>` & `Memoizer`

Import `package:mz_core/mz_core.dart`.

### `MemoizationCache<K, V>` (recommended for scoped ownership)
- `MemoizationCache({int maxEntries = 256, Duration Function()? clock})`: bounded LRU cache with monotonic clock (`maxEntries >= 1`, includes pending entries).
- `run(key, computation, {Duration? ttl, bool forceRefresh = false, bool cacheErrors = false})`: deduplicates concurrent in-flight `Future`s, caches resolved values (including `null`), rejects negative `ttl`, and does not retain dead `Duration.zero` entries. Throws `StateError` after `dispose()`.
- Introspection, eviction & disposal: `getValue(key)`, `hasValue(key)`, `hasError(key)`, `isPending(key)`, `count`, `keys`, `isDisposed`, `clear(key)`, `clearWhere(predicate)`, `clearAll()`, `removeExpired()`, `dispose()`.

### `Memoizer` (`abstract final class`, global static tags)
- `Memoizer.run<T>(tag, computation, {bool forceRefresh = false, Duration? ttl, bool cacheErrors = false})`.
- `Memoizer.getValue<T>(tag)` safely returns `null` on type mismatch, pending state, or expiry.
- `Memoizer.hasValue(tag)`, `Memoizer.isPending(tag)`, `Memoizer.count()`, `Memoizer.tags` (unmodifiable snapshot), `Memoizer.clear(tag)`, `Memoizer.clearAll()`, `Memoizer.removeExpired()`.
- `@visibleForTesting Memoizer.debugElapsedTime` injects a fake clock in debug/test runs.
