// Seeded random walks comparing MemoizationCache with a reference LRU/TTL
// model on an injected clock.
import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

const _keys = ['a', 'b', 'c', 'd', 'e'];

/// Reference entry; [value] is null while pending or after an error.
class _Entry {
  _Entry(this.run);

  final int run;
  bool pending = true;
  bool failed = false;
  int? value;
  int? expiresAt;

  bool expired(int now) => expiresAt != null && now >= expiresAt!;
}

class _Walk {
  _Walk(int seed) : random = Random(seed) {
    maxEntries = 1 + random.nextInt(4);
    cache = MemoizationCache<String, int>(
      maxEntries: maxEntries,
      clock: () => Duration(milliseconds: now),
    );
  }

  final Random random;
  late final int maxEntries;
  late final MemoizationCache<String, int> cache;
  int now = 0;
  int nextRun = 0;
  final model = <String, _Entry>{};
  final controlled = <int, Completer<int>>{};
  final computed = <int>{};
  final failures = <String>[];
  final settled = <int, Object?>{};
  final expectedSettled = <int, Object?>{};
  late FakeAsync clock;

  void check(String message, {required bool that}) {
    if (!that && failures.length < 3) failures.add('$message at run $nextRun');
  }

  _Entry? lookup(String key, {bool touch = true}) {
    final entry = model[key];
    if (entry == null) return null;
    if (entry.expired(now)) {
      model.remove(key);
      return null;
    }
    if (touch) {
      model.remove(key);
      model[key] = entry;
    }
    return entry;
  }

  void removeExpired() => model.removeWhere((_, e) => e.expired(now));

  void run(String key) {
    final id = nextRun++;
    final kind = random.nextInt(4);
    final ttl = random.nextBool() ? random.nextInt(40) : null;
    final force = random.nextInt(4) == 0;
    final cacheErrors = random.nextBool();
    final future = cache.run(
      key,
      () {
        computed.add(id);
        return switch (kind) {
          0 => id,
          1 => throw StateError('sync $id'),
          _ => (controlled[id] = Completer<int>()).future,
        };
      },
      ttl: ttl == null ? null : Duration(milliseconds: ttl),
      forceRefresh: force,
      cacheErrors: cacheErrors,
    );
    unawaited(
      future.then(
        (value) => settled[id] = value,
        onError: (Object error) => settled[id] = 'error',
      ),
    );
    final existing = lookup(key);
    if (!force && existing != null) {
      check('run $id recomputed', that: !computed.contains(id));
      // Joining callers see the owning run's outcome.
      expectedSettled[id] = existing.run;
      return;
    }
    check('run $id not computed', that: computed.contains(id));
    final previousValue =
        force && existing != null && !existing.pending && !existing.failed
        ? existing
        : null;
    if (model.length >= maxEntries) removeExpired();
    model.remove(key);
    if (model.length >= maxEntries) model.remove(model.keys.first);
    final entry = _Entry(id);
    model[key] = entry;
    expectedSettled[id] = id;
    void settle({required bool failed}) {
      final current = identical(model[key], entry);
      entry
        ..pending = false
        ..failed = failed;
      if (!current) return;
      if (failed && !cacheErrors) {
        model.remove(key);
        if (previousValue != null &&
            !previousValue.expired(now) &&
            model.length < maxEntries) {
          model[key] = previousValue;
        }
        return;
      }
      if (!failed) entry.value = id;
      entry.expiresAt = ttl == null ? null : now + ttl;
    }

    switch (kind) {
      case 0:
        settle(failed: false);
      case 1:
        failedRuns.add(id);
        settle(failed: true);
      default:
        pendingSettles[id] = settle;
    }
  }

  final pendingSettles = <int, void Function({required bool failed})>{};

  /// Maps each run to the outcome the reference expects its caller to see.
  Object? outcome(int owner) => failedRuns.contains(owner) ? 'error' : owner;
  final failedRuns = <int>{};

  void step() {
    final key = _keys[random.nextInt(_keys.length)];
    switch (random.nextInt(12)) {
      case 0 || 1 || 2 || 3:
        run(key);
      case 4 when controlled.isNotEmpty:
        final id = controlled.keys.elementAt(
          random.nextInt(controlled.length),
        );
        final completer = controlled.remove(id)!;
        final fail = random.nextInt(3) == 0;
        if (fail) {
          failedRuns.add(id);
          completer.completeError(StateError('async $id'));
        } else {
          completer.complete(id);
        }
        pendingSettles.remove(id)!(failed: fail);
      case 5:
        final entry = lookup(key);
        check(
          'getValue($key)',
          that: cache.getValue(key) == entry?.value,
        );
      case 6:
        final entry = lookup(key, touch: false);
        check(
          'hasValue($key)',
          that: cache.hasValue(key) == (entry?.value != null),
        );
      case 7:
        final entry = lookup(key, touch: false);
        check(
          'isPending($key)',
          that: cache.isPending(key) == (entry?.pending ?? false),
        );
      case 8:
        cache.clear(key);
        model.remove(key);
      case 9 when random.nextInt(4) == 0:
        cache.clearAll();
        model.clear();
      case 10:
        cache.removeExpired();
        removeExpired();
      default:
        now += random.nextInt(25);
    }
    clock.flushMicrotasks();
    removeExpired();
    check(
      'keys ${cache.keys}, expected ${model.keys}',
      that: cache.keys.join() == model.keys.join(),
    );
    check('count', that: cache.count == model.length);
    for (final MapEntry(key: id, value: owner) in expectedSettled.entries) {
      if (!settled.containsKey(id)) continue;
      final want = owner is int ? outcome(owner) : owner;
      check(
        'run $id settled ${settled[id]}, expected $want',
        that: settled[id] == want,
      );
    }
  }
}

void main() {
  test('random MemoizationCache walks match the reference model', () {
    final failed = <String>[];
    var settledRuns = 0;
    for (final seed in fuzzSeeds(400)) {
      final walk = _Walk(seed);
      fakeAsync((clock) {
        walk.clock = clock;
        for (var i = 0; i < 150 && walk.failures.isEmpty; i++) {
          walk.step();
        }
      });
      settledRuns += walk.settled.length;
      if (walk.failures.isNotEmpty) failed.add('seed $seed: ${walk.failures}');
    }
    expect(failed, isEmpty);
    expect(settledRuns, greaterThan(5000));
  });
}
