import 'dart:collection';
import 'dart:math';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';
import '../_growth/growth.dart';

typedef _Cell = (String row, String column);

OptimisticLedger<_Cell, Object?> _ledger() =>
    OptimisticLedger(scopeOf: (cell) => cell.$1);

const _title = ('a', 'title');
const _hours = ('a', 'hours');

void main() {
  group('A value', () {
    test('is shown at once and has no record once it is stored', () {
      final ledger = _ledger();
      final write = ledger.begin({_title: 'new'}, before: {_title: 'old'});
      expect(ledger[_title]!.shown, 'new');
      expect(ledger[_title]!.confirmed, 'old');
      expect(ledger[_title]!.isPending, isTrue);

      ledger.succeed(write);
      expect(ledger[_title], isNull);
      expect(ledger.isEmpty, isTrue);
    });

    test('goes back to the last stored one when two saves are refused', () {
      final ledger = _ledger();
      final first = ledger.begin({_title: 'v1'}, before: {_title: 'v0'});
      final second = ledger.begin({_title: 'v2'}, before: {_title: 'v1'});
      ledger
        ..fail(first, 'no')
        ..fail(second, 'no');
      expect(ledger[_title]!.shown, 'v0');
      expect(ledger[_title]!.failure, second);
    });

    test('stays on screen, marked, when the write keeps its failure', () {
      final ledger = _ledger();
      final write = ledger.begin(
        {_title: 'new'},
        before: {_title: 'old'},
        keepsFailure: true,
      );
      ledger.fail(write, 'no');
      expect(ledger[_title]!.shown, 'new');
      expect(ledger[_title]!.failure?.error, 'no');
      ledger.revert(_title);
      expect(ledger.isEmpty, isTrue);
    });

    test('is not marked when the refused write asked for the stored one', () {
      final ledger = _ledger();
      final write = ledger.begin(
        {_title: double.nan},
        before: {_title: double.nan},
      );
      ledger.fail(write, 'no');
      expect(ledger.isEmpty, isTrue);
    });
  });

  group('Refused writes that stay on screen', () {
    /// Refuses the writes of [values] one after the other.
    (OptimisticLedger<_Cell, Object?>, List<OptimisticWrite<_Cell, Object?>>)
    refuse(List<(Object?, bool)> values) {
      final ledger = _ledger();
      final writes = [
        for (final (value, keepsFailure) in values)
          ledger.begin(
            {_title: value},
            before: {_title: 0},
            keepsFailure: keepsFailure,
          ),
      ];
      for (final write in writes) {
        ledger.fail(write, 'no');
      }
      return (ledger, writes);
    }

    test('show the newest one, also when it is the stored value', () {
      final (ledger, writes) = refuse([(1, true)]);
      final back = ledger.begin(
        {_title: 0},
        before: {_title: 1},
        keepsFailure: true,
      );
      expect(ledger.fail(back, 'no'), {_title: 0});
      expect(ledger.isEmpty, isTrue, reason: 'the server holds that value');
      expect(ledger.retry(writes.single), isNull);
    });

    test('are marked by the one that is shown', () {
      final (ledger, writes) = refuse([(1, true), (2, false)]);
      expect(ledger[_title]!.shown, 1);
      expect(ledger[_title]!.failure, writes.first);
    });

    test('are not marked while a newer or older one is being saved', () {
      final ledger = _ledger();
      final first = ledger.begin({_title: 1}, before: {_title: 0});
      final second = ledger.begin({_title: 2}, before: {_title: 1});
      ledger.fail(second, 'no');
      expect(ledger[_title]!.shown, 1);
      expect(ledger[_title]!.failure, isNull);
      ledger.succeed(first);
      expect(ledger[_title]!.failure, second);
    });

    test('wait for an older one that can still be stored', () {
      final ledger = _ledger();
      final first = ledger.begin({_title: 1}, before: {_title: 0});
      final back = ledger.begin(
        {_title: 0},
        before: {_title: 1},
        keepsFailure: true,
      );
      expect(ledger.fail(back, 'no'), {_title: 0});
      expect(ledger[_title]!.failure, isNull);
      expect(ledger.succeed(first).shown, {_title: 0});
      expect(ledger[_title]!.failure, back);
    });

    test('are compared by the given equality', () {
      final ledger = OptimisticLedger<String, String>(
        equals: (a, b) => a.toLowerCase() == b.toLowerCase(),
      );
      final write = ledger.begin(
        {'name': 'ANN'},
        before: {'name': 'Ann'},
        keepsFailure: true,
      );
      expect(ledger.fail(write, 'no'), {'name': 'Ann'});
      expect(ledger.isEmpty, isTrue);
    });
  });

  test('a write of a key without a scope is not accepted', () {
    final ledger = OptimisticLedger<_Cell, Object?>(
      scopeOf: (cell) => cell == _hours ? throw StateError('') : cell.$1,
    );
    expect(
      () => ledger.begin(
        {_title: 'v1', _hours: 8},
        before: {_title: 'v0', _hours: 0},
      ),
      throwsStateError,
    );
    expect(ledger.isEmpty, isTrue);
  });

  test('a write of a key without a value from before is not accepted', () {
    final ledger = OptimisticLedger<_Cell, Object>(scopeOf: (cell) => cell.$1);
    // It has the key, so only reading it shows that the value is missing.
    final before = <_Cell, Object?>{_title: 'v0', _hours: null};
    expect(
      () => ledger.begin(
        {_title: 'v1', _hours: 8},
        before: before.cast<_Cell, Object>(),
      ),
      throwsA(isA<TypeError>()),
    );
    expect(ledger.isEmpty, isTrue);
  });

  test('a retry that is given up leaves the refused write marked', () {
    final ledger = _ledger();
    final write = ledger.begin({_title: 1}, before: {_title: 0});
    ledger.fail(write, 'no');
    final again = ledger.retry(write)!;
    expect(ledger[_title]!.failure, isNull);
    expect(ledger.retry(write), isNull);
    expect(ledger.abandon(again), {_title: 0});
    expect(ledger[_title]!.failure, write);
  });

  test('the records of a scope can be reverted in a loop over them', () {
    final ledger = _ledger();
    final write = ledger.begin(
      {_title: 't1', _hours: 8},
      before: {_title: 't0', _hours: 0},
    );
    ledger.fail(write, 'no');
    for (final record in ledger.recordsIn('a')) {
      ledger.revert(record.key);
    }
    expect(ledger.isEmpty, isTrue);
  });

  group('A late reply', () {
    test('of a replaced write is what a refused newer one goes back to', () {
      final ledger = _ledger();
      final first = ledger.begin({_title: 'v1'}, before: {_title: 'v0'});
      final second = ledger.begin({_title: 'v2'}, before: {_title: 'v1'});
      ledger
        ..abandon(first, isOpen: true)
        ..succeed(first);
      expect(ledger[_title]!.shown, 'v2');
      ledger.fail(second, 'no');
      expect(ledger[_title]!.shown, 'v1');
    });

    test('never brings back a value older than the stored one', () {
      final ledger = _ledger();
      final first = ledger.begin(
        {_title: 'v1'},
        before: {_title: 'v0'},
        keepsFailure: true,
      );
      final second = ledger.begin({_title: 'v2'}, before: {_title: 'v1'});
      ledger
        ..succeed(second)
        ..fail(first, 'no');
      expect(ledger.isEmpty, isTrue);
    });

    test('is ignored once the last one was given', () {
      final ledger = _ledger();
      final first = ledger.begin({_title: 'v1'}, before: {_title: 'v0'});
      final second = ledger.begin({_title: 'v2'}, before: {_title: 'v1'});
      ledger
        ..succeed(first)
        ..fail(second, 'no');
      expect(ledger.fail(first, 'late'), isEmpty);
      expect(ledger.abandon(second), isEmpty);
      expect(ledger.succeed(second).shown, isEmpty);
      expect(first.status, OptimisticWriteStatus.confirmed);
      expect(second.status, OptimisticWriteStatus.failed);
      expect(ledger[_title]!.shown, 'v1');
      expect(ledger[_title]!.failure, second);
    });

    test('takes a timeout back', () {
      final ledger = _ledger();
      final write = ledger.begin({_title: 'v1'}, before: {_title: 'v0'});
      ledger.fail(write, 'timeout', isOpen: true);
      expect(ledger[_title]!.shown, 'v0');
      expect(ledger[_title]!.failure?.error, 'timeout');
      ledger.rebase(_title, 'v0');

      expect(ledger[_title], isNotNull, reason: 'the reply is still to come');
      final reply = ledger.succeed(write, returned: (_) => 'v1');
      expect(reply.newestScopes, {'a'});
      expect(reply.shown, {_title: 'v1'});
      expect(ledger.isEmpty, isTrue);
    });

    test('is ignored for a removed row, also when it is added again', () {
      final ledger = _ledger();
      final old = ledger.begin({_title: 'v1'}, before: {_title: 'v0'});
      ledger.removeScope('a');
      final write = ledger.begin({_title: 'n1'}, before: {_title: 'n0'});
      expect(ledger.succeed(old).shown, isEmpty);
      expect(ledger[_title]!.confirmed, 'n0');
      ledger.fail(write, 'no');
      expect(ledger[_title]!.shown, 'n0');
    });

    test('that cannot be read changes nothing', () {
      final ledger = _ledger();
      final write = ledger.begin(
        {_title: 'v1', _hours: 8},
        before: {_title: 'v0', _hours: 0},
      );
      Never broken(_Cell _) => throw const FormatException('no such column');
      for (final read in <Object? Function(_Cell)>[
        broken,
        (cell) => cell == _title ? 'v2' : broken(cell),
      ]) {
        expect(
          () => ledger.succeed(write, returned: read),
          throwsFormatException,
        );
        expect(write.isOpen, isTrue);
        expect(write.status, OptimisticWriteStatus.pending);
        expect(ledger[_title]!.confirmed, 'v0');
      }

      expect(ledger.fail(write, 'unreadable reply'), {
        _title: 'v0',
        _hours: 0,
      });
      ledger
        ..revert(_title)
        ..revert(_hours);
      expect(ledger.isEmpty, isTrue);
    });

    test('is ignored when it was given while it was read', () {
      final ledger = _ledger();
      final write = ledger.begin({_title: 'v1'}, before: {_title: 'v0'});
      final reply = ledger.succeed(
        write,
        returned: (_) {
          ledger.fail(write, 'no');
          return 'v1';
        },
      );
      expect(reply.shown, isEmpty);
      expect(write.status, OptimisticWriteStatus.failed);
      expect(ledger[_title]!.shown, 'v0');
    });

    test('is ignored when reading it replaces the row', () {
      final ledger = _ledger();
      final old = ledger.begin({_title: 'v1'}, before: {_title: 'v0'});
      OptimisticWrite<_Cell, Object?>? added;
      final reply = ledger.succeed(
        old,
        returned: (_) {
          if (added == null) {
            ledger.removeScope('a');
            added = ledger.begin({_title: 'n1'}, before: {_title: 'n0'});
          }
          return 'v1';
        },
      );
      expect(reply.shown, isEmpty);
      expect(reply.newestScopes, isEmpty);
      expect(ledger[_title]!.shown, 'n1');
      expect(ledger.fail(added!, 'no'), {_title: 'n0'});
    });

    test('does not change what is saved while it is read', () {
      final ledger = _ledger();
      final write = ledger.begin({_title: 'v1'}, before: {_title: 'v0'});
      final reply = ledger.succeed(
        write,
        returned: (cell) {
          ledger.begin({_hours: 9}, before: {_hours: 8});
          return 'v1';
        },
      );
      expect(reply.newestScopes, {'a'});
      expect(reply.shown, {_title: 'v1', _hours: 9});
      expect(ledger[_hours]!.confirmed, 8);
    });
  });

  for (final (name, close) in [
    ('stored', (OptimisticLedger<_Cell, Object?> ledger) => ledger.succeed),
    (
      'refused',
      (OptimisticLedger<_Cell, Object?> ledger) =>
          (OptimisticWrite<_Cell, Object?> write) => ledger.fail(write, 'no'),
    ),
  ]) {
    test('A $name write keeps nothing of its row alive', () {
      late final OptimisticWrite<_Cell, Object?> write;
      WeakReference<Object> settle() {
        final ledger = _ledger();
        write = ledger.begin({_title: 'v1'}, before: {_title: 'v0'});
        final record = WeakReference<Object>(ledger[_title]!);
        close(ledger)(write);
        ledger.removeScope('a');
        return record;
      }

      final record = settle();
      // The garbage collector runs when there is no more room for new objects.
      for (var i = 0; i < 1000 && record.target != null; i++) {
        List.filled(100000, i);
      }
      expect(record.target, isNull);
      expect(write.isOpen, isFalse);
    }, testOn: 'vm');
  }

  group('A returned row', () {
    test('replaces the row only when no newer reply was applied', () {
      final ledger = _ledger();
      final title = ledger.begin({_title: 't1'}, before: {_title: 't0'});
      final hours = ledger.begin({_hours: 8}, before: {_hours: 0});
      ledger.succeed(hours);
      final reply = ledger.succeed(
        title,
        returned: (cell) => cell == _title ? 't1' : 0,
      );
      expect(reply.newestScopes, isEmpty);
      expect(reply.shown, {_title: 't1'});
      expect(ledger.isEmpty, isTrue);
    });

    test('does not take back a cell that was stored after it was read', () {
      final ledger = _ledger();
      final hours = ledger.begin({_hours: 8}, before: {_hours: 0});
      final title = ledger.begin({_title: 't1'}, before: {_title: 't0'});
      ledger.succeed(hours);
      final reply = ledger.succeed(
        title,
        returned: (cell) => cell == _title ? 't1' : 0,
      );
      expect(reply.newestScopes, {'a'});
      expect(reply.shown, {_title: 't1', _hours: 8});
      expect(ledger.isEmpty, isTrue);
    });

    test('brings the stored value of a cell that is still being saved', () {
      final ledger = _ledger();
      final hours = ledger.begin({_hours: 8}, before: {_hours: 0});
      final title = ledger.begin({_title: 't1'}, before: {_title: 't0'});
      ledger.succeed(title, returned: (cell) => cell == _title ? 't1' : 4);
      expect(ledger[_hours]!.shown, 8);
      ledger.fail(hours, 'no');
      expect(ledger[_hours]!.shown, 4);
    });
  });

  test('a replaced write that is stored last does not say what to show', () {
    final ledger = _ledger();
    final first = ledger.begin({_title: 'v1'}, before: {_title: 'v0'});
    final second = ledger.begin({_title: 'v2'}, before: {_title: 'v1'});
    ledger.succeed(second);
    expect(ledger.succeed(first).shown, {_title: 'v2'});
    expect(ledger.isEmpty, isTrue);
  });

  test('a poll changes what a refused write goes back to', () {
    final ledger = _ledger();
    final write = ledger.begin({_title: 'v1'}, before: {_title: 'v0'});
    ledger.rebase(_title, 'polled');
    expect(ledger[_title]!.shown, 'v1');
    ledger.fail(write, 'no');
    expect(ledger[_title]!.shown, 'polled');
  });

  test('a retry sends only what still failed', () {
    final ledger = _ledger();
    final write = ledger.begin(
      {_title: 't1', _hours: 8},
      before: {_title: 't0', _hours: 0},
    );
    ledger.fail(write, 'no');
    ledger.succeed(ledger.begin({_hours: 9}, before: {_hours: 0}));

    final again = ledger.retry(write)!;
    expect(again.values, {_title: 't1'});
    expect(ledger[_title]!.shown, 't1');
    ledger.succeed(again);
    expect(ledger.isEmpty, isTrue);
    expect(ledger.retry(write), isNull);
  });

  group('work grows with the number of writes only', () {
    const writes = 10000;

    /// Begins and settles the writes for [scopes] scopes at the same time.
    void settle(int scopes, {required bool inOrder, required bool isStored}) {
      final ledger = OptimisticLedger<int, int>(scopeOf: (key) => key % scopes);
      final open = [
        for (var key = 0; key < writes; key++)
          ledger.begin({key: 1}, before: {key: 0}),
      ];
      for (final write in inOrder ? open : open.reversed) {
        if (isStored) {
          ledger.succeed(write);
        } else {
          ledger
            ..fail(write, 'no')
            ..revert(write.values.keys.single);
        }
      }
      expect(ledger.isEmpty, isTrue);
    }

    for (final inOrder in [true, false]) {
      for (final isStored in [true, false]) {
        test('${isStored ? 'stored' : 'refused'} '
            '${inOrder ? 'in order' : 'in reverse'}', () {
          expectLinear(
            inOnePiece: () => settle(1, inOrder: inOrder, isStored: isStored),
            inSmallPieces: () =>
                settle(writes ~/ 20, inOrder: inOrder, isStored: isStored),
          );
        });
      }
    }
  });

  test('random sessions follow the rules and end at the server state', () {
    for (final seed in fuzzSeeds(6000)) {
      _Session(seed).run();
    }
  });
}

