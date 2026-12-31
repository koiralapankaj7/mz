/// @docImport 'package:mz_core/src/events/event_engine.dart';
library;

import 'package:meta/meta.dart';

/// Policy governing how [Keyed] execution handles a new event whose
/// [BaseEvent.concurrencyKey] already has an active or queued event.
enum KeyConflictPolicy {
  /// Queues the new event behind existing work for the same key (FIFO per key).
  queue,

  /// Cancels active and queued events for the same key and runs the latest
  /// event immediately.
  supersede,

  /// Ignores the new event when the same key is already active or queued.
  drop,
}

/// {@template mz_core.ExecutionMode}
/// Defines how [EventManager] processes events from its queue.
///
/// ## Available Modes
///
/// * [Sequential] - Process events one at a time, in order (default).
/// * [Concurrent] - Process multiple events simultaneously.
/// * [Keyed] - Run distinct concurrency keys in parallel while serializing,
///   superseding, or dropping conflicts on the same key.
/// * [RateLimited] - Limit event processing to a maximum rate.
///
/// ## Example
///
/// ```dart
/// // Sequential queue processing (default)
/// EventManager(mode: const Sequential());
///
/// // Process up to 5 events concurrently
/// EventManager(mode: const Concurrent(maxConcurrency: 5));
///
/// // Run distinct row/cell keys concurrently, superseding edits to the same cell
/// EventManager(
///   mode: const Keyed(
///     maxConcurrency: 8,
///     defaultConflict: KeyConflictPolicy.supersede,
///   ),
/// );
///
/// // Rate limit to 60 events per minute
/// EventManager(
///   mode: const RateLimited(limit: 60, window: Duration(minutes: 1)),
/// );
/// ```
///
/// See also:
///
/// * [EventManager.mode], which configures queue execution on [EventManager].
/// {@endtemplate}
@immutable
sealed class ExecutionMode {
  /// Creates an execution mode.
  const ExecutionMode();

  /// Creates a [Sequential] execution mode.
  const factory ExecutionMode.sequential() = Sequential;

  /// Creates a [Concurrent] execution mode.
  const factory ExecutionMode.concurrent({int? maxConcurrency}) = Concurrent;

  /// Creates a [Keyed] execution mode.
  const factory ExecutionMode.keyed({
    int? maxConcurrency,
    KeyConflictPolicy defaultConflict,
    bool allowKeylessSyncBypass,
  }) = Keyed;

  /// Creates a [RateLimited] execution mode.
  const factory ExecutionMode.rateLimited({
    required int limit,
    required Duration window,
  }) = RateLimited;
}

/// {@template mz_core.Sequential}
/// Processes events one at a time, in order.
///
/// This is the default [ExecutionMode] for [EventManager]. Events are
/// processed sequentially, preserving execution order.
///
/// **Re-entrancy note:** Non-awaited `manager.enqueue(followUp)` from inside an
/// action is supported and runs after the current event finishes. Do **not**
/// `await manager.enqueue(...)` on the same [Sequential] manager from inside a
/// running action: the outer event holds the single sequential slot while
/// waiting for the inner event, causing a deadlock. Await such an event on a
/// manager of its own, or call what it does directly.
///
/// ## Example
///
/// ```dart
/// final manager = EventManager<AppState>(
///   mode: const Sequential(), // This is the default
/// );
/// ```
/// {@endtemplate}
final class Sequential extends ExecutionMode {
  /// Creates a sequential execution mode.
  const Sequential();

  @override
  bool operator ==(Object other) => other is Sequential;

  @override
  int get hashCode => runtimeType.hashCode;

  @override
  String toString() => 'Sequential()';
}

/// {@template mz_core.Concurrent}
/// Processes multiple events simultaneously.
///
/// Controls how many events [EventManager] can process at the same time
/// from its queue.
///
/// ## Example
///
/// ```dart
/// // Process up to 5 events concurrently
/// final pooled = EventManager<AppState>(
///   mode: const Concurrent(maxConcurrency: 5),
/// );
///
/// // Unlimited concurrency
/// final unlimited = EventManager<AppState>(
///   mode: const Concurrent(),
/// );
/// ```
/// {@endtemplate}
final class Concurrent extends ExecutionMode {
  /// Creates a concurrent execution mode.
  ///
  /// If [maxConcurrency] is `null` (default), unlimited events can run
  /// simultaneously. Otherwise, at most [maxConcurrency] events run at once.
  const Concurrent({this.maxConcurrency});

  /// Maximum number of concurrent executions, or `null` for unlimited.
  final int? maxConcurrency;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Concurrent && other.maxConcurrency == maxConcurrency;

  @override
  int get hashCode => Object.hash(runtimeType, maxConcurrency);

