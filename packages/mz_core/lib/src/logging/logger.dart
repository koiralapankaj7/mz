/// Flutter-independent logging with explicit platform output ports.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:mz_core/src/logging/log_models.dart';
import 'package:mz_core/src/scheduling/event_turn.dart';

export 'log_models.dart';

/// Cancels a scheduled event-loop turn.
typedef LogTurnCanceler = void Function();

/// Schedules a callback on a deferred event-loop turn and returns its canceler.
typedef LogTurnScheduler = LogTurnCanceler Function(void Function() callback);

/// {@template mz_core.MZLogger}
/// A flexible logging system with level filtering, sampling, and group support.
///
/// [MZLogger] provides structured logging with the following features:
///
/// * **Level filtering**: Control which severity levels are logged
/// * **Sampling**: Probabilistically log messages to reduce volume
/// * **Log groups**: Organize related log entries together
/// * **Multiple outputs**: Console, file, JSON, or rotating files
/// * **Custom formatting**: Control how logs are displayed
/// * **Error handling**: Graceful error handling with callbacks
///
/// ## Basic Usage
///
/// Creating a logger and logging different severity levels:
///
/// ```dart
/// final logger = MZLogger(
///   output: ConsoleOutput(
///     formatter: LogFormatter(enableColors: true),
///   ),
///   minimumLevel: LogLevel.debug,
/// );
///
/// logger.trace('Detailed trace information');
/// logger.debug('Debug message');
/// logger.info('Application started');
/// logger.warning('Low memory warning');
/// logger.error('Failed to connect');
/// logger.fatal('Critical system failure');
/// ```
///
/// ## Using Log Groups
///
/// Group related log entries for better organization:
///
/// ```dart
/// // Manual grouping
/// logger.startGroup(const LogGroup(
///   id: 'user-auth',
///   title: 'User Authentication',
///   description: 'Login flow',
/// ));
///
/// logger.logEntry(
///   LogEntry(
///     name: 'AuthStart',
///     level: LogLevel.info,
///     timestamp: DateTime.now(),
///     message: 'Starting authentication',
///   ),
///   groupId: 'user-auth',
/// );
///
/// logger.completeGroup('user-auth');
///
/// // Or use the convenience method
/// await logger.group('api-call', 'Fetch Data', () async {
///   // Entries join the group only through its groupId.
///   logger.info('Making API request', groupId: 'api-call');
///   final data = await fetchData();
///   logger.info('Data received', groupId: 'api-call');
///   return data;
/// });
/// ```
///
/// ## Level Filtering and Sampling
///
/// Controlling log volume with filters and sampling:
///
/// ```dart
/// // Only log warnings and above
/// final logger = MZLogger(
///   minimumLevel: LogLevel.warning,
/// );
///
/// // Log only 10% of messages (useful for high-volume logs)
/// final sampledLogger = MZLogger(
///   sampleRate: 0.1,
/// );
///
/// // Custom filtering (return true to exclude)
/// final filteredLogger = MZLogger(
///   filter: (entry, group) => entry.name == 'ignored',
/// );
/// ```
///
/// See also:
///
/// * [LogLevel], which defines severity levels.
/// * [LogEntry], which represents a single log message.
/// * [LogGroup], which groups related log entries.
/// * [LogOutput], which controls where logs are written.
/// * [MZLoggerX], which provides convenience logging methods.
/// {@endtemplate}
class MZLogger {
  /// Creates an [MZLogger] with the given output, filtering, sampling, and
  /// group buffering configuration.
  ///
  /// The [output] parameter specifies where logs are written and defaults to
  /// [ConsoleOutput] when omitted.
  ///
  /// The [minimumLevel] parameter controls which log levels are output
  /// (defaults to [LogLevel.info]).
  ///
  /// The [sampleRate] parameter controls probabilistic logging (defaults to
  /// `1.0`). Throws [ArgumentError] if not in `(0.0, 1.0]`.
  ///
  /// The [groupTimeout] parameter sets the maximum time a log group can remain
  /// open before auto-completing (defaults to 5 minutes). Throws
  /// [ArgumentError] if negative.
  ///
  /// The [maxActiveGroups], [maxBufferedEntries], and [maxEntriesPerGroup]
  /// parameters bound group buffering when non-null. Throws [ArgumentError]
  /// if any provided limit is less than or equal to zero.
  ///
  /// The [observer] parameter monitors accepted log entries before they are
  /// written to [output].
  ///
  /// The [filter] parameter provides fine-grained control over which entries
  /// are logged; returning `true` excludes an entry.
  ///
  /// The [onError] parameter handles errors that occur during logging
  /// operations; when omitted, errors are printed using [print].
  ///
  /// Creating a logger with custom configuration:
  ///
  /// ```dart
  /// final logger = MZLogger(
  ///   output: ConsoleOutput(
  ///     formatter: LogFormatter(
  ///       enableColors: true,
  ///       frameLength: 80,
  ///     ),
  ///   ),
  ///   minimumLevel: LogLevel.debug,
  ///   sampleRate: 1.0,
  ///   groupTimeout: const Duration(minutes: 5),
  ///   observer: (entry, group) {
  ///     // Monitor all log entries
  ///     analyticsService.trackLog(entry);
  ///   },
  ///   filter: (entry, group) {
  ///     // Filter out entries from ignored sources
  ///     return entry.name == 'ignored-source';
  ///   },
  ///   onError: (error, stackTrace) {
  ///     // Handle logging errors
  ///     errorReporter.report(error, stackTrace);
  ///   },
  /// );
  /// ```
  MZLogger({
    this.debugLabel,
    LogOutput? output,
    this.observer,
    this.filter,
    this.minimumLevel = LogLevel.info,
    this.sampleRate = 1.0,
    this.groupTimeout = const Duration(minutes: 5),
    this.onError,
    this.maxActiveGroups,
    this.maxBufferedEntries,
    this.maxEntriesPerGroup,
  }) : output = output ?? ConsoleOutput() {
    if (!(sampleRate > 0 && sampleRate <= 1.0)) {
      throw ArgumentError.value(sampleRate, 'sampleRate', 'Must be in (0, 1]');
    }
    if (groupTimeout < Duration.zero) {
      throw ArgumentError.value(
        groupTimeout,
        'groupTimeout',
        'Must not be negative.',
      );
    }
    for (final (name, limit) in [
      ('maxActiveGroups', maxActiveGroups),
      ('maxBufferedEntries', maxBufferedEntries),
      ('maxEntriesPerGroup', maxEntriesPerGroup),
    ]) {
      if (limit case final value? when value <= 0) {
        throw ArgumentError.value(value, name);
      }
    }
  }

  /// Where to send log output.
  final LogOutput output;

  /// Observer that receives entries accepted by the filter.
  ///
  /// An entry logged to a group that is not active is rejected before the
  /// filter and observer run, so the observer only sees deliverable entries.
  /// Disposal or replacement of the target group during filtering stops
  /// delivery.
  /// Changes made by this observer cannot redirect the entry to a new group.
  final LogObserver? observer;

  /// Filter function to exclude certain log entries.
  final LogFilter? filter;

  /// Optional debug label for this logger instance.
  final String? debugLabel;

  /// Minimum log level to output.
  final LogLevel minimumLevel;

  /// Sampling rate (0.0-1.0) for probabilistic logging.
  final double sampleRate;

  /// Timeout for auto-flushing log groups.
  final Duration groupTimeout;

  /// Error handler for logging errors.
  final LogErrorHandler? onError;

  /// Optional simultaneous active-group capacity.
  ///
  /// New groups reject overflow. Replacing an existing ID remains allowed and
  /// releases its old records.
  final int? maxActiveGroups;

  /// Optional total grouped-record capacity across all active groups.
  ///
  /// Direct entries and records owned by output destinations are excluded.
  final int? maxBufferedEntries;

  /// Optional grouped-record capacity for each individual active group.
  final int? maxEntriesPerGroup;

  /// Number of registered groups, excluding queued start commands.
  int get activeGroupCount => _activeGroups.length;

  /// Number of records retained by this logger's active group buffers.
  int get bufferedEntryCount => _bufferedEntryCount;
  int _bufferedEntryCount = 0;

  final _activeGroups = <String, LogGroup>{};
  final _groupEntries = <String, List<LogEntry>>{};
  final _expiredGroupIds = <String>{};
  static const int _maxExpiredGroupIds = 512;

  void _markGroupExpired(String id) {
    _expiredGroupIds
      ..remove(id)
      ..add(id);
    if (_expiredGroupIds.length > _maxExpiredGroupIds) {
      _expiredGroupIds.remove(_expiredGroupIds.first);
    }
  }

  final _groupTimers = <String, Timer>{};
  List<LogGroup>? _unarmedGroups;
  Zone? _unarmedZone;
  bool _timerArmScheduled = false;

  /// Whether logging is enabled for this logger instance.
  bool isEnabled = true;

  /// Whether this logger has been disposed.
  bool get isDisposed => _isDisposed;

