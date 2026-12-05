# Getting Started with mz_core

This guide walks through installing `mz_core`, importing its two public
barrels, and building pure-Dart state, events, lifecycle cleanup, scheduling,
memoization, and structured logging.

All examples run on **Dart VM, Web JS, and WASM** with zero Flutter
dependencies (except `logging_io.dart`, which is VM-only for `dart:io` files).

## Requirements

- Dart SDK `>=3.11.5 <4.0.0`

## Installation

Add `mz_core` to your `pubspec.yaml`:

```sh
dart pub add mz_core
```

Or declare it manually:

```yaml
dependencies:
  mz_core: ^2.0.0
```

Then fetch dependencies:

```sh
dart pub get
```

## Choosing Imports

`mz_core` has **2 public barrels**:

1. **`package:mz_core/mz_core.dart`** — the single unified web-safe
   entry point (0.00 KB tree-shaking overhead, zero Flutter, zero `dart:io`):

```dart
import 'package:mz_core/mz_core.dart';
```

   It exports all cross-platform modules:
   - **Controllers & notifications** — `Controller`, `ValueController`,
     `ValueState`, `NotificationCallback`, `KeyValueCallback`,
     `NotificationPredicate`, `NotificationErrorHandler`, `Listenable`,
     `ValueListenable`
   - **Disposal** — `DisposalScope`, `ListenerSubscription`,
     `DisposalRegistration`, `DisposalException`
   - **Events & undo history** — `EventManager`, `BaseEvent`, `EventToken`,
     `RetryPolicy`, `BatchEvent`, `EventBatchExecution`, `UndoableEvent`,
     `UndoRedoManager`, `EventLogger`, `UndoHistoryStore`, `HistoryEntry`
   - **Scheduling & memoization** — `Debouncer`, `Throttler`,
     `scheduleEventTurn`, `MemoizationCache`, `Memoizer`
   - **Structured logging** — `MZLogger`, `AsyncLogger`, `MZLoggerX`,
     `LogFormatter`, `LogSanitizer`, `ConsoleOutput`, `JsonOutput`,
     `MultiOutput`, `QueuedLogOutput`
   - **Extensions** — `IterableMZX`, `ListMZX`, `SetMZX`, `IntMZX`, `NumMZX`,
     `StringMZX`, `withSeparators`

2. **`package:mz_core/logging_io.dart`** — Dart VM (`dart:io`) file log
   outputs (`FileOutput`, `BufferedFileOutput`, `RotatingFileOutput`),
   re-exporting the logging types. Import only in VM-only entry points or
   behind conditional imports:

```dart
import 'package:mz_core/logging_io.dart';
```

## 1. Controllers and ValueController

Use `ValueController<T>` for single-value state with equality deduplication and
previous-value tracking, or mix in `Controller` for custom multi-field state
with keyed and payload-aware notifications.

```dart
import 'package:mz_core/mz_core.dart';

class ProfileController with Controller {
  String _name = 'Ada';
  int _visits = 0;

  String get name => _name;
  int get visits => _visits;

  void rename(String value) {
    if (_name == value) return;
    _name = value;
    notifyListeners(key: 'name', value: _name);
  }

  void recordVisit() {
    _visits++;
    notifyListeners(key: 'visits', value: _visits);
  }

  void resetProfile(String name) {
    _name = name;
    _visits = 0;
    notifyListeners(key: ['name', 'visits'], value: _name);
  }
}

void main() {
  final profile = ProfileController();

  // Plain void callback with optional key and predicate:
  final milestoneSub = profile.listen(
    () => print('Reached 10 visits!'),
    key: 'visits',
    predicate: (_, value) => value == 10,
  );

  // Payload-aware (key, value) callback:
  final nameSub = profile.listenPayload(
    (key, value) => print('Field $key changed: $value'),
    key: 'name',
  );

  profile.recordVisit(); // does not trigger 'name' listener
  profile.rename('Grace'); // prints "Field name changed: Grace"
  profile.resetProfile('Ada'); // notifies both 'name' and 'visits'

  milestoneSub.dispose();
  nameSub.dispose();
  profile.dispose();
}
```

For single values, `ValueController.addValueListener` gives you a typed
callback and an idempotent unsubscribe function:

```dart
import 'package:mz_core/mz_core.dart';

void main() {
  final count = ValueController<int>(0);
  final unsubscribe = count.addValueListener(
    (value) => print('Count: $value (prev: ${count.previousValue})'),
  );

  count.value = 1; // prints "Count: 1 (prev: 0)"
  count.value = 1; // skipped (equal)
  count.update(2, notify: false); // silent update, previousValue == 1

  unsubscribe();
  count.dispose();
}
```

## 2. Deterministic Cleanup with DisposalScope

Register synchronous or asynchronous cleanups on a `DisposalScope`. Disposal
runs registrations in reverse (LIFO) order and aggregates all failures into a
`DisposalException`.

