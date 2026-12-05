import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Event extends BaseEvent<void> {
  @override
  void buildAction(EventManager<void> manager) {}
}

void main() {
  for (final policy in OverflowPolicy.values) {
    test(
      'queued observers cannot exceed the pending limit for ${policy.name}',
      () async {
        final manager = EventManager<void>(
          maxQueueSize: 1,
          overflowPolicy: policy,
        )..pauseEvents();
        addTearDown(manager.dispose);
        final outer = _Event();
        final nested = _Event();
        outer.stateController.addListener((state) {
          if (state is! EventQueue) return;
          if (policy == OverflowPolicy.error) {
            expect(
              () => manager.addEventToQueue(nested),
              throwsA(isA<QueueOverflowError>()),
            );
          } else {
            expect(manager.addEventToQueue(nested), isNull);
          }
        });
        final result = manager.addEventToQueue(outer);
        expect(manager.queueLength, 1);
        expect(manager.pendingEvents, [outer]);
        expect(manager.ownedAdmissionCount, 1);
        manager.dispose();
        expect(await result, isNull);
      },
    );
  }

  test(
    'drop oldest cancellation cannot steal the incoming reservation',
    () async {
      final manager = EventManager<void>(
        maxQueueSize: 1,
        overflowPolicy: OverflowPolicy.dropOldest,
      )..pauseEvents();
      addTearDown(manager.dispose);
      final oldest = _Event();
      final incoming = _Event();
      final replacement = _Event();
      final oldResult = manager.addEventToQueue(oldest);
      oldest.stateController.addListener((state) {
        if (state is EventCancel) {
          expect(manager.addEventToQueue(replacement), isNull);
        }
      });
      final result = manager.addEventToQueue(incoming);
      expect(await oldResult, isNull);
      expect(manager.pendingEvents, [incoming]);
      expect(manager.queueLength, 1);
      manager.dispose();
      expect(await result, isNull);
    },
  );

  test(
    'failed queue attachment releases its reservation for the next event',
    () async {
      final manager = EventManager<void>(maxQueueSize: 1)..pauseEvents();
      addTearDown(manager.dispose);
      final failed = _Event();
      final failure = StateError('queued observer');
      failed.stateController.addListener((state) {
        if (state is EventQueue) throw failure;
      });
      expect(() => manager.addEventToQueue(failed), throwsA(same(failure)));
      expect(manager.ownedAdmissionCount, 0);
      expect(manager.queueLength, 0);
      final next = _Event();
      final result = manager.addEventToQueue(next);
      expect(manager.pendingEvents, [next]);
      manager.dispose();
      expect(await result, isNull);
    },
  );

  test(
    'closing from an eviction observer rejects the incoming event',
    () async {
      final manager = EventManager<void>(
        maxQueueSize: 1,
        overflowPolicy: OverflowPolicy.dropOldest,
      )..pauseEvents();
      final oldest = _Event();
      final oldResult = manager.addEventToQueue(oldest);
      oldest.stateController.addListener((state) {
        if (state is EventCancel) manager.dispose();
      });
      expect(manager.addEventToQueue(_Event()), isNull);
      expect(await oldResult, isNull);
      expect(manager.ownedAdmissionCount, 0);
      expect(manager.queueLength, 0);
    },
  );
}
