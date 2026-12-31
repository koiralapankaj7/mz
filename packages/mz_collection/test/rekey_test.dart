import 'dart:async';
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, String? parent, int qty});

_Row _row(String id, [int qty = 0, String? parent]) =>
    (id: id, parent: parent, qty: qty);

final _qty = ItemField<_Row>(
  id: 'qty',
  read: (row) => row.qty,
  write: (row, value) => _row(row.id, value! as int, row.parent),
);

void main() {
  CollectionController<_Row> list(
    List<_Row> rows, {
    bool isTree = false,
    FilterManager<_Row>? filter,
  }) {
    final controller = CollectionController<_Row>(
      keyOf: (row) => row.id,
      parentKeyOf: isTree ? (row) => row.parent : null,
      filter: filter,
    )..addAll(rows);
    addTearDown(controller.dispose);
    return controller;
  }

  List<String> idsOf(CollectionController<_Row> controller) => [
    for (final row in controller.sourceItems) row.id,
  ];

  test('the item goes on in its place, and the change is told once', () {
    final rows = list([_row('1'), _row('tmp'), _row('2')]);
    var told = 0;
    rows.addChangeListener(() => told++);
    expect(rows.rekey('tmp', _row('3', 7)), isTrue);
    expect(rows.sourceItems, [_row('1'), _row('3', 7), _row('2')]);
    expect(rows.containsKey('tmp'), isFalse);
    expect(told, 1);
  });

  test('an item that is not there changes nothing', () {
    final rows = list([_row('1')]);
    expect(rows.rekey('tmp', _row('3')), isFalse);
    expect(idsOf(rows), ['1']);
  });

  test('an item with the same key is updated', () {
    final rows = list([_row('1')]);
    rows
      ..addKeyListener((_, _) => fail('It has the same key'))
      ..rekey('1', _row('1', 5));
    expect(rows.sourceItems, [_row('1', 5)]);
  });

  test('one that has the new key already gives way', () {
    final rows = list([_row('1'), _row('3', 1), _row('2'), _row('tmp')]);
    rows.selection.select('3');
    rows.rekey('tmp', _row('3', 7));
    expect(rows.sourceItems, [_row('1'), _row('2'), _row('3', 7)]);
    expect(rows.selection.selectedKeys(), {'3'});
  });

  test('listeners hear which key became which before others hear of the '
      'change, until they are removed', () {
    final rows = list([_row('a'), _row('b')]);
    final told = <String>[];
    void onKey(String key, String newKey) => told.add('$key $newKey');
    rows
      ..addChangeListener(() => told.add('changed'))
      ..addKeyListener(onKey)
      ..rekey('a', _row('1'))
      ..removeKeyListener(onKey)
      ..rekey('b', _row('2'));
    expect(told, ['a 1', 'changed', 'changed']);
  });

  group('it stays selected', () {
    test('in each scope it was selected in, and in no other', () {
      final rows = list([_row('1'), _row('tmp')]);
      final selection = rows.selection
        ..select('tmp')
        ..select('tmp', scope: 'b')
        ..select('1', scope: 'c');
      var told = 0;
      selection.addChangeListener(() => told++);
      rows.rekey('tmp', _row('3'));
      expect(selection.selectedKeys(), {'3'});
      expect(selection.selectedKeys(scope: 'b'), {'3'});
      expect(selection.selectedKeys(scope: 'c'), {'1'});
      expect(told, 1);
    });

    test('with its item', () {
      final rows = list([_row('tmp')]);
      rows.selection.select('tmp', item: _row('tmp'));
      rows.rekey('tmp', _row('3', 7));
      expect(rows.selection.itemOf('3'), _row('3', 7));
      expect(rows.selection.itemOf('tmp'), isNull);
      rows.clear();
      expect(rows.selection.selectedKeys(), {'3'});
    });

    for (final isLeftOut in [true, false]) {
      test('among all, left out: $isLeftOut', () {
        final rows = list([_row('1'), _row('tmp')])..selectAll();
        if (isLeftOut) rows.selection.select('tmp', state: Tristate.no);
        rows.rekey('tmp', _row('3'));
        expect(rows.selection.isSelected('1'), isTrue);
        expect(rows.selection.isSelected('3'), !isLeftOut);
        expect(rows.selection.count, isLeftOut ? 1 : 2);
      });

      test('among all rows of the query, left out: $isLeftOut', () {
        final rows = list([_row('1'), _row('tmp')]);
        rows.selection.restoreState(
          SelectionSnapshot.allExcept({if (isLeftOut) 'tmp'}),
        );
        rows.rekey('tmp', _row('3'));
        expect(rows.selection.isSelected('3'), !isLeftOut);
        expect(rows.selection.isSelected('9'), isTrue);
      });
    }
  });

  test('its branch stays open or closed', () {
    final rows = list([
      _row('open'),
      _row('closed'),
      _row('a', 0, 'open'),
      _row('b', 0, '2'),
    ], isTree: true);
    rows
      ..setExpanded('open', expanded: true)
      ..setExpanded('closed', expanded: false)
      ..batch(() {
        rows
          ..rekey('open', _row('1'))
          ..rekey('closed', _row('2'))
          ..upsert(_row('a', 0, '1'));
      });
    expect(rows.isExpanded('1'), isTrue);
    expect(rows.isExpanded('2'), isFalse);
  });

  group('its edits', () {
    late CollectionController<_Row> rows;
    late CollectionEdits<_Row> edits;
    void edit(String key, int qty) =>
        edits.setFields([FieldChange(key, _qty, qty)]);

    setUp(() {
      rows = list([_row('1'), _row('tmp')]);
      edits = CollectionEdits(rows);
      addTearDown(edits.dispose);
    });

    test('are undone and redone, one by one', () async {
      edit('tmp', 1);
      edit('tmp', 2);
      await edits.undo();
      rows.rekey('tmp', _row('3', 1));
      await edits.redo();
      expect(rows['3'], _row('3', 2));
      await edits.undo();
      await edits.undo();
      expect(rows['3'], _row('3'));
      expect(edits.isDirty, isFalse);
    });

    test('are dirty until they are reverted', () async {
      edit('tmp', 1);
      rows.rekey('tmp', _row('3', 1));
      expect(edits.dirtyKeys, {'3'});
      expect(edits.dirtyFieldsOf('3'), {'qty'});
      await edits.revert();
      expect(rows['3'], _row('3'));
      expect(edits.isDirty, isFalse);
    });

    test('are taken back when they are refused', () {
      final written = <FieldChange<_Row>>[];
      edits = CollectionEdits(
        rows,
        write: (changes) {
          written.addAll(changes);
          for (final FieldChange(:key, :field, :value) in changes) {
            rows.update(key, (row) => field.write(row, value));
          }
        },
      );
      addTearDown(edits.dispose);
      edit('tmp', 1);
      rows.rekey('tmp', _row('3', 1));
      edits.forget([
        for (final change in written) change.withKey('3'),
      ], restore: () => rows.update('3', (_) => _row('3')));
      expect(edits.canUndo, isFalse);
      expect(edits.isDirty, isFalse);
    });

    test('are kept in a step with those of other rows', () async {
      edits.transaction(() {
        edit('1', 5);
        edit('tmp', 6);
      });
      rows.rekey('tmp', _row('3', 6));
      expect(edits.undoCount, 1);
      await edits.undo();
      expect(rows.sourceItems, [_row('1'), _row('3')]);
    });

    test('are no steps when a row with the key was edited too', () async {
      rows.add(_row('3'));
      edit('tmp', 1);
      edit('3', 2);
      rows.rekey('tmp', _row('3', 2));
      expect(edits.undoCount, 1);
      await edits.undo();
      expect(rows.sourceItems, [_row('1'), _row('3')]);
      expect(edits.isDirty, isFalse);
    });

    test('put back the row that they added', () async {
      edits.add(_row('new', 1));
      edit('new', 2);
      rows.rekey('new', _row('4', 2));
      expect(edits.dirtyKeys, {'4'});
      await edits.undo();
      await edits.undo();
      expect(idsOf(rows), ['1', 'tmp']);
      await edits.redo();
      expect(rows.sourceItems.last, _row('4', 1));
      await edits.redo();
      expect(rows.sourceItems.last, _row('4', 2));
      await edits.revert();
      expect(idsOf(rows), ['1', 'tmp']);
    });

    test('put it back where it was among the accepted ones', () async {
      edits.remove('1');
      rows.rekey('tmp', _row('3'));
      await edits.revert();
      expect(idsOf(rows), ['1', '3']);
    });
  });

  test('random edits end as they do when the key is right from the start, '
      'whenever it comes', () async {
    for (final seed in fuzzSeeds(300)) {
      await _run(seed);
    }
  });
}

