# Changelog

## 3.0.0

### Breaking changes

**Events**

- `EventManager` is no longer a `Controller`. It never notified its listeners.
  Listen to `manager.operations`, to an event (`BaseEvent.listen`) or to the
  manager's `EventLogger`.
- An event failure that nobody received is reported once to the new
  `BaseError.onError`, which prints it (`BaseError.presentError`) unless you
  replace it, as `FlutterError.onError` does. It no longer surfaces as an
  uncaught zone error. The dartdoc of `BaseError.onError` lists what counts as
  receiving a failure.
- A canceled or timed out event no longer holds back the next event of its key or
  queue until its action ends, and `maxConcurrency` does not count it. Dart cannot
  abort the action, so it can run beside the next one;
  `EventManager.physicalActionCount` counts it until it ends. This was what
  `releaseSlotOnTimeout` and `releaseSlotOnCancel` asked for: remove them.
- `UndoRedoManager.undo` and `redo` no longer fail while events run. They wait for
  the undoable events that were added before them and for the undos and redos
  before them, and undoable events that are added later wait for them, also in a
  batch. Other events go on, but in a `Sequential` queue, and for the same key of
  a `Keyed` one, what was added after a waiting event keeps its place behind it.
  An undoable event must not await an undo. This was what
  `UndoRedoManager(queueOperations: true)` asked for: remove it.
- What a `BatchEvent` has done is one step to undo, also when it failed or was
  canceled half-way, not one step per event.
- The events of a `BatchEvent` run as they would on their own. Canceling one of
  them, or its token, ends it with the result `null`, and one that already runs in
  a manager is waited for, not run twice. They end with their batch: canceled when
  it is canceled or times out, and when it fails before they started. A batch that
  its `retryPolicy` runs again leaves out what has succeeded, and
  `BatchError.onRetry` leaves out what was canceled too. `BatchEvent.buildAction`
  throws outside of a manager.
- A `RateLimited` manager counts the events of the last `window` at any moment. It
  used to count from fixed starting points, so twice as many could run around one
  of them.
- `OptimisticEvent<T>` is now `OptimisticEvent<T, K, V>` and keeps its values in an
  `OptimisticLedger<K, V>`, which all events that write the same values share. What
  an event shows after a failure, a timeout or a cancel is the value the server is
  known to hold, and no longer a copy the event made before, so an older save that
  fails late does not undo a newer one. Saves of one `scopeOf`, such as the cells of
  a row, go out one after the other, in every `ExecutionMode` and whatever their
  priority. A reply that arrives after a timeout or a cancel still counts. When
  `show` throws for the values of an event, nothing is sent and the event fails as
  when its call does. Refused values that an event keeps on screen go back when its
  operation is dismissed (`OperationTracker.dismissKey`), and the operation is
  failed again when its retry is canceled. To migrate:

  | Before | Now |
  |---|---|
  | `applyOptimistic(manager)` | `values`, `read(key)` and `show(values)` |
  | `commit(manager)` | `commit(manager, write)`: send `write.values` |
  | `rollback(manager, snapshot, error)` | `show(values)`, which gets the values to go back to, and `onFailed(manager, error)`; override `showRefused` to tell these calls of `show` apart |
  | writing the reply in `onConfirmed` | `returned(result)` |
  | `isOptimisticApplied`, `isSuperseded` | the records of the `ledger` |
  | `copyOptimisticStateTo(clone)` in `cloneForRetry` | nothing: a clone goes on with the write by itself |

**State and listeners**

- `Controller.notifyListeners` has no `debugKey` any more, and the classes of
  `EventState` are final.
- `mz_core.dart` exports `MzListenable` and `MzValueListenable`, no longer
  `Listenable` and `ValueListenable`, which collided with the classes of Flutter.
  The README shows how a Flutter widget listens to a controller.

**Logging**

- `LogSanitizer` masks every key that contains the name of a secret
  (`userPassword`, `x-api-key`), also in `key=value`, `key: value` and JSON text
  inside messages, with a mask of a fixed length. Pass `sensitiveFields` to replace
  the names; `LogSanitizer.defaultSensitiveFields` holds the default ones.
