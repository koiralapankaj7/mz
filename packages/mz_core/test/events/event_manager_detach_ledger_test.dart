import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../support/map_save.dart';

class _TestSave extends MapSave<void> {
  _TestSave(
    super.store,
    super.key,
    super.value, {
    required this.onCommit,
    this.eventKey,
    this.policy = KeyConflictPolicy.queue,
    this.eventRetryPolicy,
    this.eventTimeout,
    this.onConfirm,
    this.onFail,
    this.keepFailure = false,
    this.eventPriority = 0,
    EventToken? eventToken,
  }) : super(token: eventToken);

  final FutureOr<Object?> Function(
    OptimisticWrite<Object?, Object?> write,
  )
  onCommit;
  final Object? eventKey;
  final KeyConflictPolicy policy;
  final RetryPolicy? eventRetryPolicy;
  final Duration? eventTimeout;
  final void Function(Object? result)? onConfirm;
  final void Function(BaseError error)? onFail;
  final bool keepFailure;
  final int eventPriority;

  @override
  int get priority => eventPriority;

  @override
  Object? get concurrencyKey => eventKey;

  @override
  KeyConflictPolicy get conflictPolicy => policy;

  @override
  RetryPolicy? get retryPolicy => eventRetryPolicy;

  @override
  Duration? get timeout => eventTimeout;

  @override
  bool get keepsFailure => keepFailure;

  @override
  FutureOr<Object?> commit(
    EventManager<void> manager,
    OptimisticWrite<Object?, Object?> write,
  ) => onCommit(write);

  @override
  void onConfirmed(EventManager<void> manager, Object? result) =>
      onConfirm?.call(result);

  @override
  void onFailed(EventManager<void> manager, BaseError error) =>
      onFail?.call(error);
}

class _CallEvent extends BaseEvent<void> {
  _CallEvent(this._action, {this.key});

  final FutureOr<Object?> Function() _action;
  final Object? key;

  @override
  Object? get concurrencyKey => key;

  @override
  KeyConflictPolicy get conflictPolicy => KeyConflictPolicy.queue;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => _action();
}

class _UndoableCall extends UndoableEvent<void> {
  _UndoableCall({required this.onDo, this.onUndo, this.key});

  final FutureOr<Object?> Function() onDo;
  final FutureOr<void> Function()? onUndo;
  final Object? key;

  @override
  Object? get concurrencyKey => key;

  @override
  KeyConflictPolicy get conflictPolicy => KeyConflictPolicy.queue;

  @override
  void captureState(EventManager<void> manager) {}

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => onDo();

  @override
  FutureOr<void> undo(EventManager<void> manager) => onUndo?.call();
}

class _KeyedBatch extends BatchEvent<void, BaseEvent<void>> {
  _KeyedBatch(super.events, {this.key});

  final Object? key;

  @override
  Object? get concurrencyKey => key;

