// Edits, undos and accepts that callbacks and listeners of another one make.

import 'dart:async';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String id, int n});

final _n = ItemField<_R>(
  id: 'n',
  read: (r) => r.n,
  write: (r, value) => (id: r.id, n: value! as int),
);

final class _Sheet {
  _Sheet(int count) {
    controller.addAll([for (var i = 0; i < count; i++) (id: '$i', n: i)]);
    addTearDown(() {
      edits.dispose();
      controller.dispose();
    });
  }

  final controller = CollectionController<_R>(keyOf: (r) => r.id);
  late final edits = CollectionEdits<_R>(controller);

  List<_R> get rows => controller.sourceItems.toList();
  int? operator [](String key) => controller[key]?.n;

  bool set(String key, int value) =>
      edits.setFields([FieldChange(key, _n, value)]);
}

void main() {
  group('revert takes back', () {
    test('what an undo callback edited', () async {
      final sheet = _Sheet(3);
      sheet.edits
        ..remove('2')
        ..record(undo: () => sheet.set('0', 9), redo: () {});
      await sheet.edits.undo();
      expect(sheet['0'], 9);
      expect(sheet.edits.dirtyKeys, {'0'});

      await sheet.edits.revert();

      expect(sheet.rows, _Sheet(3).rows);
      expect(sheet.edits.isDirty, isFalse);
    });

    test('a row that an undo callback removed or added', () async {
      for (final adds in [false, true]) {
        final sheet = _Sheet(3);
        sheet.edits.record(
          undo: () => adds
              ? sheet.edits.insert(0, (id: '7', n: 7))
              : sheet.edits.remove('0'),
          redo: () {},
        );
        sheet.set('1', 5);
        await sheet.edits.revert();
        expect(sheet.rows, _Sheet(3).rows);
        expect(sheet.edits.isDirty, isFalse);
      }
    });

    test('nothing from before an accept in a transaction', () async {
      final sheet = _Sheet(3);
      sheet.edits.transaction(() {
        sheet.edits.remove('0');
        sheet.set('1', 5);
        sheet.edits.accept();
      });
      await sheet.edits.revert();
      expect(sheet.rows, [(id: '1', n: 5), (id: '2', n: 2)]);
    });
  });

  group('an undo asked for', () {
    test('in a transaction undoes the whole of it', () async {
      final sheet = _Sheet(3);
      sheet.set('0', 5);
      late Future<void> undone;
      sheet.edits.transaction(() {
        sheet.set('0', 6);
        undone = sheet.edits.undo();
        expect(sheet['0'], 6, reason: 'not in the middle');
        sheet.edits.remove('1');
      });
      expect(sheet.rows, [(id: '0', n: 5), (id: '1', n: 1), (id: '2', n: 2)]);
      expect(sheet.edits.undoCount, 1);
      await undone;
      await sheet.edits.redo();
      expect(sheet.rows, [(id: '0', n: 6), (id: '2', n: 2)]);
      await sheet.edits.revert();
      expect(sheet.rows, _Sheet(3).rows);
    });

    test('by a listener of an edit undoes that edit', () async {
      final sheet = _Sheet(3);
      sheet.set('0', 5);
      sheet.edits.remove('2');
      sheet.controller.addChangeListener(() {
        if (sheet['1'] == 100) unawaited(sheet.edits.undo());
      });
      sheet.set('1', 100);
      expect(sheet.rows, [(id: '0', n: 5), (id: '1', n: 1)]);
      expect(sheet.edits.undoCount, 2);
      await sheet.edits.revert();
      expect(sheet.rows, _Sheet(3).rows);
    });
  });

  test('what a listener edits is a part of the step it heard of', () async {
    final sheet = _Sheet(3);
    // Keeps '2' at the sum of the others.
    sheet.controller.update('2', (r) => (id: r.id, n: 1));
    sheet.controller.addChangeListener(
      () => sheet.set('2', (sheet['0'] ?? 0) + (sheet['1'] ?? 0)),
    );
    var told = 0;
    sheet.edits.addChangeListener(() => told++);
    sheet.set('0', 5);
    expect((sheet['2'], sheet.edits.undoCount, told), (6, 1, 1));
    sheet.edits.remove('1');
    expect((sheet['2'], sheet.edits.undoCount, told), (5, 2, 2));
    await sheet.edits.undo();
    expect((sheet['1'], sheet['2'], sheet.edits.undoCount), (1, 6, 1));
    await sheet.edits.undo();
    expect((sheet['0'], sheet['2'], sheet.edits.undoCount), (0, 1, 0));
  });

  test('a listener that puts the value back leaves no step', () {
    final sheet = _Sheet(1);
    sheet.controller.addChangeListener(() => sheet.set('0', 0));
    sheet.set('0', 5);
    expect(sheet['0'], 0);
    expect(sheet.edits.canUndo, isFalse);
    expect(sheet.edits.isDirty, isFalse);
  });

  test('revert restores fields after a custom step is undone and branched '
      'away', () async {
    final sheet = _Sheet(3);
    sheet.set('1', 2);
    sheet.edits.transaction(() {
      sheet.controller.update('1', (r) => (id: r.id, n: 1));
      sheet.edits.record(
        undo: () => sheet.controller.update('1', (r) => (id: r.id, n: 2)),
        redo: () => sheet.controller.update('1', (r) => (id: r.id, n: 1)),
      );
      sheet.set('1', 8);
    });
    await sheet.edits.undo();
    // Branching drops the custom step from redo history while row 1 still holds
    // the edited value 2.
    sheet.set('2', 9);
    await sheet.edits.undo();

    await sheet.edits.revert();
    expect(sheet.rows, _Sheet(3).rows);
    expect(sheet.edits.isDirty, isFalse);
  });

  test('random nested edits undo, redo and revert to the rows before', () {
    fuzzSeeds(400).forEach(_run);
  });
}

