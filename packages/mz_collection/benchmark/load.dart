import 'dart:convert';
import 'dart:io';

import 'package:mz_collection/mz_collection.dart';

/// Measures synchronous insertion with allocation of input excluded.
void main() {
  final results = <Map<String, Object>>[];
  for (final count in [1000, 10000, 100000]) {
    final items = List.generate(count, (index) => 'item-$index');
    final samples = <int>[];
    for (var iteration = 0; iteration < 11; iteration++) {
      final controller = CollectionController<String>(keyOf: (item) => item);
      final watch = Stopwatch()..start();
      controller.addAll(items);
      watch.stop();
      if (controller.length != count) {
        throw StateError('Insertion lost data at count $count');
      }
      if (iteration > 0) samples.add(watch.elapsedMicroseconds);
      controller.dispose();
    }
    samples.sort();
    results.add({
      'count': count,
      'samples': samples.length,
      'p50_us': samples[(samples.length * .5).ceil() - 1],
      'p95_us': samples[(samples.length * .95).ceil() - 1],
      'p99_us': samples[(samples.length * .99).ceil() - 1],
      'worst_us': samples.last,
    });
  }
  stdout.writeln(
    const JsonEncoder.withIndent('  ').convert({
      'runtime': Platform.version,
      'scenario': 'addAll; one discarded warmup, ten samples per size',
      'scope':
          'Dart VM processing only; does not establish web frame performance',
      'results': results,
    }),
  );
}
