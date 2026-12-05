import 'package:mz_core/src/events/event_state_store.dart';
import 'package:test/test.dart';

void main() {
  test('changed state commits before delivery and reset remains silent', () {
    final store = EventStateStore<String>('initial');
    final values = <String?>[];
    store
      ..addListener((state) {
        expect(store.value, state);
        values.add(state);
      })
      ..value = 'next'
      ..value = 'next'
      ..reset()
      ..value = 'after reset';
    expect(values, ['next', 'after reset']);
  });

  test('deferred removal preserves nested and outer captured delivery', () {
    final store = EventStateStore<int>();
    final calls = <String>[];
    void later(int? state) => calls.add('later $state');
    store
      ..addListener((state) {
        calls.add('first $state');
        if (state == 1) {
          store
            ..removeListener(later)
            ..value = 2;
        }
      })
      ..addListener(later)
      ..value = 1;
    expect(calls, ['first 1', 'first 2', 'later 2', 'later 1']);
    expect(store.value, 2);
    expect(store.listenerCount, 1);
    store.value = 3;
    expect(calls.last, 'first 3');
  });

  test(
    'addition enters nested notifications but not the current iteration',
    () {
      final store = EventStateStore<int>();
      final calls = <String>[];
      store
        ..addListener((state) {
          calls.add('first $state');
          if (state == 1) {
            store
              ..addListener((state) => calls.add('added $state'))
              ..value = 2;
          }
        })
        ..value = 1;
      expect(calls, ['first 1', 'first 2', 'added 2']);
      expect(store.listenerCount, 2);
    },
  );

  test('duplicate removals consume equal registrations in insertion order', () {
    final store = EventStateStore<int>();
    var calls = 0;
    late void Function(int?) listener;
    listener = (state) {
      calls++;
      if (calls == 1) {
        store
          ..removeListener(listener)
          ..removeListener(listener);
      }
    };
    store
      ..addListener(listener)
      ..addListener(listener)
      ..addListener(listener)
      ..value = 1;
    expect(calls, 3);
    expect(store.listenerCount, 1);
    store.value = 2;
    expect(calls, 4);
    store.removeListener(listener);
    expect(store.hasListeners, isFalse);
  });

  test('first error survives later errors and deferred cleanup still runs', () {
    final store = EventStateStore<int>();
    final first = StateError('first');
    var reachedLast = false;
    late void Function(int?) listener;
    listener = (state) {
      store.removeListener(listener);
      throw first;
    };
    store
      ..addListener(listener)
      ..addListener((_) => throw StateError('second'))
      ..addListener((_) => reachedLast = true);
    expect(() => store.value = 1, throwsA(same(first)));
    expect(reachedLast, isTrue);
    expect(store.listenerCount, 2);
  });

  test('bulk self-removal releases every stored registration', () {
    final store = EventStateStore<int>();
    var calls = 0;
    for (var index = 0; index < 10000; index++) {
      late void Function(int?) listener;
      listener = (_) {
        calls++;
        store.removeListener(listener);
      };
      store.addListener(listener);
    }
    store.value = 1;
    expect(calls, 10000);
    expect(store.listenerCount, 0);
    expect(store.hasListeners, isFalse);
    store.value = 2;
    expect(calls, 10000);
  });
}
