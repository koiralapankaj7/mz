import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mz_core/src/disposal_scope.dart';
import 'package:mz_core/src/logging/log_drain.dart';
import 'package:mz_core/src/logging/log_models.dart';

void _writeLine(IOSink sink, String formatted) {
  sink.writeln(
    formatted.endsWith('\n')
        ? formatted.substring(0, formatted.length - 1)
        : formatted,
  );
}

/// File output implementation with customizable formatting.
class FileOutput extends LogOutput {
  /// Creates a file output with the given file sink.
  FileOutput(this.file, {LogFormatter? formatter, super.sanitizer})
    : formatter = formatter ?? LogFormatter();

  /// The file sink to write to.
  final IOSink file;

  /// Formatter for converting log entries to strings.
  final LogFormatter formatter;

  @override
  bool get isBuffered => true;

  @override
  void writeEntry(LogEntry entry) {
    final sanitizedEntry = sanitizer?.sanitizeEntry(entry) ?? entry;
    _writeLine(file, formatter.formatEntry(sanitizedEntry));
  }

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    final sanitizedGroup = sanitizer?.sanitizeGroup(group) ?? group;
    final sanitizedEntries = sanitizer != null
        ? entries.map(sanitizer!.sanitizeEntry).toList(growable: false)
        : entries;
    _writeLine(file, formatter.formatGroup(sanitizedGroup, sanitizedEntries));
  }

  @override
  Future<void> flush() => file.flush();
}

/// Buffered file output for better I/O performance.
class BufferedFileOutput extends LogOutput {
  /// Creates a buffered file output.
  ///
  /// [bufferSize] defaults to `100`, [flushInterval] to [Duration.zero] and
  /// [retryDelay] to 20 milliseconds. Throws [ArgumentError] if [flushInterval]
  /// is negative, [retryDelay] is not positive, or [bufferSize] or
  /// [maxPendingEntries] is less than `1`.
  ///
  /// [onError] receives background flush failures; explicit [flush] and
  /// [dispose] errors remain on their returned futures. Records that could not
  /// be written stay pending and are tried again, see [retryDelay].
  BufferedFileOutput(
    this.file, {
    LogFormatter? formatter,
    super.sanitizer,
    this.bufferSize = 100,
    this.flushInterval = Duration.zero,
    this.retryDelay = const Duration(milliseconds: 20),
    this.maxPendingEntries,
    LogErrorHandler? onError,
  }) : formatter = formatter ?? LogFormatter() {
    _drain = _fileDrain(
      (lines) async {
        for (final line in lines) {
          _writeLine(file, line);
        }
        await file.flush();
      },
      bufferSize: bufferSize,
      maxPendingEntries: maxPendingEntries,
      flushInterval: flushInterval,
      retryDelay: retryDelay,
      onError: onError,
    );
  }

  /// The file sink to write to.
  final IOSink file;

  /// Formatter for converting log entries to strings.
  final LogFormatter formatter;

  /// Entry threshold for automatic flushing; this is not a capacity limit.
  ///
  /// Defaults to `100`.
  final int bufferSize;

  /// How long records may wait for [bufferSize] of them.
  ///
  /// Defaults to [Duration.zero]: records are written as soon as the sink is
  /// free. A longer time makes fewer and larger writes, and runs a timer while
  /// records wait.
  final Duration flushInterval;

  /// The time until records that could not be written are tried again.
  ///
  /// Defaults to 20 milliseconds, and doubles with each failure in a row up to
  /// 30 seconds. With `null` they wait for the next [flush] or [dispose].
  final Duration? retryDelay;

  /// Optional limit including queued and in-flight records. A record beyond it
  /// is rejected with a [LogQueueOverflow].
  ///
  /// When `null`, every record is accepted. While the sink fails, only the
  /// newest 10,000 are kept then, see [droppedCount].
  final int? maxPendingEntries;

  late final LogDrain<String> _drain;

  /// Queued and in-flight formatted records not yet acknowledged.
  int get pendingCount => _drain.pendingCount;