/// Has a key without a value, which only shows when it is read.
class _Lacking extends MapView<_Cell, Object?> {
  _Lacking(super.map, this.missing);
  final _Cell missing;

  @override
  Object? operator [](Object? key) =>
      key == missing ? throw StateError('') : super[key];
}

/// A write as the rules see it.
class _RuleWrite {
  _RuleWrite(this.write, this.sequence, this.values, {required this.isKept});

  /// The same write in the ledger.
  final OptimisticWrite<_Cell, Object?> write;
  final int sequence;
  final Map<_Cell, Object?> values;
  final bool isKept;
  OptimisticWriteStatus status = OptimisticWriteStatus.pending;
  Object? error;
  bool isOpen = true;

  /// Cells for which it says nothing any more, and those it is gone for.
  final silent = <_Cell>{};
  final removed = <_Cell>{};

  bool get isPending => status == OptimisticWriteStatus.pending;
  bool get isFailed => status == OptimisticWriteStatus.failed;
}

/// The rules of the ledger, written down as plainly as possible: it keeps every
/// write ever made and answers every question from the whole list.
class _Rules {
  _Rules(this.confirmed);

  /// The value the server is known to hold. For a cell without a record that is
  /// the one on screen.
  final Map<_Cell, Object?> confirmed;

  /// The write that set it, and when that was.
  final confirmedBy = <_Cell, int>{};
  final confirmedAt = <_Cell, int>{};
  final newestReply = <String, int>{};
  final writes = <_RuleWrite>[];
  int clock = 0;

