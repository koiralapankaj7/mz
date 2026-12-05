import 'dart:async';
import 'dart:convert';

import 'package:mz_core/mz_core.dart';

/// Measures bounded queue registration separately from destination processing.
Future<void> main() async {
  final results = <String, Object?>{};
  final entries = [
    for (var i = 0; i < 4000; i++)
      LogEntry(
        name: '$i',
        level: LogLevel.info,
        timestamp: DateTime.utc(2026),
        message: 'log $i',
      ),
  ];
  var delivered = 0;
  final output = QueuedLogOutput(
    writeBatch: (batch) => delivered += batch.length,
  );
  for (final count in [250, 1000, 4000]) {
    final samples = <int>[];
    for (var batch = 0; batch < 110; batch++) {
      final timer = Stopwatch()..start();
      for (var i = 0; i < count; i++) {
        output.writeEntry(entries[i]);
      }
      timer.stop();
      if (batch >= 10) samples.add(timer.elapsedMicroseconds);
      if (output.pendingCount > 256) throw StateError('Queue capacity failed');
      await output.flush();
    }
    samples.sort();
    results['enqueue_$count'] = {
      'p50': samples[49],
      'p95': samples[94],
      'p99': samples[98],
      'worst': samples.last,
    };
  }
  final formatter = LogFormatter(enableColors: false);
  var formattedCharacters = 0;
  for (final count in [250, 1000, 4000]) {
    final samples = <int>[];
    for (var batch = 0; batch < 110; batch++) {
      final timer = Stopwatch()..start();
      for (var i = 0; i < count; i++) {
        formattedCharacters += formatter.formatEntry(entries[i]).length;
      }
      timer.stop();
      if (batch >= 10) samples.add(timer.elapsedMicroseconds);
    }
    samples.sort();
    results['format_$count'] = {
      'p50': samples[49],
      'p95': samples[94],
      'p99': samples[98],
      'worst': samples.last,
    };
  }
  await output.close();
  // Standalone benchmark output is the measurement artifact.
  // ignore: avoid_print
  print(
    jsonEncode({
      'workload':
          'bounded 256-entry queue registration with prebuilt log entries',
      'samples': 100,
      'warmup_batches': 10,
      'unit': 'microseconds per batch',
      'timing_includes_destination': false,
      'frame_budget_us': 1000000 / 120,
      'results': results,
      'delivered': delivered,
      'formatted_characters': formattedCharacters,
      'dropped': output.droppedCount,
      'remaining_operations': output.pendingCount,
      'acceptance': 'processing diagnostic; not delivered FPS or retained heap',
    }),
  );
}
