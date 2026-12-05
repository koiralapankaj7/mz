import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  tearDown(() {
    Debouncer.cancelAll();
    Throttler.cancelAll();
    Memoizer.clearAll();
    Memoizer.debugElapsedTime = null;
  });

  group('Debouncer hardening', () {
    test('rejects negative duration on debounce and debounceAsync', () {
      expect(
        () => Debouncer.debounce(
          'neg',
          const Duration(milliseconds: -1),
          () {},
        ),
        throwsArgumentError,
      );
      expect(
        () => Debouncer.debounceAsync<int, int>(
          'neg-async',
          (v) async => v,
          duration: const Duration(milliseconds: -1),
        ),
        throwsArgumentError,
      );
    });

    test('flush executes pending operation immediately and cancels timer', () {
      fakeAsync((clock) {
        var calls = 0;
        Debouncer.debounce(
          'save',
          const Duration(seconds: 5),
          () => calls++,
        );
        expect(Debouncer.isActive('save'), isTrue);
        Debouncer.flush('save');
        expect(calls, 1);
        expect(Debouncer.isActive('save'), isFalse);
        // Flushing unknown tag is a safe no-op.
        Debouncer.flush('missing');
        clock.elapse(const Duration(seconds: 10));
        expect(calls, 1);
      });
    });

    test('fireAsync handles mismatched type parameters safely without '
        'TypeError crash', () async {
      final debounced = Debouncer.debounceAsync<int, String>(
        'typed',
        (input) async => input.length,
        duration: const Duration(seconds: 5),
      );
      final pending = debounced('hello');
      // Calling fireAsync with mismatched types returns a callable that
      // resolves to null cleanly instead of throwing a covariant TypeError.
      final mismatched = Debouncer.fireAsync<String, int>('typed');
      expect(await mismatched(42), isNull);
      expect(Debouncer.isActive('typed'), isTrue);

      final matched = Debouncer.fireAsync<int, String>('typed');
      expect(await matched('hello'), 5);
      expect(await pending, 5);
    });

    test('sync debounce and async debounce cross-cancel on shared tag', () {
      fakeAsync((clock) {
        var syncCalls = 0;
        Debouncer.debounce(
          'shared',
          const Duration(milliseconds: 50),
          () => syncCalls++,
        );
        final fn = Debouncer.debounceAsync<int, int>(
          'shared',
          (x) async => x * 2,
          duration: const Duration(milliseconds: 50),
        );
        unawaited(fn(3));
        clock.elapse(const Duration(milliseconds: 25));
        expect(syncCalls, 0);
        Debouncer.debounce(
          'shared',
          const Duration(milliseconds: 10),
          () => syncCalls++,
        );
        clock.elapse(const Duration(milliseconds: 100));
        expect(syncCalls, 1);
      });
    });

    test(
      'Duration.zero async debounce propagates errors consistently',
      () async {
        final fn = Debouncer.debounceAsync<int, int>(
          'zero-err',
          (_) async => throw StateError('boom'),
          duration: Duration.zero,
        );
        await expectLater(fn(1), throwsStateError);
      },
    );
  });

  group('Throttler hardening', () {
    test('rejects negative interval', () {
      expect(
        () => Throttler.throttle(
          'neg',
          const Duration(milliseconds: -1),
          () {},
        ),
        throwsArgumentError,
      );
    });

    test('leading + trailing executes trailing once and clears cleanly', () {
      fakeAsync((clock) {
        final log = <int>[];
        Throttler.throttle(
          't',
          const Duration(milliseconds: 50),
          () => log.add(1),
        );
        Throttler.throttle(
          't',
          const Duration(milliseconds: 50),
          () => log.add(2),
        );
        expect(log, [1]);
        clock.elapse(const Duration(milliseconds: 50));
        expect(log, [1, 2]);
        clock.elapse(const Duration(milliseconds: 50));
        expect(Throttler.isActive('t'), isFalse);
      });
    });
  });

  group('MemoizationCache hardening', () {
    test(
      'rejects negative ttl and does not retain Duration.zero entries',
      () async {
        final cache = MemoizationCache<String, int>();
        expect(
          () => cache.run('k', () async => 1, ttl: const Duration(seconds: -1)),
          throwsArgumentError,
        );
        final value = await cache.run(
          'zero',
          () async => 42,
          ttl: Duration.zero,
        );
        expect(value, 42);
        expect(cache.hasValue('zero'), isFalse);
        expect(cache.count, 0);
      },
    );

    test('default monotonic clock works with positive TTL', () async {
      final cache = MemoizationCache<String, int>();
      final v = await cache.run(
        'k',
        () async => 7,
        ttl: const Duration(minutes: 1),
      );
      expect(v, 7);
      expect(cache.hasValue('k'), isTrue);
      expect(cache.getValue('k'), 7);
    });

    test(
      'hasError and clearWhere inspect and selectively evict entries',
      () async {
        final cache = MemoizationCache<String, int>();
        await expectLater(
          cache.run(
            'err:1',
            () async => throw StateError('fail'),
            cacheErrors: true,
          ),
          throwsStateError,
        );
        await cache.run('ok:1', () async => 1);
        await cache.run('ok:2', () async => 2);

        expect(cache.hasError('err:1'), isTrue);
        expect(cache.hasError('ok:1'), isFalse);
        expect(cache.hasError('missing'), isFalse);

        cache.clearWhere((k) => k.startsWith('ok:'));
        expect(cache.count, 1);
        expect(cache.hasError('err:1'), isTrue);
      },
    );
  });

  group('Memoizer hardening', () {
    test(
      'rejects negative ttl and does not retain Duration.zero entries',
      () async {
        expect(
          () => Memoizer.run<int>(
            'neg',
            () async => 1,
            ttl: const Duration(milliseconds: -1),
          ),
          throwsArgumentError,
        );
        final v = await Memoizer.run<int>(
          'zero-ok',
          () async => 9,
          ttl: Duration.zero,
        );
        expect(v, 9);
        expect(Memoizer.hasValue('zero-ok'), isFalse);

        await expectLater(
          Memoizer.run<int>(
            'zero-err',
            () async => throw StateError('e'),
            ttl: Duration.zero,
            cacheErrors: true,
          ),
          throwsStateError,
        );
        expect(Memoizer.tags, isNot(contains('zero-err')));
      },
    );

    test(
      'tags returns unmodifiable list and getValue handles type mismatch',
      () async {
        await Memoizer.run<String>('s', () async => 'hello');
        final tags = Memoizer.tags;
        expect(tags, contains('s'));
        expect(() => tags.add('x'), throwsUnsupportedError);
        expect(Memoizer.getValue<int>('s'), isNull);
        expect(Memoizer.getValue<String>('s'), 'hello');
      },
    );

    test(
      'throwing clock during completion does not deadlock pending callers',
      () async {
        Memoizer.debugElapsedTime = () => throw StateError('clock broken');

        await expectLater(
          Memoizer.run<int>(
            'clock-fail',
            () async => 1,
            ttl: const Duration(seconds: 5),
          ),
          throwsStateError,
        );
        expect(Memoizer.isPending('clock-fail'), isFalse);
      },
    );

    test('throwing clock on cached error preserves original error without '
        'deadlocking', () async {
      Memoizer.debugElapsedTime = () => throw StateError('clock broken');

      await expectLater(
        Memoizer.run<int>(
          'clock-err-fail',
          () async => throw ArgumentError('inner'),
          ttl: const Duration(seconds: 5),
          cacheErrors: true,
        ),
        throwsArgumentError,
      );
      expect(Memoizer.isPending('clock-err-fail'), isFalse);
      expect(Memoizer.tags, isNot(contains('clock-err-fail')));
    });
  });
}
