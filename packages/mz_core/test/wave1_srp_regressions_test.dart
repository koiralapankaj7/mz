import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _TestEvent extends BaseEvent<void> {
  _TestEvent(
    this._action, {
    Object? key,
    super.token,
  }) : _key = key;

  final FutureOr<Object?> Function(EventManager<void>) _action;
  final Object? _key;

  @override
  Object? get concurrencyKey => _key;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => _action(manager);
}

void main() {
  group('Wave 1 mz_core SRP & P0 regressions', () {
    test(
      'supersede and cancelKey preserve shared EventToken on another active '
      'key',
      () async {
        final manager = EventManager<void>(
          mode: const Keyed(defaultConflict: KeyConflictPolicy.supersede),
        );
        addTearDown(manager.disposeAsync);

        final sessionToken = EventToken();
        final cA1 = Completer<Object?>();
        final cA2 = Completer<Object?>();
        final cB = Completer<Object?>();

        final fA1 = Future<Object?>.value(
          manager.enqueue(
            _TestEvent((_) => cA1.future, key: 'A', token: sessionToken),
          ),
        );
        final fB = Future<Object?>.value(
          manager.enqueue(
            _TestEvent((_) => cB.future, key: 'B', token: sessionToken),
          ),
        );

        // Superseding key A must not cancel sessionToken while key B holds it.
        final fA2 = Future<Object?>.value(
          manager.enqueue(_TestEvent((_) => cA2.future, key: 'A')),
        );
        expect(sessionToken.isCancelled, isFalse);
        expect(await fA1, isNull);

        // cancelKey('A') must also leave key B's shared token intact.
        expect(manager.operations.cancelKey('A'), isTrue);
        expect(sessionToken.isCancelled, isFalse);
        expect(await fA2, isNull);

        // Settle abandoned completers so disposeAsync drains cleanly.
        cA1.complete('stale-A1');
        cA2.complete('stale-A2');
        cB.complete('B-ok');
        expect(await fB, 'B-ok');
      },
    );

    test('EventManager does not inherit Controller', () {
      final manager = EventManager<void>();
      addTearDown(manager.dispose);
      expect(manager, isNot(isA<Controller>()));
      expect(manager.isDisposed, isFalse);
      manager.dispose();
      expect(manager.isDisposed, isTrue);
    });

    test(
      'EventState value equality ignores debug timestamps and uses clean keys',
      () {
        expect(EventQueue(), equals(EventQueue()));
        expect(EventPause(), equals(EventPause()));
        expect(EventStart(), equals(EventStart()));
        expect(EventCancel(reason: 'r'), equals(EventCancel(reason: 'r')));
        expect(EventComplete(data: 42), equals(EventComplete(data: 42)));
        expect(
          EventRetry(attempt: 1, delay: const Duration(seconds: 1)),
          equals(EventRetry(attempt: 1, delay: const Duration(seconds: 1))),
        );
        expect(
          EventProgress(value: 0.5, message: 'half'),
          equals(EventProgress(value: 0.5, message: 'half')),
        );
        expect(EventQueue.key, 'Queue');
        expect(EventStart.key, 'Start');
        expect(EventComplete.key, 'Complete');
      },
    );

    test(
      'Controller.notifyListeners with empty Iterable does not broadcast',
      () {
        final controller = Controller();
        addTearDown(controller.dispose);
        var globalCalls = 0;
        controller
          ..addListener(() => globalCalls++)
          ..notifyListeners(key: const <Object>[])
          ..notifyListeners(key: const <Object?>[null]);
        expect(globalCalls, 0);

        controller.notifyListeners();
        expect(globalCalls, 1);
      },
    );

    test(
      'MemoizationCache hasValue and isPending do not mutate LRU order',
      () async {
        final cache = MemoizationCache<String, int>(maxEntries: 2);
        addTearDown(cache.dispose);

        await cache.run('a', () => 1);
        await cache.run('b', () => 2);

        // Querying 'a' must NOT promote 'a' over 'b'.
        expect(cache.hasValue('a'), isTrue);
        expect(cache.isPending('a'), isFalse);

        // Inserting 'c' should evict 'a' (the true LRU), keeping 'b' and 'c'.
        await cache.run('c', () => 3);
        expect(cache.hasValue('a'), isFalse);
        expect(cache.hasValue('b'), isTrue);
        expect(cache.hasValue('c'), isTrue);
      },
    );
  });
}
