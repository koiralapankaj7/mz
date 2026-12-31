import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

typedef _Batch = BatchEvent<void, BaseEvent<void>>;

class _Work extends BaseEvent<void> {
  _Work(this.action, {this.retries = 0, this.timeout, super.token});

  final FutureOr<Object?> Function() action;
  final int retries;
  int runs = 0;

  @override
  final Duration? timeout;

  @override
  RetryPolicy? get retryPolicy => retries == 0
      ? null
      : RetryPolicy(
          maxAttempts: retries,
          backoff: const RetryBackoff.constant(Duration(seconds: 1)),
        );

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    runs++;
    return action();
  }
}

/// Adds [letter] to a text, and takes it away again.
class _Type extends UndoableEvent<void> {
  _Type(this.text, this.letter, {this.wait, this.fails = false});

  final List<String> text;
  final String letter;
  final Duration? wait;
  final bool fails;
  bool undoFails = false;

  Object? _apply() {
    if (fails) throw StateError('$letter fails');
    text.add(letter);
    return null;
  }

  @override
  void captureState(EventManager<void> manager) {}

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) =>
      wait == null ? _apply() : Future.delayed(wait!, _apply);

  @override
  void undo(EventManager<void> manager) {
    if (undoFails) throw StateError('$letter stays');
    expect(text.removeLast(), letter);
  }

  @override
  void redo(EventManager<void> manager) => text.add(letter);

  @override
  String get undoDescription => 'Typing';
}

/// The states [event] goes through from now on.
List<Type> _states(BaseEvent<void> event) {
  final states = <Type>[];
  event.listen(
    onStart: () => states.add(EventStart),
    onDone: (_) => states.add(EventComplete),
    onError: (_) => states.add(EventError),
    onCancel: (_) => states.add(EventCancel),
  );
  return states;
}

