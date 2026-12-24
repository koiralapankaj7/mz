import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_ownership.dart';
import 'package:mz_core/src/events/event_state_store.dart';
import 'package:test/test.dart';

class _FnEvent extends BaseEvent<void> {
  _FnEvent(
    this._action, {
    super.debugKey,
    this.eventPriority = 0,
    this.eventTimeout,
    this.eventRetryPolicy,
    this.onTimeout,
    this.onRetryPolicy,
    this.onBuildError,
  });

  final FutureOr<Object?> Function() _action;
  final int eventPriority;
  final Duration? eventTimeout;
  final RetryPolicy? eventRetryPolicy;
  final Duration? Function()? onTimeout;
  final RetryPolicy? Function()? onRetryPolicy;
  final BaseError? Function(
    Object error,
    StackTrace? stackTrace,
    EventManager<void> manager,
  )?
  onBuildError;

  @override
  int get priority => eventPriority;

  @override
  Duration? get timeout => onTimeout != null ? onTimeout!() : eventTimeout;

  @override
  RetryPolicy? get retryPolicy =>
      onRetryPolicy != null ? onRetryPolicy!() : eventRetryPolicy;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => _action();

  @override
  BaseError buildError(
    Object error,
    StackTrace? stackTrace,
    EventManager<void> manager,
  ) =>
      onBuildError?.call(error, stackTrace, manager) ??
      super.buildError(error, stackTrace, manager);
}

class _UndoEdit extends UndoableEvent<void> {
  _UndoEdit(this._action, this._undo, {this.eventRetryPolicy});
  final FutureOr<Object?> Function() _action;
  final FutureOr<void> Function(EventManager<void>) _undo;
  final RetryPolicy? eventRetryPolicy;

  @override
  RetryPolicy? get retryPolicy => eventRetryPolicy;

  @override
  void captureState(EventManager<void> manager) {}

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => _action();

  @override
  FutureOr<void> undo(EventManager<void> manager) => _undo(manager);
}

class _CaptureLogOutput extends LogOutput {
  final entries = <LogEntry>[];

  @override
  void writeEntry(LogEntry entry) => entries.add(entry);

  @override
  Future<void> flush() async {}
}

class _ThrowingObserveLogger extends EventLogger<void> {
  _ThrowingObserveLogger() : super(output: _CaptureLogOutput());

  @override
  void Function() observeEvent(BaseEvent<void> event, StateListener listener) {
    throw StateError('observe failed');
  }
}

class _PhysicalEvent extends BaseEvent<void> {
  _PhysicalEvent(this._action, this._physical);

  final Future<Object?> Function() _action;
  final Future<Object?> Function(Future<Object?> action) _physical;
  int physicalCompletionCalls = 0;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => _action();

  @override
  Future<Object?> physicalCompletion(Future<Object?> action) {
    physicalCompletionCalls++;
    return _physical(action);
  }
}

Function _eraseFunction(Function fn) => fn;

class _SilentOutput extends LogOutput {
  const _SilentOutput();

  @override
  void writeEntry(LogEntry entry) {}

  @override
  Future<void> flush() async {}
}

class _ThrowingFastLoggedEvent extends BaseEvent<void> {
  _ThrowingFastLoggedEvent(this._action, {this.eventRetryPolicy});

  final FutureOr<Object?> Function(
    _ThrowingFastLoggedEvent self,
    EventManager<void> manager,
  )
  _action;
  final RetryPolicy? eventRetryPolicy;
  Error? throwOnName;
  Error? throwOnDescription;
  Error? throwOnToString;
  Error? throwOnToken;
  int throwOnTokenAfterReads = 0;
  int _tokenReadsSinceArmed = 0;
  EventToken? overrideToken;

  @override
  EventToken? get token {
    if (throwOnToken case final err?) {
      _tokenReadsSinceArmed++;
      if (_tokenReadsSinceArmed > throwOnTokenAfterReads) {
        throw err;
      }
    }
    return overrideToken ?? super.token;
  }

  @override
  RetryPolicy? get retryPolicy => eventRetryPolicy;

  @override
  String get name {
    if (throwOnName case final err?) throw err;
    return 'ThrowingFastLoggedEvent';
  }

  @override
  String get description {
    if (throwOnDescription case final err?) throw err;
    return 'desc';
  }

  @override
  String toString() {
    if (throwOnToString case final err?) throw err;
    return 'ThrowingFastLoggedEvent()';
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) =>
      _action(this, manager);
}

class _ThrowingIsPausedOnRetryEvent extends BaseEvent<void> {
  _ThrowingIsPausedOnRetryEvent({
    required this.pauseBoom,
    required RetryPolicy retryPolicy,
  }) : _retryPolicy = retryPolicy;

  final Error pauseBoom;
  final RetryPolicy _retryPolicy;
  int attempts = 0;
  bool armPauseThrow = false;

  @override
  RetryPolicy? get retryPolicy => _retryPolicy;

  @override
  bool get isPaused {
    if (armPauseThrow) throw pauseBoom;
    return super.isPaused;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    attempts++;
    armPauseThrow = true;
    throw StateError('attempt-$attempts-failed');
  }
}

class _ProgressRetryEvent extends BaseEvent<void> {
  _ProgressRetryEvent({required RetryPolicy retryPolicy})
    : _retryPolicy = retryPolicy;

  final RetryPolicy _retryPolicy;
  int attempts = 0;

  @override
  RetryPolicy? get retryPolicy => _retryPolicy;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    attempts++;
    reportProgress(0.5, message: 'halfway');
    return 'progress-ok';
  }
}

