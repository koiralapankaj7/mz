import 'dart:async';
import 'dart:collection';

import 'package:mz_core/src/events/event_token.dart' show EventToken;

/// Identity-based admissions indexed by their registered cancellation token.
class EventOwnership<A extends Object> {
  /// Creates ownership with typed cancellation, pause, and dispatch callbacks.
  EventOwnership({
    required this.onCancelled,
    required this.onChanged,
    this.onPaused,
  });

  /// The callback that applies token cancellation to one still-owned
  /// admission.
  final void Function(A admission) onCancelled;

  /// Optional callback notified when an owned token transitions into the
  /// paused state.
  final void Function(A admission)? onPaused;

  /// The callback that reconsiders dispatch after any observed token-state
  /// change.
  final void Function() onChanged;

  final _admissions = LinkedHashMap<A, EventToken?>.identity();
  final _tokens = LinkedHashMap<EventToken, _TokenGroup<A>>.identity();
  bool _closed = false;

  /// Number of logically owned admissions, including retry waits.
  int get admissionCount => _admissions.length;

  /// Number of owned token registrations.
  int get tokenCount => _tokens.length;

  /// Stable identity snapshot for owner cancellation or diagnostics.
  List<A> get admissions => List<A>.unmodifiable(_admissions.keys);

  /// Whether any currently owned admission outside [excluding] holds [token].
  bool hasOtherAdmissionsForToken(
    EventToken token, {
    required Iterable<A> excluding,
  }) {
    final group = _tokens[token];
    if (group == null) return false;
    final excluded = Set<A>.identity()..addAll(excluding);
    for (final admission in group.admissions) {
      if (!excluded.contains(admission)) return true;
    }
    return false;
  }

  /// Registers once, preserving the token captured at attachment.
  void attach(A admission, EventToken? token) {
    if (_closed) throw StateError('Event ownership is closed');
    if (_admissions.containsKey(admission)) return;
    if (token == null) {
      _admissions[admission] = null;
      return;
    }
    if (_tokens[token] case final group?) {
      if (group.registering) {
        throw StateError('Token registration is already in progress');
      }
      _admissions[admission] = token;
      group.admissions.add(admission);
      return;
    }
    final group = _TokenGroup<A>(this, token);
    _admissions[admission] = token;
    group.admissions.add(admission);
    _tokens[token] = group;
    try {
      token.addStateListener(group.listener);
      group.registering = false;
      if (group._owner == null) {
        group.release();
        token.removeStateListener(group.listener);
      }
    } on Object catch (error, stackTrace) {
      if (identical(_tokens[token], group)) _tokens.remove(token);
      for (final owned in group.admissions) {
        if (identical(_admissions[owned], token)) _admissions.remove(owned);
      }
      group.release();
      EventCallbackErrors()
        ..invoke(() => Error.throwWithStackTrace(error, stackTrace))
        ..invoke(() => token.removeStateListener(group.listener))
        ..rethrowIfPresent();
    }
  }

  /// Releases the exact token originally registered, once.
  void detach(A admission) {
    final token = _admissions.remove(admission);
    if (token == null) return;
    final group = _tokens[token];
    if (group == null) return;
    group.admissions.remove(admission);
    if (group.admissions.isEmpty) {
      _tokens.remove(token);
      group.release();
      token.removeStateListener(group.listener);
    }
  }

  void _onTokenChanged(EventToken token) {
    if (_closed) return;
    final errors = EventCallbackErrors();
    if (token.isCancelled) {
      final affected = _tokens[token]?.admissions.toList() ?? <A>[];
      for (final admission in affected) {
        if (identical(_admissions[admission], token)) {
          errors.invoke(() => onCancelled(admission));
        }
      }
    } else if (token.isPaused) {
      if (onPaused case final notifyPaused?) {
        final affected = _tokens[token]?.admissions.toList() ?? <A>[];
        for (final admission in affected) {
          if (identical(_admissions[admission], token)) {
            errors.invoke(() => notifyPaused(admission));
          }
        }
      }
    }
    errors
      ..invoke(onChanged)
      ..rethrowIfPresent();
  }

