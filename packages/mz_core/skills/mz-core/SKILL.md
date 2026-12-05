---
name: mz-core
description: >-
  Use when building, optimizing, or debugging pure-Dart application state,
  keyed/payload notifications, lifecycle cleanup, owner-scoped or tagged
  scheduling, memoization, or structured logging with package:mz_core
  (zero Flutter dependencies, VM + Web/WASM safe): Controller, ValueController,
  ValueState, DisposalScope, ListenerSubscription, Debouncer, Throttler,
  scheduleEventTurn, MemoizationCache, Memoizer, MZLogger, AsyncLogger,
  MZLoggerX, LogEntry, LogGroup, LogFormatter, LogSanitizer, JsonOutput,
  MultiOutput, QueuedLogOutput, native file log outputs via
  package:mz_core/logging_io.dart (FileOutput, BufferedFileOutput,
  RotatingFileOutput), and collection/text extensions (IterableMZX, ListMZX,
  SetMZX, IntMZX, NumMZX, StringMZX, withSeparators).
---

# `mz_core` — Core Pure-Dart Primitives

Import `package:mz_core/mz_core.dart` for all web-safe APIs (0.00 KB
tree-shaking overhead, zero Flutter and zero `dart:io` imports). For native
file outputs on Dart VM, import `package:mz_core/logging_io.dart`.

For event queues, priority scheduling, retries, tokens, batches, and undo/redo,
see the companion skill `mz-core-events`.

## Quick Decision Guide

| Goal | Use | Deep Guide |
|---|---|---|
| Type-safe keyed, payload, and predicate-filtered notifications without Flutter | `Controller`, `ValueController<T>`, `ValueState<T>` | [`references/controllers.md`](references/controllers.md) |
| Deterministic LIFO sync/async resource & listener cleanup | `DisposalScope`, `DisposalRegistration`, `ListenerSubscription` | [`references/scheduling-memoization-lifecycle.md`](references/scheduling-memoization-lifecycle.md) |
| Owner-scoped or tagged debouncing, throttling, and platform-fair event turns | `Debouncer`, `Throttler`, `scheduleEventTurn` | [`references/scheduling-memoization-lifecycle.md`](references/scheduling-memoization-lifecycle.md) |
| Bounded LRU async caching with TTL and in-flight deduplication | `MemoizationCache<K, V>` (preferred) or `Memoizer` (global tags) | [`references/scheduling-memoization-lifecycle.md`](references/scheduling-memoization-lifecycle.md) |
| Structured, sanitized, grouped sync/async logging | `MZLogger`, `AsyncLogger`, `MZLoggerX`, `LogSanitizer`, `JsonOutput`, `MultiOutput`, `QueuedLogOutput` | [`references/structured-logging.md`](references/structured-logging.md) |
| Native VM file & rotating file log outputs (`dart:io`) | `FileOutput`, `BufferedFileOutput`, `RotatingFileOutput` (`logging_io.dart`) | [`references/structured-logging.md`](references/structured-logging.md) |
| Collection, numeric, and string helpers | `IterableMZX`, `ListMZX`, `SetMZX`, `IntMZX`, `NumMZX`, `StringMZX`, `withSeparators` | [`references/api-cheatsheet.md`](references/api-cheatsheet.md) |
| Complete exported API across both public barrels | Exact classes, constructors, and signatures | [`references/api-cheatsheet.md`](references/api-cheatsheet.md) |
| Priority event queues, retries, cancellation tokens, undo/redo | `EventManager`, `BaseEvent`, `EventToken`, `UndoRedoManager`, `UndoHistoryStore` | Companion skill `mz-core-events` |

## 10 Golden Rules & Production Pitfalls ("Never Do This")

1. **Keep domain objects direct (`T`) — never wrap values**: `ValueController<T>`,
   `Controller` notification payloads, `MemoizationCache<K, V>`, and
   `EventManager<T>` operate directly on your domain objects without wrapper
   classes.