void main() {
  group('Event engine P0/P1 hardening', () {
    test('action TimeoutException is retried by RetryPolicy while event '
        'timeout cancels without retry', () {
      fakeAsync((clock) {
        final manager = EventManager<void>(
          turnScheduler: (cb) => Timer(Duration.zero, cb).cancel,
        );
        var attempts = 0;
        final event = _FnEvent(
          () async {
            attempts++;
            if (attempts == 1) {
              throw TimeoutException('HTTP socket timeout');
            }
            return 'recovered';
          },
          eventTimeout: const Duration(seconds: 5),
          eventRetryPolicy: RetryPolicy(
            maxAttempts: 2,
            backoff: const RetryBackoff.constant(Duration(milliseconds: 50)),
            retryIf: (error) => error is TimeoutException,
          ),
        );

        Object? outcome;
        unawaited(
          Future<Object?>.value(manager.enqueue(event)).then(
            (v) => outcome = v,
          ),
        );
        clock
          ..flushMicrotasks()
          ..elapse(const Duration(milliseconds: 50))
          ..flushMicrotasks();
        expect(attempts, 2);
        expect(outcome, 'recovered');
        expect(event.state, isA<EventComplete>());
        expect(clock.nonPeriodicTimerCount, 0);
        manager.dispose();
      });
    });

    test('cancelling an async event before its timeout leaves zero leaked '
        'timers', () {
      fakeAsync((clock) {
        final manager = EventManager<void>(
          turnScheduler: (cb) => Timer(Duration.zero, cb).cancel,
        );
        final pending = Completer<Object?>();
        final event = _FnEvent(
          () => pending.future,
          eventTimeout: const Duration(seconds: 30),
        );
        final result = manager.enqueue(event);
        expect(clock.nonPeriodicTimerCount, 1);

        event.cancel(reason: 'user aborted');
        expect(clock.nonPeriodicTimerCount, 0);
        Object? resolved = 'unset';
        unawaited(Future<Object?>.value(result).then((v) => resolved = v));
        clock.flushMicrotasks();
        expect(resolved, isNull);

        pending.complete('late');
        clock.flushMicrotasks();
        manager.dispose();
      });
    });

    test('awaiting async enqueue sees activeEventCount == 0 immediately so '
        'undo succeeds without an extra microtask hop', () async {
      final undo = UndoRedoManager<void>();
      final manager = EventManager<void>(undoManager: undo);
      var value = 0;
      final edit = _UndoEdit(
        () async {
          await Future<void>.delayed(const Duration(milliseconds: 1));
          value = 42;
          return null;
        },
        (_) => value = 0,
      );

      await manager.enqueue(edit);
      expect(manager.activeEventCount, 0);
      expect(value, 42);
      expect(await undo.undo(manager), 1);
      expect(value, 0);

      manager.dispose();
      undo.dispose();
    });

    test('paused manager holds elapsed retry until resumeEvents()', () {
      fakeAsync((clock) {
        final manager = EventManager<void>(
          turnScheduler: (cb) => Timer(Duration.zero, cb).cancel,
        );
        var attempts = 0;
        final event = _FnEvent(
          () {
            attempts++;
            if (attempts == 1) throw StateError('transient');
            return 'ok';
          },
          eventRetryPolicy: const RetryPolicy(
            maxAttempts: 2,
            backoff: RetryBackoff.constant(Duration(milliseconds: 50)),
          ),
        );
        Object? result;
        unawaited(
          Future<Object?>.value(manager.enqueue(event)).then((v) => result = v),
        );
        expect(attempts, 1);

        manager.pauseEvents();
        clock.elapse(const Duration(milliseconds: 100));
        expect(attempts, 1);

        manager.resumeEvents();
        clock
          ..elapse(Duration.zero)
          ..flushMicrotasks();
        expect(attempts, 2);
        expect(result, 'ok');
        manager.dispose();
      });
    });

    test('paused high-priority event keeps its priority position ahead of '
        'lower-priority events', () async {
      final manager = EventManager<void>();
      final blocker = Completer<void>();
      final medStarted = Completer<void>();
      final medFinish = Completer<void>();
      final order = <String>[];

      final high = _FnEvent(
        () => order.add('high'),
        debugKey: 'high',
        eventPriority: 100,
      )..pause();
      final low1 = _FnEvent(() => order.add('low1'), eventPriority: 1);
      final med = _FnEvent(
        () async {
          order.add('med');
          medStarted.complete();
          await medFinish.future;
          return null;
        },
        eventPriority: 50,
      );

      final first = manager.enqueue(_FnEvent(() => blocker.future));
      final fHigh = manager.enqueue(high);
      final fLow1 = manager.enqueue(low1);
      final fMed = manager.enqueue(med);

      blocker.complete();
      await first;
      await medStarted.future;
      // Resume high while med is running: high must stay ahead of low1.
      high.resume();
      medFinish.complete();
      await Future.wait([
        Future<Object?>.value(fMed),
        Future<Object?>.value(fHigh),
        Future<Object?>.value(fLow1),
      ]);
      expect(order, ['med', 'high', 'low1']);
      manager.dispose();
    });

    test('OverflowPolicy.dropOldest evicts oldest inserted event regardless '
        'of priority', () {
      final manager = EventManager<void>(
        maxQueueSize: 2,
        overflowPolicy: OverflowPolicy.dropOldest,
      )..pauseEvents();

      final lowOldest = _FnEvent(
        () => null,
        debugKey: 'low-old',
        eventPriority: 1,
      );
      final highSecond = _FnEvent(
        () => null,
        debugKey: 'high-second',
        eventPriority: 100,
      );
      final medThird = _FnEvent(
        () => null,
        debugKey: 'med-third',
        eventPriority: 50,
      );

      unawaited(Future<Object?>.value(manager.enqueue(lowOldest)));
      unawaited(Future<Object?>.value(manager.enqueue(highSecond)));
      unawaited(Future<Object?>.value(manager.enqueue(medThird)));

      expect(lowOldest.isCancelled, isTrue);
      expect(highSecond.isCancelled, isFalse);
      expect(
        manager.pendingEvents.map((e) => e.debugKey).toList(),
        ['high-second', 'med-third'],
      );
      manager.dispose();
    });

    test('RetryBackoff validates negative attempt and clamps huge overflow '
        'safely', () {
      const constant = RetryBackoff.constant(Duration(seconds: 1));
      const exp = RetryBackoff.exponential(
        initial: Duration(seconds: 1),
        maxDelay: Duration(minutes: 5),
      );
      const expUncapped = RetryBackoff.exponential(
        initial: Duration(seconds: 1),
      );
      const linear = RetryBackoff.linear(
        initial: Duration(seconds: 1),
        increment: Duration(seconds: 2),
        maxDelay: Duration(seconds: 10),
      );
      const linearUncapped = RetryBackoff.linear(
        initial: Duration(seconds: 1),
        increment: Duration(days: 365000),
      );

      expect(() => constant.delay(-1), throwsArgumentError);
      expect(() => exp.delay(-1), throwsArgumentError);
      expect(() => linear.delay(-1), throwsArgumentError);

      expect(exp.delay(10000), const Duration(minutes: 5));
      expect(expUncapped.delay(10000).inMicroseconds, greaterThan(0));
      expect(linear.delay(1000000000), const Duration(seconds: 10));
      expect(linearUncapped.delay(1000000000).inMicroseconds, greaterThan(0));
    });

    test('BaseEvent.listen returns idempotent unsubscribe callback', () {
      final manager = EventManager<void>()..pauseEvents();
      var called = 0;
      final event = _FnEvent(() => 'done');
      final unsubscribe = event.listen(onDone: (_) => called++);
      unsubscribe();
      unsubscribe();
      unawaited(Future<Object?>.value(manager.enqueue(event)));
      manager.resumeEvents();
      expect(called, 0);
      manager.dispose();
    });

    test('ExecutionMode equality, hashCode, and toString', () {
      const s1 = Sequential();
      const s2 = Sequential();
      expect(s1, equals(s2));
      expect(s1.hashCode, equals(s2.hashCode));
      expect(s1.toString(), 'Sequential()');

      const c1 = Concurrent(maxConcurrency: 4);
      const c2 = Concurrent(maxConcurrency: 4);
      const c3 = Concurrent(maxConcurrency: 2);
      expect(c1, equals(c2));
      expect(c1.hashCode, equals(c2.hashCode));
      expect(c1, isNot(equals(c3)));
      expect(c1.toString(), 'Concurrent(maxConcurrency: 4)');

      const r1 = RateLimited(limit: 10, window: Duration(seconds: 1));
      const r2 = RateLimited(limit: 10, window: Duration(seconds: 1));
      const r3 = RateLimited(limit: 5, window: Duration(seconds: 1));
      expect(r1, equals(r2));
      expect(r1.hashCode, equals(r2.hashCode));
      expect(r1, isNot(equals(r3)));
      expect(r1.toString(), contains('RateLimited(limit: 10'));
    });

    test('UndoRedoManager stops multi-step undo/redo if manager disposes '
        'mid-batch', () async {
      final undo = UndoRedoManager<void>();
      final manager = EventManager<void>(undoManager: undo);
      final e1 = _UndoEdit(() => null, (_) {});
      final e2 = _UndoEdit(() => null, (m) => m.dispose());
      await manager.enqueue(e1);
      await manager.enqueue(e2);
      await expectLater(undo.undo(manager, count: 2), throwsStateError);
      undo.dispose();
    });

    test(
      'UndoRedoManager stops multi-step redo if manager disposes mid-batch',
      () async {
        final undo = UndoRedoManager<void>();
        final manager = EventManager<void>(undoManager: undo);
        var disposeOnAction = false;
        final e1 = _UndoEdit(
          () {
            if (disposeOnAction) manager.dispose();
            return null;
          },
          (_) {},
        );
        final e2 = _UndoEdit(() => null, (_) {});
        await manager.enqueue(e1);
        await manager.enqueue(e2);
        await undo.undo(manager, count: 2);
        disposeOnAction = true;
        await expectLater(undo.redo(manager, count: 2), throwsStateError);
        undo.dispose();
      },
    );

    test('UndoHistoryStore exposes canUndo and canRedo', () async {
      final store = UndoHistoryStore<int>();
      expect(store.canUndo, isFalse);
      expect(store.canRedo, isFalse);
      store.record(1);
      expect(store.canUndo, isTrue);
      expect(store.canRedo, isFalse);
      await store.undo((_) {});
      expect(store.canUndo, isFalse);
      expect(store.canRedo, isTrue);
      store.dispose();
    });

    test('EventStateStore removing absent listener during delivery does not '
        'swallow a subsequent addListener', () {
      final store = EventStateStore<int>();
      var addedCalls = 0;
      void added(int? _) => addedCalls++;
      store
        ..addListener((state) {
          if (state == 1) {
            store
              ..removeListener(added)
              ..addListener(added);
          }
        })
        ..value = 1
        ..value = 2;
      expect(addedCalls, 1);
    });

    test(
      'EventBatchExecution returns unmodifiable pendingEvents list',
      () async {
        final manager = EventManager<void>();
        BaseError? captured;
        await manager.enqueue(
          BatchEvent<void, _FnEvent>(
            [_FnEvent(() => throw StateError('fail'))],
            eagerError: false,
          ),
          onError: (err) => captured = err,
        );
        final batchError = captured! as BatchError<void, _FnEvent>;
        expect(
          () => (batchError.pendingEvents as List<dynamic>).clear(),
          throwsUnsupportedError,
        );
        manager.dispose();
      },
    );

    test('EventLogTracking removes failed admission from history when '
        'observeEvent throws', () {
      final logger = _ThrowingObserveLogger();
      addTearDown(logger.dispose);
      expect(() => logger.addEvent(_FnEvent(() => null)), throwsStateError);
      expect(logger.eventCount, 0);
      expect(logger.trackedEventCount, 0);
    });

    test(
      'EventLogger tracks non-negative duration across reused events',
      () async {
        final capture = _CaptureLogOutput();
        final logger = EventLogger<void>(output: capture);
        final manager = EventManager<void>(logger: logger);
        final event = _FnEvent(() async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          return 'ok';
        });
        await manager.enqueue(event);
        await manager.enqueue(event);
        final completed = capture.entries.where((e) => e.name == 'Completed');
        expect(completed, hasLength(2));
        for (final entry in completed) {
          expect(entry.duration, isNotNull);
          expect(entry.duration!.isNegative, isFalse);
        }
        manager.dispose();
        logger.dispose();
      },
    );

    test('EventStreamPool validates onError handler synchronously and '
        'EventShutdown.wait rethrows pre-start errors', () async {
      final pool = EventStreamPool();
      final controller = StreamController<int>();
      final sub = pool.listen(controller.stream, onData: (_) {});
      void badHandler() {}
      const Function? Function(Function) erase = _eraseFunction;
      expect(() => sub.onError(erase(badHandler)), throwsArgumentError);
      await sub.cancel();
      await controller.close();
      await pool.close();

      final shutdown = EventShutdown();
      expect(
        () => shutdown.wait(() => throw StateError('pre-start')),
        throwsStateError,
      );
    });

    test('EventManager.addEventStream routes stream errors to Zone when '
        'onStreamError is omitted', () async {
      final errors = <Object>[];
      final controller = StreamController<BaseEvent<void>>();
      late EventManager<void> manager;
      await runZonedGuarded(() async {
        manager = EventManager<void>()..addEventStream(controller.stream);
        controller.addError(StateError('stream boom'));
        await Future<void>.delayed(Duration.zero);
      }, (error, _) => errors.add(error));
      expect(errors, hasLength(1));
      expect(errors.single, isA<StateError>());
      await manager.disposeAsync();
      await controller.close();
    });

    test(
      'recordCompletion failure does not retry an already-succeeded action',
      () {
        final undo = UndoRedoManager<void>();
        final manager = EventManager<void>(undoManager: undo);
        var executions = 0;
        final event = _UndoEdit(
          () {
            executions++;
            // Disposing undo mid-action causes recordCompletion to throw.
            undo.dispose();
            return null;
          },
          (_) {},
          eventRetryPolicy: const RetryPolicy(
            maxAttempts: 3,
            backoff: RetryBackoff.constant(Duration.zero),
          ),
        );
        BaseError? reported;
        unawaited(
          Future<Object?>.value(
            manager.enqueue(event, onError: (e) => reported = e),
          ),
        );
        expect(executions, 1);
        expect(reported, isNotNull);
        manager.dispose();
      },
    );

    test(
      'clearEvents resumes deferred retries so active slot and subsequent '
      'events never deadlock',
      () async {
        final manager = EventManager<void>();
        addTearDown(manager.dispose);

        var attempts = 0;
        final ev1 = _FnEvent(
          () {
            attempts++;
            if (attempts == 1) throw StateError('transient-attempt-1');
            return 'ev1-ok';
          },
          eventRetryPolicy: const RetryPolicy(
            maxAttempts: 2,
            backoff: RetryBackoff.constant(Duration(milliseconds: 10)),
          ),
        );

        final f1 = Future<Object?>.value(manager.enqueue(ev1));
        expect(attempts, 1);

        manager.pauseEvents();
        // Wait for the 10ms retry timer to fire while paused and defer retry.
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(attempts, 1);

        manager.clearEvents('reset');
        final ev2 = _FnEvent(() => 'ev2-ok');
        final f2 = Future<Object?>.value(manager.enqueue(ev2));

        final results = await Future.wait([
          f1,
          f2,
        ]).timeout(const Duration(seconds: 2));
        expect(results, ['ev1-ok', 'ev2-ok']);
        expect(attempts, 2);
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);
        expect(manager.queueLength, 0);
      },
    );

    test(
      'clearEvents still resumes deferred retries when a queued cancel '
      'listener throws',
      () async {
        final manager = EventManager<void>();
        addTearDown(manager.dispose);

        var attempts = 0;
        final ev1 = _FnEvent(
          () {
            attempts++;
            if (attempts == 1) throw StateError('transient');
            return 'ev1-ok';
          },
          eventRetryPolicy: const RetryPolicy(
            maxAttempts: 2,
            backoff: RetryBackoff.constant(Duration(milliseconds: 10)),
          ),
        );

        final f1 = Future<Object?>.value(manager.enqueue(ev1));
        manager.pauseEvents();

        final cancelBoom = StateError('cancel-listener-boom');
        final queued = _FnEvent(() => 'never')
          ..listen(onCancel: (_) => throw cancelBoom);
        final fQueued = Future<Object?>.value(manager.enqueue(queued));

        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(attempts, 1);

        expect(() => manager.clearEvents('reset'), throwsA(same(cancelBoom)));
        expect(await fQueued, isNull);

        final ev2 = _FnEvent(() => 'ev2-ok');
        final f2 = Future<Object?>.value(manager.enqueue(ev2));
        final results = await Future.wait([
          f1,
          f2,
        ]).timeout(const Duration(seconds: 2));
        expect(results, ['ev1-ok', 'ev2-ok']);
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);
      },
    );

    for (final fastPath in [true, false]) {
      final modeLabel = fastPath ? 'fast async path' : 'slow async path';

      test(
        '$modeLabel: throwing event.listen(onDone) routes to Zone and '
        'resolves enqueue with data',
        () async {
          final listenerBoom = StateError('onDone-boom');
          final uncaught = <Object>[];
          late EventManager<void> manager;
          late _FnEvent ev;
          Object? resolved;

          await runZonedGuarded(() async {
            manager = EventManager<void>();
            final gate = Completer<Object?>();
            ev = _FnEvent(() => gate.future);
            if (!fastPath) {
              // Attaching listener before enqueue forces the slow path.
              ev.listen(onDone: (_) => throw listenerBoom);
            }
            final pending = Future<Object?>.value(manager.enqueue(ev));
            if (fastPath) {
              // Attach listener while fast async action is in-flight.
              ev.listen(onDone: (_) => throw listenerBoom);
            }
            gate.complete('payload');
            resolved = await pending;
            await Future<void>.delayed(Duration.zero);
          }, (error, _) => uncaught.add(error));

          expect(resolved, 'payload');
          expect(
            ev.state,
            isA<EventComplete>().having((s) => s.data, 'data', 'payload'),
          );
          expect(uncaught, [same(listenerBoom)]);
          expect(manager.activeEventCount, 0);
          expect(manager.ownedAdmissionCount, 0);
          manager.dispose();
        },
      );

      test(
        '$modeLabel: throwing event.listen(onError) routes to Zone and '
        'resolves enqueue with null',
        () async {
          final listenerBoom = StateError('onError-boom');
          final uncaught = <Object>[];
          var onErrorCalled = false;
          late EventManager<void> manager;
          late _FnEvent ev;
          Object? resolved = 'unset';

          await runZonedGuarded(() async {
            manager = EventManager<void>();
            final gate = Completer<Object?>();
            ev = _FnEvent(() => gate.future);
            if (!fastPath) {
              ev.listen(onError: (_) => throw listenerBoom);
            }
            final pending = Future<Object?>.value(
              manager.enqueue(ev, onError: (_) => onErrorCalled = true),
            );
            if (fastPath) {
              ev.listen(onError: (_) => throw listenerBoom);
            }
            gate.completeError(StateError('action-failed'));
            resolved = await pending;
            await Future<void>.delayed(Duration.zero);
          }, (error, _) => uncaught.add(error));

          expect(resolved, isNull);
          expect(ev.state, isA<EventError>());
          expect(onErrorCalled, isTrue);
          expect(uncaught, [same(listenerBoom)]);
          expect(manager.activeEventCount, 0);
          expect(manager.ownedAdmissionCount, 0);
          manager.dispose();
        },
      );
    }

    test(
      'fast async promotion calls physicalCompletion once when returning a '
      'distinct settlement future',
      () async {
        final manager = EventManager<void>();
        addTearDown(manager.dispose);

        final actionGate = Completer<Object?>();
        final settlementGate = Completer<Object?>();
        final event = _PhysicalEvent(
          () => actionGate.future,
          (_) => settlementGate.future,
        );

        final resultFuture = Future<Object?>.value(manager.enqueue(event));
        expect(event.physicalCompletionCalls, 1);

        actionGate.complete('logical-result');
        expect(await resultFuture, 'logical-result');
        expect(event.physicalCompletionCalls, 1);
        expect(manager.physicalActionCount, 1);

        settlementGate.complete(null);
        await Future<void>.delayed(Duration.zero);
        expect(manager.physicalActionCount, 0);
        expect(manager.activeEventCount, 0);
        expect(event.physicalCompletionCalls, 1);
      },
    );

    test(
      'fast async promotion calls physicalCompletion once when it throws '
      'synchronously',
      () async {
        final manager = EventManager<void>();
        addTearDown(manager.dispose);

        final actionGate = Completer<Object?>();
        final physicalBoom = StateError('physical-sync-boom');
        final event = _PhysicalEvent(
          () => actionGate.future,
          (_) => throw physicalBoom,
        );

        BaseError? captured;
        final resultFuture = Future<Object?>.value(
          manager.enqueue(event, onError: (e) => captured = e),
        );
        expect(event.physicalCompletionCalls, 1);

        expect(await resultFuture, isNull);
        expect(captured, isNotNull);
        expect(captured!.asyncError.error, same(physicalBoom));
        expect(event.physicalCompletionCalls, 1);

        actionGate.complete('ignored');
        await Future<void>.delayed(Duration.zero);
        expect(manager.physicalActionCount, 0);
        expect(manager.activeEventCount, 0);
        expect(event.physicalCompletionCalls, 1);
      },
    );

    test(
      'event.resume() still resumes queued event when onQueue listener throws',
      () async {
        final manager = EventManager<void>();
        addTearDown(manager.dispose);

        final ev = _FnEvent(() => 'resumed-ok')..pause();
        final future = Future<Object?>.value(manager.enqueue(ev));

        final queueBoom = StateError('onQueue-boom');
        ev.listen(onQueue: () => throw queueBoom);

        expect(ev.resume, throwsA(same(queueBoom)));
        expect(
          await future.timeout(const Duration(seconds: 2)),
          'resumed-ok',
        );
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);
      },
    );

    test(
      'event.resume() still resumes deferred retry when onQueue listener '
      'throws without leaking activeCount',
      () async {
        final manager = EventManager<void>();
        addTearDown(manager.dispose);

        var attempts = 0;
        final ev1 = _FnEvent(
          () {
            attempts++;
            if (attempts == 1) throw StateError('attempt-1');
            return 'retry-ok';
          },
          eventRetryPolicy: const RetryPolicy(
            maxAttempts: 2,
            backoff: RetryBackoff.constant(Duration(milliseconds: 10)),
          ),
        );
        final f1 = Future<Object?>.value(manager.enqueue(ev1));
        ev1.pause();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(attempts, 1);

        final queueBoom = StateError('retry-onQueue-boom');
        ev1.listen(onQueue: () => throw queueBoom);
        expect(ev1.resume, throwsA(same(queueBoom)));

        final ev2 = _FnEvent(() => 'after-retry');
        final f2 = Future<Object?>.value(manager.enqueue(ev2));

        expect(
          await Future.wait([f1, f2]).timeout(const Duration(seconds: 2)),
          ['retry-ok', 'after-retry'],
        );
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);
      },
    );

    test(
      'fast-async event.cancel() resolves enqueue future even when onCancel '
      'listener throws',
      () async {
        final manager = EventManager<void>();
        addTearDown(manager.dispose);

        final gate = Completer<Object?>();
        final ev = _FnEvent(() => gate.future);
        final future = Future<Object?>.value(manager.enqueue(ev));

        final cancelBoom = StateError('fast-cancel-boom');
        ev.listen(onCancel: (_) => throw cancelBoom);

        expect(() => ev.cancel(reason: 'stop'), throwsA(same(cancelBoom)));
        // Must resolve immediately even while the physical action is pending.
        expect(await future.timeout(const Duration(seconds: 2)), isNull);

        gate.complete('late');
        await Future<void>.delayed(Duration.zero);
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);

        final ev2 = _FnEvent(() => 'next-ok');
        expect(manager.enqueue(ev2), 'next-ok');
      },
    );

    test(
      'manager.dispose() resolves pending fast-async enqueue future even when '
      'onCancel listener throws',
      () async {
        final manager = EventManager<void>();
        final gate = Completer<Object?>();
        final ev = _FnEvent(() => gate.future);
        final future = Future<Object?>.value(manager.enqueue(ev));

        final cancelBoom = StateError('dispose-cancel-boom');
        ev.listen(onCancel: (_) => throw cancelBoom);

        expect(manager.dispose, throwsA(same(cancelBoom)));
        expect(await future.timeout(const Duration(seconds: 2)), isNull);

        gate.complete('late');
        await Future<void>.delayed(Duration.zero);
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);
      },
    );

    test(
      'fast-async buildError throwing with throwing onCancel preserves '
      'buildError, releases slot, and avoids deadlock',
      () async {
        final buildBoom = StateError('buildError-boom');
        final cancelBoom = StateError('cancel-boom');
        final uncaught = <Object>[];
        late EventManager<void> manager;
        Object? caughtFromEnqueue;

        await runZonedGuarded(() async {
          manager = EventManager<void>();
          final gate = Completer<Object?>();
          final ev = _FnEvent(
            () => gate.future,
            onBuildError: (_, _, _) => throw buildBoom,
          );
          final pending = Future<Object?>.value(manager.enqueue(ev));
          ev.listen(onCancel: (_) => throw cancelBoom);

          gate.completeError(StateError('action-err'));
          try {
            await pending.timeout(const Duration(seconds: 2));
          } on Object catch (e) {
            caughtFromEnqueue = e;
          }
          await Future<void>.delayed(Duration.zero);

          expect(manager.activeEventCount, 0);
          expect(manager.ownedAdmissionCount, 0);
          final ev2 = _FnEvent(() => 'subsequent-ok');
          expect(manager.enqueue(ev2), 'subsequent-ok');
          await manager.disposeAsync().timeout(const Duration(seconds: 2));
        }, (error, _) => uncaught.add(error));

        expect(caughtFromEnqueue, same(buildBoom));
        expect(uncaught, [same(cancelBoom)]);
      },
    );

    test(
      'fast-async buildError calling manager.dispose() with throwing onCancel '
      'completes enqueue and disposeAsync cleanly',
      () async {
        for (final mode in ['fast', 'slow']) {
          final cancelBoom = StateError('dispose-onCancel-boom-$mode');
          final uncaught = <Object>[];
          Object? resolved = 'unset';
          Object? disposeError;

          await runZonedGuarded(() async {
            final manager = EventManager<void>(
              maxQueueSize: mode == 'slow' ? 100 : null,
            );
            final gate = Completer<Object?>();
            final ev = _FnEvent(
              () => gate.future,
              onBuildError: (_, _, mgr) {
                mgr.dispose();
                return null;
              },
            );
            final pending = Future<Object?>.value(manager.enqueue(ev));
            ev.listen(onCancel: (_) => throw cancelBoom);

            gate.completeError(StateError('action-err'));
            resolved = await pending.timeout(const Duration(seconds: 2));
            try {
              await manager.disposeAsync().timeout(const Duration(seconds: 2));
            } on Object catch (e) {
              disposeError = e;
            }
            expect(manager.activeEventCount, 0, reason: mode);
          }, (error, _) => uncaught.add(error));

          expect(resolved, isNull, reason: mode);
          expect(disposeError, same(cancelBoom), reason: mode);
          expect(uncaught, [same(cancelBoom)], reason: mode);
        }
      },
    );

    for (final mode in ['noDone', 'withDone', 'logged']) {
      test(
        'fast-sync ($mode) throwing buildError + throwing onCancel preserves '
        'buildError and does not deadlock manager',
        () async {
          final buildBoom = StateError('sync-buildError-$mode');
          final cancelBoom = StateError('sync-onCancel-$mode');
          final uncaught = <Object>[];

          await runZonedGuarded(() async {
            final logger = mode == 'logged'
                ? EventLogger<void>(output: _CaptureLogOutput())
                : null;
            final manager = EventManager<void>(logger: logger);
            addTearDown(() async {
              await manager.disposeAsync();
              logger?.dispose();
            });

            late final _FnEvent ev;
            ev = _FnEvent(
              () {
                ev.listen(onCancel: (_) => throw cancelBoom);
                throw StateError('action-boom');
              },
              onBuildError: (_, _, _) => throw buildBoom,
            );

            Object? thrown;
            try {
              if (mode == 'withDone') {
                await manager.enqueue(ev, onDone: (_, _) {});
              } else {
                await manager.enqueue(ev);
              }
            } on Object catch (e) {
              thrown = e;
            }
            await Future<void>.delayed(Duration.zero);

            expect(thrown, same(buildBoom));
            expect(manager.activeEventCount, 0);
            expect(manager.ownedAdmissionCount, 0);

            final ev2 = _FnEvent(() => 'recovered-$mode');
            expect(manager.enqueue(ev2), 'recovered-$mode');
            expect(manager.activeEventCount, 0);
          }, (error, _) => uncaught.add(error));

          expect(uncaught, [same(cancelBoom)]);
        },
      );
    }

    for (final fastPath in [true, false]) {
      final modeLabel = fastPath ? 'fast async' : 'slow async';

      test(
        '$modeLabel releases pump slot before onDone and onError state '
        'listeners run and supports re-entrant enqueue',
        () async {
          final manager = EventManager<void>();
          addTearDown(manager.dispose);

          // 1. onDone parity.
          final doneGate = Completer<Object?>();
          int? activeInOnDone;
          Object? reentrantDoneResult;
          final evDone = _FnEvent(() => doneGate.future);
          void attachDone() {
            evDone.listen(
              onDone: (_) {
                activeInOnDone = manager.activeEventCount;
                reentrantDoneResult = manager.enqueue(
                  _FnEvent(() => 'reentrant-from-done'),
                );
              },
            );
          }

          if (!fastPath) attachDone();
          final doneFuture = Future<Object?>.value(manager.enqueue(evDone));
          if (fastPath) attachDone();

          doneGate.complete('done-payload');
          expect(await doneFuture, 'done-payload');
          expect(activeInOnDone, 0);
          expect(reentrantDoneResult, 'reentrant-from-done');
          expect(manager.activeEventCount, 0);

          // 2. onError parity.
          final errGate = Completer<Object?>();
          int? activeInOnError;
          Object? reentrantErrResult;
          final evErr = _FnEvent(() => errGate.future);
          void attachErr() {
            evErr.listen(
              onError: (_) {
                activeInOnError = manager.activeEventCount;
                reentrantErrResult = manager.enqueue(
                  _FnEvent(() => 'reentrant-from-error'),
                );
              },
            );
          }

          if (!fastPath) attachErr();
          final errFuture = Future<Object?>.value(manager.enqueue(evErr));
          if (fastPath) attachErr();

          errGate.completeError(StateError('err-payload'));
          expect(await errFuture, isNull);
          expect(activeInOnError, 0);
          expect(reentrantErrResult, 'reentrant-from-error');
          expect(manager.activeEventCount, 0);
        },
      );
    }

    test(
      'slow tracked async path settles and releases slot when event.timeout '
      'throws',
      () async {
        final manager = EventManager<void>();
        addTearDown(manager.dispose);

        final gate = Completer<Object?>();
        final boom = StateError('timeout-boom');
        final ev = _FnEvent(
          () => gate.future,
          onTimeout: () => throw boom,
        )..listen(onStart: () {});

        final pending = Future<Object?>.value(manager.enqueue(ev));
        expect(await pending.timeout(const Duration(seconds: 2)), isNull);
        expect(ev.state, isA<EventError>());
        expect(manager.ownedAdmissionCount, 0);

        // Complete the physical future so the slot releases and disposeAsync
        // settles cleanly without hanging.
        gate.complete('late');
        await Future<void>.delayed(Duration.zero);
        expect(manager.activeEventCount, 0);

        final followUp = _FnEvent(() => 'after-timeout-throw');
        expect(manager.enqueue(followUp), 'after-timeout-throw');
        await manager.disposeAsync().timeout(const Duration(seconds: 2));
      },
    );

    test(
      'all 4 fast paths release slots without deadlock when event.retryPolicy '
      'or event.timeout throws',
      () async {
        // 1. Plain sync throw (_handleFastSyncThrowNoDone) with throwing
        // retryPolicy.
        {
          final manager = EventManager<void>();
          final policyBoom = StateError('plain-retryPolicy-boom');
          final ev = _FnEvent(
            () => throw StateError('action-boom'),
            onRetryPolicy: () => throw policyBoom,
          );
          expect(() => manager.enqueue(ev), throwsA(same(policyBoom)));
          expect(ev.isCancelled, isTrue);
          expect(manager.activeEventCount, 0);
          expect(manager.ownedAdmissionCount, 0);
          expect(manager.enqueue(_FnEvent(() => 'ok-1')), 'ok-1');
          await manager.disposeAsync().timeout(const Duration(seconds: 2));
        }

        // 2. Logged sync throw (_runFastLoggedNoDone) with throwing
        // retryPolicy.
        {
          final logger = EventLogger<void>();
          final manager = EventManager<void>(logger: logger);
          final policyBoom = StateError('logged-retryPolicy-boom');
          final ev = _FnEvent(
            () => throw StateError('action-boom'),
            onRetryPolicy: () => throw policyBoom,
          );
          expect(() => manager.enqueue(ev), throwsA(same(policyBoom)));
          expect(ev.isCancelled, isTrue);
          expect(manager.activeEventCount, 0);
          expect(manager.ownedAdmissionCount, 0);
          expect(logger.trackedEventCount, 0);
          expect(manager.enqueue(_FnEvent(() => 'ok-2')), 'ok-2');
          await manager.disposeAsync().timeout(const Duration(seconds: 2));
          logger.dispose();
        }

        // 3. onDone sync throw (_addFastEvent) with throwing retryPolicy.
        {
          final manager = EventManager<void>();
          final policyBoom = StateError('onDone-retryPolicy-boom');
          final ev = _FnEvent(
            () => throw StateError('action-boom'),
            onRetryPolicy: () => throw policyBoom,
          );
          expect(
            () => manager.enqueue(ev, onDone: (_, _) {}),
            throwsA(same(policyBoom)),
          );
          expect(ev.isCancelled, isTrue);
          expect(manager.activeEventCount, 0);
          expect(manager.ownedAdmissionCount, 0);
          expect(manager.enqueue(_FnEvent(() => 'ok-3')), 'ok-3');
          await manager.disposeAsync().timeout(const Duration(seconds: 2));
        }

        // 4a. Fast async (_promoteFastAsyncNoDone) with throwing timeout.
        {
          final manager = EventManager<void>();
          final gate = Completer<Object?>();
          final timeoutBoom = StateError('fast-async-timeout-boom');
          final ev = _FnEvent(
            () => gate.future,
            onTimeout: () => throw timeoutBoom,
          );
          final pending = Future<Object?>.value(manager.enqueue(ev));
          expect(await pending.timeout(const Duration(seconds: 2)), isNull);
          expect(ev.state, isA<EventError>());
          expect(manager.ownedAdmissionCount, 0);
          gate.complete('late');
          await Future<void>.delayed(Duration.zero);
          expect(manager.activeEventCount, 0);
          expect(manager.enqueue(_FnEvent(() => 'ok-4a')), 'ok-4a');
          await manager.disposeAsync().timeout(const Duration(seconds: 2));
        }

        // 4b. Fast async (_promoteFastAsyncNoDone) with throwing retryPolicy
        // (both succeeding action and failing action).
        {
          final manager = EventManager<void>();
          final policyBoom = StateError('fast-async-retryPolicy-boom');
          final okGate = Completer<Object?>();
          final evOk = _FnEvent(
            () => okGate.future,
            onRetryPolicy: () => throw policyBoom,
          );
          final okPending = Future<Object?>.value(manager.enqueue(evOk));
          okGate.complete('fast-async-ok');
          expect(
            await okPending.timeout(const Duration(seconds: 2)),
            'fast-async-ok',
          );
          expect(manager.activeEventCount, 0);

          final failGate = Completer<Object?>();
          final evFail = _FnEvent(
            () => failGate.future,
            onRetryPolicy: () => throw policyBoom,
          );
          final failPending = Future<Object?>.value(manager.enqueue(evFail));
          failGate.completeError(StateError('async-action-fail'));
          await expectLater(
            failPending.timeout(const Duration(seconds: 2)),
            throwsA(same(policyBoom)),
          );
          await Future<void>.delayed(Duration.zero);
          expect(evFail.isCancelled, isTrue);
          expect(manager.activeEventCount, 0);
          expect(manager.ownedAdmissionCount, 0);
          expect(manager.enqueue(_FnEvent(() => 'ok-4b')), 'ok-4b');
          await manager.disposeAsync().timeout(const Duration(seconds: 2));
        }
      },
    );

    test(
      'throwing onStart listener reports to Zone and does not fail or retry '
      'the action',
      () async {
        final startBoom = StateError('onStart-boom');
        final uncaught = <Object>[];
        var attempts = 0;
        Object? resolved;
        late EventManager<void> manager;
        late _FnEvent ev;

        await runZonedGuarded(() async {
          manager = EventManager<void>();
          ev = _FnEvent(
            () {
              attempts++;
              return 'ran-once';
            },
            eventRetryPolicy: const RetryPolicy(
              maxAttempts: 2,
              backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
            ),
          )..listen(onStart: () => throw startBoom);
          resolved = await manager.enqueue(ev);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }, (error, _) => uncaught.add(error));

        expect(attempts, 1);
        expect(resolved, 'ran-once');
        expect(
          ev.state,
          isA<EventComplete>().having((s) => s.data, 'data', 'ran-once'),
        );
        expect(uncaught, [same(startBoom)]);
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);
        manager.dispose();
      },
    );

    test(
      'beginFastTrackedEvent throwing clears fast owner without leaking '
      'admission ownership',
      () async {
        final evictBoom = StateError('fast-evict-boom');
        var throwEvict = true;
        final logger = EventLogger<void>(
          output: const _SilentOutput(),
          maxHistorySize: 1,
        );
        final manager = EventManager<void>(logger: logger);
        // Seed history at capacity with a token whose removeStateListener
        // throws on eviction so `beginFastTrackedEvent` itself throws.
        final seedToken = _DisposeOnRemoveListenerToken(
          onRemove: () {
            if (throwEvict) {
              throwEvict = false;
              throw evictBoom;
            }
          },
        );
        final seed = _TokenBackedEvent(seedToken);
        logger.addEvent(seed);
        expect(logger.eventCount, 1);

        final ev = _ThrowingFastLoggedEvent((_, _) => 'recovered');

        expect(() => manager.enqueue(ev), throwsA(same(evictBoom)));
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);

        // Ownership must have been cleared so the event can be enqueued once
        // eviction no longer throws.
        expect(manager.enqueue(ev), 'recovered');

        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);
        await manager.disposeAsync().timeout(const Duration(seconds: 2));
        logger.dispose();
      },
    );

    for (final mode in ['name', 'description', 'toString']) {
      test(
        'fast logged admission cleans up when event.$mode throws before '
        'buildAction',
        () async {
          final logger = EventLogger<void>(output: const _SilentOutput());
          final manager = EventManager<void>(logger: logger);
          final boom = StateError('admission-$mode-boom');
          var built = false;

          final ev = _ThrowingFastLoggedEvent((self, _) {
            built = true;
            return 'never';
          });
          if (mode == 'name') ev.throwOnName = boom;
          if (mode == 'description') ev.throwOnDescription = boom;
          if (mode == 'toString') ev.throwOnToString = boom;

          expect(() => manager.enqueue(ev), throwsA(same(boom)));
          expect(built, isFalse);
          expect(ev.isCancelled, isTrue);
          expect(manager.activeEventCount, 0);
          expect(manager.ownedAdmissionCount, 0);
          expect(manager.enqueue(_FnEvent(() => 'after-$mode')), 'after-$mode');
          await manager.disposeAsync().timeout(const Duration(seconds: 2));
          logger.dispose();
        },
      );
    }

    test(
      'fast logged async promotion cleans up when event.token throws during '
      'materialization and ignores abandoned future rejection',
      () async {
        final logger = EventLogger<void>(output: const _SilentOutput());
        final manager = EventManager<void>(logger: logger);
        final boom = StateError('async-promote-token-boom');
        final abandonedGate = Completer<Object?>();

        final ev = _ThrowingFastLoggedEvent((self, _) {
          // Arm throw inside buildAction so initial admission and
          // _isFastCancelled succeed and _materializeFastToTracked ->
          // observeEvent hits the token throw.
          self
            ..throwOnTokenAfterReads = 2
            ..throwOnToken = boom;
          return abandonedGate.future;
        });

        expect(() => manager.enqueue(ev), throwsA(same(boom)));
        // Completing the abandoned future with an error must not leak an
        // unhandled async exception.
        abandonedGate.completeError(StateError('abandoned-rejection'));
        await Future<void>.delayed(Duration.zero);

        expect(ev.isCancelled, isTrue);
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);
        expect(manager.enqueue(_FnEvent(() => 'after-token')), 'after-token');
        await manager.disposeAsync().timeout(const Duration(seconds: 2));
        logger.dispose();
      },
    );

    test(
      'fast logged sync throw with RetryPolicy cleans up when event.token '
      'throws during materialization',
      () async {
        final logger = EventLogger<void>(output: const _SilentOutput());
        final manager = EventManager<void>(logger: logger);
        final boom = StateError('sync-retry-token-boom');

        final ev = _ThrowingFastLoggedEvent(
          (self, _) {
            self
              ..throwOnTokenAfterReads = 4
              ..throwOnToken = boom;
            throw StateError('action-sync-throw');
          },
          eventRetryPolicy: const RetryPolicy(
            maxAttempts: 2,
            backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
          ),
        );

        expect(() => manager.enqueue(ev), throwsA(same(boom)));
        expect(ev.isCancelled, isTrue);
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);
        expect(
          manager.enqueue(_FnEvent(() => 'after-retry-token')),
          'after-retry-token',
        );
        await manager.disposeAsync().timeout(const Duration(seconds: 2));
        logger.dispose();
      },
    );

    for (final reasonThrows in [true, false]) {
      test(
        'fast logged self-cancelling async action cleans up when '
        '${reasonThrows ? 'the text of its reason' : 'its logger'} throws and '
        'ignores abandoned future rejection',
        () async {
          final boom = StateError('self-cancel-async-boom');
          final logger = EventLogger<void>(
            output: reasonThrows
                ? const _SilentOutput()
                : _CancelRejectingOutput(boom),
            onError: (_, _) => throw boom,
          );
          final manager = EventManager<void>(logger: logger);
          final reason = _SideEffectString(() {
            if (reasonThrows) throw boom;
          }, 'cancel');
          final abandonedGate = Completer<Object?>();
          final cancelToken = EventToken()..cancel(reason: reason);

          // 1. Token cancel during buildAction returns the pending Future so
          // _logFastSyncCancel runs after buildAction returns, and ignores the
          // abandoned Future's rejection.
          final ev = _ThrowingFastLoggedEvent((self, _) {
            self.overrideToken = cancelToken;
            return abandonedGate.future;
          });

          expect(
            () => manager.enqueue(ev),
            reasonThrows ? returnsNormally : throwsA(same(boom)),
          );
          abandonedGate.completeError(StateError('abandoned-self-cancel'));
          await Future<void>.delayed(Duration.zero);

          expect(ev.isCancelled, isTrue);
          expect(manager.activeEventCount, 0);
          expect(manager.ownedAdmissionCount, 0);
          expect(logger.trackedEventCount, 0);

          // 2. When the logger throws, a direct self.cancel() inside
          // buildAction throws `boom` as the slow path does, and cleans up.
          var reachedAfterCancel = false;
          final selfCancelEv = _ThrowingFastLoggedEvent((self, _) {
            self.cancel(reason: reason);
            reachedAfterCancel = true;
            return null;
          });
          expect(
            () => manager.enqueue(selfCancelEv),
            reasonThrows ? returnsNormally : throwsA(same(boom)),
          );
          expect(reachedAfterCancel, reasonThrows);
          expect(selfCancelEv.isCancelled, isTrue);
          expect(manager.activeEventCount, 0);
          expect(manager.ownedAdmissionCount, 0);
          expect(logger.trackedEventCount, 0);

          expect(
            manager.enqueue(_FnEvent(() => 'after-cancel')),
            'after-cancel',
          );
          await manager.disposeAsync().timeout(const Duration(seconds: 2));
          logger.dispose();
        },
      );
    }

    test(
      'throwing isPaused on retry terminates admission cleanly without hanging '
      'or leaking ownedAdmissionCount',
      () async {
        final pauseBoom = StateError('isPaused-retry-boom');
        final manager = EventManager<void>();
        final ev = _ThrowingIsPausedOnRetryEvent(
          pauseBoom: pauseBoom,
          retryPolicy: const RetryPolicy(
            maxAttempts: 2,
            backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
          ),
        );

        final pending = Future<Object?>.value(manager.enqueue(ev));
        await expectLater(
          pending.timeout(const Duration(seconds: 2)),
          throwsA(same(pauseBoom)),
        );
        await Future<void>.delayed(Duration.zero);

        expect(ev.attempts, 1);
        expect(ev.isCancelled, isTrue);
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);
        expect(manager.enqueue(_FnEvent(() => 'post-retry')), 'post-retry');
        await manager.disposeAsync().timeout(const Duration(seconds: 2));
      },
    );

    test(
      'throwing onProgress listener reports to Zone and does not abort '
      'buildAction or trigger RetryPolicy retries',
      () async {
        final progressBoom = StateError('onProgress-boom');
        final uncaught = <Object>[];
        Object? resolved;
        late EventManager<void> manager;
        late _ProgressRetryEvent ev;

        await runZonedGuarded(() async {
          manager = EventManager<void>();
          ev = _ProgressRetryEvent(
            retryPolicy: const RetryPolicy(
              maxAttempts: 2,
              backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
            ),
          )..listen(onProgress: (_, _) => throw progressBoom);
          resolved = await manager.enqueue(ev);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }, (error, _) => uncaught.add(error));

        expect(ev.attempts, 1);
        expect(resolved, 'progress-ok');
        expect(
          ev.state,
          isA<EventComplete>().having((s) => s.data, 'data', 'progress-ok'),
        );
        expect(uncaught, [same(progressBoom)]);
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);
        await manager.disposeAsync().timeout(const Duration(seconds: 2));
      },
    );

    test(
      'P0 #2: throwing timeout with distinct physicalCompletion ignores '
      'abandoned actionFuture so late rejection leaks 0 uncaught zone errors',
      () async {
        for (final slowPath in [false, true]) {
          final uncaught = <Object>[];
          final actionCompleter = Completer<Object?>();
          final settlementCompleter = Completer<void>();
          final timeoutBoom = StateError('timeout-boom-$slowPath');
          BaseError? seenError;
          Object? resolved;

          await runZonedGuarded(() async {
            final manager = EventManager<void>();
            final ev = _DistinctSettlementThrowingTimeoutEvent(
              actionFuture: actionCompleter.future,
              settlementFuture: settlementCompleter.future,
              timeoutError: timeoutBoom,
            );
            if (slowPath) {
              // Access stateController upfront to force slow tracked path.
              ev.stateController;
            }
            resolved = await manager.enqueue(
              ev,
              onError: (err) => seenError = err,
            );
            // Reject the abandoned action future AFTER timeout already failed.
            actionCompleter.completeError(
              StateError('abandoned-action-reject-$slowPath'),
            );
            settlementCompleter.complete();
            await Future<void>.delayed(Duration.zero);
            await manager.disposeAsync().timeout(const Duration(seconds: 2));
          }, (error, _) => uncaught.add(error));

          expect(uncaught, isEmpty, reason: 'slowPath=$slowPath');
          expect(resolved, isNull, reason: 'slowPath=$slowPath');
          expect(seenError?.error, same(timeoutBoom));
        }
      },
    );

    test(
      'P1 #4: overridden BaseEvent.isCancelled matches across fast sync, '
      'fast async, fast logged, and slow tracked paths',
      () async {
        for (final mode in ['syncReturn', 'syncThrow', 'asyncReturn']) {
          for (final path in [
            'fastNoDone',
            'fastWithDone',
            'fastLogged',
            'slowTracked',
          ]) {
            final logger = path == 'fastLogged'
                ? EventLogger<void>(output: const _SilentOutput())
                : null;
            final manager = EventManager<void>(logger: logger);
            var onDoneCalled = false;
            var onErrorCalled = false;
            final ev = _OverriddenIsCancelledEvent(mode: mode);
            if (path == 'slowTracked') {
              ev.stateController;
            }

            final res = await manager.enqueue(
              ev,
              onDone: (path == 'fastWithDone' || path == 'slowTracked')
                  ? (_, _) => onDoneCalled = true
                  : null,
              onError: (_) => onErrorCalled = true,
            );

            expect(res, isNull, reason: '$mode / $path');
            expect(
              ev.state,
              isA<EventCancel>(),
              reason: '$mode / $path',
            );
            expect(onDoneCalled, isFalse, reason: '$mode / $path');
            expect(onErrorCalled, isFalse, reason: '$mode / $path');
            expect(manager.ownedAdmissionCount, 0, reason: '$mode / $path');
            await manager.disposeAsync().timeout(const Duration(seconds: 2));
            logger?.dispose();
          }
        }
      },
    );

    test(
      'P1 #5: fast sync logging re-checks isEnabled and isDisposed after '
      'evaluating event/data/error/reason metadata so writeGroup count == 0',
      () async {
        for (final outcome in ['complete', 'error', 'cancel']) {
          for (final sideEffect in ['dispose', 'disable']) {
            for (final trigger in ['name', 'description', 'toString', 'body']) {
              final output = _CountingGroupOutput();
              final logger = EventLogger<void>(output: output);
              final manager = EventManager<void>(logger: logger);

              void mutateLogger() {
                if (sideEffect == 'dispose') {
                  logger.dispose();
                } else {
                  logger.isEnabled = false;
                }
              }

              final ev = _LoggerMutatingMetadataFastEvent(
                outcome: outcome,
                trigger: trigger,
                onTrigger: mutateLogger,
              );

              await manager.enqueue(ev);

              expect(
                output.groupWrites,
                0,
                reason: '$outcome / $sideEffect / $trigger',
              );
              await manager.disposeAsync().timeout(const Duration(seconds: 2));
              logger.dispose();
            }
          }
        }
      },
    );

    test(
      'P1 #6: _runFastLoggedNoDone checks _closed after beginFastTrackedEvent '
      'so eviction disposing manager skips buildAction and returns null',
      () async {
        final output = _CountingGroupOutput();
        final logger = EventLogger<void>(output: output, maxHistorySize: 1);
        final manager = EventManager<void>(logger: logger);
        var ev2Built = false;

        final evictingToken = _DisposeOnRemoveListenerToken(
          onRemove: manager.dispose,
        );
        final ev1 = _TokenBackedEvent(evictingToken);
        // Track ev1 directly in logger history (with token listener attached).
        logger.addEvent(ev1);

        final ev2 = _FnEvent(() {
          ev2Built = true;
          return 'should-not-run';
        });

        final res = await manager.enqueue(ev2);
        expect(res, isNull);
        expect(ev2Built, isFalse);
        expect(ev2.state, isA<EventCancel>());
        expect(manager.isDisposed, isTrue);
        expect(manager.ownedAdmissionCount, 0);
        logger.dispose();
      },
    );

    test(
      'Pass 19 P1-1: _checkCancellation re-checks termination and manager '
      'disposal after token/isCancelled getters cancel and re-enqueue',
      () async {
        for (final hook in ['isCancelled', 'token']) {
          final undoManager = UndoRedoManager<void>();
          final manager = EventManager<void>(undoManager: undoManager);
          var onDoneCount = 0;
          var armReenqueue = false;
          var reenqueueFired = false;
          FutureOr<Object?>? secondResult;

          final ev = _ReenqueueInCheckCancellationUndoEvent(
            hook: hook,
            onHook: (event) {
              if (!armReenqueue || reenqueueFired) return;
              reenqueueFired = true;
              event.cancel(reason: 're-enqueue-cancel');
              // Pause manager before re-enqueueing so admission #2 stays queued
              // in EventQueue while admission #1 unwinds _complete().
              manager.pauseEvents();
              secondResult = manager.enqueue(event);
            },
            onBuildAction: (_) {
              armReenqueue = true;
              return 'admission-1-result';
            },
          );

          final result1 = await manager.enqueue(
            ev,
            onDone: (_, _) => onDoneCount++,
          );

          expect(reenqueueFired, isTrue, reason: 'hook=$hook');
          expect(result1, isNull, reason: 'hook=$hook');
          expect(onDoneCount, 0, reason: 'hook=$hook');
          expect(undoManager.undoCount, 0, reason: 'hook=$hook');
          expect(ev.state, isA<EventQueue>(), reason: 'hook=$hook');

          // Cleanly cancel admission #2 and verify manager releases ownership.
          ev.cancel(reason: 'cleanup', retriable: false);
          expect(await secondResult, isNull, reason: 'hook=$hook');
          expect(undoManager.undoCount, 0, reason: 'hook=$hook');
          expect(onDoneCount, 0, reason: 'hook=$hook');
          expect(manager.ownedAdmissionCount, 0, reason: 'hook=$hook');

          await manager.disposeAsync().timeout(const Duration(seconds: 2));
          undoManager.dispose();
        }
      },
    );

    test(
      'Pass 19 P1-3: clean non-throwing throw-cancellations drain queued '
      'synchronous follow-up events immediately in the same turn',
      () async {
        for (final trigger in ['isCancelled', 'retryPolicy', 'materialize']) {
          for (final path in [
            'fastNoDone',
            'fastWithDone',
            'fastLogged',
            'slowTracked',
          ]) {
            if (trigger == 'materialize' && path != 'fastLogged') continue;
            final logger = path == 'fastLogged'
                ? EventLogger<void>(output: const _SilentOutput())
                : null;
            final manager = EventManager<void>(logger: logger);
            var followupRanSync = false;
            FutureOr<Object?> followupResult;

            final ev = _ThrowCancelFollowupEvent(
              trigger: trigger,
              onQueueFollowup: () {
                followupResult = manager.enqueue(
                  _FnEvent(() {
                    followupRanSync = true;
                    return 'followup-ok';
                  }),
                );
              },
              logger: logger,
            );
            if (path == 'slowTracked') {
              ev.stateController;
            }

            var onDoneCalled = false;
            var onErrorCalled = false;
            final res = manager.enqueue(
              ev,
              onDone: (path == 'fastWithDone' || path == 'slowTracked')
                  ? (_, _) => onDoneCalled = true
                  : null,
              onError: (_) => onErrorCalled = true,
            );

            // Must drain synchronously in the same turn, before any await!
            expect(
              followupRanSync,
              isTrue,
              reason: 'trigger=$trigger / path=$path',
            );
            expect(await res, isNull, reason: 'trigger=$trigger / path=$path');
            expect(
              await followupResult,
              'followup-ok',
              reason: 'trigger=$trigger / path=$path',
            );
            expect(
              ev.state,
              isA<EventCancel>(),
              reason: 'trigger=$trigger / path=$path',
            );
            expect(
              onDoneCalled,
              isFalse,
              reason: 'trigger=$trigger / path=$path',
            );
            expect(
              onErrorCalled,
              isFalse,
              reason: 'trigger=$trigger / path=$path',
            );
            expect(
              manager.ownedAdmissionCount,
              0,
              reason: 'trigger=$trigger / path=$path',
            );

            await manager.disposeAsync().timeout(const Duration(seconds: 2));
            logger?.dispose();
          }
        }
      },
    );

    test(
      'Pass 20 P1-1: _complete re-checks cancellation after recordCompletion '
      'and returns _result across sync cancel, sync dispose, async cancel, '
      'and sync cancel+re-enqueue in UndoRedoManager listener',
      () async {
        for (final mode in [
          'syncCancel',
          'syncDispose',
          'asyncCancel',
          'syncCancelReenqueue',
        ]) {
          final undoManager = UndoRedoManager<void>();
          final manager = EventManager<void>(undoManager: undoManager);
          var onDone1Count = 0;
          var onDone2Count = 0;
          var listenerFired = false;
          var buildCount = 0;
          FutureOr<Object?>? secondResult;
          late _SimpleUndoEvent ev;

          undoManager.addListener(() {
            if (listenerFired) return;
            listenerFired = true;
            switch (mode) {
              case 'syncCancel':
              case 'asyncCancel':
                ev.cancel(reason: 'cancel-in-undo-listener', retriable: false);
              case 'syncDispose':
                manager.dispose();
              case 'syncCancelReenqueue':
                ev.cancel(reason: 'cancel-and-reenqueue');
                manager.pauseEvents();
                secondResult = manager.enqueue(
                  ev,
                  onDone: (_, _) => onDone2Count++,
                );
            }
          });

          ev = _SimpleUndoEvent((_) {
            buildCount++;
            if (mode == 'asyncCancel') {
              return Future<Object?>.delayed(
                Duration.zero,
                () => 'async-result',
              );
            }
            return buildCount == 1 ? 'first' : 'second';
          });

          final result1 = await manager.enqueue(
            ev,
            onDone: (_, _) => onDone1Count++,
          );

          expect(listenerFired, isTrue, reason: 'mode=$mode');
          expect(result1, isNull, reason: 'mode=$mode');
          expect(onDone1Count, 0, reason: 'mode=$mode');

          if (mode == 'syncCancelReenqueue') {
            expect(ev.state, isA<EventQueue>(), reason: 'mode=$mode');
            manager.resumeEvents();
            expect(await secondResult, 'second', reason: 'mode=$mode');
            expect(onDone2Count, 1, reason: 'mode=$mode');
            expect(onDone1Count, 0, reason: 'mode=$mode');
          } else {
            expect(ev.state, isA<EventCancel>(), reason: 'mode=$mode');
            if (mode == 'syncDispose') {
              expect(manager.isDisposed, isTrue, reason: 'mode=$mode');
            }
          }

          expect(manager.ownedAdmissionCount, 0, reason: 'mode=$mode');
          if (!manager.isDisposed) {
            await manager.disposeAsync().timeout(const Duration(seconds: 2));
          }
          undoManager.dispose();
        }
      },
    );

    test(
      'Pass 20 P1-3: pre-cancelled events and events flipping isCancelled in '
      'isEnabled never execute buildAction across all 4 execution modes',
      () async {
        for (final mode in ['alwaysCancelled', 'flipInIsEnabled']) {
          for (final path in [
            'fastNoDone',
            'fastWithDone',
            'fastLogged',
            'slowTracked',
          ]) {
            final logger = path == 'fastLogged'
                ? EventLogger<void>(output: const _SilentOutput())
                : null;
            final manager = EventManager<void>(logger: logger);
            var onDoneCount = 0;
            var onErrorCount = 0;
            final ev = _PreCancelledEvent(
              alwaysCancelled: mode == 'alwaysCancelled',
              flipInIsEnabled: mode == 'flipInIsEnabled',
            );
            if (path == 'slowTracked') {
              ev.stateController;
            }

            final res = await manager.enqueue(
              ev,
              onDone: (path == 'fastWithDone' || path == 'slowTracked')
                  ? (_, _) => onDoneCount++
                  : null,
              onError: (_) => onErrorCount++,
            );

            expect(res, isNull, reason: '$mode / $path');
            expect(ev.buildActionCalls, 0, reason: '$mode / $path');
            expect(ev.state, isA<EventCancel>(), reason: '$mode / $path');
            expect(onDoneCount, 0, reason: '$mode / $path');
            expect(onErrorCount, 0, reason: '$mode / $path');
            expect(manager.activeEventCount, 0, reason: '$mode / $path');
            expect(manager.ownedAdmissionCount, 0, reason: '$mode / $path');

            await manager.disposeAsync().timeout(const Duration(seconds: 2));
            logger?.dispose();
          }
        }

        // Throwing isCancelled (both upfront and after isEnabled) falls back
        // cleanly without running buildAction or leaking active/owned state.
        for (final throwInIsEnabled in [false, true]) {
          for (final path in [
            'fastNoDone',
            'fastWithDone',
            'fastLogged',
            'slowTracked',
          ]) {
            final logger = path == 'fastLogged'
                ? EventLogger<void>(output: const _SilentOutput())
                : null;
            final manager = EventManager<void>(logger: logger);
            final boom = StateError('isCancelled-boom-$throwInIsEnabled-$path');
            final ev = _ThrowingPreCancelledEvent(
              boom: boom,
              armInIsEnabled: throwInIsEnabled,
            );
            if (path == 'slowTracked') {
              ev.stateController;
            }

            expect(
              () => manager.enqueue(
                ev,
                onDone: (path == 'fastWithDone' || path == 'slowTracked')
                    ? (_, _) {}
                    : null,
              ),
              throwsA(same(boom)),
              reason: 'throwInIsEnabled=$throwInIsEnabled / $path',
            );
            expect(
              ev.buildActionCalls,
              0,
              reason: 'throwInIsEnabled=$throwInIsEnabled / $path',
            );
            expect(
              manager.activeEventCount,
              0,
              reason: 'throwInIsEnabled=$throwInIsEnabled / $path',
            );
            expect(
              manager.ownedAdmissionCount,
              0,
              reason: 'throwInIsEnabled=$throwInIsEnabled / $path',
            );
            expect(
              manager.enqueue(_FnEvent(() => 'after-throw')),
              'after-throw',
              reason: 'throwInIsEnabled=$throwInIsEnabled / $path',
            );

            await manager.disposeAsync().timeout(const Duration(seconds: 2));
            logger?.dispose();
          }
        }
      },
    );

    test(
      'Pass 20 P1-4: _completeError checks cancellation after reading '
      'retryPolicy before invoking policy.shouldRetry on slow and fast paths',
      () async {
        for (final action in ['cancel', 'dispose']) {
          for (final isAsync in [false, true]) {
            for (final path in [
              'slowToken',
              'fastNoDone',
              'fastWithDone',
              'fastLogged',
            ]) {
              final logger = path == 'fastLogged'
                  ? EventLogger<void>(output: const _SilentOutput())
                  : null;
              final manager = EventManager<void>(logger: logger);
              final token = path == 'slowToken' ? EventToken() : null;
              var shouldRetryCalls = 0;
              var onErrorCalls = 0;

              final ev = _CancelInRetryPolicyEvent(
                token: token,
                isAsync: isAsync,
                onReadRetryPolicy: (event) {
                  if (action == 'cancel') {
                    event.cancel(reason: 'cancel-in-retryPolicy');
                  } else {
                    manager.dispose();
                  }
                  return RetryPolicy(
                    maxAttempts: 3,
                    backoff: const RetryBackoff.constant(
                      Duration(milliseconds: 5),
                    ),
                    retryIf: (_) {
                      shouldRetryCalls++;
                      throw StateError('shouldRetry must not be called');
                    },
                  );
                },
              );

              final res = await manager.enqueue(
                ev,
                onDone: path == 'fastWithDone' ? (_, _) {} : null,
                onError: (_) => onErrorCalls++,
              );

              expect(res, isNull, reason: '$action / async=$isAsync / $path');
              expect(
                shouldRetryCalls,
                0,
                reason: '$action / async=$isAsync / $path',
              );
              expect(
                onErrorCalls,
                0,
                reason: '$action / async=$isAsync / $path',
              );
              expect(
                ev.state,
                isA<EventCancel>(),
                reason: '$action / async=$isAsync / $path',
              );
              expect(
                manager.ownedAdmissionCount,
                0,
                reason: '$action / async=$isAsync / $path',
              );
              expect(
                manager.activeEventCount,
                0,
                reason: '$action / async=$isAsync / $path',
              );

              if (!manager.isDisposed) {
                await manager.disposeAsync().timeout(
                  const Duration(seconds: 2),
                );
              }
              logger?.dispose();
            }
          }
        }
      },
    );
  });
}