  bool _isDisposed = false;
  late final _random = math.Random();
  Object? _syncErrorHandlerFailure;

  /// {@template mz_core.MZLogger.guard}
  /// Executes [callback] only if logging is enabled.
  ///
  /// This is useful for expensive logging operations that should only run when
  /// logging is active.
  ///
  /// Returns `true` if the callback was executed, `false` if logging is
  /// disabled.
  ///
  /// Guard expensive logging operations:
  ///
  /// ```dart
  /// if (logger.guard(() {
  ///   final expensiveData = computeExpensiveDebugInfo();
  ///   logger.debug('Debug info: $expensiveData');
  /// })) {
  ///   print('Logging executed');
  /// }
  /// ```
  /// {@endtemplate}
  bool guard(void Function() callback) {
    if (!isEnabled || _isDisposed) return false;
    callback();
    return true;
  }

  /// Starts a log group with automatic timeout cleanup.
  ///
  /// Groups organize related log entries together. Entries logged via
  /// [logEntry] with the group's ID are buffered and written together when
  /// [completeGroup] is called.
  ///
  /// A timeout is automatically set using [groupTimeout]. If the group is not
  /// manually completed before the timeout, it will be auto-completed to
  /// prevent memory leaks.
  ///
  /// Starting a group whose id is already active restarts it: the entries
  /// buffered for that id are dropped without being written, and the
  /// timeout starts again.
  ///
  /// Creating and completing a log group:
  ///
  /// ```dart
  /// logger.startGroup(const LogGroup(
  ///   id: 'task-123',
  ///   title: 'Data Processing',
  ///   description: 'User data ETL pipeline',
  /// ));
  ///
  /// logger.logEntry(
  ///   LogEntry(
  ///     name: 'Step1',
  ///     level: LogLevel.info,
  ///     timestamp: DateTime.now(),
  ///     message: 'Loading data',
  ///   ),
  ///   groupId: 'task-123',
  /// );
  ///
  /// logger.logEntry(
  ///   LogEntry(
  ///     name: 'Step2',
  ///     level: LogLevel.info,
  ///     timestamp: DateTime.now(),
  ///     message: 'Processing data',
  ///   ),
  ///   groupId: 'task-123',
  /// );
  ///
  /// logger.completeGroup('task-123');
  /// ```
  ///
  /// See also:
  ///
  /// * [group], which provides a more convenient API for grouping.
  /// * [completeGroup], which outputs and closes a group.
  /// * [LogGroup], which represents a group of log entries.
  void startGroup(LogGroup group) {
    if (!isEnabled || _isDisposed) return;
    _beginGroup(group);
  }

  void _beginGroup(LogGroup group) {
    if (maxActiveGroups case final limit?
        when !_activeGroups.containsKey(group.id) &&
            _activeGroups.length >= limit) {
      handleLoggingError(
        StateError('MZLogger active group limit reached: $limit'),
        StackTrace.current,
      );
      return;
    }
    _expiredGroupIds.remove(group.id);
    _bufferedEntryCount -= _groupEntries[group.id]?.length ?? 0;
    _groupTimers.remove(group.id)?.cancel();

    _activeGroups[group.id] = group;
    _groupEntries[group.id] = [];

    // Auto-complete after timeout to prevent memory leaks. When groupTimeout
    // is positive, defer OS Timer creation to a microtask so synchronous
    // groups (e.g. sync EventLogger events) that complete in the same turn
    // never allocate or cancel a Timer.
    if (groupTimeout == Duration.zero ||
        (_unarmedZone != null && !identical(_unarmedZone, Zone.current))) {
      _armGroupTimer(group);
    } else {
      final pending = (_unarmedGroups ??= <LogGroup>[])..add(group);
      if (!_timerArmScheduled) {
        _timerArmScheduled = true;
        _unarmedZone = Zone.current;
        try {
          scheduleMicrotask(_armPendingGroupTimers);
        } on Object {
          _timerArmScheduled = false;
          _unarmedZone = null;
          if (pending.isNotEmpty && identical(pending.last, group)) {
            pending.removeLast();
          }
          if (identical(_activeGroups[group.id], group)) {
            _activeGroups.remove(group.id);
            _groupEntries.remove(group.id);
          }
          rethrow;
        }
      }
    }
  }

  void _armPendingGroupTimers() {
    _timerArmScheduled = false;
    _unarmedZone = null;
    final pending = _unarmedGroups;
    if (pending == null || pending.isEmpty) return;
    _unarmedGroups = null;
    if (_isDisposed) return;
    for (var i = 0; i < pending.length; i++) {
      final group = pending[i];
      if (identical(_activeGroups[group.id], group) &&
          !_groupTimers.containsKey(group.id)) {
        _armGroupTimer(group);
      }
    }
  }

  void _armGroupTimer(LogGroup group) {
    _groupTimers[group.id] = Timer(groupTimeout, () {
      if (_activeGroups.containsKey(group.id)) {
        _syncErrorHandlerFailure = null;
        try {
          expireGroup(group);
        } on Object catch (e, st) {
          if (identical(e, _syncErrorHandlerFailure)) {
            Error.throwWithStackTrace(e, st);
          }
          handleLoggingError(e, st);
        } finally {
          _syncErrorHandlerFailure = null;
        }
      }
    });
  }

  /// Completes an expired group through the active logger processing policy.
  @protected
  void expireGroup(LogGroup group) {
    if (!identical(_activeGroups[group.id], group)) return;
    _markGroupExpired(group.id);
    if (isEnabled) {
      completeGroup(group.id);
    } else {
      _finishGroup(group.id);
    }
  }

  /// Runs [fn] within a log group context with automatic completion.
  ///
  /// This is a convenience method that automatically starts a group, executes
  /// [fn], and completes the group when done. The group is completed even if
  /// [fn] throws an exception.
  ///
  /// Only entries logged with `groupId: id` join the group. Calls without a
  /// `groupId` inside [fn] are written immediately, outside the group; there
  /// is no implicit group context.
  ///
  /// Like [startGroup], starting a group whose [id] is already active
  /// restarts it: entries buffered for that id are dropped without being
  /// written.
  ///
  /// Returns the value returned by [fn].
  ///
  /// The [id] parameter uniquely identifies this group. The [title] parameter
  /// provides a human-readable name. The [description] parameter adds optional
  /// context.
  ///
  /// Managing a group lifecycle automatically with [group]:
  ///
  /// ```dart
  /// final user = await logger.group(
  ///   'fetch-user',
  ///   'Fetch User Data',
  ///   () async {
  ///     logger.info('Starting API request', groupId: 'fetch-user');
  ///     final response = await api.getUser('123');
  ///     logger.info('User fetched: ${response.name}', groupId: 'fetch-user');
  ///     return response;
  ///   },
  ///   description: 'User data fetch operation',
  /// );
  /// ```
  ///
  /// See also:
  ///
  /// * [startGroup], which starts a log group manually.
  /// * [completeGroup], which completes a log group manually.
  Future<T> group<T>(
    String id,
    String title,
    Future<T> Function() fn, {
    String description = '',
  }) async {
    final logGroup = LogGroup(id: id, title: title, description: description);
    startGroup(logGroup);
    try {
      return await fn();
    } finally {
      if (!_isDisposed && identical(_activeGroups[id], logGroup)) {
        if (isEnabled) {
          completeGroup(id);
        } else {
          _finishGroup(id);
        }
      }
    }
  }

  /// Logs a single entry with level filtering and sampling.
  ///
  /// The [entry] parameter contains the log data including level, message, and
  /// metadata.
  ///
  /// The optional [groupId] parameter associates this entry with a log group.
  /// If provided, the entry is buffered and output when [completeGroup] is
  /// called. If not provided, the entry is output immediately.
  ///
  /// Returns `false` if the entry was filtered out (by level, sampling, or
  /// custom filter) or [output] failed to write it, `true` if it was written
  /// or added to its group.
  ///
  /// Log entries at different levels:
  ///
  /// ```dart
  /// // Immediate logging
  /// logger.logEntry(LogEntry(
  ///   name: 'AppStart',
  ///   level: LogLevel.info,
  ///   timestamp: DateTime.now(),
  ///   message: 'Application started',
  ///   metadata: {'version': '1.0.0'},
  /// ));
  ///
  /// // Grouped logging
  /// logger.startGroup(const LogGroup(
  ///   id: 'startup',
  ///   title: 'Startup',
  ///   description: 'App initialization',
  /// ));
  ///
  /// logger.logEntry(
  ///   LogEntry(
  ///     name: 'Init',
  ///     level: LogLevel.debug,
  ///     timestamp: DateTime.now(),
  ///   ),
  ///   groupId: 'startup',
  /// );
  ///
  /// logger.completeGroup('startup');
  /// ```
  ///
  /// See also:
  ///
  /// * [LogEntry], which represents a log entry.
  /// * [LogLevel], which defines the available severity levels.
  /// * [MZLoggerX], which provides convenience logging methods.
  bool logEntry(LogEntry entry, {String? groupId}) {
    if (!isEnabled ||
        _isDisposed ||
        entry.level.severity < minimumLevel.severity) {
      return false;
    }
    if (sampleRate != 1.0 && !_shouldSample()) return false;
    if (groupId == null) {
      if (filter == null && observer == null) return _safeWriteEntry(entry);
      if (_safeRunFilter(entry, null)) return false;
      if (_isDisposed) return false;
      if (!_safeRunObserver(entry, null)) return false;
      if (_isDisposed) return false;
      return _safeWriteEntry(entry);
    }
    return _deliverEntry(entry, groupId);
  }