  /// Records given up while the sink failed, see [maxPendingEntries].
  int get droppedCount => _drain.droppedCount;

  @override
  bool get isBuffered => true;

  @override
  void writeEntry(LogEntry entry) {
    final sanitizedEntry = sanitizer?.sanitizeEntry(entry) ?? entry;
    _drain.add(formatter.formatEntry(sanitizedEntry));
  }

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    final sanitizedGroup = sanitizer?.sanitizeGroup(group) ?? group;
    final sanitizedEntries = sanitizer != null
        ? entries.map(sanitizer!.sanitizeEntry).toList(growable: false)
        : entries;
    _drain.add(formatter.formatGroup(sanitizedGroup, sanitizedEntries));
  }

  /// Flushes queued records and arrivals through the same active operation.
  ///
  /// A failed batch remains queued for retry. If a sink partially commits and
  /// fails, retry may duplicate those records; IO cannot provide exactly-once
  /// delivery in that case. The supplied sink remains caller-owned.
  @override
  Future<void> flush() => _drain.flush();

  /// Rejects new records and drains pending writes.
  ///
  /// The caller's sink is not closed. Concurrent and successful calls share
  /// completion; a failed disposal can be retried.
  Future<void> dispose() => _drain.close();
}

/// Rotating file output with size and file count limits.
///
/// Individual oversized records remain whole in their own file rather than
/// being split across rotated files. The [maxFiles] count includes the
/// unsuffixed base file.
class RotatingFileOutput extends LogOutput {
  /// Creates a rotating file output.
  ///
  /// One owner must control each file prefix. [maxSizeBytes] defaults to
  /// `10 * 1024 * 1024` (10 MiB), [maxFiles] defaults to `5`, [bufferSize]
  /// defaults to `100`, and [retryDelay] defaults to 20 milliseconds. Throws
  /// [ArgumentError] if [basePath] is blank or ends with a path separator, if
  /// [maxSizeBytes], [maxFiles], [bufferSize], or [maxPendingEntries] (when
  /// non-null) is less than `1`, if [flushInterval] is negative, or if
  /// [retryDelay] is not positive.
  ///
  /// Background failures use [onError] or the originating zone; explicit
  /// [flush] and [dispose] errors use their returned futures. Records that
  /// could not be written stay pending and are tried again, see [retryDelay].
  RotatingFileOutput(
    this.basePath, {
    LogFormatter? formatter,
    super.sanitizer,
    this.maxSizeBytes = 10 * 1024 * 1024, // 10MB default
    this.maxFiles = 5,
    this.bufferSize = 100,
    this.flushInterval = Duration.zero,
    this.retryDelay = const Duration(milliseconds: 20),
    this.maxPendingEntries,
    LogErrorHandler? onError,
  }) : formatter = formatter ?? LogFormatter() {
    final lastSlash = basePath.lastIndexOf('/');
    final lastBackslash = basePath.lastIndexOf(r'\');
    final sep = lastSlash > lastBackslash ? lastSlash : lastBackslash;
    final fileName = sep >= 0 ? basePath.substring(sep + 1) : basePath;
    if (basePath.trim().isEmpty ||
        fileName.isEmpty ||
        fileName == '.' ||
        fileName == '..') {
      throw ArgumentError.value(
        basePath,
        'basePath',
        'Must be a non-empty file path.',
      );
    }
    if (maxSizeBytes < 1) {
      throw ArgumentError.value(maxSizeBytes, 'maxSizeBytes');
    }
    if (maxFiles < 1) throw ArgumentError.value(maxFiles, 'maxFiles');
    _onError = onError;
    _drain = _fileDrain(
      _writeBatch,
      bufferSize: bufferSize,
      maxPendingEntries: maxPendingEntries,
      flushInterval: flushInterval,
      retryDelay: retryDelay,
      onError: onError,
    );
  }

  /// Base path for log files.
  final String basePath;

  /// Formatter for converting log entries to strings.
  final LogFormatter formatter;

  /// Maximum size in bytes before rotating.
  ///
  /// Defaults to `10 * 1024 * 1024` (10 MiB).
  final int maxSizeBytes;

  /// Maximum retained files, including the unsuffixed base file.
  ///
  /// Defaults to `5`.
  final int maxFiles;

  /// Entry threshold for automatic flushing; arrivals are coalesced.
  ///
  /// Defaults to `100`.
  final int bufferSize;

  /// How long records may wait for [bufferSize] of them.
  ///
  /// Defaults to [Duration.zero]: records are written as soon as the file is
  /// free. A longer time makes fewer and larger writes, and runs a timer while
  /// records wait. With `null` they wait until there are [bufferSize] of them,
  /// a [LogLevel.fatal] entry arrives or [flush] or [dispose] is called.
  final Duration? flushInterval;

  /// The time until records that could not be written are tried again.
  ///
  /// Defaults to 20 milliseconds, and doubles with each failure in a row up to
  /// 30 seconds. With `null` they wait for the next [flush] or [dispose].
  final Duration? retryDelay;

  /// Optional limit including queued and in-flight records. A record beyond it
  /// is rejected with a [LogQueueOverflow].
  ///
  /// When `null`, every record is accepted. While the file cannot be written,
  /// only the newest 10,000 are kept then, see [droppedCount].
  final int? maxPendingEntries;

  LogErrorHandler? _onError;
  IOSink? _currentFile;
  File? _currentFileHandle;
  int _currentFileSize = 0;
  int _currentFileIndex = 0;
  bool _discovered = false;
  final _files = Queue<(int index, File file)>();
  late final LogDrain<String> _drain;

  /// Queued and in-flight records not yet acknowledged.
  int get pendingCount => _drain.pendingCount;

  /// Records given up while the file could not be written, see
  /// [maxPendingEntries].
  int get droppedCount => _drain.droppedCount;

  @override
  bool get isBuffered => true;

  @override
  void writeEntry(LogEntry entry) {
    final sanitizedEntry = sanitizer?.sanitizeEntry(entry) ?? entry;
    _drain.add(
      formatter.formatEntry(sanitizedEntry),
      isUrgent: sanitizedEntry.level == LogLevel.fatal,
    );
  }

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    final sanitizedGroup = sanitizer?.sanitizeGroup(group) ?? group;
    final sanitizedEntries = sanitizer != null
        ? entries.map(sanitizer!.sanitizeEntry).toList(growable: false)
        : entries;
    _drain.add(
      formatter.formatGroup(sanitizedGroup, sanitizedEntries),
      isUrgent: sanitizedEntries.any((entry) => entry.level == LogLevel.fatal),
    );
  }

