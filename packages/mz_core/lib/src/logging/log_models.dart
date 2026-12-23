/// Shared Dart-only log models, formatting, and output contracts.
///
/// @docImport 'logger.dart';
library;

import 'dart:collection';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'package:mz_core/src/logging/log_terminal_stub.dart'
    if (dart.library.io) 'log_terminal_io.dart'
    as terminal;

/// Function signature for filtering log entries.
typedef LogFilter = bool Function(LogEntry entry, LogGroup? group);

/// Function signature for observing log entries.
typedef LogObserver = void Function(LogEntry entry, LogGroup? group);

/// Function signature for handling logging errors.
typedef LogErrorHandler = void Function(Object error, StackTrace? stackTrace);

/// {@template mz_core.LogLevel}
/// Log severity levels for filtering and categorizing log messages.
///
/// [LogLevel] defines six severity levels from lowest to highest:
/// [trace], [debug], [info], [warning], [error], and [fatal].
///
/// Each level has an associated severity value and ANSI color code for
/// console output. Levels can be compared using standard comparison operators.
///
/// ## Severity Levels
///
/// * [trace] (0): Fine-grained debug information
/// * [debug] (1): Debug messages for development
/// * [info] (2): Informational messages about normal operation
/// * [warning] (3): Warning messages about potential issues
/// * [error] (4): Error messages about failures
/// * [fatal] (5): Critical errors requiring immediate attention
///
/// ## Usage
///
/// Filtering logs by minimum level:
///
/// ```dart
/// final logger = MZLogger(
///   minimumLevel: LogLevel.warning,
/// );
///
/// logger.debug('Not logged');     // Below minimum
/// logger.info('Not logged');      // Below minimum
/// logger.warning('Logged');       // At or above minimum
/// logger.error('Logged');         // At or above minimum
/// ```
///
/// Compare log levels:
///
/// ```dart
/// if (entry.level >= LogLevel.error) {
///   alertAdmin(entry);
/// }
///
/// if (entry.level < LogLevel.warning) {
///   // Debug or info level
///   logToFile(entry);
/// }
/// ```
///
/// See also:
///
/// * [MZLogger.minimumLevel], which filters entries based on severity.
/// * [LogEntry.level], which specifies an entry's severity.
/// {@endtemplate}
enum LogLevel implements Comparable<LogLevel> {
  /// Trace-level logging (lowest severity).
  ///
  /// Intended for fine-grained diagnostic details such as method entry/exit,
  /// variable values, and detailed control-flow tracing.
  trace(0, color: '\x1B[90m'),

  /// Debug-level logging.
  ///
  /// Intended for diagnostic messages helpful during development and
  /// troubleshooting.
  debug(1, color: '\x1B[36m'),

  /// Info-level logging.
  ///
  /// Intended for informational messages describing normal application
  /// operation.
  info(2, color: '\x1B[34m'),

  /// Warning-level logging.
  ///
  /// Intended for potential issues that do not prevent continued operation.
  warning(3, color: '\x1B[33m'),

  /// Error-level logging.
  ///
  /// Intended for failures that were handled or recovered from.
  error(4, color: '\x1B[31m'),

  /// Fatal-level logging (highest severity).
  ///
  /// Intended for critical errors requiring immediate attention or terminating
  /// execution.
  fatal(5, color: '\x1B[35m');

  const LogLevel(this.severity, {required this.color});

  /// Severity level as an integer (higher = more severe).
  ///
  /// Used for level comparison and filtering. Higher values indicate more
  /// severe log levels.
  final int severity;

  /// ANSI color code for console output.
  ///
  /// Used by `ConsoleOutput` to colorize log messages based on their severity.
  final String color;

  /// Returns whether this level's severity is greater than or equal to
  /// [other].
  bool operator >=(LogLevel other) => severity >= other.severity;

  /// Returns whether this level's severity is strictly greater than [other].
  bool operator >(LogLevel other) => severity > other.severity;

  /// Returns whether this level's severity is less than or equal to [other].
  bool operator <=(LogLevel other) => severity <= other.severity;

  /// Returns whether this level's severity is strictly less than [other].
  bool operator <(LogLevel other) => severity < other.severity;

  @override
  int compareTo(LogLevel other) => severity.compareTo(other.severity);
}

/// {@template mz_core.LogEntry}
/// Represents a single structured log entry with metadata.
///
/// [LogEntry] contains all information about a log event including:
/// * [name]: The category or source of the log
/// * [level]: Severity level ([LogLevel])
/// * [timestamp]: When the event occurred
/// * [message]: Optional human-readable message
/// * [metadata]: Additional structured data
/// * [duration]: Optional timing information
///
/// ## Basic Usage
///
/// Creating log entries with different severity levels:
///
/// ```dart
/// final entry = LogEntry(
///   name: 'UserService',
///   level: LogLevel.info,
///   timestamp: DateTime.now(),
///   message: 'User logged in',
///   metadata: {
///     'userId': '123',
///     'sessionId': 'abc',
///   },
/// );
///
/// logger.logEntry(entry);
/// ```
///
/// ## Timing Logs
///
/// Log operation duration:
///
/// ```dart
/// final stopwatch = Stopwatch()..start();
/// await performOperation();
/// stopwatch.stop();
///
/// logger.logEntry(LogEntry(
///   name: 'Performance',
///   level: LogLevel.debug,
///   timestamp: DateTime.now(),
///   message: 'Operation completed',
///   duration: stopwatch.elapsed,
/// ));
/// ```
///
/// ## Structured Metadata
///
/// Include structured data with logs:
///
/// ```dart
/// logger.logEntry(LogEntry(
///   name: 'API',
///   level: LogLevel.info,
///   timestamp: DateTime.now(),
///   message: 'Request completed',
///   metadata: {
///     'method': 'GET',
///     'path': '/users/123',
///     'statusCode': 200,
///     'responseTime': 145,
///   },
/// ));
/// ```
///
/// See also:
///
/// * [LogLevel], which defines severity levels.
/// * [LogGroup], which organizes related entries.
/// * [MZLogger.logEntry], which outputs log entries.
/// {@endtemplate}
@immutable
class LogEntry {
  /// Creates a [LogEntry] with the given [name], [level], [timestamp], and
  /// optional diagnostic fields.
  ///
  /// The [name] parameter categorizes the log (for example, `'Database'` or
  /// `'Auth'`). [level] specifies the severity, and [timestamp] records when
  /// the event occurred. Optional fields provide [id] correlation, a
  /// human-readable [message], a console [color] override, an elapsed
  /// [duration], and structured [metadata].
  const LogEntry({
    required this.name,
    required this.level,
    required this.timestamp,
    this.id,
    this.message,
    this.color,
    this.duration,
    this.metadata,
  });

