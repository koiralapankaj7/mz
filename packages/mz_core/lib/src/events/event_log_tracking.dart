import 'dart:collection';

import 'package:meta/meta.dart';
import 'package:mz_core/src/logging/logger.dart';

class _EventLogSubscription<E> {
  _EventLogSubscription(this.event);
  final E event;
  bool active = true;
  void Function()? cancel;
  LogGroup? group;
  int startMicros = -1;
}

final class _FastActiveSlot<E> {
  _FastActiveSlot();
}

/// Owns bounded history, lifecycle subscriptions and per-admission log groups.
///
/// Adapters supply state observation and rendering. Eviction and clear stop
/// tracking that admission without canceling its caller-owned event.
mixin EventLogTracking<E extends Object, S> on MZLogger {
  /// Maximum retained admissions, or `null` for explicitly unbounded history.
  int? get maxHistorySize;

  final _history = ListQueue<Object>();
  final _subscriptions = HashMap<E, _EventLogSubscription<E>>.identity();
  final _fastSlot = _FastActiveSlot<E>();
  bool _trackingClosed = false;
  final _rendering = HashMap<E, _EventLogSubscription<E>>.identity();
  E? _currentRenderEvent;
  _EventLogSubscription<E>? _currentRenderSub;
  E? _fastActiveEvent;
  int _fastActiveGeneration = 0;
  Stopwatch? _sharedClock;

  /// Immutable snapshot of retained events, oldest first.
  Iterable<E> get events => List<E>.unmodifiable(
    _history.map(
      (admission) => switch (admission) {
        _EventLogSubscription<E>(:final event) => event,
        _FastActiveSlot<E>() => _fastActiveEvent!,
        _ => admission as E,
      },
    ),
  );

  /// Number of retained admissions.
  int get eventCount => _history.length;

  /// Number of active, owned event subscriptions.
  int get trackedEventCount =>
      _subscriptions.length + (_fastActiveEvent != null ? 1 : 0);

  /// Whether event tracking has been disposed.
  @protected
  bool get isEventTrackingDisposed => _trackingClosed;

  /// Validates the adapter's history configuration in release builds.
  @protected
  void validateEventHistoryLimit() {
    if (maxHistorySize case final limit? when limit <= 0) {
      throw ArgumentError.value(limit, 'maxHistorySize', 'Must be positive');
    }
  }

  /// Registers state observation and returns its cancellation function.
  @protected
  void Function() observeEvent(E event, void Function(S? state) listener);

  /// Returns whether [state] finishes the current admission.
  @protected
  bool eventStateIsTerminal(S state);

  /// Renders a state using the adapter's event and state types.
  @protected
  void logEventState(E event, S state);

  /// Tracks one admission, replacing any prior observation of the same event.
  void addEvent(E event) {
    if (_trackingClosed || !isEnabled || isDisposed) return;
    if (identical(_fastActiveEvent, event)) {
      _replaceFastSlotWith(event);
      _fastActiveEvent = null;
      _fastActiveGeneration++;
    }
    final previous = _subscriptions.isEmpty ? null : _subscriptions[event];
    final subscription = _EventLogSubscription<E>(event);
    // Publish order before caller cancellation can reenter tracking.
    _subscriptions[event] = subscription;
    _history.addLast(subscription);
    try {
      if (maxHistorySize case final limit?) {
        while (_history.length > limit) {
          final oldest = _history.removeFirst();
          if (oldest is _EventLogSubscription<E>) {
            _release(oldest.event, oldest);
          } else if (identical(oldest, _fastSlot)) {
            _fastActiveEvent = null;
            _fastActiveGeneration++;
          }
        }
      }
      if (previous != null) _release(event, previous);
      if (!_ownsSubscription(event, subscription)) return;
      final cancel = observeEvent(event, (state) {
        _deliverTrackedState(event, subscription, state);
      });
      if (_ownsSubscription(event, subscription)) {
        subscription.cancel = cancel;
      } else {
        cancel();
      }
    } on Object {
      _history.removeWhere((item) => identical(item, subscription));
      _release(event, subscription);
      rethrow;
    }
  }

  void _deliverTrackedState(
    E event,
    _EventLogSubscription<E> subscription,
    S? state,
  ) {
    if (!_ownsSubscription(event, subscription) || state == null) return;
    final terminal = eventStateIsTerminal(state);
    if (!_ownsSubscription(event, subscription)) return;
    if (terminal) subscription.active = false;
    Object? failure;
    StackTrace? failureStack;
    final prevCurEvent = _currentRenderEvent;
    final prevCurSub = _currentRenderSub;
    _EventLogSubscription<E>? prevSpilled;
    if (prevCurEvent != null) {
      prevSpilled = _rendering[prevCurEvent];
      _rendering[prevCurEvent] = prevCurSub!;
    }
    _currentRenderEvent = event;
    _currentRenderSub = subscription;
    try {
      if (isEnabled && !isDisposed) {
        logEventState(event, state);
      }
    } on Object catch (error, stack) {
      failure = error;
      failureStack = stack;
    } finally {
      _currentRenderEvent = prevCurEvent;
      _currentRenderSub = prevCurSub;
      if (prevCurEvent != null) {
        if (prevSpilled == null) {
          _rendering.remove(prevCurEvent);
        } else {
          _rendering[prevCurEvent] = prevSpilled;
        }
      }
    }
    if (terminal) {
      try {
        _release(event, subscription);
      } on Object catch (error, stack) {
        failure ??= error;
        failureStack ??= stack;
      }
    }
    if (failure case final error?) {
      Error.throwWithStackTrace(error, failureStack!);
    }
  }

  _EventLogSubscription<E>? _lookupSubscription(E event) {
    if (identical(_currentRenderEvent, event)) return _currentRenderSub;
    return _rendering[event] ?? _subscriptions[event];
  }

  bool _ownsSubscription(E event, _EventLogSubscription<E> subscription) =>
      !_trackingClosed &&
      subscription.active &&
      identical(_subscriptions[event], subscription);

  /// Returns whether the current rendering still owns this event admission.
  @protected
  bool canRenderTrackedEvent(E event) {
    final subscription = _lookupSubscription(event);
    return subscription != null && _ownsRendering(event, subscription);
  }

  /// Marks the start of execution for the currently tracked admission.
  @protected
  void markTrackedEventStarted(E event) {
    final subscription = _lookupSubscription(event);
    if (subscription == null || !_ownsRendering(event, subscription)) return;
    final clock = _sharedClock ??= (Stopwatch()..start());
    subscription.startMicros = clock.elapsedMicroseconds;
  }

  /// Elapsed duration since [markTrackedEventStarted] for this admission, or
  /// [Duration.zero] if execution had not started.
  @protected
  Duration trackedEventDuration(E event) {
    final subscription = _lookupSubscription(event);
    final start = subscription?.startMicros ?? -1;
    if (start < 0) return Duration.zero;
    return Duration(microseconds: _sharedClock!.elapsedMicroseconds - start);
  }

  /// Returns this admission's group, recreating expired groups as needed.
  ///
  /// Throws when called without current ownership. Platform bindings can use
  /// [tryTrackedEventGroup] to skip a state whose rendering has been retired.
  @protected
  LogGroup trackedEventGroup(
    E event, {
    required String title,
    required String description,
  }) =>
      tryTrackedEventGroup(event, title: title, description: description) ??
      (throw StateError('Event is no longer tracked by this rendering'));

  /// Returns a group only while the captured rendering owns this admission.
  ///
  /// Nested state delivery restores its outer context on return. Terminal
  /// rendering remains allowed until its owned subscription is released.
  @protected
  LogGroup? tryTrackedEventGroup(
    E event, {
    required String title,
    required String description,
  }) {
    final subscription = _lookupSubscription(event);
    if (subscription == null || !_ownsRendering(event, subscription)) {
      return null;
    }
    if (subscription.group case final group?) {
      final active = hasActiveLogGroup(group.id);
      if (!_ownsRendering(event, subscription)) return null;
      if (active) return group;
    }
    final group = LogGroup(
      id: 'event-log-${++_groupCounter}',
      title: title,
      description: description,
    );
    subscription.group = group;
    try {
      startGroup(group);
    } on Object {
      if (identical(subscription.group, group)) subscription.group = null;
      discardLogGroup(group.id);
      rethrow;
    }
    if (!_ownsRendering(event, subscription)) {
      discardLogGroup(group.id);
      return null;
    }
    return group;
  }

  bool _ownsRendering(E event, _EventLogSubscription<E> subscription) =>
      !_trackingClosed && identical(_subscriptions[event], subscription);

  static int _groupCounter = 0;

  /// Completes only the group owned by this admission.
  ///
  /// Returns what [completeGroup] returns, and `false` when the group is not
  /// active.
  @protected
  bool completeTrackedEventGroup(E event, LogGroup group) {
    final subscription = _lookupSubscription(event);
    if (subscription == null ||
        !_ownsRendering(event, subscription) ||
        !identical(subscription.group, group)) {
      return false;
    }
    subscription.group = null;
    try {
      return hasActiveLogGroup(group.id) && completeGroup(group.id);
    } finally {
      discardLogGroup(group.id);
    }
  }

  void _release(E event, _EventLogSubscription<E> subscription) {
    subscription.active = false;
    if (identical(_subscriptions[event], subscription)) {
      _subscriptions.remove(event);
    }
    final cancel = subscription.cancel;
    final group = subscription.group;
    subscription
      ..cancel = null
      ..group = null;
    try {
      cancel?.call();
    } finally {
      if (group != null) discardLogGroup(group.id);
    }
  }

  /// Releases owned history and subscriptions, preserving caller-owned events.
  @protected
  bool clearEventTracking() {
    final changed = _history.isNotEmpty || _fastActiveEvent != null;
    if (_fastActiveEvent != null) {
      _fastActiveEvent = null;
      _fastActiveGeneration++;
    }
    _history.clear();
    if (_subscriptions.isEmpty) return changed;
    final subscriptions = _subscriptions.entries.toList();
    Object? failure;
    StackTrace? failureStack;
    for (final MapEntry(:key, :value) in subscriptions) {
      try {
        _release(key, value);
      } on Object catch (error, stack) {
        failure ??= error;
        failureStack ??= stack;
      }
    }
    if (failure case final error?) {
      Error.throwWithStackTrace(error, failureStack!);
    }
    return changed;
  }

  /// Closes admission before releasing resources.
  ///
  /// Safe to call repeatedly.
  @protected
  void disposeEventTracking() {
    if (_trackingClosed) return;
    _trackingClosed = true;
    clearEventTracking();
  }

  void _replaceFastSlotWith(Object replacement) {
    if (_history.isEmpty) return;
    if (identical(_history.last, _fastSlot)) {
      _history
        ..removeLast()
        ..addLast(replacement);
      return;
    }
    final items = _history.toList(growable: false);
    _history.clear();
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      _history.addLast(identical(item, _fastSlot) ? replacement : item);
    }
  }

  int _beginFast(E event) {
    if (_fastActiveEvent case final prev?) {
      _replaceFastSlotWith(prev);
      _fastActiveEvent = null;
      _fastActiveGeneration++;
    }
    if (_subscriptions.isNotEmpty) {
      final previous = _subscriptions[event];
      if (previous != null) _release(event, previous);
    }
    _fastActiveEvent = event;
    _history.addLast(_fastSlot);
    try {
      if (maxHistorySize case final limit?) {
        while (_history.length > limit) {
          final oldest = _history.removeFirst();
          if (oldest is _EventLogSubscription<E>) {
            _release(oldest.event, oldest);
          } else if (identical(oldest, _fastSlot)) {
            _fastActiveEvent = null;
          }
        }
      }
    } on Object {
      if (identical(_fastActiveEvent, event)) {
        _fastActiveEvent = null;
        _history.removeWhere((item) => identical(item, _fastSlot));
      }
      rethrow;
    }
    return ++_fastActiveGeneration;
  }

  LogGroup? _activeTrackedGroup(E event) {
    final subscription = _lookupSubscription(event);
    if (subscription == null || !_ownsRendering(event, subscription)) {
      return null;
    }
    if (subscription.group case final group?) {
      final active = hasActiveLogGroup(group.id);
      if (!_ownsRendering(event, subscription)) return null;
      if (active) return group;
    }
    return null;
  }

  bool _finishFast(E event, int generation) {
    if (_fastActiveGeneration != generation ||
        !identical(_fastActiveEvent, event)) {
      return false;
    }
    _replaceFastSlotWith(event);
    _fastActiveEvent = null;
    return true;
  }

  bool _isFastTracked(E event, int generation) =>
      _fastActiveGeneration == generation && identical(_fastActiveEvent, event);

  bool get _hasFastActive => _fastActiveEvent != null;

  bool _materializeFast(E event, int generation) {
    if (_fastActiveGeneration != generation ||
        !identical(_fastActiveEvent, event)) {
      return false;
    }
    if (_trackingClosed || isDisposed || !isEnabled) {
      _replaceFastSlotWith(event);
      _fastActiveEvent = null;
      return false;
    }
    final previous = _subscriptions.isEmpty ? null : _subscriptions[event];
    final subscription = _EventLogSubscription<E>(event);
    _fastActiveEvent = null;
    _subscriptions[event] = subscription;
    _replaceFastSlotWith(subscription);
    try {
      if (previous != null) _release(event, previous);
      if (!_ownsSubscription(event, subscription)) return false;
      final cancel = observeEvent(event, (state) {
        _deliverTrackedState(event, subscription, state);
      });
      if (_ownsSubscription(event, subscription)) {
        subscription.cancel = cancel;
      } else {
        cancel();
        return false;
      }
    } on Object {
      _history.removeWhere((item) => identical(item, subscription));
      _release(event, subscription);
      rethrow;
    }
    return true;
  }

  @pragma('vm:prefer-inline')
  int _readClockMicros() =>
      (_sharedClock ??= (Stopwatch()..start())).elapsedMicroseconds;
}

