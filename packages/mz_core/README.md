<div align="center">

# mz_core

**Pure-Dart notifications, event queues, disposal scopes, scheduling, memoization, undo history, and structured logging — with zero Flutter dependencies.**

[![pub package](https://img.shields.io/pub/v/mz_core.svg)](https://pub.dev/packages/mz_core)
[![CI](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml/badge.svg)](https://github.com/koiralapankaj7/mz/actions/workflows/ci.yml)
[![codecov](https://codecov.io/gh/koiralapankaj7/mz/branch/main/graph/badge.svg?flag=mz_core)](https://codecov.io/gh/koiralapankaj7/mz)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)

![Pure Dart](https://img.shields.io/badge/100%25-Pure%20Dart-0175C2?logo=dart&logoColor=white)
![Web & WASM Safe](https://img.shields.io/badge/targets-VM%20%7C%20Web%20JS%20%7C%20WASM-blueviolet)
![Zero Flutter Deps](https://img.shields.io/badge/flutter%20deps-0-brightgreen)
![Coverage](https://img.shields.io/badge/coverage-96%25-brightgreen)

[Features](#features) • [Modules](#modules-at-a-glance) • [Installation](#installation) • [Quick Start](#quick-start) • [Recipes](#recipes) • [Public Barrels](#public-barrels) • [Docs & Examples](#documentation--examples) • [AI Skills](#bundled-ai-skills) • [Flutter Widgets](#flutter-widgets)

</div>

---

> **`mz_core`** is a lightweight, deterministic Dart foundation (`>=3.11.5 <4.0.0`) with only `listen` and `meta` as runtime dependencies. Everything in `package:mz_core/mz_core.dart` is 100% web- and WASM-safe (0.00 KB tree-shaking overhead, zero `dart:io` or Flutter leakage); native file log outputs live cleanly in `package:mz_core/logging_io.dart`.

## Platform Support

| Dart VM | Web JS | Web WASM | Android | iOS | macOS / Windows / Linux |
| :---: | :---: | :---: | :---: | :---: | :---: |
| ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>🔔 Lean, Type-Safe Notifications</strong><br />
      <code>Controller</code> delivers zero-allocation steady-state notifications (<code>addListener</code> / <code>listen</code>) with lazy side-table payload routing (<code>listenPayload</code>), keyed &amp; multi-key dispatch, and <code>predicate:</code> filtering.
    </td>
    <td width="50%" valign="top">
      <strong>🧹 Deterministic Disposal Scopes</strong><br />
      <code>DisposalScope</code> runs cleanups in reverse registration order (<code>dispose()</code> / <code>disposeSync()</code>) with idempotent unsubscribes and zero-leak lifecycle guarantees.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>⚙️ Priority, Keyed &amp; Optimistic Event Queues</strong><br />
      <code>EventManager</code> orchestrates sync/async <code>BaseEvent</code> &amp; <code>OptimisticEvent</code> queues with <code>Keyed</code> per-key concurrency (<code>queue</code>/<code>supersede</code>/<code>drop</code>), lazy <code>OperationTracker</code>, <code>RetryPolicy</code>, backpressure, batches (<code>BatchEvent</code>), and undo/redo (<code>UndoRedoManager</code>).
    </td>
    <td width="50%" valign="top">
      <strong>⏱️ Owner-Scoped &amp; Tagged Scheduling</strong><br />
      <code>Debouncer</code> and <code>Throttler</code> support both owner-scoped instances (<code>isPending</code>, <code>cancelPending()</code>, <code>dispose()</code>) and static string-tag coordination across call sites.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>💾 Bounded LRU Memoization</strong><br />
      <code>MemoizationCache</code> and <code>Memoizer</code> provide monotonic TTL expiration, bounded entry counts, and automatic in-flight async deduplication for concurrent callers.
    </td>
    <td width="50%" valign="top">
      <strong>📝 Structured, Sanitized Logging</strong><br />
      <code>MZLogger</code> &amp; <code>AsyncLogger</code> with recursive <code>LogSanitizer</code> secret masking, JSON/console outputs in <code>mz_core.dart</code>, and rotating native file outputs in <code>logging_io.dart</code>.
    </td>
  </tr>
</table>

## Modules at a Glance

| Module | Key APIs | When to Use |
| --- | --- | --- |
| **Controllers** | `Controller`, `ValueController`, `ValueState`, `MzListenable`, `MzValueListenable` | Lightweight reactive state & keyed notifications |
| **Disposal** | `DisposalScope`, `ListenerSubscription`, `DisposalRegistration`, `DisposalException` | Deterministic teardown of controllers, timers & listeners |
| **Events** | `EventManager`, `BaseEvent`, `OptimisticEvent`, `ExecutionMode` (`Sequential`, `Concurrent`, `Keyed`, `RateLimited`), `KeyConflictPolicy`, `OperationTracker`, `OperationStatus`, `OperationSnapshot`, `EventToken`, `RetryPolicy`, `BatchEvent`, `UndoableEvent`, `UndoRedoManager`, `EventLogger` | Queued, keyed & optimistic async workflows with retries, cancellation & undo |
| **Undo History** | `UndoHistoryStore`, `HistoryEntry` | Standalone bounded async undo/redo stack |
| **Scheduling** | `Debouncer`, `Throttler`, `scheduleEventTurn` | Rate-limiting search, scroll, save & resize handlers |
| **Memoization** | `MemoizationCache`, `Memoizer` | Caching expensive sync/async lookups with TTL & deduplication |
| **Logging** | `MZLogger`, `AsyncLogger`, `LogGroup`, `LogSanitizer`, `ConsoleOutput`, `JsonOutput`, `MultiOutput`, `QueuedLogOutput` | Structured, sanitized diagnostics across VM & Web |
| **Extensions** | `IterableMZX`, `ListMZX`, `SetMZX`, `IntMZX`, `NumMZX`, `StringMZX`, `withSeparators` | Ergonomic collection, number & string helpers |

## Installation

```sh
dart pub add mz_core
```

Or add it to your `pubspec.yaml`:

```yaml
dependencies:
  mz_core: ^3.0.0
```

## Quick Start

All snippets below are compiled and verified on Dart VM and Chrome in `test/readme_test.dart`:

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

## Recipes

<details>
<summary><strong>⚙️ EventManager, <code>enqueue()</code> &amp; <code>BaseEvent.listen()</code></strong></summary>

`EventManager()` is unlogged by default (pass an optional `EventLogger` for lifecycle history). `enqueue()` runs events through priority, concurrency, retry, and backpressure rules, and `BaseEvent.listen()` returns an idempotent unsubscribe callback.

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

</details>

<details>
<summary><strong>⚡ Keyed concurrency, <code>OptimisticEvent</code> &amp; <code>OperationTracker</code></strong></summary>

`ExecutionMode.keyed` runs distinct `BaseEvent.concurrencyKey` lanes in parallel while enforcing `KeyConflictPolicy` (`queue`, `supersede`, or `drop`) on the same key and letting keyless sync events (`concurrencyKey == null`) bypass in-flight keyed work with 0 Futures. `OptimisticEvent` shows its values at once, then sends them, and goes back to what the server holds when it refuses them. An `OptimisticLedger` keeps the record, so overlapping edits, late replies and retries end with the right value on screen. `manager.operations` is allocated lazily and supports O(1) per-key listeners (`addKeyListener`) plus `retryKey`, `retryAllFailed`, `cancelKey`, and `dismissKey`.

```dart
import 'dart:async';
import 'package:mz_core/mz_core.dart';

class SaveCellEvent extends OptimisticEvent<void, String, String> {
  SaveCellEvent(
    this.ledger,
    this.store,
    this.cellKey,
    this.nextValue,
    this.persist,
  );

  @override
  final OptimisticLedger<String, String> ledger;
  final Map<String, String> store;
  final String cellKey;
  final String nextValue;
  final Future<String> Function(String value) persist;

  @override
  Object get concurrencyKey => cellKey;

  @override
  Map<String, String> get values => {cellKey: nextValue};

  @override
  String read(String key) => store[key]!;

  @override
  void show(Map<String, String> values) => store.addAll(values);

  @override
  Future<String> commit(
    EventManager<void> manager,
    OptimisticWrite<String, String> write,
  ) => persist(nextValue);
}

Future<void> runKeyedOptimisticExample() async {
  final store = <String, String>{'A1': 'draft', 'B1': 'draft'};
  // The one record of what is being saved and what has failed.
  final ledger = OptimisticLedger<String, String>();
  final manager = EventManager<void>(
    mode: const ExecutionMode.keyed(
      maxConcurrency: 4,
      defaultConflict: KeyConflictPolicy.supersede,
    ),
  );
  final transitions = <OperationStatus>[];
  void onA1() => transitions.add(manager.operations.statusOf('A1').status);
  manager.operations.addKeyListener('A1', onA1);

  try {
    final saveA1 = manager.enqueue(
      SaveCellEvent(ledger, store, 'A1', 'final', (v) async => v),
    );
    final saveB1 = manager.enqueue(
      SaveCellEvent(ledger, store, 'B1', 'ready', (v) async => v),
    );
    // Optimistic writes are immediately visible before any await.
    assert(store['A1'] == 'final' && store['B1'] == 'ready');

    await Future.wait([
      Future<Object?>.value(saveA1),
      Future<Object?>.value(saveB1),
    ]);
    assert(manager.operations.statusOf('A1').status == OperationStatus.idle);
  } finally {
    manager.operations.removeKeyListener('A1', onA1);
    await manager.disposeAsync();
  }
}
```

</details>

<details>
<summary><strong>🔔 Type-safe keyed notifications with <code>Controller</code></strong></summary>

`Controller` separates plain void callbacks (`addListener` / `listen`) from payload-aware `(key, value)` callbacks (`addPayloadListener` / `listenPayload`), with single-key, multi-key, `predicate:` filtering, and per-notification deduplication.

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

</details>

<details>
<summary><strong>⏱️ Owner-scoped &amp; tagged scheduling (<code>Debouncer</code> &amp; <code>Throttler</code>)</strong></summary>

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

</details>

<details>
<summary><strong>💾 Bounded memoization with in-flight deduplication</strong></summary>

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

</details>

<details>
<summary><strong>📝 Structured logging (Web-safe &amp; Native file outputs)</strong></summary>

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

For Dart VM file outputs (`FileOutput`, `BufferedFileOutput`, `RotatingFileOutput`), import `package:mz_core/logging_io.dart` in VM-only entry points so browser builds never pull in `dart:io`:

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

</details>

## Public Barrels

| Import | Platforms | Capabilities |
| --- | --- | --- |
| `package:mz_core/mz_core.dart` | VM, Web JS, WASM | Unified web-safe entry point (0.00 KB tree-shaking overhead, zero Flutter, zero `dart:io`) |
| `package:mz_core/logging_io.dart` | Dart VM (`dart:io`) | Native file log outputs (`FileOutput`, `BufferedFileOutput`, `RotatingFileOutput`), re-exporting logging types |

## Documentation & Examples

| Guide | Description |
| --- | --- |
| [**Getting Started**](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/doc/getting_started.md) | Installation, barrel selection, and step-by-step pure-Dart walkthroughs |
| [**Core Concepts**](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/doc/core_concepts.md) | Architecture, ownership contracts, event lifecycles, keyed notifications, scheduling, memoization, and logging |
| [**Troubleshooting**](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/doc/troubleshooting.md) | Common pitfalls, lifecycle errors, backpressure, web/native splits, and diagnostics |
| [**Runnable CLI Examples**](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/example/README.md) | 18 standalone pure-Dart programs verifying every subsystem (`cd example && dart pub get && dart run bin/keyed_optimistic_events.dart`) |

## Bundled AI Skills

`mz_core` ships two [Dart `skills` CLI](https://pub.dev/packages/skills) bundles under `skills/` for AI coding agents:

| Skill | Covers |
| --- | --- |
| [**`mz-core`**](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/skills/mz-core/SKILL.md) | Controllers, keyed/payload notifications, disposal scopes, scheduling, memoization, structured logging, `logging_io.dart`, and extensions |
| [**`mz-core-events`**](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/skills/mz-core-events/SKILL.md) | `EventManager`, `BaseEvent`, `OptimisticEvent`, `Keyed` concurrency, `OperationTracker`, tokens, retries, batches, `EventLogger`, and undo/redo history |

```sh
dart pub global activate skills
dart pub global run skills get
```

## Flutter Widgets

`mz_core` has no Flutter dependency, so its controllers implement the `Listenable` and `ValueListenable` of `package:listen` (exported as `MzListenable` and `MzValueListenable`), which are other types than Flutter's. To give a `ValueController` to `ListenableBuilder`, `ValueListenableBuilder` or any other widget that listens, add this class to your app:

```dart
import 'package:flutter/foundation.dart';
import 'package:mz_core/mz_core.dart';

/// Lets Flutter listen to [source], which its owner disposes.
class FlutterValueListenable<T> implements ValueListenable<T> {
  const FlutterValueListenable(this.source);
  final MzValueListenable<T> source;

  @override
  T get value => source.value;
  @override
  void addListener(VoidCallback listener) => source.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => source.removeListener(listener);
}
```

It holds nothing of its own, so it can be made in `build` and needs no `dispose`: `ValueListenableBuilder(valueListenable: FlutterValueListenable(counter), ...)`. For a `Controller` without a value, implement `Listenable` and leave `value` out. [collection_view](https://pub.dev/packages/collection_view) exports both as `FlutterValueListenableAdapter` and `FlutterListenableAdapter`.

## MZ Ecosystem

`mz_core` is the L0 foundation of the [MZ Packages](https://github.com/koiralapankaj7/mz) monorepo:

| Package | Role |
| --- | --- |
| [**mz_collection**](https://pub.dev/packages/mz_collection) | Pure-Dart collection state management (filter, sort, group, tree, selection, pagination) |
| [**mz_slivers**](https://pub.dev/packages/mz_slivers) | One lazy sliver for lists, grids, masonry, and nested pinned sections |
| [**mz_table**](https://pub.dev/packages/mz_table) | Virtualized enterprise data table (`MzTable` & `MzSliverTable`) |
| [**mz_lints**](https://pub.dev/packages/mz_lints) | Custom Dart lint rules for Flutter apps |

## License

MIT — see [LICENSE](https://github.com/koiralapankaj7/mz/blob/main/packages/mz_core/LICENSE).