  /// "A write counts only while its sequence is higher than that of confirmed."
  List<_RuleWrite> counting(_Cell cell) => [
    for (final write in writes)
      if (write.values.containsKey(cell) &&
          !write.silent.contains(cell) &&
          (write.isPending || write.isFailed) &&
          write.sequence > (confirmedBy[cell] ?? 0))
        write,
  ];

  /// "The newest write that counts, failed ones only when they are kept."
  _RuleWrite? shownWrite(_Cell cell) => counting(
    cell,
  ).where((write) => write.isPending || write.isKept).lastOrNull;

  Object? shown(_Cell cell) => switch (shownWrite(cell)) {
    final write? => write.values[cell],
    null => confirmed[cell],
  };

  bool isSaving(_Cell cell) => counting(cell).any((write) => write.isPending);

  /// "The write that gives the shown value failed, or, after a rollback, the
  /// newest failed one while its value differs from confirmed."
  _RuleWrite? mark(_Cell cell) {
    final write =
        shownWrite(cell) ??
        counting(cell).where((write) => write.isFailed).lastOrNull;
    return write != null &&
            write.isFailed &&
            write.values[cell] != confirmed[cell]
        ? write
        : null;
  }

  bool awaitsReply(_Cell cell) => writes.any(
    (write) =>
        write.isOpen &&
        write.values.containsKey(cell) &&
        !write.removed.contains(cell),
  );