class _DistinctSettlementThrowingTimeoutEvent extends BaseEvent<void> {
  _DistinctSettlementThrowingTimeoutEvent({
    required this.actionFuture,
    required this.settlementFuture,
    required this.timeoutError,
  });

  final Future<Object?> actionFuture;
  final Future<void> settlementFuture;
  final StateError timeoutError;

  @override
  Future<Object?> physicalCompletion(Future<Object?> action) =>
      settlementFuture;

  @override
  Duration? get timeout => throw timeoutError;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => actionFuture;
}

class _OverriddenIsCancelledEvent extends BaseEvent<void> {
  _OverriddenIsCancelledEvent({required this.mode});

  final String mode;
  bool _flag = false;

  @override
  bool get isCancelled => _flag || super.isCancelled;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    switch (mode) {
      case 'syncReturn':
        _flag = true;
        return 'should-be-cancelled';
      case 'syncThrow':
        _flag = true;
        throw StateError('cancelled-sync-throw');
      case 'asyncReturn':
        return Future<Object?>.delayed(Duration.zero, () {
          _flag = true;
          return 'should-be-cancelled-async';
        });
      default:
        throw AssertionError(mode);
    }
  }
}

class _CountingGroupOutput extends LogOutput {
  int groupWrites = 0;

  @override
  void writeEntry(LogEntry entry) {}

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    groupWrites++;
  }

  @override
  Future<void> flush() async {}
}

