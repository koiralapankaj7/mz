import 'dart:async';

import 'package:mz_core/mz_core.dart';

Future<void> main() async {
  final written = <String>[];
  final heartbeat = Completer<int>();
  final output = QueuedLogOutput(
    capacity: 100,
    batchSize: 1,
    writeBatch: (entries) => written.addAll(entries.map((entry) => entry.name)),
  );
  for (var i = 0; i < 100; i++) {
    output.writeEntry(
      LogEntry(
        name: '$i',
        timestamp: DateTime.utc(2026),
        level: LogLevel.info,
        message: 'entry $i',
      ),
    );
  }
  Timer.run(() => heartbeat.complete(written.length));
  await output.close();
  final servicedAfter = await heartbeat.future;
  if (servicedAfter < 1 || servicedAfter >= 100 || written.length != 100) {
    throw StateError('Queued logging must yield and deliver every entry');
  }
  for (var i = 0; i < written.length; i++) {
    if (written[i] != '$i') throw StateError('FIFO delivery changed');
  }
  // The standalone CLI reports verified package behavior.
  // ignore: avoid_print
  print('Queued output: heartbeat after $servicedAfter entries; FIFO 100');
}
