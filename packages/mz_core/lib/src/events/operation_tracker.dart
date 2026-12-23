part of 'event_engine.dart';

/// Lifecycle status of a keyed operation tracked by [OperationTracker].
enum OperationStatus {
  /// No operation is currently queued, running, retrying, or failed for this
  /// key.
  idle,

  /// An operation for this key is waiting in the queue.
  queued,

  /// An operation for this key is currently executing.
  running,

  /// An operation for this key failed an attempt and is waiting to retry.
  retrying,

  /// The most recent operation for this key failed terminally and has not
  /// yet been retried or dismissed.
  failed,
}

/// Immutable point-in-time snapshot of a keyed operation's state.
@immutable
final class OperationSnapshot {
  /// Creates an [OperationSnapshot].
  ///
  /// [status] defaults to [OperationStatus.idle] and [attempt] defaults to `0`.
  const OperationSnapshot({
    required this.key,
    this.status = OperationStatus.idle,
    this.attempt = 0,
    this.error,
    this.event,
  });

  /// Creates an [OperationStatus.idle] snapshot for [key].
  const OperationSnapshot.idle(this.key)
    : status = OperationStatus.idle,
      attempt = 0,
      error = null,
      event = null;

  /// The [BaseEvent.concurrencyKey] identifying this operation lane.
  final Object key;

  /// The current [OperationStatus] for [key].
  ///
  /// Defaults to [OperationStatus.idle].
  final OperationStatus status;

  /// One-based attempt number for the current or failed execution (`0` when
  /// [OperationStatus.idle] or [OperationStatus.queued]).
  ///
  /// Defaults to `0`.
  final int attempt;

  /// The most recent error when [status] is [OperationStatus.retrying] or
  /// [OperationStatus.failed], or `null` otherwise.
  final BaseError? error;

  /// The active or failed event associated with this snapshot, or `null` when
  /// [OperationStatus.idle].
  final BaseEvent<Object?>? event;

  /// Whether this key has an in-flight operation
  /// ([OperationStatus.queued], [OperationStatus.running], or
  /// [OperationStatus.retrying]).
  bool get isBusy =>
      status == OperationStatus.queued ||
      status == OperationStatus.running ||
      status == OperationStatus.retrying;

  /// Whether this key's most recent operation failed terminally.
  bool get hasError => status == OperationStatus.failed;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OperationSnapshot &&
          other.key == key &&
          other.status == status &&
          other.attempt == attempt &&
          other.error == error &&
          identical(other.event, event);

  @override
  int get hashCode =>
      Object.hash(key, status, attempt, error, identityHashCode(event));

  @override
  String toString() =>
      'OperationSnapshot(key: $key, status: $status, attempt: $attempt, '
      'error: $error)';
}

/// A lazy, reactive per-key tracker for keyed events dispatched through an
/// [EventManager].
///
/// Accessed via [EventManager.operations]. Nothing is allocated until
/// [EventManager.operations] is read or a keyed event (an event with a
/// non-null [BaseEvent.concurrencyKey]) is enqueued.
///
/// Implements [Listenable] for global status banners or toolbars and provides
/// O(1) scoped per-key subscriptions via [addKeyListener] and
/// [removeKeyListener] so individual cells or rows rebuild only when their own
/// key changes.
///
/// ```dart
/// final manager = EventManager<void>(mode: const ExecutionMode.keyed());
/// void onCellChanged() {
///   final snap = manager.operations.statusOf('A1');
///   print('A1 status: ${snap.status}');
/// }
/// manager.operations.addKeyListener('A1', onCellChanged);
/// ```
///
/// See also:
///
/// * [OperationSnapshot], which reports the point-in-time status for each key.
/// * [OperationStatus], which enumerates the lifecycle states of a keyed
///   operation.
/// * [Keyed], which enables concurrent keyed lanes in [EventManager].
final class OperationTracker<T> implements Listenable {
  OperationTracker._(this._manager) {
    if (_manager._closed) {
      _disposed = true;
      _notifier.dispose();
    }
  }

  final EventManager<T> _manager;
  final Controller _notifier = Controller();
  final Map<Object, OperationSnapshot> _snapshots =
      <Object, OperationSnapshot>{};
  final Map<Object, _QueuedEvent<T, BaseEvent<T>>> _owners =
      <Object, _QueuedEvent<T, BaseEvent<T>>>{};
  final Map<Object, BaseEvent<T>> _failedEvents = <Object, BaseEvent<T>>{};
  List<_RetryWatch>? _retryWatches;
  bool _disposed = false;