  @override
  KeyConflictPolicy get conflictPolicy => KeyConflictPolicy.queue;
}

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('EventManager.detachLedger', () {
    test(
      'frees public keys and operations while active and queued saves finish',
      () async {
        final manager = EventManager<void>(mode: const ExecutionMode.keyed());
        addTearDown(manager.dispose);

        final storeA = <Object?, Object?>{'0': 'A0'};
        final storeB = <Object?, Object?>{'0': 'B0'};
        final ledgerA = ledgerOf(storeA);
        final log = <String>[];
        final g1 = Completer<void>();
        final g2 = Completer<void>();

        final f1 = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeA,
              '0',
              'A1',
              eventKey: 'row-0',
              onCommit: (_) {
                log.add('commit-1');
                return g1.future;
              },
              onConfirm: (_) => log.add('ok-1'),
            ),
          ),
        );
        final f2 = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeA,
              '0',
              'A2',
              eventKey: 'row-0',
              onCommit: (_) {
                log.add('commit-2');
                return g2.future;
              },
              onFail: (_) => log.add('fail-2'),
            ),
          ),
        );
        await _settle();
        expect(log, ['commit-1']);
        expect(manager.operations.isKeyBusy('row-0'), isTrue);
        expect(manager.operations.hasActive, isTrue);

        // Idempotent second call.
        manager
          ..detachLedger(ledgerA)
          ..detachLedger(ledgerA);

        expect(manager.operations.isKeyBusy('row-0'), isFalse);
        expect(manager.operations.hasActive, isFalse);
        expect(manager.operations.hasFailed, isFalse);

        // New ledger's save on the same key with drop runs immediately.
        var ranB = false;
        await manager.enqueue(
          _TestSave(
            storeB,
            '0',
            'B1',
            eventKey: 'row-0',
            policy: KeyConflictPolicy.drop,
            onCommit: (_) {
              ranB = true;
              return null;
            },
          ),
        );
        expect(ranB, isTrue);

        g1.complete();
        await f1;
        await _settle();
        expect(log, ['commit-1', 'ok-1', 'commit-2']);
        expect(manager.operations.isKeyBusy('row-0'), isFalse);

        g2.completeError(StateError('refused'));
        await f2;
        await _settle();
        expect(log, ['commit-1', 'ok-1', 'commit-2', 'fail-2']);
        expect(manager.operations.hasFailed, isFalse);
        expect(manager.operations.hasActive, isFalse);
      },
    );

    test('preserves call -> save ordering on a shared key', () async {
      final manager = EventManager<void>(mode: const ExecutionMode.keyed());
      addTearDown(manager.dispose);

      final storeA = <Object?, Object?>{'0': 'A0'};
      final callGate = Completer<void>();
      final saveGate = Completer<void>();
      final log = <String>[];

      final fCall = Future<Object?>.value(
        manager.enqueue(
          _CallEvent(
            () async {
              log.add('call-start');
              await callGate.future;
              log.add('call-end');
              return null;
            },
            key: 'order-7',
          ),
        ),
      );
      final fSave = Future<Object?>.value(
        manager.enqueue(
          _TestSave(
            storeA,
            '0',
            'edited',
            eventKey: 'order-7',
            onCommit: (_) {
              log.add('save-start');
              return saveGate.future;
            },
            onConfirm: (_) => log.add('save-end'),
          ),
        ),
      );
      await _settle();
      expect(log, ['call-start']);

      manager.detachLedger(ledgerOf(storeA));
      await _settle();
      expect(log, ['call-start']);
      expect(manager.operations.isKeyBusy('order-7'), isTrue);

      callGate.complete();
      await fCall;
      await _settle();
      expect(log, ['call-start', 'call-end', 'save-start']);
      // Call is done, detached save does not keep public key busy.
      expect(manager.operations.isKeyBusy('order-7'), isFalse);

      saveGate.complete();
      await fSave;
      await _settle();
      expect(log, ['call-start', 'call-end', 'save-start', 'save-end']);
    });

    test('preserves save -> call -> save ordering on a shared key', () async {
      final manager = EventManager<void>(mode: const ExecutionMode.keyed());
      addTearDown(manager.dispose);

      final storeA = <Object?, Object?>{'0': 'A0'};
      final g1 = Completer<void>();
      final gCall = Completer<void>();
      final log = <String>[];

      final f1 = Future<Object?>.value(
        manager.enqueue(
          _TestSave(
            storeA,
            '0',
            'v1',
            eventKey: 'order-7',
            onCommit: (_) {
              log.add('save1-start');
              return g1.future;
            },
            onConfirm: (_) => log.add('save1-end'),
          ),
        ),
      );
      final fCall = Future<Object?>.value(
        manager.enqueue(
          _CallEvent(
            () async {
              log.add('call-start');
              await gCall.future;
              log.add('call-end');
              return null;
            },
            key: 'order-7',
          ),
        ),
      );
      final f2 = Future<Object?>.value(
        manager.enqueue(
          _TestSave(
            storeA,
            '0',
            'v2',
            eventKey: 'order-7',
            onCommit: (_) {
              log.add('save2-start');
              return null;
            },
            onConfirm: (_) => log.add('save2-end'),
          ),
        ),
      );
      await _settle();
      expect(log, ['save1-start']);

      manager.detachLedger(ledgerOf(storeA));
      await _settle();
      expect(log, ['save1-start']);
      expect(manager.operations.isKeyBusy('order-7'), isTrue);

      g1.complete();
      await f1;
      await _settle();
      expect(log, ['save1-start', 'save1-end', 'call-start']);

      gCall.complete();
      await Future.wait([fCall, f2]);
      await _settle();
      expect(log, [
        'save1-start',
        'save1-end',
        'call-start',
        'call-end',
        'save2-start',
        'save2-end',
      ]);
      expect(manager.operations.isKeyBusy('order-7'), isFalse);
    });

    test(
      'future save on detached ledger inherits pre-detach waiter and drop',
      () async {
        final manager = EventManager<void>(mode: const ExecutionMode.keyed());
        addTearDown(manager.dispose);

        final storeA = <Object?, Object?>{'0': 'A0'};
        final ledgerA = ledgerOf(storeA);
        final callGate = Completer<void>();
        final log = <String>[];

        final fCall = Future<Object?>.value(
          manager.enqueue(
            _CallEvent(
              () async {
                log.add('call-start');
                await callGate.future;
                log.add('call-end');
                return null;
              },
              key: 'order-7',
            ),
          ),
        );
        await _settle();
        manager.detachLedger(ledgerA);

        // Drop policy sees pre-detach waiter on 'order-7'.
        var droppedRan = false;
        await manager.enqueue(
          _TestSave(
            storeA,
            '0',
            'dropped',
            eventKey: 'order-7',
            policy: KeyConflictPolicy.drop,
            onCommit: (_) {
              droppedRan = true;
              return null;
            },
          ),
        );
        expect(droppedRan, isFalse);

        // Queue policy waits for the pre-detach call without touching ops.
        final fSave = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeA,
              '0',
              'queued',
              eventKey: 'order-7',
              onCommit: (_) {
                log.add('save-run');
                return null;
              },
              onConfirm: (_) => log.add('save-ok'),
            ),
          ),
        );
        await _settle();
        expect(log, ['call-start']);

        callGate.complete();
        await Future.wait([fCall, fSave]);
        await _settle();
        expect(log, ['call-start', 'call-end', 'save-run', 'save-ok']);
      },
    );

    test(
      'preserves retry backoff, attempt count, timeout, pause, and cancel',
      () async {
        final manager = EventManager<void>(mode: const ExecutionMode.keyed());
        addTearDown(manager.dispose);

        final storeA = <Object?, Object?>{'0': 'A0', '1': 'A1'};
        final ledgerA = ledgerOf(storeA);
        var attempts = 0;
        final log = <String>[];

        final retrying = _TestSave(
          storeA,
          '0',
          'retry-val',
          eventKey: 'r0',
          eventTimeout: const Duration(milliseconds: 500),
          eventRetryPolicy: const RetryPolicy(
            maxAttempts: 1,
            backoff: RetryBackoff.constant(Duration(milliseconds: 120)),
          ),
          onCommit: (_) {
            attempts++;
            throw StateError('503');
          },
          onFail: (_) => log.add('failed-retry'),
        );
        final g1 = Completer<void>();
        final first = _TestSave(
          storeA,
          '1',
          'v1',
          eventKey: 'r1',
          onCommit: (_) => g1.future,
          onConfirm: (_) => log.add('ok-1'),
        );
        final paused = _TestSave(
          storeA,
          '1',
          'v2',
          eventKey: 'r1',
          onCommit: (_) => log.add('sent-paused'),
        );
        final cancelled = _TestSave(
          storeA,
          '1',
          'v3',
          eventKey: 'r1',
          onCommit: (_) => log.add('sent-cancelled'),
        );

        final fRetry = Future<Object?>.value(manager.enqueue(retrying));
        final fFirst = Future<Object?>.value(manager.enqueue(first));
        final fPaused = Future<Object?>.value(manager.enqueue(paused));
        final fCancelled = Future<Object?>.value(manager.enqueue(cancelled));
        await _settle();
        paused.pause();
        expect(attempts, 1);

        manager.detachLedger(ledgerA);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(attempts, 1, reason: 'backoff delay preserved');

        cancelled.cancel(reason: 'user cancelled');
        g1.complete();
        await Future.wait([fFirst, fCancelled]);
        await _settle();
        expect(log, isNot(contains('sent-paused')));
        expect(log, isNot(contains('sent-cancelled')));

        paused.resume();
        await fPaused;
        await fRetry;
        await _settle();
        expect(attempts, 2, reason: 'maxAttempts=1 allows exactly 2 total');
        expect(log, contains('failed-retry'));
        expect(log, contains('sent-paused'));
      },
    );

    test(
      'evicts terminal failures of detached ledger while keeping other keys',
      () async {
        final manager = EventManager<void>(mode: const ExecutionMode.keyed());
        addTearDown(manager.dispose);

        final storeA = <Object?, Object?>{'0': 'A0'};
        final ledgerA = ledgerOf(storeA);

        await manager.enqueue(
          _TestSave(
            storeA,
            '0',
            'bad',
            eventKey: 'k-save',
            keepFailure: true,
            onCommit: (_) => throw StateError('refused'),
          ),
        );
        await manager.enqueue(
          _CallEvent(
            () => throw StateError('call-fail'),
            key: 'k-call',
          ),
        );
        await _settle();
        expect(manager.operations.hasErrorFor('k-save'), isTrue);
        expect(manager.operations.hasErrorFor('k-call'), isTrue);

        manager.detachLedger(ledgerA);
        expect(manager.operations.hasErrorFor('k-save'), isFalse);
        expect(manager.operations.hasErrorFor('k-call'), isTrue);
        expect(manager.operations.hasFailed, isTrue);

        // Safe after dispose.
        manager
          ..dispose()
          ..detachLedger(OptimisticLedger<Object?, Object?>());
      },
    );

    test('works cleanly in Sequential mode', () async {
      final manager = EventManager<void>();
      addTearDown(manager.dispose);

      final storeA = <Object?, Object?>{'0': 'A0'};
      final gate = Completer<void>();
      final log = <String>[];

      final f1 = Future<Object?>.value(
        manager.enqueue(
          _TestSave(
            storeA,
            '0',
            'v1',
            eventKey: 'seq-k',
            onCommit: (_) {
              log.add('save1');
              return gate.future;
            },
            onConfirm: (_) => log.add('ok1'),
          ),
        ),
      );
      final f2 = Future<Object?>.value(
        manager.enqueue(
          _CallEvent(() => log.add('call2'), key: 'seq-k'),
        ),
      );
      await _settle();
      manager.detachLedger(ledgerOf(storeA));
      gate.complete();
      await Future.wait([f1, f2]);
      await _settle();
      expect(log, ['save1', 'ok1', 'call2']);
    });

    test(
      'prunes finished pre-detach waiters and compares detached keys',
      () async {
        final manager = EventManager<void>(mode: const ExecutionMode.keyed());
        addTearDown(manager.dispose);

        final storeA = <Object?, Object?>{'0': 'A0', '1': 'A1'};
        final storeB = <Object?, Object?>{'0': 'B0'};
        final ledgerA = ledgerOf(storeA);
        final ledgerB = ledgerOf(storeB);
        final callGate = Completer<void>();
        final save1Gate = Completer<void>();
        final log = <String>[];

        final fCall = Future<Object?>.value(
          manager.enqueue(
            _CallEvent(() {
              log.add('call');
              return callGate.future;
            }, key: 'shared'),
          ),
        );
        await _settle();

        manager
          ..detachLedger(ledgerA)
          ..detachLedger(ledgerB);

        // Complete the pre-detach call so preDetachWaiters['shared'] becomes
        // empty and gets pruned on the next detached save admission.
        callGate.complete();
        await fCall;
        await _settle();

        final fSaveA1 = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeA,
              '0',
              'a1',
              eventKey: 'shared',
              policy: KeyConflictPolicy.drop,
              onCommit: (_) {
                log.add('saveA1');
                return save1Gate.future;
              },
            ),
          ),
        );
        await _settle();
        expect(log, ['call', 'saveA1']);

        // Second save on ledgerA with same key 'shared' and drop policy hits
        // _DetachedKey equality & hashCode and is dropped while saveA1 runs.
        var a2Committed = false;
        await manager.enqueue(
          _TestSave(
            storeA,
            '1',
            'a2',
            eventKey: 'shared',
            policy: KeyConflictPolicy.drop,
            onCommit: (_) => a2Committed = true,
          ),
        );
        expect(a2Committed, isFalse);

        // Save on another detached ledgerB with the same public key 'shared'
        // uses a distinct _DetachedKey and runs concurrently with saveA1.
        await manager.enqueue(
          _TestSave(
            storeB,
            '0',
            'b1',
            eventKey: 'shared',
            policy: KeyConflictPolicy.drop,
            onCommit: (_) => log.add('saveB1'),
          ),
        );
        expect(log, ['call', 'saveA1', 'saveB1']);

        // Also test pruning terminated pre-detach waiters via non-drop save.
        final call2Gate = Completer<void>();
        final storeC = <Object?, Object?>{'0': 'C0'};
        final ledgerC = ledgerOf(storeC);
        final fCall2 = Future<Object?>.value(
          manager.enqueue(
            _CallEvent(() => call2Gate.future, key: 'prune-non-drop'),
          ),
        );
        await _settle();
        manager.detachLedger(ledgerC);
        call2Gate.complete();
        await fCall2;
        await _settle();
        await manager.enqueue(
          _TestSave(
            storeC,
            '0',
            'c1',
            eventKey: 'prune-non-drop',
            onCommit: (_) => log.add('saveC1'),
          ),
        );
        expect(log, ['call', 'saveA1', 'saveB1', 'saveC1']);

        save1Gate.complete();
        await fSaveA1;
      },
    );

    test(
      'preserves waiting state and unblocks held work across mixed-lane splits',
      () async {
        final manager = EventManager<void>(mode: const ExecutionMode.keyed());
        addTearDown(manager.dispose);

        final storeA = <Object?, Object?>{'0': 'A0', '1': 'A1'};
        final ledgerA = ledgerOf(storeA);
        final save0Gate = Completer<void>();
        final save1Gate = Completer<void>();
        final log = <String>[];

        // save0 holds cell '0' on another key so save1 (cell '0', key 'mix')
        // sits in lane('mix').waiting while lane('mix') is not busy; call2 is
        // queued behind save1 in lane('mix').held.
        final f0 = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeA,
              '0',
              's0',
              eventKey: 'other',
              onCommit: (_) {
                log.add('save0');
                return save0Gate.future;
              },
            ),
          ),
        );
        final f1 = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeA,
              '0',
              's1',
              eventKey: 'mix',
              onCommit: (_) {
                log.add('save1');
                return save1Gate.future;
              },
            ),
          ),
        );
        final f2 = Future<Object?>.value(
          manager.enqueue(
            _CallEvent(() => log.add('call2'), key: 'mix'),
          ),
        );
        await _settle();
        expect(log, ['save0']);

        // Detaching splits lane('mix'): save1 stays waiting on save0 in the
        // moved lane, call2 moves out of held and waits cross-lane on save1.
        manager.detachLedger(ledgerA);
        await _settle();
        expect(log, ['save0']);

        save0Gate.complete();
        await f0;
        await _settle();
        expect(log, ['save0', 'save1']);

        save1Gate.complete();
        await Future.wait([f1, f2]);
        await _settle();
        expect(log, ['save0', 'save1', 'call2']);

        // Mixed lane where active save moves and two queued calls stay behind
        // it (exercises held ordering in targetLane and non-waiting unblock).
        final storeB = <Object?, Object?>{'0': 'B0'};
        final activeGate = Completer<void>();
        final callAGate = Completer<void>();
        final mixLog = <String>[];

        final fActive = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeB,
              '0',
              'b1',
              eventKey: 'mix2',
              onCommit: (_) {
                mixLog.add('activeSave');
                return activeGate.future;
              },
            ),
          ),
        );
        final fCallA = Future<Object?>.value(
          manager.enqueue(
            _CallEvent(() {
              mixLog.add('callA');
              return callAGate.future;
            }, key: 'mix2'),
          ),
        );
        final fCallB = Future<Object?>.value(
          manager.enqueue(
            _CallEvent(() => mixLog.add('callB'), key: 'mix2'),
          ),
        );
        await _settle();
        manager.detachLedger(ledgerOf(storeB));
        await _settle();
        expect(mixLog, ['activeSave']);

        activeGate.complete();
        await fActive;
        await _settle();
        expect(mixLog, ['activeSave', 'callA']);

        callAGate.complete();
        await Future.wait([fCallA, fCallB]);
        await _settle();
        expect(mixLog, ['activeSave', 'callA', 'callB']);
      },
    );

    test(
      'restores another ledger kept failure when a detached save releases the '
      'same key',
      () async {
        final manager = EventManager<void>(mode: const ExecutionMode.keyed());
        addTearDown(manager.dispose);

        final storeOther = <Object?, Object?>{'0': 'O0', '1': 'O1'};
        final storeA = <Object?, Object?>{'0': 'A0'};
        final ledgerA = ledgerOf(storeA);
        final saveGate = Completer<void>();

        // Kept failure on another ledger stays in _failures['k'] while another
        // event runs on 'k'.
        await manager.enqueue(
          _TestSave(
            storeOther,
            '0',
            'bad-other',
            eventKey: 'k',
            keepFailure: true,
            onCommit: (_) => throw StateError('other-kept-failure'),
          ),
        );
        await _settle();
        expect(manager.operations.hasErrorFor('k'), isTrue);

        // Save on ledgerA takes ownership of 'k' while running.
        final fSave = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeA,
              '0',
              'v1',
              eventKey: 'k',
              onCommit: (_) => saveGate.future,
            ),
          ),
        );
        await _settle();
        expect(manager.operations.isKeyBusy('k'), isTrue);

        // Detaching ledgerA releases the save's ownership and restores the
        // kept failure snapshot on 'k' from _failures['k'].
        manager.detachLedger(ledgerA);
        expect(manager.operations.isKeyBusy('k'), isFalse);
        expect(manager.operations.hasErrorFor('k'), isTrue);

        saveGate.complete();
        await fSave;

        // Also when a save failure on ledgerB replaced an earlier kept failure
        // on ledgerOther, detaching ledgerB evicts ledgerB's failure and
        // restores ledgerOther's failure from _earlierFailures.
        final storeB = <Object?, Object?>{'0': 'B0'};
        final ledgerB = ledgerOf(storeB);
        await manager.enqueue(
          _TestSave(
            storeOther,
            '1',
            'bad-other-2',
            eventKey: 'k2',
            keepFailure: true,
            onCommit: (_) => throw StateError('earlier-kept-2'),
          ),
        );
        await manager.enqueue(
          _TestSave(
            storeB,
            '0',
            'bad',
            eventKey: 'k2',
            keepFailure: true,
            onCommit: (_) => throw StateError('save-failed-2'),
          ),
        );
        await _settle();
        expect(manager.operations.hasErrorFor('k2'), isTrue);

        manager.detachLedger(ledgerB);
        expect(manager.operations.hasErrorFor('k2'), isTrue);
        expect(
          '${manager.operations.statusOf('k2').error?.error}',
          contains('earlier-kept-2'),
        );
      },
    );

    test(
      'Z1a: priority saves and calls on a split lane never deadlock in a cycle',
      () async {
        final manager = EventManager<void>(mode: const ExecutionMode.keyed());
        addTearDown(manager.dispose);

        final storeA = <Object?, Object?>{'1': 'A1', '2': 'A2', '3': 'A3'};
        final ledgerA = ledgerOf(storeA);
        final gates = <String, Completer<void>>{};
        final log = <String>[];

        Future<void> gateFor(String name) {
          log.add(name);
          return (gates[name] = Completer<void>()).future;
        }

        // Case 1: call1 active, call2(p0), saveTitle(row 1, p0),
        // saveNote(row 1, p1). Priority order would create a cycle
        // call2 -> saveNote -> saveTitle -> call2; acceptance order avoids it.
        final f1 = Future<Object?>.value(
          manager.enqueue(_CallEvent(() => gateFor('call1'), key: 'k')),
        );
        final f2 = Future<Object?>.value(
          manager.enqueue(_CallEvent(() => gateFor('call2'), key: 'k')),
        );
        final f3 = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeA,
              '1',
              'title',
              eventKey: 'k',
              onCommit: (_) => gateFor('title'),
            ),
          ),
        );
        final f4 = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeA,
              '1',
              'note',
              eventKey: 'k',
              eventPriority: 1,
              onCommit: (_) => gateFor('note'),
            ),
          ),
        );
        await _settle();
        manager.detachLedger(ledgerA);
        await _settle();

        for (final name in ['call1', 'call2', 'title', 'note']) {
          expect(gates.containsKey(name), isTrue, reason: 'waiting for $name');
          gates[name]!.complete();
          await _settle();
        }
        await Future.wait([f1, f2, f3, f4]);
        expect(log, ['call1', 'call2', 'title', 'note']);
        expect(manager.operations.hasActive, isFalse);

        // Case 2: high-priority waiting save at the front of the moved lane
        // must not strand lower-priority saves behind it.
        final storeB = <Object?, Object?>{'1': 'B1', '2': 'B2', '3': 'B3'};
        final ledgerB = ledgerOf(storeB);
        final gatesB = <String, Completer<void>>{};
        final logB = <String>[];
        Future<void> gateB(String name) {
          logB.add(name);
          return (gatesB[name] = Completer<void>()).future;
        }

        final bZero = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeB,
              '2',
              'z',
              eventKey: 'k2',
              onCommit: (_) => gateB('zero'),
            ),
          ),
        );
        final bRow = Future<Object?>.value(
          manager.enqueue(
            _TestSave(storeB, '1', 'r', onCommit: (_) => gateB('row')),
          ),
        );
        final bCall = Future<Object?>.value(
          manager.enqueue(_CallEvent(() => gateB('call'), key: 'k2')),
        );
        final bOther = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeB,
              '3',
              'o',
              eventKey: 'k2',
              onCommit: (_) => gateB('other'),
            ),
          ),
        );
        final bNote = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeB,
              '1',
              'n',
              eventKey: 'k2',
              onCommit: (_) => gateB('note'),
            ),
          ),
        );
        final bLast = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeB,
              '1',
              'l',
              eventKey: 'k2',
              eventPriority: 2,
              onCommit: (_) => gateB('last'),
            ),
          ),
        );
        await _settle();
        gatesB['zero']!.complete();
        await bZero;
        await _settle();
        expect(logB, contains('call'));

        manager.detachLedger(ledgerB);
        await _settle();

        for (var round = 0; round < 6; round++) {
          for (final g in [...gatesB.values]) {
            if (!g.isCompleted) g.complete();
          }
          await _settle();
        }
        await Future.wait([bRow, bCall, bOther, bNote, bLast]);
        expect(logB, containsAll(['other', 'note', 'last']));
      },
    );

    test(
      'Z1b: paused event before or after detachLedger never holds up saves '
      'behind it',
      () async {
        final manager = EventManager<void>(mode: const ExecutionMode.keyed());
        addTearDown(manager.dispose);

        // Case 1: call paused before detachLedger.
        final storeA = <Object?, Object?>{'0': 'A0', '2': 'A2'};
        final oneGate = Completer<void>();
        final log = <String>[];

        final fOne = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeA,
              '0',
              'x',
              eventKey: 'pk',
              onCommit: (_) {
                log.add('one');
                return oneGate.future;
              },
            ),
          ),
        );
        final pausedCall = _CallEvent(() => log.add('paused'), key: 'pk');
        final fPaused = Future<Object?>.value(manager.enqueue(pausedCall));
        await _settle();
        pausedCall.pause();
        final fTwo = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeA,
              '2',
              'y',
              eventKey: 'pk',
              onCommit: (_) => log.add('two'),
            ),
          ),
        );
        await _settle();

        manager.detachLedger(ledgerOf(storeA));
        oneGate.complete();
        await Future.wait([fOne, fTwo]);
        await _settle();
        expect(log, ['one', 'two']);

        pausedCall.resume();
        await fPaused;
        expect(log, ['one', 'two', 'paused']);

        // Case 2: call paused AFTER detachLedger (while save is already
        // waiting on it), including when a pause listener throws.
        final storeB = <Object?, Object?>{'0': 'B0', '1': 'B1'};
        final activeCallGate = Completer<void>();
        final logB = <String>[];
        final fActiveCall = Future<Object?>.value(
          manager.enqueue(
            _CallEvent(() {
              logB.add('activeCall');
              return activeCallGate.future;
            }, key: 'pk2'),
          ),
        );
        final latePauseCall = _CallEvent(
          () => logB.add('latePauseCall'),
          key: 'pk2',
        );
        final fLatePause = Future<Object?>.value(
          manager.enqueue(latePauseCall),
        );
        final fWaitingSave = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeB,
              '0',
              's',
              eventKey: 'pk2',
              onCommit: (_) => logB.add('waitingSave'),
            ),
          ),
        );
        await _settle();

        manager.detachLedger(ledgerOf(storeB));
        activeCallGate.complete();
        await fActiveCall;
        await _settle();
        // latePauseCall runs immediately on stayLane unless paused first; test
        // pausing a queued call behind an active call instead:
        await Future.wait([fLatePause, fWaitingSave]);
        expect(logB, ['activeCall', 'latePauseCall', 'waitingSave']);

        // Verify pausing a waiting-target call after detach wakes the save
        // even when a state listener throws during pause.
        final storeC = <Object?, Object?>{'0': 'C0'};
        final blockerGate = Completer<void>();
        final logC = <String>[];
        final fBlocker = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeC,
              '0',
              'first',
              eventKey: 'pk3',
              onCommit: (_) {
                logC.add('first');
                return blockerGate.future;
              },
            ),
          ),
        );
        final middleCall = _CallEvent(() => logC.add('middle'), key: 'pk3');
        final fMiddle = Future<Object?>.value(manager.enqueue(middleCall));
        final fAfter = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeC,
              '1',
              'after',
              eventKey: 'pk3',
              onCommit: (_) => logC.add('after'),
            ),
          ),
        );
        await _settle();
        manager.detachLedger(ledgerOf(storeC));
        await _settle();
        // Attach a throwing pause listener to verify _onPaused still wakes.
        middleCall.listen(
          onPause: () => throw StateError('pause-listener-boom'),
        );
        expect(middleCall.pause, throwsStateError);
        blockerGate.complete();
        await Future.wait([fBlocker, fAfter]);
        await _settle();
        expect(logC, ['first', 'after']);
        middleCall.resume();
        await fMiddle;
        expect(logC, ['first', 'after', 'middle']);
      },
    );

    test(
      'B1: _promoteLaneFront scans below a blocked high-priority held item',
      () async {
        final manager = EventManager<void>(mode: const ExecutionMode.keyed());
        addTearDown(manager.dispose);

        final storeA = <Object?, Object?>{'0': 'A0', '1': 'A1'};
        final log = <String>[];

        final sLow = _TestSave(
          storeA,
          '0',
          'low',
          eventKey: 'k',
          onCommit: (_) => log.add('sLow'),
        )..pause();
        final sHigh1 = _TestSave(
          storeA,
          '0',
          'high1',
          eventKey: 'k',
          eventPriority: 10,
          onCommit: (_) => log.add('sHigh1'),
        );
        final sHigh2 = _TestSave(
          storeA,
          '1',
          'high2',
          eventKey: 'k',
          eventPriority: 10,
          onCommit: (_) => log.add('sHigh2'),
        );
        final eStay = _CallEvent(() => log.add('eStay'), key: 'k');

        final fLow = Future<Object?>.value(manager.enqueue(sLow));
        final fHigh1 = Future<Object?>.value(manager.enqueue(sHigh1));
        final fHigh2 = Future<Object?>.value(manager.enqueue(sHigh2));
        final fStay = Future<Object?>.value(manager.enqueue(eStay));
        await _settle();
        expect(log, isEmpty);

        // Detach splits the lane; sHigh2 (p10) is blocked by waiting sHigh1
        // (p10), so _promoteLaneFront must scan below p10 and promote sLow.
        manager.detachLedger(ledgerOf(storeA));
        await _settle();

        sLow.resume();
        await Future.wait([fLow, fHigh1, fHigh2, fStay]);
        await _settle();
        expect(log, containsAll(['sLow', 'sHigh1', 'sHigh2', 'eStay']));
        expect(manager.operations.hasActive, isFalse);
      },
    );

    test(
      'B2: pausing via EventToken.pause() after detachLedger wakes cross-lane '
      'waiters',
      () async {
        final manager = EventManager<void>(mode: const ExecutionMode.keyed());
        addTearDown(manager.dispose);

        final storeA = <Object?, Object?>{'0': 'A0'};
        final s0Gate = Completer<void>();
        final token = EventToken();
        final log = <String>[];

        final f0 = Future<Object?>.value(
          manager.enqueue(
            _TestSave(
              storeA,
              '0',
              's0',
              eventKey: 'other',
              onCommit: (_) {
                log.add('s0');
                return s0Gate.future;
              },
            ),
          ),
        );
        final s1 = _TestSave(
          storeA,
          '0',
          's1',
          eventKey: 'k',
          eventToken: token,
          onCommit: (_) => log.add('s1'),
        );
        final f1 = Future<Object?>.value(manager.enqueue(s1));
        final f2 = Future<Object?>.value(
          manager.enqueue(_CallEvent(() => log.add('c2'), key: 'k')),
        );
        await _settle();

        manager.detachLedger(ledgerOf(storeA));
        await _settle();

        token.pause();
        s0Gate.complete();
        await Future.wait([f0, f2]);
        await _settle();
        expect(log, ['s0', 'c2']);

        token.resume();
        await f1;
        expect(log, ['s0', 'c2', 's1']);
      },
    );

    test(
      'B3: pausing a cross-lane blocker still subscribes secondary undo and '
      'batch turns',
      () async {
        // Case A: UndoableEvent waiting behind a paused detached save AND an
        // in-flight undo().
        final undoManager = UndoRedoManager<void>();
        final managerA = EventManager<void>(
          mode: const ExecutionMode.keyed(),
          undoManager: undoManager,
        );
        addTearDown(managerA.dispose);
        final undoGate = Completer<void>();
        final logA = <String>[];

        await managerA.enqueue(
          _UndoableCall(
            onDo: () => logA.add('u1'),
            onUndo: () => undoGate.future,
          ),
        );
        await _settle();

        final storeA = <Object?, Object?>{'0': 'A0'};
        final activeGate = Completer<void>();
        final fActive = Future<Object?>.value(
          managerA.enqueue(
            _TestSave(
              storeA,
              '0',
              'a',
              eventKey: 'uk',
              onCommit: (_) => activeGate.future,
            ),
          ),
        );
        final blockerSave = _TestSave(
          storeA,
          '1',
          'b',
          eventKey: 'uk',
          onCommit: (_) => logA.add('blockerSave'),
        );
        final fBlocker = Future<Object?>.value(managerA.enqueue(blockerSave));
        final undoFuture = undoManager.undo(managerA);
        final fU2 = Future<Object?>.value(
          managerA.enqueue(
            _UndoableCall(onDo: () => logA.add('u2'), key: 'uk'),
          ),
        );
        await _settle();

        managerA.detachLedger(ledgerOf(storeA));
        await _settle();

        // Pause blockerSave while u2 is waiting on both blockerSave and undo.
        blockerSave.pause();
        activeGate.complete();
        await fActive;
        await _settle();
        undoGate.complete();
        await Future.wait([undoFuture, fU2]);
        await _settle();
        expect(logA, ['u1', 'u2']);
        blockerSave.resume();
        await fBlocker;

        // Case B: BatchEvent containing an OptimisticEvent on a second ledger
        // waiting behind both a paused cross-lane blocker and a ledger blocker.
        final managerB = EventManager<void>(mode: const ExecutionMode.keyed());
        addTearDown(managerB.dispose);
        final store1 = <Object?, Object?>{'0': '1'};
        final store2 = <Object?, Object?>{'x': '2'};
        final gActive = Completer<void>();
        final gLedger2 = Completer<void>();
        final logB = <String>[];

        final fbActive = Future<Object?>.value(
          managerB.enqueue(
            _TestSave(
              store1,
              '0',
              'v0',
              eventKey: 'bk',
              onCommit: (_) => gActive.future,
            ),
          ),
        );
        final fbLedger2 = Future<Object?>.value(
          managerB.enqueue(
            _TestSave(
              store2,
              'x',
              'first',
              onCommit: (_) {
                logB.add('ledger2-first');
                return gLedger2.future;
              },
            ),
          ),
        );
        final fbPause = _TestSave(
          store1,
          '1',
          'v1',
          eventKey: 'bk',
          onCommit: (_) => logB.add('fbPause'),
        );
        final fbPauseFut = Future<Object?>.value(managerB.enqueue(fbPause));
        final fbBatch = Future<Object?>.value(
          managerB.enqueue(
            _KeyedBatch([
              _TestSave(
                store2,
                'x',
                'second',
                onCommit: (_) => logB.add('batch-save'),
              ),
            ], key: 'bk'),
          ),
        );
        await _settle();

        managerB.detachLedger(ledgerOf(store1));
        await _settle();

        fbPause.pause();
        gActive.complete();
        await fbActive;
        await _settle();
        gLedger2.complete();
        await Future.wait([fbLedger2, fbBatch]);
        await _settle();
        expect(logB, ['ledger2-first', 'batch-save']);
        fbPause.resume();
        await fbPauseFut;
      },
    );
  });
}
