// Seeded random walks comparing the static Memoizer with a reference model
// on a fake clock (Memoizer.debugElapsedTime).
import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

const _tags = ['a', 'b', 'c'];

/// Reference entry for one computation.
class _Run {
  _Run(this.id, this.ttl, {required this.cacheErrors});

  final int id;
  final int? ttl;
  final bool cacheErrors;
  bool pending = true;
  bool failed = false;
  int? expiresAt;

  bool expired(int now) => expiresAt != null && now >= expiresAt!;
}

class _Walk {
  _Walk(int seed) : random = Random(seed);

  final Random random;
  late FakeAsync clock;

  /// The runs of each tag since it was forgotten, oldest first, without those
  /// that have failed and those before one that has a value. The last counts.
  final model = <String, List<_Run>>{};
  final controlled = <int, (Completer<int>, bool)>{};
  final expected = <int, _Run>{};
  final actual = <int, Object>{};
  final failures = <String>[];
  int nextRun = 0;
  int nextCall = 0;

  int get now => clock.elapsed.inMilliseconds;

  void check(String message, {required bool that}) {
    if (!that && failures.length < 3) failures.add('$message at ${now}ms');
  }

  _Run? live(String tag) {
    final run = model[tag]?.last;
    if (run == null) return null;
    if (run.expired(now)) {
      model.remove(tag);
      return null;
    }
    return run;
  }

  void settle(String tag, _Run run, {required bool failed}) {
    run
      ..pending = false
      ..failed = failed;
    if (run.ttl case final ttl?) run.expiresAt = now + ttl;
    final runs = model[tag] ?? [];
    final index = runs.indexOf(run);
    if (index < 0) return;
    if (failed && !(run.cacheErrors && run == runs.last)) {
      runs.removeAt(index);
      if (runs.isEmpty || index == runs.length && runs.last.expired(now)) {
        model.remove(tag);
      }
    } else {
      runs.removeRange(0, index);
    }
  }

  Future<int> computation(String tag, _Run run) {
    final delay = Duration(milliseconds: random.nextInt(50));
    switch (random.nextInt(5)) {
      case 0:
        return Future<int>.sync(() => run.id).whenComplete(
          () => settle(tag, run, failed: false),
        );
      case 1:
        return Future<int>.delayed(delay, () {
          settle(tag, run, failed: false);
          return run.id;
        });
      case 2:
        return Future<int>.delayed(delay, () {
          settle(tag, run, failed: true);
          throw StateError('run ${run.id}');
        });
      default:
        final completer = Completer<int>();
        controlled[run.id] = (completer, random.nextInt(3) == 0);
        return completer.future.then(
          (value) {
            settle(tag, run, failed: false);
            return value;
          },
          onError: (Object error) {
            settle(tag, run, failed: true);
            Error.throwWithStackTrace(error, StackTrace.current);
          },
        );
    }
  }

  void call() {
    final tag = _tags[random.nextInt(_tags.length)];
    final force = random.nextInt(5) == 0;
    final ttl = random.nextBool() ? 1 + random.nextInt(80) : null;
    final cacheErrors = random.nextInt(3) == 0;
    final callId = nextCall++;
    final joined = force ? null : live(tag);
    var computed = false;
    _Run? started;
    final future = Memoizer.run<int>(
      tag,
      () {
        computed = true;
        final run = started = _Run(
          nextRun++,
          ttl,
          cacheErrors: cacheErrors,
        );
        final runs = model[tag] ??= [];
        // A cached error does not count again.
        if (runs.lastOrNull?.failed ?? false) runs.clear();
        runs.add(run);
        return computation(tag, run);
      },
      forceRefresh: force,
      ttl: ttl == null ? null : Duration(milliseconds: ttl),
      cacheErrors: cacheErrors,
    );
    check(
      that: computed == (joined == null),
      'call $callId on $tag ${computed ? 'computed' : 'joined'} '
      '(model ${joined?.id})',
    );
    expected[callId] = started ?? joined!;
    unawaited(
      future.then(
        (value) => actual[callId] = value,
        onError: (Object error) => actual[callId] = 'error',
      ),
    );
  }

