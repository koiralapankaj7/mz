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

  /// The ones that were given up after they were sent, or timed out. The server
  /// can still store them.
  final givenUp = <FieldChange<_Row>>[];
  final stored = <(String, Object), Object?>{};

  /// The number of each change, and of the last one of a cell that was stored.
  /// One before that says nothing about the cell any more.
  final _numberOf = Map<FieldChange<_Row>, int>.identity();
  final _storedLast = <(String, Object), int>{};

  /// The change that each cell is marked as failed for.
  final failed = <(String, Object), FieldChange<_Row>>{};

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
      _numberOf[change] = _numberOf.length;
      failed.remove(_cell(change));
      _show(change);
    }
    if (refusesAtOnce) refuse(changes);
  }

  void _show(FieldChange<_Row> change) {
    final value = underWay
        .where((other) => _cell(other) == _cell(change) && _isNewer(other))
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

  /// The server stores [change] as [value], and says so.
  void storeAs(FieldChange<_Row> change, int value) {
    _possible.add((_cell(change), value));
    underWay.remove(change);
    if (_isNewer(change)) {
      stored[_cell(change)] = value;
      _storedLast[_cell(change)] = _numberOf[change]!;
    }
    _show(change);
    edits.settle([change], isStored: true);
  }

  bool _isNewer(FieldChange<_Row> change) =>
      _numberOf[change]! > (_storedLast[_cell(change)] ?? -1);

  void _store(FieldChange<_Row> change) {
    _possible.add((_cell(change), change.value));
    if (!_isNewer(change)) return;
    stored[_cell(change)] = change.value;
    _storedLast[_cell(change)] = _numberOf[change]!;
    if (failed[_cell(change)]?.value == change.value) {
      failed.remove(_cell(change));
    }
  }

  void _refused(FieldChange<_Row> change) =>
      _onlyRefused.add((_cell(change), change.value));

  void refuse([List<FieldChange<_Row>>? changes, bool isFinal = false]) {
    final refused = changes ?? [...underWay]
      ..forEach(_refused);
    _takeBack(refused, isFinal: isFinal);
  }

  /// [change] gets no answer in time. The server can still store it.
  void timeOut(FieldChange<_Row> change) {
    givenUp.add(change);
    if (underWay.lastWhere((it) => _cell(it) == _cell(change)) == change) {
      return _takeBack([change]);
    }
    underWay.remove(change);
    edits.settle([change], isStored: false, isOpen: true);
  }

  void _takeBack(
    List<FieldChange<_Row>> changes, {
    bool isFinal = false,
  }) => edits.forget(
    changes,
    restore: () {
      for (final change in changes) {
        underWay.remove(change);
        _show(change);
        final isCovered = underWay.any((it) => _cell(it) == _cell(change));
        if (!isCovered && change.value != stored[_cell(change)]) {
          failed[_cell(change)] = change;
        }
      }
    },
    isFinal: isFinal,
  );

  /// Makes a [change] that failed again.
  void retry(FieldChange<_Row> change) =>
      enter([FieldChange(change.key, change.field, change.value)]);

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

  /// Somebody else stores [value], which the row shows when no change of the
  /// cell is under way.
  void setByOthers(String key, ItemField<_Row> field, int value) {
    final cell = (key, field.id);
    stored[cell] = value;
    if (!underWay.any((it) => _cell(it) == cell)) {
      rows.update(key, (row) => field.write(row, value));
    }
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
            saves.accept();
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
    test('values that were ${isOpen ? 'given up and ' : ''}refused are held '
        'no longer than steps', () async {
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
        maxEntries: 2,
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
      for (var i = 0; i < 500 && entered.where(isHeld).length > 4; i++) {
        List.filled(200000, i);
        await Future<void>.delayed(Duration.zero);
      }
      expect(entered.where(isHeld).length, lessThanOrEqualTo(4));
      expect(edits.canUndo, isFalse);
    });
  }

  for (final isAnsweredFirst in [false, true]) {
    test(
      'a value that timed out under a newer one is a step when it is stored '
      '${isAnsweredFirst ? 'before' : 'after'} that one is refused',
      () async {
        final saves = _Saves()
          ..set('0', _a, 1)
          ..set('0', _a, 2);
        final [first, second] = [...saves.underWay];
        saves.timeOut(first);
        if (isAnsweredFirst) saves.answerGivenUp(first, isStored: true);
        saves.refuse([second]);
        if (!isAnsweredFirst) saves.answerGivenUp(first, isStored: true);
        expect(saves.rows['0']!.a, 1);
        expect(saves.edits.undoCount, 1);
        await saves.edits.undo();
        expect(saves.rows['0']!.a, 0);
        expect(saves.edits.isDirty, isFalse);
      },
    );
  }

  test('a value that timed out is no step once it is refused', () {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..set('0', _a, 2);
    final [first, second] = [...saves.underWay];
    saves
      ..timeOut(first)
      ..accept([second]);
    expect(saves.edits.undoCount, 2, reason: 'it can still be stored');
    saves.answerGivenUp(first, isStored: false);
    expect(saves.edits.undoCount, 1);
  });

  group('a value that is stored after it timed out is undone to what was '
      'there when it was entered, over a value of somebody else,', () {
    const others = 7;

    test(
      'from the time of the save',
      () async {
        final saves = _Saves()..set('0', _a, 1);
        final change = saves.underWay.single;
        saves
          ..setByOthers('0', _a, others)
          ..timeOut(change);
        expect(saves.rows['0']!.a, others);
        saves.answerGivenUp(change, isStored: true);
        expect(saves.rows['0']!.a, 1);
        await saves.edits.undo();
        expect(saves.rows['0']!.a, 0);
        expect(saves.edits.canUndo, isFalse);
      },
    );

    test('from after that', () async {
      final saves = _Saves()..set('0', _a, 1);
      final change = saves.underWay.single;
      saves
        ..timeOut(change)
        ..setByOthers('0', _a, others)
        ..answerGivenUp(change, isStored: true);
      expect(saves.rows['0']!.a, 1);
      expect(saves.edits.undoCount, 1);
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
      expect(saves.edits.canUndo, isFalse);
    });

    test('also when it was the value from before', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..accept()
        ..set('0', _a, 0);
      final change = saves.underWay.single;
      saves
        ..timeOut(change)
        ..setByOthers('0', _a, others)
        ..answerGivenUp(change, isStored: true);
      expect(saves.rows['0']!.a, 0);
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 1);
    });

    test('from before another edit that was refused', () async {
      final saves = _Saves()..set('0', _a, 1);
      final change = saves.underWay.single;
      saves
        ..timeOut(change)
        ..setByOthers('0', _a, others)
        ..set('0', _a, 2)
        ..refuse();
      expect(saves.rows['0']!.a, others);
      saves.answerGivenUp(change, isStored: true);
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.canUndo, isFalse);
    });

    test(
      'also when that is the same one',
      () async {
        final saves = _Saves()..set('0', _a, 1);
        final change = saves.underWay.single;
        saves
          ..setByOthers('0', _a, 1)
          ..timeOut(change)
          ..answerGivenUp(change, isStored: true);
        expect(saves.rows['0']!.a, 1);
        await saves.edits.undo();
        expect(saves.rows['0']!.a, 0);
      },
    );
  });

  group('undo puts back what was there when the edit was made, over what '
      'somebody else entered while the save was open,', () {
    test('when the save is stored', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..setByOthers('0', _a, 7)
        ..accept();
      expect(saves.rows['0']!.a, 1);
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.canUndo, isFalse);
      expect(saves.edits.isDirty, isFalse);
      saves.accept();
      expect(saves.edits.isDirty, isFalse);
      await saves.edits.redo();
      saves.accept();
      await saves.edits.revert();
      expect(saves.rows['0']!.a, 0);
    });

    test('one edit after the other', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..set('0', _a, 2)
        ..setByOthers('0', _a, 7)
        ..accept();
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 1);
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
    });

    test('also when the older edit is refused under a newer one', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..setByOthers('0', _a, 7);
      final first = saves.underWay.single;
      saves
        ..set('0', _a, 2)
        ..refuse([first])
        ..accept();
      expect(saves.rows['0']!.a, 2);
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.canUndo, isFalse);
    });

    test('also when the older edit was given up before it was sent', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..set('0', _a, 2);
      final last = saves.underWay.last;
      saves
        ..giveUpOlder(last)
        ..setByOthers('0', _a, 7)
        ..accept();
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 1);
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
    });

    test('also when the edit was undone and made anew since', () async {
      final saves = _Saves()..set('0', _a, 1);
      await saves.edits.undo();
      saves.set('0', _a, 2);
      final last = saves.underWay.last;
      saves
        ..giveUpOlder(last)
        ..setByOthers('0', _a, 7)
        ..accept();
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.canUndo, isFalse);
    });

    test(
      'also when the value is one that was refused and entered again',
      () async {
        final saves = _Saves()..set('0', _a, 1);
        final first = saves.underWay.single;
        saves
          ..timeOut(first)
          ..retry(first)
          ..setByOthers('0', _a, 7)
          ..accept();
        expect(saves.rows['0']!.a, 1);
        await saves.edits.undo();
        expect(saves.rows['0']!.a, 0);
        expect(saves.edits.canUndo, isFalse);
      },
    );

    test('also when a refused undo lies between', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..accept();
      await saves.edits.undo();
      final undo = saves.underWay.single;
      saves
        ..set('0', _a, 2)
        ..setByOthers('0', _a, 7)
        ..refuse([undo])
        ..accept();
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
    });

    test(
      'also when that is the value of an undo that was on its way',
      () async {
        final saves = _Saves()
          ..set('0', _a, 1)
          ..accept();
        await saves.edits.undo();
        saves
          ..set('0', _a, 2)
          ..setByOthers('0', _a, 7)
          ..accept();
        await saves.edits.undo();
        expect(saves.rows['0']!.a, 0);
      },
    );

    test(
      'and the one of an older edit first, which an undo led back to',
      () async {
        final saves = _Saves()
          ..set('0', _a, 1)
          ..set('0', _a, 2);
        await saves.edits.undo();
        saves.set('0', _a, 3);
        saves
          ..giveUpOlder(saves.underWay.last)
          ..setByOthers('0', _a, 7)
          ..accept();
        await saves.edits.undo();
        expect(saves.rows['0']!.a, 1);
        await saves.edits.undo();
        expect(saves.rows['0']!.a, 0);
      },
    );

    test(
      'also when the value was entered again meanwhile',
      () async {
        final saves = _Saves()..set('0', _a, 1);
        saves
          ..retry(saves.underWay.single)
          ..setByOthers('0', _a, 7)
          ..accept();
        await saves.edits.undo();
        expect(saves.rows['0']!.a, 0);
        expect(saves.edits.canUndo, isFalse);
      },
    );

    test(
      'also when the undo that led there was refused under a newer edit',
      () async {
        final saves = _Saves()
          ..set('0', _a, 1)
          ..setByOthers('0', _a, 7)
          ..accept();
        await saves.edits.undo();
        final undo = saves.underWay.single;
        saves
          ..set('0', _a, 2)
          ..refuse([undo])
          ..accept();
        await saves.edits.undo();
        expect(saves.rows['0']!.a, 0);
      },
    );

    test('and so does revert, when the value was the accepted one', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..setByOthers('0', _a, 7)
        ..accept();
      await saves.edits.revert();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
    });

    test(
      'and shows theirs once the edit and its undo are refused',
      () async {
        final saves = _Saves()..set('0', _a, 1);
        await saves.edits.undo();
        saves.setByOthers('0', _a, 7);
        expect(saves.rows['0']!.a, 0);
        expect(saves.edits.isDirty, isFalse);
        saves.refuse();
        expect(saves.rows['0']!.a, 7);
        expect(saves.edits.isDirty, isFalse);
        await saves.edits.revert();
        expect(saves.rows['0']!.a, 7);
      },
    );

    test('and shows theirs once the edit is refused, when the row was away as '
        'it came', () async {
      final saves = _Saves()..set('0', _a, 1);
      final row = saves.rows['0']!;
      saves.rows.remove('0');
      saves.stored[('0', 'a')] = 7;
      saves.rows.insert(0, row);
      expect(saves.edits.dirtyFieldsOf('0'), {'a'});
      saves.refuse();
      expect(saves.rows['0']!.a, 7);
      expect(saves.edits.isDirty, isFalse);
      await saves.edits.revert();
      expect(saves.rows['0']!.a, 7);
    });

    for (final undo in ['undo', 'revert']) {
      Future<void> takeBack(_Saves saves) async {
        await (undo == 'undo' ? saves.edits.undo() : saves.edits.revert());
      }

      test('also when it is the value of an edit that is refused: '
          '$undo', () async {
        final saves = _Saves()
          ..set('0', _a, 1)
          ..set('0', _a, 2)
          ..setByOthers('0', _a, 1);
        saves
          ..refuse([saves.underWay.first])
          ..accept();
        expect(saves.rows['0']!.a, 2);
        await takeBack(saves);
        expect(saves.rows['0']!.a, 0);
        expect(saves.edits.canUndo, isFalse);
        expect(saves.edits.isDirty, isFalse);
      });

      test('also when the server made another value of the edit: '
          '$undo', () async {
        final saves = _Saves()
          ..set('0', _a, 1)
          ..setByOthers('0', _a, 7);
        final edit = saves.underWay.single;
        saves
          ..setByOthers('0', _a, 10)
          ..storeAs(edit, 10);
        await takeBack(saves);
        expect(saves.rows['0']!.a, 0);
        expect(saves.edits.isDirty, isFalse);
      });
    }

    test(
      'and over what they entered after it, too',
      () async {
        final saves = _Saves()
          ..set('0', _a, 1)
          ..accept()
          ..setByOthers('0', _a, 7);
        await saves.edits.undo();
        expect(saves.rows['0']!.a, 0);
      },
    );
  });

  group('undo puts back what was there when the edit was made, whatever the '
      'server made of it and sent before its answer:', () {
    for (final undo in ['undo', 'revert']) {
      Future<void> takeBack(_Saves saves) async {
        await (undo == 'undo' ? saves.edits.undo() : saves.edits.revert());
      }

      test('one edit, $undo', () async {
        final saves = _Saves()
          ..set('0', _a, 1)
          ..setByOthers('0', _a, 10);
        saves.storeAs(saves.underWay.single, 10);
        expect(saves.rows['0']!.a, 10);
        await takeBack(saves);
        expect(saves.rows['0']!.a, 0);
        expect(saves.edits.canUndo, isFalse);
        expect(saves.edits.isDirty, isFalse);
      });

      test('one that timed out first, $undo', () async {
        final saves = _Saves()..set('0', _a, 1);
        final edit = saves.underWay.single;
        saves
          ..timeOut(edit)
          ..setByOthers('0', _a, 10);
        expect(saves.edits.isDirty, isFalse);
        saves
          ..givenUp.remove(edit)
          ..storeAs(edit, 10);
        expect(saves.edits.dirtyFieldsOf('0'), {'a'});
        await takeBack(saves);
        expect(saves.rows['0']!.a, 0);
        expect(saves.edits.isDirty, isFalse);
      });
    }

    for (final (about, order) in [
      ('in the order of the edits', [0, 1]),
      ('the last one first', [1, 0]),
    ]) {
      test('two edits, answered $about', () async {
        final saves = _Saves()
          ..set('0', _a, 1)
          ..set('0', _a, 2);
        final edits = [...saves.underWay];
        saves
          ..setByOthers('0', _a, 10)
          ..setByOthers('0', _a, 20);
        for (final index in order) {
          saves.storeAs(edits[index], 10 * (index + 1));
        }
        expect(saves.rows['0']!.a, 20);
        await saves.edits.undo();
        saves.accept();
        expect(saves.rows['0']!.a, 1);
        await saves.edits.undo();
        saves.accept();
        expect(saves.rows['0']!.a, 0);
        expect(saves.edits.isDirty, isFalse);
        expect(saves.edits.canUndo, isFalse);
      });
    }

    test('two edits, and only the last one is sent back', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..set('0', _a, 2);
      final [first, last] = [...saves.underWay];
      saves
        ..setByOthers('0', _a, 20)
        ..storeAs(first, 10)
        ..storeAs(last, 20);
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 1);
      saves.accept();
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
    });
  });

  group('an undo before the answer puts back what was there before the edit, '
      'whatever the server makes of that,', () {
    Future<_Saves> undoneBefore({bool isRevert = false}) async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..setByOthers('0', _a, 10);
      final edit = saves.underWay.single;
      await (isRevert ? saves.edits.revert() : saves.edits.undo());
      expect(saves.rows['0']!.a, 0);
      saves.storeAs(edit, 10);
      return saves;
    }

    for (final isRevert in [false, true]) {
      test('with revert: $isRevert', () async {
        final saves = await undoneBefore(isRevert: isRevert);
        expect(saves.rows['0']!.a, 0);
        saves.accept();
        expect(saves.rows['0']!.a, 0);
        expect(saves.edits.canUndo, isFalse);
        expect(saves.edits.isDirty, isFalse);
      });
    }

    test('in all fields of the row at once', () async {
      final saves = _Saves()
        ..enter([FieldChange('1', _a, 6), FieldChange('1', _b, 7)])
        ..setByOthers('1', _a, 60)
        ..setByOthers('1', _b, 70);
      final [ofA, ofB] = [...saves.underWay];
      await saves.edits.undo();
      expect(saves.calls.last, '1b=10 1a=1');
      saves
        ..storeAs(ofA, 60)
        ..storeAs(ofB, 70)
        ..accept();
      expect(saves.calls, hasLength(2));
      expect(saves.rows['1'], (id: '1', a: 1, b: 10));
      expect(saves.edits.isDirty, isFalse);
      await saves.edits.redo();
      saves.accept();
      expect(saves.rows['1'], (id: '1', a: 6, b: 7));
      await saves.edits.undo();
      expect(saves.rows['1'], (id: '1', a: 1, b: 10));
      expect(saves.edits.canUndo, isFalse);
    });

    test('when the other field of the row is refused', () async {
      final saves = _Saves()
        ..enter([FieldChange('1', _a, 6), FieldChange('1', _b, 7)])
        ..setByOthers('1', _a, 60)
        ..setByOthers('1', _b, 70);
      final [ofA, ofB] = [...saves.underWay];
      await saves.edits.undo();
      saves
        ..storeAs(ofA, 60)
        ..refuse([ofB])
        ..accept();
      expect(saves.rows['1'], (id: '1', a: 1, b: 10));
      expect(saves.edits.isDirty, isFalse);
      expect(saves.edits.canUndo, isFalse);
    });

    for (final undoes in [1, 2]) {
      test('after two edits, undone: $undoes', () async {
        final saves = _Saves()
          ..set('1', _a, 6)
          ..set('1', _a, 7)
          ..setByOthers('1', _a, 70);
        final [first, second] = [...saves.underWay];
        for (var i = 0; i < undoes; i++) {
          await saves.edits.undo();
        }
        saves
          ..storeAs(first, 60)
          ..storeAs(second, 70)
          ..accept();
        expect(saves.rows['1']!.a, undoes == 1 ? 6 : 1);
        expect(saves.edits.isDirty, undoes == 1);
        while (saves.edits.canUndo) {
          await saves.edits.undo();
          saves.accept();
        }
        expect(saves.rows['1']!.a, 1);
        expect(saves.edits.isDirty, isFalse);
      });
    }

    test('when another edit was made and undone after it', () async {
      final saves = _Saves()
        ..set('1', _a, 6)
        ..setByOthers('1', _a, 60);
      final edit = saves.underWay.single;
      await saves.edits.undo();
      saves.set('1', _a, 7);
      await saves.edits.undo();
      saves
        ..storeAs(edit, 60)
        ..accept();
      expect(saves.rows['1']!.a, 1);
      expect(saves.edits.isDirty, isFalse);
      expect(saves.edits.canUndo, isFalse);
    });

    for (final isRevert in [false, true]) {
      test('also when the undo is answered first, revert: $isRevert', () async {
        final saves = _Saves()
          ..set('1', _a, 6)
          ..setByOthers('1', _a, 60);
        final edit = saves.underWay.single;
        await (isRevert ? saves.edits.revert() : saves.edits.undo());
        saves
          ..accept([saves.underWay.last])
          ..storeAs(edit, 60);
        expect(saves.underWay, isEmpty);
        expect(saves.rows['1']!.a, 1);
        expect(saves.edits.isDirty, isFalse);
        expect(saves.edits.canUndo, isFalse);
      });
    }

    test('and can be done again when it is refused', () async {
      final saves = await undoneBefore();
      saves.refuse();
      expect(saves.rows['0']!.a, 10);
      expect(saves.edits.dirtyFieldsOf('0'), {'a'});
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
    });

    test('unless it can never be made', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..setByOthers('0', _a, 10);
      saves.impossible.add(0);
      await saves.edits.undo();
      saves.storeAs(saves.underWay.single, 10);
      expect(saves.rows['0']!.a, 10);
      expect(saves.edits.canUndo, isFalse);
      expect(saves.edits.isDirty, isTrue);
    });
  });

  test('a redo that was stored before the answer to the edit leads back to the '
      'start', () async {
    final saves = _Saves()
      ..set('1', _a, 6)
      ..setByOthers('1', _a, 60);
    final edit = saves.underWay.single;
    await saves.edits.undo();
    final undo = saves.underWay.last;
    await saves.edits.redo();
    saves
      ..storeAs(saves.underWay.last, 60)
      ..storeAs(undo, 60)
      ..storeAs(edit, 60);
    expect(saves.rows['1']!.a, 60);
    expect(saves.edits.isDirty, isTrue);
    await saves.edits.undo();
    saves.accept();
    expect(saves.rows['1']!.a, 1);
    expect(saves.edits.isDirty, isFalse);
  });

  test(
    'a refused edit back to what the server has made of the one before it is '
    'no change',
    () async {
      final saves = _Saves()
        ..set('1', _a, 6)
        ..set('1', _a, 1);
      final [first, second] = [...saves.underWay];
      saves
        ..storeAs(first, 1)
        ..refuse([second]);
      expect(saves.rows['1']!.a, 1);
      expect(saves.edits.isDirty, isFalse);
    },
  );

  // Undoes all there is, each step stored before the next one is undone.
  Future<void> undoAll(_Saves saves) async {
    while (saves.edits.canUndo) {
      await saves.edits.undo();
      saves.accept();
    }
  }

  void expectStart(_Saves saves) {
    expect(saves.rows['1'], (id: '1', a: 1, b: 10));
    expect(saves.edits.isDirty, isFalse);
  }

  test('a newer edit is undone to the older one, whatever somebody else '
      'stored after that', () async {
    final saves = _Saves()
      ..set('1', _a, 6)
      ..setByOthers('1', _a, 60)
      ..setByOthers('1', _a, 99);
    final edit = saves.underWay.single;
    saves
      ..set('1', _a, 7)
      ..storeAs(edit, 60)
      ..accept();
    await saves.edits.undo();
    saves.accept();
    expect(saves.rows['1']!.a, 6);
    await undoAll(saves);
    expectStart(saves);
  });

  test('a row that stops showing a refused value is dirty again', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..accept();
    await saves.edits.undo();
    final undo = saves.underWay.removeLast();
    // The row goes on showing the value until it is told to go back.
    saves.edits
      ..forget([undo], restore: () {})
      ..setFields([FieldChange('0', _a, 0)]);
    final again = saves.underWay.removeLast();
    saves.edits
      ..forget([again], restore: () {})
      ..forget([
        again,
      ], restore: () => saves.rows.update('0', (row) => _a.write(row, 1)));
    expect(saves.edits.isDirty, isTrue);
    await saves.edits.revert();
    saves.accept();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.isDirty, isFalse);
  });

  test('an edit over a redo that was given up is a step on it once it is '
      'stored after all', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..accept();
    await saves.edits.undo();
    saves.accept();
    await saves.edits.redo();
    saves.set('0', _a, 2);
    final edit = saves.underWay.last;
    saves
      ..giveUpOlder(edit)
      ..refuse()
      ..answerGivenUp(edit, isStored: true);
    expect(saves.rows['0']!.a, 2);
    expect(saves.edits.canRedo, isFalse);
    await undoAll(saves);
    expectStart(saves);
  });

  test('an edit over a stored value is no step once it is refused, whatever '
      'that value was made on', () async {
    final saves = _Saves()
      ..setByOthers('1', _a, 100)
      ..set('1', _a, 0)
      ..set('1', _a, 1);
    final [first, second] = saves.underWay;
    saves
      ..timeOut(first)
      ..edits.forget([first], restore: () {});
    await saves.edits.undo();
    final undo = saves.underWay.last;
    saves.storeAs(second, 101);
    await saves.edits.redo();
    saves
      ..set('1', _a, 0)
      ..answerGivenUp(first, isStored: true);
    await saves.edits.undo();
    saves.storeAs(undo, 103);
    await saves.edits.undo();
    for (final change in [...saves.underWay]) {
      saves.refuse([change]);
    }
    expect(saves.rows['1']!.a, 103);
    expect(saves.edits.canUndo, isFalse);
  });

  test('an edit that leads to where it began is no step, also when another '
      'save brought the value there', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..set('0', _a, 0)
      ..setByOthers('0', _a, 100);
    final [_, second] = saves.underWay;
    await saves.edits.revert();
    saves.refuse([second]);
    await saves.edits.revert();
    saves
      ..refuse()
      ..set('0', _a, 0);
    await saves.edits.undo();
    saves.refuse();
    expect(saves.edits.canUndo, isFalse);
  });

  test('an edit that led nowhere is a step again once an undo puts its value '
      'back', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..enter([FieldChange('0', _a, 0), FieldChange('0', _b, 5)]);
    final [first, second, _] = saves.underWay;
    saves
      ..giveUpOlder(second, isSent: true)
      ..set('0', _a, 1)
      ..giveUpOlder(saves.underWay.last, isSent: true)
      ..answerGivenUp(second, isStored: false);
    await saves.edits.undo();
    saves
      ..answerGivenUp(first, isStored: false)
      ..set('0', _a, 0)
      ..giveUpOlder(saves.underWay.last);
    await saves.edits.undo();
    saves.giveUpOlder(saves.underWay.last);
    expect(saves.rows['0']!.a, 1);
    expect(saves.edits.canUndo, isTrue);
  });

  test('an edit after a revert is the one to undo when it is stored after it '
      'was refused, and what was undone before the revert is not', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..set('0', _a, 0);
    saves.giveUpOlder(saves.underWay.last);
    await saves.edits.undo();
    final undo = saves.underWay.last;
    saves.giveUpOlder(undo);
    await saves.edits.redo();
    saves
      ..giveUpOlder(saves.underWay.last, isSent: true)
      ..storeAs(undo, 100);
    await saves.edits.revert();
    saves.set('0', _a, 1);
    final edit = saves.underWay.last;
    saves.giveUpOlder(edit);
    saves.refuse([edit]);
    saves.answerGivenUp(edit, isStored: true);
    expect(saves.rows['0']!.a, 1);
    expect(saves.edits.undoCount, 1);
    expect(saves.edits.canRedo, isTrue);
  });

  test('edits after a refused revert are steps of their own when another '
      'revert is refused', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..set('0', _a, 0);
    saves.giveUpOlder(saves.underWay.last);
    await saves.edits.undo();
    final undo = saves.underWay.last;
    saves.giveUpOlder(undo);
    await saves.edits.redo();
    final redo = saves.underWay.last;
    saves
      ..giveUpOlder(redo, isSent: true)
      ..storeAs(undo, 100);
    await saves.edits.revert();
    saves
      ..refuse([redo])
      ..set('0', _a, 0)
      ..set('0', _a, 1);
    final edit = saves.underWay.last;
    saves
      ..giveUpOlder(edit)
      ..refuse([edit])
      ..answerGivenUp(edit, isStored: true);
    await saves.edits.revert();
    saves.refuse();
    expect(saves.rows['0']!.a, 1);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 100);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.canUndo, isFalse);
  });

  group('The answer that comes after the one to a later edit', () {
    test(
      'is no change of somebody else, when the edit had timed out',
      () async {
        final saves = _Saves()..set('1', _a, 6);
        final edit = saves.underWay.single;
        saves
          ..timeOut(edit)
          ..set('1', _a, 7)
          ..setByOthers('1', _a, 60)
          ..accept()
          ..storeAs(edit, 60);
        await undoAll(saves);
        expectStart(saves);
      },
    );

    for (final isRevert in [false, true]) {
      test('is no change of somebody else, when one between the two was '
          'refused, revert: $isRevert', () async {
        final saves = _Saves()
          ..set('1', _a, 6)
          ..set('1', _a, 7);
        final [first, second] = [...saves.underWay];
        saves
          ..refuse([second])
          ..set('1', _a, 8)
          ..setByOthers('1', _a, 60)
          ..storeAs(saves.underWay.last, 80)
          ..storeAs(first, 60);
        expect(saves.rows['1']!.a, 80);
        if (isRevert) {
          await saves.edits.revert();
          saves.accept();
        } else {
          await undoAll(saves);
        }
        expectStart(saves);
      });
    }

    for (final isShown in [false, true]) {
      test('says nothing when it has what the later one was stored as, which '
          'came in before: $isShown', () async {
        final saves = _Saves()
          ..set('1', _a, 6)
          ..setByOthers('1', _a, 60)
          ..set('1', _a, 7);
        final [first, second] = [...saves.underWay];
        if (isShown) saves.setByOthers('1', _a, 70);
        saves
          ..storeAs(first, 70)
          ..storeAs(second, 70);
        await undoAll(saves);
        expectStart(saves);
      });
    }
  });

  test('reverting everything ends at the accepted values, also with a step of '
      'the application', () async {
    final saves = _Saves()..set('1', _a, 6);
    await saves.edits.undo();
    saves
      ..set('1', _a, 7)
      ..edits.record(undo: () {}, redo: () {})
      ..setByOthers('1', _a, 99)
      ..accept();
    await saves.edits.revert();
    saves.accept();
    expectStart(saves);
  });

  test(
    'a refused revert gives back an edit that is no step any more',
    () async {
      final saves = _Saves(maxEntries: 1)
        ..set('1', _a, 6)
        ..accept()
        ..set('2', _b, 7)
        ..accept();
      await saves.edits.revert();
      saves
        ..set('1', _a, 8)
        ..refuse();
      expect(saves.rows['1']!.a, 6);
      expect(saves.edits.dirtyFieldsOf('1'), {'a'});
      await undoAll(saves);
      await saves.edits.revert();
      saves.accept();
      expectStart(saves);
    },
  );

  test(
    'an undo that has undone nothing is done by the one of the next edit',
    () async {
      final saves = _Saves()
        ..set('1', _a, 6)
        ..setByOthers('1', _a, 60);
      final edit = saves.underWay.single;
      await saves.edits.undo();
      final undo = saves.underWay.last;
      saves.set('1', _a, 7);
      final later = saves.underWay.last;
      saves
        ..storeAs(edit, 60)
        ..accept([undo])
        ..storeAs(later, 70);
      await saves.edits.undo();
      saves.accept();
      expectStart(saves);
      expect(saves.edits.canUndo, isFalse);
    },
  );

  test('an undo that has undone nothing goes on once the edit over it is '
      'refused', () async {
    final saves = _Saves()
      ..set('1', _a, 6)
      ..setByOthers('1', _a, 60);
    final edit = saves.underWay.single;
    await saves.edits.undo();
    final undo = saves.underWay.last;
    saves.set('1', _a, 7);
    final later = saves.underWay.last;
    saves
      ..storeAs(edit, 60)
      ..accept([undo])
      ..refuse([later])
      ..accept();
    expectStart(saves);
    expect(saves.edits.canUndo, isFalse);
  });

  test('a value that was refused twice, for two undos, and is entered again '
      'leads back to the start', () async {
    final saves = _Saves()..set('1', _a, 6);
    final edit = saves.underWay.single;
    await saves.edits.undo();
    final undo = saves.underWay.last;
    saves.set('1', _a, 7);
    await saves.edits.undo();
    final last = saves.underWay.last;
    saves
      ..accept([edit])
      ..set('1', _a, 1)
      ..accept([last])
      ..accept([undo])
      ..accept();
    await undoAll(saves);
    expectStart(saves);
  });

  test('an edit that can never be undone is no step, also when it is stored '
      'after that', () async {
    final saves = _Saves()..set('0', _a, 1);
    saves.impossible.add(0);
    await saves.edits.undo();
    expect(saves.edits.canUndo, isFalse);
    saves.accept();
    expect(saves.rows['0']!.a, 1);
    expect(saves.edits.canUndo, isFalse);
    expect(saves.edits.isDirty, isTrue);
  });

  for (final isStored in [true, false]) {
    for (final isRedo in [false, true]) {
      test('an edit over a value that can never be undone leads back to that, '
          'or past it when it is refused, stored: $isStored, '
          'redone: $isRedo', () async {
        final saves = _Saves()..set('0', _a, 1);
        saves.impossible.add(0);
        if (isRedo) {
          saves.set('0', _a, 2);
          await saves.edits.undo();
          await saves.edits.undo();
          await saves.edits.redo();
        } else {
          await saves.edits.undo();
          saves.set('0', _a, 2);
        }
        final ofFirst = [...saves.underWay.where((it) => it.value == 1)];
        isStored ? saves.accept(ofFirst) : saves.refuse(ofFirst);
        saves.accept();
        expect(saves.rows['0']!.a, 2);
        await saves.edits.undo();
        saves.accept();
        expect(saves.rows['0']!.a, isStored ? 1 : 2);
        expect(saves.edits.canUndo, isFalse);
        expect(saves.edits.isDirty, isTrue);
      });
    }
  }

  test('an edit after an undo is undone to the start, whatever the server had '
      'made of the undone one', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..setByOthers('0', _a, 10);
    final first = saves.underWay.single;
    await saves.edits.undo();
    saves
      ..set('0', _a, 2)
      ..storeAs(first, 10)
      ..accept();
    expect(saves.rows['0']!.a, 2);
    await saves.edits.undo();
    saves.accept();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.canUndo, isFalse);
    expect(saves.edits.isDirty, isFalse);
  });

  test(
    'a value that an undo had stored is of nobody else, also when the answer '
    'to a newer change comes first',
    () async {
      final saves = _Saves()..set('0', _a, 1);
      await saves.edits.undo();
      await saves.edits.redo();
      await saves.edits.undo();
      final [edit, undo, redo, last] = [...saves.underWay];
      saves
        ..accept([edit])
        ..setByOthers('0', _a, 0)
        ..accept([redo])
        ..accept([undo])
        ..refuse([last]);
      expect(saves.rows['0']!.a, 1);
      expect(saves.edits.dirtyFieldsOf('0'), {'a'});
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
    },
  );

  test('an edit is undone to what its row showed, also when that was not what '
      'was entered before', () async {
    final saves = _Saves()..set('0', _a, 1);
    final first = saves.underWay.single;
    saves.rows.update('0', (row) => _a.write(row, 7));
    final second = FieldChange('0', _a, 5);
    saves.edits.setFields([second]);
    saves
      ..refuse([first])
      ..accept();
    expect(saves.rows['0']!.a, 5);
    await saves.edits.undo();
    saves.accept();
    expect(saves.rows['0']!.a, 7);
    expect(saves.edits.canUndo, isFalse);
    await saves.edits.revert();
    saves.accept();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.isDirty, isFalse);
  });

  test('a refused value that is entered again is a step on what it was entered '
      'on, also when that is an undo that was refused', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..accept();
    await saves.edits.undo();
    saves.set('0', _a, 2);
    final [undo, edit] = [...saves.underWay];
    saves
      ..refuse([undo, edit])
      ..retry(edit)
      ..accept();
    expect(saves.rows['0']!.a, 2);
    while (saves.edits.canUndo) {
      await saves.edits.undo();
      saves.accept();
    }
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.isDirty, isFalse);
  });

  test('a value that is entered again after it timed out is one step with the '
      'first one, once that was stored after all', () async {
    final saves = _Saves()..set('0', _a, 1);
    final first = saves.underWay.single;
    saves
      ..timeOut(first)
      ..set('0', _a, 1)
      ..setByOthers('0', _a, 10);
    await saves.edits.undo();
    saves
      ..givenUp.remove(first)
      ..storeAs(first, 10)
      ..accept();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.canUndo, isFalse);
    expect(saves.edits.isDirty, isFalse);
  });

  for (final isDone in [true, false]) {
    test('a step of several fields stays one when an undo and a redo of it are '
        'refused, done before: $isDone', () async {
      final saves = _Saves();
      saves.edits.setFields([
        for (final key in ['0', '1'])
          for (final field in [_a, _b]) FieldChange(key, field, 5),
      ]);
      saves.accept();
      if (!isDone) {
        await saves.edits.undo();
        saves.accept();
      }
      await (isDone ? saves.edits.undo() : saves.edits.redo());
      final first = [...saves.underWay];
      await (isDone ? saves.edits.redo() : saves.edits.undo());
      final second = [...saves.underWay.skip(first.length)];
      saves
        ..refuse(first)
        ..refuse(second);
      expect(saves.edits.undoCount, isDone ? 1 : 0);
      expect(saves.edits.redoCount, isDone ? 0 : 1);
      await (isDone ? saves.edits.undo() : saves.edits.redo());
      saves.accept();
      expect([
        for (final key in ['0', '1']) (saves.rows[key]!.a, saves.rows[key]!.b),
      ], isDone ? [(0, 0), (1, 10)] : [(5, 5), (5, 5)]);
    });
  }

  test('a newer edit is undone to the one before it, also when the server '
      'stored that as another value', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..set('0', _a, 2);
    saves
      ..storeAs(saves.underWay.first, 10)
      ..accept();
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 1);
    saves.accept();
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
  });

  test('a newer edit is undone to the one before it, when the answer to that '
      'has the newer one', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..set('0', _a, 2);
    final [first, last] = [...saves.underWay];
    saves
      ..storeAs(first, 20)
      ..storeAs(last, 20);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 1);
  });

  test('an edit after a refused undo is not undone to what the server made of '
      'the edit that was to be undone', () async {
    final saves = _Saves()..set('0', _a, 1);
    final first = saves.underWay.single;
    await saves.edits.undo();
    saves.set('0', _a, 2);
    final [_, undo, second] = [...saves.underWay];
    saves
      ..storeAs(first, 10)
      ..refuse([undo])
      ..accept([second]);
    expect(saves.rows['0']!.a, 2);
    while (saves.edits.canUndo) {
      await saves.edits.undo();
      saves.accept();
    }
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.isDirty, isFalse);
  });

  test('revert puts a field back that its row lost with another one', () async {
    // The two only go together: b is never less than a.
    final rows = CollectionController<_Row>(keyOf: (row) => row.id)
      ..addAll([(id: '0', a: 10, b: 20)]);
    addTearDown(rows.dispose);
    final sent = <FieldChange<_Row>>[];
    void show(int a, int b) => rows.update('0', (row) => (id: '0', a: a, b: b));
    final edits = CollectionEdits(
      rows,
      write: (changes) {
        sent.addAll(changes);
        rows.update(
          '0',
          (row) =>
              changes.fold(row, (row, it) => it.field.write(row, it.value)),
        );
      },
    );
    addTearDown(edits.dispose);
    edits
      ..setFields([FieldChange('0', _a, 8), FieldChange('0', _b, 9)])
      ..settle([...sent], isStored: true);
    sent.clear();
    await edits.undo();
    expect(edits.isDirty, isFalse);
    final a = sent.singleWhere((it) => it.field == _a);
    final b = sent.singleWhere((it) => it.field == _b);
    edits
      ..forget([b], restore: () => show(8, 9))
      ..forget([a], restore: () {});
    expect(edits.dirtyFieldsOf('0'), {'a', 'b'});
    await edits.revert();
    expect(rows['0'], (id: '0', a: 10, b: 20));
    expect(edits.isDirty, isFalse);
  });

  test('an edit that the server stores as the accepted value leaves nothing '
      'to revert', () {
    final saves = _Saves()..set('0', _a, 1);
    saves.storeAs(saves.underWay.single, 0);
    expect(saves.edits.isDirty, isFalse);
  });

  test('an undo that is stored late is redone to what was there when it was '
      'undone', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..accept()
      ..setByOthers('0', _a, 7);
    await saves.edits.undo();
    final undo = saves.underWay.single;
    saves
      ..timeOut(undo)
      ..answerGivenUp(undo, isStored: true);
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.canUndo, isFalse);
    await saves.edits.redo();
    expect(saves.rows['0']!.a, 7);
  });

  test('a redo that is stored late is undone to what was there when it was '
      'redone', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..accept();
    await saves.edits.undo();
    saves.accept();
    await saves.edits.redo();
    final redo = saves.underWay.single;
    saves
      ..timeOut(redo)
      ..setByOthers('0', _a, 8)
      ..answerGivenUp(redo, isStored: true);
    expect(saves.rows['0']!.a, 1);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
  });

  group('an edit that is stored late, after a revert without all steps, is '
      'undone to the accepted value', () {
    test('of a field', () async {
      final saves = _Saves(maxEntries: 1)
        ..set('0', _a, 1)
        ..set('1', _a, 5);
      await saves.edits.revert();
      saves.set('0', _a, 9);
      final last = saves.underWay.last;
      saves
        ..timeOut(last)
        ..answerGivenUp(last, isStored: true);
      expect(saves.rows['0']!.a, 9);
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
    });

    test('of a row that was replaced', () async {
      final saves = _Saves(maxEntries: 1);
      saves.edits
        ..remove('0')
        ..add((id: '0', a: 5, b: 0));
      saves.set('0', _a, 6);
      await saves.edits.revert();
      expect(saves.rows['0']!.a, 0);
      // Nobody hears any more of the saves of the row that is gone.
      saves
        ..underWay.clear()
        ..stored.clear()
        ..set('0', _a, 9);
      final last = saves.underWay.single;
      saves
        ..timeOut(last)
        ..answerGivenUp(last, isStored: true);
      expect(saves.rows['0']!.a, 9);
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
    });
  });

  test('an edit that was stored late is undone over a later value of somebody '
      'else, once the newer one is refused', () async {
    final saves = _Saves()..set('0', _a, 1);
    final first = saves.underWay.single;
    saves
      ..timeOut(first)
      ..set('0', _a, 2);
    final last = saves.underWay.single;
    saves
      ..answerGivenUp(first, isStored: true)
      ..setByOthers('0', _a, 7)
      ..refuse([last]);
    expect(saves.rows['0']!.a, 7);
    expect(saves.edits.dirtyFieldsOf('0'), {'a'});
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.canUndo, isFalse);
    expect(saves.edits.isDirty, isFalse);
  });

  test('an edit that was refused under a newer one and stored after all is a '
      'step once that one is refused', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..set('0', _a, 2);
    final [first, last] = saves.underWay;
    saves
      ..timeOut(first)
      ..edits.forget([first], restore: () {})
      ..answerGivenUp(first, isStored: true);
    expect(saves.rows['0']!.a, 2);
    saves.refuse([last]);
    expect(saves.rows['0']!.a, 1);
    expect(saves.edits.undoCount, 1);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
  });

  test('a value of somebody else that is shown once an edit is refused is '
      'no change', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..setByOthers('0', _a, 7)
      ..refuse();
    expect(saves.rows['0']!.a, 7);
    expect(saves.edits.isDirty, isFalse);
    await saves.edits.revert();
    expect(saves.rows['0']!.a, 7);
  });

  test('an edit that is redone over a value of somebody else is undone to '
      'that', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..accept();
    await saves.edits.undo();
    saves
      ..accept()
      ..setByOthers('0', _a, 7);
    await saves.edits.redo();
    saves.accept();
    expect(saves.rows['0']!.a, 1);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 7);
  });

  test('a refused value that is entered again is a step, also when it is '
      'replaced before it is sent', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..refuse();
    saves
      ..retry(saves.failed.values.single)
      ..set('0', _a, 2);
    expect(saves.edits.undoCount, 2);
    saves
      ..giveUpOlder(saves.underWay.last)
      ..accept();
    expect(saves.edits.undoCount, 2);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 1);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
  });

  test('a value that is on its way and entered again is no change', () {
    final saves = _Saves()..set('0', _a, 1);
    expect(saves.edits.setFields([FieldChange('0', _a, 1)]), isFalse);
    expect(saves.underWay, hasLength(1));
    expect(saves.edits.undoCount, 1);
    saves.refuse();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.canUndo, isFalse);
  });

  test('the value of a refused undo that is still shown can be entered again '
      'and leads back to the start', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..set('0', _a, 2)
      ..accept();
    await saves.edits.undo();
    final undo = saves.underWay.removeLast();
    // The row goes on showing the value.
    saves.edits.forget([undo], restore: () {});
    expect(saves.edits.setFields([FieldChange('0', _a, 1)]), isTrue);
    saves.accept();
    expect(saves.rows['0']!.a, 1);
    await saves.edits.undo();
    saves.accept();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.canUndo, isFalse);
    expect(saves.edits.isDirty, isFalse);
  });

  test('a value that was stored before an undo of it is no step when the redo '
      'and the same value entered again are refused', () async {
    final saves = _Saves()..set('0', _a, 1);
    final first = saves.underWay.single;
    await saves.edits.undo();
    saves
      ..giveUpOlder(saves.underWay.last, isSent: true)
      ..accept();
    await saves.edits.redo();
    // It does not change the cell any more.
    saves.edits.settle([first], isStored: true);
    saves
      ..retry(FieldChange('0', _a, 1))
      ..refuse();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.canUndo, isFalse);
  });

  group('what is refused of a revert', () {
    test('can be undone, one step after the other', () async {
      final saves = _Saves()
        ..edits.setFields([FieldChange('0', _a, 1), FieldChange('1', _a, 5)])
        ..set('0', _a, 2)
        ..accept();
      await saves.edits.revert();
      expect(saves.edits.canUndo, isFalse);
      saves
        ..refuse([saves.underWay.singleWhere((it) => it.key == '0')])
        ..accept();
      expect((saves.rows['0']!.a, saves.rows['1']!.a), (2, 1));
      expect(saves.edits.undoCount, 2);
      expect(saves.edits.dirtyKeys, {'0'});
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 1);
      await saves.edits.undo();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
      expect(saves.edits.canUndo, isFalse);
    });

    test('is no step when the edit is refused, too', () async {
      final saves = _Saves()..set('0', _a, 1);
      await saves.edits.revert();
      saves.refuse();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.canUndo, isFalse);
      expect(saves.edits.isDirty, isFalse);
    });

    test('cannot be redone when the edit of a step before an earlier revert is '
        'refused, too', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..set('0', _a, 0);
      final [edit, back] = saves.underWay;
      await saves.edits.revert();
      saves.refuse([back]);
      expect(saves.rows['0']!.a, 1);
      await saves.edits.revert();
      final reverted = saves.underWay.last;
      saves
        ..set('1', _a, 5)
        ..accept([saves.underWay.last])
        ..refuse([edit])
        ..refuse([reverted]);
      expect(saves.rows['0']!.a, 0);
      await saves.edits.undo();
      saves.refuse();
      expect(saves.edits.canRedo, isFalse);
      expect(saves.edits.undoCount, 1);
    });

    test('is no step when the row is gone, although the step that added it was '
        'dropped', () async {
      final saves = _Saves(maxEntries: 1)..edits.add((id: 'new', a: 0, b: 0));
      saves
        ..set('new', _a, 1)
        ..accept();
      await saves.edits.revert();
      expect(saves.rows.containsKey('new'), isFalse);
      saves.edits.forget([saves.underWay.single], restore: () {});
      expect(saves.edits.canUndo, isFalse);
    });

    test('is a step in the place of the oldest one when there is no room for '
        'more', () async {
      final saves = _Saves(maxEntries: 2)
        ..set('0', _a, 1)
        ..set('0', _b, 2)
        ..accept();
      await saves.edits.revert();
      final reverted = [...saves.underWay];
      saves
        ..set('1', _a, 3)
        ..set('1', _b, 4)
        ..refuse(reverted);
      expect(saves.edits.undoCount, 2);
      await saves.edits.undo();
      await saves.edits.undo();
      expect(saves.rows['0'], (id: '0', a: 0, b: 0));
      expect(saves.rows['1'], (id: '1', a: 3, b: 4));
      expect(saves.edits.canUndo, isFalse);
    });

    test('can be undone when the row has another key by then', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..set('0', _a, 2)
        ..accept();
      await saves.edits.revert();
      final change = saves.underWay.single;
      saves.rows.rekey('0', (id: 'new', a: 0, b: 0));
      saves.edits.forget(
        [change],
        restore: () => saves.rows.update('new', (row) => _a.write(row, 2)),
      );
      await saves.edits.undo();
      expect(saves.calls.last, 'newa=1');
      await saves.edits.undo();
      expect(saves.calls.last, 'newa=0');
    });
  });

  test('an edit that timed out before a revert is a step once it is stored '
      'after that', () async {
    final saves = _Saves()..set('0', _a, 1);
    final change = saves.underWay.single;
    saves.timeOut(change);
    await saves.edits.revert();
    saves.answerGivenUp(change, isStored: true);
    expect(saves.edits.undoCount, 1);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
  });

  test('an edit back to a stored value is no step once the one in between is '
      'refused, whatever becomes of it', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..set('0', _a, 2)
      ..set('0', _a, 1);
    final [first, second, _] = [...saves.underWay];
    saves
      ..accept([first])
      ..refuse([second]);
    expect(saves.edits.undoCount, 1);
    await saves.edits.undo();
    expect(saves.rows['0']!.a, 0);
  });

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
      // Whether some are stored after they timed out. A step can then lead back
      // to a value that the server never had, so undoing all of them does not
      // always end at the start.
      final storesLate = random.nextBool();
      final untold = <FieldChange<_Row>>[];
      final steps = <String>[];
      bool isOfCell(FieldChange<_Row> change, FieldChange<_Row> other) =>
          _Saves._cell(other) == _Saves._cell(change);
      bool isUnderNewer(FieldChange<_Row> change) =>
          saves.underWay.lastWhere((it) => isOfCell(change, it)) != change;

      // Runs [answer] to [change], and tells of those that were refused under
      // it before or after that.
      void tellWith(FieldChange<_Row> change, void Function() answer) {
        final older = [...untold.where((it) => isOfCell(change, it))];
        untold.removeWhere((it) => isOfCell(change, it));
        final isAnsweredFirst = random.nextBool();
        if (!isAnsweredFirst) saves.refuse(older);
        answer();
        if (isAnsweredFirst) saves.refuse(older);
      }

      // The cells of a step are answered each on its own, a cell in the order
      // of its changes.
      void answerOne({required bool isStored}) {
        final oldest = {
          for (final change in saves.underWay.reversed)
            _Saves._cell(change): change,
        }.values.toList();
        final change = oldest[random.nextInt(oldest.length)];
        steps.add('${isStored ? 'stored' : 'refused'} $change');
        if (isStored) return tellWith(change, () => saves.accept([change]));
        if (tellsLate && isUnderNewer(change)) {
          untold.add(change);
          saves.underWay.remove(change);
          return;
        }
        tellWith(change, () => saves.refuse([change]));
      }

      void timeOutOne() {
        final change = saves.underWay[random.nextInt(saves.underWay.length)];
        steps.add('no answer to $change');
        isUnderNewer(change)
            ? saves.timeOut(change)
            : tellWith(change, () => saves.timeOut(change));
      }

      void answerGivenUp({required bool isStored}) {
        final change = saves.givenUp[random.nextInt(saves.givenUp.length)];

        steps.add('${isStored ? 'stored' : 'not stored'} after all $change');
        saves.answerGivenUp(change, isStored: isStored);
      }

      Future<void> move(
        Future<void> Function() move, {
        required bool canMove,
      }) async {
        final before = saves.values;
        steps.add(move == edits.undo ? 'undo' : 'redo');
        await move();
        if (!canMove) return;
        expect(saves.values, isNot(before), reason: 'seed $seed: $steps');
      }

      for (var i = 0; i < 20; i++) {
        switch (random.nextInt(11)) {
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
            await move(edits.undo, canMove: edits.canUndo);
          case 5:
            await move(edits.redo, canMove: edits.canRedo);
          case 6 when saves.failed.isNotEmpty:
            final failed = [...saves.failed.values];
            final change = failed[random.nextInt(failed.length)];
            steps.add('retry $change');
            saves.retry(change);
          case 7 when saves.underWay.isNotEmpty:
            timeOutOne();

          case 8 when saves.underWay.isEmpty:
            steps.add('revert');
            await edits.revert();
          case _ when saves.underWay.isNotEmpty:
            answerOne(isStored: random.nextBool());
        }
        if (saves.givenUp.isNotEmpty && random.nextInt(4) == 0) {
          answerGivenUp(isStored: storesLate && random.nextBool());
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
        answerGivenUp(isStored: storesLate && random.nextBool());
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
      final first = saves.values;
      if (!storesLate) expect(first, start, reason: 'seed $seed: $steps');
      await redoAll();
      final last = saves.values;
      await undoAll();
      expect(saves.values, first, reason: 'seed $seed: $steps');
      await redoAll();
      expect(saves.values, last, reason: 'seed $seed: $steps');
    }
  });

  test('when somebody else puts the accepted value back, the cell is clean '
      'and revert writes nothing', () async {
    final saves = _Saves()
      ..set('0', _a, 5)
      ..accept();
    expect(saves.edits.isDirty, isTrue);
    expect(saves.edits.dirtyKeys, {'0'});
    expect(saves.edits.dirtyFieldsOf('0'), {'a'});
    expect(saves.edits.isDirtyAt('0', 'a'), isTrue);

    saves.setByOthers('0', _a, 0);
    expect(saves.edits.canUndo, isFalse);
    expect(saves.edits.isDirty, isFalse);
    expect(saves.edits.dirtyKeys, isEmpty);
    expect(saves.edits.dirtyFieldsOf('0'), isEmpty);
    expect(saves.edits.isDirtyAt('0', 'a'), isFalse);

    saves.calls.clear();
    await saves.edits.revert();
    expect(saves.calls, isEmpty);
    expect(saves.edits.isDirty, isFalse);
  });

  group('a step passed by undo is not offered by redo', () {
    test('across two steps', () async {
      final saves = _Saves()
        ..set('0', _a, 5)
        ..set('0', _b, 5)
        ..accept();
      saves.setByOthers('0', _b, 0);

      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0'], (id: '0', a: 0, b: 0));
      expect(saves.edits.canUndo, isFalse);
      expect(saves.edits.canRedo, isTrue);

      await saves.edits.redo();
      saves.accept();
      expect(saves.rows['0'], (id: '0', a: 5, b: 0));
      expect(saves.edits.canRedo, isFalse);
    });

    test('within one step', () async {
      final saves = _Saves()
        ..enter([FieldChange('0', _a, 5), FieldChange('0', _b, 5)])
        ..accept();
      saves.setByOthers('0', _b, 0);

      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0'], (id: '0', a: 0, b: 0));

      await saves.edits.redo();
      saves.accept();
      expect(saves.rows['0'], (id: '0', a: 5, b: 0));
      expect(saves.edits.canRedo, isFalse);
    });
  });

  test(
    'an older superseded edit stored after the newer one stays a step',
    () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..set('0', _a, 2)
        ..set('0', _a, 3);
      final [first, second, third] = [...saves.underWay];
      saves
        ..giveUpOlder(second, isSent: true)
        ..giveUpOlder(third, isSent: true)
        ..refuse([third]);
      expect(saves.rows['0']!.a, 0);

      saves.answerGivenUp(second, isStored: true);
      expect(saves.rows['0']!.a, 2);

      saves.answerGivenUp(first, isStored: true);
      expect(saves.rows['0']!.a, 2);

      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 1);

      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.canUndo, isFalse);
    },
  );

  test('accept while a save is under way does not keep a refused value as '
      'accepted', () async {
    final saves = _Saves()..set('0', _a, 5);
    saves.edits.accept();
    expect(saves.edits.isDirty, isFalse);

    saves.refuse();
    expect(saves.rows['0']!.a, 0);
    expect(saves.edits.isDirty, isFalse);
    expect(saves.edits.dirtyFieldsOf('0'), isEmpty);

    saves.calls.clear();
    await saves.edits.revert();
    expect(saves.calls, isEmpty);
    expect(saves.rows['0']!.a, 0);
  });

  test('accept while a second save is under way unwraps to the stored first '
      'value when refused', () async {
    final saves = _Saves()
      ..set('0', _a, 1)
      ..accept()
      ..set('0', _a, 2);
    saves.edits.accept();
    saves.refuse();
    expect(saves.rows['0']!.a, 1);
    expect(saves.edits.isDirty, isFalse);

    saves.calls.clear();
    await saves.edits.revert();
    expect(saves.calls, isEmpty);
    expect(saves.rows['0']!.a, 1);
  });

  test(
    'a revert stored late updates the next edit so undo reaches the start',
    () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..accept();
      await saves.edits.revert();
      final reverted = saves.underWay.single;
      saves
        ..timeOut(reverted)
        ..set('0', _a, 2);
      final second = saves.underWay.single;
      saves
        ..answerGivenUp(reverted, isStored: true)
        ..timeOut(second)
        ..answerGivenUp(second, isStored: true);

      expect(saves.rows['0']!.a, 2);
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.canUndo, isFalse);
    },
  );

  test('refusing a large batch one cell at a time keeps canUndo linear in '
      'field reads', () {
    const count = 1200;
    final rows = CollectionController<_Row>(keyOf: (row) => row.id)
      ..addAll([for (var i = 0; i < count; i++) (id: '$i', a: 0, b: 0)]);
    addTearDown(rows.dispose);
    var reads = 0;
    final trackedA = ItemField<_Row>(
      id: 'a',
      read: (row) {
        reads++;
        return row.a;
      },
      write: (row, value) => (id: row.id, a: value! as int, b: row.b),
    );
    final sent = <FieldChange<_Row>>[];
    final edits = CollectionEdits<_Row>(
      rows,
      write: (changes) {
        sent.addAll(changes);
        for (final change in changes) {
          rows.update(
            change.key,
            (row) => change.field.write(row, change.value),
          );
        }
      },
    );
    addTearDown(edits.dispose);

    edits.setFields([
      for (var i = 0; i < count; i++) FieldChange('$i', trackedA, 1),
    ]);
    reads = 0;
    for (var i = 0; i < count; i++) {
      final change = sent[i];
      edits.forget(
        [change],
        restore: () => rows.update(change.key, (row) => trackedA.write(row, 0)),
      );
      expect(edits.canUndo, i < count - 1);
    }
    // Linear work across 1,200 single-cell refusals (quadratic would be >700k).
    expect(reads, lessThan(count * 10));
  });

  test(
    'repeated canUndo with away rows does not rescan absent cells',
    () async {
      const count = 1000;
      final page1 = [for (var i = 0; i < count; i++) (id: 'p1_$i', a: 0, b: 0)];
      final rows = CollectionController<_Row>(keyOf: (row) => row.id)
        ..addAll(page1);
      addTearDown(rows.dispose);
      var reads = 0;
      final trackedA = ItemField<_Row>(
        id: 'a',
        read: (row) {
          reads++;
          return row.a;
        },
        write: (row, value) => (id: row.id, a: value! as int, b: row.b),
      );
      final edits = CollectionEdits<_Row>(rows);
      addTearDown(edits.dispose);

      edits.setFields([
        for (var i = 0; i < count; i++) FieldChange('p1_$i', trackedA, 1),
      ]);
      final editedPage1 = rows.sourceItems.toList();

      // Switch to page 2 so every edited row is away.
      rows.replaceAll(const [(id: 'p2_0', a: 0, b: 0)]);
      reads = 0;
      for (var i = 1; i <= 200; i++) {
        rows.update('p2_0', (row) => (id: row.id, a: i, b: row.b));
        expect(edits.canUndo, isFalse);
        expect(edits.canRedo, isFalse);
        expect(edits.canUndo, isFalse);
      }
      expect(reads, 0);

      // Return to page 1: membership changes so undo becomes available again.
      rows.replaceAll(editedPage1);
      expect(edits.canUndo, isTrue);
      await edits.undo();
      expect(rows['p1_0']!.a, 0);
      expect(rows['p1_${count - 1}']!.a, 0);
    },
  );

  group('N-290: timed-out save taken back and stored after all', () {
    for (final answerSecondFirst in [false, true]) {
      for (final isOpen in [true, false]) {
        test('preserves middle value on undo (secondFirst: $answerSecondFirst, '
            'isOpen: $isOpen)', () async {
          final saves = _Saves()..set('0', _a, 1);
          final first = saves.underWay.single;
          saves.givenUp.add(first);
          saves.edits.forget(
            [first],
            restore: () {
              saves.underWay.remove(first);
              saves.rows.update('0', (row) => _a.write(row, 0));
            },
            isOpen: isOpen,
          );
          expect(saves.rows['0']!.a, 0);
          // Server actually stored 1; a page brings 1, then user enters 2.
          saves
            ..setByOthers('0', _a, 1)
            ..set('0', _a, 2);
          final second = saves.underWay.single;
          if (answerSecondFirst) {
            saves
              ..accept([second])
              ..answerGivenUp(first, isStored: true);
          } else {
            saves
              ..answerGivenUp(first, isStored: true)
              ..accept([second]);
          }
          expect(saves.rows['0']!.a, 2);
          expect(saves.edits.undoCount, 2);
          await saves.edits.undo();
          saves.accept();
          expect(saves.rows['0']!.a, 1);
          await saves.edits.undo();
          saves.accept();
          expect(saves.rows['0']!.a, 0);
          expect(saves.edits.canUndo, isFalse);
          expect(saves.edits.isDirty, isFalse);
        });
      }
    }

    test('keepOptimistic timed-out save then another edit preserves middle '
        'value when stored late', () async {
      final saves = _Saves()..set('0', _a, 1);
      final first = saves.underWay.single;
      saves.givenUp.add(first);
      saves.edits.forget(
        [first],
        restore: () => saves.underWay.remove(first),
        isOpen: true,
      );
      expect(saves.rows['0']!.a, 1);
      saves.set('0', _a, 2);
      final second = saves.underWay.single;
      saves
        ..answerGivenUp(first, isStored: true)
        ..accept([second]);
      expect(saves.rows['0']!.a, 2);
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 1);
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 0);
    });
  });

  group('N-248: stored, edited back to old value, revert refused', () {
    test('restores undo step for earlier stored value when edit back is '
        'refused after revert', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..accept()
        ..set('0', _a, 0);
      await saves.edits.revert();
      saves.refuse();
      expect(saves.rows['0']!.a, 1);
      expect(saves.edits.isDirty, isTrue);
      expect(saves.edits.canUndo, isTrue);
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
      expect(saves.edits.canUndo, isFalse);
    });

    test('restores multiple earlier stored steps in order', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..accept()
        ..set('0', _a, 2)
        ..accept()
        ..set('0', _a, 0);
      await saves.edits.revert();
      saves.refuse();
      expect(saves.rows['0']!.a, 2);
      expect(saves.edits.undoCount, 2);
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 1);
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
    });

    test('restores earlier stored step when edit back is refused under a newer '
        'edit after revert', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..accept()
        ..set('0', _a, 0);
      final back = saves.underWay.single;
      await saves.edits.revert();
      saves.set('0', _a, 2);
      final newer = saves.underWay.last;
      saves
        ..refuse([back])
        ..accept([newer]);
      expect(saves.rows['0']!.a, 2);
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 1);
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
    });

    test('restores earlier stored step when newer edit after revert is stored '
        'before edit back is refused', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..accept()
        ..set('0', _a, 0);
      final back = saves.underWay.single;
      await saves.edits.revert();
      saves.set('0', _a, 2);
      final newer = saves.underWay.last;
      saves
        ..accept([newer])
        ..refuse([back]);
      expect(saves.rows['0']!.a, 2);
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 1);
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
    });

    test(
      'drops restored steps if timed-out edit back is stored after all',
      () async {
        final saves = _Saves()
          ..set('0', _a, 1)
          ..accept()
          ..set('0', _a, 0);
        final back = saves.underWay.single;
        await saves.edits.revert();
        saves.timeOut(back);
        expect(saves.rows['0']!.a, 1);
        expect(saves.edits.canUndo, isTrue);
        saves.answerGivenUp(back, isStored: true);
        expect(saves.rows['0']!.a, 0);
        expect(saves.edits.canUndo, isFalse);
        expect(saves.edits.isDirty, isFalse);
      },
    );

    test('redo back to accepted value refused after revert restores earlier '
        'step', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..accept()
        ..set('0', _a, 0)
        ..accept();
      await saves.edits.undo();
      saves.accept();
      await saves.edits.redo();
      await saves.edits.revert();
      saves.refuse();
      expect(saves.rows['0']!.a, 1);
      expect(saves.edits.isDirty, isTrue);
      expect(saves.edits.canUndo, isTrue);
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, 0);
      expect(saves.edits.isDirty, isFalse);
    });
  });

  group('N-289: refused revert restores steps newest-first', () {
    test('two fields of one row refused together in batch/row mode', () async {
      final saves = _Saves()
        ..set('0', _b, 1)
        ..accept()
        ..set('0', _a, 2)
        ..accept();
      await saves.edits.revert();
      saves.refuse();
      expect(saves.edits.undoCount, 2);
      await saves.edits.undo();
      saves.accept();
      expect((saves.rows['0']!.a, saves.rows['0']!.b), (0, 1));
      await saves.edits.undo();
      saves.accept();
      expect((saves.rows['0']!.a, saves.rows['0']!.b), (0, 0));
      expect(saves.edits.canUndo, isFalse);
    });

    test(
      'two fields refused separately in reverse order (cell mode)',
      () async {
        final saves = _Saves()
          ..set('0', _b, 1)
          ..accept()
          ..set('0', _a, 2)
          ..accept();
        await saves.edits.revert();
        // _writeAcceptedFields writes _a then _b; refuse _a first, then _b.
        final [first, second] = [...saves.underWay];
        saves
          ..refuse([first])
          ..refuse([second]);
        expect(saves.edits.undoCount, 2);
        await saves.edits.undo();
        saves.accept();
        expect((saves.rows['0']!.a, saves.rows['0']!.b), (0, 1));
        await saves.edits.undo();
        saves.accept();
        expect((saves.rows['0']!.a, saves.rows['0']!.b), (0, 0));
      },
    );

    test('multi-cell step stays whole and ordered when interleaved with older '
        'step', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..accept()
        ..enter([FieldChange('0', _a, 2), FieldChange('0', _b, 2)])
        ..accept();
      await saves.edits.revert();
      // Refuse _b first, then _a.
      final ofB = saves.underWay.singleWhere((c) => c.field == _b);
      final ofA = saves.underWay.singleWhere((c) => c.field == _a);
      saves
        ..refuse([ofB])
        ..refuse([ofA]);
      expect(saves.edits.undoCount, 2);
      await saves.edits.undo();
      saves.accept();
      expect((saves.rows['0']!.a, saves.rows['0']!.b), (1, 0));
      await saves.edits.undo();
      saves.accept();
      expect((saves.rows['0']!.a, saves.rows['0']!.b), (0, 0));
    });

    test('two rows edited in interleaved order restore newest-first', () async {
      final saves = _Saves()
        ..set('0', _a, 1)
        ..set('1', _a, 2)
        ..set('0', _a, 3)
        ..accept();
      await saves.edits.revert();
      saves.refuse();
      expect(saves.edits.undoCount, 3);
      await saves.edits.undo();
      saves.accept();
      expect((saves.rows['0']!.a, saves.rows['1']!.a), (1, 2));
      await saves.edits.undo();
      saves.accept();
      expect((saves.rows['0']!.a, saves.rows['1']!.a), (1, 1));
      await saves.edits.undo();
      saves.accept();
      expect((saves.rows['0']!.a, saves.rows['1']!.a), (0, 1));
    });
  });

  group('N-254: refused revert scales linearly with long history', () {
    test('refused revert of 3,000 steps on one cell stays fast', () async {
      const steps = 3000;
      final saves = _Saves(maxEntries: steps + 10);
      for (var i = 1; i <= steps; i++) {
        saves.set('0', _a, i);
      }
      saves.accept();
      await saves.edits.revert();
      final sw = Stopwatch()..start();
      saves.refuse();
      sw.stop();
      expect(saves.edits.undoCount, steps);
      // Before fix: ~512 ms (O(n^2)); target < 20 ms (CI margin 100 ms).
      expect(
        sw.elapsedMilliseconds,
        lessThan(100),
        reason: 'elapsed ${sw.elapsedMilliseconds} ms',
      );
      await saves.edits.undo();
      saves.accept();
      expect(saves.rows['0']!.a, steps - 1);
    });

    test(
      'refused revert of 3,000 steps across 3,000 rows stays fast',
      () async {
        const steps = 3000;
        final rows = CollectionController<_Row>(keyOf: (row) => row.id)
          ..addAll([for (var i = 0; i < steps; i++) (id: '$i', a: 0, b: 0)]);
        addTearDown(rows.dispose);
        final sent = <FieldChange<_Row>>[];
        final edits = CollectionEdits<_Row>(
          rows,
          maxEntries: steps + 10,
          write: (changes) {
            sent.addAll(changes);
            for (final c in changes) {
              rows.update(c.key, (r) => c.field.write(r, c.value));
            }
          },
        );
        addTearDown(edits.dispose);
        for (var i = 0; i < steps; i++) {
          edits.setFields([FieldChange('$i', _a, 1)]);
        }
        edits.settle([...sent], isStored: true);
        final beforeRevert = rows.sourceItems.toList();
        sent.clear();
        await edits.revert();
        final reverted = [...sent];
        final sw = Stopwatch()..start();
        edits.forget(reverted, restore: () => rows.replaceAll(beforeRevert));
        sw.stop();
        expect(edits.undoCount, steps);
        expect(
          sw.elapsedMilliseconds,
          lessThan(100),
          reason: 'elapsed ${sw.elapsedMilliseconds} ms',
        );
        // Verify newest-first order: row (steps - 1) undone first.
        await edits.undo();
        expect(rows['${steps - 1}']!.a, 0);
        expect(rows['0']!.a, 1);
      },
    );
  });
}
