import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

T _rejectObservation<T>(
  T Function() action, {
  required bool binary,
}) => runZoned(
  action,
  zoneSpecification: ZoneSpecification(
    registerUnaryCallback: <R, A>(self, parent, zone, callback) {
      if (!binary) throw StateError('Unary observation registration rejected');
      return parent.registerUnaryCallback(zone, callback);
    },
    registerBinaryCallback: <R, T1, T2>(self, parent, zone, callback) {
      if (binary) throw StateError('Binary observation registration rejected');
      return parent.registerBinaryCallback(zone, callback);
    },
  ),
);

Future<void> _reportFailure(
  Future<void> operation,
  Completer<DisposalException> result,
) async {
  try {
    await operation;
    result.completeError(StateError('Expected cleanup failure'));
  } on DisposalException catch (failure) {
    result.complete(failure);
  }
}

void main() {
  test('cleanup retains caller zone and custom error-zone ownership', () async {
    final result = Completer<DisposalException>();
    final uncaught = <Object>[];
    final error = StateError('cleanup');
    runZonedGuarded(
      () {
        _rejectObservation(() {
          final callerZone = Zone.current;
          final scope = DisposalScope()
            ..add(() {
              expect(identical(Zone.current, callerZone), isTrue);
              return Future<void>.error(error);
            });
          final operation = scope.dispose();
          callerZone
              .fork(
                specification: ZoneSpecification(
                  registerUnaryCallback: <R, A>(self, parent, zone, callback) =>
                      callback,
                  registerBinaryCallback:
                      <R, A, B>(self, parent, zone, callback) => callback,
                ),
              )
              .run(() => unawaited(_reportFailure(operation, result)));
        }, binary: true);
      },
      (failure, stack) {
        uncaught.add(failure);
        if (!result.isCompleted) result.completeError(failure, stack);
      },
    );
    final failure = await result.future;
    expect(failure.failures.single.error, same(error));
    expect(uncaught, isEmpty);
  });

  for (final binary in [false, true]) {
    test(
      'scope settles all work with rejected observation, binary=$binary',
      () async {
        final scope = DisposalScope();
        final slow = Completer<void>();
        final fast = Completer<void>();
        final synchronousError = StateError('sync');
        final asynchronousError = StateError('async');
        final calls = <int>[];
        scope
          ..add(() {
            calls.add(1);
            throw synchronousError;
          })
          ..add(() {
            calls.add(2);
            return slow.future;
          })
          ..add(() {
            calls.add(3);
            return fast.future;
          });
        final operation = _rejectObservation(scope.dispose, binary: binary);
        expect(calls, [3, 2, 1]);
        expect(scope.registrationCount, 0);
        expect(identical(operation, scope.dispose()), isTrue);
        var settled = false;
        DisposalException? failure;
        final observed = operation.then<void>(
          (_) {
            settled = true;
          },
          onError: (Object error, StackTrace stack) {
            settled = true;
            failure = error as DisposalException;
          },
        );
        fast.completeError(asynchronousError);
        await Future<void>.value();
        expect(settled, isFalse);
        slow.complete();
        await observed;
        expect(
          failure!.failures.map((entry) => entry.error),
          orderedEquals([asynchronousError, synchronousError]),
        );
      },
    );

    test('early release shares physical completion, binary=$binary', () async {
      final scope = DisposalScope();
      final cleanup = Completer<void>();
      var calls = 0;
      final registration = scope.add(() {
        calls++;
        return cleanup.future;
      });
      final operation = _rejectObservation(
        registration.dispose,
        binary: binary,
      );
      expect(calls, 1);
      expect(registration.isDisposed, isTrue);
      expect(scope.registrationCount, 0);
      expect(identical(operation, registration.dispose()), isTrue);
      var settled = false;
      final observed = operation.then<void>((_) {
        settled = true;
      });
      await scope.dispose();
      expect(settled, isFalse);
      cleanup.complete();
      await observed;
      expect(calls, 1);
    });

    test('empty scope completion remains shared, binary=$binary', () async {
      final scope = DisposalScope();
      final operation = _rejectObservation(scope.dispose, binary: binary);
      expect(identical(operation, scope.dispose()), isTrue);
      await operation;
      expect(scope.isDisposed, isTrue);
      expect(scope.registrationCount, 0);
    });
  }
}