  /// Name or category of the log entry.
  ///
  /// Used to categorize logs by their source or purpose. Common examples:
  /// 'Database', 'Auth', 'API', 'UI', 'Performance'.
  final String name;

  /// Severity level of the log entry.
  ///
  /// Determines whether the entry is output based on [MZLogger.minimumLevel].
  final LogLevel level;

  /// When the log entry was created.
  ///
  /// Typically set to `DateTime.now()` when creating the entry.
  final DateTime timestamp;

  /// Optional unique identifier for this log event.
  ///
  /// Useful for correlating logs across systems or tracking specific events.
  final String? id;

  /// Optional human-readable log message.
  ///
  /// Provides context about what happened. Can be `null` if metadata is
  /// sufficient.
  final String? message;

  /// An optional elapsed duration for timing logs, typically measured with a
  /// [Stopwatch].
  final Duration? duration;

  /// Optional custom color override for console output.
  ///
  /// If provided, overrides the default color for this entry's log level.
  final String? color;

  /// Additional metadata as key-value pairs.
  ///
  /// Contains structured data about the log event. Values can be of any JSON-
  /// serializable type (String, num, bool, List, Map).
  final Map<String, dynamic>? metadata;

  /// Converts the log entry to a JSON map.
  ///
  /// Metadata entries are merged first so canonical fields (`name`, `level`,
  /// `timestamp`, `message`, `eventId`, `duration`) cannot be overwritten.
  Map<String, dynamic> toJson() => {
    ...?metadata,
    'name': name,
    'level': level.name,
    'timestamp': timestamp.toIso8601String(),
    if (message != null) 'message': message,
    if (id != null) 'eventId': id,
    if (duration != null) 'duration': duration!.inMicroseconds / 1000,
  };

  @override
  int get hashCode => Object.hash(
    name,
    level,
    timestamp,
    id,
    message,
    color,
    duration,
    metadata == null ? null : Object.hashAllUnordered(metadata!.keys),
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LogEntry &&
        other.name == name &&
        other.level == level &&
        other.timestamp == timestamp &&
        other.id == id &&
        other.message == message &&
        other.color == color &&
        other.duration == duration &&
        _deepEquals(other.metadata, metadata);
  }
}

bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is! Map && a is! List) return a == b;
  final stack = <(Object?, Object?)>[(a, b)];
  Map<Object, List<Object>>? visited;
  while (stack.isNotEmpty) {
    final (left, right) = stack.removeLast();
    if (identical(left, right)) continue;
    if (left is Map && right is Map) {
      if (left.length != right.length) return false;
      if (left.isEmpty) continue;
      if (_markVisitedPair(visited ??= HashMap.identity(), left, right)) {
        continue;
      }
      for (final MapEntry(:key, :value) in left.entries) {
        if (!right.containsKey(key)) return false;
        stack.add((value, right[key]));
      }
    } else if (left is List && right is List) {
      if (left.length != right.length) return false;
      if (left.isEmpty) continue;
      if (_markVisitedPair(visited ??= HashMap.identity(), left, right)) {
        continue;
      }
      for (var i = 0; i < left.length; i++) {
        stack.add((left[i], right[i]));
      }
    } else if (left != right) {
      return false;
    }
  }
  return true;
}

bool _markVisitedPair(
  Map<Object, List<Object>> visited,
  Object left,
  Object right,
) {
  final paired = visited[left];
  if (paired != null) {
    for (var i = 0; i < paired.length; i++) {
      if (identical(paired[i], right)) return true;
    }
    paired.add(right);
    return false;
  }
  visited[left] = <Object>[right];
  return false;
}

/// {@template mz_core.LogGroup}
/// Represents a group of related log entries.
///
/// [LogGroup] organizes related [LogEntry] objects together for batch output.
/// All entries added to a group are buffered and output together when the
/// group is completed via [MZLogger.completeGroup].
///
/// ## When to Use Groups
///
/// Log groups are suited for:
/// * Organizing related operations together.
/// * Batching output for readability.
/// * Tracking multi-step processes as a unit.
/// * Associating metadata with a collection of logs.
///
/// ## Basic Usage
///
/// Creating and completing a log group:
///
/// ```dart
/// logger.startGroup(const LogGroup(
///   id: 'user-signup',
///   title: 'User Registration',
///   description: 'Complete user signup flow',
/// ));
///
/// logger.logEntry(entry1, groupId: 'user-signup');
/// logger.logEntry(entry2, groupId: 'user-signup');
/// logger.logEntry(entry3, groupId: 'user-signup');
///
/// logger.completeGroup('user-signup');
/// // All three entries output together
/// ```
///
/// ## Automatic Completion with group()
///
/// Using [MZLogger.group] for automatic group lifecycle management:
///
/// ```dart
/// final result = await logger.group(
///   'api-request',
///   'API Request',
///   () async {
///     // Entries join the group only through its groupId.
///     logger.info('Starting request', groupId: 'api-request');
///     final data = await api.fetch();
///     logger.info('Request completed', groupId: 'api-request');
///     return data;
///   },
///   description: 'Fetch user data from API',
/// );
/// // Group automatically completed even if exception thrown
/// ```
///
/// See also:
///
/// * [MZLogger.startGroup], which creates a new group.
/// * [MZLogger.completeGroup], which finalizes a group.
/// * [MZLogger.group], which provides automatic lifecycle management.
/// {@endtemplate}
@immutable
class LogGroup {
  /// Creates a [LogGroup] with the given unique [id], [title], and
  /// [description].
  ///
  /// The [id] parameter must be unique within an [MZLogger] instance while the
  /// group is active.
  const LogGroup({
    required this.id,
    required this.title,
    required this.description,
  });