class _CancelRejectingOutput extends LogOutput {
  _CancelRejectingOutput(this.error);

  final Error error;

  @override
  void writeEntry(LogEntry entry) {
    if (entry.name == 'Cancelled') throw error;
  }

  @override
  Future<void> flush() async {}
}

class _SideEffectString implements Exception {
  _SideEffectString(this._onToString, this._label);

  final void Function() _onToString;
  final String _label;

  @override
  String toString() {
    _onToString();
    return _label;
  }
}

class _LoggerMutatingMetadataFastEvent extends BaseEvent<void> {
  _LoggerMutatingMetadataFastEvent({
    required this.outcome,
    required this.trigger,
    required this.onTrigger,
  });

  final String outcome;
  final String trigger;
  final void Function() onTrigger;
  bool _fired = false;

  void _fireOnce() {
    if (_fired) return;
    _fired = true;
    onTrigger();
  }

  @override
  String get name {
    if (trigger == 'name') _fireOnce();
    return 'MutatingMetaEvent';
  }

  @override
  String get description {
    if (trigger == 'description') _fireOnce();
    return 'desc';
  }

  @override
  String toString() {
    if (trigger == 'toString') _fireOnce();
    return 'MutatingMetaEvent()';
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    switch (outcome) {
      case 'complete':
        return trigger == 'body' ? _SideEffectString(_fireOnce, 'ok') : 'ok';
      case 'error':
        if (trigger == 'body') {
          throw _SideEffectString(_fireOnce, 'err');
        }
        throw StateError('err');
      case 'cancel':
        cancel(
          reason: trigger == 'body'
              ? _SideEffectString(_fireOnce, 'reason')
              : 'reason',
        );
        return null;
      default:
        throw AssertionError(outcome);
    }
  }
}

