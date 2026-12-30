/// Shares with the engine which `_QueuedEvent` holds a key: the admissions
/// report what becomes of them here (`_markRunning`, `_markFailed`).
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
  final Map<Object, _Failure<T>> _failures = <Object, _Failure<T>>{};

  // The failures of optimistic events that do not count now: a later operation
  // of the key or a later write of their values came after them. They count
  // again when that is canceled.
  final Map<Object, List<_Failure<T>>> _earlierFailures =
      <Object, List<_Failure<T>>>{};
  List<_RetryWatch>? _retryWatches;

  // The keys that changed while the manager accepts an event.
  final Set<Object> _held = <Object>{};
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
  /// A retry that the queue has no room for leaves the operation failed.
  FutureOr<Object?> retryKey(Object key) {
    if (_disposed || _manager._closed) return null;
    final failed = _failures[key];
    if (failed == null) return null;
    final cloned = failed.event._forRetry();
    if (_disposed || _manager._closed || !identical(_failures[key], failed)) {
      return null;
    }
    _leaveFailure(key);
    _snapshots.remove(key);
    final watch = _RetryWatch(key, cloned);
    final watches = (_retryWatches ??= <_RetryWatch>[])..add(watch);
    bool isLeftIdle() =>
        !_disposed && !_owners.containsKey(key) && !_snapshots.containsKey(key);
    void putBack() {
      if (!isLeftIdle()) return;
      _earlierFailures[key]?.remove(failed);
      _setFailure(key, failed);
      if (watch.notified) _notifyKey(key);
    }

    try {
      final result = _manager._addAgain(cloned);
      if (watch.isDropped) {
        putBack();
      } else if (!watch.notified && isLeftIdle()) {
        // It was not accepted.
        _restoreFailure(key);
        _notifyKey(key);
      }
      return result;
    } on Object {
      putBack();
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
    final keys = _failures.keys.toList(growable: false);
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
  /// Refused values that an [OptimisticEvent] keeps on screen
  /// ([OptimisticEvent.keepsFailure]) make way for the ones that are stored.
  ///
  /// Returns `true` if a failed snapshot was cleared.
  bool dismissKey(Object key) {
    if (_disposed) return false;
    final failed = _failures.remove(key);
    if (failed == null) return false;
    _snapshots.remove(key);
    final errors = EventCallbackErrors();
    for (final failure in [failed, ...?_earlierFailures.remove(key)]) {
      errors.invoke(() => failure.takeBack(_manager));
    }
    errors
      ..invoke(() => _notifyKey(key))
      ..rethrowIfPresent();
    return true;
  }

  /// Runs [change], which changes [keys] of a [ledger] directly, for example
  /// with [OptimisticLedger.revert] or [OptimisticLedger.rebase].
  ///
  /// The refused values of an [OptimisticEvent] are not marked any more when
  /// others are written, and they are marked again when those are given up. Its
  /// operation is [OperationStatus.failed] only while they are. The events see
  /// to that when they change their [OptimisticEvent.ledger]; this does it for
  /// any other change.
  void changeLedger<K, V>(
    OptimisticLedger<K, V> ledger,
    Iterable<K> keys,
    void Function() change,
  ) {
    final changed = [...keys];
    Set<Object> failedNow() => {
      for (final key in changed)
        for (final write in [...?ledger[key]?.failedWrites])
          if (write.tag case BaseEvent<T>(:final concurrencyKey?))
            concurrencyKey,
    };
    final concerned = failedNow();
    try {
      change();
    } finally {
      for (final key in concerned..addAll(failedNow())) {
        _OptimisticSave._report(() {
          if (_updateFailure(key)) _notifyKey(key);
        });
      }
    }
  }

  /// Whether the snapshot of [key] has changed.
  bool _updateFailure(Object key) {
    if (_disposed || _owners.containsKey(key)) return false;
    // An operation that failed before it wrote anything has no values in a
    // ledger.
    if (_failures[key] case _Failure(write: null)) return false;
    final before = _snapshots[key];
    _leaveFailure(key);
    _snapshots.remove(key);
    _restoreFailure(key);
    return !identical(_snapshots[key], before);
  }

  void _setFailure(Object key, _Failure<T> failure) {
    _failures[key] = failure;
    _snapshots[key] = failure.snapshot;
  }

  /// The failure of [key], if there is one, does not count now.
  void _leaveFailure(Object key) {
    if (_failures.remove(key) case final failure?) {
      _addEarlierFailure(key, failure);
    }
  }

  void _addEarlierFailure(Object key, _Failure<T> failure) {
    if (failure.write == null) return;
    (_earlierFailures[key] ??= []).add(failure);
    _forgetFailures(key);
  }

  /// The last failure of [key] whose refused values are marked counts again, if
  /// there is one.
  void _restoreFailure(Object key) {
    _forgetFailures(key);
    _Failure<T>? last;
    for (final failure in _earlierFailures[key] ?? <_Failure<T>>[]) {
      if (failure.isMarked &&
          (last == null || last.write!.sequence < failure.write!.sequence)) {
        last = failure;
      }
    }
    if (last == null) return;
    _earlierFailures[key]!.remove(last);
    _setFailure(key, last);
  }

  /// Forgets the failures of [key] of which no refused value is left.
  void _forgetFailures(Object key) {
    final failures = _earlierFailures[key]
      ?..removeWhere((failure) => !failure.hasRefused);
    if (failures != null && failures.isEmpty) _earlierFailures.remove(key);
  }

  /// The queue has no room for [event].
  void _markDropped(BaseEvent<T> event) {
    for (final watch in _retryWatches ?? const <_RetryWatch>[]) {
      if (identical(watch.event, event)) watch.isDropped = true;
    }
  }

  /// Tells the listeners what became of the keys that changed while an event
  /// was accepted.
  void _notifyHeld() {
    while (_held.isNotEmpty) {
      final key = _held.first;
      _held.remove(key);
      _OptimisticSave._report(() => _notifyKey(key));
    }
  }

  void _notifyKey(Object key) {
    if (_manager._accepting > 0) {
      _held.add(key);
      return;
    }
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
    _leaveFailure(key);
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
    _leaveFailure(key);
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
      _restoreFailure(key);
    }
    _notifyKey(key);
  }

  void _markCompleted(Object key, _QueuedEvent<T, BaseEvent<T>> owner) {
    if (_disposed || !identical(_owners[key], owner)) return;
    _failures.remove(key);
    _promoteOrClear(key, owner);
  }

  void _markFailed(
    Object key,
    _QueuedEvent<T, BaseEvent<T>> owner,
    EventError state, {
    required int attempt,
  }) {
    if (_disposed) return;
    final failure = _Failure<T>(
      owner._event,
      OperationSnapshot(
        key: key,
        status: OperationStatus.failed,
        attempt: attempt,
        error: state.error,
        event: owner._event,
      ),
    );
    final isOwner = identical(_owners[key], owner);
    if (isOwner) _owners.remove(key);
    if (failure.write != null) {
      _addEarlierFailure(key, failure);
      if (!_updateFailure(key)) return;
    } else {
      if (!isOwner) return;
      _setFailure(key, failure);
    }
    if (identical(_failures[key], failure) &&
        _notifier.globalListenersCount + _notifier.keyedListenersCount(key) >
            0) {
      state._markReceived();
    }
    _notifyKey(key);
  }

  void _markCancelled(Object key, _QueuedEvent<T, BaseEvent<T>> owner) {
    if (_disposed) return;
    if (owner.failure case final failure?) {
      _addEarlierFailure(
        key,
        _Failure<T>(
          owner._event,
          OperationSnapshot(
            key: key,
            status: OperationStatus.failed,
            attempt: owner._attemptCount,
            error: failure,
            event: owner._event,
          ),
        ),
      );
    }
    if (identical(_owners[key], owner)) {
      _promoteOrClear(key, owner);
    } else if (_updateFailure(key)) {
      _notifyKey(key);
    }
  }

  void _detachLedger(
    OptimisticLedger<Object?, Object?> ledger,
    Set<Object> touchedKeys,
  ) {
    if (_disposed) return;
    bool belongs(BaseEvent<T> event) =>
        event is OptimisticEvent<T, Object?, Object?> &&
        identical(event.ledger, ledger);

    final notifyKeys = <Object>{...touchedKeys};
    for (final key in [..._failures.keys]) {
      final failure = _failures[key]!;
      if (belongs(failure.event)) {
        _failures.remove(key);
        notifyKeys.add(key);
      }
    }
    for (final key in [..._earlierFailures.keys]) {
      final list = _earlierFailures[key]!;
      final beforeLen = list.length;
      list.removeWhere((f) => belongs(f.event));
      if (list.isEmpty) _earlierFailures.remove(key);
      if (list.length != beforeLen) notifyKeys.add(key);
    }

    for (final key in notifyKeys) {
      final owner = _owners[key];
      final active = _manager._pump.activeForKey(key);
      if (active != null && !active._detached && !active.isTerminated) {
        continue;
      }
      if (owner != null && owner._detached) {
        _owners.remove(key);
      }
      final next = _manager._pump.firstQueuedForKey(
        key,
        where: (entry) => !entry._detached && !entry.isTerminated,
      );
      if (next != null) {
        _owners[key] = next;
        _snapshots[key] = OperationSnapshot(
          key: key,
          status: OperationStatus.queued,
          event: next._event,
        );
        _notifyKey(key);
      } else if (!_owners.containsKey(key)) {
        final hadSnap = _snapshots.remove(key) != null;
        final currentFail = _failures[key];
        if (currentFail != null) {
          _snapshots[key] = currentFail.snapshot;
        } else {
          _restoreFailure(key);
        }
        if (hadSnap || _snapshots.containsKey(key)) {
          _notifyKey(key);
        }
      }
    }
  }

  void _dispose() {
    if (_disposed) return;
    _disposed = true;
    _snapshots.clear();
    _owners.clear();
    _failures.clear();
    _earlierFailures.clear();
    _held.clear();
    _notifier.dispose();
  }
}

/// An operation that failed and, for an optimistic event, what was refused.
final class _Failure<T> {
  _Failure(this.event, this.snapshot)
    : write = switch (event) {
        OptimisticEvent<T, Object?, Object?>(:final _failedWrite) =>
          _failedWrite,
        _ => null,
      };

  final BaseEvent<T> event;
  final OperationSnapshot snapshot;
  final OptimisticWrite<Object?, Object?>? write;

  OptimisticEvent<T, Object?, Object?> get _save =>
      event as OptimisticEvent<T, Object?, Object?>;

  /// Whether a refused value of it, or of an earlier write, is marked.
  bool get isMarked => write!.isMarked;

  /// Whether a refused value of it is marked, or will be when a later write of
  /// the same key is given up.
  bool get hasRefused => write!.isRefused;

  /// Shows the confirmed values instead of the refused ones.
  void takeBack(EventManager<T> manager) {
    if (write case final write?) _save._takeBack(write, manager);
  }
}

final class _RetryWatch {
  _RetryWatch(this.key, this.event);

  final Object key;
  final Object event;
  bool notified = false;

  /// Whether the queue had no room for [event].
  bool isDropped = false;
}