  /// Unique identifier for the log group.
  ///
  /// Used to associate log entries with this group via
  /// [MZLogger.logEntry]'s `groupId` parameter.
  ///
  /// Must be unique within an [MZLogger] instance at any given time.
  final String id;

  /// Human-readable title for the log group.
  ///
  /// Displayed in the log output to identify the group. Should briefly
  /// describe what the group represents (e.g., 'User Login', 'Data Import').
  final String title;

  /// Description of the log group.
  ///
  /// Provides additional context about the group's purpose. Can be an empty
  /// string if the title is sufficient.
  final String description;

  @override
  int get hashCode => id.hashCode;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LogGroup && other.id == id;
  }
}

/// Why a structured payload cannot be safely sanitized.
enum LogSanitizationIssue {
  /// A container references an ancestor on the current traversal path.
  cycle,

  /// A value exceeds the configured distance from the root.
  depthLimit,

  /// The number of visited values exceeds the configured budget.
  nodeLimit,

  /// One input string exceeds its configured code-unit limit.
  stringLimit,

  /// Input strings exceed the total code-unit budget for one call.
  totalStringLimit,

  /// A value is not a supported JSON scalar, map or list.
  unsupportedValue,

  /// A map key is not a string.
  nonStringKey,

  /// A numeric value is `NaN` or infinite.
  nonFiniteNumber,
}

/// Rejects unsafe payloads without retaining or printing their contents.
final class LogSanitizationException implements Exception {
  /// Creates a failure containing only a safe reason code.
  const LogSanitizationException(this.issue);

  /// The reason sanitization could not complete.
  final LogSanitizationIssue issue;

  @override
  String toString() => 'LogSanitizationException: ${issue.name}';
}

final class _SanitizationTextBudget {
  _SanitizationTextBudget(this.maxString, this.maxTotal) {
    if (maxString < 0) {
      throw ArgumentError.value(maxString, 'maxStringCodeUnits');
    }
    if (maxTotal < 0) throw ArgumentError.value(maxTotal, 'maxTotalCodeUnits');
  }
  final int maxString;
  final int maxTotal;
  int used = 0;

  void consume(String text) {
    if (text.length > maxString) {
      throw const LogSanitizationException(LogSanitizationIssue.stringLimit);
    }
    if (text.length > maxTotal - used) {
      throw const LogSanitizationException(
        LogSanitizationIssue.totalStringLimit,
      );
    }
    used += text.length;
  }
}

typedef _SanitizerFrame = ({
  Object source,
  Iterator<Object?> iterator,
  Object target,
  int depth,
});

/// Masks recognizable sensitive fields within bounded JSON-compatible payloads.
class LogSanitizer {
  /// Creates a sanitizer with the given sensitive field names.
  const LogSanitizer({
    this.maxDepth = 64,
    this.maxNodes = 10000,
    this.maxStringCodeUnits = 65536,
    this.maxTotalCodeUnits = 1048576,
    this.sensitiveFields = _defaultSensitiveFields,
  });

  static const _defaultSensitiveFields = {
    'password',
    'passwd',
    'token',
    'apiKey',
    'secret',
    'authorization',
    'cookie',
    'session',
    'credential',
    'private',
  };

  static const _defaultExactOrWordFields = {
    'password',
    'passwd',
    'secret',
    'authorization',
    'cookie',
    'session',
    'credential',
    'private',
    'apikey',
    'privatekey',
    'secretkey',
    'accesskey',
    'authkey',
    'signingkey',
    'encryptionkey',
    'clientkey',
    'masterkey',
    'sessionkey',
  };

  static const _defaultKeyPrefixes = {
    'api',
    'private',
    'secret',
    'access',
    'auth',
    'signing',
    'encryption',
    'client',
    'master',
    'session',
    'ssh',
    'rsa',
    'aes',
    'hmac',
    'jwt',
  };

  static const String _redactedMask = '********';

  static final RegExp _inlineAssignPattern = RegExp(
    r'''([A-Za-z_][A-Za-z0-9_.\-]*)(\s*=\s*)("[^"]*"|'[^']*'|[^\s,&;]+)''',
  );

  /// Maximum value depth; the root map has depth zero.
  ///
  /// Defaults to `64`. Must be nonnegative.
  final int maxDepth;

  /// Maximum visited values, including containers and fully masked values.
  ///
  /// Defaults to `10000`. Must be positive. Fully masked subtrees count as one
  /// value and are not traversed. Shared subtrees are copied and counted for
  /// each occurrence.
  final int maxNodes;

  /// Maximum input string length in UTF-16 code units.
  ///
  /// Defaults to `65536`. Must be nonnegative.
  final int maxStringCodeUnits;

  /// Maximum sum of input string code units per public sanitization call.
  ///
  /// Defaults to `1048576`. Structured calls count map keys and visited string
  /// values, including masked strings and repeated occurrences. Entry and
  /// group helpers count their text fields and entry metadata together. Masked
  /// subtrees are not visited. This bounds input text work, not UTF-8 bytes or
  /// final formatted output.
  final int maxTotalCodeUnits;

  _SanitizationTextBudget _textBudget() =>
      _SanitizationTextBudget(maxStringCodeUnits, maxTotalCodeUnits);

  /// Field names considered sensitive (case-insensitive word/segment match).
  ///
  /// Defaults to common secret keys (`'password'`, `'passwd'`, `'token'`,
  /// `'apiKey'`, `'secret'`, `'authorization'`, `'cookie'`, `'session'`,
  /// `'credential'`, and `'private'`).
  final Set<String> sensitiveFields;

