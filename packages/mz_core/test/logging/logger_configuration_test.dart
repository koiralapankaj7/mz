import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  for (final rate in [0.0, -0.1, 1.1, double.nan, double.infinity]) {
    for (final asynchronous in [false, true]) {
      test('rejects invalid rate=$rate asynchronous=$asynchronous', () {
        expect(
          () => asynchronous
              ? AsyncLogger(sampleRate: rate)
              : MZLogger(sampleRate: rate),
          throwsArgumentError,
        );
      });
    }
  }
  test('valid sampling remains configurable', () {
    for (final rate in [0.0001, 0.5, 1.0]) {
      final logger = MZLogger(sampleRate: rate);
      expect(logger.sampleRate, rate);
      logger.dispose();
    }
  });
}