- `JsonOutput` writes no colors unless you pass `colorize: true`, so that its
  default output is valid JSON.
- `EventLogTracking.completeTrackedEventGroup` returns whether the output wrote the
  group. `MZLogger.completeGroup` and `logEntry` return `false` as well when the
  output fails.

### Added

- `OptimisticLedger`, the record of values shown before the server has stored them:
  what to show and what to mark as saving or failed, whatever order the replies
  arrive in. `onSettled` tells what became of each value: stored, or refused or
  given up under a newer one or as what the server holds already, and refused after
  all when the answer to one that was given up comes late. `rename` is for a ledger
  whose keys get other names while writes are under way; with `scopes` it costs the
  values of those scopes only.
- `BaseEvent.keylessLane`: an event without a key waits for the earlier events of its
  lane only, not for every other event without a key.
- `EventManager.detachLedger`: detaches active, queued, and future
  `OptimisticEvent`s of an `OptimisticLedger` from `operations` and frees their
  public `concurrencyKey` lanes while keeping those saves running in their
  original order, retry policy, timeouts, pauses, cancellations, and
  cross-event waits.
- `OperationTracker.changeLedger`, for an application that writes to the ledger of
  its events by itself: the operations of its failed saves stay in step with it.
- `LogOutput.isBuffered`. An event failure that only reached a buffered output
  (queued or file) or a logger with `AsyncLogProcessing` also goes to
  `BaseError.onError`, because it can still be lost there.
- `BaseError.toJson()`.
- `MZLogger` has two new methods for subclasses: `hasOpenLogGroup` and
  `endLogGroup`, which ends the group of an event in place of `completeGroup`.
- `EventLogger` takes `onError`.
- `retryDelay` and `droppedCount` of `BufferedFileOutput` and
  `RotatingFileOutput`: how long to wait before a failed write is tried again, and
  how many entries were given up.

### Changed

**Events**

- An event added with `onDone` starts as fast as one without: two to three times as
  fast as before when its action is synchronous.
- Thousands of listeners on a controller, queued events with a priority and keyed
  events are added and removed without a walk through all others.
- The key of an event (`concurrencyKey`) is read once, as the event is accepted.
  So is the priority of queued work (`EventQueueWork.priority`).
- A long queue of events with one busy key takes time in proportion to its events:
  10,000 of them ran in 23 seconds, now in 0.1.
- An event of a batch that never started counts as failed when the batch fails. A
  batch inside a batch goes on where it stopped when the outer one runs again, and a
  save that was stored after its timeout is not sent once more.
- Listeners of `EventManager.operations` hear of an event once it has its place, so
  what they add cannot get between the events of a batch.

**Logging**

- `LogSanitizer` also masks
  - the value of an option in a printed list of arguments (`[login, --password, x]`),
    the value of a name behind an option or `Bearer` (`Bearer token: x`), and what an
    option reads from the input (`--password-stdin <<< x`, `<<EOF`) or from `<(…)`,
  - values of names such as `password?`, `{{password}}` and `password (bob, admin)`,
    and of names behind an escaped line break (`"ok\npin: x"`),
  - values joined from several strings, strings in triple quotes, quoted values with a
    doubled quote in them that go on over several lines, and what a shell command
    inside a value holds over several lines (`PASSWORD=$(cat <<EOF`),
  - YAML blocks and lists, the whole value behind a YAML tag or anchor, and what
    stands below a YAML comment, tag or anchor or below a line such as
    `token at 10:41:07:`.

  In JSON inside a JSON string it masks the value only. An IPv6 address in a URL and a
  position in a source file (`token.dart:12:5`) stay readable beside a sensitive name.
  Its work grows with the length of the text only, whatever the text holds.
