import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Event extends BaseEvent<void> {
  _Event({super.token});
  @override
  void buildAction(EventManager<void> manager) {}
}

void main() {
  test(
    'manual stream cancellation releases manager retention each cycle',
    () async {
      final manager = EventManager<void>();
      addTearDown(manager.dispose);
      for (var cycle = 0; cycle < 100; cycle++) {
        final source = StreamController<_Event>();
        final subscription = manager.addEventStream(source.stream);
        expect(manager.ownedStreamCount, 1);
        await subscription.cancel();
        expect(manager.ownedStreamCount, 0);
        await source.close();
      }
    },
  );

  test('subscription asFuture preserves manager completion cleanup', () async {
    final manager = EventManager<void>();
    addTearDown(manager.dispose);
    final source = StreamController<_Event>();
    final subscription = manager.addEventStream(source.stream);
    final complete = subscription.asFuture<void>();
    source.add(_Event());
    await source.close();
    await complete;
    await subscription.cancel();
    expect(manager.ownedStreamCount, 0);
    expect(manager.ownedAdmissionCount, 0);
  });

  test(
    'one failing state observer cannot strand a shared token admission',
    () async {
      final manager = EventManager<void>()..pauseEvents();
      addTearDown(manager.dispose);
      final token = EventToken();
      final first = _Event(token: token);
      final second = _Event(token: token);
      final a = manager.enqueue(first);
      final b = manager.enqueue(second);
      final failure = StateError('observer');
      first.stateController.addListener((state) {
        if (state is EventCancel) throw failure;
      });
      expect(manager.ownedAdmissionCount, 2);
      expect(manager.ownedTokenCount, 1);
      expect(token.cancel, throwsA(same(failure)));
      expect(await a, isNull);
      expect(await b, isNull);
      expect(manager.ownedAdmissionCount, 0);
      expect(manager.ownedTokenCount, 0);
      expect(manager.queueLength, 0);
    },
  );

  test('dispose releases pending token admissions and every stream', () async {
    final manager = EventManager<void>()..pauseEvents();
    final token = EventToken();
    final a = manager.enqueue(_Event(token: token));
    final b = manager.enqueue(_Event(token: token));
    final source = StreamController<_Event>();
    manager
      ..addEventStream(source.stream)
      ..dispose();
    expect(await a, isNull);
    expect(await b, isNull);
    expect(manager.ownedAdmissionCount, 0);
    expect(manager.ownedTokenCount, 0);
    expect(manager.ownedStreamCount, 0);
    await source.close();
  });
  test('disposeAsync waits for caller-started stream cleanup', () async {
    final cleanup = Completer<void>();
    final source = StreamController<_Event>(onCancel: () => cleanup.future);
    final manager = EventManager<void>();
    final subscription = manager.addEventStream(source.stream);
    final cancellation = subscription.cancel();
    expect(manager.ownedStreamCount, 0);
    var disposed = false;
    final disposal = manager.disposeAsync().then((_) => disposed = true);
    await Future<void>.delayed(Duration.zero);
    expect(disposed, isFalse);
    cleanup.complete();
    await cancellation;
    await disposal;
    expect(disposed, isTrue);
    await source.close();
  });
}
