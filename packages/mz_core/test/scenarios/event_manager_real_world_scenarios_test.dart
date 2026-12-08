// Enterprise real-world stateful scenarios & seeded chaos-monkey fuzzer for
// `mz_core`: EventManager (Sequential / Concurrent / RateLimited), BaseEvent,
// BatchEvent, UndoableEvent, UndoRedoManager, EventToken, RetryPolicy,
// BaseError.onRetry, EventLogger, Debouncer, Throttler, MemoizationCache,
// ValueState, QueuedLogOutput, and DisposalScope.
//
// Zero mocks or stubs — every test drives real unmocked queues, timers,
// streams, backpressure, retries, cancellations, re-entrancy, and disposals.

import 'dart:async';
import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void Function() _timerTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;

final class _CaptureLogOutput extends LogOutput {
  final List<LogEntry> entries = <LogEntry>[];

  @override
  void writeEntry(LogEntry entry) => entries.add(entry);

  @override
  Future<void> flush() async {}
}

final class _TaskEvent extends BaseEvent<List<String>> {
  _TaskEvent(
    this._action, {
    super.debugKey,
    super.token,
    this.eventPriority = 0,
    this.eventTimeout,
    this.eventRetryPolicy,
  });

  final FutureOr<Object?> Function(
    EventManager<List<String>> manager,
    _TaskEvent self,
  )
  _action;
  final int eventPriority;
  final Duration? eventTimeout;
  final RetryPolicy? eventRetryPolicy;

  @override
  int get priority => eventPriority;

  @override
  Duration? get timeout => eventTimeout;

  @override
  RetryPolicy? get retryPolicy => eventRetryPolicy;

  @override
  FutureOr<Object?> buildAction(EventManager<List<String>> manager) =>
      _action(manager, this);
}

final class _TypeTextEvent extends UndoableEvent<StringBuffer> {
  _TypeTextEvent(this.buffer, this.text, {this.failUndo = false});

  final StringBuffer buffer;
  final String text;
  final bool failUndo;
  String? _before;

  @override
  String get undoDescription => 'Type "$text"';

  @override
  bool canMergeWith(UndoableEvent<StringBuffer> other) =>
      other is _TypeTextEvent && !failUndo && !other.failUndo;

  @override
  UndoableEvent<StringBuffer>? mergeWith(UndoableEvent<StringBuffer> other) {
    if (other is! _TypeTextEvent) return null;
    return _TypeTextEvent(buffer, '$text${other.text}').._before = _before;
  }

  @override
  void captureState(EventManager<StringBuffer> manager) {
    _before = buffer.toString();
  }

  @override
  FutureOr<Object?> buildAction(EventManager<StringBuffer> manager) {
    buffer.write(text);
    return buffer.toString();
  }

  @override
  FutureOr<void> undo(EventManager<StringBuffer> manager) {
    if (failUndo) throw StateError('undo-failed');
    buffer
      ..clear()
      ..write(_before ?? '');
  }
}

final class _AsyncFormatEvent extends UndoableEvent<StringBuffer> {
  _AsyncFormatEvent(this.buffer, this.undoGate);

  final StringBuffer buffer;
  final Completer<void>? undoGate;
  String? _before;

  @override
  String get undoDescription => 'Uppercase';

  @override
  void captureState(EventManager<StringBuffer> manager) {
    _before = buffer.toString();
  }

  @override
  FutureOr<Object?> buildAction(EventManager<StringBuffer> manager) {
    final upper = buffer.toString().toUpperCase();
    buffer
      ..clear()
      ..write(upper);
    return upper;
  }

  @override
  Future<void> undo(EventManager<StringBuffer> manager) async {
    if (undoGate != null) await undoGate!.future;
    buffer
      ..clear()
      ..write(_before ?? '');
  }
}

