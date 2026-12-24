// The states expose their release-mode singletons via static getters without
// detaching doc comments.
// ignore_for_file: prefer_constructors_over_static_methods

/// @docImport 'package:mz_core/src/events/event_engine.dart';
/// @docImport 'package:mz_core/src/events/retry_policy.dart';
library;

import 'package:meta/meta.dart';

import 'package:mz_core/src/events/event_errors.dart';

/// {@template mz_core.EventState}
/// Sealed class representing various states an event can be in.
///
/// Events progress through these states:
/// 1. [EventQueue] - Event is queued waiting to be processed
/// 2. [EventStart] - Event is currently executing
/// 3. Terminal states:
///    - [EventComplete] - Event finished successfully
///    - [EventError] - Event failed with an error
///    - [EventCancel] - Event was canceled
///
/// Non-terminal states can also include:
/// - [EventPause] - Event is paused and will be skipped
/// - [EventProgress] - Event is reporting progress
/// - [EventRetry] - Event failed and is pending retry
///
/// ## Pattern Matching
///
/// Handling states with pattern matching:
///
/// ```dart
/// switch (event.state) {
///   case EventComplete(:final data):
///     print('Success: $data');
///   case EventError(:final error):
///     print('Failed: $error');
///   case EventCancel(:final reason):
///     print('Canceled: $reason');
///   case EventProgress(:final value, :final message):
///     print('Progress: ${value * 100}% - $message');
///   default:
///     print('State: ${event.state?.name}');
/// }
/// ```
///
/// ## Using the map Method
///
/// Functional state handling with [EventState.map]:
///
/// ```dart
/// event.state?.map(
///   onQueue: () => print('Queued'),
///   onStart: () => print('Started'),
///   onDone: (data) => print('Done: $data'),
///   onError: (error) => print('Error: $error'),
///   onCancel: (reason) => print('Canceled: $reason'),
///   onProgress: (value, msg) => print('Progress: $value'),
///   onRetry: (attempt, delay) => print('Retry #$attempt in $delay'),
/// );
/// ```
///
/// See also:
///
/// * [BaseEvent], which exposes event lifecycle state.
/// * [EventController], which manages event state transitions.
/// {@endtemplate}
@immutable
sealed class EventState {
  /// Creates a new event state with the current timestamp (in debug mode).
  EventState() : timeStamp = _isDebug ? DateTime.timestamp() : null;

  // Const constructor for singleton instances (release mode).
  const EventState._() : timeStamp = null;

  /// Creates a state indicating the event is queued.
  ///
  /// Uses a singleton in release mode for reduced allocation overhead.
  factory EventState.queue() => EventQueue.instance;

  /// Creates a state indicating the event is paused.
  ///
  /// Uses a singleton in release mode for reduced allocation overhead.
  factory EventState.pause() => EventPause.instance;

  /// Creates a state indicating the event is canceled.
  ///
  /// [reason] describes why the event was canceled.
  /// [retriable] indicates whether the event can be retried (default: `true`).
  factory EventState.cancel({Object? reason, bool retriable}) = EventCancel;

  /// Creates a state indicating the event has started.
  ///
  /// Uses a singleton in release mode for reduced allocation overhead.
  factory EventState.start() => EventStart.instance;

  /// Creates a state indicating the event has completed.
  factory EventState.complete({dynamic data}) = EventComplete;

  /// Creates a state indicating the event has failed.
  factory EventState.error(BaseError error) = EventError;

  /// Creates a state indicating the event is pending retry.
  factory EventState.retry({required int attempt, required Duration delay}) =
      EventRetry;

  /// Creates a state indicating progress during event execution.
  ///
  /// [value] is the progress from 0.0 to 1.0.
  /// [message] is an optional description of current progress.
  factory EventState.progress({required double value, String? message}) =
      EventProgress;

