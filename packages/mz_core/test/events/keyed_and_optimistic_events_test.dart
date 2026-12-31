import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_queue_pump.dart';
import 'package:test/test.dart';

import '../support/map_save.dart';

Future<Object?> _asFuture(Object? value) {
  if (value is Future<Object?>) return value;
  fail('Expected Future<Object?>, got $value');
}

class _SyncEvent extends BaseEvent<void> {
  _SyncEvent(
    this._action, {
    super.token,
    this.key,
    this.policy,
    this.eventPriority = 0,
    this.eventRetryPolicy,
    this.eventTimeout,
  });

  final FutureOr<Object?> Function(EventManager<void> manager) _action;
  final Object? key;
  final KeyConflictPolicy? policy;
  final int eventPriority;
  final RetryPolicy? eventRetryPolicy;
  final Duration? eventTimeout;

  @override
  Object? get concurrencyKey => key;

  @override
  KeyConflictPolicy? get conflictPolicy => policy;

  @override
  int get priority => eventPriority;

  @override
  RetryPolicy? get retryPolicy => eventRetryPolicy;

  @override
  Duration? get timeout => eventTimeout;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => _action(manager);
}

class _CloneableFailEvent extends BaseEvent<void> {
  _CloneableFailEvent(
    this.key,
    this._onRun, {
    this.cloneCount,
  });

  final Object key;
  final FutureOr<Object?> Function() _onRun;
  final List<int>? cloneCount;

  @override
  Object? get concurrencyKey => key;

  @override
  BaseEvent<void> cloneForRetry() {
    cloneCount?.add(1);
    return _CloneableFailEvent(key, _onRun, cloneCount: cloneCount);
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => _onRun();
}

class _CounterUndoEvent extends UndoableEvent<void> {
  _CounterUndoEvent(this.counter, this.delta, {this.mergeable = false});

  final List<int> counter;
  final int delta;
  final bool mergeable;
  late int _before;

  @override
  void captureState(EventManager<void> manager) {
    _before = counter[0];
  }

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    counter[0] += delta;
    return counter[0];
  }

  @override
  FutureOr<void> undo(EventManager<void> manager) {
    counter[0] = _before;
  }

  @override
  bool canMergeWith(UndoableEvent<void> other) =>
      mergeable && other is _CounterUndoEvent && other.mergeable;

  @override
  UndoableEvent<void>? mergeWith(UndoableEvent<void> other) {
    if (other is! _CounterUndoEvent) return null;
    final merged = _CounterUndoEvent(
      counter,
      delta + other.delta,
      mergeable: true,
    ).._before = _before;
    return merged;
  }
}

class _CellSave extends MapSave<void> {
  _CellSave({
    required Map<Object?, Object?> store,
    required this.cellKey,
    required Object? newValue,
    required this.onCommit,
    super.token,
    this.eventRetryPolicy,
    this.eventTimeout,
    this.eventKeepsFailure = false,
    this.onConfirmCallback,
    this.onFailedCallback,
    this.throwInShow = false,
    this.cloneOnRetry = false,
    List<Object?>? shown,
  }) : shown = shown ?? [],
       super(store, cellKey ?? '_keyless', newValue);

  final Object? cellKey;
  final FutureOr<Object?> Function(EventManager<void> manager) onCommit;
  final RetryPolicy? eventRetryPolicy;
  final Duration? eventTimeout;
  final bool eventKeepsFailure;
  final void Function(Object? result)? onConfirmCallback;
  final void Function(BaseError error)? onFailedCallback;
  final bool throwInShow;
  final bool cloneOnRetry;

  /// The values of the cell that were put on screen.
  final List<Object?> shown;

  @override
  Object? get concurrencyKey => cellKey;

  @override
  RetryPolicy? get retryPolicy => eventRetryPolicy;

  @override
  Duration? get timeout => eventTimeout;

  @override
  bool get keepsFailure => eventKeepsFailure;

  @override
  BaseEvent<void> cloneForRetry() => cloneOnRetry
      ? _CellSave(
          store: store,
          cellKey: cellKey,
          newValue: value,
          onCommit: onCommit,
          eventRetryPolicy: eventRetryPolicy,
          onConfirmCallback: onConfirmCallback,
          onFailedCallback: onFailedCallback,
          cloneOnRetry: cloneOnRetry,
          shown: shown,
        )
      : super.cloneForRetry();

  @override
  void show(Map<Object?, Object?> values) {
    if (throwInShow && values.containsValue(value)) {
      throw StateError('show failed');
    }
    shown.addAll(values.values);
    super.show(values);
  }

  @override
  FutureOr<Object?> commit(
    EventManager<void> manager,
    OptimisticWrite<Object?, Object?> write,
  ) => onCommit(manager);

  @override
  void onConfirmed(EventManager<void> manager, Object? result) =>
      onConfirmCallback?.call(result);

  @override
  void onFailed(EventManager<void> manager, BaseError error) =>
      onFailedCallback?.call(error);
}

class _PlainSave extends MapSave<void> {
  _PlainSave(this._commit) : super({}, 'key', 'value');

  final FutureOr<Object?> Function() _commit;

  @override
  FutureOr<Object?> commit(
    EventManager<void> manager,
    OptimisticWrite<Object?, Object?> write,
  ) => _commit();
}

class _BareKeyedWork implements EventQueueWork, EventQueueKeyedWork {
  _BareKeyedWork({
    required this.onExecute,
    this.concurrencyKey,
  });

  final FutureOr<Object?> Function() onExecute;

  @override
  final Object? concurrencyKey;

  @override
  int get priority => 0;

  @override
  bool isPaused = false;

  bool queued = false;
  bool cancelled = false;

  @override
  void setQueued({required bool value}) => queued = value;

  @override
  FutureOr<Object?> execute() => onExecute();

  @override
  void cancelQueued(Object? reason) => cancelled = true;
}

class _PauseTriggerWork extends _BareKeyedWork {
  _PauseTriggerWork({required this.onIsPaused}) : super(onExecute: () => null);

  final bool Function() onIsPaused;

  @override
  bool get isPaused => onIsPaused();
}

