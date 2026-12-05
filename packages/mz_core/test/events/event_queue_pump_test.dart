import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_queue_pump.dart';
import 'package:test/test.dart';

class _Work implements EventQueueWork {
  _Work(this.action, {this.priority = 0, this.isPaused = false, this.onCancel});
  final FutureOr<Object?> Function() action;
  final void Function()? onCancel;
  bool queued = false;
  int cancellations = 0;

  @override
  final int priority;
  @override
  bool isPaused;

  @override
  void setQueued({required bool value}) => queued = value;

  @override
  FutureOr<Object?> execute() => action();

  @override
  void cancelQueued(Object? reason) {
    cancellations++;
    onCancel?.call();
  }
}

class _RejectingWork extends _Work {
  _RejectingWork() : super(() => null);

  final values = <bool>[];

  @override
  void setQueued({required bool value}) {
    values.add(value);
    if (value) throw StateError('rejected');
  }
}

class _UnreadableStopwatch implements Stopwatch {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('the batch clock was read');
}

/// A batch clock that never advances, so a busy machine cannot end a
/// dispatch turn on the frame budget before the work a test expects in it.
Stopwatch _frozenClock() =>
    FakeAsync().getClock(DateTime.utc(2026)).stopwatch();

/// A batch clock on which every read finds [step] more time gone, like a
/// machine too slow to finish a turn's work within the frame budget.
class _SteppingStopwatch implements Stopwatch {
  _SteppingStopwatch(this.step);

  final Duration step;
  int _reads = 0;

  @override
  int get elapsedMicroseconds => step.inMicroseconds * _reads++;

  @override
  void reset() => _reads = 0;

  @override
  void start() {}

