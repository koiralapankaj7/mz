import 'package:test/test.dart';

import '../../benchmark/support/processing_workload.dart';

void main() {
  test('profile boundaries preserve all warmup/measured workload pairs', () {
    final marks = <(int, String, String, int, bool)>[];
    final result = runCollectionProcessing(
      counts: [128],
      warmupIterations: 1,
      measuredIterations: 2,
      onBoundary: (count, scenario, phase, iteration, {required start}) {
        marks.add((count, scenario, phase, iteration, start));
      },
    );
    expect(result['remaining_operations'], 0);
    expect(marks, hasLength(24));
    for (var i = 0; i < marks.length; i += 2) {
      final (count, scenario, phase, iteration, start) = marks[i];
      expect(start, isTrue);
      expect(marks[i + 1], (count, scenario, phase, iteration, false));
      expect(count, 128);
      expect(phase, isIn(['warmup', 'measured']));
      expect(iteration, phase == 'warmup' ? 0 : lessThan(2));
    }
    final rows = result['results']! as List<Map<String, Object>>;
    expect(rows, hasLength(4));
    expect(rows.map((row) => row['measured_iterations']), everyElement(2));
    expect(marks.where((mark) => mark.$3 == 'warmup'), hasLength(8));
    expect(marks.where((mark) => mark.$3 == 'measured'), hasLength(16));
  });

  for (final failAtStart in [true, false]) {
    test(
      'boundary failure at start=$failAtStart still releases owned roots',
      () {
        var cleanups = 0;
        expect(
          () => runCollectionProcessing(
            counts: [128],
            warmupIterations: 1,
            measuredIterations: 2,
            onBoundary: (_, _, _, _, {required start}) {
              if (start == failAtStart) {
                throw StateError('profile observer failed');
              }
            },
            onTeardown: ({required closed, required empty}) {
              cleanups++;
              expect(closed, isTrue);
              expect(empty, isTrue);
            },
          ),
          throwsStateError,
        );
        expect(cleanups, 1);
        expect(
          runCollectionProcessing(
            counts: [128],
            warmupIterations: 0,
            measuredIterations: 1,
          )['remaining_operations'],
          0,
        );
      },
    );
  }
}
