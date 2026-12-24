// Saves that are under way while their row gets another key, against the same
// run with rows that had their keys from the start.

import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, int a, int b});

final _a = ItemField<_Row>(
  id: 'a',
  read: (row) => row.a,
  write: (row, value) => (id: row.id, a: value! as int, b: row.b),
);
final _b = ItemField<_Row>(
  id: 'b',
  read: (row) => row.b,
  write: (row, value) => (id: row.id, a: row.a, b: value! as int),
);

String _final(String key) => key.startsWith('tmp') ? key.substring(3) : key;

/// Rows whose saves are answered by naming their changes.
class _Side {
  _Side(this.isTemporary, {required this.renames, int maxEntries = 100}) {
    rows.addAll([
      (id: '1', a: 1, b: 10),
      (id: isTemporary ? 'tmp2' : '2', a: 2, b: 20),
      (id: isTemporary ? 'tmp3' : '3', a: 3, b: 30),
    ]);
    for (final row in rows.sourceItems) {
      stored[(_final(row.id), 'a')] = row.a;
      stored[(_final(row.id), 'b')] = row.b;
    }
    edits = CollectionEdits(rows, maxEntries: maxEntries, write: _save);
  }

  final bool isTemporary;

  /// Whether who saves gives the changes of a row its new key, or answers with
  /// those it was given.
  final bool renames;
  final rows = CollectionController<_Row>(keyOf: (row) => row.id);
  late final CollectionEdits<_Row> edits;
  final Map<(String, Object), Object?> stored = {};
  List<FieldChange<_Row>> underWay = [];

  /// The row that each change is really of, and which one it is in the order
  /// they were made.
  final idOf = Map<FieldChange<_Row>, String>.identity();
  final numberOf = Map<FieldChange<_Row>, int>.identity();

  /// The number of the last change of each cell that was stored. Those before
  /// it can still be answered, but show no more.
  final storedLast = <(String, Object), int>{};

  String keyOf(String id) =>
      isTemporary && rows.containsKey('tmp$id') ? 'tmp$id' : id;

  (String, Object) _cell(FieldChange<_Row> c) => (idOf[c]!, c.field.id);

  void _save(List<FieldChange<_Row>> changes) {
    for (final change in changes) {
      idOf[change] = _final(change.key);
      numberOf[change] = numberOf.length;
      // By cell, so that a place means the same save on both sides.
      final cell = '${_cell(change)}';
      final at = underWay.indexWhere(
        (other) => '${_cell(other)}'.compareTo(cell) > 0,
      );
      underWay.insert(at < 0 ? underWay.length : at, change);
      _show(_cell(change), change.field);
    }
  }

  void _show((String, Object) cell, ItemField<_Row> field) {
    final value = underWay
        .where((other) => _cell(other) == cell && _isNewer(other))
        .fold(stored[cell], (_, other) => other.value);
    if (!rows.containsKey(keyOf(cell.$1))) return;
    rows.update(keyOf(cell.$1), (row) => field.write(row, value));
  }

  bool _isNewer(FieldChange<_Row> change) =>
      numberOf[change]! > (storedLast[_cell(change)] ?? -1);

  void accept(int at) {
    final change = underWay.removeAt(at);
    if (_isNewer(change)) {
      stored[_cell(change)] = change.value;
      storedLast[_cell(change)] = numberOf[change]!;
    }
    _show(_cell(change), change.field);
    edits.settle([change], isStored: true);
  }

  void giveUp(int at) {
    final change = underWay.removeAt(at);
    _show(_cell(change), change.field);
    edits.settle([change], isStored: false);
  }

  void refuse(List<int> ats, {bool isFinal = false}) {
    final refused = [for (final at in ats) underWay[at]];
    edits.forget(
      refused,
      restore: () {
        for (final change in refused) {
          underWay.remove(change);
          _show(_cell(change), change.field);
        }
      },
      isFinal: isFinal,
    );
  }

  void rekey(String id) {
    if (!isTemporary || !rows.containsKey('tmp$id')) return;
    final row = rows['tmp$id']!;
    rows.rekey('tmp$id', (id: id, a: row.a, b: row.b));
    if (!renames) return;
    underWay = [
      for (final change in underWay)
        if (idOf[change] == id) _renamed(change, id) else change,
    ];
  }

  FieldChange<_Row> _renamed(FieldChange<_Row> change, String id) {
    final renamed = change.withKey(id);
    idOf[renamed] = id;
    numberOf[renamed] = numberOf[change]!;
    return renamed;
  }

  String get state => [
    for (final row in rows.sourceItems) '${_final(row.id)}:${row.a}/${row.b}',
    'dirty',
    ([
      for (final key in edits.dirtyKeys)
        '${_final(key)}${[...edits.dirtyFieldsOf(key)]..sort()}',
    ]..sort()).join(','),
    'undo ${edits.undoCount} redo ${edits.redoCount} is ${edits.isDirty}',
  ].join(' ');

  void dispose() {
    edits.dispose();
    rows.dispose();
  }
}