void main() {
  late EventManager<void> manager;
  late List<BaseError> errors;

  setUp(() {
    manager = EventManager<void>(
      undoManager: UndoRedoManager<void>(),
      turnScheduler: _timerTurn,
    );
    errors = [];
  });

  void inTime(void Function(FakeAsync clock) body) => fakeAsync((clock) {
    body(clock);
    clock.elapse(const Duration(minutes: 1));
    expect(manager.physicalActionCount, 0);
    expect(manager.hasEvents, isFalse);
    manager.dispose();
    clock.flushTimers();
  });

  List<Object?>? add(BaseEvent<void> event) {
    final results = <Object?>[];
    unawaited(
      Future<Object?>.value(
        manager.addEventToQueue(
          event,
          onDone: (_, data) => results.addAll(data! as List<Object?>),
          onError: errors.add,
        ),
      ),
    );
    return results;
  }

  group('an event of a batch', () {
    test('is retried by its own policy, not the batch', () {
      inTime((clock) {
        final first = _Work(() => 'first');
        late final _Work second;
        second = _Work(
          () => second.runs < 3 ? throw StateError('busy') : 'second',
          retries: 2,
        );
        final states = _states(second);
        final results = add(_Batch([first, second]));
        clock.elapse(const Duration(seconds: 5));
        expect(results, ['first', 'second']);
        expect((first.runs, second.runs), (1, 3));
        expect(states.last, EventComplete);
        expect(errors, isEmpty);
      });
    });

    test('has its own time limit', () {
      inTime((clock) {
        final slow = _Work(
          () => Future<void>.delayed(const Duration(seconds: 9)),
          timeout: const Duration(seconds: 2),
        );
        final next = _Work(() => 'next');
        add(_Batch([slow, next], eagerError: false));
        clock.elapse(const Duration(seconds: 3));
        expect(slow.state, isA<EventCancel>());
        expect(next.state, isA<EventComplete>());
        final error = errors.single as BatchError<void, BaseEvent<void>>;
        expect(error.pendingEvents.single.event, slow);
        expect(
          error.pendingEvents.single.error?.error,
          isA<TimeoutException>(),
        );
      });
    });

    test('that is canceled gives no result, and the others go on', () {
      inTime((clock) {
        final slow = _Work(
          () => Future.delayed(const Duration(seconds: 2), () => 'slow'),
        );
        final results = add(_Batch([slow, _Work(() => 'next')]));
        clock.elapse(const Duration(seconds: 1));
        slow.cancel(reason: 'Not needed');
        clock.elapse(const Duration(seconds: 3));
        expect(results, [null, 'next']);
        expect(errors, isEmpty);
      });
    });

    test('ends with the token of its own', () {
      inTime((clock) {
        final token = EventToken();
        final slow = _Work(
          () => Future.delayed(const Duration(seconds: 2), () => 'slow'),
          token: token,
        );
        add(_Batch([slow]));
        clock.elapse(const Duration(seconds: 1));
        token.cancel();
        expect(slow.state, isA<EventCancel>());
      });
    });

    for (final (name, timeout) in [
      ('at once', null),
      ('with a time limit', const Duration(seconds: 9)),
    ]) {
      test('is not run twice when it runs already, $name', () {
        inTime((clock) {
          manager.dispose();
          manager = EventManager<void>(
            mode: const Concurrent(),
            turnScheduler: _timerTurn,
          );
          final works = [
            for (final fails in [false, true])
              _Work(
                () => Future.delayed(
                  const Duration(seconds: 2),
                  () => fails ? throw StateError('no') : 'done',
                ),
                timeout: timeout,
              ),
          ];
          for (final work in works) {
            unawaited(
              Future<Object?>.value(
                manager.addEventToQueue(work, onError: (_) {}),
              ),
            );
          }
          clock.elapse(const Duration(seconds: 1));
          final results = add(_Batch([works.first]));
          add(_Batch([works.last]));
          clock.elapse(const Duration(seconds: 2));
          expect(results, ['done']);
          expect(errors, hasLength(1));
          expect([for (final work in works) work.runs], [1, 1]);
        });
      });
    }

    test('is not run again when the run it joined ends before its turn', () {
      inTime((clock) {
        manager.dispose();
        manager = EventManager<void>(
          mode: const Concurrent(),
          turnScheduler: _timerTurn,
        );
        final works = [
          for (final fails in [false, true])
            _Work(
              () => Future.delayed(
                const Duration(seconds: 1),
                () => fails ? throw StateError('no') : 'done',
              ),
            ),
        ];
        for (final work in works) {
          unawaited(
            Future<Object?>.value(
              manager.addEventToQueue(work, onError: (_) {}),
            ),
          );
        }
        clock.flushMicrotasks();
        final results = [
          for (final work in works)
            add(
              _Batch([
                _Work(() => Future<void>.delayed(const Duration(seconds: 3))),
                work,
              ]),
            ),
        ];
        clock.elapse(const Duration(seconds: 4));
        expect(results.first, [null, 'done']);
        expect(errors, hasLength(1));
        expect([for (final work in works) work.runs], [1, 1]);
      });
    });

    test('must not wait in a queue as well', () {
      inTime((clock) {
        final other = EventManager<void>(turnScheduler: _timerTurn);
        unawaited(
          Future<Object?>.value(
            other.addEventToQueue(
              _Work(() => Future<void>.delayed(const Duration(seconds: 1))),
            ),
          ),
        );
        final queued = _Work(() => 'queued');
        unawaited(Future<Object?>.value(other.addEventToQueue(queued)));
        clock.flushMicrotasks();
        add(_Batch([queued]));
        clock.flushMicrotasks();
        final error = errors.single as BatchError<void, BaseEvent<void>>;
        expect(
          error.pendingEvents.single.error?.error,
          isStateError,
        );
        clock.elapse(const Duration(seconds: 2));
        expect(queued.runs, 1);
        other.dispose();
      });
    });
  });

  group('when a batch', () {
    test('fails, the events it never started are canceled', () {
      inTime((clock) {
        final never = _Work(() => 'never');
        final states = _states(never);
        final fails = _Work(() => throw StateError('no'));
        add(_Batch([fails, never]));
        clock.flushMicrotasks();
        expect(never.runs, 0);
        expect(states, isNot(contains(EventStart)));
        expect(never.state, isA<EventCancel>());
        final error = errors.single as BatchError<void, BaseEvent<void>>;
        expect(error.pendingEvents.map((e) => e.event), [fails, never]);
      });
    });

    test('is tried again by hand, only what did not succeed runs', () {
      inTime((clock) {
        final done = _Work(() => 'done');
        late final _Work fails;
        fails = _Work(() => fails.runs == 1 ? throw StateError('no') : 'ok');
        final never = _Work(() => 'last');
        add(_Batch([done, fails, never]));
        clock.flushMicrotasks();
        unawaited(Future<void>.value(errors.single.onRetry?.call()));
        clock.flushMicrotasks();
        expect((done.runs, fails.runs, never.runs), (1, 2, 1));
        expect(never.state, isA<EventComplete>());
      });
    });

    test('is retried by its policy, what succeeded is not done again', () {
      inTime((clock) {
        final done = _Work(() => 'done');
        late final _Work fails;
        fails = _Work(() => fails.runs == 1 ? throw StateError('no') : 'ok');
        final results = add(_RetriedBatch([done, fails]));
        clock.elapse(const Duration(seconds: 5));
        expect(results, ['done', 'ok']);
        expect((done.runs, fails.runs), (1, 2));
        expect(errors, isEmpty);
      });
    });

    for (final byHand in [false, true]) {
      final by = byHand ? 'by hand' : 'by its policy';
      test('is tried again $by, only what did not succeed in the batches in it '
          'runs', () {
        inTime((clock) {
          final done = _Work(() => 'done');
          final canceled = _Work(() => 'canceled');
          late final _Work fails;
          fails = _Work(() => fails.runs == 1 ? throw StateError('no') : 'ok');
          final never = _Work(() => 'never');
          final inner = _Batch([
            _Batch([done]),
            canceled,
            _Batch([fails, never]),
          ]);
          final results = add(
            byHand ? _Batch([inner]) : _RetriedBatch([inner]),
          );
          canceled.cancel();
          clock.flushMicrotasks();
          expect((done.runs, fails.runs, never.runs), (1, 1, 0));
          if (byHand) {
            unawaited(Future<void>.value(errors.single.onRetry?.call()));
          }
          clock.elapse(const Duration(seconds: 5));
          expect((done.runs, fails.runs, never.runs), (1, 2, 1));
          expect(canceled.runs, 0);
          expect(inner.state, isA<EventComplete>());
          if (!byHand) {
            expect(results, [
              [
                ['done'],
                null,
                ['ok', 'never'],
              ],
            ]);
          }
        });
      });
    }

    for (final concurrent in [false, true]) {
      for (final byHand in [false, true]) {
        final by = byHand ? 'by hand' : 'by its policy';
        test('is tried again $by, the batches in it that never started run, '
            'concurrent: $concurrent', () {
          inTime((clock) {
            late final _Work fails;
            fails = _Work(
              () => fails.runs == 1 ? throw StateError('no') : 'ok',
            );
            final never = _Work(() => 'never');
            final deeper = _Work(() => 'deeper');
            final events = [
              fails,
              _Batch([
                never,
                _Batch([deeper]),
              ]),
            ];
            add(
              byHand
                  ? _Batch(events, concurrent: concurrent)
                  : _RetriedBatch(events, concurrent: concurrent),
            );
            clock.flushMicrotasks();
            if (byHand) {
              unawaited(Future<void>.value(errors.single.onRetry?.call()));
            }
            clock.elapse(const Duration(seconds: 5));
            expect((fails.runs, never.runs, deeper.runs), (2, 1, 1));
          });
        });
      }
    }

    test('in it is added on its own after a retry that found no room, all its '
        'events run', () {
      inTime((clock) {
        manager.dispose();
        manager = EventManager<void>(
          maxQueueSize: 1,
          turnScheduler: _timerTurn,
        );
        final done = _Work(() => 'done');
        late final _Work fails;
        fails = _Work(() => fails.runs == 1 ? throw StateError('no') : 'ok');
        final inner = _Batch([done, fails]);
        add(_Batch([inner]));
        clock.flushMicrotasks();
        manager.pauseEvents();
        add(_Batch([_Work(() => 'other')]));
        unawaited(Future<void>.value(errors.single.onRetry?.call()));
        manager.resumeEvents();
        clock.elapse(const Duration(seconds: 1));
        expect((done.runs, fails.runs), (1, 1));
        expect(add(inner), isEmpty);
        clock.elapse(const Duration(seconds: 1));
        expect((done.runs, fails.runs), (2, 2));
      });
    });

    test('is retried by its policy, what still runs is not started again', () {
      inTime((clock) {
        final slow = _Work(
          () => Future.delayed(const Duration(seconds: 4), () => 'slow'),
        );
        late final _Work fails;
        fails = _Work(() => fails.runs == 1 ? throw StateError('no') : 'ok');
        final results = add(_RetriedBatch([slow, fails], concurrent: true));
        clock.elapse(const Duration(seconds: 3));
        expect((slow.runs, fails.runs), (1, 2));
        clock.elapse(const Duration(seconds: 1));
        expect(results, ['slow', 'ok']);
        expect(errors, isEmpty);
      });
    });

    test('is canceled, its events are, started or not', () {
      inTime((clock) {
        final slow = _Work(
          () => Future<void>.delayed(const Duration(seconds: 2)),
        );
        final never = _Work(() => 'never');
        final batch = _Batch([slow, never]);
        add(batch);
        clock.elapse(const Duration(seconds: 1));
        batch.cancel(reason: 'Closed');
        for (final event in [slow, never]) {
          expect(
            event.state,
            isA<EventCancel>().having((s) => s.reason, 'reason', 'Closed'),
          );
        }
        clock.elapse(const Duration(seconds: 3));
        expect(never.runs, 0);
      });
    });

    test('is canceled, its events can run again, also when one that hears of '
        'it closes the manager', () {
      inTime((clock) {
        final work = _Work(() => 'done');
        final batch = _Batch([work])
          ..listen(onCancel: (_) => manager.dispose());
        add(_Work(() => Future<void>.delayed(const Duration(seconds: 1))));
        add(batch);
        batch.cancel(reason: 'Later');
        expect(work.runs, 0);
        manager = EventManager<void>(turnScheduler: _timerTurn);
        final results = add(batch);
        clock.elapse(const Duration(seconds: 1));
        expect(results, ['done']);
      });
    });

    test('takes too long, its events end with it', () {
      inTime((clock) {
        final slow = _Work(
          () => Future<void>.delayed(const Duration(seconds: 9)),
        );
        add(_RetriedBatch([slow], timeout: const Duration(seconds: 2)));
        clock.elapse(const Duration(seconds: 3));
        expect(slow.state, isA<EventCancel>());
      });
    });
  });

  test('a batch does not run outside of a manager', () {
    expect(
      () => _Batch([_Work(() => 1)]).buildAction(manager),
      throwsStateError,
    );
    manager.dispose();
  });

  group('a batch is one step to undo', () {
    late List<String> text;
    late UndoRedoManager<void> history;

    setUp(() {
      text = [];
      history = manager.undoManager!;
    });

    test('and to redo', () {
      inTime((clock) {
        add(_Batch([_Type(text, 'a'), _Work(() => 1), _Type(text, 'b')]));
        clock.flushMicrotasks();
        expect(history.undoCount, 1);
        expect(history.undoHistory.single.event.undoDescription, 'Typing');
        unawaited(history.undo(manager));
        clock.flushMicrotasks();
        expect(text, isEmpty);
        expect((history.undoCount, history.redoCount), (0, 1));
        unawaited(history.redo(manager));
        clock.flushMicrotasks();
        expect(text, ['a', 'b']);
      });
    });

    test('that goes on where it failed', () {
      inTime((clock) {
        final first = _Type(text, 'a')..undoFails = true;
        add(_Batch([first, _Type(text, 'b')]));
        clock.flushMicrotasks();
        Object? failure;
        unawaited(
          history
              .undo(manager)
              .then<void>((_) {}, onError: (Object e) => failure = e),
        );
        clock.flushMicrotasks();
        expect(failure, isStateError);
        expect(text, ['a']);
        expect(history.undoCount, 1);
        first.undoFails = false;
        unawaited(history.undo(manager));
        clock.flushMicrotasks();
        expect(text, isEmpty);
        expect(history.undoCount, 0);
      });
    });

    test('of what it did before it failed', () {
      inTime((clock) {
        add(_Batch([_Type(text, 'a'), _Type(text, 'b', fails: true)]));
        clock.flushMicrotasks();
        expect(errors, hasLength(1));
        unawaited(history.undo(manager));
        clock.flushMicrotasks();
        expect(text, isEmpty);
        expect(history.undoCount, 0);
      });
    });

    test('and an undo waits for what still runs after it failed', () {
      inTime((clock) {
        add(
          _Batch(
            [
              _Type(text, 'a'),
              _Type(text, 'b', wait: const Duration(seconds: 2)),
              _Type(text, 'c', fails: true),
            ],
            concurrent: true,
          ),
        );
        clock.elapse(const Duration(seconds: 1));
        expect(errors, hasLength(1));
        var isDone = false;
        unawaited(history.undo(manager).then((_) => isDone = true));
        clock.flushMicrotasks();
        expect(isDone, isFalse);
        expect(text, ['a']);
        clock.elapse(const Duration(seconds: 2));
        expect(isDone, isTrue);
        expect(text, isEmpty);
      });
    });

    test('with the batches in it', () {
      inTime((clock) {
        add(
          _Batch([
            _Type(text, 'a'),
            _Batch([_Type(text, 'b'), _Type(text, 'c')]),
          ]),
        );
        clock.flushMicrotasks();
        expect(text, ['a', 'b', 'c']);
        expect(history.undoCount, 1);
        unawaited(history.undo(manager));
        clock.flushMicrotasks();
        expect(text, isEmpty);
        expect(history.undoCount, 0);
      });
    });

    test('when it was canceled half-way', () {
      inTime((clock) {
        final batch = _Batch([
          _Type(text, 'a'),
          _Type(text, 'b', wait: const Duration(seconds: 2)),
        ]);
        add(batch);
        clock.elapse(const Duration(seconds: 1));
        batch.cancel();
        clock.flushMicrotasks();
        expect(text, ['a']);
        expect(history.undoCount, 1);
        unawaited(history.undo(manager));
        clock.flushMicrotasks();
        expect(text, isEmpty);
      });
    });
  });
}

class _RetriedBatch extends BatchEvent<void, BaseEvent<void>> {
  _RetriedBatch(super.events, {this.timeout, super.concurrent});

  @override
  final Duration? timeout;

  @override
  RetryPolicy? get retryPolicy => timeout != null
      ? null
      : const RetryPolicy(
          maxAttempts: 1,
          backoff: RetryBackoff.constant(Duration(seconds: 1)),
        );
}

/// A turn on the fake clock: in a browser the default one is no timer.
void Function() _timerTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;
