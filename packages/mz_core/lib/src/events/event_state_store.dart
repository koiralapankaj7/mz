import 'dart:collection';

/// Receives the state captured for one notification, including reset to
/// `null`.
typedef EventStateObserver<S> = void Function(S? state);

/// Shared typed state delivery for canonical and Flutter event controllers.
///
/// Duplicate registrations are supported. Removal during delivery is deferred
/// until the outermost notification finishes. Additions skip the current
/// iteration, but enter nested notifications. Every captured callback is
/// attempted before the first error is rethrown. Removal compacts in one pass.
class EventStateStore<S> {
  /// Creates a state store with an optional initial value.
  EventStateStore([S? initialValue]) : _value = initialValue;

  S? _value;
  int _revision = 0;
  // Single-slot storage:
  // null | EventStateObserver<S> | List<EventStateObserver<S>>.
  Object? _listeners;
  int _depth = 0;
  HashMap<EventStateObserver<S>, int>? _pendingRemovals;

  /// Current state; nested notifications may update it during outer delivery.
  ///
  /// Setting this property commits a changed value before notifying listeners.
  /// Equality-driven nested writes or resets invalidate the outer write, and
  /// equality errors preserve their cause and any committed nested changes.
  S? get value => _value;

  set value(S? state) {
    final revision = _revision;
    final equal = _value == state;
    if (_revision != revision || equal) return;
    _revision++;
    _value = state;
    _notify(state);
  }

  /// Commits a changed value, calls [leading] as the first observer, then
  /// notifies every listener captured before [leading] ran.
  ///
  /// Every observer is attempted before the first error is rethrown, matching
  /// registration of [leading] ahead of existing listeners.
  void setWithLeadingObserver(S? state, void Function() leading) {
    final revision = _revision;
    final equal = _value == state;
    if (_revision != revision || equal) return;
    _revision++;
    _value = state;
    final listeners = _listeners;
    final listLength = listeners is List<EventStateObserver<S>>
        ? listeners.length
        : 0;
    Object? failure;
    StackTrace? failureStack;
    _depth++;
    try {
      try {
        leading();
      } on Object catch (error, stackTrace) {
        failure = error;
        failureStack = stackTrace;
      }
      if (listeners is List<EventStateObserver<S>>) {
        for (var index = 0; index < listLength; index++) {
          try {
            listeners[index](state);
          } on Object catch (error, stackTrace) {
            failure ??= error;
            failureStack ??= stackTrace;
          }
        }
      } else if (listeners != null) {
        try {
          (listeners as EventStateObserver<S>)(state);
        } on Object catch (error, stackTrace) {
          failure ??= error;
          failureStack ??= stackTrace;
        }
      }
    } finally {
      _depth--;
      if (_depth == 0) _compactRemovals();
    }
    if (failure case final error?) {
      Error.throwWithStackTrace(error, failureStack!);
    }
  }

  /// Clears stored state without notifying, for explicit admission reuse.
  void reset() {
    _revision++;
    _value = null;
  }

  /// Stored registrations, including deferred removals during delivery.
  int get listenerCount => switch (_listeners) {
    null => 0,
    final List<EventStateObserver<S>> list => list.length,
    _ => 1,
  };

  /// Whether there are stored registrations.
  bool get hasListeners => _listeners != null;

  /// Appends a registration; equal callbacks remain separate registrations.
  void addListener(EventStateObserver<S> listener) {
    switch (_listeners) {
      case null:
        _listeners = listener;
      case final List<EventStateObserver<S>> list:
        list.add(listener);
      case final EventStateObserver<S> existing:
        _listeners = <EventStateObserver<S>>[existing, listener];
    }
  }

  /// Inserts a registration ahead of existing listeners when no notification
  /// is active, or appends during active delivery to avoid shifting indices.
  void addListenerFirst(EventStateObserver<S> listener) {
    if (_depth != 0) {
      addListener(listener);
      return;
    }
    switch (_listeners) {
      case null:
        _listeners = listener;
      case final List<EventStateObserver<S>> list:
        list.insert(0, listener);
      case final EventStateObserver<S> existing:
        _listeners = <EventStateObserver<S>>[listener, existing];
    }
  }

  /// Removes one registration, deferring while any notification is active.
  void removeListener(EventStateObserver<S> listener) {
    final listeners = _listeners;
    if (listeners == null) return;
    if (_depth != 0) {
      if (listeners is List<EventStateObserver<S>>) {
        var existing = 0;
        for (var index = 0; index < listeners.length; index++) {
          if (listeners[index] == listener) existing++;
        }
        if (existing == 0) return;
        final pending = _pendingRemovals ??= HashMap();
        final current = pending[listener] ?? 0;
        if (current < existing) {
          pending[listener] = current + 1;
        }
      } else if (listeners == listener) {
        final pending = _pendingRemovals ??= HashMap();
        pending[listener] = 1;
      }
    } else {
      if (listeners is List<EventStateObserver<S>>) {
        listeners.remove(listener);
        if (listeners.isEmpty) {
          _listeners = null;
        } else if (listeners.length == 1) {
          _listeners = listeners[0];
        }
      } else if (listeners == listener) {
        _listeners = null;
      }
    }
  }

  void _notify(S? state) {
    final listeners = _listeners;
    if (listeners == null) return;
    Object? failure;
    StackTrace? failureStack;
    _depth++;
    try {
      if (listeners is List<EventStateObserver<S>>) {
        final length = listeners.length;
        for (var index = 0; index < length; index++) {
          try {
            listeners[index](state);
          } on Object catch (error, stackTrace) {
            failure ??= error;
            failureStack ??= stackTrace;
          }
        }
      } else {
        try {
          (listeners as EventStateObserver<S>)(state);
        } on Object catch (error, stackTrace) {
          failure = error;
          failureStack = stackTrace;
        }
      }
    } finally {
      _depth--;
      if (_depth == 0) _compactRemovals();
    }
    if (failure case final error?) {
      Error.throwWithStackTrace(error, failureStack!);
    }
  }

  void _compactRemovals() {
    final pending = _pendingRemovals;
    if (pending == null) return;
    _pendingRemovals = null;
    final listeners = _listeners;
    if (listeners == null) return;
    if (listeners is List<EventStateObserver<S>>) {
      var retained = 0;
      for (var index = 0; index < listeners.length; index++) {
        final listener = listeners[index];
        final count = pending[listener] ?? 0;
        if (count == 0) {
          listeners[retained++] = listener;
        } else if (count == 1) {
          pending.remove(listener);
        } else {
          pending[listener] = count - 1;
        }
      }
      if (retained == 0) {
        _listeners = null;
      } else if (retained == 1) {
        _listeners = listeners[0];
      } else {
        listeners.length = retained;
      }
    } else if ((pending[listeners as EventStateObserver<S>] ?? 0) > 0) {
      _listeners = null;
    }
  }
}