Future<String?> _run(
  int seed, {
  required bool renames,
  required bool customs,
  bool removes = false,
}) async {
  final random = Random(seed);
  final maxEntries = random.nextInt(4) == 0 ? 1 + random.nextInt(4) : 100;
  final sides = [
    _Side(false, renames: renames, maxEntries: maxEntries),
    _Side(true, renames: renames, maxEntries: maxEntries),
  ];
  final [a, b] = sides;
  final log = <String>[];
  Future<void> both(String name, dynamic Function(_Side side) act) async {
    log.add(name);
    for (final side in sides) {
      await act(side);
    }
  }

  var value = 100;
  final untold = <String>{'2', '3'};
  try {
    for (var i = 0; i < 5 + random.nextInt(14); i++) {
      switch (random.nextInt(
        removes
            ? 16
            : customs
            ? 15
            : 13,
      )) {
        case 0 || 1 || 2 || 3:
          final cells = [
            for (var n = random.nextInt(3); n >= 0; n--)
              ('${1 + random.nextInt(3)}', random.nextBool() ? _a : _b),
          ];
          final values = [
            for (final _ in cells)
              if (random.nextInt(3) == 0) random.nextInt(4) else ++value,
          ];
          final set = [
            for (final (i, (id, field)) in cells.indexed)
              '$id${field.id}=${values[i]}',
          ];
          await both(
            'set $set',
            (side) {
              side.edits.setFields([
                for (final (i, (id, field)) in cells.indexed)
                  FieldChange(side.keyOf(id), field, values[i]),
              ]);
            },
          );
        case 4 || 5:
          await both('undo', (side) => side.edits.undo());
        case 6:
          await both('redo', (side) => side.edits.redo());
        case 7 || 8 when a.underWay.isNotEmpty:
          final at = random.nextInt(a.underWay.length);
          await both('store $at', (side) => side.accept(at));
        case 9 when a.underWay.isNotEmpty:
          final ats = [
            for (var at = 0; at < a.underWay.length; at++)
              if (random.nextBool()) at,
          ];
          await both('refuse $ats', (side) => side.refuse(ats));
        case 10 when a.underWay.isNotEmpty:
          final at = random.nextInt(a.underWay.length);
          // Given up only under a newer one.
          final cell = a._cell(a.underWay[at]);
          if (!a.underWay.skip(at + 1).any((c) => a._cell(c) == cell)) continue;
          await both('give up $at', (side) => side.giveUp(at));
        case 11 || 12 when untold.isNotEmpty:
          final id = untold.elementAt(random.nextInt(untold.length));
          untold.remove(id);
          await both('key of $id', (side) => side.rekey(id));
        case 13:
          await both(
            'custom step',
            (side) => side.edits.record(undo: () {}, redo: () {}),
          );
        case 15 when random.nextInt(2) == 0:
          final id = '${1 + random.nextInt(3)}';
          await both('remove $id', (side) => side.edits.remove(side.keyOf(id)));
        // A change of a revert is known by its key only.
        case 14 when renames && random.nextInt(3) == 0:
          await both('revert', (side) => side.edits.revert());
        case _:
      }
      if (a.state != b.state) {
        return 'seed $seed: ${log.join('; ')}\n  right ${a.state}\n'
            '  got   ${b.state}';
      }
    }
  } on Object catch (error, stack) {
    return 'seed $seed: ${log.join('; ')}\n $error\n'
        '${'$stack'.split('\n').take(5).join('\n')}';
  } finally {
    a.dispose();
    b.dispose();
  }
  return null;
}

void main() {
  for (final renames in [true, false]) {
    for (final customs in [false, true]) {
      test('saves go on as with the right key, renames: $renames, '
          'customs: $customs', () async {
        final bad = <String>[];
        var runs = 0;
        for (final seed in fuzzSeeds(800)) {
          runs++;
          if (await _run(seed, renames: renames, customs: customs)
              case final fault?) {
            bad.add(fault);
          }
        }
        bad.sort((a, b) => a.length.compareTo(b.length));
        expect(
          bad.length,
          0,
          reason: 'of $runs\n${bad.take(3).join('\n\n')}',
        );
      });
    }
  }

  test('also when rows are removed and put back', () async {
    final bad = <String>[];
    for (final seed in fuzzSeeds(800)) {
      if (await _run(seed, renames: true, customs: true, removes: true)
          case final fault?) {
        bad.add(fault);
      }
    }
    bad.sort((a, b) => a.length.compareTo(b.length));
    expect(bad.length, 0, reason: bad.take(3).join('\n\n'));
  });

  test('a refused edit of a new row leaves no step after a custom step and '
      'the new key', () async {
    final side = _Side(true, renames: true);
    addTearDown(side.dispose);
    side.edits
      ..setFields([FieldChange('tmp2', _a, 9)])
      ..record(undo: () {}, redo: () {});
    side
      ..rekey('2')
      ..refuse([0]);
    expect(side.rows['2']!.a, 2);
    expect(side.edits.isDirtyAt('2', 'a'), isFalse);
    expect(side.edits.undoCount, 1);
  });
}
