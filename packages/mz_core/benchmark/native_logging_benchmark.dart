import 'dart:convert';
import 'dart:io';

import 'package:mz_core/logging_io.dart';

/// Native processing and awaited disk delivery measured separately.
Future<void> main() async {
  final directory = await Directory.systemTemp.createTemp(
    'mz_native_benchmark_',
  );
  final results = <String, Object?>{};
  try {
    final entries = [
      for (var i = 0; i < 4000; i++)
        LogEntry(
          name: 'benchmark',
          level: LogLevel.info,
          timestamp: DateTime.utc(2026),
          message: 'record $i é 🚀',
        ),
    ];
    for (final count in [250, 1000, 4000]) {
      final admission = <int>[];
      final delivery = <int>[];
      for (var sample = 0; sample < 30; sample++) {
        final output = RotatingFileOutput(
          '${directory.path}/events$count.log',
          formatter: LogFormatter(enableColors: false),
          maxSizeBytes: 65536,
          maxFiles: 3,
          bufferSize: 64,
          maxPendingEntries: 256,
        );
        var processing = 0;
        final total = Stopwatch()..start();
        for (var start = 0; start < count; start += 128) {
          final producer = Stopwatch()..start();
          final end = (start + 128).clamp(0, count);
          for (var i = start; i < end; i++) {
            output.writeEntry(entries[i]);
          }
          producer.stop();
          processing += producer.elapsedMicroseconds;
          await output.flush();
        }
        await output.dispose();
        total.stop();
        if (output.pendingCount != 0) {
          throw StateError('Pending records retained');
        }
        if (sample >= 5) {
          admission.add(processing);
          delivery.add(total.elapsedMicroseconds);
        }
      }
      results['admission_$count'] = _metrics(admission);
      results['delivery_$count'] = _metrics(delivery);
    }
    // The benchmark emits its artifact through standard output.
    // ignore: avoid_print
    print(
      jsonEncode({
        'workload': 'bounded native rotation, 128-record producer bursts',
        'unit': 'microseconds per workload',
        'samples': 25,
        'warmup_batches': 5,
        'max_pending_entries': 256,
        'max_files_per_prefix': 3,
        'entry_construction_timed': false,
        'results': results,
        'remaining_operations': 0,
        'acceptance':
            'native diagnostic; awaited I/O is not frame work or delivered FPS',
      }),
    );
  } finally {
    await directory.delete(recursive: true);
  }
}

Map<String, int> _metrics(List<int> samples) {
  samples.sort();
  return {
    'p50': samples[12],
    'p95': samples[23],
    'p99': samples[24],
    'worst': samples.last,
  };
}
