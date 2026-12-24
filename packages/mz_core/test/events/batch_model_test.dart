// Random batches in batches whose events fail, are tried again by their
// policies and by hand, time out and are canceled.
import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

const _ms = Duration(milliseconds: 1);

RetryPolicy? _policy(int retries) => retries == 0
    ? null
    : RetryPolicy(
        maxAttempts: retries,
        backoff: RetryBackoff.constant(_ms * 4),
      );

class _Work extends BaseEvent<void> {
  _Work({
    required this.wait,
    required this.failures,
    required this.retries,
    required this.timeout,
  });

  final Duration? wait;

  /// How many of its runs fail before one succeeds.
  final int failures;
  final int retries;
  @override
  final Duration? timeout;
  int runs = 0;
  int successes = 0;
  bool isCanceled = false;

  @override
  RetryPolicy? get retryPolicy => _policy(retries);

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    final run = ++runs;
    Object? end() {
      if (run <= failures) throw StateError('no');
      return ++successes;
    }

    return wait == null ? end() : Future.delayed(wait!, end);
  }

  @override
  String toString() =>
      'work(wait $wait, failures $failures, retries $retries, $timeout)';
}

class _Batch extends BatchEvent<void, BaseEvent<void>> {
  _Batch(
    super.events, {
    required super.eagerError,
    required super.concurrent,
    required this.retries,
    required this.timeout,
  });

  final int retries;
  @override
  final Duration? timeout;

  @override
  RetryPolicy? get retryPolicy => _policy(retries);

  @override
  String toString() =>
      'batch(eager $eagerError, concurrent $concurrent, retries $retries, '
      '$timeout, $events)';
}

class _Walk {
  _Walk(this.seed, {required this.timeouts}) : random = Random(seed);

  final int seed;
  final bool timeouts;
  final Random random;
  final works = <_Work>[];

  /// Whether the batch has ended well, at once or when it was tried again.
  bool isDone = false;
  int retriesByHand = 0;

  T pick<T>(List<T> choices) => choices[random.nextInt(choices.length)];

  _Work work() {
    final work = _Work(
      wait: pick([null, _ms, _ms * 3, _ms * 7]),
      failures: pick([0, 0, 0, 1, 2]),
      retries: pick([0, 0, 1]),
      timeout: timeouts ? pick([null, null, _ms * 2]) : null,
    );
    works.add(work);
    return work;
  }

  _Batch batch(int depth) => _Batch(
    [
      for (var i = random.nextInt(3); i >= 0; i--)
        if (depth > 0 && random.nextBool()) batch(depth - 1) else work(),
    ],
    eagerError: random.nextInt(3) > 0,
    // When the outermost one is tried again by hand, it leaves out what still
    // runs.
    concurrent: depth < 2 && random.nextBool(),
    retries: pick([0, 0, 1]),
    timeout: timeouts ? pick([null, null, _ms * 10]) : null,
  );

  void retry(BaseError error) {
    if (++retriesByHand > 9) return;
    Timer(_ms * random.nextInt(6), () {
      unawaited(
        Future<Object?>.sync(() => error.onRetry?.call()).then((results) {
          if (results is List) isDone = true;
        }),
      );
    });
  }

  void run() => fakeAsync((clock) {
    final manager = EventManager<void>(
      turnScheduler: _timerTurn,
      onUnhandledError: retry,
    );
    final event = batch(2);
    final name = 'seed $seed, $event';
    unawaited(
      Future<Object?>.value(
        manager.addEventToQueue(
          event,
          onDone: (_, _) => isDone = true,
          onError: retry,
        ),
      ),
    );
    clock.elapse(_ms * random.nextInt(6));
    final canceled = pick(works);
    if (random.nextInt(3) == 0 && canceled.successes == 0) {
      canceled
        ..isCanceled = true
        ..cancel();
    }
    clock.elapse(const Duration(seconds: 1));
    expect(manager.hasEvents, isFalse, reason: name);
    expect(manager.physicalActionCount, 0, reason: name);
    for (final work in works) {
      if (isDone && !work.isCanceled) {
        expect(work.successes, isPositive, reason: '$work never ran, $name');
      }
      // What timed out can succeed after all, and is tried again before that.
      if (!timeouts) {
        expect(work.successes, lessThan(2), reason: '$work, $name');
      }
    }
    manager.dispose();
    clock.flushTimers();
  });
}

void main() {
  for (final timeouts in [false, true]) {
    test('a batch that ends well has run each event in it once, '
        'timeouts: $timeouts', () {
      for (final seed in fuzzSeeds(1000)) {
        _Walk(seed, timeouts: timeouts).run();
      }
    });
  }
}

/// A turn on the fake clock: in a browser the default one is no timer.
void Function() _timerTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;
