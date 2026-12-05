import 'package:test/test.dart';

import '../../benchmark/support/logger_lifecycle_soak.dart';

void main() {
  test(
    'logger soak completes all scenarios and keeps cumulative counts',
    () async {
      final soak = LoggerLifecycleSoak();
      final first = await soak.run(2);
      final second = await soak.run(3);
      expect(first, {
        'workload': 'logging',
        'completed_cycles': 2,
        'delivered_records': 6,
        'remaining_operations': 0,
      });
      expect(second, {
        'workload': 'logging',
        'completed_cycles': 5,
        'delivered_records': 15,
        'remaining_operations': 0,
      });
      expect(
        soak.readProbes().keys,
        containsAll([
          'payload',
          'logger',
          'group',
          'entry',
          'output',
          'observer',
          'error_handler',
        ]),
      );
    },
  );
  test('invalid cycles fail before any owner is created', () async {
    final soak = LoggerLifecycleSoak();
    for (final cycles in [0, -1, 1001]) {
      await expectLater(soak.run(cycles), throwsRangeError);
    }
    expect(soak.readProbes(), isEmpty);
  });
  test('positive control registers the requested backing storage', () {
    final soak = LoggerLifecycleSoak();
    expect(soak.retainControls(8), 524288);
    expect(soak.readProbes(), {'control': 8});
    soak.releaseControls();
  });
}