  bool _safeRunFilter(LogEntry entry, LogGroup? group) {
    final f = filter;
    if (f == null) return false;
    try {
      return f(entry, group);
    } on Object catch (e, st) {
      handleLoggingError(e, st);
      return true;
    }
  }

  bool _safeRunObserver(LogEntry entry, LogGroup? group) {
    final obs = observer;
    if (obs == null) return true;
    try {
      obs(entry, group);
      return true;
    } on Object catch (e, st) {
      handleLoggingError(e, st);
      return false;
    }
  }

  bool _accepts(LogEntry entry) =>
      isEnabled &&
      !_isDisposed &&
      entry.level.severity >= minimumLevel.severity &&
      (sampleRate == 1.0 || _shouldSample());

  bool _deliverEntry(LogEntry entry, String? groupId) {
    if (groupId == null) {
      if (_safeRunFilter(entry, null)) return false;
      if (_isDisposed) return false;
      if (!_safeRunObserver(entry, null)) return false;
      if (_isDisposed) return false;
      return _safeWriteEntry(entry);
    }
    final group = _activeGroups[groupId];
    final entries = _groupEntries[groupId];
    if (entries == null) {
      if (!_expiredGroupIds.contains(groupId)) return false;
      // Late entry for a group that already timed out: emit ungrouped so
      // critical logs (e.g. error/fatal) are never silently lost.
      if (_safeRunFilter(entry, null)) return false;
      if (_isDisposed) return false;
      if (!_safeRunObserver(entry, null)) return false;
      if (_isDisposed) return false;
      return _safeWriteEntry(entry);
    }
    if (_safeRunFilter(entry, group)) return false;
    if (!_ownsDelivery(groupId, entries)) return false;
    if (!_safeRunObserver(entry, group)) return false;
    if (!_ownsDelivery(groupId, entries)) return false;
    if (maxBufferedEntries case final limit?
        when _bufferedEntryCount >= limit) {
      handleLoggingError(
        StateError('MZLogger buffered entry limit reached: $limit'),
        StackTrace.current,
      );
      return false;
    }
    if (maxEntriesPerGroup case final limit? when entries.length >= limit) {
      handleLoggingError(
        StateError('MZLogger per-group entry limit reached: $limit'),
        StackTrace.current,
      );
      return false;
    }
    entries.add(entry);
    _bufferedEntryCount++;
    return true;
  }

  bool _ownsDelivery(String? groupId, List<LogEntry>? entries) =>
      !_isDisposed &&
      (groupId == null || identical(_groupEntries[groupId], entries));

  /// Completes a log group and outputs all its entries.
  ///
  /// This method finalizes a log group identified by [groupId], cancels its
  /// timeout timer, and writes all buffered entries to the output.
  ///
  /// Returns `false` if logging is disabled, so the group stays, or if the
  /// group ended but [output] failed to write it. Returns `true` if its entries
  /// were written.
  ///
  /// If the group has no entries, nothing is written to the output.
  ///
  /// Throws an [Exception] if no group with the given [groupId] exists.
  ///
  /// Complete a log group:
  ///
  /// ```dart
  /// logger.startGroup(const LogGroup(
  ///   id: 'batch-123',
  ///   title: 'Batch Processing',
  ///   description: 'Data import',
  /// ));
  ///
  /// logger.logEntry(entry1, groupId: 'batch-123');
  /// logger.logEntry(entry2, groupId: 'batch-123');
  /// logger.logEntry(entry3, groupId: 'batch-123');
  ///
  /// // Output all entries at once
  /// logger.completeGroup('batch-123');
  /// ```
  ///
  /// See also:
  ///
  /// * [startGroup], which creates a new group.
  /// * [group], which automatically completes the group.
  bool completeGroup(String groupId) {
    if (!isEnabled || _isDisposed) return false;
    return _finishGroup(groupId);
  }

  /// Whether an entry that [logEntry] accepted can still be lost, because this
  /// logger or its [output] writes it later. See [LogOutput.isBuffered].
  @protected
  bool get isBuffered => output.isBuffered;

  /// Returns whether a group remains registered with this logger.
  @protected
  bool hasActiveLogGroup(String groupId) => _activeGroups.containsKey(groupId);

  /// Discards a group and its timer without writing caller-owned output.
  @protected
  void discardLogGroup(String groupId) {
    if (_activeGroups.isEmpty && _groupTimers.isEmpty) return;
    _groupTimers.remove(groupId)?.cancel();
    final removed = _activeGroups.remove(groupId);
    if (removed != null) {
      final pending = _unarmedGroups;
      if (pending != null &&
          pending.isNotEmpty &&
          identical(pending.last, removed)) {
        pending.removeLast();
      }
    }
    _bufferedEntryCount -= _groupEntries.remove(groupId)?.length ?? 0;
  }

  bool _finishGroup(String groupId) {
    if (_groupTimers.isNotEmpty) {
      _groupTimers.remove(groupId)?.cancel();
    }
    final group = _activeGroups.remove(groupId);
    final entries = _groupEntries.remove(groupId);
    if (group != null) {
      final pending = _unarmedGroups;
      if (pending != null &&
          pending.isNotEmpty &&
          identical(pending.last, group)) {
        pending.removeLast();
      }
    }
    _bufferedEntryCount -= entries?.length ?? 0;
    if (group == null) throw Exception('Log group not found: $groupId');
    return entries == null ||
        entries.isEmpty ||
        _safeWriteGroup(group, List<LogEntry>.unmodifiable(entries));
  }

  /// Disposes logger resources and cancels all pending group timers.
  ///
  /// Releases internal state when the logger is no longer needed:
  ///
  /// * Cancels all pending group timeout timers.
  /// * Clears all active groups and their buffered entries.
  ///
  /// Caller-owned [output] is neither flushed nor disposed. After calling
  /// [dispose], buffered group entries that were not completed are lost and
  /// subsequent logging calls are ignored. Calling [dispose] more than once is
  /// safe and has no effect.
  ///
  /// Disposing a logger when done:
  ///
  /// ```dart
  /// class MyService {
  ///   final MZLogger _logger;
  ///
  ///   MyService() : _logger = MZLogger();
  ///
  ///   void close() {
  ///     _logger.dispose();
  ///   }
  /// }
  /// ```
  void dispose() => disposeLoggingResources();

  /// Releases base resources when another mixin owns the dispose method.
  @protected
  void disposeLoggingResources() {
    _isDisposed = true;
    for (final timer in _groupTimers.values) {
      timer.cancel();
    }
    _groupTimers.clear();
    _unarmedGroups?.clear();
    _unarmedZone = null;
    _activeGroups.clear();
    _groupEntries.clear();
    _expiredGroupIds.clear();
    _bufferedEntryCount = 0;
  }

  bool _safeWriteEntry(LogEntry entry) {
    try {
      output.writeEntry(entry);
      return true;
    } on Object catch (e, st) {
      handleLoggingError(e, st);
      return false;
    }
  }

  bool _safeWriteGroup(LogGroup group, List<LogEntry> entries) {
    try {
      output.writeGroup(group, entries);
      return true;
    } on Object catch (e, st) {
      handleLoggingError(e, st);
      return false;
    }
  }

  /// Reports a logging failure through the configured handler or console.
  ///
  /// Framework processing mixins use this port across Dart library boundaries.
  @protected
  void handleLoggingError(Object error, StackTrace? stackTrace) {
    if (onError != null) {
      try {
        onError!(error, stackTrace);
      } on Object catch (handlerError) {
        _syncErrorHandlerFailure = handlerError;
        rethrow;
      }
    } else {
      // ignore: avoid_print, an explicit Dart console fallback
      print('[MZLogger] Error: $error');
    }
  }

  bool _shouldSample() {
    return _random.nextDouble() < sampleRate;
  }
}

// +++++++++++++++++++++++++++++++++++++++++++++++++++++
// ==================== LOG OUTPUT =====================
// +++++++++++++++++++++++++++++++++++++++++++++++++++++

/// A [LogOutput] that writes formatted log entries and groups to the console
/// through an overridable [writeMessage] writer.
class ConsoleOutput extends LogOutput {
  /// Creates a console output with optional formatter and sanitizer.
  ConsoleOutput({LogFormatter? formatter, super.sanitizer})
    : formatter = formatter ?? LogFormatter();

  /// Formatter for converting log entries to strings.
  final LogFormatter formatter;

  /// Console port overridden by platform adapters.
  @protected
  void Function(String) get writeMessage => print;

