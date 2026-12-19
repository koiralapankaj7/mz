import 'dart:async';

import 'package:meta/meta.dart';
import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_log_tracking.dart';
import 'package:mz_core/src/events/event_queue_pump.dart';
import 'package:test/test.dart';

@immutable
class _EvilKey {
  const _EvilKey(this.id, this.onHash);
  final int id;
  final void Function() onHash;

  @override
  int get hashCode {
    onHash();
    return id.hashCode;
  }

  @override
  bool operator ==(Object other) => other is _EvilKey && other.id == id;
}

class _SimpleEvent extends BaseEvent<void> {
  _SimpleEvent(
    this._action, {
    this.key,
    this.enabled = true,
    this.clone,
  });

  final FutureOr<Object?> Function(EventManager<void>) _action;
  final Object? key;
  final bool enabled;
  final BaseEvent<void> Function()? clone;

  @override
  Object? get concurrencyKey => key;

  @override
  bool isEnabled(EventManager<void> manager) => enabled;

  @override
  BaseEvent<void> cloneForRetry() => clone?.call() ?? super.cloneForRetry();

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => _action(manager);
}

class _ThrowingKeyEvent extends BaseEvent<void> {
  _ThrowingKeyEvent({required this.throwOnRead});

  bool throwOnRead;
  int reads = 0;

  @override
  Object? get concurrencyKey {
    reads++;
    if (throwOnRead) throw StateError('concurrencyKey boom');
    return 'k';
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => 'ok';
}

class _ThrowingOptimisticEvent extends OptimisticEvent<void> {
  _ThrowingOptimisticEvent({
    required this.failCommit,
    this.throwInConfirm = false,
    this.throwInRollback = false,
    this.key,
  });

  final bool failCommit;
  final bool throwInConfirm;
  final bool throwInRollback;
  final Object? key;
  bool applied = false;
  bool confirmed = false;
  bool rolledBack = false;

  @override
  Object? get concurrencyKey => key;

  @override
  Object? applyOptimistic(EventManager<void> manager) {
    applied = true;
    return 'snap';
  }

  @override
  FutureOr<Object?> commit(EventManager<void> manager) async {
    if (failCommit) throw StateError('commit failed');
    return 'committed';
  }

  @override
  void onConfirmed(EventManager<void> manager, Object? result) {
    confirmed = true;
    if (throwInConfirm) throw StateError('confirm failed');
  }

  @override
  void rollback(EventManager<void> manager, Object? snapshot, BaseError error) {
    rolledBack = true;
    if (throwInRollback) throw StateError('rollback failed');
  }
}

class _ThrowingKeyOnSettleOptimisticEvent extends OptimisticEvent<void> {
  _ThrowingKeyOnSettleOptimisticEvent({
    required this.commitFuture,
    required this.key,
  });

  final Future<Object?> commitFuture;
  final Object key;
  bool throwOnKeyRead = false;
  bool confirmed = false;
  bool rolledBack = false;

  @override
  Object? get concurrencyKey {
    if (throwOnKeyRead) throw StateError('key boom on settle');
    return key;
  }

  @override
  Object? applyOptimistic(EventManager<void> manager) => 'snap';

  @override
  FutureOr<Object?> commit(EventManager<void> manager) => commitFuture;

  @override
  void onConfirmed(EventManager<void> manager, Object? result) {
    confirmed = true;
  }

  @override
  void rollback(EventManager<void> manager, Object? snapshot, BaseError error) {
    rolledBack = true;
  }
}

class _CaptureOutput extends LogOutput {
  final List<LogEntry> entries = [];
  final List<List<LogEntry>> groups = [];

  @override
  void writeEntry(LogEntry entry) => entries.add(entry);

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    groups.add(entries);
  }

  @override
  Future<void> flush() async {}
}

class _MutatingGroupOutput extends LogOutput {
  @override
  void writeEntry(LogEntry entry) {}

  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) {
    entries.clear();
  }

  @override
  Future<void> flush() async {}
}

class _ThrowingHashEvent extends BaseEvent<void> {
  @override
  // Intentionally throws to prove OperationSnapshot uses identityHashCode.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => throw StateError('hashCode should not be called');

  @override
  // Matches Object.operator== so only hashCode throws when mistakenly invoked.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) => identical(this, other);

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => null;
}

class _ThrowingEvictTracker extends MZLogger
    with EventLogTracking<String, String> {
  _ThrowingEvictTracker({required this.maxHistorySize})
    : super(output: _CaptureOutput());

  @override
  final int? maxHistorySize;

  @override
  bool eventStateIsTerminal(String state) => state == 'done';

  @override
  void logEventState(String event, String state) {}

  @override
  void Function() observeEvent(
    String event,
    void Function(String? state) listener,
  ) {
    return () {
      if (event == 'poison') throw StateError('evict cancel boom');
    };
  }
}

