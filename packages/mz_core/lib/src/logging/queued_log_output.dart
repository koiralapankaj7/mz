import 'dart:async';

import 'package:mz_core/src/logging/log_drain.dart';
import 'package:mz_core/src/logging/log_models.dart';
import 'package:mz_core/src/scheduling/event_turn.dart';

export 'package:mz_core/src/logging/log_drain.dart'
    show LogOverflowPolicy, LogQueueOverflow;

/// A bounded FIFO output for asynchronous batch destinations on Dart and web.
///
/// Capacity includes in-flight entries. Groups flatten into entries. The batch
/// list is immutable; entries and their metadata remain caller-owned values.
/// A failed batch is restored and tried again, see [retryDelay]. Destinations
/// should commit atomically or tolerate duplicate delivery after partial
/// failures.
/// Entry capacity does not bound message bytes or destination-owned work.
/// Draining yields an event-loop turn between batches, including when the
/// destination completes synchronously.
final class QueuedLogOutput extends LogOutput {
  /// Creates a bounded [QueuedLogOutput].
  ///
  /// The destination remains caller-owned. [capacity] defaults to `256`,
  /// [batchSize] defaults to `64`, [overflowPolicy] defaults to
  /// [LogOverflowPolicy.dropOldest], [flushInterval] defaults to
  /// [Duration.zero], and [retryDelay] defaults to 20 milliseconds
  /// (exponentially backed off up to 30 seconds after transient failures; pass
  /// `null` to pause automatic retries until an explicit [flush] or [close]).
  /// Throws [ArgumentError] if [capacity] is less than `1`, [batchSize] is
  /// outside `1..capacity`, [flushInterval] is negative, or [retryDelay] is
  /// non-null and not positive.
  QueuedLogOutput({
    required FutureOr<void> Function(List<LogEntry> entries) writeBatch,
    super.sanitizer,
    this.capacity = 256,
    this.batchSize = 64,
    this.overflowPolicy = LogOverflowPolicy.dropOldest,
    this.flushInterval = Duration.zero,
    this.retryDelay = const Duration(milliseconds: 20),
    this.onError,
    this.turnScheduler,
  }) {
    if (capacity < 1) throw ArgumentError.value(capacity, 'capacity');
    if (batchSize < 1 || batchSize > capacity) {
      throw ArgumentError.value(batchSize, 'batchSize');
    }
    _drain = LogDrain(
      writeBatch,
      batchSize: batchSize,
      maxBatchSize: batchSize,
      capacity: capacity,
      overflowPolicy: overflowPolicy,
      flushInterval: flushInterval,
      retryDelay: retryDelay,
      onError: onError,
      betweenBatches: () {
        final turn = Completer<void>();
        (turnScheduler ?? scheduleEventTurn)(turn.complete);
        return turn.future;
      },
    );
  }

  late final LogDrain<LogEntry> _drain;

  /// Maximum pending entries, including the active batch.
  ///
  /// Defaults to `256`.
  final int capacity;

  /// Maximum entries passed to the destination per batch.
  ///
  /// Defaults to `64`.
  final int batchSize;

  /// Queue overflow behavior.
  ///
  /// Defaults to [LogOverflowPolicy.dropOldest].
  final LogOverflowPolicy overflowPolicy;

  /// How long entries may wait for a batch of [batchSize] to fill.
  ///
  /// Defaults to [Duration.zero]: entries are written as soon as the
  /// destination is free, and the ones that arrive while it is busy become the
  /// next batch. A longer time makes fewer and larger batches, and runs a timer
  /// while entries wait. With `null` they wait until the batch is full, a
  /// [LogLevel.fatal] entry arrives or [flush] or [close] is called.
  final Duration? flushInterval;

  /// Initial backoff delay before automatically retrying after a transient
  /// background flush failure.
  ///
  /// Defaults to 20 milliseconds, doubling per consecutive failure up to 30
  /// seconds and resetting on the first successful batch. Pass `null` to pause
  /// automatic retries until an explicit [flush] or [close].
  final Duration? retryDelay;

  /// The optional callback called on automatic flush failures.
  ///
  /// When `null`, background flush failures are reported to the originating
  /// [Zone].
  final LogErrorHandler? onError;

  /// Optional deferred turn scheduler between drained batches.
  ///
  /// When `null`, uses the platform event-loop turn scheduler
  /// ([scheduleEventTurn]).
  final void Function() Function(void Function())? turnScheduler;

  /// Pending entries, including the active batch.
  int get pendingCount => _drain.pendingCount;

  /// Entries discarded because of capacity overflow.
  int get droppedCount => _drain.droppedCount;

  /// Whether closing has stopped new writes.
  bool get isClosing => _drain.isClosing;

  /// Whether all accepted entries have drained and close completed.
  bool get isClosed => _drain.isClosed;

  /// Attempts to enqueue [entry], returning `false` when overflow drops it.
  ///
  /// Writes after close begins throw [StateError]. An active batch is never
  /// evicted while the destination is processing it.
  bool tryWrite(LogEntry entry) {
    if (isClosing) throw StateError('QueuedLogOutput is closing.');
    final sanitized = sanitizer?.sanitizeEntry(entry) ?? entry;
    if (isClosing) return false;
    return _drain.add(sanitized, isUrgent: sanitized.level == LogLevel.fatal);
  }

  @override
  bool get isBuffered => true;

  @override
  void writeEntry(LogEntry entry) => tryWrite(entry);

  /// Drains entries, including arrivals during the active flush.
  ///
  /// Concurrent callers share the same future. Failures preserve pending
  /// ownership for retry and propagate to explicit callers. A destination must
  /// not await flush or close of its own output, which creates a circular wait.
  @override
  Future<void> flush() => _drain.flush();

  /// Stops writes and awaits delivery; the destination stays caller-owned.
  ///
  /// Successful and active close calls share a future. A failed close may be
  /// retried; new writes stay rejected while the retained batch awaits retry.
  Future<void> close() => _drain.close();
}