  @override
  void writeEntry(LogEntry entry) {
    final sanitizedEntry = sanitizer?.sanitizeEntry(entry) ?? entry;
    final formatted = formatter.formatEntry(sanitizedEntry);
    writeMessage(formatted);
  }

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    final sanitizedGroup = sanitizer?.sanitizeGroup(group) ?? group;
    final sanitizedEntries = sanitizer != null
        ? entries.map(sanitizer!.sanitizeEntry).toList()
        : entries;
    final formatted = formatter.formatGroup(sanitizedGroup, sanitizedEntries);
    writeMessage(formatted);
  }

  @override
  Future<void> flush() async {}
}

/// An [MZLogger] that processes FIFO commands in bounded event-loop batches.
///
/// Awaiting [close] drains accepted commands and flushes the caller-owned
/// output. Calling [dispose] immediately discards pending commands and
/// buffered group entries.
class AsyncLogger extends MZLogger with AsyncLogProcessing {
  /// Creates an [AsyncLogger].
  ///
  /// Admission is unbounded unless [maxPendingTasks] is supplied. [batchSize]
  /// defaults to `64` and must be positive. Throws [ArgumentError] if
  /// [batchSize] or [maxPendingTasks] (when non-null) is not positive.
  AsyncLogger({
    super.debugLabel,
    super.output,
    super.observer,
    super.filter,
    super.minimumLevel,
    super.sampleRate,
    super.groupTimeout,
    super.onError,
    super.maxActiveGroups,
    super.maxBufferedEntries,
    super.maxEntriesPerGroup,
    this.maxPendingTasks,
    this.turnScheduler,
    this.batchSize = 64,
  }) {
    validateProcessingLimits();
  }

  /// Optional pending command limit.
  ///
  /// Includes group start and completion commands.
  @override
  final int? maxPendingTasks;

  /// Optional cancellable turn scheduler; `null` uses the platform event loop.
  ///
  /// Custom schedulers must defer callbacks and return an idempotent canceler.
  /// A timer scheduler allows deterministic fake-clock tests without replacing
  /// the posted-message scheduler used by browsers in production.
  @override
  final LogTurnScheduler? turnScheduler;

  /// Maximum commands processed before yielding to another event-loop turn.
  ///
  /// Defaults to `64`.
  @override
  final int batchSize;
}

/// Shared FIFO processing for Dart loggers and Flutter compatibility facades.
///
/// Subclasses supply limits and validate them at construction.
mixin AsyncLogProcessing on MZLogger {
  /// Optional pending command capacity, excluding the synchronous active task.
  int? get maxPendingTasks;

  /// Commands processed before yielding to another event-loop turn.
  int get batchSize;

  /// Optional deferred turn scheduler, shared with compatibility facades.
  ///
  /// When `null`, keeps the platform scheduler. The callback must be deferred
  /// and its returned cancellation function must be idempotent.
  LogTurnScheduler? get turnScheduler => null;

  /// Validates configured limits before accepting commands.
  @protected
  void validateProcessingLimits() {
    if (batchSize <= 0) throw ArgumentError.value(batchSize, 'batchSize');
    if (maxPendingTasks case final limit? when limit <= 0) {
      throw ArgumentError.value(limit, 'maxPendingTasks');
    }
  }

  final _queue = ListQueue<_LogTask>();
  final _pendingCompletions = LinkedHashSet<LogGroup>.identity();
  LogTurnCanceler? _cancelProcessing;
  Completer<void>? _drained;
  Future<void>? _closeFuture;
  bool _closing = false;
  bool _processing = false;
  Object? _errorHandlerFailure;

  @override
  void handleLoggingError(Object error, StackTrace? stackTrace) {
    try {
      super.handleLoggingError(error, stackTrace);
    } on Object catch (failure) {
      if (_processing) _errorHandlerFailure = failure;
      rethrow;
    }
  }

  @override
  bool get isBuffered => true;

  /// Number of queued commands, excluding the current synchronous callback.
  ///
  /// Deferred owned cleanup waits separately until a command slot is free.
  int get pendingCount => _queue.length;

  bool get _canSubmit => !_closing && !_isDisposed && isEnabled;

  void _submit(_LogTask task) {
    if (maxPendingTasks case final limit? when _queue.length >= limit) {
      throw StateError('AsyncLogger pending command limit reached: $limit');
    }
    _queue.addLast(task);
    _schedule();
  }

  var _scheduleGeneration = 0;

  void _schedule() {
    if (_cancelProcessing != null || _processing || _isDisposed) return;
    final generation = ++_scheduleGeneration;
    final cancel = (turnScheduler ?? scheduleEventTurn)(_process);
    if (_scheduleGeneration == generation && !_processing && !_isDisposed) {
      _cancelProcessing = cancel;
    }
  }

  @override
  void startGroup(LogGroup group) {
    if (_canSubmit) _submit(_StartGroupTask(group));
  }

  /// Returns whether [entry] was accepted; it is written in a later turn.
  @override
  bool logEntry(LogEntry entry, {String? groupId}) {
    if (!_canSubmit || !_accepts(entry)) return false;
    _submit(_EntryTask(entry, groupId));
    return true;
  }

  /// Returns whether the command was accepted; the group is written in a later
  /// turn.
  @override
  bool completeGroup(String groupId) {
    if (!_canSubmit) return false;
    _submit(_CompleteGroupTask(groupId));
    return true;
  }

  /// Runs an operation with FIFO group ownership.
  ///
  /// Accepted cleanup waits for capacity and runs after logging is disabled.
  /// Close or disposal owns cleanup once shutdown begins.
  @override
  Future<T> group<T>(
    String id,
    String title,
    Future<T> Function() fn, {
    String description = '',
  }) async {
    final group = LogGroup(id: id, title: title, description: description);
    final admitted = _canSubmit;
    if (admitted) _submit(_StartGroupTask(group));
    try {
      return await fn();
    } finally {
      if (admitted) _requestOwnedCompletion(group);
    }
  }

  void _process() {
    _scheduleGeneration++;
    _cancelProcessing = null;
    _processing = true;
    try {
      for (var i = 0; i < batchSize && _queue.isNotEmpty; i++) {
        final task = _queue.removeFirst();
        _admitCompletions();
        _errorHandlerFailure = null;
        try {
          switch (task) {
            case _EntryTask(:final entry, :final groupId):
              _deliverEntry(entry, groupId);
            case _StartGroupTask(:final group):
              _beginGroup(group);
            case _CompleteGroupTask(:final id):
              _completeAcceptedGroup(id);
            case _CompleteOwnedGroupTask(:final group):
              if (identical(_activeGroups[group.id], group)) {
                _completeAcceptedGroup(group.id);
              }
          }
        } on Object catch (error, stack) {
          if (identical(error, _errorHandlerFailure)) {
            Error.throwWithStackTrace(error, stack);
          }
          handleLoggingError(error, stack);
        } finally {
          _errorHandlerFailure = null;
        }
      }
    } finally {
      _processing = false;
      if (_queue.isNotEmpty && !_isDisposed) {
        _schedule();
      } else {
        _drained?.complete();
        _drained = null;
      }
    }
  }

  void _completeAcceptedGroup(String id) => _finishGroup(id);

  void _admitCompletions() {
    while (_pendingCompletions.isNotEmpty &&
        (maxPendingTasks == null || _queue.length < maxPendingTasks!)) {
      final group = _pendingCompletions.first;
      _pendingCompletions.remove(group);
      _queue.addLast(_CompleteOwnedGroupTask(group));
    }
  }

  @override
  void expireGroup(LogGroup group) {
    if (_isDisposed || !identical(_activeGroups[group.id], group)) return;
    _markGroupExpired(group.id);
    _requestOwnedCompletion(group);
  }

  void _requestOwnedCompletion(LogGroup group) {
    if (_isDisposed || _closing) return;
    if (maxPendingTasks case final limit? when _queue.length >= limit) {
      _pendingCompletions.add(group);
      _schedule();
    } else {
      _submit(_CompleteOwnedGroupTask(group));
    }
  }

  /// Drains accepted commands and flushes output.
  ///
  /// Output remains caller-owned. A failed output flush can be retried by
  /// calling [close] again. Output and observer callbacks must not await their
  /// own logger close.
  Future<void> close() {
    if (_closeFuture case final active?) return active;
    _closing = true;
    final completed = Completer<void>();
    _closeFuture = completed.future;
    unawaited(() async {
      try {
        if (_queue.isNotEmpty || _processing) {
          _drained ??= Completer<void>();
          await _drained!.future;
        }
        if (_isDisposed) {
          completed.complete();
          return;
        }
        while (_activeGroups.isNotEmpty && !_isDisposed) {
          _completeAcceptedGroup(_activeGroups.keys.first);
        }
        if (_isDisposed) {
          completed.complete();
          return;
        }
        await output.flush();
        super.dispose();
        completed.complete();
      } on Object catch (error, stack) {
        _closeFuture = null;
        completed.completeError(error, stack);
      }
    }());
    return completed.future;
  }

  /// Stops accepting commands, cancels scheduled processing, clears queued
  /// commands and pending completions, and disposes base logger resources.
  ///
  /// Completes any pending [close] drain waiter when no batch is actively
  /// running. Caller-owned [output] is neither flushed nor disposed. Calling
  /// [dispose] more than once is safe and has no effect.
  @override
  void dispose() {
    _closing = true;
    _cancelProcessing?.call();
    _cancelProcessing = null;
    _queue.clear();
    _pendingCompletions.clear();
    super.dispose();
    if (!_processing) {
      _drained?.complete();
      _drained = null;
    }
  }
}

