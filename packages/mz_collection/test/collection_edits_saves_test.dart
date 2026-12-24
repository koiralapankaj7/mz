import 'dart:async';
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

extension on _Row {
  int valueOf(Object field) => field == 'a' ? a : b;
}

/// Rows whose edits are saved: a cell shows its newest value that is on its
/// way, else the one that was stored last.
class _Saves {
  _Saves({int maxEntries = 100}) {
    rows.addAll([for (var i = 0; i < 3; i++) (id: '$i', a: i, b: 10 * i)]);
    _possible.addAll([
      for (final row in rows.sourceItems)
        for (final field in [_a, _b]) ((row.id, field.id), field.read(row)),
    ]);
    edits = CollectionEdits(rows, maxEntries: maxEntries, write: _save);
    addTearDown(() {
      edits.dispose();
      rows.dispose();
    });
  }

  final rows = CollectionController<_Row>(keyOf: (row) => row.id);
  late final CollectionEdits<_Row> edits;
  final underWay = <FieldChange<_Row>>[];

  /// The ones that were sent and given up. The server can still store them.
  final givenUp = <FieldChange<_Row>>[];
  final stored = <(String, Object), Object?>{};

  /// The values that the server was asked to store and always refused.
  final _onlyRefused = <((String, Object), Object?)>{};

  /// The others: those that were there, and those that were entered and given
  /// up before they were sent.
  final _possible = <((String, Object), Object?)>{};
  final _entered = <FieldChange<_Row>>{};
  bool _isEntering = false;
  final calls = <String>[];

  /// Whether the next call is refused before it returns.
  bool refusesAtOnce = false;

  /// The values that no row can hold. They are refused before a row shows them.
  final impossible = <Object?>{};

  static (String, Object) _cell(FieldChange<_Row> change) =>
      (change.key, change.field.id);

  void _save(List<FieldChange<_Row>> all) {
    final changes = <FieldChange<_Row>>[];
    final refused = <FieldChange<_Row>>[];
    for (final change in all) {
      (impossible.contains(change.value) ? refused : changes).add(change);
    }
    if (refused.isNotEmpty) {
      edits.forget(refused, restore: () {}, isFinal: true);
    }
    if (changes.isEmpty) return;
    if (_isEntering) _entered.addAll(changes);
    calls.add(
      [for (final c in changes) '${c.key}${c.field.id}=${c.value}'].join(' '),
    );
    for (final change in changes) {
      stored.putIfAbsent(
        _cell(change),
        () => change.field.read(rows[change.key]!),
      );
      underWay.add(change);
      _show(change);
    }
    if (refusesAtOnce) refuse(changes);
  }

  void _show(FieldChange<_Row> change) {
    final value = underWay
        .where((other) => _cell(other) == _cell(change))
        .fold(stored[_cell(change)], (_, other) => other.value);
    rows.update(change.key, (row) => change.field.write(row, value));
  }

  void accept([List<FieldChange<_Row>>? changes]) {
    for (final change in changes ?? [...underWay]) {
      _store(change);
      underWay.remove(change);
      edits.settle([change], isStored: true);
    }
  }

  void _store(FieldChange<_Row> change) {
    stored[_cell(change)] = change.value;
    _possible.add((_cell(change), change.value));
  }

  void _refused(FieldChange<_Row> change) =>
      _onlyRefused.add((_cell(change), change.value));

  void refuse([List<FieldChange<_Row>>? changes, bool isFinal = false]) {
    final refused = changes ?? [...underWay]
      ..forEach(_refused);
    edits.forget(
      refused,
      restore: () {
        for (final change in refused) {
          underWay.remove(change);
          _show(change);
        }
      },
      isFinal: isFinal,
    );
  }

  List<FieldChange<_Row>> _olderThan(FieldChange<_Row> change) => [
    for (final other in underWay.take(underWay.indexOf(change)))
      if (_cell(other) == _cell(change)) other,
  ];

