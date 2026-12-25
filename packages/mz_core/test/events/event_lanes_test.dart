// Work that has to wait for other work of its key, or of a sequential queue,
// starts in the order of the queue and costs nothing until it can.

import 'dart:async';
import 'dart:math';

import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_queue_pump.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

void main() {
  group('events that wait are not looked at', () {
    const count = 2000;

    // Adds [count] events while the first one runs, and returns how often one
    // of them was asked whether it is paused until all have ended.
    Future<int> looks(
      ExecutionMode mode,
      Object? Function(int i) keyOf, {
      List<Object?> running = const [0],
    }) async {
      final manager = EventManager<void>(mode: mode);
      addTearDown(manager.dispose);
      final gate = Completer<void>();
      var looks = 0;
      final ends = [
        for (final key in running)
          manager.enqueue(_Event(key, () => gate.future, () {})),
        for (var i = 0; i < count; i++)
          manager.enqueue(_Event(keyOf(i), () async => i, () => looks++)),
      ];
      await pumpEventQueue();
      gate.complete();
      await Future.wait([for (final end in ends) Future<Object?>.value(end)]);
      return looks;
    }

    test('behind one busy key', () async {
      expect(await looks(const Keyed(), (_) => 0), lessThan(4 * count));
    });

    test('behind a busy key, with free ones between them', () async {
      expect(
        await looks(const Keyed(), (i) => i.isEven ? 0 : i),
        lessThan(4 * count),
      );
    });

    test('without a key', () async {
      expect(
        await looks(const Keyed(), (_) => null, running: [null]),
        lessThan(4 * count),
      );
    });

    test('without a key, while others wait for capacity', () async {
      expect(
        await looks(
          const Keyed(maxConcurrency: 1),
          (i) => i.isEven ? null : i,
        ),
        lessThan(4 * count),
      );
    });
  });

  for (final mode in const [
    Sequential(),
    Concurrent(maxConcurrency: 2),
    Keyed(),
    Keyed(maxConcurrency: 2),
    Keyed(maxConcurrency: 2, allowKeylessSyncBypass: false),
  ]) {
    test('random work starts as the rules say, in $mode', () async {
      for (final seed in fuzzSeeds(200)) {
        final random = Random(seed);
        final started = <_Work>[];
        final pump = EventQueuePump<_Work>(mode: mode);
        final model = _Model(mode);
        for (var step = 0; step < 40; step++) {
          final reason = 'seed $seed, step $step';
          _Work? any(Iterable<_Work> works) => works.isEmpty
              ? null
              : works.elementAt(random.nextInt(works.length));
          switch (random.nextInt(10)) {
            case 0 || 1:
              any(model.running)?.end();
            case 2:
              any(model.queued.where((work) => work.isPaused))?.isPaused =
                  false;
            case 3:
              any(model.queued)?.arrive();
            case 4:
              if (any(model.queued) case final work?) {
                pump.remove(work);
                model.queued.remove(work);
              }
            case 5 when random.nextInt(6) == 0:
              pump.clearEvents();
              model.queued.clear();
            default:
              for (var i = random.nextInt(4); i >= 0; i--) {
                final work = _Work(
                  started.add,
                  order: step * 10 - i,
                  concurrencyKey: random.nextInt(3) == 0
                      ? null
                      : random.nextInt(3),
                  priority: random.nextInt(3),
                  isPaused: random.nextInt(6) == 0,
                  waits: random.nextInt(6) == 0,
                  isAsync: random.nextInt(4) > 0,
                );
                pump.add(work);
                model.queued.add(work);
              }
          }
          pump.scheduleNext();
          await pumpEventQueue();
          final expected = model.start();
          expect(started, expected, reason: reason);
          expect(pump.queue, model.queued, reason: reason);
          expect(pump.queueLength, model.queued.length, reason: reason);
          for (var key = 0; key < 3; key++) {
            final queued = model.queued.where((w) => w.concurrencyKey == key);
            expect(pump.firstQueuedForKey(key), queued.firstOrNull);
            expect(
              pump.hasKey(key),
              queued.isNotEmpty ||
                  mode is Keyed &&
                      model.running.any((w) => w.concurrencyKey == key),
              reason: reason,
            );
          }
          started.clear();
        }
        pump.close();
      }
    });
  }
}

/// The rules, by a walk through all queued work for each start.
class _Model {
  _Model(this.mode);

  final ExecutionMode mode;
  final _queued = <_Work>[];
  final _running = <_Work>[];

  List<_Work> get queued => _queued
    ..sort(
      (a, b) => a.priority == b.priority
          ? a.order - b.order
          : b.priority - a.priority,
    );

  List<_Work> get running =>
      _running..removeWhere((work) => work.hasEnded || !work.isAsync);

  bool _shareLane(_Work a, _Work b) => switch (mode) {
    Sequential() => true,
    Keyed() => a.concurrencyKey == b.concurrencyKey,
    _ => false,
  };

  bool _canStart(_Work work) {
    final capacity = switch (mode) {
      Sequential() => 1,
      Concurrent(:final maxConcurrency) ||
      Keyed(:final maxConcurrency) => maxConcurrency,
      RateLimited() => null,
    };
    final bypasses = switch (mode) {
      Keyed(:final allowKeylessSyncBypass) =>
        allowKeylessSyncBypass && work.concurrencyKey == null,
      _ => false,
    };
    return !work.isPaused &&
        work.turn == null &&
        (capacity == null || running.length < capacity || bypasses) &&
        !running.any((other) => _shareLane(other, work)) &&
        !_queued.any(
          (other) =>
              other.turn != null &&
              _shareLane(other, work) &&
              other.order < work.order &&
              other.priority >= work.priority,
        );
  }

  List<_Work> start() {
    final started = <_Work>[];
    while (true) {
      final next = queued.where(_canStart).firstOrNull;
      if (next == null) return started;
      _queued.remove(next);
      _running.add(next);
      started.add(next);
    }
  }
}

class _Work
    implements EventQueueWork, EventQueueKeyedWork, EventQueueOrderedWork {
  _Work(
    this.onStart, {
    required this.order,
    required this.concurrencyKey,
    required this.priority,
    required this.isPaused,
    required bool waits,
    required this.isAsync,
  }) : _turn = waits ? Completer<void>() : null;

  final void Function(_Work work) onStart;
  final int order;
  final bool isAsync;
  final _end = Completer<void>();
  Completer<void>? _turn;

  @override
  final Object? concurrencyKey;

  @override
  final int priority;

  @override
  bool isPaused;

  @override
  Future<void>? get turn => _turn?.future;

  /// Its turn has come.
  void arrive() {
    _turn?.complete();
    _turn = null;
  }

  bool get hasEnded => _end.isCompleted;

  void end() => _end.complete();

  @override
  FutureOr<Object?> execute() {
    onStart(this);
    return isAsync ? _end.future : null;
  }

  @override
  void setQueued({required bool value}) {}

  @override
  void cancelQueued(Object? reason) {}

  @override
  String toString() =>
      '#$order key $concurrencyKey, priority $priority'
      '${isPaused ? ', paused' : ''}${turn == null ? '' : ', waits'}';
}

class _Event extends BaseEvent<void> {
  _Event(this.concurrencyKey, this.action, this.onLook);

  final Future<Object?> Function() action;
  final void Function() onLook;

  @override
  final Object? concurrencyKey;

  @override
  bool get isPaused {
    onLook();
    return super.isPaused;
  }

  @override
  Future<Object?> buildAction(EventManager<void> manager) => action();
}