sealed class _LogTask {}

final class _EntryTask extends _LogTask {
  _EntryTask(this.entry, this.groupId);
  final LogEntry entry;
  final String? groupId;
}

final class _StartGroupTask extends _LogTask {
  _StartGroupTask(this.group);
  final LogGroup group;
}

final class _CompleteGroupTask extends _LogTask {
  _CompleteGroupTask(this.id);
  final String id;
}

final class _CompleteOwnedGroupTask extends _LogTask {
  _CompleteOwnedGroupTask(this.group);
  final LogGroup group;
}

/// JSON output with compact records or colored, width-aware pretty formatting.
class JsonOutput extends LogOutput {
  /// Creates a JSON output with optional formatting.
  const JsonOutput({
    super.sanitizer,
    this.prettyPrint = true,
    this.frameLength = 80,
    this.writer,
    this.colorize = false,
  });

  /// Whether to format JSON with indentation and newlines.
  ///
  /// Defaults to `true`. When `false`, each entry or group is emitted as one
  /// compact JSON string without a trailing line terminator or ANSI coloring.
  /// Newlines inside string values are JSON-escaped. The writer owns any
  /// record separator.
  final bool prettyPrint;

  /// Target line width for pretty-printed JSON, measured in UTF-16 code units.
  ///
  /// Defaults to `80`. Formatting wraps between JSON tokens and excludes ANSI
  /// escape sequences from the width. Indentation is reduced where needed. A
  /// single token longer than this width remains intact and may overflow:
  /// splitting a JSON string or number would change its value or make the
  /// output invalid.
  ///
  /// Must be positive when pretty printing. Ignored for compact output.
  final int frameLength;

  /// Optional custom writer function for output.
  final void Function(String)? writer;

  /// Whether pretty-printed JSON includes ANSI syntax colors.
  ///
  /// Defaults to `false` so default output is always valid JSON parseable by
  /// `jsonDecode` and safe for files, browser consoles, and log collectors.
  /// Set to `true` (or pass `colorize: LogFormatter.detectColorSupport()`) to
  /// enable ANSI syntax highlighting in terminals. Compact output
  /// (`prettyPrint: false`) is never colorized.
  final bool colorize;

  /// Console port overridden by platform adapters.
  @protected
  void Function(String) get writeMessage => print;

  static const _compactEncoder = JsonEncoder(_safeToEncodable);
  static const _prettyEncoder = JsonEncoder.withIndent('  ', _safeToEncodable);

  static Object? _safeToEncodable(Object? object) {
    if (object is DateTime) return object.toIso8601String();
    if (object is Duration) return object.toString();
    if (object is Uri) return object.toString();
    if (object is Enum) return object.name;
    if (object is Iterable) return object.toList(growable: false);
    if (object is Map) {
      return <String, Object?>{
        for (final entry in object.entries) entry.key.toString(): entry.value,
      };
    }
    try {
      return (object as dynamic).toJson();
    } on Object {
      return object.toString();
    }
  }

  static String _encodeSafe(JsonEncoder encoder, Object? value) {
    try {
      return encoder.convert(value);
      // JsonEncoder throws JsonUnsupportedObjectError (an Error) for
      // non-finite doubles and cycles before invoking toEncodable.
      // ignore: avoid_catching_errors
    } on JsonUnsupportedObjectError {
      final normalized = _normalizeForJson(
        value,
        HashSet<Object>.identity(),
      );
      return encoder.convert(normalized);
    }
  }

  static Object? _normalizeForJson(Object? value, HashSet<Object> active) {
    if (value == null || value is String || value is bool) return value;
    if (value is num) {
      return value.isFinite ? value : value.toString();
    }
    if (value is DateTime) return value.toIso8601String();
    if (value is Duration) return value.toString();
    if (value is Uri) return value.toString();
    if (value is Enum) return value.name;
    if (value is Map) {
      if (!active.add(value)) return '[Circular]';
      try {
        return <String, Object?>{
          for (final entry in value.entries)
            entry.key.toString(): _normalizeForJson(entry.value, active),
        };
      } finally {
        active.remove(value);
      }
    }
    if (value is Iterable) {
      if (!active.add(value)) return '[Circular]';
      try {
        return <Object?>[
          for (final item in value) _normalizeForJson(item, active),
        ];
      } finally {
        active.remove(value);
      }
    }
    try {
      final dynamic encoded = (value as dynamic).toJson();
      if (!identical(encoded, value)) {
        return _normalizeForJson(encoded, active);
      }
    } on Object {
      // Fallback to string representation below.
    }
    return value.toString();
  }

  // ANSI color codes for JSON syntax highlighting
  static const _syntaxColors = {
    'bracket': '\x1B[36m', // Cyan for brackets
    'key': '\x1B[34m', // Blue for keys
    'colon': '\x1B[37m', // White for colons
    'comma': '\x1B[37m', // White for commas
    'string': '\x1B[32m', // Green for string values
    'number': '\x1B[33m', // Yellow for numbers
    'boolean': '\x1B[35m', // Magenta for booleans
    'null': '\x1B[90m', // Dim gray for null
    'reset': '\x1B[0m', // Reset color
  };

  String _colorize(String text, String color) =>
      colorize ? '$color$text${_syntaxColors['reset']}' : text;

  static final _asciiScratch = _AsciiJsonWriter();
  static bool _asciiScratchInUse = false;

  @override
  void writeEntry(LogEntry entry) {
    if (!prettyPrint && sanitizer == null) {
      String? fast;
      if (!_asciiScratchInUse) {
        _asciiScratchInUse = true;
        try {
          fast = _asciiScratch.tryWriteEntry(entry);
        } finally {
          _asciiScratchInUse = false;
        }
      }
      if (fast != null) {
        (writer ?? writeMessage)(fast);
        return;
      }
      final buffer = StringBuffer();
      if (_writeCompactEntry(buffer, entry)) {
        (writer ?? writeMessage)(buffer.toString());
        return;
      }
    }
    final json = sanitizer?.sanitizeJson(entry.toJson()) ?? entry.toJson();
    final jsonString = _encodeSafe(
      prettyPrint ? _prettyEncoder : _compactEncoder,
      json,
    );
    if (!prettyPrint) {
      (writer ?? writeMessage)(jsonString);
      return;
    }
    final buffer = StringBuffer();
    _formatPrettyJson(jsonString, buffer);
    (writer ?? writeMessage)(buffer.toString());
  }

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    if (!prettyPrint && sanitizer == null) {
      String? fast;
      if (!_asciiScratchInUse) {
        _asciiScratchInUse = true;
        try {
          fast = _asciiScratch.tryWriteGroup(group, entries);
        } finally {
          _asciiScratchInUse = false;
        }
      }
      if (fast != null) {
        (writer ?? writeMessage)(fast);
        return;
      }
      final buffer = StringBuffer();
      if (_writeCompactGroup(buffer, group, entries)) {
        (writer ?? writeMessage)(buffer.toString());
        return;
      }
    }
    final json = {
      'id': group.id,
      'title': group.title,
      'description': group.description,
      'entries': entries.map((entry) => entry.toJson()).toList(),
    };
    final sanitized = sanitizer?.sanitizeJson(json) ?? json;
    final jsonString = _encodeSafe(
      prettyPrint ? _prettyEncoder : _compactEncoder,
      sanitized,
    );

    if (!prettyPrint) {
      (writer ?? writeMessage)(jsonString);
      return;
    }

