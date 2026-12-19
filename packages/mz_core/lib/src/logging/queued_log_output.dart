import 'dart:async';
import 'dart:collection';

import 'package:mz_core/src/logging/log_models.dart';
import 'package:mz_core/src/scheduling/event_turn.dart';

/// Policy when pending log entries reach the queue capacity.
enum LogOverflowPolicy {
  /// Drops the oldest waiting entry, or the new entry if all are in flight.
  dropOldest,

  /// Drops the new entry.
  dropNewest,

  /// Throws [LogQueueOverflow] instead of accepting the new entry.
  reject,
}

/// Reports a rejected write when the queue is full.
final class LogQueueOverflow implements Exception {
  /// Creates an overflow failure.
  const LogQueueOverflow(this.capacity);

  /// Configured entry limit.
  final int capacity;

  @override
  String toString() => 'LogQueueOverflow(capacity: $capacity)';
}

/// A bounded FIFO output for asynchronous batch destinations on Dart and web.
///
/// Capacity includes in-flight entries. Groups flatten into entries. The batch
/// list is immutable; entries and their metadata remain caller-owned values.
/// A failed batch is restored for explicit retry. Destinations should
/// commit atomically or tolerate duplicate delivery after partial failures.
/// Entry capacity does not bound message bytes or destination-owned work.
/// Draining yields an event-loop turn between batches, including when the
/// destination completes synchronously.
final class QueuedLogOutput extends LogOutput {
  /// Creates a bounded [QueuedLogOutput].
  ///
  /// The destination remains caller-owned. [capacity] defaults to `256`,
  /// [batchSize] defaults to `64`, and [overflowPolicy] defaults to
  /// [LogOverflowPolicy.dropOldest]. Throws [ArgumentError] if [capacity] is
  /// less than `1` or [batchSize] is outside `1..capacity`.
  QueuedLogOutput({
    required FutureOr<void> Function(List<LogEntry> entries) writeBatch,
    super.sanitizer,
    this.capacity = 256,
    this.batchSize = 64,
    this.overflowPolicy = LogOverflowPolicy.dropOldest,
    this.onError,
    this.turnScheduler,
  }) : _writeBatch = writeBatch {
    if (capacity < 1) throw ArgumentError.value(capacity, 'capacity');
    if (batchSize < 1 || batchSize > capacity) {
      throw ArgumentError.value(batchSize, 'batchSize');
    }
  }

  final FutureOr<void> Function(List<LogEntry>) _writeBatch;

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

  final _queue = ListQueue<LogEntry>();
  List<LogEntry> _active = const [];
  Future<void>? _flushFuture;
  Future<void>? _closeFuture;
  bool _scheduled = false;
  bool _explicitWaiter = false;
  bool _accepting = true;
  bool _closed = false;
  bool _automaticFailed = false;
  int _dropped = 0;

  /// Pending entries, including the active batch.
  int get pendingCount => _queue.length + _active.length;

  /// Entries discarded because of capacity overflow.
  int get droppedCount => _dropped;

  /// Whether closing has stopped new writes.
  bool get isClosing => !_accepting;

  /// Whether all accepted entries have drained and close completed.
  bool get isClosed => _closed;

  /// Attempts to enqueue [entry], returning `false` when overflow drops it.
  ///
  /// Writes after close begins throw [StateError]. An active batch is never
  /// evicted while the destination is processing it.
  bool tryWrite(LogEntry entry) {
    if (!_accepting) throw StateError('QueuedLogOutput is closing.');
    final sanitized = sanitizer?.sanitizeEntry(entry) ?? entry;
    if (!_accepting) return false;
    if (pendingCount >= capacity) {
      switch (overflowPolicy) {
        case LogOverflowPolicy.reject:
          throw LogQueueOverflow(capacity);
        case LogOverflowPolicy.dropNewest:
          _dropped++;
          return false;
        case LogOverflowPolicy.dropOldest:
          _dropped++;
          if (_queue.isEmpty) return false;
          _queue.removeFirst();
      }
    }
    _queue.add(sanitized);
    if (_queue.length >= batchSize) _scheduleFlush();
    return true;
  }

  @override
  void writeEntry(LogEntry entry) => tryWrite(entry);

  void _scheduleFlush() {
    if (_scheduled || _flushFuture != null || _automaticFailed) return;
    _scheduled = true;
    try {
      scheduleMicrotask(() {
        _scheduled = false;
        if (!_accepting || _queue.isEmpty || _flushFuture != null) return;
        _explicitWaiter = false;
        unawaited(
          _startFlush().then<void>(
            (_) {},
            onError: (Object error, StackTrace stack) {
              _automaticFailed = true;
              if (_explicitWaiter) return;
              if (onError case final handler?) {
                handler(error, stack);
              } else {
                Zone.current.handleUncaughtError(error, stack);
              }
            },
          ),
        );
      });
    } on Object {
      _scheduled = false;
      rethrow;
    }
  }

  /// Drains entries, including arrivals during the active flush.
  ///
  /// Concurrent callers share the same future. Failures preserve pending
  /// ownership for retry and propagate to explicit callers. A destination must
  /// not await flush or close of its own output, which creates a circular wait.
  @override
  Future<void> flush() {
    if (_flushFuture case final pending?) {
      _explicitWaiter = true;
      return pending;
    }
    if (_queue.isEmpty) return Future<void>.value();
    _explicitWaiter = true;
    return _startFlush();
  }

  Future<void> _startFlush() {
    _automaticFailed = false;
    return _flushFuture = Future<void>.microtask(_drain);
  }

  Future<void> _drain() async {
    try {
      while (_queue.isNotEmpty) {
        final take = _queue.length < batchSize ? _queue.length : batchSize;
        final entries = List<LogEntry>.generate(
          take,
          (_) => _queue.removeFirst(),
          growable: false,
        );
        _active = UnmodifiableListView<LogEntry>(entries);
        try {
          await _writeBatch(_active);
        } on Object {
          _active.reversed.forEach(_queue.addFirst);
          rethrow;
        } finally {
          _active = const [];
        }
        if (_queue.isNotEmpty) {
          final turn = Completer<void>();
          (turnScheduler ?? scheduleEventTurn)(turn.complete);
          await turn.future;
        }
      }
    } on Object {
      _automaticFailed = true;
      rethrow;
    } finally {
      _flushFuture = null;
    }
  }

  /// Stops writes and awaits delivery; the destination stays caller-owned.
  ///
  /// Successful and active close calls share a future. A failed close may be
  /// retried; new writes stay rejected while the retained batch awaits retry.
  Future<void> close() {
    if (_closeFuture case final pending?) return pending;
    _accepting = false;
    final completer = Completer<void>();
    _closeFuture = completer.future;
    unawaited(
      flush().then<void>(
        (_) {
          _closed = true;
          completer.complete();
        },
        onError: (Object error, StackTrace stack) {
          _closeFuture = null;
          completer.completeError(error, stack);
        },
      ),
    );
    return completer.future;
  }
}
