/// Dart VM native file log outputs backed by `dart:io`.
///
/// Exports [FileOutput], [BufferedFileOutput], and [RotatingFileOutput]
/// alongside the core logging models and loggers ([MZLogger], [AsyncLogger],
/// [LogOutput], [QueuedLogOutput], [LogSanitizer]). Browser and WASM entry
/// points stay web-safe by importing `package:mz_core/mz_core.dart` instead.
///
/// ```dart
/// final output = RotatingFileOutput(
///   'logs/app.log',
///   maxSizeBytes: 1024 * 1024,
///   maxFiles: 5,
/// );
/// final logger = MZLogger(output: output);
/// logger.info('Server started');
/// await output.dispose();
/// logger.dispose();
/// ```
///
/// @docImport 'src/logging/log_models.dart';
/// @docImport 'src/logging/logger.dart';
/// @docImport 'src/logging/native_log_outputs.dart';
/// @docImport 'src/logging/queued_log_output.dart';
library;

export 'src/logging/log_models.dart';
export 'src/logging/logger.dart';
export 'src/logging/native_log_outputs.dart';
export 'src/logging/queued_log_output.dart';
