import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_admission.dart';
import 'package:test/test.dart';

enum _Hook { errorBuilder, retryPredicate, retryDelay }

class _Backoff implements RetryBackoff {
  _Backoff(this.failure);
  final StateError failure;
  @override
  Duration delay(int attempt) => throw failure;
}

class _Event extends BaseEvent<void> {
  _Event({this.hook, this.asynchronous = false});
  final _Hook? hook;
  final bool asynchronous;
  final failure = StateError('lifecycle hook');

  @override
  RetryPolicy? get retryPolicy => switch (hook) {
    _Hook.retryPredicate => RetryPolicy(
      maxAttempts: 1,
      backoff: const RetryBackoff.constant(Duration(milliseconds: 1)),
      retryIf: (_) => throw failure,
    ),
    _Hook.retryDelay => RetryPolicy(maxAttempts: 1, backoff: _Backoff(failure)),
    _ => null,
  };

  @override
  BaseError buildError(
    Object error,
    StackTrace? stackTrace,
    EventManager<void> manager,
  ) {
    if (hook == _Hook.errorBuilder) throw failure;
    return super.buildError(error, stackTrace, manager);
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    final error = StateError('action');
    if (asynchronous) return Future<Object?>.error(error);
    throw error;
  }
}

class _Attempts {
  int value = 0;
}

class _RetryEvent extends BaseEvent<void> {
  final _attempts = _Attempts();
  int get attempts => _attempts.value;
  final failure = StateError('retry formatter');
  @override
  RetryPolicy get retryPolicy => const RetryPolicy(
    maxAttempts: 1,
    backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
  );
  @override
  BaseError buildError(
    Object error,
    StackTrace? stackTrace,
    EventManager<void> manager,
  ) {
    if (attempts > 1) throw failure;
    return super.buildError(error, stackTrace, manager);
  }

  @override
  void buildAction(EventManager<void> manager) {
    _attempts.value++;
    throw StateError('action $attempts');
  }
}

class _CancellingBackoff implements RetryBackoff {
  _CancellingBackoff(this.cancel);
  final void Function() cancel;
  @override
  Duration delay(int attempt) {
    cancel();
    return const Duration(milliseconds: 1);
  }
}

class _CancellingEvent extends BaseEvent<void> {
  _CancellingEvent(this.phase);
  final String phase;
  @override
  RetryPolicy get retryPolicy => RetryPolicy(
    maxAttempts: 1,
    backoff: phase == 'delay'
        ? _CancellingBackoff(cancel)
        : const RetryBackoff.constant(Duration(milliseconds: 1)),
    retryIf: (_) {
      if (phase == 'predicate') cancel();
      return true;
    },
  );
  @override
  BaseError buildError(
    Object error,
    StackTrace? stackTrace,
    EventManager<void> manager,
  ) {
    if (phase == 'builder') cancel();
    return super.buildError(error, stackTrace, manager);
  }

  @override
  void buildAction(EventManager<void> manager) => throw StateError('action');
}

class _SuccessEvent extends BaseEvent<void> {
  @override
  int buildAction(EventManager<void> manager) => 42;
}