  /// Cancels every captured admission and releases all registrations.
  ///
  /// Reentrant attachment is rejected. Every callback is attempted before the
  /// first error is rethrown; detachment during callbacks is supported.
  void close(void Function(A admission) cancel) {
    if (_closed) return;
    _closed = true;
    final errors = EventCallbackErrors();
    for (final admission in _admissions.keys.toList()) {
      if (_admissions.containsKey(admission)) {
        errors.invoke(() => cancel(admission));
      }
    }
    _admissions.clear();
    final groups = _tokens.entries.toList();
    _tokens.clear();
    for (final MapEntry(key: token, value: group) in groups) {
      group.release();
      errors.invoke(() => token.removeStateListener(group.listener));
    }
    errors.rethrowIfPresent();
  }
}

class _TokenGroup<A extends Object> {
  _TokenGroup(this._owner, this.token) {
    listener = () => _owner?._onTokenChanged(token);
  }
  EventOwnership<A>? _owner;
  final EventToken token;
  late final void Function() listener;
  final admissions = LinkedHashSet<A>.identity();
  bool registering = true;

  void release() {
    _owner = null;
    admissions.clear();
  }
}

/// Owns stream subscriptions until completion, cancellation or pool closure.
class EventStreamPool {
  final _subscriptions = <_OwnedSubscription<Object?>>{};
  final _cancellations = <Future<void>>{};
  bool _closed = false;
  Future<void>? _closing;

  /// Number of retained subscriptions.
  int get subscriptionCount => _subscriptions.length;

  /// Subscribes with lifecycle-preserving replacement handlers and asFuture.
  StreamSubscription<E> listen<E>(
    Stream<E> stream, {
    required void Function(E value) onData,
    void Function(Object error, StackTrace stackTrace)? onError,
    void Function()? onDone,
    bool cancelOnError = false,
  }) {
    if (_closed) throw StateError('Event stream pool is closed');
    final owned = _OwnedSubscription<E>(
      this,
      onData,
      onError,
      onDone,
      cancelOnError: cancelOnError,
    );
    _subscriptions.add(owned);
    try {
      owned.attach(
        stream.listen(
          owned.deliverData,
          onError: owned.deliverError,
          onDone: owned.deliverDone,
          cancelOnError: cancelOnError,
        ),
      );
      return owned;
    } on Object catch (error, stackTrace) {
      owned.finish();
      owned._cancelled?.completeError(error, stackTrace);
      rethrow;
    }
  }

  void _trackCancellation(Future<void> cancellation) {
    _cancellations.add(cancellation);
    unawaited(
      cancellation.then<void>(
        (_) => _cancellations.remove(cancellation),
        onError: (Object _, StackTrace _) =>
            _cancellations.remove(cancellation),
      ),
    );
  }

  /// Cancels all owned streams and waits for pending source cleanup.
  ///
  /// Includes cancellation already started by callers. Logical membership is
  /// released immediately; closure waits for physical cleanup and reports its
  /// first failure after all captured cancellations settle.
  Future<void> close() {
    if (_closing case final closing?) return closing;
    _closed = true;
    final completion = Completer<void>();
    _closing = completion.future;
    final pending = _subscriptions.toList();
    final cancellations = _cancellations.toSet();
    for (final owned in pending) {
      cancellations.add(owned.cancel());
    }
    unawaited(
      Future.wait(cancellations).then<void>(
        (_) => completion.complete(),
        onError: completion.completeError,
      ),
    );
    return completion.future;
  }
}

class _OwnedSubscription<E> implements StreamSubscription<E> {
  _OwnedSubscription(
    this._pool,
    this._onData,
    this._onError,
    this._onDone, {
    required this.cancelOnError,
  });
  EventStreamPool? _pool;
  final bool cancelOnError;
  StreamSubscription<E>? _inner;
  void Function(E)? _onData;
  Function? _onError;
  void Function()? _onDone;
  bool _finished = false;
  Completer<void>? _cancelled;

  void attach(StreamSubscription<E> inner) {
    _inner = inner;
    if (_cancelled case final cancelled?) {
      unawaited(
        Future<void>.sync(inner.cancel).then(
          cancelled.complete,
          onError: _completeCancellationError,
        ),
      );
    }
  }

