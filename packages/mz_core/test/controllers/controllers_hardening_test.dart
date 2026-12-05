import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _SubclassErrorController extends Controller {
  _SubclassErrorController(this._onError);

  final NotificationErrorHandler _onError;

  @override
  NotificationErrorHandler? get notificationErrorHandler => _onError;
}

class _CustomNotifyController extends Controller {
  final recordedCalls = <(String?, Object?, Object?)>[];

  @override
  void notifyListeners({String? debugKey, Object? key, Object? value}) {
    recordedCalls.add((debugKey, key, value));
    super.notifyListeners(debugKey: debugKey, key: key, value: value);
  }
}

void main() {
  group('Controllers hardening', () {
    test(
      'ValueController clearPreviousValue and addValueListener lifecycle',
      () {
        final vc = ValueController<int>(1);
        final seen = <int>[];
        final cancel = vc.addValueListener(seen.add);
        expect(vc.keyedListenersCount('missing'), 0);

        vc.value = 2;
        expect(seen, [2]);
        expect(vc.previousValue, 1);
        expect(vc.hasPreviousValue, isTrue);

        vc.clearPreviousValue();
        expect(vc.hasPreviousValue, isFalse);
        expect(vc.previousValue, isNull);

        cancel();
        cancel();
        vc.value = 3;
        expect(seen, [2]);

        vc.dispose();
        final afterDispose = vc.addValueListener(seen.add);
        afterDispose();
        expect(seen, [2]);
      },
    );

    test('default error handler reports listener errors to Zone', () {
      final errors = <Object>[];
      runZonedGuarded(() {
        final c = Controller()
          ..addListener(() => throw StateError('listener boom'))
          ..notifyListeners()
          ..dispose();
        expect(c.isDisposed, isTrue);
      }, (error, _) => errors.add(error));
      expect(errors, hasLength(1));
      expect(errors.single, isA<StateError>());
    });

    test('subclass overriding notificationErrorHandler captures errors', () {
      final errors = <Object>[];
      final c = _SubclassErrorController((error, _) => errors.add(error))
        ..addListener(() => throw StateError('boom'))
        ..notifyListeners()
        ..dispose();
      expect(c.isDisposed, isTrue);
      expect(errors, hasLength(1));
      expect(errors.single, isA<StateError>());
    });

    test('empty or all-null key iterable notifies global listeners', () {
      final c = Controller();
      addTearDown(c.dispose);
      var globalCalls = 0;
      c
        ..addListener(() => globalCalls++)
        ..notifyListeners(key: const <Object>[])
        ..notifyListeners(key: const <Object?>[null, null]);
      expect(globalCalls, 2);
    });

    test(
      'Controller, ValueController, and external Controller subclasses share '
      'identical notifyListeners defaults across VM, JS, and WASM',
      () {
        final base = Controller();
        addTearDown(base.dispose);
        final basePayloads = <Object?>[];
        base
          ..addPayloadListener((_, value) => basePayloads.add(value))
          ..notifyListeners()
          ..notifyListeners(key: 'k', value: 'hello')
          // Explicit null payload is verified intentionally here.
          // ignore: avoid_redundant_argument_values
          ..notifyListeners(value: null);
        expect(basePayloads, [null, 'hello', null]);

        final vc = ValueController<int?>(0);
        addTearDown(vc.dispose);
        final vcPayloads = <Object?>[];
        vc.addPayloadListener((_, value) => vcPayloads.add(value));
        expect(vc.update(null), isTrue);
        expect(vc.update(5), isTrue);
        vc
          // Explicit null payload is verified intentionally here.
          // ignore: avoid_redundant_argument_values
          ..notifyListeners(value: null)
          ..notifyListeners()
          ..notifyListeners(value: 7)
          ..value = null;
        expect(vcPayloads, [null, 5, 5, 5, 7, null]);
        vc.value = 11;

        final sub = _CustomNotifyController();
        addTearDown(sub.dispose);
        final subPayloads = <Object?>[];
        sub.addPayloadListener((_, value) => subPayloads.add(value));

        void notifyAsBase(Controller target) {
          target
            ..notifyListeners()
            // Explicit null payload is verified intentionally here.
            // ignore: avoid_redundant_argument_values
            ..notifyListeners(value: null)
            ..notifyListeners(key: 'k', value: 42);
        }

        notifyAsBase(vc);
        notifyAsBase(sub);
        expect(vcPayloads, [null, 5, 5, 5, 7, null, 11, 11, 11, 42]);
        expect(subPayloads, [null, null, 42]);
        expect(sub.recordedCalls, [
          (null, null, null),
          (null, null, null),
          (null, 'k', 42),
        ]);
      },
    );
  });

  group('Collection extensions hardening', () {
    test('IntMZX.fillTo<T> returns typed Map<int, T>', () {
      final map = 0.fillTo<String>(3, 'x');
      expect(map, isA<Map<int, String>>());
      expect(map, {0: 'x', 1: 'x', 2: 'x', 3: 'x'});
      expect(3.fillTo<int>(1, 0), isEmpty);
    });

    test(
      'StringMZX.toCapitalizedWords preserves astral emoji surrogate pairs',
      () {
        expect('hello 🌍 world'.toCapitalizedWords(), 'Hello 🌍 World');
        expect('😀test foo'.toCapitalizedWords(), '😀test Foo');
      },
    );

    test(
      'ListMZX.removeAll handles unmodifiable lists when nothing matches',
      () {
        final unmodifiable = List<int>.unmodifiable([1, 2, 3]);
        expect(() => unmodifiable.removeAll([99]), returnsNormally);
        final mutable = [1, 2, 3, 2, 4]..removeAll([2, 4]);
        expect(mutable, [1, 3, 2]);
      },
    );

    test('IterableMZX.indexOf matches by equality', () {
      final items = ['a', 'b', 'c', 'b'].where((_) => true);
      expect(items.indexOf('b'), 1);
      expect(items.indexOf('b', 2), 3);
      expect(items.indexOf('z'), -1);
    });

    test(
      'NumMZX.toStringAsFixedFloor validates fractionDigits unconditionally',
      () {
        expect(() => 1.5.toStringAsFixedFloor(-1), throwsRangeError);
        expect(() => 1.5.toStringAsFixedFloor(21), throwsRangeError);
        expect(1.234.toStringAsFixedFloor(2), '1.23');
        expect(2.0.toStringAsFixedFloor(4), '2.0');
      },
    );
  });
}
