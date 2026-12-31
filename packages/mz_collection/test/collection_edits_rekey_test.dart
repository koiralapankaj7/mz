import 'dart:async';
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, int qty, String name});

_Row _row(String id, [int qty = 0, String name = 'n']) =>
    (id: id, qty: qty, name: name);

final _qty = ItemField<_Row>(
  id: 'qty',
  read: (row) => row.qty,
  write: (row, value) => _row(row.id, value! as int, row.name),
);
final _name = ItemField<_Row>(
  id: 'name',
  read: (row) => row.name,
  write: (row, value) => _row(row.id, row.qty, value! as String),
);

void main() {
  CollectionController<_Row> list(List<_Row> rows) {
    final c = CollectionController<_Row>(keyOf: (r) => r.id)..addAll(rows);
    addTearDown(c.dispose);
    return c;
  }

  test('removed again by redo and put back by undo, after an undone accepted '
      'edit, a row has the value it had', () async {
    for (final comes in [false, true]) {
      final id = comes ? 'tmp' : '3';
      final rows = list([_row('1'), _row(id)]);
      final edits = CollectionEdits(rows);
      edits
        ..setFields([FieldChange(id, _qty, 1)])
        ..setFields([FieldChange(id, _qty, 2)])
        ..accept();
      await edits.undo();
      expect(rows[id]!.qty, 1);
      edits.remove(id);
      await edits.undo();
      expect(rows[id]!.qty, 1);
      if (comes) rows.rekey('tmp', _row('3', 1));
      await edits.redo();
      expect(rows['3'], isNull);
      await edits.undo();
      expect(rows['3']!.qty, 1, reason: 'comes: $comes');
      edits.dispose();
    }
  });

  test('a removed row and another one added under its temporary key', () async {
    final rows = list([_row('1')]);
    final edits = CollectionEdits(rows);
    edits
      ..add(_row('tmp', 1, 'first'))
      ..remove('tmp')
      ..add(_row('tmp', 2, 'second'));
    rows.rekey('tmp', _row('3', 2, 'second'));
    await edits.undo();
    await edits.undo();
    expect(rows.sourceItems.last.name, 'first');
    edits.dispose();
  });

  test('revert puts the accepted content of a replaced row back', () async {
    final rows = list([_row('1'), _row('tmp', 1, 'accepted')]);
    final edits = CollectionEdits(rows);
    edits
      ..remove('tmp')
      ..add(_row('tmp', 2, 'replaced'));
    rows.rekey('tmp', _row('3', 2, 'replaced'));
    await edits.revert();
    expect(rows.sourceItems.last.name, 'accepted');
    edits.dispose();
  });

  test('a rekey inside a transaction', () async {
    final rows = list([_row('1'), _row('tmp')]);
    final edits = CollectionEdits(rows);
    edits.transaction(() {
      edits.setFields([FieldChange('tmp', _qty, 5)]);
      rows.rekey('tmp', _row('3', 5));
      edits.setFields([FieldChange('3', _name, 'x')]);
    });
    expect(edits.dirtyKeys, {'3'});
    await edits.undo();
    expect(rows['3'], _row('3'));
    expect(edits.isDirty, isFalse);
    edits.dispose();
  });

  for (final knowsNewKey in [false, true]) {
    test('a save of the row under its key before is refused, told of it by the '
        '${knowsNewKey ? 'new' : 'old'} key', () {
      final rows = list([_row('tmp', 1)]);
      late List<FieldChange<_Row>> saved;
      final edits = CollectionEdits(
        rows,
        write: (changes) {
          saved = [...changes];
          rows.upsertAll([
            for (final change in changes)
              change.field.write(rows[change.key]!, change.value),
          ]);
        },
      );
      addTearDown(edits.dispose);
      edits.setFields([FieldChange('tmp', _qty, 5)]);
      rows.rekey('tmp', _row('3', 5));
      edits.forget(
        [
          for (final change in saved)
            if (knowsNewKey) change.withKey('3') else change,
        ],
        restore: () => rows.upsert(_row('3', 1)),
      );
      expect(edits.canUndo, isFalse);
      expect(edits.isDirty, isFalse);
    });
  }

  test('a key listener that throws does not keep the key from others', () {
    final rows = list([_row('1'), _row('tmp')]);
    rows.addKeyListener((_, _) => throw StateError('app'));
    final edits = CollectionEdits(rows);
    edits.setFields([FieldChange('tmp', _qty, 5)]);
    final errors = <Object>[];
    runZonedGuarded(
      () => rows.rekey('tmp', _row('3', 5)),
      (error, _) => errors.add(error),
    );
    expect(errors, [isStateError]);
    expect(rows.containsKey('3'), isTrue);
    expect(edits.dirtyKeys, {'3'});
  });

  test('a key listener cannot rekey, and the others are told all the same', () {
    final rows = list([_row('1'), _row('a')]);
    void rekeyAgain(String _, String now) => rows.rekey(now, _row('c', 5));
    rows.addKeyListener(rekeyAgain);
    final edits = CollectionEdits(rows);
    edits.setFields([FieldChange('a', _qty, 5)]);
    final errors = <Object>[];
    runZonedGuarded(
      () => rows.rekey('a', _row('b', 5)),
      (error, _) => errors.add(error),
    );
    expect(errors, [isStateError]);
    expect(rows.containsKey('c'), isFalse);
    expect(edits.dirtyKeys, {'b'});
    edits.dispose();
    rows
      ..removeKeyListener(rekeyAgain)
      ..rekey('b', _row('d', 5));
    expect(rows.containsKey('d'), isTrue);
  });

  test('a key listener that removes the row', () async {
    final rows = list([_row('1')]);
    rows.addKeyListener((_, now) => rows.remove(now));
    final edits = CollectionEdits(rows)..add(_row('tmp', 1));
    rows.rekey('tmp', _row('3', 1));
    expect(edits.canUndo, isTrue);
  });

  test('a key listener that disposes the edits', () async {
    final rows = list([_row('1')]);
    late CollectionEdits<_Row> edits;
    rows.addKeyListener((_, now) => edits.dispose());
    edits = CollectionEdits(rows)..add(_row('tmp', 1));
    rows.rekey('tmp', _row('3', 1));
  });

  group('rekeying an added row onto a removed accepted key', () {
    test('moves the key out of removedKeys and preserves undo, redo, '
        'and revert', () async {
      final rows = list([_row('k1', 1, 'a'), _row('k2', 2, 'b')]);
      final edits = CollectionEdits(rows);
      addTearDown(edits.dispose);

      edits
        ..remove('k2')
        ..add(_row('tmp', 9, 'new'));
      expect(edits.removedKeys, {'k2'});
      expect(edits.dirtyKeys, {'tmp'});

      expect(rows.rekey('tmp', _row('k2', 9, 'new')), isTrue);
      expect(edits.removedKeys, isEmpty);
      expect(edits.dirtyKeys, {'k2'});
      expect(edits.isDirty, isTrue);
      expect(edits.isDirtyAt('k2'), isTrue);

      await edits.undo();
      expect(rows.containsKey('k2'), isFalse);
      expect(edits.removedKeys, {'k2'});
      expect(edits.dirtyKeys, isEmpty);

      await edits.undo();
      expect(rows['k2'], _row('k2', 2, 'b'));
      expect(edits.isDirty, isFalse);
      expect(edits.removedKeys, isEmpty);
      expect(edits.dirtyKeys, isEmpty);

      await edits.redo();
      await edits.redo();
      expect(rows['k2'], _row('k2', 9, 'new'));
      expect(edits.removedKeys, isEmpty);
      expect(edits.dirtyKeys, {'k2'});

      await edits.revert();
      expect(rows.sourceItems, [_row('k1', 1, 'a'), _row('k2', 2, 'b')]);
      expect(edits.isDirty, isFalse);
      expect(edits.removedKeys, isEmpty);
      expect(edits.dirtyKeys, isEmpty);
    });

    test('restores accepted baseline cleanly when history overflows and when '
        'tmp was edited back to accepted values', () async {
      final rows = list([_row('k1', 1, 'a'), _row('k2', 2, 'b')]);
      final edits = CollectionEdits(rows);
      addTearDown(edits.dispose);

      edits
        ..remove('k2')
        ..add(_row('tmp', 9, 'b'))
        ..setFields([FieldChange('tmp', _qty, 2)]);
      expect(rows.rekey('tmp', _row('k2', 2, 'b')), isTrue);
      expect(edits.removedKeys, isEmpty);
      expect(edits.dirtyKeys, {'k2'});

      await edits.undo();
      expect(rows['k2']!.qty, 9);
      await edits.undo();
      expect(rows.containsKey('k2'), isFalse);
      expect(edits.removedKeys, {'k2'});
      await edits.undo();
      expect(rows['k2'], _row('k2', 2, 'b'));
      expect(edits.isDirty, isFalse);
      expect(edits.removedKeys, isEmpty);
      expect(edits.dirtyKeys, isEmpty);

      // With history eviction (maxEntries: 1), revert still restores k2.
      final rows2 = list([_row('k1', 1, 'a'), _row('k2', 2, 'b')]);
      final edits2 = CollectionEdits(rows2, maxEntries: 1);
      addTearDown(edits2.dispose);
      edits2
        ..remove('k2')
        ..add(_row('tmp', 9, 'new'));
      expect(rows2.rekey('tmp', _row('k2', 9, 'new')), isTrue);
      expect(edits2.removedKeys, isEmpty);
      expect(edits2.dirtyKeys, {'k2'});
      await edits2.revert();
      expect(rows2.sourceItems, [_row('k1', 1, 'a'), _row('k2', 2, 'b')]);
      expect(edits2.isDirty, isFalse);
    });

    test('moves key out of removedKeys even when removed key had prior field '
        'edits', () async {
      final rows = list([_row('k1', 1, 'a'), _row('k2', 2, 'b')]);
      final edits = CollectionEdits(rows);
      addTearDown(edits.dispose);

      edits
        ..setFields([FieldChange('k2', _qty, 5)])
        ..remove('k2')
        ..add(_row('tmp', 9, 'new'));
      expect(rows.rekey('tmp', _row('k2', 9, 'new')), isTrue);
      expect(edits.removedKeys, isEmpty);
      expect(edits.dirtyKeys, {'k2'});

      await edits.undo();
      expect(rows.containsKey('k2'), isFalse);
      expect(edits.removedKeys, {'k2'});

      await edits.undo();
      expect(rows['k2'], _row('k2', 5, 'b'));
      expect(edits.dirtyKeys, {'k2'});
      expect(edits.dirtyFieldsOf('k2'), {'qty'});

      await edits.undo();
      expect(rows['k2'], _row('k2', 2, 'b'));
      expect(edits.isDirty, isFalse);
      expect(edits.removedKeys, isEmpty);
      expect(edits.dirtyKeys, isEmpty);
    });
  });

  test('random edits, rows added with temporary keys, many keys', () async {
    final bad = <String>[];
    for (final seed in fuzzSeeds(3000)) {
      if (await _run(seed) case final String fault) bad.add(fault);
    }
    bad.sort((a, b) => a.length.compareTo(b.length));
    expect(bad.length, 0, reason: bad.take(4).join('\n\n'));
  });
}

