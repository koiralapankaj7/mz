import 'dart:math';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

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
  });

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

  test('random edits, replies and polls end at what the server holds', () {
    for (final seed in fuzzSeeds(3000)) {
      _Session(seed).run();
    }
  });
}

/// What the server does with a request, and what the client knows about it.
class _Request {
  _Request(this.write);

  final OptimisticWrite<_Cell, Object?> write;
  bool isSent = true;
  bool? isStored;
  Map<_Cell, Object?>? row;
}

/// A client that keeps its screen from a ledger only, and a server that
/// handles the requests for a cell in the order they were sent, answers in any
/// order, and answers calls that the client gave up as well.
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
  final requests = <_Request>[];
  final steps = <String>[];
  int _value = 0;

  void run() {
    final length = 5 + random.nextInt(40);
    for (var i = 0; i < length; i++) {
      _step();
      _check();
    }
    while (requests.isNotEmpty) {
      _handle(requests.first);
      _answer(requests[random.nextInt(requests.length)]);
      _check();
    }
    for (final cell in server.keys) {
      final record = ledger[cell];
      if (record == null) {
        expect(screen[cell], server[cell], reason: _reason('$cell'));
      } else {
        expect(record.failure, isNotNull, reason: _reason('$cell'));
        expect(record.confirmed, server[cell], reason: _reason('$cell'));
        screen.addAll(ledger.revert(cell));
        expect(screen[cell], server[cell], reason: _reason('$cell'));
      }
    }
    expect(ledger.isEmpty, isTrue, reason: _reason('leftovers'));
  }

  String _reason(String what) => '$what, seed $seed\n${steps.join('\n')}';

  /// The screen holds what the ledger shows, at any time.
  void _check() {
    for (final cell in screen.keys) {
      if (ledger[cell] case final record?) {
        expect(screen[cell], record.shown, reason: _reason('$cell'));
      }
    }
  }

  void _step() {
    final request = requests.isEmpty
        ? null
        : requests[random.nextInt(requests.length)];
    switch (random.nextInt(9)) {
      case 0 || 1 || 2:
        _edit();
      case 3:
        if (request != null) _handle(request);
      case 4 when request != null:
        _answer(request);
      case 5 when request != null:
        steps.add('timeout ${request.write.sequence}');
        screen.addAll(ledger.fail(request.write, 'timeout', isOpen: true));
      case 6 when request != null:
        steps.add('abandon ${request.write.sequence}');
        screen.addAll(ledger.abandon(request.write, isOpen: true));
      case 7:
        _poll();
      case 8:
        _retryOrRevert();
    }
  }

  void _edit() {
    final cells = <_Cell>{
      for (var i = 0; i <= random.nextInt(3); i++)
        (rows[random.nextInt(2)], columns[random.nextInt(3)]),
    };
    final values = {for (final cell in cells) cell: ++_value};
    steps.add('edit $values');
    _send(
      ledger.begin(
        values,
        before: {for (final cell in cells) cell: screen[cell]},
        keepsFailure: random.nextBool(),
      ),
    );
  }

  void _send(OptimisticWrite<_Cell, Object?> write) {
    requests.add(_Request(write));
    screen.addAll(write.values);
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
    steps.add('server ${isStored ? 'stores' : 'refuses'} ${request.write}');
    if (!isStored) return;
    server.addAll(request.write.values);
    if (random.nextBool()) request.row = Map.of(server);
  }

  void _answer(_Request request) {
    if (request.isStored == null) return;
    requests.remove(request);
    steps.add('answer ${request.write.sequence}');
    final write = request.write;
    if (!request.isStored!) {
      screen.addAll(ledger.fail(write, 'refused'));
      return;
    }
    final row = request.row;
    final reply = ledger.succeed(
      write,
      returned: row == null ? null : (cell) => row[cell],
    );
    row?.forEach((cell, value) {
      if (reply.newestScopes.contains(cell.$1)) screen[cell] = value;
    });
    screen.addAll(reply.shown);
  }

  void _poll() {
    steps.add('poll');
    server.forEach((cell, value) {
      screen[cell] = ledger.rebase(cell, value);
    });
  }

  void _retryOrRevert() {
    final failed = [
      for (final cell in screen.keys)
        if (ledger[cell]?.failure case final write?) (cell, write),
    ];
    if (failed.isEmpty) return;
    final (cell, write) = failed[random.nextInt(failed.length)];
    if (random.nextBool()) {
      steps.add('retry ${write.sequence}');
      _send(ledger.retry(write)!);
    } else {
      steps.add('revert $cell');
      screen.addAll(ledger.revert(cell));
    }
  }
}