  /// Produces a sanitized log entry without modifying the caller's data.
  ///
  /// Optional `null` fields remain absent. Structured metadata is copied
  /// recursively. Level, timestamp, duration and formatting color remain
  /// unchanged.
  LogEntry sanitizeEntry(LogEntry entry) {
    final budget = _textBudget();
    final customLowerFields = _resolveCustomLowerFields();
    return LogEntry(
      name: _sanitizeField('name', entry.name, budget, customLowerFields)!,
      level: entry.level,
      timestamp: entry.timestamp,
      message: _sanitizeField(
        'message',
        entry.message,
        budget,
        customLowerFields,
      ),
      id: _sanitizeField('eventId', entry.id, budget, customLowerFields),
      duration: entry.duration,
      color: entry.color,
      metadata: switch (entry.metadata) {
        final metadata? => _sanitizeJson(metadata, budget, customLowerFields),
        null => null,
      },
    );
  }

  /// Produces a sanitized display group without changing its caller-owned form.
  LogGroup sanitizeGroup(LogGroup group) {
    final budget = _textBudget();
    final customLowerFields = _resolveCustomLowerFields();
    return LogGroup(
      id: _sanitizeField('id', group.id, budget, customLowerFields)!,
      title: _sanitizeField('title', group.title, budget, customLowerFields)!,
      description: _sanitizeField(
        'description',
        group.description,
        budget,
        customLowerFields,
      )!,
    );
  }

  String? _sanitizeField(
    String key,
    String? value,
    _SanitizationTextBudget budget,
    List<String>? customLowerFields,
  ) {
    if (value == null) return null;
    budget.consume(value);
    return _matchesSensitive(key, customLowerFields)
        ? _maskValue(value)
        : _sanitizeText(value, customLowerFields);
  }

  /// Copies JSON containers, masking sensitive fields and text string values.
  ///
  /// Field matching uses case-insensitive word/segment matching, including
  /// custom fields. String values follow [sanitizeText]. This is heuristic
  /// masking, not a guarantee of removing arbitrary secrets without a
  /// recognizable field.
  Map<String, dynamic> sanitizeJson(Map<String, dynamic> json) =>
      _sanitizeJson(json, _textBudget(), _resolveCustomLowerFields());

  Map<String, dynamic> _sanitizeJson(
    Map<String, dynamic> json,
    _SanitizationTextBudget budget,
    List<String>? lowerFields,
  ) {
    if (maxDepth < 0) throw ArgumentError.value(maxDepth, 'maxDepth');
    if (maxNodes < 1) throw ArgumentError.value(maxNodes, 'maxNodes');
    final active = HashSet<Object>.identity();
    final frames = <_SanitizerFrame>[];
    var visited = 0;

    void consume(int depth) {
      if (++visited > maxNodes) {
        throw const LogSanitizationException(LogSanitizationIssue.nodeLimit);
      }
      if (depth > maxDepth) {
        throw const LogSanitizationException(LogSanitizationIssue.depthLimit);
      }
    }

    Object? copy(Object? value, int depth) {
      consume(depth);
      if (value is Map || value is List) {
        if (!active.add(value!)) {
          throw const LogSanitizationException(LogSanitizationIssue.cycle);
        }
        final Object target;
        final Iterator<Object?> iterator;
        if (value is Map) {
          target = <String, Object?>{};
          iterator = value.entries.iterator;
        } else {
          target = <Object?>[];
          iterator = (value as List).iterator;
        }
        frames.add((
          source: value,
          iterator: iterator,
          target: target,
          depth: depth,
        ));
        return target;
      }
      if (value is String) {
        budget.consume(value);
        return _sanitizeText(value, lowerFields);
      }
      if (value is num) {
        if (!value.isFinite) {
          throw const LogSanitizationException(
            LogSanitizationIssue.nonFiniteNumber,
          );
        }
        return value;
      }
      if (value == null || value is bool) return value;
      throw const LogSanitizationException(
        LogSanitizationIssue.unsupportedValue,
      );
    }

    final result = copy(json, 0)! as Map<String, dynamic>;
    while (frames.isNotEmpty) {
      final frame = frames.last;
      if (!frame.iterator.moveNext()) {
        active.remove(frame.source);
        frames.removeLast();
        continue;
      }
      if (frame.target case final Map<String, Object?> target) {
        final MapEntry(:key, :value) =
            frame.iterator.current! as MapEntry<Object?, Object?>;
        if (key is! String) {
          throw const LogSanitizationException(
            LogSanitizationIssue.nonStringKey,
          );
        }
        budget.consume(key);
        if (_matchesSensitive(key, lowerFields)) {
          consume(frame.depth + 1);
          if (value is String) budget.consume(value);
          target[key] = _maskValue(value);
        } else {
          target[key] = copy(value, frame.depth + 1);
        }
      } else {
        (frame.target as List<Object?>).add(
          copy(frame.iterator.current, frame.depth + 1),
        );
      }
    }
    return result;
  }

  List<String>? _resolveCustomLowerFields() {
    if (identical(sensitiveFields, _defaultSensitiveFields)) {
      return null;
    }
    final result = <String>[];
    for (final field in sensitiveFields) {
      if (field.isEmpty) {
        throw ArgumentError.value(
          sensitiveFields,
          'sensitiveFields',
          'Sensitive field names must not be empty.',
        );
      }
      result.add(field.toLowerCase());
    }
    return result;
  }

  /// Sanitizes sensitive information in text output.
  String sanitizeText(String text) {
    _textBudget().consume(text);
    return _sanitizeText(text, _resolveCustomLowerFields());
  }

  String _sanitizeText(String text, List<String>? customLowerFields) {
    final hasColon = text.contains(':');
    final hasEquals = text.contains('=');
    if (!hasColon && !hasEquals) return text;
    if (customLowerFields != null && customLowerFields.isEmpty) return text;

    final lines = text.split('\n');
    final sanitizedLines = lines.map((line) {
      final colonIndex = line.indexOf(':');
      if (colonIndex != -1) {
        final key = line.substring(0, colonIndex).trim();
        final indent = line.substring(0, line.length - line.trimLeft().length);
        if (_matchesSensitive(key, customLowerFields)) {
          return '$indent$key: $_redactedMask';
        }
      }

      if (line.contains('=')) {
        return line.replaceAllMapped(_inlineAssignPattern, (match) {
          final key = match[1]!;
          final sep = match[2]!;
          if (_matchesSensitive(key, customLowerFields)) {
            return '$key$sep$_redactedMask';
          }
          return match[0]!;
        });
      }

      return line;
    });

    return sanitizedLines.join('\n');
  }