class _DisposeOnRemoveListenerToken extends EventToken {
  _DisposeOnRemoveListenerToken({required this.onRemove});

  final void Function() onRemove;
  bool _fired = false;

  @override
  void removeStateListener(void Function() listener) {
    super.removeStateListener(listener);
    if (!_fired) {
      _fired = true;
      onRemove();
    }
  }
}

class _TokenBackedEvent extends BaseEvent<void> {
  _TokenBackedEvent(this._token);

  final EventToken _token;

  @override
  EventToken? get token => _token;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => 'ok';
}

class _ReenqueueInCheckCancellationUndoEvent extends UndoableEvent<void> {
  _ReenqueueInCheckCancellationUndoEvent({
    required this.hook,
    required this.onHook,
    required this.onBuildAction,
  });

  final String hook;
  final void Function(_ReenqueueInCheckCancellationUndoEvent event) onHook;
  final FutureOr<Object?> Function(EventManager<void> manager) onBuildAction;

  @override
  bool get isCancelled {
    if (hook == 'isCancelled') onHook(this);
    return super.isCancelled;
  }

  @override
  EventToken? get token {
    if (hook == 'token') onHook(this);
    return super.token;
  }

  @override
  void captureState(EventManager<void> manager) {}

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) =>
      onBuildAction(manager);

  @override
  void undo(EventManager<void> manager) {}
}

