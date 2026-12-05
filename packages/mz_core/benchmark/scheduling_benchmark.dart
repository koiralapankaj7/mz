import 'dart:async';
import 'dart:convert';

import 'package:mz_core/mz_core.dart';

const _hold = Duration(days: 1);

/// Measures registration and cleanup without including the requested delay.
Future<void> main() async {
  final results = <String, Object?>{};
  for (final count in [250, 1000, 4000]) {
    results['throttle_$count'] = await _measure(() {
      for (var i = 0; i < count; i++) {
        Throttler.throttle('$i', _hold, () {}, immediateCall: false);
      }
      Throttler.cancelAll();
    });
    results['debounce_$count'] = await _measure(() {
      for (var i = 0; i < count; i++) {
        Debouncer.debounce('$i', _hold, () {});
      }
      Debouncer.cancelAll();
    });
    final functions = [
      for (var i = 0; i < count; i++)
        Debouncer.debounceAsync<int, int>(
          '$i',
          (value) async => value,
          duration: _hold,
        ),
    ];
    results['async_debounce_$count'] = await _measure(() {
      for (final function in functions) {
        unawaited(function(1));
      }
      Debouncer.cancelAll();
    });
  }
  if (Debouncer.count() != 0 || Throttler.count() != 0) {
    throw StateError('Benchmark retained pending operations');
  }
  // The console is the artifact channel for this standalone benchmark.
  // ignore: avoid_print
  print(
    jsonEncode({
      'workload': 'distinct-tag registration plus cancellation',
      'unit': 'microseconds per batch',
      'samples': 100,
      'warmup_batches': 10,
      'timing_includes_async_completion': false,
      'frame_budget_us': 1000000 / 120,
      'results': results,
      'remaining_operations': 0,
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