  /// "Only while a write of it failed or a reply that concerns it is to come",
  /// which a reply does that can carry the row from before the confirmation.
  bool hasRecord(_Cell cell) =>
      awaitsReply(cell) ||
      mark(cell) != null ||
      writes.any(
        (write) =>
            write.isOpen &&
            write.sequence < (confirmedAt[cell] ?? 0) &&
            write.values.keys.any(
              (other) => other.$1 == cell.$1 && !write.removed.contains(other),
            ),
      );

  bool get isEmpty => !confirmed.keys.any(hasRecord);

  /// What a refused write asked for is there once nothing can change it.
  void _forget() {
    for (final cell in confirmed.keys) {
      if (awaitsReply(cell) || mark(cell) != null) continue;
      for (final write in writes) {
        write.silent.add(cell);
      }
    }
  }

  Map<_Cell, Object?> _result(Iterable<_Cell> cells) {
    _forget();
    return {for (final cell in cells) cell: shown(cell)};
  }

  Iterable<_Cell> _cellsOf(_RuleWrite write) =>
      write.values.keys.where((cell) => !write.removed.contains(cell));

  _RuleWrite begin(
    OptimisticWrite<_Cell, Object?> write,
    Map<_Cell, Object?> values, {
    required bool isKept,
  }) {
    final added = _RuleWrite(write, ++clock, values, isKept: isKept);
    writes.add(added);
    return added;
  }