- `QueuedLogOutput` and the file outputs write an entry as soon as their destination
  is free, and a `fatal` one at once; what arrives meanwhile is the next batch. Pass
  `flushInterval` to wait for larger batches. A destination that fails for a while is
  tried again by itself, with growing pauses of up to 30 seconds, and `onError` hears
  of every failed try. While a file cannot be written, its output keeps the newest
  10,000 entries. `retryDelay: null` waits for the next flush instead.
- An entry is written whatever its values are: errors, dates, enums, infinite numbers,
  objects that contain themselves, and values whose `toString` or `toJson` throws.
  Such a value also no longer fails the event that logs it.
- Text output holds the name, the id and the metadata of an entry.
- An error in a `filter`, an `observer` or an output of a logger goes to its `onError`,
  not to the code that logs.
- An `EventLogger` with `AsyncLogProcessing` writes each event with all its entries,
  also a delayed one, and `close()` completes when all that was accepted is written. An
  entry that arrives after its group has expired is written without the group.
- `RotatingFileOutput` creates the folders of its file.

### Fixed

- `UndoRedoManager` no longer copies the entire undo stack on every
  `UndoableEvent` run, `ListMZX.replaceAll` runs in O(N + M) via `HashMap`, and
  `EventManager.addEventStream` avoids wrapping synchronous event results in
  extra `Future.value` allocations.
- An `OptimisticEvent` that was canceled as its batch failed: trying the batch again
  wrote its values over what later events had stored.
- An operation that stayed failed, with nothing left to dismiss or to try again, when
  another event had taken the place of its refused value. Dismissing it dropped the
  refused value of an earlier event too, and left the value of one under way hidden.
- `OptimisticLedger.onSettled` is told again when a value that timed out under a
  newer one is refused after all, and `OptimisticEvent.showRefused` is called for a
  late refusal.
- `UndoableEvent.captureState` ran again on a retry of an event, after its failed
  attempt can have changed the state: when it is retried by hand, by its batch, and on
  the first retry in a manager without an undo history.
- An undoable event that is added again while it is on the undo stack keeps the state
  it captured first.
- `undo()` and `redo()` complete with their count also when
  `UndoHistoryStore.onChanged` throws.
- A resumed event of a `Concurrent` or `Keyed` manager did not start before another
  running event ended.
- An operation that is canceled as it starts no longer runs.
- The operation of a retry that a full queue drops stays failed, so that it can be
  tried again.
- Event handlers (`onDone`, `onError`) did not run when a listener of the event or its
  logger threw.
- Event failures were lost when the logger was disabled, filtered them out or failed
  itself, when the event had a key, or when the log was sanitized.
- `LogSanitizer.sanitizeJson` keeps every entry when masked keys are the same.
- `MemoizationCache` and `Memoizer` keep the last good value when a refresh fails, also
  when several of them overlap.

## 2.1.0

- **Keyed execution mode (`Keyed` / `ExecutionMode.keyed`) & `KeyConflictPolicy`**:
  - Added `KeyConflictPolicy` (`queue`, `supersede`, `drop`), `Keyed` execution mode
    (`maxConcurrency`, `defaultConflict`, `allowKeylessSyncBypass`), and optional
    `BaseEvent.concurrencyKey`, `BaseEvent.conflictPolicy`, and
    `BaseEvent.cloneForRetry()` hooks.
  - Distinct keys run concurrently up to `maxConcurrency` while same-key
    conflicts obey `queue` (FIFO per key), `supersede` (cancel active & queued
    attempts and run the latest immediately), or `drop`.
  - Keyless synchronous events (`concurrencyKey == null`) bypass in-flight keyed
    work on the zero-Future fast path when `allowKeylessSyncBypass` is enabled.
  - Synchronous `UndoableEvent`s now run on the zero-Future fast-sync path when
    idle while preserving `UndoRedoManager` recording and merging.
