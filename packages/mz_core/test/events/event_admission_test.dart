import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_admission.dart';
import 'package:test/test.dart';

class _Owner {
  bool closed = false;
  int attached = 0;
}

class _Admission extends EventAdmission<_Owner, String, Object> {
  _Admission(this.action, {this.retryPolicy, this.timeout, this.token});
  final FutureOr<Object?> Function() action;
  final states = <String>[];
  StateError? removalError;
  StateError? detachError;
  StateError? attachError;
  void Function(String)? onState;
  int observerRemovals = 0;
  int detachments = 0;
  int completions = 0;
  int insertions = 0;
  StateError? queueError;
  StateError? failureBuilderError;
  StateError? recordError;
  final stateFailures = <String, StateError>{};
  int failures = 0;
  @override
  final RetryPolicy? retryPolicy;
  @override
  final Duration? timeout;
  @override
  final EventToken? token;
  @override
  bool get isCancelled => states.lastOrNull == 'cancel';
  @override
  bool get isPaused => false;
  @override
  int get priority => 0;
  @override
  bool isManagerClosed(_Owner manager) => manager.closed;
  @override
  void attachToOwner(_Owner manager) {
    manager.attached++;
    if (attachError case final error?) throw error;
  }

  @override
  void detachFromOwner(_Owner? manager, {required bool wasQueued}) {
    detachments++;
    if (manager != null) manager.attached--;
    if (detachError case final error?) throw error;
  }

  @override
  void removeStateObserver() {
    observerRemovals++;
    if (removalError case final error?) throw error;
  }

  @override
  void publishState(String state) {
    states.add(state);
    onState?.call(state);
  }

  @override
  String startState() => _state('start');
  @override
  String completeState(Object? data) => _state('complete');
  @override
  String errorState(Object failure) => _state('error');
  @override
  String cancelState({Object? reason, bool retriable = true}) =>
      _state('cancel');
  @override
  String retryState(int attempt, Duration delay) => _state('retry $attempt');
  @override
  void prepareQueue(_Owner manager) {
    publishState('queue');
    if (queueError case final error?) throw error;
  }

  @override
  void insertIntoQueue(_Owner manager) => insertions++;
  @override
  void validateBeforeStart(_Owner manager) {}
  @override
  FutureOr<Object?> buildAction(_Owner manager) => action();
  @override
  void recordCompletion(_Owner manager) {
    if (recordError case final error?) throw error;
  }

  String _state(String name) {
    if (stateFailures[name] case final error?) throw error;
    return name;
  }

  @override
  Object buildFailure(Object error, StackTrace stackTrace, _Owner manager) {
    if (failureBuilderError case final failure?) throw failure;
    return error;
  }

  @override
  void completed(Object? data) => completions++;
  @override
  void failed(Object failure) => failures++;
}