  (Map<_Cell, Object?>, Set<String>) succeed(
    _RuleWrite write,
    Map<_Cell, Object?>? row,
  ) {
    final own = _cellsOf(write).toSet();
    final changed = {...own};
    final newest = <String>{};
    write
      ..status = OptimisticWriteStatus.confirmed
      ..error = null;
    for (final id in {for (final cell in own) cell.$1}) {
      if ((newestReply[id] ?? 0) > write.sequence) continue;
      newestReply[id] = write.sequence;
      if (row == null) continue;
      newest.add(id);
      for (final cell in confirmed.keys.where((cell) => cell.$1 == id)) {
        if (hasRecord(cell)) changed.add(cell);
        if ((confirmedAt[cell] ?? 0) < write.sequence || !hasRecord(cell)) {
          confirmed[cell] = row[cell];
        }
      }
    }
    for (final cell in own) {
      if ((confirmedBy[cell] ?? 0) > write.sequence) continue;
      confirmed[cell] = (row ?? write.values)[cell];
      confirmedBy[cell] = write.sequence;
      confirmedAt[cell] = ++clock;
    }
    write.isOpen = false;
    return (_result(changed), newest);
  }

  Map<_Cell, Object?> fail(
    _RuleWrite write,
    Object error, {
    required bool isOpen,
  }) {
    write.error = error;
    if (write.isPending) write.status = OptimisticWriteStatus.failed;
    write.isOpen = isOpen;
    return _result(_cellsOf(write));
  }

