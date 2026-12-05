import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

const _delay = Duration(milliseconds: 50);

void main() {
  group('Instance Debouncer', () {
    test('rejects negative duration and exposes duration', () {
      expect(
        () => Debouncer(const Duration(milliseconds: -1)),
        throwsArgumentError,
      );
      final d = Debouncer(_delay);
      expect(d.duration, _delay);
      expect(d.isPending, isFalse);
      expect(d.isDisposed, isFalse);
      d.dispose();
    });

    test('delays execution and resets on rapid calls', () {
      fakeAsync((clock) {
        final d = Debouncer(_delay);
        final calls = <int>[];

        d(() => calls.add(1));
        expect(d.isPending, isTrue);
        expect(Debouncer.count(), 0); // isolated from static tag registry

        clock.elapse(const Duration(milliseconds: 30));
        d(() => calls.add(2));
        expect(calls, isEmpty);

        clock.elapse(const Duration(milliseconds: 30));
        expect(calls, isEmpty);
        expect(d.isPending, isTrue);

        clock.elapse(const Duration(milliseconds: 20));
        expect(calls, [2]);
        expect(d.isPending, isFalse);
        expect(clock.pendingTimers, isEmpty);
        d.dispose();
      });
    });

    test('Duration.zero executes synchronously and cancels prior timers', () {
      final d = Debouncer(Duration.zero);
      var runs = 0;
      d(() => runs++);
      expect(runs, 1);
      expect(d.isPending, isFalse);
      d.dispose();
      d(() => runs++);
      expect(runs, 1);
    });

    test('cancelPending cancels timer while keeping instance reusable', () {
      fakeAsync((clock) {
        final d = Debouncer(_delay);
        var runs = 0;

        d(() => runs++);
        expect(d.isPending, isTrue);
        d.cancelPending();
        expect(d.isPending, isFalse);
        expect(d.isDisposed, isFalse);
        expect(clock.pendingTimers, isEmpty);

        clock.elapse(_delay * 2);
        expect(runs, 0);

        d(() => runs++);
        clock.elapse(_delay);
        expect(runs, 1);
        d.dispose();
      });
    });

    test(
      'dispose is idempotent, cancels pending work, and ignores new calls',
      () {
        fakeAsync((clock) {
          final d = Debouncer(_delay);
          var runs = 0;

          d(() => runs++);
          d
            ..dispose()
            ..dispose();
          expect(d.isDisposed, isTrue);
          expect(d.isPending, isFalse);
          expect(clock.pendingTimers, isEmpty);

          d(() => runs++);
          clock.elapse(_delay * 2);
          expect(runs, 0);
        });
      },
    );

    test('reentrant call inside callback schedules a new timer cleanly', () {
      fakeAsync((clock) {
        final d = Debouncer(_delay);
        var runs = 0;
        d(() {
          runs++;
          expect(d.isPending, isFalse);
          if (runs == 1) d(() => runs++);
        });
        clock.elapse(_delay);
        expect(runs, 1);
        expect(d.isPending, isTrue);
        clock.elapse(_delay);
        expect(runs, 2);
        expect(d.isPending, isFalse);
        d.dispose();
      });
    });

    test('static cancelAll does not affect owner-scoped instances', () {
      fakeAsync((clock) {
        final d = Debouncer(_delay);
        var ran = false;
        d(() => ran = true);
        Debouncer.cancelAll();
        expect(d.isPending, isTrue);
        clock.elapse(_delay);
        expect(ran, isTrue);
        d.dispose();
      });
    });
  });

  group('Instance Throttler', () {
    test('rejects negative duration and exposes duration', () {
      expect(
        () => Throttler(const Duration(milliseconds: -1)),
        throwsArgumentError,
      );
      final t = Throttler(_delay);
      expect(t.duration, _delay);
      expect(t.isPending, isFalse);
      expect(t.isDisposed, isFalse);
      t.dispose();
    });

    test(
      'leading edge default with trailing coalescing and interval spacing',
      () {
        fakeAsync((clock) {
          final t = Throttler(_delay);
          final calls = <int>[];

          t(() => calls.add(1));
          expect(calls, [1]);
          expect(t.isPending, isTrue);
          expect(Throttler.count(), 0); // isolated from static tag registry

          t(() => calls.add(2));
          t(() => calls.add(3));
          expect(calls, [1]);

          clock.elapse(_delay);
          expect(calls, [1, 3]);
          expect(t.isPending, isTrue);

          // Cooldown interval elapses with nothing queued.
          clock.elapse(_delay);
          expect(t.isPending, isFalse);
          expect(clock.pendingTimers, isEmpty);

          // Next call runs immediately again.
          t(() => calls.add(4));
          expect(calls, [1, 3, 4]);
          t.dispose();
        });
      },
    );

    test('immediateCall constructor default and per-call override', () {
      fakeAsync((clock) {
        final t = Throttler(_delay, immediateCall: false);
        final calls = <String>[];

        t(() => calls.add('trailing'));
        expect(calls, isEmpty);
        expect(t.isPending, isTrue);

        clock.elapse(_delay * 2);
        expect(calls, ['trailing']);
        expect(t.isPending, isFalse);

        // Per-call override to immediate.
        t(() => calls.add('immediate'), immediateCall: true);
        expect(calls, ['trailing', 'immediate']);
        t.dispose();
      });
    });

    test('cancelPending cancels interval while keeping instance reusable', () {
      fakeAsync((clock) {
        final t = Throttler(_delay, immediateCall: false);
        var runs = 0;

        t(() => runs++);
        expect(t.isPending, isTrue);
        t.cancelPending();
        expect(t.isPending, isFalse);
        expect(t.isDisposed, isFalse);
        expect(clock.pendingTimers, isEmpty);

        clock.elapse(_delay * 2);
        expect(runs, 0);

        t(() => runs++, immediateCall: true);
        expect(runs, 1);
        t.dispose();
      });
    });

    test('dispose is idempotent, cancels timers, and ignores future calls', () {
      fakeAsync((clock) {
        final t = Throttler(_delay);
        var runs = 0;

        t(() => runs++);
        t(() => runs++);
        t
          ..dispose()
          ..dispose();
        expect(t.isDisposed, isTrue);
        expect(t.isPending, isFalse);
        expect(clock.pendingTimers, isEmpty);

        t(() => runs++);
        clock.elapse(_delay * 2);
        expect(runs, 1);
      });
    });

    test('self-dispose and leading errors leave no leaked timers', () {
      fakeAsync((clock) {
        final selfDisposer = Throttler(_delay);
        selfDisposer(selfDisposer.dispose);
        expect(selfDisposer.isDisposed, isTrue);
        expect(selfDisposer.isPending, isFalse);
        expect(clock.pendingTimers, isEmpty);

        final throwing = Throttler(_delay);
        expect(
          () => throwing(() => throw StateError('boom')),
          throwsStateError,
        );
        expect(throwing.isPending, isFalse);
        expect(clock.pendingTimers, isEmpty);
        throwing.dispose();
      });
    });

    test('reentrant call inside leading callback queues for trailing edge', () {
      fakeAsync((clock) {
        final t = Throttler(_delay);
        final calls = <String>[];
        t(() {
          calls.add('leading');
          t(() => calls.add('reentrant'));
        });
        expect(calls, ['leading']);
        clock.elapse(_delay);
        expect(calls, ['leading', 'reentrant']);
        clock.elapse(_delay);
        expect(t.isPending, isFalse);
        t.dispose();
      });
    });

    test('static cancelAll does not affect owner-scoped instances', () {
      fakeAsync((clock) {
        final t = Throttler(_delay, immediateCall: false);
        var ran = false;
        t(() => ran = true);
        Throttler.cancelAll();
        expect(t.isPending, isTrue);
        clock.elapse(_delay);
        expect(ran, isTrue);
        t.dispose();
      });
    });
  });

  group('Debouncer cross-zone microtask coalescing', () {
    tearDown(Debouncer.cancelAll);

    test(
      'instance Debouncer executes and routes errors in the latest caller Zone',
      () async {
        final d = Debouncer(const Duration(milliseconds: 15));
        addTearDown(d.dispose);

        final zA = Zone.current.fork(zoneValues: {#tag: 'A'});
        final zB = Zone.current.fork(zoneValues: {#tag: 'B'});

        final ranIn = <Object?>[];
        final done = Completer<void>();
        zA.run(() => d(() => ranIn.add(Zone.current[#tag])));
        zB
          ..run(() => d(() => ranIn.add(Zone.current[#tag])))
          ..run(
            () => d(() {
              ranIn.add(Zone.current[#tag]);
              if (!done.isCompleted) done.complete();
            }),
          );
        await done.future.timeout(const Duration(seconds: 2));
        expect(ranIn, ['B']);

        // Uncaught error routing must go to latest caller's Zone (zB), not zA.
        final errorsA = <Object>[];
        final errorsB = <Object>[];
        final errDone = Completer<void>();
        final errZoneA = Zone.current.fork(
          specification: ZoneSpecification(
            handleUncaughtError: (_, _, _, err, _) => errorsA.add(err),
          ),
        );
        final errZoneB = Zone.current.fork(
          specification: ZoneSpecification(
            handleUncaughtError: (_, _, _, err, _) {
              errorsB.add(err);
              if (!errDone.isCompleted) errDone.complete();
            },
          ),
        );
        errZoneA.run(() => d(() => throw StateError('from-A')));
        errZoneB
          ..run(() => d(() => throw StateError('from-B-1')))
          ..run(() => d(() => throw StateError('from-B-2')));
        await errDone.future.timeout(const Duration(seconds: 2));
        expect(errorsA, isEmpty);
        expect(errorsB, hasLength(1));
        expect(errorsB.single.toString(), contains('from-B-2'));
      },
    );

    test(
      'static Debouncer.debounce executes and routes errors in the latest '
      'caller Zone',
      () async {
        const tag = 'cross-zone-static';
        const dur = Duration(milliseconds: 15);
        final zA = Zone.current.fork(zoneValues: {#tag: 'A'});
        final zB = Zone.current.fork(zoneValues: {#tag: 'B'});

        final ranIn = <Object?>[];
        final done = Completer<void>();
        zA.run(
          () => Debouncer.debounce(tag, dur, () {
            ranIn.add(Zone.current[#tag]);
          }),
        );
        zB
          ..run(
            () => Debouncer.debounce(tag, dur, () {
              ranIn.add(Zone.current[#tag]);
            }),
          )
          ..run(
            () => Debouncer.debounce(tag, dur, () {
              ranIn.add(Zone.current[#tag]);
              if (!done.isCompleted) done.complete();
            }),
          );
        await done.future.timeout(const Duration(seconds: 2));
        expect(ranIn, ['B']);

        // Uncaught error routing must go to latest caller's Zone (zB), not zA.
        final errorsA = <Object>[];
        final errorsB = <Object>[];
        final errDone = Completer<void>();
        final errZoneA = Zone.current.fork(
          specification: ZoneSpecification(
            handleUncaughtError: (_, _, _, err, _) => errorsA.add(err),
          ),
        );
        final errZoneB = Zone.current.fork(
          specification: ZoneSpecification(
            handleUncaughtError: (_, _, _, err, _) {
              errorsB.add(err);
              if (!errDone.isCompleted) errDone.complete();
            },
          ),
        );
        errZoneA.run(
          () => Debouncer.debounce(tag, dur, () => throw StateError('s-A')),
        );
        errZoneB
          ..run(
            () => Debouncer.debounce(tag, dur, () => throw StateError('s-B1')),
          )
          ..run(
            () => Debouncer.debounce(tag, dur, () => throw StateError('s-B2')),
          );
        await errDone.future.timeout(const Duration(seconds: 2));
        expect(errorsA, isEmpty);
        expect(errorsB, hasLength(1));
        expect(errorsB.single.toString(), contains('s-B2'));
      },
    );
  });
}