void main() {
  for (final hook in _Hook.values) {
    test('sync ${hook.name} failure releases ownership and propagates', () {
      final logger = EventLogger<void>()..isEnabled = false;
      final manager = EventManager<void>(logger: logger);
      addTearDown(() {
        manager.dispose();
        logger.dispose();
      });
      final event = _Event(hook: hook);
      expect(
        () => manager.addEventToQueue(event),
        throwsA(same(event.failure)),
      );
      expect(manager.ownedAdmissionCount, 0);
      expect(manager.activeEventCount, 0);
      expect(event.isCancelled, isTrue);
      expect(logger.trackedEventCount, 0);
    });

    test(
      'async ${hook.name} failure reaches the caller without duplicate errors',
      () async {
        final logger = EventLogger<void>()..isEnabled = false;
        final manager = EventManager<void>(logger: logger);
        addTearDown(() {
          manager.dispose();
          logger.dispose();
        });
        final event = _Event(hook: hook, asynchronous: true);
        await expectLater(
          manager.addEventToQueue(event),
          throwsA(same(event.failure)),
        );
        await Future<void>.delayed(Duration.zero);
        expect(manager.ownedAdmissionCount, 0);
        expect(manager.activeEventCount, 0);
        expect(event.isCancelled, isTrue);
        expect(logger.trackedEventCount, 0);
      },
    );
  }

  test('retry timer hook failure completes the original result once', () {
    fakeAsync((clock) {
      final manager = EventManager<void>();
      final event = _RetryEvent();
      Object? observed;
      final result = manager.addEventToQueue(event);
      unawaited(
        Future<Object?>.value(result).then<void>(
          (_) {},
          onError: (Object error, StackTrace stack) => observed = error,
        ),
      );
      clock
        ..elapse(const Duration(milliseconds: 1))
        ..flushMicrotasks();
      expect(observed, same(event.failure));
      expect(event.attempts, 2);
      expect(manager.ownedAdmissionCount, 0);
      expect(manager.activeEventCount, 0);
      expect(clock.nonPeriodicTimerCount, 0);
      manager.dispose();
    });
  });

  test(
    'throwing retry observer prevents the timer and releases subscriptions',
    () {
      fakeAsync((clock) {
        final logger = EventLogger<void>()..isEnabled = false;
        final manager = EventManager<void>(logger: logger);
        final event = _RetryEvent();
        final failure = StateError('retry observer');
        event.listen(onRetry: (_, _) => throw failure);
        expect(() => manager.addEventToQueue(event), throwsA(same(failure)));
        expect(manager.ownedAdmissionCount, 0);
        expect(logger.trackedEventCount, 0);
        expect(clock.nonPeriodicTimerCount, 0);
        manager.dispose();
        logger.dispose();
      });
    },
  );
  test(
    'throwing completion callback preserves committed state and releases slots',
    () {
      final manager = EventManager<void>();
      addTearDown(manager.dispose);
      final event = _SuccessEvent();
      final failure = StateError('completion callback');
      expect(
        () => manager.addEventToQueue(event, onDone: (_, _) => throw failure),
        throwsA(same(failure)),
      );
      expect(event.state?.isCompleted, isTrue);
      expect(manager.ownedAdmissionCount, 0);
      expect(manager.activeEventCount, 0);
    },
  );

  test(
    'async callback reports once after the terminal result commits',
    () async {
      final errors = <Object>[];
      final failure = StateError('error callback');
      Object? result = 'pending';
      final manager = EventManager<void>();
      await runZonedGuarded(() async {
        result = await manager.addEventToQueue(
          _Event(asynchronous: true),
          onError: (_) => throw failure,
        );
        await Future<void>.delayed(Duration.zero);
      }, (error, stackTrace) => errors.add(error));
      expect(result, isNull);
      expect(errors, [failure]);
      expect(manager.ownedAdmissionCount, 0);
      expect(manager.activeEventCount, 0);
      manager.dispose();
    },
  );
  for (final phase in ['builder', 'predicate', 'delay']) {
    test('$phase cancellation cannot publish retry or retain a timer', () {
      fakeAsync((clock) {
        final manager = EventManager<void>();
        final event = _CancellingEvent(phase);
        var retries = 0;
        event.listen(onRetry: (_, _) => retries++);
        expect(manager.addEventToQueue(event), isNull);
        expect(event.isCancelled, isTrue);
        expect(retries, 0);
        expect(manager.ownedAdmissionCount, 0);
        expect(manager.activeEventCount, 0);
        expect(clock.nonPeriodicTimerCount, 0);
        manager.dispose();
      });
    });
  }

  for (final trigger in ['resumeEvents', 'clearEvents']) {
    test(
      'deferred retry throwing isPaused on $trigger aborts cleanly without '
      'skipping healthy sibling deferred retries',
      () {
        fakeAsync((clock) {
          final manager = EventManager<void>(
            mode: const Concurrent(),
            turnScheduler: (cb) => Timer(Duration.zero, cb).cancel,
          );

          final badBoom = StateError('deferred-paused-boom-$trigger');
          final bad = _ThrowingPausedRetryEvent(
            failOnceError: StateError('bad-first-attempt'),
            pausedError: badBoom,
          );
          final good = _RecoveringRetryEvent();

          Object? badObserved;
          Object? goodObserved;
          unawaited(
            Future<Object?>.value(manager.enqueue(bad)).then<void>(
              (_) {},
              onError: (Object error, StackTrace _) => badObserved = error,
            ),
          );
          unawaited(
            Future<Object?>.value(manager.enqueue(good)).then<void>(
              (value) => goodObserved = value,
            ),
          );

          // Let both first attempts run (retry delay is 50ms).
          clock
            ..elapse(const Duration(milliseconds: 10))
            ..flushMicrotasks();
          expect(bad.attempts, 1);
          expect(good.attempts, 1);

          // Pause while both retries are waiting on their 50ms retry timers,
          // then advance past the retry delay so both become deferred retries.
          manager.pauseEvents();
          clock
            ..elapse(const Duration(milliseconds: 60))
            ..flushMicrotasks();
          expect(bad.attempts, 1);
          expect(good.attempts, 1);

          bad.throwOnIsPaused = true;
          if (trigger == 'resumeEvents') {
            manager.resumeEvents();
          } else {
            manager.clearEvents();
          }

          clock
            ..elapse(const Duration(milliseconds: 10))
            ..flushMicrotasks();

          expect(badObserved, same(badBoom));
          expect(goodObserved, 'recovered');
          expect(good.attempts, 2);
          expect(manager.ownedAdmissionCount, 0);
          expect(manager.activeEventCount, 0);
          expect(clock.nonPeriodicTimerCount, 0);
          manager.dispose();
        });
      },
    );
  }

  test(
    'queued event throwing isPaused on resumeEvents fails cleanly without '
    'wedging the pump or blocking healthy events behind it',
    () async {
      final manager = EventManager<void>();
      addTearDown(manager.dispose);

      final badBoom = StateError('queued-paused-boom');
      final bad = _ThrowingPausedEvent(badBoom);
      final good = _NamedSuccessEvent('good-after-bad');

      manager.pauseEvents();
      final badFuture = Future<Object?>.value(manager.enqueue(bad));
      final goodFuture = Future<Object?>.value(manager.enqueue(good));

      bad.throwOnIsPaused = true;
      manager.resumeEvents();

      await expectLater(badFuture, throwsA(same(badBoom)));
      expect(await goodFuture, 'good-after-bad');
      expect(manager.queueLength, 0);
      expect(manager.ownedAdmissionCount, 0);
      expect(manager.activeEventCount, 0);

      // Subsequent events must continue executing normally.
      expect(
        await manager.enqueue(_NamedSuccessEvent('subsequent')),
        'subsequent',
      );
    },
  );

  test(
    'queued event throwing isPaused during _areRemainingPaused scan does not '
    'wedge pump',
    () async {
      final manager = EventManager<void>(
        maxBatchSize: 1,
        frameBudget: const Duration(microseconds: 1),
      );
      addTearDown(manager.dispose);

      final pausedToken = EventToken()..pause();
      final badBoom = StateError('scan-paused-boom');
      final pausedFirst = _TokenOverrideEvent(pausedToken, 'first');
      final bad = _ThrowingPausedEvent(badBoom);
      final good = _NamedSuccessEvent('good-tail');

      manager.pauseEvents();
      final firstFuture = Future<Object?>.value(manager.enqueue(pausedFirst));
      final badFuture = Future<Object?>.value(manager.enqueue(bad));
      final goodFuture = Future<Object?>.value(manager.enqueue(good));

      bad.throwOnIsPaused = true;
      manager.resumeEvents();

      await expectLater(badFuture, throwsA(same(badBoom)));
      expect(await goodFuture, 'good-tail');

      pausedToken.resume();
      expect(await firstFuture, 'first');
      expect(manager.ownedAdmissionCount, 0);
      expect(manager.activeEventCount, 0);
    },
  );

  test(
    'BaseEvent subclass overriding token getter respects cancellation, pause, '
    'canRetry, and fast-path bypass',
    () async {
      // 1. Paused manager: token cancelled before resumeEvents -> event is
      // cancelled and does NOT run.
      final manager = EventManager<void>();
      addTearDown(manager.dispose);

      final myToken = EventToken();
      final event = _TokenOverrideEvent(myToken, 'should-not-run');

      myToken.pause();
      expect(event.isPaused, isTrue);
      myToken.resume();
      expect(event.isPaused, isFalse);

      manager.pauseEvents();
      final result = Future<Object?>.value(manager.enqueue(event));
      myToken.cancel(reason: 'overridden-token-cancelled', retriable: false);
      expect(event.isCancelled, isTrue);
      expect(event.canRetry, isFalse);

      manager.resumeEvents();
      expect(await result, isNull);
      expect(event.runs, 0);
      expect(manager.ownedAdmissionCount, 0);

      // 2. Unpaused manager (fast-sync candidate): pre-cancelled overridden
      // token must NOT take fast sync path or run buildAction.
      final preCancelled = EventToken()..cancel(reason: 'already-cancelled');
      final fastCandidate = _TokenOverrideEvent(preCancelled, 'nope');
      expect(await manager.enqueue(fastCandidate), isNull);
      expect(fastCandidate.runs, 0);
      expect(fastCandidate.isCancelled, isTrue);
      expect(manager.ownedAdmissionCount, 0);

      // 3. Throwing token getter (initially or flipped inside buildAction)
      // must never deadlock _pump.
      final throwingTokenErr = StateError('token-getter-boom');
      final throwingInitial = _ThrowingTokenEvent(
        throwingTokenErr,
        throwInitially: true,
      );
      expect(
        () => manager.enqueue(throwingInitial),
        throwsA(same(throwingTokenErr)),
      );
      expect(manager.activeEventCount, 0);
      expect(
        await manager.enqueue(_NamedSuccessEvent('after-initial-throw')),
        'after-initial-throw',
      );

      final throwingAfterAction = _ThrowingTokenEvent(
        throwingTokenErr,
        throwInitially: false,
      );
      expect(
        () => manager.enqueue(throwingAfterAction),
        throwsA(same(throwingTokenErr)),
      );
      expect(manager.activeEventCount, 0);
      expect(manager.ownedAdmissionCount, 0);
      expect(
        await manager.enqueue(_NamedSuccessEvent('after-action-throw')),
        'after-action-throw',
      );
    },
  );

  group('Adversarial QA Pass 7 regressions', () {
    test(
      'P0 #1: _QueuedEvent._fromRunningFast throwing at all 4 promotion sites '
      'never deadlocks pump or leaks unhandled async rejections',
      () async {
        // Site 1: _handleFastSyncThrowNoDone (no onDone, sync throw + retry)
        // Site 1b: _runFastLoggedNoDone -> _handleFastSyncThrowNoDone
        // Site 2: _promoteFastAsyncNoDone (no onDone, async return)
        // Site 3: _addFastEvent sync throw + retry (with onDone)
        // Site 4: _addFastEvent async return (with onDone)
        for (final site in [
          'syncNoDone',
          'syncLoggedNoDone',
          'asyncNoDone',
          'syncWithDone',
          'asyncWithDone',
        ]) {
          final zoneErrors = <Object>[];
          await runZonedGuarded(() async {
            final logger = site == 'syncLoggedNoDone'
                ? EventLogger<void>(output: const MultiOutput([]))
                : null;
            final manager = EventManager<void>(logger: logger);

            final boom = StateError('fromRunningFast-$site');
            final isAsyncSite =
                site == 'asyncNoDone' || site == 'asyncWithDone';
            final withDone = site == 'syncWithDone' || site == 'asyncWithDone';
            final abandonedFuture = Completer<Object?>();
            final event = _PromoteThrowTokenEvent(
              boom,
              asyncFuture: isAsyncSite ? abandonedFuture.future : null,
              // For sync throw + retry:
              // - syncNoDone / syncWithDone: retryPolicy arms counting; next
              //   read is _isFastCancelled after retryPolicy (1), then
              //   _fromRunningFast -> attach (2).
              // - syncLoggedNoDone: retryPolicy arms counting; reads are
              //   _isFastCancelled after retryPolicy (1), observeEvent in
              //   _materializeFastToTracked (2), _isFastCancelled after
              //   materialize (3), _isFastCancelled in
              //   _handleFastSyncThrowNoDone (4), then _fromRunningFast ->
              //   attach (5).
              // For async return:
              // - asyncNoDone (with timeout so inline fast async is skipped):
              //   buildAction arms counting; reads are _isFastCancelled at
              //   entry (1), _isFastCancelled before _fromRunningFast (2), then
              //   _fromRunningFast -> attach (3).
              // - asyncWithDone: buildAction arms counting; reads are
              //   _isFastCancelled (1), then _fromRunningFast -> attach (2).
              throwOnArmedRead: switch (site) {
                'syncNoDone' => 2,
                'syncLoggedNoDone' => 5,
                'asyncNoDone' => 3,
                'syncWithDone' => 2,
                'asyncWithDone' => 2,
                _ => throw AssertionError(site),
              },
              timeoutDuration: site == 'asyncNoDone'
                  ? const Duration(seconds: 5)
                  : null,
            );

            expect(
              () => withDone
                  ? manager.enqueue(event, onDone: (_, _) {})
                  : manager.enqueue(event),
              throwsA(same(boom)),
              reason: 'site=$site must rethrow promotion failure',
            );

            if (isAsyncSite) {
              // Completing the abandoned action Future with an error must NOT
              // leak an unhandled zone rejection (action.ignore() ran).
              abandonedFuture.completeError(StateError('abandoned-$site'));
              await Future<void>.delayed(Duration.zero);
            }

            expect(
              manager.activeEventCount,
              0,
              reason: 'site=$site activeEventCount',
            );
            expect(
              manager.ownedAdmissionCount,
              0,
              reason: 'site=$site ownedAdmissionCount',
            );
            if (logger != null) {
              expect(
                logger.trackedEventCount,
                0,
                reason: 'site=$site trackedEventCount',
              );
            }

            // Subsequent events must execute normally (pump is not deadlocked).
            expect(
              await manager.enqueue(_NamedSuccessEvent('ok-$site')),
              'ok-$site',
              reason: 'site=$site subsequent enqueue',
            );

            // disposeAsync() must complete cleanly without hanging.
            await manager.disposeAsync();
            logger?.dispose();
          }, (error, _) => zoneErrors.add(error));

          expect(
            zoneErrors,
            isEmpty,
            reason: 'site=$site must produce 0 uncaught zone errors',
          );
        }
      },
    );

    test(
      'P0 #2: synchronous failQueued inside enqueue rejects returned Future '
      'with 0 uncaught zone errors',
      () async {
        for (final mode in ['rateLimited', 'loggedNoDone', 'loggedWithDone']) {
          final zoneErrors = <Object>[];
          await runZonedGuarded(() async {
            final logger = mode == 'rateLimited'
                ? null
                : EventLogger<void>(output: const MultiOutput([]));
            final manager = mode == 'rateLimited'
                ? EventManager<void>(
                    mode: const RateLimited(
                      limit: 2,
                      window: Duration(milliseconds: 50),
                    ),
                  )
                : EventManager<void>(logger: logger);

            final boom = StateError('sync-failQueued-$mode');
            final bad = _ThrowingPausedEvent(boom)..throwOnIsPaused = true;
            // For loggedNoDone/loggedWithDone, force the slow queued path by
            // attaching a listener so _canRunFastSyncCore is false.
            if (mode != 'rateLimited') {
              bad.listen();
            }

            Object? caught;
            try {
              if (mode == 'loggedWithDone') {
                await manager.enqueue(bad, onDone: (_, _) {});
              } else {
                await manager.enqueue(bad);
              }
            } on Object catch (e) {
              caught = e;
            }
            await Future<void>.delayed(Duration.zero);

            expect(caught, same(boom), reason: 'mode=$mode');
            expect(manager.activeEventCount, 0, reason: 'mode=$mode');
            expect(manager.ownedAdmissionCount, 0, reason: 'mode=$mode');
            expect(manager.queueLength, 0, reason: 'mode=$mode');
            if (logger != null) {
              expect(logger.trackedEventCount, 0, reason: 'mode=$mode');
            }
            expect(
              await manager.enqueue(_NamedSuccessEvent('after-$mode')),
              'after-$mode',
              reason: 'mode=$mode subsequent enqueue',
            );
            await manager.disposeAsync();
            logger?.dispose();
          }, (error, _) => zoneErrors.add(error));

          expect(
            zoneErrors,
            isEmpty,
            reason: 'mode=$mode must produce 0 uncaught zone errors',
          );
        }
      },
    );

    test(
      'P1 #3: EventLogger.observeEvent does not leak state listener when '
      'event.token throws',
      () {
        final logger = EventLogger<void>(output: const MultiOutput([]));
        addTearDown(logger.dispose);
        final boom = StateError('observeEvent-token-boom');
        final event = _ThrowingTokenEvent(boom, throwInitially: true);

        expect(() => logger.addEvent(event), throwsA(same(boom)));
        expect(event.stateController.listenerCount, 0);
        expect(logger.trackedEventCount, 0);
      },
    );

    test(
      'P1 #4: _runFastLoggedNoDone does not leak EventLogger.trackedEventCount '
      'when completion listener throws',
      () async {
        final logger = EventLogger<void>(output: const MultiOutput([]));
        final manager = EventManager<void>(logger: logger);
        addTearDown(() async {
          await manager.disposeAsync();
          logger.dispose();
        });

        final boom = StateError('fast-logged-onDone-boom');
        final event = _AttachThrowingDoneListenerEvent(boom);

        expect(() => manager.enqueue(event), throwsA(same(boom)));
        expect(logger.trackedEventCount, 0);
        expect(manager.activeEventCount, 0);
        expect(manager.ownedAdmissionCount, 0);
        expect(event.state, isA<EventComplete>());

        expect(
          await manager.enqueue(_NamedSuccessEvent('after-logged-throw')),
          'after-logged-throw',
        );
        expect(logger.trackedEventCount, 0);
      },
    );

    test(
      'P1 #5: fast-path mid-action token cancellation transitions state to '
      'EventCancel and fires onCancel',
      () async {
        for (final variant in [
          'unloggedSync',
          'loggedSync',
          'withDoneSync',
          'unloggedAsyncInline',
          'unloggedAsyncPromoted',
        ]) {
          final logger = variant == 'loggedSync'
              ? EventLogger<void>(output: const MultiOutput([]))
              : null;
          final manager = EventManager<void>(logger: logger);
          final cancelReasons = <Object?>[];
          final cancelToken = EventToken()
            ..cancel(reason: 'mid-action-$variant', retriable: false);

          final completer = Completer<Object?>();
          final event = _MidActionTokenCancelEvent(
            cancelToken: cancelToken,
            asyncCompleter:
                variant == 'unloggedAsyncInline' ||
                    variant == 'unloggedAsyncPromoted'
                ? completer
                : null,
            cancelDuringBuild: variant != 'unloggedAsyncInline',
            timeoutDuration: variant == 'unloggedAsyncPromoted'
                ? const Duration(seconds: 5)
                : null,
            onCancelObserved: cancelReasons.add,
          );

          final futureOr = variant == 'withDoneSync'
              ? manager.enqueue(event, onDone: (_, _) {})
              : manager.enqueue(event);

          if (variant == 'unloggedAsyncInline') {
            event.armCancelledToken();
            completer.complete('ignored');
          } else if (variant == 'unloggedAsyncPromoted') {
            completer.complete('ignored');
          }

          expect(await futureOr, isNull, reason: 'variant=$variant');
          if (variant == 'unloggedAsyncPromoted') {
            // Physical future settles asynchronously after logical cancel.
            await Future<void>.delayed(Duration.zero);
          }
          expect(
            event.state,
            isA<EventCancel>()
                .having((s) => s.reason, 'reason', 'mid-action-$variant')
                .having((s) => s.retriable, 'retriable', false),
            reason: 'variant=$variant must transition to EventCancel',
          );
          expect(
            cancelReasons,
            ['mid-action-$variant'],
            reason: 'variant=$variant must fire onCancel',
          );
          expect(manager.activeEventCount, 0, reason: 'variant=$variant');
          expect(manager.ownedAdmissionCount, 0, reason: 'variant=$variant');
          if (logger != null) {
            expect(logger.trackedEventCount, 0, reason: 'variant=$variant');
          }
          await manager.disposeAsync();
          logger?.dispose();
        }
      },
    );

    test(
      'P1 #6: fast path matches slow path when retryPolicy cancels event or '
      'disposes manager',
      () async {
        for (final sideEffect in ['cancelEvent', 'disposeManager']) {
          for (final path in [
            'slow',
            'fastNoDone',
            'fastLoggedNoDone',
            'fastWithDone',
          ]) {
            final logger = path == 'fastLoggedNoDone'
                ? EventLogger<void>(output: const MultiOutput([]))
                : null;
            final manager = path == 'slow'
                ? EventManager<void>(
                    mode: const RateLimited(
                      limit: 10,
                      window: Duration(milliseconds: 50),
                    ),
                  )
                : EventManager<void>(logger: logger);

            var onErrorCalls = 0;
            final event = _RetryPolicySideEffectEvent(
              onReadPolicy: (e, m) {
                if (sideEffect == 'cancelEvent') {
                  e.cancel(reason: 'policy-cancelled', retriable: false);
                } else {
                  m.dispose();
                }
              },
            );

            final Object? result;
            if (path == 'fastWithDone') {
              result = await manager.enqueue(
                event,
                onDone: (_, _) {},
                onError: (_) => onErrorCalls++,
              );
            } else {
              result = await manager.enqueue(
                event,
                onError: (_) => onErrorCalls++,
              );
            }

            expect(
              result,
              isNull,
              reason: '$sideEffect/$path must return null without rethrowing',
            );
            expect(
              onErrorCalls,
              0,
              reason: '$sideEffect/$path must not call onError',
            );
            expect(
              event.state,
              isA<EventCancel>(),
              reason: '$sideEffect/$path must end in EventCancel',
            );
            expect(
              manager.activeEventCount,
              0,
              reason: '$sideEffect/$path activeEventCount',
            );
            expect(
              manager.ownedAdmissionCount,
              0,
              reason: '$sideEffect/$path ownedAdmissionCount',
            );
            if (logger != null) {
              expect(
                logger.trackedEventCount,
                0,
                reason: '$sideEffect/$path trackedEventCount',
              );
            }
            if (sideEffect == 'cancelEvent') {
              expect(
                await manager.enqueue(_NamedSuccessEvent('ok-$path')),
                'ok-$path',
                reason: '$sideEffect/$path subsequent enqueue',
              );
            }
            await manager.disposeAsync();
            logger?.dispose();
          }
        }
      },
    );
  });

  group('Adversarial QA Pass 8 regressions', () {
    test(
      'P0 #1: _isFastCancelled catches token calling manager.dispose() '
      'without materializing logger group or leaking timers',
      () async {
        for (final mode in ['async', 'sync', 'syncThrow']) {
          final zoneErrors = <Object>[];
          await runZonedGuarded(() async {
            final logger = EventLogger<void>(output: const MultiOutput([]));
            final manager = EventManager<void>(logger: logger);
            addTearDown(() async {
              await manager.disposeAsync();
              logger.dispose();
            });

            final pending = Completer<Object?>();
            final syncErr = StateError('sync-throw-before-dispose');
            final event = _DisposeInTokenEvent(
              mode: mode,
              pendingFuture: pending.future,
              syncError: syncErr,
            );

            final res = await manager.enqueue(event);
            expect(res, isNull, reason: 'mode=$mode must resolve to null');

            if (mode == 'async') {
              pending.complete('late');
              await Future<void>.delayed(Duration.zero);
            }

            expect(manager.isDisposed, isTrue, reason: 'mode=$mode');
            expect(
              event.state,
              isA<EventCancel>().having((s) => s.retriable, 'retriable', false),
              reason: 'mode=$mode must transition to non-retriable EventCancel',
            );
            expect(
              logger.trackedEventCount,
              0,
              reason: 'mode=$mode must not leak trackedEventCount',
            );
            expect(
              logger.activeGroupCount,
              0,
              reason: 'mode=$mode must not leak activeGroupCount / 5-min timer',
            );
            expect(manager.activeEventCount, 0, reason: 'mode=$mode');
            expect(manager.ownedAdmissionCount, 0, reason: 'mode=$mode');
            await manager.disposeAsync();
          }, (error, _) => zoneErrors.add(error));

          expect(zoneErrors, isEmpty, reason: 'mode=$mode zone errors');
        }
      },
    );

    test(
      'P1 #5: throwing token.cancelData still transitions fast-path events to '
      'non-retriable EventCancel',
      () async {
        for (final variant in [
          'unloggedSync',
          'loggedSync',
          'withDoneSync',
          'unloggedSyncThrow',
          'unloggedAsyncInline',
          'unloggedAsyncPromoted',
        ]) {
          final zoneErrors = <Object>[];
          await runZonedGuarded(() async {
            final logger = variant == 'loggedSync'
                ? EventLogger<void>(output: const MultiOutput([]))
                : null;
            final manager = EventManager<void>(logger: logger);
            addTearDown(() async {
              await manager.disposeAsync();
              logger?.dispose();
            });

            final cancelDataErr = StateError('cancelData-boom-$variant');
            final badToken = _ThrowingCancelDataToken(cancelDataErr);
            final completer = Completer<Object?>();
            final syncThrowErr = StateError('action-boom-$variant');

            final isAsync =
                variant == 'unloggedAsyncInline' ||
                variant == 'unloggedAsyncPromoted';
            final event = _MidActionBadCancelTokenEvent(
              badToken: badToken,
              armDuringBuild: variant != 'unloggedAsyncInline',
              asyncCompleter: isAsync ? completer : null,
              timeoutDuration: variant == 'unloggedAsyncPromoted'
                  ? const Duration(seconds: 5)
                  : null,
              throwInBuild: variant == 'unloggedSyncThrow'
                  ? syncThrowErr
                  : null,
            );

            final future = variant == 'withDoneSync'
                ? manager.enqueue(event, onDone: (_, _) {})
                : manager.enqueue(event);
            if (variant == 'unloggedAsyncInline') {
              event.armToken();
              completer.complete('ignored');
            } else if (variant == 'unloggedAsyncPromoted') {
              completer.complete('ignored');
            }
            expect(await future, isNull, reason: 'variant=$variant');

            await Future<void>.delayed(Duration.zero);

            expect(
              event.state,
              isA<EventCancel>().having((s) => s.retriable, 'retriable', false),
              reason: 'variant=$variant must transition to EventCancel',
            );
            expect(event.isUsed, isTrue, reason: 'variant=$variant isUsed');
            expect(manager.activeEventCount, 0, reason: 'variant=$variant');
            expect(manager.ownedAdmissionCount, 0, reason: 'variant=$variant');
            if (logger != null) {
              expect(logger.trackedEventCount, 0, reason: 'variant=$variant');
            }

            // Manager remains healthy after throwing cancelData.
            expect(
              await manager.enqueue(_NamedSuccessEvent('after-$variant')),
              'after-$variant',
              reason: 'variant=$variant subsequent enqueue',
            );
          }, (error, _) => zoneErrors.add(error));

          expect(
            zoneErrors,
            contains(
              isA<StateError>().having(
                (e) => e.message,
                'message',
                'cancelData-boom-$variant',
              ),
            ),
            reason: 'variant=$variant must report cancelData error to zone',
          );
        }
      },
    );

    test(
      'P1 #6: overridden isPaused => true stays paused on fast paths '
      'identically to slow path, and throwing isPaused falls back safely',
      () async {
        for (final path in ['unlogged', 'logged', 'withDone', 'slow']) {
          final logger = path == 'logged'
              ? EventLogger<void>(output: const MultiOutput([]))
              : null;
          final manager = path == 'slow'
              ? EventManager<void>(
                  mode: const RateLimited(
                    limit: 10,
                    window: Duration(milliseconds: 50),
                  ),
                )
              : EventManager<void>(logger: logger);
          addTearDown(() async {
            await manager.disposeAsync();
            logger?.dispose();
          });

          final event = _CustomPausedEvent();
          var doneCalled = false;
          final pending = path == 'withDone'
              ? manager.enqueue(event, onDone: (_, _) => doneCalled = true)
              : manager.enqueue(event);

          await Future<void>.delayed(Duration.zero);
          expect(
            event.ran,
            isFalse,
            reason: 'path=$path must not run while isPaused == true',
          );
          expect(manager.queueLength, 1, reason: 'path=$path queueLength');
          expect(doneCalled, isFalse, reason: 'path=$path doneCalled');

          // Unpause and trigger queue resume.
          event.paused = false;
          manager
            ..pauseEvents()
            ..resumeEvents();

          expect(await pending, 'resumed-ok', reason: 'path=$path result');
          expect(event.ran, isTrue, reason: 'path=$path ran');
          if (path == 'withDone') {
            expect(doneCalled, isTrue, reason: 'path=$path doneCalled');
          }
          expect(manager.queueLength, 0, reason: 'path=$path queueLength');
          expect(manager.activeEventCount, 0, reason: 'path=$path active');
        }

        // Throwing isPaused getter must not bypass pause or crash admission
        // silently; it falls back cleanly to the slow path.
        final zoneErrors = <Object>[];
        await runZonedGuarded(() async {
          final manager = EventManager<void>();
          addTearDown(manager.disposeAsync);
          final boom = StateError('isPaused-boom');
          final throwing = _ThrowingIsPausedEvent(boom);
          final res = manager.enqueue(throwing);
          expect(res, isA<Future<Object?>>());
          await expectLater(res, throwsA(same(boom)));
          expect(throwing.ran, isFalse);
          expect(manager.activeEventCount, 0);
          expect(
            await manager.enqueue(_NamedSuccessEvent('after-paused-throw')),
            'after-paused-throw',
          );
        }, (error, _) => zoneErrors.add(error));
        expect(zoneErrors, isEmpty);
      },
    );

    test(
      'P1 #7: retryPolicy matches slow path (never read on async success, '
      'dynamic async retryPolicy retries, sync throw reads [buildError, '
      'retryPolicy] once in exact order)',
      () async {
        // (a) Async success NEVER reads retryPolicy.
        for (final slow in [false, true]) {
          final manager = slow
              ? EventManager<void>(
                  mode: const RateLimited(
                    limit: 10,
                    window: Duration(milliseconds: 50),
                  ),
                )
              : EventManager<void>();
          addTearDown(manager.disposeAsync);

          final event = _AsyncSuccessNoPolicyReadEvent();
          expect(
            await manager.enqueue(event),
            'async-ok',
            reason: 'slow=$slow',
          );
          expect(
            event.retryPolicyReads,
            0,
            reason: 'slow=$slow async success must never read retryPolicy',
          );
          expect(manager.activeEventCount, 0, reason: 'slow=$slow');
        }

        // (b) Dynamic async retryPolicy created during await retries cleanly.
        for (final slow in [false, true]) {
          final manager = slow
              ? EventManager<void>(
                  mode: const RateLimited(
                    limit: 10,
                    window: Duration(milliseconds: 50),
                  ),
                )
              : EventManager<void>();
          addTearDown(manager.disposeAsync);

          final event = _DynamicAsyncRetryEvent();
          expect(
            await manager.enqueue(event),
            'recovered-async',
            reason: 'slow=$slow',
          );
          expect(event.attempts, 2, reason: 'slow=$slow attempts');
          expect(
            event.hookOrder,
            ['buildError', 'retryPolicy'],
            reason: 'slow=$slow hook order',
          );
          expect(manager.activeEventCount, 0, reason: 'slow=$slow');
          expect(manager.ownedAdmissionCount, 0, reason: 'slow=$slow');
        }

        // (c) Sync throw evaluates [buildError, retryPolicy] once in
        // exact order.
        for (final withRetry in [false, true]) {
          for (final path in [
            'slow',
            'fastNoDone',
            'fastLoggedNoDone',
            'fastWithDone',
          ]) {
            final logger = path == 'fastLoggedNoDone'
                ? EventLogger<void>(output: const MultiOutput([]))
                : null;
            final manager = path == 'slow'
                ? EventManager<void>(
                    mode: const RateLimited(
                      limit: 10,
                      window: Duration(milliseconds: 50),
                    ),
                  )
                : EventManager<void>(logger: logger);
            addTearDown(() async {
              await manager.disposeAsync();
              logger?.dispose();
            });

            final event = _OrderedHookSyncThrowEvent(withRetry: withRetry);
            BaseError? capturedError;
            final Object? result;
            if (path == 'fastWithDone') {
              result = await manager.enqueue(
                event,
                onDone: (_, _) {},
                onError: (e) => capturedError = e,
              );
            } else {
              result = await manager.enqueue(
                event,
                onError: (e) => capturedError = e,
              );
            }

            expect(
              event.hookOrder,
              ['buildError', 'retryPolicy'],
              reason: 'withRetry=$withRetry path=$path exact hook order',
            );
            if (withRetry) {
              expect(
                result,
                'recovered-sync',
                reason: 'withRetry=$withRetry path=$path',
              );
              expect(event.attempts, 2, reason: 'path=$path');
              expect(capturedError, isNull, reason: 'path=$path');
            } else {
              expect(result, isNull, reason: 'path=$path');
              expect(capturedError, isNotNull, reason: 'path=$path');
            }
            expect(manager.activeEventCount, 0, reason: 'path=$path');
            expect(manager.ownedAdmissionCount, 0, reason: 'path=$path');
            if (logger != null) {
              expect(logger.trackedEventCount, 0, reason: 'path=$path');
            }
          }
        }
      },
    );

    test(
      'P1 #8: re-entrant enqueue(self) inside onDone listener in '
      '_runFastLoggedNoDone emits both log groups matching slow path',
      () async {
        for (final maxHistory in [null, 1]) {
          Future<List<String>> runCase({required bool forceTracked}) async {
            final output = _CaptureGroupOutput();
            final logger = EventLogger<void>(
              output: output,
              maxHistorySize: maxHistory,
            );
            final manager = EventManager<void>(logger: logger);
            addTearDown(() async {
              await manager.disposeAsync();
              logger.dispose();
            });

            final event = _ReentrantOnDoneSelfEvent();
            if (forceTracked) event.stateController;
            expect(await manager.enqueue(event), 'run-1');
            await Future<void>.delayed(Duration.zero);

            expect(event.runs, 2);
            expect(logger.trackedEventCount, 0);
            expect(logger.activeGroupCount, 0);
            expect(
              logger.eventCount,
              maxHistory == 1 ? 1 : 2,
              reason: 'maxHistory=$maxHistory forceTracked=$forceTracked',
            );
            return output.groups.map((g) => g.$2.last.message ?? '').toList();
          }

          final fastGroups = await runCase(forceTracked: false);
          final slowGroups = await runCase(forceTracked: true);
          expect(
            fastGroups,
            slowGroups,
            reason: 'maxHistory=$maxHistory fast must match slow',
          );
          expect(
            fastGroups,
            ['run-1', 'run-2'],
            reason: 'maxHistory=$maxHistory must emit both groups',
          );
        }
      },
    );
  });

  group('Adversarial QA Pass 9 regressions', () {
    test(
      'P0 #3: EventAdmission._runAsync() arms zero timeout timers when '
      'already terminated/disposed/cancelled before or during timeout read',
      () {
        for (final path in ['slow', 'fastPromoted']) {
          for (final trigger in [
            'disposeInBuild',
            'tokenCancelInBuild',
            'disposeInTimeoutGetter',
          ]) {
            fakeAsync((clock) {
              final manager = EventManager<void>(
                turnScheduler: _timerTurn,
                batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
                logger: EventLogger<void>()..isEnabled = false,
              );
              final hanging = Completer<Object?>();
              final token = EventToken();
              final event = _DisposeOrCancelAsyncTimeoutEvent(
                hangingFuture: hanging.future,
                trigger: trigger,
                cancelToken: token,
                attachTokenUpfront: path == 'slow',
              );
              if (path == 'slow') {
                event.stateController;
              }

              Object? resolved = const Object();
              unawaited(
                Future<Object?>.value(manager.enqueue(event)).then((v) {
                  resolved = v;
                }),
              );
              clock.flushMicrotasks();

              expect(
                resolved,
                isNull,
                reason: '$path/$trigger must resolve logically to null',
              );
              expect(
                clock.pendingTimers,
                isEmpty,
                reason: '$path/$trigger must arm ZERO timeout timers',
              );

              if (!manager.isDisposed) {
                manager.dispose();
              }
              clock.flushMicrotasks();
              expect(
                clock.pendingTimers,
                isEmpty,
                reason: '$path/$trigger post-dispose timers must be 0',
              );
            });
          }
        }
      },
    );

    test(
      'P0 #3 (real Zone timers): disposed/cancelled async timeout event '
      'creates zero real timers',
      () async {
        for (final path in ['slow', 'fastPromoted']) {
          var createdTimers = 0;
          await runZoned(
            () async {
              final manager = EventManager<void>();
              final hanging = Completer<Object?>();
              final event = _DisposeOrCancelAsyncTimeoutEvent(
                hangingFuture: hanging.future,
                trigger: 'disposeInBuild',
                cancelToken: EventToken(),
                attachTokenUpfront: path == 'slow',
              );
              if (path == 'slow') event.stateController;

              final res = await manager.enqueue(event);
              expect(res, isNull, reason: 'path=$path');
              expect(manager.isDisposed, isTrue, reason: 'path=$path');
            },
            zoneSpecification: ZoneSpecification(
              createTimer: (self, parent, zone, duration, f) {
                createdTimers++;
                return parent.createTimer(zone, duration, f);
              },
            ),
          );
          expect(
            createdTimers,
            0,
            reason: 'path=$path must create zero real Timer handles',
          );
        }
      },
    );

    test(
      'P0 #4: _driveFastAsyncNoDone resolves caller Future immediately on '
      'logical timeout or cancel of retried fast-async event',
      () {
        // Deterministic FakeAsync verification of logical settlement vs
        // physical slot retention.
        fakeAsync((clock) {
          final manager = EventManager<void>(
            turnScheduler: _timerTurn,
            batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
          );
          final attempt2Completer = Completer<Object?>();
          final event = _RetriedFastAsyncTimeoutEvent(
            attempt2Future: attempt2Completer.future,
            attempt2Timeout: const Duration(milliseconds: 20),
          );

          var callerSettled = false;
          Object? callerValue = const Object();
          unawaited(
            Future<Object?>.value(manager.enqueue(event)).then((value) {
              callerSettled = true;
              callerValue = value;
            }),
          );

          // Let attempt 1 fail asynchronously and retry backoff + attempt 2
          // timeout elapse while attempt2Completer stays unresolved.
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 5))
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 25))
            ..flushMicrotasks();

          expect(event.attempts, 2);
          expect(event.isCancelled, isTrue);
          expect(
            callerSettled,
            isTrue,
            reason: 'caller Future must settle on logical timeout (no hang)',
          );
          expect(callerValue, isNull);
          expect(manager.physicalActionCount, 1);
          expect(clock.pendingTimers, isEmpty);

          // Settling the physical future releases the physical slot cleanly.
          attempt2Completer.complete('late');
          clock.flushMicrotasks();
          expect(manager.physicalActionCount, 0);
          expect(manager.activeEventCount, 0);
          manager.dispose();
          clock.flushMicrotasks();
        });
      },
    );

    test(
      'P0 #4 (real async): retried fast-async event resolves immediately on '
      'attempt-2 timeout without hanging',
      () async {
        final manager = EventManager<void>();
        addTearDown(() async {
          manager.dispose();
        });
        final hanging = Completer<Object?>();
        final event = _RetriedFastAsyncTimeoutEvent(
          attempt2Future: hanging.future,
          attempt2Timeout: const Duration(milliseconds: 20),
        );

        final res = await Future<Object?>.value(
          manager.enqueue(event),
        ).timeout(const Duration(seconds: 2));
        expect(res, isNull);
        expect(event.attempts, 2);
        expect(event.isCancelled, isTrue);
        hanging.complete('late');
        await manager.disposeAsync();
      },
    );

    test(
      'P0 #5: _materializeFastToTracked leaks zero tracked events, active '
      'groups, or 5-minute groupTimeout timers when metadata cancels/disposes',
      () {
        for (final mode in ['asyncReturn', 'syncThrowRetry']) {
          for (final action in ['cancelEvent', 'disposeManager']) {
            fakeAsync((clock) {
              final logger = EventLogger<void>(output: const MultiOutput([]));
              final manager = EventManager<void>(
                logger: logger,
                turnScheduler: _timerTurn,
                batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
              );
              final pending = Completer<Object?>();
              final event = _MetadataCancellingFastEvent(
                mode: mode,
                sideEffect: action,
                pendingFuture: pending.future,
              );

              var resolved = false;
              Object? value = const Object();
              unawaited(
                Future<Object?>.value(manager.enqueue(event)).then((v) {
                  resolved = true;
                  value = v;
                }),
              );
              clock.flushMicrotasks();

              expect(resolved, isTrue, reason: '$mode/$action must resolve');
              expect(value, isNull, reason: '$mode/$action must return null');
              expect(
                logger.trackedEventCount,
                0,
                reason: '$mode/$action must not leak trackedEventCount',
              );
              expect(
                logger.activeGroupCount,
                0,
                reason: '$mode/$action must not open LogGroup',
              );
              expect(
                clock.pendingTimers,
                isEmpty,
                reason: '$mode/$action must not leak 5-minute groupTimeout',
              );

              if (mode == 'asyncReturn') {
                pending.complete('late');
                clock.flushMicrotasks();
              }
              expect(manager.activeEventCount, 0, reason: '$mode/$action');
              expect(manager.ownedAdmissionCount, 0, reason: '$mode/$action');
              if (!manager.isDisposed) manager.dispose();
              logger.dispose();
              clock.flushMicrotasks();
            });
          }
        }
      },
    );

    test(
      'P1 #8: fast-path fallback invokes event.isEnabled(this) exactly once '
      'across unlogged, logged, and withDone paths',
      () async {
        for (final path in ['unlogged', 'logged', 'withDone']) {
          for (final fallback in ['stateController', 'token', 'paused']) {
            final logger = path == 'logged'
                ? EventLogger<void>(output: const MultiOutput([]))
                : null;
            final manager = EventManager<void>(logger: logger);
            addTearDown(() async {
              await manager.disposeAsync();
              logger?.dispose();
            });

            final event = _OneShotIsEnabledFallbackEvent(fallback: fallback);
            Object? onDoneValue;
            final future = path == 'withDone'
                ? manager.enqueue(event, onDone: (_, v) => onDoneValue = v)
                : manager.enqueue(event);

            if (fallback == 'paused') {
              await Future<void>.delayed(Duration.zero);
              expect(event.isEnabledCalls, 1, reason: '$path/$fallback');
              expect(event.ran, isFalse, reason: '$path/$fallback');
              event.unpause();
              manager.resumeEvents();
            }

            final result = await future;
            expect(
              event.isEnabledCalls,
              1,
              reason: '$path/$fallback must invoke isEnabled once',
            );
            expect(
              event.ran,
              isTrue,
              reason: '$path/$fallback must execute buildAction',
            );
            expect(result, 'ok', reason: '$path/$fallback');
            if (path == 'withDone') {
              expect(onDoneValue, 'ok', reason: '$path/$fallback onDone');
            }
          }
        }
      },
    );

    test(
      'P1 #9: sync buildAction throw with overridden isCancelled => true '
      'returns null without rethrowing across all 3 fast paths and slow path',
      () async {
        for (final path in [
          'slow',
          'fastNoDone',
          'fastLoggedNoDone',
          'fastWithDone',
        ]) {
          final logger = path == 'fastLoggedNoDone'
              ? EventLogger<void>(output: const MultiOutput([]))
              : null;
          final manager = EventManager<void>(logger: logger);
          addTearDown(() async {
            await manager.disposeAsync();
            logger?.dispose();
          });

          final event = _OverriddenCancelledSyncThrowEvent();
          if (path == 'slow') event.stateController;
          final result = path == 'fastWithDone'
              ? await manager.enqueue(event, onDone: (_, _) {})
              : await manager.enqueue(event);

          expect(
            result,
            isNull,
            reason: 'path=$path must return null instead of rethrowing',
          );
          expect(manager.activeEventCount, 0, reason: 'path=$path');
          expect(manager.ownedAdmissionCount, 0, reason: 'path=$path');
          if (logger != null) {
            expect(logger.trackedEventCount, 0, reason: 'path=$path');
            expect(logger.activeGroupCount, 0, reason: 'path=$path');
          }
          expect(
            await manager.enqueue(_NamedSuccessEvent('after-$path')),
            'after-$path',
            reason: 'path=$path manager remains healthy',
          );
        }
      },
    );

    test(
      'Pass 11 P0-1: EventAdmission._runAsync does not hang on Chrome '
      'Dart2WASM when _trackPhysicalFuture/beginInlineAction/trackAction '
      'throws with onSlotComplete == null',
      () async {
        // 1a. Public EventManager API repro: physicalCompletion returns a
        // custom Future whose .then() throws synchronously.
        for (final slowPath in [false, true]) {
          final thenBoom = StateError('throwing-then-boom-$slowPath');
          final uncaught = <Object>[];
          Object? caught;
          late EventManager<void> manager;
          late _ThrowingThenSettlementEvent ev;
          Object? afterResult;

          await runZonedGuarded(() async {
            manager = EventManager<void>();
            final actionCompleter = Completer<Object?>();
            ev = _ThrowingThenSettlementEvent(
              actionFuture: actionCompleter.future,
              thenBoom: thenBoom,
            );
            if (slowPath) ev.stateController;
            try {
              await Future<Object?>.value(
                manager.addEventToQueue(ev),
              ).timeout(const Duration(seconds: 2));
            } on Object catch (e) {
              caught = e;
            }
            // Rejecting the abandoned action future must not leak to Zone.
            actionCompleter.completeError(
              StateError('abandoned-p01-$slowPath'),
            );
            await Future<void>.delayed(Duration.zero);
            afterResult = await manager.enqueue(
              _NamedSuccessEvent('after-p01-$slowPath'),
            );
            await manager.disposeAsync().timeout(const Duration(seconds: 2));
          }, (error, _) => uncaught.add(error));

          expect(caught, same(thenBoom), reason: 'slowPath=$slowPath');
          expect(uncaught, isEmpty, reason: 'slowPath=$slowPath');
          expect(ev.isCancelled, isTrue, reason: 'slowPath=$slowPath');
          expect(manager.activeEventCount, 0, reason: 'slowPath=$slowPath');
          expect(manager.ownedAdmissionCount, 0, reason: 'slowPath=$slowPath');
          expect(
            afterResult,
            'after-p01-$slowPath',
            reason: 'slowPath=$slowPath',
          );
        }

        // 1b. Direct EventAdmission: beginInlineAction and trackAction throws
        // with onSlotComplete == null and waitForPhysical: true must reject
        // immediately without hanging on Chrome Dart2WASM.
        for (final mode in ['beginInline', 'trackAction']) {
          final boom = StateError('p01-$mode-boom');
          final uncaught = <Object>[];
          Object? caught;
          late _Pass11Admission admission;
          await runZonedGuarded(() async {
            final actionCompleter = Completer<Object?>();
            admission = _Pass11Admission(
              action: actionCompleter.future,
              throwOnBeginInline: mode == 'beginInline' ? boom : null,
              throwOnTrackAction: mode == 'trackAction' ? boom : null,
              useInline: mode == 'beginInline',
            );
            try {
              await admission
                  .runAlreadyBuiltAsync(
                    actionCompleter.future,
                    Object(),
                    waitForPhysical: true,
                  )
                  .timeout(const Duration(seconds: 2));
            } on Object catch (e) {
              caught = e;
            }
            actionCompleter.completeError(StateError('abandoned-$mode'));
            await Future<void>.delayed(Duration.zero);
          }, (error, _) => uncaught.add(error));

          expect(caught, same(boom), reason: mode);
          expect(uncaught, isEmpty, reason: mode);
          expect(admission.isTerminated, isTrue, reason: mode);
        }
      },
    );

    test(
      'Pass 11 P0-2: _promoteFastAsyncNoDone ignores distinct '
      'precomputedSettlement when isCancelled or _QueuedEvent._fromRunningFast '
      'throws',
      () async {
        for (final mode in ['isCancelledThrows', 'tokenThrowsInFromFast']) {
          final uncaught = <Object>[];
          final hookBoom = StateError('p02-$mode-boom');
          Object? caught;
          late _Pass11PromoteSettlementEvent ev;
          late EventManager<void> manager;
          Object? afterResult;

          await runZonedGuarded(() async {
            final actionCompleter = Completer<Object?>();
            final settlementCompleter = Completer<Object?>();
            manager = EventManager<void>();
            ev = _Pass11PromoteSettlementEvent(
              actionFuture: actionCompleter.future,
              settlementFuture: settlementCompleter.future,
              mode: mode,
              hookBoom: hookBoom,
            );
            try {
              await Future<Object?>.value(
                manager.enqueue(ev),
              ).timeout(const Duration(seconds: 2));
            } on Object catch (e) {
              caught = e;
            }
            actionCompleter.completeError(StateError('p02-action-err-$mode'));
            settlementCompleter.completeError(
              StateError('p02-settlement-err-$mode'),
            );
            await Future<void>.delayed(Duration.zero);

            afterResult = await manager.enqueue(
              _NamedSuccessEvent('after-p02-$mode'),
            );
            await manager.disposeAsync().timeout(const Duration(seconds: 2));
          }, (error, _) => uncaught.add(error));

          expect(caught, same(hookBoom), reason: mode);
          expect(uncaught, isEmpty, reason: mode);
          expect(ev.state, isA<EventCancel>(), reason: mode);
          expect(manager.activeEventCount, 0, reason: mode);
          expect(manager.ownedAdmissionCount, 0, reason: mode);
          expect(afterResult, 'after-p02-$mode', reason: mode);
        }
      },
    );

    test(
      'Pass 11 P0-3: EventAdmission._runAsync ignores distinct settlement '
      'when trackAction throws across normal, alreadyTerminated, and '
      'checkCancellation-throw paths',
      () async {
        for (final mode in [
          'normal',
          'alreadyTerminated',
          'checkCancelThrow',
        ]) {
          final uncaught = <Object>[];
          final trackBoom = StateError('p03-track-$mode');
          Object? caught;
          late _Pass11Admission admission;

          await runZonedGuarded(() async {
            final actionCompleter = Completer<Object?>();
            final settlementCompleter = Completer<Object?>();
            admission = _Pass11Admission(
              action: actionCompleter.future,
              settlement: settlementCompleter.future,
              initiallyTerminated: mode == 'alreadyTerminated',
              throwOnIsCancelled: mode == 'checkCancelThrow'
                  ? StateError('p03-cancel-check')
                  : null,
              throwOnTrackAction: trackBoom,
            );
            try {
              await admission
                  .runAlreadyBuiltAsync(
                    actionCompleter.future,
                    Object(),
                    waitForPhysical: true,
                  )
                  .timeout(const Duration(seconds: 2));
            } on Object catch (e) {
              caught = e;
            }
            actionCompleter.completeError(StateError('p03-action-$mode'));
            settlementCompleter.completeError(
              StateError('p03-settlement-$mode'),
            );
            await Future<void>.delayed(Duration.zero);
          }, (error, _) => uncaught.add(error));

          expect(admission.isTerminated, isTrue, reason: mode);
          expect(caught, same(trackBoom), reason: mode);
          expect(uncaught, isEmpty, reason: mode);
        }
      },
    );

    test(
      'Pass 11 P0-4: EventAdmission._runAsync when endInlineAction throws on '
      'rejected or succeeded action releases physical without deadlocking or '
      'retrying already-succeeded action',
      () async {
        for (final actionSucceeds in [false, true]) {
          for (final withSlot in [false, true]) {
            final endBoom = StateError(
              'p04-end-inline-$actionSucceeds-$withSlot',
            );
            var slotReleased = false;
            final uncaught = <Object>[];
            Object? caught;
            late _Pass11Admission admission;

            await runZonedGuarded(() async {
              final actionCompleter = Completer<Object?>();
              admission = _Pass11Admission(
                action: actionCompleter.future,
                useInline: true,
                throwOnEndInline: endBoom,
                policy: const RetryPolicy(
                  maxAttempts: 2,
                  backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
                ),
              );
              final manager = Object();
              final slotDone = Completer<void>();
              if (withSlot) {
                admission.attach(manager);
                final startedAsync = admission.executeSelfSettling(() {
                  slotReleased = true;
                  if (!slotDone.isCompleted) slotDone.complete();
                });
                expect(startedAsync, isTrue);
                if (actionSucceeds) {
                  actionCompleter.complete('ok-value');
                } else {
                  actionCompleter.completeError(StateError('action-failed'));
                }
                await slotDone.future.timeout(const Duration(seconds: 2));
              } else {
                final runFuture = admission.runAlreadyBuiltAsync(
                  actionCompleter.future,
                  manager,
                  waitForPhysical: true,
                );
                if (actionSucceeds) {
                  actionCompleter.complete('ok-value');
                } else {
                  actionCompleter.completeError(StateError('action-failed'));
                }
                try {
                  await runFuture.timeout(const Duration(seconds: 2));
                } on Object catch (e) {
                  caught = e;
                }
              }
              // Give any accidental retry timer time to fire (must NOT fire!).
              await Future<void>.delayed(const Duration(milliseconds: 20));
            }, (error, _) => uncaught.add(error));

            final tag = 'succeeds=$actionSucceeds withSlot=$withSlot';
            expect(admission.isTerminated, isTrue, reason: tag);
            expect(admission.buildCalls, withSlot ? 1 : 0, reason: tag);
            expect(admission.completedCalled, isFalse, reason: tag);
            expect(admission.failedCalled, isFalse, reason: tag);
            if (withSlot) {
              expect(slotReleased, isTrue, reason: tag);
              expect(caught, isNull, reason: tag);
              expect(uncaught, [same(endBoom)], reason: tag);
            } else {
              expect(caught, same(endBoom), reason: tag);
              expect(uncaught, isEmpty, reason: tag);
            }
          }
        }
      },
    );

    test(
      'Pass 11 P1-6: EventLogger fast logged path matches slow path when '
      'event.name, description, or toString throws and evaluates once on '
      'normal sync events',
      () async {
        for (final mode in ['name', 'description', 'toString']) {
          final fastOut = _CaptureGroupOutput();
          final slowOut = _CaptureGroupOutput();
          final fastLog = EventLogger<void>(output: fastOut);
          final slowLog = EventLogger<void>(output: slowOut)
            ..addListener(() {});
          final fastMgr = EventManager<void>(logger: fastLog);
          final slowMgr = EventManager<void>(logger: slowLog);
          addTearDown(() async {
            await fastMgr.disposeAsync().timeout(const Duration(seconds: 2));
            await slowMgr.disposeAsync().timeout(const Duration(seconds: 2));
            fastLog.dispose();
            slowLog.dispose();
          });

          final boom = StateError('p16-$mode-boom');
          final fastEv = _Pass11ThrowingMetadataSyncEvent(
            mode: mode,
            boom: boom,
          );
          final slowEv = _Pass11ThrowingMetadataSyncEvent(
            mode: mode,
            boom: boom,
          );

          expect(() => fastMgr.enqueue(fastEv), throwsA(same(boom)));
          expect(() => slowMgr.enqueue(slowEv), throwsA(same(boom)));

          // 100% parity: buildAction never ran on either path.
          expect(fastEv.buildCalls, 0, reason: 'fast/$mode');
          expect(slowEv.buildCalls, 0, reason: 'slow/$mode');

          // 100% parity: both cancelled with 'Event admission failed',
          // retriable: false.
          expect(
            fastEv.state,
            isA<EventCancel>()
                .having((s) => s.reason, 'reason', 'Event admission failed')
                .having((s) => s.retriable, 'retriable', isFalse),
            reason: 'fast/$mode',
          );
          expect(
            slowEv.state,
            isA<EventCancel>()
                .having((s) => s.reason, 'reason', 'Event admission failed')
                .having((s) => s.retriable, 'retriable', isFalse),
            reason: 'slow/$mode',
          );

          // Clean accounting and manager remains healthy.
          expect(fastMgr.activeEventCount, 0, reason: 'fast/$mode');
          expect(fastMgr.ownedAdmissionCount, 0, reason: 'fast/$mode');
          expect(fastLog.trackedEventCount, 0, reason: 'fast/$mode');
          expect(fastLog.activeGroupCount, 0, reason: 'fast/$mode');
          expect(
            await fastMgr.enqueue(_NamedSuccessEvent('after-fast-$mode')),
            'after-fast-$mode',
          );
          expect(
            await slowMgr.enqueue(_NamedSuccessEvent('after-slow-$mode')),
            'after-slow-$mode',
          );
        }

        // Normal sync event on fast logged path evaluates name, description,
        // and toString at most once (zero duplicate evaluations).
        final out = _CaptureGroupOutput();
        final log = EventLogger<void>(output: out);
        final mgr = EventManager<void>(logger: log);
        addTearDown(() async {
          await mgr.disposeAsync().timeout(const Duration(seconds: 2));
          log.dispose();
        });
        final counted = _Pass11CountingMetadataSyncEvent();
        expect(mgr.enqueue(counted), 'counted-ok');
        expect(counted.nameReads, 1);
        expect(counted.descriptionReads, 1);
        expect(counted.toStringReads, 1);
        expect(out.groups.length, 1);
        expect(out.groups.single.$1.title, 'CountedEvent');
        expect(out.groups.single.$1.description, 'counted-desc');
      },
    );

    test(
      'Pass 12 P0-1: synchronous throw in future.then() with timeout and '
      'retryPolicy cancels _timeoutTimer with zero uncaught zone errors',
      () async {
        final uncaught = <Object>[];
        await runZonedGuarded(() async {
          final manager = EventManager<void>();
          addTearDown(
            () => manager.disposeAsync().timeout(const Duration(seconds: 2)),
          );
          final event = _Pass12ThrowingThenTimeoutRetryEvent();
          final result = await Future<Object?>.value(
            manager.enqueue(event),
          ).timeout(const Duration(seconds: 2));
          expect(result, 'retry-succeeded');
          expect(event.attempts, 2);
          // Wait past the original 20ms timeout to prove timer was cancelled.
          await Future<void>.delayed(const Duration(milliseconds: 60));
        }, (error, _) => uncaught.add(error));
        expect(uncaught, isEmpty);
      },
    );

    test(
      'Pass 12 P1-5: fast logged path evaluates metadata before EventStart '
      'and honors throw parity with slow path',
      () async {
        // Throwing in event.name leaves getProperty(EventStart.key) == null
        // on BOTH fast and slow logged paths.
        for (final forceSlow in [false, true]) {
          final out = _CaptureGroupOutput();
          final log = EventLogger<void>(output: out);
          final mgr = EventManager<void>(logger: log);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log.dispose();
          });
          final boom = StateError('p12-p15-name-$forceSlow');
          final event = _Pass11ThrowingMetadataSyncEvent(
            mode: 'name',
            boom: boom,
          );
          if (forceSlow) event.stateController;
          expect(
            () => mgr.enqueue(event),
            throwsA(same(boom)),
            reason: 'forceSlow=$forceSlow',
          );
          expect(event.buildCalls, 0, reason: 'forceSlow=$forceSlow');
          expect(
            event.getProperty(EventStart.key),
            isNull,
            reason: 'forceSlow=$forceSlow must not record EventStart',
          );
        }
      },
    );

    test(
      'Pass 12 P1-6: fast async promotion forwards non-null timeout so '
      'event.timeout is evaluated at most once (fast == 1, slow == 1)',
      () async {
        for (final forceSlow in [false, true]) {
          final mgr = EventManager<void>();
          addTearDown(
            () => mgr.disposeAsync().timeout(const Duration(seconds: 2)),
          );
          final event = _Pass12CountingTimeoutAsyncEvent();
          if (forceSlow) event.stateController;
          final value = await Future<Object?>.value(
            mgr.enqueue(event),
          ).timeout(const Duration(seconds: 2));
          expect(value, 'async-with-timeout');
          expect(
            event.timeoutReads,
            1,
            reason: 'forceSlow=$forceSlow must evaluate timeout once',
          );
        }
      },
    );

    test(
      'Pass 13 P1-4: fast logged cancel inside buildAction emits '
      '[Queued, Started, Cancelled] on both fast and slow paths',
      () async {
        // Cancelling INSIDE buildAction (after EventQueue & EventStart) still
        // emits ['Queued', 'Started', 'Cancelled'] on both fast and slow paths.
        for (final forceSlow in [false, true]) {
          final out = _CaptureGroupOutput();
          final log = EventLogger<void>(output: out);
          final mgr = EventManager<void>(logger: log);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log.dispose();
          });
          final event = _Pass13BuildActionCancelEvent();
          if (forceSlow) event.stateController;
          final result = await Future<Object?>.value(
            mgr.enqueue(event),
          ).timeout(const Duration(seconds: 2));
          final tag = 'inBuild forceSlow=$forceSlow';
          expect(result, isNull, reason: tag);
          expect(out.groups.length, 1, reason: tag);
          expect(
            out.groups.single.$2.map((e) => e.name).toList(),
            ['Queued', 'Started', 'Cancelled'],
            reason: tag,
          );
        }
      },
    );

    test(
      'Pass 13 P1-5: fast logged async and retry promotion evaluate '
      'toString/name/description once without double evaluation',
      () async {
        // 1. Async promotion: exact 1x evaluation of toString/name/description.
        for (final forceSlow in [false, true]) {
          final out = _CaptureGroupOutput();
          final log = EventLogger<void>(output: out);
          final mgr = EventManager<void>(logger: log);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log.dispose();
          });
          final completer = Completer<Object?>();
          final event = _Pass13CountingAsyncEvent(completer.future);
          if (forceSlow) event.stateController;
          final future = Future<Object?>.value(mgr.enqueue(event));
          final tag = 'async forceSlow=$forceSlow';
          // Right after promotion (before completion):
          expect(event.toStringReads, 1, reason: '$tag before complete');
          expect(event.nameReads, 1, reason: '$tag before complete');
          expect(event.descriptionReads, 1, reason: '$tag before complete');

          completer.complete('async-ok');
          expect(
            await future.timeout(const Duration(seconds: 2)),
            'async-ok',
            reason: tag,
          );
          expect(event.toStringReads, 1, reason: '$tag after complete');
          expect(event.nameReads, 1, reason: '$tag after complete');
          expect(event.descriptionReads, 1, reason: '$tag after complete');
          expect(out.groups.length, 1, reason: tag);
          expect(
            out.groups.single.$2.map((e) => e.name).toList(),
            ['Queued', 'Started', 'Completed'],
            reason: tag,
          );
        }

        // 2. Retry promotion: exact 1x evaluation during promotion and parity
        // with slow path after retry completes.
        for (final forceSlow in [false, true]) {
          final out = _CaptureGroupOutput();
          final log = EventLogger<void>(output: out);
          final mgr = EventManager<void>(logger: log);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log.dispose();
          });
          final event = _Pass13CountingRetryEvent();
          if (forceSlow) event.stateController;
          final future = Future<Object?>.value(mgr.enqueue(event));
          final tag = 'retry forceSlow=$forceSlow';
          // Immediately after attempt 1 fails and promotes to retry timer:
          expect(event.toStringReads, 1, reason: '$tag on retry promotion');
          expect(event.nameReads, 1, reason: '$tag on retry promotion');
          expect(event.descriptionReads, 1, reason: '$tag on retry promotion');

          expect(
            await future.timeout(const Duration(seconds: 2)),
            'retry-ok',
            reason: tag,
          );
          expect(event.attempts, 2, reason: tag);
          expect(event.nameReads, 1, reason: '$tag after retry complete');
          expect(
            event.descriptionReads,
            1,
            reason: '$tag after retry complete',
          );
          expect(event.toStringReads, 1, reason: '$tag after retry complete');
          expect(out.groups.length, 1, reason: tag);
          expect(
            out.groups.single.$2.map((e) => e.name).toList(),
            ['Queued', 'Started', 'Started', 'Completed'],
            reason: tag,
          );
        }
      },
    );

    test(
      'Pass 14 P1-2: fast logged fallback preserves admitted logger ownership '
      'on logger swap, null logger, disable, and cleans up cleanly on throw',
      () async {
        // 1. manager.logger = log2 inside event.name: log1 keeps ownership,
        // log2 receives 0 events and 0 groups (100% slow-path parity).
        for (final forceSlow in [false, true]) {
          final out1 = _CaptureGroupOutput();
          final out2 = _CaptureGroupOutput();
          final log1 = EventLogger<void>(output: out1);
          final log2 = EventLogger<void>(output: out2);
          final mgr = EventManager<void>(logger: log1);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log1.dispose();
            log2.dispose();
          });

          final event = _Pass14MetadataSideEffectEvent(
            label: 'swap-logger',
            execOrder: <String>[],
            onNameRead: () => mgr.logger = log2,
          );
          if (forceSlow) event.stateController;

          final res = await mgr.addEventToQueue(event);
          final tag = 'swap-logger forceSlow=$forceSlow';
          expect(res, 'swap-logger', reason: tag);
          expect(log1.eventCount, 1, reason: tag);
          expect(log1.trackedEventCount, 0, reason: tag);
          expect(out1.groups.length, 1, reason: tag);
          expect(
            out1.groups.single.$2.map((e) => e.name).toList(),
            ['Queued', 'Started', 'Completed'],
            reason: tag,
          );
          expect(log2.eventCount, 0, reason: tag);
          expect(log2.trackedEventCount, 0, reason: tag);
          expect(out2.groups, isEmpty, reason: tag);
          expect(mgr.activeEventCount, 0, reason: tag);
          expect(mgr.ownedAdmissionCount, 0, reason: tag);
        }

        // 2. manager.logger = null inside event.name: log1 still keeps
        // ownership and emits 1 completed group.
        for (final forceSlow in [false, true]) {
          final out1 = _CaptureGroupOutput();
          final log1 = EventLogger<void>(output: out1);
          final mgr = EventManager<void>(logger: log1);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log1.dispose();
          });

          final event = _Pass14MetadataSideEffectEvent(
            label: 'null-logger',
            execOrder: <String>[],
            onNameRead: () => mgr.logger = null,
          );
          if (forceSlow) event.stateController;

          final res = await mgr.addEventToQueue(event);
          final tag = 'null-logger forceSlow=$forceSlow';
          expect(res, 'null-logger', reason: tag);
          expect(log1.eventCount, 1, reason: tag);
          expect(log1.trackedEventCount, 0, reason: tag);
          expect(out1.groups.length, 1, reason: tag);
          expect(
            out1.groups.single.$2.map((e) => e.name).toList(),
            ['Queued', 'Started', 'Completed'],
            reason: tag,
          );
          expect(mgr.activeEventCount, 0, reason: tag);
          expect(mgr.ownedAdmissionCount, 0, reason: tag);
        }

        // 3. log1.isEnabled = false inside event.name: log1 keeps
        // eventCount == 1 with 0 groups and 0 tracked leaks.
        for (final forceSlow in [false, true]) {
          final out1 = _CaptureGroupOutput();
          final log1 = EventLogger<void>(output: out1);
          final mgr = EventManager<void>(logger: log1);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log1.dispose();
          });

          final event = _Pass14MetadataSideEffectEvent(
            label: 'disable-logger',
            execOrder: <String>[],
            onNameRead: () => log1.isEnabled = false,
          );
          if (forceSlow) event.stateController;

          final res = await mgr.addEventToQueue(event);
          final tag = 'disable-logger forceSlow=$forceSlow';
          expect(res, 'disable-logger', reason: tag);
          expect(log1.eventCount, 1, reason: tag);
          expect(log1.trackedEventCount, 0, reason: tag);
          expect(log1.activeGroupCount, 0, reason: tag);
          expect(out1.groups, isEmpty, reason: tag);
          expect(mgr.activeEventCount, 0, reason: tag);
          expect(mgr.ownedAdmissionCount, 0, reason: tag);
        }

        // 4. Throwing inside event.name before buildAction aborts cleanly with
        // EventCancel('Event admission failed') and zero leaks.
        for (final forceSlow in [false, true]) {
          final out1 = _CaptureGroupOutput();
          final log1 = EventLogger<void>(output: out1);
          final mgr = EventManager<void>(logger: log1);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log1.dispose();
          });

          final boom = StateError('name-throw-$forceSlow');
          final event = _Pass14MetadataSideEffectEvent(
            label: 'throwing-name',
            execOrder: <String>[],
            onNameRead: () => throw boom,
          );
          if (forceSlow) event.stateController;

          final tag = 'throw-in-name forceSlow=$forceSlow';
          expect(
            () => mgr.addEventToQueue(event),
            throwsA(same(boom)),
            reason: tag,
          );
          expect(event.buildCalls, 0, reason: tag);
          expect(event.state, isA<EventCancel>(), reason: tag);
          final cancel = event.state! as EventCancel;
          expect(cancel.reason, 'Event admission failed', reason: tag);
          expect(cancel.retriable, isFalse, reason: tag);
          expect(mgr.activeEventCount, 0, reason: tag);
          expect(mgr.ownedAdmissionCount, 0, reason: tag);
          expect(log1.trackedEventCount, 0, reason: tag);

          // Healthy subsequent event still runs cleanly.
          expect(await mgr.addEventToQueue(_SuccessEvent()), 42, reason: tag);
        }
      },
    );

    test(
      'Pass 15 P1-1: bounded maxQueueSize routes fast-configured EventLogger '
      'through _admissionGate with 100% parity across all OverflowPolicy modes',
      () async {
        for (final policy in OverflowPolicy.values) {
          for (final fastConfig in [true, false]) {
            final out = _CaptureGroupOutput();
            final log = EventLogger<void>(
              output: out,
              filter: fastConfig ? null : (_, _) => false,
            );
            final mgr = EventManager<void>(
              logger: log,
              maxQueueSize: 1,
              overflowPolicy: policy,
            );
            addTearDown(() async {
              await mgr.disposeAsync().timeout(const Duration(seconds: 2));
              log.dispose();
            });

            final execOrder = <String>[];
            final inner = _Pass14OrderEvent('inner', execOrder)..pause();
            var innerThrewOverflow = false;
            Object? innerResult;
            final outer = _Pass14MetadataSideEffectEvent(
              label: 'outer',
              execOrder: execOrder,
              onNameRead: () {
                try {
                  innerResult = mgr.addEventToQueue(inner);
                } on Object catch (e) {
                  if (e is QueueOverflowError) {
                    innerThrewOverflow = true;
                  } else {
                    rethrow;
                  }
                }
              },
            );

            final res = await mgr.addEventToQueue(outer);
            final tag = 'policy=$policy fastConfig=$fastConfig';
            expect(res, 'outer', reason: tag);
            expect(execOrder, ['outer'], reason: tag);
            expect(mgr.queueLength, 0, reason: tag);
            expect(mgr.activeEventCount, 0, reason: tag);
            expect(mgr.ownedAdmissionCount, 0, reason: tag);
            expect(log.eventCount, 1, reason: tag);
            expect(log.trackedEventCount, 0, reason: tag);
            expect(out.groups.length, 1, reason: tag);
            expect(
              out.groups.single.$2.map((e) => e.name).toList(),
              ['Queued', 'Started', 'Completed'],
              reason: tag,
            );
            expect(inner.state, isA<EventPause>(), reason: tag);
            expect(innerResult, isNull, reason: tag);
            expect(
              innerThrewOverflow,
              policy == OverflowPolicy.error,
              reason: tag,
            );
          }
        }
      },
    );

    test(
      'Pass 15 P1-2: log.isEnabled = false inside buildAction staying disabled '
      'through async completion leaks no group or tracked subscription',
      () async {
        for (final fastConfig in [true, false]) {
          final out = _CaptureGroupOutput();
          final log = EventLogger<void>(
            output: out,
            filter: fastConfig ? null : (_, _) => false,
          );
          final mgr = EventManager<void>(logger: log);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log.dispose();
          });

          final completer = Completer<Object?>();
          final event = _Pass15DisableInBuildAsyncEvent(
            log: log,
            future: completer.future,
          );

          final future = Future<Object?>.value(mgr.addEventToQueue(event));
          completer.complete('stay-disabled');
          final tag = 'async-stay-disabled fastConfig=$fastConfig';
          expect(
            await future.timeout(const Duration(seconds: 2)),
            'stay-disabled',
            reason: tag,
          );
          expect(log.eventCount, 1, reason: tag);
          expect(log.trackedEventCount, 0, reason: tag);
          expect(log.activeGroupCount, 0, reason: tag);
          expect(out.groups, isEmpty, reason: tag);
        }
      },
    );

    test(
      'Pass 15 P1-3: fast logged completion/error notifies EventLogger before '
      'event listeners and fallback onQueue attached in event.name never fires',
      () async {
        // 1. Throwing onDone listener attached in buildAction STILL emits log
        // group and observes output.groups.length == 1 inside onDone.
        for (final fastConfig in [true, false]) {
          final out = _CaptureGroupOutput();
          final log = EventLogger<void>(
            output: out,
            filter: fastConfig ? null : (_, _) => false,
          );
          final mgr = EventManager<void>(logger: log);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log.dispose();
          });

          final boom = StateError('onDone-boom-$fastConfig');
          var groupsInOnDone = -1;
          EventState? stateInOnDone;
          final event = _Pass15BuildActionEvent(
            action: (e, _) {
              e.listen(
                onDone: (_) {
                  groupsInOnDone = out.groups.length;
                  stateInOnDone = e.state;
                  throw boom;
                },
              );
              return 'ok';
            },
          );

          final tag = 'throwing-onDone fastConfig=$fastConfig';
          expect(
            () => mgr.addEventToQueue(event),
            throwsA(same(boom)),
            reason: tag,
          );
          expect(groupsInOnDone, 1, reason: tag);
          expect(stateInOnDone, isA<EventComplete>(), reason: tag);
          expect(out.groups.length, 1, reason: tag);
          expect(
            out.groups.single.$2.map((e) => e.name).toList(),
            ['Queued', 'Started', 'Completed'],
            reason: tag,
          );
          expect(mgr.activeEventCount, 0, reason: tag);
          expect(mgr.ownedAdmissionCount, 0, reason: tag);
          expect(log.trackedEventCount, 0, reason: tag);
        }

        // 2. Throwing onError listener attached in buildAction STILL emits log
        // group and observes output.groups.length == 1 inside onError.
        for (final fastConfig in [true, false]) {
          final out = _CaptureGroupOutput();
          final log = EventLogger<void>(
            output: out,
            filter: fastConfig ? null : (_, _) => false,
          );
          final mgr = EventManager<void>(logger: log);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log.dispose();
          });

          final listenerBoom = StateError('onError-listener-boom-$fastConfig');
          var groupsInOnError = -1;
          EventState? stateInOnError;
          final event = _Pass15BuildActionEvent(
            action: (e, _) {
              e.listen(
                onError: (_) {
                  groupsInOnError = out.groups.length;
                  stateInOnError = e.state;
                  throw listenerBoom;
                },
              );
              throw StateError('action-boom-$fastConfig');
            },
          );

          final tag = 'throwing-onError fastConfig=$fastConfig';
          expect(
            () => mgr.addEventToQueue(event),
            throwsA(same(listenerBoom)),
            reason: tag,
          );
          expect(groupsInOnError, 1, reason: tag);
          expect(stateInOnError, isA<EventError>(), reason: tag);
          expect(out.groups.length, 1, reason: tag);
          expect(
            out.groups.single.$2.map((e) => e.name).toList(),
            ['Queued', 'Started', 'Error'],
            reason: tag,
          );
          expect(mgr.activeEventCount, 0, reason: tag);
          expect(mgr.ownedAdmissionCount, 0, reason: tag);
          expect(log.trackedEventCount, 0, reason: tag);
        }

        // 3. Inside onDone: output.groups.length == 1, EventLogger listener
        // sees Completed before writeGroup and groupId after writeGroup, and
        // calling log.clear() + output clear inside onDone leaves
        // groupsAfterClear == 0.
        for (final fastConfig in [true, false]) {
          final trace = <String>[];
          final out = _TracingGroupOutput(trace);
          final log = EventLogger<void>(
            output: out,
            filter: fastConfig ? null : (_, _) => false,
          );
          final mgr = EventManager<void>(logger: log);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log.dispose();
          });

          var groupsInOnDone = -1;
          var groupsBeforeClear = -1;
          final event = _Pass15BuildActionEvent(
            action: (e, _) {
              log.addPayloadListener((key, value) {
                if (key == 'Completed') {
                  trace.add('log:Completed:${e.state is EventComplete}');
                } else if (key is String && key.startsWith('event-log-')) {
                  trace.add('log:GROUP:${e.state is EventComplete}');
                }
              });
              e.listen(
                onDone: (_) {
                  trace.add('event:onDone:${out.groups.length}');
                  groupsInOnDone = out.groups.length;
                  groupsBeforeClear = out.groups.length;
                  log.clear();
                  out.groups.clear();
                },
              );
              return 'cleared';
            },
          );

          final res = await mgr.addEventToQueue(event);
          final tag = 'clear-in-onDone fastConfig=$fastConfig';
          expect(res, 'cleared', reason: tag);
          expect(groupsInOnDone, 1, reason: tag);
          expect(groupsBeforeClear, 1, reason: tag);
          expect(out.groups.length, 0, reason: '$tag groupsAfterClear == 0');
          expect(log.eventCount, 0, reason: tag);
          expect(
            trace,
            [
              'log:Completed:true',
              'output:writeGroup',
              'log:GROUP:true',
              'event:onDone:1',
            ],
            reason: tag,
          );
        }

        // 4. First error wins when the logger throws synchronously before
        // onDone, and onDone still executes. A result whose toString throws is
        // no such error.
        for (final fastConfig in [true, false]) {
          final logBoom = StateError('log-boom-$fastConfig');
          final log = EventLogger<void>(
            output: _RejectingOutput(),
            filter: fastConfig ? null : (_, _) => false,
            onError: (_, _) => throw logBoom,
          );
          final mgr = EventManager<void>(logger: log);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log.dispose();
          });

          final doneBoom = StateError('done-listener-boom-$fastConfig');
          var onDoneCalls = 0;
          final event = _Pass15BuildActionEvent(
            action: (e, _) {
              e.listen(
                onDone: (_) {
                  onDoneCalls++;
                  throw doneBoom;
                },
              );
              return _Pass15ThrowingToString(StateError('no text'));
            },
          );

          final tag = 'both-throw fastConfig=$fastConfig';
          expect(
            () => mgr.addEventToQueue(event),
            throwsA(same(logBoom)),
            reason: tag,
          );
          expect(onDoneCalls, 1, reason: tag);
          expect(mgr.activeEventCount, 0, reason: tag);
          expect(mgr.ownedAdmissionCount, 0, reason: tag);
          expect(log.trackedEventCount, 0, reason: tag);
        }
      },
    );

    test(
      'Pass 16 P1-2: EventLogger fast-sync aborts writeGroup and groupId '
      'notification on clear() or maxHistorySize eviction in terminal listener',
      () async {
        for (final outcome in ['Completed', 'Error', 'Cancelled']) {
          for (final eviction in ['clear', 'maxHistorySize']) {
            final results =
                <
                  String,
                  ({
                    int groupsWritten,
                    int groupNotifications,
                    int trackedCount,
                    int activeCount,
                    int ownedCount,
                  })
                >{};

            for (final mode in ['fast', 'slow']) {
              final out = _CaptureGroupOutput();
              final log = EventLogger<void>(
                output: out,
                maxHistorySize: eviction == 'maxHistorySize' ? 1 : 256,
              );
              final mgr = EventManager<void>(logger: log);
              addTearDown(() async {
                await mgr.disposeAsync().timeout(const Duration(seconds: 2));
                log.dispose();
              });

              var groupNotifications = 0;
              final event = _Pass15BuildActionEvent(
                action: (e, _) {
                  log.addPayloadListener((key, _) {
                    if (key == outcome) {
                      if (eviction == 'clear') {
                        log.clear();
                      } else {
                        log.addEvent(_NamedSuccessEvent('evictor-$mode'));
                      }
                    } else if (key is String && key.startsWith('event-log-')) {
                      groupNotifications++;
                    }
                  });
                  if (outcome == 'Error') {
                    throw StateError('p16-p1-2-error');
                  }
                  if (outcome == 'Cancelled') {
                    e.cancel(reason: 'p16-p1-2-cancel');
                    return null;
                  }
                  return 'p16-p1-2-ok';
                },
              );

              if (mode == 'fast') {
                await mgr.addEventToQueue(event);
              } else {
                await mgr.addEventToQueue(event, onDone: (_, _) {});
              }

              results[mode] = (
                groupsWritten: out.groups.length,
                groupNotifications: groupNotifications,
                trackedCount: log.trackedEventCount,
                activeCount: mgr.activeEventCount,
                ownedCount: mgr.ownedAdmissionCount,
              );
            }

            final tag = 'outcome=$outcome eviction=$eviction';
            expect(results['fast']!.groupsWritten, 0, reason: '$tag fast');
            expect(results['slow']!.groupsWritten, 0, reason: '$tag slow');
            expect(
              results['fast']!.groupNotifications,
              0,
              reason: '$tag fast groupNotifications',
            );
            expect(
              results['slow']!.groupNotifications,
              0,
              reason: '$tag slow groupNotifications',
            );
            expect(
              results['fast']!.trackedCount,
              results['slow']!.trackedCount,
              reason: '$tag trackedCount parity',
            );
            expect(results['fast']!.activeCount, 0, reason: '$tag active');
            expect(results['fast']!.ownedCount, 0, reason: '$tag owned');
          }
        }

        // Non-evicting addEvent (maxHistorySize: 2) inside 'Completed' listener
        // must still emit the group and preserve history order.
        for (final mode in ['fast', 'slow']) {
          final out = _CaptureGroupOutput();
          final log = EventLogger<void>(output: out, maxHistorySize: 2);
          final mgr = EventManager<void>(logger: log);
          addTearDown(() async {
            await mgr.disposeAsync().timeout(const Duration(seconds: 2));
            log.dispose();
          });

          final other = _NamedSuccessEvent('other-$mode');
          var groupNotifications = 0;
          final event = _Pass15BuildActionEvent(
            action: (_, _) {
              log.addPayloadListener((key, _) {
                if (key == 'Completed') {
                  log.addEvent(other);
                } else if (key is String && key.startsWith('event-log-')) {
                  groupNotifications++;
                }
              });
              return 'ok';
            },
          );

          if (mode == 'fast') {
            await mgr.addEventToQueue(event);
          } else {
            await mgr.addEventToQueue(event, onDone: (_, _) {});
          }

          final tag = 'non-evicting mode=$mode';
          expect(out.groups.length, 1, reason: tag);
          expect(groupNotifications, 1, reason: tag);
          expect(log.events.toList(), [event, other], reason: tag);
          expect(log.trackedEventCount, 1, reason: tag);
        }
      },
    );

    test(
      'Pass 16 P1-3: fast logged path matches slow path on EventQueue during '
      'metadata reads, pause+listener in name, and listener+cancel in '
      'buildAction',
      () async {
        // Sub-case 1: event.state is EventQueue during name/description/toString.
        {
          final titles = <String, String>{};
          final descriptions = <String, String>{};
          final queuedMessages = <String, String?>{};
          final seenStates = <String, List<bool>>{};

          for (final mode in ['fast', 'slow']) {
            final out = _CaptureGroupOutput();
            final log = EventLogger<void>(output: out);
            final mgr = EventManager<void>(logger: log);
            addTearDown(() async {
              await mgr.disposeAsync().timeout(const Duration(seconds: 2));
              log.dispose();
            });

            final ev = _Pass16InspectStateInMetadataEvent();
            if (mode == 'fast') {
              expect(await mgr.addEventToQueue(ev), 'meta-ok');
            } else {
              expect(
                await mgr.addEventToQueue(ev, onDone: (_, _) {}),
                'meta-ok',
              );
            }

            expect(out.groups.length, 1, reason: mode);
            final (group, entries) = out.groups.single;
            titles[mode] = group.title;
            descriptions[mode] = group.description;
            queuedMessages[mode] = entries
                .firstWhere((e) => e.name == 'Queued')
                .message;
            seenStates[mode] = [
              ev.stateWasQueueInToString,
              ev.stateWasQueueInName,
              ev.stateWasQueueInDescription,
            ];
          }

          expect(seenStates['fast'], [true, true, true]);
          expect(seenStates['fast'], seenStates['slow']);
          expect(titles['fast'], 'Name:EventQueue');
          expect(titles['fast'], titles['slow']);
          expect(descriptions['fast'], 'Desc:EventQueue');
          expect(descriptions['fast'], descriptions['slow']);
          expect(queuedMessages['fast'], 'ToString:EventQueue');
          expect(queuedMessages['fast'], queuedMessages['slow']);
        }

        // Sub-case 2: stateController.addListener(L) + event.cancel() (and
        // manager.dispose()) inside buildAction writes Cancelled group BEFORE L
        // runs, so L sees groups == 1 and log.clear() inside L leaves
        // finalGroups == 1.
        for (final trigger in ['eventCancel', 'managerDispose']) {
          final results =
              <
                String,
                ({
                  int groupsInListener,
                  int finalGroups,
                  int trackedInListener,
                  int trackedAfter,
                })
              >{};

          for (final mode in ['fast', 'slow']) {
            final out = _CaptureGroupOutput();
            final log = EventLogger<void>(output: out);
            final mgr = EventManager<void>(logger: log);
            addTearDown(() async {
              await mgr.disposeAsync().timeout(const Duration(seconds: 2));
              log.dispose();
            });

            var groupsInListener = -1;
            var trackedInListener = -1;
            final ev = _Pass15BuildActionEvent(
              action: (e, m) {
                e.stateController.addListener((state) {
                  if (state is EventCancel) {
                    groupsInListener = out.groups.length;
                    trackedInListener = log.trackedEventCount;
                    log.clear();
                  }
                });
                if (trigger == 'eventCancel') {
                  e.cancel(reason: 'build-cancel');
                } else {
                  m.dispose();
                }
                return 'ignored';
              },
            );

            if (mode == 'fast') {
              await mgr.addEventToQueue(ev);
            } else {
              await mgr.addEventToQueue(ev, onDone: (_, _) {});
            }

            results[mode] = (
              groupsInListener: groupsInListener,
              finalGroups: out.groups.length,
              trackedInListener: trackedInListener,
              trackedAfter: log.trackedEventCount,
            );
          }

          final tag = 'trigger=$trigger';
          expect(results['fast']!.groupsInListener, 1, reason: '$tag fast');
          expect(results['slow']!.groupsInListener, 1, reason: '$tag slow');
          expect(results['fast']!.finalGroups, 1, reason: '$tag fast final');
          expect(results['slow']!.finalGroups, 1, reason: '$tag slow final');
          expect(
            results['fast']!.trackedInListener,
            results['slow']!.trackedInListener,
            reason: '$tag trackedInListener parity',
          );
          expect(results['fast']!.trackedAfter, 0, reason: '$tag trackedAfter');
        }
      },
    );

    test(
      'Pass 16 P1-4: sync fast path advances EventLogger changeVersion for '
      'pre-buildAction Queued/Started when buildAction sets isEnabled = false',
      () async {
        for (final outcome in ['Completed', 'Error', 'Cancelled']) {
          for (final attachListenerInBuild in [false, true]) {
            final versions = <String, int>{};
            final groups = <String, int>{};
            final listenerCalls = <String, int>{};

            for (final mode in ['fast', 'slow']) {
              final out = _CaptureGroupOutput();
              final log = EventLogger<void>(output: out);
              final mgr = EventManager<void>(logger: log);
              addTearDown(() async {
                await mgr.disposeAsync().timeout(const Duration(seconds: 2));
                log.dispose();
              });

              var calls = 0;
              final ev = _Pass15BuildActionEvent(
                action: (e, _) {
                  log.isEnabled = false;
                  if (attachListenerInBuild) {
                    log.addListener(() => calls++);
                  }
                  if (outcome == 'Error') {
                    throw StateError('p16-p1-4-error');
                  }
                  if (outcome == 'Cancelled') {
                    e.cancel(reason: 'p16-p1-4-cancel');
                    return null;
                  }
                  return 'p16-p1-4-ok';
                },
              );

              if (mode == 'fast') {
                await mgr.addEventToQueue(ev);
              } else {
                await mgr.addEventToQueue(ev, onDone: (_, _) {});
              }

              versions[mode] = log.changeVersion;
              groups[mode] = out.groups.length;
              listenerCalls[mode] = calls;
              expect(mgr.activeEventCount, 0, reason: '$outcome/$mode');
              expect(mgr.ownedAdmissionCount, 0, reason: '$outcome/$mode');
              expect(log.trackedEventCount, 0, reason: '$outcome/$mode');
            }

            final tag = 'outcome=$outcome listener=$attachListenerInBuild';
            expect(versions['fast'], 2, reason: '$tag fast changeVersion');
            expect(versions['slow'], 2, reason: '$tag slow changeVersion');
            expect(versions['fast'], versions['slow'], reason: tag);
            expect(groups['fast'], 0, reason: '$tag fast groups');
            expect(groups['slow'], 0, reason: '$tag slow groups');
            expect(listenerCalls['fast'], 0, reason: '$tag fast listenerCalls');
            expect(listenerCalls['slow'], 0, reason: '$tag slow listenerCalls');
          }
        }
      },
    );

    test(
      'Pass 17 P1-1: manager.dispose() inside buildAction flushes Cancelled '
      'log group synchronously even without materialized stateController',
      () async {
        for (final withStateController in [false, true]) {
          final results =
              <
                String,
                ({
                  int groupsAfterMgrDispose,
                  int trackedAfterMgrDispose,
                  int changeVersionAfterMgrDispose,
                  int groupsAfterLogDispose,
                  List<String> entryNames,
                })
              >{};

          for (final mode in ['fast', 'slowQueueBound', 'slowOnDone']) {
            final out = _CaptureGroupOutput();
            final log = EventLogger<void>(output: out);
            final mgr = EventManager<void>(
              logger: log,
              maxQueueSize: mode == 'slowQueueBound' ? 100 : null,
            );
            addTearDown(() async {
              await mgr.disposeAsync().timeout(const Duration(seconds: 2));
              log.dispose();
            });

            var groupsAfterMgrDispose = -1;
            var trackedAfterMgrDispose = -1;
            var changeVersionAfterMgrDispose = -1;
            final ev = _Pass15BuildActionEvent(
              action: (e, m) {
                if (withStateController) {
                  e.stateController;
                }
                m.dispose();
                groupsAfterMgrDispose = out.groups.length;
                trackedAfterMgrDispose = log.trackedEventCount;
                changeVersionAfterMgrDispose = log.changeVersion;
                log.dispose();
                return 'ignored';
              },
            );

            if (mode == 'slowOnDone') {
              await mgr.addEventToQueue(ev, onDone: (_, _) {});
            } else {
              await mgr.addEventToQueue(ev);
            }

            results[mode] = (
              groupsAfterMgrDispose: groupsAfterMgrDispose,
              trackedAfterMgrDispose: trackedAfterMgrDispose,
              changeVersionAfterMgrDispose: changeVersionAfterMgrDispose,
              groupsAfterLogDispose: out.groups.length,
              entryNames: out.groups.isEmpty
                  ? const <String>[]
                  : out.groups.single.$2.map((e) => e.name).toList(),
            );
            expect(mgr.activeEventCount, 0, reason: mode);
            expect(mgr.ownedAdmissionCount, 0, reason: mode);
          }

          final tag = 'withStateController=$withStateController';
          for (final mode in ['fast', 'slowQueueBound', 'slowOnDone']) {
            expect(
              results[mode]!.groupsAfterMgrDispose,
              1,
              reason: '$tag $mode groupsAfterMgrDispose',
            );
            expect(
              results[mode]!.trackedAfterMgrDispose,
              0,
              reason: '$tag $mode trackedAfterMgrDispose',
            );
            expect(
              results[mode]!.changeVersionAfterMgrDispose,
              4,
              reason: '$tag $mode changeVersionAfterMgrDispose',
            );
            expect(
              results[mode]!.groupsAfterLogDispose,
              1,
              reason: '$tag $mode groupsAfterLogDispose',
            );
            expect(
              results[mode]!.entryNames,
              ['Queued', 'Started', 'Cancelled'],
              reason: '$tag $mode entryNames',
            );
          }
        }
      },
    );

    test(
      'Pass 17 P1-2: pre-admission pause()+resume() inside isEnabled() '
      'returning false restores null state',
      () async {
        // Pre-admission pause()+resume() inside isEnabled() that returns false
        // must still return to null (not EventQueue).
        final mgr = EventManager<void>();
        addTearDown(mgr.disposeAsync);
        final disabled = _Pass17PauseResumeInIsEnabledEvent();
        expect(await mgr.addEventToQueue(disabled), isNull);
        expect(disabled.state, isNull);
        expect(disabled.canRetry, isTrue);
      },
    );

    test(
      'Pass 17 P1-4: real-time EventLogger.changeVersion matches slow path '
      'during buildAction, after log.clear(), maxHistorySize eviction, '
      'disable, and async materialization',
      () async {
        // 1. log.clear() inside buildAction -> changeVersion == 3 (2 + 1).
        {
          final versionsInBuild = <String, int>{};
          final versionsAfter = <String, int>{};
          for (final mode in ['fast', 'slow']) {
            final out = _CaptureGroupOutput();
            final log = EventLogger<void>(output: out);
            final mgr = EventManager<void>(
              logger: log,
              maxQueueSize: mode == 'slow' ? 100 : null,
            );
            addTearDown(() async {
              await mgr.disposeAsync().timeout(const Duration(seconds: 2));
              log.dispose();
            });

            final ev = _Pass15BuildActionEvent(
              action: (_, _) {
                versionsInBuild[mode] = log.changeVersion;
                log.clear();
                return 'cleared';
              },
            );

            await mgr.addEventToQueue(ev);
            versionsAfter[mode] = log.changeVersion;
            expect(out.groups, isEmpty, reason: mode);
            expect(log.trackedEventCount, 0, reason: mode);
          }

          expect(versionsInBuild['fast'], 2);
          expect(versionsInBuild['fast'], versionsInBuild['slow']);
          expect(versionsAfter['fast'], 3);
          expect(versionsAfter['fast'], versionsAfter['slow']);
        }

        // 2. maxHistorySize: 1, manager.enqueue(e2) inside e1.buildAction ->
        // changeVersion == 6 (2 for e1 + 4 for e2).
        {
          final versionsAfter = <String, int>{};
          for (final mode in ['fast', 'slow']) {
            final out = _CaptureGroupOutput();
            final log = EventLogger<void>(output: out, maxHistorySize: 1);
            final mgr = EventManager<void>(
              logger: log,
              maxQueueSize: mode == 'slow' ? 100 : null,
            );
            addTearDown(() async {
              await mgr.disposeAsync().timeout(const Duration(seconds: 2));
              log.dispose();
            });

            final e2 = _NamedSuccessEvent('e2-$mode');
            final e1 = _Pass15BuildActionEvent(
              action: (_, m) {
                unawaited(Future<Object?>.value(m.enqueue(e2)));
                return 'e1';
              },
            );

            await mgr.enqueue(e1);
            versionsAfter[mode] = log.changeVersion;
            expect(out.groups.length, 1, reason: mode);
            expect(
              out.groups.single.$2.map((e) => e.name).toList(),
              ['Queued', 'Started', 'Completed'],
              reason: mode,
            );
            expect(out.groups.single.$2.last.message, 'e2-$mode', reason: mode);
            expect(log.trackedEventCount, 0, reason: mode);
          }

          expect(versionsAfter['fast'], 6);
          expect(versionsAfter['fast'], versionsAfter['slow']);
        }

        // 3. Async Future promotion does NOT double-bump changeVersion during
        // _materializeFastToTracked.
        {
          final versionsWhilePending = <String, int>{};
          final versionsAfterDone = <String, int>{};
          for (final mode in ['fast', 'slow']) {
            final out = _CaptureGroupOutput();
            final log = EventLogger<void>(output: out);
            final mgr = EventManager<void>(
              logger: log,
              maxQueueSize: mode == 'slow' ? 100 : null,
            );
            addTearDown(() async {
              await mgr.disposeAsync().timeout(const Duration(seconds: 2));
              log.dispose();
            });

            final completer = Completer<Object?>();
            final ev = _Pass15BuildActionEvent(
              action: (_, _) => completer.future,
            );

            final pending = Future<Object?>.value(mgr.enqueue(ev));
            versionsWhilePending[mode] = log.changeVersion;
            completer.complete('async-ok');
            expect(await pending, 'async-ok', reason: mode);
            versionsAfterDone[mode] = log.changeVersion;
            expect(out.groups.length, 1, reason: mode);
          }

          expect(versionsWhilePending['fast'], 2);
          expect(versionsWhilePending['fast'], versionsWhilePending['slow']);
          expect(versionsAfterDone['fast'], 4);
          expect(versionsAfterDone['fast'], versionsAfterDone['slow']);
        }
      },
    );

    test(
      'Pass 18 P1-2: throwing hook after cancel + re-enqueue never cancels '
      'live re-admitted event across metadata and error hooks',
      () async {
        for (final hook in [
          'name',
          'description',
          'buildError',
          'retryPolicy',
        ]) {
          for (final mode in [
            'fastLogged',
            'fastUnlogged',
            'fastWithDone',
            'slow',
          ]) {
            // name/description metadata hooks only run when logger is active.
            if ((hook == 'name' || hook == 'description') &&
                (mode == 'fastUnlogged' || mode == 'fastWithDone')) {
              continue;
            }
            final out = _CaptureGroupOutput();
            final log = (mode == 'fastLogged' || mode == 'slow')
                ? EventLogger<void>(output: out)
                : null;
            final mgr = EventManager<void>(
              logger: log,
              maxQueueSize: mode == 'slow' ? 100 : null,
            );
            addTearDown(() async {
              await mgr.disposeAsync().timeout(const Duration(seconds: 2));
              log?.dispose();
            });

            final completer = Completer<Object?>();
            final boom = StateError('hook-boom-$hook-$mode');
            FutureOr<Object?> innerFuture;
            late final _Pass18CancelReenqueueThrowEvent ev;
            ev = _Pass18CancelReenqueueThrowEvent(
              hook: hook,
              boom: boom,
              onReenqueue: () {
                ev.cancel(reason: 'retry-before-throw');
                innerFuture = mgr.enqueue(ev);
              },
              secondFuture: completer.future,
            );

            final tag = 'hook=$hook mode=$mode';
            expect(
              () => mode == 'fastWithDone'
                  ? mgr.enqueue(ev, onDone: (_, _) {})
                  : mgr.enqueue(ev),
              throwsA(same(boom)),
              reason: tag,
            );

            completer.complete('second-winner');
            final innerRes = await Future<Object?>.value(
              innerFuture,
            ).timeout(const Duration(seconds: 2));
            expect(innerRes, 'second-winner', reason: tag);
            expect(ev.state, isA<EventComplete>(), reason: tag);
            expect(ev.canRetry, isTrue, reason: tag);
            expect(mgr.activeEventCount, 0, reason: tag);
            expect(mgr.ownedAdmissionCount, 0, reason: tag);
            expect(log?.trackedEventCount ?? 0, 0, reason: tag);
          }
        }
      },
    );

    test(
      'Pass 18 P1-3: throwing onError or EventError listener after re-enqueue '
      'never cancels retried event across all 3 fast paths and slow path',
      () async {
        for (final trigger in ['onError', 'stateListener']) {
          for (final mode in [
            'fastNoDone',
            'fastLoggedNoDone',
            'fastWithDone',
            'slow',
          ]) {
            final out = _CaptureGroupOutput();
            final log = (mode == 'fastLoggedNoDone' || mode == 'slow')
                ? EventLogger<void>(output: out)
                : null;
            final mgr = EventManager<void>(
              logger: log,
              maxQueueSize: mode == 'slow' ? 100 : null,
            );
            addTearDown(() async {
              await mgr.disposeAsync().timeout(const Duration(seconds: 2));
              log?.dispose();
            });

            final completer = Completer<Object?>();
            final boom = StateError('onError-boom-$trigger-$mode');
            FutureOr<Object?> retryFuture;
            late final _Pass18RetryInErrorHookEvent ev;
            ev = _Pass18RetryInErrorHookEvent(
              attachErrorListener: trigger == 'stateListener',
              secondFuture: completer.future,
              onErrorListener: () {
                retryFuture = mgr.enqueue(ev);
                throw boom;
              },
            );

            void onErrorCallback(BaseError error) {
              if (trigger == 'onError') {
                retryFuture = mgr.enqueue(ev);
                throw boom;
              }
            }

            final tag = 'trigger=$trigger mode=$mode';
            expect(
              () => mode == 'fastWithDone'
                  ? mgr.enqueue(ev, onDone: (_, _) {}, onError: onErrorCallback)
                  : mgr.enqueue(ev, onError: onErrorCallback),
              throwsA(same(boom)),
              reason: tag,
            );

            completer.complete('retry-ok');
            final retryRes = await Future<Object?>.value(
              retryFuture,
            ).timeout(const Duration(seconds: 2));
            expect(retryRes, 'retry-ok', reason: tag);
            expect(ev.state, isA<EventComplete>(), reason: tag);
            expect(ev.canRetry, isTrue, reason: tag);
            expect(mgr.activeEventCount, 0, reason: tag);
            expect(mgr.ownedAdmissionCount, 0, reason: tag);
            expect(log?.trackedEventCount ?? 0, 0, reason: tag);
          }
        }
      },
    );

    test(
      'Pass 18 P1-4: _driveFastAsyncNoDone keeps fast ownership live across '
      'isCancelled, buildError, and retryPolicy so cancel + re-enqueue admits '
      'and survives both normal returns and throws',
      () async {
        for (final hook in [
          'isCancelledOnSuccess',
          'isCancelledOnError',
          'buildError',
          'retryPolicy',
        ]) {
          for (final shouldThrow in [false, true]) {
            final results =
                <
                  String,
                  ({
                    Object? outerRes,
                    Object? retryRes,
                    bool retryCompleted,
                    bool canRetry,
                    int uncaughtCount,
                  })
                >{};

            for (final mode in ['fast', 'slow']) {
              final mgr = EventManager<void>(
                maxQueueSize: mode == 'slow' ? 100 : null,
              );
              addTearDown(
                () => mgr.disposeAsync().timeout(const Duration(seconds: 2)),
              );

              final boom = StateError('async-hook-boom-$hook-$mode');
              FutureOr<Object?> retryFuture;
              final uncaught = <Object>[];

              Object? outerRes;
              Object? retryRes;
              late final _Pass18DriveFastAsyncHookEvent ev;
              await runZonedGuarded(
                () async {
                  final firstCompleter = Completer<Object?>();
                  final secondCompleter = Completer<Object?>();
                  ev = _Pass18DriveFastAsyncHookEvent(
                    hook: hook,
                    shouldThrow: shouldThrow,
                    boom: boom,
                    firstFuture: firstCompleter.future,
                    secondFuture: secondCompleter.future,
                    onCancelAndReenqueue: () {
                      ev.cancel(reason: 'async-requeue');
                      retryFuture = mgr.enqueue(ev);
                    },
                  );
                  final outerFuture = Future<Object?>.value(mgr.enqueue(ev));
                  if (hook == 'isCancelledOnSuccess') {
                    firstCompleter.complete('first-ignored');
                  } else {
                    firstCompleter.completeError(StateError('first-failed'));
                  }
                  outerRes = await outerFuture.timeout(
                    const Duration(seconds: 2),
                  );
                  secondCompleter.complete('retry-ok');
                  retryRes = await Future<Object?>.value(
                    retryFuture,
                  ).timeout(const Duration(seconds: 2));
                  await Future<void>.delayed(Duration.zero);
                },
                (e, _) => uncaught.add(e),
              );
              expect(
                mgr.activeEventCount,
                0,
                reason: '$hook/$shouldThrow/$mode',
              );
              expect(
                mgr.ownedAdmissionCount,
                0,
                reason: '$hook/$shouldThrow/$mode',
              );
              expect(
                mgr.physicalActionCount,
                0,
                reason: '$hook/$shouldThrow/$mode',
              );

              results[mode] = (
                outerRes: outerRes,
                retryRes: retryRes,
                retryCompleted: ev.state is EventComplete,
                canRetry: ev.canRetry,
                uncaughtCount: uncaught.length,
              );
            }

            final tag = 'hook=$hook throw=$shouldThrow';
            expect(results['fast']!.outerRes, isNull, reason: tag);
            expect(results['fast']!.retryRes, 'retry-ok', reason: tag);
            expect(results['fast']!.retryCompleted, isTrue, reason: tag);
            expect(results['fast']!.canRetry, isTrue, reason: tag);
            expect(
              results['fast']!.retryRes,
              results['slow']!.retryRes,
              reason: tag,
            );
            expect(
              results['fast']!.retryCompleted,
              results['slow']!.retryCompleted,
              reason: tag,
            );
            expect(
              results['fast']!.canRetry,
              results['slow']!.canRetry,
              reason: tag,
            );
            expect(
              results['fast']!.uncaughtCount,
              shouldThrow ? 1 : 0,
              reason: tag,
            );
            expect(
              results['fast']!.uncaughtCount,
              results['slow']!.uncaughtCount,
              reason: tag,
            );
          }
        }
      },
    );
  });
}

