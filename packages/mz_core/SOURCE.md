# Source provenance

Origin: `mz/packages/mz_core` 1.4.0 (`lib/src/*`). The original Flutter package
was split so `mz_core` remains 100% pure Dart (VM, web JS, and WASM); Flutter
widget adapters live in Flutter-facing consumer packages (such as
`collection_view`).

Root docs `CHANGELOG.md`, `CONTRIBUTING.md`, `LICENSE` and `doc/` are the
original files, unchanged except for a note atop each `doc/` guide that it
describes the 1.4.0 API, with the main renames.

| Original | Package file(s) | Substantive changes |
| --- | --- | --- |
| `debouncer.dart` | `src/scheduling/debouncer.dart` | Pending operations are identity-checked before removal; cancelled async debounces resolve `null` without the private `_CancelException`; zero-duration async debounce cancels the pending tag |
| `throttler.dart` | `src/scheduling/throttler.dart` | No Flutter import (`VoidCallback` → `void Function()`); timer reserved before the leading call; leading-call failure cancels the operation and rethrows; identity-checked tag release; a trailing run starts a new interval instead of releasing the tag |
| `memoizer.dart` | `src/memoization/memoizer.dart` | Synchronous computation failures are caught (`Future.sync`); failed entries are removed only if still owned |
| `controller.dart` | `src/controllers/controllers.dart`, `src/controllers/value_state.dart` | Dart-only `Controller`/`ValueController` on `package:listen` (no `ChangeNotifier`, no `merge`/`ofType`); `addListener` returns a `ListenerSubscription`; `prevValue`/`hasPrevValue`/`onChanged` become `previousValue`/`hasPreviousValue`/`update`; `KvCallback`/`KvcCallback` become `PayloadListener`/`ControllerCallback`; value/history logic in standalone `ValueState` |
| `event_manager.dart` | `src/events/event_engine.dart` with its parts `event_manager.dart`, `queued_event.dart`, `event_logger.dart`, `batch_event.dart`, `undoable_event.dart`, `optimistic_event.dart`, `operation_tracker.dart` and `property_store.dart`, plus `src/events/event_state.dart`, `src/events/event_token.dart`, `src/events/event_errors.dart`, `src/events/retry_policy.dart`, `src/events/execution_mode.dart`, `src/events/overflow_policy.dart`, `src/events/event_admission.dart`, `src/events/event_admission_gate.dart`, `src/events/event_ownership.dart`, `src/events/event_queue_pump.dart`, `src/events/event_batch_execution.dart`, `src/events/event_log_tracking.dart`, `src/events/event_state_store.dart`, `src/history/undo_history.dart` | `BaseEvent` no longer extends Flutter `Intent` and `EventManager` drops `Diagnosticable`; queueing, admission/retry, token ownership, batches, log tracking, state storage and undo history extracted into the listed components; adds `disposeAsync()`, `physicalActionCount` and owned-count getters; constructor adds `turnScheduler`, `batchStopwatch`; `EventLogger` defaults to 256 retained admissions |
| `listenables.dart` | `src/collections/observable_storage.dart`, `src/collections/dart_observables.dart` | New Dart-only `ObservableList/Set/Map/Number`; storage logic in shared `Observable*Behavior` mixins also used by the Flutter `Listenable*` wrappers; bulk inputs snapshotted before mutation; `ObservableMutationException`/`ObservableCleanupException` preserve both causes |
| `logger.dart` | `src/logging/logger.dart`, `src/logging/log_models.dart`, `src/logging/native_log_outputs.dart` | `SimpleLogger` becomes Dart `MZLogger` (with `MZLoggerX` extension); group/entry storage limits (`maxActiveGroups`, `maxBufferedEntries`, `maxEntriesPerGroup`); `AsyncLogger` gains `maxPendingTasks`, `batchSize`, `turnScheduler`; file outputs moved behind `logging_io.dart`; structured, bounded sanitization (`LogSanitizationException`); `MultiOutputException` aggregates destination failures |
| `extensions.dart` | `src/collections/dart_extensions.dart` | Flutter-only `WidgetMZX` excluded; remaining extensions effectively unchanged |
| `auto_dispose.dart`, `watcher.dart` | — | Flutter-only; excluded from pure-Dart `mz_core` |

## Files with no 1.4.0 counterpart

`src/memoization/memoization_cache.dart`, `src/lifecycle/disposal_scope.dart`, `src/logging/queued_log_output.dart`,
`src/log_turn*.dart`, `src/log_terminal_*.dart`. The `event_*` components,
`undo_history.dart`, `value_state.dart` and `notification_dispatcher.dart` hold
logic extracted from the originals above.