    final buffer = StringBuffer();
    _formatPrettyJson(jsonString, buffer);
    (writer ?? writeMessage)(buffer.toString());
  }

  static bool _writeCompactGroup(
    StringBuffer out,
    LogGroup group,
    List<LogEntry> entries,
  ) {
    out.write('{"id":');
    _writeJsonString(out, group.id);
    out.write(',"title":');
    _writeJsonString(out, group.title);
    out.write(',"description":');
    _writeJsonString(out, group.description);
    out.write(',"entries":[');
    for (var i = 0; i < entries.length; i++) {
      if (i > 0) out.write(',');
      if (!_writeCompactEntry(out, entries[i])) return false;
    }
    out.write(']}');
    return true;
  }

  static bool _writeCompactEntry(StringBuffer out, LogEntry entry) {
    out.write('{');
    var needComma = false;
    final metadata = entry.metadata;
    if (metadata != null && metadata.isNotEmpty) {
      final hasMessage = entry.message != null;
      final hasId = entry.id != null;
      final hasDuration = entry.duration != null;
      var collided = false;
      metadata.forEach((key, value) {
        if (collided) return;
        if (_collidesCanonicalKey(
          key,
          hasMessage: hasMessage,
          hasId: hasId,
          hasDuration: hasDuration,
        )) {
          collided = true;
          return;
        }
        if (needComma) out.write(',');
        needComma = true;
        _writeJsonString(out, key);
        out.write(':');
        _writeJsonValue(out, value);
      });
      if (collided) return false;
    }
    if (needComma) out.write(',');
    out.write('"name":');
    _writeJsonString(out, entry.name);
    out
      ..write(',"level":"')
      ..write(entry.level.name)
      ..write('","timestamp":"');
    _writeIsoTimestamp(out, entry.timestamp);
    out.write('"');
    if (entry.message case final message?) {
      out.write(',"message":');
      _writeJsonString(out, message);
    }
    if (entry.id case final id?) {
      out.write(',"eventId":');
      _writeJsonString(out, id);
    }
    if (entry.duration case final duration?) {
      out
        ..write(',"duration":')
        ..write(duration.inMicroseconds / 1000);
    }
    out.write('}');
    return true;
  }

  static const bool _isWeb = identical(0, 0.0);

  static void _writeJsonValue(StringBuffer out, Object? value) {
    if (value == null) {
      out.write('null');
    } else if (value is String) {
      _writeJsonString(out, value);
    } else if (value is int) {
      if (!value.isFinite) {
        _writeJsonString(out, value.toString());
      } else if (_isWeb && value == 0 && value.isNegative) {
        out.write('-0.0');
      } else {
        out.write(value);
      }
    } else if (value is bool) {
      out.write(value ? 'true' : 'false');
    } else if (value is double) {
      if (!value.isFinite) {
        _writeJsonString(out, value.toString());
      } else if (value == 0 && value.isNegative) {
        out.write('-0.0');
      } else {
        out.write(value);
      }
    } else {
      out.write(_encodeSafe(_compactEncoder, value));
    }
  }

  static void _writeJsonString(StringBuffer out, String s) {
    out.write('"');
    final len = s.length;
    var start = 0;
    for (var i = 0; i < len; i++) {
      final c = s.codeUnitAt(i);
      if (c >= 0x20 && c != 0x22 && c != 0x5C) continue;
      if (i > start) out.write(s.substring(start, i));
      switch (c) {
        case 0x22:
          out.write(r'\"');
        case 0x5C:
          out.write(r'\\');
        case 0x08:
          out.write(r'\b');
        case 0x0C:
          out.write(r'\f');
        case 0x0A:
          out.write(r'\n');
        case 0x0D:
          out.write(r'\r');
        case 0x09:
          out.write(r'\t');
        default:
          out
            ..write(r'\u00')
            ..writeCharCode(_hexDigit((c >> 4) & 0xF))
            ..writeCharCode(_hexDigit(c & 0xF));
      }
      start = i + 1;
    }
    if (start == 0) {
      out.write(s);
    } else if (start < len) {
      out.write(s.substring(start));
    }
    out.write('"');
  }

  static void _writeIsoTimestamp(StringBuffer out, DateTime dt) {
    final y = dt.year;
    if (y < 0 || y > 9999) {
      out.write(dt.toIso8601String());
      return;
    }
    final m = dt.month;
    final d = dt.day;
    final h = dt.hour;
    final min = dt.minute;
    final s = dt.second;
    final ms = dt.millisecond;
    final us = dt.microsecond;
    out
      ..writeCharCode(0x30 + (y ~/ 1000))
      ..writeCharCode(0x30 + ((y ~/ 100) % 10))
      ..writeCharCode(0x30 + ((y ~/ 10) % 10))
      ..writeCharCode(0x30 + (y % 10))
      ..writeCharCode(0x2D)
      ..writeCharCode(0x30 + (m ~/ 10))
      ..writeCharCode(0x30 + (m % 10))
      ..writeCharCode(0x2D)
      ..writeCharCode(0x30 + (d ~/ 10))
      ..writeCharCode(0x30 + (d % 10))
      ..writeCharCode(0x54)
      ..writeCharCode(0x30 + (h ~/ 10))
      ..writeCharCode(0x30 + (h % 10))
      ..writeCharCode(0x3A)
      ..writeCharCode(0x30 + (min ~/ 10))
      ..writeCharCode(0x30 + (min % 10))
      ..writeCharCode(0x3A)
      ..writeCharCode(0x30 + (s ~/ 10))
      ..writeCharCode(0x30 + (s % 10))
      ..writeCharCode(0x2E)
      ..writeCharCode(0x30 + (ms ~/ 100))
      ..writeCharCode(0x30 + ((ms ~/ 10) % 10))
      ..writeCharCode(0x30 + (ms % 10));
    if (us != 0) {
      out
        ..writeCharCode(0x30 + (us ~/ 100))
        ..writeCharCode(0x30 + ((us ~/ 10) % 10))
        ..writeCharCode(0x30 + (us % 10));
    }
    if (dt.isUtc) out.writeCharCode(0x5A);
  }

  @pragma('vm:prefer-inline')
  static bool _collidesCanonicalKey(
    String key, {
    required bool hasMessage,
    required bool hasId,
    required bool hasDuration,
  }) {
    final len = key.length;
    if (len < 4 || len > 9) return false;
    return switch (key.codeUnitAt(0)) {
      0x6E => key == 'name',
      0x6C => key == 'level',
      0x74 => key == 'timestamp',
      0x6D => hasMessage && key == 'message',
      0x65 => hasId && key == 'eventId',
      0x64 => hasDuration && key == 'duration',
      _ => false,
    };
  }

  @pragma('vm:prefer-inline')
  static int _hexDigit(int nibble) =>
      nibble < 10 ? 0x30 + nibble : 0x61 + nibble - 10;

  void _formatPrettyJson(String jsonString, StringBuffer buffer) {
    if (frameLength <= 0) {
      throw ArgumentError.value(frameLength, 'frameLength', 'Must be positive');
    }
    var indentLevel = 0;
    for (final rawLine in jsonString.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('}') || line.startsWith(']')) indentLevel--;
      final tokens = _tokenizeJsonLine(line);
      var longestToken = 0;
      for (final (text, _) in tokens) {
        if (text.length > longestToken) longestToken = text.length;
      }
      // Keep atomic JSON tokens intact, reducing indentation before wrapping.
      final availableIndent = frameLength - longestToken;
      final indentWidth = availableIndent <= 0
          ? 0
          : (indentLevel * 2).clamp(0, availableIndent);
      final indent = ' ' * indentWidth;
      buffer.write(indent);
      var width = indentWidth;
      var hasToken = false;
      var previous = '';
      for (final (text, color) in tokens) {
        final separator = previous == ':' ? ' ' : '';
        if (hasToken && width + separator.length + text.length > frameLength) {
          buffer
            ..writeln()
            ..write(indent);
          width = indentWidth;
          hasToken = false;
        }
        if (hasToken) {
          buffer.write(separator);
          width += separator.length;
        }
        buffer.write(_colorize(text, color));
        width += text.length;
        hasToken = true;
        previous = text;
      }
      buffer.writeln();
      if (line.endsWith('{') || line.endsWith('[')) indentLevel++;
    }
  }

  List<(String, String)> _tokenizeJsonLine(String line) {
    final tokens = <(String, String)>[];
    final length = line.length;
    var index = 0;
    while (index < length) {
      final start = index;
      final code = line.codeUnitAt(index);
      if (code == 32) {
        index++;
        continue;
      }
      if (code == 34) {
        index++;
        while (index < length) {
          final next = line.codeUnitAt(index++);
          if (next == 92) {
            index++; // Skip the escaped code unit, including escaped quotes.
          } else if (next == 34) {
            break;
          }
        }
        var lookAhead = index;
        while (lookAhead < length && line.codeUnitAt(lookAhead) == 32) {
          lookAhead++;
        }
        final kind = lookAhead < length && line.codeUnitAt(lookAhead) == 58
            ? 'key'
            : 'string';
        tokens.add((line.substring(start, index), _syntaxColors[kind]!));
      } else if (code == 123 ||
          code == 125 ||
          code == 91 ||
          code == 93 ||
          code == 44 ||
          code == 58) {
        index++;
        final kind = switch (code) {
          58 => 'colon',
          44 => 'comma',
          _ => 'bracket',
        };
        tokens.add((line.substring(start, index), _syntaxColors[kind]!));
      } else {
        while (index < length) {
          final ch = line.codeUnitAt(index);
          if (ch == 32 || ch == 44 || ch == 93 || ch == 125) break;
          index++;
        }
        final kind = switch (code) {
          45 || (>= 48 && <= 57) => 'number',
          110 => 'null',
          _ => 'boolean',
        };
        tokens.add((line.substring(start, index), _syntaxColors[kind]!));
      }
    }
    return tokens;
  }

  @override
  Future<void> flush() async {}
}

