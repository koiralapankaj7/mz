import 'dart:async';
import 'dart:math';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

class _FuzzKeyedEvent extends BaseEvent<void> {
  _FuzzKeyedEvent({
    required this.id,
    required this.key,
    required this.policy,
    required this.completer,
    required this.syncResult,
    required this.syncFail,
    this.onStart,
    super.token,
  });

  final int id;
  final Object? key;
  final KeyConflictPolicy? policy;
  final Completer<Object?>? completer;
  final Object? syncResult;
  final bool syncFail;
  final void Function()? onStart;

  @override
  Object? get concurrencyKey => key;

  @override
  KeyConflictPolicy? get conflictPolicy => policy;

  @override
  BaseEvent<void> cloneForRetry() => _FuzzKeyedEvent(
    id: id,
    key: key,
    policy: policy,
    completer: null,
    syncResult: 'retried-$id',
    syncFail: false,
  );

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    onStart?.call();
    if (completer != null) return completer!.future;
    if (syncFail) throw StateError('sync-fail-$id');
    return syncResult;
  }
}

class _FuzzOptimisticEvent extends OptimisticEvent<void> {
  _FuzzOptimisticEvent({
    required this.key,
    required this.policy,
    required this.completer,
    required this.counter,
    this.onStart,
  });

  final Object key;
  final KeyConflictPolicy policy;
  final Completer<Object?> completer;
  final Map<Object, int> counter;
  final void Function()? onStart;
  int appliedCount = 0;
  int confirmedCount = 0;
  int rolledBackCount = 0;

  @override
  Object? get concurrencyKey => key;

  @override
  KeyConflictPolicy? get conflictPolicy => policy;

  @override
  Object? applyOptimistic(EventManager<void> manager) {
    appliedCount++;
    final prev = counter[key] ?? 0;
    counter[key] = prev + 1;
    return prev;
  }

  @override
  FutureOr<Object?> commit(EventManager<void> manager) {
    onStart?.call();
    return completer.future;
  }

  @override
  void onConfirmed(EventManager<void> manager, Object? result) {
    confirmedCount++;
  }

  @override
  void rollback(EventManager<void> manager, Object? snapshot, BaseError error) {
    rolledBackCount++;
    counter[key] = (counter[key] ?? 0) - 1;
  }

  @override
  BaseEvent<void> cloneForRetry() {
    final clone = _FuzzOptimisticEvent(
      key: key,
      policy: policy,
      completer: Completer<Object?>()..complete('retry-ok'),
      counter: counter,
    );
    copyOptimisticStateTo(clone);
    return clone;
  }
}

