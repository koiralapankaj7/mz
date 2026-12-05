import 'dart:async';

import 'package:listen/listen.dart';

/// A cleanup failure with its original stack trace.
final class DisposalFailure {
  /// Records the original failure.
  const DisposalFailure(this.error, this.stackTrace);

  /// Error thrown by the cleanup callback.
  final Object error;

  /// Stack trace from the cleanup operation.
  final StackTrace stackTrace;

  @override
  String toString() => 'DisposalFailure($error)';
}

/// Reports every failed cleanup after all registered operations finish.
final class DisposalException implements Exception {
  /// Creates an immutable aggregate of failures.
  DisposalException(Iterable<DisposalFailure> failures)
    : failures = List.unmodifiable(failures);

  /// Failures in reverse registration order.
  final List<DisposalFailure> failures;

  @override
  String toString() {
    final count = failures.length;
    final noun = count == 1 ? 'failure' : 'failures';
    if (count == 0) return 'DisposalException: 0 cleanup failures';
    final first = failures.first.error;
    return count == 1
        ? 'DisposalException: 1 cleanup $noun ($first)'
        : 'DisposalException: $count cleanup $noun (first: $first)';
  }
}

/// Owns one synchronous listener registration through framework-neutral ports.
///
/// Register ownership before [attach] if a source may notify during addition.
/// The default constructor installs a distinct callback for exact removal.
/// The direct constructor preserves callback identity for direct consumers.
/// Disposal clears the user callback before entering external removal code.
final class ListenerSubscription {
  /// Creates a subscription that has not yet been attached.
  ListenerSubscription({
    required void Function(void Function() listener) removeListener,
    required void Function() listener,
  }) : _removeListener = removeListener,
       _listener = listener,
       _direct = false;

  /// Preserves the original callback for direct source removal.
  ///
  /// Failed additions must be atomic in this mode: no source removal is tried
  /// on failure because it could remove a pre-existing identical callback.
  /// Use the default constructor when partial-add rollback is required.
  ListenerSubscription.direct({
    required void Function(void Function() listener) removeListener,
    required void Function() listener,
  }) : _removeListener = removeListener,
       _listener = listener,
       _direct = true;

  final bool _direct;
  void Function()? _registered;

  void Function(void Function() listener)? _removeListener;
  void Function()? _listener;
  bool _started = false;
  bool _disposed = false;

  /// Whether [attach] has been called and the subscription is still active.
  bool get isAttached => _started && !_disposed;

  /// Whether the subscription has been released or rolled back.
  bool get isDisposed => _disposed;

  void _notify() => _listener?.call();

  /// Attaches once; the default mode rolls back failed partial additions.
  ///
  /// A second attachment or attachment after disposal throws [StateError].
  /// If registration and rollback fail, both errors are aggregated.
  /// Default-mode rollback also removes a callback added late by a source after
  /// reentrant disposal, whether that source addition succeeds or throws.
  void attach(void Function(void Function() listener) addListener) {
    if (_started || _disposed) {
      throw StateError('ListenerSubscription cannot be attached again.');
    }
    _started = true;
    final remove = _removeListener!;
    final callback = _direct ? _listener! : _notify;
    _registered = callback;
    try {
      addListener(callback);
    } on Object catch (error, stackTrace) {
      if (_direct) {
        _disposed = true;
        _listener = null;
        _removeListener = null;
        _registered = null;
        Error.throwWithStackTrace(error, stackTrace);
      }
      try {
        if (_disposed) {
          remove(callback);
        } else {
          dispose();
        }
      } on Object catch (rollbackError, rollbackTrace) {
        throw DisposalException([
          DisposalFailure(error, stackTrace),
          DisposalFailure(rollbackError, rollbackTrace),
        ]);
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
    if (_disposed && !_direct) remove(callback);
  }

  /// Releases once, preserving synchronous removal errors for the caller.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final callback = _registered;
    _listener = null;
    final remove = _removeListener!;
    _removeListener = null;
    _registered = null;
    if (_started && callback != null) remove(callback);
  }
}

/// Owns cleanup callbacks and removes listener subscriptions deterministically.
///
/// Disposal invokes callbacks synchronously in reverse registration order,
/// then awaits their asynchronous completion. One failure does not suppress
/// another callback. Repeated disposal returns the same completion future.
/// Sources passed to [listen] remain owned by the caller.
final class DisposalScope {
  List<DisposalRegistration?>? _registrations;
  int _liveCount = 0;
  Future<void>? _disposal;
  Completer<void>? _pendingCompleter;
  DisposalException? _syncDisposalError;

