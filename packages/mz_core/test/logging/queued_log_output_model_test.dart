// Seeded random walks over QueuedLogOutput: writes, overflow, explicit and
// automatic flushes, failing and slow batch writers, and close.
import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

LogEntry _entry(int id) => LogEntry(
  name: '$id',
  timestamp: DateTime.utc(2026),
  level: LogLevel.info,
);

class _Walk {
  _Walk(int seed) : random = Random(seed) {
    capacity = 1 + random.nextInt(6);
    batchSize = 1 + random.nextInt(capacity);
    policy = LogOverflowPolicy.values[random.nextInt(3)];
    output = QueuedLogOutput(
      capacity: capacity,
      batchSize: batchSize,
      overflowPolicy: policy,
      onError: (error, _) => automaticErrors++,
      turnScheduler: (callback) => Timer(Duration.zero, callback).cancel,
      writeBatch: write,
    );
  }

  final Random random;
  late final int capacity;
  late final int batchSize;
  late final LogOverflowPolicy policy;
  late final QueuedLogOutput output;
  final failures = <String>[];

  /// Entries in acceptance order that are neither written nor dropped.
  final pending = <int>[];
  final written = <int>[];
  final gates = <Completer<void>>[];
  int nextId = 0;
  int automaticErrors = 0;
  int writing = 0;
  bool closed = false;

  void check(String message, {required bool that}) {
    if (!that && failures.length < 3) failures.add('$message at $nextId');
  }

  Future<void> write(List<LogEntry> entries) async {
    writing++;
    check('overlapping batches', that: writing == 1);
    check('batch of ${entries.length}', that: entries.length <= batchSize);
    final ids = [for (final e in entries) int.parse(e.name)];
    check(
      'batch $ids out of order, pending $pending',
      that: ids.join(',') == pending.take(ids.length).join(','),
    );
    active = ids;
    try {
      if (random.nextInt(3) == 0) {
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
      }
      if (random.nextInt(4) == 0) throw StateError('write failed');
      pending.removeRange(0, ids.length);
      written.addAll(ids);
    } finally {
      active = const [];
      writing--;
    }
  }

  void tryWrite() {
    final id = nextId++;
    final full = pending.length >= capacity;
    final queued = pending.length - active.length;
    try {
      final accepted = output.tryWrite(_entry(id));
      check('accepted while closing', that: !closed);
      check(
        'reject policy accepted when full',
        that: !full || policy != LogOverflowPolicy.reject,
      );
      if (full) droppedCount++;
      final expectAccepted =
          !full || policy == LogOverflowPolicy.dropOldest && queued > 0;
      check(
        'accepted $accepted, expected $expectAccepted',
        that: accepted == expectAccepted,
      );
      if (!accepted) return;
      // The oldest queued entry makes room; entries in a batch stay.
      if (full) pending.removeAt(active.length);
      pending.add(id);
    } on LogQueueOverflow {
      check('overflow', that: full && policy == LogOverflowPolicy.reject);
      // A closing output rejects writes with a StateError.
      // ignore: avoid_catching_errors
    } on StateError {
      check('rejected while open', that: closed);
    }
    check(
      'pendingCount ${output.pendingCount} vs ${pending.length}',
      that: output.pendingCount == pending.length,
    );
  }

  /// Entries the writer currently holds.
  List<int> active = const [];
  int droppedCount = 0;

  void step() {
    switch (random.nextInt(10)) {
      case 0 || 1 || 2 || 3:
        tryWrite();
      case 4:
        unawaited(output.flush().catchError((Object _) {}));
      case 5 when gates.isNotEmpty:
        gates.removeAt(0).complete();
      case 6 when random.nextInt(5) == 0:
        closed = true;
        unawaited(output.close().catchError((Object _) {}));
      default:
        break;
    }
  }
}

void main() {
  test('random QueuedLogOutput walks keep every accepted entry in order', () {
    final failed = <String>[];
    var written = 0;
    for (final seed in fuzzSeeds(400)) {
      final walk = _Walk(seed);
      fakeAsync((clock) {
        for (var i = 0; i < 120 && walk.failures.isEmpty; i++) {
          walk.step();
          clock
            ..flushMicrotasks()
            ..elapse(Duration.zero);
        }
        // Release writers until a close succeeds.
        for (var attempt = 0; attempt < 200; attempt++) {
          while (walk.gates.isNotEmpty) {
            walk.gates.removeAt(0).complete();
            clock.elapse(Duration.zero);
          }
          var done = false;
          walk.closed = true;
          unawaited(
            walk.output.close().then(
              (_) => done = true,
              onError: (Object _) {},
            ),
          );
          clock.elapse(Duration.zero);
          while (walk.gates.isNotEmpty) {
            walk.gates.removeAt(0).complete();
            clock.elapse(Duration.zero);
          }
          if (done || walk.output.isClosed) break;
        }
      });
      written += walk.written.length;
      walk
        ..check('not closed', that: walk.output.isClosed)
        ..check('left ${walk.pending}', that: walk.pending.isEmpty)
        ..check(
          'pendingCount ${walk.output.pendingCount}',
          that: walk.output.pendingCount == 0,
        )
        ..check(
          'droppedCount ${walk.output.droppedCount} vs ${walk.droppedCount}',
          that: walk.output.droppedCount == walk.droppedCount,
        );
      if (walk.failures.isNotEmpty) failed.add('seed $seed: ${walk.failures}');
    }
    expect(failed, isEmpty);
    expect(written, greaterThan(3000));
  });
}
