import 'package:mz_core/src/events/event_state_store.dart';
import 'package:test/test.dart';

final class _State {
  _State(this.id);
  final int id;
  void Function()? onCompare;

  @override
  // Identity fields are final; this hook exercises reentrant equality.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) {
    final callback = onCompare;
    onCompare = null;
    callback?.call();
    return other is _State && other.id == id;
  }

  @override
  // Identity fields are final; this hook exercises reentrant equality.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => id;
}

void main() {
  for (final equal in [false, true]) {
    test('nested equality write wins, equal=$equal', () {
      final initial = _State(1);
      final newest = _State(2);
      final store = EventStateStore(initial);
      final delivered = <_State?>[];
      store.addListener(delivered.add);
      initial.onCompare = () => store.value = newest;
      store.value = _State(equal ? 1 : 3);
      expect(store.value, same(newest));
      expect(delivered.length, 1);
      expect(delivered.single, same(newest));
    });

    test('equality reset invalidates outer write silently, equal=$equal', () {
      final initial = _State(1);
      final store = EventStateStore(initial);
      final delivered = <_State?>[];
      store.addListener(delivered.add);
      initial.onCompare = store.reset;
      store.value = _State(equal ? 1 : 2);
      expect(store.value, isNull);
      expect(delivered, isEmpty);
    });
  }

  test('nested update and restore still invalidates the outer write', () {
    final initial = _State(1);
    final middle = _State(2);
    final store = EventStateStore(initial);
    final delivered = <_State?>[];
    store.addListener(delivered.add);
    initial.onCompare = () {
      store
        ..value = middle
        ..value = initial;
    };
    store.value = _State(3);
    expect(store.value, same(initial));
    expect(delivered.length, 2);
    expect(delivered[0], same(middle));
    expect(delivered[1], same(initial));
  });

  test(
    'equality errors preserve committed nested state without outer delivery',
    () {
      for (final nested in [false, true]) {
        final initial = _State(1);
        final newest = _State(2);
        final store = EventStateStore(initial);
        final delivered = <_State?>[];
        store.addListener(delivered.add);
        final error = StateError('equality');
        initial.onCompare = () {
          if (nested) store.value = newest;
          throw error;
        };
        expect(() => store.value = _State(3), throwsA(same(error)));
        expect(store.value, same(nested ? newest : initial));
        expect(delivered.length, nested ? 1 : 0);
      }
    },
  );
}
