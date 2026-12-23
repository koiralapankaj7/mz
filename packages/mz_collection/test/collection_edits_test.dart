import 'dart:async';
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

class _Item {
  _Item(this.id, this.name, this.qty);
  final String id;
  String name;
  int qty;
}

typedef _Row = ({String id, int qty});

void main() {
  CollectionController<_Item> mutable(List<_Item> items) {
    final controller = CollectionController<_Item>(keyOf: (i) => i.id)
      ..addAll(items);
    addTearDown(controller.dispose);
    return controller;
  }

  bool setQty(CollectionEdits<_Item> edits, String key, int qty) =>
      edits.setField(
        key,
        'qty',
        qty,
        read: (i) => i.qty,
        write: (i, v) => i..qty = v! as int,
      );

  test('field edits on mutable items: dirty, undo, redo', () async {
    final items = [_Item('1', 'a', 1), _Item('2', 'b', 2)];
    final edits = CollectionEdits(mutable(items));
    addTearDown(edits.dispose);
    expect(setQty(edits, '1', 5), isTrue);
    expect(setQty(edits, '1', 5), isFalse, reason: 'unchanged');
    expect(
      (items[0].qty, edits.isDirtyAt('1', 'qty'), edits.canUndo),
      (
        5,
        true,
        true,
      ),
    );
    await edits.undo();
    expect(
      (items[0].qty, edits.isDirtyAt('1'), edits.canRedo),
      (
        1,
        false,
        true,
      ),
    );
    await edits.redo();
    expect(items[0].qty, 5);
    expect(edits.dirtyKeys, {'1'});
  });

  test('nextStepFields names the fields of the next undo and redo', () async {
    final items = [_Item('1', 'a', 1), _Item('2', 'b', 2)];
    final edits = CollectionEdits(mutable(items));
    addTearDown(edits.dispose);
    expect(edits.nextStepFields(), isEmpty);
    edits.transaction(() {
      setQty(edits, '1', 5);
      edits.setField(
        '2',
        'name',
        'z',
        read: (i) => i.name,
        write: (i, v) => i..name = v! as String,
      );
    });
    expect(edits.nextStepFields().toSet(), {'qty', 'name'});
    expect(edits.nextStepFields(redo: true), isEmpty);
    await edits.undo();
    expect(edits.nextStepFields(), isEmpty);
    expect(edits.nextStepFields(redo: true).toSet(), {'qty', 'name'});
    await edits.redo();
    // A step of rows writes no field.
    edits.add(_Item('3', 'c', 3));
    expect(edits.nextStepFields(), isEmpty);
    expect(edits.canUndo, isTrue);
  });

  test('field edits on immutable items re-sort the collection', () async {
    final sort = SortManager<_Row>(
      options: [
        ValueSortOption<_Row, int>(id: 'q', sortIdentifier: (r) => r.qty),
      ],
    );
    final controller = CollectionController<_Row>(
      keyOf: (r) => r.id,
      sort: sort,
    )..addAll([(id: 'a', qty: 1), (id: 'b', qty: 2), (id: 'c', qty: 3)]);
    final edits = CollectionEdits(controller);
    addTearDown(() {
      edits.dispose();
      controller.dispose();
      sort.close();
    });
    edits.setField(
      'a',
      'qty',
      9,
      read: (r) => r.qty,
      write: (r, v) => (id: r.id, qty: v! as int),
    );
    expect([for (final r in controller.items) r.id], ['b', 'c', 'a']);
    await edits.undo();
    expect([for (final r in controller.items) r.id], ['a', 'b', 'c']);
  });

  test('transactions undo as one step; record covers custom edits', () async {
    final items = [_Item('1', 'a', 1), _Item('2', 'b', 2)];
    final edits = CollectionEdits(mutable(items));
    addTearDown(edits.dispose);
    edits.transaction(() {
      setQty(edits, '1', 10);
      setQty(edits, '2', 20);
    });
    final log = <String>[];
    log.add('x');
    edits.record(undo: () => log.remove('x'), redo: () => log.add('x'));
    await edits.undo();
    expect(log, isEmpty);
    await edits.undo();
    expect([for (final i in items) i.qty], [1, 2]);
    expect(edits.canUndo, isFalse);
  });

  test('row adds and removes are undoable and tracked', () async {
    final controller = mutable([_Item('1', 'a', 1), _Item('2', 'b', 2)]);
    final edits = CollectionEdits(controller);
    addTearDown(edits.dispose);
    edits.add(_Item('3', 'c', 3));
    final removed = edits.remove('1');
    expect(removed?.id, '1');
    expect(edits.dirtyKeys, {'3'});
    expect(edits.removedKeys, {'1'});
    await edits.undo();
    expect([for (final i in controller.sourceItems) i.id], ['1', '2', '3']);
    await edits.undo();
    expect(controller.containsKey('3'), isFalse);
    expect(edits.isDirty, isFalse);
  });

  test('an inserted row undoes and redoes at its index', () async {
    final controller = mutable([_Item('1', 'a', 1), _Item('2', 'b', 2)]);
    final edits = CollectionEdits(controller);
    addTearDown(edits.dispose);
    List<String> ids() => [for (final i in controller.sourceItems) i.id];
    expect(edits.insert(1, _Item('3', 'c', 3)), isTrue);
    expect(edits.insert(0, _Item('3', 'd', 4)), isFalse, reason: 'duplicate');
    expect(ids(), ['1', '3', '2']);
    expect(edits.dirtyKeys, {'3'});
    await edits.undo();
    expect(ids(), ['1', '2']);
    expect(edits.isDirty, isFalse);
    expect((edits.undoCount, edits.redoCount), (0, 1));
    await edits.redo();
    expect((edits.undoCount, edits.redoCount), (1, 0));
    expect(ids(), ['1', '3', '2']);
  });

  test(
    'accept clears dirty state; revert restores the accepted state',
    () async {
      final items = [_Item('1', 'a', 1)];
      final controller = mutable(items);
      final edits = CollectionEdits(controller);
      addTearDown(edits.dispose);
      setQty(edits, '1', 2);
      edits.accept();
      expect(edits.isDirty, isFalse);
      setQty(edits, '1', 3);
      edits.add(_Item('2', 'b', 2));
      await edits.revert();
      expect(items[0].qty, 2, reason: 'back to the accepted value');
      expect(controller.containsKey('2'), isFalse);
      expect(edits.canUndo, isFalse);
    },
  );

  group('overlapping undo and redo', () {
    List<String> ids(CollectionController<_Item> c) => [
      for (final i in c.sourceItems) i.id,
    ];

    test('undo called twice without awaiting undoes two steps', () async {
      final controller = mutable([_Item('1', 'a', 1)]);
      final edits = CollectionEdits(controller);
      addTearDown(edits.dispose);
      edits
        ..add(_Item('2', 'b', 2))
        ..add(_Item('3', 'c', 3));
      final first = edits.undo();
      final second = edits.undo();
      await Future.wait([first, second]);
      expect(ids(controller), ['1']);
      expect(edits.canUndo, isFalse);
      expect(edits.isDirty, isFalse);
      await Future.wait([edits.redo(), edits.redo()]);
      expect(ids(controller), ['1', '2', '3']);
    });

    test('an edit while an undo is in flight is recorded after it', () async {
      final controller = mutable([_Item('1', 'a', 1), _Item('2', 'b', 2)]);
      final edits = CollectionEdits(controller);
      addTearDown(edits.dispose);
      setQty(edits, '1', 5);
      final undone = edits.undo();
      expect(controller['1']!.qty, 1, reason: 'the undo applies at once');
      expect(edits.remove('2')?.id, '2');
      await undone;
      expect(ids(controller), ['1']);
      expect(edits.removedKeys, {'2'});
      expect(edits.canRedo, isFalse, reason: 'the new step clears redo');
      await edits.undo();
      expect(ids(controller), ['1', '2']);
      expect(controller['1']!.qty, 1);
      expect(edits.isDirty, isFalse);
    });

    test('revert while an undo is in flight runs after it', () async {
      final controller = mutable([_Item('1', 'a', 1)]);
      final edits = CollectionEdits(controller);
      addTearDown(edits.dispose);
      setQty(edits, '1', 2);
      setQty(edits, '1', 3);
      await Future.wait([edits.undo(), edits.revert()]);
      expect(controller['1']!.qty, 1);
      expect(edits.isDirty, isFalse);
      expect(edits.canUndo || edits.canRedo, isFalse);
    });

    test('an undo asked for by a step follows it, and dispose drops it', () {
      for (final disposes in [false, true]) {
        final controller = mutable([_Item('1', 'a', 1)]);
        final edits = CollectionEdits(controller);
        addTearDown(edits.dispose);
        edits
          ..add(_Item('2', 'b', 2))
          ..record(
            undo: () {
              unawaited(edits.undo());
              expect(ids(controller), ['1', '2'], reason: 'not in the middle');
              if (disposes) edits.dispose();
            },
            redo: () {},
          );
        unawaited(edits.undo());
        expect(ids(controller), disposes ? ['1', '2'] : ['1']);
      }
    });

    test('a step that throws fails its own future only', () async {
      final controller = mutable([_Item('1', 'a', 1)]);
      final edits = CollectionEdits(controller);
      addTearDown(edits.dispose);
      var fails = true;
      edits
        ..add(_Item('2', 'b', 2))
        ..record(
          undo: () => fails ? throw StateError('no') : null,
          redo: () {},
        );
      await expectLater(edits.undo(), throwsStateError);
      expect(edits.undoCount, 2);
      fails = false;
      await edits.revert();
      expect(ids(controller), ['1']);
    });

    for (final (grouped, limit) in [(false, 100), (true, 100), (true, 1)]) {
      test('a step that failed goes on where it stopped, in a transaction: '
          '$grouped, history of $limit', () async {
        final edits = CollectionEdits(
          mutable([_Item('1', 'a', 1)]),
          maxEntries: limit,
        );
        addTearDown(edits.dispose);
        final counts = [0, 0, 0];
        int? failing;
        void step(int i, int change) {
          if (i == failing) throw StateError('no');
          counts[i] += change;
        }

        void record() {
          for (final i in [0, 1, 2]) {
            edits.record(undo: () => step(i, -1), redo: () => step(i, 1));
            step(i, 1);
          }
        }

        Future<void> failOnce(Future<void> Function() move) async {
          failing = 1;
          await expectLater(move(), throwsStateError);
          failing = null;
          await move();
        }

        Future<void> undoAll() async {
          while (edits.canUndo) {
            await edits.undo();
          }
        }

        grouped ? edits.transaction(record) : record();
        edits.accept();
        if (grouped) {
          await failOnce(edits.undo);
          expect(counts, [0, 0, 0]);
          await failOnce(edits.redo);
          expect(counts, [1, 1, 1]);
        }
        await undoAll();
        expect(counts, [0, 0, 0]);
        edits.record(undo: () {}, redo: () {});
        if (limit == 1) edits.record(undo: () {}, redo: () {});
        await failOnce(edits.revert);
        expect(counts, [1, 1, 1]);
        expect(edits.isDirty, isFalse);
      });
    }

    test('revert notifies the controller once, and an edit a listener makes '
        'then is a new one', () async {
      final controller = mutable([_Item('1', 'a', 1), _Item('2', 'b', 2)]);
      final edits = CollectionEdits(controller);
      addTearDown(edits.dispose);
      setQty(edits, '1', 5);
      edits.remove('2');
      var told = 0;
      void listener() {
        if (++told > 1) return;
        expect(ids(controller), ['1', '2']);
        expect(controller['1']!.qty, 1);
        setQty(edits, '1', 7);
      }

      controller.addListener(listener);
      await edits.revert();
      controller.removeListener(listener);
      expect(told, 2, reason: 'the revert and the edit');
      expect(edits.dirtyKeys, {'1'});
      expect(edits.undoCount, 1);
      await edits.revert();
      expect(controller['1']!.qty, 1);
    });
  });

  group('history bounds', () {
    test('rejects non-positive maxEntries', () {
      final controller = mutable([_Item('1', 'a', 1)]);
      expect(
        () => CollectionEdits(controller, maxEntries: 0),
        throwsArgumentError,
      );
      expect(
        () => CollectionEdits(controller, maxEntries: -1),
        throwsArgumentError,
      );
    });

    test('evicts oldest entry when exceeding maxEntries', () async {
      final items = [_Item('1', 'a', 1)];
      final edits = CollectionEdits(mutable(items), maxEntries: 2);
      addTearDown(edits.dispose);
      setQty(edits, '1', 2);
      setQty(edits, '1', 3);
      setQty(edits, '1', 4);
      expect(edits.undoCount, 2);
      await edits.undo();
      expect(items[0].qty, 3);
      await edits.undo();
      expect(items[0].qty, 2);
      expect(edits.canUndo, isFalse);
    });
  });

  test('revert restores the accepted rows, order and values after any steps, '
      'however short the history', () async {
    const seeds = int.fromEnvironment('FUZZ_SEEDS', defaultValue: 2000);
    const from = int.fromEnvironment('FUZZ_FROM');
    for (var seed = from; seed < from + seeds; seed++) {
      final random = Random(seed);
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll([for (var i = 0; i < 8; i++) (id: '$i', qty: i)]);
      final edits = CollectionEdits(
        controller,
        maxEntries: 1 + random.nextInt(6),
      );
      List<_Row> rows() => controller.sourceItems.toList();
      String anyKey() => '${random.nextInt(12)}';
      // Half of the calls are not awaited, so the next step overlaps them.
      Future<void> step() async {
        switch (random.nextInt(10)) {
          case 0 || 1 || 2:
            edits.remove(anyKey());
          case 3:
            edits.add((id: anyKey(), qty: random.nextInt(9)));
          case 4:
            final key = anyKey();
            edits.insert(
              random.nextInt(controller.length + 1),
              (id: key, qty: int.parse(key)),
            );
          case 5 || 6:
            edits.setField(
              anyKey(),
              'qty',
              random.nextInt(9),
              read: (r) => r.qty,
              write: (r, v) => (id: r.id, qty: v! as int),
            );
          case 7:
            final undone = edits.undo();
            if (random.nextBool()) await undone;
          case 8:
            final redone = edits.redo();
            if (random.nextBool()) await redone;
          case 9:
            if (random.nextInt(4) > 0) break;
            final reverted = edits.revert();
            if (random.nextBool()) await reverted;
        }
      }

      var accepted = rows();
      for (var round = 0; round < 3; round++) {
        for (var i = random.nextInt(20); i > 0; i--) {
          await step();
        }
        if (random.nextBool()) {
          edits.accept();
          accepted = rows();
          for (var i = random.nextInt(20); i > 0; i--) {
            await step();
          }
        }
        await edits.revert();
        expect(rows(), accepted, reason: 'seed $seed, round $round');
        expect(edits.isDirty, isFalse);
      }
      edits.dispose();
      controller.dispose();
    }
  });
}
