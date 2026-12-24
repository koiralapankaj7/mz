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

/// Rows whose edits are saved: a cell shows its newest value that is on its
/// way, else the one that was stored last.
class _Saves {
  _Saves({int maxEntries = 100}) {
    rows.addAll([for (var i = 0; i < 3; i++) (id: '$i', a: i, b: 10 * i)]);
    edits = CollectionEdits(rows, maxEntries: maxEntries, write: _save);
    addTearDown(() {
      edits.dispose();
      rows.dispose();
    });
  }

  final rows = CollectionController<_Row>(keyOf: (row) => row.id);
  late final CollectionEdits<_Row> edits;
  final underWay = <FieldChange<_Row>>[];
  final stored = <(String, Object), Object?>{};
  final calls = <String>[];

  /// Whether the next call is refused before it returns.
  bool refusesAtOnce = false;

  static (String, Object) _cell(FieldChange<_Row> change) =>
      (change.key, change.field.id);

  void _save(List<FieldChange<_Row>> changes) {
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
      stored[_cell(change)] = change.value;
      underWay.remove(change);
    }
  }

  void refuse([List<FieldChange<_Row>>? changes, bool isFinal = false]) {
    final refused = changes ?? [...underWay];
    edits.forget(
      refused,
      restore: () {
        for (final change in refused) {
          underWay.remove(change);
          _show(change);
        }
      },
      isFinal: isFinal,
      isSettled: (change) =>
          !underWay.any((other) => _cell(other) == _cell(change)),
    );
  }

  /// Refuses [change] together with the older ones of its cell, which the
  /// writer had kept without a word.
  void refuseWithOlder(FieldChange<_Row> change) {
    final at = underWay.indexOf(change);
    final older = [
      for (final other in underWay.take(at))
        if (_cell(other) == _cell(change)) other,
    ];
    older.forEach(underWay.remove);
    refuse([change]);
  }

  void set(String key, ItemField<_Row> field, int value) =>
      edits.setFields([FieldChange(key, field, value)]);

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
}
