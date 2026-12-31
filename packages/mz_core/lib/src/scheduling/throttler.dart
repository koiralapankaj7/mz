/// @docImport 'debouncer.dart';
library;

import 'dart:async';

final class _ThrottlerOperation {
  _ThrottlerOperation(this.interval, this.onComplete);

  final Duration interval;
  final void Function() onComplete;
  void Function()? action;
  Zone? actionZone;
  Timer? timer;

  bool get isBusy => timer != null;

  void call(void Function() newAction, {bool immediateCall = true}) {
    action = newAction;
    actionZone = Zone.current;
    if (timer != null) return;
    try {
      timer = Timer(interval, _onTimerComplete);
    } on Object {
      action = null;
      actionZone = null;
      onComplete();
      rethrow;
    }
    if (immediateCall) {
      try {
        _executeAction();
      } on Object {
        cancel();
        onComplete();
        rethrow;
      }
    }
  }

  void _executeAction() {
    final callback = action;
    action = null;
    actionZone = null;
    callback?.call();
  }

  void _executeTrailingAction() {
    final callback = action;
    final zone = actionZone;
    action = null;
    actionZone = null;
    if (callback == null) return;
    if (zone != null) {
      zone.runGuarded(callback);
    } else {
      callback();
    }
  }

  void _onTimerComplete() {
    if (action == null) {
      timer = null;
      actionZone = null;
      onComplete();
      return;
    }
    timer = null;
    try {
      timer = Timer(interval, _onTimerComplete);
    } on Object {
      action = null;
      actionZone = null;
      onComplete();
      rethrow;
    }
    _executeTrailingAction();
  }

  void cancel() {
    action = null;
    actionZone = null;
    timer?.cancel();
    timer = null;
  }
}

/// Limits function call frequency to at most once per interval, either through
/// an owner-scoped instance or by global string tag.
///
/// Unlike [Debouncer], which delays execution until calls stop, [Throttler]
/// executes on the leading edge by default and coalesces subsequent calls
/// during the interval into at most one trailing run.
///
/// Instantiating `Throttler(duration)` is preferred when a single owner (such
/// as a controller or widget state) controls the lifetime and calls [dispose]
/// on teardown. The static tag methods ([Throttler.throttle],
/// [Throttler.cancel]) coordinate across call sites by tag, canceling each tag
/// individually when its owner disposes.
///
/// ### Ownership and lifecycle
///
/// Owner-scoped instances must be disposed with [dispose] when no longer
/// needed so pending interval timers do not leak. Calling [dispose] more than
/// once is safe and has no effect.
///
/// ```dart
/// final throttler = Throttler(const Duration(milliseconds: 100));
/// throttler(() => onScroll()); // leading edge runs immediately
/// throttler(() => onScroll()); // coalesced into trailing run
/// throttler.dispose();
/// ```
///
/// See also:
///
/// * [Debouncer], which delays execution until calls stop.
final class Throttler {
  /// Creates an owner-scoped throttler with interval [duration].
  ///
  /// [immediateCall] controls whether calls execute on the leading edge by
  /// default and defaults to `true`. Throws [ArgumentError] if [duration] is
  /// negative.
  Throttler(this.duration, {bool immediateCall = true})
    : _defaultImmediateCall = immediateCall {
    _validateDuration(duration);
  }

  /// Minimum interval between consecutive executions.
  final Duration duration;

  final bool _defaultImmediateCall;
  _ThrottlerOperation? _operation;
  bool _disposed = false;

  /// Whether this throttler currently has an active interval timer.
  bool get isPending => _operation?.isBusy ?? false;

  /// Whether this throttler has been disposed.
  bool get isDisposed => _disposed;

  /// Throttles execution of [action] using [duration].
  ///
  /// Uses [immediateCall] if supplied, otherwise the constructor's default.
  /// Leading calls execute synchronously in the caller's zone; trailing
  /// callbacks execute and report uncaught errors in the trailing caller's
  /// [Zone]. No-op when [isDisposed].
  void call(void Function() action, {bool? immediateCall}) {
    if (_disposed) return;
    final op = _operation;
    if (op != null && op.timer != null) {
      op
        ..action = action
        ..actionZone = Zone.current;
      return;
    }
    (op ?? (_operation = _createOperation())).call(
      action,
      immediateCall: immediateCall ?? _defaultImmediateCall,
    );
  }

  /// Cancels any pending interval or trailing callback without disposing this
  /// throttler.
  ///
  /// Named [cancelPending] to avoid colliding with static [cancel] (`tag`).
  void cancelPending() {
    _operation?.cancel();
    _operation = null;
  }

  /// Cancels any pending throttle interval and prevents future calls.
  ///
  /// Idempotent.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    cancelPending();
  }

  _ThrottlerOperation _createOperation() {
    late final _ThrottlerOperation operation;
    return operation = _ThrottlerOperation(duration, () {
      if (identical(_operation, operation)) {
        _operation = null;
      }
    });
  }

  static final Map<String, _ThrottlerOperation> _operations = {};

  static void _validateDuration(Duration duration) {
    if (duration < Duration.zero) {
      throw ArgumentError.value(
        duration,
        'duration',
        'Must not be negative.',
      );
    }
  }

  /// Throttles execution of [action] for the given [tag].
  ///
  /// Throws [ArgumentError] if [duration] is negative.
  ///
  /// If [immediateCall] is `true` (default), [action] executes immediately on
  /// the first call and subsequent calls during [duration] overwrite the
  /// trailing slot. If [immediateCall] is `false`, [action] runs after
  /// [duration] elapses.
  ///
  /// Runs of one tag are always at least [duration] apart. A queued (trailing)
  /// run starts a new interval; the tag is released once an interval ends with
  /// nothing queued.
  ///
  /// The timer is reserved before a leading or trailing callback, so reentrant
  /// calls queue normally. A synchronous leading failure cancels that
  /// operation and is rethrown; trailing callbacks execute and report uncaught
  /// errors in the trailing caller's [Zone], and the interval they started
  /// still applies.
  static void throttle(
    String tag,
    Duration duration,
    void Function() action, {
    bool immediateCall = true,
  }) {
    _validateDuration(duration);
    final existing = _operations[tag];
    if (existing != null) {
      if (existing.timer != null) {
        existing
          ..action = action
          ..actionZone = Zone.current;
        return;
      }
      existing.call(action, immediateCall: immediateCall);
      return;
    }
    late final _ThrottlerOperation operation;
    operation = _ThrottlerOperation(duration, () {
      if (identical(_operations[tag], operation)) {
        _operations.remove(tag);
      }
    });
    _operations[tag] = operation;
    operation.call(action, immediateCall: immediateCall);
  }

  /// Cancels the throttle operation for [tag].
  static void cancel(String tag) {
    _operations.remove(tag)?.cancel();
  }

  /// Cancels all active throttle operations across the isolate.
  static void cancelAll() {
    for (final operation in _operations.values) {
      operation.cancel();
    }
    _operations.clear();
  }

  /// Returns the number of active throttle operations.
  static int count() => _operations.length;

  /// Returns whether a throttle operation with [tag] is currently active.
  static bool isActive(String tag) => _operations.containsKey(tag);

  /// Returns whether the throttle for [tag] is currently in a throttling
  /// period (blocking immediate execution).
  static bool isBusy(String tag) => _operations[tag]?.isBusy ?? false;
}
