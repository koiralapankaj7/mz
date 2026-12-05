import 'dart:io';

import 'package:mz_core/logging_io.dart';

/// Standalone native playground; its output destination is optional.
Future<void> main(List<String> arguments) async {
  final directory = arguments.isEmpty
      ? await Directory.systemTemp.createTemp('mz_file_playground_')
      : await Directory(arguments.single).create(recursive: true);
  final output = RotatingFileOutput(
    '${directory.path}/events.log',
    maxSizeBytes: 512,
    maxFiles: 3,
    bufferSize: 8,
    maxPendingEntries: 32,
  );
  for (var i = 0; i < 20; i++) {
    output.writeEntry(
      LogEntry(
        name: 'native',
        level: LogLevel.info,
        timestamp: DateTime.timestamp(),
        message: 'Record $i — Unicode: é 🚀',
      ),
    );
    if (i % 8 == 7) await output.flush();
  }
  await output.dispose();
  final files = await directory.list().where((entry) => entry is File).length;
  // CLI result lets users inspect the generated files.
  // ignore: avoid_print
  print(
    'Wrote $files files in ${directory.path}; pending=${output.pendingCount}',
  );
}