2. **Never import `logging_io.dart` in web or shared cross-platform libraries**:
   `logging_io.dart` imports `dart:io` and intentionally fails to compile on web.
   Use `mz_core.dart` everywhere and wire `FileOutput` /
   `BufferedFileOutput` / `RotatingFileOutput` only behind native-only
   entrypoints or conditional imports.
3. **Always dispose owned controllers, schedulers, caches, loggers, and scopes**:
   Every `Controller`, `ValueController`, instance `Debouncer`/`Throttler`,
   `MemoizationCache`, `MZLogger`, `AsyncLogger`, and `DisposalScope` retains
   listeners, timers, or entries until `dispose()` (or `disposeSync()` /
   `close()`). Prefer registering them in a `DisposalScope`.
4. **Use type-safe listener subscriptions (`listen`, `listenPayload`, `addValueListener`, `DisposalScope.listen`)**:
   `Controller.addListener`/`listen` take `NotificationCallback`
   (`void Function()`); use `addPayloadListener`/`listenPayload` for
   `KeyValueCallback` (`void Function(Object? key, Object? value)`),
   `ValueController.addValueListener` for typed `void Function(T value)`, and
   `DisposalScope.listen` to guarantee leak-free removal on any `Listenable`.
5. **Prefer owner-scoped `Debouncer(duration)` / `Throttler(duration)` over static tags**:
   Instantiate `Debouncer`/`Throttler` on the owning controller or state and
   register `.dispose` in `DisposalScope` (use `cancelPending()` to cancel
   without disposing). Reserve static tag methods (`Debouncer.debounce`,
   `Throttler.throttle`) for cross-call-site coordination, cancel only your own
   tags, and never call `cancelAll()` from a single object's dispose.
6. **Prefer `MemoizationCache<K, V>` over global `Memoizer` for scoped lifecycles**:
   `MemoizationCache` is owner-scoped, supports `maxEntries` LRU eviction,
   injectable monotonic `clock`, `hasError`, `clearWhere`, and `dispose()`.
   Reserve static `Memoizer` for process-wide tags and always clean up tags
   when done.
7. **Pass `sanitizer: const LogSanitizer()` explicitly on outputs handling user data**:
   `LogOutput.sanitizer` defaults to `null`. Configure `const LogSanitizer()`
   on `JsonOutput`, `ConsoleOutput`, `QueuedLogOutput`, or file outputs to mask
   sensitive keys (`password`, `token`, `apiKey`, `secret`, `authorization`,
   `cookie`, etc.) and enforce depth, node, and string length limits before
   serialization.
8. **Use `disposeSync()` only when every registration is synchronous**:
   `DisposalScope.disposeSync()` executes all cleanups synchronously in LIFO
   order without creating a `Future`, and throws `StateError` if any cleanup
   returns a `Future` (still awaiting it via `dispose()`).