/// Makes the same steps in two lists: in one the row 3 is there from the start,
/// in the other it gets that key at some time.
Future<void> _run(int seed) async {
  final random = Random(seed);
  final lists = [
    for (final id in ['3', 'tmp'])
      CollectionController<_Row>(keyOf: (row) => row.id)
        ..addAll([_row('1'), _row(id), _row('2')]),
  ];
  final edits = [for (final list in lists) CollectionEdits(list)];
  final steps = <String>[];
  final last = 2 + random.nextInt(12);
  final keyComes = random.nextInt(last);
  var key = 'tmp';
  Future<void> both(
    String name,
    FutureOr<void> Function(
      CollectionController<_Row> rows,
      CollectionEdits<_Row> edits,
      String Function(String key) idOf,
    )
    step,
  ) async {
    steps.add(name);
    await step(lists[0], edits[0], (id) => id);
    await step(lists[1], edits[1], (id) => id == '3' ? key : id);
  }

  Object stateOf(int at) {
    String nameOf(String id) => id == 'tmp' ? '3' : id;
    return {
      'rows': [
        for (final row in lists[at].sourceItems) (nameOf(row.id), row.qty),
      ],
      'selected': {...lists[at].selection.selectedKeys().map(nameOf)},
      'dirty': {...edits[at].dirtyKeys.map(nameOf)},
      'removed': {...edits[at].removedKeys.map(nameOf)},
      'steps': (edits[at].undoCount, edits[at].redoCount),
    };
  }

  for (var i = 0; i <= last; i++) {
    if (i == keyComes) {
      if (lists[1]['tmp'] case final row?) {
        steps.add('the key comes');
        lists[1].rekey('tmp', _row('3', row.qty));
        key = '3';
      }
    }
    final id = ['1', '2', '3', '3'][random.nextInt(4)];
    final value = random.nextInt(4);
    switch (random.nextInt(9)) {
      case 0 || 1 || 2:
        await both('$id = $value', (_, edits, idOf) {
          edits.setFields([FieldChange(idOf(id), _qty, value)]);
        });
      case 3:
        await both('1 and 3 = $value', (_, edits, idOf) {
          edits.setFields([
            for (final id in ['1', '3']) FieldChange(idOf(id), _qty, value),
          ]);
        });
      case 4:
        await both('undo', (_, edits, _) => edits.undo());
      case 5:
        await both('redo', (_, edits, _) => edits.redo());
      case 6:
        await both('select $id', (rows, _, idOf) {
          rows.selection.select(idOf(id));
        });
      case 7:
        // Without the key a row cannot get it any more.
        if (key == 'tmp' && id == '3') continue;
        await both('remove $id', (_, edits, idOf) => edits.remove(idOf(id)));
      case 8:
        random.nextBool()
            ? await both('accept', (_, edits, _) => edits.accept())
            : await both('revert', (_, edits, _) => edits.revert());
    }
    expect(stateOf(1), stateOf(0), reason: 'seed $seed: $steps');
  }
  for (final it in edits) {
    it.dispose();
  }
  for (final list in lists) {
    list.dispose();
  }
}
