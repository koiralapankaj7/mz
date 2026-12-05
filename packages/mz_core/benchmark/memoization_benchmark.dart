import 'dart:async';
import 'dart:convert';

import 'package:mz_core/mz_core.dart';

/// Measures bounded cache hit and eviction registration processing.
Future<void> main() async {
  final cache = MemoizationCache<int, int>(maxEntries: 128);
  final results = <String, Object?>{};
  for (var i = 0; i < 128; i++) {
    await cache.run(i, () => i);
  }
  for (final count in [250, 1000, 4000]) {
    results['hits_$count'] = await _measure(() {
      for (var i = 0; i < count; i++) {
        unawaited(cache.run(i % 128, () => throw StateError('Cache miss')));
      }
    });
  }
  var nextKey = 128;
  for (final count in [250, 1000, 4000]) {
    results['evictions_$count'] = await _measure(() {
      for (var i = 0; i < count; i++) {
        unawaited(cache.run(nextKey++, () => i));
      }
    });
    if (cache.count != 128) throw StateError('Cache capacity failed');
  }
  cache.dispose();
  // Standalone benchmark results are its artifact output.
  // ignore: avoid_print
  print(
    jsonEncode({
      'workload': '128-entry bounded cache hits and eviction registration',
      'unit': 'microseconds per batch',
      'samples': 100,
      'warmup_batches': 10,
      'timing_includes_async_completion': false,
      'frame_budget_us': 1000000 / 120,
      'results': results,
      'remaining_operations': cache.count,
      'acceptance': 'processing diagnostic; not delivered FPS or retained heap',
    }),
  );
}

Future<Map<String, int>> _measure(void Function() action) async {
  final samples = <int>[];
  for (var i = 0; i < 110; i++) {
    final timer = Stopwatch()..start();
    action();
    timer.stop();
    if (i >= 10) samples.add(timer.elapsedMicroseconds);
    await Future<void>.value();
  }
  samples.sort();
  return {
    'p50': samples[49],
    'p95': samples[94],
    'p99': samples[98],
    'worst': samples.last,
  };
}