- **Lazy per-key reactive `OperationTracker<T>` (`EventManager.operations`)**:
  - Added `OperationStatus`, immutable `OperationSnapshot`, and
    `OperationTracker<T>` implementing `Listenable` with O(1) scoped per-key
    subscriptions (`addKeyListener` / `removeKeyListener`), `statusOf`,
    `isKeyBusy`, `hasErrorFor`, `activeKeys`, `failedOperations`, `hasActive`,
    `hasFailed`, and recovery helpers (`retryKey`, `retryAllFailed`,
    `cancelKey`, `dismissKey`).
  - Zero allocation when unused: only allocated when `EventManager.operations`
    is accessed or a keyed event runs.
- **First-class `OptimisticEvent<T>`**:
  - Added `OptimisticEvent<T>` (`applyOptimistic`, `commit`, `onConfirmed`,
    `rollback`, `isOptimisticApplied`, `copyOptimisticStateTo`) with synchronous
    0-Future completion for sync commits, retry-safe `applyOptimistic` guarding,
    and supersede-safe confirmation/rollback semantics.

## 2.0.0

Major pure-Dart rewrite of `mz_core` — a 100% pure-Dart foundation library
with zero Flutter dependencies (`Dart >=3.11.5 <4.0.0`, VM and Web/WASM safe).

### Architecture & 2-Barrel Public Surface

- **`package:mz_core/mz_core.dart`** — single unified web-safe
  entry point (0.00 KB tree-shaking overhead, zero Flutter, zero `dart:io`)
  exporting all pure-Dart modules:
  - **Controllers & notifications**: lean type-safe keyed `Controller` (mixin
    class implementing `package:listen`'s `Listenable` with `addListener`,
    `addPayloadListener`, `listen`, `listenPayload`, single and multi-key
    `Iterable` notifications, `predicate:` filtering, and re-entrant snapshot
    safety), `ValueController<T>` (`ValueListenable<T>`, `addValueListener`,
    `update`, `previousValue`), and standalone `ValueState<T>`.
  - **Lifecycle disposal**: `DisposalScope` (`add`, `listen`, `subscribe`,
    async `dispose`, synchronous `disposeSync`), `ListenerSubscription`,
    `DisposalRegistration`, and `DisposalException`.
  - **Event engine**: priority `EventManager<T>` (unlogged by default,
    `enqueue`, `Sequential` / `Concurrent` / `RateLimited` execution modes,
    backpressure `maxQueueSize` + `OverflowPolicy`, `EventToken`
    pause/resume/cancel, `RetryPolicy` with constant/linear/exponential
    backoff, progress reporting, `BatchEvent`, `EventBatchExecution`,
    `UndoableEvent`, `UndoRedoManager`, and bounded `EventLogger`).
  - **Undo history**: standalone bounded asynchronous `UndoHistoryStore<E>` and
    `HistoryEntry<E>`.
  - **Scheduling**: static tag-based and owner-scoped instance `Debouncer`
    (sync + typed async, `isPending`, `cancelPending()`, `dispose()`), static
    and instance `Throttler` (leading/trailing interval enforcement), and
    cancellable `scheduleEventTurn`.
  - **Memoization**: owner-scoped bounded LRU `MemoizationCache<K, V>` with
    in-flight deduplication and monotonic TTL clock injection, plus
    legacy-compatible tagged `Memoizer`.
  - **Structured logging**: `MZLogger`, bounded-queue `AsyncLogger`,
    `MZLoggerX` (`trace`..`fatal` with `metadata:`), `LogGroup`,
    `LogFormatter`, bounded iterative `LogSanitizer`, `ConsoleOutput`,
    `JsonOutput`, `MultiOutput`, and event-loop-yielding `QueuedLogOutput`
    (clean source filenames `controllers.dart` and `logger.dart`).
  - **General Dart extensions**: `IterableMZX`, `ListMZX`, `SetMZX`, `IntMZX`,
    `NumMZX`, and `StringMZX` helpers.
- **`package:mz_core/logging_io.dart`** — Dart VM (`dart:io`) file
  outputs (`FileOutput`, `BufferedFileOutput`, `RotatingFileOutput`),
  re-exporting logging types while keeping `mz_core.dart` strictly
  web-safe.

### Hardening & Reliability