class _ThrowingKeyWork implements EventQueueWork, EventQueueKeyedWork {
  @override
  Object? get concurrencyKey => throw StateError('bad key');

  @override
  bool get isPaused => false;

  @override
  int get priority => 0;

  @override
  void setQueued({required bool value}) {}

  @override
  FutureOr<Object?> execute() => null;

  @override
  void cancelQueued(Object? reason) {}
}

void main() {
  group('Controller adversarial hardening', () {
    test(
      'C1: duplicate predicate registrations deduplicate consistently with or '
      'without plain listeners',
      () {
        final c = Controller();
        addTearDown(c.dispose);
        var hits = 0;
        void fn() => hits++;

        c
          ..addListener(fn, predicate: (_, v) => v == 1 || v == 2)
          ..addListener(fn, predicate: (_, v) => v == 1 || v == 3)
          ..notifyListeners(value: 1);
        expect(hits, 1, reason: 'duplicate predicate target must run once');

        // Same check for keyed-only scope with no global listeners.
        final cKeyed = Controller();
        addTearDown(cKeyed.dispose);
        var keyedHits = 0;
        void kfn() => keyedHits++;
        cKeyed
          ..addListener(kfn, key: 'k', predicate: (_, _) => true)
          ..addListener(kfn, key: 'k', predicate: (_, _) => true)
          ..notifyListeners(key: 'k');
        expect(keyedHits, 1);
      },
    );

    test(
      'C2: multi-key notifyListeners passes unmodifiable keys to complex '
      'listeners so one listener cannot corrupt another',
      () {
        final c = Controller();
        addTearDown(c.dispose);
        final seenBySecond = <Object?>[];

        c
          ..addPayloadListener((key, _) {
            if (key is List) {
              expect(key.clear, throwsUnsupportedError);
            }
          })
          ..addPayloadListener((key, _) {
            if (key is List) seenBySecond.addAll(key);
          })
          ..notifyListeners(key: const ['a', 'b'], value: 1);

        expect(seenBySecond, ['a', 'b']);
      },
    );

    test(
      'C3: listener calling dispose() then throwing still routes error to '
      'notificationErrorHandler',
      () {
        final handled = <Object>[];
        final uncaught = <Object>[];

        runZonedGuarded(() {
          final c = Controller.withErrorHandler((e, _) => handled.add(e));
          c
            ..addListener(() {
              c.dispose();
              throw StateError('after-dispose-throw');
            })
            ..notifyListeners();
        }, (e, _) => uncaught.add(e));

        expect(uncaught, isEmpty);
        expect(handled, hasLength(1));
        expect(handled.single, isA<StateError>());
      },
    );

    test(
      'C4: throwing or disposing Iterable keys in addListener, '
      'addPayloadListener, listen, and listenPayload are atomic and '
      'disposal-safe',
      () {
        // 1. Throwing iterable leaves zero partial registrations.
        final c1 = Controller();
        addTearDown(c1.dispose);
        Iterable<Object?> throwingKeys() sync* {
          yield 'k1';
          throw StateError('iterable boom');
        }

        expect(
          () => c1.addListener(() {}, key: throwingKeys()),
          throwsStateError,
        );
        expect(c1.keyedListenersCount('k1'), 0);
        expect(c1.hasListeners, isFalse);

        expect(
          () => c1.addPayloadListener((_, _) {}, key: throwingKeys()),
          throwsStateError,
        );
        expect(c1.keyedListenersCount('k1'), 0);
        expect(c1.hasListeners, isFalse);

        // 2. Iterable that disposes controller mid-iteration must not retain
        // listeners or return an attached subscription.
        final c2 = Controller();
        Iterable<Object?> disposingKeys() sync* {
          yield 'before';
          c2.dispose();
          yield 'after';
        }

        c2.addListener(() {}, key: disposingKeys());
        expect(c2.isDisposed, isTrue);
        expect(c2.hasListeners, isFalse);

        final c3 = Controller();
        Iterable<Object?> disposingKeys3() sync* {
          yield 'before';
          c3.dispose();
          yield 'after';
        }

        final sub = c3.listen(() {}, key: disposingKeys3());
        expect(sub.isDisposed, isTrue);
        expect(sub.isAttached, isFalse);

        final c4 = Controller();
        Iterable<Object?> disposingKeys4() sync* {
          yield 'before';
          c4.dispose();
          yield 'after';
        }

        final pSub = c4.listenPayload((_, _) {}, key: disposingKeys4());
        expect(pSub.isDisposed, isTrue);
        expect(pSub.isAttached, isFalse);
      },
    );

    test(
      'C5: multi-key notify respects single-listener removal triggered during '
      'key lookup',
      () {
        final c = Controller();
        addTearDown(c.dispose);
        var ran1 = false;
        void fn1() => ran1 = true;

        var hashReads = 0;
        final k1 = _EvilKey(1, () {});
        final k2 = _EvilKey(2, () {
          hashReads++;
          if (hashReads == 2) {
            c.removeListener(fn1, key: k1);
          }
        });

        c
          ..addListener(() {}) // force _notifyMultipleKeys path
          ..addListener(fn1, key: k1)
          ..addListener(() {}, key: k2);
        hashReads = 0;
        c.notifyListeners(key: [k1, k2]);
        expect(ran1, isFalse);
      },
    );

    test(
      'Controller.listen isolates duplicate plain and predicate subscriptions '
      'on dispose (qa-verifier #12 repro A & B)',
      () {
        final c = Controller();
        addTearDown(c.dispose);
        var hits = 0;
        void fn() => hits++;

        // Repro A: plain duplicate subscriptions.
        final sub1 = c.listen(fn);
        final sub2 = c.listen(fn);
        sub1.dispose();
        c.notifyListeners();
        expect(hits, 1);
        sub2.dispose();

        // Repro B: predicate duplicate subscriptions.
        var p1Calls = 0;
        var p2Calls = 0;
        final pSub1 = c.listen(
          fn,
          predicate: (_, _) {
            p1Calls++;
            return true;
          },
        );
        c
            .listen(
              fn,
              predicate: (_, _) {
                p2Calls++;
                return true;
              },
            )
            .dispose();
        c.notifyListeners();
        expect(p1Calls, 1);
        expect(p2Calls, 0);
        expect(hits, 2);
        pSub1.dispose();
        expect(c.hasListeners, isFalse);
      },
    );
  });

  group('EventManager / OperationTracker / OptimisticEvent adversarial', () {
    test(
      'E1: EventManager.operations accessed after dispose() is already '
      'disposed and retains no listeners',
      () {
        final manager = EventManager<void>(mode: const Keyed())..dispose();
        final ops = manager.operations;
        var calls = 0;
        ops
          ..addListener(() => calls++)
          ..addKeyListener('k', () => calls++);
        expect(ops.hasActive, isFalse);
        expect(ops.hasFailed, isFalse);
        expect(ops.retryKey('k'), isNull);
        expect(ops.cancelKey('k'), isFalse);
        expect(ops.dismissKey('k'), isFalse);
        expect(ops.isDisposed, isTrue);
        expect(ops.hasListeners, isFalse);
        expect(calls, 0);
      },
    );

    test(
      'E2a: OperationTracker stays busy (queued) when active keyed event '
      'finishes while another event for the same key is still queued',
      () async {
        final manager = EventManager<void>(mode: const Keyed());
        addTearDown(manager.disposeAsync);
        final ops = manager.operations;
        final c1 = Completer<Object?>();
        final c2 = Completer<Object?>();

        final observed = <OperationStatus>[];
        ops.addKeyListener('A', () => observed.add(ops.statusOf('A').status));

        final f1 = manager.enqueue(_SimpleEvent((_) => c1.future, key: 'A'));
        final f2 = manager.enqueue(_SimpleEvent((_) => c2.future, key: 'A'));

        c1.complete('one');
        await f1;

        // Before f2 starts on the next turn, 'A' still has queued work and
        // must NOT have flashed idle!
        expect(ops.isKeyBusy('A'), isTrue);
        expect(ops.statusOf('A').status, isNot(OperationStatus.idle));
        expect(observed, isNot(contains(OperationStatus.idle)));

        c2.complete('two');
        await f2;
        expect(ops.statusOf('A').status, OperationStatus.idle);
      },
    );

    test(
      'E2b: cancelling a second queued event on the same key keeps first '
      'queued event tracked as busy',
      () async {
        final manager = EventManager<void>(mode: const Keyed())..pauseEvents();
        addTearDown(manager.disposeAsync);
        final ops = manager.operations;

        final e1 = _SimpleEvent((_) => 'one', key: 'A');
        final e2 = _SimpleEvent((_) => 'two', key: 'A');
        final f1 = manager.enqueue(e1);
        final f2 = manager.enqueue(e2);

        e2.cancel(reason: 'drop second');
        await f2;

        expect(ops.isKeyBusy('A'), isTrue);
        expect(ops.statusOf('A').status, OperationStatus.queued);
        expect(ops.statusOf('A').event, same(e1));

        manager.resumeEvents();
        expect(await f1, 'one');
        expect(ops.statusOf('A').status, OperationStatus.idle);
      },
    );

    test(
      'E3: OperationTracker.retryKey preserves failed state if cloneForRetry '
      'or enqueue throws, and notifies listeners when rejected/dropped',
      () async {
        final manager = EventManager<void>(
          mode: const Keyed(),
          maxQueueSize: 1,
          overflowPolicy: OverflowPolicy.error,
        );
        addTearDown(manager.disposeAsync);
        final ops = manager.operations;

        // Case 1: cloneForRetry throws -> failed snapshot remains intact!
        var throwClone = true;
        final e1 = _SimpleEvent(
          (_) => throw StateError('fail'),
          key: 'k1',
          clone: () {
            if (throwClone) throw StateError('clone boom');
            return _SimpleEvent((_) => 'ok', key: 'k1');
          },
        );
        await manager.enqueue(e1);
        expect(ops.hasErrorFor('k1'), isTrue);
        expect(() => ops.retryKey('k1'), throwsStateError);
        expect(ops.hasErrorFor('k1'), isTrue);
        expect(ops.statusOf('k1').status, OperationStatus.failed);

        // Retry succeeds once clone works.
        throwClone = false;
        expect(ops.retryKey('k1'), 'ok');
        expect(ops.hasErrorFor('k1'), isFalse);

        // Case 2: clone returns disabled event -> listeners MUST be notified
        // that status is no longer failed!
        final e2 = _SimpleEvent(
          (_) => throw StateError('fail2'),
          key: 'k2',
          clone: () => _SimpleEvent((_) => 'never', key: 'k2', enabled: false),
        );
        await manager.enqueue(e2);
        expect(ops.hasErrorFor('k2'), isTrue);

        final statuses = <OperationStatus>[];
        ops.addKeyListener('k2', () => statuses.add(ops.statusOf('k2').status));
        expect(ops.retryKey('k2'), isNull);
        expect(ops.statusOf('k2').status, OperationStatus.idle);
        expect(statuses, [OperationStatus.idle]);
      },
    );

    test(
      'E4: throwing OptimisticEvent.rollback still delivers onError and '
      'throwing onConfirmed still delivers onDone',
      () async {
        final uncaught = <Object>[];
        final done = Completer<void>();
        var onErrorCalled = false;
        var onDoneCalled = false;
        final eFail = _ThrowingOptimisticEvent(
          failCommit: true,
          throwInRollback: true,
          key: 'r1',
        );
        final eOk = _ThrowingOptimisticEvent(
          failCommit: false,
          throwInConfirm: true,
          key: 'r2',
        );

        unawaited(
          runZonedGuarded(() async {
            final manager = EventManager<void>(mode: const Keyed());
            try {
              await manager.enqueue(
                eFail,
                onError: (_) => onErrorCalled = true,
              );
              await manager.enqueue(eOk, onDone: (_, _) => onDoneCalled = true);
              await Future<void>.delayed(Duration.zero);
            } finally {
              await manager.disposeAsync();
              if (!done.isCompleted) done.complete();
            }
          }, (e, _) => uncaught.add(e)),
        );

        await done.future.timeout(const Duration(seconds: 2));
        expect(eFail.rolledBack, isTrue);
        expect(onErrorCalled, isTrue);
        expect(eOk.confirmed, isTrue);
        expect(onDoneCalled, isTrue);
        expect(uncaught, hasLength(2));
      },
    );

    test(
      'E4b: throwing concurrencyKey on settle does not bypass '
      'OptimisticEvent.onConfirmed/rollback or onDone/onError',
      () async {
        final uncaught = <Object>[];
        final done = Completer<void>();
        var onDoneCalled = false;
        var onErrorCalled = false;
        late _ThrowingKeyOnSettleOptimisticEvent eOk;
        late _ThrowingKeyOnSettleOptimisticEvent eFail;

        unawaited(
          runZonedGuarded(() async {
            final manager = EventManager<void>(mode: const Keyed());
            final cOk = Completer<Object?>();
            final cFail = Completer<Object?>();
            eOk = _ThrowingKeyOnSettleOptimisticEvent(
              commitFuture: cOk.future,
              key: 'ok-key',
            );
            eFail = _ThrowingKeyOnSettleOptimisticEvent(
              commitFuture: cFail.future,
              key: 'fail-key',
            );
            try {
              final fOk = manager.enqueue(
                eOk,
                onDone: (_, _) => onDoneCalled = true,
              );
              final fFail = manager.enqueue(
                eFail,
                onError: (_) => onErrorCalled = true,
              );
              // Flip concurrencyKey to throw right before settlement.
              eOk.throwOnKeyRead = true;
              eFail.throwOnKeyRead = true;
              cOk.complete('done');
              cFail.completeError(StateError('commit-boom'));
              await fOk;
              await fFail;
              await Future<void>.delayed(Duration.zero);
            } finally {
              await manager.disposeAsync();
              if (!done.isCompleted) done.complete();
            }
          }, (e, _) => uncaught.add(e)),
        );

        await done.future.timeout(const Duration(seconds: 2));
        expect(eOk.confirmed, isTrue);
        expect(onDoneCalled, isTrue);
        expect(eFail.rolledBack, isTrue);
        expect(onErrorCalled, isTrue);
        expect(uncaught, hasLength(2));
      },
    );

    test(
      'E5: EventQueuePump._admit does not leak work when concurrencyKey throws',
      () {
        final pump = EventQueuePump<_ThrowingKeyWork>(mode: const Keyed());
        addTearDown(pump.close);
        expect(() => pump.add(_ThrowingKeyWork()), throwsStateError);
        expect(pump.queue, isEmpty);
      },
    );

    test(
      'E6: EventQueuePump._processBatch isolates throwing concurrencyKey '
      'instead of permanently wedging queue',
      () async {
        final manager = EventManager<void>(mode: const Keyed())..pauseEvents();
        addTearDown(manager.disposeAsync);

        final poison = _ThrowingKeyEvent(throwOnRead: false);
        final healthy = _SimpleEvent((_) => 'healthy', key: 'good');
        final fPoison = manager.enqueue(poison);
        final fHealthy = manager.enqueue(healthy);

        // Make concurrencyKey throw once queued, then resume!
        poison.throwOnRead = true;
        manager.resumeEvents();

        await expectLater(fPoison, throwsStateError);
        expect(await fHealthy, 'healthy');
      },
    );

    test(
      'E7 & E8: EventManager.pendingEvents and PropertyStore.getProperties '
      'return snapshots immune to ConcurrentModificationError',
      () async {
        final manager = EventManager<void>()..pauseEvents();
        addTearDown(manager.disposeAsync);

        final e1 = _SimpleEvent((_) => 1);
        final e2 = _SimpleEvent((_) => 2);
        final f1 = manager.enqueue(e1);
        final f2 = manager.enqueue(e2);

        expect(() {
          for (final e in manager.pendingEvents) {
            e.cancel();
          }
        }, returnsNormally);
        expect(await f1, isNull);
        expect(await f2, isNull);
        expect(manager.queueLength, 0);

        e1
          ..addProperty('a', 1)
          ..addProperty('b', 2);
        expect(() {
          for (final _ in e1.getProperties()) {
            e1.clearProperties();
          }
        }, returnsNormally);
      },
    );

    test(
      'E9: EventLogTracking._beginFast cleans up fast slot when eviction '
      '_release throws',
      () {
        final tracker = _ThrowingEvictTracker(maxHistorySize: 1)
          ..addEvent('poison');
        expect(
          () => beginFastTrackedEvent(tracker, 'fast1'),
          throwsStateError,
        );
        expect(hasFastTrackedEvent(tracker), isFalse);
        expect(tracker.events, isEmpty);
      },
    );

    test(
      'E10: OperationSnapshot.hashCode uses identityHashCode(event) to match '
      'identical() equality',
      () {
        final event = _ThrowingHashEvent();
        final s1 = OperationSnapshot(
          key: 'k',
          status: OperationStatus.running,
          attempt: 1,
          event: event,
        );
        final s2 = OperationSnapshot(
          key: 'k',
          status: OperationStatus.running,
          attempt: 1,
          event: event,
        );
        expect(s1 == s2, isTrue);
        expect(() => s1.hashCode, returnsNormally);
        expect(s1.hashCode, s2.hashCode);
      },
    );
  });

  group('DisposalScope adversarial', () {
    test(
      'D1: self-cycle and mutual DisposalScope cycles do not deadlock on '
      'dispose() or fail with async StateError on disposeSync()',
      () async {
        // 1. Self cycle (async dispose)
        final selfScope = DisposalScope();
        var otherRan = false;
        selfScope
          ..add(() => otherRan = true)
          ..add(selfScope.dispose);
        await selfScope.dispose().timeout(const Duration(seconds: 2));
        expect(otherRan, isTrue);
        expect(selfScope.isDisposed, isTrue);

        // 2. Mutual cycle s1 <-> s2 (async dispose)
        final s1 = DisposalScope();
        final s2 = DisposalScope();
        final log = <String>[];
        s1
          ..add(() => log.add('s1-leaf'))
          ..add(s2.dispose);
        s2
          ..add(() => log.add('s2-leaf'))
          ..add(s1.dispose);
        await s1.dispose().timeout(const Duration(seconds: 2));
        expect(s1.isDisposed, isTrue);
        expect(s2.isDisposed, isTrue);
        expect(log, containsAll(['s1-leaf', 's2-leaf']));

        // 3. Mutual cycle with disposeSync + self-cycle with dispose()
        final sync1 = DisposalScope();
        final sync2 = DisposalScope();
        final syncLog = <String>[];
        sync1
          ..add(() => syncLog.add('sync1'))
          ..add(sync2.disposeSync);
        sync2
          ..add(() => syncLog.add('sync2'))
          ..add(sync1.disposeSync);
        expect(sync1.disposeSync, returnsNormally);
        expect(sync1.isDisposed, isTrue);
        expect(sync2.isDisposed, isTrue);
        expect(syncLog, containsAll(['sync1', 'sync2']));

        final selfSync = DisposalScope();
        var selfSyncLeaf = false;
        selfSync
          ..add(() => selfSyncLeaf = true)
          ..add(selfSync.dispose);
        expect(selfSync.disposeSync, returnsNormally);
        expect(selfSyncLeaf, isTrue);
        expect(selfSync.isDisposed, isTrue);

        // 4. Registration self-cycle
        final regScope = DisposalScope();
        late final DisposalRegistration reg;
        reg = regScope.add(() => reg.dispose());
        await regScope.dispose().timeout(const Duration(seconds: 2));
        expect(reg.isDisposed, isTrue);
      },
    );

    test(
      'D2: DisposalScope handles thousands of early-disposed registrations '
      'and still disposes survivors in exact LIFO order',
      () async {
        final scope = DisposalScope();
        final order = <int>[];
        final keep = <int>[0, 50, 250, 999];
        for (var i = 0; i < 1000; i++) {
          final idx = i;
          final reg = scope.add(() => order.add(idx));
          if (!keep.contains(idx)) {
            await reg.dispose();
          }
        }
        expect(scope.registrationCount, 4);
        order.clear();
        await scope.dispose();
        expect(order, [999, 250, 50, 0]);
        expect(scope.registrationCount, 0);
      },
    );
  });

  group('Debouncer & Throttler adversarial', () {
    test(
      'S1: Debouncer cleans up state if Timer creation throws in custom Zone',
      () async {
        final d = Debouncer(const Duration(milliseconds: 10));
        addTearDown(d.dispose);
        final errors = <Object>[];

        Zone.current
            .fork(
              specification: ZoneSpecification(
                createTimer: (_, _, _, _, _) => throw StateError('no timers'),
                handleUncaughtError: (_, _, _, err, _) => errors.add(err),
              ),
            )
            .run(() {
              d(() {});
              Debouncer.debounce(
                'bad-zone-tag',
                const Duration(milliseconds: 10),
                () {},
              );
            });

        await Future<void>.delayed(Duration.zero);
        expect(errors, hasLength(2));
        expect(d.isPending, isFalse);
        expect(Debouncer.isActive('bad-zone-tag'), isFalse);
        expect(Debouncer.count(), 0);
      },
    );

    test(
      'S2: Throttler recovers instead of wedging permanently if trailing '
      'Timer creation throws in custom Zone',
      () async {
        final t = Throttler(const Duration(milliseconds: 5));
        addTearDown(t.dispose);
        var timerCount = 0;
        final errors = <Object>[];
        final trailingRan = Completer<void>();

        final flakyZone = Zone.current.fork(
          specification: ZoneSpecification(
            createTimer: (self, parent, zone, duration, f) {
              timerCount++;
              if (timerCount == 2) {
                throw StateError('trailing timer creation failed');
              }
              return parent.createTimer(zone, duration, f);
            },
            handleUncaughtError: (_, _, _, err, _) {
              errors.add(err);
              if (!trailingRan.isCompleted) trailingRan.complete();
            },
          ),
        );

        var runs = 0;
        flakyZone.run(() {
          t(() => runs++); // leading run (timer #1 succeeds)
          t(() => runs++); // queued trailing (timer #2 will throw)
        });
        expect(runs, 1);

        await trailingRan.future.timeout(const Duration(seconds: 2));
        expect(errors, hasLength(1));
        expect(t.isPending, isFalse);

        // Must NOT be permanently wedged — next call executes immediately!
        t(() => runs++);
        expect(runs, 2);
      },
    );
  });

  group('MemoizationCache & Memoizer adversarial', () {
    test(
      'M1: MemoizationCache _lookup checks expiry and updates LRU for '
      'clock-mutated replacement entries',
      () async {
        var now = Duration.zero;
        late MemoizationCache<String, String> cache;
        var mutateOnNextRead = false;
        cache = MemoizationCache<String, String>(
          maxEntries: 2,
          clock: () {
            if (mutateOnNextRead) {
              mutateOnNextRead = false;
              // Replace 'a' with a fresh value that is already expired at t=10s
              cache.clear('a');
              unawaited(
                cache.run(
                  'a',
                  () => 'replaced',
                  ttl: const Duration(seconds: 1),
                ),
              );
              now = const Duration(seconds: 10);
            }
            return now;
          },
        );
        addTearDown(cache.dispose);

        await cache.run('a', () => 'first', ttl: const Duration(seconds: 5));
        now = const Duration(seconds: 2);
        mutateOnNextRead = true;

        // Replacement 'a' expired at t=3s, current time is t=10s -> must NOT
        // return stale expired replacement!
        expect(cache.getValue('a'), isNull);
        expect(cache.hasValue('a'), isFalse);
      },
    );

    test(
      'M2: MemoizationCache and Memoizer do not immediately expire on extreme '
      'large TTL durations',
      () async {
        // On 64-bit VM/Wasm, ((1 << 62) - 1) + (1 << 62) == 0x7fffffffffffffff
        // (max int64), which overflows when added to positive now.
        // On JS, 9007199254740991 is max safe integer.
        const maxMicros = identical(0, 0.0)
            ? 9007199254740991
            : ((1 << 62) - 1) + (1 << 62);
        const hugeTtl = Duration(microseconds: maxMicros);
        final cache = MemoizationCache<String, int>(
          clock: () => const Duration(seconds: 10),
        );
        addTearDown(cache.dispose);

        expect(await cache.run('k', () => 42, ttl: hugeTtl), 42);
        expect(cache.hasValue('k'), isTrue);
        expect(cache.getValue('k'), 42);

        Memoizer.clearAll();
        addTearDown(() {
          Memoizer.debugElapsedTime = null;
          Memoizer.clearAll();
        });
        Memoizer.debugElapsedTime = () => const Duration(seconds: 10);
        expect(await Memoizer.run('m', () async => 99, ttl: hugeTtl), 99);
        expect(Memoizer.hasValue('m'), isTrue);
        expect(Memoizer.getValue<int>('m'), 99);
      },
    );

    test(
      'M3: Memoizer.removeExpired handles re-entrant mutation inside clock',
      () async {
        Memoizer.clearAll();
        addTearDown(() {
          Memoizer.debugElapsedTime = null;
          Memoizer.clearAll();
        });
        var now = Duration.zero;
        var mutate = false;
        Memoizer.debugElapsedTime = () {
          if (mutate) {
            mutate = false;
            Memoizer.clear('b');
          }
          return now;
        };

        await Memoizer.run('a', () async => 1, ttl: const Duration(seconds: 1));
        await Memoizer.run('b', () async => 2, ttl: const Duration(seconds: 1));
        now = const Duration(seconds: 5);
        mutate = true;

        expect(Memoizer.removeExpired, returnsNormally);
        expect(Memoizer.count(), 0);
      },
    );
  });

  group('UndoHistoryStore adversarial', () {
    test(
      'U1: _yieldTurn handles synchronous, double-firing, and throwing '
      'turnScheduler safely',
      () async {
        // 1. Synchronous turnScheduler must not retain a stale canceler.
        var cancelCalls = 0;
        final syncStore =
            UndoHistoryStore<int>(
                maxBatchSize: 1,
                turnBudget: const Duration(days: 1),
                turnScheduler: (cb) {
                  cb();
                  return () => cancelCalls++;
                },
              )
              ..record(1)
              ..record(2);
        expect(await syncStore.undo((_) {}, count: 2), 2);
        syncStore.clear();
        expect(cancelCalls, 0);

        // 2. Buggy turnScheduler that fires callback even after cancel() must
        // not throw StateError: Future already completed.
        void Function()? leakedCallback;
        final doubleFireStore =
            UndoHistoryStore<int>(
                maxBatchSize: 1,
                turnBudget: const Duration(days: 1),
                turnScheduler: (cb) {
                  leakedCallback = cb;
                  return () {}; // ignores cancel
                },
              )
              ..record(1)
              ..record(2);
        final pending = doubleFireStore.undo((_) {}, count: 2);
        doubleFireStore.dispose();
        expect(await pending, 1);
        expect(() => leakedCallback?.call(), returnsNormally);

        // 3. Throwing turnScheduler cleans up _turnCompleter cleanly.
        final throwingStore =
            UndoHistoryStore<int>(
                maxBatchSize: 1,
                turnBudget: const Duration(days: 1),
                turnScheduler: (_) => throw StateError('scheduler boom'),
              )
              ..record(1)
              ..record(2);
        await expectLater(
          throwingStore.undo((_) {}, count: 2),
          throwsStateError,
        );
        expect(throwingStore.isBusy, isFalse);
        expect(throwingStore.clear, returnsNormally);
      },
    );
  });

  group('Logging adversarial', () {
    test(
      'L1: LogEntry.operator == does not StackOverflowError on cyclic or '
      'deeply nested metadata',
      () {
        final ts = DateTime.utc(2026);
        final m1 = <String, dynamic>{'k': 1};
        m1['self'] = m1;
        final m2 = <String, dynamic>{'k': 1};
        m2['self'] = m2;

        final e1 = LogEntry(
          name: 'cycle',
          level: LogLevel.info,
          timestamp: ts,
          metadata: m1,
        );
        final e2 = LogEntry(
          name: 'cycle',
          level: LogLevel.info,
          timestamp: ts,
          metadata: m2,
        );
        expect(e1 == e2, isTrue);

        final m3 = <String, dynamic>{'k': 2};
        m3['self'] = m3;
        final e3 = LogEntry(
          name: 'cycle',
          level: LogLevel.info,
          timestamp: ts,
          metadata: m3,
        );
        expect(e1 == e3, isFalse);

        // Deeply nested list/map (depth 5000).
        var deep1 = <String, dynamic>{'leaf': 1};
        var deep2 = <String, dynamic>{'leaf': 1};
        for (var i = 0; i < 5000; i++) {
          deep1 = {'n': deep1};
          deep2 = {'n': deep2};
        }
        final de1 = LogEntry(
          name: 'deep',
          level: LogLevel.info,
          timestamp: ts,
          metadata: deep1,
        );
        final de2 = LogEntry(
          name: 'deep',
          level: LogLevel.info,
          timestamp: ts,
          metadata: deep2,
        );
        expect(de1 == de2, isTrue);
      },
    );

    test(
      'L2: MultiOutput.writeGroup isolates destinations from list mutation',
      () {
        final capture = _CaptureOutput();
        final multi = MultiOutput([_MutatingGroupOutput(), capture]);
        const group = LogGroup(id: 'g', title: 'G', description: '');
        final entries = [
          LogEntry(
            name: 'e',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026),
          ),
        ];

        expect(() => multi.writeGroup(group, entries), throwsUnsupportedError);
        expect(capture.groups, hasLength(1));
        expect(capture.groups.single, hasLength(1));
      },
    );

    test(
      'L3 & L4: MZLogger.startGroup and QueuedLogOutput recover if '
      'scheduleMicrotask throws in custom Zone',
      () async {
        var throwOnce = true;
        final badZone = Zone.current.fork(
          specification: ZoneSpecification(
            scheduleMicrotask: (self, parent, zone, f) {
              if (throwOnce) {
                throwOnce = false;
                throw StateError('microtask rejected');
              }
              parent.scheduleMicrotask(zone, f);
            },
          ),
        );

        final capture = _CaptureOutput();
        final logger = MZLogger(
          output: capture,
          groupTimeout: const Duration(milliseconds: 20),
        );
        addTearDown(logger.dispose);

        expect(
          () => badZone.run(
            () => logger.startGroup(
              const LogGroup(id: 'g1', title: 'G1', description: ''),
            ),
          ),
          throwsStateError,
        );

        // Next group MUST still arm its timeout timer!
        logger
          ..startGroup(const LogGroup(id: 'g2', title: 'G2', description: ''))
          ..info('hello', groupId: 'g2');
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(logger.activeGroupCount, 0);
        expect(capture.groups, hasLength(1));

        // QueuedLogOutput must recover auto-flush after scheduleMicrotask
        // throws.
        throwOnce = true;
        final flushed = <LogEntry>[];
        final q = QueuedLogOutput(
          batchSize: 1,
          capacity: 4,
          writeBatch: flushed.addAll,
        );
        addTearDown(q.close);

        expect(
          () => badZone.run(
            () => q.writeEntry(
              LogEntry(
                name: 'e1',
                level: LogLevel.info,
                timestamp: DateTime.utc(2026),
              ),
            ),
          ),
          throwsStateError,
        );
        q.writeEntry(
          LogEntry(
            name: 'e2',
            level: LogLevel.info,
            timestamp: DateTime.utc(2026),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(flushed, hasLength(2));
      },
    );

    test(
      'L5: JsonOutput compact mode formats -0.0 consistently with pretty mode '
      'and recovers after huge entries',
      () {
        final compactLines = <String>[];
        final prettyLines = <String>[];
        final compact = JsonOutput(
          prettyPrint: false,
          writer: compactLines.add,
        );
        final pretty = JsonOutput(
          colorize: false,
          writer: prettyLines.add,
        );

        final negZeroEntry = LogEntry(
          name: 'nz',
          level: LogLevel.info,
          timestamp: DateTime.utc(2026),
          metadata: const {'z': -0.0},
        );
        compact.writeEntry(negZeroEntry);
        pretty.writeEntry(negZeroEntry);
        expect(compactLines.single, contains('"z":-0.0'));
        expect(prettyLines.single, contains('"z": -0.0'));

        // Huge entry followed by small entry exercises buffer growth + shrink.
        compactLines.clear();
        compact
          ..writeEntry(
            LogEntry(
              name: 'big',
              message: 'x' * 100000,
              level: LogLevel.info,
              timestamp: DateTime.utc(2026),
            ),
          )
          ..writeEntry(
            LogEntry(
              name: 'small',
              message: 'ok',
              level: LogLevel.info,
              timestamp: DateTime.utc(2026),
            ),
          );
        expect(compactLines, hasLength(2));
        expect(compactLines[0].length, greaterThan(100000));
        expect(compactLines[1], contains('"message":"ok"'));
      },
    );
  });
}
