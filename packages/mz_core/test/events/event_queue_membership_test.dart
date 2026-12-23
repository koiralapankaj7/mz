import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:mz_core/src/events/event_queue_pump.dart';
import 'package:test/test.dart';

void main() {
  for (final writeFirst in [false, true]) {
    test(
      'failed admission rolls back membership (write first: $writeFirst)',
      () {
        final pump = EventQueuePump<_Work>();
        addTearDown(pump.close);
        final failure = StateError('attach');
        final existing = _Work();
        final candidate = _Work(
          membership: ({required value}) {
            if (value) throw failure;
          },
          writeFirst: writeFirst,
        );
        pump.add(existing);
        expect(() => pump.add(candidate), throwsA(same(failure)));
        expect(pump.queue.single, same(existing));
        expect(existing.queued, isTrue);
        expect(candidate.queued, isFalse);
        expect(candidate.calls, 0);
      },
    );

    test(
      'failed dispatch preserves pending work (write first: $writeFirst)',
      () {
        final pump = EventQueuePump<_Work>();
        addTearDown(pump.close);
        final failure = StateError('detach');
        var fail = true;
        final work = _Work(
          writeFirst: writeFirst,
          membership: ({required value}) {
            if (!value && fail) throw failure;
          },
        );
        pump.add(work);
        expect(pump.processQueue, throwsA(same(failure)));
        expect(pump.queue.single, same(work));
        expect(work.queued, isTrue);
        expect(work.calls, 0);
        expect(pump.activeEventCount, 0);
        expect(pump.isProcessing, isFalse);
        fail = false;
        pump.processQueue();
        expect(work.calls, 1);
        expect(work.queued, isFalse);
        expect(pump.queue, isEmpty);
      },
    );
  }

  test('failed admission preserves a nested equal-valued replacement', () {
    final pump = EventQueuePump<_Work>();
    addTearDown(pump.close);
    final failure = StateError('attach');
    final first = _Work(priority: () => 3);
    final last = _Work();
    final replacement = _Work(priority: () => 1);
    final candidate = _Work(
      priority: () => 2,
      membership: ({required value}) {
        if (value) {
          pump.add(replacement);
          throw failure;
        }
      },
    );
    pump
      ..add(first)
      ..add(last);
    expect(() => pump.add(candidate), throwsA(same(failure)));
    expect(pump.queue.length, 3);
    final actual = pump.queue.toList();
    expect(actual[0], same(first));
    expect(actual[1], same(replacement));
    expect(actual[2], same(last));
    expect(candidate.queued, isFalse);
    expect(replacement.queued, isTrue);
  });

  for (final admission in [false, true]) {
    test('both membership failures are preserved (admission: $admission)', () {
      final pump = EventQueuePump<_Work>();
      addTearDown(pump.close);
      final primary = StateError('transition');
      final secondary = StateError('restoration');
      var failing = admission;
      final work = _Work(
        membership: ({required value}) {
          if (failing) throw value == admission ? primary : secondary;
        },
      );
      if (!admission) {
        pump.add(work);
        failing = true;
      }
      expect(
        admission ? () => pump.add(work) : pump.processQueue,
        throwsA(
          isA<EventQueueMembershipException>()
              .having(
                (error) => error.operationError,
                'transition',
                same(primary),
              )
              .having(
                (error) => error.restorationError,
                'restoration',
                same(secondary),
              ),
        ),
      );
      expect(pump.queue.length, admission ? 0 : 1);
      expect(work.calls, 0);
      expect(pump.activeEventCount, 0);
    });
  }

  test('attachment cannot dispatch before its membership callback returns', () {
    final pump = EventQueuePump<_Work>();
    addTearDown(pump.close);
    late _Work work;
    work = _Work(
      membership: ({required value}) {
        if (value) {
          pump.processQueue();
          expect(work.calls, 0);
        }
      },
    );
    pump.add(work);
    expect(work.calls, 0);
    pump.processQueue();
    expect(work.calls, 1);
  });

  test('failed attachment cannot execute during its membership callback', () {
    final pump = EventQueuePump<_Work>();
    addTearDown(pump.close);
    final failure = StateError('attach after nested dispatch');
    final existing = _Work();
    final candidate = _Work(
      membership: ({required value}) {
        if (value) {
          pump.processQueue();
          throw failure;
        }
      },
    );
    pump.add(existing);
    expect(() => pump.add(candidate), throwsA(same(failure)));
    expect(candidate.calls, 0);
    expect(existing.calls, 0);
    expect(pump.queue.single, same(existing));
    pump.processQueue();
    expect(existing.calls, 1);
  });

  test(
    'membership failure preserves a different physical action slot',
    () async {
      final pump = EventQueuePump<_Work>(
        batchStopwatch: _frozenClock(),
        mode: const Concurrent(maxConcurrency: 2),
      );
      addTearDown(pump.close);
      final active = Completer<Object?>();
      final dispatched = Completer<void>();
      final running = _Work(action: () => active.future);
      final failure = StateError('dispatch membership');
      var fail = true;
      final pending = _Work(
        membership: ({required value}) {
          if (!value && fail) throw failure;
        },
        action: () {
          dispatched.complete();
          return null;
        },
      );
      pump
        ..add(running)
        ..add(pending);
      expect(pump.processQueue, throwsA(same(failure)));
      expect(pump.activeEventCount, 1);
      expect(pump.isProcessing, isTrue);
      expect(pump.queue.single, same(pending));
      expect(pending.queued, isTrue);
      var idle = false;
      unawaited(pump.whenIdle.then((_) => idle = true));
      await Future<void>.value();
      expect(idle, isFalse);
      fail = false;
      active.complete();
      await dispatched.future;
      expect(pending.calls, 1);
      expect(pump.activeEventCount, 0);
      expect(idle, isTrue);
    },
  );

  for (final close in [false, true]) {
    for (final metadata in [false, true]) {
      test(
        'owner ${close ? 'close' : 'pause'} during '
        '${metadata ? 'metadata' : 'membership'} stops dispatch',
        () {
          final pump = EventQueuePump<_Work>();
          addTearDown(pump.close);
          var first = true;
          void stop() {
            if (!first) return;
            first = false;
            if (close) {
              pump.close();
            } else {
              pump.pauseEvents();
            }
          }

          final work = _Work(
            paused: metadata
                ? () {
                    stop();
                    return false;
                  }
                : null,
            membership: ({required value}) {
              if (!metadata && !value) stop();
            },
          );
          pump.add(work);
          expect(pump.processQueue, returnsNormally);
          expect(work.calls, 0);
          expect(work.queued, isTrue);
          expect(pump.queue.single, same(work));
          if (!close) {
            pump.resumeEvents();
            expect(work.calls, 1);
          }
          pump.clearEvents();
        },
      );
    }
  }

  for (final metadata in [false, true]) {
    test(
      'clear and replace during ${metadata ? 'metadata' : 'membership'} '
      'does not resurrect the removed work',
      () {
        final pump = EventQueuePump<_Work>(
          batchStopwatch: _frozenClock(),
        );
        addTearDown(pump.close);
        final replacement = _Work();
        var first = true;
        void replace() {
          if (!first) return;
          first = false;
          pump
            ..clearEvents()
            ..add(replacement);
        }

        final work = _Work(
          paused: metadata
              ? () {
                  replace();
                  return false;
                }
              : null,
          membership: ({required value}) {
            if (!metadata && !value) replace();
          },
        );
        pump
          ..add(work)
          ..processQueue();
        expect(work.calls, 0);
        expect(work.cancellations, 1);
        expect(work.queued, isFalse);
        expect(replacement.calls, 1);
        expect(pump.queue, isEmpty);
      },
    );
  }

  test('priority closure cannot insert into a closed pump', () {
    final pump = EventQueuePump<_Work>();
    final work = _Work(
      priority: () {
        pump.close();
        return 0;
      },
    );
    expect(() => pump.add(work), throwsStateError);
    expect(pump.queue, isEmpty);
    expect(work.queued, isFalse);
  });

  test('priority failure preserves existing admissions', () {
    final pump = EventQueuePump<_Work>();
    addTearDown(pump.close);
    final failure = StateError('priority');
    final existing = _Work();
    final candidate = _Work(priority: () => throw failure);
    pump.add(existing);
    expect(() => pump.add(candidate), throwsA(same(failure)));
    expect(pump.queue.single, same(existing));
    expect(existing.queued, isTrue);
    expect(candidate.queued, isFalse);
  });

  test('priority lookup cannot resurrect a cleared queue', () {
    final pump = EventQueuePump<_Work>();
    addTearDown(pump.close);
    var clear = false;
    final existing = _Work(
      priority: () {
        if (clear) pump.clearEvents();
        return 0;
      },
    );
    pump.add(existing);
    clear = true;
    final candidate = _Work(priority: () => 1);
    expect(() => pump.add(candidate), throwsStateError);
    expect(pump.queue, isEmpty);
    expect(existing.cancellations, 1);
    expect(candidate.queued, isFalse);
  });

  test(
    'priority lookup mutation preserves same-length replacement membership',
    () {
      final pump = EventQueuePump<_Work>();
      addTearDown(pump.close);
      var replace = false;
      final replacements = [
        _Work(priority: () => 3),
        _Work(priority: () => 2),
        _Work(),
      ];
      final first = _Work(priority: () => 3);
      final middle = _Work(priority: () => 2);
      final last = _Work(
        priority: () {
          if (replace) {
            replace = false;
            pump.clearEvents();
            replacements.forEach(pump.add);
          }
          return 0;
        },
      );
      pump
        ..add(first)
        ..add(middle)
        ..add(last);
      replace = true;
      final candidate = _Work(priority: () => 1);
      expect(() => pump.add(candidate), throwsStateError);
      final actual = pump.queue.toList();
      expect(actual.length, replacements.length);
      for (var i = 0; i < actual.length; i++) {
        expect(actual[i], same(replacements[i]));
        expect(actual[i].queued, isTrue);
      }
      for (final work in [first, middle, last]) {
        expect(work.cancellations, 1);
        expect(work.queued, isFalse);
      }
      expect(candidate.queued, isFalse);
    },
  );
}

