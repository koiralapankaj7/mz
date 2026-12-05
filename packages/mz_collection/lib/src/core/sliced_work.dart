// Copyright (c) 2025, the MZ Collection project authors.
// Use of this source code is governed by a BSD-style license.

/// Work done in steps, either in slices of at most [SlicedWork.budget]
/// with a yield between them (`run`) or all at once (`finish`).
library;

import 'dart:async';

/// One step of [SlicedWork]: does some work and returns true when all of
/// it is done.
///
/// A long step should ask [expired] now and then (say every 256 items) and
/// return false once it is true, keeping its position for the next step.
/// While [SlicedWork.finish] runs, [expired] is always false.
typedef SliceStep = bool Function(bool Function() expired);

/// Work split into steps that run in slices between yields, so a large
/// computation (filtering 100k items, filling sections) never blocks one
/// frame for long.
///
/// [run] calls [step] until the budget of the slice is spent, yields
/// (`yieldSlice`, next event loop turn by default) and goes on until the
/// step reports it is done. [finish] does what is left at once, for
/// example when a later edit needs the result now. Either way [onDone]
/// runs once, then [done] completes.
///
/// ```dart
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
/// // ...
/// work.finish(); // when the result is needed before the slices end
/// ```
class SlicedWork {
  /// Creates work done by calling [step] until it returns true.
  SlicedWork(
    this.step, {
    this.onDone,
    this.budget = const Duration(milliseconds: 4),
    Future<void> Function()? yieldSlice,
  }) : _yieldSlice = yieldSlice ?? _nextTurn;

  /// Does the next part of the work; true when the work is done.
  final SliceStep step;

  /// Runs once when the work is done, before [done] completes.
  final void Function()? onDone;

  /// Most time one slice of [run] spends before it yields.
  final Duration budget;

  final Future<void> Function() _yieldSlice;

  static Future<void> _nextTurn() => Future<void>.delayed(Duration.zero);

  static bool _never() => false;

  final _completer = Completer<void>();
  bool _finished = false;

  /// Completes after [onDone] once the work is done.
  Future<void> get done => _completer.future;

  /// Whether the work is done.
  bool get isDone => _finished;

  /// Does the work in slices of at most [budget], yielding between them.
  ///
  /// Returns when the work is done, also when [finish] did the rest
  /// meanwhile. A step that throws stops the work: the error goes to the
  /// returned future and [done] does not complete.
  Future<void> run() async {
    while (!_finished) {
      final watch = Stopwatch()..start();
      if (step(() => watch.elapsed > budget)) {
        _complete();
        return;
      }
      await _yieldSlice();
    }
  }

  /// Does what is left of the work now; does nothing when it is done.
  void finish() {
    if (_finished) return;
    while (!step(_never)) {}
    _complete();
  }

  void _complete() {
    if (_finished) return;
    _finished = true;
    onDone?.call();
    _completer.complete();
  }
}
