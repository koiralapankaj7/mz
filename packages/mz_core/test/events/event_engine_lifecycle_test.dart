import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Event extends BaseEvent<void> {
  _Event(this.action, {super.token, this.policy});

  final FutureOr<Object?> Function() action;
  final RetryPolicy? policy;

  @override
  RetryPolicy? get retryPolicy => policy;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => action();
}

void Function() _timerTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;

EventManager<void> _manager({int batchSize = 50, FakeAsync? clock}) {
  final logger = EventLogger<void>()..isEnabled = false;
  final manager = EventManager<void>(
    logger: logger,
    maxBatchSize: batchSize,
    turnScheduler: clock == null ? null : _timerTurn,
    batchStopwatch: clock?.getClock(DateTime.utc(2026)).stopwatch(),
  );
  addTearDown(() {
    manager.dispose();
    logger.dispose();
  });
  return manager;
}

// The state/count assertions below observe synchronous queue probes;
// retain any asynchronous results without discarding them.
void _submit(EventManager<void> manager, _Event event) {
  unawaited(Future<Object?>.value(manager.addEventToQueue(event)));
}

void main() {
  test('batch boundaries yield to other event-loop work', () {
    fakeAsync((async) {
      final manager = _manager(batchSize: 1, clock: async)..pauseEvents();
      final order = <String>[];
      for (final name in ['first', 'second', 'third']) {
        _submit(manager, _Event(() => order.add(name)));
      }
      Timer.run(() => order.add('other'));
      manager.resumeEvents();
      expect(order, ['first']);
      async.elapse(Duration.zero);
      expect(order, ['first', 'other', 'second', 'third']);
      expect(manager.activeEventCount, 0);
    });
  });

  test('shared token resumes both managers without replacing its observer', () {
    final token = EventToken()..pause();
    var observed = 0;
    void observer() => observed++;
    token.addStateListener(observer);
    final first = _manager();
    final second = _manager();
    var calls = 0;
    _submit(first, _Event(() => calls++, token: token));
    _submit(second, _Event(() => calls++, token: token));
    token.resume();
    expect(calls, 2);
    expect(observed, 1);
    expect(token.stateListenerCount, 1);
    token.removeStateListener(observer);
    expect(token.stateListenerCount, 0);
  });

  test('disposing one manager preserves another shared-token owner', () {
    final token = EventToken()..pause();
    final first = _manager();
    final second = _manager();
    var calls = 0;
    _submit(first, _Event(() => calls++, token: token));
    _submit(second, _Event(() => calls++, token: token));
    first.dispose();
    token.resume();
    expect(calls, 1);
    expect(second.queueLength, 0);
    expect(token.stateListenerCount, 0);
  });

  test('direct queued cancellation releases its token registration', () async {
    final manager = _manager()..pauseEvents();
    final token = EventToken();
    final event = _Event(() => fail('cancelled event ran'), token: token);
    final result = manager.addEventToQueue(event);
    event.cancel();
    expect(manager.queueLength, 0);
    expect(token.stateListenerCount, 0);
    expect(await result, isNull);
  });

  test('a resumed event starts while another one runs', () async {
    final manager = EventManager<void>(mode: const Concurrent());
    addTearDown(manager.dispose);
    unawaited(
      Future<Object?>.value(
        manager.addEventToQueue(_Event(() => Completer<void>().future)),
      ),
    );
    final event = _Event(() => 1)..pause();
    final result = manager.addEventToQueue(event);
    await Future<void>.delayed(Duration.zero);
    event.resume();
    expect(await result, 1);
  });

  test('clear preserves work admitted by cancellation callbacks', () async {
    final manager = _manager()..pauseEvents();
    var calls = 0;
    final event = _Event(() => fail('cleared event ran'))
      ..listen(onCancel: (_) => manager.addEventToQueue(_Event(() => ++calls)));
    final result = manager.addEventToQueue(event);
    manager.clearEvents();
    expect(await result, isNull);
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    expect(manager.queueLength, 0);
  });

  test(
    'dispose suppresses late active completion and new admissions',
    () async {
      final manager = _manager();
      final source = Completer<Object?>();
      final token = EventToken();
      var done = 0;
      final event = _Event(() => source.future, token: token);
      final result = manager.addEventToQueue(event, onDone: (_, _) => done++);
      expect(manager.activeEventCount, 1);
      manager.dispose();
      expect(await result, isNull);
      expect(token.stateListenerCount, 0);
      expect(manager.activeEventCount, 0);
      expect(manager.physicalActionCount, 1);
      source.complete(42);
      await Future<void>.delayed(Duration.zero);
      expect(done, 0);
      expect(event.state, isA<EventCancel>());
      expect(manager.physicalActionCount, 0);
      expect(
        manager.addEventToQueue(_Event(() => fail('disposed admission'))),
        isNull,
      );
    },
  );

  test('dispose during start prevents the action', () async {
    final manager = _manager();
    final event = _Event(() => fail('disposed start ran'))
      ..listen(onStart: manager.dispose);
    expect(await manager.addEventToQueue(event), isNull);
    expect(event.state, isA<EventCancel>());
  });

  test('retry owns the sequential slot and disposal cancels its timer', () {
    fakeAsync((async) {
      final manager = _manager(clock: async);
      var attempts = 0;
      var following = 0;
      const policy = RetryPolicy(
        maxAttempts: 2,
        backoff: RetryBackoff.constant(Duration(milliseconds: 50)),
      );
      _submit(
        manager,
        _Event(() {
          attempts++;
          throw StateError('retry');
        }, policy: policy),
      );
      _submit(manager, _Event(() => following++));
      expect(manager.activeEventCount, 1);
      async.elapse(const Duration(milliseconds: 50));
      expect(attempts, 2);
      expect(following, 0);
      manager.dispose();
      async
        ..flushMicrotasks()
        ..elapse(const Duration(seconds: 1));
      expect(attempts, 2);
      expect(following, 0);
      expect(manager.activeEventCount, 0);
    });
  });

  test('instant completion does not unregister a queued token owner', () {
    final manager = _manager()..pauseEvents();
    final token = EventToken();
    final queued = _Event(() => fail('cancelled queue ran'), token: token);
    _submit(manager, queued);
    unawaited(
      Future<void>.value(manager.processEvent(_Event(() => 1, token: token))),
    );
    expect(token.stateListenerCount, 1);
    token.cancel();
    expect(manager.queueLength, 0);
    expect(queued.state, isA<EventCancel>());
    expect(token.stateListenerCount, 0);
  });

  test('throwing token observer cannot strand manager registrations', () async {
    final token = EventToken();
    final failure = StateError('observer');
    token.addStateListener(() => throw failure);
    final first = _manager()..pauseEvents();
    final second = _manager()..pauseEvents();
    final firstResult = first.addEventToQueue(_Event(() => 1, token: token));
    final secondResult = second.addEventToQueue(_Event(() => 2, token: token));
    expect(token.cancel, throwsA(same(failure)));
    expect(await firstResult, isNull);
    expect(await secondResult, isNull);
    expect(first.queueLength, 0);
    expect(second.queueLength, 0);
    expect(token.stateListenerCount, 0);
  });

  test(
    'throwing event observer cannot prevent direct cancellation cleanup',
    () async {
      final manager = _manager()..pauseEvents();
      final token = EventToken();
      final failure = StateError('cancel observer');
      final event = _Event(() => 1, token: token)
        ..listen(onCancel: (_) => throw failure);
      final result = manager.addEventToQueue(event);
      expect(event.cancel, throwsA(same(failure)));
      expect(await result, isNull);
      expect(manager.queueLength, 0);
      expect(token.stateListenerCount, 0);
    },
  );

  test('dispose completes all ownership cleanup before rethrowing', () async {
    final manager = _manager()..pauseEvents();
    final token = EventToken();
    final failure = StateError('cancel observer');
    final event = _Event(() => 1, token: token)
      ..listen(onCancel: (_) => throw failure);
    final first = manager.addEventToQueue(event);
    final second = manager.addEventToQueue(_Event(() => 2, token: token));
    expect(manager.dispose, throwsA(same(failure)));
    expect(await first, isNull);
    expect(await second, isNull);
    expect(manager.queueLength, 0);
    expect(token.stateListenerCount, 0);
    expect(manager.dispose, returnsNormally);
  });

  test('invalid execution bounds are rejected eagerly', () {
    expect(() => EventManager<void>(maxBatchSize: 0), throwsArgumentError);
    expect(() => EventManager<void>(maxQueueSize: 0), throwsArgumentError);
    expect(
      () => EventManager<void>(frameBudget: Duration.zero),
      throwsArgumentError,
    );
    expect(
      () => EventManager<void>(mode: const Concurrent(maxConcurrency: 0)),
      throwsArgumentError,
    );
    expect(
      () => EventManager<void>(
        mode: const RateLimited(limit: 0, window: Duration(seconds: 1)),
      ),
      throwsArgumentError,
    );
  });
}