final class _AsciiJsonWriter {
  static const bool _isWeb = identical(0, 0.0);

  Uint8List _buf = Uint8List(1024);
  int _pos = 0;

  void _grow(int needed) {
    var nextLen = _buf.length << 1;
    while (nextLen < needed) {
      nextLen <<= 1;
    }
    final next = Uint8List(nextLen)..setRange(0, _pos, _buf);
    _buf = next;
  }

  @pragma('vm:prefer-inline')
  void _ensure(int extra) {
    final needed = _pos + extra;
    if (needed > _buf.length) _grow(needed);
  }

  @pragma('vm:prefer-inline')
  void _writeByte(int b) {
    if (_pos >= _buf.length) _grow(_pos + 1);
    _buf[_pos++] = b;
  }

  void _writeAsciiLiteral(String s) {
    final len = s.length;
    _ensure(len);
    final buf = _buf;
    var p = _pos;
    for (var i = 0; i < len; i++) {
      buf[p++] = s.codeUnitAt(i);
    }
    _pos = p;
  }

  bool _writeJsonString(String s) {
    final len = s.length;
    // Fast-path reserve: worst-case 1 byte per char + 2 quotes; grow on escape.
    _ensure(len + 2);
    var buf = _buf;
    var p = _pos;
    buf[p++] = 0x22;
    for (var i = 0; i < len; i++) {
      final c = s.codeUnitAt(i);
      if (c >= 0x20 && c < 0x80 && c != 0x22 && c != 0x5C) {
        buf[p++] = c;
        continue;
      }
      if (c >= 0x80) return false;
      final remaining = len - i;
      final needed = p + remaining + 7;
      if (needed > buf.length) {
        _pos = p;
        _grow(needed);
        buf = _buf;
      }
      buf[p++] = 0x5C;
      switch (c) {
        case 0x22:
          buf[p++] = 0x22;
        case 0x5C:
          buf[p++] = 0x5C;
        case 0x08:
          buf[p++] = 0x62;
        case 0x0C:
          buf[p++] = 0x66;
        case 0x0A:
          buf[p++] = 0x6E;
        case 0x0D:
          buf[p++] = 0x72;
        case 0x09:
          buf[p++] = 0x74;
        default:
          buf[p++] = 0x75;
          buf[p++] = 0x30;
          buf[p++] = 0x30;
          buf[p++] = JsonOutput._hexDigit((c >> 4) & 0xF);
          buf[p++] = JsonOutput._hexDigit(c & 0xF);
      }
    }
    if (p >= buf.length) {
      _pos = p;
      _grow(p + 1);
      buf = _buf;
    }
    buf[p++] = 0x22;
    _pos = p;
    return true;
  }

  bool _writeInt(int value) {
    if (_isWeb) {
      if (!value.isFinite) return false;
      if (value == 0 && value.isNegative) {
        _writeAsciiLiteral('-0.0');
        return true;
      }
      if (value < -9007199254740991 || value > 9007199254740991) {
        _writeAsciiLiteral(value.toString());
        return true;
      }
    }
    if (value == 0) {
      _writeByte(0x30);
      return true;
    }
    if (value < -9007199254740991) return false;
    _ensure(21);
    final buf = _buf;
    var p = _pos;
    var n = value;
    if (n < 0) {
      buf[p++] = 0x2D;
      n = -n;
    }
    final start = p;
    while (n > 0) {
      final q = n ~/ 10;
      buf[p++] = 0x30 + (n - q * 10);
      n = q;
    }
    // Reverse written digits in-place.
    var lo = start;
    var hi = p - 1;
    while (lo < hi) {
      final tmp = buf[lo];
      buf[lo++] = buf[hi];
      buf[hi--] = tmp;
    }
    _pos = p;
    return true;
  }

  bool _writeDurationMs(int us) {
    if (us < 0 || us >= 1000000000000000) return false;
    final ms = us ~/ 1000;
    final rem = us - ms * 1000;
    if (!_writeInt(ms)) return false;
    if (rem == 0) {
      if (!_isWeb) {
        _ensure(2);
        _buf[_pos++] = 0x2E;
        _buf[_pos++] = 0x30;
      }
      return true;
    }
    _ensure(4);
    final buf = _buf;
    var p = _pos;
    buf[p++] = 0x2E;
    final d1 = rem ~/ 100;
    final r1 = rem - d1 * 100;
    buf[p++] = 0x30 + d1;
    if (r1 != 0) {
      final d2 = r1 ~/ 10;
      final d3 = r1 - d2 * 10;
      buf[p++] = 0x30 + d2;
      if (d3 != 0) buf[p++] = 0x30 + d3;
    }
    _pos = p;
    return true;
  }

  bool _writeIsoTimestamp(DateTime dt) {
    final int y;
    final int m;
    final int d;
    final int h;
    final int min;
    final int s;
    final int ms;
    final int us;
    if (dt.isUtc) {
      final msTotal = dt.millisecondsSinceEpoch;
      if (msTotal < 0 || msTotal >= 253402300800000) return false;
      us = dt.microsecond;
      ms = msTotal % 1000;
      final secTotal = msTotal ~/ 1000;
      s = secTotal % 60;
      final minTotal = secTotal ~/ 60;
      min = minTotal % 60;
      final hrTotal = minTotal ~/ 60;
      h = hrTotal % 24;
      final z = (hrTotal ~/ 24) + 719468;
      final era = z ~/ 146097;
      final doe = z - era * 146097;
      final yoe = (doe - doe ~/ 1460 + doe ~/ 36524 - doe ~/ 146096) ~/ 365;
      final doy = doe - (365 * yoe + yoe ~/ 4 - yoe ~/ 100);
      final mp = (5 * doy + 2) ~/ 153;
      d = doy - (153 * mp + 2) ~/ 5 + 1;
      m = mp < 10 ? mp + 3 : mp - 9;
      y = yoe + era * 400 + (m <= 2 ? 1 : 0);
    } else {
      y = dt.year;
      if (y < 0 || y > 9999) return false;
      m = dt.month;
      d = dt.day;
      h = dt.hour;
      min = dt.minute;
      s = dt.second;
      ms = dt.millisecond;
      us = dt.microsecond;
    }
    _ensure(27);
    final buf = _buf;
    var p = _pos;
    final yHi = y ~/ 100;
    final yLo = y - yHi * 100;
    buf[p++] = 0x30 + (yHi ~/ 10);
    buf[p++] = 0x30 + (yHi % 10);
    buf[p++] = 0x30 + (yLo ~/ 10);
    buf[p++] = 0x30 + (yLo % 10);
    buf[p++] = 0x2D;
    buf[p++] = 0x30 + (m ~/ 10);
    buf[p++] = 0x30 + (m % 10);
    buf[p++] = 0x2D;
    buf[p++] = 0x30 + (d ~/ 10);
    buf[p++] = 0x30 + (d % 10);
    buf[p++] = 0x54;
    buf[p++] = 0x30 + (h ~/ 10);
    buf[p++] = 0x30 + (h % 10);
    buf[p++] = 0x3A;
    buf[p++] = 0x30 + (min ~/ 10);
    buf[p++] = 0x30 + (min % 10);
    buf[p++] = 0x3A;
    buf[p++] = 0x30 + (s ~/ 10);
    buf[p++] = 0x30 + (s % 10);
    buf[p++] = 0x2E;
    buf[p++] = 0x30 + (ms ~/ 100);
    buf[p++] = 0x30 + ((ms ~/ 10) % 10);
    buf[p++] = 0x30 + (ms % 10);
    if (us != 0) {
      buf[p++] = 0x30 + (us ~/ 100);
      buf[p++] = 0x30 + ((us ~/ 10) % 10);
      buf[p++] = 0x30 + (us % 10);
    }
    if (dt.isUtc) buf[p++] = 0x5A;
    _pos = p;
    return true;
  }