void main() {
  group('Keyed ExecutionMode', () {
    test('equality, hashCode, toString, factory, and assertions', () {
      // Non-const instances exercise full field-by-field operator ==.
      // Non-const required to bypass const canonicalization.
      // ignore: prefer_const_constructors
      final a = Keyed(
        maxConcurrency: 4,
        defaultConflict: KeyConflictPolicy.supersede,
        allowKeylessSyncBypass: false,
      );
      // Non-const required to bypass const canonicalization.
      // ignore: prefer_const_constructors
      final b = Keyed(
        maxConcurrency: 4,
        defaultConflict: KeyConflictPolicy.supersede,
        allowKeylessSyncBypass: false,
      );
      const factoryA = ExecutionMode.keyed(
        maxConcurrency: 4,
        defaultConflict: KeyConflictPolicy.supersede,
        allowKeylessSyncBypass: false,
      );
      const c = Keyed(maxConcurrency: 2);

      expect(a, equals(b));
      expect(a, equals(factoryA));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
      expect(
        a.toString(),
        'Keyed(maxConcurrency: 4, defaultConflict: KeyConflictPolicy.supersede,'
        ' allowKeylessSyncBypass: false)',
      );
      expect(() => Keyed(maxConcurrency: 0), throwsA(isA<AssertionError>()));
      expect(() => Keyed(maxConcurrency: -1), throwsA(isA<AssertionError>()));
    });

    test(
      'distinct keys run concurrently up to maxConcurrency with priority',
      () async {
        final manager = EventManager<void>(
          mode: const Keyed(maxConcurrency: 3),
        );
        addTearDown(manager.disposeAsync);

        final completers = <String, Completer<Object?>>{};
        addTearDown(() {
          for (final c in completers.values) {
            if (!c.isCompleted) c.complete('cleanup');
          }
        });
        final startedOrder = <String>[];
        var active = 0;
        var peakActive = 0;

        final futures = <Future<Object?>>[];
        for (var i = 0; i < 6; i++) {
          final key = 'k$i';
          final c = Completer<Object?>();
          completers[key] = c;
          // Keys k3..k5 are queued initially; give k5 highest priority.
          final priority = i == 5 ? 10 : 0;
          futures.add(
            _asFuture(
              manager.enqueue(
                _SyncEvent(
                  (_) async {
                    startedOrder.add(key);
                    active++;
                    if (active > peakActive) peakActive = active;
                    try {
                      return await c.future;
                    } finally {
                      active--;
                    }
                  },
                  key: key,
                  eventPriority: priority,
                ),
              ),
            ),
          );
        }

        expect(startedOrder, ['k0', 'k1', 'k2']);
        expect(peakActive, 3);

        // Complete k1 -> wait for k1 to settle and next turn -> k5 (priority
        // 10) must start next!
        completers['k1']!.complete('done-k1');
        expect(await futures[1], 'done-k1');
        await Future<void>.delayed(Duration.zero);
        expect(startedOrder, ['k0', 'k1', 'k2', 'k5']);

        for (final entry in completers.entries) {
          if (!entry.value.isCompleted) {
            entry.value.complete('done-${entry.key}');
          }
        }
        final results = await Future.wait(futures);
        expect(results, [
          'done-k0',
          'done-k1',
          'done-k2',
          'done-k3',
          'done-k4',
          'done-k5',
        ]);
        expect(peakActive, 3);
      },
    );

    test(
      'unlimited Keyed concurrency starts all distinct keys immediately',
      () async {
        final manager = EventManager<void>(mode: const Keyed());
        addTearDown(manager.disposeAsync);

        final completers = List.generate(10, (_) => Completer<Object?>());
        final started = <int>[];
        final futures = <Future<Object?>>[];

        for (var i = 0; i < 10; i++) {
          futures.add(
            _asFuture(
              manager.enqueue(
                _SyncEvent(
                  (_) {
                    started.add(i);
                    return completers[i].future;
                  },
                  key: ('row', i),
                ),
              ),
            ),
          );
        }

        expect(started, hasLength(10));
        for (var i = 0; i < 10; i++) {
          completers[i].complete(i);
        }
        expect(await Future.wait(futures), List.generate(10, (i) => i));
      },
    );

    test(
      'KeyConflictPolicy.queue serializes same key FIFO while others run',
      () async {
        final manager = EventManager<void>(mode: const Keyed());
        addTearDown(manager.disposeAsync);

        final log = <String>[];
        final c1 = Completer<Object?>();
        final c2 = Completer<Object?>();
        final cOther = Completer<Object?>();

        final f1 = _asFuture(
          manager.enqueue(
            _SyncEvent(
              (_) async {
                log.add('a1-start');
                final v = await c1.future;
                log.add('a1-end');
                return v;
              },
              key: 'A',
            ),
          ),
        );
        final f2 = _asFuture(
          manager.enqueue(
            _SyncEvent(
              (_) async {
                log.add('a2-start');
                final v = await c2.future;
                log.add('a2-end');
                return v;
              },
              key: 'A',
            ),
          ),
        );
        final fOther = _asFuture(
          manager.enqueue(
            _SyncEvent(
              (_) async {
                log.add('b-start');
                final v = await cOther.future;
                log.add('b-end');
                return v;
              },
              key: 'B',
            ),
          ),
        );

        // a1 and b both started immediately; a2 waits for a1.
        expect(log, ['a1-start', 'b-start']);
        // Status of key A remains running (not overwritten to queued by a2).
        expect(
          manager.operations.statusOf('A').status,
          OperationStatus.running,
        );

        cOther.complete('B');
        expect(await fOther, 'B');
        expect(log, ['a1-start', 'b-start', 'b-end']);

        c1.complete('A1');
        expect(await f1, 'A1');
        await Future<void>.delayed(Duration.zero);
        expect(log, ['a1-start', 'b-start', 'b-end', 'a1-end', 'a2-start']);

        c2.complete('A2');
        expect(await f2, 'A2');
        expect(manager.operations.statusOf('A').status, OperationStatus.idle);
      },
    );

    test(
      'KeyConflictPolicy.supersede cancels active & queued events and runs '
      'latest immediately even with maxConcurrency: 1',
      () async {
        final manager = EventManager<void>(
          mode: const Keyed(
            maxConcurrency: 1,
            defaultConflict: KeyConflictPolicy.supersede,
          ),
        );
        addTearDown(manager.disposeAsync);

        final token1 = EventToken();
        final token2 = EventToken();
        final sharedToken = EventToken();
        final c1 = Completer<Object?>();
        final c3 = Completer<Object?>();
        var e1Done = false;
        var e1Error = false;

        final e1 = _SyncEvent(
          (_) => c1.future,
          key: 'cell-1',
          token: token1,
        );
        final e2Queued = _SyncEvent(
          (_) => 'should-not-run',
          key: 'cell-1',
          policy: KeyConflictPolicy.queue,
          token: token2,
        );
        final e3 = _SyncEvent(
          (_) => c3.future,
          key: 'cell-1',
          token: sharedToken,
        );

        final f1 = _asFuture(
          manager.enqueue(
            e1,
            onDone: (_, _) => e1Done = true,
            onError: (_) => e1Error = true,
          ),
        );
        final f2 = _asFuture(manager.enqueue(e2Queued));

        // Enqueue e3 with supersede -> cancels e2Queued AND active e1,
        // releases slot immediately, and starts e3 despite maxConcurrency: 1!
        final f3 = _asFuture(manager.enqueue(e3));

        expect(token1.isCancelled, isTrue);
        expect(token2.isCancelled, isTrue);
        expect(sharedToken.isCancelled, isFalse);
        expect(await f1, isNull);
        expect(await f2, isNull);
        expect(
          manager.operations.statusOf('cell-1').status,
          OperationStatus.running,
        );
        expect(manager.operations.statusOf('cell-1').event, same(e3));

        // Stale e1 completing with an error must NOT affect e3 or tracker.
        c1.completeError(StateError('stale network error'));
        await Future<void>.delayed(Duration.zero);
        expect(e1Done, isFalse);
        expect(e1Error, isFalse);
        expect(
          manager.operations.statusOf('cell-1').status,
          OperationStatus.running,
        );

        // Superseding again with the SAME token must NOT cancel that token.
        final e4 = _SyncEvent(
          (_) => 'final-sync',
          key: 'cell-1',
          token: sharedToken,
        );
        final r4 = manager.enqueue(e4);
        expect(sharedToken.isCancelled, isFalse);
        expect(r4, isNot(isA<Future<Object?>>()));
        expect(r4, 'final-sync');

        c3.complete('stale-c3');
        expect(await f3, isNull);
        expect(
          manager.operations.statusOf('cell-1').status,
          OperationStatus.idle,
        );
      },
    );

    test(
      'KeyConflictPolicy.drop ignores active and queued duplicates',
      () async {
        final manager = EventManager<void>(
          mode: const Keyed(defaultConflict: KeyConflictPolicy.drop),
        );
        addTearDown(manager.disposeAsync);

        final c1 = Completer<Object?>();
        var droppedRan = false;
        var droppedError = false;

        final f1 = _asFuture(
          manager.enqueue(_SyncEvent((_) => c1.future, key: 'k')),
        );

        // Active conflict is dropped immediately (both no-onDone & onDone).
        final r2 = manager.enqueue(
          _SyncEvent((_) => droppedRan = true, key: 'k'),
          onError: (_) => droppedError = true,
        );
        final r3 = manager.enqueue(
          _SyncEvent((_) => droppedRan = true, key: 'k'),
          onDone: (_, _) => droppedRan = true,
          onError: (_) => droppedError = true,
        );
        expect(r2, isNull);
        expect(r3, isNull);
        expect(droppedRan, isFalse);
        expect(droppedError, isFalse);

        // Also verify drop detects a key that is only queued (paused manager).
        manager.pauseEvents();
        final fQueued = _asFuture(
          manager.enqueue(_SyncEvent((_) => 'q', key: 'k-queued')),
        );
        final rDroppedQueued = manager.enqueue(
          _SyncEvent((_) => droppedRan = true, key: 'k-queued'),
        );
        expect(rDroppedQueued, isNull);
        expect(droppedRan, isFalse);

        manager.resumeEvents();
        expect(await fQueued, 'q');
        c1.complete('ok');
        expect(await f1, 'ok');
      },
    );

    test(
      'keyless sync bypass runs 0-Future while keyed async events saturate '
      'maxConcurrency',
      () async {
        final logger = EventLogger<void>();
        final undo = UndoRedoManager<void>();
        final manager = EventManager<void>(
          mode: const Keyed(maxConcurrency: 2),
          undoManager: undo,
        );
        addTearDown(() async {
          await manager.disposeAsync();
          undo.dispose();
          logger.dispose();
        });

        // Saturate maxConcurrency with 5 keyed async events (2 running,
        // 3 queued).
        final completers = List.generate(5, (_) => Completer<Object?>());
        addTearDown(() {
          for (final c in completers) {
            if (!c.isCompleted) c.complete('cleanup');
          }
        });
        final keyedFutures = <Future<Object?>>[];
        for (var i = 0; i < 5; i++) {
          keyedFutures.add(
            _asFuture(
              manager.enqueue(
                _SyncEvent((_) => completers[i].future, key: 'save-$i'),
              ),
            ),
          );
        }

        // 1. Plain keyless sync event -> 0 Futures, 0 microtasks!
        final r1 = manager.enqueue(_SyncEvent((_) => 'selected'));
        expect(r1, isNot(isA<Future<Object?>>()));
        expect(r1, 'selected');

        // 2. Keyless sync event with onDone -> 0 Futures!
        Object? doneData;
        final r2 = manager.enqueue(
          _SyncEvent((_) => 'sorted'),
          onDone: (_, data) => doneData = data,
        );
        expect(r2, isNot(isA<Future<Object?>>()));
        expect(r2, 'sorted');
        expect(doneData, 'sorted');

        // 3. Keyless sync event with active EventLogger -> 0 Futures!
        manager.logger = logger;
        final r3 = manager.enqueue(_SyncEvent((_) => 'logged'));
        expect(r3, isNot(isA<Future<Object?>>()));
        expect(r3, 'logged');
        manager.logger = null;

        // 4. Keyless sync UndoableEvent with UndoRedoManager -> 0 Futures +
        // recording & merging while keyed async work is active!
        final counter = <int>[0];
        final u1 = manager.enqueue(
          _CounterUndoEvent(counter, 5, mergeable: true),
        );
        final u2 = manager.enqueue(
          _CounterUndoEvent(counter, 3, mergeable: true),
        );
        expect(u1, isNot(isA<Future<Object?>>()));
        expect(u2, isNot(isA<Future<Object?>>()));
        expect(counter[0], 8);
        expect(undo.undoCount, 1); // merged!

        // 5. Keyless async event serializes subsequent keyless events by
        // priority while still letting distinct keyed events run in parallel.
        final keylessOrder = <String>[];
        final keylessC = Completer<Object?>();
        final kf = _asFuture(
          manager.enqueue(
            _SyncEvent((_) async {
              keylessOrder.add('gate-start');
              final value = await keylessC.future;
              keylessOrder.add('gate-end');
              return value;
            }),
          ),
        );
        final kfLow = _asFuture(
          manager.enqueue(
            _SyncEvent((_) {
              keylessOrder.add('low');
              return 'low';
            }),
          ),
        );
        final kfHigh = _asFuture(
          manager.enqueue(
            _SyncEvent(
              (_) {
                keylessOrder.add('high');
                return 'high';
              },
              eventPriority: 10,
            ),
          ),
        );
        expect(keylessOrder, ['gate-start']);
        keylessC.complete('keyless-async');
        expect(await kf, 'keyless-async');
        expect(await kfHigh, 'high');
        expect(await kfLow, 'low');
        expect(keylessOrder, ['gate-start', 'gate-end', 'high', 'low']);

        // Promoted fast-async keyless event (with onDone) also frees keyless
        // lane.
        final promotedC = Completer<Object?>();
        final pf = _asFuture(
          manager.enqueue(
            _SyncEvent((_) => promotedC.future),
            onDone: (_, _) {},
          ),
        );
        promotedC.complete('promoted-async');
        expect(await pf, 'promoted-async');

        // Sync bypass works again immediately!
        final rAfter = manager.enqueue(_SyncEvent((_) => 'still-sync'));
        expect(rAfter, isNot(isA<Future<Object?>>()));
        expect(rAfter, 'still-sync');

        for (var i = 0; i < 5; i++) {
          completers[i].complete('saved-$i');
        }
        await Future.wait(keyedFutures);

        // Once idle, undo/redo restores the merged UndoableEvent cleanly.
        await undo.undo(manager);
        expect(counter[0], 0);
        await undo.redo(manager);
        expect(counter[0], 8);
      },
    );

    test('sync UndoableEvent without undoManager runs 0-Future fast sync', () {
      final manager = EventManager<void>();
      addTearDown(manager.dispose);

      final counter = <int>[10];
      final res = manager.enqueue(_CounterUndoEvent(counter, 5));
      expect(res, isNot(isA<Future<Object?>>()));
      expect(res, 15);
      expect(counter[0], 15);

      // Also cover fast logged and fast onDone paths with UndoableEvent.
      final logger = EventLogger<void>();
      addTearDown(logger.dispose);
      manager.logger = logger;
      expect(manager.enqueue(_CounterUndoEvent(counter, 2)), 17);
      manager.logger = null;

      Object? doneValue;
      expect(
        manager.enqueue(
          _CounterUndoEvent(counter, 3),
          onDone: (_, data) => doneValue = data,
        ),
        20,
      );
      expect(doneValue, 20);
    });

    test(
      'allowKeylessSyncBypass: false queues keyless work behind keyed load',
      () async {
        final manager = EventManager<void>(
          mode: const Keyed(
            maxConcurrency: 1,
            allowKeylessSyncBypass: false,
          ),
        );
        addTearDown(manager.disposeAsync);

        final keyedCompleter = Completer<Object?>();
        final fk = _asFuture(
          manager.enqueue(_SyncEvent((_) => keyedCompleter.future, key: 'k1')),
        );

        var keylessRan = false;
        final fKeyless = _asFuture(
          manager.enqueue(
            _SyncEvent((_) {
              keylessRan = true;
              return 'after-keyed';
            }),
          ),
        );
        expect(keylessRan, isFalse);

        keyedCompleter.complete('done');
        expect(await fk, 'done');
        expect(await fKeyless, 'after-keyed');
        expect(keylessRan, isTrue);
      },
    );

    test(
      'Keyed queue overflow dropOldest and clearEvents update counts cleanly',
      () async {
        final manager = EventManager<void>(
          mode: const Keyed(maxConcurrency: 1, allowKeylessSyncBypass: false),
          maxQueueSize: 2,
          overflowPolicy: OverflowPolicy.dropOldest,
        );
        addTearDown(manager.disposeAsync);

        final blocker = Completer<Object?>();
        final fb = _asFuture(
          manager.enqueue(_SyncEvent((_) => blocker.future, key: 'blocker')),
        );

        final f1 = _asFuture(manager.enqueue(_SyncEvent((_) => 'kless-1')));
        final f2 = _asFuture(manager.enqueue(_SyncEvent((_) => 'kless-2')));
        // Drops oldest (kless-1) from queue.
        final f3 = _asFuture(manager.enqueue(_SyncEvent((_) => 'kless-3')));

        expect(await f1, isNull);
        manager.clearEvents('reset');
        expect(await f2, isNull);
        expect(await f3, isNull);

        blocker.complete('ok');
        expect(await fb, 'ok');
      },
    );

    test('EventQueuePump Keyed mode with non-self-settling work', () async {
      final pump = EventQueuePump<_BareKeyedWork>(
        mode: const Keyed(maxConcurrency: 3),
      );
      final c1 = Completer<Object?>();
      final c2 = Completer<Object?>();
      final wKeyedSync = _BareKeyedWork(
        concurrencyKey: 'ks',
        onExecute: () => 'sync',
      );
      final wKeylessSync = _BareKeyedWork(onExecute: () => 'keyless-sync');
      final wKeyedAsync = _BareKeyedWork(
        concurrencyKey: 'ka',
        onExecute: () => c1.future,
      );
      final wKeylessAsync = _BareKeyedWork(onExecute: () => c2.future);

      pump
        ..add(wKeyedSync)
        ..add(wKeylessSync)
        ..add(wKeyedAsync)
        ..add(wKeylessAsync)
        ..processQueue();

      expect(pump.activeForKey('ka'), same(wKeyedAsync));
      expect(pump.hasKey('ka'), isTrue);
      expect(pump.hasKey('missing'), isFalse);

      // Add a second queued item for 'ka' and remove via removeQueuedForKey.
      final wKeyedQueued = _BareKeyedWork(
        concurrencyKey: 'ka',
        onExecute: () => 'queued',
      );
      pump.add(wKeyedQueued);
      expect(pump.removeQueuedForKey('missing'), isEmpty);
      final removed = pump.removeQueuedForKey('ka');
      expect(removed, [same(wKeyedQueued)]);
      expect(wKeyedQueued.queued, isFalse);

      // Test remove() and removeOldest() without insertion-order tracking.
      final wRemoved = _BareKeyedWork(onExecute: () => 'rm');
      final wOldest = _BareKeyedWork(onExecute: () => 'oldest');
      pump
        ..add(wRemoved)
        ..add(wOldest);
      expect(pump.remove(wRemoved), isTrue);
      expect(pump.removeOldest(), same(wOldest));

      // Exercise _areRemainingPaused / _isWorkBlocked on busy key, active
      // keyless lane, and paused work.
      var pauseTriggered = false;
      final wBusyKey = _BareKeyedWork(
        concurrencyKey: 'ka',
        onExecute: () => 'busy',
      );
      final wBlockedKeyless = _BareKeyedWork(onExecute: () => 'blocked');
      final wPauseBreak = _PauseTriggerWork(
        onIsPaused: () {
          if (!pauseTriggered) {
            pauseTriggered = true;
            pump.pauseEvents();
          }
          return true;
        },
      );
      pump
        ..add(wBusyKey)
        ..add(wBlockedKeyless)
        ..add(wPauseBreak)
        ..processQueue();
      expect(pump.removeQueuedForKey('ka'), [same(wBusyKey)]);
      expect(pump.remove(wBlockedKeyless), isTrue);
      expect(pump.remove(wPauseBreak), isTrue);
      pump.resumeEvents();

      // Test synchronous throw inside Keyed pump execute() releases slot.
      final wThrow = _BareKeyedWork(
        concurrencyKey: 'kt',
        onExecute: () => throw StateError('sync-boom'),
      );
      final pumpThrow = EventQueuePump<_BareKeyedWork>(
        mode: const Keyed(maxConcurrency: 2),
      )..add(wThrow);
      expect(pumpThrow.processQueue, throwsStateError);
      expect(pumpThrow.activeForKey('kt'), isNull);
      pumpThrow.close();

      c1.complete('a');
      c2.complete('b');
      await pump.whenIdle;
      expect(pump.activeForKey('ka'), isNull);
      pump.close();
    });
  });

  group('OperationTracker', () {
    test('OperationSnapshot equality, hashCode, toString, and flags', () {
      // Non-const required to bypass const canonicalization.
      // ignore: prefer_const_constructors
      final idle = OperationSnapshot.idle('k1');
      // Non-const required to bypass const canonicalization.
      // ignore: prefer_const_constructors
      final idle2 = OperationSnapshot(key: 'k1');
      final err = BaseError(
        asyncError: AsyncError(StateError('boom'), StackTrace.empty),
      );
      final failed = OperationSnapshot(
        key: 'k1',
        status: OperationStatus.failed,
        attempt: 2,
        error: err,
      );
      const retrying = OperationSnapshot(
        key: 'k1',
        status: OperationStatus.retrying,
        attempt: 1,
      );

      expect(idle, equals(idle2));
      expect(idle.hashCode, equals(idle2.hashCode));
      expect(idle.isBusy, isFalse);
      expect(idle.hasError, isFalse);
      expect(failed.isBusy, isFalse);
      expect(failed.hasError, isTrue);
      expect(retrying.isBusy, isTrue);
      expect(retrying.hasError, isFalse);
      expect(failed.toString(), contains('OperationStatus.failed'));
    });

    test(
      'scoped key listeners isolate notifications from other keys',
      () async {
        final manager = EventManager<void>(mode: const Keyed());
        addTearDown(manager.disposeAsync);

        final ops = manager.operations;
        final aStatuses = <OperationStatus>[];
        var bNotifications = 0;
        var globalNotifications = 0;

        void onA() => aStatuses.add(ops.statusOf('A').status);
        void onB() => bNotifications++;
        void onGlobal() => globalNotifications++;

        ops
          ..addKeyListener('A', onA)
          ..addKeyListener('B', onB)
          ..addListener(onGlobal);

        final c = Completer<Object?>();
        final f = _asFuture(
          manager.enqueue(_SyncEvent((_) => c.future, key: 'A')),
        );

        expect(ops.isKeyBusy('A'), isTrue);
        expect(ops.isKeyBusy('B'), isFalse);
        expect(ops.hasActive, isTrue);
        expect(ops.activeKeys, {'A'});
        expect(bNotifications, 0);
        expect(aStatuses, [OperationStatus.queued, OperationStatus.running]);
        expect(globalNotifications, 2);

        c.complete('ok');
        await f;

        expect(ops.statusOf('A').status, OperationStatus.idle);
        expect(ops.hasActive, isFalse);
        expect(ops.activeKeys, isEmpty);
        expect(bNotifications, 0);
        expect(aStatuses, [
          OperationStatus.queued,
          OperationStatus.running,
          OperationStatus.idle,
        ]);

        ops
          ..removeKeyListener('A', onA)
          ..removeListener(onGlobal)
          ..removeKeyListener('B', onB);

        // No further notifications after removal.
        final countBefore = aStatuses.length;
        final globalBefore = globalNotifications;
        expect(manager.enqueue(_SyncEvent((_) => 'sync', key: 'A')), 'sync');
        expect(aStatuses.length, countBefore);
        expect(globalNotifications, globalBefore);
      },
    );

    for (final policy in [OverflowPolicy.dropNewest, OverflowPolicy.error]) {
      test('a retry that finds the queue full leaves the failure, '
          '${policy.name}', () async {
        final manager = EventManager<void>(
          mode: const Keyed(),
          maxQueueSize: 1,
          overflowPolicy: policy,
        );
        addTearDown(manager.disposeAsync);
        final ops = manager.operations;
        var isOnline = false;
        await manager.enqueue(
          _CloneableFailEvent(
            'k',
            () => isOnline ? 'ok' : throw StateError('offline'),
          ),
          onError: (_) {},
        );
        final failure = ops.statusOf('k');
        expect(failure.status, OperationStatus.failed);
        final seen = <OperationStatus>[];
        ops.addKeyListener('k', () => seen.add(ops.statusOf('k').status));

        manager.pauseEvents();
        final waiting = manager.enqueue(_SyncEvent((_) => 1, key: 'other'));
        if (policy == OverflowPolicy.error) {
          expect(() => ops.retryKey('k'), throwsA(isA<QueueOverflowError>()));
        } else {
          expect(ops.retryKey('k'), isNull);
        }
        expect(ops.statusOf('k'), failure);
        expect(seen, isEmpty);

        isOnline = true;
        manager.resumeEvents();
        await waiting;
        await ops.retryAllFailed();
        expect(ops.statusOf('k').status, OperationStatus.idle);
      });
    }

    test(
      'tracks retrying -> failed, retryKey, retryAllFailed, and dismissKey',
      () async {
        final manager = EventManager<void>(mode: const Keyed());
        addTearDown(manager.disposeAsync);

        final ops = manager.operations;
        final observed = <OperationSnapshot>[];
        ops.addKeyListener('k1', () => observed.add(ops.statusOf('k1')));

        var shouldFail = true;
        final cloneCounts = <int>[];
        final e1 = _SyncEvent(
          (_) async {
            if (shouldFail) throw StateError('network down');
            return 'recovered-1';
          },
          key: 'k1',
          eventRetryPolicy: const RetryPolicy(
            maxAttempts: 2,
            backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
          ),
        );

        // Enqueue a second event for k1 with onDone while k1 is retrying to
        // cover retrying-status preservation and _addEventGeneral immediate
        // start in Keyed mode.
        var queuedWhileRetryingRan = false;
        var e1RetryQueued = false;
        ops.addKeyListener('k1', () {
          if (!e1RetryQueued &&
              ops.statusOf('k1').status == OperationStatus.retrying) {
            e1RetryQueued = true;
            unawaited(
              Future<Object?>.value(
                manager.enqueue(
                  _SyncEvent(
                    (_) {
                      queuedWhileRetryingRan = true;
                      return 'after-retry';
                    },
                    key: 'k1',
                  ),
                ),
              ),
            );
          }
        });

        BaseError? capturedErr;
        await manager.enqueue(e1, onError: (e) => capturedErr = e);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(queuedWhileRetryingRan, isTrue);

        // Also test _addEventGeneral (with onDone) while another key is active,
        // and default BaseEvent.cloneForRetry() via retryKey.
        final holdC = Completer<Object?>();
        final holdF = _asFuture(
          manager.enqueue(_SyncEvent((_) => holdC.future, key: 'hold')),
        );
        Object? parallelDone;
        final parallelRes = manager.enqueue(
          _SyncEvent((_) => 'parallel-sync', key: 'other'),
          onDone: (_, data) => parallelDone = data,
        );
        expect(parallelRes, 'parallel-sync');
        expect(parallelDone, 'parallel-sync');
        holdC.complete('done');
        await holdF;

        var defaultFailOnce = true;
        await manager.enqueue(
          _SyncEvent(
            (_) {
              if (defaultFailOnce) {
                defaultFailOnce = false;
                throw StateError('fail-once');
              }
              return 'default-retried';
            },
            key: 'default-clone',
          ),
        );
        expect(ops.hasErrorFor('default-clone'), isTrue);
        expect(ops.retryKey('default-clone'), 'default-retried');

        // Re-run a standalone failing k1 event to verify failedOperations &
        // dismissKey cleanly.
        final eFail = _SyncEvent(
          (_) async => throw StateError('network down'),
          key: 'k-fail',
          eventRetryPolicy: const RetryPolicy(
            maxAttempts: 2,
            backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
          ),
        );
        await manager.enqueue(eFail, onError: (e) => capturedErr = e);

        expect(capturedErr, isNotNull);
        expect(ops.hasFailed, isTrue);
        expect(ops.hasErrorFor('k-fail'), isTrue);
        expect(ops.failedOperations, hasLength(1));
        expect(ops.statusOf('k-fail').status, OperationStatus.failed);
        // 1 initial attempt + 2 retries = 3 total attempts.
        expect(ops.statusOf('k-fail').attempt, 3);
        expect(ops.statusOf('k-fail').error, same(capturedErr));
        expect(
          observed.map((s) => s.status),
          containsAllInOrder([
            OperationStatus.queued,
            OperationStatus.running,
            OperationStatus.retrying,
            OperationStatus.running,
            OperationStatus.failed,
          ]),
        );

        // Verify dismissKey clears failure and returns false on second call.
        expect(ops.dismissKey('k-fail'), isTrue);
        expect(ops.dismissKey('k-fail'), isFalse);
        expect(ops.hasFailed, isFalse);
        expect(ops.statusOf('k-fail').status, OperationStatus.idle);

        // Trigger two failures and test retryKey + retryAllFailed +
        // cloneForRetry.
        var failK2 = true;
        var failK3 = true;
        await manager.enqueue(
          _CloneableFailEvent(
            'k2',
            () async {
              if (failK2) throw StateError('fail-k2');
              return 'ok-k2';
            },
            cloneCount: cloneCounts,
          ),
        );
        await manager.enqueue(
          _CloneableFailEvent(
            'k3',
            () {
              if (failK3) throw StateError('fail-k3');
              return 'ok-k3';
            },
          ),
        );
        expect(ops.failedOperations, hasLength(2));
        expect(ops.retryKey('missing'), isNull);

        // Retry all failed keys (one async, one sync).
        failK2 = false;
        failK3 = false;
        await ops.retryAllFailed();
        expect(cloneCounts, hasLength(1));
        expect(ops.hasFailed, isFalse);
        expect(ops.statusOf('k2').status, OperationStatus.idle);
        expect(ops.statusOf('k3').status, OperationStatus.idle);

        // Also verify BaseError.onRetry uses cloneForRetry().
        shouldFail = false;
        BaseError? errForRetry;
        await manager.enqueue(
          _CloneableFailEvent(
            'k4',
            () {
              if (!shouldFail) {
                shouldFail = true;
                throw StateError('once');
              }
              return 'retried-via-error';
            },
            cloneCount: cloneCounts,
          ),
          onError: (e) => errForRetry = e,
        );
        expect(errForRetry?.onRetry, isNotNull);
        expect(await errForRetry!.onRetry!(), 'retried-via-error');
        expect(cloneCounts, hasLength(2));
      },
    );

    test(
      'cancelKey cancels active and queued work in Keyed and Sequential',
      () async {
        final manager = EventManager<void>(mode: const Keyed());
        addTearDown(manager.disposeAsync);

        final ops = manager.operations;
        expect(ops.cancelKey('missing'), isFalse);

        final token1 = EventToken();
        final token2 = EventToken();
        final c1 = Completer<Object?>();
        final f1 = _asFuture(
          manager.enqueue(
            _SyncEvent((_) => c1.future, key: 'row-1', token: token1),
          ),
        );
        final f2 = _asFuture(
          manager.enqueue(
            _SyncEvent((_) => 'never', key: 'row-1', token: token2),
          ),
        );

        expect(ops.cancelKey('row-1', reason: 'user aborted'), isTrue);
        expect(token1.isCancelled, isTrue);
        expect(token2.isCancelled, isTrue);
        expect(await f1, isNull);
        expect(await f2, isNull);
        expect(ops.statusOf('row-1').status, OperationStatus.idle);
        c1.complete('late');

        // Direct event.cancel() also clears OperationTracker back to idle.
        final cDirect = Completer<Object?>();
        final directEvent = _SyncEvent((_) => cDirect.future, key: 'row-2');
        final fDirect = _asFuture(manager.enqueue(directEvent));
        expect(ops.isKeyBusy('row-2'), isTrue);
        directEvent.cancel(reason: 'direct');
        expect(await fDirect, isNull);
        expect(ops.statusOf('row-2').status, OperationStatus.idle);
        cDirect.complete('late');

        // cancelKey also works in Sequential mode via tracker owners.
        final seqManager = EventManager<void>();
        addTearDown(seqManager.disposeAsync);
        final seqC = Completer<Object?>();
        final seqF = _asFuture(
          seqManager.enqueue(_SyncEvent((_) => seqC.future, key: 'seq-k')),
        );
        expect(seqManager.operations.cancelKey('seq-k'), isTrue);
        expect(await seqF, isNull);
        expect(
          seqManager.operations.statusOf('seq-k').status,
          OperationStatus.idle,
        );
        seqC.complete('late');
      },
    );

    test('an operation that is canceled as it starts does nothing', () async {
      final manager = EventManager<void>(mode: const Keyed());
      addTearDown(manager.disposeAsync);
      final operations = manager.operations;
      var runs = 0;
      final event = _SyncEvent((_) => ++runs, key: 'k');
      operations.addKeyListener('k', () {
        if (operations.statusOf('k').status == OperationStatus.running) {
          event.cancel();
        }
      });
      await manager.enqueue(event);
      expect(runs, 0);
      expect(event.state, isA<EventCancel>());
      expect(operations.statusOf('k').status, OperationStatus.idle);
    });

    test('an operation can be canceled as it waits to try again', () async {
      final manager = EventManager<void>(mode: const Keyed());
      addTearDown(manager.disposeAsync);
      final operations = manager.operations;
      var runs = 0;
      final event = _SyncEvent(
        (_) => throw StateError('Attempt ${++runs}'),
        key: 'k',
        eventRetryPolicy: const RetryPolicy(
          maxAttempts: 2,
          backoff: RetryBackoff.constant(Duration.zero),
        ),
      );
      final heard = <OperationStatus>[];
      operations.addKeyListener('k', () {
        heard.add(operations.statusOf('k').status);
        if (heard.last == OperationStatus.retrying) event.cancel();
      });
      await manager.enqueue(event);
      await pumpEventQueue();
      expect(runs, 1);
      expect(event.state, isA<EventCancel>());
      expect(heard, [
        OperationStatus.queued,
        OperationStatus.running,
        OperationStatus.retrying,
        OperationStatus.idle,
      ]);
    });

    test('manager.dispose cleans up OperationTracker safely', () async {
      final manager = EventManager<void>(mode: const Keyed());
      final ops = manager.operations;
      var notifications = 0;
      ops.addListener(() => notifications++);

      final c = Completer<Object?>();
      final f = _asFuture(
        manager.enqueue(_SyncEvent((_) => c.future, key: 'k')),
      );
      expect(ops.hasActive, isTrue);

      manager.dispose();
      c.complete('late');
      await f;

      expect(ops.hasActive, isFalse);
      expect(ops.hasFailed, isFalse);
      expect(ops.retryKey('k'), isNull);
      await ops.retryAllFailed();
      expect(ops.cancelKey('k'), isFalse);
      expect(ops.dismissKey('k'), isFalse);
      final countAtDispose = notifications;
      expect(notifications, countAtDispose);
    });
  });

  group('OptimisticEvent', () {
    test('sync commit completes with 0 Futures for both keyless and keyed', () {
      final manager = EventManager<void>(mode: const Keyed());
      addTearDown(manager.dispose);

      final store = <Object, Object?>{'c1': 'old', '_keyless': 1};
      Object? confirmedKeyed;
      Object? confirmedKeyless;

      final keyedRes = manager.enqueue(
        _CellSave(
          store: store,
          cellKey: 'c1',
          newValue: 'new',
          onCommit: (_) => 'committed-c1',
          onConfirmCallback: (r) => confirmedKeyed = r,
        ),
      );
      expect(keyedRes, isNot(isA<Future<Object?>>()));
      expect(keyedRes, 'committed-c1');
      expect(store['c1'], 'new');
      expect(confirmedKeyed, 'committed-c1');

      final keylessRes = manager.enqueue(
        _CellSave(
          store: store,
          cellKey: null,
          newValue: 2,
          onCommit: (_) => 'committed-keyless',
          onConfirmCallback: (r) => confirmedKeyless = r,
        ),
      );
      expect(keylessRes, isNot(isA<Future<Object?>>()));
      expect(keylessRes, 'committed-keyless');
      expect(store['_keyless'], 2);
      expect(confirmedKeyless, 'committed-keyless');

      expect(manager.enqueue(_PlainSave(() => 'ok')), 'ok');
      BaseError? minimalErr;
      final minimalRes = manager.enqueue(
        _PlainSave(() => throw StateError('fail')),
        onError: (e) => minimalErr = e,
      );
      expect(minimalRes, isNull);
      expect(minimalErr, isNotNull);
    });

    test(
      'async commit applies optimistically at 0ms and calls onConfirmed',
      () async {
        final manager = EventManager<void>(mode: const Keyed());
        addTearDown(manager.disposeAsync);

        final store = <Object, Object?>{'cell': 'before'};
        final c = Completer<Object?>();
        Object? confirmed;
        var rolledBack = false;

        final event = _CellSave(
          store: store,
          cellKey: 'cell',
          newValue: 'after',
          onCommit: (_) => c.future,
          onConfirmCallback: (r) => confirmed = r,
          onFailedCallback: (_) => rolledBack = true,
        );

        final f = _asFuture(manager.enqueue(event));
        // Optimistic mutation is visible synchronously before any await!
        expect(store['cell'], 'after');
        expect(confirmed, isNull);

        c.complete('server-ack');
        expect(await f, 'server-ack');
        expect(confirmed, 'server-ack');
        expect(rolledBack, isFalse);
        expect(store['cell'], 'after');
      },
    );

    test(
      'async commit failure shows the confirmed value again',
      () async {
        final manager = EventManager<void>(mode: const Keyed());
        addTearDown(manager.disposeAsync);

        final store = <Object, Object?>{'cell': 'original'};
        final c = Completer<Object?>();
        BaseError? failure;
        var confirmed = false;

        final f = _asFuture(
          manager.enqueue(
            _CellSave(
              store: store,
              cellKey: 'cell',
              newValue: 'optimistic',
              onCommit: (_) => c.future,
              onConfirmCallback: (_) => confirmed = true,
              onFailedCallback: (error) => failure = error,
            ),
          ),
        );

        expect(store['cell'], 'optimistic');
        c.completeError(StateError('HTTP 500'));
        await f;

        expect(confirmed, isFalse);
        expect(failure, isNotNull);
        expect(store['cell'], 'original');
      },
    );

    test(
      'an event that cannot show its values fails and is not sent',
      () async {
        final manager = EventManager<void>(mode: const Keyed());
        addTearDown(manager.disposeAsync);

        final store = <Object, Object?>{'cell': 'original'};
        var committed = false;
        final event = _CellSave(
          store: store,
          cellKey: 'cell',
          newValue: 'bad',
          throwInShow: true,
          onCommit: (_) => committed = true,
        );

        BaseError? reported;
        await manager.enqueue(event, onError: (error) => reported = error);
        expect(reported?.error, isStateError);
        expect(committed, isFalse);
        expect(store['cell'], 'original');
        expect(ledgerOf(store)['cell']!.failure!.tag, event);
      },
    );

    test(
      'the values stay on screen while the RetryPolicy tries again, and go '
      'back when it gives up',
      () async {
        final manager = EventManager<void>(mode: const Keyed());
        addTearDown(manager.disposeAsync);

        final store = <Object, Object?>{'c1': 'v0', 'c2': 'v0'};
        final shown1 = <Object?>[];
        var attempts1 = 0;
        var confirmed1 = 0;
        var rollbacks1 = 0;

        await manager.enqueue(
          _CellSave(
            store: store,
            cellKey: 'c1',
            newValue: 'v1',
            shown: shown1,
            eventRetryPolicy: const RetryPolicy(
              maxAttempts: 3,
              backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
            ),
            onCommit: (_) async {
              attempts1++;
              if (attempts1 == 1) throw StateError('transient');
              return 'ok';
            },
            onConfirmCallback: (_) => confirmed1++,
            onFailedCallback: (_) => rollbacks1++,
          ),
        );
        expect(shown1, everyElement('v1'));
        expect(attempts1, 2);
        expect(confirmed1, 1);
        expect(rollbacks1, 0);
        expect(store['c1'], 'v1');

        final shown2 = <Object?>[];
        var attempts2 = 0;
        var rollbacks2 = 0;
        await manager.enqueue(
          _CellSave(
            store: store,
            cellKey: 'c2',
            newValue: 'v2',
            shown: shown2,
            eventRetryPolicy: const RetryPolicy(
              maxAttempts: 2,
              backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
            ),
            onCommit: (_) async {
              attempts2++;
              throw StateError('permanent');
            },
            onFailedCallback: (_) => rollbacks2++,
          ),
        );
        expect(shown2, ['v2', 'v0']);
        expect(attempts2, 3);
        expect(rollbacks2, 1);
        expect(store['c2'], 'v0');
      },
    );

    test(
      'replies to replaced edits neither change what the latest one shows nor '
      'call back',
      () async {
        final manager = EventManager<void>(
          mode: const Keyed(defaultConflict: KeyConflictPolicy.supersede),
        );
        addTearDown(manager.disposeAsync);

        final store = <Object, Object?>{'cell': 'init'};
        final cA = Completer<Object?>();
        final cB = Completer<Object?>();
        final cC = Completer<Object?>();
        final eventsLog = <String>[];

        final eA = _CellSave(
          store: store,
          cellKey: 'cell',
          newValue: 'A',
          onCommit: (_) => cA.future,
          onConfirmCallback: (_) => eventsLog.add('confirm-A'),
          onFailedCallback: (_) => eventsLog.add('rollback-A'),
        );
        final eB = _CellSave(
          store: store,
          cellKey: 'cell',
          newValue: 'B',
          onCommit: (_) => cB.future,
          onConfirmCallback: (_) => eventsLog.add('confirm-B'),
          onFailedCallback: (_) => eventsLog.add('rollback-B'),
        );
        final eC = _CellSave(
          store: store,
          cellKey: 'cell',
          newValue: 'C',
          onCommit: (_) => cC.future,
          onConfirmCallback: (_) => eventsLog.add('confirm-C'),
          onFailedCallback: (_) => eventsLog.add('rollback-C'),
        );

        final fA = _asFuture(manager.enqueue(eA));
        final fB = _asFuture(manager.enqueue(eB));
        final fC = _asFuture(manager.enqueue(eC));

        expect(store['cell'], 'C');
        expect(eA.state, isA<EventCancel>());
        expect(eB.state, isA<EventCancel>());
        expect(eC.state, isA<EventStart>());

        // Stale A fails, stale B succeeds -> neither may touch store or hooks!
        cA.completeError(StateError('stale A failed'));
        cB.complete('stale B ok');
        await fA;
        await fB;
        expect(store['cell'], 'C');
        expect(eventsLog, isEmpty);

        // Latest C confirms cleanly.
        cC.complete('ok-C');
        expect(await fC, 'ok-C');
        expect(store['cell'], 'C');
        expect(eventsLog, ['confirm-C']);
      },
    );

    test(
      'operations.retryKey shows the values again, also with a clone',
      () async {
        final manager = EventManager<void>(mode: const Keyed());
        addTearDown(manager.disposeAsync);

        final store = <Object, Object?>{'cell': 'original'};
        final shown = <Object?>[];
        var shouldFail = true;

        final event = _CellSave(
          store: store,
          cellKey: 'cell',
          newValue: 'edited',
          cloneOnRetry: true,
          shown: shown,
          onCommit: (_) async {
            if (shouldFail) throw StateError('offline');
            return 'saved';
          },
        );

        await manager.enqueue(event);
        expect(shown, ['edited', 'original']);
        expect(store['cell'], 'original');
        expect(manager.operations.hasErrorFor('cell'), isTrue);

        shown.clear();
        await manager.operations.retryKey('cell');
        expect(shown, ['edited', 'original']);
        expect(store['cell'], 'original');

        shown.clear();
        shouldFail = false;
        expect(await manager.operations.retryKey('cell'), 'saved');
        expect(shown, everyElement('edited'));
        expect(store['cell'], 'edited');
        expect(
          manager.operations.statusOf('cell').status,
          OperationStatus.idle,
        );
      },
    );
  });

  group('Round 7 hardening: pre-cancelled supersede events', () {
    test(
      'pre-cancelled EventToken (retriable true and false) with '
      'KeyConflictPolicy.supersede never supersedes a live in-flight or '
      'queued event on the same key',
      () async {
        for (final retriable in [true, false]) {
          final manager = EventManager<void>(
            mode: const Keyed(defaultConflict: KeyConflictPolicy.supersede),
          );
          addTearDown(manager.disposeAsync);

          final liveToken = EventToken();
          final queuedToken = EventToken();
          final liveGate = Completer<Object?>();
          var incomingRuns = 0;

          final live = _SyncEvent(
            (_) => liveGate.future,
            key: 'k',
            token: liveToken,
          );
          final queued = _SyncEvent(
            (_) => 'queued-done',
            key: 'k',
            policy: KeyConflictPolicy.queue,
            token: queuedToken,
          );
          final liveFuture = _asFuture(manager.enqueue(live));
          final queuedFuture = _asFuture(manager.enqueue(queued));

          final deadToken = EventToken()
            ..cancel(reason: 'stale-token-$retriable', retriable: retriable);
          final incoming = _SyncEvent(
            (_) {
              incomingRuns++;
              return 'should-not-run';
            },
            key: 'k',
            policy: KeyConflictPolicy.supersede,
            token: deadToken,
          );

          final incomingResult = manager.enqueue(incoming);
          expect(incomingResult, isNull, reason: 'retriable=$retriable');
          expect(incomingRuns, 0, reason: 'retriable=$retriable');
          if (retriable) {
            expect(
              incoming.state,
              isA<EventCancel>().having(
                (s) => s.reason,
                'reason',
                'stale-token-true',
              ),
            );
          }

          // Live & queued events on the same key must remain completely intact.
          expect(
            liveToken.isCancelled,
            isFalse,
            reason: 'retriable=$retriable',
          );
          expect(live.isCancelled, isFalse, reason: 'retriable=$retriable');
          expect(
            queuedToken.isCancelled,
            isFalse,
            reason: 'retriable=$retriable',
          );
          expect(
            manager.operations.statusOf('k').status,
            OperationStatus.running,
            reason: 'retriable=$retriable',
          );
          expect(
            manager.operations.statusOf('k').event,
            same(live),
            reason: 'retriable=$retriable',
          );

          liveGate.complete('live-ok');
          expect(await liveFuture, 'live-ok', reason: 'retriable=$retriable');
          expect(
            await queuedFuture,
            'queued-done',
            reason: 'retriable=$retriable',
          );
          expect(manager.ownedAdmissionCount, 0);
        }
      },
    );

    test(
      'non-retriable cancelled event and overridden isCancelled event with '
      'KeyConflictPolicy.supersede never supersede a live event, while '
      'directly cancelled retriable event still supersedes and runs',
      () async {
        final manager = EventManager<void>(
          mode: const Keyed(defaultConflict: KeyConflictPolicy.supersede),
        );
        addTearDown(manager.disposeAsync);

        final liveToken = EventToken();
        final liveGate = Completer<Object?>();
        final live = _SyncEvent(
          (_) => liveGate.future,
          key: 'k',
          token: liveToken,
        );
        final liveFuture = _asFuture(manager.enqueue(live));

        // 1. Non-retriable direct cancel (!canRetry).
        var nonRetriableRuns = 0;
        final nonRetriable = _SyncEvent(
          (_) {
            nonRetriableRuns++;
            return 'nope';
          },
          key: 'k',
          policy: KeyConflictPolicy.supersede,
        )..cancel(reason: 'permanent', retriable: false);

        expect(manager.enqueue(nonRetriable), isNull);
        expect(nonRetriableRuns, 0);
        expect(nonRetriable.state, isA<EventCancel>());
        expect(liveToken.isCancelled, isFalse);
        expect(live.isCancelled, isFalse);
        expect(manager.operations.statusOf('k').event, same(live));

        // 2. Custom event overriding isCancelled => true (no terminal state).
        final overriddenCancelled = _AlwaysCancelledSupersedeEvent('k');
        expect(manager.enqueue(overriddenCancelled), isNull);
        expect(overriddenCancelled.runs, 0);
        expect(overriddenCancelled.state, isA<EventCancel>());
        expect(liveToken.isCancelled, isFalse);
        expect(live.isCancelled, isFalse);
        expect(manager.operations.statusOf('k').event, same(live));

        // 3. Direct retriable cancel (retriable: true) MUST auto-reset,
        //    supersede live, and run!
        final retriable = _SyncEvent(
          (_) => 'retried-ok',
          key: 'k',
          policy: KeyConflictPolicy.supersede,
        )..cancel(reason: 'temporary');

        expect(manager.enqueue(retriable), 'retried-ok');
        expect(retriable.state, isA<EventComplete>());
        expect(liveToken.isCancelled, isTrue);
        expect(live.isCancelled, isTrue);

        liveGate.complete('stale');
        expect(await liveFuture, isNull);
        expect(manager.ownedAdmissionCount, 0);
      },
    );
  });

  group(
    'Round 12 hardening: throwing cancel observers and tracker cleanup',
    () {
      for (final variant in ['stateListener', 'tokenListener', 'both']) {
        test(
          'operations.cancelKey cancels all queued and active entries without '
          'orphaning when e1 throws ($variant)',
          () async {
            final manager = EventManager<void>(mode: const Keyed());
            addTearDown(manager.disposeAsync);

            final ops = manager.operations;
            final activeGate = Completer<Object?>();
            final token0 = EventToken();
            final token1 = EventToken();
            final token2 = EventToken();
            final stateBoom = StateError('e1-onCancel-boom-$variant');
            final tokenBoom = StateError('e1-token-boom-$variant');

            if (variant == 'tokenListener' || variant == 'both') {
              token1.addStateListener(() => throw tokenBoom);
            }

            final e0 = _SyncEvent(
              (_) => activeGate.future,
              key: 'A1',
              token: token0,
            );
            var e1Ran = false;
            final e1 = _SyncEvent(
              (_) {
                e1Ran = true;
                return 'e1';
              },
              key: 'A1',
              token: token1,
            );
            if (variant == 'stateListener' || variant == 'both') {
              e1.listen(onCancel: (_) => throw stateBoom);
            }
            var e2Ran = false;
            final e2 = _SyncEvent(
              (_) {
                e2Ran = true;
                return 'e2';
              },
              key: 'A1',
              token: token2,
            );

            final f0 = _asFuture(manager.enqueue(e0));
            final f1 = _asFuture(manager.enqueue(e1));
            final f2 = _asFuture(manager.enqueue(e2));

            expect(ops.statusOf('A1').status, OperationStatus.running);
            expect(ops.statusOf('A1').event, same(e0));
            expect(manager.queueLength, 2);
            expect(manager.ownedAdmissionCount, 3);

            final expectedBoom = variant == 'stateListener'
                ? stateBoom
                : tokenBoom;
            expect(
              () => ops.cancelKey('A1', reason: 'user-abort'),
              throwsA(same(expectedBoom)),
            );

            // Every admission (e0, e1, e2) must complete cleanly without
            // hanging, leak no ownership, and report EventCancel.
            expect(await f0.timeout(const Duration(seconds: 2)), isNull);
            expect(await f1.timeout(const Duration(seconds: 2)), isNull);
            expect(await f2.timeout(const Duration(seconds: 2)), isNull);

            expect(e1Ran, isFalse);
            expect(e2Ran, isFalse);
            expect(e0.state, isA<EventCancel>());
            expect(e1.state, isA<EventCancel>());
            expect(e2.state, isA<EventCancel>());
            expect(token0.isCancelled, isTrue);
            expect(token1.isCancelled, isTrue);
            expect(token2.isCancelled, isTrue);
            expect(manager.queueLength, 0);
            expect(manager.ownedAdmissionCount, 0);
            expect(manager.ownedTokenCount, 0);

            // OperationTracker must not stay wedged in running.
            expect(ops.statusOf('A1').status, OperationStatus.idle);
            expect(ops.isKeyBusy('A1'), isFalse);
            expect(ops.hasActive, isFalse);

            // A subsequent event on 'A1' runs cleanly and reports statuses.
            final statuses = <OperationStatus>[];
            ops.addKeyListener(
              'A1',
              () => statuses.add(ops.statusOf('A1').status),
            );
            final nextGate = Completer<Object?>();
            final fNext = _asFuture(
              manager.enqueue(_SyncEvent((_) => nextGate.future, key: 'A1')),
            );
            expect(statuses, [OperationStatus.queued, OperationStatus.running]);
            nextGate.complete('next-ok');
            expect(await fNext, 'next-ok');
            expect(statuses, [
              OperationStatus.queued,
              OperationStatus.running,
              OperationStatus.idle,
            ]);

            // Drain activeGate so physicalActionCount returns to 0.
            activeGate.complete('late');
            await Future<void>.delayed(Duration.zero);
            expect(manager.physicalActionCount, 0);
            expect(manager.activeEventCount, 0);
          },
        );
      }

      test(
        'operations.cancelKey also cancels remaining queued & active entries '
        'when OperationTracker listener throws',
        () async {
          final uncaught = <Object>[];
          final trackerBoom = StateError('tracker-listener-boom');
          final manager = EventManager<void>(mode: const Keyed());
          final ops = manager.operations;
          final activeGate = Completer<Object?>();
          addTearDown(() async {
            if (!activeGate.isCompleted) activeGate.complete('cleanup');
            await manager.disposeAsync();
          });

          var failListener = false;
          ops.addKeyListener('A1', () {
            if (failListener) throw trackerBoom;
          });

          final e0 = _SyncEvent((_) => activeGate.future, key: 'A1');
          final e1 = _SyncEvent((_) => 'e1', key: 'A1');
          final e2 = _SyncEvent((_) => 'e2', key: 'A1');
          final f0 = _asFuture(manager.enqueue(e0));
          final f1 = _asFuture(manager.enqueue(e1));
          final f2 = _asFuture(manager.enqueue(e2));

          bool? result;
          runZonedGuarded(() {
            failListener = true;
            try {
              result = ops.cancelKey('A1');
            } finally {
              failListener = false;
            }
          }, (error, _) => uncaught.add(error));

          expect(result, isTrue);
          expect(uncaught, [same(trackerBoom)]);
          expect(await f0.timeout(const Duration(seconds: 2)), isNull);
          expect(await f1.timeout(const Duration(seconds: 2)), isNull);
          expect(await f2.timeout(const Duration(seconds: 2)), isNull);
          expect(e0.state, isA<EventCancel>());
          expect(e1.state, isA<EventCancel>());
          expect(e2.state, isA<EventCancel>());
          expect(ops.statusOf('A1').status, OperationStatus.idle);
          expect(ops.isKeyBusy('A1'), isFalse);
          expect(ops.hasActive, isFalse);
          expect(manager.ownedAdmissionCount, 0);

          activeGate.complete('late');
          await Future<void>.delayed(Duration.zero);
          expect(manager.physicalActionCount, 0);
        },
      );

      for (final trigger in ['token', 'cancelKey', 'timeout', 'supersede']) {
        test(
          'active keyed event with throwing onCancel releases '
          'OperationTracker via $trigger and accepts new work cleanly',
          () async {
            final uncaught = <Object>[];
            final cancelBoom = StateError('active-onCancel-$trigger');
            final manager = EventManager<void>(
              mode: Keyed(
                defaultConflict: trigger == 'supersede'
                    ? KeyConflictPolicy.supersede
                    : KeyConflictPolicy.queue,
              ),
            );
            final ops = manager.operations;
            final gate = Completer<Object?>();
            final e1Gate = Completer<Object?>();
            final nextGate = Completer<Object?>();
            addTearDown(() async {
              if (!gate.isCompleted) gate.complete('cleanup');
              if (!e1Gate.isCompleted) e1Gate.complete('cleanup');
              if (!nextGate.isCompleted) nextGate.complete('cleanup');
              await manager.disposeAsync();
            });

            final token = EventToken();
            final e0 = _SyncEvent(
              (_) => gate.future,
              key: 'A1',
              token: token,
              eventTimeout: trigger == 'timeout'
                  ? const Duration(milliseconds: 10)
                  : null,
            )..listen(onCancel: (_) => throw cancelBoom);

            late Future<Object?> f0;
            late _SyncEvent e1;
            Future<Object?>? f1;
            Object? syncError;
            final done = Completer<void>();

            unawaited(
              runZonedGuarded(() async {
                try {
                  f0 = _asFuture(manager.enqueue(e0));
                  switch (trigger) {
                    case 'token':
                      try {
                        token.cancel();
                      } on Object catch (e) {
                        syncError = e;
                      }
                    case 'cancelKey':
                      try {
                        ops.cancelKey('A1');
                      } on Object catch (e) {
                        syncError = e;
                      }
                    case 'timeout':
                      await f0.timeout(const Duration(seconds: 2));
                    case 'supersede':
                      // Pause so the superseding event stays queued; if e0 had
                      // stayed wedged in OperationStatus.running, _markQueued
                      // for e1 would have been ignored!
                      manager.pauseEvents();
                      e1 = _SyncEvent((_) => e1Gate.future, key: 'A1');
                      f1 = _asFuture(manager.enqueue(e1));
                      await f0.timeout(const Duration(seconds: 2));
                  }
                  await Future<void>.delayed(Duration.zero);
                } finally {
                  if (!done.isCompleted) done.complete();
                }
              }, (error, _) => uncaught.add(error)),
            );

            await done.future.timeout(const Duration(seconds: 2));

            if (trigger == 'token' || trigger == 'cancelKey') {
              expect(syncError, same(cancelBoom));
              expect(uncaught, isEmpty);
            } else {
              expect(syncError, isNull);
              expect(uncaught, [same(cancelBoom)]);
            }

            expect(await f0.timeout(const Duration(seconds: 2)), isNull);
            expect(e0.state, isA<EventCancel>());

            if (trigger == 'supersede') {
              expect(ops.statusOf('A1').status, OperationStatus.queued);
              expect(ops.statusOf('A1').event, same(e1));

              final statuses = <OperationStatus>[];
              ops.addKeyListener(
                'A1',
                () => statuses.add(ops.statusOf('A1').status),
              );
              manager.resumeEvents();
              expect(statuses, [OperationStatus.running]);
              e1Gate.complete('superseded-ok');
              expect(await f1!, 'superseded-ok');
              expect(statuses, [
                OperationStatus.running,
                OperationStatus.idle,
              ]);
              expect(ops.statusOf('A1').status, OperationStatus.idle);
              expect(ops.isKeyBusy('A1'), isFalse);
              expect(ops.hasActive, isFalse);
            } else {
              expect(ops.statusOf('A1').status, OperationStatus.idle);
              expect(ops.isKeyBusy('A1'), isFalse);
              expect(ops.hasActive, isFalse);

              // Verify a new event on 'A1' transitions cleanly through
              // queued -> running -> idle.
              final observed = <OperationStatus>[];
              ops.addKeyListener(
                'A1',
                () => observed.add(ops.statusOf('A1').status),
              );
              final nextEvent = _SyncEvent(
                (_) => nextGate.future,
                key: 'A1',
              );
              final fNext = _asFuture(manager.enqueue(nextEvent));
              expect(observed, [
                OperationStatus.queued,
                OperationStatus.running,
              ]);
              expect(ops.statusOf('A1').event, same(nextEvent));
              nextGate.complete('fresh-ok');
              expect(await fNext, 'fresh-ok');
              expect(observed, [
                OperationStatus.queued,
                OperationStatus.running,
                OperationStatus.idle,
              ]);
              expect(ops.isKeyBusy('A1'), isFalse);
              expect(ops.hasActive, isFalse);
            }

            gate.complete('late');
            await Future<void>.delayed(Duration.zero);
            expect(manager.ownedAdmissionCount, 0);
            expect(manager.activeEventCount, 0);
            expect(manager.physicalActionCount, 0);
          },
        );
      }

      for (final trigger in ['token', 'cancelKey', 'timeout', 'supersede']) {
        test(
          'active keyed OptimisticEvent with throwing onCancel releases '
          'OperationTracker and invokes onFailed via $trigger',
          () async {
            final uncaught = <Object>[];
            final cancelBoom = StateError('optimistic-onCancel-$trigger');
            final manager = EventManager<void>(
              mode: Keyed(
                defaultConflict: trigger == 'supersede'
                    ? KeyConflictPolicy.supersede
                    : KeyConflictPolicy.queue,
              ),
            );
            final ops = manager.operations;
            final store = <Object?, Object?>{'A1': 'initial'};
            final gate = Completer<Object?>();
            final gate1 = Completer<Object?>();
            final nextGate = Completer<Object?>();
            addTearDown(() async {
              if (!gate.isCompleted) gate.complete('cleanup');
              if (!gate1.isCompleted) gate1.complete('cleanup');
              if (!nextGate.isCompleted) nextGate.complete('cleanup');
              await manager.disposeAsync();
            });

            final token = EventToken();
            var failedCalls = 0;
            BaseError? failedError;
            Object? confirmed1;

            final save0 = _CellSave(
              store: store,
              cellKey: 'A1',
              newValue: 'draft',
              token: token,
              eventTimeout: trigger == 'timeout'
                  ? const Duration(milliseconds: 10)
                  : null,
              onCommit: (_) => gate.future,
              onFailedCallback: (error) {
                failedCalls++;
                failedError = error;
              },
            )..listen(onCancel: (_) => throw cancelBoom);

            late Future<Object?> f0;
            late _CellSave save1;
            Future<Object?>? f1;
            Object? syncError;
            final done = Completer<void>();

            unawaited(
              runZonedGuarded(() async {
                try {
                  f0 = _asFuture(manager.enqueue(save0));
                  switch (trigger) {
                    case 'token':
                      try {
                        token.cancel();
                      } on Object catch (e) {
                        syncError = e;
                      }
                    case 'cancelKey':
                      try {
                        ops.cancelKey('A1');
                      } on Object catch (e) {
                        syncError = e;
                      }
                    case 'timeout':
                      await f0.timeout(const Duration(seconds: 2));
                    case 'supersede':
                      save1 = _CellSave(
                        store: store,
                        cellKey: 'A1',
                        newValue: 'latest',
                        onCommit: (_) => gate1.future,
                        onConfirmCallback: (r) => confirmed1 = r,
                      );
                      f1 = _asFuture(manager.enqueue(save1));
                      await f0.timeout(const Duration(seconds: 2));
                  }
                  await Future<void>.delayed(Duration.zero);
                } finally {
                  if (!done.isCompleted) done.complete();
                }
              }, (error, _) => uncaught.add(error)),
            );

            await done.future.timeout(const Duration(seconds: 2));

            if (trigger == 'token' || trigger == 'cancelKey') {
              expect(syncError, same(cancelBoom));
              expect(uncaught, isEmpty);
            } else {
              expect(syncError, isNull);
              expect(uncaught, [same(cancelBoom)]);
            }

            expect(await f0.timeout(const Duration(seconds: 2)), isNull);
            expect(save0.state, isA<EventCancel>());

            switch (trigger) {
              case 'token':
              case 'cancelKey':
                expect(failedCalls, 1);
                expect(failedError, isNotNull);
                expect(store['A1'], 'initial');
                expect(ops.statusOf('A1').status, OperationStatus.idle);
                expect(ops.isKeyBusy('A1'), isFalse);
                expect(ops.hasActive, isFalse);
              case 'timeout':
                // OptimisticEvent records a timeout as a failed write in its
                // ledger while rolling back the screen value (keepsFailure:
                // false), so OperationTracker moves cleanly to failed (not
                // stuck in running) and onFailed still fires.
                expect(failedCalls, 1);
                expect(failedError, isNotNull);
                expect(store['A1'], 'initial');
                expect(ops.statusOf('A1').status, OperationStatus.failed);
                expect(ops.hasErrorFor('A1'), isTrue);
                expect(ops.isKeyBusy('A1'), isFalse);
                expect(ops.hasActive, isFalse);
              case 'supersede':
                // Superseded optimistic save intentionally skips onFailed,
                // while OperationTracker cleanly tracks the new save.
                expect(failedCalls, 0);
                expect(store['A1'], 'latest');
                expect(ops.statusOf('A1').status, OperationStatus.running);
                expect(ops.statusOf('A1').event, same(save1));
                gate1.complete('ack');
                expect(await f1!, 'ack');
                expect(confirmed1, 'ack');
                expect(ops.statusOf('A1').status, OperationStatus.idle);
                expect(ops.isKeyBusy('A1'), isFalse);
                expect(ops.hasActive, isFalse);
            }

            if (trigger != 'supersede') {
              final statuses = <OperationStatus>[];
              ops.addKeyListener(
                'A1',
                () => statuses.add(ops.statusOf('A1').status),
              );
              final saveNext = _CellSave(
                store: store,
                cellKey: 'A1',
                newValue: 'saved-next',
                onCommit: (_) => nextGate.future,
              );
              final fNext = _asFuture(manager.enqueue(saveNext));
              expect(statuses, [
                OperationStatus.queued,
                OperationStatus.running,
              ]);
              nextGate.complete('ok');
              expect(await fNext, 'ok');
              expect(statuses, [
                OperationStatus.queued,
                OperationStatus.running,
                OperationStatus.idle,
              ]);
              expect(store['A1'], 'saved-next');
            }

            gate.complete('late');
            await Future<void>.delayed(Duration.zero);
            expect(manager.ownedAdmissionCount, 0);
            expect(manager.activeEventCount, 0);
            expect(manager.physicalActionCount, 0);
          },
        );
      }

      test(
        'OptimisticEvent with keepsFailure: true and throwing onCancel '
        'transitions cleanly to failed on timeout and calls onFailed',
        () async {
          final uncaught = <Object>[];
          final cancelBoom = StateError('timeout-keepsFailure-boom');
          final manager = EventManager<void>(mode: const Keyed());
          final ops = manager.operations;
          final store = <Object?, Object?>{'A1': 'initial'};
          final gate = Completer<Object?>();
          addTearDown(() async {
            if (!gate.isCompleted) gate.complete('cleanup');
            await manager.disposeAsync();
          });

          var failedCalls = 0;
          final save = _CellSave(
            store: store,
            cellKey: 'A1',
            newValue: 'kept-draft',
            eventTimeout: const Duration(milliseconds: 10),
            eventKeepsFailure: true,
            onCommit: (_) => gate.future,
            onFailedCallback: (_) => failedCalls++,
          )..listen(onCancel: (_) => throw cancelBoom);

          late Future<Object?> future;
          final done = Completer<void>();
          unawaited(
            runZonedGuarded(() async {
              try {
                future = _asFuture(manager.enqueue(save));
                await future.timeout(const Duration(seconds: 2));
                await Future<void>.delayed(Duration.zero);
              } finally {
                if (!done.isCompleted) done.complete();
              }
            }, (error, _) => uncaught.add(error)),
          );
          await done.future.timeout(const Duration(seconds: 2));

          expect(uncaught, [same(cancelBoom)]);
          expect(await future, isNull);
          expect(failedCalls, 1);
          expect(ops.statusOf('A1').status, OperationStatus.failed);
          expect(ops.isKeyBusy('A1'), isFalse);
          expect(ops.hasActive, isFalse);
          expect(ops.hasErrorFor('A1'), isTrue);
          expect(store['A1'], 'kept-draft');

          expect(ops.dismissKey('A1'), isTrue);
          expect(ops.statusOf('A1').status, OperationStatus.idle);
          expect(store['A1'], 'initial');

          gate.complete('late');
          await Future<void>.delayed(Duration.zero);
        },
      );

      test(
        'throwing onStart state listener still marks OperationTracker running '
        'and completes cleanly',
        () async {
          final uncaught = <Object>[];
          final startBoom = StateError('onStart-boom');
          final manager = EventManager<void>(mode: const Keyed());
          final ops = manager.operations;
          final gate = Completer<Object?>();
          addTearDown(() async {
            if (!gate.isCompleted) gate.complete('cleanup');
            await manager.disposeAsync();
          });

          final statuses = <OperationStatus>[];
          ops.addKeyListener(
            'A1',
            () => statuses.add(ops.statusOf('A1').status),
          );

          final event = _SyncEvent((_) => gate.future, key: 'A1')
            ..listen(onStart: () => throw startBoom);
          late Future<Object?> future;
          runZonedGuarded(() {
            future = _asFuture(manager.enqueue(event));
          }, (error, _) => uncaught.add(error));

          expect(uncaught, [same(startBoom)]);
          expect(ops.statusOf('A1').status, OperationStatus.running);
          expect(ops.statusOf('A1').attempt, 1);
          expect(statuses, [OperationStatus.queued, OperationStatus.running]);

          gate.complete('done');
          expect(await future, 'done');
          expect(statuses, [
            OperationStatus.queued,
            OperationStatus.running,
            OperationStatus.idle,
          ]);
          expect(ops.isKeyBusy('A1'), isFalse);
        },
      );

      test(
        'cancelling keyed event inside onQueue listener does not wedge '
        'OperationTracker in queued',
        () async {
          for (final viaToken in [false, true]) {
            final manager = EventManager<void>(mode: const Keyed());
            addTearDown(manager.disposeAsync);
            final ops = manager.operations;
            final token = EventToken();
            var ran = false;

            late final _SyncEvent event;
            event =
                _SyncEvent(
                  (_) {
                    ran = true;
                    return 'never';
                  },
                  key: 'A1',
                  token: viaToken ? token : null,
                )..listen(
                  onQueue: () => viaToken ? token.cancel() : event.cancel(),
                );

            expect(manager.enqueue(event), isNull);
            expect(ran, isFalse);
            expect(event.state, isA<EventCancel>());
            expect(ops.statusOf('A1').status, OperationStatus.idle);
            expect(ops.isKeyBusy('A1'), isFalse);
            expect(ops.hasActive, isFalse);
            expect(manager.ownedAdmissionCount, 0);

            expect(manager.enqueue(_SyncEvent((_) => 'ok', key: 'A1')), 'ok');
            expect(ops.statusOf('A1').status, OperationStatus.idle);
          }
        },
      );

      test(
        'reentrant cancelKey inside pre-registered onCancel during direct '
        'cancel releases OperationTracker and calls OptimisticEvent.onFailed '
        'once',
        () async {
          final manager = EventManager<void>(mode: const Keyed());
          addTearDown(manager.disposeAsync);

          final ops = manager.operations;
          final store = <Object?, Object?>{'A1': 'initial'};
          final gate = Completer<Object?>();
          var failedCalls = 0;

          final save = _CellSave(
            store: store,
            cellKey: 'A1',
            newValue: 'draft',
            onCommit: (_) => gate.future,
            onFailedCallback: (_) => failedCalls++,
          )..listen(onCancel: (_) => ops.cancelKey('A1'));

          final future = _asFuture(manager.enqueue(save));
          expect(ops.statusOf('A1').status, OperationStatus.running);

          save.cancel(reason: 'direct-cancel');
          expect(await future, isNull);
          expect(failedCalls, 1);
          expect(ops.statusOf('A1').status, OperationStatus.idle);
          expect(ops.isKeyBusy('A1'), isFalse);
          expect(ops.hasActive, isFalse);
          expect(store['A1'], 'initial');

          gate.complete('late');
          await Future<void>.delayed(Duration.zero);
        },
      );
    },
  );
}

final class _AlwaysCancelledSupersedeEvent extends BaseEvent<void> {
  _AlwaysCancelledSupersedeEvent(this._key);

  final Object _key;
  int runs = 0;

  @override
  Object? get concurrencyKey => _key;

  @override
  KeyConflictPolicy get conflictPolicy => KeyConflictPolicy.supersede;

  @override
  bool get isCancelled => true;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    runs++;
    return 'should-not-run';
  }
}
