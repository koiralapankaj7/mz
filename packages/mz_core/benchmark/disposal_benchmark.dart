import 'dart:async';
import 'dart:convert';
import 'package:mz_core/mz_core.dart';

Future<void> main() async {
  final results = <String, Object?>{};
  final callerZone = Zone.current.fork();
  for (final nested in [false, true]) {
    for (final asynchronous in [false, true]) {
      for (final count in [100, 1000, 4000]) {
        final samples = <int>[];
        for (var sample = 0; sample < 35; sample++) {
          final scope = DisposalScope();
          var calls = 0;
          for (var i = 0; i < count; i++) {
            scope.add(() {
              calls++;
              if (asynchronous) return Future<void>.value();
            });
          }
          final timer = Stopwatch()..start();
          await (nested ? callerZone.run(scope.dispose) : scope.dispose());
          timer.stop();
          if (calls != count || scope.registrationCount != 0) {
            throw StateError('Cleanup ownership or count mismatch');
          }
          if (sample >= 5) samples.add(timer.elapsedMicroseconds);
        }
        final sorted = [...samples]..sort();
        final zone = nested ? 'child' : 'root';
        final mode = asynchronous ? 'future' : 'sync';
        results['${zone}_${mode}_$count'] = {
          'p50': sorted[14],
          'p95': sorted[28],
          'worst': sorted.last,
          'samples_us': samples,
        };
      }
    }
  }
  // Standalone benchmark artifact output.
  // ignore: avoid_print
  print(
    jsonEncode({
      'workload':
          'Disposal through physical completion in root and child zones',
      'unit': 'microseconds per disposal',
      'samples': 30,
      'warmup_batches': 5,
      'registration_timed': false,
      'results': results,
      'remaining_operations': 0,
      'acceptance': 'processing diagnostic; not delivered FPS or retained heap',
    }),
  );
}
