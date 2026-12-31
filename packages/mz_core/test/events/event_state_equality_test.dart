import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

final class _ReentrantPayload {
  _ReentrantPayload(this.onCompare);
  final void Function() onCompare;

  @override
  // Equality hook deliberately exercises caller reentry; identity is unchanged.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) {
    onCompare();
    return identical(this, other);
  }

  @override
  // Equality hook deliberately exercises caller reentry; identity is unchanged.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => identityHashCode(this);
}

void main() {
  for (final throwing in [false, true]) {
    test(
      'event facade preserves nested equality state, throwing=$throwing',
      () {
        final controller = EventController();
        final newest = EventState.complete(data: Object());
        final failure = StateError('equality after commit');
        var entered = false;
        final initial = EventState.complete(
          data: _ReentrantPayload(() {
            if (entered) return;
            entered = true;
            controller.value = newest;
            if (throwing) throw failure;
          }),
        );
        controller.value = initial;
        final delivered = <EventState?>[];
        controller.addListener(delivered.add);
        final candidate = EventState.complete(data: Object());
        if (throwing) {
          expect(() => controller.value = candidate, throwsA(same(failure)));
        } else {
          controller.value = candidate;
        }
        expect(controller.value, same(newest));
        expect(delivered.length, 1);
        expect(delivered.single, same(newest));
        controller.removeListener(delivered.add);
        expect(controller.listenerCount, 0);
      },
    );
  }
}
