import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  group('mz_core library exports', () {
    test('should create instances of exported classes', () {
      final logger = MZLogger();
      expect(logger, isA<MZLogger>());

      final controller = Controller();
      expect(controller, isA<Controller>());
      controller.dispose();

      final valueController = ValueController<int>(0);
      expect(valueController, isA<ValueController<int>>());
      valueController.dispose();

      final debouncer = Debouncer(const Duration(milliseconds: 50));
      expect(debouncer, isA<Debouncer>());
      debouncer.dispose();

      final throttler = Throttler(const Duration(milliseconds: 50));
      expect(throttler, isA<Throttler>());
      throttler.dispose();

      expect(LogLevel.values, isNotEmpty);
    });

    test('should access static methods', () {
      Debouncer.debounce(
        'test',
        const Duration(milliseconds: 100),
        () {},
      );
      expect(Debouncer.count(), greaterThan(0));

      Debouncer.cancelAll();
      expect(Debouncer.count(), equals(0));

      Throttler.throttle(
        'test',
        const Duration(milliseconds: 100),
        () {},
      );
      expect(Throttler.count(), greaterThan(0));

      Throttler.cancelAll();
      expect(Throttler.count(), equals(0));
    });
  });
}
