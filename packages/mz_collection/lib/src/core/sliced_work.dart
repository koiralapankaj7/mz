// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Cooperative frame-sliced work runner executing step-based jobs within a
/// time budget.
library;

import 'dart:async';

/// Signature for one incremental step of [SlicedWork].
///
/// Performs a chunk of work and returns `true` once the entire job is complete.
/// Long-running steps should check [expired] periodically (for example every
/// 256 items) and return `false` once it returns `true`, preserving cursor
/// state for the next slice. While [SlicedWork.finish] is running, [expired]
/// always returns `false`.
typedef SliceStep = bool Function(bool Function() expired);

/// Cooperative runner that executes a step-based computation in bounded time
/// slices between asynchronous yields.
///
/// Prevents heavy rebuilds (such as filtering 100k items or populating large
/// sections) from blocking a single frame. Calling [run] repeatedly executes
/// [step] until [budget] elapses, yields via the configured slice callback
/// (the next event-loop turn by default), and continues until [step] returns
/// `true`. Calling [finish] completes any remaining work synchronously (for
/// example when a subsequent mutation requires an immediate result). In either
/// case, [onDone] runs once before [done] completes.
///
/// ```dart
/// import 'dart:async';
/// import 'package:mz_collection/mz_collection.dart';
///
/// var next = 0;
/// final work = SlicedWork((expired) {
///   while (next < items.length) {
///     results[next] = test(items[next]);
///     next++;
///     if (next & 255 == 0 && expired()) return false;
///   }
///   return true;
/// }, onDone: applyResults);
/// unawaited(work.run());
/// // Finish synchronously if the result is needed before slices complete:
/// work.finish();
/// ```
class SlicedWork {
  /// Creates a [SlicedWork] runner that calls [step] until it returns `true`.
  ///
  /// [budget] defaults to `4ms`. When [yieldSlice] is `null`, yields to the
  /// next event-loop turn via `Future<void>.delayed(Duration.zero)`.
  SlicedWork(
    this.step, {
    this.onDone,
    this.budget = const Duration(milliseconds: 4),
    Future<void> Function()? yieldSlice,
  }) : _yieldSlice = yieldSlice ?? _nextTurn;

  /// The incremental step callback executed on each slice until it returns
  /// `true`.
  final SliceStep step;

  /// Optional completion callback called once when [step] finishes, immediately
  /// before [done] completes.
  ///
  /// Defaults to `null`.
  final void Function()? onDone;

  /// Maximum duration spent in one slice of [run] before yielding.
  ///
  /// Defaults to `const Duration(milliseconds: 4)`.
  final Duration budget;

  final Future<void> Function() _yieldSlice;

  static Future<void> _nextTurn() => Future<void>.delayed(Duration.zero);

  static bool _never() => false;

  Completer<void>? _completer;
  (Object, StackTrace)? _doneError;
  Completer<void>? _running;
  bool _finished = false;

  /// A future that completes after [onDone] once the work finishes.
  Future<void> get done {
    if (_completer case final c?) return c.future;
    if (_finished) {
      if (_doneError case (final error, final stack)) {
        return Future<void>.error(error, stack);
      }
      return Future<void>.value();
    }
    return (_completer = Completer<void>()).future;
  }

  /// Whether the work has completed.
  bool get isDone => _finished;

  /// Executes the work in slices of at most [budget], yielding between slices.
  ///
  /// Concurrent calls while already running join the in-flight run instead of
  /// stepping [step] concurrently. Completes once [step] returns `true` or once
  /// [finish] drains the remaining work synchronously. If [step] throws,
  /// execution stops, the returned future completes with that error, and [done]
  /// does not complete.
  Future<void> run() {
    if (_finished) return Future<void>.value();
    if (_running case final active?) return active.future;
    final runCompleter = Completer<void>();
    _running = runCompleter;
    unawaited(_runLoop(runCompleter));
    return runCompleter.future;
  }

  Future<void> _runLoop(Completer<void> runCompleter) async {
    try {
      while (!_finished) {
        final watch = Stopwatch()..start();
        if (step(() => watch.elapsed > budget)) {
          _complete();
          break;
        }
        if (_finished) break;
        await _yieldSlice();
      }
      if (identical(_running, runCompleter)) _running = null;
      if (!runCompleter.isCompleted) runCompleter.complete();
    } catch (error, stack) {
      if (identical(_running, runCompleter)) _running = null;
      if (!runCompleter.isCompleted) runCompleter.completeError(error, stack);
    }
  }

  /// Synchronously executes all remaining work immediately.
  ///
  /// Does nothing if [isDone] is already `true`.
  void finish() {
    if (_finished) return;
    while (!step(_never)) {}
    _complete();
  }

  void _complete() {
    if (_finished) return;
    _finished = true;
    try {
      onDone?.call();
    } catch (error, stack) {
      _doneError = (error, stack);
      if (_completer case final c? when !c.isCompleted) {
        c.completeError(error, stack);
      }
      rethrow;
    }
    if (_completer case final c? when !c.isCompleted) {
      c.complete();
    }
  }
}