  /// Whether this tracker has been disposed with its owning [EventManager].
  bool get isDisposed => _disposed;

  /// Whether any global or per-key listeners are currently registered.
  bool get hasListeners => _notifier.hasListeners;

  /// Returns the current [OperationSnapshot] for [key], or an
  /// [OperationSnapshot.idle] snapshot if no operation is tracked for [key].
  OperationSnapshot statusOf(Object key) =>
      _snapshots[key] ?? OperationSnapshot.idle(key);

  /// Returns whether [key] has a queued, running, or retrying operation.
  bool isKeyBusy(Object key) => _snapshots[key]?.isBusy ?? false;

  /// Returns whether [key]'s latest operation failed terminally.
  bool hasErrorFor(Object key) => _snapshots[key]?.hasError ?? false;

  /// The set of keys that currently have an in-flight operation.
  Set<Object> get activeKeys => {
    for (final entry in _snapshots.entries)
      if (entry.value.isBusy) entry.key,
  };

  /// Snapshots of all keys whose latest operation failed terminally.
  List<OperationSnapshot> get failedOperations => [
    for (final snap in _snapshots.values)
      if (snap.hasError) snap,
  ];

  /// Whether any keyed operation is currently queued, running, or retrying.
  bool get hasActive => _snapshots.values.any((s) => s.isBusy);

  /// Whether any keyed operation has an undismissed terminal failure.
  bool get hasFailed => _snapshots.values.any((s) => s.hasError);

  /// Subscribes [listener] to notifications for any tracked key change.
  @override
  void addListener(void Function() listener) => _notifier.addListener(listener);

  /// Removes a global [listener] registered with [addListener].
  @override
  void removeListener(void Function() listener) =>
      _notifier.removeListener(listener);

  /// Subscribes [listener] to notifications only when [key]'s status changes.
  void addKeyListener(Object key, void Function() listener) =>
      _notifier.addListener(listener, key: key);

  /// Removes a per-key [listener] registered with [addKeyListener].
  void removeKeyListener(Object key, void Function() listener) =>
      _notifier.removeListener(listener, key: key);

  /// Retries the failed operation for [key] by enqueuing
  /// [BaseEvent.cloneForRetry].
  ///
  /// Returns `null` if [key] has no failed operation or the manager is closed.
  FutureOr<Object?> retryKey(Object key) {
    if (_disposed || _manager._closed) return null;
    final failed = _failedEvents[key];
    if (failed == null) return null;
    final cloned = failed.cloneForRetry();
    if (_disposed ||
        _manager._closed ||
        !identical(_failedEvents[key], failed)) {
      return null;
    }
    final previousSnapshot = _snapshots.remove(key);
    _failedEvents.remove(key);
    final watch = _RetryWatch(key);
    final watches = (_retryWatches ??= <_RetryWatch>[])..add(watch);
    try {
      final result = _manager.enqueue(cloned);
      if (!_disposed &&
          !watch.notified &&
          !_owners.containsKey(key) &&
          !_snapshots.containsKey(key)) {
        _notifyKey(key);
      }
      return result;
    } on Object {
      if (!_disposed &&
          !_owners.containsKey(key) &&
          !_snapshots.containsKey(key)) {
        _failedEvents[key] = failed;
        if (previousSnapshot != null) {
          _snapshots[key] = previousSnapshot;
        }
      }
      rethrow;
    } finally {
      watches.remove(watch);
      if (watches.isEmpty) _retryWatches = null;
    }
  }

  /// Retries every key currently in [OperationStatus.failed] and awaits any
  /// asynchronous retries to settle.
  Future<void> retryAllFailed() async {
    if (_disposed || _manager._closed) return;
    final keys = _failedEvents.keys.toList(growable: false);
    final pending = <Future<Object?>>[];
    try {
      for (final key in keys) {
        final result = retryKey(key);
        if (result is Future<Object?>) {
          pending.add(result);
        }
      }
    } on Object {
      for (final future in pending) {
        unawaited(future.then<void>((_) {}, onError: (_, _) {}));
      }
      rethrow;
    }
    if (pending.isNotEmpty) {
      await Future.wait<Object?>(pending);
    }
  }