```dart
import 'package:mz_core/mz_core.dart';

void main() {
  final scope = DisposalScope();
  final counter = ValueController<int>(0);
  scope.add(counter.dispose);

  // Owns the listener subscription without taking ownership of `counter`.
  scope.listen(counter, () => print('Changed: ${counter.value}'));

  counter.value = 10;

  // Use disposeSync() when every registered cleanup is synchronous.
  // Use `await scope.dispose()` when any cleanup returns a Future.
  scope.disposeSync();
}
```

## 3. Event Queues with EventManager

`EventManager<T>` executes `BaseEvent<T>` instances with priority ordering,
execution modes (`Sequential`, `Concurrent`, `RateLimited`), retries, timeouts,
backpressure, and token cancellation. `EventManager()` is unlogged by default;
pass `logger: EventLogger<T>()` only when you want lifecycle history.

```dart
import 'dart:async';
import 'package:mz_core/mz_core.dart';

class FetchItemEvent extends BaseEvent<void> {
  FetchItemEvent(this.id, {super.token});

  final String id;

  @override
  RetryPolicy? get retryPolicy => const RetryPolicy(
        maxAttempts: 2,
        backoff: RetryBackoff.exponential(
          initial: Duration(milliseconds: 50),
          maxDelay: Duration(seconds: 2),
        ),
      );

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) async {
    return 'item:$id';
  }
}

Future<void> main() async {
  final manager = EventManager<void>(
    mode: const Concurrent(maxConcurrency: 4),
    maxQueueSize: 100,
    overflowPolicy: OverflowPolicy.dropNewest,
  );

  final token = EventToken();
  final event = FetchItemEvent('42', token: token);
  final stopListening = event.listen(
    onStart: () => print('Started ${event.id}'),
    onDone: (data) => print('Completed with $data'),
    onCancel: (reason) => print('Cancelled: $reason'),
  );

  try {
    final result = await manager.enqueue(event);
    print('Result: $result');
  } finally {
    stopListening();
    await manager.disposeAsync();
  }
}
```

## 4. Debouncing, Throttling, and Memoization

Prefer owner-scoped `Debouncer(duration)` and `Throttler(duration)` instances
when one object owns the lifecycle (`isPending`, `cancelPending()`,
`dispose()`). Use the static tag methods (`Debouncer.debounce`,
`Throttler.throttle`) when coordinating by string tag across call sites, and
`MemoizationCache<K, V>` for bounded LRU caching with in-flight deduplication:

```dart
import 'package:mz_core/mz_core.dart';

Future<void> main() async {
  // Owner-scoped instances (recommended for controllers and widgets):
  final searchDebouncer = Debouncer(const Duration(milliseconds: 200));
  final scrollThrottler = Throttler(const Duration(milliseconds: 100));

  searchDebouncer(() => print('Query dispatched'));
  if (searchDebouncer.isPending) {
    searchDebouncer.cancelPending();
  }

  scrollThrottler(() => print('Scroll sample')); // leading edge runs immediately
  scrollThrottler.cancelPending();

  searchDebouncer.dispose();
  scrollThrottler.dispose();

  // Static tag-based coordination across call sites:
  Debouncer.debounce(
    'search-input',
    const Duration(milliseconds: 200),
    () => print('Tagged query dispatched'),
  );
  Debouncer.cancel('search-input');

  final cache = MemoizationCache<String, int>(maxEntries: 128);
  final value = await cache.run(
    'answer',
    () async => 42,
    ttl: const Duration(minutes: 1),
  );
  print('Cached: $value');
  cache.dispose();
}
```

## 5. Structured Logging (Web & Native)

Use `MZLogger` or `AsyncLogger` with `MZLoggerX` (`trace`, `debug`, `info`,
`warning`, `error`, `fatal`). Always pass structured maps via `metadata:`:

```dart
import 'package:mz_core/mz_core.dart';

Future<void> main() async {
  final logger = AsyncLogger(
    minimumLevel: LogLevel.debug,
    output: const JsonOutput(
      prettyPrint: false,
      sanitizer: LogSanitizer(),
    ),
    maxPendingTasks: 64,
    batchSize: 8,
  );

  await logger.group('boot', 'Startup', () async {
    logger.info(
      'Loading configuration',
      groupId: 'boot',
      metadata: {'env': 'prod', 'apiKey': 'top-secret'},
    );
  });

  await logger.close();
}
```

For Dart VM file outputs (`FileOutput`, `BufferedFileOutput`,
`RotatingFileOutput`), import `package:mz_core/logging_io.dart` in
native-only files.

## Next Steps

- Read [Core Concepts](core_concepts.md) for ownership contracts, re-entrancy
  guarantees, and architecture details.
- Check [Troubleshooting](troubleshooting.md) for common lifecycle and runtime
  issues.
- Run the 17 standalone CLI programs in [example/README.md](../example/README.md).
- See the bundled AI skills in
  [skills/mz-core/SKILL.md](../skills/mz-core/SKILL.md)
  and
  [skills/mz-core-events/SKILL.md](../skills/mz-core-events/SKILL.md).