void main() {
  group('Seeded stateful fuzz tests', () {
    test('Controller stateful fuzz against reference oracle', () {
      const keys = ['a', 'b', 'c', 'd'];

      for (final seed in fuzzSeeds(12, first: 1)) {
        final rng = Random(seed);
        final errors = <Object>[];
        final c = Controller.withErrorHandler((e, _) => errors.add(e));
        final subs = <ListenerSubscription>[];

        // Pool of direct callbacks (deduplicated per notifyListeners call) and
        // separate callbacks for independent listen() subscriptions.
        var activeHits = <int, int>{};
        var activePayloadHits = <int, int>{};
        var subHits = 0;
        late final List<NotificationCallback> voidCbs;
        voidCbs = List<NotificationCallback>.generate(
          6,
          (i) => () {
            activeHits[i] = (activeHits[i] ?? 0) + 1;
            // Re-entrant mutation 15% of the time.
            final r = rng.nextInt(20);
            if (r == 0) {
              c.removeListener(
                voidCbs[rng.nextInt(6)],
                key: keys[rng.nextInt(4)],
              );
            } else if (r == 1 && !c.isDisposed) {
              c.addListener(voidCbs[rng.nextInt(6)], key: keys[rng.nextInt(4)]);
            } else if (r == 2) {
              throw StateError('listener-boom-$i');
            }
          },
        );
        void subCb() => subHits++;
        final payloadCbs = List<KeyValueCallback>.generate(
          4,
          (i) => (key, value) {
            activePayloadHits[i] = (activePayloadHits[i] ?? 0) + 1;
            if (key is List) {
              expect(key.clear, throwsUnsupportedError);
            }
            if (rng.nextInt(12) == 0) {
              throw StateError('payload-boom-$i');
            }
          },
        );

        for (var step = 0; step < 120; step++) {
          final op = rng.nextInt(10);
          switch (op) {
            case 0: // add plain global or keyed
              final cb = voidCbs[rng.nextInt(voidCbs.length)];
              final mode = rng.nextInt(3);
              if (mode == 0) {
                c.addListener(cb);
              } else if (mode == 1) {
                c.addListener(cb, key: keys[rng.nextInt(keys.length)]);
              } else {
                c.addListener(
                  cb,
                  key: [keys[rng.nextInt(4)], keys[rng.nextInt(4)]],
                );
              }
            case 1: // add predicate listener
              final cb = voidCbs[rng.nextInt(voidCbs.length)];
              final mod = rng.nextInt(3) + 1;
              final k = rng.nextBool() ? null : keys[rng.nextInt(keys.length)];
              c.addListener(
                cb,
                key: k,
                predicate: (_, v) {
                  if (rng.nextInt(15) == 0) throw StateError('pred-boom');
                  return v is int && v % mod == 0;
                },
              );
            case 2: // add payload listener
              final cb = payloadCbs[rng.nextInt(payloadCbs.length)];
              final k = rng.nextBool() ? null : keys[rng.nextInt(keys.length)];
              c.addPayloadListener(cb, key: k);
            case 3: // removeListener
              final cb = voidCbs[rng.nextInt(voidCbs.length)];
              final k = rng.nextBool() ? null : keys[rng.nextInt(keys.length)];
              c.removeListener(cb, key: k);
            case 4: // removePayloadListener
              final cb = payloadCbs[rng.nextInt(payloadCbs.length)];
              final k = rng.nextBool() ? null : keys[rng.nextInt(keys.length)];
              c.removePayloadListener(cb, key: k);
            case 5: // listen subscription (independent handle per call)
              final k = rng.nextBool() ? null : keys[rng.nextInt(keys.length)];
              subs.add(c.listen(subCb, key: k));
            case 6: // dispose random subscription
              if (subs.isNotEmpty) {
                subs.removeAt(rng.nextInt(subs.length)).dispose();
              }
            case 7: // notify global / single / multi
              activeHits = <int, int>{};
              activePayloadHits = <int, int>{};
              final notifyKind = rng.nextInt(4);
              if (notifyKind == 0) {
                c.notifyListeners(value: step);
              } else if (notifyKind == 1) {
                c.notifyListeners(key: keys[rng.nextInt(4)], value: step);
              } else if (notifyKind == 2) {
                c.notifyListeners(
                  key: [keys[rng.nextInt(4)], keys[rng.nextInt(4)], null],
                  value: step,
                );
              } else {
                c.notifyListeners(key: const <Object?>[], value: step);
              }
              // Invariant: each registered callback ran at most once per
              // notifyListeners call.
              for (final count in activeHits.values) {
                expect(
                  count,
                  lessThanOrEqualTo(1),
                  reason: 'seed=$seed step=$step',
                );
              }
              for (final count in activePayloadHits.values) {
                expect(
                  count,
                  lessThanOrEqualTo(1),
                  reason: 'seed=$seed step=$step',
                );
              }
            case 8: // applyConfigured
              final before = c.changeVersion;
              c.applyConfigured(() {
                c.notifyListeners(key: keys[rng.nextInt(4)], value: step);
              });
              expect(c.changeVersion, greaterThanOrEqualTo(before));
            case 9: // consistency check
              final totalKeyed = keys.fold<int>(
                0,
                (sum, k) => sum + c.keyedListenersCount(k),
              );
              expect(
                c.hasListeners,
                c.globalListenersCount > 0 || totalKeyed > 0,
                reason: 'seed=$seed step=$step',
              );
          }
        }

        c.dispose();
        expect(c.isDisposed, isTrue);
        expect(c.hasListeners, isFalse);
        expect(c.globalListenersCount, 0);
        for (final k in keys) {
          expect(c.keyedListenersCount(k), 0);
        }
        // Disposing remaining subscriptions after controller dispose is safe.
        for (final s in subs) {
          s.dispose();
        }
        // Notify after dispose is a no-op.
        activeHits = <int, int>{};
        final subHitsBefore = subHits;
        c.notifyListeners(key: keys, value: 999);
        expect(activeHits, isEmpty);
        expect(subHits, subHitsBefore);
      }
    });

    test(
      'EventManager(Keyed) + OperationTracker + OptimisticEvent stateful fuzz',
      () async {
        const keys = ['k0', 'k1', 'k2', 'k3'];
        const policies = KeyConflictPolicy.values;

        for (final seed in fuzzSeeds(8, first: 1)) {
          final rng = Random(seed);
          final manager = EventManager<void>(
            mode: Keyed(maxConcurrency: rng.nextInt(3) + 1),
          );
          final ops = manager.operations;
          final openCompleters = <Completer<Object?>>[];
          final startedCompleters = Set<Completer<Object?>>.identity();
          final futures = <Future<Object?>>[];
          final optimisticCounter = <Object, int>{};
          final events = <BaseEvent<void>>[];

          var trackerNotifies = 0;
          ops.addListener(() {
            trackerNotifies++;
            // Snapshot consistency invariants on every notification.
            expect(ops.hasActive, ops.activeKeys.isNotEmpty);
            expect(ops.hasFailed, ops.failedOperations.isNotEmpty);
            for (final k in keys) {
              final snap = ops.statusOf(k);
              expect(snap.isBusy, ops.isKeyBusy(k));
              expect(snap.hasError, ops.hasErrorFor(k));
            }
          });

          void trackResult(FutureOr<Object?> res) {
            if (res is Future<Object?>) {
              futures.add(res.catchError((Object _) => null));
            }
          }

          for (var step = 0; step < 60; step++) {
            final op = rng.nextInt(10);
            switch (op) {
              case 0:
              case 1:
              case 2: // enqueue keyed async/sync event
                final isAsync = rng.nextBool();
                final comp = isAsync ? Completer<Object?>() : null;
                if (comp != null) openCompleters.add(comp);
                final event = _FuzzKeyedEvent(
                  id: step,
                  key: keys[rng.nextInt(keys.length)],
                  policy: policies[rng.nextInt(policies.length)],
                  completer: comp,
                  syncResult: 'ok-$step',
                  syncFail: !isAsync && rng.nextInt(3) == 0,
                  onStart: comp == null
                      ? null
                      : () => startedCompleters.add(comp),
                  token: rng.nextBool() ? EventToken() : null,
                );
                events.add(event);
                trackResult(manager.enqueue(event));
              case 3: // enqueue keyless event
                final isAsync = rng.nextBool();
                final comp = isAsync ? Completer<Object?>() : null;
                if (comp != null) openCompleters.add(comp);
                final event = _FuzzKeyedEvent(
                  id: step,
                  key: null,
                  policy: null,
                  completer: comp,
                  syncResult: 'keyless-$step',
                  syncFail: false,
                  onStart: comp == null
                      ? null
                      : () => startedCompleters.add(comp),
                );
                trackResult(manager.enqueue(event));
              case 4: // enqueue optimistic event
                final comp = Completer<Object?>();
                openCompleters.add(comp);
                final opt = _FuzzOptimisticEvent(
                  key: keys[rng.nextInt(keys.length)],
                  policy: policies[rng.nextInt(policies.length)],
                  completer: comp,
                  counter: optimisticCounter,
                  onStart: () => startedCompleters.add(comp),
                );
                trackResult(manager.enqueue(opt));
              case 5: // settle a random open completer
                if (openCompleters.isNotEmpty) {
                  final comp = openCompleters.removeAt(
                    rng.nextInt(openCompleters.length),
                  );
                  if (!comp.isCompleted) {
                    if (rng.nextInt(3) == 0 &&
                        startedCompleters.contains(comp)) {
                      comp.completeError(StateError('async-fail-$step'));
                    } else {
                      comp.complete('done-$step');
                    }
                  }
                }
                await Future<void>.delayed(Duration.zero);
              case 6: // cancelKey / cancel event
                if (rng.nextBool()) {
                  ops.cancelKey(keys[rng.nextInt(keys.length)]);
                } else if (events.isNotEmpty) {
                  events[rng.nextInt(events.length)].cancel();
                }
              case 7: // retryKey or dismissKey
                final k = keys[rng.nextInt(keys.length)];
                if (rng.nextBool()) {
                  trackResult(ops.retryKey(k));
                } else {
                  ops.dismissKey(k);
                }
              case 8: // pause / resume
                if (manager.isPaused) {
                  manager.resumeEvents();
                } else {
                  manager.pauseEvents();
                }
              case 9: // let microtasks & event turns make progress
                if (manager.isPaused) manager.resumeEvents();
                await Future<void>.delayed(Duration.zero);
            }
          }

          // Resume and settle every remaining completer so everything drains.
          if (manager.isPaused) manager.resumeEvents();
          for (final comp in openCompleters) {
            if (!comp.isCompleted) comp.complete('drain');
          }
          await Future.wait(futures).timeout(const Duration(seconds: 5));
          await Future<void>.delayed(const Duration(milliseconds: 5));

          expect(
            ops.hasActive,
            isFalse,
            reason: 'seed=$seed active=${ops.activeKeys}',
          );
          expect(manager.queueLength, 0, reason: 'seed=$seed');
          expect(trackerNotifies, greaterThan(0));

          await manager.disposeAsync().timeout(const Duration(seconds: 5));
          expect(manager.isDisposed, isTrue);
          expect(ops.isDisposed, isTrue);
          expect(ops.hasListeners, isFalse);
          expect(ops.hasActive, isFalse);
          expect(ops.hasFailed, isFalse);
        }
      },
    );

    test('UndoHistoryStore stateful fuzz against reference oracle', () async {
      expect(() => UndoHistoryStore<int>(maxEntries: 0), throwsArgumentError);
      for (final maxEntries in [1, 3, 5, 20]) {
        for (final seed in fuzzSeeds(6, first: 1)) {
          final rng = Random(seed * 31 + maxEntries);
          final refUndo = <int>[];
          final refRedo = <int>[];
          var changeNotifications = 0;

          final store = UndoHistoryStore<int>(
            maxEntries: maxEntries,
            maxBatchSize: 2,
            turnBudget: const Duration(days: 1),
            onChanged: () => changeNotifications++,
          );

          void checkOracle(String where) {
            expect(store.undoCount, refUndo.length, reason: where);
            expect(store.redoCount, refRedo.length, reason: where);
            expect(store.canUndo, refUndo.isNotEmpty, reason: where);
            expect(store.canRedo, refRedo.isNotEmpty, reason: where);
            expect(store.undoEntries, refUndo, reason: where);
            expect(store.redoEntries, refRedo, reason: where);
            expect(store.isBusy, isFalse, reason: where);
          }

          for (var step = 0; step < 80; step++) {
            final op = rng.nextInt(6);
            final tag = 'max=$maxEntries seed=$seed step=$step op=$op';
            switch (op) {
              case 0:
              case 1: // record
                final v = step;
                final merge = rng.nextBool() && refUndo.isNotEmpty;
                store.record(
                  v,
                  merge: merge ? (prev, next) => prev + next : null,
                );
                refRedo.clear();
                if (merge) {
                  refUndo[refUndo.length - 1] = refUndo.last + v;
                } else {
                  refUndo.add(v);
                  if (refUndo.length > maxEntries) {
                    refUndo.removeAt(0);
                  }
                }
                checkOracle(tag);
              case 2: // undo (possibly multi-step)
                final count = rng.nextInt(3) + 1;
                final failAt = rng.nextInt(5) == 0 ? 1 : -1;
                var seen = 0;
                if (failAt == 1 && refUndo.isNotEmpty) {
                  await expectLater(
                    store.undo((entry) {
                      seen++;
                      if (seen == failAt) throw StateError('undo-err');
                    }, count: count),
                    throwsStateError,
                  );
                } else {
                  final done = await store.undo((entry) {
                    expect(entry, refUndo.removeLast(), reason: tag);
                    refRedo.add(entry);
                  }, count: count);
                  expect(done, lessThanOrEqualTo(count));
                }
                checkOracle(tag);
              case 3: // redo (possibly multi-step)
                final count = rng.nextInt(3) + 1;
                final done = await store.redo((entry) {
                  expect(entry, refRedo.removeLast(), reason: tag);
                  refUndo.add(entry);
                }, count: count);
                expect(done, lessThanOrEqualTo(count));
                checkOracle(tag);
              case 4: // clearRedo
                store.clearRedo();
                refRedo.clear();
                checkOracle(tag);
              case 5: // clear
                store.clear();
                refUndo.clear();
                refRedo.clear();
                checkOracle(tag);
            }
          }

          store.dispose();
          expect(store.isDisposed, isTrue);
          expect(store.undoCount, 0);
          expect(store.redoCount, 0);
          expect(changeNotifications, greaterThanOrEqualTo(0));
        }
      }
    });

    test('DisposalScope cyclic & mixed sync/async graph fuzz', () async {
      for (final seed in fuzzSeeds(10, first: 1)) {
        final rng = Random(seed);
        final scopes = List<DisposalScope>.generate(6, (_) => DisposalScope());
        final runCounts = <int, int>{};
        final regs = <DisposalRegistration>[];
        var id = 0;

        for (final scope in scopes) {
          final count = rng.nextInt(6) + 1;
          for (var i = 0; i < count; i++) {
            final kind = rng.nextInt(4);
            final myId = id++;
            runCounts[myId] = 0;
            switch (kind) {
              case 0: // sync cleanup
                regs.add(
                  scope.add(() => runCounts[myId] = runCounts[myId]! + 1),
                );
              case 1: // async cleanup
                regs.add(
                  scope.add(() async {
                    runCounts[myId] = runCounts[myId]! + 1;
                    await Future<void>.delayed(Duration.zero);
                  }),
                );
              case 2: // cross-scope or self-scope cycle edge
                final target = scopes[rng.nextInt(scopes.length)];
                regs.add(
                  scope.add(() {
                    runCounts[myId] = runCounts[myId]! + 1;
                    return target.dispose();
                  }),
                );
              case 3: // throwing sync cleanup
                regs.add(
                  scope.add(() {
                    runCounts[myId] = runCounts[myId]! + 1;
                    throw StateError('cleanup-$myId');
                  }),
                );
            }
          }
        }

        // Early-dispose a few random registrations.
        for (var i = 0; i < 4 && regs.isNotEmpty; i++) {
          final reg = regs.removeAt(rng.nextInt(regs.length));
          try {
            await reg.dispose().timeout(const Duration(seconds: 2));
          } on Object {
            // Expected for throwing cleanups.
          }
        }

        // Dispose every scope — must NEVER deadlock!
        for (final scope in scopes) {
          try {
            await scope.dispose().timeout(const Duration(seconds: 2));
          } on DisposalException {
            // Expected when throwing cleanups ran.
          }
          expect(scope.isDisposed, isTrue, reason: 'seed=$seed');
          expect(scope.registrationCount, 0, reason: 'seed=$seed');
        }

        // Invariant: every cleanup ran exactly once!
        for (final entry in runCounts.entries) {
          expect(entry.value, 1, reason: 'seed=$seed id=${entry.key}');
        }
      }
    });
  });
}
