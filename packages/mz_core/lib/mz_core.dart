/// Pure-Dart notifications, event queues, scheduling, memoization, lifecycle
/// disposal, undo history, and structured logging.
///
/// Every symbol exported from this library is web- and WASM-safe with zero
/// Flutter or `dart:io` dependencies:
///
/// * [Controller], [ValueController], and [ValueState] for lightweight keyed
///   and payload-aware notifications implementing [MzListenable] and
///   [MzValueListenable].
/// * [DisposalScope], [ListenerSubscription], and [DisposalRegistration] for
///   deterministic reverse-order cleanup.
/// * [EventManager], [BaseEvent], [OptimisticEvent], [ExecutionMode], and
///   [OperationTracker] for priority, keyed, and optimistic async workflows.
/// * [UndoHistoryStore] and [UndoRedoManager] for bounded undo/redo history.
/// * [Debouncer], [Throttler], and [scheduleEventTurn] for rate-limiting and
///   event-loop scheduling.
/// * [MemoizationCache] and [Memoizer] for bounded TTL caching with in-flight
///   deduplication.
/// * [MZLogger], [AsyncLogger], [LogSanitizer], [ConsoleOutput], [JsonOutput],
///   [MultiOutput], and [QueuedLogOutput] for structured diagnostics.
///
/// Native `dart:io` file outputs are exported separately from
/// `package:mz_core/logging_io.dart`.
///
/// ```dart
/// final scope = DisposalScope();
/// final counter = ValueController<int>(0);
/// scope
///   ..add(counter.dispose)
///   ..add(counter.addValueListener((value) => print('Count: $value')));
///
/// counter.value = 1;
/// scope.disposeSync();
/// ```
///
/// @docImport 'package:listen/listen.dart';
/// @docImport 'src/controllers/controllers.dart';
/// @docImport 'src/controllers/value_state.dart';
/// @docImport 'src/disposal_scope.dart';
/// @docImport 'src/events/event_engine.dart';
/// @docImport 'src/events/execution_mode.dart';
/// @docImport 'src/logging/log_models.dart';
/// @docImport 'src/logging/logger.dart';
/// @docImport 'src/logging/queued_log_output.dart';
/// @docImport 'src/memoization/memoization_cache.dart';
/// @docImport 'src/memoization/memoizer.dart';
/// @docImport 'src/scheduling/debouncer.dart';
/// @docImport 'src/scheduling/event_turn.dart';
/// @docImport 'src/scheduling/throttler.dart';
/// @docImport 'src/undo_history.dart';
library;

import 'package:listen/listen.dart' as listen;

export 'src/controllers/controllers.dart';
export 'src/controllers/value_state.dart';
export 'src/disposal_scope.dart';
export 'src/events/event_batch_execution.dart';
export 'src/events/event_engine.dart';
export 'src/events/event_errors.dart';
export 'src/events/event_state.dart';
export 'src/events/event_token.dart';
export 'src/events/execution_mode.dart';
export 'src/events/overflow_policy.dart';
export 'src/events/retry_policy.dart';
export 'src/extensions.dart';
export 'src/logging/log_models.dart';
export 'src/logging/logger.dart';
export 'src/logging/queued_log_output.dart';
export 'src/memoization/memoization_cache.dart';
export 'src/memoization/memoizer.dart';
export 'src/optimistic/optimistic_ledger.dart';
export 'src/scheduling/debouncer.dart';
export 'src/scheduling/event_turn.dart';
export 'src/scheduling/throttler.dart';
export 'src/undo_history.dart';

/// Pure-Dart listenable contract from `package:listen`, aliased to avoid
/// name collisions when importing both `package:mz_core/mz_core.dart` and
/// `package:flutter/widgets.dart`.
typedef MzListenable = listen.Listenable;

/// Pure-Dart value-listenable contract from `package:listen`, aliased to avoid
/// name collisions when importing both `package:mz_core/mz_core.dart` and
/// `package:flutter/widgets.dart`.
typedef MzValueListenable<T> = listen.ValueListenable<T>;
