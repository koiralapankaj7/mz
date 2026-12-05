import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Action extends BaseEvent<void> {
  _Action(this.action);
  final FutureOr<Object?> Function() action;
  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => action();
}

class _BrokenSettlement extends _Action {
  _BrokenSettlement(super.action);

  @override
  Future<Object?> physicalCompletion(Future<Object?> action) =>
      throw StateError('Settlement hook fails');
}

void main() {
  test('settlement hook failure retains the original action lifetime', () {
    fakeAsync((clock) {
      final manager = EventManager<void>();
      final pending = Completer<Object?>();
      var failures = 0;
      var disposed = false;
      unawaited(
        Future<Object?>.value(
          manager.addEventToQueue(
            _BrokenSettlement(() => pending.future),
            onError: (_) => failures++,
          ),
        ),
      );
      clock.flushMicrotasks();
      expect(failures, 1);
      expect(manager.activeEventCount, 1);
      unawaited(manager.disposeAsync().then((_) => disposed = true));
      clock.flushMicrotasks();
      expect(disposed, isFalse);
      pending.completeError(StateError('Late action error'));
      clock.flushMicrotasks();
      expect(disposed, isTrue);
      expect(failures, 1);
      expect(manager.physicalActionCount, 0);
    });
  });

  test('child settlement hook failure still drains its original action', () {
    fakeAsync((clock) {
      final manager = EventManager<void>();
      final pending = Completer<Object?>();
      var failures = 0;
      var disposed = false;
      unawaited(
        Future<Object?>.value(
          manager.addEventToQueue(
            BatchEvent<void, BaseEvent<void>>([
              _BrokenSettlement(() => pending.future),
            ]),
            onError: (_) => failures++,
          ),
        ),
      );
      clock.flushMicrotasks();
      expect(failures, 1);
      unawaited(manager.disposeAsync().then((_) => disposed = true));
      clock.flushMicrotasks();
      expect(disposed, isFalse);
      pending.completeError(StateError('Late child error'));
      clock.flushMicrotasks();
      expect(disposed, isTrue);
      expect(failures, 1);
      expect(manager.physicalActionCount, 0);
    });
  });

  for (final nested in [false, true]) {
    test('eager batch retains physical capacity; nested=$nested', () async {
      final manager = EventManager<void>();
      final slow = Completer<Object?>();
      final failure = Completer<void>();
      var following = false;
      final batch = BatchEvent<void, BaseEvent<void>>([
        _Action(() => throw StateError('failure')),
        _Action(() => slow.future),
      ], concurrent: true);
      final event = nested ? BatchEvent<void, BaseEvent<void>>([batch]) : batch;
      unawaited(
        Future<Object?>.value(
          manager.addEventToQueue(
            event,
            onError: (_) => failure.complete(),
          ),
        ),
      );
      final next = Future<Object?>.value(
        manager.addEventToQueue(
          _Action(() {
            following = true;
            return null;
          }),
        ),
      );
      await failure.future;
      await Future<void>.delayed(Duration.zero);
      expect(following, isFalse);
      expect(manager.activeEventCount, 1);
      expect(manager.physicalActionCount, 1);
      slow.complete('late');
      await next;
      expect(following, isTrue);
      await manager.disposeAsync();
      expect(manager.physicalActionCount, 0);
    });
  }

  test('disposal awaits every sibling after eager failure and late error', () {
    fakeAsync((clock) {
      final manager = EventManager<void>();
      final first = Completer<Object?>();
      final second = Completer<Object?>();
      var failures = 0;
      var disposed = false;
      unawaited(
        Future<Object?>.value(
          manager.addEventToQueue(
            BatchEvent<void, BaseEvent<void>>([
              _Action(() => throw StateError('first')),
              _Action(() => first.future),
              _Action(() => second.future),
            ], concurrent: true),
            onError: (_) => failures++,
          ),
        ),
      );
      clock.flushMicrotasks();
      expect(failures, 1);
      unawaited(manager.disposeAsync().then((_) => disposed = true));
      clock.flushMicrotasks();
      expect(disposed, isFalse);
      first.completeError(StateError('late'));
      clock.flushMicrotasks();
      expect(disposed, isFalse);
      expect(failures, 1);
      second.complete(null);
      clock.flushMicrotasks();
      expect(disposed, isTrue);
      expect(manager.physicalActionCount, 0);
    });
  });

  test('successful mixed batch keeps result order', () async {
    final manager = EventManager<void>();
    final slow = Completer<Object?>();
    final result = Future<Object?>.value(
      manager.addEventToQueue(
        BatchEvent<void, BaseEvent<void>>([
          _Action(() => slow.future),
          _Action(() => 2),
        ], concurrent: true),
      ),
    );
    slow.complete(1);
    expect(await result, [1, 2]);
    await manager.disposeAsync();
    expect(manager.physicalActionCount, 0);
  });
}
