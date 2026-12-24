# Structured Logging & Platform I/O Boundary

Import `package:mz_core/mz_core.dart` for all cross-platform (VM + Web/WASM) logging primitives. Import `package:mz_core/logging_io.dart` ONLY on Dart VM when writing to files.

## Core Models

- **`LogLevel`** (`enum`, `implements Comparable<LogLevel>`): `trace`, `debug`, `info`, `warning`, `error`, `fatal`. Supports `<`, `<=`, `>`, `>=`, `compareTo`, `severity`, `label`, `color`.
- **`LogEntry`** (`@immutable`): `name`, `level`, `timestamp`, optional `id`, `message`, `color`, `duration`, `metadata`. Implements deep structural `==`/`hashCode` and canonical `toJson()` (metadata keys can never spoof canonical fields `name`, `level`, `timestamp`, `id`, `message`, `duration`).
- **`LogGroup`** (`@immutable`): `id`, `title`, `description` (optional `metadata`). Equality compares by `id`.
- **`LogSanitizer`** (`@immutable`): masks sensitive field keys (case-insensitive substring match against defaults `password`, `token`, `apiKey`, `secret`, `authorization`, `cookie`, `session`, `credential`, `key`, `private` or custom `sensitiveFields`) and masks `key: value` substrings in text. Enforces `maxDepth`, `maxNodes`, `maxStringCodeUnits`, and `maxTotalCodeUnits` before serializing. Rejects cycles and oversized payloads with `LogSanitizationException` (`LogSanitizationIssue`).

## Loggers & Convenience Extensions

- **`MZLogger`**: synchronous structured & grouped logging with `debugLabel`, `output`, `observer`, `filter`, `minimumLevel`, `sampleRate` (in `(0, 1]`), `groupTimeout` (non-negative), `onError`, `maxActiveGroups`, `maxBufferedEntries`, `maxEntriesPerGroup`, `isEnabled`, `isDisposed`, `logEntry(...)`, `startGroup(...)`, `completeGroup(...)`, `group(...)`, `flush()`, `dispose()`.
- **`MZLoggerX`** (extension on `MZLogger`): `trace`, `debug`, `info`, `warning`, `error`, `fatal` accepting `(String message, {String? name, String? groupId, String? id, Duration? duration, Map<String, dynamic>? metadata})` with zero-allocation early exit when disabled, disposed, or below `minimumLevel`.
- **`AsyncLogger`**: extends `MZLogger` with bounded asynchronous command queue (`maxPendingTasks`, `batchSize`, `turnScheduler`), `close()` (drains accepted work and stops accepting new writes), `flush()`, and `dispose()` (discards pending work immediately).

## Cross-Platform Outputs (`mz_core.dart`)

- **`ConsoleOutput`**: formats entries/groups via `LogFormatter` (Unicode, ASCII, or minimal `LogFormatterSymbols`, auto terminal width & `NO_COLOR`-compliant ANSI color detection via `LogFormatter.detectColorSupport()`).
- **`JsonOutput`**: emits compact (`prettyPrint: false`) or pretty-wrapped (`prettyPrint: true`, `frameLength:`, `colorize:`) JSON strings via an optional `writer` callback; pass `sanitizer: const LogSanitizer()` to mask sensitive metadata.
- **`MultiOutput`**: fans out `writeEntry`, `writeGroup`, and `flush` to multiple `LogOutput` destinations; single failures retain original stack trace, multiple failures aggregate into `MultiOutputException` in destination slot order.
- **`QueuedLogOutput`**: bounded FIFO async batching output with `writeBatch`, `sanitizer`, `capacity`, `batchSize`, `overflowPolicy` (`LogOverflowPolicy.dropOldest` / `.dropNewest` / `.reject` throwing `LogQueueOverflow`), `flushInterval` (zero: write as soon as the destination is free; longer: wait for larger batches with a timer; `null`: only when full, `fatal` or flushed), `retryDelay`, `onError`, `turnScheduler`, `pendingCount`, `droppedCount`, `isClosing`, `isClosed`, `tryWrite(...)`, `flush()`, and `close()`.

## Native VM File Outputs (`logging_io.dart`)

- **`FileOutput(IOSink file, {LogFormatter? formatter, LogSanitizer? sanitizer})`**: writes formatted lines directly to a caller-owned `IOSink`.
- **`BufferedFileOutput(IOSink file, {formatter, sanitizer, bufferSize, flushInterval, maxPendingEntries, onError})`**: writes records as soon as the sink is free, in one write for all that wait; a `flushInterval` above zero waits that long for `bufferSize` of them. Call `dispose()` to drain pending writes (caller owns closing the `IOSink`).
- **`RotatingFileOutput(String basePath, {formatter, sanitizer, maxSizeBytes, maxFiles, bufferSize, flushInterval, maxPendingEntries, onError})`**: size-based rotating file output with bounded file retention; validates `basePath` (non-empty, non-directory) and always preserves the active file during pruning. Call `dispose()` to flush and close owned sinks.