  Map<_Cell, Object?> abandon(_RuleWrite write, {required bool isOpen}) {
    write
      ..status = OptimisticWriteStatus.abandoned
      ..isOpen = isOpen;
    return _result(_cellsOf(write));
  }

  Object? rebase(_Cell cell, Object? value) {
    confirmed[cell] = value;
    return _result([cell])[cell];
  }

  Map<_Cell, Object?> revert(_Cell cell) {
    if (!hasRecord(cell)) return {};
    for (final write in writes) {
      if (write.isFailed) write.silent.add(cell);
    }
    return _result([cell]);
  }

  void removeRow(String id) {
    for (final cell in confirmed.keys.where((cell) => cell.$1 == id)) {
      for (final write in writes) {
        write.silent.add(cell);
        write.removed.add(cell);
      }
    }
  }
}

/// What the server does with a request, and what the client knows about it.
class _Request {
  _Request(this.write);

  final _RuleWrite write;
  bool? isStored;
  Map<_Cell, Object?>? row;

  bool concerns(_Cell cell) =>
      write.values.containsKey(cell) && !write.removed.contains(cell);
}

/// A client that keeps its screen from a ledger only, and a server that
/// handles the requests for a cell in the order they were sent, answers in any
/// order, and answers calls that the client gave up as well.
///
/// There are few different values, so that writes often ask for a value that is
/// already there. After every step the ledger is compared with [_Rules].
class _Session {
  _Session(this.seed) : random = Random(seed) {
    for (final row in rows) {
      for (final column in columns) {
        server[(row, column)] = 0;
      }
    }
    screen.addAll(server);
  }

  static const List<String> rows = ['a', 'b'];
  static const List<String> columns = ['x', 'y', 'z'];

  final int seed;
  final Random random;
  final OptimisticLedger<_Cell, Object?> ledger = _ledger();
  final server = <_Cell, Object?>{};
  final screen = <_Cell, Object?>{};
  late final _Rules rules = _Rules(Map.of(server));
  final requests = <_Request>[];
  final steps = <String>[];
  late final int _values = 2 + random.nextInt(3);
  int _nested = 0;

  void run() {
    final length = 5 + random.nextInt(40);
    for (var i = 0; i < length; i++) {
      _step();
    }
    _nested = 9;
    while (requests.isNotEmpty) {
      _handle(requests.first);
      _answer(requests[random.nextInt(requests.length)]);
    }
    for (final cell in server.keys) {
      final record = ledger[cell];
      if (record != null) {
        expect(record.failure, isNotNull, reason: _reason('$cell'));
        expect(record.confirmed, server[cell], reason: _reason('$cell'));
        _revert(cell);
      }
      expect(screen[cell], server[cell], reason: _reason('$cell'));
    }
    expect(ledger.isEmpty, isTrue, reason: _reason('leftovers'));
  }

