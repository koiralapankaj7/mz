import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  test('shares pending future and caches nullable values', () async {
    final cache = MemoizationCache<String, int?>();
    final gate = Completer<int?>();
    final first = cache.run('a', () => gate.future);
    final second = cache.run('a', () => 99);
    expect(identical(first, second), isTrue);
    expect(cache.isPending('a'), isTrue);
    gate.complete(null);
    expect(await first, isNull);
    expect(cache.hasValue('a'), isTrue);
    expect(cache.isPending('a'), isFalse);
    cache.dispose();
  });

  test('TTL starts at completion and expires at exact boundary', () async {
    var time = Duration.zero;
    final cache = MemoizationCache<String, int>(clock: () => time);
    final gate = Completer<int>();
    final first = cache.run(
      'a',
      () => gate.future,
      ttl: const Duration(seconds: 1),
    );
    time = const Duration(seconds: 10);
    expect(identical(cache.run('a', () => 99), first), isTrue);
    gate.complete(1);
    await first;
    time = const Duration(milliseconds: 10999);
    expect(cache.getValue('a'), 1);
    time = const Duration(seconds: 11);
    expect(cache.hasValue('a'), isFalse);
    expect(cache.count, 0);
    cache.dispose();
  });

  test('LRU bounds include pending entries and hits update order', () async {
    final cache = MemoizationCache<String, int>(maxEntries: 2);
    await cache.run('a', () => 1);
    await cache.run('b', () => 2);
    expect(cache.getValue('a'), 1);
    await cache.run('c', () => 3);
    expect(cache.keys, ['a', 'c']);
    expect(cache.hasValue('b'), isFalse);
    final gate = Completer<int>();
    final pending = cache.run('p', () => gate.future);
    await cache.run('q', () => 4);
    await cache.run('r', () => 5);
    expect(cache.count, 2);
    expect(cache.isPending('p'), isFalse);
    gate.complete(9);
    expect(await pending, 9);
    expect(cache.keys, ['q', 'r']);
    cache.dispose();
  });

  test('older refresh success cannot overwrite replacement', () async {
    final cache = MemoizationCache<String, int>();
    final gate = Completer<int>();
    final old = cache.run('a', () => gate.future);
    expect(await cache.run('a', () => 2, forceRefresh: true), 2);
    gate.complete(1);
    expect(await old, 1);
    expect(cache.getValue('a'), 2);
    cache.dispose();
  });

  test('older refresh failure cannot invalidate replacement', () async {
    final cache = MemoizationCache<String, int>();
    final gate = Completer<int>();
    final old = cache.run('a', () => gate.future);
    final failure = expectLater(old, throwsStateError);
    await cache.run('a', () => 2, forceRefresh: true);
    gate.completeError(StateError('old'));
    await failure;
    expect(cache.getValue('a'), 2);
    cache.dispose();
  });

  test('synchronous errors are future failures and can retry', () async {
    final cache = MemoizationCache<String, int>();
    final error = StateError('sync');
    await expectLater(cache.run('a', () => throw error), throwsA(same(error)));
    expect(cache.count, 0);
    expect(await cache.run('a', () => 2), 2);
    cache.dispose();
  });

  test('cached errors respect completion TTL', () async {
    var time = Duration.zero;
    final cache = MemoizationCache<String, int>(clock: () => time);
    final error = StateError('cached');
    final failed = cache.run(
      'a',
      () => throw error,
      cacheErrors: true,
      ttl: const Duration(seconds: 1),
    );
    await expectLater(failed, throwsA(same(error)));
    expect(cache.hasValue('a'), isFalse);
    expect(identical(cache.run('a', () => 1), failed), isTrue);
    time = const Duration(seconds: 1);
    expect(await cache.run('a', () => 1), 1);
    cache.dispose();
  });

  test(
    'clear and disposal leave caller work alive without recaching',
    () async {
      final cache = MemoizationCache<String, int>();
      final gate = Completer<int>();
      final pending = cache.run('a', () => gate.future);
      cache.clear('a');
      expect(cache.count, 0);
      cache
        ..dispose()
        ..dispose();
      gate.complete(1);
      expect(await pending, 1);
      expect(cache.count, 0);
      expect(() => cache.run('a', () => 2), throwsStateError);
    },
  );

  test('expired entries are pruned before evicting live entries', () async {
    var time = Duration.zero;
    final cache = MemoizationCache<String, int>(
      maxEntries: 2,
      clock: () => time,
    );
    await cache.run('a', () => 1);
    await cache.run('b', () => 2, ttl: Duration.zero);
    await cache.run('c', () => 3);
    expect(cache.keys, ['a', 'c']);
    time = const Duration(seconds: 1);
    cache.dispose();
  });

  test('capacity validation and key snapshots are immutable', () async {
    expect(
      () => MemoizationCache<String, int>(maxEntries: 0),
      throwsArgumentError,
    );
    final cache = MemoizationCache<String, int>();
    await cache.run('a', () => 1);
    final keys = cache.keys;
    expect(keys.clear, throwsUnsupportedError);
    cache.clearAll();
    expect(keys, ['a']);
    expect(cache.count, 0);
    cache.dispose();
  });

  test('repeated unique keys retain at most the configured capacity', () async {
    final cache = MemoizationCache<int, int>(maxEntries: 16);
    for (var i = 0; i < 2000; i++) {
      await cache.run(i, () => i);
      expect(cache.count, lessThanOrEqualTo(16));
    }
    expect(cache.keys, [for (var i = 1984; i < 2000; i++) i]);
    cache.dispose();
    expect(cache.count, 0);
  });

  test('legacy synchronous failure removes pending ownership', () async {
    final error = StateError('legacy');
    await expectLater(
      Memoizer.run<int>('legacy-sync', () => throw error),
      throwsA(same(error)),
    );
    expect(Memoizer.isPending('legacy-sync'), isFalse);
    expect(await Memoizer.run('legacy-sync', () async => 1), 1);
    Memoizer.clearAll();
  });

  test('legacy stale error preserves a refreshed entry', () async {
    final gate = Completer<int>();
    final old = Memoizer.run('legacy-race', () => gate.future);
    final failure = expectLater(old, throwsStateError);
    await Memoizer.run('legacy-race', () async => 2, forceRefresh: true);
    gate.completeError(StateError('old'));
    await failure;
    expect(Memoizer.getValue<int>('legacy-race'), 2);
    Memoizer.clearAll();
  });

  test(
    'TTL clock failure completes shared callers and permits retry',
    () async {
      final failure = StateError('clock');
      var clockFails = true;
      final cache = MemoizationCache<String, int>(
        clock: () {
          if (clockFails) throw failure;
          return Duration.zero;
        },
      );
      final gate = Completer<int>();
      final first = cache.run('a', () => gate.future, ttl: Duration.zero);
      expect(identical(cache.run('a', () => 99), first), isTrue);
      final failed = expectLater(first, throwsA(same(failure)));
      gate.complete(1);
      await failed;
      expect(cache.count, 0);
      clockFails = false;
      expect(await cache.run('a', () => 2), 2);
      cache.dispose();
    },
  );

  test('failed error caching preserves computation error and stack', () async {
    final computationError = StateError('computation');
    final computationStack = StackTrace.current;
    final cache = MemoizationCache<String, int>(
      clock: () => throw StateError('clock'),
    );
    Object? observedError;
    StackTrace? observedStack;
    await cache
        .run(
          'a',
          () => Future<int>.error(computationError, computationStack),
          cacheErrors: true,
          ttl: Duration.zero,
        )
        .then<void>(
          (_) => fail('Expected failure'),
          onError: (Object error, StackTrace stack) {
            observedError = error;
            observedStack = stack;
          },
        );
    expect(observedError, same(computationError));
    expect(observedStack, same(computationStack));
    expect(cache.count, 0);
    cache.dispose();
  });

  test('no-TTL values and failures never consult an injected clock', () async {
    final cache = MemoizationCache<String, int>(
      clock: () => throw StateError('unused clock'),
    );
    expect(await cache.run('a', () => 1), 1);
    expect(cache.getValue('a'), 1);
    expect(await cache.run('a', () => 2), 1);
    final error = StateError('cached');
    final failed = cache.run('b', () => throw error, cacheErrors: true);
    await expectLater(failed, throwsA(same(error)));
    expect(identical(cache.run('b', () => 2), failed), isTrue);
    cache.dispose();
  });

  test(
    'expiry lookup clock failure does not lose value or LRU order',
    () async {
      var clockFails = false;
      final cache = MemoizationCache<String, int>(
        clock: () {
          if (clockFails) throw StateError('clock');
          return Duration.zero;
        },
      );
      await cache.run('a', () => 1, ttl: const Duration(seconds: 1));
      await cache.run('b', () => 2);
      clockFails = true;
      expect(() => cache.getValue('a'), throwsStateError);
      clockFails = false;
      expect(cache.keys, ['a', 'b']);
      expect(cache.getValue('a'), 1);
      cache.dispose();
    },
  );

  test('completion clock reentrancy cannot publish into replacement', () async {
    late MemoizationCache<String, int> cache;
    Future<int>? replacement;
    cache = MemoizationCache<String, int>(
      clock: () {
        replacement = cache.run('a', () => 2, forceRefresh: true);
        return Duration.zero;
      },
    );
    expect(await cache.run('a', () => 1, ttl: Duration.zero), 1);
    expect(await replacement, 2);
    expect(cache.getValue('a'), 2);
    expect(cache.count, 1);
    cache.dispose();
  });

  for (final computationFails in [false, true]) {
    test(
      'Clock failure retains replacement: failed=$computationFails',
      () async {
        late MemoizationCache<String, int> cache;
        Future<int>? replacement;
        final clockError = StateError('clock');
        final computationError = StateError('computation');
        cache = MemoizationCache<String, int>(
          clock: () {
            replacement = cache.run('a', () => 2, forceRefresh: true);
            throw clockError;
          },
        );
        final original = cache.run(
          'a',
          () {
            if (computationFails) throw computationError;
            return 1;
          },
          cacheErrors: true,
          ttl: Duration.zero,
        );
        await expectLater(
          original,
          throwsA(same(computationFails ? computationError : clockError)),
        );
        expect(await replacement, 2);
        expect(cache.getValue('a'), 2);
        expect(cache.count, 1);
        cache.dispose();
      },
    );
  }

  test(
    'P1 #7: _lookup re-checks recycled _CacheNode when _nowMicros evicts '
    'and re-inserts the same key at maxEntries == 1',
    () async {
      for (final capacity in [1, 2]) {
        var now = Duration.zero;
        var triggerRecycle = false;
        var recycled = false;
        late MemoizationCache<String, String> cache;
        cache = MemoizationCache<String, String>(
          maxEntries: capacity,
          clock: () {
            if (triggerRecycle && !recycled) {
              recycled = true;
              unawaited(cache.run('k2', () => 'v2'));
              if (capacity > 1) cache.clear('k1');
              unawaited(
                cache.run(
                  'k1',
                  () => 'fresh-k1',
                  ttl: const Duration(seconds: 100),
                ),
              );
            }
            return now;
          },
        );
        addTearDown(cache.dispose);

        expect(
          await cache.run(
            'k1',
            () => 'old-k1',
            ttl: const Duration(seconds: 10),
          ),
          'old-k1',
        );
        now = const Duration(seconds: 5);
        triggerRecycle = true;

        expect(
          cache.getValue('k1'),
          'fresh-k1',
          reason: 'maxEntries=$capacity',
        );
        expect(recycled, isTrue, reason: 'maxEntries=$capacity');
      }
    },
  );

  test(
    'Pass 16 P1-1: clearWhere ignores recycled nodes so newly inserted '
    'entries are never fed to test or evicted',
    () async {
      // Repro 1: test('a') triggers run('keep-me') which recycles 'a''s node
      // in-place, then returns true -> 'keep-me' must survive.
      {
        final cache = MemoizationCache<String, int>(maxEntries: 2);
        addTearDown(cache.dispose);
        expect(await cache.run('a', () => 1), 1);
        expect(await cache.run('b', () => 2), 2);

        final seen = <String>[];
        cache.clearWhere((k) {
          seen.add(k);
          if (k == 'a') {
            unawaited(cache.run('keep-me', () => 3));
            return true;
          }
          return false;
        });

        expect(seen, ['a', 'b']);
        expect(cache.hasValue('keep-me'), isTrue);
        expect(cache.getValue('keep-me'), 3);
        expect(cache.hasValue('b'), isTrue);
        expect(cache.getValue('b'), 2);
        expect(cache.count, 2);
        expect(cache.keys.length, 2);
      }

      // Repro 2: test('a') recycles both 'a' and 'b' into 'new1' and 'new2'
      // -> neither 'new1' nor 'new2' is passed to test or evicted.
      {
        final cache = MemoizationCache<String, int>(maxEntries: 2);
        addTearDown(cache.dispose);
        expect(await cache.run('a', () => 1), 1);
        expect(await cache.run('b', () => 2), 2);

        final seen = <String>[];
        cache.clearWhere((k) {
          seen.add(k);
          if (k == 'a') {
            unawaited(cache.run('new1', () => 10));
            unawaited(cache.run('new2', () => 20));
          }
          return true;
        });

        expect(seen, ['a']);
        expect(cache.hasValue('new1'), isTrue);
        expect(cache.getValue('new1'), 10);
        expect(cache.hasValue('new2'), isTrue);
        expect(cache.getValue('new2'), 20);
        expect(cache.count, 2);
        expect(cache.keys, ['new1', 'new2']);
      }

      // Sibling 'b' is still evaluated and evicted when only 'a' is recycled.
      {
        final cache = MemoizationCache<String, int>(maxEntries: 2);
        addTearDown(cache.dispose);
        expect(await cache.run('a', () => 1), 1);
        expect(await cache.run('b', () => 2), 2);

        final seen = <String>[];
        cache.clearWhere((k) {
          seen.add(k);
          if (k == 'a') {
            unawaited(cache.run('new1', () => 10));
            return true;
          }
          return k == 'b';
        });

        expect(seen, ['a', 'b']);
        expect(cache.hasValue('new1'), isTrue);
        expect(cache.getValue('new1'), 10);
        expect(cache.hasValue('b'), isFalse);
        expect(cache.count, 1);
        expect(cache.keys, ['new1']);
      }
    },
  );

  test(
    'Pass 17 P1-5: clearing or evicting the last TTL entry clears '
    '_nextExpiryMicros so empty and non-TTL caches never call clock()',
    () async {
      // 1. clear(key) and clearWhere(...) on empty and non-TTL-only caches.
      for (final removeVia in ['clear', 'clearWhere']) {
        for (final keepNonTtl in [false, true]) {
          var clockReads = 0;
          var clockBoom = false;
          final cache = MemoizationCache<String, int>(
            maxEntries: keepNonTtl ? 2 : 1,
            clock: () {
              clockReads++;
              if (clockBoom) throw StateError('clock boom');
              return Duration.zero;
            },
          );
          addTearDown(cache.dispose);

          if (keepNonTtl) {
            expect(await cache.run('no-ttl-0', () => 0), 0);
          }
          expect(
            await cache.run(
              'ttl',
              () => 1,
              ttl: const Duration(seconds: 10),
            ),
            1,
          );
          expect(clockReads, 1);

          if (removeVia == 'clear') {
            cache.clear('ttl');
          } else {
            cache.clearWhere((k) => k == 'ttl');
          }

          clockBoom = true;
          final readsBefore = clockReads;
          final tag = 'removeVia=$removeVia keepNonTtl=$keepNonTtl';

          expect(cache.count, keepNonTtl ? 1 : 0, reason: tag);
          expect(
            cache.keys,
            keepNonTtl ? ['no-ttl-0'] : isEmpty,
            reason: tag,
          );
          cache.removeExpired();
          expect(await cache.run('no-ttl-1', () => 10), 10, reason: tag);
          expect(await cache.run('no-ttl-2', () => 20), 20, reason: tag);
          expect(cache.count, keepNonTtl ? 2 : 1, reason: tag);
          expect(clockReads, readsBefore, reason: '$tag must not read clock');
        }
      }

      // 2. LRU recycling the last TTL entry with a non-TTL entry clears
      // _nextExpiryMicros so subsequent non-TTL evictions never call clock.
      {
        var clockReads = 0;
        var clockBoom = false;
        final cache = MemoizationCache<String, int>(
          maxEntries: 1,
          clock: () {
            clockReads++;
            if (clockBoom) throw StateError('clock boom');
            return Duration.zero;
          },
        );
        addTearDown(cache.dispose);

        expect(
          await cache.run('ttl', () => 1, ttl: const Duration(seconds: 10)),
          1,
        );
        // Replacing 'ttl' checks removeExpired once (reads clock), then
        // recycles 'ttl' in-place for 'no-ttl-1'.
        expect(await cache.run('no-ttl-1', () => 2), 2);
        clockBoom = true;
        final readsBefore = clockReads;

        expect(cache.count, 1);
        expect(cache.keys, ['no-ttl-1']);
        expect(await cache.run('no-ttl-2', () => 3), 3);
        expect(cache.getValue('no-ttl-2'), 3);
        expect(clockReads, readsBefore);
      }

      // 3. Clearing one of two TTL entries preserves expiry for the other,
      // and clearing the second then stops clock reads.
      {
        var now = Duration.zero;
        var clockReads = 0;
        var clockBoom = false;
        final cache = MemoizationCache<String, int>(
          maxEntries: 3,
          clock: () {
            clockReads++;
            if (clockBoom) throw StateError('clock boom');
            return now;
          },
        );
        addTearDown(cache.dispose);

        expect(
          await cache.run('t1', () => 1, ttl: const Duration(seconds: 5)),
          1,
        );
        expect(
          await cache.run('t2', () => 2, ttl: const Duration(seconds: 20)),
          2,
        );
        cache.clear('t1');
        now = const Duration(seconds: 25);
        expect(cache.count, 0);
        expect(cache.hasValue('t2'), isFalse);

        // Now all TTL entries are gone; clock must never be read again.
        clockBoom = true;
        final readsBefore = clockReads;
        expect(cache.count, 0);
        expect(cache.keys, isEmpty);
        expect(await cache.run('plain', () => 99), 99);
        expect(clockReads, readsBefore);
      }

      // 4. Async TTL value and cached async TTL error also maintain _ttlCount
      // cleanly when cleared.
      {
        var clockReads = 0;
        var clockBoom = false;
        final cache = MemoizationCache<String, int>(
          maxEntries: 2,
          clock: () {
            clockReads++;
            if (clockBoom) throw StateError('clock boom');
            return Duration.zero;
          },
        );
        addTearDown(cache.dispose);

        expect(
          await cache.run(
            'async-ok',
            () => Future<int>.value(7),
            ttl: const Duration(seconds: 10),
          ),
          7,
        );
        await expectLater(
          cache.run(
            'async-err',
            () => Future<int>.error(StateError('cached-err')),
            ttl: const Duration(seconds: 10),
            cacheErrors: true,
          ),
          throwsStateError,
        );
        cache
          ..clear('async-ok')
          ..clear('async-err');

        clockBoom = true;
        final readsBefore = clockReads;
        expect(cache.count, 0);
        expect(cache.keys, isEmpty);
        expect(await cache.run('plain', () => 42), 42);
        expect(clockReads, readsBefore);
      }
    },
  );
}
