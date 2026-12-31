// The things that a ledger has records of can get other names while writes of
// them are under way (`OptimisticLedger.rename`).
import 'dart:math';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

import '../_fuzz/fuzz_seeds.dart';

typedef _Cell = (String row, String column);
typedef _Ledger = OptimisticLedger<_Cell, int>;
typedef _Write = OptimisticWrite<_Cell, int>;

_Ledger _make() => OptimisticLedger(scopeOf: (cell) => cell.$1);

void main() {
  test('the replies to writes from before count for the new names', () {
    final ledger = _make();
    final first = ledger.begin({('a', 'x'): 1}, before: {('a', 'x'): 0});
    final second = ledger.begin({('b', 'x'): 2}, before: {('b', 'x'): 0});
    ledger.rename((cell) => (cell.$1 == 'a' ? 'b' : 'a', cell.$2));

    expect(first.values, {('b', 'x'): 1});
    expect(first.scopes, ['b']);
    expect(ledger.fail(first, 'no'), {('b', 'x'): 0});
    expect(ledger[('b', 'x')]!.failure, first);
    expect(ledger.succeed(second).shown, {('a', 'x'): 2});
    expect(ledger[('a', 'x')], isNull);
  });

  test('of two things with one name now the first goes on', () {
    final ledger = _make();
    final first = ledger.begin({('a', 'x'): 1}, before: {('a', 'x'): 0});
    final second = ledger.begin({('b', 'x'): 2}, before: {('b', 'x'): 0});
    ledger.rename((cell) => ('c', cell.$2));
    expect(ledger[('c', 'x')]!.shown, 1);
    expect(ledger.fail(second, 'no'), isEmpty);
    expect(ledger.fail(first, 'no'), {('c', 'x'): 0});
  });

  test('of two in one write the first goes on with its value', () {
    final ledger = _make();
    final write = ledger.begin(
      {('a', 'x'): 1, ('b', 'x'): 2},
      before: {('a', 'x'): 0, ('b', 'x'): 0},
    );
    ledger.rename((cell) => ('c', cell.$2));
    expect(ledger[('c', 'x')]!.shown, 1);
    expect(ledger.succeed(write).shown, {('c', 'x'): 1});
    expect(ledger.isEmpty, isTrue);
  });

  for (final rows in [
    ['a', 'b'],
    ['b', 'a'],
  ]) {
    test('one that gets the name of a removed one goes on: $rows', () {
      final ledger = _make();
      final value = {'a': 1, 'b': 2};
      final write = ledger.begin(
        {for (final row in rows) (row, 'x'): value[row]!},
        before: {for (final row in rows) (row, 'x'): 0},
      );
      ledger
        ..removeScope('b')
        ..rename((cell) => ('b', cell.$2));
      expect(ledger[('b', 'x')]!.shown, 1);
      expect(ledger.keysOf(write), [('b', 'x')]);
      expect(ledger.succeed(write).shown, {('b', 'x'): 1});
      expect(ledger.isEmpty, isTrue);
    });
  }

  test('one that gets the name of another in the ledger ends', () {
    final ledger = _make();
    final write = ledger.begin(
      {('a', 'x'): 1, ('b', 'x'): 2},
      before: {('a', 'x'): 0, ('b', 'x'): 0},
    );
    final other = ledger.begin({('c', 'y'): 3}, before: {('c', 'y'): 0});
    ledger.rename(
      (cell) => (cell.$1 == 'a' ? 'c' : cell.$1, cell.$2),
      scopes: [
        'a',
      ],
    );
    expect(write.values, {('b', 'x'): 2});
    expect(ledger.succeed(write).shown, {('b', 'x'): 2});
    expect(ledger.succeed(other).shown, {('c', 'y'): 3});
    expect(ledger.isEmpty, isTrue);
  });

  test('a rename of some asks for the keys of these and their writes', () {
    final ledger = _make();
    for (var i = 0; i < 100; i++) {
      ledger.begin({('$i', 'x'): 1}, before: {('$i', 'x'): 0});
    }
    final asked = <_Cell>{};
    ledger.rename((cell) {
      asked.add(cell);
      return ('new', cell.$2);
    }, scopes: ['7']);
    expect(asked, {('7', 'x')});
    expect(ledger[('new', 'x')]!.shown, 1);
    expect(ledger[('7', 'x')], isNull);
  });

  test('nothing changes when a new name cannot be told', () {
    final ledger = _make();
    final write = ledger.begin(
      {('a', 'x'): 1, ('b', 'x'): 2},
      before: {('a', 'x'): 0, ('b', 'x'): 0},
    );
    expect(
      () => ledger.rename(
        (cell) => cell.$1 == 'b' ? throw StateError('no name') : ('c', 'x'),
      ),
      throwsStateError,
    );
    expect(ledger.fail(write, 'no'), {('a', 'x'): 0, ('b', 'x'): 0});
  });

  test('of scopes that become one, the first that began goes on', () {
    OptimisticLedger<(String, String), int> make() =>
        OptimisticLedger(scopeOf: (cell) => cell.$1)
          ..begin({('a', 'x'): 1}, before: {('a', 'x'): 0})
          ..begin({('b', 'x'): 2}, before: {('b', 'x'): 0});
    final named = make()..rename((cell) => ('c', cell.$2), scopes: ['b', 'a']);
    expect(named[('c', 'x')]!.shown, 1);

    final renamedBefore = make()
      ..rename((c) => (c.$1 == 'a' ? 'd' : c.$1, c.$2), scopes: ['a'])
      ..rename((cell) => ('c', cell.$2));
    expect(renamedBefore[('c', 'x')]!.shown, 1);
  });

  test('random writes end as they do when the names stay', () {
    fuzzSeeds(300).forEach(_run);
  });
}