  String _reason(String what) => '$what, seed $seed\n${steps.join('\n')}';

  void _expectSame(Object? actual, Object? expected, String what) {
    if (actual is Map || actual is Set) {
      expect(actual, expected, reason: _reason(what));
    } else if (actual != expected) {
      fail('$what is $actual instead of $expected, ${_reason('')}');
    }
  }

  void _check() {
    for (final cell in screen.keys) {
      final record = ledger[cell];
      _expectSame(record != null, rules.hasRecord(cell), 'record of $cell');
      _expectSame(screen[cell], rules.shown(cell), 'screen of $cell');
      if (record == null) continue;
      _expectSame(record.shown, rules.shown(cell), 'shown of $cell');
      _expectSame(record.confirmed, rules.confirmed[cell], 'stored of $cell');
      _expectSame(record.isPending, rules.isSaving(cell), 'saving of $cell');
      _expectSame(record.failure, rules.mark(cell)?.write, 'mark of $cell');
    }
    for (final row in rows) {
      _expectSame(
        {for (final record in ledger.recordsIn(row)) record.key},
        {
          for (final cell in screen.keys)
            if (cell.$1 == row && rules.hasRecord(cell)) cell,
        },
        'records in $row',
      );
    }
    _expectSame(ledger.isEmpty, rules.isEmpty, 'isEmpty');
    for (final expected in rules.writes) {
      final write = expected.write;
      _expectSame(write.status, expected.status, 'status of $write');
      _expectSame(write.error, expected.error, 'error of $write');
      _expectSame(write.isOpen, expected.isOpen, 'isOpen of $write');
    }
  }

  /// Compares what a call returned and puts it on screen, where a listener can
  /// at once do the next thing.
  void _show(
    String step,
    Map<_Cell, Object?> values,
    Map<_Cell, Object?> expected,
  ) {
    steps.add('${'  ' * _nested}$step -> $values');
    _expectSame(values, expected, 'result');
    screen.addAll(values);
    _check();
    if (_nested > 2 || random.nextInt(8) > 0) return;
    _nested++;
    for (var i = 0; i < values.length; i++) {
      _step();
    }
    _nested--;
  }

  void _step() {
    final request = requests.isEmpty
        ? null
        : requests[random.nextInt(requests.length)];
    switch (random.nextInt(12)) {
      case 0 || 1 || 2:
        _edit();
      case 3 || 4 when request != null:
        _handle(request);
      case 5 || 6 when request != null:
        _answer(request);
      case 7 when request != null:
        _show(
          'timeout ${request.write.write}',
          ledger.fail(request.write.write, 'timeout', isOpen: true),
          rules.fail(request.write, 'timeout', isOpen: true),
        );
      case 8 when request != null:
        final isSent = request.isStored != null || random.nextInt(4) > 0;
        if (!isSent) requests.remove(request);
        _show(
          'abandon ${request.write.write}, sent $isSent',
          ledger.abandon(request.write.write, isOpen: isSent),
          rules.abandon(request.write, isOpen: isSent),
        );
      case 9:
        _poll();
      case 10:
        _retryOrRevert();
      case 11 when random.nextInt(4) == 0:
        _replaceRow(rows[random.nextInt(2)]);
    }
  }

  void _edit() {
    final cells = <_Cell>{
      for (var i = 0; i <= random.nextInt(3); i++)
        (rows[random.nextInt(2)], columns[random.nextInt(3)]),
    };
    final values = {for (final cell in cells) cell: random.nextInt(_values)};
    final before = {for (final cell in cells) cell: screen[cell]};
    if (random.nextInt(4) == 0) _editUnreadably(values, before);
    final isKept = random.nextBool();
    _send(
      'edit',
      ledger.begin(values, before: before, keepsFailure: isKept),
      values,
      isKept: isKept,
    );
  }

