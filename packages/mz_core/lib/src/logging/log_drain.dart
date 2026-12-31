import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:mz_core/src/logging/log_models.dart';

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

/// The queue of a buffered output: writes its records in order, in batches, one
/// batch at a time, and a batch that failed again until it is written.
final class LogDrain<T extends Object> {
  /// Creates a drain that hands its batches to [write].
  LogDrain(
    this.write, {
    required this.batchSize,
    required this.maxBatchSize,
    required this.capacity,
    required this.overflowPolicy,
    required this.flushInterval,
    required this.retryDelay,
    required this.onError,
    this.startsAtOnce = false,
    this.betweenBatches,
  }) {
    if (flushInterval case final interval? when interval < Duration.zero) {
      throw ArgumentError.value(interval, 'flushInterval');
    }
    if (retryDelay case final delay? when delay <= Duration.zero) {
      throw ArgumentError.value(delay, 'retryDelay');
    }
  }

  static const _maxRetryDelay = Duration(seconds: 30);

  /// How many records wait for a destination that fails, without a [capacity].
  static const maxWhileFailing = 10000;

  /// Writes one batch, which cannot be changed.
  final FutureOr<void> Function(List<T> records) write;

  /// How many waiting records start a write.
  final int batchSize;

  /// How many records one write takes at most.
  final int maxBatchSize;

  /// How many records may be pending, or `null` for as many as there are while
  /// the destination works and [maxWhileFailing] while it does not.
  final int? capacity;

  /// What happens to a record beyond the limit.
  final LogOverflowPolicy overflowPolicy;

  /// How long records may wait for [batchSize] of them, or `null` for ever.
  final Duration? flushInterval;

  /// The time before the first retry, doubled for each one that fails, or
  /// `null` to wait for [flush].
  final Duration? retryDelay;

  /// Told of the failures that no caller of [flush] is told of.
  final LogErrorHandler? onError;

  /// Whether the record that completes a batch starts the write within [add].
  final bool startsAtOnce;

  /// Awaited before each further batch.
  final Future<void> Function()? betweenBatches;

  final _queue = ListQueue<T>();
  List<T> _active = const [];
  _Flush? _flushing;
  Future<void>? _closing;
  bool _isScheduled = false;
  bool _isClosing = false;
  bool _isClosed = false;
  int _dropped = 0;
  int _failures = 0;

  /// Ends the wait for a batch to fill, or for the next retry.
  Timer? _timer;

  /// The waiting records and those of the active batch.
  int get pendingCount => _queue.length + _active.length;

  /// How many records were lost because too many were pending.
  int get droppedCount => _dropped;

  /// Whether [close] was called.
  bool get isClosing => _isClosing;

  /// Whether [close] has completed.
  bool get isClosed => _isClosed;

  /// Takes [record], or returns `false` when it is dropped.
  ///
  /// It is written without a wait for others when it [isUrgent]. A record of
  /// the active batch is never dropped.
  bool add(T record, {bool isUrgent = false}) {
    if (_isClosing) throw StateError('The log output is closing.');
    final limit = capacity ?? (_failures > 0 ? maxWhileFailing : null);
    if (limit != null && pendingCount >= limit) {
      switch (overflowPolicy) {
        case LogOverflowPolicy.reject:
          throw LogQueueOverflow(limit);
        case LogOverflowPolicy.dropNewest:
          _dropped++;
          return false;
        case LogOverflowPolicy.dropOldest:
          _dropped++;
          if (_queue.isEmpty) return false;
          _queue.removeFirst();
      }
    }
    _queue.add(record);
    if (_failures > 0 || _flushing != null) return true;
    final isDue =
        isUrgent || _queue.length >= batchSize || _queue.length == capacity;
    if (isDue && startsAtOnce) {
      _startUnlessFailing();
    } else {
      _startAfter(isDue ? Duration.zero : flushInterval);
    }
    return true;
  }

  void _startAfter(Duration? wait) {
    if (wait == null || _isScheduled) return;
    if (wait > Duration.zero) {
      _timer ??= Timer(wait, _startUnlessFailing);
      return;
    }
    scheduleMicrotask(() {
      _isScheduled = false;
      _startUnlessFailing();
    });
    _isScheduled = true;
  }

  void _startUnlessFailing() {
    if (_failures == 0) _startUnlessBusy();
  }

  void _startUnlessBusy() {
    _stopTimer();
    if (!_isClosing && _queue.isNotEmpty && _flushing == null) _start();
  }

  /// Writes the pending records, and those that arrive meanwhile.
  ///
  /// Callers at the same time share one future. When a write fails, it
  /// completes with the error, and the records stay pending.
  Future<void> flush() {
    if (_queue.isEmpty && _flushing == null) return Future<void>.value();
    final flushing = (_flushing ?? _start())..hasCaller = true;
    return flushing.done.future;
  }

  _Flush _start() {
    _stopTimer();
    final flushing = _flushing = _Flush();
    unawaited(
      _writeAll().then<void>(
        (_) => flushing.done.complete(),
        onError: (Object error, StackTrace stack) {
          if (flushing.hasCaller) {
            flushing.done.completeError(error, stack);
          } else if (onError case final handler?) {
            handler(error, stack);
          } else {
            Zone.current.handleUncaughtError(error, stack);
          }
        },
      ),
    );
    return flushing;
  }

  Future<void> _writeAll() async {
    try {
      while (_queue.isNotEmpty) {
        _active = List.unmodifiable([
          for (var i = min(_queue.length, maxBatchSize); i > 0; i--)
            _queue.removeFirst(),
        ]);
        try {
          await write(_active);
          _failures = 0;
        } on Object {
          _active.reversed.forEach(_queue.addFirst);
          rethrow;
        } finally {
          _active = const [];
        }
        if (_queue.isNotEmpty) await betweenBatches?.call();
      }
    } on Object {
      _failures++;
      _retryLater();
      rethrow;
    } finally {
      _flushing = null;
    }
  }

  void _retryLater() {
    var wait = retryDelay;
    if (wait == null || _isClosing) return;
    for (var i = 1; i < _failures && wait! < _maxRetryDelay; i++) {
      wait *= 2;
    }
    if (wait! > _maxRetryDelay) wait = _maxRetryDelay;
    _timer = Timer(wait, _startUnlessBusy);
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  /// Takes no more records, writes the pending ones, and then calls
  /// [closeDestination].
  ///
  /// All calls share one future until it fails; then the next one tries again.
  Future<void> close([Future<void> Function()? closeDestination]) {
    if (_closing case final closing?) return closing;
    _isClosing = true;
    _stopTimer();
    final done = Completer<void>();
    _closing = done.future;
    var written = flush();
    if (closeDestination != null) {
      written = written.whenComplete(closeDestination);
    }
    unawaited(
      written.then<void>(
        (_) {
          _isClosed = true;
          done.complete();
        },
        onError: (Object error, StackTrace stack) {
          _closing = null;
          done.completeError(error, stack);
        },
      ),
    );
    return done.future;
  }
}

class _Flush {
  final done = Completer<void>();

  /// Whether a caller of [LogDrain.flush] is told how it ends.
  bool hasCaller = false;
}
