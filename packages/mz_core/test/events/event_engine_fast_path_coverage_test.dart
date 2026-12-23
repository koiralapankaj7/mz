import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_admission.dart';
import 'package:mz_core/src/events/event_ownership.dart';
import 'package:mz_core/src/events/event_queue_pump.dart';
import 'package:test/test.dart';

class _CaptureOutput extends LogOutput {
  final groups = <(LogGroup, List<LogEntry>)>[];
  Error? throwOnGroup;

  @override
  void writeEntry(LogEntry entry) {}

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    if (throwOnGroup case final error?) throw error;
    groups.add((group, List<LogEntry>.of(entries)));
  }

  @override
  Future<void> flush() async {}
}

class _FlexEvent extends BaseEvent<void> {
  _FlexEvent({
    this.action,
    this.enabled,
    this.errorBuilder,
    this.eventRetryPolicy,
    this.eventTimeout,
  }) : eventPriority = 0;

  final FutureOr<Object?> Function(EventManager<void> manager, _FlexEvent self)?
  action;
  final bool Function(EventManager<void> manager, _FlexEvent self)? enabled;
  final BaseError Function(
    Object error,
    StackTrace? stack,
    EventManager<void> manager,
    _FlexEvent self,
  )?
  errorBuilder;
  final RetryPolicy? eventRetryPolicy;
  final Duration? eventTimeout;
  final int eventPriority;

  @override
  int get priority => eventPriority;

  @override
  RetryPolicy? get retryPolicy => eventRetryPolicy;

  @override
  Duration? get timeout => eventTimeout;

  @override
  bool isEnabled(EventManager<void> manager) =>
      enabled?.call(manager, this) ?? super.isEnabled(manager);

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) =>
      action?.call(manager, this);

  @override
  BaseError buildError(
    Object error,
    StackTrace? stackTrace,
    EventManager<void> manager,
  ) =>
      errorBuilder?.call(error, stackTrace, manager, this) ??
      super.buildError(error, stackTrace, manager);
}

class _NestedRenderLogger extends EventLogger<void> {
  _NestedRenderLogger({required super.output, this.onRender});

  final void Function(_NestedRenderLogger self, BaseEvent<void> event)?
  onRender;

  LogGroup callTrackedEventGroup(BaseEvent<void> event) =>
      trackedEventGroup(event, title: event.name, description: '');

  @override
  void logEventState(BaseEvent<void> event, EventState state) {
    onRender?.call(this, event);
    super.logEventState(event, state);
  }
}

class _PumpWork implements EventQueueWork, EventQueueSlotAware {
  _PumpWork({
    this.paused = false,
    this.workPriority = 0,
    this.onPriority,
    this.onExecute,
    this.onSlotAttached,
  });

  bool paused;
  int workPriority;
  final void Function()? onPriority;
  final FutureOr<Object?> Function()? onExecute;
  final void Function(void Function() release)? onSlotAttached;
  bool queued = false;
  int runs = 0;

  @override
  bool get isPaused => paused;

  @override
  int get priority {
    onPriority?.call();
    return workPriority;
  }

  @override
  void setQueued({required bool value}) => queued = value;

  @override
  void cancelQueued(Object? reason) {}

  @override
  void attachSlotRelease(void Function() release) =>
      onSlotAttached?.call(release);

  @override
  FutureOr<Object?> execute() {
    runs++;
    return onExecute?.call();
  }
}

class _MinimalAdmission extends EventAdmission<Object, Object, Object> {
  _MinimalAdmission({this.closed = false});

  final bool closed;
  bool terminated = false;

  @override
  bool isManagerClosed(Object manager) => closed;

  @override
  bool get isPaused => false;

  @override
  int get priority => 0;

  @override
  EventToken? get token => null;

  @override
  bool get isCancelled => false;

  @override
  Duration? get timeout => null;

  @override
  RetryPolicy? get retryPolicy => null;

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
  void validateBeforeStart(Object manager) {}

  @override
  FutureOr<Object?> buildAction(Object manager) => null;

  @override
  void recordCompletion(Object manager) {}

  @override
  Object buildFailure(Object error, StackTrace stackTrace, Object manager) =>
      error;

  @override
  void completed(Object? data) {}

  @override
  void failed(Object failure) {}

  @override
  void terminate(
    Object? manager, {
    Object? state,
    Object? failure,
    StackTrace? failureStack,
  }) {
    terminated = true;
    super.terminate(
      manager,
      state: state,
      failure: failure,
      failureStack: failureStack,
    );
  }
}

Function _eraseFunction(Function fn) => fn;

