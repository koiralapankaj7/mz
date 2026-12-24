// Random sessions of saves against a server that answers late, in any order,
// or refuses.
import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

/// A field of a row, which is its scope.
typedef _Cell = (int row, String field);

const _rows = 3;
const _fields = ['a', 'b'];
const _operations = ['x', 'y'];

/// A request that has reached the server.
class _Call {
  _Call(this.save, this.write);

  final _Save save;
  final OptimisticWrite<_Cell, int> write;
  final reply = Completer<Object?>();

  /// What the server answers: the rows it wrote, or `null` when it refused.
  Map<int, Map<_Cell, int>>? rows;
}

/// Handles the requests in the order they arrive.
class _Server {
  _Server(this.random);

  final Random random;
  final cells = <_Cell, int>{
    for (var row = 0; row < _rows; row++)
      for (final field in _fields) (row, field): 0,
  };
  final open = <_Call>[];

  /// The writes in the order they arrived.
  final arrived = <OptimisticWrite<_Cell, int>>[];

  Future<Object?> receive(_Call call) {
    arrived.add(call.write);
    open.add(call);
    if (random.nextInt(4) > 0) {
      cells.addAll(call.write.values);
      call.rows = {
        for (final row in {for (final cell in call.write.values.keys) cell.$1})
          row: {
            for (final cell in cells.entries)
              if (cell.key.$1 == row) cell.key: cell.value,
          },
      };
    }
    return call.reply.future;
  }

  void answer(_Call call) {
    open.remove(call);
    if (call.rows case final rows?) {
      call.reply.complete(rows);
    } else {
      call.reply.completeError(StateError('Refused'));
    }
  }
}

class _Save extends OptimisticEvent<void, _Cell, int> {
  _Save(
    this.walk,
    this.values, {
    required this.conflictPolicy,
    required this.priority,
    required this.timeout,
    required this.retries,
    required this.keepsFailure,
    required this.returnsRows,
    this.concurrencyKey,
    super.token,
  });

  final _Walk walk;
  @override
  final String? concurrencyKey;
  @override
  final Map<_Cell, int> values;
  @override
  final KeyConflictPolicy? conflictPolicy;
  @override
  final int priority;
  @override
  final Duration? timeout;
  final int retries;
  @override
  final bool keepsFailure;
  final bool returnsRows;

  /// What it was told last.
  bool? isStored;

  /// Whether that came after it had ended, as the answer to a call that it no
  /// longer waited for.
  bool wasToldLate = false;
  int calls = 0;

  @override
  RetryPolicy? get retryPolicy => retries == 0
      ? null
      : RetryPolicy(
          maxAttempts: retries,
          backoff: const RetryBackoff.constant(Duration(seconds: 2)),
        );

  @override
  OptimisticLedger<_Cell, int> get ledger => walk.ledger;

  @override
  int read(_Cell key) => walk.screen[key]!;

  @override
  void show(Map<_Cell, int> values) => walk.screen.addAll(values);

  @override
  Future<Object?> commit(
    EventManager<void> manager,
    OptimisticWrite<_Cell, int> write,
  ) {
    calls++;
    walk.checkOrder(write);
    return walk.server.receive(_Call(this, write));
  }

  @override
  Map<Object?, int Function(_Cell key)> returned(Object? result) => returnsRows
      ? {
          for (final MapEntry(key: row, :value)
              in (result! as Map<int, Map<_Cell, int>>).entries)
            row: (cell) => value[cell]!,
        }
      : const {};

  @override
  void onConfirmed(EventManager<void> manager, Object? result) {
    isStored = true;
    wasToldLate = state is EventError || state is EventCancel;
  }

  @override
  void onFailed(EventManager<void> manager, BaseError error) {
    isStored = false;
    wasToldLate = false;
  }
}

class _Walk {
  _Walk(this.seed, this.mode)
    : random = Random(seed),
      manager = EventManager<void>(mode: mode, undoManager: UndoRedoManager());

  final int seed;
  final ExecutionMode mode;
  final Random random;
  final EventManager<void> manager;
  late final server = _Server(random);
  final ledger = OptimisticLedger<_Cell, int>(scopeOf: (cell) => cell.$1);
  late final Map<_Cell, int> screen = {...server.cells};
  final saves = <_Save>[];
  final batches = <BatchEvent<void, BaseEvent<void>>>[];

  final errors = <BaseError>[];
  int _value = 0;

  String get name => 'seed $seed, $mode';

  _Save save() {
    final cells = [...server.cells.keys]..shuffle(random);
    final save = _Save(
      this,
      {
        for (final cell in cells.take(
          1 + random.nextInt(2) * random.nextInt(3),
        ))
          cell: random.nextInt(6) == 0 ? screen[cell]! : ++_value,
      },
      conflictPolicy: random.nextInt(3) > 0
          ? null
          : KeyConflictPolicy.values[random.nextInt(3)],
      priority: random.nextInt(5) == 0 ? random.nextInt(3) : 0,
      timeout: random.nextInt(4) == 0
          ? Duration(seconds: 1 + random.nextInt(9))
          : null,
      retries: random.nextInt(4) == 0 ? 1 + random.nextInt(2) : 0,
      keepsFailure: random.nextInt(3) == 0,
      returnsRows: random.nextBool(),
      concurrencyKey: random.nextInt(3) == 0
          ? _operations[random.nextInt(_operations.length)]
          : null,
      token: random.nextInt(4) == 0 ? EventToken() : null,
    );
    saves.add(save);
    return save;
  }

