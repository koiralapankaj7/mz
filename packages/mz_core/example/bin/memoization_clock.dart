import 'package:mz_core/mz_core.dart';

Future<void> main() async {
  var clockUnavailable = true;
  final failure = Exception('Clock unavailable');
  final cache = MemoizationCache<String, int>(
    clock: () {
      if (clockUnavailable) throw failure;
      return Duration.zero;
    },
  );
  try {
    try {
      await cache.run('price', () => 10, ttl: const Duration(seconds: 1));
      throw StateError('Expected the TTL clock failure');
    } on Exception catch (error) {
      if (!identical(error, failure)) rethrow;
    }
    if (cache.count != 0) throw StateError('Failed TTL retained an entry');
    clockUnavailable = false;
    final value = await cache.run(
      'price',
      () => 20,
      ttl: const Duration(seconds: 1),
    );
    if (value != 20 || cache.getValue('price') != 20) {
      throw StateError('Retry did not cache the value');
    }
    // The standalone CLI reports verified package behavior.
    // ignore: avoid_print
    print('Memoization clock: failed caller settled, entry released, retry 20');
  } finally {
    cache.dispose();
  }
}
