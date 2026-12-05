import 'dart:convert';

import 'package:mz_core/mz_core.dart';

/// Measures sanitized formatting without destination I/O or payload allocation.
void main() {
  final entry = LogEntry(
    name: 'request',
    level: LogLevel.info,
    timestamp: DateTime.utc(2026),
    message: 'A value with escaped "quotes" and a newline\nremains intact.',
    metadata: const {
      'request': {'token': 'private', 'count': 2},
      'response': [true, null, 'quoted: "value"', 1.5e-10],
    },
  );
  final entries = List<LogEntry>.filled(32, entry);
  const group = LogGroup(id: 'g', title: 'Group', description: '');
  final results = <String, Object>{};
  var totalWrites = 0;
  var totalCodeUnits = 0;
  for (final grouped in [false, true]) {
    final samples = {
      for (final width in [0, 16, 40, 80]) width: <int>[],
    };
    for (var trial = 0; trial < 35; trial++) {
      final widths = trial.isEven ? [0, 16, 40, 80] : [80, 40, 16, 0];
      for (final width in widths) {
        var writes = 0;
        final output = JsonOutput(
          prettyPrint: width != 0,
          frameLength: width == 0 ? 80 : width,
          sanitizer: const LogSanitizer(),
          writer: (text) {
            writes++;
            totalCodeUnits += text.length;
          },
        );
        final timer = Stopwatch()..start();
        if (grouped) {
          output.writeGroup(group, entries);
        } else {
          entries.forEach(output.writeEntry);
        }
        timer.stop();
        if (writes != (grouped ? 1 : 32)) {
          throw StateError('Unexpected output delivery count');
        }
        totalWrites += writes;
        if (trial >= 10) samples[width]!.add(timer.elapsedMicroseconds);
      }
    }
    for (final MapEntry(:key, :value) in samples.entries) {
      final sorted = [...value]..sort();
      results['${grouped ? 'group' : 'entries'}_$key'] = {
        'samples_us': value,
        'p50_us': sorted[12],
        'p95_us': sorted[23],
        'worst_us': sorted.last,
      };
    }
  }
  // Standalone benchmark output is the measurement artifact.
  // ignore: avoid_print
  print(
    jsonEncode({
      'workload': 'sanitized compact and token-wrapped JSON, 32 records',
      'results': results,
      'records_per_sample': 32,
      'samples': 25,
      'warmups': 10,
      'alternating_order': true,
      'writer_calls': totalWrites,
      'output_code_units': totalCodeUnits,
      'remaining_operations': 0,
      'acceptance':
          'processing diagnostic; no destination I/O, heap or FPS proof',
    }),
  );
}
