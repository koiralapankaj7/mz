/// @docImport 'package:mz_core/src/logging/log_models.dart';
/// @docImport 'package:mz_core/src/logging/logger.dart';
library;

import 'dart:async';

import 'package:mz_core/src/events/event_engine.dart';
import 'package:mz_core/src/logging/log_values.dart';

/// Callback function type for retrying failed events.
typedef RetryCallback = FutureOr<Object?> Function();

/// Type representing a failed event and its error.
typedef PendingEvent<T, E extends BaseEvent<T>> = ({E event, BaseError? error});

/// {@template mz_core.BaseError}
/// Base class for event errors with retry capability.
///
/// Wraps an [AsyncError] and optionally provides a retry callback that
/// allows the failed operation to be retried.
///
/// ## Handling Errors
///
/// Handle errors with optional retry:
///
/// ```dart
/// manager.addEventToQueue(
///   myEvent,
///   onError: (error) {
///     print('Failed: ${error.error}');
///     print('Stack: ${error.stackTrace}');
///
///     // Retry if callback is available
///     if (error.onRetry != null) {
///       error.onRetry!();
///     }
///   },
/// );
/// ```
///
/// See also:
///
/// * [BatchError], which collects multiple failed batch events.
/// * [BaseEvent.buildError], which customizes error creation in events.
/// {@endtemplate}
class BaseError extends Error {
  /// Creates a new error with the underlying async error and optional
  /// retry callback.
  BaseError({required this.asyncError, this.onRetry, this.debugKey});

  /// Called once for every event failure that nobody received.
  ///
  /// A failure is received when, at the moment it happens, it reaches the
  /// `onError` given with the event, [EventManager.onUnhandledError], a
  /// [BaseEvent.listen] listener with an `onError`, a listener of
  /// [EventManager.operations] for its key, or an [EventLogger] whose output
  /// has written it. What is written later can still be lost, so a failure that
  /// only reached a [LogOutput.isBuffered] output, or a logger with
  /// [AsyncLogProcessing], is reported as well. Reading [BaseEvent.state]
  /// afterwards does not count. A canceled or timed out event has not failed,
  /// and an event with a [BaseEvent.retryPolicy] fails with its last attempt.
  ///
  /// Defaults to [presentError]. Replace it to send these failures elsewhere,
  /// for example to a crash reporter; set it to `null` to ignore them. An
  /// exception thrown by a replacement surfaces like one thrown by the event's
  /// own `onError`.
  ///
  /// ```dart
  /// BaseError.onError = (event, error) {
  ///   BaseError.presentError(event, error);
  ///   crashReporter.record(error.error, error.stackTrace);
  /// };
  /// ```
  static void Function(BaseEvent<Object?> event, BaseError error)? onError =
      presentError;

  /// Prints [error] with its stack trace to the console. Never throws.
  ///
  /// The text is printed as it is, without a [LogSanitizer]. Replace [onError]
  /// where error messages can hold secrets.
  static void presentError(BaseEvent<Object?> event, BaseError error) {
    String report;
    try {
      final failures = error is BatchError ? error.errors : [error];
      report = [
        'Unhandled failure of event "${event.name}":',
        for (final failure in failures) '$failure\n${failure.stackTrace}',
        'Handle it with onError or EventManager.onUnhandledError.',
      ].join('\n');
    } on Object {
      report =
          'Unhandled failure of event ${event.runtimeType}: '
          '${error.runtimeType}, whose description throws.';
    }
    try {
      // ignore: avoid_print, the console is where an unhandled failure belongs
      print(report);
    } on Object {
      // Nowhere is left to report to.
    }
  }

  /// The underlying asynchronous error.
  final AsyncError asyncError;

  /// Optional callback to retry the failed operation.
  final RetryCallback? onRetry;

  /// Optional key for debugging purposes.
  final String? debugKey;

  /// The underlying error object.
  Object get error => asyncError.error;

  @override
  StackTrace get stackTrace => asyncError.stackTrace;

  @override
  String toString() => '${asyncError.error}';

  /// Converts this error into a JSON-encodable map for structured logging.
  Map<String, Object?> toJson() => <String, Object?>{
    'error': logTextOf(asyncError.error),
    if (debugKey != null) 'debugKey': debugKey,
    if (asyncError.stackTrace != StackTrace.empty)
      'stackTrace': asyncError.stackTrace.toString(),
  };
}

/// {@template mz_core.BatchError}
/// Exception thrown when a [BatchEvent] encounters one or more errors
/// during processing.
///
/// This exception contains information about which events failed and why. When
/// [BatchEvent.eagerError] is `true`, this exception contains the first
/// failed event and any remaining unprocessed events. When `false`, it
/// contains all failed events after attempting to process the entire batch.
///
/// ## Accessing Failed Events
///
/// Handle batch errors and access failed events:
///
/// ```dart
/// manager.addEventToQueue(
///   BatchEvent(events, eagerError: false),
///   onError: (error) {
///     if (error is BatchError) {
///       // Access all errors
///       for (final err in error.errors) {
///         print('Error: $err');
///       }
///
///       // Access failed events
///       for (final event in error.events) {
///         print('Failed event: $event');
///       }
///
///       // Retry all failed events
///       error.onRetry?.call();
///     }
///   },
/// );
/// ```
///
/// See also:
///
/// * [BatchEvent], which processes multiple sub-events as a unit.
/// * [BaseError], which is the base class for event errors.
/// {@endtemplate}
class BatchError<T, E extends BaseEvent<T>> extends BaseError {
  /// Creates a new batch event exception.
  ///
  /// [pendingEvents] contains the events that failed or weren't processed.
  BatchError({required this.pendingEvents, super.onRetry, super.debugKey})
    : super(asyncError: AsyncError('', null));

  /// The collection of events that either failed or weren't processed.
  ///
  /// When [BatchEvent.eagerError] is `true`, this includes:
  /// * The event that caused the failure
  /// * Any remaining events that weren't processed
  ///
  /// When [BatchEvent.eagerError] is `false`, this includes:
  /// * All events that failed during processing
  final Iterable<PendingEvent<T, E>> pendingEvents;

  /// All errors from the failed events.
  Iterable<BaseError> get errors => pendingEvents.map((e) => e.error).nonNulls;

  /// All events that failed or weren't processed.
  Iterable<E> get events => pendingEvents.map((e) => e.event);

  @override
  String toString() => errors.join('\n');
}