  void _completeCancellationError(Object error, StackTrace stackTrace) {
    final cancelled = _cancelled!;
    // Web stacks lazily retain execution contexts until materialized. Preserve
    // the original objects while releasing that runtime-owned context graph.
    if (const bool.fromEnvironment('dart.library.js_interop')) {
      try {
        stackTrace.toString();
      } on Object {
        // A custom formatter must not replace the source cleanup failure.
        cancelled.completeError(error, stackTrace);
        return;
      }
    }
    cancelled.completeError(error, stackTrace);
  }

  void finish() {
    if (_finished) return;
    _finished = true;
    final pool = _pool;
    _pool = null;
    pool?._subscriptions.remove(this);
  }

  void deliverData(E value) {
    if (!_finished) _onData?.call(value);
  }

  void deliverDone() {
    if (_finished) return;
    finish();
    final done = _onDone;
    _inner = null;
    _onData = null;
    _onError = null;
    _onDone = null;
    done?.call();
  }

  void deliverError(Object error, StackTrace stackTrace) {
    if (_finished) return;
    if (cancelOnError) finish();
    try {
      switch (_onError) {
        case final void Function(Object, StackTrace) handler:
          handler(error, stackTrace);
        case final void Function(Object) handler:
          handler(error);
        case null:
          Zone.current.handleUncaughtError(error, stackTrace);
        default:
          throw ArgumentError.value(_onError, 'onError');
      }
    } finally {
      if (cancelOnError) {
        _inner = null;
        _onData = null;
        _onError = null;
        _onDone = null;
      }
    }
  }

  @override
  Future<void> cancel() {
    if (_cancelled case final cancelled?) return cancelled.future;
    final wasFinished = _finished;
    final cancelled = _cancelled = Completer<void>();
    _pool?._trackCancellation(cancelled.future);
    finish();
    _onData = null;
    _onError = null;
    _onDone = null;
    if (_inner case final inner?) {
      _inner = null;
      unawaited(
        Future<void>.sync(inner.cancel).then(
          cancelled.complete,
          onError: _completeCancellationError,
        ),
      );
    } else if (wasFinished) {
      cancelled.complete();
    }
    return cancelled.future;
  }

  @override
  void onData(void Function(E data)? handleData) {
    if (!_finished) _onData = handleData;
  }

  @override
  void onDone(void Function()? handleDone) {
    if (!_finished) _onDone = handleDone;
  }

  @override
  void onError(Function? handleError) {
    if (handleError != null &&
        handleError is! void Function(Object, StackTrace) &&
        handleError is! void Function(Object)) {
      throw ArgumentError.value(
        handleError,
        'handleError',
        'Must accept (Object) or (Object, StackTrace)',
      );
    }
    if (!_finished) _onError = handleError;
  }

  @override
  void pause([Future<void>? resumeSignal]) => _inner?.pause(resumeSignal);
  @override
  void resume() => _inner?.resume();
  @override
  bool get isPaused => _inner?.isPaused ?? false;

  @override
  Future<T> asFuture<T>([T? futureValue]) {
    if (futureValue is! T) {
      throw ArgumentError.value(futureValue, 'futureValue');
    }
    final completion = Completer<T>();
    if (_finished) return completion.future;
    _onDone = () => completion.complete(futureValue);
    void onAsFutureError(Object error, StackTrace stackTrace) {
      unawaited(
        cancel().then(
          (_) => completion.completeError(error, stackTrace),
          onError: (Object _, StackTrace _) =>
              completion.completeError(error, stackTrace),
        ),
      );
    }

    _onError = onAsFutureError;
    return completion.future;
  }
}

/// Runs every cleanup callback and rethrows only the first failure.
class EventCallbackErrors {
  Object? _error;
  StackTrace? _stack;

  /// Calls [callback] and retains the first thrown error and stack trace.
  void invoke(void Function() callback) {
    try {
      callback();
    } on Object catch (error, stack) {
      _error ??= error;
      _stack ??= stack;
    }
  }

  /// Rethrows the first retained failure, if any.
  void rethrowIfPresent() {
    if (_error case final error?) Error.throwWithStackTrace(error, _stack!);
  }
}

