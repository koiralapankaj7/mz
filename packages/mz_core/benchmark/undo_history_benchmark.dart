import 'dart:async';
import 'dart:convert';

import 'package:mz_core/mz_core.dart';

/// Measures bounded record, undo and redo processing; not delivered frame rate.
Future<void> main() async {
  final history = UndoHistoryStore<int>(maxEntries: 128);
  var next = 0;
  final results = <String, Object?>{};
  results['record_1000'] = await _measure(() {
    for (var index = 0; index < 1000; index++) {
      history.record(next++);
    }
    if (history.undoCount != 128 || history.redoCount != 0) {
      throw StateError('History bound failed');
    }
  });
  results['undo_redo_128'] = await _measure(() async {
    final undone = await history.undo((_) {}, count: 128);
    final redone = await history.redo((_) {}, count: 128);
    if (undone != 128 || redone != 128 || history.undoCount != 128) {
      throw StateError('History transfer failed');
    }
  });
  history.dispose();
  // Standalone benchmark results are its artifact output.
  // ignore: avoid_print
  print(
    jsonEncode({
      'workload': '128-entry bounded history records and undo/redo transfers',
      'unit': 'microseconds per batch',
      'samples': 50,
      'warmup_batches': 10,
      'timing_includes_async_completion': true,
      'results': results,
      'remaining_operations': history.undoCount + history.redoCount,
      'acceptance': 'processing diagnostic; not delivered FPS or retained heap',
    }),
  );
}

Future<Map<String, int>> _measure(FutureOr<void> Function() action) async {
  final samples = <int>[];
  for (var index = 0; index < 60; index++) {
    final stopwatch = Stopwatch()..start();
    await action();
    stopwatch.stop();
    if (index >= 10) samples.add(stopwatch.elapsedMicroseconds);
  }
  samples.sort();
  return {'p50': samples[24], 'p95': samples[47], 'p99': samples[49]};
}