class _ThrowCancelFollowupEvent extends BaseEvent<void> {
  _ThrowCancelFollowupEvent({
    required this.trigger,
    required this.onQueueFollowup,
    this.logger,
  });

  final String trigger;
  final void Function() onQueueFollowup;
  final EventLogger<void>? logger;
  bool _cancelledFlag = false;
  bool _inMaterialize = false;

  @override
  bool get isCancelled {
    if (trigger == 'isCancelled' && _cancelledFlag) return true;
    return super.isCancelled;
  }

  @override
  EventToken? get token {
    if (trigger == 'materialize' && _inMaterialize) {
      _inMaterialize = false;
      cancel(reason: 'cancel-in-materialize');
    }
    return super.token;
  }

  @override
  RetryPolicy? get retryPolicy {
    if (trigger == 'retryPolicy') {
      cancel(reason: 'cancel-in-retryPolicy');
      return null;
    }
    if (trigger == 'materialize') {
      _inMaterialize = true;
      return const RetryPolicy(
        maxAttempts: 2,
        backoff: RetryBackoff.constant(Duration(milliseconds: 5)),
      );
    }
    return null;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    onQueueFollowup();
    if (trigger == 'isCancelled') {
      _cancelledFlag = true;
    }
    throw StateError('throw-cancel-$trigger');
  }
}

