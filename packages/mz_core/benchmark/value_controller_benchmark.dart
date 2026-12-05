import 'dart:convert';
import 'package:mz_core/mz_core.dart';

void main() {
  final results = <String, Object?>{};
  for (final mode in ['silent', 'notify', 'equal']) {
    for (final count in [1000, 4000, 16000]) {
      final samples = <int>[];
      for (var sample = 0; sample < 110; sample++) {
        final controller = ValueController<int>(0);
        var delivered = 0;
        if (mode == 'notify') {
          controller.addListener(() => delivered = controller.value);
        }
        final timer = Stopwatch()..start();
        for (var i = 1; i <= count; i++) {
          controller.update(mode == 'equal' ? 0 : i, notify: mode == 'notify');
        }
        timer.stop();
        final expected = mode == 'equal' ? 0 : count;
        if (controller.value != expected ||
            (mode == 'notify' && delivered != count)) {
          throw StateError('Wrong controller state or notification');
        }
        controller.dispose();
        if (controller.hasListeners) throw StateError('Listener retained');
        if (sample >= 10) samples.add(timer.elapsedMicroseconds);
      }
      final sorted = [...samples]..sort();
      results['${mode}_$count'] = {
        'p50': sorted[49],
        'p95': sorted[94],
        'p99': sorted[98],
        'worst': sorted.last,
        'samples_us': samples,
      };
    }
  }
  // Standalone benchmark artifact output.
  // ignore: avoid_print
  print(
    jsonEncode({
      'workload': 'Value controller silent, notifying and equal updates',
      'unit': 'microseconds per batch',
      'samples': 100,
      'warmup_batches': 10,
      'results': results,
      'remaining_operations': 0,
      'acceptance': 'processing diagnostic; not delivered FPS or retained heap',
    }),
  );
}