class _Work implements EventQueueWork {
  _Work({
    this.membership,
    this.paused,
    this.action,
    int Function()? priority,
    this.writeFirst = true,
  }) : priorityValue = priority;
  final void Function({required bool value})? membership;
  final bool Function()? paused;
  final FutureOr<Object?> Function()? action;
  final int Function()? priorityValue;
  final bool writeFirst;
  bool queued = false;
  int calls = 0;
  int cancellations = 0;

  @override
  int get priority => priorityValue?.call() ?? 0;
  @override
  bool get isPaused => paused?.call() ?? false;
  @override
  void setQueued({required bool value}) {
    if (writeFirst) queued = value;
    membership?.call(value: value);
    if (!writeFirst) queued = value;
  }

  @override
  FutureOr<Object?> execute() {
    calls++;
    return action?.call();
  }

  @override
  void cancelQueued(Object? reason) => cancellations++;
  @override
  // Deliberately equal mutable adapters detect equality-based queue removal.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  bool operator ==(Object other) => other is _Work;
  @override
  // Keep equality deliberately independent of mutable admission flags.
  // ignore: avoid_equals_and_hash_code_on_mutable_classes
  int get hashCode => 0;
}

/// A batch clock that never advances, so a busy machine cannot end a
/// dispatch turn on the frame budget before the work a test expects in it.
Stopwatch _frozenClock() =>
    FakeAsync().getClock(DateTime.utc(2026)).stopwatch();