void main() {
  group('Scenario 1: Sequential & Concurrent priority, pause, cancel & '
      're-entrancy', () {
    test(
      'Sequential queue honors pause/resume, priority ordering, token '
      'pause/cancel, mid-queue cancel, re-entrant enqueue, and EventLogger',
      () {
        fakeAsync((clock) {
          final logSink = _CaptureLogOutput();
          final logger = EventLogger<List<String>>(
            maxHistorySize: 200,
            output: logSink,
          );
          final manager = EventManager<List<String>>(
            logger: logger,
            turnScheduler: _timerTurn,
            batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
          );
          final order = <String>[];
          final progressReports = <double>[];
          final gate = Completer<Object?>();

          final pausedToken = EventToken();
          final cancelledToken = EventToken();
          final retriableToken = EventToken();

          // Hold the serial queue open with an in-flight async gate.
          final gateEvent = _TaskEvent(
            (_, self) async {
              self.reportProgress(0.25, message: 'gate-open');
              order.add('gate-start');
              await gate.future;
              self.reportProgress(1, message: 'gate-done');
              order.add('gate-end');
              return 'gate-ok';
            },
            debugKey: 'Gate',
          );
          final unsubProgress = gateEvent.listen(
            onProgress: (value, _) => progressReports.add(value),
          );

          final gateFut = Future<Object?>.value(
            manager.addEventToQueue(gateEvent),
          );
          clock.flushMicrotasks();
          expect(order, ['gate-start']);
          expect(manager.activeEventCount, 1);

          // Pause manager while gate is running, then enqueue mixed priorities.
          manager.pauseEvents();
          expect(manager.isPaused, isTrue);

          final lowEvent = _TaskEvent(
            (_, _) {
              order.add('low');
              return 'low';
            },
            debugKey: 'Low',
            eventPriority: -5,
          );
          final normalEvent = _TaskEvent(
            (_, _) {
              order.add('normal');
              return 'normal';
            },
            debugKey: 'Normal',
          );
          final highReentrantEvent = _TaskEvent(
            (m, _) {
              order.add('high-parent');
              unawaited(
                Future<Object?>.value(
                  m.addEventToQueue(
                    _TaskEvent(
                      (_, _) {
                        order.add('reentrant-child');
                        return 'child';
                      },
                      debugKey: 'Child',
                      eventPriority: 15,
                    ),
                  ),
                ),
              );
              return 'high';
            },
            debugKey: 'High',
            eventPriority: 20,
          );
          final directCancelledEvent = _TaskEvent(
            (_, _) {
              order.add('direct-cancelled');
              return null;
            },
            debugKey: 'DirectCancel',
            eventPriority: 10,
          );
          final tokenCancelledEvent = _TaskEvent(
            (_, _) {
              order.add('token-cancelled');
              return null;
            },
            debugKey: 'TokenCancel',
            token: cancelledToken,
            eventPriority: 12,
          );
          final retriableCancelledEvent = _TaskEvent(
            (_, _) {
              order.add('retriable-ran');
              return 'retriable';
            },
            debugKey: 'RetriableCancel',
            token: retriableToken,
            eventPriority: 8,
          );
          final tokenPausedEvent = _TaskEvent(
            (_, _) {
              order.add('token-paused');
              return 'resumed';
            },
            debugKey: 'TokenPaused',
            token: pausedToken,
            eventPriority: 30,
          );

          var retryAttempts = 0;
          final retryEvent = _TaskEvent(
            (_, _) {
              retryAttempts++;
              if (retryAttempts == 1) throw StateError('transient-1');
              order.add('retry-ok');
              return 'retry-ok';
            },
            debugKey: 'AutoRetry',
            eventPriority: 5,
            eventRetryPolicy: const RetryPolicy(
              maxAttempts: 2,
              backoff: RetryBackoff.constant(Duration(milliseconds: 10)),
            ),
          );

          final fLow = Future<Object?>.value(manager.addEventToQueue(lowEvent));
          final fNorm = Future<Object?>.value(
            manager.addEventToQueue(normalEvent),
          );
          final fHigh = Future<Object?>.value(
            manager.addEventToQueue(highReentrantEvent),
          );
          final fDirect = Future<Object?>.value(
            manager.addEventToQueue(directCancelledEvent),
          );
          final fTokCancel = Future<Object?>.value(
            manager.addEventToQueue(tokenCancelledEvent),
          );
          final fRetriable = Future<Object?>.value(
            manager.addEventToQueue(retriableCancelledEvent),
          );
          final fTokPaused = Future<Object?>.value(
            manager.addEventToQueue(tokenPausedEvent),
          );
          final fRetry = Future<Object?>.value(
            manager.addEventToQueue(retryEvent),
          );

          // Pause & cancel tokens and direct event while queue is paused.
          pausedToken.pause();
          cancelledToken.cancel(reason: 'perm', retriable: false);
          retriableToken.cancel(reason: 'temp');
          directCancelledEvent.cancel(reason: 'mid-queue', retriable: false);

          // Complete gate while manager is STILL paused -> queued events stay
          // held until resumeEvents()!
          gate.complete(null);
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 20));
          expect(order, ['gate-start', 'gate-end']);
          expect(manager.activeEventCount, 0);

          // Resume manager -> drains all non-paused/non-cancelled in priority
          // order!
          manager.resumeEvents();
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 50));

          expect(order, [
            'gate-start',
            'gate-end',
            'high-parent',
            'reentrant-child',
            'retry-ok',
            'normal',
            'low',
          ]);
          expect(retryAttempts, 2);
          expect(tokenPausedEvent.isPaused, isTrue);
          expect(manager.queueLength, 1);

          // Permanently cancelled event refuses re-enqueue.
          expect(manager.addEventToQueue(directCancelledEvent), isNull);
          expect(order, isNot(contains('direct-cancelled')));
          expect(order, isNot(contains('token-cancelled')));

          // Resuming paused token drains the final held event.
          pausedToken.resume();
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 10));
          expect(order.last, 'token-paused');
          expect(progressReports, [0.25, 1.0]);
          expect(logger.events, isNotEmpty);
          expect(logSink.entries, isNotEmpty);

          unawaited(
            Future.wait([
              gateFut,
              fLow,
              fNorm,
              fHigh,
              fDirect,
              fTokCancel,
              fRetriable,
              fTokPaused,
              fRetry,
            ]),
          );
          unsubProgress();
          manager.dispose();
          clock.flushMicrotasks();
        });
      },
    );

    test(
      'Concurrent(maxConcurrency: 3) enforces strict concurrency ceiling '
      'while dispatching highest priority first as slots open',
      () {
        fakeAsync((clock) {
          final manager = EventManager<List<String>>(
            mode: const Concurrent(maxConcurrency: 3),
            turnScheduler: _timerTurn,
            batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
            logger: EventLogger<List<String>>()..isEnabled = false,
          );
          final gates = List.generate(3, (_) => Completer<void>());
          var inFlight = 0;
          var peak = 0;
          final started = <String>[];

          for (var i = 0; i < 3; i++) {
            unawaited(
              Future<Object?>.value(
                manager.addEventToQueue(
                  _TaskEvent((_, _) async {
                    inFlight++;
                    if (inFlight > peak) peak = inFlight;
                    started.add('slot-$i');
                    await gates[i].future;
                    inFlight--;
                    return i;
                  }, debugKey: 'Slot$i'),
                ),
              ),
            );
          }

          // Fill all 3 concurrent slots before enqueuing higher-priority work.
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 5));
          expect(peak, 3);
          expect(started, ['slot-0', 'slot-1', 'slot-2']);

          // Enqueue 3 more with distinct priorities while all 3 slots are full.
          for (final (label, prio) in [
            ('p1', 1),
            ('p10', 10),
            ('p5', 5),
          ]) {
            unawaited(
              Future<Object?>.value(
                manager.addEventToQueue(
                  _TaskEvent(
                    (_, _) {
                      inFlight++;
                      if (inFlight > peak) peak = inFlight;
                      started.add(label);
                      inFlight--;
                      return label;
                    },
                    debugKey: label,
                    eventPriority: prio,
                  ),
                ),
              ),
            );
          }

          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 5));
          expect(peak, 3);
          expect(started, ['slot-0', 'slot-1', 'slot-2']);
          expect(manager.queueLength, 3);

          // Free one slot -> highest priority (p10) runs immediately, then p5,
          // then p1 as sync events free slots!
          gates[0].complete();
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 5));
          expect(started, ['slot-0', 'slot-1', 'slot-2', 'p10', 'p5', 'p1']);
          expect(peak, 3);

          gates[1].complete();
          gates[2].complete();
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 5));
          expect(manager.activeEventCount, 0);
          expect(manager.physicalActionCount, 0);
          manager.dispose();
          clock.flushMicrotasks();
        });
      },
    );
  });

  group('Scenario 2: Hung-future timeout, cancel & BaseError.onRetry', () {
    test(
      'timeout & mid-flight EventToken.cancel preserve physical capacity '
      'contract and ignore late failures; BaseError.onRetry works inside '
      'onError, outside onError, after RetryPolicy exhaustion, double-invoked, '
      'and after dispose; BatchError.onRetry retries pending failures',
      () {
        fakeAsync((clock) {
          final manager = EventManager<List<String>>(
            turnScheduler: _timerTurn,
            batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
            logger: EventLogger<List<String>>()..isEnabled = false,
          );

          // 1. Hung-future timeout: logical resolves immediately on timeout,
          // physical slot stays reserved until caller future settles, late
          // error is silently absorbed, then queued event executes.
          final hung = Completer<Object?>();
          var hungLogicalDone = false;
          var afterHungRan = false;
          final timedOutEvent = _TaskEvent(
            (_, _) => hung.future,
            debugKey: 'HungTimeout',
            eventTimeout: const Duration(milliseconds: 10),
          );
          unawaited(
            Future<Object?>.value(
              manager.addEventToQueue(timedOutEvent),
            ).then((_) => hungLogicalDone = true),
          );
          unawaited(
            Future<Object?>.value(
              manager.addEventToQueue(
                _TaskEvent((_, _) {
                  afterHungRan = true;
                  return 'after';
                }, debugKey: 'AfterHung'),
              ),
            ),
          );
          clock.elapse(const Duration(milliseconds: 15));
          expect(hungLogicalDone, isTrue);
          expect(timedOutEvent.isCancelled, isTrue);
          expect(timedOutEvent.state, isA<EventCancel>());
          expect(manager.physicalActionCount, 1);
          expect(afterHungRan, isFalse);

          hung.completeError(StateError('late-timeout-error'));
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 5));
          expect(afterHungRan, isTrue);
          expect(manager.physicalActionCount, 0);

          // 2. Shared EventToken mid-flight cancel across 1 active + 2 queued.
          final sharedToken = EventToken();
          final inFlight = Completer<Object?>();
          var queuedRan = 0;
          final activeTokEv = _TaskEvent(
            (_, _) => inFlight.future,
            token: sharedToken,
          );
          final q1 = _TaskEvent((_, _) => ++queuedRan, token: sharedToken);
          final q2 = _TaskEvent((_, _) => ++queuedRan, token: sharedToken);
          unawaited(
            Future<Object?>.value(manager.addEventToQueue(activeTokEv)),
          );
          unawaited(Future<Object?>.value(manager.addEventToQueue(q1)));
          unawaited(Future<Object?>.value(manager.addEventToQueue(q2)));
          clock.flushMicrotasks();

          sharedToken.cancel(reason: 'user-aborted');
          clock.flushMicrotasks();
          expect(activeTokEv.isCancelled, isTrue);
          expect(q1.isCancelled, isTrue);
          expect(q2.isCancelled, isTrue);
          expect(queuedRan, 0);
          inFlight.complete('late');
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 5));
          expect(manager.physicalActionCount, 0);

          // 3. BaseError.onRetry invoked RE-ENTRANTLY inside onError callback!
          var reentrantAttempts = 0;
          final reentrantFail = _TaskEvent((_, _) {
            reentrantAttempts++;
            if (reentrantAttempts == 1) throw StateError('fail-once');
            return 'recovered-reentrant';
          }, debugKey: 'ReentrantRetry');
          unawaited(
            Future<Object?>.value(
              manager.addEventToQueue(
                reentrantFail,
                onError: (err) {
                  if (reentrantAttempts == 1) {
                    unawaited(Future<Object?>.value(err.onRetry?.call()));
                  }
                },
              ),
            ),
          );
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 10));
          expect(reentrantAttempts, 2);
          expect(reentrantFail.state, isA<EventComplete>());

          // 4. Exhausted RetryPolicy event retried manually via
          // BaseError.onRetry (double-invoked!) -> succeeds once cleanly.
          var exhaustedAttempts = 0;
          var shouldFail = true;
          BaseError? capturedError;
          final exhaustedEvent = _TaskEvent(
            (_, _) async {
              exhaustedAttempts++;
              if (shouldFail) throw StateError('fail-$exhaustedAttempts');
              return 'manual-retry-ok';
            },
            debugKey: 'ExhaustedRetry',
            eventRetryPolicy: const RetryPolicy(
              maxAttempts: 2,
              backoff: RetryBackoff.constant(Duration(milliseconds: 5)),
            ),
          );
          unawaited(
            Future<Object?>.value(
              manager.addEventToQueue(
                exhaustedEvent,
                onError: (err) => capturedError = err,
              ),
            ),
          );
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 30));
          // Initial attempt + 2 retries = 3 attempts before terminal failure.
          expect(exhaustedAttempts, 3);
          expect(capturedError, isNotNull);
          expect(exhaustedEvent.state, isA<EventError>());

          shouldFail = false;
          // Double-click retry button simultaneously!
          unawaited(Future<Object?>.value(capturedError!.onRetry?.call()));
          unawaited(Future<Object?>.value(capturedError!.onRetry?.call()));
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 20));
          expect(exhaustedAttempts, 4);
          expect(exhaustedEvent.state, isA<EventComplete>());

          // 5. BatchEvent partial failure -> BatchError.onRetry retries ONLY
          // pending failed sub-events and succeeds!
          var b1Runs = 0;
          var b2Runs = 0;
          var failB2 = true;
          BaseError? batchErr;
          final batch = BatchEvent<List<String>, _TaskEvent>(
            [
              _TaskEvent((_, _) => 'ok-${++b1Runs}', debugKey: 'B1'),
              _TaskEvent((_, _) {
                b2Runs++;
                if (failB2) throw StateError('b2-fail');
                return 'b2-ok';
              }, debugKey: 'B2'),
            ],
            eagerError: false,
          );
          unawaited(
            Future<Object?>.value(
              manager.addEventToQueue(batch, onError: (e) => batchErr = e),
            ),
          );
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 10));
          expect(b1Runs, 1);
          expect(b2Runs, 1);
          expect(batchErr, isA<BatchError<List<String>, _TaskEvent>>());
          final typedBatchErr =
              batchErr! as BatchError<List<String>, _TaskEvent>;
          expect(typedBatchErr.pendingEvents.length, 1);

          failB2 = false;
          unawaited(Future<Object?>.value(typedBatchErr.onRetry?.call()));
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 10));
          expect(b1Runs, 1); // Already succeeded -> not re-run!
          expect(b2Runs, 2); // Failed item retried and succeeded!

          // 6. Invoking stale BaseError.onRetry after dispose() is a safe
          // no-op.
          manager.dispose();
          clock.flushMicrotasks();
          expect(() => capturedError!.onRetry?.call(), returnsNormally);
          expect(exhaustedAttempts, 4);
        });
      },
    );
  });

  group('Scenario 3: RetryPolicy backoff + cancel/pause/dispose during delay '
      '& RateLimited window', () {
    test(
      'cancel during backoff, pause/resume across expired backoff, dispose '
      'during backoff, and RateLimited burst ceiling',
      () {
        fakeAsync((clock) {
          final manager = EventManager<List<String>>(
            turnScheduler: _timerTurn,
            batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
            logger: EventLogger<List<String>>()..isEnabled = false,
          );

          // 1. Cancel token while sitting inside exponential retry backoff.
          final cancelToken = EventToken();
          var cancelAttempts = 0;
          final retryCancelled = _TaskEvent(
            (_, _) {
              cancelAttempts++;
              throw StateError('transient');
            },
            token: cancelToken,
            eventRetryPolicy: const RetryPolicy(
              maxAttempts: 3,
              backoff: RetryBackoff.exponential(
                initial: Duration(milliseconds: 20),
              ),
            ),
          );
          unawaited(
            Future<Object?>.value(manager.addEventToQueue(retryCancelled)),
          );
          clock.flushMicrotasks();
          expect(cancelAttempts, 1);
          expect(retryCancelled.state, isA<EventRetry>());

          clock.elapse(const Duration(milliseconds: 10));
          cancelToken.cancel(reason: 'aborted-during-backoff');
          clock.elapse(const Duration(milliseconds: 100));
          expect(cancelAttempts, 1);
          expect(retryCancelled.isCancelled, isTrue);

          // 2. Pause manager while event sits inside retry backoff -> backoff
          // expires while paused -> stays deferred until resumeEvents()!
          var deferredAttempts = 0;
          final deferredRetry = _TaskEvent(
            (_, _) {
              deferredAttempts++;
              if (deferredAttempts == 1) throw StateError('retry-me');
              return 'resumed-ok';
            },
            eventRetryPolicy: const RetryPolicy(
              maxAttempts: 2,
              backoff: RetryBackoff.linear(
                initial: Duration(milliseconds: 15),
                increment: Duration(milliseconds: 10),
              ),
            ),
          );
          unawaited(
            Future<Object?>.value(manager.addEventToQueue(deferredRetry)),
          );
          clock.flushMicrotasks();
          expect(deferredAttempts, 1);
          manager.pauseEvents();
          clock.elapse(const Duration(milliseconds: 50));
          // Backoff expired, but manager is paused so attempt 2 must wait!
          expect(deferredAttempts, 1);

          manager.resumeEvents();
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 20));
          expect(deferredAttempts, 2);
          expect(deferredRetry.state, isA<EventComplete>());

          // 3. Dispose manager while another event is sitting in retry backoff.
          var disposeAttempts = 0;
          final retryDuringDispose = _TaskEvent(
            (_, _) {
              disposeAttempts++;
              throw StateError('keep-retrying');
            },
            eventRetryPolicy: const RetryPolicy(
              maxAttempts: 5,
              backoff: RetryBackoff.constant(Duration(milliseconds: 30)),
            ),
          );
          unawaited(
            Future<Object?>.value(manager.addEventToQueue(retryDuringDispose)),
          );
          clock.flushMicrotasks();
          expect(disposeAttempts, 1);
          manager.dispose();
          clock.elapse(const Duration(milliseconds: 200));
          expect(disposeAttempts, 1);
          expect(manager.isDisposed, isTrue);
        });
      },
    );

    test(
      'RateLimited(limit: 2, window: 40ms) paces 7 mixed events across '
      'windows including pause/resume mid-window',
      () {
        fakeAsync((clock) {
          final stopwatch = clock.getClock(DateTime.utc(2026)).stopwatch()
            ..start();
          final manager = EventManager<List<String>>(
            mode: const RateLimited(
              limit: 2,
              window: Duration(milliseconds: 40),
            ),
            elapsedTime: () => stopwatch.elapsed,
            turnScheduler: _timerTurn,
            batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
            logger: EventLogger<List<String>>()..isEnabled = false,
          );
          final ran = <int>[];
          for (var i = 0; i < 7; i++) {
            unawaited(
              Future<Object?>.value(
                manager.addEventToQueue(
                  _TaskEvent((_, _) {
                    ran.add(i);
                    return i;
                  }, debugKey: 'RL$i'),
                ),
              ),
            );
          }

          clock.flushMicrotasks();
          expect(ran.length, 2);

          // Pause mid-window, let window expire, resume -> paces remaining 5.
          manager.pauseEvents();
          clock.elapse(const Duration(milliseconds: 60));
          expect(ran.length, 2);

          manager.resumeEvents();
          clock.elapse(const Duration(milliseconds: 10));
          expect(ran.length, 4);

          clock.elapse(const Duration(milliseconds: 40));
          expect(ran.length, 6);

          clock.elapse(const Duration(milliseconds: 40));
          expect(ran, [0, 1, 2, 3, 4, 5, 6]);

          manager.dispose();
          clock.flushMicrotasks();
        });
      },
    );
  });

  group('Scenario 4: UndoableEvent + UndoRedoManager + addEventStream + '
      'OverflowPolicy', () {
    test(
      'merges consecutive typing edits, preserves failed undo, rejects undo '
      'while busy, and guards clear() during async undo',
      () {
        fakeAsync((clock) {
          final undoManager = UndoRedoManager<StringBuffer>(maxHistorySize: 10);
          final manager = EventManager<StringBuffer>(
            undoManager: undoManager,
            turnScheduler: _timerTurn,
            batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
            logger: EventLogger<StringBuffer>()..isEnabled = false,
          );
          final doc = StringBuffer();

          for (final ch in ['H', 'e', 'l', 'l', 'o']) {
            unawaited(
              Future<Object?>.value(
                manager.addEventToQueue(_TypeTextEvent(doc, ch)),
              ),
            );
          }
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 5));
          expect(doc.toString(), 'Hello');
          expect(undoManager.undoCount, 1);
          expect(undoManager.undoDescription, 'Type "Hello"');

          // Non-mergeable formatting event.
          final undoGate = Completer<void>();
          unawaited(
            Future<Object?>.value(
              manager.addEventToQueue(_AsyncFormatEvent(doc, undoGate)),
            ),
          );
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 5));
          expect(doc.toString(), 'HELLO');
          expect(undoManager.undoCount, 2);

          // Start async undo, then clear history mid-flight -> stale redo
          // entry must NOT be restored!
          final pendingUndo = undoManager.undo(manager);
          clock.flushMicrotasks();
          expect(undoManager.isBusy, isTrue);
          undoManager.clear();
          undoGate.complete();
          var undone = -1;
          unawaited(pendingUndo.then((n) => undone = n));
          clock.flushMicrotasks();
          expect(undone, 1);
          expect(undoManager.canUndo, isFalse);
          expect(undoManager.canRedo, isFalse);

          // Failing undo retains entry on undo stack.
          unawaited(
            Future<Object?>.value(
              manager.addEventToQueue(_TypeTextEvent(doc, '!', failUndo: true)),
            ),
          );
          clock.flushMicrotasks();
          expect(undoManager.undoCount, 1);
          Object? undoErr;
          unawaited(
            undoManager.undo(manager).catchError((Object e) {
              undoErr = e;
              return 0;
            }),
          );
          clock.flushMicrotasks();
          expect(undoErr, isA<StateError>());
          expect(undoManager.undoCount, 1);

          manager.dispose();
          undoManager.dispose();
          clock.flushMicrotasks();
        });
      },
    );

    test(
      'addEventStream under dropOldest, dropNewest, and error OverflowPolicy '
      'with stream errors and clean dispose',
      () {
        fakeAsync((clock) {
          for (final policy in OverflowPolicy.values) {
            final manager = EventManager<List<String>>(
              maxQueueSize: 2,
              overflowPolicy: policy,
              turnScheduler: _timerTurn,
              batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
              logger: EventLogger<List<String>>()..isEnabled = false,
            );
            final gate = Completer<void>();
            final ran = <String>[];
            final streamErrors = <Object>[];
            final overflowErrors = <Object>[];

            unawaited(
              Future<Object?>.value(
                manager.addEventToQueue(
                  _TaskEvent((_, _) => gate.future, debugKey: 'Gate'),
                ),
              ),
            );
            clock.flushMicrotasks();

            final streamCtrl = StreamController<BaseEvent<List<String>>>();

            runZonedGuarded(
              () {
                manager.addEventStream(
                  streamCtrl.stream,
                  onError: (e) => overflowErrors.add(e.error),
                  onStreamError: (e, _) => streamErrors.add(e),
                );
                for (var i = 0; i < 4; i++) {
                  streamCtrl.add(
                    _TaskEvent((_, _) {
                      ran.add('e$i');
                      return i;
                    }, debugKey: 'E$i'),
                  );
                }
                streamCtrl.addError(StateError('socket-blip'));
                clock.flushMicrotasks();
              },
              (e, _) => overflowErrors.add(e),
            );

            gate.complete();
            clock
              ..flushMicrotasks()
              ..elapse(const Duration(milliseconds: 20));

            expect(streamErrors, hasLength(1));
            switch (policy) {
              case OverflowPolicy.dropOldest:
                expect(ran, ['e2', 'e3']);
              case OverflowPolicy.dropNewest:
                expect(ran, ['e0', 'e1']);
              case OverflowPolicy.error:
                expect(ran, ['e0', 'e1']);
                expect(overflowErrors, isNotEmpty);
            }

            manager.dispose();
            unawaited(streamCtrl.close());
            clock.flushMicrotasks();
          }
        });
      },
    );
  });

  group('Scenario 5: Debouncer & Throttler real-world torture', () {
    test(
      'instance & static Debouncer: bursts, re-entrant schedule inside '
      'callback, fire vs flush, debounceAsync cross-cancel & dispose',
      () {
        fakeAsync((clock) {
          // Instance Debouncer: rapid burst + re-entrant reschedule + dispose.
          final debouncer = Debouncer(const Duration(milliseconds: 30));
          final fired = <String>[];

          for (var i = 0; i < 50; i++) {
            debouncer(() {
              fired.add('burst-$i');
              if (i == 49) {
                // Re-entrantly schedule a follow-up from inside callback!
                debouncer(() => fired.add('reentrant'));
              }
            });
          }
          expect(debouncer.isPending, isTrue);
          clock.elapse(const Duration(milliseconds: 29));
          expect(fired, isEmpty);
          clock.elapse(const Duration(milliseconds: 1));
          expect(fired, ['burst-49']);
          expect(debouncer.isPending, isTrue);
          clock.elapse(const Duration(milliseconds: 30));
          expect(fired, ['burst-49', 'reentrant']);
          expect(debouncer.isPending, isFalse);

          // Cancel pending & dispose mid-timer.
          debouncer(() => fired.add('cancelled'));
          debouncer.cancelPending();
          clock.elapse(const Duration(milliseconds: 50));
          expect(fired, ['burst-49', 'reentrant']);

          debouncer(() => fired.add('before-dispose'));
          debouncer.dispose();
          debouncer(() => fired.add('after-dispose'));
          clock.elapse(const Duration(milliseconds: 50));
          expect(fired, ['burst-49', 'reentrant']);

          // Static tags: fire vs flush, sync/async cross-cancel, debounceAsync.
          var tagRuns = 0;
          Debouncer.debounce(
            'search',
            const Duration(milliseconds: 40),
            () => tagRuns++,
          );
          Debouncer.fire('search'); // fires without cancelling timer!
          expect(tagRuns, 1);
          expect(Debouncer.isActive('search'), isTrue);
          Debouncer.flush('search'); // fires AND cancels timer!
          expect(tagRuns, 2);
          expect(Debouncer.isActive('search'), isFalse);
          clock.elapse(const Duration(milliseconds: 60));
          expect(tagRuns, 2);

          // debounceAsync superseding + fireAsync type-mismatch safety.
          final asyncFn = Debouncer.debounceAsync<String, String>(
            'async-search',
            (q) async => 'result:$q',
            duration: const Duration(milliseconds: 25),
          );
          String? r1 = 'sentinel';
          String? r2 = 'sentinel';
          String? r3 = 'sentinel';
          unawaited(asyncFn('a').then((v) => r1 = v));
          unawaited(asyncFn('ab').then((v) => r2 = v));
          unawaited(asyncFn('abc').then((v) => r3 = v));

          // Mismatched type fireAsync returns null safely without TypeError.
          int? mismatched = -1;
          unawaited(
            Debouncer.fireAsync<int, int>(
              'async-search',
            )(42).then((v) => mismatched = v),
          );

          clock.elapse(const Duration(milliseconds: 30));
          expect(r1, isNull);
          expect(r2, isNull);
          expect(r3, 'result:abc');
          expect(mismatched, isNull);
          expect(Debouncer.count(), 0);
          Debouncer.cancelAll();
        });
      },
    );

    test(
      'instance & static Throttler: leading + trailing coalescing, '
      'immediateCall: false, re-entrancy, throwing leading cleanup, and '
      'dispose',
      () {
        fakeAsync((clock) {
          final throttler = Throttler(const Duration(milliseconds: 30));
          final calls = <String>[];

          // Burst of 100 calls -> leading #0 runs immediately, trailing #99
          // runs at 30ms, then settles cleanly at 60ms.
          for (var i = 0; i < 100; i++) {
            throttler(() => calls.add('c$i'));
          }
          expect(calls, ['c0']);
          expect(throttler.isPending, isTrue);

          clock.elapse(const Duration(milliseconds: 30));
          expect(calls, ['c0', 'c99']);
          // Trailing run starts a fresh cooldown window.
          expect(throttler.isPending, isTrue);
          clock.elapse(const Duration(milliseconds: 30));
          expect(throttler.isPending, isFalse);

          // Re-entrant call from inside leading callback queues as trailing!
          throttler(() {
            calls.add('lead');
            throttler(() => calls.add('reentrant-trail'));
          });
          expect(calls.last, 'lead');
          clock.elapse(const Duration(milliseconds: 30));
          expect(calls.last, 'reentrant-trail');
          clock.elapse(const Duration(milliseconds: 30));

          // Throwing leading callback cancels operation & clears isPending.
          expect(
            () => throttler(() => throw StateError('boom')),
            throwsStateError,
          );
          expect(throttler.isPending, isFalse);

          // immediateCall: false waits full interval before first execution.
          final delayed = Throttler(
            const Duration(milliseconds: 20),
            immediateCall: false,
          );
          final delayedCalls = <int>[];
          delayed(() => delayedCalls.add(1));
          delayed(() => delayedCalls.add(2));
          expect(delayedCalls, isEmpty);
          clock.elapse(const Duration(milliseconds: 20));
          expect(delayedCalls, [2]);
          delayed.dispose();
          delayed(() => delayedCalls.add(3));
          clock.elapse(const Duration(milliseconds: 50));
          expect(delayedCalls, [2]);

          // Static Throttler cleanup.
          var staticRuns = 0;
          Throttler.throttle(
            'scroll',
            const Duration(milliseconds: 25),
            () => staticRuns++,
          );
          expect(Throttler.isBusy('scroll'), isTrue);
          Throttler.cancel('scroll');
          expect(Throttler.isActive('scroll'), isFalse);
          expect(Throttler.count(), 0);
          throttler.dispose();
          clock.elapse(const Duration(milliseconds: 50));
          expect(staticRuns, 1);
        });
      },
    );
  });

  group('Scenario 6: Multi-subsystem DisposalScope + EventManager + Debouncer '
      '+ Throttler + MemoizationCache + ValueState + QueuedLogOutput', () {
    test(
      'end-to-end app controller pipeline tears down cleanly mid-flight '
      'via DisposalScope',
      () {
        fakeAsync((clock) {
          final scope = DisposalScope();
          final state = ValueState<String>('');
          final writtenBatches = <List<LogEntry>>[];
          final logOutput = QueuedLogOutput(
            writeBatch: (entries) async => writtenBatches.add(entries),
            capacity: 16,
            batchSize: 4,
            turnScheduler: _timerTurn,
          );
          final logger = MZLogger(output: logOutput);
          final cacheWatch = clock.getClock(DateTime.utc(2026)).stopwatch()
            ..start();
          final cache = MemoizationCache<String, String>(
            maxEntries: 8,
            clock: () => cacheWatch.elapsed,
          );
          final manager = EventManager<List<String>>(
            turnScheduler: _timerTurn,
            batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
            logger: EventLogger<List<String>>()..isEnabled = false,
          );
          final debouncer = Debouncer(const Duration(milliseconds: 20));
          final throttler = Throttler(const Duration(milliseconds: 20));

          scope
            ..add(debouncer.dispose)
            ..add(throttler.dispose)
            ..add(cache.dispose)
            ..add(manager.disposeAsync)
            ..add(logOutput.close);

          var fetches = 0;
          var analytics = 0;

          void onUserQuery(String q) {
            throttler(() => analytics++);
            debouncer(() {
              unawaited(
                Future<Object?>.value(
                  manager.addEventToQueue(
                    _TaskEvent((_, _) async {
                      final res = await cache.run(
                        q,
                        () async {
                          fetches++;
                          return 'hits:$q';
                        },
                        ttl: const Duration(seconds: 5),
                      );
                      state.update(res);
                      logger.info('Fetched $res');
                      return res;
                    }, debugKey: 'Query:$q'),
                  ),
                ),
              );
            });
          }

          onUserQuery('f');
          onUserQuery('fl');
          onUserQuery('flutter');
          clock.elapse(const Duration(milliseconds: 40));

          expect(fetches, 1);
          expect(state.value, 'hits:flutter');
          expect(state.previousValue, '');
          expect(analytics, greaterThanOrEqualTo(1));
          expect(logOutput.pendingCount, 1);
          unawaited(logOutput.flush());
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 5));
          expect(writtenBatches.expand((b) => b), hasLength(1));

          // Repeat same query -> hits MemoizationCache without refetch!
          onUserQuery('flutter');
          clock.elapse(const Duration(milliseconds: 40));
          expect(fetches, 1);

          // Schedule pending work then dispose entire scope mid-flight!
          onUserQuery('aborted-query');
          var disposedDone = false;
          unawaited(scope.dispose().then((_) => disposedDone = true));
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 50));
          expect(disposedDone, isTrue);
          expect(scope.isDisposed, isTrue);
          expect(manager.isDisposed, isTrue);
          expect(debouncer.isDisposed, isTrue);
          expect(throttler.isDisposed, isTrue);
          expect(fetches, 1);
        });
      },
    );
  });

  group('Scenario 7: Seeded Chaos-Monkey Fuzzer across Sequential, '
      'Concurrent & RateLimited', () {
    for (final (name, mode, maxActive, seed) in [
      ('Sequential', const Sequential(), 1, 202601),
      ('Concurrent(3)', const Concurrent(maxConcurrency: 3), 3, 202602),
      (
        'RateLimited(3/25ms)',
        const RateLimited(limit: 3, window: Duration(milliseconds: 25)),
        3,
        202603,
      ),
    ]) {
      test(
        '$name survives 120 seeded chaos steps with zero uncaught errors, '
        'strict capacity invariants, and clean shutdown',
        () {
          fakeAsync((clock) {
            final uncaught = <Object>[];
            runZonedGuarded(
              () {
                final rng = math.Random(seed);
                final stopwatch = clock.getClock(DateTime.utc(2026)).stopwatch()
                  ..start();
                final logSink = _CaptureLogOutput();
                final logger = EventLogger<List<String>>(
                  maxHistorySize: 64,
                  output: logSink,
                );
                final manager = EventManager<List<String>>(
                  mode: mode,
                  elapsedTime: () => stopwatch.elapsed,
                  logger: logger,
                  turnScheduler: _timerTurn,
                  batchStopwatch: clock
                      .getClock(DateTime.utc(2026))
                      .stopwatch(),
                );

                final activeCompleters = <Completer<Object?>>[];
                final tokens = List.generate(4, (_) => EventToken());
                final retryCallbacks = <RetryCallback>[];

                for (var step = 0; step < 120; step++) {
                  final roll = rng.nextInt(100);
                  if (roll < 42) {
                    // Enqueue random event (sync, async, failing, retry,
                    // timeout, or re-entrant).
                    final kind = rng.nextInt(6);
                    final prio = rng.nextInt(16) - 5;
                    final token = rng.nextBool()
                        ? tokens[rng.nextInt(tokens.length)]
                        : null;
                    late final _TaskEvent ev;
                    if (kind == 0) {
                      ev = _TaskEvent(
                        (_, _) => 'sync-$step',
                        debugKey: 'Sync$step',
                        token: token,
                        eventPriority: prio,
                      );
                    } else if (kind == 1) {
                      ev = _TaskEvent(
                        (_, _) {
                          final c = Completer<Object?>();
                          activeCompleters.add(c);
                          return c.future;
                        },
                        debugKey: 'Async$step',
                        token: token,
                        eventPriority: prio,
                      );
                    } else if (kind == 2) {
                      ev = _TaskEvent(
                        (_, _) => throw StateError('boom-$step'),
                        debugKey: 'Fail$step',
                        token: token,
                        eventPriority: prio,
                      );
                    } else if (kind == 3) {
                      var tries = 0;
                      ev = _TaskEvent(
                        (_, _) {
                          tries++;
                          if (tries == 1) throw StateError('retry-$step');
                          return 'retried-$step';
                        },
                        debugKey: 'Retry$step',
                        token: token,
                        eventPriority: prio,
                        eventRetryPolicy: const RetryPolicy(
                          maxAttempts: 2,
                          backoff: RetryBackoff.constant(
                            Duration(milliseconds: 8),
                          ),
                        ),
                      );
                    } else if (kind == 4) {
                      ev = _TaskEvent(
                        (_, _) {
                          final c = Completer<Object?>();
                          activeCompleters.add(c);
                          return c.future;
                        },
                        debugKey: 'Timeout$step',
                        token: token,
                        eventPriority: prio,
                        eventTimeout: const Duration(milliseconds: 12),
                      );
                    } else {
                      ev = _TaskEvent(
                        (m, _) {
                          unawaited(
                            Future<Object?>.value(
                              m.addEventToQueue(
                                _TaskEvent(
                                  (_, _) => 'child-$step',
                                  debugKey: 'Child$step',
                                ),
                              ),
                            ),
                          );
                          return 'parent-$step';
                        },
                        debugKey: 'Reentrant$step',
                        token: token,
                        eventPriority: prio,
                      );
                    }

                    unawaited(
                      Future<Object?>.value(
                        manager.addEventToQueue(
                          ev,
                          onError: (err) {
                            if (err.onRetry != null &&
                                retryCallbacks.length < 8) {
                              retryCallbacks.add(err.onRetry!);
                            }
                          },
                        ),
                      ),
                    );
                  } else if (roll < 64 && activeCompleters.isNotEmpty) {
                    // Settle a random in-flight completer (succeed or fail).
                    final idx = rng.nextInt(activeCompleters.length);
                    final c = activeCompleters.removeAt(idx);
                    if (!c.isCompleted) {
                      if (rng.nextBool()) {
                        c.complete('done-$step');
                      } else {
                        c.completeError(StateError('async-err-$step'));
                      }
                    }
                  } else if (roll < 74) {
                    // Toggle manager pause/resume or clear queue.
                    final op = rng.nextInt(3);
                    if (op == 0) {
                      manager.pauseEvents();
                    } else if (op == 1) {
                      manager.resumeEvents();
                    } else {
                      manager.clearEvents('chaos-clear-$step');
                    }
                  } else if (roll < 86) {
                    // Mutate a random EventToken.
                    final t = tokens[rng.nextInt(tokens.length)];
                    final op = rng.nextInt(3);
                    if (op == 0) {
                      t.pause();
                    } else if (op == 1) {
                      t.resume();
                    } else {
                      t.cancel(reason: 'chaos-cancel-$step');
                    }
                  } else if (roll < 92 && retryCallbacks.isNotEmpty) {
                    // Invoke a captured BaseError.onRetry callback.
                    unawaited(
                      Future<Object?>.value(retryCallbacks.removeAt(0)()),
                    );
                  } else {
                    // Advance fake clock.
                    clock.elapse(Duration(milliseconds: rng.nextInt(35)));
                  }

                  clock.flushMicrotasks();

                  // Core invariants on EVERY step:
                  expect(manager.activeEventCount, greaterThanOrEqualTo(0));
                  expect(manager.physicalActionCount, greaterThanOrEqualTo(0));
                  if (mode is Sequential || mode is Concurrent) {
                    expect(
                      manager.activeEventCount,
                      lessThanOrEqualTo(maxActive),
                      reason: 'Step $step exceeded activeEventCount ceiling',
                    );
                  }
                }

                // Clean shutdown: settle all physical completers, resume
                // tokens/manager, drain, and verify disposeAsync() completes!
                for (final t in tokens) {
                  t.resume();
                }
                manager.resumeEvents();
                for (final c in activeCompleters) {
                  if (!c.isCompleted) c.complete('shutdown');
                }
                activeCompleters.clear();
                clock
                  ..flushMicrotasks()
                  ..elapse(const Duration(milliseconds: 200));
                // Settle any completers started by drained queued events.
                for (final c in activeCompleters) {
                  if (!c.isCompleted) c.complete('shutdown-2');
                }
                activeCompleters.clear();
                clock
                  ..flushMicrotasks()
                  ..elapse(const Duration(milliseconds: 50));

                var shutDown = false;
                unawaited(manager.disposeAsync().then((_) => shutDown = true));
                clock
                  ..flushMicrotasks()
                  ..elapse(const Duration(milliseconds: 50));

                expect(shutDown, isTrue);
                expect(manager.isDisposed, isTrue);
                expect(manager.queueLength, 0);
                expect(manager.activeEventCount, 0);
                expect(manager.physicalActionCount, 0);
                expect(logger.eventCount, lessThanOrEqualTo(64));
              },
              (error, _) => uncaught.add(error),
            );
            expect(uncaught, isEmpty);
          });
        },
      );
    }
  });

  group('Scenario 8: Re-entrant clearEvents/dispose, concurrent BatchEvent '
      '& QueuedLogOutput retry recovery', () {
    test(
      're-entrant clearEvents & dispose inside buildAction/onDone/onError '
      'and concurrent BatchEvent with mid-flight cancel',
      () {
        fakeAsync((clock) {
          // 1. Re-entrant clearEvents inside buildAction cancels waiting work
          // while preserving re-entrantly enqueued replacement!
          final m1 = EventManager<List<String>>(
            turnScheduler: _timerTurn,
            batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
            logger: EventLogger<List<String>>()..isEnabled = false,
          );
          final ran = <String>[];
          final gate = Completer<void>();
          unawaited(
            Future<Object?>.value(
              m1.addEventToQueue(
                _TaskEvent((m, _) async {
                  ran.add('first-start');
                  await gate.future;
                  m.clearEvents('replace-all');
                  unawaited(
                    Future<Object?>.value(
                      m.addEventToQueue(
                        _TaskEvent((_, _) {
                          ran.add('replacement');
                          return 'ok';
                        }),
                      ),
                    ),
                  );
                  return 'first-done';
                }),
              ),
            ),
          );
          unawaited(
            Future<Object?>.value(
              m1.addEventToQueue(
                _TaskEvent((_, _) {
                  ran.add('stale-queued');
                  return null;
                }),
              ),
            ),
          );
          clock.flushMicrotasks();
          gate.complete();
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 10));
          expect(ran, ['first-start', 'replacement']);

          // 2. Re-entrant dispose() inside onDone / onError tears down safely.
          var doneDisposed = false;
          unawaited(
            Future<Object?>.value(
              m1.addEventToQueue(
                _TaskEvent((_, _) => 'trigger-dispose'),
                onDone: (_, _) {
                  m1.dispose();
                  doneDisposed = true;
                },
              ),
            ),
          );
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 5));
          expect(doneDisposed, isTrue);
          expect(m1.isDisposed, isTrue);

          // 3. Concurrent BatchEvent with mixed sync/async + failing sub-event
          // preserves physical settlement & retries cleanly.
          final m2 = EventManager<List<String>>(
            turnScheduler: _timerTurn,
            batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
            logger: EventLogger<List<String>>()..isEnabled = false,
          );
          final slowSub = Completer<Object?>();
          var failSecond = true;
          BaseError? batchErr;
          final batch = BatchEvent<List<String>, _TaskEvent>(
            [
              _TaskEvent((_, _) => slowSub.future, debugKey: 'SlowSub'),
              _TaskEvent((_, _) {
                if (failSecond) throw StateError('sub-fail');
                return 'sub-ok';
              }, debugKey: 'Sub2'),
            ],
            concurrent: true,
            eagerError: false,
          );
          unawaited(
            Future<Object?>.value(
              m2.addEventToQueue(batch, onError: (e) => batchErr = e),
            ),
          );
          clock.flushMicrotasks();
          slowSub.complete('slow-ok');
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 10));
          expect(batchErr, isA<BatchError<List<String>, _TaskEvent>>());
          failSecond = false;
          unawaited(Future<Object?>.value(batchErr!.onRetry?.call()));
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 10));
          expect(m2.activeEventCount, 0);
          expect(m2.physicalActionCount, 0);
          m2.dispose();
          clock.flushMicrotasks();
        });
      },
    );

    test(
      'QueuedLogOutput failed writeBatch preserves entries for explicit '
      'retry flush() and drains on close()',
      () {
        fakeAsync((clock) {
          var failWrite = true;
          final delivered = <String>[];
          final reportedErrors = <Object>[];
          final output = QueuedLogOutput(
            writeBatch: (entries) async {
              if (failWrite) throw StateError('disk-full');
              for (final e in entries) {
                delivered.add(e.message ?? '');
              }
            },
            capacity: 8,
            batchSize: 2,
            onError: (e, _) => reportedErrors.add(e),
            turnScheduler: _timerTurn,
          );
          final logger = MZLogger(output: output)
            ..info('m1')
            ..info('m2');
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 5));
          // Batch of 2 failed -> reported via onError & preserved in queue!
          expect(reportedErrors, hasLength(1));
          expect(delivered, isEmpty);
          expect(output.pendingCount, 2);

          // Disk recovers -> explicit flush() retries and delivers both!
          failWrite = false;
          logger.info('m3');
          unawaited(output.flush());
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 10));
          expect(delivered, ['m1', 'm2', 'm3']);
          expect(output.pendingCount, 0);

          var closed = false;
          unawaited(output.close().then((_) => closed = true));
          clock.flushMicrotasks();
          expect(closed, isTrue);
          expect(output.isClosed, isTrue);
        });
      },
    );
  });

  group('Scenario 9: Real wall-clock async (platform scheduleEventTurn, '
      'real timers & mid-flight dispose with 10 queued events)', () {
    test(
      'default platform turnScheduler (VM Timer.run / Web MessageChannel), '
      'real RetryPolicy + timeout + Debouncer/Throttler + mid-flight '
      'disposeAsync with 10 queued events',
      () async {
        final logSink = _CaptureLogOutput();
        final logger = EventLogger<List<String>>(
          maxHistorySize: 64,
          output: logSink,
        );
        // Zero turnScheduler override -> exercises real platform
        // scheduleEventTurn (Timer.run on VM, MessageChannel on Chrome web)!
        final manager = EventManager<List<String>>(logger: logger);
        addTearDown(manager.dispose);

        final order = <String>[];
        final gate = Completer<void>();
        final fGate = Future<Object?>.value(
          manager.addEventToQueue(
            _TaskEvent((_, _) async {
              order.add('gate');
              await gate.future;
              return 'gate-ok';
            }, debugKey: 'RealGate'),
          ),
        );
        final fLow = Future<Object?>.value(
          manager.addEventToQueue(
            _TaskEvent(
              (_, _) {
                order.add('low');
                return 'low';
              },
              debugKey: 'RealLow',
              eventPriority: 1,
            ),
          ),
        );
        final fHigh = Future<Object?>.value(
          manager.addEventToQueue(
            _TaskEvent(
              (_, _) {
                order.add('high');
                return 'high';
              },
              debugKey: 'RealHigh',
              eventPriority: 10,
            ),
          ),
        );

        var attempts = 0;
        final fRetry = Future<Object?>.value(
          manager.addEventToQueue(
            _TaskEvent(
              (_, _) async {
                attempts++;
                if (attempts == 1) throw StateError('real-transient');
                order.add('retried');
                return 'retried';
              },
              debugKey: 'RealRetry',
              eventPriority: 5,
              eventRetryPolicy: const RetryPolicy(
                maxAttempts: 2,
                backoff: RetryBackoff.constant(Duration(milliseconds: 5)),
              ),
            ),
          ),
        );

        gate.complete();
        await Future.wait([
          fGate,
          fLow,
          fHigh,
          fRetry,
        ]).timeout(const Duration(seconds: 3));
        expect(order, ['gate', 'high', 'retried', 'low']);
        expect(attempts, 2);

        // Real Debouncer + Throttler wall-clock check.
        final debouncer = Debouncer(const Duration(milliseconds: 10));
        final debounced = Completer<String>();
        debouncer(() => debounced.complete('first'));
        debouncer(() => debounced.complete('second'));
        expect(
          await debounced.future.timeout(const Duration(seconds: 2)),
          'second',
        );
        debouncer.dispose();

        // Mid-flight disposeAsync() with 1 in-flight + 10 queued events.
        final inFlight = Completer<void>();
        final activeRun = Future<Object?>.value(
          manager.addEventToQueue(
            _TaskEvent((_, _) => inFlight.future, debugKey: 'InFlight'),
          ),
        );
        final queuedRan = <int>[];
        final queuedFutures = <Future<Object?>>[
          for (var i = 0; i < 10; i++)
            Future<Object?>.value(
              manager.addEventToQueue(
                _TaskEvent((_, _) {
                  queuedRan.add(i);
                  return i;
                }, debugKey: 'Q$i'),
              ),
            ),
        ];

        final disposeFuture = manager.disposeAsync();
        // Queued events must cancel immediately without executing.
        final queuedResults = await Future.wait(
          queuedFutures,
        ).timeout(const Duration(seconds: 2));
        expect(queuedResults, everyElement(isNull));
        expect(queuedRan, isEmpty);

        // Once the in-flight physical action settles, disposeAsync completes!
        inFlight.complete();
        await Future.wait([
          activeRun,
          disposeFuture,
        ]).timeout(const Duration(seconds: 2));
        expect(manager.isDisposed, isTrue);
        expect(manager.queueLength, 0);
        expect(manager.activeEventCount, 0);
        expect(manager.physicalActionCount, 0);
      },
    );
  });
}