  String _maskValue(Object? value) => _redactedMask;

  static List<String> _splitWords(String input) {
    final words = <String>[];
    final len = input.length;
    var start = -1;
    for (var i = 0; i < len; i++) {
      final c = input.codeUnitAt(i);
      final isUpper = c >= 0x41 && c <= 0x5A;
      final isLower = c >= 0x61 && c <= 0x7A;
      final isDigit = c >= 0x30 && c <= 0x39;
      final isAlphaNum = isUpper || isLower || isDigit;
      if (!isAlphaNum) {
        if (start != -1) {
          words.add(input.substring(start, i).toLowerCase());
          start = -1;
        }
      } else {
        if (start == -1) {
          start = i;
        } else if (isUpper) {
          final prev = input.codeUnitAt(i - 1);
          final prevIsLowerOrDigit =
              (prev >= 0x61 && prev <= 0x7A) || (prev >= 0x30 && prev <= 0x39);
          final nextIsLower =
              i + 1 < len &&
              input.codeUnitAt(i + 1) >= 0x61 &&
              input.codeUnitAt(i + 1) <= 0x7A;
          if (prevIsLowerOrDigit || nextIsLower) {
            words.add(input.substring(start, i).toLowerCase());
            start = i;
          }
        }
      }
    }
    if (start != -1) {
      words.add(input.substring(start).toLowerCase());
    }
    return words;
  }

  static bool _matchesSensitive(String input, List<String>? customLowerFields) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return false;
    final words = _splitWords(trimmed);
    if (words.isEmpty) return false;

    if (customLowerFields == null) {
      final joined = words.join();
      if (_defaultExactOrWordFields.contains(joined)) return true;
      for (var i = 0; i < words.length; i++) {
        final w = words[i];
        if (_defaultExactOrWordFields.contains(w)) return true;
        // Match standalone 'token' or trailing '...Token' (e.g. accessToken,
        // api_token), avoiding non-secret counters/metadata like tokenCount.
        if (w == 'token' && i == words.length - 1) return true;
        // Match secret key combinations like apiKey / X-Api-Key / signing_key,
        // avoiding harmless terms like keyboardHeight, monkey, primaryKey, or
        // "Pressed key".
        if (w == 'key' && i > 0 && _defaultKeyPrefixes.contains(words[i - 1])) {
          return true;
        }
      }
      return false;
    }

    if (customLowerFields.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    final joined = words.join();
    for (final field in customLowerFields) {
      if (lower == field || joined == field) return true;
      for (final w in words) {
        if (w == field) return true;
      }
      final fieldWords = _splitWords(field);
      if (fieldWords.length > 1) {
        if (joined.contains(fieldWords.join())) return true;
      } else if (fieldWords.length == 1 && lower.contains(field)) {
        // For explicit custom fields, honor word-boundary or compound matches
        // (e.g. 'apitoken' matching 'myApiToken').
        if (words.contains(fieldWords[0]) || joined.contains(field)) {
          return true;
        }
      }
    }
    return false;
  }
}

/// Abstract interface for log output destinations.
abstract class LogOutput {
  /// Creates a log output with optional sanitizer.
  const LogOutput({this.sanitizer});

  /// Optional sanitizer for sensitive data.
  final LogSanitizer? sanitizer;

  /// Writes a single log entry.
  void writeEntry(LogEntry entry);

  /// Flushes any buffered output.
  Future<void> flush();

  /// Writes a group of log entries.
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    entries.forEach(writeEntry);
  }
}

/// Symbols used for drawing formatted log frames.
///
/// Produces box-style output using Unicode or ASCII characters, with preset
/// styles ([ascii], [minimal]) and per-symbol customization via [copyWith].
///
/// Example:
/// ```dart
/// // Use ASCII preset for maximum compatibility
/// final formatter = LogFormatter(
///   symbols: LogFormatterSymbols.ascii,
/// );
///
/// // Use minimal style
/// final formatter2 = LogFormatter(
///   symbols: LogFormatterSymbols.minimal,
/// );
///
/// // Customize from preset
/// final custom = LogFormatterSymbols.minimal.copyWith(
///   vertical: '│',
///   horizontal: '═',
/// );
/// ```
@immutable
class LogFormatterSymbols {
  /// Creates custom symbols for log formatting.
  ///
  /// All parameters are optional and default to Unicode box-drawing characters.
  const LogFormatterSymbols({
    this.vertical = '║',
    this.horizontal = '═',
    this.topLeft = '╔',
    this.topRight = '╗',
    this.bottomLeft = '╚',
    this.bottomRight = '╝',
    this.innerVertical = '│',
    this.innerHorizontal = '─',
    this.innerTopLeft = '╭',
    this.innerTopRight = '╮',
    this.innerBottomLeft = '╰',
    this.innerBottomRight = '╯',
    this.stateStart = '━╌╮',
    this.stateNode = '├╾',
    this.stateEnd = '└╾',
  });

  /// ASCII-only symbols for maximum compatibility.
  ///
  /// Suitable when Unicode box-drawing characters are unsupported or when
  /// plain ASCII output is preferred.
  static const ascii = LogFormatterSymbols(
    vertical: '|',
    horizontal: '-',
    topLeft: '+',
    topRight: '+',
    bottomLeft: '+',
    bottomRight: '+',
    innerVertical: '|',
    innerHorizontal: '-',
    innerTopLeft: '+',
    innerTopRight: '+',
    innerBottomLeft: '+',
    innerBottomRight: '+',
    stateStart: '-->',
    stateNode: '|>',
    stateEnd: '`>',
  );

  /// Minimal style with simple box-drawing characters.
  ///
  /// A cleaner look using lighter Unicode characters.
  static const minimal = LogFormatterSymbols(
    vertical: '│',
    horizontal: '─',
    topLeft: '┌',
    topRight: '┐',
    bottomLeft: '└',
    bottomRight: '┘',
    innerTopLeft: '┌',
    innerTopRight: '┐',
    innerBottomLeft: '└',
    innerBottomRight: '┘',
    stateStart: '──>',
    stateNode: '├─',
    stateEnd: '└─',
  );