Future<String?> _run(int seed) async {
  final random = Random(seed);
  final reuse = seed.isOdd;
  final a = CollectionController<_Row>(keyOf: (r) => r.id);
  final b = CollectionController<_Row>(keyOf: (r) => r.id);
  a.addAll([_row('1'), _row('2')]);
  b.addAll([_row('1'), _row('2')]);
  final ea = CollectionEdits(a);
  final eb = CollectionEdits(b);
  final log = <String>[];
  var next = 3;
  // Model ids that still have a temporary key in b.
  final temporary = <String>{};
  String idIn(int at, String id) =>
      at == 1 && temporary.contains(id) ? 'tmp$id' : id;
  String nameOf(String id) => id.startsWith('tmp') ? id.substring(3) : id;
  Object stateOf(CollectionController<_Row> c, CollectionEdits<_Row> e) => (
    [
      for (final r in c.sourceItems) '${nameOf(r.id)}:${r.qty}:${r.name}',
    ].join(' '),
    ([...c.selection.selectedKeys().map(nameOf)]..sort()).join(','),
    ([...e.dirtyKeys.map(nameOf)]..sort()).join(','),
    ([...e.removedKeys.map(nameOf)]..sort()).join(','),
    e.undoCount,
    e.redoCount,
  );

  try {
    for (var i = 0; i < 4 + random.nextInt(14); i++) {
      final known = [for (var k = 1; k < next; k++) '$k'];
      final id = known[random.nextInt(known.length)];
      final v = random.nextInt(4);
      final op = random.nextInt(13);
      Future<void> both(
        String name,
        FutureOr<void> Function(
          CollectionController<_Row>,
          CollectionEdits<_Row>,
          String Function(String),
        )
        f,
      ) async {
        log.add(name);
        await f(a, ea, (id) => idIn(0, id));
        await f(b, eb, (id) => idIn(1, id));
      }

      switch (op) {
        case 0 || 1:
          await both('$id.qty=$v', (_, e, k) {
            e.setFields([FieldChange(k(id), _qty, v)]);
          });
        case 2:
          await both('$id.name=$v', (_, e, k) {
            e.setFields([FieldChange(k(id), _name, '$v')]);
          });
        case 3:
          final other = known[random.nextInt(known.length)];
          await both('$id,$other=$v', (_, e, k) {
            e.transaction(() {
              e.setFields([FieldChange(k(id), _qty, v)]);
              e.setFields([FieldChange(k(other), _name, '$v')]);
            });
          });
        case 4 || 5:
          final id = '${next++}';
          temporary.add(id);
          final at = random.nextInt(a.sourceItems.length + 1);
          await both('insert $id at $at', (_, e, k) {
            e.insert(at, _row(k(id), v));
          });
        case 6:
          await both('remove $id', (_, e, k) => e.remove(k(id)));
        case 7:
          await both('undo', (_, e, _) => e.undo());
        case 8:
          await both('redo', (_, e, _) => e.redo());
        case 9:
          await both('select $id', (c, _, k) {
            if (c.containsKey(k(id))) c.selection.select(k(id));
          });
        case 10:
          final what = random.nextInt(4);
          if (what == 0) await both('accept', (_, e, _) => e.accept());
          if (what == 1) await both('revert', (_, e, _) => e.revert());
          if (what > 1 && reuse) {
            // The app adds the row itself.
            final id = '${next++}';
            temporary.add(id);
            await both('app adds $id', (c, _, k) => c.add(_row(k(id), v)));
          }
        default:
          final waiting = [
            for (final id in temporary)
              if (b.containsKey('tmp$id')) id,
          ];
          if (waiting.isEmpty) continue;
          final id = waiting[random.nextInt(waiting.length)];
          log.add('key of $id comes');
          final row = b['tmp$id']!;
          temporary.remove(id);
          b.rekey('tmp$id', _row(id, row.qty, row.name));
      }
      if (stateOf(a, ea) != stateOf(b, eb)) {
        return 'seed $seed: ${log.join('; ')}\n  right ${stateOf(a, ea)}\n'
            '  got   ${stateOf(b, eb)}';
      }
    }
  } on Object catch (e, s) {
    return 'seed $seed: ${log.join('; ')}\n  $e\n'
        '${'$s'.split('\n').take(6).join('\n')}';
  } finally {
    ea.dispose();
    eb.dispose();
    a.dispose();
    b.dispose();
  }
  return null;
}