- **Configured updates & versioning**: added `Controller.changeVersion`,
  `isConfiguring`, and `applyConfigured` so configured writes advance version
  counters without notifying listeners.
- **Re-entrancy & disposal guarantees**: guarded equality-driven nested updates
  in `ValueController` and `EventStateStore`; isolated `DisposalScope`
  completion bookkeeping from zone callback hooks while preserving
  reverse-order cleanup and ordered error aggregation.
- **Hot-path performance (AOT)**: consolidated `controllers.dart` (`-798` LOC),
  `memoization_cache.dart` (`-491` LOC), and `event_*.dart` (`-383` LOC)
  (`-1,672` lib LOC, 0 public API drift); zero-allocation fast paths in
  `Controller` (`controller_global_1` `7.8 ns/op`, `controller_keyed_1000_1`
  `13.7 ns/op`, `controller_keyed_1000_multi4` `173.3 ns/op`,
  `value_controller_notify` `8.4 ns/op`), lazy sync execution path in
  `EventManager` (`152.0 ns/op` unlogged, `436.5 ns/op` logged, `423.2 ns/op`
  async), intrusive doubly-linked LRU `MemoizationCache` (`9.6 ns/op` hit,
  `21.9 ns/op` TTL hit, `144.4 ns/op` miss+evict), microtask-coalesced timer
  arming in `Debouncer` (`3.8 ns/op` instance retrigger) and `Throttler`
  (`1.9 ns/op` instance coalesce), direct-buffer ASCII `JsonOutput`
  (`220.2 ns/op`) and `ConsoleOutput` (`126.0 ns/op`), and fast-path
  `DisposalScope` (`89.0 ns/op`) and `UndoHistoryStore` (`94.7 ns/op`).
- **Event engine correctness**: prevented duplicate live admission across
  managers; enforced reservation-aware queue capacity bounds; tracked physical
  action settlement across timeouts, logical cancellation, concurrent batches,
  and `disposeAsync()`; held paused retry waits until resumed; removed legacy
  single-listener `EventToken.listener` and `EventComplete.refreshed`; made
  `EventManager()` unlogged by default; returned idempotent unsubscribe
  callbacks from `BaseEvent.listen()`.
- **Logging & sanitization bounds**: enforced `sampleRate` in `(0, 1]` and
  positive formatter widths in release builds; added `maxActiveGroups`,
  `maxBufferedEntries`, and `maxEntriesPerGroup` limits; bounded iterative
  `LogSanitizer` traversal (`maxDepth`, `maxNodes`, `maxStringCodeUnits`,
  `maxTotalCodeUnits`) with typed `LogSanitizationException`; renamed logger
  types to `MZLogger` / `MZLoggerX` with `metadata:` parameter; guarded Dart2JS
  non-finite `double` (`±Infinity`) in `JsonOutput` / `_AsciiJsonWriter`
  integer branches so `JsonUnsupportedObjectError` is always thrown consistently
  on VM and Web.
- **Adversarial multi-runtime QA hardening (VM, Chrome Dart2JS & Chrome
  Dart2WASM)**: completed 20 adversarial QA passes (0 P0 across 8 consecutive
  passes); fixed Chrome Dart2WASM `ValueController` and `EventAdmission` edge
  cases and Dart2JS `_AsciiJsonWriter` / `JsLinkedHashMap` compatibility;
  refactored `Controller` keyed re-entrancy to a unified FIFO `_keyedOpDepth`
  queue (removing 1,106 lines); and eliminated `MZLogger.group` and
  `EventAdmission` timer leaks across disposal/disable transitions.
- **Examples, coverage, web/native boundary & bundled AI skills**: added
  unified interactive + `--qa` playground (`example/bin/playground.dart`,
  390/390 checks across 10 scenarios) and `example/example.dart`; verified
  **1,317** VM (+ **23** perf), **1,288** Chrome Dart2JS, **1,288** Chrome
  Dart2WASM, and **380** `mz_core_flutter` tests passing (0 failed, 0 hangs)
  with **95.94%** VM line coverage (`6,049 / 6,305` lines across 23 files, 8/23
  at 100%, `controllers.dart` at 99.53%); verified zero `dart:io` or Flutter
  imports in `mz_core.dart` (0.00 KB tree-shaking overhead across Dart VM,
  JS, and WASM); and bundled consumer AI guidance under
  `skills/mz-core` and `skills/mz-core-events`.

