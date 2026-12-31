import 'dart:async';
import 'dart:math';

import 'package:meta/meta.dart';
import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_queue_pump.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

void main() {
  for (final mode in [
    const Sequential(),
    const Concurrent(maxConcurrency: 4),
    const Keyed(maxConcurrency: 4),
  ]) {
    test('work on the keys grows with the events, not faster, '
        'in ${mode.runtimeType}', () async {
      const count = 10000;
      for (final keys in [count, count ~/ 2]) {
        final manager = EventManager<int>(mode: mode);
        var steps = 0;
        final changed = <Object>[];
        manager.operations.addListener(() => changed.add(0));
        await Future.wait([
          for (var i = 0; i < count; i++)
            Future<Object?>.value(
              manager.enqueue(_Save(_Key(i % keys, () => steps++))),
            ),
        ]);
        expect(manager.operations.hasActive, isFalse);
        expect(changed.length, greaterThanOrEqualTo(2 * count));
        manager.dispose();
        expect(steps, lessThan(100 * count), reason: '$keys keys');
      }
    });
  }

  for (final mode in [
    const Sequential(),
    const Concurrent(maxConcurrency: 1),
    const Keyed(),
  ]) {
    test('a key that changes while its event waits holds nothing up, '
        'in ${mode.runtimeType}', () async {
      final manager = EventManager<int>(mode: mode)..pauseEvents();
      addTearDown(manager.dispose);
      final key = _Row(1);
      final done = [
        for (final key in [key, _Row(1), _Row(2), _Row(3)])
          Future<Object?>.value(manager.enqueue(_Save(key))),
      ];
      key.id = 2;
      manager.resumeEvents();
      await Future.wait(done).timeout(const Duration(seconds: 5));
      expect(manager.hasEvents, isFalse);
    });
  }

  test('finds the same work for a key as a walk through the queue', () {
    for (final seed in fuzzSeeds(300)) {
      final random = Random(seed);
      final pump = EventQueuePump<_Work>(
        mode: random.nextBool() ? const Keyed() : const Concurrent(),
      )..pauseEvents();
      for (var step = 0; step < 60; step++) {
        final key = random.nextInt(4);
        switch (random.nextInt(8)) {
          case 0:
            pump.addFirst(_Work(key, random.nextInt(3)));
          case 1 when !pump.hasNoWork:
            pump.remove(pump.queue.elementAt(random.nextInt(pump.queueLength)));
          case 2 when !pump.hasNoWork:
            pump.removeOldest();
          case 3 when random.nextInt(4) == 0:
            final expected = [...pump.queue.where((work) => work.key == key)];
            expect(pump.removeQueuedForKey(key), expected);
          case 4 when random.nextInt(8) == 0:
            pump
              ..clearEvents()
              ..pauseEvents();
          case 5 when random.nextInt(4) == 0:
            pump
              ..resumeEvents()
              ..pauseEvents();
          default:
            pump.add(
              _Work(random.nextInt(5) == 0 ? null : key, random.nextInt(3)),
            );
        }
        for (var key = 0; key < 4; key++) {
          final walked = pump.queue.where((work) => work.key == key);
          final reason = 'seed $seed, step $step, key $key';
          expect(
            pump.firstQueuedForKey(key),
            walked.firstOrNull,
            reason: reason,
          );
          expect(pump.hasKey(key), walked.isNotEmpty, reason: reason);
          expect(
            pump.firstQueuedForKey(key, exclude: walked.firstOrNull),
            walked.skip(1).firstOrNull,
            reason: reason,
          );
        }
      }
      pump.close();
    }
  });
}

/// Counts how often it is compared or hashed.
@immutable
class _Key {
  const _Key(this.id, this.onStep);
  final int id;
  final void Function() onStep;

  @override
  int get hashCode {
    onStep();
    return id;
  }

  @override
  bool operator ==(Object other) {
    onStep();
    return other is _Key && other.id == id;
  }
}

/// A key that can change, as a row that is its own key does.
class _Row {
  _Row(this.id);
  int id;

  @override
  // It is mutable on purpose.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => id;

  @override
  // It is mutable on purpose.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) => other is _Row && other.id == id;
}

class _Save extends BaseEvent<int> {
  _Save(this.key);
  final Object key;

  @override
  Object get concurrencyKey => key;

  @override
  Future<Object?> buildAction(EventManager<int> manager) async => null;
}

class _Work implements EventQueueWork, EventQueueKeyedWork {
  _Work(this.key, this.priority);
  final int? key;

  @override
  final int priority;

  @override
  Object? get concurrencyKey => key;

  @override
  bool get isPaused => false;

  @override
  void setQueued({required bool value}) {}

  @override
  void cancelQueued(Object? reason) {}

  @override
  FutureOr<Object?> execute() => null;
}