void main() {
  group('Fast sync (no logger, onDone == null) edge cases', () {
    test('isEnabled throw releases admission owner and rethrows', () {
      final manager = EventManager<void>();
      addTearDown(manager.dispose);
      final event = _FlexEvent(
        enabled: (_, _) => throw StateError('enabled boom'),
      );
      expect(() => manager.enqueue(event), throwsStateError);
      expect(event.state, isNull);
    });

    test(
      'isEnabled side-effects bail cleanly from fast path to general path',
      () {
        final manager = EventManager<void>();
        addTearDown(manager.dispose);
        final event = _FlexEvent(
          enabled: (_, self) {
            self.stateController;
            return true;
          },
          action: (_, _) => 42,
        );
        expect(manager.enqueue(event), 42);
        expect(event.state, isA<EventComplete>());
      },
    );

    test(
      'buildAction disposing manager cancels fast event with and without '
      'stateController',
      () {
        final manager = EventManager<void>();
        final event = _FlexEvent(
          action: (m, _) {
            m.dispose();
            return 'ignored';
          },
        );
        expect(manager.enqueue(event), isNull);
        expect(event.state, isA<EventCancel>());

        final manager2 = EventManager<void>();
        final event2 = _FlexEvent(
          action: (m, self) {
            self.stateController;
            m.dispose();
            return 'ignored';
          },
        );
        expect(manager2.enqueue(event2), isNull);
        expect(event2.state, isA<EventCancel>());
      },
    );

    test(
      'buildAction materializing stateController delivers done state and '
      'propagates listener error',
      () {
        final manager = EventManager<void>();
        addTearDown(manager.dispose);
        final states = <EventState?>[];
        final event = _FlexEvent(
          action: (_, self) {
            self.stateController.addListener(states.add);
            return 'ok';
          },
        );
        expect(manager.enqueue(event), 'ok');
        expect(states.last, isA<EventComplete>());

        final failingEvent = _FlexEvent(
          action: (_, self) {
            self.stateController.addListener(
              (_) => throw StateError('ctrl boom'),
            );
            return 'ok';
          },
        );
        expect(() => manager.enqueue(failingEvent), throwsStateError);
      },
    );

    test(
      'buildAction throw after dispose, rejected retryPolicy, buildError '
      'dispose, stateController, and retriable cancel',
      () {
        final m1 = EventManager<void>();
        final e1 = _FlexEvent(
          action: (m, _) {
            m.dispose();
            throw StateError('after dispose');
          },
        );
        expect(() => m1.enqueue(e1), throwsStateError);
        expect(e1.state, isA<EventCancel>());

        final m2 = EventManager<void>();
        addTearDown(m2.dispose);
        BaseError? reported;
        final e2 = _FlexEvent(
          eventRetryPolicy: RetryPolicy(
            maxAttempts: 2,
            backoff: const RetryBackoff.constant(Duration(milliseconds: 5)),
            retryIf: (_) => false,
          ),
          action: (_, _) => throw StateError('no retry'),
        );
        expect(m2.enqueue(e2, onError: (e) => reported = e), isNull);
        expect(reported, isNotNull);

        final m3 = EventManager<void>();
        final e3 = _FlexEvent(
          action: (_, _) => throw StateError('boom'),
          errorBuilder: (err, st, m, _) {
            m.dispose();
            return BaseError(asyncError: AsyncError(err, st));
          },
        );
        expect(m3.enqueue(e3), isNull);
        expect(e3.state, isA<EventCancel>());

        final m4 = EventManager<void>();
        addTearDown(m4.dispose);
        final seen = <EventState?>[];
        final e4 = _FlexEvent(
          action: (_, self) {
            self.stateController.addListener(seen.add);
            throw StateError('boom');
          },
        );
        expect(m4.enqueue(e4), isNull);
        expect(seen.last, isA<EventError>());

        final m5 = EventManager<void>();
        addTearDown(m5.dispose);
        final e5 = _FlexEvent(action: (_, _) => 'second')
          ..cancel(reason: 'retry me');
        expect(m5.enqueue(e5), 'second');
        expect(e5.state, isA<EventComplete>());
      },
    );

    test(
      'fast async promotion handles mid-flight dispose, stateController, and '
      'buildError dispose',
      () async {
        final m0 = EventManager<void>();
        final c0 = Completer<Object?>();
        final e0 = _FlexEvent(
          action: (m, _) {
            m.dispose();
            return c0.future;
          },
        );
        final f0 = m0.enqueue(e0);
        c0.complete('late');
        expect(await f0, isNull);
        expect(e0.state, isA<EventCancel>());

        final m1 = EventManager<void>();
        final c1 = Completer<Object?>();
        final e1 = _FlexEvent(action: (_, _) => c1.future);
        final f1 = m1.enqueue(e1);
        m1.dispose();
        c1.complete('late');
        expect(await f1, isNull);
        expect(e1.state, isA<EventCancel>());

        final m2 = EventManager<void>();
        addTearDown(m2.dispose);
        final c2 = Completer<Object?>();
        final e2 = _FlexEvent(action: (_, _) => c2.future);
        final f2 = m2.enqueue(e2);
        final seen2 = <EventState?>[];
        e2.stateController.addListener(seen2.add);
        c2.complete('done2');
        expect(await f2, 'done2');
        expect(seen2.last, isA<EventComplete>());

        final uncaught3 = <Object>[];
        Object? result3;
        await runZonedGuarded(() async {
          final c3 = Completer<Object?>();
          final e3 = _FlexEvent(action: (_, _) => c3.future);
          final f3 = m2.enqueue(e3);
          e3.stateController.addListener(
            (_) => throw StateError('async ctrl boom'),
          );
          c3.complete('done3');
          result3 = await f3;
          await Future<void>.delayed(Duration.zero);
        }, (error, _) => uncaught3.add(error));
        expect(result3, 'done3');
        expect(uncaught3, [isA<StateError>()]);

        final m4 = EventManager<void>();
        final c4 = Completer<Object?>();
        final e4 = _FlexEvent(
          action: (_, _) => c4.future,
          errorBuilder: (err, st, m, _) {
            m.dispose();
            return BaseError(asyncError: AsyncError(err, st));
          },
        );
        final f4 = m4.enqueue(e4);
        c4.completeError(StateError('async fail'));
        expect(await f4, isNull);
        expect(e4.state, isA<EventCancel>());

        final m5 = EventManager<void>();
        addTearDown(m5.dispose);
        final c5 = Completer<Object?>();
        final e5 = _FlexEvent(action: (_, _) => c5.future);
        final f5 = m5.enqueue(e5);
        final seen5 = <EventState?>[];
        e5.stateController.addListener(seen5.add);
        c5.completeError(StateError('async fail 5'));
        expect(await f5, isNull);
        expect(seen5.last, isA<EventError>());
      },
    );
  });

  group('Fast sync logged path (_runFastLoggedNoDone) and '
      '_DataMetadataMap', () {
    test(
      'logs completed sync event, exercises _DataMetadataMap, notifies re- '
      'entrant listeners, and handles output errors',
      () {
        final out = _CaptureOutput();
        final logger = EventLogger<void>(output: out);
        addTearDown(logger.dispose);
        final manager = EventManager<void>(logger: logger);
        addTearDown(manager.dispose);

        final e1 = _FlexEvent(action: (_, _) => 'payload-1');
        expect(manager.enqueue(e1), 'payload-1');
        expect(out.groups, hasLength(1));
        final completedEntry = out.groups.single.$2.last;
        expect(completedEntry.name, 'Completed');
        final meta = completedEntry.metadata!;
        expect(meta['data'], 'payload-1');
        expect(meta['other'], isNull);
        expect(meta.containsKey('data'), isTrue);
        expect(meta.containsKey('other'), isFalse);
        expect(meta.keys.toList(), ['data']);
        expect(meta.length, 1);
        expect(meta.isEmpty, isFalse);
        expect(meta.isNotEmpty, isTrue);
        final visited = <String, Object?>{};
        meta.forEach((k, v) => visited[k] = v);
        expect(visited, {'data': 'payload-1'});

        // Re-enqueue previously completed event (clears inline state).
        expect(manager.enqueue(e1), 'payload-1');
        expect(out.groups, hasLength(2));

        // Adding a logger listener inside buildAction triggers hasListeners
        // inside _logFastSyncCompleted.
        final keys = <Object?>[];
        void listener(Object? k, Object? _) => keys.add(k);
        expect(
          manager.enqueue(
            _FlexEvent(
              action: (_, _) {
                logger.addPayloadListener(listener);
                return 'p2';
              },
            ),
          ),
          'p2',
        );
        expect(keys, ['Completed', startsWith('event-log-')]);
        logger.removePayloadListener(listener);

        // Output failure in _logFastSyncCompleted routes to handleLoggingError.
        final printed = <String>[];
        runZoned(
          () {
            final errOut = _CaptureOutput()
              ..throwOnGroup = StateError('write boom');
            final errLogger = EventLogger<void>(output: errOut);
            addTearDown(errLogger.dispose);
            final errManager = EventManager<void>(logger: errLogger);
            addTearDown(errManager.dispose);
            expect(errManager.enqueue(_FlexEvent(action: (_, _) => 'x')), 'x');
          },
          zoneSpecification: ZoneSpecification(
            print: (_, _, _, line) => printed.add(line),
          ),
        );
        expect(printed.single, contains('write boom'));
      },
    );

    test(
      'fast logged path handles isEnabled false, throw, and fast-path bailout',
      () {
        final out = _CaptureOutput();
        final logger = EventLogger<void>(output: out);
        addTearDown(logger.dispose);
        final manager = EventManager<void>(logger: logger);
        addTearDown(manager.dispose);

        expect(
          manager.enqueue(
            _FlexEvent(enabled: (_, _) => false, action: (_, _) => 1),
          ),
          isNull,
        );
        expect(out.groups, isEmpty);

        expect(
          () => manager.enqueue(
            _FlexEvent(enabled: (_, _) => throw StateError('en boom')),
          ),
          throwsStateError,
        );

        expect(
          manager.enqueue(
            _FlexEvent(
              enabled: (_, self) {
                self.stateController;
                return true;
              },
              action: (_, _) => 9,
            ),
          ),
          9,
        );
        expect(out.groups, hasLength(1));
      },
    );

    test(
      'fast logged path handles stateController materialization, sync cancel, '
      'and async cancel',
      () async {
        final out = _CaptureOutput();
        final logger = EventLogger<void>(output: out);
        addTearDown(logger.dispose);
        final manager = EventManager<void>(logger: logger);
        addTearDown(manager.dispose);

        final states = <EventState?>[];
        final e1 = _FlexEvent(
          action: (_, self) {
            self.stateController.addListener(states.add);
            return 'val';
          },
        );
        expect(manager.enqueue(e1), 'val');
        expect(states.last, isA<EventComplete>());
        expect(out.groups.last.$2.last.name, 'Completed');

        final e1Bad = _FlexEvent(
          action: (_, self) {
            self.stateController.addListener((_) => throw StateError('ctrl'));
            return 'val';
          },
        );
        expect(() => manager.enqueue(e1Bad), throwsStateError);

        // Sync cancellation during buildAction (without logger listeners).
        final e2 = _FlexEvent(
          action: (_, self) {
            self.cancel(reason: 'aborted');
            return 'ignored';
          },
        );
        expect(manager.enqueue(e2), isNull);
        expect(out.groups.last.$2.last.name, 'Cancelled');

        // Sync dispose + re-entrant logger listener during buildAction.
        final loggerKeys = <Object?>[];
        void onLog(Object? k, Object? _) => loggerKeys.add(k);
        final mDispose = EventManager<void>(logger: logger);
        final e3 = _FlexEvent(
          action: (m, _) {
            logger.addPayloadListener(onLog);
            m.dispose();
            return 'ignored';
          },
        );
        expect(mDispose.enqueue(e3), isNull);
        expect(loggerKeys, contains('Cancelled'));
        logger.removePayloadListener(onLog);

        // Async return while already disposed inside buildAction.
        final mAsyncDispose = EventManager<void>(logger: logger);
        final c = Completer<Object?>();
        final e4 = _FlexEvent(
          action: (m, _) {
            m.dispose();
            return c.future;
          },
        );
        final f4 = mAsyncDispose.enqueue(e4);
        c.complete('late');
        expect(await f4, isNull);
        expect(out.groups.last.$2.last.name, 'Cancelled');

        // Output failure during _logFastSyncCancel routes to
        // handleLoggingError.
        final printed = <String>[];
        runZoned(
          () {
            final badOut = _CaptureOutput()
              ..throwOnGroup = StateError('cancel write');
            final badLogger = EventLogger<void>(output: badOut);
            addTearDown(badLogger.dispose);
            final mCancelErr = EventManager<void>(logger: badLogger);
            addTearDown(mCancelErr.dispose);
            expect(
              mCancelErr.enqueue(
                _FlexEvent(
                  action: (_, self) {
                    self.cancel(reason: 'stop');
                    return null;
                  },
                ),
              ),
              isNull,
            );
          },
          zoneSpecification: ZoneSpecification(
            print: (_, _, _, line) => printed.add(line),
          ),
        );
        expect(printed.single, contains('cancel write'));
      },
    );

    test(
      'fast logged path handles sync throws, retries, BaseError, buildError '
      'cancel, and hook errors',
      () {
        fakeAsync((clock) {
          final out = _CaptureOutput();
          final logger = EventLogger<void>(output: out);
          final manager = EventManager<void>(
            logger: logger,
            turnScheduler: (cb) => Timer(Duration.zero, cb).cancel,
          );

          // Throw with retryPolicy materializes fast -> tracked and retries.
          var attempts = 0;
          final retryEvent = _FlexEvent(
            eventRetryPolicy: const RetryPolicy(
              maxAttempts: 2,
              backoff: RetryBackoff.constant(Duration(milliseconds: 10)),
            ),
            action: (_, _) {
              attempts++;
              if (attempts == 1) throw StateError('first');
              return 'ok';
            },
          );
          Object? retryRes;
          unawaited(
            Future<Object?>.value(manager.enqueue(retryEvent)).then(
              (v) => retryRes = v,
            ),
          );
          clock
            ..flushMicrotasks()
            ..elapse(const Duration(milliseconds: 10))
            ..flushMicrotasks();
          expect(retryRes, 'ok');
          expect(attempts, 2);

          // Throw without retryPolicy (with stateController and onError).
          BaseError? onErr;
          expect(
            manager.enqueue(
              _FlexEvent(
                action: (_, self) {
                  self.stateController;
                  throw StateError('sync fail');
                },
              ),
              onError: (e) => onErr = e,
            ),
            isNull,
          );
          expect(onErr, isNotNull);
          expect(out.groups.last.$2.last.name, 'Error');

          // Direct BaseError throw + re-entrant logger listener.
          final listenerKeys = <Object?>[];
          void onLog(Object? k, Object? _) => listenerKeys.add(k);
          expect(
            manager.enqueue(
              _FlexEvent(
                action: (_, _) {
                  logger.addPayloadListener(onLog);
                  throw BaseError(
                    asyncError: AsyncError(
                      'direct base error',
                      StackTrace.empty,
                    ),
                  );
                },
              ),
            ),
            isNull,
          );
          expect(listenerKeys, contains('Error'));
          logger.removePayloadListener(onLog);

          // Throw after disposing inside buildAction.
          final mDispThrow = EventManager<void>(logger: logger);
          expect(
            () => mDispThrow.enqueue(
              _FlexEvent(
                action: (m, _) {
                  m.dispose();
                  throw StateError('disposed throw');
                },
              ),
            ),
            throwsStateError,
          );

          // buildError disposes manager -> logs cancel and returns null.
          final mBuildErrDisp = EventManager<void>(logger: logger);
          expect(
            mBuildErrDisp.enqueue(
              _FlexEvent(
                action: (_, _) => throw StateError('err'),
                errorBuilder: (err, st, m, _) {
                  m.dispose();
                  return BaseError(asyncError: AsyncError(err, st));
                },
              ),
            ),
            isNull,
          );

          // buildError throws -> cancels event, finishes fast tracking,
          // rethrows.
          final hookEvent = _FlexEvent(
            action: (_, _) => throw StateError('orig'),
            errorBuilder: (_, _, _, _) => throw ArgumentError('hook boom'),
          );
          expect(() => manager.enqueue(hookEvent), throwsArgumentError);
          expect(hookEvent.state, isA<EventCancel>());

          // Output failure during _logFastSyncError routes to
          // handleLoggingError.
          final printed = <String>[];
          runZoned(
            () {
              final failOut = _CaptureOutput()
                ..throwOnGroup = StateError('err write');
              final failLogger = EventLogger<void>(output: failOut);
              final failMgr = EventManager<void>(logger: failLogger);
              expect(
                failMgr.enqueue(
                  _FlexEvent(action: (_, _) => throw StateError('x')),
                ),
                isNull,
              );
              failMgr.dispose();
              failLogger.dispose();
            },
            zoneSpecification: ZoneSpecification(
              print: (_, _, _, line) => printed.add(line),
            ),
          );
          // The log did not take the failure, so it is reported as well.
          expect(printed, [
            contains('err write'),
            allOf(contains('Unhandled failure'), contains('Bad state: x')),
          ]);

          manager.dispose();
          logger.dispose();
        });
      },
    );

    test(
      'fast logged tracking handles clear, addEvent overlap, history eviction, '
      'and out-of-order history',
      () {
        final out = _CaptureOutput();
        final logger = EventLogger<void>(output: out, maxHistorySize: 1);
        addTearDown(logger.dispose);
        final manager = EventManager<void>(logger: logger);
        addTearDown(manager.dispose);

        final slow = _FlexEvent(action: (_, _) => 1);
        logger.addEvent(slow);
        expect(slow.stateController.listenerCount, 1);
        expect(manager.enqueue(_FlexEvent(action: (_, _) => 2)), 2);
        expect(slow.stateController.listenerCount, 0);

        final logger2 = EventLogger<void>(output: out);
        addTearDown(logger2.dispose);
        final m2 = EventManager<void>(logger: logger2);
        addTearDown(m2.dispose);

        expect(
          m2.enqueue(
            _FlexEvent(
              action: (_, _) {
                logger2.clear();
                return 'cleared';
              },
            ),
          ),
          'cleared',
        );

        expect(
          m2.enqueue(
            _FlexEvent(
              action: (_, self) {
                logger2.addEvent(self);
                return 're-added';
              },
            ),
          ),
          're-added',
        );

        expect(
          m2.enqueue(
            _FlexEvent(
              action: (_, _) {
                logger2.addEvent(_FlexEvent(action: (_, _) => 0));
                return 'shifted';
              },
            ),
          ),
          'shifted',
        );
      },
    );
  });

  group('Fast sync with onDone (_addFastEvent) edge cases', () {
    test(
      'exercises onDone fast path including disabled logger, errors, retries, '
      'and disposal',
      () async {
        final disabledLogger = EventLogger<void>(output: _CaptureOutput())
          ..isEnabled = false;
        addTearDown(disabledLogger.dispose);
        final manager = EventManager<void>(logger: disabledLogger);
        addTearDown(manager.dispose);

        Object? doneVal;
        final e1 = _FlexEvent(action: (_, _) => 'v1');
        expect(
          manager.addEventToQueue(e1, onDone: (_, v) => doneVal = v),
          'v1',
        );
        expect(doneVal, 'v1');

        expect(manager.enqueue(e1, onDone: (_, v) => doneVal = v), 'v1');

        expect(
          manager.enqueue(
            _FlexEvent(enabled: (_, _) => false),
            onDone: (_, _) => fail('must not run'),
          ),
          isNull,
        );
        expect(
          () => manager.enqueue(
            _FlexEvent(enabled: (_, _) => throw StateError('en')),
            onDone: (_, _) {},
          ),
          throwsStateError,
        );
        expect(
          manager.enqueue(
            _FlexEvent(
              enabled: (_, self) {
                self.stateController;
                return true;
              },
              action: (_, _) => 'bail',
            ),
            onDone: (_, v) => doneVal = v,
          ),
          'bail',
        );
        expect(doneVal, 'bail');

        final states = <EventState?>[];
        expect(
          manager.enqueue(
            _FlexEvent(
              action: (_, self) {
                self.stateController.addListener(states.add);
                return 'ctrl';
              },
            ),
            onDone: (_, _) {},
          ),
          'ctrl',
        );
        expect(states.last, isA<EventComplete>());

        final mDisp = EventManager<void>();
        expect(
          mDisp.enqueue(
            _FlexEvent(
              action: (m, _) {
                m.dispose();
                return 'x';
              },
            ),
            onDone: (_, _) => fail('disposed'),
          ),
          isNull,
        );

        final mAsyncDisp = EventManager<void>();
        final c = Completer<Object?>();
        final fAsyncDisp = mAsyncDisp.enqueue(
          _FlexEvent(
            action: (m, _) {
              m.dispose();
              return c.future;
            },
          ),
          onDone: (_, _) {},
        );
        c.complete('late');
        expect(await fAsyncDisp, isNull);

        final mThrowDisp = EventManager<void>();
        expect(
          () => mThrowDisp.enqueue(
            _FlexEvent(
              action: (m, _) {
                m.dispose();
                throw StateError('throw after dispose');
              },
            ),
            onDone: (_, _) {},
          ),
          throwsStateError,
        );

        BaseError? retryErr;
        expect(
          manager.enqueue(
            _FlexEvent(
              eventRetryPolicy: RetryPolicy(
                maxAttempts: 2,
                backoff: const RetryBackoff.constant(Duration(milliseconds: 5)),
                retryIf: (_) => false,
              ),
              action: (_, _) => throw StateError('no retry'),
            ),
            onDone: (_, _) {},
            onError: (e) => retryErr = e,
          ),
          isNull,
        );
        expect(retryErr, isNotNull);

        expect(
          () => manager.enqueue(
            _FlexEvent(
              eventRetryPolicy: RetryPolicy(
                maxAttempts: 2,
                backoff: const RetryBackoff.constant(Duration(milliseconds: 5)),
                retryIf: (_) => throw ArgumentError('retryIf boom'),
              ),
              action: (_, _) => throw StateError('orig'),
            ),
            onDone: (_, _) {},
          ),
          throwsArgumentError,
        );

        var attempts = 0;
        final retryFuture = manager.enqueue(
          _FlexEvent(
            eventRetryPolicy: const RetryPolicy(
              maxAttempts: 2,
              backoff: RetryBackoff.constant(Duration(milliseconds: 5)),
            ),
            action: (_, _) {
              attempts++;
              if (attempts == 1) throw StateError('retry once');
              return 'retried';
            },
          ),
          onDone: (_, v) => doneVal = v,
        );
        expect(await retryFuture, 'retried');
        expect(doneVal, 'retried');

        final errStates = <EventState?>[];
        BaseError? capturedErr;
        expect(
          manager.enqueue(
            _FlexEvent(
              action: (_, self) {
                self.stateController.addListener(errStates.add);
                throw StateError('plain err');
              },
            ),
            onDone: (_, _) {},
            onError: (e) => capturedErr = e,
          ),
          isNull,
        );
        expect(errStates.last, isA<EventError>());
        expect(capturedErr, isNotNull);

        final mErrDisp = EventManager<void>();
        expect(
          mErrDisp.enqueue(
            _FlexEvent(
              action: (_, _) => throw StateError('err'),
              errorBuilder: (err, st, m, _) {
                m.dispose();
                return BaseError(asyncError: AsyncError(err, st));
              },
            ),
            onDone: (_, _) {},
          ),
          isNull,
        );

        expect(
          () => manager.enqueue(
            _FlexEvent(
              action: (_, _) => throw StateError('err'),
              errorBuilder: (_, _, _, _) => throw ArgumentError('bad builder'),
            ),
            onDone: (_, _) {},
          ),
          throwsArgumentError,
        );
      },
    );
  });

  group(
    'RetryBackoff, runEventImmediately, EventLogTracking, EventQueuePump, '
    'EventAdmission',
    () {
      test(
        'RetryBackoff.linear clamps huge attempts and runEventImmediately '
        'handles failed attach',
        () {
          const linear = RetryBackoff.linear(
            initial: Duration(seconds: 1),
            increment: Duration(days: 365),
            maxDelay: Duration(minutes: 5),
          );
          expect(linear.delay(1000000000), const Duration(minutes: 5));

          const uncapped = RetryBackoff.linear(
            initial: Duration(seconds: 1),
            increment: Duration(days: 365),
          );
          expect(
            uncapped.delay(1000000000),
            const Duration(microseconds: 9007199254740991),
          );

          // processEvent when event is already non-retriably cancelled
          // (attach returns false because initiallyTerminated is true).
          final manager = EventManager<void>();
          addTearDown(manager.dispose);
          final cancelled = _FlexEvent(action: (_, _) => 'never')
            ..cancel(reason: 'done', retriable: false);
          expect(manager.processEvent(cancelled), isNull);
        },
      );

      test(
        'EventLogTracking nested rendering spill and trackedEventGroup checks',
        () {
          final out = _CaptureOutput();
          final e1 = _FlexEvent();
          final e2 = _FlexEvent();
          final e3 = _FlexEvent();
          var step = 0;
          LogGroup? trackedGroup;
          final logger = _NestedRenderLogger(
            output: out,
            onRender: (self, event) {
              step++;
              if (step == 1 && identical(event, e1)) {
                trackedGroup = self.callTrackedEventGroup(e1);
                e2.stateController.value = EventState.queue();
              } else if (step == 2 && identical(event, e2)) {
                e3.stateController.value = EventState.queue();
              } else if (step == 3 && identical(event, e3)) {
                // Re-renders e1 while e1 is already in _rendering (prevSpilled
                // != null).
                e1.stateController.value = EventState.start();
              }
            },
          );
          addTearDown(logger.dispose);
          logger
            ..addEvent(e1)
            ..addEvent(e2)
            ..addEvent(e3);
          e1.stateController.value = EventState.queue();
          expect(trackedGroup, isNotNull);
          e1.stateController.value = EventState.complete();
          expect(() => logger.callTrackedEventGroup(e1), throwsStateError);
        },
      );

      test(
        'EventQueuePump fast-sync maxBatchSize==1, fast-async queued items, '
        'stopwatch, rateLimit, paused scan, and priority mutation',
        () async {
          final m1 = EventManager<void>(maxBatchSize: 1);
          addTearDown(m1.dispose);
          var secondRan = false;
          final first = _FlexEvent(
            action: (m, _) {
              unawaited(
                Future<Object?>.value(
                  m.enqueue(_FlexEvent(action: (_, _) => secondRan = true)),
                ),
              );
              return 'first';
            },
          );
          expect(m1.enqueue(first), 'first');
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(secondRan, isTrue);

          final m2 = EventManager<void>();
          addTearDown(m2.dispose);
          var followUp1 = false;
          final c1 = Completer<Object?>();
          final f1 = m2.enqueue(
            _FlexEvent(
              action: (m, _) {
                unawaited(
                  Future<Object?>.value(
                    m.enqueue(_FlexEvent(action: (_, _) => followUp1 = true)),
                  ),
                );
                return c1.future;
              },
            ),
          );
          c1.complete('done');
          await f1;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(followUp1, isTrue);

          var followUp2 = false;
          final c2 = Completer<Object?>();
          final f2 = m2.enqueue(
            _FlexEvent(
              eventTimeout: const Duration(seconds: 5),
              action: (m, _) {
                unawaited(
                  Future<Object?>.value(
                    m.enqueue(_FlexEvent(action: (_, _) => followUp2 = true)),
                  ),
                );
                return c2.future;
              },
            ),
          );
          c2.complete('done');
          await f2;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(followUp2, isTrue);

          // Default Stopwatch batch clock & default monotonic clock for
          // RateLimited.
          final pump = EventQueuePump<_PumpWork>(
            maxBatchSize: 10,
            frameBudget: const Duration(milliseconds: 50),
            mode: const RateLimited(
              limit: 5,
              window: Duration(milliseconds: 10),
            ),
          );
          addTearDown(pump.close);
          final w1 = _PumpWork();
          final w2 = _PumpWork();
          pump
            ..add(w1)
            ..add(w2)
            ..processQueue();
          expect(w1.runs, 1);
          expect(w2.runs, 1);

          // Paused scan budget exceeding maxBatchSize with unpaused item
          // further
          // down and EventQueueSlotAware async execution.
          final pausedPump = EventQueuePump<_PumpWork>(maxBatchSize: 2);
          addTearDown(pausedPump.close);
          final p1 = _PumpWork(paused: true);
          final p2 = _PumpWork(paused: true);
          final p3 = _PumpWork();
          final slotCompleter = Completer<void>();
          var slotAttached = false;
          final p4 = _PumpWork(
            paused: true,
            onSlotAttached: (_) => slotAttached = true,
            onExecute: () => slotCompleter.future,
          );
          pausedPump
            ..add(p1)
            ..add(p2)
            ..add(p3)
            ..add(p4)
            ..processQueue();
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(p3.runs, 1);
          p4.paused = false;
          pausedPump.processQueue();
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(slotAttached, isTrue);
          slotCompleter.complete();
          await Future<void>.delayed(const Duration(milliseconds: 20));

          // Priority lookup mutating queue throws StateError.
          final prioPump = EventQueuePump<_PumpWork>();
          addTearDown(prioPump.close);
          late _PumpWork mutator;
          mutator = _PumpWork(
            workPriority: 1,
            onPriority: () {
              if (prioPump.queue.length == 1) prioPump.remove(mutator);
            },
          );
          prioPump.add(mutator);
          expect(
            () => prioPump.add(_PumpWork(workPriority: 5)),
            throwsStateError,
          );

          final ex = EventQueueMembershipException(
            operationError: StateError('t'),
            operationStack: StackTrace.current,
            restorationError: StateError('r'),
            restorationStack: StackTrace.current,
          );
          expect(ex.toString(), contains('restoration failed'));
        },
      );

      test(
        'EventAdmission defaults, attach failure, and OwnedStreamSubscription '
        'edge cases',
        () async {
          final adm = _MinimalAdmission(closed: true);
          final mgr = Object();
          expect(adm.isRetryDeferred, isFalse);
          adm
            ..onRetryDeferred(mgr)
            ..onRetryCleared(mgr)
            ..endInlineAction(mgr);
          expect(adm.enqueue(mgr), isFalse);
          expect(adm.terminated, isTrue);

          final uncaught = <Object>[];
          runZonedGuarded(
            () => adm.handleAsyncError(
              StateError('async uncaught'),
              StackTrace.current,
            ),
            (e, _) => uncaught.add(e),
          );
          expect(uncaught, hasLength(1));

          final pool = EventStreamPool();
          // stream.listen throwing synchronously cleans up the pending entry.
          final alreadyListened = StreamController<int>();
          final firstSub = alreadyListened.stream.listen((_) {});
          expect(
            () => pool.listen<int>(alreadyListened.stream, onData: (_) {}),
            throwsStateError,
          );
          await firstSub.cancel();
          await alreadyListened.close();

          final ctrl = StreamController<int>();
          final sub = pool.listen<int>(ctrl.stream, onData: (_) {});
          void badHandler(int a, int b, int c) {}
          expect(
            () => sub.onError(_eraseFunction(badHandler)),
            throwsArgumentError,
          );
          await sub.cancel();
          await ctrl.close();

          final cancelZoneErrors = <Object>[];
          await runZonedGuarded(
            () async {
              final failingCancelCtrl = StreamController<int>(
                onCancel: () => Future<void>.error(StateError('cancel boom')),
              );
              final sub2 = pool.listen<int>(
                failingCancelCtrl.stream,
                onData: (_) {},
                cancelOnError: true,
                onError: (_, _) {},
              );
              final asFuture = sub2.asFuture<void>();
              failingCancelCtrl.addError(ArgumentError('stream err'));
              await expectLater(asFuture, throwsArgumentError);
              await sub2.cancel().catchError((Object _) {});
              await pool.close();
            },
            (e, _) => cancelZoneErrors.add(e),
          );
          expect(cancelZoneErrors, hasLength(1));
          expect(cancelZoneErrors.single, isA<StateError>());
        },
      );

      test(
        'fast paths preserve re-enqueued admission when buildAction cancels '
        'and re-enqueues self (unlogged sync, logged sync, onDone sync, async)',
        () async {
          Future<void> verifyMode({
            required bool logged,
            required bool withOnDone,
            required bool asyncBuild,
          }) async {
            final out = _CaptureOutput();
            final logger = logged ? EventLogger<void>(output: out) : null;
            if (logger != null) addTearDown(logger.dispose);
            final manager = EventManager<void>(logger: logger);
            addTearDown(manager.dispose);

            var calls = 0;
            var onDoneCount = 0;
            late _FlexEvent ev;
            ev = _FlexEvent(
              action: (m, self) {
                calls++;
                if (calls == 1) {
                  m.pauseEvents();
                  self.cancel();
                  unawaited(
                    Future<Object?>.value(
                      withOnDone
                          ? m.enqueue(ev, onDone: (_, _) => onDoneCount++)
                          : m.enqueue(ev),
                    ),
                  );
                  return asyncBuild ? Future<Object?>.value('stale') : 'stale';
                }
                return 'fresh';
              },
            );

            final r1 = withOnDone
                ? await manager.enqueue(ev, onDone: (_, _) => onDoneCount++)
                : await manager.enqueue(ev);
            expect(r1, isNull, reason: 'cancelled run 1 must return null');
            expect(
              ev.state,
              isA<EventQueue>(),
              reason: 're-enqueued run 2 must stay queued while paused',
            );
            expect(manager.queueLength, 1);
            // Duplicate enqueue of already-queued event must be rejected.
            final dup = manager.enqueue(ev);
            expect(dup, isNull);
            expect(manager.queueLength, 1);

            manager.resumeEvents();
            await Future<void>.delayed(const Duration(milliseconds: 20));
            expect(calls, 2);
            expect(ev.state, isA<EventComplete>());
            expect((ev.state! as EventComplete).data, 'fresh');
            if (withOnDone) {
              expect(onDoneCount, 1);
            }
          }

          await verifyMode(logged: false, withOnDone: false, asyncBuild: false);
          await verifyMode(logged: true, withOnDone: false, asyncBuild: false);
          await verifyMode(logged: false, withOnDone: true, asyncBuild: false);
          await verifyMode(logged: false, withOnDone: false, asyncBuild: true);
          await verifyMode(logged: true, withOnDone: false, asyncBuild: true);
          await verifyMode(logged: false, withOnDone: true, asyncBuild: true);
        },
      );

      test(
        'EventLogger fast-sync matches tracked path on maxHistorySize '
        'eviction, late listeners in buildAction/writeGroup, and reused-event '
        'materialize',
        () async {
          // 1. maxHistorySize: 1 eviction during buildAction suppresses
          // evicted e1's group output (matching tracked path).
          Future<List<String>> runMaxHistoryCase({
            required bool forceTracked,
          }) async {
            final out = _CaptureOutput();
            final logger = EventLogger<void>(output: out, maxHistorySize: 1);
            addTearDown(logger.dispose);
            final manager = EventManager<void>(logger: logger);
            addTearDown(manager.dispose);

            final e2 = _FlexEvent(action: (_, _) => 'r2');
            final e1 = _FlexEvent(
              action: (m, _) {
                unawaited(Future<Object?>.value(m.enqueue(e2)));
                return 'r1';
              },
            );
            if (forceTracked) {
              e1.stateController;
            }
            expect(manager.enqueue(e1), 'r1');
            await Future<void>.delayed(const Duration(milliseconds: 10));
            return out.groups.map((g) => g.$2.last.message ?? '').toList();
          }

          final fastEvicted = await runMaxHistoryCase(forceTracked: false);
          final trackedEvicted = await runMaxHistoryCase(forceTracked: true);
          expect(fastEvicted, trackedEvicted);
          expect(fastEvicted, ['r2']);

          // 2. Listener added inside buildAction sees only Completed + GROUP
          // (no retroactive Queued/Started).
          List<Object?> runLateBuildActionListener({
            required bool forceTracked,
          }) {
            final out = _CaptureOutput();
            final logger = EventLogger<void>(output: out);
            addTearDown(logger.dispose);
            final manager = EventManager<void>(logger: logger);
            addTearDown(manager.dispose);
            final seen = <Object?>[];
            final ev = _FlexEvent(
              action: (_, _) {
                logger.addPayloadListener((k, _) => seen.add(k));
                return 'ok';
              },
            );
            if (forceTracked) ev.stateController;
            expect(manager.enqueue(ev), 'ok');
            return seen;
          }

          final fastBuildKeys = runLateBuildActionListener(forceTracked: false);
          final trackedBuildKeys = runLateBuildActionListener(
            forceTracked: true,
          );
          expect(fastBuildKeys, hasLength(2));
          expect(fastBuildKeys.first, 'Completed');
          expect(fastBuildKeys.last, startsWith('event-log-'));
          expect(trackedBuildKeys.first, 'Completed');
          expect(trackedBuildKeys.last, startsWith('event-log-'));

          // 3. Listener added inside output.writeGroup sees ONLY GROUP.
          List<Object?> runLateWriteGroupListener({
            required bool forceTracked,
          }) {
            late final EventLogger<void> logger;
            final seen = <Object?>[];
            final out = _HookOutput(
              onWriteGroup: () {
                logger.addPayloadListener((k, _) => seen.add(k));
              },
            );
            logger = EventLogger<void>(output: out);
            addTearDown(logger.dispose);
            final manager = EventManager<void>(logger: logger);
            addTearDown(manager.dispose);
            final ev = _FlexEvent(action: (_, _) => 'ok');
            if (forceTracked) ev.stateController;
            expect(manager.enqueue(ev), 'ok');
            return seen;
          }

          final fastWriteKeys = runLateWriteGroupListener(forceTracked: false);
          final trackedWriteKeys = runLateWriteGroupListener(
            forceTracked: true,
          );
          expect(fastWriteKeys, hasLength(1));
          expect(fastWriteKeys.single, startsWith('event-log-'));
          expect(trackedWriteKeys, hasLength(1));
          expect(trackedWriteKeys.single, startsWith('event-log-'));

          // 4. Reused event run 1 (sync) + run 2 (enqueues F then returns
          // Future -> materialize) preserves run 1 and history order [E, E, F].
          Future<(int, List<BaseEvent<void>>)> runReusedMaterialize({
            required bool forceTracked,
          }) async {
            final out = _CaptureOutput();
            final logger = EventLogger<void>(output: out);
            addTearDown(logger.dispose);
            final manager = EventManager<void>(logger: logger);
            addTearDown(manager.dispose);
            final f = _FlexEvent(action: (_, _) => 'f');
            var run = 0;
            final e = _FlexEvent(
              action: (m, _) {
                run++;
                if (run == 1) return 'sync-1';
                unawaited(Future<Object?>.value(m.enqueue(f)));
                return Future<Object?>.value('async-2');
              },
            );
            if (forceTracked) e.stateController;
            expect(manager.enqueue(e), 'sync-1');
            expect(await manager.enqueue(e), 'async-2');
            await Future<void>.delayed(const Duration(milliseconds: 10));
            return (logger.eventCount, logger.events.toList());
          }

          final (fastCount, fastHistory) = await runReusedMaterialize(
            forceTracked: false,
          );
          final (trackedCount, trackedHistory) = await runReusedMaterialize(
            forceTracked: true,
          );
          expect(fastCount, 3);
          expect(trackedCount, 3);
          expect(
            fastHistory.map((e) => identical(e, fastHistory.first)).toList(),
            [true, true, false],
          );
          expect(
            trackedHistory
                .map((e) => identical(e, trackedHistory.first))
                .toList(),
            [true, true, false],
          );
        },
      );
    },
  );
}

final class _HookOutput extends LogOutput {
  _HookOutput({required this.onWriteGroup});
  final void Function() onWriteGroup;

  @override
  void writeEntry(LogEntry entry) {}

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    onWriteGroup();
  }

  @override
  Future<void> flush() async {}
}
