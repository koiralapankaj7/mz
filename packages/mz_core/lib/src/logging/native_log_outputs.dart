import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:mz_core/src/disposal_scope.dart';
import 'package:mz_core/src/logging/log_models.dart';
import 'package:mz_core/src/logging/queued_log_output.dart'
    show LogQueueOverflow;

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
  /// The periodic flush timer starts lazily when the first record is buffered
  /// and stops once the queue drains empty, so an idle instance does not keep
  /// the VM isolate alive.
  ///
  /// [bufferSize] defaults to `100` and [flushInterval] defaults to 5 seconds.
  /// Throws [ArgumentError] if [flushInterval] is not positive, [bufferSize]
  /// is less than `1`, or [maxPendingEntries] is less than `1`.
  ///
  /// [onError] receives background flush failures; explicit [flush] and
  /// [dispose] errors remain on their returned futures. Automatic retries
  /// pause after failure.
  BufferedFileOutput(
    this.file, {
    LogFormatter? formatter,
    super.sanitizer,
    this.bufferSize = 100,
    this.flushInterval = const Duration(seconds: 5),
    this.maxPendingEntries,
    LogErrorHandler? onError,
  }) : formatter = formatter ?? LogFormatter() {
    if (flushInterval <= Duration.zero) {
      throw ArgumentError.value(flushInterval, 'flushInterval');
    }
    _drain = _FileLogDrain(
      bufferSize,
      maxPendingEntries,
      (lines) async {
        for (final line in lines) {
          _writeLine(file, line);
        }
        await file.flush();
      },
      onError: onError,
      onDrainedEmpty: _stopTimer,
      onAutoFlushPaused: _stopTimer,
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

  /// How often to flush the buffer automatically while records are buffered.
  ///
  /// Defaults to 5 seconds.
  final Duration flushInterval;

  /// Optional pending-entry limit.
  ///
  /// When `null`, preserves unbounded admission.
  final int? maxPendingEntries;

  late final _FileLogDrain _drain;
  Timer? _flushTimer;

  /// Queued and in-flight formatted records not yet acknowledged.
  int get pendingCount => _drain.pendingCount;

  void _ensureTimer() {
    if (_flushTimer != null || _drain.isClosing || _drain.isAutoFlushPaused) {
      return;
    }
    _flushTimer = Timer.periodic(flushInterval, (_) => _drain.autoFlush());
  }

  void _stopTimer() {
    _flushTimer?.cancel();
    _flushTimer = null;
  }

  @override
  bool get isBuffered => true;

  @override
  void writeEntry(LogEntry entry) {
    final sanitizedEntry = sanitizer?.sanitizeEntry(entry) ?? entry;
    _drain.add(formatter.formatEntry(sanitizedEntry));
    if (_drain.pendingCount > 0) _ensureTimer();
  }

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    final sanitizedGroup = sanitizer?.sanitizeGroup(group) ?? group;
    final sanitizedEntries = sanitizer != null
        ? entries.map(sanitizer!.sanitizeEntry).toList(growable: false)
        : entries;
    _drain.add(formatter.formatGroup(sanitizedGroup, sanitizedEntries));
    if (_drain.pendingCount > 0) _ensureTimer();
  }

  /// Flushes queued records and arrivals through the same active operation.
  ///
  /// A failed batch remains queued for retry. If a sink partially commits and
  /// fails, retry may duplicate those records; IO cannot provide exactly-once
  /// delivery in that case. The supplied sink remains caller-owned.
  @override
  Future<void> flush() => _drain.flush();

  /// Stops the periodic timer, rejects new records and drains pending writes.
  ///
  /// The caller's sink is not closed. Concurrent and successful calls share
  /// completion; a failed disposal can be retried.
  Future<void> dispose() {
    _stopTimer();
    return _drain.close();
  }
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
  /// `10 * 1024 * 1024` (10 MiB), [maxFiles] defaults to `5`, and [bufferSize]
  /// defaults to `100`. Throws [ArgumentError] if [basePath] is blank or ends
  /// with a path separator, or if [maxSizeBytes], [maxFiles], [bufferSize], or
  /// [maxPendingEntries] (when non-null) is less than `1`.
  ///
  /// Background failures use [onError] or the originating zone; explicit
  /// [flush] and [dispose] errors use their returned futures.
  RotatingFileOutput(
    this.basePath, {
    LogFormatter? formatter,
    super.sanitizer,
    this.maxSizeBytes = 10 * 1024 * 1024, // 10MB default
    this.maxFiles = 5,
    this.bufferSize = 100,
    this.flushInterval = const Duration(seconds: 5),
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
    if (flushInterval != null && flushInterval! <= Duration.zero) {
      throw ArgumentError.value(flushInterval, 'flushInterval');
    }
    _onError = onError;
    _drain = _FileLogDrain(
      bufferSize,
      maxPendingEntries,
      _writeBatch,
      onError: onError,
      onDrainedEmpty: _stopTimer,
      onAutoFlushPaused: _stopTimer,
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

  /// How often to flush buffered records automatically while pending.
  ///
  /// Defaults to 5 seconds. The timer starts lazily when entries are buffered
  /// and stops once the queue drains empty, so an idle instance does not keep
  /// the VM isolate alive. Pass `null` to disable periodic flushing.
  final Duration? flushInterval;

  /// Optional limit including queued and in-flight records.
  final int? maxPendingEntries;

  LogErrorHandler? _onError;
  IOSink? _currentFile;
  File? _currentFileHandle;
  int _currentFileSize = 0;
  int _currentFileIndex = 0;
  bool _discovered = false;
  final _files = Queue<(int index, File file)>();
  late final _FileLogDrain _drain;
  Timer? _flushTimer;

  /// Queued and in-flight records not yet acknowledged.
  int get pendingCount => _drain.pendingCount;

  void _ensureTimer() {
    final interval = flushInterval;
    if (interval == null ||
        _flushTimer != null ||
        _drain.isClosing ||
        _drain.isAutoFlushPaused) {
      return;
    }
    _flushTimer = Timer.periodic(interval, (_) => _drain.autoFlush());
  }

  void _stopTimer() {
    _flushTimer?.cancel();
    _flushTimer = null;
  }

  @override
  bool get isBuffered => true;

  @override
  void writeEntry(LogEntry entry) {
    final sanitizedEntry = sanitizer?.sanitizeEntry(entry) ?? entry;
    _drain.add(formatter.formatEntry(sanitizedEntry));
    if (sanitizedEntry.level == LogLevel.fatal) {
      _drain.autoFlush();
    }
    if (_drain.pendingCount > 0) _ensureTimer();
  }

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    final sanitizedGroup = sanitizer?.sanitizeGroup(group) ?? group;
    final sanitizedEntries = sanitizer != null
        ? entries.map(sanitizer!.sanitizeEntry).toList(growable: false)
        : entries;
    _drain.add(formatter.formatGroup(sanitizedGroup, sanitizedEntries));
    if (sanitizedEntries.any((entry) => entry.level == LogLevel.fatal)) {
      _drain.autoFlush();
    }
    if (_drain.pendingCount > 0) _ensureTimer();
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
  Future<void> dispose() {
    _stopTimer();
    return _drain.close(closeDestination: _closeCurrentFile);
  }
}

final class _FileLogDrain {
  _FileLogDrain(
    this.batchSize,
    this.limit,
    this.writeBatch, {
    this.onError,
    this.onDrainedEmpty,
    this.onAutoFlushPaused,
  }) {
    if (batchSize < 1) throw ArgumentError.value(batchSize, 'bufferSize');
    if (limit != null && limit! < 1) {
      throw ArgumentError.value(limit, 'maxPendingEntries');
    }
  }

  final LogErrorHandler? onError;
  final void Function()? onDrainedEmpty;
  final void Function()? onAutoFlushPaused;
  final int batchSize;
  final int? limit;
  final Future<void> Function(List<String>) writeBatch;
  final _queue = Queue<String>();
  int _activeCount = 0;
  bool _closing = false;
  bool _explicitWaiter = false;
  Future<void>? _flushing;
  Future<void>? _closingFuture;
  bool _automaticFailed = false;

  bool get isClosing => _closing;

  bool get isAutoFlushPaused => _automaticFailed;

  int get pendingCount => _queue.length + _activeCount;

  void add(String line) {
    if (_closing) throw StateError('File output is closing.');
    if (limit case final capacity? when pendingCount >= capacity) {
      throw LogQueueOverflow(capacity);
    }
    _queue.add(line);
    if (_queue.length >= batchSize ||
        (limit != null && pendingCount >= limit!)) {
      autoFlush();
    }
  }

  void autoFlush() {
    if (_automaticFailed || _flushing != null || _queue.isEmpty) return;
    _explicitWaiter = false;
    unawaited(
      _startFlush().then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) {
          if (_explicitWaiter) return;
          if (onError case final handler?) {
            handler(error, stack);
          } else {
            Zone.current.handleUncaughtError(error, stack);
          }
        },
      ),
    );
  }

  Future<void> flush() {
    if (_flushing case final pending?) {
      _explicitWaiter = true;
      return pending;
    }
    if (_queue.isEmpty) return Future<void>.value();
    _explicitWaiter = true;
    return _startFlush();
  }

  Future<void> _startFlush() {
    _automaticFailed = false;
    final completer = Completer<void>();
    _flushing = completer.future;
    unawaited(
      _drain().then<void>(
        (_) {
          completer.complete();
          if (_queue.isEmpty && _activeCount == 0) {
            onDrainedEmpty?.call();
          } else if (_queue.length >= batchSize && !_automaticFailed) {
            autoFlush();
          }
        },
        onError: (Object error, StackTrace stack) {
          _automaticFailed = true;
          onAutoFlushPaused?.call();
          completer.completeError(error, stack);
        },
      ),
    );
    return completer.future;
  }

  Future<void> _drain() async {
    final batchLimit = batchSize < 256 ? 256 : batchSize;
    try {
      while (_queue.isNotEmpty) {
        final batch = <String>[];
        while (batch.length < batchLimit && _queue.isNotEmpty) {
          batch.add(_queue.removeFirst());
        }
        _activeCount = batch.length;
        try {
          await writeBatch(batch);
        } on Object {
          batch.reversed.forEach(_queue.addFirst);
          rethrow;
        } finally {
          _activeCount = 0;
        }
      }
    } finally {
      _flushing = null;
    }
  }

  Future<void> close({Future<void> Function()? closeDestination}) {
    if (_closingFuture case final pending?) return pending;
    _closing = true;
    final completer = Completer<void>();
    _closingFuture = completer.future;
    unawaited(
      _close(closeDestination).then<void>(
        (_) => completer.complete(),
        onError: (Object error, StackTrace stack) {
          _closingFuture = null;
          completer.completeError(error, stack);
        },
      ),
    );
    return completer.future;
  }

  Future<void> _close(Future<void> Function()? closeDestination) async {
    final failures = <DisposalFailure>[];
    try {
      await flush();
    } on Object catch (error, stack) {
      failures.add(DisposalFailure(error, stack));
    }
    try {
      await closeDestination?.call();
    } on Object catch (error, stack) {
      failures.add(DisposalFailure(error, stack));
    }
    if (failures case [final failure]) {
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
    if (failures.isNotEmpty) throw DisposalException(failures);
  }
}