/// Starts fast synchronous event history tracking for [event] on [tracking].
int beginFastTrackedEvent<E extends Object, S>(
  EventLogTracking<E, S> tracking,
  E event,
) => tracking._beginFast(event);

/// Completes a fast synchronous tracked [event] for [generation] on
/// [tracking].
bool finishFastTrackedEvent<E extends Object, S>(
  EventLogTracking<E, S> tracking,
  E event,
  int generation,
) => tracking._finishFast(event, generation);

/// Returns an existing active [LogGroup] for [event] on [tracking] without
/// eagerly evaluating group title or description.
LogGroup? activeTrackedEventGroup<E extends Object, S>(
  EventLogTracking<E, S> tracking,
  E event,
) => tracking._activeTrackedGroup(event);

/// Returns whether [event] is still the active fast-tracked event for
/// [generation] on [tracking].
bool isFastTrackedEvent<E extends Object, S>(
  EventLogTracking<E, S> tracking,
  E event,
  int generation,
) => tracking._isFastTracked(event, generation);

/// Returns whether any fast-tracked event is currently active on [tracking].
@pragma('vm:prefer-inline')
bool hasFastTrackedEvent<E extends Object, S>(
  EventLogTracking<E, S> tracking,
) => tracking._hasFastActive;

/// Upgrades a fast-started [event] for [generation] to full tracking in place
/// in history order on [tracking].
bool materializeFastTrackedEvent<E extends Object, S>(
  EventLogTracking<E, S> tracking,
  E event,
  int generation,
) => tracking._materializeFast(event, generation);

/// Reads the shared monotonic microsecond clock from [tracking].
@pragma('vm:prefer-inline')
int readFastEventClockMicros<E extends Object, S>(
  EventLogTracking<E, S> tracking,
) => tracking._readClockMicros();

/// Allocates and returns the next unique event log group sequence number.
@pragma('vm:prefer-inline')
int nextEventLogGroupNumber() => ++EventLogTracking._groupCounter;
