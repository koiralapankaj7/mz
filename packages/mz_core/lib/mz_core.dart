/// Pure-Dart notifications, event queues, scheduling, memoization, lifecycle
/// disposal, undo history, and structured logging.
///
/// All symbols exported from this library are web-safe and have zero Flutter
/// dependencies. For native file-based log outputs (`dart:io`), import
/// `package:mz_core/logging_io.dart`.
library;

export 'package:listen/listen.dart' show Listenable, ValueListenable;

export 'src/controllers/controllers.dart';
export 'src/controllers/value_state.dart';
export 'src/disposal_scope.dart';
export 'src/events/event_batch_execution.dart';
export 'src/events/event_engine.dart';
export 'src/extensions.dart';
export 'src/logging/log_models.dart';
export 'src/logging/logger.dart';
export 'src/logging/queued_log_output.dart';
export 'src/memoization/memoization_cache.dart';
export 'src/memoization/memoizer.dart';
export 'src/scheduling/debouncer.dart';
export 'src/scheduling/event_turn.dart';
export 'src/scheduling/throttler.dart';
export 'src/undo_history.dart';