  /// Maps this state to a value using the provided callbacks.
  R? map<R>({
    R? Function()? onQueue,
    R? Function()? onPause,
    R? Function(Object? reason)? onCancel,
    R? Function()? onStart,
    R? Function(double value, String? message)? onProgress,
    R? Function(dynamic data)? onDone,
    R? Function(BaseError error)? onError,
    R? Function(int attempt, Duration delay)? onRetry,
  }) {
    return switch (this) {
      EventQueue() => onQueue?.call(),
      EventPause() => onPause?.call(),
      EventCancel(:final reason) => onCancel?.call(reason),
      EventStart() => onStart?.call(),
      EventProgress(:final value, :final message) => onProgress?.call(
        value,
        message,
      ),
      EventComplete(:final data) => onDone?.call(data),
      EventError(:final error) => onError?.call(error),
      EventRetry(:final attempt, :final delay) => onRetry?.call(attempt, delay),
    };
  }

  /// Whether the event is in the queue waiting to be processed.
  bool get isInQueue => this is EventQueue;

  /// Whether the event is paused.
  bool get isPaused => this is EventPause;

  /// Whether the event has been canceled.
  bool get isCancelled => this is EventCancel;

  /// Whether the event is currently running, including while it reports
  /// progress.
  bool get isRunning => this is EventStart || this is EventProgress;

  /// Whether the event has completed successfully.
  bool get isCompleted => this is EventComplete;

  /// Whether the event has errored.
  bool get hasError => this is EventError;

  /// Whether the event is pending retry after an error.
  bool get isRetrying => this is EventRetry;

  /// Whether the event is reporting progress.
  bool get hasProgress => this is EventProgress;

  /// Whether this state is terminal (completed, canceled, or errored).
  bool get isTerminal => isCompleted || isCancelled || hasError;

  /// The key identifier for this state.
  String get name => switch (this) {
    EventQueue() => EventQueue.key,
    EventPause() => EventPause.key,
    EventCancel() => EventCancel.key,
    EventStart() => EventStart.key,
    EventProgress() => EventProgress.key,
    EventComplete() => EventComplete.key,
    EventError() => EventError.key,
    EventRetry() => EventRetry.key,
  };

  /// The timestamp when this state was created.
  ///
  /// Only set in debug mode for performance. In release mode, this is `null`.
  final DateTime? timeStamp;

  static bool get _isDebug {
    var inDebugMode = false;
    assert(inDebugMode = true, '');
    return inDebugMode;
  }
}

/// Event is in queue waiting to be processed.
final class EventQueue extends EventState {
  /// Creates a new queue state.
  EventQueue() : super();

  // Private const constructor for singleton instance.
  const EventQueue._() : super._();

  // Singleton instance for release mode (no timestamp needed).
  static const EventQueue _instance = EventQueue._();

  /// The singleton instance in release mode, or a new instance in debug mode.
  static EventQueue get instance =>
      EventState._isDebug ? EventQueue() : _instance;

  /// Key used for state tracking.
  static const String key = 'Queue';

  @override
  bool operator ==(Object other) => other is EventQueue;

  @override
  int get hashCode => (EventQueue).hashCode;
}

/// Event is paused and will be skipped during processing.
///
/// Paused events remain in the queue but are not processed until resumed.
/// This is NOT a terminal state - events can transition back to [EventQueue]
/// when resumed.
final class EventPause extends EventState {
  /// Creates a new pause state.
  EventPause() : super();

  // Private const constructor for singleton instance.
  const EventPause._() : super._();

  // Singleton instance for release mode (no timestamp needed).
  static const EventPause _instance = EventPause._();

  /// The singleton instance in release mode, or a new instance in debug mode.
  static EventPause get instance =>
      EventState._isDebug ? EventPause() : _instance;

  /// Key used for state tracking.
  static const String key = 'Pause';

  @override
  bool operator ==(Object other) => other is EventPause;

  @override
  int get hashCode => (EventPause).hashCode;
}

/// Event is canceled.
///
/// By default, canceled events are retriable ([retriable] = `true`).
/// Setting [retriable] to `false` permanently prevents the event from
/// being re-added to the queue.
final class EventCancel extends EventState {
  /// Creates a canceled event state.
  ///
  /// [reason] describes why the event was canceled.
  /// [retriable] indicates whether the event can be retried (default: `true`).
  EventCancel({this.reason, this.retriable = true});

  /// Key used for state tracking.
  static const String key = 'Cancel';

