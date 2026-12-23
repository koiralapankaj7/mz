# mz_core examples

Standalone pure-Dart programs; no Flutter SDK required. Run `dart pub get`,
then run any program below.

## Highlights

- **Interactive + Automated QA Playground (`bin/playground.dart`)** — Covers
  100% of `mz_core`'s public API (`mz_core.dart` + `logging_io.dart`)
  across 10 scenarios:
  - Interactive menu (pick scenario `1..10`, `a` for all, `q` to quit):
    ```bash
    dart run bin/playground.dart
    ```
  - Automated QA sweep (runs all 10 scenarios with strict checks, prints a
    PASS/FAIL summary table, exits `0` on 100% pass or `1` on failure):
    ```bash
    dart run bin/playground.dart --qa
    ```
- **`pub.dev` Showcase (`example.dart`)** — Concise end-to-end tour of
  `Controller`, `ValueController`, `EventManager`, `Debouncer`, `Throttler`,
  `MemoizationCache`, `DisposalScope`, and `MZLogger`:
  ```bash
  dart run example.dart
  ```
- **Grouped Async Logger (`bin/logger_playground.dart`)** — Compact JSON
  grouped logging via `AsyncLogger`:
  ```bash
  dart run bin/logger_playground.dart
  ```

## Focused Examples

Run `dart run bin/<name>.dart`. Each program verifies its own contract and
exits non-zero if an invariant fails.

| Example | Demonstrates |
| --- | --- |
| `playground.dart` | Interactive + `--qa` full public API sweep (all 10 modules) |
| `events_playground.dart` | EventManager queueing, cancellation, retries and tokens |
| `keyed_optimistic_events.dart` | `ExecutionMode.keyed`, `KeyConflictPolicy`, `OptimisticEvent`, 0-Future keyless bypass & `OperationTracker` |
| `backpressure.dart` | Bounded queues with `maxQueueSize` and `OverflowPolicy` |
| `batch_execution.dart` | `EventBatchExecution` over plain inputs, ordered results |
| `event_log_history.dart` | EventLogger bounded history and disposal |
| `queue_pump.dart` | `EventManager` priority ordering and batched dispatch |
| `state_delivery.dart` | `EventController` nested delivery and deferred listener removal |
| `undo_history.dart` | `UndoHistoryStore` record/undo/redo |
| `value_state.dart` | `ValueState` value and previous-value tracking |
| `extensions_playground.dart` | Iterable and collection extensions |
| `memoization_clock.dart` | `MemoizationCache` TTL with an injected clock |
| `logger_playground.dart` | Grouped logging with `MZLogger` / `AsyncLogger` |
| `json_records.dart` | Compact sanitized `JsonOutput` |
| `json_pretty_records.dart` | Colored, width-wrapped JSON (`dart run bin/json_pretty_records.dart 40`) |
| `multi_destination_logging.dart` | `MultiOutput` fan-out with failing destinations |
| `queued_output_turns.dart` | `QueuedLogOutput` FIFO batches that yield to the event loop |
| `sanitizer_payload.dart` | Bounded structured sanitization and typed rejection |
| `native_file_playground.dart` | Native file outputs from `logging_io.dart` |

All examples in this directory are pure Dart with zero Flutter dependencies.
To bind `mz_core` controllers to Flutter widgets, subscribe via `addListener` /
`DisposalScope` or adapt `MzListenable` to Flutter's `Listenable` (for example
using `FlutterListenableAdapter` in `collection_view`).