/// Tracks caller-owned asynchronous actions until their actual settlement.
///
/// Logical cancellation never cancels these futures. Errors are observed here
/// only for lifetime accounting; the admission owns error delivery.
class EventActionLifetime {
  int _active = 0;
  Completer<void>? _idle;

  /// Number of asynchronous actions that have not physically settled.
  int get activeCount => _active;

  /// Increments active count for an inline-awaited action whose settlement is
  /// observed directly without registering an extra `.then` callback.
  void beginInline() {
    _active++;
  }

  /// Releases one inline-awaited action started with [beginInline].
  void endInline() => _release();

  /// Observes one action without changing its result or error delivery.
  Future<void> track(Future<Object?> action) {
    _active++;
    var released = false;
    void release([Object? _, StackTrace? _]) {
      if (released) return;
      released = true;
      _release();
    }

    try {
      return action.then<void>(release, onError: release);
    } on Object {
      release();
      rethrow;
    }
  }

  void _release() {
    _active--;
    if (_active == 0) {
      _idle?.complete();
      _idle = null;
    }
  }

  /// Waits for current physical actions; callers must first stop admission.
  Future<void> get whenIdle => _active == 0
      ? Future<void>.value()
      : (_idle ??= Completer<void>()).future;
}

/// Captures a composite attempt's result and all outstanding child work.
///
/// The owning admission captures completion immediately after building its
/// action. Later attempts replace this handle without changing captured
/// futures.
class EventBatchSettlement {
  Future<Object?>? _completion;

  /// Records settlement without delaying the separately delivered result.
  void capture(Future<Object?> action, EventActionLifetime children) {
    _completion = action.then<void>(
      (_) => children.whenIdle,
      onError: (Object error, StackTrace stackTrace) => children.whenIdle,
    );
  }

  /// Last captured completion, or `null` before an attempt has been built.
  ///
  /// Setting this property captures an already combined physical completion
  /// without allocating another tracker.
  Future<Object?>? get completion => _completion;

  set completion(Future<Object?> completion) => _completion = completion;

  /// Returns the most recently built attempt's physical completion.
  Future<Object?> completionFor(Future<Object?> action) =>
      _completion ?? action;
}

/// Shared synchronous teardown with optionally awaited asynchronous cleanup.
class EventShutdown {
  Future<void>? _completion;
  bool _awaited = false;

  /// Starts cleanup once, preserving synchronous failures for both callers.
  ///
  /// Drain-factory failures also settle the shared completion. A cleanup
  /// failure takes precedence; successfully returned drains are all awaited.
  void start(void Function() cleanup, List<Future<void>> Function() drains) {
    if (_completion != null) return;
    final completed = Completer<void>();
    _completion = completed.future;
    Object? failure;
    StackTrace? failureStack;
    try {
      cleanup();
    } on Object catch (error, stackTrace) {
      failure = error;
      failureStack = stackTrace;
    }
    var pending = const <Future<void>>[];
    try {
      pending = drains();
    } on Object catch (error, stackTrace) {
      failure ??= error;
      failureStack ??= stackTrace;
    }
    final firstError = failure;
    final firstStack = failureStack;
    unawaited(
      Future.wait(pending).then<void>(
        (_) {
          if (firstError != null) {
            completed.completeError(firstError, firstStack);
          } else {
            completed.complete();
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          completed.completeError(
            firstError ?? error,
            firstStack ?? stackTrace,
          );
        },
      ),
    );
    unawaited(
      completed.future.then<void>(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {
          if (!_awaited && firstError == null) {
            Zone.current.handleUncaughtError(error, stackTrace);
          }
        },
      ),
    );
    if (failure != null) Error.throwWithStackTrace(failure, failureStack!);
  }

  /// Waits for cleanup, observing failures without duplicate Zone reporting.
  Future<void> wait(void Function() dispose) {
    _awaited = true;
    try {
      dispose();
    } on Object {
      // start retained the synchronous failure in the completion future.
      if (_completion case final completion?) return completion;
      rethrow;
    }
    return _completion ?? Future<void>.value();
  }
}
