import 'package:mz_core/mz_core.dart';

class _Output extends LogOutput {
  int groups = 0;

  @override
  void writeEntry(LogEntry entry) {}

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) => groups++;

  @override
  Future<void> flush() async {}
}

class _Event extends BaseEvent<void> {
  @override
  void buildAction(EventManager<void> manager) {}
}

Future<void> main() async {
  final output = _Output();
  final logger = EventLogger<void>(maxHistorySize: 2, output: output);
  final manager = EventManager<void>(logger: logger);
  for (var index = 0; index < 3; index++) {
    await manager.enqueue(_Event());
  }
  if (logger.eventCount != 2 ||
      logger.trackedEventCount != 0 ||
      output.groups != 3) {
    throw StateError('Bounded logging contract failed');
  }
  manager.dispose();
  logger.dispose();
  if (logger.eventCount != 0 || logger.guard(() {})) {
    throw StateError('Logging disposal contract failed');
  }
  // Standalone example output reports its verified result.
  // ignore: avoid_print
  print('Event log: groups=${output.groups}, retained=${logger.eventCount}');
}