class _SimpleUndoEvent extends UndoableEvent<void> {
  _SimpleUndoEvent(this._action);

  final FutureOr<Object?> Function(EventManager<void> manager) _action;

  @override
  void captureState(EventManager<void> manager) {}

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => _action(manager);

  @override
  void undo(EventManager<void> manager) {}
}

class _PreCancelledEvent extends BaseEvent<void> {
  _PreCancelledEvent({
    required this.alwaysCancelled,
    required this.flipInIsEnabled,
  });

  final bool alwaysCancelled;
  final bool flipInIsEnabled;
  bool _flipped = false;
  int buildActionCalls = 0;

  @override
  bool get isCancelled => alwaysCancelled || _flipped || super.isCancelled;

  @override
  bool isEnabled(EventManager<void> manager) {
    if (flipInIsEnabled) _flipped = true;
    return true;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    buildActionCalls++;
    return 'should-not-run';
  }
}

class _ThrowingPreCancelledEvent extends BaseEvent<void> {
  _ThrowingPreCancelledEvent({
    required this.boom,
    required this.armInIsEnabled,
  });

  final StateError boom;
  final bool armInIsEnabled;
  bool _armed = false;
  int buildActionCalls = 0;

  @override
  bool get isCancelled {
    if (!armInIsEnabled || _armed) throw boom;
    return super.isCancelled;
  }

  @override
  bool isEnabled(EventManager<void> manager) {
    if (armInIsEnabled) _armed = true;
    return true;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    buildActionCalls++;
    return 'should-not-run';
  }
}

class _CancelInRetryPolicyEvent extends BaseEvent<void> {
  _CancelInRetryPolicyEvent({
    required this.onReadRetryPolicy,
    required this.isAsync,
    EventToken? token,
  }) : _eventToken = token;

  final EventToken? _eventToken;
  final bool isAsync;
  final RetryPolicy Function(_CancelInRetryPolicyEvent event) onReadRetryPolicy;

  @override
  EventToken? get token => _eventToken;

  @override
  RetryPolicy? get retryPolicy => onReadRetryPolicy(this);

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    if (isAsync) {
      return Future<Object?>.delayed(
        Duration.zero,
        () => throw StateError('async-fail-before-retryPolicy'),
      );
    }
    throw StateError('sync-fail-before-retryPolicy');
  }
}