9. **Pass `turnScheduler` in `FakeAsync` tests on web**:
   `scheduleEventTurn` uses `MessageChannel` on browsers (fast macrotasks that
   bypass `FakeAsync`'s Zone timer hook). Inject
   `turnScheduler: (cb) => Timer(Duration.zero, cb).cancel` in `FakeAsync`
   tests for `QueuedLogOutput`, `AsyncLogger`, `UndoHistoryStore`, and
   `EventManager`.
10. **Respect post-disposal and closing contracts**:
    Disposed `Controller`/`ValueController` instances freeze state and ignore
    writes; disposed `MemoizationCache.run` throws `StateError`; and
    `QueuedLogOutput` rejects new writes with `StateError` once `close()`
    begins while draining accepted entries first.

## Progressive-Disclosure References

Read only the reference relevant to your task:

- [`references/controllers.md`](references/controllers.md) — `Controller`,
  `ValueController`, `ValueState`, keyed/multi-key notifications, predicates,
  `ListenerSubscription`, `applyConfigured`, error boundaries, and disposal.
- [`references/scheduling-memoization-lifecycle.md`](references/scheduling-memoization-lifecycle.md) —
  `DisposalScope`, `ListenerSubscription`, owner-scoped & tagged `Debouncer`,
  `Throttler`, `scheduleEventTurn`, `MemoizationCache`, and `Memoizer`.
- [`references/structured-logging.md`](references/structured-logging.md) —
  `MZLogger`, `AsyncLogger`, `MZLoggerX`, `LogSanitizer`, `LogFormatter`,
  `JsonOutput`, `MultiOutput`, `QueuedLogOutput`, and `logging_io.dart`.
- [`references/api-cheatsheet.md`](references/api-cheatsheet.md) — Complete
  public API reference across both public barrels of `package:mz_core`.

## Runnable Example

```dart
import 'package:mz_core/mz_core.dart';

class Order {
  const Order(this.id, this.totalCents);
  final String id;
  final int totalCents;
}

class OrderNotifier extends Controller {
  void publish(Order order) => notifyListeners(key: order.id, value: order);
}

class MemoryLogOutput extends LogOutput {
  final records = <String>[];

  @override
  void writeEntry(LogEntry entry) =>
      records.add('${entry.level.name}:${entry.message}');

  @override
  Future<void> flush() async {}
}

Future<void> verifyCorePrimitives() async {
  final scope = DisposalScope();
  final notifier = OrderNotifier();
  final selected = ValueController<Order?>(null);
  final debouncer = Debouncer(Duration.zero);
  final throttler = Throttler(const Duration(milliseconds: 50));
  final logOutput = MemoryLogOutput();
  final logger = MZLogger(output: logOutput, minimumLevel: LogLevel.info);
  final cache = MemoizationCache<String, int>(maxEntries: 16);

  scope
    ..add(notifier.dispose)
    ..add(selected.dispose)
    ..add(debouncer.dispose)
    ..add(throttler.dispose)
    ..add(logger.dispose)
    ..add(cache.dispose);

  final delivered = <Order>[];
  final payloadSub = notifier.listenPayload(
    (key, value) => delivered.add(value! as Order),
    key: ['ord-1', 'ord-2'],
    predicate: (_, value) => value is Order && value.totalCents >= 1000,
  );
  scope
    ..add(payloadSub.dispose)
    ..add(
      selected.addValueListener((order) {
        if (order != null) logger.info('Selected ${order.id}');
      }),
    );

  const orders = [Order('ord-1', 1200), Order('ord-2', 2400)];
  var debouncedRuns = 0;
  debouncer(() => debouncedRuns++);

  var throttledRuns = 0;
  throttler(() => throttledRuns++);
  throttler(() => throttledRuns++);
  final wasThrottlerPending = throttler.isPending;
  throttler.cancelPending();

  notifier.publish(orders.first);
  selected.value = orders.first;

  var loads = 0;
  final total = await cache.run('sum', () async {
    loads++;
    return orders.fold<int>(0, (sum, o) => sum + o.totalCents);
  });
  final cachedTotal = await cache.run('sum', () async {
    loads++;
    return -1;
  });

  if (delivered.length != 1 || !identical(delivered.single, orders.first)) {
    throw StateError('Expected exact direct domain object delivery');
  }
  if (debouncedRuns != 1 || !wasThrottlerPending || throttledRuns != 1) {
    throw StateError('Expected owner-scoped debouncer and throttler contract');
  }
  if (total != 3600 || cachedTotal != 3600 || loads != 1) {
    throw StateError('Expected memoized sum');
  }
  if (logOutput.records.single != 'info:Selected ord-1') {
    throw StateError('Expected structured log entry');
  }

  await scope.dispose();
  if (!notifier.isDisposed ||
      !selected.isDisposed ||
      !debouncer.isDisposed ||
      !throttler.isDisposed ||
      !cache.isDisposed ||
      !logger.isDisposed) {
    throw StateError('Expected DisposalScope to dispose all owned resources');
  }
}
```