  /// Cancels any active or queued operations for [key].
  ///
  /// Returns `true` if at least one operation was canceled.
  bool cancelKey(Object key, {Object? reason}) {
    if (_disposed || _manager._closed) return false;
    return _manager._cancelKey(
      key,
      reason: reason ?? 'Cancelled by operation tracker',
    );
  }

  /// Clears a terminal [OperationStatus.failed] state for [key] without
  /// retrying it.
  ///
  /// Returns `true` if a failed snapshot was cleared.
  bool dismissKey(Object key) {
    if (_disposed || _failedEvents.remove(key) == null) return false;
    _snapshots.remove(key);
    _notifyKey(key);
    return true;
  }

  void _notifyKey(Object key) {
    if (_retryWatches case final watches?) {
      for (final watch in watches) {
        if (watch.key == key) watch.notified = true;
      }
    }
    _notifier.notifyListeners(key: key);
  }

  void _markQueued(Object key, _QueuedEvent<T, BaseEvent<T>> owner) {
    if (_disposed) return;
    final current = _snapshots[key];
    if (_owners.containsKey(key) && current != null && current.isBusy) {
      return;
    }
    _owners[key] = owner;
    _failedEvents.remove(key);
    _snapshots[key] = OperationSnapshot(
      key: key,
      status: OperationStatus.queued,
      event: owner._event,
    );
    _notifyKey(key);
  }

  void _markRunning(
    Object key,
    _QueuedEvent<T, BaseEvent<T>> owner, {
    required int attempt,
  }) {
    if (_disposed) return;
    _owners[key] = owner;
    _failedEvents.remove(key);
    _snapshots[key] = OperationSnapshot(
      key: key,
      status: OperationStatus.running,
      attempt: attempt,
      event: owner._event,
    );
    _notifyKey(key);
  }

  void _markRetrying(
    Object key,
    _QueuedEvent<T, BaseEvent<T>> owner, {
    required int attempt,
    BaseError? error,
  }) {
    if (_disposed || !identical(_owners[key], owner)) return;
    _snapshots[key] = OperationSnapshot(
      key: key,
      status: OperationStatus.retrying,
      attempt: attempt,
      error: error,
      event: owner._event,
    );
    _notifyKey(key);
  }

  void _promoteOrClear(Object key, _QueuedEvent<T, BaseEvent<T>> owner) {
    final next = _manager._pump.firstQueuedForKey(
      key,
      exclude: owner,
      where: (entry) => !entry.isTerminated,
    );
    if (next != null) {
      _owners[key] = next;
      _snapshots[key] = OperationSnapshot(
        key: key,
        status: OperationStatus.queued,
        event: next._event,
      );
    } else {
      _owners.remove(key);
      _snapshots.remove(key);
    }
    _notifyKey(key);
  }

  void _markCompleted(Object key, _QueuedEvent<T, BaseEvent<T>> owner) {
    if (_disposed || !identical(_owners[key], owner)) return;
    _failedEvents.remove(key);
    _promoteOrClear(key, owner);
  }

  void _markFailed(
    Object key,
    _QueuedEvent<T, BaseEvent<T>> owner,
    EventError state, {
    required int attempt,
  }) {
    if (_disposed || !identical(_owners[key], owner)) return;
    _owners.remove(key);
    _failedEvents[key] = owner._event;
    _snapshots[key] = OperationSnapshot(
      key: key,
      status: OperationStatus.failed,
      attempt: attempt,
      error: state.error,
      event: owner._event,
    );
    if (_notifier.globalListenersCount + _notifier.keyedListenersCount(key) >
        0) {
      state._markReceived();
    }
    _notifyKey(key);
  }

  void _markCancelled(Object key, _QueuedEvent<T, BaseEvent<T>> owner) {
    if (_disposed || !identical(_owners[key], owner)) return;
    _promoteOrClear(key, owner);
  }

  void _dispose() {
    if (_disposed) return;
    _disposed = true;
    _snapshots.clear();
    _owners.clear();
    _failedEvents.clear();
    _notifier.dispose();
  }
}

final class _RetryWatch {
  _RetryWatch(this.key);

  final Object key;
  bool notified = false;
}
