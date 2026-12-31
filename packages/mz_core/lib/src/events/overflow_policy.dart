import 'package:mz_core/src/events/event_engine.dart';

/// {@template mz_core.OverflowPolicy}
/// Policy for handling queue overflow when [EventManager.maxQueueSize] is
/// reached.
///
/// Used to prevent unbounded memory growth in high-throughput scenarios.
///
/// ## Choosing a Policy
///
/// Configuring an overflow policy for different workloads:
///
/// ```dart
/// // For analytics/logging - drop new events silently
/// final analytics = EventManager<AppState>(
///   maxQueueSize: 1000,
///   overflowPolicy: OverflowPolicy.dropNewest,
/// );
///
/// // For real-time updates - keep latest data
/// final realTime = EventManager<AppState>(
///   maxQueueSize: 100,
///   overflowPolicy: OverflowPolicy.dropOldest,
/// );
///
/// // For critical events - fail loudly
/// final critical = EventManager<AppState>(
///   maxQueueSize: 500,
///   overflowPolicy: OverflowPolicy.error,
/// );
/// ```
///
/// See also:
///
/// * [EventManager.maxQueueSize], which bounds the queue capacity.
/// * [QueueOverflowError], which is thrown under [OverflowPolicy.error].
/// {@endtemplate}
enum OverflowPolicy {
  /// Silently drops new events when the queue is full.
  ///
  /// Best for: Fire-and-forget events like analytics, logging.
  dropNewest,

  /// Removes the oldest queued events to make room for new ones.
  ///
  /// Best for: Real-time updates where latest data is most important.
  dropOldest,

  /// Throws [QueueOverflowError] when the queue is full.
  ///
  /// Best for: Critical events that must not be silently dropped.
  error,
}

/// {@template mz_core.QueueOverflowError}
/// Error thrown when event queue exceeds [EventManager.maxQueueSize] and
/// [OverflowPolicy.error] is configured.
///
/// ## Handling Overflow
///
/// Catch and handle overflow errors:
///
/// ```dart
/// try {
///   manager.addEventToQueue(myEvent);
/// } on QueueOverflowError catch (e) {
///   print('Queue full: ${e.queueSize}/${e.maxQueueSize}');
///   // Handle backpressure - maybe pause upstream
/// }
/// ```
///
/// See also:
///
/// * [OverflowPolicy], which defines queue overflow strategies.
/// * [EventManager.maxQueueSize], which configures the maximum queue size.
/// {@endtemplate}
class QueueOverflowError extends Error {
  /// Creates a queue overflow error.
  QueueOverflowError({
    required this.queueSize,
    required this.maxQueueSize,
    this.event,
  });

  /// Current queue size when overflow occurred.
  final int queueSize;

  /// Maximum allowed queue size.
  final int maxQueueSize;

  /// The event that caused the overflow (if available).
  final BaseEvent<dynamic>? event;

  @override
  String toString() =>
      'QueueOverflowError: Queue size ($queueSize) exceeds max ($maxQueueSize)';
}