void _run(int seed) {
  final random = Random(seed);
  final (same, other) = (_make(), _make());
  var names = {for (final row in _rows) row: row};
  _Cell named(_Cell cell) => (names[cell.$1]!, cell.$2);
  Map<_Cell, int> renamed(Map<_Cell, int> values) => {
    for (final MapEntry(:key, :value) in values.entries) named(key): value,
  };
  final writes = <(_Write, _Write)>[];
  final reads = <(OptimisticRead, OptimisticRead)>[];
  T pick<T>(List<T> of) => of[random.nextInt(of.length)];

  for (var step = 1; step < 30; step++) {
    final reason = 'seed $seed, step $step';
    final cell = (pick(_rows), pick(_columns));
    void both(Map<_Cell, int> a, Map<_Cell, int> b) =>
        expect(b, renamed(a), reason: reason);
    switch (random.nextInt(10)) {
      case 0 || 1 || 2:
        final values = {
          cell: step,
          (pick(_rows), pick(_columns)): step * 100,
        };
        final before = {for (final key in values.keys) key: -step};
        final keeps = random.nextBool();
        writes.add((
          same.begin(values, before: before, keepsFailure: keeps),
          other.begin(
            renamed(values),
            before: renamed(before),
            keepsFailure: keeps,
          ),
        ));
      case 3 || 4:
        final row = [..._rows]..shuffle(random);
        final next = {for (final (i, name) in _rows.indexed) name: row[i]};
        final back = {
          for (final MapEntry(:key, :value) in names.entries) value: key,
        };
        other.rename(
          (cell) => (next[back[cell.$1]]!, cell.$2),
          scopes: random.nextBool()
              ? null
              : [
                  for (final row in _rows)
                    if (names[row] != next[row]) names[row],
                ],
        );
        names = next;
      case 5 when writes.isNotEmpty:
        final (a, b) = pick(writes);
        final isOpen = random.nextBool();
        random.nextBool()
            ? both(
                same.fail(a, 'no', isOpen: isOpen),
                other.fail(b, 'no', isOpen: isOpen),
              )
            : both(
                same.abandon(a, isOpen: isOpen),
                other.abandon(b, isOpen: isOpen),
              );
      case 6 when writes.isNotEmpty:
        final (a, b) = pick(writes);
        final row = pick(_rows);
        final isReturned = random.nextBool();
        final replyA = same.succeed(
          a,
          returned: {if (isReturned) row: (_) => step},
        );
        final replyB = other.succeed(
          b,
          returned: {if (isReturned) names[row]: (_) => step},
        );
        both(replyA.shown, replyB.shown);
        expect(
          replyB.newestScopes,
          {for (final scope in replyA.newestScopes) names[scope]},
          reason: reason,
        );
      case 7:
        if (reads.isNotEmpty && random.nextBool()) {
          final (a, b) = reads.removeAt(random.nextInt(reads.length));
          expect(
            other.rebase(named(cell), step, from: b),
            same.rebase(cell, step, from: a),
            reason: reason,
          );
          same.endRead(a);
          other.endRead(b);
        } else {
          reads.add((same.startRead(), other.startRead()));
        }
      case 8:
        same.removeScope(cell.$1);
        other.removeScope(names[cell.$1]);
      default:
        both(same.revert(cell), other.revert(named(cell)));
    }
    List<Object?> known(_Ledger ledger, _Cell cell) => switch (ledger[cell]) {
      final record? => [
        record.confirmed,
        record.shown,
        record.shownBy,
        record.isPending,
        record.failure?.sequence,
      ],
      null => const [],
    };
    for (final row in _rows) {
      for (final column in _columns) {
        expect(
          known(other, named((row, column))),
          known(same, (row, column)),
          reason: reason,
        );
      }
    }
    for (final (a, b) in writes) {
      expect(
        {for (final cell in other.keysOf(b)) cell},
        {for (final cell in same.keysOf(a)) named(cell)},
        reason: reason,
      );
    }
  }
}

const _rows = ['a', 'b', 'c'];
const _columns = ['x', 'y'];
