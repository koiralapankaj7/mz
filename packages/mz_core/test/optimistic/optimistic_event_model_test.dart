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
  late final Map<_Cell, int> begun = {...save.begun};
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

  /// When the save began whose value of a cell was the last to be confirmed.
  final storedAt = <_Cell, int>{};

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
    return call.reply.future.then((rows) {
      for (final cell in call.write.values.keys) {
        storedAt[cell] = call.begun[cell]!;
      }
      return rows;
    });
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
    required this.breaks,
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

  /// How many more times its values cannot be put on screen, and whether that
  /// was so the last time.
  int breaks;
  bool isBroken = false;

  /// When it last began to save each cell.
  final begun = <_Cell, int>{};

  /// The part of [begun] that it saves now and that came on screen.
  final shown = <_Cell, int>{};
  bool _isBeginning = false;

  /// Whether its values were taken back, which is told before it has ended.
  bool _isGivenUp = false;

  bool get hasEnded => _isGivenUp || (state?.isTerminal ?? true);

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
  int read(_Cell key) {
    walk.checkIsNewest(this, key);
    _isGivenUp = false;
    begun[key] = ++walk.time;
    if (!_isBeginning) shown.clear();
    _isBeginning = true;
    return walk.screen[key]!;
  }

  @override
  void showRefused(Map<_Cell, int> values) {
    _isGivenUp = true;
    super.showRefused(values);
  }

  @override
  void show(Map<_Cell, int> values) {
    if (values.entries.any((cell) => this.values[cell.key] == cell.value)) {
      isBroken = breaks > 0;
      if (isBroken) {
        breaks--;
        _isBeginning = false;
        throw const FormatException('Not to be shown');
      }
    }
    if (_isBeginning) {
      _isBeginning = false;
      for (final cell in values.keys) {
        shown[cell] = begun[cell]!;
      }
    }
    walk.screen.addAll(values);
  }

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
    // A listener that heard of the failure before can have added it again.
    if (hasEnded) {
      if (walk.batchPlaces[this] case final place?) walk.places[this] = place;
    }
    wasToldLate = false;
  }
}

class _Batch extends BatchEvent<void, BaseEvent<void>> {
  _Batch(
    super.events, {
    required super.eagerError,
    required super.concurrent,
    required this.retries,
  });

  final int retries;

  @override
  RetryPolicy? get retryPolicy => retries == 0
      ? null
      : RetryPolicy(
          maxAttempts: retries,
          backoff: const RetryBackoff.constant(Duration(seconds: 2)),
        );
}

/// The saves of [event], in their order.
Iterable<_Save> _savesOf(BaseEvent<void> event) => switch (event) {
  _Save() => [event],
  BatchEvent<void, BaseEvent<void>>(:final events) => events.expand(_savesOf),
  _ => const [],
};

class _Walk {
  _Walk(this.seed, this.mode, {this.callsBack = false})
    : random = Random(seed),
      manager = EventManager<void>(
        mode: mode,
        undoManager: UndoRedoManager(),
        turnScheduler: _timerTurn,
      );

  final int seed;
  final ExecutionMode mode;

  /// Whether the listeners of the operations change them as they are told.
  final bool callsBack;
  final Random random;
  final EventManager<void> manager;
  late final server = _Server(random);
  final ledger = OptimisticLedger<_Cell, int>(scopeOf: (cell) => cell.$1);
  late final Map<_Cell, int> screen = {...server.cells};
  final saves = <_Save>[];
  final batches = <_Batch>[];

  final errors = <({BaseEvent<void> event, BaseError error})>[];
  int _value = 0;

  /// What went wrong in a callback, where the engine would catch it.
  final faults = <String>[];

  /// Counts what happens.
  int time = 0;

  /// The place of each save among all that were added.
  final places = <_Save, int>{};

  /// The place it has as part of a batch, which it goes back to when it fails
  /// after it was added on its own.
  final batchPlaces = <_Save, int>{};

  String get name => 'seed $seed, $mode';