void Function() _timerTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;

class _DisposeOrCancelAsyncTimeoutEvent extends BaseEvent<void> {
  _DisposeOrCancelAsyncTimeoutEvent({
    required this.hangingFuture,
    required this.trigger,
    required this.cancelToken,
    required this.attachTokenUpfront,
  });

  final Future<Object?> hangingFuture;
  final String trigger;
  final EventToken cancelToken;
  final bool attachTokenUpfront;
  EventManager<void>? _manager;
  EventToken? _activeToken;

  @override
  EventToken? get token => attachTokenUpfront ? cancelToken : _activeToken;

  @override
  Duration? get timeout {
    if (trigger == 'disposeInTimeoutGetter') {
      _manager?.dispose();
    }
    return const Duration(seconds: 30);
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    _manager = manager;
    if (trigger == 'disposeInBuild') {
      manager.dispose();
    } else if (trigger == 'tokenCancelInBuild') {
      _activeToken = cancelToken;
      cancelToken.cancel(reason: 'cancelled-in-build');
    }
    return hangingFuture;
  }
}

class _RetriedFastAsyncTimeoutEvent extends BaseEvent<void> {
  _RetriedFastAsyncTimeoutEvent({
    required this.attempt2Future,
    required this.attempt2Timeout,
  });

  final Future<Object?> attempt2Future;
  final Duration attempt2Timeout;
  int attempts = 0;

