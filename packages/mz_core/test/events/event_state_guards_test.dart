import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Event extends BaseEvent<void> {
  _Event(this.action, {this.policy, this.attemptTimeout, super.token});

  final FutureOr<Object?> Function(_Event event) action;
  final RetryPolicy? policy;
  final Duration? attemptTimeout;

  @override
  RetryPolicy? get retryPolicy => policy;

  @override
  Duration? get timeout => attemptTimeout;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => action(this);
}

EventManager<void> _manager() {
  final logger = EventLogger<void>()..isEnabled = false;
  final manager = EventManager<void>(logger: logger);
  addTearDown(() {
    manager.dispose();
    logger.dispose();
  });
  return manager;
}

const _retryOnce = RetryPolicy(
  maxAttempts: 1,
  backoff: RetryBackoff.constant(Duration(seconds: 1)),
);

void main() {
  group('reportProgress', () {
    test('cannot reopen a cancelled event', () {
      fakeAsync((async) {
        final manager = _manager();
        final gate = Completer<Object?>();
        final event = _Event((_) => gate.future);
        unawaited(Future.value(manager.addEventToQueue(event)));
        async.flushMicrotasks();
        expect(event.state, isA<EventStart>());

        event
          ..cancel(retriable: false)
          ..reportProgress(0.5, message: 'late');

        expect(event.state, isA<EventCancel>());
        expect(event.isUsed, isTrue);
        expect(event.canRetry, isFalse);
        gate.complete();
        async.flushMicrotasks();
      });
    });

    test('is ignored before the event starts', () {
      final event = _Event((_) => null)..reportProgress(0.5);
      expect(event.state, isNull);
    });

    test('is published while the event runs', () {
      fakeAsync((async) {
        final manager = _manager();
        final gate = Completer<Object?>();
        final event = _Event((self) {
          self.reportProgress(0.25);
          return gate.future;
        });
        unawaited(Future.value(manager.addEventToQueue(event)));
        async.flushMicrotasks();
        expect(event.state, isA<EventProgress>());
        event.reportProgress(0.75);
        expect((event.state! as EventProgress).value, 0.75);
        gate.complete('done');
        async.flushMicrotasks();
        expect(event.state, isA<EventComplete>());
      });
    });
  });

  group('running state', () {
    test('pause has no effect while the event reports progress', () {
      fakeAsync((async) {
        final manager = _manager();
        final gate = Completer<Object?>();
        final event = _Event((self) {
          self.reportProgress(0.5);
          return gate.future;
        });
        unawaited(Future.value(manager.addEventToQueue(event)));
        async.flushMicrotasks();

        event.pause();

        expect(event.state, isA<EventProgress>());
        expect(event.isPaused, isFalse);
        expect(event.state!.isRunning, isTrue);
        gate.complete('done');
        async.flushMicrotasks();
        expect(event.state, isA<EventComplete>());
      });
    });

    test('canRetry is false while progress is reported', () {
      fakeAsync((async) {
        final manager = _manager();
        final gate = Completer<Object?>();
        final event = _Event((self) {
          self.reportProgress(0.5);
          return gate.future;
        });
        unawaited(Future.value(manager.addEventToQueue(event)));
        async.flushMicrotasks();

        expect(event.canRetry, isFalse);
        gate.complete();
        async.flushMicrotasks();
        expect(event.canRetry, isTrue);
      });
    });

    test('canRetry is false during a retry wait', () {
      fakeAsync((async) {
        final manager = _manager();
        var calls = 0;
        final event = _Event((_) {
          if (++calls == 1) throw StateError('first attempt');
          return calls;
        }, policy: _retryOnce);
        unawaited(Future.value(manager.addEventToQueue(event)));
        async.flushMicrotasks();

        expect(event.state, isA<EventRetry>());
        expect(event.canRetry, isFalse);
        async.elapse(const Duration(seconds: 1));
        expect(event.state, isA<EventComplete>());
        expect(event.canRetry, isTrue);
      });
    });

    test('canRetry stays true for an event paused before admission', () {
      final event = _Event((_) => 1)..pause();
      expect(event.canRetry, isTrue);
    });

    test('an event paused before admission is queued and held', () {
      final manager = _manager();
      var calls = 0;
      final event = _Event((_) => ++calls)..pause();
      final states = <String?>[];
      event.stateController.addListener((state) => states.add(state?.name));
      unawaited(Future<Object?>.value(manager.addEventToQueue(event)));
      expect(manager.queueLength, 1);
      expect(event.state, isA<EventPause>());
      expect(calls, 0);
      event.resume();
      expect(calls, 1);
      expect(event.state, isA<EventComplete>());
      expect(states, [
        EventQueue.key,
        EventPause.key,
        EventQueue.key,
        EventStart.key,
        EventComplete.key,
      ]);
    });

    test('resuming an event that was never admitted clears its pause', () {
      final event = _Event((_) => 1)
        ..pause()
        ..resume();
      expect(event.state, isNull);
      expect(event.canRetry, isTrue);
    });
  });

  group('retry wait', () {
    test('event pause holds the retry until resume', () {
      fakeAsync((async) {
        final manager = _manager();
        var calls = 0;
        final event = _Event((_) {
          if (++calls == 1) throw StateError('first attempt');
          return calls;
        }, policy: _retryOnce);
        Object? result;
        unawaited(
          Future.value(manager.addEventToQueue(event)).then((v) => result = v),
        );
        async.flushMicrotasks();
        expect(event.state, isA<EventRetry>());

        event.pause();
        async.elapse(const Duration(seconds: 5));
        expect(calls, 1);
        expect(event.state, isA<EventPause>());
        expect(result, isNull);

        event.resume();
        async.elapse(Duration.zero);
        expect(calls, 2);
        expect(result, 2);
        expect(event.state, isA<EventComplete>());
        expect(manager.ownedAdmissionCount, 0);
      });
    });

    test('token pause holds the retry until resume', () {
      fakeAsync((async) {
        final manager = _manager();
        final token = EventToken();
        var calls = 0;
        final event = _Event(
          (_) {
            if (++calls == 1) throw StateError('first attempt');
            return calls;
          },
          policy: _retryOnce,
          token: token,
        );
        unawaited(Future.value(manager.addEventToQueue(event)));
        async.flushMicrotasks();

        token.pause();
        async.elapse(const Duration(seconds: 5));
        expect(calls, 1);

        token.resume();
        async.elapse(Duration.zero);
        expect(calls, 2);
        expect(event.state, isA<EventComplete>());
      });
    });

    test('resuming before the wait elapses keeps the original delay', () {
      fakeAsync((async) {
        final manager = _manager();
        var calls = 0;
        final event = _Event((_) {
          if (++calls == 1) throw StateError('first attempt');
          return calls;
        }, policy: _retryOnce);
        unawaited(Future.value(manager.addEventToQueue(event)));
        async.flushMicrotasks();

        event
          ..pause()
          ..resume();
        async.elapse(const Duration(milliseconds: 500));
        expect(calls, 1);
        async.elapse(const Duration(milliseconds: 500));
        expect(calls, 2);
      });
    });

    test('cancelling a held retry releases the admission', () {
      fakeAsync((async) {
        final manager = _manager();
        var calls = 0;
        final event = _Event((_) {
          if (++calls == 1) throw StateError('first attempt');
          return calls;
        }, policy: _retryOnce);
        unawaited(Future.value(manager.addEventToQueue(event)));
        async.flushMicrotasks();

        event.pause();
        async.elapse(const Duration(seconds: 2));
        event.cancel();
        async.elapse(const Duration(seconds: 2));
        expect(calls, 1);
        expect(event.state, isA<EventCancel>());
        expect(manager.ownedAdmissionCount, 0);
      });
    });
  });

  group('documented behaviour', () {
    test('timeout cancels the attempt without consulting the retry policy', () {
      fakeAsync((async) {
        final manager = _manager();
        var calls = 0;
        var consulted = false;
        final event = _Event(
          (_) {
            calls++;
            return Completer<Object?>().future;
          },
          attemptTimeout: const Duration(seconds: 1),
          policy: RetryPolicy(
            maxAttempts: 3,
            backoff: const RetryBackoff.constant(Duration.zero),
            retryIf: (error) {
              consulted = true;
              return true;
            },
          ),
        );
        unawaited(Future.value(manager.addEventToQueue(event)));
        async.elapse(const Duration(seconds: 5));

        expect(calls, 1);
        expect(consulted, isFalse);
        expect(event.state, isA<EventCancel>());
        expect((event.state! as EventCancel).retriable, isTrue);
      });
    });

    test('a retriable token cancellation keeps the token cancelled', () {
      final manager = _manager();
      final token = EventToken()..cancel();
      var calls = 0;
      final event = _Event((_) => ++calls, token: token);
      expect(manager.addEventToQueue(event), isNull);
      expect(calls, 0);
      expect(event.state, isA<EventCancel>());

      final fresh = _Event((_) => ++calls, token: EventToken());
      expect(manager.addEventToQueue(fresh), 1);
    });
  });

  group('listen', () {
    test('state is EventComplete inside onDone', () async {
      final manager = _manager();
      final seen = <EventState?>[];
      final sync = _Event((_) => 1);
      final async = _Event((_) async => 2);
      for (final event in [sync, async]) {
        event.listen(onDone: (_) => seen.add(event.state));
      }
      expect(manager.addEventToQueue(sync), 1);
      await manager.addEventToQueue(async);
      // Reuse after completion publishes a fresh completion too.
      sync.listen(onDone: (_) => seen.add(sync.state));
      expect(manager.addEventToQueue(sync), 1);
      expect(seen, hasLength(3));
      expect(seen, everyElement(isA<EventComplete>()));
    });
  });

  test('listen settles once when its callback re-adds the event elsewhere', () {
    final first = _manager();
    final second = _manager();
    final event = _Event((_) => 'done');
    final calls = <String>[];
    event.listen(
      onQueue: () => calls.add('queue'),
      onDone: (data) {
        calls.add('done $data');
        unawaited(Future<Object?>.value(second.addEventToQueue(event)));
      },
    );
    unawaited(Future<Object?>.value(first.addEventToQueue(event)));
    expect(calls, ['queue', 'done done']);
    expect(event.state, isA<EventComplete>());
  });

  test('a cancel listener that clears the queue keeps one terminal state', () {
    final manager = _manager()..pauseEvents();
    final event = _Event((_) => 1);
    final terminals = <Object?>[];
    event.stateController.addListener((state) {
      if (state case EventCancel(:final reason)) terminals.add(reason);
    });
    event.listen(onCancel: (_) => manager.clearEvents());
    unawaited(Future<Object?>.value(manager.addEventToQueue(event)));
    event.cancel(reason: 'user');
    expect(terminals, ['user']);
    expect(manager.queueLength, 0);
    expect(manager.ownedAdmissionCount, 0);
  });
}
