// Seeded random walks comparing Debouncer and Throttler with reference
// models in fake time, including callbacks that schedule more work.
import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

const _tags = ['a', 'b', 'c'];
const _delays = [0, 10, 25, 40];

/// A pending reference timer.
class _Due {
  _Due(this.at, this.seq, this.run);

  final int at;
  final int seq;
  final void Function() run;
}

/// Reference timers fired in due order, then creation order.
class _Timeline {
  int now = 0;
  int _seq = 0;
  final _due = <_Due>[];

  _Due schedule(int delay, void Function() run) {
    final due = _Due(now + delay, _seq++, run);
    _due.add(due);
    return due;
  }

  void cancel(_Due? due) => _due.remove(due);

  void advance(int by) {
    final target = now + by;
    while (true) {
      final ready = _due.where((d) => d.at <= target).toList();
      if (ready.isEmpty) break;
      ready.sort((x, y) => x.at != y.at ? x.at - y.at : x.seq - y.seq);
      final next = ready.first;
      _due.remove(next);
      now = next.at;
      next.run();
    }
    now = target;
  }
}

class _DebounceWalk {
  _DebounceWalk(int seed) : random = Random(seed);

  final Random random;
  final timeline = _Timeline();
  final actual = <String>[];
  final expected = <String>[];
  final pending = <String, (_Due, int)>{};
  final asyncPending = <String, (_Due, Completer<Object?>)>{};
  final asyncResults = <int, Object?>{};
  final expectedAsync = <int, Object?>{};
  final failures = <String>[];
  int nextId = 0;
  late FakeAsync clock;

  void check(String message, {required bool that}) {
    if (!that && failures.length < 3) failures.add('$message at $nextId');
  }

  void callback(String tag, int id) {
    actual.add('$tag#$id');
  }

  void expectRun(String tag, int id) {
    expected.add('$tag#$id');
  }

  void debounce(String tag, int delay) {
    final id = nextId++;
    Debouncer.debounce(tag, Duration(milliseconds: delay), () {
      callback(tag, id);
    });
    timeline.cancel(pending.remove(tag)?.$1);
    if (delay == 0) {
      expectRun(tag, id);
      return;
    }
    late final _Due due;
    due = timeline.schedule(delay, () {
      if (pending[tag]?.$1 != due) return;
      pending.remove(tag);
      expectRun(tag, id);
    });
    pending[tag] = (due, id);
  }

  void debounceAsync(String tag, int delay) {
    final id = nextId++;
    final run = Debouncer.debounceAsync<Object?, int>(
      'async-$tag',
      (value) async => value,
      duration: Duration(milliseconds: delay),
    );
    unawaited(run(id).then((value) => asyncResults[id] = value));
    if (asyncPending.remove(tag) case (final due, final completer)) {
      timeline.cancel(due);
      completer.complete(null);
    }
    if (delay == 0) {
      expectedAsync[id] = id;
      return;
    }
    final completer = Completer<Object?>();
    unawaited(completer.future.then((value) => expectedAsync[id] = value));
    late final _Due due;
    due = timeline.schedule(delay, () {
      if (asyncPending[tag]?.$1 == due) asyncPending.remove(tag);
      completer.complete(id);
    });
    asyncPending[tag] = (due, completer);
  }

  void step() {
    final tag = _tags[random.nextInt(_tags.length)];
    switch (random.nextInt(10)) {
      case 0 || 1 || 2:
        debounce(tag, _delays[random.nextInt(_delays.length)]);
      case 3:
        debounceAsync(tag, _delays[1 + random.nextInt(_delays.length - 1)]);
      case 4:
        Debouncer.cancel(tag);
        timeline.cancel(pending.remove(tag)?.$1);
        Debouncer.cancel('async-$tag');
        if (asyncPending.remove(tag) case (final due, final completer)) {
          timeline.cancel(due);
          completer.complete(null);
        }
      case 5:
        Debouncer.fire(tag);
        if (pending[tag] case (_, final id)) expectRun(tag, id);
      default:
        final by = random.nextInt(30);
        clock.elapse(Duration(milliseconds: by));
        timeline.advance(by);
    }
    clock.flushMicrotasks();
    check('runs $actual, expected $expected', that: _same(actual, expected));
    for (final tag in _tags) {
      check(
        'isActive($tag)',
        that:
            Debouncer.isActive(tag) == pending.containsKey(tag) &&
            Debouncer.isActive('async-$tag') == asyncPending.containsKey(tag),
      );
    }
    check(
      'count ${Debouncer.count()}',
      that: Debouncer.count() == pending.length + asyncPending.length,
    );
    check(
      'async results $asyncResults, expected $expectedAsync',
      that: _sameMap(asyncResults, expectedAsync),
    );
  }
}

