import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_queue_pump.dart';
import 'package:test/test.dart';

void main() {
  test('capacity read respects closure by the supplied clock', () {
    late EventQueuePump<_Work> pump;
    pump = EventQueuePump<_Work>(
      mode: const RateLimited(limit: 1, window: Duration(seconds: 1)),
      elapsedTime: () {
        pump.close();
        return Duration.zero;
      },
    );
    expect(pump.canStartMore, isFalse);
    expect(pump.isClosed, isTrue);
  });

  for (final pause in [false, true]) {
    test(
      'clock ${pause ? 'pause' : 'close'} prevents dispatch in this turn',
      () {
        late EventQueuePump<_Work> pump;
        var first = true;
        var calls = 0;
        var clockReads = 0;
        pump = EventQueuePump<_Work>(
          mode: const RateLimited(limit: 1, window: Duration(seconds: 1)),
          elapsedTime: () {
            clockReads++;
            if (first) {
              first = false;
              if (pause) {
                pump.pauseEvents();
              } else {
                pump.close();
              }
            }
            return Duration.zero;
          },
        )..add(_Work(() => calls++));
        // Assign before dispatch: the clock reads this local pump.
        expect(pump.processQueue, returnsNormally);
        expect(calls, 0);
        expect(pump.queue, hasLength(1));
        expect(pump.activeEventCount, 0);
        expect(pump.isProcessing, isFalse);
        if (pause) {
          pump.resumeEvents();
          expect(calls, 1);
          pump.close();
        } else {
          final reads = clockReads;
          pump.scheduleNext();
          expect(pump.canStartMore, isFalse);
          expect(clockReads, reads);
        }
        pump.clearEvents();
      },
    );
  }

  test('clock failure releases dispatch state and supports explicit retry', () {
    var fail = true;
    var calls = 0;
    final failure = StateError('clock failed');
    final pump = EventQueuePump<_Work>(
      mode: const RateLimited(limit: 1, window: Duration(seconds: 1)),
      elapsedTime: () {
        if (fail) throw failure;
        return Duration.zero;
      },
    )..add(_Work(() => calls++));
    addTearDown(pump.close);
    expect(pump.processQueue, throwsA(same(failure)));
    expect(pump.isProcessing, isFalse);
    expect(pump.activeEventCount, 0);
    expect(pump.queue, hasLength(1));
    fail = false;
    pump.processQueue();
    expect(calls, 1);
    expect(pump.queue, isEmpty);
  });

  test('metadata read failure releases dispatch state without losing work', () {
    var fail = true;
    var calls = 0;
    final failure = StateError('paused metadata failed');
    final pump = EventQueuePump<_Work>()
      ..add(
        _Work(
          () => calls++,
          paused: () {
            if (fail) throw failure;
            return false;
          },
        ),
      );
    addTearDown(pump.close);
    expect(pump.processQueue, throwsA(same(failure)));
    expect(pump.isProcessing, isFalse);
    expect(pump.queue, hasLength(1));
    fail = false;
    pump.processQueue();
    expect(calls, 1);
  });

  for (final pause in [false, true]) {
    test(
      'clock ${pause ? 'pause' : 'close'} cannot create a late rate timer',
      () {
        fakeAsync((clock) {
          late EventQueuePump<_Work> pump;
          var reads = 0;
          var calls = 0;
          pump =
              EventQueuePump<_Work>(
                  batchStopwatch: clock
                      .getClock(DateTime.utc(2026))
                      .stopwatch(),
                  mode: const RateLimited(
                    limit: 1,
                    window: Duration(seconds: 1),
                  ),
                  elapsedTime: () {
                    if (++reads == 4) {
                      if (pause) {
                        pump.pauseEvents();
                      } else {
                        pump.close();
                      }
                    }
                    return clock.elapsed;
                  },
                )
                ..add(_Work(() => calls++))
                ..add(_Work(() => calls++));
          // Assign before dispatch: the clock reads this local pump.
          expect(pump.processQueue, returnsNormally);
          expect(calls, 1);
          expect(clock.pendingTimers, isEmpty);
          expect(pump.queue, hasLength(1));
          pump
            ..close()
            ..clearEvents();
        });
      },
    );
  }

  test(
    'clock failure does not release an existing physical action slot',
    () async {
      final active = Completer<Object?>();
      final dispatched = Completer<void>();
      final failure = StateError('clock failed with active work');
      var reads = 0;
      var calls = 0;
      final pump =
          EventQueuePump<_Work>(
              mode: const RateLimited(limit: 2, window: Duration(seconds: 1)),
              elapsedTime: () {
                if (++reads == 2) throw failure;
                return Duration.zero;
              },
            )
            ..add(_Work(() => active.future))
            ..add(
              _Work(() {
                calls++;
                dispatched.complete();
                return null;
              }),
            );
      addTearDown(pump.close);
      expect(pump.processQueue, throwsA(same(failure)));
      expect(pump.activeEventCount, 1);
      expect(pump.isProcessing, isTrue);
      var idle = false;
      unawaited(pump.whenIdle.then((_) => idle = true));
      await Future<void>.value();
      expect(idle, isFalse);
      active.complete();
      await dispatched.future;
      expect(calls, 1);
      expect(pump.activeEventCount, 0);
      expect(idle, isTrue);
    },
  );
}

class _Work implements EventQueueWork {
  _Work(this.action, {this.paused});
  final FutureOr<Object?> Function() action;
  final bool Function()? paused;
  bool queued = false;
  @override
  int get priority => 0;
  @override
  bool get isPaused => paused?.call() ?? false;
  @override
  void setQueued({required bool value}) => queued = value;
  @override
  FutureOr<Object?> execute() => action();
  @override
  void cancelQueued(Object? reason) {}
}