  @override
  Duration? get timeout => attempts >= 2 ? attempt2Timeout : null;

  @override
  RetryPolicy? get retryPolicy => const RetryPolicy(
    maxAttempts: 2,
    backoff: RetryBackoff.constant(Duration(milliseconds: 5)),
  );

  @override
  Future<Object?> buildAction(EventManager<void> manager) {
    attempts++;
    if (attempts == 1) {
      return Future<Object?>.delayed(
        Duration.zero,
        () => Future<Object?>.error(StateError('attempt-1-fail')),
      );
    }
    return attempt2Future;
  }
}

class _MetadataCancellingFastEvent extends BaseEvent<void> {
  _MetadataCancellingFastEvent({
    required this.mode,
    required this.sideEffect,
    required this.pendingFuture,
  });

  final String mode;
  final String sideEffect;
  final Future<Object?> pendingFuture;
  EventManager<void>? _manager;
  bool _armed = false;

  int _postBuildTokenReads = 0;

  @override
  EventToken? get token {
    if (_armed) {
      _postBuildTokenReads++;
      final target = mode == 'syncThrowRetry' ? 5 : 3;
      if (_postBuildTokenReads == target) {
        _armed = false;
        if (sideEffect == 'cancelEvent') {
          cancel(reason: 'cancelled-in-materialize-token');
        } else {
          _manager?.dispose();
        }
      }
    }
    return null;
  }

