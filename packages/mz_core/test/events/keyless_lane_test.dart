import 'dart:async';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

class _Event extends BaseEvent<void> {
  _Event(
    this.run, {
    this.keylessLane,
    this.concurrencyKey,
    this.conflictPolicy,
  });

  final FutureOr<Object?> Function() run;

  @override
  final Object? keylessLane;

  @override
  final Object? concurrencyKey;

  @override
  final KeyConflictPolicy? conflictPolicy;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) => run();
}

void main() {
  late EventManager<void> manager;

  setUp(() => manager = EventManager(mode: const Keyed()));
  tearDown(() => manager.dispose());

  test('an event with a lane holds up no event without one', () async {
    final gate = Completer<Object?>();
    final slow = manager.enqueue(
      _Event(() => gate.future, keylessLane: 'calls'),
    );
    expect(slow, isA<Future<Object?>>());
    expect(manager.enqueue(_Event(() => 'at once')), 'at once');
    gate.complete('late');
    expect(await slow, 'late');
  });

  test('events of one lane run one after the other', () async {
    final log = <String>[];
    final gates = [for (var i = 0; i < 2; i++) Completer<void>()];
    final done = Future.wait([
      for (final (i, gate) in gates.indexed)
        Future<Object?>.value(
          manager.enqueue(
            _Event(() async {
              log.add('start $i');
              await gate.future;
              log.add('end $i');
              return null;
            }, keylessLane: 'calls'),
          ),
        ),
      Future<Object?>.value(
        manager.enqueue(_Event(() => log.add('last'), keylessLane: 'calls')),
      ),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(log, ['start 0']);
    gates.last.complete();
    gates.first.complete();
    await done;
    expect(log, ['start 0', 'end 0', 'start 1', 'end 1', 'last']);
  });

  test('a lane is no operation, and a key counts instead of it', () async {
    final gate = Completer<Object?>();
    final first = manager.enqueue(
      _Event(() => gate.future, keylessLane: 'calls', concurrencyKey: 'save'),
    );
    final second = manager.enqueue(
      _Event(() => gate.future, keylessLane: 'calls'),
    );
    expect(manager.activeEventCount, 2);
    expect(manager.operations.activeKeys, ['save']);
    gate.complete(1);
    await first;
    await second;
  });

  for (final policy in KeyConflictPolicy.values) {
    test(
      'a key that equals a lane has nothing to do with it: $policy',
      () async {
        final gate = Completer<Object?>();
        final laned = _Event(() => gate.future, keylessLane: 'a');
        final call = manager.enqueue(laned);
        var runs = 0;
        await manager.enqueue(
          _Event(
            () async => runs++,
            concurrencyKey: 'a',
            conflictPolicy: policy,
          ),
        );
        expect(runs, 1);
        gate.complete('stored');
        expect(await call, 'stored');
      },
    );
  }

  test('a synchronous event with a lane still needs no future', () {
    expect(manager.enqueue(_Event(() => 1, keylessLane: 'calls')), 1);
  });
}
