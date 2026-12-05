import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

const _delay = Duration(milliseconds: 10);

void main() {
  tearDown(() {
    Throttler.cancelAll();
    Debouncer.cancelAll();
  });

  test('leading reentrancy queues the latest callback without recursion', () {
    fakeAsync((clock) {
      final calls = <String>[];
      Throttler.throttle('x', _delay, () {
        calls.add('leading');
        expect(Throttler.isBusy('x'), isTrue);
        Throttler.throttle('x', _delay, () => calls.add('reentrant'));
      });
      expect(calls, ['leading']);
      clock.elapse(_delay);
      expect(calls, ['leading', 'reentrant']);
      expect(Throttler.isBusy('x'), isTrue);
      clock.elapse(_delay);
      expect(Throttler.count(), 0);
    });
  });

  test('leading cancellation leaves no timer or callback', () {
    fakeAsync((clock) {
      Throttler.throttle('x', _delay, () => Throttler.cancel('x'));
      expect(Throttler.count(), 0);
      expect(clock.pendingTimers, isEmpty);
      clock.elapse(_delay);
    });
  });

  test('trailing callback can start a new throttle with the same tag', () {
    fakeAsync((clock) {
      final calls = <int>[];
      Throttler.throttle('x', _delay, () {
        calls.add(1);
        Throttler.throttle(
          'x',
          _delay,
          () => calls.add(2),
          immediateCall: false,
        );
      }, immediateCall: false);
      clock.elapse(_delay);
      expect(calls, [1]);
      expect(Throttler.count(), 1);
      clock.elapse(_delay);
      expect(calls, [1, 2]);
      clock.elapse(_delay);
      expect(Throttler.count(), 0);
    });
  });

  test('runs after a trailing run stay one interval apart', () {
    fakeAsync((clock) {
      final runs = <Duration>[];
      void run() => runs.add(clock.elapsed);
      Throttler.throttle('x', _delay, run);
      Throttler.throttle('x', _delay, run);
      clock.elapse(_delay);
      expect(runs, [Duration.zero, _delay]);

      clock.elapse(const Duration(milliseconds: 2));
      Throttler.throttle('x', _delay, run);
      expect(runs, hasLength(2), reason: 'queued, not run immediately');
      expect(Throttler.isBusy('x'), isTrue);
      clock.elapse(_delay);
      expect(runs, [Duration.zero, _delay, _delay * 2]);

      clock.elapse(_delay);
      expect(Throttler.count(), 0);
      Throttler.throttle('x', _delay, run);
      expect(
        runs.last,
        const Duration(milliseconds: 32),
        reason: 'released tag runs immediately',
      );
    });
  });

  test(
    'leading errors preserve a reentrant replacement and original error',
    () {
      fakeAsync((clock) {
        final error = StateError('leading');
        var replaced = false;
        expect(
          () => Throttler.throttle('x', _delay, () {
            Throttler.cancel('x');
            Throttler.throttle(
              'x',
              _delay,
              () => replaced = true,
              immediateCall: false,
            );
            throw error;
          }),
          throwsA(same(error)),
        );
        expect(Throttler.count(), 1);
        clock.elapse(_delay);
        expect(replaced, isTrue);
        clock.elapse(_delay);
        expect(Throttler.count(), 0);
      });
    },
  );

  test('leading and trailing errors release ownership', () {
    fakeAsync((clock) {
      final error = StateError('callback');
      expect(
        () => Throttler.throttle('leading', _delay, () => throw error),
        throwsA(same(error)),
      );
      expect(Throttler.count(), 0);
      Object? observed;
      runZonedGuarded(() {
        Throttler.throttle(
          'trailing',
          _delay,
          () => throw error,
          immediateCall: false,
        );
        clock.elapse(_delay);
      }, (error, _) => observed = error);
      expect(observed, same(error));
      expect(Throttler.isBusy('trailing'), isTrue);
      clock.elapse(_delay);
      expect(Throttler.count(), 0);
      expect(clock.pendingTimers, isEmpty);
    });
  });

  test('sync debounce releases before callback and supports reentrancy', () {
    fakeAsync((clock) {
      var calls = 0;
      Debouncer.debounce('x', _delay, () {
        calls++;
        expect(Debouncer.count(), 0);
        Debouncer.debounce('x', _delay, () => calls++);
      });
      clock.elapse(_delay);
      expect(calls, 1);
      expect(Debouncer.count(), 1);
      clock.elapse(_delay);
      expect(calls, 2);
      expect(Debouncer.count(), 0);
    });
  });

  test('async completion removes tag before running caller work', () {
    fakeAsync((clock) {
      final completion = Completer<int?>();
      final results = <int?>[];
      final action = Debouncer.debounceAsync<int, int>('x', (_) {
        expect(Debouncer.count(), 0);
        return completion.future;
      }, duration: _delay);
      unawaited(action(1).then(results.add));
      clock.elapse(_delay);
      expect(Debouncer.count(), 0);
      Debouncer.cancel('x');
      completion.complete(7);
      clock.flushMicrotasks();
      expect(results, [7]);
    });
  });

  test(
    'async replacement and cancellation complete with null without errors',
    () {
      fakeAsync((clock) {
        final results = <int?>[];
        final action = Debouncer.debounceAsync<int, int>(
          'x',
          (value) async => value,
          duration: _delay,
        );
        unawaited(action(1).then(results.add));
        unawaited(action(2).then(results.add));
        Debouncer.cancel('x');
        clock
          ..flushMicrotasks()
          ..elapse(_delay);
        expect(results, [null, null]);
        expect(Debouncer.count(), 0);
        expect(clock.pendingTimers, isEmpty);
      });
    },
  );

  test('completed async actions cannot be fired or retained by tag', () {
    fakeAsync((clock) {
      final results = <int?>[];
      var calls = 0;
      final action = Debouncer.debounceAsync<int, int>('x', (value) async {
        calls++;
        return value;
      }, duration: _delay);
      unawaited(action(1).then(results.add));
      clock.elapse(_delay);
      unawaited(Debouncer.fireAsync<int, int>('x')(2).then(results.add));
      clock.flushMicrotasks();
      expect(results, [1, null]);
      expect(calls, 1);
      expect(Debouncer.isActive('x'), isFalse);
    });
  });

  test('async user failure propagates with no retained operation', () {
    fakeAsync((clock) {
      final error = StateError('async');
      Object? observed;
      final action = Debouncer.debounceAsync<int, int>(
        'x',
        (_) async => throw error,
        duration: _delay,
      );
      unawaited(
        action(1).then<void>(
          (_) {},
          onError: (Object error) {
            observed = error;
          },
        ),
      );
      clock.elapse(_delay);
      expect(observed, same(error));
      expect(Debouncer.count(), 0);
    });
  });

  test('zero-delay function cancels a pending operation at invocation', () {
    fakeAsync((clock) {
      final invocations = <int>[];
      int? delayedResult = -1;
      int? immediateResult;
      final immediate = Debouncer.debounceAsync<int, int>(
        'x',
        (v) async {
          invocations.add(v);
          return v;
        },
        duration: Duration.zero,
      );
      final delayed = Debouncer.debounceAsync<int, int>(
        'x',
        (v) async {
          invocations.add(v);
          return v;
        },
        duration: _delay,
      );
      unawaited(delayed(1).then((v) => delayedResult = v));
      unawaited(immediate(2).then((v) => immediateResult = v));
      clock
        ..flushMicrotasks()
        ..elapse(_delay);
      expect(delayedResult, isNull);
      expect(immediateResult, 2);
      expect(invocations, [2]);
      expect(Debouncer.count(), 0);
    });
  });

  test('repeated distinct tags leave no global entries or live timers', () {
    fakeAsync((clock) {
      for (var i = 0; i < 2000; i++) {
        Throttler.throttle('t$i', _delay, () {}, immediateCall: false);
        final action = Debouncer.debounceAsync<int, int>(
          'd$i',
          (v) async => v,
          duration: _delay,
        );
        unawaited(action(i));
      }
      expect(Throttler.count(), 2000);
      expect(Debouncer.count(), 2000);
      clock.elapse(_delay * 2);
      expect(Throttler.count(), 0);
      expect(Debouncer.count(), 0);
      expect(clock.pendingTimers, isEmpty);
    });
  });
}