  /// Refuses [change] and the older ones of its cell.
  void refuseWithOlder(FieldChange<_Row> change) =>
      refuse([..._olderThan(change), change]);

  /// Gives up the ones of the cell of [change] that are older.
  void giveUpOlder(FieldChange<_Row> change, {bool isSent = false}) {
    for (final other in _olderThan(change)) {
      underWay.remove(other);
      if (isSent) {
        givenUp.add(other);
      } else if (_entered.contains(other)) {
        _possible.add((_cell(other), other.value));
      }
      edits.settle([other], isStored: false, isOpen: isSent);
    }
  }

  void answerGivenUp(FieldChange<_Row> change, {required bool isStored}) {
    givenUp.remove(change);
    if (!isStored) {
      _refused(change);
      return edits.forget([change], restore: () {});
    }
    _store(change);
    _show(change);
    edits.settle([change], isStored: true);
  }

  void set(String key, ItemField<_Row> field, int value) =>
      enter([FieldChange(key, field, value)]);

  void enter(List<FieldChange<_Row>> changes) {
    _isEntering = true;
    edits.setFields(changes);
    _isEntering = false;
  }

  /// The cells that show a value which was only ever refused.
  Iterable<Object?> get refusedShown => _onlyRefused
      .difference(_possible)
      .where((it) => rows[it.$1.$1]!.valueOf(it.$1.$2) == it.$2);

  List<_Row> get values => rows.sourceItems.toList();
}