  @override
  RetryPolicy? get retryPolicy => mode == 'syncThrowRetry'
      ? const RetryPolicy(
          maxAttempts: 1,
          backoff: RetryBackoff.constant(Duration(milliseconds: 10)),
        )
      : null;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    _manager = manager;
    _armed = true;
    if (mode == 'syncThrowRetry') {
      throw StateError('sync-fail-before-materialize');
    }
    return pendingFuture;
  }
}

class _OneShotIsEnabledFallbackEvent extends BaseEvent<void> {
  _OneShotIsEnabledFallbackEvent({required this.fallback});

  final String fallback;
  int isEnabledCalls = 0;
  bool ran = false;
  EventToken? _token;
  bool _paused = false;

  void unpause() => _paused = false;

  @override
  EventToken? get token => _token;

  @override
  bool get isPaused => _paused || super.isPaused;

  @override
  bool isEnabled(EventManager<void> manager) {
    isEnabledCalls++;
    if (isEnabledCalls > 1) return false;
    switch (fallback) {
      case 'stateController':
        stateController;
      case 'token':
        _token = EventToken();
      case 'paused':
        _paused = true;
        manager.pauseEvents();
    }
    return true;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    ran = true;
    return 'ok';
  }
}

class _OverriddenCancelledSyncThrowEvent extends BaseEvent<void> {
  bool _flag = false;

