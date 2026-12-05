import 'dart:convert';

import 'package:mz_core/mz_core.dart';

void main() {
  final records = <String>[];
  final logger = MZLogger(
    output: JsonOutput(
      prettyPrint: false,
      sanitizer: const LogSanitizer(),
      writer: records.add,
    ),
  );
  try {
    final entry = LogEntry(
      name: 'request',
      level: LogLevel.info,
      timestamp: DateTime.utc(2026),
      message: 'First line\npassword: hidden',
      metadata: const {
        'request': {'token': 'private', 'count': 2},
      },
    );
    logger
      ..logEntry(entry)
      ..startGroup(
        const LogGroup(id: 'g', title: 'token: abc', description: ''),
      )
      ..logEntry(entry, groupId: 'g')
      ..completeGroup('g');
    if (records.length != 2 ||
        records.any((record) => record.contains('\n')) ||
        records.any((record) => record.contains('private')) ||
        records.any((record) => record.contains('hidden'))) {
      throw StateError('Each sanitized entry or group must be one JSON record');
    }
    for (final record in records) {
      jsonDecode(record);
      // The transport supplies the line separator for JSON Lines output.
      // ignore: avoid_print
      print(record);
    }
  } finally {
    logger.dispose();
  }
}