void main() {
  test('typed admission keeps synchronous actions and results synchronous', () {
    final owner = _Owner();
    final admission = _Admission(() => 42);
    expect(admission.attach(owner), isTrue);
    expect(admission.execute(), 42);
    expect(admission.result, 42);
    expect(admission.states, ['start', 'complete']);
    expect(owner.attached, 0);
    expect(admission.completions, 1);
    expect(admission.attachedManager, isNull);
  });

  test(
    'cleanup attempts every hook and resolves result before first error',
    () async {
      final owner = _Owner();
      final first = StateError('observer');
      final admission = _Admission(() => null)
        ..removalError = first
        ..detachError = StateError('detach')
        ..attach(owner);
      final result = admission.result;
      expect(() => admission.cancel('stop', owner), throwsA(same(first)));
      expect(await result, isNull);
      expect(owner.attached, 0);
      expect(admission.states, ['cancel']);
      expect(admission.attachedManager, isNull);
      admission.cancel('again', owner);
      expect(admission.observerRemovals, 1);
      expect(admission.detachments, 1);
    },
  );

  test(
    'failed attachment releases partial ownership and preserves its error',
    () {
      final owner = _Owner();
      final failure = StateError('attach');
      final admission = _Admission(() => null)
        ..attachError = failure
        ..removalError = StateError('cleanup');
      expect(() => admission.attach(owner), throwsA(same(failure)));
      expect(owner.attached, 0);
      expect(admission.isTerminated, isTrue);
      expect(admission.attachedManager, isNull);
    },
  );

  test(
    'cancellation releases logical ownership before physical completion',
    () async {
      final owner = _Owner();
      final physical = Completer<Object?>();
      final admission = _Admission(() => physical.future)..attach(owner);
      final logical = admission.result;
      final execution = admission.execute();
      admission.cancel('stop', owner);
      expect(await logical, isNull);
      expect(owner.attached, 0);
      physical.complete(42);
      expect(await execution, 42);
      expect(admission.states, ['start', 'cancel']);
      expect(admission.completions, 0);
    },
  );

  test('start-state cancellation prevents action execution', () {
    final owner = _Owner();
    var calls = 0;
    final admission = _Admission(() => calls++)..attach(owner);
    admission.onState = (state) {
      if (state == 'start') admission.cancel('observer', owner);
    };
    expect(admission.execute(), isNull);
    expect(calls, 0);
    expect(owner.attached, 0);
  });

  test(
    'retry delay retains one admission then resolves the original result',
    () {
      fakeAsync((clock) {
        final owner = _Owner();
        var attempts = 0;
        final admission = _Admission(
          () {
            if (++attempts == 1) throw StateError('first');
            return 42;
          },
          retryPolicy: const RetryPolicy(
            maxAttempts: 1,
            backoff: RetryBackoff.constant(Duration(seconds: 1)),
          ),
        )..attach(owner);
        Object? result;
        final execution = Future<Object?>.value(admission.execute());
        unawaited(execution.then((value) => result = value));
        expect(owner.attached, 1);
        expect(admission.states, ['start', 'retry 1']);
        clock
          ..elapse(const Duration(seconds: 1))
          ..flushMicrotasks();
        expect(result, 42);
        expect(attempts, 2);
        expect(owner.attached, 0);
        expect(admission.states, ['start', 'retry 1', 'start', 'complete']);
      });
    },
  );

  test('cancelled retry does not retain a live timer or execute again', () {
    fakeAsync((clock) {
      final owner = _Owner();
      var calls = 0;
      final admission = _Admission(
        () {
          calls++;
          throw StateError('retry');
        },
        retryPolicy: const RetryPolicy(
          maxAttempts: 1,
          backoff: RetryBackoff.constant(Duration(seconds: 1)),
        ),
      )..attach(owner);
      unawaited(Future<Object?>.value(admission.execute()));
      admission.cancel('stop', owner);
      clock.elapse(const Duration(seconds: 2));
      expect(calls, 1);
      expect(clock.nonPeriodicTimerCount, 0);
      expect(owner.attached, 0);
    });
  });
  test('timeout terminates ownership while a physical action is pending', () {
    fakeAsync((clock) {
      final owner = _Owner();
      final physical = Completer<Object?>();
      final admission = _Admission(
        () => physical.future,
        timeout: const Duration(seconds: 1),
      )..attach(owner);
      Object? result = 'pending';
      var physicallyRunning = true;
      unawaited(
        Future<Object?>.value(admission.result).then(
          (value) => result = value,
        ),
      );
      unawaited(
        Future<Object?>.value(admission.execute()).then(
          (_) => physicallyRunning = false,
        ),
      );
      clock
        ..elapse(const Duration(seconds: 1))
        ..flushMicrotasks();
      expect(result, isNull);
      expect(physicallyRunning, isTrue);
      expect(admission.states, ['start', 'cancel']);
      expect(owner.attached, 0);
      physical.complete(42);
      clock.flushMicrotasks();
      expect(admission.completions, 0);
      expect(physicallyRunning, isFalse);
    });
  });

  test(
    'token cancellation before execution releases an attached admission',
    () {
      final owner = _Owner();
      final token = EventToken()..cancel();
      var calls = 0;
      final admission = _Admission(() => calls++, token: token)..attach(owner);
      expect(admission.execute(), isNull);
      expect(calls, 0);
      expect(owner.attached, 0);
      expect(admission.states, ['cancel']);
    },
  );
  test(
    'queue preparation failure releases ownership and preserves its error',
    () async {
      final owner = _Owner();
      final failure = StateError('queue');
      final admission = _Admission(() => null)
        ..queueError = failure
        ..removalError = StateError('cleanup');
      final checked = expectLater(admission.result, throwsA(same(failure)));
      expect(() => admission.enqueue(owner), throwsA(same(failure)));
      await checked;
      expect(owner.attached, 0);
      expect(admission.insertions, 0);
    },
  );

  test('queue observer cancellation skips insertion after attachment', () {
    final owner = _Owner();
    final admission = _Admission(() => null);
    admission.onState = (state) {
      if (state == 'queue') admission.cancel('observer', owner);
    };
    expect(admission.enqueue(owner), isFalse);
    expect(owner.attached, 0);
    expect(admission.insertions, 0);
  });
  test(
    'owner closure during queue preparation releases attached ownership',
    () {
      final owner = _Owner();
      final admission = _Admission(() => null)
        ..onState = (state) {
          if (state == 'queue') owner.closed = true;
        };
      expect(admission.enqueue(owner), isFalse);
      expect(owner.attached, 0);
      expect(admission.insertions, 0);
      expect(admission.states, ['queue', 'cancel']);
    },
  );
  for (final phase in ['start', 'complete']) {
    test(
      '$phase factory failure resolves handled errors without action data',
      () async {
        final owner = _Owner();
        final admission = _Admission(() => 42)
          ..stateFailures[phase] = StateError(phase)
          ..attach(owner);
        final result = admission.result;
        expect(admission.execute(), isNull);
        expect(await result, isNull);
        expect(owner.attached, 0);
        expect(admission.failures, 1);
        expect(admission.completions, 0);
      },
    );
  }

  test(
    'undo recording failure does not leak the successful action value',
    () async {
      final owner = _Owner();
      final admission = _Admission(() => 42)
        ..recordError = StateError('record')
        ..attach(owner);
      final result = admission.result;
      expect(admission.execute(), isNull);
      expect(await result, isNull);
      expect(owner.attached, 0);
      expect(admission.failures, 1);
    },
  );

  for (final phase in ['error', 'cancel', 'retry 1', 'failureBuilder']) {
    test(
      '$phase hook failure releases ownership and errors the logical result',
      () async {
        final owner = _Owner();
        final failure = StateError(phase);
        final admission = _Admission(
          () => throw StateError('action'),
          retryPolicy: phase == 'retry 1'
              ? const RetryPolicy(
                  maxAttempts: 1,
                  backoff: RetryBackoff.constant(Duration(seconds: 1)),
                )
              : null,
        )..attach(owner);
        if (phase == 'failureBuilder') {
          admission.failureBuilderError = failure;
        } else {
          admission.stateFailures[phase] = failure;
        }
        final checked = expectLater(admission.result, throwsA(same(failure)));
        if (phase == 'cancel') {
          expect(() => admission.cancel('stop', owner), throwsA(same(failure)));
        } else {
          expect(admission.execute, throwsA(same(failure)));
        }
        await checked;
        expect(owner.attached, 0);
        expect(admission.attachedManager, isNull);
        expect(admission.observerRemovals, 1);
      },
    );
  }
  for (final phase in ['complete', 'record']) {
    test('async $phase failure retains handled error semantics', () async {
      final owner = _Owner();
      final admission = _Admission(() => Future<Object?>.value(42));
      if (phase == 'record') {
        admission.recordError = StateError(phase);
      } else {
        admission.stateFailures[phase] = StateError(phase);
      }
      admission.attach(owner);
      final logical = admission.result;
      expect(await admission.execute(), isNull);
      expect(await logical, isNull);
      expect(owner.attached, 0);
      expect(admission.failures, 1);
      expect(admission.completions, 0);
    });
  }
}
