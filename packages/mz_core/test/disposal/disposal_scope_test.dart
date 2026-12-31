import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  test('release during failed partial attachment removes late callback', () {
    final callbacks = <void Function()>[];
    final error = StateError('late add failure');
    final binding = ListenerSubscription(
      removeListener: callbacks.remove,
      listener: () => fail('Retired callback'),
    );
    expect(
      () => binding.attach((callback) {
        binding.dispose();
        callbacks.add(callback);
        throw error;
      }),
      throwsA(same(error)),
    );
    expect(callbacks, isEmpty);
    expect(binding.isDisposed, isTrue);
  });

  test('direct listener subscription attaches once and releases once', () {
    final callbacks = <void Function()>[];
    var calls = 0;
    final binding = ListenerSubscription(
      removeListener: callbacks.remove,
      listener: () => calls++,
    )..attach(callbacks.add);
    callbacks.single();
    expect(calls, 1);
    expect(binding.isDisposed, isFalse);
    expect(() => binding.attach(callbacks.add), throwsStateError);
    binding
      ..dispose()
      ..dispose();
    expect(binding.isDisposed, isTrue);
    expect(callbacks, isEmpty);
    expect(() => binding.attach(callbacks.add), throwsStateError);
  });

  test('released detached subscription cannot subsequently attach', () {
    final callbacks = <void Function()>[];
    final binding = ListenerSubscription(
      removeListener: callbacks.remove,
      listener: () {},
    )..dispose();
    expect(() => binding.attach(callbacks.add), throwsStateError);
    expect(callbacks, isEmpty);
  });

  for (final addBeforeError in [false, true]) {
    test(
      'failed source add rolls back exactly its subscription ($addBeforeError)',
      () {
        final scope = DisposalScope();
        final error = StateError('add failed');
        void listener() {}
        final source = _FailingSource(error, addBeforeError: addBeforeError)
          ..listeners.add(listener);
        expect(() => scope.listen(source, listener), throwsA(same(error)));
        expect(source.listeners, [listener]);
        expect(scope.registrationCount, 0);
      },
    );
  }

  test('registration and rollback failures retain both original errors', () {
    final scope = DisposalScope();
    final error = StateError('add failed');
    final rollback = StateError('rollback failed');
    final source = _FailingSource(error, addBeforeError: true)
      ..rollbackError = rollback;
    expect(
      () => scope.listen(source, () {}),
      throwsA(
        isA<DisposalException>().having(
          (failure) => failure.failures.map((entry) => entry.error),
          'original failures',
          orderedEquals([error, rollback]),
        ),
      ),
    );
    expect(scope.registrationCount, 0);
  });

  test(
    'failed removal deactivates a subscription retained by a faulty source',
    () async {
      final scope = DisposalScope();
      final source = _StubbornSource();
      var calls = 0;
      scope.listen(source, () => calls++);
      source.notify();
      expect(calls, 1);
      await expectLater(scope.dispose(), throwsA(isA<DisposalException>()));
      source.notify();
      expect(calls, 1);
    },
  );

  test('disposes synchronously in reverse order and only once', () async {
    final scope = DisposalScope();
    final calls = <int>[];
    scope
      ..add(() => calls.add(1))
      ..add(() => calls.add(2));
    final first = scope.dispose();
    expect(calls, [2, 1]);
    expect(scope.isDisposed, isTrue);
    expect(identical(first, scope.dispose()), isTrue);
    await first;
    expect(scope.registrationCount, 0);
    expect(() => scope.add(() {}), throwsStateError);
  });

  test('early release runs once and removes retained registration', () async {
    final scope = DisposalScope();
    var calls = 0;
    final registration = scope.add(() => calls++);
    final first = registration.dispose();
    expect(calls, 1);
    expect(scope.registrationCount, 0);
    expect(identical(first, registration.dispose()), isTrue);
    await first;
    await scope.dispose();
    expect(calls, 1);
  });

  test(
    'waits for async cleanup without delaying synchronous removal',
    () async {
      final scope = DisposalScope();
      final gate = Completer<void>();
      var removed = false;
      scope
        ..add(() => removed = true)
        ..add(() => gate.future);
      var finished = false;
      final disposal = scope.dispose().then((_) => finished = true);
      expect(removed, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(finished, isFalse);
      gate.complete();
      await disposal;
      expect(finished, isTrue);
    },
  );

  test(
    'collects sync and async failures and continues every cleanup',
    () async {
      final scope = DisposalScope();
      final syncError = StateError('sync');
      final asyncError = ArgumentError('async');
      var cleaned = false;
      scope
        ..add(() => cleaned = true)
        ..add(() => throw syncError)
        ..add(() => Future<void>.error(asyncError));
      await expectLater(
        scope.dispose(),
        throwsA(
          isA<DisposalException>().having(
            (error) => error.failures.map((failure) => failure.error),
            'errors',
            orderedEquals([asyncError, syncError]),
          ),
        ),
      );
      expect(cleaned, isTrue);
      expect(scope.registrationCount, 0);
    },
  );

  test('listener registration releases the caller-owned source', () async {
    final source = Controller();
    final scope = DisposalScope();
    var calls = 0;
    scope.listen(source, () => calls++);
    source.notifyListeners();
    expect(calls, 1);
    final disposal = scope.dispose();
    expect(source.globalListenersCount, 0);
    source.notifyListeners();
    expect(calls, 1);
    await disposal;
    expect(source.isDisposed, isFalse);
    expect(() => scope.listen(source, () {}), throwsStateError);
    expect(source.globalListenersCount, 0);
    source.dispose();
  });

  test('reentrant cleanup can release another registration once', () async {
    final scope = DisposalScope();
    var calls = 0;
    final earlier = scope.add(() => calls++);
    scope.add(earlier.dispose);
    await scope.dispose();
    expect(calls, 1);
    expect(scope.registrationCount, 0);
  });

  test(
    'subscription rolls back when source closes scope during registration',
    () async {
      final scope = DisposalScope();
      final source = _ClosingSource(scope);
      expect(() => scope.listen(source, () {}), throwsStateError);
      expect(source.listeners, isEmpty);
      expect(scope.registrationCount, 0);
      await scope.dispose();
    },
  );

  test(
    're-entrant scope.dispose() and reg.dispose() return the real shared '
    'future (never an already-completed sentinel)',
    () async {
      // 1. Re-entrant scope.dispose() during async + failing cleanup.
      final gate = Completer<void>();
      final scope1 = DisposalScope();
      Future<void>? reentrantScopeFuture;
      scope1
        ..add(() => gate.future)
        ..add(() {
          reentrantScopeFuture = scope1.dispose();
          throw StateError('sync-fail');
        });
      final outerScopeFuture = scope1.dispose();
      expect(identical(reentrantScopeFuture, outerScopeFuture), isTrue);

      var reentrantSettledEarly = false;
      unawaited(
        reentrantScopeFuture!.then(
          (_) => reentrantSettledEarly = true,
          onError: (_) => reentrantSettledEarly = true,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(reentrantSettledEarly, isFalse);

      gate.complete();
      await expectLater(
        outerScopeFuture,
        throwsA(
          isA<DisposalException>().having(
            (e) => e.failures.map((f) => f.error),
            'errors',
            [isA<StateError>()],
          ),
        ),
      );
      await expectLater(
        reentrantScopeFuture,
        throwsA(isA<DisposalException>()),
      );

      // 2. Re-entrant scope.dispose() during sync-only failing cleanup.
      final scope2 = DisposalScope();
      Future<void>? reentrantSyncFail;
      scope2.add(() {
        reentrantSyncFail = scope2.dispose();
        throw ArgumentError('sync-only');
      });
      final outerSyncFail = scope2.dispose();
      expect(identical(reentrantSyncFail, outerSyncFail), isTrue);
      await expectLater(outerSyncFail, throwsA(isA<DisposalException>()));

      // 3. Re-entrant reg.dispose() during async cleanup.
      final regGate = Completer<void>();
      final scope3 = DisposalScope();
      Future<void>? reentrantRegFuture;
      late final DisposalRegistration reg;
      reg = scope3.add(() {
        reentrantRegFuture = reg.dispose();
        return regGate.future;
      });
      final outerRegFuture = reg.dispose();
      expect(identical(reentrantRegFuture, outerRegFuture), isTrue);

      var regSettledEarly = false;
      unawaited(
        reentrantRegFuture!.then(
          (_) => regSettledEarly = true,
          onError: (_) => regSettledEarly = true,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(regSettledEarly, isFalse);

      regGate.completeError(StateError('reg-async-boom'));
      await expectLater(outerRegFuture, throwsStateError);
      await expectLater(reentrantRegFuture, throwsStateError);

      // 4. Re-entrant reg.dispose() during sync throwing cleanup.
      final scope4 = DisposalScope();
      Future<void>? reentrantRegSyncFail;
      late final DisposalRegistration regSync;
      regSync = scope4.add(() {
        reentrantRegSyncFail = regSync.dispose();
        throw const FormatException('reg-sync-boom');
      });
      final outerRegSyncFail = regSync.dispose();
      expect(identical(reentrantRegSyncFail, outerRegSyncFail), isTrue);
      await expectLater(outerRegSyncFail, throwsFormatException);
    },
  );

  test(
    'disposeSync aggregates failures and rejects async cleanups from '
    're-entrantly disposed registrations',
    () async {
      // 1. Re-entrant r1.dispose() throws synchronously -> disposeSync throws
      // DisposalException containing r1's failure.
      final scopeSync = DisposalScope();
      final r1 = scopeSync.add(() => throw StateError('r1-sync-boom'));
      scopeSync.add(() {
        unawaited(r1.dispose());
      });
      expect(
        scopeSync.disposeSync,
        throwsA(
          isA<DisposalException>().having(
            (e) => e.failures.map((f) => f.error),
            'errors',
            [isA<StateError>()],
          ),
        ),
      );

      // 2. Re-entrant r1.dispose() returns an async Future -> disposeSync
      // throws StateError and scope.dispose() awaits r1's async completion.
      final asyncGate = Completer<void>();
      final scopeAsync = DisposalScope();
      final rAsync = scopeAsync.add(() => asyncGate.future);
      Future<void>? reentrantScopeFut;
      scopeAsync.add(() {
        reentrantScopeFut = scopeAsync.dispose();
        unawaited(rAsync.dispose());
      });
      expect(scopeAsync.disposeSync, throwsStateError);
      expect(identical(reentrantScopeFut, scopeAsync.dispose()), isTrue);
      asyncGate.complete();
      await scopeAsync.dispose();

      // 3. Re-entrant r1.dispose() succeeds synchronously (even with its own
      // re-entrant reg.dispose()) -> disposeSync completes cleanly without
      // false-positive StateError.
      final scopeOk = DisposalScope();
      late final DisposalRegistration rOk;
      rOk = scopeOk.add(() {
        unawaited(rOk.dispose());
      });
      scopeOk.add(() {
        unawaited(rOk.dispose());
      });
      expect(scopeOk.disposeSync, returnsNormally);
      await scopeOk.dispose();
    },
  );

  test(
    're-entrant reg.dispose() + sync throw inside dispose() and disposeSync() '
    'leaks zero uncaught zone errors',
    () async {
      final uncaught = <Object>[];
      await runZonedGuarded(() async {
        // 1. Inside scope.dispose()
        final scopeAsync = DisposalScope();
        final err1 = StateError('reentrant-dispose-boom');
        late final DisposalRegistration reg1;
        reg1 = scopeAsync.add(() {
          unawaited(reg1.dispose());
          throw err1;
        });
        await expectLater(
          scopeAsync.dispose(),
          throwsA(
            isA<DisposalException>().having(
              (e) => e.failures.map((f) => f.error),
              'errors',
              [same(err1)],
            ),
          ),
        );

        // 2. Inside scope.disposeSync()
        final scopeSync = DisposalScope();
        final err2 = StateError('reentrant-disposeSync-boom');
        late final DisposalRegistration reg2;
        reg2 = scopeSync.add(() {
          unawaited(reg2.dispose());
          throw err2;
        });
        expect(
          scopeSync.disposeSync,
          throwsA(
            isA<DisposalException>().having(
              (e) => e.failures.map((f) => f.error),
              'errors',
              [same(err2)],
            ),
          ),
        );

        // 3. Re-entrant scope.dispose() + sync throw inside scope.disposeSync()
        final scopeSelf = DisposalScope();
        final err3 = StateError('reentrant-scope-disposeSync-boom');
        scopeSelf.add(() {
          unawaited(scopeSelf.dispose());
          throw err3;
        });
        expect(
          scopeSelf.disposeSync,
          throwsA(
            isA<DisposalException>().having(
              (e) => e.failures.map((f) => f.error),
              'errors',
              [same(err3)],
            ),
          ),
        );

        await Future<void>.delayed(Duration.zero);
      }, (error, _) => uncaught.add(error));

      expect(uncaught, isEmpty);
    },
  );

  test(
    'disposeSync preserves reverse registration order when mixing sync and '
    'async failures',
    () async {
      // Case 1: r1 sync fail, r2 async fail -> [r2, r1].
      final scope1 = DisposalScope();
      final r1Err = StateError('r1-sync');
      final r2Err = ArgumentError('r2-async');
      scope1
        ..add(() => throw r1Err)
        ..add(() => Future<void>.error(r2Err));
      expect(scope1.disposeSync, throwsStateError);
      await expectLater(
        scope1.dispose(),
        throwsA(
          isA<DisposalException>().having(
            (e) => e.failures.map((f) => f.error),
            'errors',
            orderedEquals([same(r2Err), same(r1Err)]),
          ),
        ),
      );

      // Case 2: r1 sync fail, r2 async fail, r3 sync fail -> [r3, r2, r1].
      final scope2 = DisposalScope();
      final e1 = StateError('e1-sync');
      final e2 = ArgumentError('e2-async');
      final e3 = RangeError('e3-sync');
      scope2
        ..add(() => throw e1)
        ..add(() => Future<void>.error(e2))
        ..add(() => throw e3);
      expect(scope2.disposeSync, throwsStateError);
      await expectLater(
        scope2.dispose(),
        throwsA(
          isA<DisposalException>().having(
            (e) => e.failures.map((f) => f.error),
            'errors',
            orderedEquals([same(e3), same(e2), same(e1)]),
          ),
        ),
      );
    },
  );

  test(
    'disposeSync does not leak uncaught DisposalException on async failure '
    'while preserving DisposalException for later dispose() awaiters',
    () async {
      // (a) Async throw alone.
      final uncaughtA = <Object>[];
      await runZonedGuarded(() async {
        final scope = DisposalScope();
        final asyncErr = StateError('async-only-boom');
        scope.add(() => Future<void>.error(asyncErr));

        expect(scope.disposeSync, throwsStateError);
        // Drain async completion microtasks without awaiting dispose().
        await Future<void>.delayed(Duration.zero);
        expect(uncaughtA, isEmpty);

        // A later await on dispose() must still receive DisposalException.
        await expectLater(
          scope.dispose(),
          throwsA(
            isA<DisposalException>().having(
              (e) => e.failures.map((f) => f.error),
              'errors',
              [same(asyncErr)],
            ),
          ),
        );
      }, (error, _) => uncaughtA.add(error));
      expect(uncaughtA, isEmpty);

      // (b) Sync throw + async noop.
      final uncaughtB = <Object>[];
      await runZonedGuarded(() async {
        final scope = DisposalScope();
        final syncErr = ArgumentError('sync-with-async-noop');
        scope
          ..add(() async {})
          ..add(() => throw syncErr);

        expect(scope.disposeSync, throwsStateError);
        await Future<void>.delayed(Duration.zero);
        expect(uncaughtB, isEmpty);

        await expectLater(
          scope.dispose(),
          throwsA(
            isA<DisposalException>().having(
              (e) => e.failures.map((f) => f.error),
              'errors',
              [same(syncErr)],
            ),
          ),
        );
      }, (error, _) => uncaughtB.add(error));
      expect(uncaughtB, isEmpty);
    },
  );

  test(
    'Pass 12 P0-3: re-entrant DisposalRegistration.dispose() never deadlocks '
    'when cleanup returns a Future whose .then() throws synchronously',
    () async {
      // 1. Direct DisposalRegistration.dispose() with re-entrant reg.dispose().
      {
        final uncaught = <Object>[];
        await runZonedGuarded(() async {
          final scope = DisposalScope();
          final boom = StateError('p12-p03-direct');
          late final DisposalRegistration reg;
          Future<void>? reentrant;
          Future<void> cleanup() {
            reentrant = reg.dispose();
            return _SyncThrowingThenFuture(boom);
          }

          reg = scope.add(cleanup);
          final outer = reg.dispose();
          expect(identical(outer, reentrant), isTrue);
          await expectLater(
            outer.timeout(const Duration(seconds: 2)),
            throwsA(same(boom)),
          );
          await expectLater(
            reentrant!.timeout(const Duration(seconds: 2)),
            throwsA(same(boom)),
          );
          await Future<void>.delayed(Duration.zero);
        }, (error, _) => uncaught.add(error));
        expect(uncaught, isEmpty);
      }

      // 2. DisposalScope.dispose() and disposeSync() when cleanup calls
      // re-entrant reg.dispose() and returns a Future whose .then() throws.
      for (final syncMode in [false, true]) {
        final uncaught = <Object>[];
        await runZonedGuarded(() async {
          final scope = DisposalScope();
          final boom = StateError('p12-p03-scope-$syncMode');
          late final DisposalRegistration reg;
          Future<void>? reentrant;
          Future<void> cleanup() {
            reentrant = reg.dispose();
            return _SyncThrowingThenFuture(boom);
          }

          reg = scope.add(cleanup);
          if (syncMode) {
            expect(
              scope.disposeSync,
              throwsA(
                isA<DisposalException>().having(
                  (e) => e.failures.map((f) => f.error),
                  'errors',
                  [same(boom)],
                ),
              ),
            );
          } else {
            await expectLater(
              scope.dispose().timeout(const Duration(seconds: 2)),
              throwsA(
                isA<DisposalException>().having(
                  (e) => e.failures.map((f) => f.error),
                  'errors',
                  [same(boom)],
                ),
              ),
            );
          }
          await expectLater(
            reentrant!.timeout(const Duration(seconds: 2)),
            throwsA(same(boom)),
          );
          await Future<void>.delayed(Duration.zero);
        }, (error, _) => uncaught.add(error));
        expect(uncaught, isEmpty, reason: 'syncMode=$syncMode');
      }
    },
  );
}

class _ClosingSource implements MzListenable {
  _ClosingSource(this.scope);

  final DisposalScope scope;
  final listeners = <void Function()>[];

  @override
  void addListener(void Function() listener) {
    listeners.add(listener);
    unawaited(scope.dispose());
  }

  @override
  void removeListener(void Function() listener) => listeners.remove(listener);
}

class _FailingSource implements MzListenable {
  _FailingSource(this.error, {required this.addBeforeError});

  final StateError error;
  final bool addBeforeError;
  StateError? rollbackError;
  final listeners = <void Function()>[];

  @override
  void addListener(void Function() listener) {
    if (addBeforeError) listeners.add(listener);
    throw error;
  }

  @override
  void removeListener(void Function() listener) {
    listeners.remove(listener);
    if (rollbackError case final error?) throw error;
  }
}

class _StubbornSource implements MzListenable {
  final listeners = <void Function()>[];

  void notify() {
    for (final listener in listeners) {
      listener();
    }
  }

  @override
  void addListener(void Function() listener) => listeners.add(listener);

  @override
  void removeListener(void Function() listener) =>
      throw StateError('remove failed');
}

class _SyncThrowingThenFuture implements Future<void> {
  _SyncThrowingThenFuture(this.error);

  final Error error;

  @override
  Stream<void> asStream() => throw UnimplementedError();

  @override
  Future<void> catchError(
    Function onError, {
    bool Function(Object error)? test,
  }) => throw UnimplementedError();

  @override
  Future<R> then<R>(
    FutureOr<R> Function(void value) onValue, {
    Function? onError,
  }) => throw error;

  @override
  Future<void> timeout(
    Duration timeLimit, {
    FutureOr<void> Function()? onTimeout,
  }) => throw UnimplementedError();

  @override
  Future<void> whenComplete(FutureOr<void> Function() action) =>
      throw UnimplementedError();
}
