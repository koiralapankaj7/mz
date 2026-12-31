// Standalone benchmark emits machine-readable diagnostics.
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:math' as math;

import 'package:mz_core/mz_core.dart';

class _Value extends BaseEvent<void> {
  _Value(this.value, {required this.asynchronous});
  final int value;
  final bool asynchronous;

  @override
  Object buildAction(EventManager<void> manager) =>
      asynchronous ? Future<Object?>.value(value) : value;
}

/// Measures batches that succeed, from being added to a manager to their
/// result, without event logging and I/O.
Future<void> main() async {
  const children = 32;
  const batches = 100;
  const warmups = 10;
  const samples = 30;
  final logger = EventLogger<void>()..isEnabled = false;
  final manager = EventManager<void>(logger: logger);
  final rows = <Map<String, Object>>[];
  for (final concurrent in [false, true]) {
    for (final asynchronous in [false, true]) {
      final inputs = List.generate(
        children,
        (index) => _Value(index, asynchronous: asynchronous),
      );
      final batch = BatchEvent<void, _Value>(inputs, concurrent: concurrent);
      var checksum = 0;
      Future<int> run() async {
        final watch = Stopwatch()..start();
        for (var index = 0; index < batches; index++) {
          final values =
              (await manager.addEventToQueue(batch))! as List<Object?>;
          checksum += values.cast<int>().reduce((sum, item) => sum + item);
        }
        watch.stop();
        return watch.elapsedMicroseconds;
      }

      for (var index = 0; index < warmups; index++) {
        await run();
      }
      final durations = <int>[];
      for (var index = 0; index < samples; index++) {
        durations.add(await run());
      }
      const expected =
          (warmups + samples) * batches * children * (children - 1) ~/ 2;
      if (checksum != expected) {
        throw StateError('Batch result checksum changed');
      }
      final sorted = [...durations]..sort();
      rows.add({
        'concurrent': concurrent,
        'asynchronous_children': asynchronous,
        'children_per_batch': children,
        'batches_per_sample': batches,
        'warmup_samples': warmups,
        'samples_us': durations,
        'median_us': sorted[sorted.length ~/ 2],
        'p95_us':
            sorted[math.min(
              (sorted.length * .95).ceil() - 1,
              sorted.length - 1,
            )],
        'checksum': checksum,
      });
    }
  }
  final remaining = manager.physicalActionCount;
  await manager.disposeAsync();
  logger.dispose();
  print(
    jsonEncode({
      'scope': 'Public batch processing and settlement; not FPS acceptance',
      'workload': 'batch-execution',
      'remaining_operations': remaining,
      'results': rows,
      'scenarios': rows,
    }),
  );
}
