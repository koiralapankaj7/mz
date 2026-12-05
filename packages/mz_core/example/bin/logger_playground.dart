import 'package:mz_core/mz_core.dart';

/// Runs grouped logging without Flutter, using the public Dart entry point.
Future<void> main() async {
  final logger = AsyncLogger(
    output: const JsonOutput(prettyPrint: false),
    maxPendingTasks: 16,
    batchSize: 4,
  );
  for (var group = 0; group < 2; group++) {
    logger.startGroup(
      LogGroup(id: 'work', title: 'Work $group', description: ''),
    );
    for (var record = 0; record < 4; record++) {
      logger.info('Record $record', groupId: 'work');
    }
    logger.completeGroup('work');
  }
  await logger.close();
}
