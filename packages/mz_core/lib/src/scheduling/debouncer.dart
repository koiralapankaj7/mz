/// @docImport 'throttler.dart';
library;

import 'dart:async';

/// A `void` callback function type.
typedef DebouncerCallback = void Function();

/// A debounce-able function that takes a parameter and returns a Future.
///
/// Used by [Debouncer.debounceAsync] for type-safe async debouncing operations.
typedef Debounceable<S, T> = Future<S?> Function(T parameter);

final class _DebouncerOperation {
  _DebouncerOperation(this.tag, this.duration, this.callback, this.zone);
  final String tag;
  Duration duration;
  DebouncerCallback callback;
  Zone? zone;
  Timer? timer;
  int armGeneration = 0;
  bool armScheduled = false;
  bool cancelled = false;

  void scheduleArm(Zone currentZone) {
    final generation = ++armGeneration;
    armScheduled = true;
    zone = currentZone;
    try {
      scheduleMicrotask(() => armTimer(generation));
    } on Object {
      armScheduled = false;
      zone = null;
      if (identical(Debouncer._operations[tag], this)) {
        Debouncer._operations.remove(tag);
      }
      rethrow;
    }
  }

  void armTimer(int generation) {
    if (armGeneration != generation) return;
    armScheduled = false;
    zone = null;
    if (cancelled || timer != null) return;
    if (!identical(Debouncer._operations[tag], this)) return;
    try {
      timer = Timer(duration, onFire);
    } on Object {
      if (identical(Debouncer._operations[tag], this)) {
        Debouncer._operations.remove(tag);
      }
      rethrow;
    }
  }

  void onFire() {
    timer = null;
    if (cancelled || !identical(Debouncer._operations[tag], this)) return;
    Debouncer._operations.remove(tag);
    callback();
  }

  void cancel() {
    cancelled = true;
    armGeneration++;
    armScheduled = false;
    zone = null;
    timer?.cancel();
    timer = null;
  }
}

// Pending async debounce ownership ends before invoking the user's function.
final class _DebounceTimer {
  _DebounceTimer(this.function, Duration duration, void Function() onReady) {
    _timer = Timer(duration, () {
      onReady();
      _completer.complete(true);
    });
  }

  final Function function;
  late final Timer _timer;
  final _completer = Completer<bool>();

  Future<bool> get future => _completer.future;

  void cancel() {
    _timer.cancel();
    if (!_completer.isCompleted) _completer.complete(false);
  }
}

/// Delays function calls either through an owner-scoped instance or by global
/// string tag until calls pause for a specified duration.
///
/// If another call arrives before the duration elapses, the pending timer
/// resets. Instantiating `Debouncer(duration)` is preferred when a single
/// owner (such as a controller or widget state) controls the lifetime and
/// calls [dispose] on teardown. The static tag methods ([Debouncer.debounce],
/// [Debouncer.debounceAsync], [Debouncer.cancel]) coordinate across call sites
/// by tag, canceling each tag when its owner disposes.
///
/// ### Ownership and lifecycle
///
/// Owner-scoped instances must be disposed with [dispose] when no longer
/// needed so pending timers do not outlive their owner. Calling [dispose] more
/// than once is safe and has no effect.
///
/// ```dart
/// final debouncer = Debouncer(const Duration(milliseconds: 200));
/// debouncer(() => runSearch('flutter'));
/// debouncer.cancelPending(); // clears timer without disposing
/// debouncer.dispose();
/// ```
///
/// See also:
///
/// * [Throttler], which limits execution frequency instead of delaying.
final class Debouncer {
  /// Creates an owner-scoped debouncer that delays calls by [duration].
  ///
  /// Throws [ArgumentError] if [duration] is negative.
  Debouncer(this.duration) {
    _validateDuration(duration);
  }

  /// The delay applied before executing the latest callback.
  final Duration duration;

  DebouncerCallback? _action;
  Timer? _timer;
  Zone? _armZone;
  int _armGeneration = 0;
  bool _armScheduled = false;
  bool _disposed = false;

  /// Whether a debounced callback is currently waiting to execute.
  bool get isPending => _action != null;

  /// Whether this debouncer has been disposed.
  bool get isDisposed => _disposed;

  /// Schedules [action] to run after [duration] elapses with no further calls.
  ///
  /// Cancels any previously pending timer on this instance. If [duration] is
  /// [Duration.zero], [action] runs immediately and synchronously. No-op when
  /// [isDisposed].
  void call(DebouncerCallback action) {
    if (_disposed) return;
    if (duration == Duration.zero) {
      cancelPending();
      action();
      return;
    }
    if (_timer != null) {
      _timer!.cancel();
      _timer = null;
    }
    _action = action;
    if (!_armScheduled || !identical(_armZone, Zone.current)) {
      final generation = ++_armGeneration;
      _armScheduled = true;
      _armZone = Zone.current;
      try {
        scheduleMicrotask(() => _armTimer(generation));
      } on Object {
        cancelPending();
        rethrow;
      }
    }
  }

  void _armTimer(int generation) {
    if (_armGeneration != generation) return;
    _armScheduled = false;
    _armZone = null;
    if (_disposed || _action == null || _timer != null) return;
    try {
      _timer = Timer(duration, _onTimer);
    } on Object {
      cancelPending();
      rethrow;
    }
  }

  void _onTimer() {
    _timer = null;
    final action = _action;
    if (_disposed || action == null) return;
    _action = null;
    action();
  }