/// Random steps, compared with the rows that were there before and after each.
///
/// In half of the runs the callbacks of the recorded steps edit what they like,
/// so only the accepted rows are known, and the number of steps until such a
/// callback changes a row: an undo passes a step that has nothing left to undo.
void _run(int seed) {
  final random = math.Random(seed);
  final isKnown = random.nextBool();
  final hasSum = random.nextBool();
  final refuses = random.nextBool();
  final sheet = _Sheet(6);
  final _Sheet(:edits, :controller) = sheet;
  if (hasSum) {
    controller
      ..update('0', (r) => (id: r.id, n: 15))
      ..addChangeListener(() {
        final sum = [
          for (final r in sheet.rows)
            if (r.id != '0') r.n,
        ].fold(0, (sum, n) => sum + n);
        sheet.set('0', sum);
      });
  }
  if (refuses) {
    controller.addChangeListener(() {
      if (sheet['1'] == 8) unawaited(edits.undo());
    });
  }

  // The rows before each step to undo, and after each one to redo.
  final past = <List<_R>>[];
  final future = <List<_R>>[];
  var accepted = sheet.rows;
  var now = accepted;
  var redoes = false;
  var isCounted = true;
  var reason = '';
  edits.addChangeListener(() {
    if (!isCounted) return;
    final before = now;
    now = sheet.rows;
    if (edits.undoCount > past.length) {
      if (redoes) {
        final expected = future.removeLast();
        if (isKnown) expect(now, expected, reason: '$reason: redo');
      } else {
        future.clear();
      }
      past.add(before);
    } else if (edits.undoCount < past.length && !edits.canRedo) {
      past.clear();
      future.clear();
    } else if (edits.undoCount < past.length) {
      final expected = past.removeLast();
      if (isKnown) expect(now, expected, reason: '$reason: undo');
      future.add(before);
    }
    expect(edits.undoCount, past.length, reason: reason);
  });

  String anyKey() => '${1 + random.nextInt(9)}';
  void edit() {
    switch (random.nextInt(4)) {
      case 0:
        edits.remove(anyKey());
      case 1:
        edits.insert(random.nextInt(sheet.rows.length + 1), (
          id: anyKey(),
          n: random.nextInt(9),
        ));
      case _:
        sheet.set(anyKey(), random.nextInt(9));
    }
  }

  // A step of the caller, next to the edits.
  void record() {
    final key = anyKey();
    final (from, to) = (sheet[key], random.nextInt(8));
    void change() {
      final before = '${sheet.rows}';
      edit();
      if ('${sheet.rows}' != before) isCounted = false;
    }

    if (!isKnown) {
      edits.record(undo: change, redo: change);
    } else if (from != null) {
      void put(int n) => controller.update(key, (r) => (id: r.id, n: n));
      put(to);
      edits.record(undo: () => put(from), redo: () => put(to));
    }
  }

  for (var step = 0; step < 25; step++) {
    reason = 'seed $seed, step $step';
    switch (random.nextInt(12)) {
      case < 4:
        edit();
      case < 7:
        final undoAt = random.nextInt(12);
        edits.transaction(() {
          for (var i = random.nextInt(4); i > 0; i--) {
            random.nextInt(4) == 0 ? record() : edit();
            if (i == undoAt) unawaited(edits.undo());
          }
        });
      case 7:
        edits.accept();
        accepted = sheet.rows;
      case 8:
        unawaited(edits.revert());
        expect(sheet.rows, accepted, reason: '$reason: revert');
        expect(edits.isDirty, isFalse, reason: reason);
        past.clear();
        future.clear();
        isCounted = true;
      case 9 || 10:
        unawaited(edits.undo());
      case _:
        redoes = true;
        unawaited(edits.redo());
        redoes = false;
    }
    now = sheet.rows;
  }
}
