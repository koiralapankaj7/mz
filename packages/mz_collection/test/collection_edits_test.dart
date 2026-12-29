import 'dart:async';
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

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

    test('a revert that failed goes on where it stopped', () async {
      final edits = CollectionEdits(mutable([_Item('1', 'a', 1)]));
      addTearDown(edits.dispose);
      final counts = [0, 0];
      var fails = false;
      for (final i in [0, 1]) {
        edits.record(
          undo: () => counts[i]--,
          redo: () {
            if (i == 1 && fails) throw StateError('no');
            counts[i]++;
          },
        );
        counts[i]++;
      }
      edits.accept();
      await edits.undo();
      await edits.undo();
      edits.record(undo: () {}, redo: () {});
      expect(counts, [0, 0]);
      fails = true;
      await expectLater(edits.revert(), throwsStateError);
      fails = false;
      await edits.revert();
      expect(counts, [1, 1]);
      expect(edits.isDirty, isFalse);
    });

    group('a transaction whose callback throws', () {
      late CollectionController<_Item> controller;
      late CollectionEdits<_Item> edits;
      late List<int> counts;
      int? failing;

      // Three custom steps around two edits of rows.
      void record() => edits.transaction(() {
        for (final i in [0, 1, 2]) {
          void step(int change) {
            if (i == failing) throw StateError('no');
            counts[i] += change;
          }

          edits.record(undo: () => step(-1), redo: () => step(1));
          step(1);
          if (i == 0) setQty(edits, '1', 5);
          if (i == 1) edits.add(_Item('2', 'b', 2));
        }
      });

      (List<int>, List<(String, int)>) state() =>
          ([...counts], [for (final i in controller.items) (i.id, i.qty)]);
      const before = ([0, 0, 0], [('1', 1)]);
      const after = ([1, 1, 1], [('1', 5), ('2', 2)]);
      final isBefore = equals(before.toString());
      final isAfter = equals(after.toString());

      Future<void> fail(Future<void> Function() move) async {
        failing = 1;
        await expectLater(move(), throwsStateError);
        failing = null;
      }

      for (final limit in [1, 100]) {
        void setUpEdits() {
          controller = mutable([_Item('1', 'a', 1)]);
          edits = CollectionEdits(controller, maxEntries: limit);
          addTearDown(edits.dispose);
          counts = [0, 0, 0];
          record();
          expect('${state()}', isAfter);
        }

        test('is undone and redone whole when tried again ($limit)', () async {
          setUpEdits();
          await fail(edits.undo);
          expect('${state()}', isAfter);
          await edits.undo();
          expect('${state()}', isBefore);
          await fail(edits.redo);
          expect('${state()}', isBefore);
          await edits.redo();
          expect('${state()}', isAfter);
        });

        test('leaves revert and accept a whole step ($limit)', () async {
          setUpEdits();
          edits.accept();
          await fail(edits.undo);
          await edits.revert();
          expect('${state()}', isAfter);
          expect(edits.isDirty, isFalse);

          setUpEdits();
          await fail(edits.undo);
          edits.accept();
          await edits.revert();
          expect('${state()}', isAfter);

          setUpEdits();
          await edits.undo();
          edits.accept();
          await fail(edits.redo);
          await edits.revert();
          expect('${state()}', isBefore);
          expect(edits.isDirty, isFalse);
        });

        test('is reverted whole behind new edits ($limit)', () async {
          setUpEdits();
          edits.accept();
          await edits.undo();
          for (var i = 0; i <= limit % 100; i++) {
            edits.record(undo: () {}, redo: () {});
          }
          await fail(edits.revert);
          await edits.revert();
          expect('${state()}', isAfter);
          expect(edits.isDirty, isFalse);
        });
      }

      group('and cannot be put back', () {
        // What the listeners saw last: whether both ways are open.
        bool? toldRedo;

        // Three custom steps around two rows, left half done by a failed undo
        // or redo: the first step stands, after the undo with its row.
        Future<void> halfDone({required bool redo, bool accept = true}) async {
          final uncaught = <Object>[];
          Object? thrown;
          await runZonedGuarded(() async {
            controller = mutable([_Item('1', 'a', 1)]);
            edits = CollectionEdits(controller);
            addTearDown(edits.dispose);
            counts = [0, 0, 0];
            int? failingUndo;
            int? failingRedo;
            edits.transaction(() {
              for (final i in [0, 1, 2]) {
                edits.record(
                  undo: () {
                    if (i == failingUndo) throw StateError('undo');
                    counts[i]--;
                  },
                  redo: () {
                    if (i == failingRedo) throw StateError('redo');
                    counts[i]++;
                  },
                );
                counts[i]++;
                if (i < 2) edits.add(_Item('${i + 2}', 'b', i + 2));
              }
            });
            if (redo) await edits.undo();
            if (accept) edits.accept();
            failingUndo = 0;
            failingRedo = 1;
            toldRedo = null;
            edits.addListener(() => toldRedo = edits.canUndo && edits.canRedo);
            try {
              await (redo ? edits.redo() : edits.undo());
            } on Object catch (error) {
              thrown = error;
            }
            failingUndo = failingRedo = null;
          }, (error, _) => uncaught.add(error));
          expect(thrown, isStateError);
          expect(uncaught, [isStateError]);
          expect(
            '${state()}',
            redo ? '([1, 0, 0], [(1, 1)])' : '([1, 0, 0], [(1, 1), (2, 2)])',
          );
        }

        const whole = '([1, 1, 1], [(1, 1), (2, 2), (3, 3)])';
        const none = '([0, 0, 0], [(1, 1)])';
        for (final redo in [false, true]) {
          final name = redo ? 'redo' : 'undo';

          test('can be undone and redone from there after $name', () async {
            await halfDone(redo: redo, accept: false);
            await edits.undo();
            expect('${state()}', none);
            await edits.redo();
            await edits.redo();
            expect('${state()}', whole);
          });

          test('is reverted to the accepted state after $name', () async {
            await halfDone(redo: redo);
            await edits.revert();
            expect('${state()}', redo ? none : whole);
            expect(edits.isDirty, isFalse);

            // Also behind a new edit.
            await halfDone(redo: redo);
            setQty(edits, '1', 5);
            await edits.revert();
            expect('${state()}', redo ? none : whole);
            expect(edits.isDirty, isFalse);
          });

          test('tells the listeners after $name', () async {
            await halfDone(redo: redo);
            expect(edits.canUndo, isTrue);
            expect(edits.canRedo, isTrue);
            expect(toldRedo, isTrue);
          });

          test('is what an accept keeps after $name', () async {
            await halfDone(redo: redo);
            final (kept, rows) = state();
            edits.accept();
            await edits.revert();
            expect('${state()}', '${(kept, rows)}');
            setQty(edits, '1', 7);
            await edits.revert();
            expect('${state()}', '${(kept, rows)}');
            expect(edits.isDirty, isFalse);
          });
        }
      });

      for (final revert in [false, true]) {
        test('is finished by the next ${revert ? 'revert' : 'undo'} when it '
            'cannot be put back', () async {
          final uncaught = <Object>[];
          await runZonedGuarded(() async {
            counts = [0, 0];
            controller = mutable([_Item('1', 'a', 1)]);
            edits = CollectionEdits(controller);
            var broken = false;
            edits.transaction(() {
              for (final i in [0, 1]) {
                edits.record(
                  undo: () {
                    if (broken && i == 0) throw StateError('undo');
                    counts[i]--;
                  },
                  redo: () {
                    if (broken) throw StateError('redo');
                    counts[i]++;
                  },
                );
                counts[i]++;
                if (i == 0) edits.add(_Item('2', 'b', 2));
              }
            });
            if (revert) edits.accept();
            broken = true;
            await expectLater(
              edits.undo(),
              throwsA(isA<StateError>().having((e) => e.message, 'it', 'undo')),
            );
            broken = false;
            await (revert ? edits.revert() : edits.undo());
            expect(counts, revert ? [1, 1] : [0, 0]);
            expect(controller.items, hasLength(revert ? 2 : 1));
            expect(edits.isDirty, isFalse);
            edits.dispose();
          }, (error, _) => uncaught.add(error));
          expect(uncaught, [
            isA<StateError>().having((e) => e.message, 'it', 'redo'),
          ]);
        });
      }
    });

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
    for (final seed in fuzzSeeds(2000)) {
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

  group('external mutations with returned, replaced, and removed rows', () {
    CollectionController<_Row> rowsController(List<_Row> items) {
      final controller = CollectionController<_Row>(keyOf: (r) => r.id)
        ..addAll(items);
      addTearDown(controller.dispose);
      return controller;
    }

    bool setRowQty(CollectionEdits<_Row> edits, String key, int qty) =>
        edits.setField(
          key,
          'qty',
          qty,
          read: (r) => r.qty,
          write: (r, v) => (id: r.id, qty: v! as int),
        );

    for (final (label, externalRemove)
        in <(String, void Function(CollectionController<_Row>))>[
          ('controller.remove', (c) => c.remove('a')),
          ('controller.replaceAll', (c) => c.replaceAll([(id: 'b', qty: 2)])),
          ('controller.clear', (c) => c.clear()),
        ]) {
      test('revert does not throw or wedge after remove + re-add and external '
          '$label (full history)', () async {
        const taskA = (id: 'a', qty: 1);
        const taskB = (id: 'b', qty: 2);
        final controller = rowsController([taskA, taskB]);
        final edits = CollectionEdits<_Row>(controller);
        addTearDown(edits.dispose);

        edits
          ..remove('a')
          ..add(taskA);
        externalRemove(controller);

        await edits.revert();

        expect(
          controller.sourceItems,
          label == 'controller.clear' ? [taskA] : [taskA, taskB],
        );
        expect(edits.isDirty, isFalse);
        expect(edits.dirtyKeys, isEmpty);
        expect(edits.removedKeys, isEmpty);
        expect(edits.canUndo, isFalse);
        expect(edits.canRedo, isFalse);

        // Subsequent edits and revert are not wedged.
        setRowQty(edits, 'a', 99);
        await edits.revert();
        expect(controller['a']!.qty, 1);
        expect(edits.isDirty, isFalse);
      });
    }

    test('revert handles reordered row (remove + insert, separate and '
        'transactional) after external removal', () async {
      for (final grouped in [false, true]) {
        const taskA = (id: 'a', qty: 1);
        const taskB = (id: 'b', qty: 2);
        final controller = rowsController([taskA, taskB]);
        final edits = CollectionEdits<_Row>(controller);
        addTearDown(edits.dispose);

        if (grouped) {
          edits.transaction(() {
            edits
              ..remove('a')
              ..insert(1, taskA);
          });
        } else {
          edits
            ..remove('a')
            ..insert(1, taskA);
        }
        controller.remove('a');

        await edits.revert();

        expect(controller.sourceItems, [taskA, taskB]);
        expect(edits.isDirty, isFalse);
        expect(edits.dirtyKeys, isEmpty);
        expect(edits.removedKeys, isEmpty);
        await edits.revert();
        expect(controller.sourceItems, [taskA, taskB]);
      }
    });

    test('revert does not throw or wedge when history is evicted '
        '(maxEntries: 1)', () async {
      const taskA = (id: 'a', qty: 1);
      const taskB = (id: 'b', qty: 2);

      // Step 1 (remove) evicted, Step 2 (add) still in history.
      final c1 = rowsController([taskA, taskB]);
      final e1 = CollectionEdits<_Row>(c1, maxEntries: 1);
      addTearDown(e1.dispose);
      e1
        ..remove('a')
        ..add(taskA);
      c1.remove('a');

      await e1.revert();
      expect(c1.sourceItems, [taskA, taskB]);
      expect(e1.isDirty, isFalse);
      expect(e1.dirtyKeys, isEmpty);
      expect(e1.removedKeys, isEmpty);
      expect(e1.canUndo, isFalse);
      expect(e1.canRedo, isFalse);
      await e1.revert();

      // Both Step 1 (remove) and Step 2 (add) evicted by a later field edit.
      final c2 = rowsController([taskA, taskB]);
      final e2 = CollectionEdits<_Row>(c2, maxEntries: 1);
      addTearDown(e2.dispose);
      e2
        ..remove('a')
        ..add(taskA);
      setRowQty(e2, 'b', 20);
      c2.remove('a');

      await e2.revert();
      expect(c2.sourceItems, [taskB]);
      expect(e2.isDirty, isFalse);
      expect(e2.dirtyKeys, isEmpty);
      expect(e2.removedKeys, isEmpty);
      expect(e2.canUndo, isFalse);
      expect(e2.canRedo, isFalse);

      // Subsequent revert works cleanly.
      setRowQty(e2, 'b', 30);
      await e2.revert();
      expect(c2.sourceItems, [taskB]);
      expect(e2.isDirty, isFalse);
    });

    test('nullable T? revert does not insert spurious null after external '
        'removal', () async {
      String keyOf(String? s) => s ?? '~';

      // Full history.
      final cFull = CollectionController<String?>(keyOf: keyOf)
        ..addAll(['a', 'b']);
      addTearDown(cFull.dispose);
      final eFull = CollectionEdits<String?>(cFull);
      addTearDown(eFull.dispose);
      eFull
        ..remove('a')
        ..add('a');
      cFull.remove('a');
      await eFull.revert();
      expect(cFull.sourceItems, ['a', 'b']);
      expect(cFull.containsKey('~'), isFalse);
      expect(eFull.isDirty, isFalse);
      await eFull.revert();

      // Evicted history: both row steps evicted so _restoreRows sees _returned.
      final cNull = CollectionController<String?>(
        keyOf: (s) => s == null ? '~' : s.split(':').first,
      )..addAll(['a:1', 'b:1']);
      addTearDown(cNull.dispose);
      final eNull = CollectionEdits<String?>(cNull, maxEntries: 1);
      addTearDown(eNull.dispose);
      eNull
        ..remove('a')
        ..add('a:1')
        ..setField(
          'b',
          'v',
          'b:2',
          read: (s) => s,
          write: (_, v) => v as String?,
        );
      cNull.remove('a');

      await eNull.revert();
      expect(cNull.sourceItems, ['b:1']);
      expect(cNull.containsKey('~'), isFalse);
      expect(eNull.isDirty, isFalse);
      await eNull.revert();
      expect(cNull.sourceItems, ['b:1']);

      // A genuine null item ('~') that IS present still restores its order.
      final cRealNull = CollectionController<String?>(
        keyOf: (s) => s == null ? '~' : s.split(':').first,
      )..addAll([null, 'b:1']);
      addTearDown(cRealNull.dispose);
      final eRealNull = CollectionEdits<String?>(cRealNull, maxEntries: 1);
      addTearDown(eRealNull.dispose);
      eRealNull
        ..remove('~')
        ..add(null)
        ..setField(
          'b',
          'v',
          'b:2',
          read: (s) => s,
          write: (_, v) => v as String?,
        );
      expect(cRealNull.sourceItems, ['b:2', null]);
      await eRealNull.revert();
      expect(cRealNull.sourceItems, [null, 'b:1']);
      expect(eRealNull.isDirty, isFalse);

      // Genuine null item removed + re-added, history evicted, then externally
      // removed: revert leaves remaining rows without re-inserting null.
      final cRealNullGone = CollectionController<String?>(
        keyOf: (s) => s == null ? '~' : s.split(':').first,
      )..addAll([null, 'b:1']);
      addTearDown(cRealNullGone.dispose);
      final eRealNullGone = CollectionEdits<String?>(
        cRealNullGone,
        maxEntries: 1,
      );
      addTearDown(eRealNullGone.dispose);
      eRealNullGone
        ..remove('~')
        ..add(null)
        ..setField(
          'b',
          'v',
          'b:2',
          read: (s) => s,
          write: (_, v) => v as String?,
        );
      cRealNullGone.remove('~');
      await eRealNullGone.revert();
      expect(cRealNullGone.sourceItems, ['b:1']);
      expect(cRealNullGone.containsKey('~'), isFalse);
      expect(eRealNullGone.isDirty, isFalse);
    });

    test('revert restores original baseline when row was modified before '
        're-add (_replaced) and externally removed', () async {
      const taskA = (id: 'a', qty: 1);
      const taskAMod = (id: 'a', qty: 9);
      const taskB = (id: 'b', qty: 2);

      for (final maxEntries in [100, 1]) {
        final controller = rowsController([taskA, taskB]);
        final edits = CollectionEdits<_Row>(controller, maxEntries: maxEntries);
        addTearDown(edits.dispose);

        edits
          ..remove('a')
          ..add(taskAMod);
        if (maxEntries == 1) setRowQty(edits, 'b', 20);
        controller.remove('a');

        await edits.revert();
        expect(
          controller.sourceItems,
          [taskA, taskB],
          reason: 'maxEntries: $maxEntries',
        );
        expect(edits.isDirty, isFalse);
        expect(edits.dirtyKeys, isEmpty);
        expect(edits.removedKeys, isEmpty);
        await edits.revert();
      }
    });

    test('revert handles field edit before remove + re-add and external '
        'removal', () async {
      const taskA = (id: 'a', qty: 1);
      const taskA5 = (id: 'a', qty: 5);
      const taskA9 = (id: 'a', qty: 9);
      const taskB = (id: 'b', qty: 2);

      // Re-added with same modified item (goes through _returned + _originals).
      final c1 = rowsController([taskA, taskB]);
      final e1 = CollectionEdits<_Row>(c1);
      addTearDown(e1.dispose);
      setRowQty(e1, 'a', 5);
      e1
        ..remove('a')
        ..add(taskA5);
      c1.remove('a');
      await e1.revert();
      expect(c1.sourceItems, [taskA, taskB]);
      expect(e1.isDirty, isFalse);

      // Re-added with a different item (goes through _replaced with
      // baselineFields) for both full and evicted history.
      for (final maxEntries in [100, 1]) {
        final c2 = rowsController([taskA, taskB]);
        final e2 = CollectionEdits<_Row>(c2, maxEntries: maxEntries);
        addTearDown(e2.dispose);
        setRowQty(e2, 'a', 5);
        e2
          ..remove('a')
          ..add(taskA9);
        if (maxEntries == 1) setRowQty(e2, 'b', 20);
        c2.remove('a');
        await e2.revert();
        expect(
          c2.sourceItems,
          [taskA, taskB],
          reason: 'maxEntries: $maxEntries',
        );
        expect(e2.isDirty, isFalse);
      }
    });

    test('normal undo and redo stay consistent after external removal or '
        're-insertion', () async {
      const taskA = (id: 'a', qty: 1);
      const taskAMod = (id: 'a', qty: 9);
      const taskB = (id: 'b', qty: 2);
      const taskC = (id: 'c', qty: 3);

      // 1. remove + re-add same item + external remove -> undo/redo twice.
      final c1 = rowsController([taskA, taskB]);
      final e1 = CollectionEdits<_Row>(c1);
      addTearDown(e1.dispose);
      e1
        ..remove('a')
        ..add(taskA);
      c1.remove('a');

      await e1.undo();
      expect(c1.sourceItems, [taskB]);
      expect(e1.removedKeys, {'a'});
      expect(e1.dirtyKeys, isEmpty);
      expect(e1.isDirty, isTrue);

      await e1.undo();
      expect(c1.sourceItems, [taskA, taskB]);
      expect(e1.removedKeys, isEmpty);
      expect(e1.dirtyKeys, isEmpty);
      expect(e1.isDirty, isFalse);

      await e1.redo();
      expect(c1.sourceItems, [taskB]);
      expect(e1.removedKeys, {'a'});
      expect(e1.isDirty, isTrue);

      await e1.redo();
      expect(c1.sourceItems, [taskB, taskA]);
      expect(e1.removedKeys, isEmpty);
      expect(e1.dirtyKeys, isEmpty);
      expect(e1.isDirty, isFalse);

      // 2. remove + re-add modified item + external remove -> undo, undo.
      final c2 = rowsController([taskA, taskB]);
      final e2 = CollectionEdits<_Row>(c2);
      addTearDown(e2.dispose);
      e2
        ..remove('a')
        ..add(taskAMod);
      c2.remove('a');

      await e2.undo();
      expect(c2.sourceItems, [taskB]);
      expect(e2.removedKeys, {'a'});
      expect(e2.dirtyKeys, isEmpty);

      await e2.undo();
      expect(c2.sourceItems, [taskA, taskB]);
      expect(e2.removedKeys, isEmpty);
      expect(e2.dirtyKeys, isEmpty);
      expect(e2.isDirty, isFalse);

      // 3. newly added row externally removed -> undo clears dirtyKeys.
      final c3 = rowsController([taskA, taskB]);
      final e3 = CollectionEdits<_Row>(c3);
      addTearDown(e3.dispose);
      e3.add(taskC);
      c3.remove('c');
      await e3.undo();
      expect(c3.sourceItems, [taskA, taskB]);
      expect(e3.dirtyKeys, isEmpty);
      expect(e3.removedKeys, isEmpty);
      expect(e3.isDirty, isFalse);
      await e3.redo();
      expect(c3.sourceItems, [taskA, taskB, taskC]);
      expect(e3.dirtyKeys, {'c'});

      // 4. removed row externally added back -> undo clears removedKeys.
      final c4 = rowsController([taskA, taskB]);
      final e4 = CollectionEdits<_Row>(c4);
      addTearDown(e4.dispose);
      e4.remove('a');
      c4.add(taskAMod);
      await e4.undo();
      expect(e4.removedKeys, isEmpty);
      expect(e4.dirtyKeys, {'a'});
      expect(e4.isDirty, isTrue);
      await e4.redo();
      expect(c4.sourceItems, [taskB]);
      expect(e4.removedKeys, {'a'});
      expect(e4.dirtyKeys, isEmpty);

      // 5. removed row externally added back and field-edited with evicted
      // history does not overlap dirtyKeys/removedKeys and reverts to baseline.
      final c5 = rowsController([taskA, taskB]);
      final e5 = CollectionEdits<_Row>(c5, maxEntries: 1);
      addTearDown(e5.dispose);
      e5.remove('a');
      c5.add((id: 'a', qty: 50));
      setRowQty(e5, 'a', 99);
      expect(e5.dirtyKeys.intersection(e5.removedKeys), isEmpty);
      setRowQty(e5, 'b', 20);
      await e5.revert();
      expect(c5.sourceItems, [taskA, taskB]);
      expect(e5.isDirty, isFalse);
      expect(e5.dirtyKeys, isEmpty);
      expect(e5.removedKeys, isEmpty);
    });

    test('direct edits.add after external removal of a returned or replaced '
        'row keeps tracking disjoint and revertable', () async {
      const taskA = (id: 'a', qty: 1);
      const taskA2 = (id: 'a', qty: 2);
      const taskA3 = (id: 'a', qty: 3);
      const taskB = (id: 'b', qty: 2);

      // Returned row externally removed, then re-added directly via edits.add.
      for (final maxEntries in [100, 1]) {
        final c1 = rowsController([taskA, taskB]);
        final e1 = CollectionEdits<_Row>(c1, maxEntries: maxEntries);
        addTearDown(e1.dispose);
        e1
          ..remove('a')
          ..add(taskA);
        c1.remove('a');
        e1.add(taskA2);

        await e1.revert();
        expect(c1.sourceItems, [taskB], reason: 'maxEntries: $maxEntries');
        expect(e1.isDirty, isFalse);
        expect(e1.dirtyKeys, isEmpty);
        expect(e1.removedKeys, isEmpty);
      }

      // Replaced row externally removed, then re-added directly via edits.add.
      for (final maxEntries in [100, 1]) {
        final c2 = rowsController([taskA, taskB]);
        final e2 = CollectionEdits<_Row>(c2, maxEntries: maxEntries);
        addTearDown(e2.dispose);
        e2
          ..remove('a')
          ..add(taskA2);
        c2.remove('a');
        e2.add(taskA3);
        expect(e2.removedKeys, isEmpty);
        expect(e2.dirtyKeys, {'a'});

        await e2.revert();
        expect(
          c2.sourceItems,
          [taskA, taskB],
          reason: 'maxEntries: $maxEntries',
        );
        expect(e2.isDirty, isFalse);
        expect(e2.dirtyKeys, isEmpty);
        expect(e2.removedKeys, isEmpty);
      }

      // Evicted replaced row rekeyed onto an externally-removed accepted key
      // does not leave the new key in both _added and _returned.
      const taskC = (id: 'c', qty: 3);
      final c3 = rowsController([taskA, taskB, taskC]);
      final e3 = CollectionEdits<_Row>(c3, maxEntries: 1);
      addTearDown(e3.dispose);
      e3
        ..remove('b')
        ..add((id: 'b', qty: 20));
      setRowQty(e3, 'a', 10);
      c3
        ..remove('c')
        ..rekey('b', (id: 'c', qty: 20));
      await e3.revert();
      expect(c3.sourceItems, [taskA, taskB]);
      expect(e3.isDirty, isFalse);
      expect(e3.dirtyKeys, isEmpty);
      expect(e3.removedKeys, isEmpty);
    });

    test('random edits mixed with external mutations never crash revert or '
        'corrupt tracking invariants', () async {
      for (final seed in fuzzSeeds(300)) {
        final random = Random(seed);
        final controller = CollectionController<_Row>(keyOf: (r) => r.id)
          ..addAll([for (var i = 0; i < 6; i++) (id: '$i', qty: i)]);
        final edits = CollectionEdits<_Row>(
          controller,
          maxEntries: 1 + random.nextInt(5),
        );
        String anyKey() => '${random.nextInt(8)}';

        for (var round = 0; round < 3; round++) {
          for (var i = 0; i < 20; i++) {
            switch (random.nextInt(12)) {
              case 0 || 1:
                edits.remove(anyKey());
              case 2:
                edits.add((id: anyKey(), qty: random.nextInt(6)));
              case 3:
                final k = anyKey();
                edits.insert(
                  random.nextInt(controller.length + 1),
                  (id: k, qty: int.parse(k)),
                );
              case 4 || 5:
                setRowQty(edits, anyKey(), random.nextInt(6));
              case 6:
                await edits.undo();
              case 7:
                await edits.redo();
              case 8:
                controller.remove(anyKey());
              case 9:
                if (random.nextInt(4) == 0) {
                  controller.clear();
                } else {
                  controller.add((id: anyKey(), qty: random.nextInt(6)));
                }
              case 10:
                if (random.nextInt(3) == 0) edits.accept();
              case 11:
                if (random.nextInt(4) == 0) await edits.revert();
            }
            // dirtyKeys and removedKeys must never overlap.
            expect(
              edits.dirtyKeys.intersection(edits.removedKeys),
              isEmpty,
              reason: 'seed $seed, round $round, step $i',
            );
          }
          await edits.revert();
          expect(edits.isDirty, isFalse, reason: 'seed $seed, round $round');
          expect(edits.dirtyKeys, isEmpty, reason: 'seed $seed, round $round');
          expect(
            edits.removedKeys,
            isEmpty,
            reason: 'seed $seed, round $round',
          );
          expect(edits.canUndo, isFalse, reason: 'seed $seed, round $round');
          expect(edits.canRedo, isFalse, reason: 'seed $seed, round $round');
        }
        edits.dispose();
        controller.dispose();
      }
    });

    test('random edits mixed with external mutations on nullable T? never '
        'insert spurious null on revert', () async {
      for (final seed in fuzzSeeds(150)) {
        final random = Random(seed);
        final controller = CollectionController<String?>(
          keyOf: (s) => s == null ? '~' : s.split(':').first,
        )..addAll([for (var i = 0; i < 5; i++) '$i:$i']);
        final edits = CollectionEdits<String?>(
          controller,
          maxEntries: 1 + random.nextInt(4),
        );
        String anyKey() => '${random.nextInt(7)}';

        for (var round = 0; round < 3; round++) {
          for (var i = 0; i < 18; i++) {
            final k = anyKey();
            switch (random.nextInt(10)) {
              case 0 || 1:
                edits.remove(k);
              case 2:
                edits.add('$k:${random.nextInt(5)}');
              case 3:
                edits.insert(
                  random.nextInt(controller.length + 1),
                  '$k:$k',
                );
              case 4 || 5:
                edits.setField(
                  k,
                  'v',
                  '$k:${random.nextInt(5)}',
                  read: (s) => s,
                  write: (_, v) => v as String?,
                );
              case 6:
                await edits.undo();
              case 7:
                await edits.redo();
              case 8:
                controller.remove(k);
              case 9:
                if (random.nextInt(4) == 0) {
                  controller.clear();
                } else {
                  controller.add('$k:${random.nextInt(5)}');
                }
            }
          }
          await edits.revert();
          expect(
            controller.containsKey('~'),
            isFalse,
            reason: 'spurious null inserted: seed $seed, round $round',
          );
          expect(
            controller.sourceItems.any((s) => s == null),
            isFalse,
            reason: 'spurious null item: seed $seed, round $round',
          );
          expect(edits.isDirty, isFalse, reason: 'seed $seed, round $round');
          expect(edits.dirtyKeys, isEmpty, reason: 'seed $seed, round $round');
          expect(
            edits.removedKeys,
            isEmpty,
            reason: 'seed $seed, round $round',
          );
        }
        edits.dispose();
        controller.dispose();
      }
    });
  });
}