## [1.4.0] - 2026-02-06

### Changed in 1.4.0

#### ControllerBuilder - Simplified Builder Signature

- Removed redundant `controller` parameter from builder callback
- Builder now uses `WidgetBuilder` typedef: `builder: (context) => ...`
- Controller is already available via the widget's `controller` property

**Before:**

```dart
ControllerBuilder<MyController>(
  controller: myController,
  builder: (context, controller) => Text('${controller.value}'),
);
```

**After:**

```dart
ControllerBuilder<MyController>(
  controller: myController,
  builder: (context) => Text('${myController.value}'),
);
```

#### ControllerProvider - Optimized with Dual-Widget Pattern

- Default constructor now uses `StatelessWidget` (lightweight, no lifecycle management)
- New `autoDispose` static method for lifecycle management using `StatefulWidget`
- Follows ownership principle: "I created it, I dispose it"

**Simple provision (no dispose):**

```dart
// Uses StatelessWidget - minimal overhead
ControllerProvider<MyController>(
  controller: existingController,
  child: MyApp(),
);
```

**Auto-dispose (creates + disposes):**

```dart
// Uses StatefulWidget - manages lifecycle
ControllerProvider.autoDispose<MyController>(
  create: (context) => MyController(),
  child: MyApp(),
);
```

### Improved in 1.4.0

- `Controller.maybeOfType` now uses `getInheritedWidgetOfExactType` for `listen: false` case, which is more efficient than `findAncestorStateOfType`

## [Unreleased]

### Changed