  /// One of the [values] has none from [before], which changes nothing.
  void _editUnreadably(
    Map<_Cell, Object?> values,
    Map<_Cell, Object?> before,
  ) {
    final missing = values.keys.elementAt(random.nextInt(values.length));
    steps.add('edit without $missing');
    expect(
      () => ledger.begin(values, before: _Lacking(before, missing)),
      throwsStateError,
      reason: _reason('edit'),
    );
    _check();
  }

  void _send(
    String step,
    OptimisticWrite<_Cell, Object?> write,
    Map<_Cell, Object?> values, {
    required bool isKept,
  }) {
    requests.add(_Request(rules.begin(write, values, isKept: isKept)));
    _show('$step, kept $isKept', write.values, values);
  }

  /// The server handles [request], after the earlier ones for the same cells.
  void _handle(_Request request) {
    if (request.isStored != null) return;
    for (final earlier in requests.takeWhile((r) => r != request).toList()) {
      if (earlier.write.values.keys.any(request.write.values.containsKey)) {
        _handle(earlier);
      }
    }
    final isStored = request.isStored = random.nextInt(3) > 0;
    steps.add(
      'server ${isStored ? 'stores' : 'refuses'} ${request.write.write}',
    );
    if (!isStored) return;
    // It can store another value than it was sent, and says so.
    final isReturned = random.nextBool();
    final change = isReturned ? random.nextInt(2) : 0;
    request.write.values.forEach((cell, value) {
      if (request.concerns(cell)) server[cell] = (value! as int) + change;
    });
    if (isReturned) request.row = Map.of(server);
  }

  void _answer(_Request request) {
    if (request.isStored == null) return;
    if (random.nextInt(4) == 0) _answerUnreadably(request);
    requests.remove(request);
    final _Request(:write, :row) = request;
    final step = 'answer ${write.write}';
    if (!request.isStored!) {
      _show(
        step,
        ledger.fail(write.write, 'refused'),
        rules.fail(write, 'refused', isOpen: false),
      );
      return;
    }
    final reply = ledger.succeed(
      write.write,
      returned: row == null ? null : (cell) => row[cell],
    );
    final (shown, newest) = rules.succeed(write, row);
    _expectSame(reply.newestScopes, newest, 'newest rows');
    row?.forEach((cell, value) {
      if (newest.contains(cell.$1)) screen[cell] = value;
    });
    _show(step, reply.shown, shown);
  }

  /// The reply to [request] lacks a cell, which changes nothing.
  void _answerUnreadably(_Request request) {
    final _Request(:write, :row) = request;
    final cells = [...?row?.keys.where(request.concerns)];
    if (cells.isEmpty) return;
    final missing = cells[random.nextInt(cells.length)];
    steps.add('answer ${write.write} without $missing');
    expect(
      () => ledger.succeed(
        write.write,
        returned: (cell) => cell == missing ? throw StateError('') : row![cell],
      ),
      throwsStateError,
      reason: _reason('reply'),
    );
    _check();
  }

  void _poll() {
    for (final MapEntry(key: cell, :value) in Map.of(server).entries) {
      // A listener can have saved something since the poll was read.
      if (server[cell] != value) continue;
      _show(
        'poll $cell',
        {cell: ledger.rebase(cell, value)},
        {cell: rules.rebase(cell, value)},
      );
    }
  }

  void _revert(_Cell cell) =>
      _show('revert $cell', ledger.revert(cell), rules.revert(cell));

  void _retryOrRevert() {
    final row = rows[random.nextInt(2)];
    if (random.nextBool()) {
      for (final record in ledger.recordsIn(row)) {
        if (random.nextBool()) _revert(record.key);
      }
      return;
    }
    for (final record in ledger.recordsIn(row)) {
      final failed = rules.mark(record.key);
      if (failed == null) continue;
      final values = {
        for (final MapEntry(key: cell, :value) in failed.values.entries)
          if (rules.mark(cell) == failed) cell: value,
      };
      final again = ledger.retry(failed.write)!;
      _send('retry $failed', again, values, isKept: failed.isKept);
    }
  }

  /// The row is removed, and one with the same cells is added.
  void _replaceRow(String row) {
    steps.add('replace row $row');
    ledger.removeScope(row);
    rules.removeRow(row);
    for (final column in columns) {
      screen[(row, column)] = server[(row, column)] = 0;
      rules.confirmed[(row, column)] = 0;
    }
    _check();
  }
}
