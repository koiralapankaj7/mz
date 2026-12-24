/// Shares with the engine the short way that [EventManager] logs an event it
/// runs at once, and the states [BaseEvent] has recorded.
part of 'event_engine.dart';

/// {@template mz_core.EventLogger}
/// Logger for tracking event lifecycle with configurable history size.
///
/// Provides colored console output and maintains a bounded event history
/// to prevent memory leaks in long-running applications.
///
/// ## Basic Usage
///
/// Creating an event logger with [EventManager]:
///
/// ```dart
/// final logger = EventLogger<AppState>(
///   debugLabel: 'app-events',
///   maxHistorySize: 100,
/// );
/// final manager = EventManager<AppState>(logger: logger);
/// ```
///
/// ## Custom Output
///
/// Send logs to a third-party service with a [LogOutput]:
///
/// ```dart
/// class BreadcrumbOutput extends LogOutput {
///   @override
///   void writeEntry(LogEntry entry) {
///     // Send to Sentry, Crashlytics, or Instabug
///     Sentry.addBreadcrumb(Breadcrumb(message: entry.message));
///   }
///
///   @override
///   Future<void> flush() async {}
/// }
///
/// final logger = EventLogger<AppState>(output: BreadcrumbOutput());
/// ```
///
/// ## Toggling Logging
///
/// Enable/disable logging at runtime:
///
/// ```dart
/// // Disable logging in release mode
/// logger.isEnabled = false;
///
/// // Toggle based on user preference
/// logger.isEnabled = userSettings.verboseLogging;
/// ```
///
/// ## Accessing Event History
///
/// Access logged events:
///
/// ```dart
/// // Get all logged events
/// final events = logger.events;
/// print('Logged ${logger.eventCount} events');
///
/// // Clear history
/// logger.clear();
/// ```
///
/// See also:
///
/// * [MZLogger], which provides the base logger with filtering support.
/// * [EventManager], which uses [EventLogger] to track event lifecycle.
/// * [Controller], which provides listener notification support.
/// {@endtemplate}
class EventLogger<T> extends MZLogger
    with EventLogTracking<BaseEvent<T>, EventState>, Controller {
  /// Creates an event logger with optional history size limit.
  ///
  /// [maxHistorySize] limits the number of events kept in memory.
  /// Defaults to 256 events; explicit `null` opts into unbounded history.
  /// A bounded value (such as 100-500) is recommended for long-running apps.
  EventLogger({
    super.debugLabel,
    super.output,
    super.filter,
    super.observer,
    super.onError,
    this.maxHistorySize = 256,
  }) {
    validateEventHistoryLimit();
  }

  /// Maximum number of events to keep in history.
  ///
  /// When set, older events are automatically removed when limit is reached.
  /// This prevents unbounded memory growth in long-running applications.
  @override
  final int? maxHistorySize;

  late final bool _isDefaultEventLogger = runtimeType == EventLogger<T>;
  late final bool _hasFastLogConfig =
      _isDefaultEventLogger &&
      filter == null &&
      observer == null &&
      sampleRate == 1.0 &&
      maxActiveGroups == null &&
      maxBufferedEntries == null &&
      maxEntriesPerGroup == null;

  @pragma('vm:prefer-inline')
  bool get _canFastLogSync =>
      _hasFastLogConfig && isEnabled && !isDisposed && !hasListeners;

  @pragma('vm:prefer-inline')
  bool get _canStartFastLogSync =>
      _canFastLogSync && !hasFastTrackedEvent(this);

  static const _ansiEsc = '\x1B[';

  BaseEvent<T>? _prependNextObserverFor;

  bool _materializePreassignedObserver(BaseEvent<T> event, int logGen) {
    final prev = _prependNextObserverFor;
    _prependNextObserverFor = event;
    try {
      return materializeFastTrackedEvent(this, event, logGen);
    } finally {
      _prependNextObserverFor = prev;
    }
  }

  @override
  void Function() observeEvent(BaseEvent<T> event, StateListener listener) {
    final state = event._stateController;
    if (identical(_prependNextObserverFor, event)) {
      _prependNextObserverFor = null;
      state._addListenerFirst(listener);
    } else {
      state.addListener(listener);
    }
    final EventToken? maybeToken;
    try {
      maybeToken = event.token;
    } on Object {
      state.removeListener(listener);
      rethrow;
    }
    if (maybeToken == null) return () => state.removeListener(listener);
    final token = maybeToken;
    // A token pauses its waiting events without changing their state
    // (BaseEvent.isPaused reads the token): log the pause, and the resume,
    // as the event's own pause and resume are.
    try {
      var paused = token.isPaused;
      void onToken() {
        if (token.isCancelled || token.isPaused == paused) return;
        paused = token.isPaused;
        if (state.value is EventQueue) {
          listener(paused ? EventState.pause() : state.value);
        }
      }

      token.addStateListener(onToken);
      return () {
        state.removeListener(listener);
        token.removeStateListener(onToken);
      };
    } on Object {
      state.removeListener(listener);
      rethrow;
    }
  }

  @override
  bool eventStateIsTerminal(EventState state) => state.isTerminal;

  @override
  bool get isDisposed => isEventTrackingDisposed || super.isDisposed;

  @override
  void logEventState(BaseEvent<T> event, EventState state) {
    if (!canRenderTrackedEvent(event)) return;
    switch (state) {
      case EventQueue():
        _logQueue(event);
        // Queued under a paused token, or resumed while its token is
        // paused: the event waits paused.
        if (event.token?.isPaused ?? false) _logPause(event);
      case EventPause():
        _logPause(event);
      case EventStart():
        _logStart(event);
      case EventComplete(:final data):
        _logDone(event, data);
      case EventError():
        _logError(event, state);
      case EventCancel(:final reason):
        _logCancel(event, reason);
      case EventProgress():
      case EventRetry():
        break;
    }
  }

  // Event-specific logging methods
  EventState? _statusOf(BaseEvent<T> event, String key) =>
      event._recordedState(key);

  DateTime _timeStampFor(BaseEvent<T> event, String key) {
    return _statusOf(event, key)?.timeStamp ?? DateTime.timestamp();
  }

  LogGroup? _groupFor(BaseEvent<T> event) {
    if (!canRenderTrackedEvent(event) || !isEnabled || isDisposed) return null;
    return activeTrackedEventGroup(this, event) ??
        tryTrackedEventGroup(
          event,
          title: event.name,
          description: event.description,
        );
  }

  void _logQueue(BaseEvent<T> event) {
    final entry = LogEntry(
      id: event.id,
      name: 'Queued',
      message: '$event',
      level: LogLevel.info,
      timestamp: _timeStampFor(event, EventQueue.key),
      color: '${_ansiEsc}33m',
    );
    if (_groupFor(event) case final group?) {
      logEntry(entry, groupId: group.id);
    }
  }

  void _logPause(BaseEvent<T> event) {
    final entry = LogEntry(
      id: event.id,
      name: 'Paused',
      level: LogLevel.info,
      timestamp: event._stateController.isPaused
          ? _timeStampFor(event, EventPause.key)
          : DateTime.timestamp(),
      color: '${_ansiEsc}33m',
    );
    if (_groupFor(event) case final group?) {
      logEntry(entry, groupId: group.id);
    }
  }

  void _logStart(BaseEvent<T> event) {
    markTrackedEventStarted(event);
    final entry = LogEntry(
      id: event.id,
      name: 'Started',
      level: LogLevel.info,
      timestamp: _timeStampFor(event, EventStart.key),
      color: '${_ansiEsc}36m',
    );
    if (_groupFor(event) case final group?) {
      logEntry(entry, groupId: group.id);
    }
  }

  void _logDone(BaseEvent<T> event, Object? data) {
    final end = _timeStampFor(event, EventComplete.key);
    final entry = LogEntry(
      id: event.id,
      name: 'Completed',
      message: data != null ? logTextOf(data) : null,
      level: LogLevel.info,
      timestamp: end,
      duration: trackedEventDuration(event),
      metadata: data != null ? ResultMetadata(data) : const <String, dynamic>{},
      color: '${_ansiEsc}32m',
    );
    _logEnd(event, entry);
  }

  void _logError(BaseEvent<T> event, EventError state) {
    final error = state.error;
    final end = _timeStampFor(event, EventError.key);
    final entry = LogEntry(
      id: event.id,
      name: 'Error',
      message: 'Error: ${logTextOf(error.error)}',
      level: LogLevel.error,
      timestamp: end,
      duration: trackedEventDuration(event),
      metadata: {'error': error.toJson()},
      color: '${_ansiEsc}31m',
    );
    if (_logEnd(event, entry) && !isBuffered) state._markReceived();
  }

  /// Whether [entry] is written with the group of the [event] it ends.
  bool _logEnd(BaseEvent<T> event, LogEntry entry) {
    final group = _groupFor(event);
    if (group == null) return false;
    final bool isLogged;
    final bool isWritten;
    try {
      isLogged = logEntry(entry, groupId: group.id);
    } finally {
      // Also when the entry is refused: the ones before it were accepted.
      isWritten = completeTrackedEventGroup(event, group);
    }
    return isLogged && isWritten;
  }

  void _logCancel(BaseEvent<T> event, Object? reason) {
    final end = _timeStampFor(event, EventCancel.key);
    final entry = LogEntry(
      id: event.id,
      name: 'Cancelled',
      message: reason != null ? logTextOf(reason) : 'Event cancelled',
      level: LogLevel.warning,
      timestamp: end,
      duration: trackedEventDuration(event),
      metadata: {'reason': _loggableReason(reason)},
      color: '${_ansiEsc}33m',
    );
    _logEnd(event, entry);
  }

  @override
  bool logEntry(LogEntry entry, {String? groupId}) {
    final isLogged = super.logEntry(entry, groupId: groupId);
    if (isLogged) notifyListeners(key: entry.name, value: entry);
    return isLogged;
  }

  @override
  bool completeGroup(String groupId) {
    if (!isEnabled || super.isDisposed) return false;
    final isWritten = super.completeGroup(groupId);
    notifyListeners(key: groupId);
    return isWritten;
  }

  /// Clears all logged events and notifies listeners.
  void clear() {
    final hadHistory = eventCount > 0;
    final errors = EventCallbackErrors()..invoke(clearEventTracking);
    if (hadHistory) errors.invoke(notifyListeners);
    errors.rethrowIfPresent();
  }

  void _materializeFastToTracked(
    BaseEvent<T> event,
    int logGen, {
    required EventManager<T> manager,
    required int runGen,
    required DateTime? qTs,
    required DateTime? sTs,
    required String eventId,
    required String eventLabel,
    required String eventName,
    required String eventDescription,
  }) {
    if (!isFastTrackedEvent(this, event, logGen)) return;
    if (isDisposed || !isEnabled || manager._closed) {
      finishFastTrackedEvent(this, event, logGen);
      return;
    }
    final now = DateTime.timestamp();
    if (isDisposed ||
        !isEnabled ||
        manager._closed ||
        !manager._stillOwnsFastRun(event, runGen) ||
        event.isUsed ||
        event.isCancelled) {
      finishFastTrackedEvent(this, event, logGen);
      return;
    }
    if (!_materializePreassignedObserver(event, logGen)) return;
    if (isDisposed || !isEnabled || manager._closed) return;
    final group = tryTrackedEventGroup(
      event,
      title: eventName,
      description: eventDescription,
    );
    if (group == null) return;
    // Queued & Started already advanced changeVersion before buildAction ran
    // (when no listeners existed and isEnabled was true); populate the group
    // buffer via super.logEntry without double-bumping changeVersion or
    // retroactively notifying listeners attached inside buildAction.
    super.logEntry(
      LogEntry(
        id: eventId,
        name: 'Queued',
        message: eventLabel,
        level: LogLevel.info,
        timestamp: qTs ?? now,
        color: '${_ansiEsc}33m',
      ),
      groupId: group.id,
    );
    markTrackedEventStarted(event);
    super.logEntry(
      LogEntry(
        id: eventId,
        name: 'Started',
        level: LogLevel.info,
        timestamp: sTs ?? now,
        color: '${_ansiEsc}36m',
      ),
      groupId: group.id,
    );
  }

  @pragma('vm:prefer-inline')
  void _recordFastQueuedAndStarted() {
    if (LogLevel.info.severity >= minimumLevel.severity) {
      // Fast sync entry guarantees !hasListeners && !isDisposed && isEnabled.
      notifyListeners();
      notifyListeners();
    }
  }

  void _logFastSyncCompleted(
    BaseEvent<T> event,
    int logGen,
    Object? data, {
    required DateTime? qTs,
    required DateTime? sTs,
    required DateTime? cTs,
    required int durationMicros,
    required String eventId,
    required String eventLabel,
    required String eventName,
    required String eventDescription,
  }) {
    if (!isFastTrackedEvent(this, event, logGen)) return;
    try {
      if (!isEnabled || isDisposed) return;
      final now = cTs ?? DateTime.timestamp();
      final id = eventId;
      final groupId = 'event-log-${nextEventLogGroupNumber()}';
      final group = LogGroup(
        id: groupId,
        title: eventName,
        description: eventDescription,
      );
      if (LogLevel.info.severity < minimumLevel.severity) {
        if (hasListeners) {
          notifyListeners(key: groupId);
        } else {
          notifyListeners();
        }
        return;
      }
      final duration = durationMicros <= 0
          ? Duration.zero
          : Duration(microseconds: durationMicros);
      final completedEntry = LogEntry(
        id: id,
        name: 'Completed',
        message: data != null ? logTextOf(data) : null,
        level: LogLevel.info,
        timestamp: now,
        duration: duration,
        metadata: data != null
            ? ResultMetadata(data)
            : const <String, dynamic>{},
        color: '${_ansiEsc}32m',
      );
      final entries = <LogEntry>[
        LogEntry(
          id: id,
          name: 'Queued',
          message: eventLabel,
          level: LogLevel.info,
          timestamp: qTs ?? now,
          color: '${_ansiEsc}33m',
        ),
        LogEntry(
          id: id,
          name: 'Started',
          level: LogLevel.info,
          timestamp: sTs ?? now,
          color: '${_ansiEsc}36m',
        ),
        completedEntry,
      ];
      if (!isFastTrackedEvent(this, event, logGen) ||
          !isEnabled ||
          isDisposed) {
        return;
      }
      if (!hasListeners) {
        notifyListeners();
      } else {
        notifyListeners(key: 'Completed', value: completedEntry);
        if (!isFastTrackedEvent(this, event, logGen) ||
            !isEnabled ||
            isDisposed) {
          return;
        }
      }
      try {
        output.writeGroup(group, entries);
      } on Object catch (e, st) {
        handleLoggingError(e, st);
      }
      if (hasListeners) {
        notifyListeners(key: groupId);
      } else {
        notifyListeners();
      }
    } finally {
      finishFastTrackedEvent(this, event, logGen);
    }
  }

  void _logFastSyncError(
    BaseEvent<T> event,
    int logGen,
    EventError state, {
    required DateTime? qTs,
    required DateTime? sTs,
    required int durationMicros,
    required String eventId,
    required String eventLabel,
    required String eventName,
    required String eventDescription,
  }) {
    if (!isFastTrackedEvent(this, event, logGen)) return;
    try {
      if (!isEnabled || isDisposed) return;
      final error = state.error;
      final now = state.timeStamp ?? DateTime.timestamp();
      final id = eventId;
      final groupId = 'event-log-${nextEventLogGroupNumber()}';
      final group = LogGroup(
        id: groupId,
        title: eventName,
        description: eventDescription,
      );
      final duration = durationMicros <= 0
          ? Duration.zero
          : Duration(microseconds: durationMicros);
      final entries = <LogEntry>[];
      if (LogLevel.info.severity >= minimumLevel.severity) {
        entries
          ..add(
            LogEntry(
              id: id,
              name: 'Queued',
              message: eventLabel,
              level: LogLevel.info,
              timestamp: qTs ?? now,
              color: '${_ansiEsc}33m',
            ),
          )
          ..add(
            LogEntry(
              id: id,
              name: 'Started',
              level: LogLevel.info,
              timestamp: sTs ?? now,
              color: '${_ansiEsc}36m',
            ),
          );
      }
      LogEntry? errorEntry;
      if (LogLevel.error.severity >= minimumLevel.severity) {
        errorEntry = LogEntry(
          id: id,
          name: 'Error',
          message: 'Error: ${logTextOf(error.error)}',
          level: LogLevel.error,
          timestamp: now,
          duration: duration,
          metadata: {'error': error.toJson()},
          color: '${_ansiEsc}31m',
        );
        entries.add(errorEntry);
      }
      if (!isFastTrackedEvent(this, event, logGen) ||
          !isEnabled ||
          isDisposed) {
        return;
      }
      if (errorEntry != null) {
        if (!hasListeners) {
          notifyListeners();
        } else {
          notifyListeners(key: errorEntry.name, value: errorEntry);
          if (!isFastTrackedEvent(this, event, logGen) ||
              !isEnabled ||
              isDisposed) {
            return;
          }
        }
      }
      if (entries.isNotEmpty) {
        try {
          output.writeGroup(group, entries);
          if (errorEntry != null && !isBuffered) state._markReceived();
        } on Object catch (e, st) {
          handleLoggingError(e, st);
        }
      }
      if (hasListeners) {
        notifyListeners(key: groupId);
      } else {
        notifyListeners();
      }
    } finally {
      finishFastTrackedEvent(this, event, logGen);
    }
  }

  void _logFastSyncCancel(
    BaseEvent<T> event,
    int logGen,
    Object? reason, {
    required DateTime? qTs,
    required DateTime? sTs,
    required DateTime? cTs,
    required int durationMicros,
    String? eventId,
    String? eventLabel,
    String? eventName,
    String? eventDescription,
  }) {
    if (!isFastTrackedEvent(this, event, logGen)) return;
    try {
      if (!isEnabled || isDisposed) return;
      final now = cTs ?? DateTime.timestamp();
      final id = eventId ?? event.id;
      final groupId = 'event-log-${nextEventLogGroupNumber()}';
      final group = LogGroup(
        id: groupId,
        title: eventName ?? event.name,
        description: eventDescription ?? event.description,
      );
      final duration = durationMicros <= 0
          ? Duration.zero
          : Duration(microseconds: durationMicros);
      final entries = <LogEntry>[];
      if (LogLevel.info.severity >= minimumLevel.severity) {
        entries
          ..add(
            LogEntry(
              id: id,
              name: 'Queued',
              message: eventLabel ?? '$event',
              level: LogLevel.info,
              timestamp: qTs ?? now,
              color: '${_ansiEsc}33m',
            ),
          )
          ..add(
            LogEntry(
              id: id,
              name: 'Started',
              level: LogLevel.info,
              timestamp: sTs ?? now,
              color: '${_ansiEsc}36m',
            ),
          );
      }
      LogEntry? cancelEntry;
      if (LogLevel.warning.severity >= minimumLevel.severity) {
        cancelEntry = LogEntry(
          id: id,
          name: 'Cancelled',
          message: reason != null ? logTextOf(reason) : 'Event cancelled',
          level: LogLevel.warning,
          timestamp: now,
          duration: duration,
          metadata: {'reason': _loggableReason(reason)},
          color: '${_ansiEsc}33m',
        );
        entries.add(cancelEntry);
      }
      if (!isFastTrackedEvent(this, event, logGen) ||
          !isEnabled ||
          isDisposed) {
        return;
      }
      if (cancelEntry != null) {
        if (!hasListeners) {
          notifyListeners();
        } else {
          notifyListeners(key: cancelEntry.name, value: cancelEntry);
          if (!isFastTrackedEvent(this, event, logGen) ||
              !isEnabled ||
              isDisposed) {
            return;
          }
        }
      }
      if (entries.isNotEmpty) {
        try {
          output.writeGroup(group, entries);
        } on Object catch (e, st) {
          handleLoggingError(e, st);
        }
      }
      if (hasListeners) {
        notifyListeners(key: groupId);
      } else {
        notifyListeners();
      }
    } finally {
      finishFastTrackedEvent(this, event, logGen);
    }
  }

  /// Releases event subscriptions, groups, timers, and controller listeners.
  ///
  /// Caller-owned output is neither flushed nor disposed. Calling [dispose]
  /// more than once is safe and has no effect.
  @override
  void dispose() {
    if (isDisposed) return;
    EventCallbackErrors()
      ..invoke(disposeLoggingResources)
      ..invoke(disposeEventTracking)
      ..invoke(super.dispose)
      ..rethrowIfPresent();
  }
}

/// A sanitizer refuses objects it cannot look into, and with them the entry.
Object? _loggableReason(Object? reason) =>
    reason is num || reason is bool || reason == null
    ? reason
    : logTextOf(reason);