  /// Drains records, including arrivals, through one shared operation.
  ///
  /// A failed owned sink is released so explicit retry can reopen after path
  /// repair. Uncertain writes remain queued; retry may duplicate partial
  /// commits.
  @override
  Future<void> flush() => _drain.flush();

  Future<void> _writeBatch(List<String> lines) async {
    try {
      if (_currentFile == null) await _openCurrentFile();
      for (final line in lines) {
        final terminated = line.endsWith('\n') ? line : '$line\n';
        final bytes = utf8.encode(terminated);
        if (_currentFileSize > 0 &&
            _currentFileSize + bytes.length > maxSizeBytes) {
          await _closeCurrentFile();
          _recordCurrentFile();
          await _pruneFiles();
          _currentFileIndex++;
          await _openCurrentFile();
        }
        _currentFile!.add(bytes);
        _currentFileSize += bytes.length;
      }
      await _currentFile!.flush();
      _recordCurrentFile();
    } on Object catch (error, stack) {
      try {
        await _closeCurrentFile();
      } on Object catch (closeError, closeStack) {
        if (!identical(error, closeError)) {
          throw DisposalException([
            DisposalFailure(error, stack),
            DisposalFailure(closeError, closeStack),
          ]);
        }
      }
      Error.throwWithStackTrace(error, stack);
    }
    // Data is flushed to disk; prune failures must not re-enqueue the flushed
    // batch for duplicate writes.
    try {
      await _pruneFiles();
    } on Object catch (error, stack) {
      if (_onError case final handler?) {
        handler(error, stack);
      } else {
        Zone.current.handleUncaughtError(error, stack);
      }
    }
  }