  /// Vertical border character.
  final String vertical;

  /// Horizontal border character.
  final String horizontal;

  /// Top-left corner character.
  final String topLeft;

  /// Top-right corner character.
  final String topRight;

  /// Bottom-left corner character.
  final String bottomLeft;

  /// Bottom-right corner character.
  final String bottomRight;

  /// Inner vertical border character.
  final String innerVertical;

  /// Inner horizontal border character.
  final String innerHorizontal;

  /// Inner top-left corner character.
  final String innerTopLeft;

  /// Inner top-right corner character.
  final String innerTopRight;

  /// Inner bottom-left corner character.
  final String innerBottomLeft;

  /// Inner bottom-right corner character.
  final String innerBottomRight;

  /// State transition start character.
  final String stateStart;

  /// State transition node character.
  final String stateNode;

  /// State transition end character.
  final String stateEnd;

  /// Returns a copy of this symbol set with the specified symbols replaced.
  ///
  /// Useful for customizing preset styles.
  ///
  /// Example:
  /// ```dart
  /// final custom = LogFormatterSymbols.ascii.copyWith(
  ///   vertical: '║',
  ///   horizontal: '═',
  /// );
  /// ```
  LogFormatterSymbols copyWith({
    String? vertical,
    String? horizontal,
    String? topLeft,
    String? topRight,
    String? bottomLeft,
    String? bottomRight,
    String? innerVertical,
    String? innerHorizontal,
    String? innerTopLeft,
    String? innerTopRight,
    String? innerBottomLeft,
    String? innerBottomRight,
    String? stateStart,
    String? stateNode,
    String? stateEnd,
  }) {
    return LogFormatterSymbols(
      vertical: vertical ?? this.vertical,
      horizontal: horizontal ?? this.horizontal,
      topLeft: topLeft ?? this.topLeft,
      topRight: topRight ?? this.topRight,
      bottomLeft: bottomLeft ?? this.bottomLeft,
      bottomRight: bottomRight ?? this.bottomRight,
      innerVertical: innerVertical ?? this.innerVertical,
      innerHorizontal: innerHorizontal ?? this.innerHorizontal,
      innerTopLeft: innerTopLeft ?? this.innerTopLeft,
      innerTopRight: innerTopRight ?? this.innerTopRight,
      innerBottomLeft: innerBottomLeft ?? this.innerBottomLeft,
      innerBottomRight: innerBottomRight ?? this.innerBottomRight,
      stateStart: stateStart ?? this.stateStart,
      stateNode: stateNode ?? this.stateNode,
      stateEnd: stateEnd ?? this.stateEnd,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LogFormatterSymbols &&
        other.vertical == vertical &&
        other.horizontal == horizontal &&
        other.topLeft == topLeft &&
        other.topRight == topRight &&
        other.bottomLeft == bottomLeft &&
        other.bottomRight == bottomRight &&
        other.innerVertical == innerVertical &&
        other.innerHorizontal == innerHorizontal &&
        other.innerTopLeft == innerTopLeft &&
        other.innerTopRight == innerTopRight &&
        other.innerBottomLeft == innerBottomLeft &&
        other.innerBottomRight == innerBottomRight &&
        other.stateStart == stateStart &&
        other.stateNode == stateNode &&
        other.stateEnd == stateEnd;
  }

  @override
  int get hashCode => Object.hash(
    vertical,
    horizontal,
    topLeft,
    topRight,
    bottomLeft,
    bottomRight,
    innerVertical,
    innerHorizontal,
    innerTopLeft,
    innerTopRight,
    innerBottomLeft,
    innerBottomRight,
    stateStart,
    stateNode,
    stateEnd,
  );
}

/// Formats log entries and groups with visual frames and optional ANSI colors.
///
/// Automatically adapts to the output terminal:
///
/// * Detects terminal width (overridable via `frameLength`).
/// * Detects ANSI color support (respecting the `NO_COLOR` environment
///   variable).
/// * Wraps text at word boundaries for readability.
///
/// Example:
/// ```dart
/// // Auto-detect terminal settings
/// final formatter = LogFormatter();
///
/// // Manual configuration
/// final customFormatter = LogFormatter(
///   frameLength: 120,
///   symbols: LogFormatterSymbols.ascii,
///   enableColors: false,
/// );
///
/// // Disable auto-detection
/// final fixedFormatter = LogFormatter(
///   frameLength: 80,
///   autoDetectWidth: false,
/// );
/// ```
class LogFormatter {
  /// Creates a log formatter with optional customization.
  ///
  /// - [frameLength]: Width of the log frame. If `null`, auto-detects
  ///   terminal width.
  /// - [symbols]: Symbol set to use. Defaults to Unicode box-drawing
  ///   characters.
  /// - [autoDetectWidth]: Whether to auto-detect terminal width.
  ///   Defaults to `true`.
  /// - [enableColors]: Whether to use colors. If `null`, auto-detects
  ///   support.
  LogFormatter({
    int? frameLength,
    LogFormatterSymbols? symbols,
    bool autoDetectWidth = true,
    bool? enableColors,
  }) : frameLength =
           frameLength ?? (autoDetectWidth ? detectTerminalWidth() : 80),
       symbols = symbols ?? const LogFormatterSymbols(),
       _enableColors = enableColors ?? detectColorSupport() {
    if (this.frameLength < 11 ||
        this.frameLength < this.symbols.stateStart.length * 2) {
      throw ArgumentError.value(
        this.frameLength,
        'frameLength',
        'Must leave positive text width and fit the configured frame symbols',
      );
    }
    _verticalPad = this.symbols.vertical.padRight(
      this.symbols.stateStart.length,
    );
    _nodePrefix = '$_verticalPad${this.symbols.stateNode} ';
    _endPrefix = '$_verticalPad${this.symbols.stateEnd} ';
    _topBorder =
        '${this.symbols.topLeft}'
        '${this.symbols.horizontal * this.frameLength}'
        '${this.symbols.topRight}';
    _bottomBorder =
        '${this.symbols.bottomLeft}'
        '${this.symbols.horizontal * this.frameLength}'
        '${this.symbols.bottomRight}';
    final innerWidth = this.frameLength - this.symbols.stateStart.length * 2;
    _innerTopBorder =
        '${this.symbols.innerTopLeft}'
        '${this.symbols.innerHorizontal * innerWidth}'
        '${this.symbols.innerTopRight}';
    _innerBottomBorder =
        '${this.symbols.innerBottomLeft}'
        '${this.symbols.innerHorizontal * innerWidth}'
        '${this.symbols.innerBottomRight}';
    _plainLevelSuffix = const <String>[
      ' : [TRACE] ',
      ' : [DEBUG] ',
      ' : [INFO] ',
      ' : [WARNING] ',
      ' : [ERROR] ',
      ' : [FATAL] ',
    ];
    _coloredLevelSuffix = <String>[
      for (final level in LogLevel.values)
        ' : [${level.color}${_levelUpper[level.index]}\x1B[0m] ',
    ];
  }