  void compare() {
    for (final tag in _tags) {
      final run = live(tag);
      final value = run != null && !run.pending && !run.failed ? run.id : null;
      check(
        that: Memoizer.getValue<int>(tag) == value,
        'getValue($tag) ${Memoizer.getValue<int>(tag)} != $value',
      );
      check(
        that: Memoizer.hasValue(tag) == (value != null),
        'hasValue($tag) disagrees',
      );
      final pending = model[tag]?.last.pending ?? false;
      check(
        that: Memoizer.isPending(tag) == pending,
        'isPending($tag) ${Memoizer.isPending(tag)} != $pending',
      );
    }
    check(
      that: Memoizer.count() == model.length,
      'count ${Memoizer.count()} != ${model.length}',
    );
  }

  void step() {
    final roll = random.nextInt(100);
    if (roll < 45) {
      call();
    } else if (roll < 55 && controlled.isNotEmpty) {
      final id = controlled.keys.elementAt(random.nextInt(controlled.length));
      final (completer, fail) = controlled.remove(id)!;
      fail
          ? completer.completeError(StateError('run $id'))
          : completer.complete(id);
    } else if (roll < 60) {
      final tag = _tags[random.nextInt(_tags.length)];
      Memoizer.clear(tag);
      model.remove(tag);
    } else if (roll < 62) {
      Memoizer.clearAll();
      model.clear();
    } else if (roll < 67) {
      Memoizer.removeExpired();
      model.removeWhere((_, runs) => runs.last.expired(now));
    } else {
      clock.elapse(Duration(milliseconds: random.nextInt(40)));
    }
    clock.flushMicrotasks();
    compare();
  }

  void finish() {
    for (final (completer, _) in controlled.values) {
      completer.completeError(StateError('finish'));
    }
    controlled.clear();
    clock
      ..elapse(const Duration(seconds: 1))
      ..flushMicrotasks();
    for (final MapEntry(key: call, value: run) in expected.entries) {
      final outcome = actual[call];
      check(that: outcome != null, 'call $call never settled');
      if (outcome == null) continue;
      check(
        that: outcome == (run.failed ? 'error' : run.id),
        'call $call got $outcome from run ${run.id}',
      );
    }
  }
}

List<String> _walk(int seed, int steps) {
  final walk = _Walk(seed);
  final uncaught = <Object>[];
  runZonedGuarded(
    () => fakeAsync((clock) {
      walk.clock = clock;
      Memoizer.clearAll();
      Memoizer.debugElapsedTime = () => clock.elapsed;
      try {
        for (var i = 0; i < steps; i++) {
          walk.step();
        }
        walk.finish();
      } finally {
        Memoizer.debugElapsedTime = null;
        Memoizer.clearAll();
      }
    }),
    (error, stack) => uncaught.add('$error'),
  );
  return [...walk.failures, for (final e in uncaught.take(3)) 'uncaught $e'];
}

void main() {
  test('random Memoizer walks match the TTL and sharing model', () {
    final failed = <String>[];
    for (final seed in fuzzSeeds(400)) {
      final failures = _walk(seed, 150);
      if (failures.isNotEmpty) failed.add('seed $seed: ${failures.first}');
    }
    expect(failed, isEmpty);
  });

  test('debugElapsedTime drives the TTL', () {
    fakeAsync((clock) {
      Memoizer.debugElapsedTime = () => clock.elapsed;
      addTearDown(() {
        Memoizer.debugElapsedTime = null;
        Memoizer.clearAll();
      });
      unawaited(
        Memoizer.run('ttl', () async => 1, ttl: const Duration(seconds: 5)),
      );
      clock
        ..flushMicrotasks()
        ..elapse(const Duration(milliseconds: 4999));
      expect(Memoizer.getValue<int>('ttl'), 1);
      clock.elapse(const Duration(milliseconds: 1));
      expect(Memoizer.hasValue('ttl'), isFalse);
    });
  });
}