  /// The reason for cancellation.
  final Object? reason;

  /// Whether this event can be retried after cancellation.
  ///
  /// Defaults to `true`, meaning events are retriable unless explicitly
  /// marked as non-retriable.
  final bool retriable;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EventCancel &&
          reason == other.reason &&
          retriable == other.retriable;

  @override
  int get hashCode => Object.hash(EventCancel, reason, retriable);

  @override
  String toString() => '$reason';
}

/// Event is executing.
final class EventStart extends EventState {
  /// Creates a new start state.
  EventStart() : super();

  // Private const constructor for singleton instance.
  const EventStart._() : super._();

  // Singleton instance for release mode (no timestamp needed).
  static const EventStart _instance = EventStart._();

  /// The singleton instance in release mode, or a new instance in debug mode.
  static EventStart get instance =>
      EventState._isDebug ? EventStart() : _instance;

  /// Key used for state tracking.
  static const String key = 'Start';

  @override
  bool operator ==(Object other) => other is EventStart;

  @override
  int get hashCode => (EventStart).hashCode;
}

/// Event is completed successfully.
///
/// This is a terminal state - once an event completes, it cannot transition
/// to any other state.
final class EventComplete extends EventState {
  /// Creates a completed event state.
  ///
  /// [data] contains the result of the event execution.
  EventComplete({this.data});

  /// Key used for state tracking.
  static const String key = 'Complete';

  /// The result data from event execution.
  final dynamic data;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is EventComplete && data == other.data;

  @override
  int get hashCode => Object.hash(EventComplete, data);
}

/// Error occurred while executing the event.
///
/// This is a terminal state unless the event is retriable.
final class EventError extends EventState {
  /// Creates an error state with the associated error.
  EventError(this.error);

  /// Key used for state tracking.
  static const String key = 'Error';

  /// The error that occurred during event execution.
  final BaseError error;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is EventError && error == other.error;

  @override
  int get hashCode => Object.hash(EventError, error);

  @override
  String toString() => '$error';
}

/// Event is pending automatic retry after an error.
///
/// This state indicates that an event has failed but will be retried
/// automatically according to its [RetryPolicy].
final class EventRetry extends EventState {
  /// Creates a retry state with the attempt number and delay until next retry.
  EventRetry({required this.attempt, required this.delay});

  /// Key used for state tracking.
  static const String key = 'Retry';

  /// The retry attempt number (1-based).
  final int attempt;

  /// The delay before the next retry attempt.
  final Duration delay;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EventRetry && other.attempt == attempt && other.delay == delay;

  @override
  int get hashCode => Object.hash(EventRetry, attempt, delay);

  @override
  String toString() => 'Retry #$attempt in ${delay.inMilliseconds}ms';
}

/// Event is reporting progress during execution.
///
/// Calling [BaseEvent.reportProgress] emits this state during long-running
/// operations. Listeners can track progress via [BaseEvent.listen] or
/// [EventState.map].
///
/// ```dart
/// class UploadEvent extends BaseEvent<String> {
///   @override
///   Future<String> buildAction(EventManager<String> manager) async {
///     for (var i = 0; i <= 100; i += 10) {
///       await uploadChunk(i);
///       reportProgress(i / 100, message: 'Uploading: $i%');
///     }
///     return 'Upload complete';
///   }
/// }
/// ```
final class EventProgress extends EventState {
  /// Creates a progress state.
  ///
  /// [value] should be between 0.0 (not started) and 1.0 (complete).
  /// [message] is an optional human-readable progress description.
  EventProgress({required this.value, this.message})
    : assert(value >= 0.0 && value <= 1.0, 'Progress must be 0.0-1.0');

  /// Key used for state tracking.
  static const String key = 'Progress';

  /// Progress value from 0.0 to 1.0.
  final double value;

  /// Optional progress message.
  final String? message;

  /// Progress as percentage (0-100).
  int get percent => value.isFinite ? (value.clamp(0.0, 1.0) * 100).round() : 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EventProgress &&
          other.value == value &&
          other.message == message;

  @override
  int get hashCode => Object.hash(EventProgress, value, message);

  @override
  String toString() => message ?? '$percent%';
}