  /// Frame width in UTF-16 code units, at least 11.
  ///
  /// Must also fit twice the configured state-start symbol width. This is not
  /// a terminal grapheme/display-width measurement; entry lines remain unwrapped.
  final int frameLength;

  /// Symbols used for drawing borders and decorations.
  final LogFormatterSymbols symbols;
  final bool _enableColors;

  /// Whether ANSI color sequences are emitted in formatted output.
  bool get enableColors => _enableColors;

  late final String _verticalPad;
  late final String _nodePrefix;
  late final String _endPrefix;
  late final String _topBorder;
  late final String _bottomBorder;
  late final String _innerTopBorder;
  late final String _innerBottomBorder;
  late final List<String> _plainLevelSuffix;
  late final List<String> _coloredLevelSuffix;

  static const bool _isWeb = identical(0, 0.0);
  static final _tsScratch = Uint8List(28);
  static final _durScratch = Uint8List(32);

  static const _levelUpper = <String>[
    'TRACE',
    'DEBUG',
    'INFO',
    'WARNING',
    'ERROR',
    'FATAL',
  ];

  /// Detects terminal width from stdout.
  ///
  /// Returns a value clamped between 40 and 200 characters for readability.
  /// Falls back to 80 if detection fails or stdout is not a terminal.
  static int detectTerminalWidth() => detectTerminalWidthFrom(
    hasTerminal: () => terminal.hasTerminal,
    terminalColumns: () => terminal.columns,
  );

  /// Evaluates terminal width using explicit probe callbacks.
  @visibleForTesting
  static int detectTerminalWidthFrom({
    required bool Function() hasTerminal,
    required int Function() terminalColumns,
  }) {
    try {
      if (hasTerminal()) {
        return terminalColumns().clamp(40, 200);
      }
      // coverage:ignore-start
    } on Object catch (_) {
      // Terminal width detection failed (including UnsupportedError on web)
    }
    // coverage:ignore-end
    return 80;
  }

  /// Detects whether the terminal supports ANSI colors.
  ///
  /// Checks the `NO_COLOR` environment variable (non-empty disables color) and
  /// whether stdout is a terminal with ANSI support. Returns `false` by default
  /// for safety.
  static bool detectColorSupport() => detectColorSupportFrom(
    hasNoColor: () => terminal.hasNoColor,
    hasTerminal: () => terminal.hasTerminal,
    supportsAnsiEscapes: () => terminal.supportsAnsi,
  );

  /// Evaluates color support using explicit probe callbacks.
  @visibleForTesting
  static bool detectColorSupportFrom({
    required bool Function() hasNoColor,
    required bool Function() hasTerminal,
    required bool Function() supportsAnsiEscapes,
  }) {
    try {
      if (hasNoColor()) {
        return false;
      }
      if (hasTerminal() && supportsAnsiEscapes()) {
        return true;
      }
      // coverage:ignore-start
    } on Object catch (_) {
      // Color detection failed (including UnsupportedError on web)
    }
    // coverage:ignore-end
    return false;
  }

  /// Formats a single log entry into a string.
  String formatEntry(LogEntry entry) {
    final duration = entry.duration;
    final prefix = duration != null ? _endPrefix : _nodePrefix;
    final ts = _formatTimestamp(entry.timestamp);
    final level = entry.level;
    final name = entry.name;
    final id = entry.id;
    final message = entry.message ?? '';
    final metadata = entry.metadata;

    final body = StringBuffer();
    if (name.isNotEmpty) {
      body
        ..write('[')
        ..write(name);
      if (id != null && id.isNotEmpty) {
        body
          ..write('#')
          ..write(id);
      }
      body.write(']');
      if (message.isNotEmpty) body.write(' ');
    } else if (id != null && id.isNotEmpty) {
      body
        ..write('[#')
        ..write(id)
        ..write(']');
      if (message.isNotEmpty) body.write(' ');
    }
    if (message.isNotEmpty) {
      body.write(message);
    }
    if (duration != null) {
      final dur = _formatDurationMs(duration.inMicroseconds);
      if (body.isNotEmpty) body.write(' ');
      body
        ..write('(')
        ..write(dur)
        ..write(' ms)');
    }
    if (metadata != null && metadata.isNotEmpty) {
      if (body.isNotEmpty) body.write(' ');
      body.write(metadata);
    }

    if (_enableColors) {
      final levelPart = _coloredLevelSuffix[level.index];
      final color = entry.color ?? level.color;
      return '$prefix$ts$levelPart$color$body\x1B[0m\n';
    }
    final levelPart = _plainLevelSuffix[level.index];
    return '$prefix$ts$levelPart$body\n';
  }