  _Save save() {
    final cells = [...server.cells.keys]..shuffle(random);
    final breaks = random.nextInt(8) == 0 ? 1 + random.nextInt(2) : 0;
    final save = _Save(
      this,
      {
        for (final cell in cells.take(
          1 + random.nextInt(2) * random.nextInt(3),
        ))
          cell: breaks == 0 && random.nextInt(6) == 0
              ? screen[cell]!
              : ++_value,
      },
      breaks: breaks,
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

  void add(BaseEvent<void> event) {
    place(event);
    unawaited(
      Future<Object?>.value(
        manager.addEventToQueue(
          event,
          onError: (error) => errors.add((event: event, error: error)),
        ),
      ),
    );
  }

  /// [event] takes its place behind all others, but for what is under way.
  void place(BaseEvent<void> event, {bool isInBatch = false}) {
    for (final save in _savesOf(event)) {
      if (!save.hasEnded) continue;
      places[save] = ++time;
      if (isInBatch || event is _Batch) batchPlaces[save] = time;
    }
  }

  _Batch batch({int depth = 0}) {
    final batch = _Batch(
      [
        for (var i = random.nextInt(4); i >= 0; i--)
          if (depth == 0 && random.nextInt(6) == 0)
            this.batch(depth: 1)
          else
            save(),
      ],
      eagerError: random.nextBool(),
      concurrent: random.nextBool(),
      retries: random.nextBool() ? 1 + random.nextInt(2) : 0,
    );
    batches.add(batch);
    return batch;
  }

  /// A call goes out only when none of its rows is on its way or has a save
  /// before it that has yet to go out.
  void checkOrder(OptimisticWrite<_Cell, int> write) {
    final place = places[write.tag! as _Save]!;
    for (final scope in write.scopes) {
      final earlier = ledger
          .pendingBefore(write, scope: scope)
          .where(
            (other) =>
                places[other.tag! as _Save]! < place ||
                server.arrived.contains(other),
          );
      if (earlier.isNotEmpty) faults.add('$write went before $earlier');
    }
  }

  /// When [save] is tried again, it leaves alone what a later one has written.
  void checkIsNewest(_Save save, _Cell cell) {
    final last = save.begun[cell];
    if (last == null) return;
    final later = saves.where(
      (other) =>
          !identical(other, save) &&
          (other.shown[cell] ?? 0) > last &&
          !other.hasEnded,
    );
    if (later.isNotEmpty || (server.storedAt[cell] ?? 0) > last) {
      faults.add('$cell of ${save.values} is saved over a later value');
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
        final (:event, :error) = errors.removeAt(
          random.nextInt(errors.length),
        );
        if (error case BatchError<void, BaseEvent<void>>(
          :final pendingEvents,
        )) {
          for (final pending in pendingEvents) {
            place(pending.event, isInBatch: true);
          }
        } else {
          place(event);
        }
        unawaited(Future<void>.value(error.onRetry?.call()));
      case 11:
        revert();
      case 12:
        change(_operations[random.nextInt(_operations.length)]);
      default:
        clock.elapse(Duration(seconds: random.nextInt(4)));
    }
    if (random.nextBool()) clock.flushMicrotasks();
    check();
  }

  /// Takes back the refused values of a cell.
  void revert() {
    final records = [...ledger.records];
    if (records.isEmpty) return;
    final record = records[random.nextInt(records.length)];
    manager.operations.changeLedger(ledger, [record.key], () {
      screen.addAll(ledger.revert(record.key));
    });
  }

  /// Cancels, dismisses or retries operation [key].
  void change(String key) {
    switch (random.nextInt(3)) {
      case 0:
        manager.operations.cancelKey(key);
      case 1:
        manager.operations.dismissKey(key);
      case _:
        if (manager.operations.statusOf(key).event case final event?) {
          place(event);
        }
        final retried = Future<Object?>.sync(
          () => manager.operations.retryKey(key),
        );
        unawaited(retried.then((_) {}, onError: (Object _) {}));
    }
  }

  void listen() {
    manager.operations.addListener(() {
      switch (random.nextInt(20)) {
        case < 4:
          change(_operations[random.nextInt(_operations.length)]);
        case 4:
          revert();
        case 5:
          add(save());
        case 6 when saves.isNotEmpty:
          saves[random.nextInt(saves.length)].cancel();
      }
    });
  }

  void check() {
    expect(faults, isEmpty, reason: name);
    for (final cell in screen.keys) {
      final record = ledger[cell];
      if (record == null) continue;
      expect(screen[cell], record.shown, reason: '$cell, $name');
    }
    checkOperations();
  }

  /// An operation that is not under way has failed while a refused value of it
  /// is marked, and only then. What cannot be shown is marked at once, so its
  /// save can still wait in a batch.
  void checkOperations() {
    final operations = manager.operations;
    for (final key in _operations) {
      if (operations.isKeyBusy(key)) continue;
      final marked = [
        for (final record in ledger.records)
          if (record.failure case OptimisticWrite(
            :final _Save tag,
          ) when tag.concurrencyKey == key && (!tag.isBroken || tag.hasEnded))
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
    if (callsBack) listen();
    for (var i = 0; i < 40; i++) {
      step(clock);
    }
    clock.flushMicrotasks();
    // A retry waits on a timer, with nothing under way.
    for (
      var i = 0;
      server.open.isNotEmpty ||
          manager.hasEvents ||
          clock.pendingTimers.isNotEmpty;
      i++
    ) {
      if (i > 500) fail('Something waits forever, $name');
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
    test('listeners that change operations as they are told: $mode', () {
      for (final seed in fuzzSeeds(300)) {
        _Walk(seed, mode, callsBack: true).run();
      }
    });

    test('the screen ends as the server does: $mode', () {
      for (final seed in fuzzSeeds(300)) {
        _Walk(seed, mode).run();
      }
    });
  }
}

/// A turn on the fake clock: in a browser the default one is no timer.
void Function() _timerTurn(void Function() callback) =>
    Timer(Duration.zero, callback).cancel;
