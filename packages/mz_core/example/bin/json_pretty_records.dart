import 'package:mz_core/mz_core.dart';

void main(List<String> arguments) {
  final width = arguments.isEmpty ? 40 : int.parse(arguments.single);
  final logger = MZLogger(
    output: JsonOutput(frameLength: width, sanitizer: const LogSanitizer()),
  );
  try {
    logger
      ..startGroup(
        const LogGroup(
          id: 'request',
          title: 'Request diagnostics',
          description: '',
        ),
      )
      ..logEntry(
        LogEntry(
          name: 'request',
          level: LogLevel.info,
          timestamp: DateTime.utc(2026),
          message:
              'Long strings remain intact even when wider than the target.',
          metadata: const {
            'request': {'token': 'private', 'count': 2},
            'response': [true, null, 'quoted: "value"'],
          },
        ),
        groupId: 'request',
      )
      ..completeGroup('request');
  } finally {
    logger.dispose();
  }
}
