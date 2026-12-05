import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Event extends BaseEvent<void> {
  _Event(this.action, {this.enabled, this.policy});
  final FutureOr<Object?> Function() action;
  final bool Function(EventManager<void>)? enabled;
  final RetryPolicy? policy;

  @override
  bool isEnabled(EventManager<void> manager) => enabled?.call(manager) ?? true;
  @override
  RetryPolicy? get retryPolicy => policy;
  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => action();
}

class _Manager extends EventManager<void> {
  _Manager({super.logger});
  FutureOr<void> runDirect(_Event event) => processEvent(event);
}

class _Logger extends EventLogger<void> {
  void Function(BaseEvent<void>)? onAdmission;
  @override
  void addEvent(BaseEvent<void> event) {
    onAdmission?.call(event);
    super.addEvent(event);
  }
}

_Manager _manager({_Logger? logger}) {
  final output = (logger ?? _Logger())..isEnabled = false;
  final manager = _Manager(logger: output);
  addTearDown(() {
    manager.dispose();
    output.dispose();
  });
  return manager;
}

void main() {
  test(
    'paused event has one admission across managers and direct execution',
    () async {
      final first = _manager()..pauseEvents();
      final second = _manager()..pauseEvents();
      var calls = 0;
      final event = _Event(() => ++calls);
      final result = first.addEventToQueue(event);
      event.pause();
      expect(first.addEventToQueue(event), isNull);
      expect(second.addEventToQueue(event), isNull);
      expect(second.runDirect(event), isNull);
      expect(first.ownedAdmissionCount, 1);
      expect(second.ownedAdmissionCount, 0);
      event.resume();
      first.resumeEvents();
      expect(await result, 1);
      expect(calls, 1);
      expect(first.ownedAdmissionCount, 0);
    },
  );

  test('retry wait preserves the original admission and result', () {
    fakeAsync((async) {
      final manager = _manager();
      var calls = 0;
      final event = _Event(
        () {
          if (++calls == 1) throw StateError('retry');
          return calls;
        },
        policy: const RetryPolicy(
          maxAttempts: 1,
          backoff: RetryBackoff.constant(Duration(seconds: 1)),
        ),
      );
      Object? completed;
      unawaited(
        Future<Object?>.value(
          manager.addEventToQueue(event),
        ).then((value) => completed = value),
      );
      expect(event.state, isA<EventRetry>());
      expect(manager.addEventToQueue(event), isNull);
      expect(manager.ownedAdmissionCount, 1);
      async
        ..elapse(const Duration(seconds: 1))
        ..flushMicrotasks();
      expect(completed, 2);
      expect(calls, 2);
      expect(manager.ownedAdmissionCount, 0);
    });
  });

  test(
    'logger reentry cannot duplicate an admission before queue publication',
    () async {
      final logger = _Logger();
      final manager = _manager(logger: logger)..pauseEvents();
      var reentered = false;
      var calls = 0;
      final event = _Event(() => ++calls);
      logger.onAdmission = (_) {
        if (reentered) return;
        reentered = true;
        expect(manager.addEventToQueue(event), isNull);
      };
      final result = manager.addEventToQueue(event);
      expect(manager.queueLength, 1);
      manager.resumeEvents();
      expect(await result, 1);
      expect(calls, 1);
    },
  );

  test('enablement reentry cannot claim the same event', () {
    final manager = _manager();
    late final _Event event;
    var reentered = false;
    var calls = 0;
    event = _Event(
      () => ++calls,
      enabled: (owner) {
        if (!reentered) {
          reentered = true;
          expect(owner.addEventToQueue(event), isNull);
        }
        return true;
      },
    );
    expect(manager.addEventToQueue(event), 1);
    expect(calls, 1);
  });

  test(
    'rejected and throwing enablement release the admission reservation',
    () {
      final manager = _manager();
      var enabled = false;
      final event = _Event(() => 42, enabled: (_) => enabled);
      expect(manager.addEventToQueue(event), isNull);
      enabled = true;
      expect(manager.addEventToQueue(event), 42);
      var throws = true;
      final failure = StateError('enabled');
      final failing = _Event(
        () => 7,
        enabled: (_) {
          if (throws) throw failure;
          return true;
        },
      );
      expect(() => manager.addEventToQueue(failing), throwsA(same(failure)));
      throws = false;
      expect(manager.addEventToQueue(failing), 7);
    },
  );

  test('completion reentry keeps the replacement admission owned', () async {
    final manager = _manager();
    var calls = 0;
    final event = _Event(() => ++calls);
    FutureOr<Object?> replacement;
    event.listen(
      onDone: (_) {
        manager.pauseEvents();
        replacement = manager.addEventToQueue(event);
      },
    );
    expect(manager.addEventToQueue(event), 1);
    event.pause();
    expect(manager.addEventToQueue(event), isNull);
    expect(manager.ownedAdmissionCount, 1);
    event.resume();
    manager.resumeEvents();
    expect(await replacement, 2);
    expect(calls, 2);
  });

  test('capacity rejection does not evict an already admitted event', () async {
    final logger = _Logger()..isEnabled = false;
    final manager = EventManager<void>(
      logger: logger,
      maxQueueSize: 1,
      overflowPolicy: OverflowPolicy.dropOldest,
    )..pauseEvents();
    addTearDown(() {
      manager.dispose();
      logger.dispose();
    });
    final event = _Event(() => 42);
    final result = manager.addEventToQueue(event);
    event.pause();
    expect(manager.addEventToQueue(event), isNull);
    expect(manager.queueLength, 1);
    expect(event.isCancelled, isFalse);
    event.resume();
    manager.resumeEvents();
    expect(await result, 42);
  });
}
