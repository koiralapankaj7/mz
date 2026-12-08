# `mz_core` Complete Public API Cheatsheet (2 Barrels)

## Barrel Map

| Barrel | Platform | Purpose |
|---|---|---|
| `package:mz_core/mz_core.dart` | VM + Web/WASM | Single unified web-safe entry point (0.00 KB tree-shaking overhead, zero Flutter, zero `dart:io`) |
| `package:mz_core/logging_io.dart` | Dart VM (`dart:io`) | Re-exports logging types + `FileOutput`, `BufferedFileOutput`, `RotatingFileOutput` |

## Modules Exported by `package:mz_core/mz_core.dart`

| Module | Exported Symbols |
|---|---|
| **Controllers & Notifications** | `Controller`, `ValueController`, `ValueState`, `Listenable`, `ValueListenable`, `NotificationCallback`, `KeyValueCallback`, `NotificationPredicate`, `NotificationErrorHandler` |
| **Disposal** | `DisposalScope`, `DisposalRegistration`, `ListenerSubscription`, `DisposalException`, `DisposalFailure` |
| **Scheduling** | `Debouncer`, `Throttler`, `scheduleEventTurn`, `DebouncerCallback`, `Debounceable` |
| **Memoization** | `MemoizationCache`, `Memoizer` |
| **Structured Logging** | `MZLogger`, `AsyncLogger`, `AsyncLogProcessing`, `MZLoggerX`, `LogLevel`, `LogEntry`, `LogGroup`, `LogOutput`, `ConsoleOutput`, `JsonOutput`, `MultiOutput`, `MultiOutputException`, `LogDestinationFailure`, `QueuedLogOutput`, `LogOverflowPolicy`, `LogQueueOverflow`, `LogFormatter`, `LogFormatterSymbols`, `LogSanitizer`, `LogSanitizationIssue`, `LogSanitizationException`, `LogFilter`, `LogObserver`, `LogErrorHandler`, `LogTurnCanceler`, `LogTurnScheduler` |
| **Events & Undo/Redo** | `EventManager`, `BaseEvent`, `OptimisticEvent`, `UndoableEvent`, `BatchEvent`, `EventBatchExecution`, `EventBatchFailure`, `EventToken`, `TokenCancellation`, `RetryPolicy`, `RetryBackoff`, `ExecutionMode` (`Sequential`, `Concurrent`, `Keyed`, `RateLimited`), `KeyConflictPolicy`, `OperationTracker`, `OperationStatus`, `OperationSnapshot`, `OverflowPolicy`, `QueueOverflowError`, `EventState` (`EventQueue`, `EventPause`, `EventStart`, `EventProgress`, `EventRetry`, `EventComplete`, `EventError`, `EventCancel`), `EventController`, `BaseError`, `BatchError`, `UndoRedoManager`, `UndoHistoryStore`, `HistoryEntry`, `PropertyStore`, `EventLogger` |
| **Extensions** | `IterableMZX`, `ListMZX`, `SetMZX`, `IntMZX`, `NumMZX`, `StringMZX`, `withSeparators` |

## Collection, Numeric & String Extensions (`mz_core.dart`)

- **`IterableMZX<T>`**: `toIndexedMap<V>(V Function(int index))`, `toMap<K, V>(MapEntry<K, V> Function(T))`, `firstWhereWithIndexOrNull(bool Function(T))`, `indexOf(Object? value, [int start = 0])`
- **`ListMZX<T>`**: `removeFirstWhere(bool Function(T))`, `removeFirstWhere1(bool Function(T))`, `replaceFirst(T? Function(T))`, `replaceAll(Iterable<T> items)`, `removeAll(Iterable<T> items, {bool firstOccurrences = true})` (O(N+M) bag compaction without touching unmodifiable storage on miss)
- **`SetMZX<T>`**: `removeAndReturn(T element)`
- **`IntMZX`**: `fillTo<T>(int index, T value)` (returns inclusive `Map<int, T>`)
- **`NumMZX`**: `toStringAsFixedFloor(int fractionDigits)` (validates `0..20` unconditionally)
- **`StringMZX`**: `toCapitalizedWords()` (handles camelCase, PascalCase, snake_case, kebab-case, acronyms, and astral Unicode surrogate pairs)
- **Top-level helper**: `withSeparators<T>(Iterable<T> source, T Function(int index) separator)` (returns a growable `List<T>` without mutating source)