  bool _writeEntry(LogEntry entry) {
    _writeByte(0x7B); // '{'
    var needComma = false;
    final metadata = entry.metadata;
    if (metadata != null && metadata.isNotEmpty) {
      final hasMessage = entry.message != null;
      final hasId = entry.id != null;
      final hasDuration = entry.duration != null;
      var ok = true;
      metadata.forEach((key, value) {
        if (!ok) return;
        if (JsonOutput._collidesCanonicalKey(
          key,
          hasMessage: hasMessage,
          hasId: hasId,
          hasDuration: hasDuration,
        )) {
          ok = false;
          return;
        }
        if (needComma) _writeByte(0x2C); // ','
        needComma = true;
        if (!_writeJsonString(key)) {
          ok = false;
          return;
        }
        _writeByte(0x3A); // ':'
        if (value == null) {
          _writeAsciiLiteral('null');
        } else if (value is String) {
          if (!_writeJsonString(value)) ok = false;
        } else if (value is int) {
          if (!value.isFinite) {
            ok = false;
          } else if (_isWeb && value == 0 && value.isNegative) {
            _writeAsciiLiteral('-0.0');
          } else if (!_writeInt(value)) {
            ok = false;
          }
        } else if (value is bool) {
          _writeAsciiLiteral(value ? 'true' : 'false');
        } else if (value is double) {
          if (!value.isFinite) {
            ok = false;
          } else if (value == 0 && value.isNegative) {
            _writeAsciiLiteral('-0.0');
          } else {
            _writeAsciiLiteral(value.toString());
          }
        } else {
          ok = false;
        }
      });
      if (!ok) return false;
    }
    if (needComma) {
      _writeAsciiLiteral(',"name":');
    } else {
      _writeAsciiLiteral('"name":');
    }
    if (!_writeJsonString(entry.name)) return false;
    _writeAsciiLiteral(',"level":"');
    _writeAsciiLiteral(entry.level.name);
    _writeAsciiLiteral('","timestamp":"');
    if (!_writeIsoTimestamp(entry.timestamp)) return false;
    _writeByte(0x22);
    if (entry.message case final message?) {
      _writeAsciiLiteral(',"message":');
      if (!_writeJsonString(message)) return false;
    }
    if (entry.id case final id?) {
      _writeAsciiLiteral(',"eventId":');
      if (!_writeJsonString(id)) return false;
    }
    if (entry.duration case final duration?) {
      _writeAsciiLiteral(',"duration":');
      if (!_writeDurationMs(duration.inMicroseconds)) return false;
    }
    _writeByte(0x7D); // '}'
    return true;
  }

  static const int _maxRetainedBufferBytes = 65536;

  void _trimBuffer() {
    if (_buf.length > _maxRetainedBufferBytes) {
      _buf = Uint8List(1024);
    }
  }

  String? tryWriteEntry(LogEntry entry) {
    _pos = 0;
    try {
      if (!_writeEntry(entry)) return null;
      return String.fromCharCodes(_buf, 0, _pos);
    } finally {
      _trimBuffer();
    }
  }

  String? tryWriteGroup(LogGroup group, List<LogEntry> entries) {
    _pos = 0;
    try {
      _writeAsciiLiteral('{"id":');
      if (!_writeJsonString(group.id)) return null;
      _writeAsciiLiteral(',"title":');
      if (!_writeJsonString(group.title)) return null;
      _writeAsciiLiteral(',"description":');
      if (!_writeJsonString(group.description)) return null;
      _writeAsciiLiteral(',"entries":[');
      for (var i = 0; i < entries.length; i++) {
        if (i > 0) _writeByte(0x2C);
        if (!_writeEntry(entries[i])) return null;
      }
      _writeAsciiLiteral(']}');
      return String.fromCharCodes(_buf, 0, _pos);
    } finally {
      _trimBuffer();
    }
  }
}

/// A failed destination slot, with the original exception and stack trace.
///
/// `index` is the position in the operation's snapshot of outputs.
typedef LogDestinationFailure = ({
  int index,
  Object error,
  StackTrace stackTrace,
});

/// Reports multiple destination failures from one fan-out operation.
final class MultiOutputException implements Exception {
  MultiOutputException._(Iterable<LogDestinationFailure> failures)
    : failures = List.unmodifiable(failures);

  /// Failures ordered by destination index, independent of completion order.
  final List<LogDestinationFailure> failures;

  @override
  String toString() {
    final first = failures.isNotEmpty
        ? ' (first: ${failures.first.error})'
        : '';
    return 'MultiOutputException: ${failures.length} destinations failed$first';
  }
}

/// Delivers each operation to every configured destination.
///
/// Writes attempt destinations in list order even after a failure. Flush starts
/// every destination and waits for all to settle. One failure is rethrown with
/// its original stack; multiple failures produce [MultiOutputException]. There
/// is no automatic retry: successful destinations have already received data.
class MultiOutput extends LogOutput {
  /// Creates a fan-out output without taking ownership of its destinations.
  const MultiOutput(this.outputs);

  /// Destinations, snapshotted at the start of each operation.
  ///
  /// Caller changes apply to subsequent operations. Duplicate slots are called
  /// separately. This output does not dispose or close its destinations.
  final List<LogOutput> outputs;

  /// Whether no destination has written an entry for certain.
  @override
  bool get isBuffered => outputs.every((output) => output.isBuffered);

  @override
  void writeEntry(LogEntry entry) {
    final destinations = outputs.toList(growable: false);
    List<LogDestinationFailure>? failures;
    for (var index = 0; index < destinations.length; index++) {
      try {
        destinations[index].writeEntry(entry);
      } on Object catch (error, stackTrace) {
        (failures ??= <LogDestinationFailure>[]).add((
          index: index,
          error: error,
          stackTrace: stackTrace,
        ));
      }
    }
    if (failures != null) _throwFailures(failures);
  }

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    final destinations = outputs.toList(growable: false);
    final frozenEntries = List<LogEntry>.unmodifiable(entries);
    List<LogDestinationFailure>? failures;
    for (var index = 0; index < destinations.length; index++) {
      try {
        destinations[index].writeGroup(group, frozenEntries);
      } on Object catch (error, stackTrace) {
        (failures ??= <LogDestinationFailure>[]).add((
          index: index,
          error: error,
          stackTrace: stackTrace,
        ));
      }
    }
    if (failures != null) _throwFailures(failures);
  }

  @override
  Future<void> flush() async {
    final destinations = outputs.toList(growable: false);
    final results = await Future.wait([
      for (var index = 0; index < destinations.length; index++)
        _flushDestination(destinations[index], index),
    ]);
    _throwFailures(results.nonNulls.toList(growable: false));
  }

  Future<LogDestinationFailure?> _flushDestination(
    LogOutput output,
    int index,
  ) async {
    try {
      await output.flush();
      return null;
    } on Object catch (error, stackTrace) {
      return (index: index, error: error, stackTrace: stackTrace);
    }
  }

  void _throwFailures(List<LogDestinationFailure> failures) {
    if (failures.isEmpty) return;
    final first = failures.first;
    Error.throwWithStackTrace(
      failures.length == 1 ? first.error : MultiOutputException._(failures),
      first.stackTrace,
    );
  }
}

// +++++++++++++++++++++++++++++++++++++++++++++++++++++++
// ================= LOGGER EXTENSIONS ===================
// +++++++++++++++++++++++++++++++++++++++++++++++++++++++

/// Convenience extension methods for [MZLogger].
extension MZLoggerX on MZLogger {
  bool _log(
    LogLevel level,
    String defaultName,
    String message, {
    String? name,
    String? groupId,
    String? id,
    Duration? duration,
    Map<String, dynamic>? metadata,
  }) {
    if (!isEnabled || isDisposed || level.severity < minimumLevel.severity) {
      return false;
    }
    return logEntry(
      LogEntry(
        name: name ?? defaultName,
        level: level,
        timestamp: DateTime.timestamp(),
        message: message,
        id: id,
        duration: duration,
        metadata: metadata,
      ),
      groupId: groupId,
    );
  }

  /// Logs a trace-level message.
  bool trace(
    String message, {
    String? name,
    String? groupId,
    String? id,
    Duration? duration,
    Map<String, dynamic>? metadata,
  }) => _log(
    LogLevel.trace,
    'Trace',
    message,
    name: name,
    groupId: groupId,
    id: id,
    duration: duration,
    metadata: metadata,
  );

  /// Logs a debug-level message.
  bool debug(
    String message, {
    String? name,
    String? groupId,
    String? id,
    Duration? duration,
    Map<String, dynamic>? metadata,
  }) => _log(
    LogLevel.debug,
    'Debug',
    message,
    name: name,
    groupId: groupId,
    id: id,
    duration: duration,
    metadata: metadata,
  );

  /// Logs an info-level message.
  bool info(
    String message, {
    String? name,
    String? groupId,
    String? id,
    Duration? duration,
    Map<String, dynamic>? metadata,
  }) => _log(
    LogLevel.info,
    'Info',
    message,
    name: name,
    groupId: groupId,
    id: id,
    duration: duration,
    metadata: metadata,
  );

  /// Logs a warning-level message.
  bool warning(
    String message, {
    String? name,
    String? groupId,
    String? id,
    Duration? duration,
    Map<String, dynamic>? metadata,
  }) => _log(
    LogLevel.warning,
    'Warning',
    message,
    name: name,
    groupId: groupId,
    id: id,
    duration: duration,
    metadata: metadata,
  );

  /// Logs an error-level message.
  bool error(
    String message, {
    String? name,
    String? groupId,
    String? id,
    Duration? duration,
    Map<String, dynamic>? metadata,
  }) => _log(
    LogLevel.error,
    'Error',
    message,
    name: name,
    groupId: groupId,
    id: id,
    duration: duration,
    metadata: metadata,
  );

  /// Logs a fatal-level message.
  bool fatal(
    String message, {
    String? name,
    String? groupId,
    String? id,
    Duration? duration,
    Map<String, dynamic>? metadata,
  }) => _log(
    LogLevel.fatal,
    'Fatal',
    message,
    name: name,
    groupId: groupId,
    id: id,
    duration: duration,
    metadata: metadata,
  );
}
