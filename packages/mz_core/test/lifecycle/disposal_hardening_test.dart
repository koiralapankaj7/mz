import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  group('DisposalScope hardening', () {
    test('DisposalFailure and DisposalException format readable summaries', () {
      final f1 = DisposalFailure(StateError('first'), StackTrace.empty);
      final f2 = DisposalFailure(ArgumentError('second'), StackTrace.empty);
      expect(f1.toString(), contains('first'));
      expect(
        DisposalException(const []).toString(),
        'DisposalException: 0 cleanup failures',
      );
      expect(
        DisposalException([f1]).toString(),
        contains('1 cleanup failure'),
      );
      expect(
        DisposalException([f1, f2]).toString(),
        contains('2 cleanup failures'),
      );
    });

    test('ListenerSubscription.direct tracks isAttached and rolls back '
        'when attach throws without calling removeListener', () {
      var removes = 0;
      final sub = ListenerSubscription.direct(
        removeListener: (_) => removes++,
        listener: () {},
      );
      expect(sub.isAttached, isFalse);
      expect(
        () => sub.attach((_) => throw StateError('attach boom')),
        throwsStateError,
      );
      expect(sub.isDisposed, isTrue);
      expect(sub.isAttached, isFalse);
      expect(removes, 0);
      sub.dispose();
      expect(removes, 0);
    });

    test('ListenerSubscription.dispose on unattached subscription does not '
        'call removeListener', () {
      var removes = 0;
      final sub = ListenerSubscription.direct(
        removeListener: (_) => removes++,
        listener: () {},
      );
      expect(sub.isAttached, isFalse);
      sub.dispose();
      expect(sub.isDisposed, isTrue);
      expect(removes, 0);
    });

    test(
      'ListenerSubscription.attach reports active attachment until dispose',
      () {
        final controller = ValueController<int>(0);
        var calls = 0;
        final sub = ListenerSubscription(
          removeListener: controller.removeListener,
          listener: () => calls++,
        );
        expect(sub.isAttached, isFalse);
        sub.attach(controller.addListener);
        expect(sub.isAttached, isTrue);
        controller.value = 1;
        expect(calls, 1);
        sub.dispose();
        expect(sub.isAttached, isFalse);
        controller
          ..value = 2
          ..dispose();
        expect(calls, 1);
      },
    );

    test('subscribe rolls back cleanly when scope closes during attach and '
        'aggregates rollback failure', () {
      final scope = DisposalScope();
      final rollbackFailure = StateError('remove failed');
      expect(
        () => scope.subscribe(
          addListener: (_) {
            unawaited(scope.dispose());
          },
          removeListener: (_) => throw rollbackFailure,
          listener: () {},
        ),
        throwsA(
          isA<DisposalException>().having(
            (e) => e.failures.map((f) => f.error).toList(),
            'failures',
            [isA<StateError>(), rollbackFailure],
          ),
        ),
      );
    });

    test('disposeSync runs synchronous cleanups in LIFO order and is '
        'idempotent', () {
      final scope = DisposalScope();
      final order = <int>[];
      scope
        ..add(() => order.add(1))
        ..add(() => order.add(2))
        ..disposeSync()
        ..disposeSync();
      expect(order, [2, 1]);
      expect(scope.isDisposed, isTrue);

      final empty = DisposalScope()..disposeSync();
      expect(empty.isDisposed, isTrue);
    });

    test(
      'disposeSync throws DisposalException for sync cleanup failures',
      () async {
        final scope = DisposalScope()
          ..add(() => throw StateError('first'))
          ..add(() => throw ArgumentError('second'));
        expect(
          scope.disposeSync,
          throwsA(
            isA<DisposalException>().having(
              (e) => e.failures,
              'failures',
              hasLength(2),
            ),
          ),
        );
        expect(scope.isDisposed, isTrue);
        await expectLater(scope.dispose(), throwsA(isA<DisposalException>()));
      },
    );

    test('disposeSync runs all cleanups and throws StateError when an async '
        'cleanup is present', () async {
      final completer = Completer<void>();
      var syncRan = false;
      final scope = DisposalScope()
        ..add(() => syncRan = true)
        ..add(() => completer.future);
      expect(scope.disposeSync, throwsStateError);
      expect(syncRan, isTrue);
      completer.complete();
      await scope.dispose();
    });

    test(
      'disposeSync captures async failure into shared dispose() future',
      () async {
        final completer = Completer<void>();
        final scope = DisposalScope()..add(() => completer.future);
        expect(scope.disposeSync, throwsStateError);
        completer.completeError(StateError('async boom'));
        await expectLater(scope.dispose(), throwsA(isA<DisposalException>()));
      },
    );

    test(
      'direct DisposalRegistration.dispose lazily surfaces sync failure',
      () async {
        final scope = DisposalScope();
        final reg = scope.add(() => throw StateError('reg boom'));
        await expectLater(reg.dispose(), throwsStateError);
        // Repeated direct await returns the same failed Future.
        await expectLater(reg.dispose(), throwsStateError);
        await scope.dispose();
      },
    );

    test(
      'mixed sync failure followed by async cleanup aggregates both',
      () async {
        final scope = DisposalScope()
          ..add(() async => throw ArgumentError('async'))
          ..add(() => throw StateError('sync'));
        await expectLater(
          scope.dispose(),
          throwsA(
            isA<DisposalException>().having(
              (e) => e.failures.length,
              'count',
              2,
            ),
          ),
        );
      },
    );
  });
}