  @override
  String toString() => 'Concurrent(maxConcurrency: $maxConcurrency)';
}

/// {@template mz_core.Keyed}
/// Processes events with distinct [BaseEvent.concurrencyKey] values
/// concurrently while enforcing [defaultConflict] (or per-event
/// [BaseEvent.conflictPolicy]) for events sharing the same key.
///
/// When [allowKeylessSyncBypass] is `true` (the default), synchronous events
/// with a `null` [BaseEvent.concurrencyKey] execute inline on the zero-Future
/// fast path even while keyed asynchronous operations are in flight.
///
/// Events without a key run one after the other, so an asynchronous one holds
/// up those that come after it. Give it a key, or a [BaseEvent.keylessLane],
/// to let them go on.
///
/// ## Example
///
/// ```dart
/// final manager = EventManager<String>(
///   mode: const Keyed(
///     maxConcurrency: 4,
///     defaultConflict: KeyConflictPolicy.supersede,
///   ),
/// );
/// ```
///
/// See also:
///
/// * [KeyConflictPolicy], which defines same-key conflict resolution.
/// * [OperationTracker], which tracks reactive per-key operation status.
/// * [ExecutionMode], which is the sealed base class for execution strategies.
/// {@endtemplate}
final class Keyed extends ExecutionMode {
  /// Creates a keyed execution mode.
  ///
  /// [maxConcurrency] must be `null` (unlimited) or greater than `0`.
  /// [defaultConflict] defaults to [KeyConflictPolicy.queue], and
  /// [allowKeylessSyncBypass] defaults to `true`.
  const Keyed({
    this.maxConcurrency,
    this.defaultConflict = KeyConflictPolicy.queue,
    this.allowKeylessSyncBypass = true,
  }) : assert(
         maxConcurrency == null || maxConcurrency > 0,
         'maxConcurrency must be greater than 0',
       );

  /// Maximum number of concurrent executions across distinct keys, or `null`
  /// for unlimited concurrency.
  final int? maxConcurrency;

  /// Default conflict policy for events sharing the same non-null
  /// [BaseEvent.concurrencyKey] when [BaseEvent.conflictPolicy] is `null`.
  ///
  /// Defaults to [KeyConflictPolicy.queue].
  final KeyConflictPolicy defaultConflict;

  /// Whether keyless synchronous events (`concurrencyKey == null`) may bypass
  /// in-flight keyed work on the zero-Future synchronous fast path.
  ///
  /// Defaults to `true`.
  final bool allowKeylessSyncBypass;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Keyed &&
          other.maxConcurrency == maxConcurrency &&
          other.defaultConflict == defaultConflict &&
          other.allowKeylessSyncBypass == allowKeylessSyncBypass;

  @override
  int get hashCode => Object.hash(
    runtimeType,
    maxConcurrency,
    defaultConflict,
    allowKeylessSyncBypass,
  );

  @override
  String toString() =>
      'Keyed(maxConcurrency: $maxConcurrency, '
      'defaultConflict: $defaultConflict, '
      'allowKeylessSyncBypass: $allowKeylessSyncBypass)';
}

/// {@template mz_core.RateLimited}
/// Processes up to [limit] events per [window] duration.
///
/// Events beyond the limit are queued and processed when the window resets.
/// No events are dropped—they're delayed until allowed.
///
/// Common scenarios include:
///
/// * API rate limits (for example, 100 requests/minute)
/// * Payment gateway restrictions
/// * Email/SMS sending limits
/// * Database write batching
/// * Throttling (`limit: 1` for one event per interval)
///
/// ## Example
///
/// ```dart
/// // Rate limit API calls to 60 per minute
/// final api = EventManager<AppState>(
///   mode: const RateLimited(
///     limit: 60,
///     window: Duration(minutes: 1),
///   ),
/// );
///
/// // Throttle to one event per 100ms
/// final throttled = EventManager<AppState>(
///   mode: const RateLimited(
///     limit: 1,
///     window: Duration(milliseconds: 100),
///   ),
/// );
/// ```
/// {@endtemplate}
final class RateLimited extends ExecutionMode {
  /// Creates a rate-limited execution mode.
  ///
  /// At most [limit] events are processed per [window] duration.
  /// A [limit] of `1` produces throttle-like behavior.
  const RateLimited({required this.limit, required this.window});

  /// Maximum number of events allowed per window.
  final int limit;

  /// Time window for rate limiting.
  final Duration window;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RateLimited && other.limit == limit && other.window == window;

  @override
  int get hashCode => Object.hash(runtimeType, limit, window);

  @override
  String toString() => 'RateLimited(limit: $limit, window: $window)';
}
