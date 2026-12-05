import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_queue_pump.dart';
import 'package:test/test.dart';

void Function() timerTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;

final class _Output extends LogOutput {
  final names = <String>[];
  @override
  Future<void> flush() async {}
  @override
  void writeEntry(LogEntry entry) => names.add(entry.name);
  @override
  void writeGroup(LogGroup group, List<LogEntry> entries) =>
      names.add('${group.id}:${entries.map((e) => e.name).join(',')}');
}

LogEntry _entry(String name) =>
    LogEntry(name: name, level: LogLevel.info, timestamp: DateTime.utc(2026));

final class _Work implements EventQueueWork {
  _Work(this.action);
  final FutureOr<Object?> Function() action;
  @override
  bool get isPaused => false;
  @override
  int get priority => 0;
  @override
  void setQueued({required bool value}) {}
  @override
  FutureOr<Object?> execute() => action();
  @override
  void cancelQueued(Object? reason) {}
}

void main() {
  test('injected logger turns keep FIFO batching and immediate discard', () {
    fakeAsync((clock) {
      final output = _Output();
      final logger =
          AsyncLogger(output: output, batchSize: 1, turnScheduler: timerTurn)
            ..logEntry(_entry('a'))
            ..logEntry(_entry('b'));
      Timer.run(() => output.names.add('other'));
      expect(output.names, isEmpty);
      clock.elapse(Duration.zero);
      expect(output.names, ['a', 'other', 'b']);
      logger
        ..logEntry(_entry('discard'))
        ..dispose();
      clock.elapse(const Duration(days: 1));
      expect(output.names, ['a', 'other', 'b']);
      expect(clock.nonPeriodicTimerCount, 0);
      expect(logger.pendingCount, 0);
    });
  });
  test(
    'injected pump budget uses borrowed stopwatch and keeps yielded turns',
    () {
      fakeAsync((clock) {
        final order = <int>[];
        final pump = EventQueuePump<_Work>(
          maxBatchSize: 10,
          turnScheduler: timerTurn,
          batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
        );
        for (var i = 0; i < 3; i++) {
          pump.add(
            _Work(() {
              order.add(i);
              clock.elapseBlocking(const Duration(milliseconds: 9));
              return null;
            }),
          );
        }
        Timer.run(() => order.add(-1));
        pump.processQueue();
        expect(order, [0]);
        clock.elapse(Duration.zero);
        expect(order, [0, -1, 1, 2]);
        expect(pump.activeEventCount, 0);
        expect(pump.queue, isEmpty);
        pump.close();
        expect(clock.nonPeriodicTimerCount, 0);
      });
    },
  );
  test(
    'default platform turns actually deliver and cancellation stays inert',
    () async {
      final output = _Output();
      final logger = AsyncLogger(output: output, batchSize: 1)
        ..logEntry(_entry('a'));
      scheduleEventTurn(() => output.names.add('other'));
      logger.logEntry(_entry('b'));
      await logger.close();
      expect(output.names, ['a', 'other', 'b']);
      var cancelled = false;
      final cancel = scheduleEventTurn(() => cancelled = true);
      cancel();
      cancel();
      final barrier = Completer<void>();
      scheduleEventTurn(barrier.complete);
      await barrier.future;
      expect(cancelled, isFalse);
      logger.dispose();
    },
  );
}