void main() {
  test('changes made together are one step and one write', () async {
    final saves = _Saves();
    final before = saves.values;
    var told = 0;
    saves.rows.addListener(() => told++);
    expect(
      saves.edits.setFields([
        FieldChange('0', _a, 5),
        FieldChange('1', _a, 1), // Has it already.
        FieldChange('9', _a, 5), // Not there.
        FieldChange('2', _b, 7),
        FieldChange('2', _b, 8), // The last one counts.
      ]),
      isTrue,
    );
    expect(saves.calls, ['0a=5 2b=8']);
    expect(told, 1);
    expect(saves.edits.undoCount, 1);
    expect(saves.edits.nextStepFields(), ['a', 'b']);
    expect(saves.edits.dirtyKeys, {'0', '2'});

    await saves.edits.undo();
    expect(saves.calls.last, '2b=20 0a=0');
    expect(saves.values, before);
    expect(saves.edits.isDirty, isFalse);
    expect(saves.edits.setFields([FieldChange('0', _a, 0)]), isFalse);
  });

  test('without a function that writes, each row is updated once', () {
    var writes = 0;
    final rows = CollectionController<_Row>(
      keyOf: (row) => row.id,
      revisionOf: (row) => ++writes,
    )..addAll([(id: '0', a: 0, b: 0), (id: '1', a: 0, b: 0)]);
    addTearDown(rows.dispose);
    final edits = CollectionEdits(rows);
    addTearDown(edits.dispose);
    final updated = <String>[];
    rows.addListener(() {
      for (final change in rows.changes) {
        updated.add('$change');
      }
    });
    edits.setFields([
      FieldChange('0', _a, 1),
      FieldChange('1', _a, 1),
      FieldChange('0', _b, 1),
      FieldChange('1', _b, 1),
    ]);
    expect(
      [...rows.sourceItems],
      [(id: '0', a: 1, b: 1), (id: '1', a: 1, b: 1)],
    );
    expect(updated, hasLength(2));
  });

  test('a callback that throws leaves every row as it was', () {
    final rows = CollectionController<List<int>>(keyOf: (row) => '${row[0]}')
      ..addAll([
        [0, 1, 1],
        [1, 1, 1],
      ]);
    addTearDown(rows.dispose);
    final edits = CollectionEdits(rows);
    addTearDown(edits.dispose);
    // Items that are changed in place.
    ItemField<List<int>> field(int index) => ItemField(
      id: index,
      read: (row) => row[index],
      write: (row, value) => row..[index] = value! as int,
    );
    expect(
      () => edits.setFields([
        FieldChange('0', field(1), 5),
        FieldChange('1', field(1), 5),
        FieldChange('1', field(2), 'no number'),
      ]),
      throwsA(isA<TypeError>()),
    );
    expect(
      [...rows.sourceItems],
      [
        [0, 1, 1],
        [1, 1, 1],
      ],
    );
    expect(edits.canUndo, isFalse);
    expect(edits.isDirty, isFalse);
  });

  test('a refused edit is no step, and the next one of the cell starts from '
      'the value before it', () async {
    final saves = _Saves()..set('0', _a, 5);
    final first = [...saves.underWay];
    saves
      ..set('0', _a, 6)
      ..refuse(first);
    expect(saves.rows['0']!.a, 6);
    expect(saves.edits.undoCount, 1);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.isDirty, isFalse);
  });

  test('a refused edit back to the value from before leaves nothing', () {
    final saves = _Saves()..set('0', _a, 5);
    final first = [...saves.underWay];
    saves
      ..set('0', _a, 0)
      ..refuse(first);
    expect(saves.edits.canUndo, isFalse);
    expect(saves.edits.isDirty, isFalse);
  });

  test('values refused one after the other leave no step when they are taken '
      'back together', () async {
    final saves = _Saves()
      ..set('0', _b, 7)
      ..accept()
      ..edits.setFields([FieldChange('0', _a, 5), FieldChange('1', _a, 5)])
      ..set('0', _a, 6)
      ..set('0', _a, 7);
    saves.refuseWithOlder(saves.underWay.last);
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.undoCount, 2);
    await saves.edits.undo();
    expect(saves.calls.last, '1a=1');
    await saves.edits.undo();
    expect(saves.calls.last, '0b=0');
    expect(saves.edits.isDirty, isFalse);
  });

  test('a stored edit stays a step when the ones after it are refused', () {
    final saves = _Saves()
      ..set('0', _a, 5)
      ..accept()
      ..set('0', _a, 6)
      ..set('0', _a, 7);
    saves.refuseWithOlder(saves.underWay.last);
    expect(saves.rows['0']!.a, 5);
    expect(saves.edits.undoCount, 1);
  });

  test('an edit of the row that was there before stays a step', () async {
    final saves = _Saves()
      ..set('0', _a, 5)
      ..accept();
    final edits = saves.edits..remove('0');
    saves.stored.clear();
    edits.add((id: '0', a: 0, b: 0));
    saves
      ..set('0', _a, 6)
      ..refuse();
    expect(edits.undoCount, 3);
    await edits.undo();
    await edits.undo();
    expect(saves.rows['0']!.a, 5);
    await edits.undo();
    expect(saves.rows['0']!.a, 0);
  });

  test('part of a refused edit leaves the step', () async {
    final saves = _Saves()
      ..edits.setFields([FieldChange('0', _a, 5), FieldChange('1', _a, 5)]);
    saves.refuse([saves.underWay.first]);
    expect(saves.edits.dirtyKeys, {'1'});
    await saves.edits.undo();
    expect(saves.calls.last, '1a=1');
    expect(saves.edits.canUndo, isFalse);
  });

  for (final atOnce in [false, true]) {
    final when = atOnce ? 'at once' : 'later';

    test('a refused undo or redo can be done again ($when)', () async {
      final saves = _Saves()..set('0', _a, 5);
      saves.accept();
      Future<void> refused(Future<void> Function() move) async {
        saves.refusesAtOnce = atOnce;
        await move();
        saves.refusesAtOnce = false;
        if (!atOnce) saves.refuse();
      }

      await refused(saves.edits.undo);
      expect(saves.rows['0']!.a, 5);
      expect(saves.edits.isDirty, isTrue);
      expect((saves.edits.undoCount, saves.edits.redoCount), (1, 0));
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);

      await refused(saves.edits.redo);
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
      expect((saves.edits.undoCount, saves.edits.redoCount), (0, 1));
      await saves.edits.redo();
      saves.accept();
      expect(saves.rows['0']!.a, 5);
    });
  }

  test('an undo that can never be made is given up: the next one goes back '
      'to the value before both steps', () async {
    final saves = _Saves()
      ..set('0', _a, 5)
      ..edits.setFields([FieldChange('0', _a, 6), FieldChange('1', _a, 6)])
      ..accept();
    await saves.edits.undo();
    saves
      ..refuse([saves.underWay.last], true)
      ..accept();
    expect((saves.rows['0']!.a, saves.rows['1']!.a), (6, 1));
    expect((saves.edits.undoCount, saves.edits.redoCount), (1, 1));
    expect(saves.edits.dirtyKeys, {'0'});

    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.isDirty, isFalse);
    await saves.edits.redo();
    expect((saves.rows['0']!.a, saves.rows['1']!.a), (6, 1));
    await saves.edits.redo();
    expect((saves.rows['0']!.a, saves.rows['1']!.a), (6, 6));
    expect(saves.edits.canRedo, isFalse);
  });

  test('a redo that can never be made is given up: the next one starts from '
      'the value that is there', () async {
    final saves = _Saves()
      ..set('0', _a, 5)
      ..set('0', _a, 6)
      ..accept();
    await saves.edits.undo();
    await saves.edits.undo();
    saves.accept();
    await saves.edits.redo();
    saves.refuse(null, true);
    expect(saves.rows['0']!.a, 0);
    expect((saves.edits.undoCount, saves.edits.redoCount), (0, 1));
    await saves.edits.redo();
    expect(saves.rows['0']!.a, 6);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.isDirty, isFalse);
  });

  group('a row that cannot take a value back keeps the one it has,', () {
    test('and is dirty after the undo', () async {
      final saves = _Saves()
        ..edits.setFields([FieldChange('0', _a, 5), FieldChange('0', _b, 5)])
        ..accept()
        ..impossible.add(0);
      await saves.edits.undo();
      expect(saves.rows['0'], (id: '0', a: 5, b: 5));
      expect(saves.edits.dirtyFieldsOf('0'), {'a', 'b'});
      expect((saves.edits.canUndo, saves.edits.canRedo), (false, false));
    });

    test('while the rest of the step is undone', () async {
      final saves = _Saves()
        ..edits.setFields([FieldChange('0', _a, 5), FieldChange('1', _a, 5)])
        ..accept()
        ..impossible.add(0);
      await saves.edits.undo();
      expect((saves.rows['0']!.a, saves.rows['1']!.a), (5, 1));
      expect(saves.edits.dirtyKeys, {'0'});
      await saves.edits.redo();
      expect((saves.rows['0']!.a, saves.rows['1']!.a), (5, 5));
    });

    test('and is dirty after the revert', () async {
      final saves = _Saves()
        ..edits.setFields([FieldChange('0', _a, 5), FieldChange('1', _a, 5)])
        ..accept()
        ..impossible.add(0);
      await saves.edits.revert();
      expect((saves.rows['0']!.a, saves.rows['1']!.a), (5, 1));
      expect(saves.edits.dirtyKeys, {'0'});
      saves.impossible.clear();
      await saves.edits.revert();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
    });

    test('so that the edit before it in the same step made that one', () async {
      final saves = _Saves()..set('0', _a, 4);
      final edits = saves.edits
        ..transaction(() {
          saves.set('0', _a, 5);
          saves.edits.add((id: 'new', a: 1, b: 1));
          saves.set('0', _a, 6);
        });
      saves.impossible.add(5);
      await edits.undo();
      expect(saves.rows['0']!.a, 4);
      saves.impossible.clear();
      await edits.undo();
      expect(saves.rows['0']!.a, 0);
      await edits.redo();
      expect(saves.rows['0']!.a, 4);
      await edits.redo();
      expect(saves.rows['0']!.a, 6);
      expect(saves.rows.containsKey('new'), isTrue);
    });

    test('and an edit of the row that was there before made its own', () async {
      final saves = _Saves()..set('0', _a, 5);
      final edits = saves.edits
        ..remove('0')
        ..add((id: '0', a: 9, b: 0));
      saves
        ..set('0', _a, 6)
        ..impossible.add(9);
      await edits.undo();
      expect(saves.rows['0']!.a, 6);
      await edits.undo();
      await edits.undo();
      expect(saves.rows['0']!.a, 5);
      await edits.undo();
      expect(saves.rows['0']!.a, 0);
      await edits.redo();
      expect(saves.rows['0']!.a, 5);
    });
  });

  test('what was refused of an undo can be undone next', () async {
    final saves = _Saves()
      ..edits.setFields([
        for (final key in ['0', '1', '2']) FieldChange(key, _a, 5),
      ])
      ..accept();
    await saves.edits.undo();
    final [third, second, _] = saves.underWay;
    saves
      ..refuse([third, second])
      ..accept();
    expect(saves.edits.dirtyKeys, {'1', '2'});
    expect((saves.edits.undoCount, saves.edits.redoCount), (1, 1));
    await saves.edits.undo();
    expect({...saves.calls.last.split(' ')}, {'1a=1', '2a=2'});
    expect(saves.edits.isDirty, isFalse);
  });

  test('revert writes the accepted values once', () async {
    final saves = _Saves()..set('0', _a, 5);
    saves.edits.accept();
    saves
      ..set('0', _a, 6)
      ..set('1', _b, 6)
      ..set('0', _a, 7)
      ..accept()
      ..calls.clear();
    await saves.edits.revert();
    expect(saves.calls, ['0a=5 1b=10']);
    expect(saves.edits.isDirty, isFalse);
    saves.refuse();
    expect(saves.edits.dirtyKeys, {'0', '1'});
    await saves.edits.revert();
    expect(saves.rows['0']!.a, 5);
  });

  test('after any edits and refusals, what is dirty is what differs, and '
      'revert goes back to the accepted values', () async {
    for (final seed in fuzzSeeds(3000)) {
      final random = Random(seed);
      final saves = _Saves(maxEntries: 1 + random.nextInt(8));
      final edits = saves.edits;
      var accepted = saves.values;
      Object? dirty() => {
        for (final row in accepted)
          for (final field in [_a, _b])
            if (field.read(row) != field.read(saves.rows[row.id]!))
              (row.id, field.id),
      };
      for (var i = 0; i < 30; i++) {
        switch (random.nextInt(10)) {
          case 0 || 1 || 2:
            edits.setFields([
              for (var n = random.nextInt(4); n >= 0; n--)
                FieldChange(
                  '${random.nextInt(3)}',
                  random.nextBool() ? _a : _b,
                  random.nextInt(4),
                ),
            ]);
          case 3 || 4:
            await edits.undo();
          case 5:
            await edits.redo();
          case 6 when saves.underWay.isNotEmpty:
            saves.accept([...saves.underWay.where((_) => random.nextBool())]);
          case 7 when saves.underWay.isNotEmpty:
            saves.refuse([
              ...saves.underWay.where((_) => random.nextBool()),
            ], random.nextBool());
          case 8 when saves.underWay.isNotEmpty:
            saves.refuseWithOlder(
              saves.underWay[random.nextInt(saves.underWay.length)],
            );
          case 9 when random.nextInt(4) == 0:
            edits.accept();
            accepted = saves.values;
          case _:
        }
        expect(
          {
            for (final key in edits.dirtyKeys)
              for (final field in edits.dirtyFieldsOf(key)) (key, field),
          },
          dirty(),
          reason: 'seed $seed, action $i',
        );
      }
      await edits.revert();
      expect(saves.values, accepted, reason: 'seed $seed');
      expect(edits.isDirty, isFalse);
    }
  });

  test(
    'undoing every step goes back to the start, whatever was refused',
    () async {
      for (final seed in fuzzSeeds(3000)) {
        final random = Random(seed);
        final saves = _Saves();
        final edits = saves.edits;
        final start = saves.values;
        for (var i = 0; i < 30; i++) {
          switch (random.nextInt(6)) {
            case 0 || 1 || 2:
              edits.setFields([
                for (var n = random.nextInt(4); n >= 0; n--)
                  FieldChange(
                    '${random.nextInt(3)}',
                    random.nextBool() ? _a : _b,
                    random.nextInt(4),
                  ),
              ]);
            case 3 || 4:
              await edits.undo();
            case 5:
              await edits.redo();
          }
          // Some of the cells, and then the others, before the next step.
          saves
            ..refuse([...saves.underWay.where((_) => random.nextInt(3) == 0)])
            ..accept();
        }
        final end = saves.values;
        var steps = 0;
        for (; edits.canUndo; steps++) {
          await edits.undo();
          saves.accept();
        }
        expect(saves.values, start, reason: 'seed $seed');
        for (; steps > 0; steps--) {
          await edits.redo();
          saves.accept();
        }
        expect(saves.values, end, reason: 'seed $seed');
      }
    },
  );

  test('undo brings no value back from before the last stored one', () async {
    final saves = _Saves()..set('0', _a, 1);
    final edits = saves.edits;
    await edits.undo();
    saves.set('0', _a, 2);
    final [first, undone, second] = [...saves.underWay];
    saves
      ..accept([first])
      ..set('0', _a, 0);
    final third = saves.underWay.last;
    await edits.undo();
    await edits.redo();
    saves
      ..refuse([undone])
      ..refuse([second])
      ..set('0', _a, 3)
      ..accept([third])
      ..refuse();
    expect(saves.rows['0']!.a, 0);
    while (edits.canUndo) {
      final before = saves.rows['0']!.a;
      await edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, isNot(before));
    }
    expect(saves.rows['0']!.a, 0);
  });

  for (final isStoredFirst in [false, true]) {
    test('a refused edit is a step when an undo stored its value, told of '
        '${isStoredFirst ? 'after' : 'before'} the edit on it', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..set('0', _a, 2);
      await saves.edits.undo();
      final [first, second, undone] = [...saves.underWay];
      if (isStoredFirst) saves.accept([second]);
      saves.refuse([first]);
      if (!isStoredFirst) saves.accept([second]);
      saves.accept([undone]);
      expect(saves.rows['0']!.a, 1);
      expect(saves.edits.undoCount, 1);
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
    });
  }

  for (final isNewerStored in [false, true]) {
    test('an edit that was given up is no step once it is refused '
        '${isNewerStored ? 'after' : 'before'} the one on it is stored', () {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..set('0', _a, 2);
      final [first, second] = [...saves.underWay];
      saves.giveUpOlder(second, isSent: true);
      if (isNewerStored) saves.accept([second]);
      expect(saves.edits.undoCount, 2, reason: 'it can still be stored');
      saves.answerGivenUp(first, isStored: false);
      if (!isNewerStored) saves.accept([second]);
      expect(saves.edits.undoCount, 1);
      unawaited(saves.edits.undo());
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
    });
  }

  for (final isSent in [false, true]) {
    test('a refused edit is a step as long as an undo that was given up can '
        'store its value, sent: $isSent', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..set('0', _a, 2);
      final [first, second] = [...saves.underWay];
      saves.giveUpOlder(second, isSent: true);
      await saves.edits.undo();
      saves.giveUpOlder(saves.underWay.last, isSent: true);
      final undone = saves.underWay.single;
      saves.set('0', _a, 3);
      saves
        ..giveUpOlder(saves.underWay.last, isSent: isSent)
        ..answerGivenUp(first, isStored: false);
      expect(saves.edits.undoCount, isSent ? 2 : 1);
      if (isSent) saves.answerGivenUp(undone, isStored: true);
      saves.refuse();
      expect(saves.rows['0']!.a, isSent ? 1 : 0);
      expect(saves.edits.undoCount, isSent ? 1 : 0);
      expect(saves.edits.isDirty, isSent);
    });
  }

  test('a value entered twice is a step when only the second time stored '
      'it', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..set('0', _a, 2)
      ..set('0', _a, 1);
    final [first, second, third] = [...saves.underWay];
    saves
      ..giveUpOlder(third, isSent: true)
      ..accept([third])
      ..answerGivenUp(second, isStored: false)
      ..answerGivenUp(first, isStored: false);
    expect(saves.edits.undoCount, 1);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.isDirty, isFalse);
  });

  test('an edit that was taken back is no step when it is stored before '
      'the one that lies on it now', () {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..set('0', _a, 2);
    final [first, second] = [...saves.underWay];
    saves
      ..giveUpOlder(second, isSent: true)
      ..refuse([second])
      ..set('0', _a, 3)
      ..accept();
    // The server had it before the last one, which it answered first.
    saves.givenUp.remove(first);
    saves.edits.settle([first], isStored: true);
    expect(saves.rows['0']!.a, 3);
    expect(saves.edits.undoCount, 1);
    expect(saves.edits.isDirtyAt('0', 'a'), isTrue);
  });

  test('an edit that was given up is a step again when it is stored after '
      'all', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..set('0', _a, 2);
    final [first, second] = [...saves.underWay];
    saves
      ..giveUpOlder(second, isSent: true)
      ..refuse([second]);
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.canUndo, isFalse);
    expect(saves.edits.isDirty, isFalse);

    saves.answerGivenUp(first, isStored: true);
    expect(saves.rows['0']!.a, 1);
    expect(saves.edits.undoCount, 1);
    expect(saves.edits.isDirty, isTrue);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.isDirty, isFalse);
  });

  test('an edit that was refused is a step again when it is stored after the '
      'older one', () async {
    final saves = _Saves();
    final edits = saves.edits;
    saves
      ..set('0', _a, 1)
      ..set('0', _a, 2);
    final [older, newer] = [...saves.underWay];
    saves
      ..refuse([newer])
      ..accept([older])
      ..answerGivenUp(newer, isStored: true);
    expect(saves.rows['0']!.a, 2);
    await edits.undo();
    expect(saves.rows['0']!.a, 1);
    await edits.undo();
    expect(saves.rows['0']!.a, 0);
    expect(edits.canUndo, isFalse);
  });

  for (final isOpen in [false, true]) {
    test('values that were ${isOpen ? 'given up and ' : ''}refused are not '
        'held', () async {
      final values = ItemField<({String id, Object value})>(
        id: 'value',
        read: (row) => row.value,
        write: (row, value) => (id: row.id, value: value!),
      );
      final rows = CollectionController<({String id, Object value})>(
        keyOf: (row) => row.id,
      )..add((id: '0', value: 0));
      late FieldChange<({String id, Object value})> sent;
      final edits = CollectionEdits(
        rows,
        write: (changes) {
          sent = changes.single;
          rows.update('0', (row) => values.write(row, sent.value));
        },
      );
      addTearDown(() {
        edits.dispose();
        rows.dispose();
      });
      final entered = <WeakReference<Object>>[];
      void enter() {
        for (var i = 0; i < 100; i++) {
          final value = List.filled(1000, i);
          entered.add(WeakReference(value));
          edits.setFields([FieldChange('0', values, value)]);
          final change = sent;
          if (isOpen) edits.settle([change], isStored: false, isOpen: true);
          edits.forget(
            [change],
            restore: () => rows.update('0', (row) => values.write(row, 0)),
          );
        }
      }

      enter();
      bool isHeld(WeakReference<Object> it) => it.target != null;
      for (var i = 0; i < 500 && entered.where(isHeld).length > 2; i++) {
        List.filled(200000, i);
        await Future<void>.delayed(Duration.zero);
      }
      expect(entered.where(isHeld).length, lessThanOrEqualTo(2));
      expect(edits.canUndo, isFalse);
    });
  }

  test('with several saves on their way, each undo and each redo changes what '
      'is shown, and together they lead there and back', () async {
    for (final seed in fuzzSeeds(3000)) {
      final random = Random(seed);
      final saves = _Saves();
      final edits = saves.edits;
      final start = saves.values;
      final skipsOlder = random.nextBool();
      // Whether a refused value under a newer one is only told of with that.
      final tellsLate = random.nextBool();
      final untold = <FieldChange<_Row>>[];
      final steps = <String>[];
      // The cells of a step are answered each on its own, a cell in the order
      // of its changes.
      void answerOne({required bool isStored}) {
        final oldest = {
          for (final change in saves.underWay.reversed)
            _Saves._cell(change): change,
        }.values.toList();
        final change = oldest[random.nextInt(oldest.length)];
        steps.add('${isStored ? 'stored' : 'refused'} $change');
        // The server takes the changes of a cell in their order.
        if (isStored) {
          for (final older in [...saves.givenUp]) {
            if (_Saves._cell(older) != _Saves._cell(change)) continue;
            saves.answerGivenUp(older, isStored: false);
          }
        }
        bool isOfCell(FieldChange<_Row> other) =>
            _Saves._cell(other) == _Saves._cell(change);
        final isUnderNewer = saves.underWay.where(isOfCell).length > 1;
        if (tellsLate && isUnderNewer && !isStored) {
          untold.add(change);
          saves.underWay.remove(change);
          return;
        }
        final older = [...untold.where(isOfCell)];
        untold.removeWhere(isOfCell);
        if (!isStored) return saves.refuse([...older, change]);
        final isStoredFirst = random.nextBool();
        if (!isStoredFirst) saves.refuse(older);
        saves.accept([change]);
        if (isStoredFirst) saves.refuse(older);
      }

      void answerGivenUp({required bool isStored}) {
        final change = saves.givenUp.first;
        steps.add('${isStored ? 'stored' : 'not stored'} after all $change');
        saves.answerGivenUp(change, isStored: isStored);
      }

      for (var i = 0; i < 20; i++) {
        switch (random.nextInt(9)) {
          case 0 || 1 || 2:
            final changes = [
              for (var n = random.nextInt(3); n >= 0; n--)
                FieldChange(
                  '${random.nextInt(2)}',
                  random.nextBool() ? _a : _b,
                  random.nextInt(4),
                ),
            ];
            steps.add('$changes');
            saves.enter(changes);
          case 3 || 4:
            steps.add('undo');
            await edits.undo();
          case 5:
            steps.add('redo');
            await edits.redo();
          case _ when saves.underWay.isNotEmpty:
            answerOne(isStored: random.nextBool());
        }
        if (saves.givenUp.isNotEmpty && random.nextInt(4) == 0) {
          answerGivenUp(isStored: random.nextBool());
        }
        if (!skipsOlder) continue;
        for (final change in [...saves.underWay]) {
          if (!saves.underWay.contains(change)) continue;
          saves.giveUpOlder(change, isSent: random.nextBool());
        }
      }
      while (saves.underWay.isNotEmpty) {
        answerOne(isStored: random.nextBool());
      }
      while (saves.givenUp.isNotEmpty) {
        answerGivenUp(isStored: random.nextBool());
      }

      Future<void> all(
        Future<void> Function() move, {
        required bool Function() canMove,
      }) async {
        while (canMove()) {
          final before = saves.values;
          await move();
          if (move == edits.undo) {
            expect(saves.refusedShown, isEmpty, reason: 'seed $seed: $steps');
          }
          saves.accept();
          expect(saves.values, isNot(before), reason: 'seed $seed: $steps');
        }
      }

      Future<void> undoAll() => all(edits.undo, canMove: () => edits.canUndo);
      Future<void> redoAll() => all(edits.redo, canMove: () => edits.canRedo);
      await undoAll();
      expect(saves.values, start, reason: 'seed $seed: $steps');
      await redoAll();
      final last = saves.values;
      await undoAll();
      expect(saves.values, start, reason: 'seed $seed: $steps');
      await redoAll();
      expect(saves.values, last, reason: 'seed $seed: $steps');
    }
  });
}
