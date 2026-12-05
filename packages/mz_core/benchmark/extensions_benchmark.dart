import 'dart:convert';

import 'package:mz_core/mz_core.dart';

/// Measures single-pass indexed mapping and snapshot separator construction.
void main() {
  final results = <String, Object?>{};
  var elementsVisited = 0;
  for (final count in [250, 1000, 4000]) {
    final samples = <int>[];
    for (var sample = 0; sample < 30; sample++) {
      var visits = 0;
      var callbacks = 0;
      final source = Iterable.generate(count, (index) {
        visits++;
        return index;
      });
      final timer = Stopwatch()..start();
      final mapped = source.toIndexedMap((index) => index * 2);
      final separated = withSeparators(source, (index) {
        callbacks++;
        return -index - 1;
      });
      timer.stop();
      if (visits != count * 2 ||
          callbacks != count - 1 ||
          mapped.length != count ||
          separated.length != count * 2 - 1) {
        throw StateError('Traversal or output contract failed');
      }
      elementsVisited += visits;
      if (sample >= 5) samples.add(timer.elapsedMicroseconds);
    }
    samples.sort();
    results['utilities_$count'] = {
      'p50': samples[12],
      'p95': samples[23],
      'p99': samples[24],
      'worst': samples.last,
    };
  }
  // Standalone benchmark JSON is the measurement artifact.
  // ignore: avoid_print
  print(
    jsonEncode({
      'workload':
          'lazy iterable indexed mapping and snapshot separator building',
      'samples': 25,
      'warmup_batches': 5,
      'unit': 'microseconds per workload',
      'results': results,
      'elements_visited': elementsVisited,
      'expected_traversals_per_source': 2,
      'remaining_operations': 0,
      'acceptance': 'processing diagnostic; not Flutter layout or FPS',
    }),
  );
}
