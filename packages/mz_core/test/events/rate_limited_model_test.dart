// Seeded random walks over a RateLimited EventManager on a fake clock.
//
// The injected elapsed clock lets the walk mirror the sliding window: at any
// point in time, at most `limit` events may start within any `window` span.
// Walks also check that queued work never stalls past the oldest start's
// window expiry and that every admission settles.
import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

class _Job extends BaseEvent<void> {
  _Job(this.walk, this.id, {required this.delay, required this.fails});

  final _Walk walk;
  final int id;
  final Duration? delay;
  final bool fails;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    walk.started(this);
    if (delay case final delay?) {
      return Future<Object?>.delayed(delay, () {
        if (fails) throw StateError('late $id');
        return id;
      });
    }
    if (fails) throw StateError('sync $id');
    return id;
  }
}

/// Admission results are observed through callbacks; drop their futures.
void _ignore(FutureOr<Object?> result) {
  if (result is Future<Object?>) {
    unawaited(result.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
  }
}

class _Walk {
  _Walk(this.seed) : random = Random(seed) {
    limit = 1 + random.nextInt(3);
    window = Duration(milliseconds: 10 + random.nextInt(90));
  }

  final int seed;
  final Random random;
  late final int limit;
  late final Duration window;
  late FakeAsync clock;
  late EventManager<void> manager;
  final failures = <String>[];
  final settled = <int>{};
  final submitted = <int>{};
  int nextId = 0;
  final startTimes = ListQueue<Duration>();

  void check(String message, {required bool that}) {
    if (!that && failures.length < 3) {
      failures.add('$message at ${clock.elapsed.inMilliseconds}ms');
    }
  }

  void _prune(Duration now) {
    while (startTimes.isNotEmpty && (now - startTimes.first) >= window) {
      startTimes.removeFirst();
    }
  }

  /// Mirrors the sliding window rule on every clock sample.
  Duration sample() {
    final now = clock.elapsed;
    _prune(now);
    return now;
  }

  void started(_Job job) {
    final now = clock.elapsed;
    _prune(now);
    startTimes.addLast(now);
    check(
      that: startTimes.length <= limit,
      'job ${job.id} is start ${startTimes.length} in a sliding window of '
      '$limit',
    );
  }

  void submit() {
    final id = nextId++;
    final job = _Job(
      this,
      id,
      delay: random.nextBool()
          ? Duration(milliseconds: random.nextInt(150))
          : null,
      fails: random.nextInt(4) == 0,
    );
    submitted.add(id);
    void settle() {
      check(that: settled.add(id), 'job $id settled twice');
    }

    _ignore(
      manager.addEventToQueue(
        job,
        onDone: (_, data) {
          check(that: data == id, 'job $id finished with $data');
          settle();
        },
        onError: (_) => settle(),
      ),
    );
    job.stateController.addListener((state) {
      if (state is EventCancel) settle();
    });
  }

  void step() {
    final roll = random.nextInt(100);
    if (roll < 45) {
      for (var i = random.nextInt(4); i >= 0; i--) {
        submit();
      }
    } else if (roll < 52) {
      manager.pauseEvents();
    } else if (roll < 62) {
      manager.resumeEvents();
    } else if (roll < 65) {
      manager.clearEvents();
    } else {
      clock.elapse(
        Duration(milliseconds: random.nextInt(window.inMilliseconds)),
      );
      final waiting = manager.queueLength > 0 && !manager.isPaused;
      if (waiting && startTimes.length >= limit) {
        check(
          that: clock.elapsed - startTimes.first < window,
          '${manager.queueLength} jobs stalled after the oldest window slot '
          'expired',
        );
      }
    }
  }

  void finish() {
    manager.resumeEvents();
    clock.elapse(window * (submitted.length + 2) + const Duration(seconds: 1));
    check(that: manager.queueLength == 0, 'jobs left in the queue');
    check(
      that: settled.length == submitted.length,
      '${submitted.length - settled.length} jobs never settled',
    );
    manager.dispose();
    clock.flushMicrotasks();
  }
}

List<String> _walk(int seed, int steps) {
  final walk = _Walk(seed);
  final uncaught = <Object>[];
  runZonedGuarded(
    () => fakeAsync((clock) {
      walk
        ..clock = clock
        ..manager = EventManager<void>(
          logger: EventLogger<void>()..isEnabled = false,
          mode: ExecutionMode.rateLimited(
            limit: walk.limit,
            window: walk.window,
          ),
          turnScheduler: (callback) => Timer(Duration.zero, callback).cancel,
          batchStopwatch: clock.getClock(DateTime.utc(2026)).stopwatch(),
          elapsedTime: walk.sample,
        );
      for (var i = 0; i < steps; i++) {
        walk.step();
      }
      walk.finish();
      walk.manager.logger?.dispose();
    }),
    (error, stack) => uncaught.add('$error'),
    zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}),
  );
  return [...walk.failures, for (final e in uncaught.take(3)) 'uncaught $e'];
}

void main() {
  test('rate-limited walks honour sliding windows and never stall', () {
    final failed = <String>[];
    for (final seed in fuzzSeeds(300)) {
      final failures = _walk(seed, 120);
      if (failures.isNotEmpty) failed.add('seed $seed: ${failures.first}');
    }
    expect(failed, isEmpty);
  });

  test('an event added while the window is full and work is in flight '
      'starts when the window expires', () {
    fakeAsync((clock) {
      final starts = <int>[];
      final manager = EventManager<void>(
        mode: const RateLimited(limit: 1, window: Duration(milliseconds: 100)),
        turnScheduler: (callback) => Timer(Duration.zero, callback).cancel,
        elapsedTime: () => clock.elapsed,
      );
      _ignore(
        manager.addEventToQueue(
          _Recorder(
            () => starts.add(clock.elapsed.inMilliseconds),
            hold: const Duration(seconds: 1),
          ),
        ),
      );
      clock.elapse(const Duration(milliseconds: 10));
      _ignore(
        manager.addEventToQueue(
          _Recorder(() => starts.add(clock.elapsed.inMilliseconds)),
        ),
      );
      clock.elapse(const Duration(milliseconds: 200));
      expect(starts, [0, 100]);
      clock.elapse(const Duration(seconds: 1));
      manager.dispose();
    });
  });

  test('the injected clock drives the rate window', () {
    fakeAsync((clock) {
      final starts = <int>[];
      final manager = EventManager<void>(
        mode: const RateLimited(limit: 2, window: Duration(seconds: 1)),
        turnScheduler: (callback) => Timer(Duration.zero, callback).cancel,
        elapsedTime: () => clock.elapsed,
      );
      for (var i = 0; i < 5; i++) {
        _ignore(manager.addEventToQueue(_Recorder(() => starts.add(i))));
      }
      clock.elapse(const Duration(milliseconds: 999));
      expect(starts, [0, 1]);
      clock.elapse(const Duration(milliseconds: 1));
      expect(starts, [0, 1, 2, 3]);
      clock.elapse(const Duration(seconds: 1));
      expect(starts, [0, 1, 2, 3, 4]);
      manager.dispose();
    });
  });
}

class _Recorder extends BaseEvent<void> {
  _Recorder(this.onStart, {this.hold});

  final void Function() onStart;
  final Duration? hold;

  @override
  FutureOr<Object?> buildAction(EventManager<void> manager) {
    onStart();
    if (hold case final hold?) return Future<Object?>.delayed(hold);
    return null;
  }
}
