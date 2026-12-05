import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  group('DisposalScope re-entrant and mixed sync/async coverage', () {
    test(
      'captures re-entrant sync failure on both sync and async scope disposal',
      () async {
        // Sync path: reg1 fails synchronously via re-entrant reg1.dispose()
        // inside reg2's cleanup.
        final syncScope = DisposalScope();
        final err1 = StateError('reentrant sync fail');
        final reg1 = syncScope.add(() => throw err1);
        syncScope.add(() {
          // Trigger reg1 synchronously and swallow its returned error future so
          // the scope itself still observes reg1._syncFailure.
          unawaited(reg1.dispose().catchError((Object _) {}));
        });
        await expectLater(
          syncScope.dispose(),
          throwsA(
            isA<DisposalException>().having(
              (e) => e.failures.map((f) => f.error),
              'errors',
              contains(err1),
            ),
          ),
        );

        // Async path: an async cleanup runs first (creating asyncSlots), then a
        // later registration triggers re-entrant sync failure on regA, plus
        // re-entrant async cleanup on regB.
        final asyncScope = DisposalScope();
        final gate1 = Completer<void>();
        final gate2 = Completer<void>();
        final errA = StateError('reentrant sync after async');
        final regA = asyncScope.add(() => throw errA);
        final regB = asyncScope.add(() => gate2.future);
        asyncScope
          ..add(() {
            unawaited(regA.dispose().catchError((Object _) {}));
            unawaited(regB.dispose());
          })
          ..add(() => gate1.future);
        final disposal = asyncScope.dispose();
        gate1.complete();
        gate2.complete();
        await expectLater(
          disposal,
          throwsA(
            isA<DisposalException>().having(
              (e) => e.failures.map((f) => f.error),
              'errors',
              orderedEquals([errA]),
            ),
          ),
        );
      },
    );

    test(
      'registration.dispose after scope sync failure returns the captured '
      'error',
      () async {
        final scope = DisposalScope();
        final err = StateError('sync boom');
        final reg = scope.add(() => throw err);
        await expectLater(scope.dispose(), throwsA(isA<DisposalException>()));
        // Calling reg.dispose() after scope recorded _syncFailure replays err.
        await expectLater(reg.dispose(), throwsA(same(err)));
      },
    );

    test(
      'disposeSync with both sync failure and async cleanup throws StateError '
      'and aggregates both',
      () async {
        final scope = DisposalScope();
        final gate = Completer<void>();
        final syncErr = StateError('sync fail');
        final asyncErr = ArgumentError('async fail');
        scope
          ..add(() => throw syncErr)
          ..add(() => gate.future);
        expect(scope.disposeSync, throwsStateError);
        // scope.dispose() returns the pending async disposal future which
        // aggregates both the sync failure and the async failure.
        final pending = scope.dispose();
        gate.completeError(asyncErr);
        await expectLater(
          pending,
          throwsA(
            isA<DisposalException>().having(
              (e) => e.failures.map((f) => f.error),
              'errors',
              orderedEquals([asyncErr, syncErr]),
            ),
          ),
        );
      },
    );
  });

  group('UndoHistoryStore Zone.root, clearRedo, and async yield coverage', () {
    test('uses shared root-zone futures when invoked in Zone.root', () async {
      final history = UndoHistoryStore<int>()..record(1);
      addTearDown(history.dispose);

      // Count 0 in Zone.root returns cached _rootFutureZero.
      final fZeroA = Zone.root.run(() => history.undo((_) {}, count: 0));
      final fZeroB = Zone.root.run(() => history.undo((_) {}, count: 0));
      expect(identical(fZeroA, fZeroB), isTrue);
      expect(await fZeroA, 0);

      // Count 1 sync undo in Zone.root returns cached _rootFutureOne.
      final fOneA = Zone.root.run(() => history.undo((_) {}));
      expect(await fOneA, 1);

      // Count > 1 sync redo with 1 entry in Zone.root returns cached
      // _rootFutureOne.
      final fOneB = Zone.root.run(() => history.redo((_) {}, count: 3));
      expect(identical(fOneA, fOneB), isTrue);
      expect(await fOneB, 1);
    });

    test(
      'sync count==1 and count>1 redo keep completed entry when action calls '
      'clearRedo',
      () async {
        final h1 = UndoHistoryStore<int>()..record(10);
        addTearDown(h1.dispose);
        await h1.undo((_) {});
        expect(
          await h1.redo((_) => h1.clearRedo()),
          1,
        );
        expect(h1.undoEntries, [10]);
        expect(h1.redoEntries, isEmpty);

        final h2 = UndoHistoryStore<int>()
          ..record(1)
          ..record(2);
        addTearDown(h2.dispose);
        await h2.undo((_) {}, count: 2);
        expect(
          await h2.redo((_) => h2.clearRedo(), count: 2),
          1,
        );
        expect(h2.undoEntries, [1]);
        expect(h2.redoEntries, isEmpty);
      },
    );

    test(
      'async multi-item undo/redo yields on maxBatchSize and handles '
      'clear/clearRedo/errors',
      () async {
        // First action async + maxBatchSize == 1 triggers immediate yield after
        // pending.
        final h1 = UndoHistoryStore<int>(
          maxBatchSize: 1,
          turnBudget: const Duration(days: 1),
        );
        addTearDown(h1.dispose);
        [1, 2, 3].forEach(h1.record);
        final done = <int>[];
        expect(
          await h1.undo((e) async {
            await Future<void>.delayed(Duration.zero);
            done.add(e);
          }, count: 3),
          3,
        );
        expect(done, [3, 2, 1]);

        // Clear during yield after first async item stops the batch cleanly.
        final hClear = UndoHistoryStore<int>(
          maxBatchSize: 1,
          turnBudget: const Duration(days: 1),
          turnScheduler: (cb) {
            return Timer(const Duration(milliseconds: 5), cb).cancel;
          },
        );
        addTearDown(hClear.dispose);
        [1, 2].forEach(hClear.record);
        final gate = Completer<void>();
        final pendingClear = hClear.undo((_) => gate.future, count: 2);
        gate.complete();
        await Future<void>.delayed(Duration.zero);
        hClear.clear();
        expect(await pendingClear, 1);

        // Async redo where 2nd item in loop calls clearRedo.
        final hRedo = UndoHistoryStore<int>(
          maxBatchSize: 10,
          turnBudget: const Duration(days: 1),
        );
        addTearDown(hRedo.dispose);
        [1, 2, 3].forEach(hRedo.record);
        await hRedo.undo((_) {}, count: 3);
        var step = 0;
        expect(
          await hRedo.redo((_) async {
            step++;
            await Future<void>.delayed(Duration.zero);
            if (step == 2) hRedo.clearRedo();
          }, count: 3),
          2,
        );
        expect(hRedo.undoEntries, [1, 2]);
        expect(hRedo.redoEntries, isEmpty);

        // Sync batch yields into _yieldAndContinueAsync, then hits clearRedo
        // and error paths.
        final hYieldRedo = UndoHistoryStore<int>(
          maxBatchSize: 1,
          turnBudget: const Duration(days: 1),
        );
        addTearDown(hYieldRedo.dispose);
        [1, 2, 3].forEach(hYieldRedo.record);
        await hYieldRedo.undo((_) {}, count: 3);
        var yStep = 0;
        expect(
          await hYieldRedo.redo((_) {
            yStep++;
            if (yStep == 2) hYieldRedo.clearRedo();
          }, count: 3),
          2,
        );
        expect(hYieldRedo.undoEntries, [1, 2]);

        final hYieldErr = UndoHistoryStore<int>(
          maxBatchSize: 1,
          turnBudget: const Duration(days: 1),
        );
        addTearDown(hYieldErr.dispose);
        [1, 2].forEach(hYieldErr.record);
        var errStep = 0;
        await expectLater(
          hYieldErr.undo((_) {
            errStep++;
            if (errStep == 2) throw StateError('after yield');
          }, count: 2),
          throwsStateError,
        );
        expect(hYieldErr.undoEntries, [1]);
        expect(hYieldErr.redoEntries, [2]);
      },
    );
  });

  group(
    'MemoizationCache LRU pending eviction, mutation version, and re-entrant '
    'completer',
    () {
      test('allocates new node when oldest LRU entry is still '
          'pending', () async {
        final cache = MemoizationCache<String, int>(maxEntries: 1);
        addTearDown(cache.dispose);
        final gate = Completer<int>();
        final f1 = cache.run('a', () => gate.future);
        // Oldest ('a') is pending so cannot be recycled -> new node is created.
        final f2 = cache.run('b', () => 2);
        expect(await f2, 2);
        gate.complete(1);
        expect(await f1, 1);
      });

      test(
        'handles re-entrant cache mutation and re-entrant same-key calls '
        'during sync compute',
        () async {
          // Mutate cache inside sync compute with ttl == Duration.zero and ttl
          // > 0.
          final cache = MemoizationCache<String, int>();
          addTearDown(cache.dispose);
          final vZero = await cache.run(
            'kZero',
            () {
              unawaited(cache.run('side', () => 99));
              return 1;
            },
            ttl: Duration.zero,
          );
          expect(vZero, 1);

          final vTtl = await cache.run(
            'kTtl',
            () {
              unawaited(cache.run('side2', () => 100));
              return 2;
            },
            ttl: const Duration(seconds: 10),
          );
          expect(vTtl, 2);

          // Re-entrant run for the SAME key during sync compute allocates
          // node.completer; outer sync return completes it.
          Future<int>? innerFuture;
          final outerFuture = cache.run('reentrant-ok', () {
            innerFuture = cache.run('reentrant-ok', () => 999);
            return 7;
          });
          expect(await outerFuture, 7);
          expect(await innerFuture, 7);

          // Re-entrant run for the SAME key when outer sync compute throws.
          Future<int>? innerErrFuture;
          final outerErrFuture = cache.run('reentrant-err', () {
            innerErrFuture = cache.run('reentrant-err', () => 999);
            throw StateError('sync compute boom');
          });
          await expectLater(outerErrFuture, throwsStateError);
          await expectLater(innerErrFuture, throwsStateError);

          // Re-entrant run for the SAME key when custom clock throws after
          // compute returns a sync value (hits lines 316-317).
          var shouldThrowClock = false;
          final clockCache = MemoizationCache<String, int>(
            clock: () {
              if (shouldThrowClock) throw StateError('clock boom');
              return Duration.zero;
            },
          );
          addTearDown(clockCache.dispose);
          Future<int>? innerClockErr;
          final outerClockErr = clockCache.run(
            'clock-fail',
            () {
              innerClockErr = clockCache.run('clock-fail', () => 0);
              shouldThrowClock = true;
              return 5;
            },
            ttl: const Duration(seconds: 5),
          );
          await expectLater(outerClockErr, throwsStateError);
          await expectLater(innerClockErr, throwsStateError);
        },
      );
    },
  );

  group(
    'Debouncer cross-zone arming and Throttler timer-failure edge cases',
    () {
      test(
        'instance and static Debouncer re-arm immediately when called from a '
        'different zone',
        () async {
          final completer1 = Completer<int>();
          final d = Debouncer(const Duration(milliseconds: 10));
          addTearDown(d.dispose);

          d.call(() => completer1.complete(1));
          // Before microtask runs, call again from a forked zone -> arms
          // immediately.
          runZoned(() {
            d.call(() => completer1.complete(2));
          });
          expect(
            await completer1.future.timeout(const Duration(seconds: 2)),
            2,
          );

          final completer2 = Completer<int>();
          const tag = 'cross-zone-debounce-test';
          addTearDown(() => Debouncer.cancel(tag));
          Debouncer.debounce(
            tag,
            const Duration(milliseconds: 10),
            () => completer2.complete(1),
          );
          runZoned(() {
            Debouncer.debounce(
              tag,
              const Duration(milliseconds: 10),
              () => completer2.complete(2),
            );
          });
          expect(
            await completer2.future.timeout(const Duration(seconds: 2)),
            2,
          );
        },
      );

      test(
        'Throttler cleans up operation when zone createTimer throws '
        'synchronously',
        () {
          const tag = 'throwing-timer-throttle';
          addTearDown(() => Throttler.cancel(tag));
          final spec = ZoneSpecification(
            createTimer: (_, _, _, _, _) => throw StateError('timer denied'),
          );
          runZoned(
            () {
              expect(
                () => Throttler.throttle(
                  tag,
                  const Duration(milliseconds: 10),
                  () => fail('must not run'),
                ),
                throwsStateError,
              );
            },
            zoneSpecification: spec,
          );
          expect(Throttler.count(), 0);
        },
      );
    },
  );
}