  /// Whether disposal has begun. No new registrations are accepted afterward.
  bool get isDisposed => _disposal != null || _syncDisposalError != null;

  /// Number of retained cleanup registrations.
  int get registrationCount => _liveCount;

  /// Registers cleanup, returning a handle for early release.
  ///
  /// Throws [StateError] after disposal begins, without invoking [cleanup].
  /// Cleanup must not await disposal of its own scope or registration, which
  /// would create a circular wait. An early-released registration is no longer
  /// owned by the scope; await its returned future at the release site.
  DisposalRegistration add(FutureOr<void> Function() cleanup) {
    _checkOpen();
    final list = _registrations ??= <DisposalRegistration?>[];
    final registration = DisposalRegistration._(this, cleanup, list.length);
    list.add(registration);
    _liveCount++;
    return registration;
  }

  void _removeRegistration(DisposalRegistration registration) {
    final index = registration._index;
    if (index < 0) return;
    registration._index = -1;
    final list = _registrations;
    if (list != null &&
        index < list.length &&
        identical(list[index], registration)) {
      list[index] = null;
      _liveCount--;
    }
  }

  /// Subscribes to a Dart listenable and owns removal of [listener].
  DisposalRegistration listen(Listenable source, void Function() listener) =>
      subscribe(
        addListener: source.addListener,
        removeListener: source.removeListener,
        listener: listener,
      );