  static String _formatDurationMs(int us) {
    if (us < 0 || us >= 1000000000000000) {
      return (us / 1000).toString();
    }
    final buf = _durScratch;
    final ms = us ~/ 1000;
    final rem = us - ms * 1000;
    // Write ms digits right-to-left then copy, or compute length.
    var pos = 0;
    if (ms == 0) {
      buf[pos++] = 0x30;
    } else {
      var n = ms;
      var end = 24;
      while (n > 0) {
        final q = n ~/ 10;
        buf[--end] = 0x30 + (n - q * 10);
        n = q;
      }
      while (end < 24) {
        buf[pos++] = buf[end++];
      }
    }
    if (rem == 0) {
      if (!_isWeb) {
        buf[pos++] = 0x2E;
        buf[pos++] = 0x30;
      }
    } else {
      buf[pos++] = 0x2E;
      final d1 = rem ~/ 100;
      final r1 = rem - d1 * 100;
      buf[pos++] = 0x30 + d1;
      if (r1 != 0) {
        final d2 = r1 ~/ 10;
        final d3 = r1 - d2 * 10;
        buf[pos++] = 0x30 + d2;
        if (d3 != 0) {
          buf[pos++] = 0x30 + d3;
        }
      }
    }
    return String.fromCharCodes(buf, 0, pos);
  }

  static String _formatTimestamp(DateTime dt) {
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
      if (msTotal < 0 || msTotal >= 253402300800000) {
        return dt.toString();
      }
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
      if (y < 0 || y > 9999) return dt.toString();
      m = dt.month;
      d = dt.day;
      h = dt.hour;
      min = dt.minute;
      s = dt.second;
      ms = dt.millisecond;
      us = dt.microsecond;
    }
    final buf = _tsScratch;
    final yHi = y ~/ 100;
    final yLo = y - yHi * 100;
    buf[0] = 0x30 + (yHi ~/ 10);
    buf[1] = 0x30 + (yHi % 10);
    buf[2] = 0x30 + (yLo ~/ 10);
    buf[3] = 0x30 + (yLo % 10);
    buf[4] = 0x2D;
    buf[5] = 0x30 + (m ~/ 10);
    buf[6] = 0x30 + (m % 10);
    buf[7] = 0x2D;
    buf[8] = 0x30 + (d ~/ 10);
    buf[9] = 0x30 + (d % 10);
    buf[10] = 0x20;
    buf[11] = 0x30 + (h ~/ 10);
    buf[12] = 0x30 + (h % 10);
    buf[13] = 0x3A;
    buf[14] = 0x30 + (min ~/ 10);
    buf[15] = 0x30 + (min % 10);
    buf[16] = 0x3A;
    buf[17] = 0x30 + (s ~/ 10);
    buf[18] = 0x30 + (s % 10);
    buf[19] = 0x2E;
    buf[20] = 0x30 + (ms ~/ 100);
    buf[21] = 0x30 + ((ms ~/ 10) % 10);
    buf[22] = 0x30 + (ms % 10);
    var len = 23;
    if (us != 0) {
      buf[len++] = 0x30 + (us ~/ 100);
      buf[len++] = 0x30 + ((us ~/ 10) % 10);
      buf[len++] = 0x30 + (us % 10);
    }
    if (dt.isUtc) buf[len++] = 0x5A;
    return String.fromCharCodes(buf, 0, len);
  }

  /// Formats a log group with its entries into a string.
  String formatGroup(LogGroup group, List<LogEntry> entries) {
    final strBuffer = StringBuffer()..writeln(_topBorder);
    _formatGroupInfo(group: group, strBuffer: strBuffer);
    strBuffer
      ..writeln()
      ..writeAll(entries.map(formatEntry))
      ..writeln(_bottomBorder);
    return strBuffer.toString();
  }

  void _formatGroupInfo({
    required LogGroup group,
    required StringBuffer strBuffer,
  }) {
    final titleChunks = _splitIntoChunks(group.title, frameLength - 10);
    final descriptionChunks = _splitIntoChunks(
      group.description,
      frameLength - 10,
    );

    // Title
    for (final titleStr in titleChunks) {
      strBuffer
        ..write(_verticalPad)
        ..write(_colorize(titleStr, '\x1B[1m'))
        ..writeln();
    }

    if (descriptionChunks.isNotEmpty) {
      // Description frame
      const descColor = '\x1B[2m';
      strBuffer
        ..write(_verticalPad)
        ..write(_colorize(_innerTopBorder, descColor))
        ..writeln();

      // Description content
      for (final descChunk in descriptionChunks) {
        strBuffer
          ..write(_verticalPad)
          ..write(_colorize('${symbols.innerVertical} $descChunk', descColor))
          ..writeln();
      }

      // Description bottom frame
      strBuffer
        ..write(_verticalPad)
        ..write(_colorize(_innerBottomBorder, descColor))
        ..writeln();
    }

    // Progress line
    strBuffer
      ..write(symbols.vertical)
      ..write(symbols.stateStart);
  }

  String _colorize(String text, String? color) {
    if (color == null || !_enableColors) return text;
    const reset = '\x1B[0m';
    return '$color$text$reset';
  }

  Iterable<String> _splitIntoChunks(String string, int chunkSize) {
    final strings = string.split('\n');
    final chunks = <String>[];

    for (final text in strings) {
      var start = 0;
      while (start < text.length) {
        var end = start + chunkSize > text.length
            ? text.length
            : start + chunkSize;
        if (end < text.length) {
          final lastSpace = text.lastIndexOf(' ', end);
          // Only use lastSpace if it's greater than start
          // to avoid infinite loop
          if (lastSpace > start) {
            end = lastSpace;
          }
          // If no space found and word is too long, force split at chunkSize
        }
        // Keep a surrogate pair together at a forced boundary. A one-unit
        // text width may therefore contain a complete two-unit scalar.
        if (end < text.length &&
            text.codeUnitAt(end - 1) >= 0xD800 &&
            text.codeUnitAt(end - 1) <= 0xDBFF &&
            text.codeUnitAt(end) >= 0xDC00 &&
            text.codeUnitAt(end) <= 0xDFFF) {
          end = end - 1 > start ? end - 1 : end + 1;
        }
        final chunk = text.substring(start, end).trim();
        if (chunk.isNotEmpty) chunks.add(chunk);
        start = end;
        if (start < text.length && text.codeUnitAt(start) == 0x20) start++;
      }
    }

    return chunks;
  }
}
