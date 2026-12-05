# mz_core

[![pub package](https://img.shields.io/pub/v/mz_core.svg)](https://pub.dev/packages/mz_core)
[![CI](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml/badge.svg)](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml)
[![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_core)](https://codecov.io/gh/koiralapankaj7/mz)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)

Pure-Dart notifications, event queues, disposal scopes, scheduling,
memoization, undo history, and structured logging — with **zero Flutter
dependencies** and full **Dart VM, Web JS, and WASM** support.

## Highlights

- **100% pure Dart (`>=3.11.5 <4.0.0`)**: only `listen` and `meta` as runtime
  dependencies; zero Flutter or `dart:io` leakage in `mz_core.dart`.
- **2 clean public barrels**: import `package:mz_core/mz_core.dart`
  for all web-safe APIs (0.00 KB tree-shaking overhead) and
  `package:mz_core/logging_io.dart` for Dart VM file log outputs.
- **Lean, type-safe notifications**: `Controller` provides zero-allocation
  steady-state delivery for `NotificationCallback` (`addListener` / `listen`)
  and lazy side-table routing for `KeyValueCallback` payloads
  (`addPayloadListener` / `listenPayload`), keyed & multi-key dispatch, and
  `predicate:` filtering.
- **Deterministic lifecycle & memory safety**: explicit `DisposalScope`
  (`dispose()` / `disposeSync()`), owner-scoped `Debouncer` & `Throttler`
  instances, bounded caches and log buffers, and reservation-aware event
  admission with physical completion tracking.
- **Direct domain objects**: controllers, caches, and event queues operate
  directly on your types `T` without wrapper objects.
- **Web/native logging split**: `mz_core.dart` stays 100% web-safe; Dart
  VM file outputs (`FileOutput`, `BufferedFileOutput`, `RotatingFileOutput`)
  live in `logging_io.dart`.

## Installation

```sh
dart pub add mz_core
```

## Public Barrels

`mz_core` exposes **2 public barrels**:

| Import | Platform | Capabilities |
| --- | --- | --- |
| `package:mz_core/mz_core.dart` | VM, Web JS, WASM | Single unified web-safe entry point (0.00 KB tree-shaking overhead, zero Flutter, zero `dart:io`) |
| `package:mz_core/logging_io.dart` | Dart VM (`dart:io`) | Native file log outputs (`FileOutput`, `BufferedFileOutput`, `RotatingFileOutput`), re-exporting logging types |

### Modules Included in `package:mz_core/mz_core.dart`

| Module | Key APIs |
| --- | --- |
| **Controllers** | `Controller`, `ValueController`, `ValueState`, `NotificationCallback`, `KeyValueCallback`, `NotificationPredicate`, `NotificationErrorHandler`, and `package:listen` interfaces (`Listenable`, `ValueListenable`) |
| **Disposal** | `DisposalScope` (`dispose` / `disposeSync`), `ListenerSubscription`, `DisposalRegistration`, `DisposalException` |
| **Events** | `EventManager`, `BaseEvent`, `EventToken`, `RetryPolicy`, `BatchEvent`, `EventBatchExecution`, `UndoableEvent`, `UndoRedoManager`, `EventLogger` |
| **Undo History** | Standalone bounded asynchronous `UndoHistoryStore` and `HistoryEntry` |
| **Scheduling** | Owner-scoped & tagged `Debouncer`, `Throttler`, and `scheduleEventTurn` |
| **Memoization** | Bounded LRU `MemoizationCache` (monotonic TTL) and `Memoizer` |
| **Structured Logging** | `MZLogger`, `AsyncLogger`, `MZLoggerX`, `LogGroup`, `LogFormatter`, `LogSanitizer`, `ConsoleOutput`, `JsonOutput`, `MultiOutput`, `QueuedLogOutput` |
| **Extensions** | `IterableMZX`, `ListMZX`, `SetMZX`, `IntMZX`, `NumMZX`, `StringMZX`, `withSeparators` |

## Quick Start

All snippets below are compiled and verified on Dart VM and Chrome in
`test/readme_test.dart`.

### 1. ValueController & DisposalScope

```dart
import 'package:mz_core/mz_core.dart';

void runCounterExample() {
  final scope = DisposalScope();
  final counter = ValueController<int>(0);
  scope.add(counter.dispose);

  final observed = <int>[];
  final unsubscribe = counter.addValueListener(observed.add);
  scope.add(unsubscribe);

  counter.value = 1; // notifies -> [1]
  counter.value = 1; // equal value -> no notification
  counter.update(2); // notifies -> [1, 2], previousValue == 1

  // Runs all synchronous cleanups in reverse order (unsubscribe, then dispose).
  scope.disposeSync();
}
```

### 2. EventManager, enqueue() & BaseEvent.listen()

`EventManager()` is unlogged by default (pass an optional `EventLogger` when
you want lifecycle history). `enqueue()` submits events through priority,
concurrency, retry, and backpressure rules, and `BaseEvent.listen()` returns an
idempotent unsubscribe callback.

```dart
import 'dart:async';
import 'package:mz_core/mz_core.dart';

class GreetEvent extends BaseEvent<void> {
  GreetEvent(this.target);

  final String target;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => 'Hello, $target';
}

Future<void> runEventExample() async {
  final manager = EventManager<void>();
  try {
    final event = GreetEvent('Dart');
    Object? completed;

    final cancelListener = event.listen(
      onDone: (data) => completed = data,
    );

    final result = await manager.enqueue(event);
    cancelListener(); // idempotent unsubscribe (also auto-removes on terminal)

    assert(result == 'Hello, Dart');
    assert(completed == 'Hello, Dart');
  } finally {
    await manager.disposeAsync();
  }
}
```

### 3. Type-Safe Keyed Notifications with Controller

`Controller` separates plain void callbacks (`addListener` / `listen`) from
payload-aware `(key, value)` callbacks (`addPayloadListener` / `listenPayload`),
supports single-key and multi-key notifications, optional `predicate:` filters,
and per-notification deduplication.

```dart
import 'package:mz_core/mz_core.dart';

void runControllerExample() {
  final controller = Controller();
  final seen = <(Object?, Object?)>[];
  var highPriorityHits = 0;

  final payloadSub = controller.listenPayload(
    (key, value) => seen.add((key, value)),
    key: ['row:1', 'row:2'],
  );
  final filteredSub = controller.listen(
    () => highPriorityHits++,
    key: 'row:1',
    predicate: (_, value) => value == 'urgent',
  );

  controller
    ..notifyListeners(key: 'row:3', value: 'ignored')
    ..notifyListeners(key: ['row:1', 'row:2'], value: 'urgent');

  payloadSub.dispose();
  filteredSub.dispose();
  controller.dispose();

  // Matching multiple keys in one notifyListeners call delivers once.
  assert(seen.length == 1);
  assert(highPriorityHits == 1);
}
```

### 4. Owner-Scoped & Tagged Scheduling (Debouncer & Throttler)

Prefer owner-scoped `Debouncer(duration)` and `Throttler(duration)` instances
when one owner controls the lifecycle (`isPending`, `cancelPending()`,
`dispose()`). Use the static tag APIs (`Debouncer.debounce`,
`Throttler.throttle`) when coordinating by string tag across call sites.

```dart
import 'package:mz_core/mz_core.dart';

void runSchedulingExample() {
  final scope = DisposalScope();
  final searchDebouncer = Debouncer(const Duration(milliseconds: 200));
  final scrollThrottler = Throttler(const Duration(milliseconds: 100));
  scope
    ..add(searchDebouncer.dispose)
    ..add(scrollThrottler.dispose);

  var queries = 0;
  searchDebouncer(() => queries++);
  assert(searchDebouncer.isPending);
  searchDebouncer.cancelPending(); // clears timer without disposing
  assert(!searchDebouncer.isPending);

  var frames = 0;
  scrollThrottler(() => frames++); // leading edge runs immediately
  scrollThrottler(() => frames++); // coalesced into trailing run
  assert(frames == 1 && scrollThrottler.isPending);

  // Static tag-based coordination across call sites:
  Debouncer.debounce('global-save', const Duration(milliseconds: 300), () {});
  Debouncer.cancel('global-save');

  scope.disposeSync();
  assert(searchDebouncer.isDisposed && scrollThrottler.isDisposed);
}
```

### 5. Bounded Memoization with In-Flight Deduplication

```dart
import 'package:mz_core/mz_core.dart';

Future<void> runMemoizationExample() async {
  final cache = MemoizationCache<String, String>(maxEntries: 64);
  var calls = 0;

  try {
    final results = await Future.wait([
      cache.run(
        'profile:42',
        () async {
          calls++;
          return 'Ada';
        },
        ttl: const Duration(minutes: 5),
      ),
      cache.run(
        'profile:42',
        () async {
          calls++;
          return 'Ada';
        },
        ttl: const Duration(minutes: 5),
      ),
    ]);

    assert(calls == 1); // concurrent callers share one in-flight computation
    assert(results[0] == 'Ada' && results[1] == 'Ada');
  } finally {
    cache.dispose();
  }
}
```

### 6. Structured Logging (Web-Safe & Native File Boundary)

Use `mz_core.dart` everywhere (VM, Web JS, WASM). `MZLoggerX` accepts
structured `metadata:` maps that `LogSanitizer` masks recursively without
mutating your input:

```dart
import 'package:mz_core/mz_core.dart';

void runLoggingExample() {
  final lines = <String>[];
  final logger = MZLogger(
    minimumLevel: LogLevel.debug,
    output: JsonOutput(
      prettyPrint: false,
      sanitizer: const LogSanitizer(),
      writer: lines.add,
    ),
  );

  logger.info(
    'Session initialized',
    name: 'Auth',
    metadata: {'userId': 'u-42', 'apiToken': 'secret-value'},
  );
  // Output masks "apiToken" automatically without modifying caller metadata.

  logger.dispose();
}
```

For Dart VM native file outputs (`FileOutput`, `BufferedFileOutput`,
`RotatingFileOutput`), import `package:mz_core/logging_io.dart` in
VM-only entry points so browser builds never pull in `dart:io`:

```dart
import 'package:mz_core/logging_io.dart';

Future<void> configureNativeFileLogging(String path) async {
  final output = RotatingFileOutput(
    path,
    maxSizeBytes: 1024 * 1024,
    maxFiles: 5,
  );
  final logger = MZLogger(output: output);
  logger.info('Server started', metadata: {'port': 8080});
  await output.flush();
  await output.dispose();
  logger.dispose();
}
```

## Documentation & Examples

- [Getting Started](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/doc/getting_started.md)
  (`doc/getting_started.md`) — installation, barrel selection, and step-by-step
  pure-Dart walkthroughs.
- [Core Concepts](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/doc/core_concepts.md)
  (`doc/core_concepts.md`) — architecture, ownership contracts, event
  lifecycles, keyed notifications, scheduling, memoization, and bounded logging.
- [Troubleshooting](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/doc/troubleshooting.md)
  (`doc/troubleshooting.md`) — common pitfalls, lifecycle errors, backpressure,
  web/native splits, and diagnostics.
- [Runnable CLI Examples](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/example/README.md)
  (`example/README.md`) — 17 standalone pure-Dart programs verifying every
  subsystem end to end (`cd example && dart pub get && dart run bin/events_playground.dart`).

## Bundled AI Skills

`mz_core` ships two [Dart `skills` CLI](https://pub.dev/packages/skills)
bundles under `skills/` for AI coding agents:

- **[`mz-core`](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/skills/mz-core/SKILL.md)**
  — controllers, keyed/payload notifications, disposal scopes, instance and
  tag-based scheduling, memoization, structured logging, `logging_io.dart`, and
  collection extensions.
- **[`mz-core-events`](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/skills/mz-core-events/SKILL.md)**
  — `EventManager`, `BaseEvent`, tokens, retries, execution modes, batches,
  `EventLogger`, and undo/redo history.

Install them into your project with:

```sh
dart pub global activate skills
dart pub global run skills get
```

## Flutter Integration

`mz_core` stays 100% pure Dart. Controllers implement
`package:listen`'s `Listenable` and `ValueListenable` interfaces; Flutter
widget bindings and `Listenable` adapters live separately in `mz_core_flutter`.
