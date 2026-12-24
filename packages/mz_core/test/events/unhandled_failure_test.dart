// Every event failure reaches somebody exactly once: a handler that was
// registered when it happened, or else BaseError.onError.
//
// The results of enqueue do not matter here.
// ignore_for_file: discarded_futures
import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';
import '../support/map_save.dart';

class _Work extends BaseEvent<int> {
  _Work(this.action, {this.concurrencyKey, this.retryPolicy, super.token});

  final FutureOr<Object?> Function() action;
  @override
  final Object? concurrencyKey;
  @override
  final RetryPolicy? retryPolicy;
  @override
  FutureOr<Object?> buildAction(EventManager<int> manager) => action();
}

class _Rename extends MapSave<int> {
  _Rename(this.save) : super({}, 'k', 'new');

  final FutureOr<Object?> Function() save;
  final calls = <String>[];
  @override
  String get concurrencyKey => 'k';
  @override
  FutureOr<Object?> commit(
    EventManager<int> manager,
    OptimisticWrite<Object?, Object?> write,
  ) => save();
  @override
  void show(Map<Object?, Object?> values) {
    super.show(values);
    calls.add('show ${store['k']}');
  }

  @override
  void onConfirmed(EventManager<int> manager, Object? result) =>
      calls.add('confirm');
  @override
  void onFailed(EventManager<int> manager, BaseError error) =>
      calls.add('fail');
}

class _Output extends LogOutput {
  _Output({this.isDown = false});
  final bool isDown;
  @override
  void writeEntry(LogEntry entry) {
    if (isDown) throw StateError('disk full');
  }

  @override
  Future<void> flush() async {}
}

/// A logger that keeps its own failures to itself.
class _QuietLogger extends EventLogger<int> {
  _QuietLogger({super.output});
  @override
  void handleLoggingError(Object error, StackTrace? stackTrace) {}
}

/// A logger that writes in a later turn.
class _LaterLogger extends EventLogger<int> with AsyncLogProcessing {
  _LaterLogger({super.output, super.onError});
  @override
  int? get maxPendingTasks => null;
  @override
  int get batchSize => 8;
}

/// An output that takes every entry at once and never gets rid of one.
QueuedLogOutput _stuckQueue() => QueuedLogOutput(
  batchSize: 1,
  writeBatch: (_) => throw StateError('no network'),
  onError: (_, _) {},
);

class _Unprintable {
  @override
  String toString() => throw StateError('toString');
}

const _retry = RetryPolicy(
  maxAttempts: 1,
  backoff: RetryBackoff.constant(Duration(milliseconds: 1)),
);

enum _Outcome { succeeds, fails, failsOnce, isCancelled }

enum _Listener { none, onError, onDoneOnly, unsubscribed }

enum _Log {
  none,
  writes,
  writesFiltered,
  disabled,
  rejectsErrors,
  isDown,
  isDownQuietly,
  isDownLoudly,
  queues,
  writesAndQueues,
  writesLater,
  isDownLater,
}

EventLogger<int>? _logger(_Log log) => switch (log) {
  _Log.none => null,
  _Log.writes => EventLogger(output: _Output()),
  _Log.writesFiltered => EventLogger(
    output: _Output(),
    filter: (entry, _) => entry.level == LogLevel.info,
  ),
  _Log.disabled => EventLogger(output: _Output())..isEnabled = false,
  _Log.rejectsErrors => EventLogger(
    output: _Output(),
    filter: (entry, _) => entry.level == LogLevel.error,
  ),
  _Log.isDown => EventLogger(
    output: _Output(isDown: true),
    onError: (_, _) {},
  ),
  _Log.isDownQuietly => _QuietLogger(output: _Output(isDown: true)),
  _Log.isDownLoudly => EventLogger(
    output: _Output(isDown: true),
    onError: (_, _) => throw ArgumentError('handler of the logger'),
  ),
  _Log.queues => EventLogger(output: _stuckQueue()),
  _Log.writesAndQueues => EventLogger(
    output: MultiOutput([_Output(), _stuckQueue()]),
  ),
  _Log.writesLater => _LaterLogger(output: _Output(), onError: (_, _) {}),
  _Log.isDownLater => _LaterLogger(
    output: _Output(isDown: true),
    onError: (_, _) {},
  ),
};

/// Runs [body] to the end of all its work and returns what nobody received.
({List<BaseError> reports, List<Object> zone, List<String> console}) _observe(
  void Function(FakeAsync clock) body, {
  bool keepDefault = false,
}) {
  final reports = <BaseError>[];
  final zone = <Object>[];
  final console = <String>[];
  if (!keepDefault) BaseError.onError = (_, error) => reports.add(error);
  try {
    runZonedGuarded(
      () => fakeAsync((clock) {
        body(clock);
        clock.elapse(const Duration(seconds: 1));
      }),
      (error, _) => zone.add(error),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => console.add(line),
      ),
    );
  } finally {
    BaseError.onError = BaseError.presentError;
  }
  return (reports: reports, zone: zone, console: console);
}

