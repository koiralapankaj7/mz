import 'dart:async';

import 'package:mz_core/src/events/event_ownership.dart';
import 'package:test/test.dart';

void main() {
  for (final anotherActive in [false, true]) {
    test(
      'registration failure releases only its count: $anotherActive',
      () async {
        final lifetime = EventActionLifetime();
        final existing = Completer<Object?>();
        final existingObservation = anotherActive
            ? lifetime.track(existing.future)
            : null;
        final idle = lifetime.whenIdle;
        final action = Completer<Object?>();
        final problem = StateError('registration');
        final stack = StackTrace.fromString('original-registration-stack');
        runZoned(
          () {
            try {
              unawaited(lifetime.track(action.future));
              fail('Registration must fail');
            } on Object catch (error, caughtStack) {
              expect(error, same(problem));
              expect(
                caughtStack.toString(),
                contains('original-registration-stack'),
              );
            }
          },
          zoneSpecification: ZoneSpecification(
            registerBinaryCallback: <R, T1, T2>(self, parent, zone, callback) =>
                Error.throwWithStackTrace(problem, stack),
          ),
        );
        expect(lifetime.activeCount, anotherActive ? 1 : 0);
        var drained = false;
        final drain = lifetime.whenIdle.then((_) => drained = true);
        await Future<void>.delayed(Duration.zero);
        expect(drained, !anotherActive);
        final observed = action.future.then<void>((_) {});
        action.complete();
        await observed;
        expect(lifetime.activeCount, anotherActive ? 1 : 0);
        if (anotherActive) {
          existing.completeError(StateError('existing failure'));
          await existingObservation;
        }
        await idle;
        await drain;
        expect(lifetime.activeCount, 0);
        expect(drained, isTrue);
      },
    );
  }
}