- Migrated to monorepo structure at [koiralapankaj7/mz](https://github.com/koiralapankaj7/mz)

## [1.3.2] - 2026-02-06

### Fixed in 1.3.2

- Fix `LogFormatter.detectTerminalWidth()` and `LogFormatter.detectColorSupport()` to catch `UnsupportedError` on web platforms by using `on Object catch` instead of `on Exception catch`

## [1.3.1] - 2026-02-05

### Fixed in 1.3.1

- Export `event_manager.dart` which was missing from the public API

## [1.3.0] - 2026-01-14

### Added in 1.3.0

#### EventManager - High-Performance Event Queue System

A comprehensive event queue system for Flutter applications that combines features typically requiring 5-6 separate packages into a unified solution.

**Core Features:**

- `EventManager<T>` - type-safe event queue with configurable execution modes
- `Event<T>` - base class for defining events with optional timeout, retry, and progress support
- `UndoableEvent<T>` - events with automatic undo/redo capability
- `BatchEvent<T>` - process multiple events as a single unit

**Execution Modes:**

- `ExecutionMode.sequential` - process events one at a time (default)
- `ExecutionMode.concurrent(maxConcurrency)` - parallel processing with concurrency limit
- `ExecutionMode.rateLimited(limit, window)` - rate-limited processing

**Event Lifecycle:**

- `EventPending` → `EventRunning` → `EventComplete`/`EventError`/`EventCancel`
- Automatic retry with configurable backoff strategies (exponential, linear, constant)
- Token-based cancellation for groups of related events
- Real-time progress reporting during execution

**Backpressure Control:**

- Configurable `maxQueueSize` to prevent memory issues
- `OverflowPolicy.dropNewest` - reject new events when queue is full
- `OverflowPolicy.dropOldest` - remove oldest events to make room
- `OverflowPolicy.error` - throw exception when queue is full

**Undo/Redo Support:**

- Full undo/redo stack with `undo()` and `redo()` methods
- Event merging for combining related operations
- `canUndo` and `canRedo` getters for UI state

**Logging Integration:**

- Built-in `EventLogger` with colored output
- Configurable log levels (none, error, warning, info, debug)
- Full event lifecycle logging for debugging

**Example:**

```dart
final manager = EventManager<String>();

// Define an event
class FetchUserEvent extends Event<String> {
  final String userId;
  FetchUserEvent(this.userId);

  @override
  Future<String> execute(EventContext context) async {
    final user = await api.fetchUser(userId);
    return user.name;
  }
}

// Listen to events
manager.stream.listen((state) {
  switch (state) {
    case EventComplete(:final data): print('Got: $data');
    case EventError(:final error): print('Error: $error');
    case EventCancel(:final reason): print('Cancelled: $reason');
  }
});

// Add events
manager.add(FetchUserEvent('123'));
```

## [1.2.0] - 2026-01-09

### Added in 1.2.0

#### Memoization Utilities

- `Memoizer` static class for tag-based caching of async results (consistent with `Debouncer` API)
  - `Memoizer.run(tag, computation)` - cache async results by tag
  - `Memoizer.getValue(tag)` / `hasValue(tag)` / `isPending(tag)` - check cache state
  - `Memoizer.clear(tag)` / `clearAll()` - invalidate cache
  - TTL (time-to-live) support for automatic cache expiration
  - In-flight request deduplication using `Completer` (concurrent calls share the same computation)
  - `forceRefresh` parameter to bypass cache
  - Dynamic tags for key-based caching: `Memoizer.run('product-$id', ...)`

#### Debouncer Async API

- `Debouncer.debounceAsync<S, T>()` for typed async debouncing with return values
- `Debouncer.fireAsync<S, T>()` for immediate execution of async debounced functions
- Merged functionality from AdvanceDebouncer into Debouncer

#### Controller Lookup Enhancements

- `listen` parameter added to `Controller.ofType()` and `Controller.maybeOfType()`
  - `listen: true` (default) - widget rebuilds when controller is replaced
  - `listen: false` - use in callbacks (`onPressed`, `onTap`) to avoid unnecessary rebuilds
  - Follows the same pattern as `Provider.of(context, listen: false)`

### Removed in 1.2.0

- **AdvanceDebouncer** class removed - use `Debouncer.debounceAsync()` instead
- **`batch()` method** removed from Controller - batch updates feature removed

### Changed in 1.2.0

- `Debouncer.cancel()`, `cancelAll()`, `count()`, `isActive()` now handle both sync and async operations
- Renamed `simple_logger.dart` to `logger.dart` for better naming consistency
- Renamed `controller_watcher.dart` to `watcher.dart` for brevity

## [1.1.0] - 2026-01-06

### Added

#### Controller Extensions

- `derive()` method on `Controller` for creating derived `ValueController` instances
  - Automatically updates when source controller changes
  - `distinct` parameter to control notification behavior (default: true)
  - `autoDispose` parameter for automatic cleanup when listeners are removed (default: true)
  - Safe to use with `ValueListenableBuilder` - auto-cleans up on widget unmount

#### ListenableNum Improvements

- `ListenableNum` class for observable numeric values with arithmetic operations
- Arithmetic operators (`+`, `-`, `*`, `/`, `~/`, `%`, unary `-`) now return the computed value `T` for easier chaining

### Changed

#### Controller Extension Renaming

- Renamed `ControllerWatchSimpleExtension` to `ControllerMZX` for consistency
- Improved documentation for `watch()`, `select()`, and `derive()` methods with `{@tool snippet}` directives

#### Listenables

- Renamed `listenable_iterables.dart` to `listenables.dart` for better naming
- Enhanced `ValueController` documentation with Flutter SDK standard patterns

## [1.0.0] - 2026-01-06

### Changed in 1.0.0

#### BREAKING CHANGE: Renamed `EasyDebounce` to `Debouncer`

- `EasyDebounce` class renamed to `Debouncer` for better naming consistency with `AdvanceDebouncer` and `Throttler`
- `EasyDebouncerCallback` typedef renamed to `DebouncerCallback`
- All documentation and examples updated to use new naming

#### Migration Guide

Replace all occurrences of `EasyDebounce` with `Debouncer` in your code:

```dart
// Before (v0.0.1)
EasyDebounce.debounce('tag', duration, callback);
EasyDebounce.cancel('tag');
EasyDebounce.cancelAll();

// After (v1.0.0)
Debouncer.debounce('tag', duration, callback);
Debouncer.cancel('tag');
Debouncer.cancelAll();
```

## [0.0.1] - 2025-01-05

### Added in 0.0.1

#### State Management

- `Controller` mixin for type-safe state management with automatic lifecycle handling
- `ControllerBuilder` widget for reactive UI updates
- `ControllerProvider` widget for dependency injection
- `.watch()` extension on `Controller` for simplified widget rebuilds
- Key-based selective notifications for granular UI updates
- Priority listeners for ordered notification execution
- Predicate-based filtering for conditional notifications

#### Auto-Disposal

- `AutoDispose` mixin for automatic resource cleanup
- LIFO (last-in-first-out) cleanup order
- Support for Stream, Timer, and custom resource disposal

#### Observable Collections

- `ListenableList<T>` - observable list with full `List` API
- `ListenableSet<T>` - observable set with full `Set` API
- Automatic listener notification on collection modifications
- Direct replacement for standard Dart collections

#### Structured Logging

- `SimpleLogger` with six severity levels (trace, debug, info, warning, error, fatal)
- Log groups for organizing related entries
- Multiple output formats: Console, File, JSON, Rotating files
- Customizable log formatting with color support
- Sampling and filtering capabilities
- Minimum level controls for production filtering

#### Rate Limiting

- `Debouncer` for simple debouncing (search-as-you-type)
- `Throttler` for limiting execution frequency (scroll events, button presses)
- `AdvanceDebouncer` for type-safe async debouncing with cancellation
- Configurable durations and immediate execution options

#### Extension Methods

- `IterableMZX`: `toMap()`, `toIndexedMap()`, `firstWhereWithIndexOrNull()`, and more
- `ListMZX`: `removeFirstWhere()`, `removeLastWhere()`, `swap()`
- `SetMZX`: `toggle()`, `replaceAll()`
- `StringMZX`: `toCapitalizedWords()`, `toCamelCase()`, `toSnakeCase()`, `isValidEmail()`
- `IntMZX`: `isEven`, `isOdd`, `isBetween()`
- `NumMZX`: `clampToInt()`, `roundToPlaces()`
- `WidgetMZX`: `padding()`, `center()`, `expanded()`, `visible()`

#### Documentation

- Comprehensive README with quick start guide
- Getting Started guide with step-by-step integration
- Core Concepts documentation explaining architecture
- Troubleshooting guide for common issues
- Full API documentation with examples
- Contributing guidelines

#### Example App

- Interactive demos for all features
- State management examples with multiple controllers
- Logging system with multiple output formats
- Rate limiting demonstrations
- Observable collections examples
- Extension method showcases

### Infrastructure

- 100% test coverage with unit and widget tests
- Very Good Analysis lint rules compliance
- BSD-3-Clause License
- GitHub repository and issue tracker
- pub.dev integration

[1.4.0]: https://github.com/koiralapankaj7/mz/releases/tag/mz_core-v1.4.0
[1.3.2]: https://github.com/koiralapankaj7/mz_core/releases/tag/v1.3.2
[1.3.1]: https://github.com/koiralapankaj7/mz_core/releases/tag/v1.3.1
[1.3.0]: https://github.com/koiralapankaj7/mz_core/releases/tag/v1.3.0
[1.2.0]: https://github.com/koiralapankaj7/mz_core/releases/tag/v1.2.0
[1.1.0]: https://github.com/koiralapankaj7/mz_core/releases/tag/v1.1.0
[1.0.0]: https://github.com/koiralapankaj7/mz_core/releases/tag/v1.0.0
[0.0.1]: https://github.com/koiralapankaj7/mz_core/releases/tag/v0.0.1