  @override
  void stop() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final failCancellation in [false, true]) {
    test('clear preserves first failure when replacement scheduling fails '
        'cancellation=$failCancellation', () {
      final clockFailure = StateError('clock');
      final cancellationFailure = StateError('cancel');
      final pump = EventQueuePump<_Work>(
        mode: const RateLimited(limit: 1, window: Duration(seconds: 1)),
        elapsedTime: () => throw clockFailure,
      );
      final replacement = _Work(() => null);
      final first = _Work(
        () => null,
        onCancel: () {
          pump.add(replacement);
          if (failCancellation) throw cancellationFailure;
        },
      );
      final second = _Work(() => null);
      pump
        ..add(first)
        ..add(second);
      expect(
        pump.clearEvents,
        throwsA(same(failCancellation ? cancellationFailure : clockFailure)),
      );
      expect(first.cancellations, 1);
      expect(second.cancellations, 1);
      expect(first.queued, isFalse);
      expect(second.queued, isFalse);
      expect(pump.queue, [replacement]);
      expect(replacement.queued, isTrue);
      expect(pump.activeEventCount, 0);
      pump
        ..close()
        ..clearEvents();
    });
  }

  test('stable priority ordering uses the shared pump', () {
    final pump = EventQueuePump<_Work>(
      batchStopwatch: _frozenClock(),
    );
    addTearDown(pump.close);
    final order = <String>[];
    pump
      ..add(_Work(() => order.add('low')))
      ..add(_Work(() => order.add('high first'), priority: 2))
      ..add(_Work(() => order.add('medium'), priority: 1))
      ..add(_Work(() => order.add('high second'), priority: 2))
      ..processQueue();
    expect(order, ['high first', 'high second', 'medium', 'low']);
    expect(pump.queue, isEmpty);
    expect(pump.activeEventCount, 0);
  });

  test('addFirst jumps the queue; later adds still order by priority', () {
    final pump = EventQueuePump<_Work>(
      batchStopwatch: _frozenClock(),
    );
    addTearDown(pump.close);
    final order = <String>[];
    final jumped = _Work(() => order.add('jumped'));
    pump
      ..add(_Work(() => order.add('low')))
      ..addFirst(jumped)
      ..addFirst(_Work(() => order.add('jumped again')))
      ..add(_Work(() => order.add('low second')))
      ..add(_Work(() => order.add('higher'), priority: 1));
    expect(jumped.queued, isTrue);
    pump.processQueue();
    expect(order, ['higher', 'jumped again', 'jumped', 'low', 'low second']);
  });

  test('a null frameBudget ends turns by count and never reads the clock', () {
    final pump = EventQueuePump<_Work>(
      maxBatchSize: 2,
      frameBudget: null,
      batchStopwatch: _UnreadableStopwatch(),
      turnScheduler: (callback) => () {},
    );
    addTearDown(pump.close);
    var calls = 0;
    for (var index = 0; index < 3; index++) {
      pump.add(_Work(() => calls++));
    }
    pump.processQueue();
    expect(calls, 2);
    expect(pump.queue, hasLength(1));
    expect(
      () => EventQueuePump<_Work>(frameBudget: Duration.zero),
      throwsArgumentError,
    );
  });

  test('addFirst restores membership when the admission rejects it', () {
    final pump = EventQueuePump<_Work>();
    addTearDown(pump.close);
    final queued = _Work(() => null);
    final failing = _RejectingWork();
    pump.add(queued);
    expect(() => pump.addFirst(failing), throwsStateError);
    expect(pump.queue, [queued]);
    expect(failing.values, [true, false]);
    pump.close();
    expect(() => pump.addFirst(_Work(() => null)), throwsStateError);
  });

  test('paused admissions rotate without sustaining dispatch turns', () async {
    final pump = EventQueuePump<_Work>(
      batchStopwatch: _frozenClock(),
    );
    var calls = 0;
    final paused = _Work(() => calls++, isPaused: true);
    pump
      ..add(paused)
      ..add(_Work(() => calls++))
      ..processQueue();
    await _nextTurn();
    expect(calls, 1);
    expect(pump.queue, [paused]);
    expect(pump.isProcessing, isFalse);
    paused.isPaused = false;
    pump.processQueue();
    expect(calls, 2);
    expect(paused.queued, isFalse);
    pump.close();
  });

  test('paused work one turn cannot get through stops asking for turns', () {
    final turns = <void Function()>[];
    final pump = EventQueuePump<_Work>(
      batchStopwatch: _SteppingStopwatch(const Duration(milliseconds: 3)),
      turnScheduler: (callback) {
        turns.add(callback);
        return () => turns.remove(callback);
      },
    );
    addTearDown(pump.close);
    var calls = 0;
    final works = [
      for (var index = 0; index < 5; index++)
        _Work(() => calls++, isPaused: true),
    ]..forEach(pump.add);
    pump.processQueue();
    // Each turn gets through three paused admissions before the budget ends
    // it, fewer than the queue holds.
    for (var turn = 0; turn < 10 && turns.isNotEmpty; turn++) {
      turns.removeAt(0)();
    }
    expect(turns, isEmpty);
    expect(pump.isProcessing, isFalse);
    expect(calls, 0);
    expect(pump.queue, works);
    works[3].isPaused = false;
    pump.processQueue();
    // The first turn rotates three paused admissions again; the next one
    // starts the resumed admission.
    expect(turns, hasLength(1));
    turns.removeAt(0)();
    expect(calls, 1);
    expect(pump.queue, hasLength(4));
  });

  test('batch limits yield beyond the current microtask drain', () async {
    final pump = EventQueuePump<_Work>(
      batchStopwatch: _frozenClock(),
      maxBatchSize: 2,
    );
    var calls = 0;
    final finished = Completer<void>();
    for (var index = 0; index < 5; index++) {
      pump.add(
        _Work(() {
          calls++;
          if (calls == 5) finished.complete();
          return null;
        }),
      );
    }
    pump.processQueue();
    expect(calls, 2);
    await Future<void>.value();
    expect(calls, 2);
    await finished.future;
    expect(calls, 5);
    pump.close();
  });

  test(
    'concurrent slots remain occupied until physical Future completion',
    () async {
      final pump = EventQueuePump<_Work>(
        batchStopwatch: _frozenClock(),
        mode: const Concurrent(maxConcurrency: 2),
      );
      final first = Completer<Object?>();
      final second = Completer<Object?>();
      var calls = 0;
      final dispatched = Completer<void>();
      pump
        ..add(_Work(() => first.future))
        ..add(_Work(() => second.future))
        ..add(
          _Work(() {
            calls++;
            dispatched.complete();
            return null;
          }),
        )
        ..processQueue();
      expect(pump.activeEventCount, 2);
      expect(calls, 0);
      first.complete();
      await dispatched.future;
      expect(calls, 1);
      expect(pump.activeEventCount, 1);
      second.complete();
      await Future<void>.value();
      expect(pump.activeEventCount, 0);
      pump.close();
    },
  );

  test('rate windows and pause/resume retain window accounting', () {
    fakeAsync((clock) {
      final pump = EventQueuePump<_Work>(
        batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
        mode: const RateLimited(limit: 2, window: Duration(seconds: 1)),
        elapsedTime: () => clock.elapsed,
      );
      var calls = 0;
      for (var index = 0; index < 4; index++) {
        pump.add(_Work(() => calls++));
      }
      pump.processQueue();
      expect(calls, 2);
      pump.pauseEvents();
      clock.elapse(const Duration(milliseconds: 500));
      pump.resumeEvents();
      clock.elapse(const Duration(milliseconds: 499));
      expect(calls, 2);
      clock.elapse(const Duration(milliseconds: 1));
      expect(calls, 4);
      pump.close();
    });
  });

  test('clear cancels its snapshot and preserves reentrant replacements', () {
    final pump = EventQueuePump<_Work>();
    addTearDown(pump.close);
    final replacement = _Work(() => null);
    final first = _Work(() => null, onCancel: () => pump.add(replacement));
    final second = _Work(() => null);
    pump
      ..pauseEvents()
      ..add(first)
      ..add(second)
      ..clearEvents();
    expect(first.queued, isFalse);
    expect(second.queued, isFalse);
    expect(first.cancellations, 1);
    expect(second.cancellations, 1);
    expect(pump.queue, [replacement]);
  });

  test('clear attempts every cancellation before rethrowing first error', () {
    final pump = EventQueuePump<_Work>();
    addTearDown(pump.close);
    final failure = StateError('cancel');
    final first = _Work(() => null, onCancel: () => throw failure);
    final second = _Work(() => null);
    pump
      ..add(first)
      ..add(second);
    expect(pump.clearEvents, throwsA(same(failure)));
    expect(second.cancellations, 1);
    expect(pump.queue, isEmpty);
  });

  test(
    'synchronous port failure releases its slot and dispatches later work',
    () async {
      final pump = EventQueuePump<_Work>();
      final failure = StateError('execute');
      var calls = 0;
      pump
        ..add(_Work(() => throw failure))
        ..add(_Work(() => calls++));
      expect(pump.processQueue, throwsA(same(failure)));
      expect(pump.activeEventCount, 0);
      await _nextTurn();
      expect(calls, 1);
      pump.close();
    },
  );

  test('close cancels posted dispatch and rejects later admissions', () async {
    final pump = EventQueuePump<_Work>(maxBatchSize: 1);
    var calls = 0;
    pump
      ..add(_Work(() => calls++))
      ..add(_Work(() => calls++))
      ..processQueue()
      ..close();
    await _nextTurn();
    expect(calls, 1);
    expect(() => pump.add(_Work(() => null)), throwsStateError);
    pump.clearEvents();
    expect(pump.queue, isEmpty);
  });

  test('configuration rejects invalid release-mode values', () {
    expect(() => EventQueuePump<_Work>(maxBatchSize: 0), throwsArgumentError);
    expect(
      () => EventQueuePump<_Work>(frameBudget: Duration.zero),
      throwsArgumentError,
    );
    expect(
      () => EventQueuePump<_Work>(mode: const Concurrent(maxConcurrency: 0)),
      throwsArgumentError,
    );
    expect(
      () => EventQueuePump<_Work>(
        mode: const RateLimited(limit: 0, window: Duration(seconds: 1)),
      ),
      throwsArgumentError,
    );
  });

  test('closing from a callback stops further dispatch in that batch', () {
    final pump = EventQueuePump<_Work>();
    var calls = 0;
    pump
      ..add(
        _Work(() {
          calls++;
          pump.close();
          return null;
        }),
      )
      ..add(_Work(() => calls++))
      ..processQueue();
    expect(calls, 1);
    expect(pump.activeEventCount, 0);
    expect(pump.queue, hasLength(1));
    pump.clearEvents();
  });

  test('reentrant dispatch cannot exceed the current batch limit', () async {
    final pump = EventQueuePump<_Work>(
      batchStopwatch: _frozenClock(),
      maxBatchSize: 2,
    );
    var calls = 0;
    pump
      ..add(
        _Work(() {
          calls++;
          pump
            ..add(_Work(() => calls++))
            ..processQueue();
          return null;
        }),
      )
      ..add(_Work(() => calls++))
      ..processQueue();
    expect(calls, 2);
    await _nextTurn();
    expect(calls, 3);
    pump.close();
  });
  test('unowned async failure reports once after freeing the slot', () async {
    final failure = StateError('async work');
    final errors = <Object>[];
    final pump = EventQueuePump<_Work>();
    var laterCalls = 0;
    final dispatched = Completer<void>();
    runZonedGuarded(() {
      pump
        ..add(_Work(() => Future<Object?>.error(failure)))
        ..add(
          _Work(() {
            laterCalls++;
            dispatched.complete();
            return null;
          }),
        )
        ..processQueue();
    }, (error, stackTrace) => errors.add(error));
    await dispatched.future;
    expect(errors, [failure]);
    expect(laterCalls, 1);
    expect(pump.activeEventCount, 0);
    pump.close();
  });
}

Future<void> _nextTurn() {
  final completed = Completer<void>();
  scheduleEventTurn(completed.complete);
  return completed.future;
}