  Future<void> _pruneFiles() async {
    while (_files.length > maxFiles) {
      final (index, oldest) = _files.first;
      // Never delete the actively open rotation index.
      if (index == _currentFileIndex) break;
      // Await metadata so slow filesystems do not block the isolate.
      // ignore: avoid_slow_async_io
      if (await oldest.exists()) await oldest.delete();
      _files.removeFirst();
    }
  }

  Future<void> _openCurrentFile() async {
    if (!_discovered) {
      final base = File(basePath).absolute;
      final name = base.uri.pathSegments.last;
      final suffix = RegExp('^${RegExp.escape(name)}\\.([1-9]\\d*)\$');
      final existing = <(int, File)>[];
      // Discovery must not synchronously block the caller's isolate.
      // ignore: avoid_slow_async_io
      if (await base.parent.exists()) {
        await for (final entry in base.parent.list(followLinks: false)) {
          if (entry is! File) continue;
          final fileName = entry.uri.pathSegments.last;
          if (fileName == name) {
            existing.add((0, entry));
          } else if (suffix.firstMatch(fileName) case final match?) {
            if (int.tryParse(match[1]!) case final index?) {
              existing.add((index, entry));
            }
          }
        }
      }
      existing.sort((first, second) => first.$1.compareTo(second.$1));
      _files.addAll(existing);
      if (existing.isNotEmpty) _currentFileIndex = existing.last.$1;
      _discovered = true;
    }
    final path = _currentFileIndex == 0
        ? basePath
        : '$basePath.$_currentFileIndex';
    final file = File(path);
    final parent = file.parent;
    // Probe asynchronously; a remote filesystem may have slow metadata.
    // ignore: avoid_slow_async_io
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    // Probe asynchronously; a remote filesystem may have slow metadata.
    // ignore: avoid_slow_async_io
    _currentFileSize = await file.exists() ? await file.length() : 0;
    _currentFileHandle = file;
    _currentFile = file.openWrite(mode: FileMode.append);
    // Observe asynchronous open/write errors; flush and close still propagate.
    unawaited(
      _currentFile!.done.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {},
      ),
    );
  }

  void _recordCurrentFile() {
    final file = _currentFileHandle;
    if (file == null) return;
    if (!_files.any((known) => known.$1 == _currentFileIndex)) {
      _files.add((_currentFileIndex, file));
    }
  }

  Future<void> _closeCurrentFile() async {
    final sink = _currentFile;
    _currentFile = null;
    if (sink != null) await sink.close();
  }

  /// Drains pending records, rejects new writes, and closes the owned sink.
  ///
  /// Concurrent and successful calls share completion. Failures propagate;
  /// a later disposal call can retry.
  Future<void> dispose() => _drain.close(_closeCurrentFile);
}

LogDrain<String> _fileDrain(
  Future<void> Function(List<String> lines) write, {
  required int bufferSize,
  required int? maxPendingEntries,
  required Duration? flushInterval,
  required Duration? retryDelay,
  required LogErrorHandler? onError,
}) {
  if (bufferSize < 1) throw ArgumentError.value(bufferSize, 'bufferSize');
  if (maxPendingEntries != null && maxPendingEntries < 1) {
    throw ArgumentError.value(maxPendingEntries, 'maxPendingEntries');
  }
  return LogDrain(
    write,
    batchSize: bufferSize,
    maxBatchSize: max(bufferSize, 256),
    capacity: maxPendingEntries,
    overflowPolicy: maxPendingEntries == null
        ? LogOverflowPolicy.dropOldest
        : LogOverflowPolicy.reject,
    flushInterval: flushInterval,
    retryDelay: retryDelay,
    onError: onError,
    startsAtOnce: true,
  );
}
