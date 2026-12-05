import 'dart:async';

import 'package:listen/listen.dart';
import 'package:mz_core/mz_core.dart' as core;
import 'package:test/test.dart';

class _Counter with core.Controller {}

void main() {
  group('Controller core & Listenable contract', () {
    test('constructible and mixin controllers implement Dart Listenable', () {
      final controllers = <core.Controller>[core.Controller(), _Counter()];
      for (final controller in controllers) {
        addTearDown(controller.dispose);
        final Listenable source = controller;
        var calls = 0;
        void callback() => calls++;
        source.addListener(callback);
        expect(controller.hasListeners, isTrue);
        expect(controller.globalListenersCount, 1);
        controller.notifyListeners();
        source.removeListener(callback);
        controller.notifyListeners();
        expect(calls, 1);
        expect(controller.hasListeners, isFalse);
        expect(controller.globalListenersCount, 0);
      }
    });

    test(
      'plain global listeners upgrade from single slot to list and back',
      () {
        final c = core.Controller();
        addTearDown(c.dispose);
        final calls = <String>[];
        void a() => calls.add('a');
        void b() => calls.add('b');
        void d() => calls.add('d');

        c
          ..addListener(a)
          ..addListener(a); // duplicate plain callback deduplicates
        expect(c.globalListenersCount, 1);

        c
          ..addListener(b)
          ..addListener(d);
        expect(c.globalListenersCount, 3);

        c.notifyListeners();
        expect(calls, ['a', 'b', 'd']);

        calls.clear();
        c
          ..removeListener(b)
          ..removeListener(d);
        expect(c.globalListenersCount, 1);
        c.notifyListeners();
        expect(calls, ['a']);

        c.removeListener(a);
        expect(c.globalListenersCount, 0);
        expect(c.hasListeners, isFalse);
      },
    );

    test('single-key and global+key notifications with counts', () {
      final c = core.Controller();
      addTearDown(c.dispose);
      final calls = <String>[];
      void g() => calls.add('global');
      void kA() => calls.add('a');
      void kB() => calls.add('b');

      c
        ..addListener(g)
        ..addListener(kA, key: 'a')
        ..addListener(kA, key: 'a') // deduplicates per key
        ..addListener(kB, key: 'b');

      expect(c.globalListenersCount, 1);
      expect(c.keyedListenersCount('a'), 1);
      expect(c.keyedListenersCount('b'), 1);
      expect(c.keyedListenersCount('missing'), 0);

      c.notifyListeners(key: 'a');
      expect(calls, ['global', 'a']);

      calls.clear();
      c.notifyListeners(key: 'missing');
      expect(calls, ['global']);

      calls.clear();
      c
        ..removeListener(g)
        ..notifyListeners(key: 'b');
      expect(calls, ['b']);

      c
        ..removeListener(kA, key: 'a')
        ..removeListener(kB, key: 'b');
      expect(c.hasListeners, isFalse);
    });

    test('multi-key Iterable add, notify, remove, and deduplication', () {
      final c = core.Controller();
      addTearDown(c.dispose);
      var sharedHits = 0;
      void shared() => sharedHits++;
      var onlyBHits = 0;
      void onlyB() => onlyBHits++;

      c
        ..addListener(shared, key: const <Object?>['a', null, 'b', 'a'])
        ..addListener(onlyB, key: 'b');

      expect(c.keyedListenersCount('a'), 1);
      expect(c.keyedListenersCount('b'), 2);

      // Notifying both 'a' and 'b' runs shared at most once.
      c.notifyListeners(key: const <Object?>['a', null, 'b', 'a']);
      expect(sharedHits, 1);
      expect(onlyBHits, 1);

      // Also deduplicates when registered on both global and key.
      c
        ..addListener(shared)
        ..notifyListeners(key: 'a');
      expect(sharedHits, 2);

      c.removeListener(shared, key: const <Object?>['a', 'b']);
      expect(c.keyedListenersCount('a'), 0);
      expect(c.keyedListenersCount('b'), 1);
      expect(c.globalListenersCount, 1);
    });

    test('keyed-only multiple listeners fast path and removal', () {
      final c = core.Controller();
      addTearDown(c.dispose);
      final calls = <String>[];
      void a() => calls.add('a');
      void b() => calls.add('b');

      c
        ..addListener(a, key: 'row')
        ..addListener(b, key: 'row')
        ..notifyListeners(key: 'row');
      expect(calls, ['a', 'b']);

      calls.clear();
      c
        ..removeListener(a, key: 'row')
        ..notifyListeners(key: 'row');
      expect(calls, ['b']);
      expect(c.keyedListenersCount('row'), 1);
    });
  });

  group('Controller payload listeners & predicates', () {
    test(
      'addPayloadListener and removePayloadListener deliver (key, value)',
      () {
        final c = core.Controller();
        addTearDown(c.dispose);
        final events = <(Object?, Object?)>[];
        void onPayload(Object? key, Object? value) => events.add((key, value));

        c
          ..addPayloadListener(onPayload, key: 'row')
          ..addPayloadListener(onPayload, key: 'row') // deduplicates
          ..notifyListeners(key: 'other', value: 1)
          ..notifyListeners(key: 'row', value: 42);
        expect(c.keyedListenersCount('row'), 1);
        expect(events, [('row', 42)]);

        c
          ..removePayloadListener(onPayload, key: 'row')
          ..notifyListeners(key: 'row', value: 99);
        expect(events, [('row', 42)]);
        expect(c.hasListeners, isFalse);
      },
    );

    test('multi-key payload listener runs once per multi-key notify', () {
      final c = core.Controller();
      addTearDown(c.dispose);
      final events = <(Object?, Object?)>[];
      void onPayload(Object? key, Object? value) => events.add((key, value));

      c
        ..addPayloadListener(onPayload, key: const ['a', 'b'])
        ..notifyListeners(key: const ['a', 'b'], value: 'hello');
      expect(events, hasLength(1));
      expect(events.single.$1, ['a', 'b']);
      expect(events.single.$2, 'hello');

      c.removePayloadListener(onPayload, key: const ['a', 'b']);
      expect(c.hasListeners, isFalse);
    });

    test('predicate filters void and payload listeners', () {
      final c = core.Controller();
      addTearDown(c.dispose);
      var voidHits = 0;
      final payloads = <Object?>[];

      c
        ..addListener(
          () => voidHits++,
          key: 'row',
          predicate: (_, value) => value is int && value.isEven,
        )
        ..addPayloadListener(
          (_, value) => payloads.add(value),
          predicate: (key, value) => key == 'row' && value is int && value > 10,
        )
        ..notifyListeners(key: 'row', value: 3)
        ..notifyListeners(key: 'row', value: 4)
        ..notifyListeners(key: 'row', value: 12);

      expect(voidHits, 2);
      expect(payloads, [12]);
    });

    test(
      'rejected predicate on global does not block matching keyed scope',
      () {
        final c = core.Controller();
        addTearDown(c.dispose);
        var hits = 0;
        void listener() => hits++;

        c
          ..addListener(listener, predicate: (_, _) => false)
          ..addListener(listener, key: 'a', predicate: (_, _) => true)
          ..notifyListeners(key: 'a');
        expect(hits, 1);
      },
    );

    test('predicate removing registration or disposing stops delivery', () {
      final c = core.Controller();
      addTearDown(c.dispose);
      var called = false;
      late core.NotificationCallback fn;
      fn = () => called = true;

      c
        ..addListener(
          fn,
          predicate: (_, _) {
            c.removeListener(fn);
            return true;
          },
        )
        ..notifyListeners();
      expect(called, isFalse);

      var secondCalled = false;
      c
        ..addListener(
          () => secondCalled = true,
          predicate: (_, _) {
            c.dispose();
            return true;
          },
        )
        ..notifyListeners();
      expect(secondCalled, isFalse);
      expect(c.isDisposed, isTrue);
    });
  });

  group('Controller.listen & Controller.listenPayload', () {
    test('listen returns isolated ListenerSubscription with frozen keys', () {
      final c = core.Controller();
      addTearDown(c.dispose);
      var calls = 0;
      void listener() => calls++;
      final keys = <Object>['a', 'b'];

      final sub1 = c.listen(listener, key: keys);
      final sub2 = c.listen(listener, key: 'a');
      expect(sub1.isAttached, isTrue);
      expect(sub2.isAttached, isTrue);

      // Mutating caller list does not affect sub1's removal scope.
      keys
        ..clear()
        ..add('z');

      c.notifyListeners(key: 'a');
      expect(calls, 2);

      sub1.dispose();
      expect(sub1.isDisposed, isTrue);
      expect(c.keyedListenersCount('b'), 0);
      expect(c.keyedListenersCount('a'), 1);

      c.notifyListeners(key: 'a');
      expect(calls, 3);

      sub2
        ..dispose()
        ..dispose();
      expect(c.hasListeners, isFalse);
    });

    test('listenPayload delivers (key, value) and disposes cleanly', () {
      final c = core.Controller();
      addTearDown(c.dispose);
      final received = <(Object?, Object?)>[];

      final sub = c.listenPayload(
        (key, value) => received.add((key, value)),
        key: const ['x', 'y'],
        predicate: (_, value) => value != null,
      );
      expect(sub.isAttached, isTrue);

      c
        ..notifyListeners(key: 'x')
        ..notifyListeners(key: 'y', value: 7);
      expect(received, [('y', 7)]);

      sub
        ..dispose()
        ..dispose();
      expect(sub.isDisposed, isTrue);
      expect(c.hasListeners, isFalse);
      c.notifyListeners(key: 'y', value: 8);
      expect(received, [('y', 7)]);
    });

    test(
      'listen & listenPayload on disposed controller return disposed sub',
      () {
        final c = core.Controller()..dispose();
        final sub1 = c.listen(() => fail('should not run'));
        final sub2 = c.listenPayload((_, _) => fail('should not run'));
        expect(sub1.isDisposed, isTrue);
        expect(sub1.isAttached, isFalse);
        expect(sub2.isDisposed, isTrue);
        expect(sub2.isAttached, isFalse);
        sub1.dispose();
        sub2.dispose();
      },
    );
  });

  group('Error isolation', () {
    test(
      'listener and predicate errors go to error handler without aborting',
      () {
        final errors = <Object>[];
        final c = core.Controller.withErrorHandler(
          (error, _) => errors.add(error),
        );
        addTearDown(c.dispose);
        final calls = <String>[];

        c
          ..addListener(() => calls.add('first'))
          ..addListener(() => throw StateError('plain boom'))
          ..addListener(() => calls.add('after-plain'))
          ..addListener(
            () => calls.add('never'),
            predicate: (_, _) => throw ArgumentError('predicate boom'),
          )
          ..addPayloadListener((_, _) => throw StateError('payload boom'))
          ..addPayloadListener((_, v) => calls.add('payload:$v'))
          ..notifyListeners(value: 'ok');

        expect(calls, ['first', 'after-plain', 'payload:ok']);
        expect(errors, hasLength(3));
        expect(errors[0], isA<StateError>());
        expect(errors[1], isA<ArgumentError>());
        expect(errors[2], isA<StateError>());
      },
    );

    test('uncaught errors default to Zone.current.handleUncaughtError', () {
      final errors = <Object>[];
      var ranAfter = false;
      runZonedGuarded(() {
        final c = core.Controller()
          ..addListener(() => throw StateError('zone boom'))
          ..addListener(() => ranAfter = true)
          ..notifyListeners()
          ..dispose();
        expect(c.isDisposed, isTrue);
      }, (error, _) => errors.add(error));
      expect(ranAfter, isTrue);
      expect(errors, hasLength(1));
    });
  });

  group('Re-entrancy & disposal safety', () {
    test('removal during active dispatch takes effect immediately', () {
      final c = core.Controller();
      addTearDown(c.dispose);
      final calls = <String>[];
      void second() => calls.add('second');
      void third() => calls.add('third');

      c
        ..addListener(() {
          calls.add('first');
          c.removeListener(second);
          expect(c.globalListenersCount, 2);
        })
        ..addListener(second)
        ..addListener(third)
        ..notifyListeners();

      expect(calls, ['first', 'third']);
      expect(c.globalListenersCount, 2);
    });

    test(
      'removal of single keyed listener during global dispatch takes effect',
      () {
        final c = core.Controller();
        addTearDown(c.dispose);
        final calls = <String>[];
        void keyed() => calls.add('keyed');

        c
          ..addListener(() {
            calls.add('global');
            c.removeListener(keyed, key: 'k');
            expect(c.keyedListenersCount('k'), 0);
          })
          ..addListener(keyed, key: 'k')
          ..notifyListeners(key: 'k');

        expect(calls, ['global']);
        expect(c.keyedListenersCount('k'), 0);
      },
    );

    test(
      'remove and re-add of keyed single listener skips outer pass, runs next',
      () {
        final c = core.Controller();
        addTearDown(c.dispose);
        final calls = <String>[];
        void keyed() => calls.add('keyed');
        var depth = 0;

        c
          ..addListener(() {
            calls.add('global-$depth');
            if (depth == 0) {
              depth = 1;
              c
                ..removeListener(keyed, key: 'k')
                ..addListener(keyed, key: 'k')
                ..notifyListeners(key: 'k');
              depth = 0;
            }
          })
          ..addListener(keyed, key: 'k')
          ..notifyListeners(key: 'k');

        expect(calls, ['global-0', 'global-1', 'keyed']);

        calls.clear();
        c.notifyListeners(key: 'k');
        expect(calls, ['global-0', 'global-1', 'keyed']);
      },
    );

    test(
      'removal from global still lets same listener run on matching key',
      () {
        final c = core.Controller();
        addTearDown(c.dispose);
        final calls = <String>[];
        void shared() => calls.add('shared');

        c
          ..addListener(() {
            calls.add('g0');
            c.removeListener(shared);
          })
          ..addListener(shared)
          ..addListener(shared, key: 'k')
          ..notifyListeners(key: 'k');

        expect(calls, ['g0', 'shared']);
      },
    );

    test(
      'additions during active dispatch apply only to subsequent passes',
      () {
        final c = core.Controller();
        addTearDown(c.dispose);
        final calls = <String>[];
        var added = false;

        c
          ..addListener(() {
            calls.add('first');
            if (!added) {
              added = true;
              c
                ..addListener(() => calls.add('added-global'))
                ..addListener(() => calls.add('added-key'), key: 'k')
                ..addPayloadListener((_, _) => calls.add('added-payload'));
            }
          })
          ..addListener(() => calls.add('existing-key'), key: 'k')
          ..notifyListeners(key: 'k');

        expect(calls, ['first', 'existing-key']);

        calls.clear();
        c.notifyListeners(key: 'k');
        expect(calls, [
          'first',
          'added-global',
          'added-payload',
          'existing-key',
          'added-key',
        ]);
      },
    );

    test(
      'dispose during active dispatch halts remaining listeners immediately',
      () {
        final c = core.Controller();
        final calls = <String>[];

        c
          ..addListener(() {
            calls.add('first');
            c.dispose();
          })
          ..addListener(() => calls.add('second'))
          ..addListener(() => calls.add('keyed'), key: 'k')
          ..addPayloadListener((_, _) => calls.add('payload'), key: 'k')
          ..notifyListeners(key: 'k');

        expect(calls, ['first']);
        expect(c.isDisposed, isTrue);
        expect(c.hasListeners, isFalse);

        // Post-disposal add/remove/notify/dispose are safe no-ops.
        c
          ..addListener(() => calls.add('late'))
          ..addPayloadListener((_, _) => calls.add('late-payload'))
          ..notifyListeners(key: 'k')
          ..dispose();
        expect(calls, ['first']);
      },
    );

    test(
      'nested notifyListeners runs independent snapshots without corruption',
      () {
        final c = core.Controller();
        addTearDown(c.dispose);
        var nesting = false;
        final calls = <String>[];
        void removed() => calls.add('removed');
        void tail() => calls.add('tail');

        c
          ..addListener(() {
            calls.add(nesting ? 'inner' : 'outer');
            if (nesting) return;
            c.removeListener(removed);
            nesting = true;
            c.notifyListeners();
            nesting = false;
          })
          ..addListener(removed)
          ..addListener(tail)
          ..notifyListeners();

        expect(calls, ['outer', 'inner', 'tail', 'tail']);
        expect(c.globalListenersCount, 2);
      },
    );
  });

  group('changeVersion & applyConfigured', () {
    test('configured changes move changeVersion and tell no listener', () {
      final controller = core.Controller();
      addTearDown(controller.dispose);
      var calls = 0;
      controller.addListener(() => calls++);
      final version = controller.changeVersion;
      final result = controller.applyConfigured(() {
        expect(controller.isConfiguring, isTrue);
        controller
          ..notifyListeners()
          ..applyConfigured(controller.notifyListeners);
        return 7;
      });
      expect(result, 7);
      expect(calls, 0);
      expect(controller.isConfiguring, isFalse);
      expect(controller.changeVersion, version + 2);
      controller.notifyListeners();
      expect(calls, 1);
      expect(controller.changeVersion, version + 3);
    });
  });

  group('ValueController', () {
    test('nullable history and nullable value updates remain distinct', () {
      final controller = core.ValueController<int?>(null);
      addTearDown(controller.dispose);
      final ValueListenable<int?> source = controller;
      expect(source.value, isNull);
      expect(controller.hasPreviousValue, isFalse);
      controller.value = 1;
      expect(controller.hasPreviousValue, isTrue);
      expect(controller.previousValue, isNull);
      final payloads = <Object?>[];
      controller
        ..addPayloadListener((_, value) => payloads.add(value))
        // Explicit null payload is verified intentionally here.
        // ignore: avoid_redundant_argument_values
        ..notifyListeners(value: null)
        ..notifyListeners()
        ..notifyListeners(value: 99)
        ..value = null;
      expect(payloads, [1, 1, 99, null]);
    });

    test('equal and silent updates do not notify; disposal freezes value', () {
      final controller = core.ValueController<int>(0);
      var deliveries = 0;
      controller.addListener(() => deliveries++);
      expect(controller.update(0), isFalse);
      expect(controller.update(1, notify: false), isTrue);
      expect(controller.value, 1);
      expect(deliveries, 0);
      controller.value = 2;
      expect(deliveries, 1);
      controller.dispose();
      expect(controller.update(3), isFalse);
      expect(controller.value, 2);
    });
  });
}
