import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Action extends BaseEvent<void> {
  _Action(this.action, {this.limit, this.policy});
  final FutureOr<Object?> Function() action;
  final Duration? limit;
  final RetryPolicy? policy;
  @override
  Duration? get timeout => limit;
  @override
  RetryPolicy? get retryPolicy => policy;
  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => action();
}

void Function() _timerTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;

class _DirectManager extends EventManager<void> {
  _DirectManager({super.turnScheduler, super.batchStopwatch, super.logger});
  FutureOr<void> execute(_Action event) => processEvent(event);
}

void main() {
  test(
    'timeout resolves logically while sequential capacity stays occupied',
    () {
      fakeAsync((clock) {
        final manager = EventManager<void>(
          turnScheduler: _timerTurn,
          batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
          logger: EventLogger<void>()..isEnabled = false,
        );
        final physical = Completer<Object?>();
        var logicalDone = false;
        var following = false;
        unawaited(
          Future<Object?>.value(
            manager.addEventToQueue(
              _Action(
                () => physical.future,
                limit: const Duration(milliseconds: 2),
              ),
            ),
          ).then((value) {
            expect(value, isNull);
            logicalDone = true;
          }),
        );
        unawaited(
          Future<Object?>.value(
            manager.addEventToQueue(
              _Action(() {
                following = true;
                return null;
              }),
            ),
          ),
        );
        clock.elapse(const Duration(milliseconds: 3));
        expect(logicalDone, isTrue);
        expect(following, isFalse);
        expect(manager.activeEventCount, 1);
        expect(manager.physicalActionCount, 1);
        physical.complete('late');
        clock
          ..flushMicrotasks()
          ..elapse(Duration.zero);
        expect(following, isTrue);
        expect(manager.physicalActionCount, 0);
        manager.dispose();
        clock.flushMicrotasks();
      });
    },
  );

  test('timeout cannot bypass a concurrent physical capacity limit', () {
    fakeAsync((clock) {
      final manager = EventManager<void>(
        mode: const Concurrent(maxConcurrency: 2),
        turnScheduler: _timerTurn,
        batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
        logger: EventLogger<void>()..isEnabled = false,
      );
      final first = Completer<Object?>();
      final second = Completer<Object?>();
      var third = false;
      unawaited(
        Future<Object?>.value(
          manager.addEventToQueue(
            _Action(() => first.future, limit: const Duration(milliseconds: 2)),
          ),
        ),
      );
      unawaited(
        Future<Object?>.value(
          manager.addEventToQueue(_Action(() => second.future)),
        ),
      );
      unawaited(
        Future<Object?>.value(
          manager.addEventToQueue(
            _Action(() {
              third = true;
              return null;
            }),
          ),
        ),
      );
      clock.elapse(const Duration(milliseconds: 3));
      expect(third, isFalse);
      expect(manager.physicalActionCount, 2);
      first.complete(null);
      clock
        ..flushMicrotasks()
        ..elapse(Duration.zero);
      expect(third, isTrue);
      second.complete(null);
      clock.flushMicrotasks();
      manager.dispose();
      clock.flushMicrotasks();
    });
  });

  test('cancelled action late failure is observed without reopening state', () {
    fakeAsync((clock) {
      final manager = EventManager<void>(
        turnScheduler: _timerTurn,
        batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
        logger: EventLogger<void>()..isEnabled = false,
      );
      final physical = Completer<Object?>();
      final event = _Action(() => physical.future);
      var logicalDone = false;
      unawaited(
        Future<Object?>.value(manager.addEventToQueue(event)).then((_) {
          logicalDone = true;
        }),
      );
      event.cancel();
      clock.flushMicrotasks();
      expect(logicalDone, isTrue);
      expect(manager.physicalActionCount, 1);
      physical.completeError(StateError('late failure'));
      clock.flushMicrotasks();
      expect(event.isCancelled, isTrue);
      expect(manager.physicalActionCount, 0);
      expect(manager.activeEventCount, 0);
      manager.dispose();
      clock.flushMicrotasks();
    });
  });

  for (final asynchronousFirst in [false, true]) {
    test(
      'retry retains physical capacity after cancellation ($asynchronousFirst)',
      () {
        fakeAsync((clock) {
          final manager = EventManager<void>(
            turnScheduler: _timerTurn,
            batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
            logger: EventLogger<void>()..isEnabled = false,
          );
          final physical = Completer<Object?>();
          var attempts = 0;
          var following = false;
          final event = _Action(
            () {
              if (attempts++ == 0) {
                if (asynchronousFirst) {
                  return Future<Object?>.error(StateError('first'));
                }
                throw StateError('first');
              }
              return physical.future;
            },
            policy: const RetryPolicy(
              maxAttempts: 1,
              backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
            ),
          );
          unawaited(Future<Object?>.value(manager.addEventToQueue(event)));
          unawaited(
            Future<Object?>.value(
              manager.addEventToQueue(
                _Action(() {
                  following = true;
                  return null;
                }),
              ),
            ),
          );
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 2));
          expect(attempts, 2);
          event.cancel();
          clock
            ..flushMicrotasks()
            ..elapse(Duration.zero);
          expect(following, isFalse);
          expect(manager.physicalActionCount, 1);
          physical.complete(null);
          clock
            ..flushMicrotasks()
            ..elapse(Duration.zero);
          expect(following, isTrue);
          manager.dispose();
          clock.flushMicrotasks();
        });
      },
    );
  }

  test(
    'awaitable disposal waits for stream cleanup and physical settlement',
    () {
      fakeAsync((clock) {
        final cancelled = Completer<void>();
        final source = StreamController<_Action>(
          onCancel: () => cancelled.future,
        );
        final manager = EventManager<void>(
          turnScheduler: _timerTurn,
          batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
          logger: EventLogger<void>()..isEnabled = false,
        )..addEventStream(source.stream);
        final physical = Completer<Object?>();
        unawaited(
          Future<Object?>.value(
            manager.addEventToQueue(_Action(() => physical.future)),
          ),
        );
        var done = false;
        final disposal = manager.disposeAsync();
        unawaited(
          disposal.then((_) {
            done = true;
          }),
        );
        expect(identical(disposal, manager.disposeAsync()), isTrue);
        expect(manager.isDisposed, isTrue);
        clock.flushMicrotasks();
        expect(done, isFalse);
        physical.complete(null);
        clock.flushMicrotasks();
        expect(done, isFalse);
        cancelled.complete();
        clock.flushMicrotasks();
        expect(done, isTrue);
        expect(manager.physicalActionCount, 0);
        expect(manager.activeEventCount, 0);
        unawaited(source.close());
        clock.flushMicrotasks();
      });
    },
  );

  test(
    'async disposal after sync disposal includes directly executed actions',
    () {
      fakeAsync((clock) {
        final manager = _DirectManager(
          turnScheduler: _timerTurn,
          batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
          logger: EventLogger<void>()..isEnabled = false,
        );
        final physical = Completer<Object?>();
        unawaited(
          Future<void>.value(manager.execute(_Action(() => physical.future))),
        );
        expect(manager.physicalActionCount, 1);
        manager.dispose();
        var done = false;
        unawaited(
          manager.disposeAsync().then((_) {
            done = true;
          }),
        );
        clock.flushMicrotasks();
        expect(done, isFalse);
        physical.completeError(StateError('late direct failure'));
        clock.flushMicrotasks();
        expect(done, isTrue);
        expect(manager.physicalActionCount, 0);
      });
    },
  );

  test(
    'awaitable disposal reports asynchronous stream cancellation failure',
    () {
      fakeAsync((clock) {
        final error = StateError('stream cancellation');
        final source = StreamController<_Action>(
          onCancel: () => Future<void>.error(error),
        );
        final manager = EventManager<void>(
          turnScheduler: _timerTurn,
          batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
          logger: EventLogger<void>()..isEnabled = false,
        )..addEventStream(source.stream);
        Object? reported;
        unawaited(
          manager.disposeAsync().then<void>(
            (_) {},
            onError: (Object failure) {
              reported = failure;
            },
          ),
        );
        clock.flushMicrotasks();
        expect(reported, same(error));
        expect(manager.isDisposed, isTrue);
        unawaited(source.close());
        clock.flushMicrotasks();
      });
    },
  );
  test(
    'direct timeout remains prompt while disposal waits for physical work',
    () {
      fakeAsync((clock) {
        final manager = _DirectManager(
          turnScheduler: _timerTurn,
          batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
          logger: EventLogger<void>()..isEnabled = false,
        );
        final physical = Completer<Object?>();
        var logicalDone = false;
        unawaited(
          Future<void>.value(
            manager.execute(
              _Action(
                () => physical.future,
                limit: const Duration(milliseconds: 2),
              ),
            ),
          ).then((_) {
            logicalDone = true;
          }),
        );
        clock.elapse(const Duration(milliseconds: 3));
        expect(logicalDone, isTrue);
        expect(manager.physicalActionCount, 1);
        var disposed = false;
        unawaited(
          manager.disposeAsync().then((_) {
            disposed = true;
          }),
        );
        clock.flushMicrotasks();
        expect(disposed, isFalse);
        physical.complete(null);
        clock.flushMicrotasks();
        expect(disposed, isTrue);
      });
    },
  );
}
