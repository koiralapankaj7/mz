import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  for (final forceRefresh in [false, true]) {
    test(
      'lookup clock disposal rejects admission, refresh: $forceRefresh',
      () async {
        var disposeOnClock = false;
        late MemoizationCache<String, int> cache;
        cache = MemoizationCache(
          clock: () {
            if (disposeOnClock) cache.dispose();
            return Duration.zero;
          },
        );
        await cache.run('key', () => 1, ttl: const Duration(seconds: 1));
        disposeOnClock = true;
        var started = 0;
        expect(
          () => cache.run('key', () => ++started, forceRefresh: forceRefresh),
          throwsStateError,
        );
        expect(started, 0);
        expect(cache.isDisposed, isTrue);
        expect(cache.count, 0);
        expect(cache.keys, isEmpty);
      },
    );
  }

  test('capacity pruning clock cannot admit after disposal', () async {
    var disposeOnClock = false;
    late MemoizationCache<String, int> cache;
    cache = MemoizationCache(
      maxEntries: 1,
      clock: () {
        if (disposeOnClock) cache.dispose();
        return const Duration(seconds: 2);
      },
    );
    await cache.run('old', () => 1, ttl: const Duration(seconds: 1));
    disposeOnClock = true;
    var started = 0;
    expect(() => cache.run('new', () => ++started), throwsStateError);
    expect(started, 0);
    expect(cache.count, 0);
    expect(cache.isDisposed, isTrue);
  });

  test(
    'clock failure remains primary when it also disposes the cache',
    () async {
      final failure = Exception('clock');
      var disposeOnClock = false;
      late MemoizationCache<String, int> cache;
      cache = MemoizationCache(
        clock: () {
          if (disposeOnClock) {
            cache.dispose();
            throw failure;
          }
          return Duration.zero;
        },
      );
      await cache.run('key', () => 1, ttl: const Duration(seconds: 1));
      disposeOnClock = true;
      expect(() => cache.run('key', () => 2), throwsA(same(failure)));
      expect(cache.count, 0);
      expect(cache.isDisposed, isTrue);
    },
  );

  test('clock disposal preserves already-started caller work', () async {
    var disposeOnClock = false;
    late MemoizationCache<String, int> cache;
    cache = MemoizationCache(
      maxEntries: 2,
      clock: () {
        if (disposeOnClock) cache.dispose();
        return Duration.zero;
      },
    );
    await cache.run('old', () => 1, ttl: const Duration(seconds: 1));
    final gate = Completer<int>();
    final pending = cache.run('pending', () => gate.future);
    disposeOnClock = true;
    expect(() => cache.run('new', () => 3), throwsStateError);
    gate.complete(42);
    expect(await pending, 42);
    expect(cache.count, 0);
    expect(cache.isDisposed, isTrue);
  });
}
