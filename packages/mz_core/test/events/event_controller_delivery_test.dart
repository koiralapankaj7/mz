import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

void main() {
  test('controller removal remains deferred through nested state delivery', () {
    final controller = EventController();
    final calls = <String>[];
    void later(EventState? state) => calls.add('later ${state?.name}');
    controller
      ..addListener((state) {
        calls.add('first ${state?.name}');
        if (state is EventQueue) {
          controller
            ..removeListener(later)
            ..value = EventState.start();
        }
      })
      ..addListener(later)
      ..value = EventState.queue();
    expect(calls, [
      'first ${EventQueue.key}',
      'first ${EventStart.key}',
      'later ${EventStart.key}',
      'later ${EventQueue.key}',
    ]);
    expect(controller.isRunning, isTrue);
    expect(controller.listenerCount, 1);
  });

  test(
    'controller attempts all listeners before rethrowing the first error',
    () {
      final controller = EventController();
      final failure = StateError('observer');
      var reachedLast = false;
      late StateListener listener;
      listener = (_) {
        controller.removeListener(listener);
        throw failure;
      };
      controller
        ..addListener(listener)
        ..addListener((_) => reachedLast = true);
      expect(
        () => controller.value = EventState.complete(),
        throwsA(same(failure)),
      );
      expect(reachedLast, isTrue);
      expect(controller.isCompleted, isTrue);
      expect(controller.listenerCount, 1);
    },
  );

  test('duplicate callback registrations remain independent', () {
    final controller = EventController();
    var calls = 0;
    void listener(EventState? _) => calls++;
    controller
      ..addListener(listener)
      ..addListener(listener)
      ..removeListener(listener)
      ..value = EventState.queue();
    expect(calls, 1);
    controller.removeListener(listener);
    expect(controller.hasListeners, isFalse);
  });
}