  /// Owns a subscription through supplied registration/removal functions.
  ///
  /// This supports framework notification interfaces without importing them.
  /// Each call installs a distinct callback so rollback cannot remove another
  /// registration of the same user listener. Failed registration rolls back
  /// immediately; simultaneous registration/removal errors are aggregated.
  DisposalRegistration subscribe({
    required void Function(void Function() listener) addListener,
    required void Function(void Function() listener) removeListener,
    required void Function() listener,
  }) {
    _checkOpen();
    final subscription = ListenerSubscription(
      removeListener: removeListener,
      listener: listener,
    )..attach(addListener);
    try {
      return add(subscription.dispose);
    } on Object catch (error, stackTrace) {
      try {
        subscription.dispose();
      } on Object catch (rollbackError, rollbackTrace) {
        throw DisposalException([
          DisposalFailure(error, stackTrace),
          DisposalFailure(rollbackError, rollbackTrace),
        ]);
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  void _checkOpen() {
    if (isDisposed) throw StateError('DisposalScope is already disposed.');
  }

  /// Starts every cleanup and waits for completion, aggregating any failures.
  ///
  /// All synchronous cleanup runs before this method returns. Asynchronous
  /// cleanup operations may complete in any order; failure order is stable.
  /// Cleanup executes in the caller zone. Internal completion bookkeeping
  /// bypasses unary/binary registration hooks in a child with the same error
  /// zone; other caller-zone services are inherited.
  Future<void> dispose() {
    if (_disposal case final pending?) {
      if (identical(pending, _pendingSentinel)) {
        return (_pendingCompleter ??= Completer<void>()).future;
      }
      return pending;
    }
    if (_syncDisposalError case final error?) {
      return _disposal = Future<void>.error(error);
    }
    final registrations = _registrations;
    if (registrations == null || _liveCount == 0) {
      _registrations = null;
      _liveCount = 0;
      return _disposal = _completedDisposal;
    }
    _registrations = null;
    _liveCount = 0;
    final cleanupZone = Zone.current;
    Zone? observationZone;

    _disposal = _pendingSentinel;

    Set<Future<void>>? seenFutures;
    List<Future<DisposalFailure?>>? asyncSlots;
    List<DisposalFailure>? syncFailures;

    for (var i = registrations.length - 1; i >= 0; i--) {
      final registration = registrations[i];
      if (registration == null) continue;
      if (registration._syncFailure case final failure?) {
        // Already failed synchronously via a re-entrant registration.dispose().
        if (registration._disposal case final failedFuture?) {
          (observationZone ??= _observationZone(cleanupZone)).run(
            failedFuture.ignore,
          );
        }
        if (asyncSlots != null) {
          asyncSlots.add(Future<DisposalFailure?>.value(failure));
        } else {
          (syncFailures ??= <DisposalFailure>[]).add(failure);
        }
        continue;
      }
      if (registration._disposal case final existing?) {
        if (!registration._isAsync) continue;
        seenFutures ??= Set<Future<void>>.identity();
        if (!seenFutures.add(existing)) continue;
        asyncSlots ??= _promoteToAsync(syncFailures);
        syncFailures = null;
        final zone = observationZone ??= _observationZone(cleanupZone);
        asyncSlots.add(
          zone.run(
            () => existing.then<DisposalFailure?>(
              (_) => null,
              onError: DisposalFailure.new,
            ),
          ),
        );
        continue;
      }

      final outcome = registration._startCleanup(cleanupZone);
      if (outcome is Future<void>) {
        seenFutures ??= Set<Future<void>>.identity();
        if (!seenFutures.add(outcome)) continue;
        asyncSlots ??= _promoteToAsync(syncFailures);
        syncFailures = null;
        final zone = observationZone ??= _observationZone(cleanupZone);
        asyncSlots.add(
          zone.run(
            () => outcome.then<DisposalFailure?>(
              (_) => null,
              onError: DisposalFailure.new,
            ),
          ),
        );
      } else if (outcome is DisposalFailure) {
        if (registration._disposal case final failedFuture?) {
          (observationZone ??= _observationZone(cleanupZone)).run(
            failedFuture.ignore,
          );
        }
        if (asyncSlots != null) {
          asyncSlots.add(Future<DisposalFailure?>.value(outcome));
        } else {
          (syncFailures ??= <DisposalFailure>[]).add(outcome);
        }
      }
    }

    if (asyncSlots case final slots?) {
      final completion = _pendingCompleter ?? Completer<void>();
      _pendingCompleter = null;
      _disposal = completion.future;
      final zone = observationZone ??= _observationZone(cleanupZone);
      unawaited(
        zone.run(
          () => Future.wait(slots).then<void>((results) {
            final failures = results.whereType<DisposalFailure>().toList();
            if (failures.isEmpty) {
              completion.complete();
            } else {
              completion.completeError(DisposalException(failures));
            }
          }),
        ),
      );
      return completion.future;
    }

    if (syncFailures case final failures? when failures.isNotEmpty) {
      final exception = DisposalException(failures);
      if (_pendingCompleter case final pending?) {
        _pendingCompleter = null;
        _disposal = pending.future;
        pending.completeError(exception);
        return pending.future;
      }
      return _disposal = Future<void>.error(exception);
    }
    if (_pendingCompleter case final pending?) {
      _pendingCompleter = null;
      _disposal = pending.future;
      pending.complete();
      return pending.future;
    }
    return _disposal = _completedDisposal;
  }

  static List<Future<DisposalFailure?>> _promoteToAsync(
    List<DisposalFailure>? syncFailures,
  ) {
    final slots = <Future<DisposalFailure?>>[];
    if (syncFailures != null) {
      for (var i = 0; i < syncFailures.length; i++) {
        slots.add(Future<DisposalFailure?>.value(syncFailures[i]));
      }
    }
    return slots;
  }

  /// Runs all synchronous cleanups immediately; throws [StateError] if any
  /// registered cleanup returns a [Future].
  ///
  /// Use this in synchronous lifecycles (such as widget `State.dispose`) where
  /// every registered callback is synchronous. Any synchronous failures are
  /// aggregated and thrown as [DisposalException].
  void disposeSync() {
    if (isDisposed) return;
    final registrations = _registrations;
    if (registrations == null || _liveCount == 0) {
      _registrations = null;
      _liveCount = 0;
      _disposal = _completedDisposal;
      return;
    }
    _registrations = null;
    _liveCount = 0;
    final cleanupZone = Zone.current;
    _disposal = _pendingSentinel;
    Set<Future<void>>? seenFutures;
    List<DisposalFailure>? syncFailures;
    List<Future<DisposalFailure?>>? asyncSlots;
    Zone? observationZone;

    for (var i = registrations.length - 1; i >= 0; i--) {
      final registration = registrations[i];
      if (registration == null) continue;
      if (registration._syncFailure case final failure?) {
        // Already failed synchronously via a re-entrant registration.dispose().
        if (registration._disposal case final failedFuture?) {
          (observationZone ??= _observationZone(cleanupZone)).run(
            failedFuture.ignore,
          );
        }
        if (asyncSlots != null) {
          asyncSlots.add(Future<DisposalFailure?>.value(failure));
        } else {
          (syncFailures ??= <DisposalFailure>[]).add(failure);
        }
        continue;
      }
      if (registration._disposal case final existing?) {
        if (!registration._isAsync) continue;
        seenFutures ??= Set<Future<void>>.identity();
        if (!seenFutures.add(existing)) continue;
        asyncSlots ??= _promoteToAsync(syncFailures);
        syncFailures = null;
        final zone = observationZone ??= _observationZone(cleanupZone);
        asyncSlots.add(
          zone.run(
            () => existing.then<DisposalFailure?>(
              (_) => null,
              onError: DisposalFailure.new,
            ),
          ),
        );
        continue;
      }
      final outcome = registration._startCleanup(cleanupZone);
      if (outcome is Future<void>) {
        seenFutures ??= Set<Future<void>>.identity();
        if (!seenFutures.add(outcome)) continue;
        asyncSlots ??= _promoteToAsync(syncFailures);
        syncFailures = null;
        final zone = observationZone ??= _observationZone(cleanupZone);
        asyncSlots.add(
          zone.run(
            () => outcome.then<DisposalFailure?>(
              (_) => null,
              onError: DisposalFailure.new,
            ),
          ),
        );
      } else if (outcome is DisposalFailure) {
        if (registration._disposal case final failedFuture?) {
          (observationZone ??= _observationZone(cleanupZone)).run(
            failedFuture.ignore,
          );
        }
        if (asyncSlots != null) {
          asyncSlots.add(Future<DisposalFailure?>.value(outcome));
        } else {
          (syncFailures ??= <DisposalFailure>[]).add(outcome);
        }
      }
    }
    if (asyncSlots != null) {
      final completion = _pendingCompleter ?? Completer<void>();
      _pendingCompleter = null;
      _disposal = completion.future;
      final zone = (observationZone ??= _observationZone(cleanupZone))
        // Suppress unhandled-error reporting on disposeSync StateError;
        // callers that later await dispose() still receive DisposalException.
        ..run(completion.future.ignore);
      unawaited(
        zone.run(
          () => Future.wait(asyncSlots!).then<void>((results) {
            final failures = results.whereType<DisposalFailure>().toList();
            if (failures.isEmpty) {
              completion.complete();
            } else {
              completion.completeError(DisposalException(failures));
            }
          }),
        ),
      );
      throw StateError(
        'DisposalScope.disposeSync encountered asynchronous cleanup; '
        'use dispose() instead.',
      );
    }
    if (syncFailures case final failures? when failures.isNotEmpty) {
      final exception = DisposalException(failures);
      if (_pendingCompleter case final pending?) {
        _pendingCompleter = null;
        _disposal = pending.future;
        pending.completeError(exception);
        (observationZone ??= _observationZone(cleanupZone)).run(
          pending.future.ignore,
        );
      } else {
        _disposal = null;
        _syncDisposalError = exception;
      }
      throw exception;
    }
    if (_pendingCompleter case final pending?) {
      _pendingCompleter = null;
      _disposal = pending.future;
      pending.complete();
    } else {
      _disposal = _completedDisposal;
    }
  }
}

final Future<void> _pendingSentinel = Zone.root.run(
  () => (Completer<void>.sync()..complete()).future,
);
final Future<void> _completedDisposal = Zone.root.run(
  () => (Completer<void>.sync()..complete()).future,
);

/// A cleanup registration that may be released before its owning scope.
final class DisposalRegistration {
  DisposalRegistration._(this._owner, this._cleanup, this._index);

  DisposalScope? _owner;
  FutureOr<void> Function()? _cleanup;
  int _index;
  Future<void>? _disposal;
  Completer<void>? _pendingCompleter;
  DisposalFailure? _syncFailure;
  bool _isAsync = false;

  /// Whether cleanup has begun.
  bool get isDisposed => _disposal != null || _syncFailure != null;

  /// Releases this registration once and returns its shared completion future.
  Future<void> dispose() {
    if (_disposal case final pending?) {
      if (identical(pending, _pendingSentinel)) {
        return (_pendingCompleter ??= Completer<void>()).future;
      }
      return pending;
    }
    if (_syncFailure case final failure?) {
      return _disposal = Future<void>.error(failure.error, failure.stackTrace);
    }
    final cleanupZone = Zone.current;
    final outcome = _startCleanup(cleanupZone);
    if (outcome is Future<void>) return outcome;
    if (outcome is DisposalFailure) {
      if (_disposal case final failedFuture?) return failedFuture;
      return _disposal = Future<void>.error(outcome.error, outcome.stackTrace);
    }
    return _disposal!;
  }

  /// Starts cleanup once, returning `null` on sync success, [DisposalFailure]
  /// on sync throw, or the shared [Future] when asynchronous.
  Object? _startCleanup(Zone cleanupZone) {
    final cleanup = _cleanup!;
    _cleanup = null;
    _owner?._removeRegistration(this);
    _owner = null;
    // Mark disposed before invoking cleanup to prevent re-entrant loops.
    _disposal = _pendingSentinel;
    Completer<void>? completion;
    try {
      final result = identical(Zone.current, cleanupZone)
          ? cleanup()
          : cleanupZone.run(cleanup);
      if (result is Future<void>) {
        _isAsync = true;
        completion = _pendingCompleter ?? Completer<void>();
        _pendingCompleter = null;
        _disposal = completion.future;
        final zone = _observationZone(cleanupZone);
        unawaited(
          zone.run(
            () => result.then<void>(
              completion!.complete,
              onError: completion.completeError,
            ),
          ),
        );
        return completion.future;
      }
      if (_pendingCompleter case final pending?) {
        _pendingCompleter = null;
        _disposal = pending.future;
        pending.complete();
      } else {
        _disposal = _completedDisposal;
      }
      return null;
    } on Object catch (error, stackTrace) {
      final failure = _syncFailure = DisposalFailure(error, stackTrace);
      final pending = completion ?? _pendingCompleter;
      _pendingCompleter = null;
      if (pending != null) {
        _disposal = pending.future;
        if (!pending.isCompleted) {
          pending.completeError(error, stackTrace);
        }
      } else {
        _disposal = null;
      }
      return failure;
    }
  }
}

Zone _observationZone(Zone cleanupZone) {
  if (identical(cleanupZone, Zone.root)) return cleanupZone;
  return cleanupZone.fork(
    specification: ZoneSpecification(
      registerUnaryCallback: <R, T>(self, parent, zone, callback) => callback,
      registerBinaryCallback: <R, T1, T2>(self, parent, zone, callback) =>
          callback,
    ),
  );
}
