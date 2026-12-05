import 'package:mz_core/mz_core.dart';

class UnavailableOutput extends LogOutput {
  @override
  void writeEntry(LogEntry entry) =>
      throw StateError('Destination unavailable');
  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) =>
      throw StateError('Destination unavailable');
  @override
  Future<void> flush() => Future<void>.value();
}

Future<void> main() async {
  final records = <String>[];
  final errors = <Object>[];
  final logger = AsyncLogger(
    output: MultiOutput([
      UnavailableOutput(),
      JsonOutput(prettyPrint: false, writer: records.add),
      UnavailableOutput(),
    ]),
    onError: (error, _) => errors.add(error),
  );
  try {
    logger.logEntry(
      LogEntry(
        name: 'request',
        level: LogLevel.info,
        timestamp: DateTime.utc(2026),
        message: 'Healthy destination receives this despite failed peers',
      ),
    );
    await logger.close();
    if (records.length != 1 || errors.single is! MultiOutputException) {
      throw StateError('Expected healthy delivery and an aggregate failure');
    }
    // Pattern matching exposes the original errors by destination slot.
    switch (errors.single) {
      case MultiOutputException(:final failures):
        if (failures.map((failure) => failure.index).join(',') != '0,2') {
          throw StateError('Failure slots must remain ordered');
        }
      default:
        throw StateError('Expected an aggregate failure');
    }
    // Standalone CLI reports verified fan-out behavior.
    // ignore: avoid_print
    print('Healthy JSON delivery completed; failed destination slots: 0, 2');
  } finally {
    logger.dispose();
  }
}