  /// Cancels any pending callback without disposing this debouncer.
  ///
  /// Named [cancelPending] to avoid colliding with static [cancel] (`tag`).
  void cancelPending() {
    _action = null;
    _timer?.cancel();
    _timer = null;
    _armGeneration++;
    _armScheduled = false;
    _armZone = null;
  }

  /// Cancels any pending callback and prevents future calls.
  ///
  /// Idempotent.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    cancelPending();
  }

  static final Map<String, _DebouncerOperation> _operations = {};
  static final Map<String, _DebounceTimer> _asyncOperations = {};

  static void _validateDuration(Duration duration) {
    if (duration < Duration.zero) {
      throw ArgumentError.value(
        duration,
        'duration',
        'Must not be negative.',
      );
    }
  }

  static void _cancelTag(String tag) {
    if (_operations.isNotEmpty) {
      _operations.remove(tag)?.cancel();
    }
    if (_asyncOperations.isNotEmpty) {
      _asyncOperations.remove(tag)?.cancel();
    }
  }

  /// Delays execution of [onExecute] until calls stop for [duration].
  ///
  /// Each call with the same [tag] cancels any previous pending sync or async
  /// operation under [tag] and starts a new timer. If [duration] is
  /// [Duration.zero], [onExecute] executes immediately and synchronously.
  ///
  /// Throws [ArgumentError] if [duration] is negative.
  static void debounce(
    String tag,
    Duration duration,
    DebouncerCallback onExecute,
  ) {
    _validateDuration(duration);
    if (_asyncOperations.isNotEmpty) {
      _asyncOperations.remove(tag)?.cancel();
    }
    if (duration == Duration.zero) {
      if (_operations.isNotEmpty) _operations.remove(tag)?.cancel();
      onExecute();
      return;
    }
    final existing = _operations[tag];
    if (existing != null) {
      if (existing.timer != null) {
        existing.timer!.cancel();
        existing.timer = null;
      }
      existing
        ..duration = duration
        ..callback = onExecute;
      if (!existing.armScheduled || !identical(existing.zone, Zone.current)) {
        existing.scheduleArm(Zone.current);
      }
      return;
    }
    final operation = _DebouncerOperation(
      tag,
      duration,
      onExecute,
      Zone.current,
    );
    _operations[tag] = operation;
    operation.scheduleArm(Zone.current);
  }

  /// Returns a debounced async function with type-safe return values.
  ///
  /// The returned function delays execution until calls stop for [duration]
  /// (defaulting to `500` milliseconds). Each new call cancels any pending
  /// synchronous or asynchronous operation for [tag] and resets the timer.
  /// Canceled calls resolve to `null`. Timer ownership ends before [function]
  /// runs; running futures are caller-owned and cannot be canceled by this
  /// utility.
  ///
  /// Throws [ArgumentError] if [duration] is negative.
  static Debounceable<S, T> debounceAsync<S, T>(
    String tag,
    Debounceable<S, T> function, {
    Duration? duration,
  }) {
    final delay = duration ?? const Duration(milliseconds: 500);
    _validateDuration(delay);
    if (delay == Duration.zero) {
      return (T parameter) async {
        _cancelTag(tag);
        return function(parameter);
      };
    }
    return (T parameter) async {
      _cancelTag(tag);
      late final _DebounceTimer operation;
      operation = _DebounceTimer(function, delay, () {
        if (identical(_asyncOperations[tag], operation)) {
          _asyncOperations.remove(tag);
        }
      });
      _asyncOperations[tag] = operation;
      if (!await operation.future) return null;
      return function(parameter);
    };
  }

  /// Fires the sync callback for [tag] immediately without canceling its timer.
  ///
  /// Calling [flush] both executes immediately and cancels the pending timer.
  /// Does nothing if no sync operation exists for [tag].
  static void fire(String tag) {
    _operations[tag]?.callback();
  }

  /// Fires the pending sync callback for [tag] immediately and cancels its
  /// timer so it does not run a second time.
  ///
  /// Does nothing if no sync operation exists for [tag].
  static void flush(String tag) {
    final operation = _operations.remove(tag);
    if (operation == null) return;
    operation.cancel();
    operation.callback();
  }

  /// Fires the pending async function for [tag] immediately without canceling
  /// its timer.
  ///
  /// Returns a function that resolves to `null` if no pending async operation
  /// exists for [tag] or if its function signature does not match `S`/`T`.
  static Debounceable<S, T> fireAsync<S, T>(String tag) {
    return (T parameter) async {
      final entry = _asyncOperations[tag];
      if (entry != null) {
        final Object fn = entry.function;
        if (fn is Debounceable<S, T>) {
          return fn(parameter);
        }
      }
      return null;
    };
  }

  /// Cancels any active sync or async debounce operation with [tag].
  static void cancel(String tag) => _cancelTag(tag);

  /// Cancels all active sync and async debounce operations across the isolate.
  static void cancelAll() {
    for (final operation in _operations.values) {
      operation.cancel();
    }
    _operations.clear();
    for (final operation in _asyncOperations.values) {
      operation.cancel();
    }
    _asyncOperations.clear();
  }

  /// Returns the number of active debounce operations.
  static int count() {
    return _operations.length + _asyncOperations.length;
  }

  /// Returns whether a debounce operation with [tag] is currently active.
  static bool isActive(String tag) {
    return _operations.containsKey(tag) || _asyncOperations.containsKey(tag);
  }
}