  @override
  bool get isCancelled => _flag || super.isCancelled;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    _flag = true;
    throw StateError('aborted');
  }
}

class _ThrowingPausedRetryEvent extends BaseEvent<void> {
  _ThrowingPausedRetryEvent({
    required this.failOnceError,
    required this.pausedError,
  });

  final StateError failOnceError;
  final StateError pausedError;
  int attempts = 0;
  bool throwOnIsPaused = false;

  @override
  bool get isPaused {
    if (throwOnIsPaused) throw pausedError;
    return super.isPaused;
  }

  @override
  RetryPolicy? get retryPolicy => const RetryPolicy(
    maxAttempts: 2,
    backoff: RetryBackoff.constant(Duration(milliseconds: 50)),
  );

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    attempts++;
    throw failOnceError;
  }
}

class _RecoveringRetryEvent extends BaseEvent<void> {
  int attempts = 0;

  @override
  RetryPolicy? get retryPolicy => const RetryPolicy(
    maxAttempts: 2,
    backoff: RetryBackoff.constant(Duration(milliseconds: 50)),
  );

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    attempts++;
    if (attempts == 1) throw StateError('transient-failure');
    return 'recovered';
  }
}

class _ThrowingPausedEvent extends BaseEvent<void> {
  _ThrowingPausedEvent(this.pausedError);

