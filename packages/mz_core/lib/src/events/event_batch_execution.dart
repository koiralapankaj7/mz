import 'dart:async';
import 'dart:collection';

import 'package:mz_core/src/events/event_ownership.dart';

/// An original input and its failure, or `null` when not yet attempted.
typedef EventBatchFailure<E, F> = ({E event, F? error});

/// Executes one batch attempt without depending on event or Flutter types.
///
/// Inputs reach callbacks directly. Sequential synchronous work runs without
/// per-item microtask hops; asynchronous work resumes in input order.
/// Concurrent results retain input order; failures record completion order.
/// Eager
/// errors do not cancel started work. Physical completion includes all
/// children.
class EventBatchExecution<E, F extends Object> {
  /// Creates a single-use attempt with caller-owned callbacks and inputs.
  ///
  /// [eagerError] defaults to `true` and [concurrent] defaults to `false`.
  EventBatchExecution({
    required this.events,
    required this.action,
    required this.failure,
    required this.batchFailure,
    required this.physicalCompletion,
    this.eagerError = true,
    this.concurrent = false,
  });

  /// Original inputs, snapshotted when execution begins.
  final Iterable<E> events;

  /// The callback that executes one input event and returns its logical
  /// result.
  final FutureOr<Object?> Function(E event) action;

  /// The callback that captures a child's physical completion immediately
  /// after its action starts.
  final Future<Object?> Function(E event, Future<Object?> action)
  physicalCompletion;

  /// The callback translating a failed action into the caller's error type.
  ///
  /// A translator that throws fails the batch with its original error and
  /// stack instead of manufacturing an untranslated retry entry. Concurrent
  /// failure observed before logical completion takes precedence over
  /// aggregation. Late errors are observed without replacing an already
  /// delivered result.
  final F Function(E event, Object error, StackTrace stackTrace) failure;

  /// The callback building the caller's aggregate failure and retry boundary.
  ///
  /// If this factory throws, its original error and stack fail the batch.
  /// Physical settlement continues independently of factory failure.
  final Object Function(List<EventBatchFailure<E, F>> pending) batchFailure;

  /// Whether failure stops sequential work or returns concurrently early.
  ///
  /// Defaults to `true`.
  final bool eagerError;

  /// Whether every input starts together.
  ///
  /// Defaults to `false`.
  final bool concurrent;

  final _lifetime = EventActionLifetime();
  final _settlement = EventBatchSettlement();
  var _started = false;
  List<EventBatchFailure<E, F>>? _failures;

  /// Starts execution once; subsequent calls throw a [StateError] before
  /// calling any input again.
  Future<List<Object?>> run() {
    if (_started) throw StateError('Batch attempt has already started');
    _started = true;
    final result = concurrent ? _runConcurrent() : _runSequential();
    _settlement.capture(result, _lifetime);
    return result;
  }

  /// Captures settlement separately from a possibly eager logical result.
  Future<Object?> completionFor(Future<Object?> result) =>
      _settlement.completionFor(result);

  FutureOr<Object?> _action(E event) {
    final result = action(event);
    if (result case final Future<Object?> future) {
      try {
        final physical = physicalCompletion(event, future);
        if (concurrent || !identical(physical, future)) {
          unawaited(_lifetime.track(physical));
        }
      } on Object {
        unawaited(_lifetime.track(future));
        rethrow;
      }
    }
    return result;
  }

  Future<List<Object?>> _runSequential() async {
    final queue = ListQueue<E>.from(events);
    final results = <Object?>[];
    if (_process(queue, results) case final Future<void> pending) {
      await pending;
    }
    if (_failures case final pending?) {
      _throwBatch(List<EventBatchFailure<E, F>>.unmodifiable(pending));
    }
    return results;
  }

  FutureOr<void> _process(
    ListQueue<E> queue,
    List<Object?> results,
  ) {
    while (queue.isNotEmpty) {
      final event = queue.removeFirst();
      try {
        final result = _action(event);
        if (result case final Future<Object?> future) {
          return _continue(future, event, queue, results);
        }
        results.add(result);
      } on Object catch (error, stackTrace) {
        _failed(event, error, stackTrace, queue);
      }
    }
  }

  Future<void> _continue(
    Future<Object?> result,
    E event,
    ListQueue<E> queue,
    List<Object?> results,
  ) async {
    try {
      results.add(await result);
    } on Object catch (error, stackTrace) {
      _failed(event, error, stackTrace, queue);
    }
    return _process(queue, results);
  }

  void _failed(
    E event,
    Object error,
    StackTrace stackTrace,
    ListQueue<E> queue,
  ) {
    final translated = failure(event, error, stackTrace);
    if (eagerError) {
      _throwBatch(
        List<EventBatchFailure<E, F>>.unmodifiable([
          (event: event, error: translated),
          ...queue.map((event) => (event: event, error: null)),
        ]),
      );
    }
    (_failures ??= []).add((event: event, error: translated));
  }

  Never _throwBatch(List<EventBatchFailure<E, F>> pending) =>
      Error.throwWithStackTrace(batchFailure(pending), StackTrace.current);

  Future<List<Object?>> _runConcurrent() async {
    final inputs = events.toList();
    ({Object error, StackTrace stackTrace})? callbackFailure;
    final futures = inputs.map((event) async {
      try {
        return await _action(event);
      } on Object catch (error, stackTrace) {
        try {
          final translated = failure(event, error, stackTrace);
          (_failures ??= []).add((event: event, error: translated));
        } on Object catch (error, stackTrace) {
          callbackFailure ??= (error: error, stackTrace: stackTrace);
          rethrow;
        }
        rethrow;
      }
    }).toList();
    try {
      return await Future.wait(futures, eagerError: eagerError);
    } on Object {
      if (callbackFailure case (:final error, :final stackTrace)?) {
        Error.throwWithStackTrace(error, stackTrace);
      }
      _throwBatch(List<EventBatchFailure<E, F>>.unmodifiable(_failures!));
    }
  }
}
