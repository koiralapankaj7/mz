/// @docImport 'package:mz_core/src/events/event_engine.dart';
/// @docImport 'package:mz_core/src/events/event_state.dart';
library;

import 'dart:async';

import 'package:meta/meta.dart';

import 'package:mz_core/src/events/event_ownership.dart'
    show EventCallbackErrors;

/// Receives an event token state change.
typedef EventCallback = void Function();

/// Record type for token cancellation data.
typedef TokenCancellation = ({Object? reason, bool retriable});

/// {@template mz_core.EventToken}
/// Token used to group and collectively control related events.
///
/// Events can be associated with a token by passing it to their constructor.
/// The token allows pausing, resuming, or canceling all associated events
/// as a group.
///
/// ## Basic Usage
///
/// Associate multiple events with a token for group control:
///
/// ```dart
/// final token = EventToken();
///
/// // Associate events with the token
/// manager.addEventToQueue(FetchDataEvent(token: token));
/// manager.addEventToQueue(ProcessDataEvent(token: token));
/// manager.addEventToQueue(SaveDataEvent(token: token));
///
/// // Pause all events in this group
/// token.pause();
///
/// // Resume processing
/// token.resume();
///
/// // Cancel all events at once
/// token.cancel(reason: 'User navigated away');
/// ```
///
/// ## Cancellation Options
///
/// Controlling whether canceled events can be retried:
///
/// ```dart
/// // Cancel but mark the events as retriable (default behavior)
/// token.cancel(reason: 'Network timeout', retriable: true);
///
/// // Cancel permanently - event cannot be re-added
/// token.cancel(reason: 'Invalid session', retriable: false);
/// ```
///
/// A canceled token stays canceled. Events that still hold it are canceled
/// again as soon as they are re-added, whatever `retriable` was. To retry the
/// work, create the events again with a new [EventToken].
///
/// ## Awaiting Cancellation
///
/// Awaiting token cancellation with [whenCancel]:
///
/// ```dart
/// final token = EventToken();
///
/// // In async code
/// token.whenCancel.then((data) {
///   print('Token canceled: ${data.reason}');
///   if (data.retriable) {
///     // Safe to retry operations
///   }
/// });
/// ```
///
/// See also:
///
/// * [BaseEvent], which can be associated with an [EventToken].
/// * [EventManager], which processes events and honors token states.
/// {@endtemplate}
class EventToken {
  bool _isPaused = false;
  TokenCancellation? _cancelData;
  Completer<TokenCancellation>? _cancelCompleter;

  final _managerListeners = <EventCallback>{};

  /// Number of registered state listeners, exposed for lifecycle tests.
  @visibleForTesting
  int get stateListenerCount => _managerListeners.length;

  /// Observes pause, resume and cancellation transitions.
  ///
  /// Registering the same callback twice keeps one registration. Callers
  /// unregister with [removeStateListener] when the owner is disposed.
  /// Notification visits a snapshot, skips callbacks removed during delivery
  /// and attempts every remaining callback before rethrowing the first
  /// observer error.
  void addStateListener(EventCallback callback) =>
      _managerListeners.add(callback);

  /// Removes a callback registered with [addStateListener].
  void removeStateListener(EventCallback callback) =>
      _managerListeners.remove(callback);

  void _notifyListeners() {
    if (_managerListeners.isEmpty) return;
    final errors = EventCallbackErrors();
    for (final callback in _managerListeners.toList()) {
      if (_managerListeners.contains(callback)) errors.invoke(callback);
    }
    errors.rethrowIfPresent();
  }

  /// Pauses all events associated with this token.
  ///
  /// Paused events remain in the queue but are skipped during processing.
  /// Calling [resume] continues processing paused events.
  ///
  /// ## When to use `pause()` vs `cancel()`
  ///
  /// Calling `pause()` **temporarily stops** processing so work can
  /// **resume later from where it left off**:
  /// - User switches tabs/screens temporarily
  /// - Waiting for a condition (network, user input)
  /// - Throttling during high load
  ///
  /// Calling `cancel()` **stops permanently** or **starts fresh**:
  /// - User explicitly cancels an operation
  /// - Operation is no longer relevant
  /// - Error requires starting over (with `retriable: true`)
  ///
  /// Has no effect if the token is already paused or canceled.
  void pause() {
    if (_isPaused || isCancelled) return;
    _isPaused = true;
    _notifyListeners();
  }

  /// Resumes processing of events associated with this token.
  ///
  /// Events will continue processing from where they were paused.
  /// The [EventManager] automatically restarts queue processing when
  /// a token is resumed.
  ///
  /// Has no effect if the token is not paused or has been canceled.
  void resume() {
    if (!_isPaused || isCancelled) return;
    _isPaused = false;
    _notifyListeners();
  }

  /// Cancels all events associated with this token.
  ///
  /// Canceled events are removed from the queue and will not be processed.
  ///
  /// ## Parameters
  ///
  /// - [reason]: Optional explanation for the cancellation.
  /// - [retriable]: Whether canceled events can be re-added to the queue
  ///   (default: `true`).
  ///
  /// ## When to use `retriable`
  ///
  /// - `retriable: true` (default): Affected events report a retriable
  ///   [EventCancel] and [BaseEvent.canRetry] returns `true`. Suitable when
  ///   cancellation is temporary or error-driven (for example, a network
  ///   timeout that can be retried).
  ///
  /// - `retriable: false`: The events are permanently canceled. Suitable when
  ///   the operation should never be attempted again (for example, invalid data
  ///   or an unauthorized action).
  ///
  /// The token itself stays canceled either way: an event that still holds
  /// it is canceled again immediately when re-added. Retrying requires
  /// creating the event again with a new [EventToken] (or without a token).
  ///
  /// ## Difference from `pause()`
  ///
  /// - `pause()` + `resume()`: Continues from paused state, event stays in
  ///   queue
  /// - `cancel(retriable: true)`: Stops the events; retry with a new token
  ///
  /// Has no effect if the token is already canceled.
  void cancel({Object? reason, bool retriable = true}) {
    if (isCancelled) return;
    _isPaused = false;
    _cancelData = (
      reason: reason ?? 'Cancelled by token',
      retriable: retriable,
    );
    _cancelCompleter?.complete(_cancelData);
    try {
      _notifyListeners();
    } finally {
      _managerListeners.clear();
    }
  }

  /// Whether this token is paused.
  bool get isPaused => _isPaused && !isCancelled;

  /// Whether this token has been canceled.
  bool get isCancelled => _cancelData != null;

  /// The cancellation data, or `null` if not canceled.
  TokenCancellation? get cancelData => _cancelData;

  /// Future that completes when this token is canceled.
  ///
  /// The completer is created lazily on first access.
  Future<TokenCancellation> get whenCancel {
    if (_cancelCompleter != null) return _cancelCompleter!.future;
    _cancelCompleter = Completer<TokenCancellation>();
    // If already cancelled, complete immediately
    if (_cancelData != null) {
      _cancelCompleter!.complete(_cancelData);
    }
    return _cancelCompleter!.future;
  }
}