class _ThrottleWalk {
  _ThrottleWalk(int seed) : random = Random(seed);

  final Random random;
  final timeline = _Timeline();
  final actual = <String>[];
  final expected = <String>[];
  final failures = <String>[];

  /// Reference operation per tag: its interval timer and pending action.
  final ops = <String, ({_Due? timer, int? action, int interval})>{};
  int nextId = 0;
  late FakeAsync clock;

  void check(String message, {required bool that}) {
    if (!that && failures.length < 3) failures.add('$message at $nextId');
  }

  void onTimer(String tag) {
    final op = ops[tag]!;
    if (op.action == null) {
      ops.remove(tag);
      return;
    }
    final action = op.action!;
    ops[tag] = (
      timer: timeline.schedule(op.interval, () => onTimer(tag)),
      action: null,
      interval: op.interval,
    );
    expected.add('$tag#$action');
  }

  void throttle(String tag, int interval, {required bool immediate}) {
    final id = nextId++;
    Throttler.throttle(
      tag,
      Duration(milliseconds: interval),
      () => actual.add('$tag#$id'),
      immediateCall: immediate,
    );
    if (ops[tag] case final op?) {
      ops[tag] = (timer: op.timer, action: id, interval: op.interval);
      return;
    }
    ops[tag] = (
      timer: timeline.schedule(interval, () => onTimer(tag)),
      action: immediate ? null : id,
      interval: interval,
    );
    if (immediate) expected.add('$tag#$id');
  }

  void step() {
    final tag = _tags[random.nextInt(_tags.length)];
    switch (random.nextInt(8)) {
      case 0 || 1 || 2:
        throttle(
          tag,
          _delays[random.nextInt(_delays.length)],
          immediate: random.nextInt(3) != 0,
        );
      case 3:
        Throttler.cancel(tag);
        timeline.cancel(ops.remove(tag)?.timer);
      case 4 when random.nextInt(4) == 0:
        Throttler.cancelAll();
        for (final op in ops.values) {
          timeline.cancel(op.timer);
        }
        ops.clear();
      default:
        final by = random.nextInt(30);
        clock.elapse(Duration(milliseconds: by));
        timeline.advance(by);
    }
    check('runs $actual, expected $expected', that: _same(actual, expected));
    for (final tag in _tags) {
      check(
        'isActive($tag)',
        that:
            Throttler.isActive(tag) == ops.containsKey(tag) &&
            Throttler.isBusy(tag) == (ops[tag]?.timer != null),
      );
    }
    check('count', that: Throttler.count() == ops.length);
  }
}

bool _same(List<String> a, List<String> b) =>
    a.length == b.length &&
    [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((same) => same);

bool _sameMap(Map<int, Object?> a, Map<int, Object?> b) =>
    a.length == b.length &&
    a.keys.every((k) => b.containsKey(k) && a[k] == b[k]);

void main() {
  tearDown(() {
    Debouncer.cancelAll();
    Throttler.cancelAll();
  });

  test('random Debouncer walks match the reference model', () {
    final failed = <String>[];
    var runs = 0;
    for (final seed in fuzzSeeds(300)) {
      final walk = _DebounceWalk(seed);
      fakeAsync((clock) {
        walk.clock = clock;
        for (var i = 0; i < 120 && walk.failures.isEmpty; i++) {
          walk.step();
        }
        Debouncer.cancelAll();
        clock.flushMicrotasks();
      });
      runs += walk.actual.length + walk.asyncResults.length;
      if (walk.failures.isNotEmpty) failed.add('seed $seed: ${walk.failures}');
    }
    expect(failed, isEmpty);
    expect(runs, greaterThan(5000));
  });

  test('random Throttler walks match the reference model', () {
    final failed = <String>[];
    var runs = 0;
    for (final seed in fuzzSeeds(300)) {
      final walk = _ThrottleWalk(seed);
      fakeAsync((clock) {
        walk.clock = clock;
        for (var i = 0; i < 120 && walk.failures.isEmpty; i++) {
          walk.step();
        }
        Throttler.cancelAll();
      });
      runs += walk.actual.length;
      if (walk.failures.isNotEmpty) failed.add('seed $seed: ${walk.failures}');
    }
    expect(failed, isEmpty);
    expect(runs, greaterThan(5000));
  });
}
