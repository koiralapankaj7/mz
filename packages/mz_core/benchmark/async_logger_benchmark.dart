import 'dart:async';
import 'dart:convert';

import 'package:mz_core/mz_core.dart';

/// Measures admission and event-loop delivery separately, with no formatting.
Future<void> main() async {
  final entries = [
    for (var i = 0; i < 4000; i++)
      LogEntry(name: '$i', level: LogLevel.info, timestamp: DateTime.utc(2026)),
  ];
  final discarded = _Counter();
  for (var i = 0; i < 1000; i++) {
    AsyncLogger(output: discarded)
      ..logEntry(entries[0])
      ..dispose();
  }
  final zoneKey = Object();
  var observedInOwnerZone = false;
  await runZoned(() async {
    final logger = AsyncLogger(
      output: _Counter(),
      observer: (entry, group) {
        observedInOwnerZone = Zone.current[zoneKey] == true;
      },
    )..logEntry(entries[0]);
    await logger.close();
  }, zoneValues: {zoneKey: true});
  if (discarded.count != 0 || !observedInOwnerZone) {
    throw StateError('Scheduling cancellation or zone ownership failed');
  }
  final results = <String, Object?>{};
  var delivered = 0;
  for (final count in [250, 1000, 4000]) {
    final admissions = <int>[];
    final deliveries = <int>[];
    for (var sample = 0; sample < 30; sample++) {
      final output = _Counter();
      final logger = AsyncLogger(output: output, maxPendingTasks: count);
      final timer = Stopwatch()..start();
      for (var i = 0; i < count; i++) {
        logger.logEntry(entries[i]);
      }
      final admission = timer.elapsedMicroseconds;
      await logger.close();
      timer.stop();
      if (output.count != count || logger.pendingCount != 0) {
        throw StateError('Delivery/cleanup contract failed');
      }
      delivered += output.count;
      if (sample >= 5) {
        admissions.add(admission);
        deliveries.add(timer.elapsedMicroseconds);
      }
    }
    results['admission_$count'] = _statistics(admissions);
    results['delivery_$count'] = _statistics(deliveries);
  }
  // Standalone benchmark JSON is the measurement artifact.
  // ignore: avoid_print
  print(
    jsonEncode({
      'workload':
          'FIFO logger admission and event-loop delivery, prebuilt entries',
      'samples': 25,
      'warmup_batches': 5,
      'unit': 'microseconds per workload',
      'batch_size': 64,
      'formatting_timed': false,
      'results': results,
      'delivered': delivered,
      'remaining_operations': 0,
      'cancelled_logger_owners': 1000,
      'owner_zone_verified': observedInOwnerZone,
      'acceptance': 'processing diagnostic; not Flutter frame work or FPS',
    }),
  );
}

Map<String, int> _statistics(List<int> samples) {
  samples.sort();
  return {
    'p50': samples[12],
    'p95': samples[23],
    'p99': samples[24],
    'worst': samples.last,
  };
}

class _Counter extends LogOutput {
  int count = 0;
  @override
  void writeEntry(LogEntry entry) => count++;
  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) =>
      count += entries.length;
  @override
  Future<void> flush() async {}
}