  final StateError pausedError;
  bool throwOnIsPaused = false;

  @override
  bool get isPaused {
    if (throwOnIsPaused) throw pausedError;
    return super.isPaused;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => 'never';
}

class _NamedSuccessEvent extends BaseEvent<void> {
  _NamedSuccessEvent(this.value);

  final String value;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => value;
}

class _TokenOverrideEvent extends BaseEvent<void> {
  _TokenOverrideEvent(this._customToken, this.value);

  final EventToken _customToken;
  final String value;
  int runs = 0;

  @override
  EventToken? get token => _customToken;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    runs++;
    return value;
  }
}

class _ThrowingTokenEvent extends BaseEvent<void> {
  _ThrowingTokenEvent(this.error, {required this.throwInitially})
    : _armed = throwInitially;

  final StateError error;
  final bool throwInitially;
  bool _armed;

  @override
  EventToken? get token {
    if (_armed) throw error;
    return null;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    _armed = true;
    return 'built';
  }
}

class _PromoteThrowTokenEvent extends BaseEvent<void> {
  _PromoteThrowTokenEvent(
    this.tokenError, {
    required this.throwOnArmedRead,
    this.asyncFuture,
    this.timeoutDuration,
  });

  final StateError tokenError;
  final int throwOnArmedRead;
  final Future<Object?>? asyncFuture;
  final Duration? timeoutDuration;
  bool _armed = false;
  int _armedReads = 0;

  @override
  Duration? get timeout => timeoutDuration;

  @override
  EventToken? get token {
    if (_armed) {
      _armedReads++;
      if (_armedReads >= throwOnArmedRead) throw tokenError;
    }
    return null;
  }

  @override
  RetryPolicy? get retryPolicy {
    if (asyncFuture != null) return null;
    _armed = true;
    return const RetryPolicy(
      maxAttempts: 1,
      backoff: RetryBackoff.constant(Duration(milliseconds: 10)),
    );
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    if (asyncFuture case final future?) {
      _armed = true;
      return future;
    }
    throw StateError('action-trigger-retry');
  }
}

class _AttachThrowingDoneListenerEvent extends BaseEvent<void> {
  _AttachThrowingDoneListenerEvent(this.listenerError);

  final StateError listenerError;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    listen(onDone: (_) => throw listenerError);
    return 'done-value';
  }
}

class _MidActionTokenCancelEvent extends BaseEvent<void> {
  _MidActionTokenCancelEvent({
    required this.cancelToken,
    required this.cancelDuringBuild,
    required this.onCancelObserved,
    this.asyncCompleter,
    this.timeoutDuration,
  });

  final EventToken cancelToken;
  final bool cancelDuringBuild;
  final void Function(Object? reason) onCancelObserved;
  final Completer<Object?>? asyncCompleter;
  final Duration? timeoutDuration;
  EventToken? _activeToken;

  void armCancelledToken() {
    _activeToken = cancelToken;
  }

  @override
  Duration? get timeout => timeoutDuration;

  @override
  EventToken? get token => _activeToken;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    if (cancelDuringBuild) {
      listen(onCancel: onCancelObserved);
      _activeToken = cancelToken;
    } else {
      // For inline async path, leave _stateControllerField null so it takes
      // _driveFastAsyncNoDone, then verify cancel via state + listener attached
      // after entering inline async.
      final future = asyncCompleter!.future;
      scheduleMicrotask(() {
        if (!isUsed) listen(onCancel: onCancelObserved);
      });
      return future;
    }
    return asyncCompleter?.future ?? 'sync-ignored';
  }
}

class _RetryPolicySideEffectEvent extends BaseEvent<void> {
  _RetryPolicySideEffectEvent({required this.onReadPolicy});

  final void Function(BaseEvent<void> event, EventManager<void> manager)
  onReadPolicy;
  late EventManager<void> _manager;

  @override
  RetryPolicy? get retryPolicy {
    onReadPolicy(this, _manager);
    return null;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    _manager = manager;
    throw StateError('action-failure');
  }
}

class _DisposeInTokenEvent extends BaseEvent<void> {
  _DisposeInTokenEvent({
    required this.mode,
    required this.pendingFuture,
    required this.syncError,
  });

  final String mode;
  final Future<Object?> pendingFuture;
  final StateError syncError;
  EventManager<void>? _manager;
  bool _armed = false;

  @override
  EventToken? get token {
    if (_armed) {
      _armed = false;
      _manager?.dispose();
    }
    return null;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    _manager = manager;
    _armed = true;
    return switch (mode) {
      'async' => pendingFuture,
      'sync' => 'sync-value',
      'syncThrow' => throw syncError,
      _ => throw AssertionError(mode),
    };
  }
}

class _ThrowingCancelDataToken extends EventToken {
  _ThrowingCancelDataToken(this.error);

  final StateError error;

  @override
  bool get isCancelled => true;

  @override
  TokenCancellation? get cancelData => throw error;
}

class _MidActionBadCancelTokenEvent extends BaseEvent<void> {
  _MidActionBadCancelTokenEvent({
    required this.badToken,
    required this.armDuringBuild,
    this.asyncCompleter,
    this.timeoutDuration,
    this.throwInBuild,
  });

  final EventToken badToken;
  final bool armDuringBuild;
  final Completer<Object?>? asyncCompleter;
  final Duration? timeoutDuration;
  final StateError? throwInBuild;
  EventToken? _activeToken;

  void armToken() => _activeToken = badToken;

  @override
  Duration? get timeout => timeoutDuration;

  @override
  EventToken? get token => _activeToken;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    if (armDuringBuild) _activeToken = badToken;
    if (throwInBuild case final err?) throw err;
    return asyncCompleter?.future ?? 'sync-ignored';
  }
}

class _CustomPausedEvent extends BaseEvent<void> {
  bool paused = true;
  bool ran = false;

  @override
  bool get isPaused => paused || super.isPaused;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    ran = true;
    return 'resumed-ok';
  }
}

class _ThrowingIsPausedEvent extends BaseEvent<void> {
  _ThrowingIsPausedEvent(this.error);

  final StateError error;
  bool ran = false;

  @override
  bool get isPaused => throw error;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    ran = true;
    return 'should-not-run';
  }
}

class _AsyncSuccessNoPolicyReadEvent extends BaseEvent<void> {
  int retryPolicyReads = 0;

  @override
  RetryPolicy? get retryPolicy {
    retryPolicyReads++;
    return null;
  }

  @override
  Future<Object?> buildAction(EventManager<void> manager) async {
    await Future<void>.delayed(Duration.zero);
    return 'async-ok';
  }
}