Never _fail() => throw StateError('offline');

void main() {
  group('a failure nobody received is reported once', () {
    for (final mode in [
      const Sequential(),
      const Concurrent(),
      const Keyed(),
      const RateLimited(limit: 5, window: Duration(milliseconds: 1)),
    ]) {
      for (final key in [null, 'k']) {
        for (final isAsync in [false, true]) {
          test('$mode, key $key, ${isAsync ? 'async' : 'sync'}', () {
            final seen = _observe((_) {
              final manager = EventManager<int>(mode: mode);
              // Asking for the tracker does not observe anything.
              expect(manager.operations.hasFailed, isFalse);
              final event = _Work(
                isAsync ? () async => _fail() : _fail,
                concurrencyKey: key,
              );
              unawaited(
                Future.value(manager.enqueue(event)).then((_) {
                  // Looking at the state does not handle a failure.
                  expect(event.state, isA<EventError>());
                }),
              );
            });
            expect(seen.reports.single.error, isStateError);
            expect(seen.zone, isEmpty);
          });
        }
      }
    }

    test('after the last attempt of a retried event', () {
      var attempts = 0;
      final seen = _observe((_) {
        EventManager<int>().enqueue(
          _Work(() async {
            attempts++;
            _fail();
          }, retryPolicy: _retry),
        );
      });
      expect((attempts, seen.reports.length), (2, 1));
    });

    test('once for a batch, with the failures of its children', () {
      final seen = _observe((_) {
        EventManager<int>().enqueue(
          BatchEvent<int, _Work>([
            _Work(() async => throw StateError('one')),
            _Work(() => 1),
            _Work(() => throw StateError('two')),
          ], eagerError: false),
        );
      }, keepDefault: true);
      expect(
        seen.console.single,
        allOf(contains('one'), contains('two'), contains('unhandled_failure')),
      );
      expect(seen.zone, isEmpty);
    });
  });

  test('a cancelled, superseded or timed out event has not failed', () {
    final seen = _observe((clock) {
      final manager = EventManager<int>(
        mode: const Keyed(defaultConflict: KeyConflictPolicy.supersede),
      );
      Future<Object?> late() =>
          Future.delayed(const Duration(milliseconds: 5), _fail);
      final token = EventToken();
      manager
        ..enqueue(_Work(late, token: token))
        ..enqueue(_Work(late, concurrencyKey: 'k'))
        ..enqueue(_Work(() => 1, concurrencyKey: 'k'));
      clock.flushMicrotasks();
      token.cancel();
    });
    expect([...seen.reports, ...seen.zone], isEmpty);
  });

  group('operations listeners', () {
    for (final (name, listen, isReceived) in [
      (
        'of the key receive it',
        (OperationTracker<int> operations) =>
            operations.addKeyListener('k', () {}),
        true,
      ),
      (
        'of every key receive it',
        (OperationTracker<int> operations) => operations.addListener(() {}),
        true,
      ),
      (
        'of another key do not',
        (OperationTracker<int> operations) =>
            operations.addKeyListener('other', () {}),
        false,
      ),
    ]) {
      test(name, () {
        final seen = _observe((_) {
          final manager = EventManager<int>(mode: const Keyed());
          listen(manager.operations);
          manager.enqueue(_Work(_fail, concurrencyKey: 'k'));
        });
        expect(seen.reports, hasLength(isReceived ? 0 : 1));
      });
    }
  });

  group('a logger', () {
    for (final (log, isWritten) in [
      (_Log.writes, true),
      (_Log.writesAndQueues, true),
      (_Log.isDown, false),
      (_Log.isDownQuietly, false),
      (_Log.queues, false),
      // What is written later can still be lost.
      (_Log.writesLater, false),
      (_Log.isDownLater, false),
    ]) {
      for (final (kind, action) in <(String, FutureOr<Object?> Function())>[
        ('a sync', _fail),
        ('an async', () async => _fail()),
        (
          'a late',
          () => Future.delayed(const Duration(milliseconds: 3), _fail),
        ),
      ]) {
        test('that ${log.name} ${isWritten ? 'receives' : 'does not receive'} '
            '$kind failure', () {
          final seen = _observe((_) {
            EventManager<int>(logger: _logger(log)).enqueue(_Work(action));
          });
          expect(seen.reports, hasLength(isWritten ? 0 : 1));
          expect(seen.zone, isEmpty);
        });
      }
    }
  });

  group('a handler that throws has received the failure', () {
    Never broken(BaseError _) => throw ArgumentError('handler');

    for (final isAsync in [false, true]) {
      for (final (name, enqueue) in [
        (
          'onError',
          (_Work event) => EventManager<int>().enqueue(event, onError: broken),
        ),
        (
          'onUnhandledError',
          (_Work event) =>
              EventManager<int>(onUnhandledError: broken).enqueue(event),
        ),
        (
          'listener',
          (_Work event) {
            event.listen(onError: broken);
            return EventManager<int>().enqueue(event);
          },
        ),
      ]) {
        test('$name, ${isAsync ? 'async' : 'sync'}', () {
          Object? thrown;
          final seen = _observe((_) {
            try {
              unawaited(
                Future.value(
                  enqueue(_Work(isAsync ? () async => _fail() : _fail)),
                ).then<void>((_) {}, onError: (Object e) => thrown = e),
              );
            } on Object catch (error) {
              thrown = error;
            }
          });
          expect(seen.reports, isEmpty);
          expect([...seen.zone, ?thrown], [isArgumentError]);
        });
      }
    }
  });

  group('a listener that throws does not keep the result from', () {
    Never broken(Object? _) => throw ArgumentError('listener');

    /// Enqueues [event] and returns what was thrown.
    List<Object> run(void Function() enqueue) {
      final thrown = <Object>[];
      final seen = _observe((_) {
        try {
          enqueue();
        } on Object catch (error) {
          thrown.add(error);
        }
      });
      expect(seen.reports, isEmpty);
      return [...seen.zone, ...thrown];
    }

    for (final isAsync in [false, true]) {
      final kind = isAsync ? 'async' : 'sync';
      for (final key in [null, 'k']) {
        test('onError, $kind, key $key', () {
          final received = <BaseError>[];
          final event = _Work(
            isAsync ? () async => _fail() : _fail,
            concurrencyKey: key,
          )..listen(onError: broken);
          final thrown = run(
            () => EventManager<int>(
              mode: const Keyed(),
            ).enqueue(event, onError: received.add),
          );
          expect(received.single.error, isStateError);
          expect(thrown, [isArgumentError]);
        });

        test('onDone, $kind, key $key', () {
          final received = <Object?>[];
          final event = _Work(
            isAsync ? () async => 1 : () => 1,
            concurrencyKey: key,
          )..listen(onDone: broken);
          final thrown = run(
            () => EventManager<int>(
              mode: const Keyed(),
            ).enqueue(event, onDone: (_, data) => received.add(data)),
          );
          expect(received, [1]);
          expect(thrown, [isArgumentError]);
        });
      }

      test('onDone, $kind, which throws as well', () {
        final received = <Object?>[];
        late final _Work event;
        event = _Work(() {
          // Only now, as an event with a listener takes another way.
          event.listen(onDone: broken);
          return isAsync ? Future.value(1) : 1;
        });
        final thrown = run(
          () => EventManager<int>().enqueue(
            event,
            onDone: (_, data) {
              received.add(data);
              throw StateError('handler');
            },
          ),
        );
        expect(received, [1]);
        expect(thrown, [isArgumentError], reason: 'the first one');
      });

      for (final (fails, calls) in [
        (true, ['show new', 'show null', 'fail']),
        (false, ['show new', 'show new', 'confirm']),
      ]) {
        test('an optimistic event that ${fails ? 'fails' : 'succeeds'}, '
            '$kind', () {
          FutureOr<Object?> save() => fails ? _fail() : 1;
          final event = _Rename(isAsync ? () async => save() : save)
            ..listen(onDone: broken, onError: broken);
          final thrown = run(
            () => EventManager<int>(mode: const Keyed()).enqueue(event),
          );
          expect(event.calls, calls);
          expect(thrown, [isArgumentError]);
        });
      }
    }
  });

  for (final isAsync in [false, true]) {
    for (final hasToken in [false, true]) {
      test(
        'a logger whose handler throws does not keep a failure from onError, '
        '${isAsync ? 'async' : 'sync'}, token $hasToken',
        () {
          final received = <BaseError>[];
          final seen = _observe((_) {
            final event = _Work(
              isAsync ? () async => _fail() : _fail,
              token: hasToken ? EventToken() : null,
            );
            EventManager<int>(
              logger: _logger(_Log.isDownLoudly),
            ).enqueue(event, onError: received.add);
          });
          expect(received.single.error, isStateError);
          expect(seen.reports, isEmpty);
          expect(seen.zone, everyElement(isArgumentError));
        },
      );
    }
  }

  group('BaseError.presentError', () {
    test(
      'names the event, the error and its origin, and stays off the zone',
      () {
        final seen = _observe(
          (_) => EventManager<int>().enqueue(_Work(_fail)),
          keepDefault: true,
        );
        expect(
          seen.console.single,
          allOf(
            contains('"_Work"'),
            contains('Bad state: offline'),
            contains('unhandled_failure_test.dart'),
          ),
        );
        expect(seen.zone, isEmpty);
      },
    );

    test('never throws', () {
      final error = BaseError(asyncError: AsyncError(_Unprintable(), null));
      final printed = <String>[];
      runZoned(
        () => BaseError.presentError(_Work(_fail), error),
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => printed.add(line),
        ),
      );
      expect(printed.single, contains('_Work'));
      runZoned(
        () => BaseError.presentError(_Work(_fail), error),
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, _) => throw StateError('no console'),
        ),
      );
    });

    test('is silenced by a null BaseError.onError', () {
      final seen = _observe((_) {
        BaseError.onError = null;
        EventManager<int>().enqueue(_Work(_fail));
      });
      expect([...seen.console, ...seen.zone], isEmpty);
    });
  });

  test('random events reach the one receiver the rule names', () {
    for (final seed in fuzzSeeds(2000)) {
      final random = Random(seed);
      T pick<T>(List<T> from) => from[random.nextInt(from.length)];

      final expected = <String>[];
      final received = <String>[];
      final steps = <String>[];
      final seen = _observe((clock) {
        final log = pick(_Log.values);
        final hasFallback = random.nextInt(4) == 0;
        final mode = pick([
          const Sequential(),
          const Concurrent(maxConcurrency: 2),
          const Keyed(),
        ]);
        final manager = EventManager<int>(
          mode: mode,
          turnScheduler: _timerTurn,
          logger: _logger(log),
          onUnhandledError: hasFallback
              ? (error) => received.add('manager $error')
              : null,
        );
        BaseError.onError = (_, error) => received.add('report $error');

        // Only the handler of a logger throws, into what the event was doing.
        void tolerate(void Function() action) {
          try {
            action();
          } on Object catch (error) {
            expect(log, _Log.isDownLoudly);
            expect(error, isArgumentError);
          }
        }

        for (var i = 0; i < 1 + random.nextInt(4); i++) {
          final outcome = pick(_Outcome.values);
          final listener = pick(_Listener.values);
          final hasOnError = random.nextInt(4) == 0;
          final isAsync = random.nextBool() || outcome == _Outcome.isCancelled;
          final isBatch = random.nextInt(4) == 0;
          // An event without a token takes the shortest way.
          final token = outcome == _Outcome.isCancelled || random.nextBool()
              ? EventToken()
              : null;
          var runs = 0;
          Object? result() {
            runs++;
            final fails =
                outcome != _Outcome.succeeds &&
                (outcome != _Outcome.failsOnce || runs == 1);
            return fails ? throw StateError('e$i') : i;
          }

          final work = _Work(
            isAsync
                ? () => Future.delayed(const Duration(milliseconds: 2), result)
                : result,
            concurrencyKey: pick([null, 'a', 'b']),
            retryPolicy: outcome == _Outcome.failsOnce || random.nextBool()
                ? _retry
                : null,
            token: isBatch ? null : token,
          );
          final event = isBatch
              ? BatchEvent<int, _Work>([work], token: token)
              : work;
          steps.add(
            '$mode $log fallback $hasFallback: $outcome $listener '
            'onError $hasOnError async $isAsync batch $isBatch '
            'key ${work.concurrencyKey} retry ${work.retryPolicy != null} '
            'token ${token != null}',
          );
          switch (listener) {
            case _Listener.none:
              break;
            case _Listener.onError:
              event.listen(onError: (error) => received.add('listen $error'));
            case _Listener.onDoneOnly:
              event.listen(onDone: (_) {});
            case _Listener.unsubscribed:
              event.listen(onError: (_) => received.add('gone'))();
          }

          if (outcome == _Outcome.fails) {
            final error = 'Bad state: e$i';
            final isLogged = const {
              _Log.writes,
              _Log.writesFiltered,
              _Log.writesAndQueues,
            }.contains(log);
            final isHeard = listener == _Listener.onError;
            if (isHeard) expected.add('listen $error');
            if (hasOnError) {
              expected.add('own $error');
            } else if (hasFallback) {
              expected.add('manager $error');
            } else if (!isHeard && !isLogged) {
              expected.add('report $error');
            }
          }
          tolerate(
            () => manager.enqueue(
              event,
              onError: hasOnError
                  ? (error) => received.add('own $error')
                  : null,
            ),
          );
          if (outcome == _Outcome.isCancelled) tolerate(token!.cancel);
          if (random.nextBool()) {
            clock.elapse(Duration(milliseconds: random.nextInt(4)));
          }
        }
      });
      final reason = 'seed $seed\n${steps.join('\n')}';
      expect(received, unorderedEquals(expected), reason: reason);
      expect(seen.zone, everyElement(isArgumentError), reason: reason);
    }
  });
}

/// A turn on the fake clock: in a browser the default one is no timer.
void Function() _timerTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;
