import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _ErrorHandlingController extends Controller {
  NotificationErrorHandler? get errorHandler => notificationErrorHandler;
  set errorHandler(NotificationErrorHandler? handler) {
    notificationErrorHandler = handler;
  }
}

void main() {
  group('Controller multi-key fast path, deduplication, and fallback', () {
    test(
      'notifies 2, 3, and 4 single-listener keys with deduplication and empty- '
      'match fast exit',
      () {
        final c = Controller();
        addTearDown(c.dispose);
        final log = <String>[];
        void l0() => log.add('l0');
        void l1() => log.add('l1');
        void l2() => log.add('l2');
        void l3() => log.add('l3');

        c
          ..addListener(l0, key: 'k0')
          ..addListener(l1, key: 'k1')
          ..addListener(l2, key: 'k2')
          ..addListener(l3, key: 'k3')
          // 0 matching keys in a List -> fast exit (count == 0).
          ..notifyListeners(key: const ['missingA', 'missingB']);
        expect(log, isEmpty);

        // 2 keys, 3 keys, 4 keys (all distinct).
        c.notifyListeners(key: const ['k0', 'k1']);
        expect(log, ['l0', 'l1']);
        log.clear();

        c.notifyListeners(key: const ['k0', 'k1', 'k2']);
        expect(log, ['l0', 'l1', 'l2']);
        log.clear();

        c.notifyListeners(key: const ['k0', 'k1', 'k2', 'k3']);
        expect(log, ['l0', 'l1', 'l2', 'l3']);
        log.clear();

        // Same callback registered on multiple keys -> runs once via fast
        // dedup.
        final c2 = Controller();
        addTearDown(c2.dispose);
        var sharedCalls = 0;
        void shared() => sharedCalls++;
        void other() => log.add('other');
        c2
          ..addListener(shared, key: const ['a', 'b', 'c', 'd'])
          ..notifyListeners(key: const ['a', 'b', 'c', 'd']);
        expect(sharedCalls, 1);

        // Mixed shared and distinct across 4 keys.
        final c3 = Controller();
        addTearDown(c3.dispose);
        var sCalls = 0;
        var oCalls = 0;
        void s() => sCalls++;
        void o() => oCalls++;
        c3
          ..addListener(s, key: const ['a', 'c'])
          ..addListener(o, key: const ['b', 'd'])
          ..notifyListeners(key: const ['a', 'b', 'c', 'd']);
        expect(sCalls, 1);
        expect(oCalls, 1);

        // 5+ distinct keys spill from _tryNotifyPlainListKeys to _uniqueKeys
        // HashSet + _notifyMultipleKeys.
        final c5 = Controller();
        addTearDown(c5.dispose);
        final hit = <int>[];
        for (var i = 0; i < 6; i++) {
          final idx = i;
          c5.addListener(() => hit.add(idx), key: 'k$i');
        }
        c5.notifyListeners(
          key: const ['k0', 'k1', 'k2', 'k3', 'k4', 'k5', 'k2', 'k5'],
        );
        expect(hit, [0, 1, 2, 3, 4, 5]);
        // Suppress unused warning on helper.
        expect(other, isNotNull);
      },
    );

    test(
      're-entrant removal and disposal during 4-key fast path respects '
      'mutation version',
      () {
        final c = Controller();
        addTearDown(c.dispose);
        final fired = <String>[];
        late void Function() l1;
        late void Function() l2;
        late void Function() l3;

        l1 = () => fired.add('l1');
        l2 = () => fired.add('l2');
        l3 = () => fired.add('l3');

        c
          ..addListener(() {
            fired.add('l0');
            // Remove k1 and k3 re-entrantly; leave k2 alive.
            c
              ..removeListener(l1, key: 'k1')
              ..removeListener(l3, key: 'k3');
          }, key: 'k0')
          ..addListener(l1, key: 'k1')
          ..addListener(l2, key: 'k2')
          ..addListener(l3, key: 'k3')
          ..notifyListeners(key: const ['k0', 'k1', 'k2', 'k3']);
        expect(fired, ['l0', 'l2']);

        // Re-entrant remove of k2 and k3 still checks _isKeyedSingleAlive for
        // k3 when alive.
        final c2 = Controller();
        addTearDown(c2.dispose);
        final fired2 = <String>[];
        void k1Fn() => fired2.add('k1');
        void k2Fn() => fired2.add('k2');
        void k3Fn() => fired2.add('k3');
        c2
          ..addListener(() {
            fired2.add('k0');
            c2.removeListener(k1Fn, key: 'k1');
          }, key: 'k0')
          ..addListener(k1Fn, key: 'k1')
          ..addListener(k2Fn, key: 'k2')
          ..addListener(k3Fn, key: 'k3')
          ..notifyListeners(key: const ['k0', 'k1', 'k2', 'k3']);
        expect(fired2, ['k0', 'k2', 'k3']);
      },
    );

    test(
      'multiple keys with global complex listener delivers both global complex '
      'and keyed',
      () {
        final c = Controller();
        addTearDown(c.dispose);
        final events = <String>[];
        void globalPayload(Object? key, Object? value) {
          events.add('global:$key:$value');
        }

        c
          ..addPayloadListener(globalPayload)
          ..addListener(() => events.add('k1'), key: 'k1')
          ..addListener(() => events.add('k2'), key: 'k2')
          ..notifyListeners(key: const ['k1', 'k2'], value: 'v');
        expect(events, ['global:[k1, k2]:v', 'k1', 'k2']);

        // Global payload listener removal with key: null clears _globalComplex.
        c.removePayloadListener(globalPayload);
        expect(c.globalListenersCount, 0);
      },
    );
  });

  group('Controller complex delivery, error boundaries, and tombstones', () {
    test(
      'notificationErrorHandler setter captures keyed single, list, and '
      'complex errors',
      () {
        final errors = <Object>[];
        final c = _ErrorHandlingController()
          ..errorHandler = (e, _) => errors.add(e);
        addTearDown(c.dispose);

        // Single keyed plain listener throws.
        c
          ..addListener(() => throw StateError('single keyed'), key: 's')
          ..notifyListeners(key: 's');
        expect(errors, hasLength(1));

        // Multi keyed plain listener throws.
        c
          ..addListener(() => throw StateError('multi 1'), key: 'm')
          ..addListener(() => throw StateError('multi 2'), key: 'm')
          ..notifyListeners(key: 'm');
        expect(errors, hasLength(3));

        // Single complex void listener (predicate != null) & throwing
        // predicate.
        var voidComplexRuns = 0;
        c
          ..addListener(
            () => voidComplexRuns++,
            key: 'cv1',
            predicate: (_, _) => true,
          )
          ..notifyListeners(key: 'cv1');
        expect(voidComplexRuns, 1);

        c
          ..addListener(
            () => fail('predicate threw'),
            key: 'cvErr',
            predicate: (_, _) => throw ArgumentError('pred boom'),
          )
          ..notifyListeners(key: 'cvErr');
        expect(errors, hasLength(4));
        expect(errors.last, isA<ArgumentError>());
      },
    );

    test(
      '_deliverComplexNoSeen handles multiple complex entries, predicates, '
      'tombstones, errors, and disposal',
      () {
        final errors = <Object>[];
        final c = _ErrorHandlingController()
          ..errorHandler = (e, _) => errors.add(e);
        addTearDown(c.dispose);

        final log = <String>[];
        late void Function() removableVoid;
        late KeyValueCallback removablePayload;

        removableVoid = () => log.add('void-ran');
        removablePayload = (k, v) => log.add('payload:$k:$v');

        // Register multiple complex entries on the same key with no plain
        // listeners
        // so _deliverComplexNoSeen takes the loop (end > 1).
        c
          // 1. Predicate returns false -> skipped.
          ..addListener(
            () => log.add('never'),
            key: 'k',
            predicate: (_, _) => false,
          )
          // 2. Payload listener that removes entry 3 before entry 3 runs.
          ..addPayloadListener(
            (k, v) {
              log.add('first:$v');
              c.removeListener(removableVoid, key: 'k');
            },
            key: 'k',
          )
          // 3. Removed before running -> hits !entry.active continue.
          ..addListener(
            removableVoid,
            key: 'k',
            predicate: (_, _) => true,
          )
          // 4. Predicate throws -> caught and reported to error handler.
          ..addListener(
            () => log.add('bad'),
            key: 'k',
            predicate: (_, _) => throw StateError('pred2'),
          )
          // 5. Predicate removes itself re-entrantly -> hits !entry.active
          // after predicate.
          ..addPayloadListener(
            removablePayload,
            key: 'k',
            predicate: (_, _) {
              c.removePayloadListener(removablePayload, key: 'k');
              return true;
            },
          )
          // 6. Void listener with predicate == true runs.
          ..addListener(
            () => log.add('last-void'),
            key: 'k',
            predicate: (_, _) => true,
          )
          ..notifyListeners(key: 'k', value: 7);

        expect(log, ['first:7', 'last-void']);
        expect(errors, hasLength(1));

        // Predicate disposing controller stops loop immediately.
        final cDisp = Controller();
        var afterDisp = false;
        cDisp
          ..addListener(
            () {},
            key: 'd',
            predicate: (_, _) {
              cDisp.dispose();
              return true;
            },
          )
          ..addListener(
            () => afterDisp = true,
            key: 'd',
            predicate: (_, _) => true,
          )
          ..notifyListeners(key: 'd');
        expect(afterDisp, isFalse);
      },
    );

    test(
      'hasListeners checks live global, keyed plain, and keyed complex '
      'listeners while tombstones exist',
      () {
        // 1. Global alive while tombstones exist.
        final c1 = Controller();
        addTearDown(c1.dispose);
        bool? hasWhileTombstoned1;
        void g2() {}
        c1
          ..addListener(() {
            c1.removeListener(g2);
            hasWhileTombstoned1 = c1.hasListeners;
          })
          ..addListener(g2)
          ..notifyListeners();
        expect(hasWhileTombstoned1, isTrue);

        // 2. Only keyed plain alive while tombstones exist.
        final c2 = Controller();
        addTearDown(c2.dispose);
        bool? hasWhileTombstoned2;
        late void Function() k1;
        k1 = () {
          c2.removeListener(k1, key: 'k1');
          hasWhileTombstoned2 = c2.hasListeners;
        };
        c2
          ..addListener(k1, key: 'k1')
          ..addListener(() {}, key: 'k2')
          ..notifyListeners(key: 'k1');
        expect(hasWhileTombstoned2, isTrue);

        // 3. Only keyed complex alive while tombstones exist, then none alive.
        final c3 = Controller();
        addTearDown(c3.dispose);
        bool? hasComplexAlive;
        bool? hasNoneAlive;
        void kp1(Object? _, Object? _) {}
        late KeyValueCallback kp2;
        kp2 = (_, _) {
          c3.removePayloadListener(kp1, key: 'c1');
          hasComplexAlive = c3.hasListeners;
          c3.removePayloadListener(kp2, key: 'c2');
          hasNoneAlive = c3.hasListeners;
        };
        c3
          ..addPayloadListener(kp1, key: 'c1')
          ..addPayloadListener(kp2, key: 'c2')
          ..notifyListeners(key: 'c2');
        expect(hasComplexAlive, isTrue);
        expect(hasNoneAlive, isFalse);
        // Exiting notifyListeners compacts _keyedComplex tombstones and clears
        // empty map.
        expect(c3.hasListeners, isFalse);
      },
    );

    test('multi-key list fast path deduplicates method tear-offs', () {
      // Method tear-off deduplication across 2..4 keys.
      final c = Controller();
      addTearDown(c.dispose);
      final receiver = _TearOffReceiver();
      c
        ..addListener(receiver.onNotify, key: 'k1')
        ..addListener(receiver.onNotify, key: 'k2')
        ..addListener(receiver.onNotify, key: 'k3')
        ..addListener(receiver.onNotify, key: 'k4')
        ..notifyListeners(key: const <String>['k1', 'k2', 'k3', 'k4']);
      expect(receiver.calls, 1);
    });
  });
}

final class _TearOffReceiver {
  int calls = 0;
  void onNotify() => calls++;
}