  void add(BaseEvent<void> event) => unawaited(
    Future<Object?>.value(manager.addEventToQueue(event, onError: errors.add)),
  );

  BatchEvent<void, BaseEvent<void>> batch({int depth = 0}) {
    final batch = BatchEvent<void, BaseEvent<void>>(
      [
        for (var i = random.nextInt(4); i >= 0; i--)
          if (depth == 0 && random.nextInt(6) == 0)
            this.batch(depth: 1)
          else
            save(),
      ],
      eagerError: random.nextBool(),
      concurrent: random.nextBool(),
    );
    batches.add(batch);
    return batch;
  }

  /// A call goes out only when no earlier one of its rows has yet to go out or
  /// is on its way.
  void checkOrder(OptimisticWrite<_Cell, int> write) {
    for (final scope in write.scopes) {
      final earlier = ledger.pendingBefore(write, scope: scope);
      expect(earlier, isEmpty, reason: '$write went too soon, $name');
    }
  }

  void step(FakeAsync clock) {
    switch (random.nextInt(13)) {
      case < 4:
        add(save());
      case 4:
        add(batch());
      case < 8 when server.open.isNotEmpty:
        server.answer(server.open[random.nextInt(server.open.length)]);
      case 8 when saves.isNotEmpty:
        final save = saves[random.nextInt(saves.length)];
        if (save.token case final token? when random.nextBool()) {
          token.cancel();
        } else {
          save.cancel();
        }
      case 9 when batches.isNotEmpty:
        batches[random.nextInt(batches.length)].cancel();
      case 10 when errors.isNotEmpty:
        final error = errors.removeAt(random.nextInt(errors.length));
        unawaited(Future<void>.value(error.onRetry?.call()));
      case 11:
        final records = [...ledger.records];
        if (records.isEmpty) break;
        final record = records[random.nextInt(records.length)];
        manager.operations.changeLedger(ledger, [record.key], () {
          screen.addAll(ledger.revert(record.key));
        });
      case 12:
        final key = _operations[random.nextInt(_operations.length)];
        switch (random.nextInt(3)) {
          case 0:
            manager.operations.cancelKey(key);
          case 1:
            manager.operations.dismissKey(key);
          case _:
            final retried = Future<Object?>.sync(
              () => manager.operations.retryKey(key),
            );
            unawaited(retried.then((_) {}, onError: (Object _) {}));
        }
      default:
        clock.elapse(Duration(seconds: random.nextInt(4)));
    }
    if (random.nextBool()) clock.flushMicrotasks();
    check();
  }

  void check() {
    for (final cell in screen.keys) {
      final record = ledger[cell];
      if (record != null) {
        expect(screen[cell], record.shown, reason: '$cell, $name');
      }
    }
    checkOperations();
  }

  /// An operation that is not under way has failed while a refused value of it
  /// is marked, and only then.
  void checkOperations() {
    final operations = manager.operations;
    for (final key in _operations) {
      if (operations.isKeyBusy(key)) continue;
      final marked = [
        for (final record in ledger.records)
          if (record.failure case OptimisticWrite(
            :final _Save tag,
          ) when tag.concurrencyKey == key)
            record.key,
      ];
      final status = operations.statusOf(key);
      if (marked.isNotEmpty) {
        expect(status.hasError, isTrue, reason: '$key: $marked, $name');
      } else if (status.event case final _Save save?) {
        final cells = save.values.keys;
        expect(
          cells.any((cell) => ledger[cell]?.failure != null),
          isTrue,
          reason: '$key has failed without a mark, $name',
        );
      }
    }
  }

  void run() => fakeAsync((clock) {
    for (var i = 0; i < 40; i++) {
      step(clock);
    }
    // A retry waits for two seconds, with nothing under way.
    for (var i = 0, idle = 0; idle < 3; i++) {
      if (i > 500) fail('Something waits forever, $name');
      idle = server.open.isEmpty && !manager.hasEvents ? idle + 1 : 0;
      if (server.open.isNotEmpty) server.answer(server.open.first);
      clock.elapse(const Duration(seconds: 1));
      check();
    }
    expect(manager.physicalActionCount, 0, reason: name);
    for (final cell in screen.keys) {
      final record = ledger[cell];
      final known = record?.confirmed ?? screen[cell];
      expect(known, server.cells[cell], reason: '$cell, $name');
      if (record == null) continue;
      expect(record.isPending, isFalse, reason: name);
      expect(record.failure, isNotNull, reason: name);
      if (!record.failure!.keepsFailure) {
        expect(screen[cell], server.cells[cell], reason: '$cell, $name');
      }
    }
    for (final save in saves) {
      final wasSent = save.calls > 0;
      switch (save.state) {
        case EventComplete():
          expect(save.isStored, isTrue, reason: name);
          expect(wasSent, isTrue, reason: name);
        case EventError():
          expect(save.isStored, save.wasToldLate, reason: name);
        case _:
          break;
      }
    }
    manager.dispose();
    clock.elapse(const Duration(minutes: 1));
  });
}

void main() {
  for (final mode in <ExecutionMode>[
    const Sequential(),
    const Concurrent(),
    const Concurrent(maxConcurrency: 2),
    const Keyed(),
    const Keyed(defaultConflict: KeyConflictPolicy.supersede),
    const Keyed(defaultConflict: KeyConflictPolicy.drop),
  ]) {
    test('the screen ends as the server does: $mode', () {
      for (final seed in fuzzSeeds(300)) {
        _Walk(seed, mode).run();
      }
    });
  }
}