class _DynamicAsyncRetryEvent extends BaseEvent<void> {
  int attempts = 0;
  RetryPolicy? _policy;
  final hookOrder = <String>[];

  @override
  RetryPolicy? get retryPolicy {
    hookOrder.add('retryPolicy');
    return _policy;
  }

  @override
  BaseError buildError(
    Object error,
    StackTrace? stackTrace,
    EventManager<void> manager,
  ) {
    hookOrder.add('buildError');
    return super.buildError(error, stackTrace, manager);
  }

  @override
  Future<Object?> buildAction(EventManager<void> manager) async {
    attempts++;
    await Future<void>.delayed(Duration.zero);
    if (attempts == 1) {
      _policy = const RetryPolicy(
        maxAttempts: 1,
        backoff: RetryBackoff.constant(Duration(milliseconds: 5)),
      );
      throw StateError('transient-async-fail');
    }
    return 'recovered-async';
  }
}

class _OrderedHookSyncThrowEvent extends BaseEvent<void> {
  _OrderedHookSyncThrowEvent({required this.withRetry});

  final bool withRetry;
  int attempts = 0;
  final hookOrder = <String>[];

  @override
  RetryPolicy? get retryPolicy {
    hookOrder.add('retryPolicy');
    return withRetry
        ? const RetryPolicy(
            maxAttempts: 1,
            backoff: RetryBackoff.constant(Duration(milliseconds: 5)),
          )
        : null;
  }

  @override
  BaseError buildError(
    Object error,
    StackTrace? stackTrace,
    EventManager<void> manager,
  ) {
    hookOrder.add('buildError');
    return super.buildError(error, stackTrace, manager);
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    attempts++;
    if (attempts == 1) throw StateError('sync-fail-once');
    return 'recovered-sync';
  }
}

class _ReentrantOnDoneSelfEvent extends BaseEvent<void> {
  int runs = 0;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    runs++;
    if (runs == 1) {
      listen(
        onDone: (_) => unawaited(Future<Object?>.value(manager.enqueue(this))),
      );
      return 'run-1';
    }
    return 'run-2';
  }
}

class _RejectingOutput extends LogOutput {
  @override
  void writeEntry(LogEntry entry) => throw StateError('rejected');

  @override
  Future<void> flush() async {}
}

class _CaptureGroupOutput extends LogOutput {
  final groups = <(LogGroup, List<LogEntry>)>[];

  @override
  void writeEntry(LogEntry entry) {}

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    groups.add((group, List<LogEntry>.of(entries)));
  }

  @override
  Future<void> flush() async {}
}

class _ThrowingThenFuture implements Future<Object?> {
  _ThrowingThenFuture(this.error);

  final StateError error;

  @override
  Future<R> then<R>(
    FutureOr<R> Function(Object? value) onValue, {
    Function? onError,
  }) => throw error;

  @override
  Future<Object?> catchError(
    Function onError, {
    bool Function(Object error)? test,
  }) => throw error;

  @override
  Future<Object?> whenComplete(FutureOr<void> Function() action) => throw error;

  @override
  Stream<Object?> asStream() => throw error;

  @override
  Future<Object?> timeout(
    Duration timeLimit, {
    FutureOr<Object?> Function()? onTimeout,
  }) => throw error;
}

class _ThrowingThenSettlementEvent extends BaseEvent<void> {
  _ThrowingThenSettlementEvent({
    required this.actionFuture,
    required this.thenBoom,
  });

  final Future<Object?> actionFuture;
  final StateError thenBoom;

  @override
  Future<Object?> physicalCompletion(Future<Object?> action) =>
      _ThrowingThenFuture(thenBoom);

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => actionFuture;
}

class _Pass11PromoteSettlementEvent extends BaseEvent<void> {
  _Pass11PromoteSettlementEvent({
    required this.actionFuture,
    required this.settlementFuture,
    required this.mode,
    required this.hookBoom,
  });

  final Future<Object?> actionFuture;
  final Future<Object?> settlementFuture;
  final String mode;
  final StateError hookBoom;
  bool _settlementReturned = false;
  bool _threw = false;
  int _tokenReadsAfterSettlement = 0;

  @override
  Future<Object?> physicalCompletion(Future<Object?> action) {
    _settlementReturned = true;
    return settlementFuture;
  }

  @override
  bool get isCancelled {
    if (_settlementReturned && !_threw && mode == 'isCancelledThrows') {
      _threw = true;
      throw hookBoom;
    }
    return super.isCancelled;
  }

  @override
  EventToken? get token {
    if (_settlementReturned && !_threw && mode == 'tokenThrowsInFromFast') {
      _tokenReadsAfterSettlement++;
      // Read 1 is inside _isFastCancelled; read 2 is inside
      // _QueuedEvent._fromRunningFast -> attachToOwner.
      if (_tokenReadsAfterSettlement >= 2) {
        _threw = true;
        throw hookBoom;
      }
    }
    return null;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => actionFuture;
}

class _Pass11Admission extends EventAdmission<Object, Object, Object> {
  _Pass11Admission({
    required this.action,
    this.settlement,
    this.useInline = false,
    this.throwOnBeginInline,
    this.throwOnEndInline,
    this.throwOnTrackAction,
    this.throwOnIsCancelled,
    this.policy,
    super.initiallyTerminated = false,
  });

  final Future<Object?> action;
  final Future<Object?>? settlement;
  final bool useInline;
  final StateError? throwOnBeginInline;
  final StateError? throwOnEndInline;
  final StateError? throwOnTrackAction;
  final StateError? throwOnIsCancelled;
  final RetryPolicy? policy;

  int buildCalls = 0;
  bool completedCalled = false;
  bool failedCalled = false;

  @override
  bool isManagerClosed(Object manager) => false;

  @override
  bool get isPaused => false;

  @override
  int get priority => 0;

  @override
  EventToken? get token => null;

  @override
  bool get isCancelled {
    if (throwOnIsCancelled case final err?) throw err;
    return false;
  }

  @override
  Duration? get timeout => null;

  @override
  RetryPolicy? get retryPolicy => policy;

  @override
  void attachToOwner(Object manager) {}

  @override
  void detachFromOwner(Object? manager, {required bool wasQueued}) {}

  @override
  void removeStateObserver() {}

  @override
  void publishState(Object state) {}

  @override
  Object startState() => 'start';

  @override
  Object completeState(Object? data) => 'complete';

  @override
  Object errorState(Object failure) => 'error';

  @override
  Object cancelState({Object? reason, bool retriable = true}) => 'cancel';

  @override
  Object retryState(int attempt, Duration delay) => 'retry';

  @override
  void prepareQueue(Object manager) {}

  @override
  void insertIntoQueue(Object manager) {}

  @override
  void recordCompletion(Object manager) {}

  @override
  Future<Object?> physicalCompletion(Future<Object?> action) =>
      settlement ?? action;

  @override
  bool beginInlineAction(Object manager) {
    if (throwOnBeginInline case final err?) throw err;
    return useInline;
  }

  @override
  void endInlineAction(Object manager) {
    if (throwOnEndInline case final err?) throw err;
  }

  @override
  Future<void> trackAction(Object manager, Future<Object?> action) {
    if (throwOnTrackAction case final err?) throw err;
    return Future<void>.value();
  }

  @override
  FutureOr<Object?> buildAction(Object manager) {
    buildCalls++;
    return action;
  }

  @override
  Object buildFailure(
    Object error,
    StackTrace stackTrace,
    Object manager,
  ) => error;

  @override
  void completed(Object? data) {
    completedCalled = true;
  }

  @override
  void failed(Object failure) {
    failedCalled = true;
  }
}

class _Pass11ThrowingMetadataSyncEvent extends BaseEvent<void> {
  _Pass11ThrowingMetadataSyncEvent({required this.mode, required this.boom});

  final String mode;
  final StateError boom;
  int buildCalls = 0;

  @override
  String get name => mode == 'name' ? throw boom : 'P16Event';

  @override
  String get description => mode == 'description' ? throw boom : 'p16-desc';

  @override
  String toString() => mode == 'toString' ? throw boom : 'P16Event()';

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    buildCalls++;
    return 'should-never-run';
  }
}

class _Pass11CountingMetadataSyncEvent extends BaseEvent<void> {
  int nameReads = 0;
  int descriptionReads = 0;
  int toStringReads = 0;

  @override
  String get name {
    nameReads++;
    return 'CountedEvent';
  }

  @override
  String get description {
    descriptionReads++;
    return 'counted-desc';
  }

  @override
  String toString() {
    toStringReads++;
    return 'CountedEvent()';
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => 'counted-ok';
}

class _Pass12ThrowingThenTimeoutRetryEvent extends BaseEvent<void> {
  int attempts = 0;

  @override
  Duration? get timeout => const Duration(milliseconds: 20);

  @override
  RetryPolicy? get retryPolicy => const RetryPolicy(
    maxAttempts: 1,
    backoff: RetryBackoff.constant(Duration(milliseconds: 5)),
  );

  @override
  Future<Object?> physicalCompletion(Future<Object?> action) =>
      Future<Object?>.value('settled');

  @override
  Future<Object?> buildAction(EventManager<void> manager) {
    attempts++;
    if (attempts == 1) {
      return _ThrowingThenFuture(StateError('sync-then-boom-p12'));
    }
    return Future<Object?>.value('retry-succeeded');
  }
}

class _Pass12CountingTimeoutAsyncEvent extends BaseEvent<void> {
  int timeoutReads = 0;

  @override
  Duration? get timeout {
    timeoutReads++;
    return const Duration(seconds: 5);
  }

  @override
  Future<Object?> buildAction(EventManager<void> manager) async {
    await Future<void>.delayed(Duration.zero);
    return 'async-with-timeout';
  }
}

class _Pass13BuildActionCancelEvent extends BaseEvent<void> {
  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    cancel(reason: 'build-cancel');
    return null;
  }
}

class _Pass13CountingAsyncEvent extends BaseEvent<void> {
  _Pass13CountingAsyncEvent(this._future);

  final Future<Object?> _future;
  int nameReads = 0;
  int descriptionReads = 0;
  int toStringReads = 0;

  @override
  String get name {
    nameReads++;
    return 'Pass13Async';
  }

  @override
  String get description {
    descriptionReads++;
    return 'p13-async-desc';
  }

  @override
  String toString() {
    toStringReads++;
    return 'Pass13Async()';
  }

  @override
  Future<Object?> buildAction(EventManager<void> manager) => _future;
}

class _Pass13CountingRetryEvent extends BaseEvent<void> {
  int attempts = 0;
  int nameReads = 0;
  int descriptionReads = 0;
  int toStringReads = 0;

  @override
  String get name {
    nameReads++;
    return 'Pass13Retry';
  }

  @override
  String get description {
    descriptionReads++;
    return 'p13-retry-desc';
  }

  @override
  String toString() {
    toStringReads++;
    return 'Pass13Retry()';
  }

  @override
  RetryPolicy? get retryPolicy => const RetryPolicy(
    maxAttempts: 2,
    backoff: RetryBackoff.constant(Duration(milliseconds: 5)),
  );

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    attempts++;
    if (attempts == 1) throw StateError('attempt-1');
    return 'retry-ok';
  }
}

class _Pass14OrderEvent extends BaseEvent<void> {
  _Pass14OrderEvent(this.label, this.execOrder);

  final String label;
  final List<String> execOrder;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    execOrder.add(label);
    return label;
  }
}

class _Pass14MetadataSideEffectEvent extends BaseEvent<void> {
  _Pass14MetadataSideEffectEvent({
    required this.label,
    required this.execOrder,
    required this.onNameRead,
  });

  final String label;
  final List<String> execOrder;
  final void Function() onNameRead;
  bool _ranSideEffect = false;
  int buildCalls = 0;

  @override
  String get name {
    if (!_ranSideEffect) {
      _ranSideEffect = true;
      onNameRead();
    }
    return 'Pass14_$label';
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    buildCalls++;
    execOrder.add(label);
    return label;
  }
}

class _Pass15DisableInBuildAsyncEvent extends BaseEvent<void> {
  _Pass15DisableInBuildAsyncEvent({required this.log, required this.future});

  final EventLogger<void> log;
  final Future<Object?> future;

  @override
  Future<Object?> buildAction(EventManager<void> manager) {
    log.isEnabled = false;
    return future;
  }
}

class _Pass15BuildActionEvent extends BaseEvent<void> {
  _Pass15BuildActionEvent({required this.action});

  final FutureOr<Object?> Function(
    _Pass15BuildActionEvent event,
    EventManager<void> manager,
  )
  action;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) =>
      action(this, manager);
}

class _TracingGroupOutput extends _CaptureGroupOutput {
  _TracingGroupOutput(this.trace);

  final List<String> trace;

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    trace.add('output:writeGroup');
    super.writeGroup(group, entries);
  }
}

class _Pass15ThrowingToString {
  _Pass15ThrowingToString(this.error);

  final StateError error;

  @override
  String toString() => throw error;
}

class _Pass16InspectStateInMetadataEvent extends BaseEvent<void> {
  bool stateWasQueueInToString = false;
  bool stateWasQueueInName = false;
  bool stateWasQueueInDescription = false;

  String _stateLabel() => state is EventQueue ? 'EventQueue' : '${state?.name}';

  @override
  String toString() {
    stateWasQueueInToString = state is EventQueue;
    return 'ToString:${_stateLabel()}';
  }

  @override
  String get name {
    stateWasQueueInName = state is EventQueue;
    return 'Name:${_stateLabel()}';
  }

  @override
  String get description {
    stateWasQueueInDescription = state is EventQueue;
    return 'Desc:${_stateLabel()}';
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => 'meta-ok';
}

class _Pass17PauseResumeInIsEnabledEvent extends BaseEvent<void> {
  @override
  bool isEnabled(EventManager<void> manager) {
    pause();
    resume();
    return false;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => 'never';
}

class _Pass18CancelReenqueueThrowEvent extends BaseEvent<void> {
  _Pass18CancelReenqueueThrowEvent({
    required this.hook,
    required this.boom,
    required this.onReenqueue,
    required this.secondFuture,
  });

  final String hook;
  final StateError boom;
  final void Function() onReenqueue;
  final Future<Object?> secondFuture;
  bool _triggered = false;
  int _attempts = 0;

  @override
  String get name {
    if (hook == 'name' && !_triggered) {
      _triggered = true;
      onReenqueue();
      throw boom;
    }
    return 'Pass18ThrowName';
  }

  @override
  String get description {
    if (hook == 'description' && !_triggered) {
      _triggered = true;
      onReenqueue();
      throw boom;
    }
    return 'Pass18ThrowDesc';
  }

  @override
  BaseError buildError(
    Object error,
    StackTrace? stackTrace,
    EventManager<void> manager,
  ) {
    if (hook == 'buildError' && !_triggered) {
      _triggered = true;
      onReenqueue();
      throw boom;
    }
    return super.buildError(error, stackTrace, manager);
  }

  @override
  RetryPolicy? get retryPolicy {
    if (hook == 'retryPolicy' && !_triggered) {
      _triggered = true;
      onReenqueue();
      throw boom;
    }
    return null;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    _attempts++;
    if ((hook == 'buildError' || hook == 'retryPolicy') && _attempts == 1) {
      throw StateError('trigger-error-hook');
    }
    return secondFuture;
  }
}

class _Pass18RetryInErrorHookEvent extends BaseEvent<void> {
  _Pass18RetryInErrorHookEvent({
    required this.attachErrorListener,
    required this.secondFuture,
    required this.onErrorListener,
  });

  final bool attachErrorListener;
  final Future<Object?> secondFuture;
  final void Function() onErrorListener;
  int _attempts = 0;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    _attempts++;
    if (_attempts == 1) {
      if (attachErrorListener) {
        listen(onError: (_) => onErrorListener());
      }
      throw StateError('first-attempt-fail');
    }
    return secondFuture;
  }
}

class _Pass18DriveFastAsyncHookEvent extends BaseEvent<void> {
  _Pass18DriveFastAsyncHookEvent({
    required this.hook,
    required this.shouldThrow,
    required this.boom,
    required this.firstFuture,
    required this.secondFuture,
    required this.onCancelAndReenqueue,
  });

  final String hook;
  final bool shouldThrow;
  final StateError boom;
  final Future<Object?> firstFuture;
  final Future<Object?> secondFuture;
  final void Function() onCancelAndReenqueue;
  int _attempts = 0;
  bool _inPostAwait = false;
  bool _triggered = false;

  @override
  bool get isCancelled {
    if (_inPostAwait &&
        !_triggered &&
        (hook == 'isCancelledOnSuccess' || hook == 'isCancelledOnError')) {
      _triggered = true;
      onCancelAndReenqueue();
      if (shouldThrow) throw boom;
    }
    return super.isCancelled;
  }

  @override
  BaseError buildError(
    Object error,
    StackTrace? stackTrace,
    EventManager<void> manager,
  ) {
    if (_inPostAwait && !_triggered && hook == 'buildError') {
      _triggered = true;
      onCancelAndReenqueue();
      if (shouldThrow) throw boom;
    }
    return super.buildError(error, stackTrace, manager);
  }

  @override
  RetryPolicy? get retryPolicy {
    if (_inPostAwait && !_triggered && hook == 'retryPolicy') {
      _triggered = true;
      onCancelAndReenqueue();
      if (shouldThrow) throw boom;
    }
    return null;
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    _attempts++;
    if (_attempts == 1) {
      return firstFuture.whenComplete(() => _inPostAwait = true);
    }
    return secondFuture;
  }
}
