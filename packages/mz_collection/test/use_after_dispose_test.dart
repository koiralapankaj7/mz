// Use after dispose: controller, projection, edits and their notifications.
import 'dart:async';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, String g, int n});

_R _r(String id, String g, int n) => (id: id, g: g, n: n);

_R _withN(_R r, Object? n) => (id: r.id, g: r.g, n: n! as int);

GroupManager<_R> _byG() => GroupManager<_R>(
  options: [GroupOption<_R, String>(id: 'g', valueBuilder: (r) => r.g)],
);

void main() {
  group('CollectionController after dispose', () {
    late GroupManager<_R> group;
    late SortManager<_R> sort;
    late CollectionController<_R> controller;

    setUp(() {
      group = _byG();
      sort = SortManager<_R>();
      controller = CollectionController<_R>(
        keyOf: (r) => r.id,
        group: group,
        sort: sort,
      )..addAll([_r('a', 'x', 1), _r('b', 'y', 2)]);
      addTearDown(() {
        controller.dispose();
        group.close();
        sort.close();
      });
    });

    test('every write throws a StateError', () {
      controller.dispose();
      final item = _r('z', 'x', 9);
      final writes = <String, void Function()>{
        'add': () => controller.add(item),
        'addAll': () => controller.addAll([item]),
        'insert': () => controller.insert(0, item),
        'prependAll': () => controller.prependAll([item]),
        'upsert': () => controller.upsert(item),
        'upsertAll': () => controller.upsertAll([item]),
        'replaceAll': () => controller.replaceAll([item]),
        'applyDiff': () => controller.applyDiff(upserts: [item]),
        'move': () => controller.move(0, 0),
        'remove': () => controller.remove('a'),
        'removeAll': () => controller.removeAll(['a']),
        'removeWhere': () => controller.removeWhere((_) => true),
        'update': () => controller.update('a', (r) => r),
        'clear': controller.clear,
        'setExpanded': () => controller.setExpanded('x', expanded: false),
        'restoreState': () =>
            controller.restoreState(const CollectionSnapshot.empty()),
        'selectTree': () => controller.selectTree('a'),
        'addChangeListener': () => controller.addChangeListener(() {}),
      };
      for (final MapEntry(:key, :value) in writes.entries) {
        expect(value, throwsStateError, reason: key);
      }
    });

    test('loading throws a StateError', () {
      controller.dispose();
      expect(controller.load, throwsStateError);
      expect(controller.refresh, throwsStateError);
      expect(() => controller.loadChildren('x'), throwsStateError);
      expect(() => controller.refreshChildren('x'), throwsStateError);
    });

    test('reads are empty and settling is immediate', () async {
      controller.dispose();
      expect(controller.items, isEmpty);
      expect(controller.length, 0);
      expect(controller.isEmpty, isTrue);
      expect(controller['a'], isNull);
      expect(controller.containsKey('a'), isFalse);
      expect(controller.getAll(['a', 'b']), isEmpty);
      expect(controller.sourceItems, isEmpty);
      expect(controller.visibleItems, isEmpty);
      expect(controller.sectionOf('a'), isNull);
      expect(controller.mayHaveChildren('x'), isFalse);
      expect(controller.isRebuilding, isFalse);
      controller.settle();
      await controller.whenSettled();
    });

    test('dispose is idempotent', () {
      controller
        ..dispose()
        ..dispose();
      expect(controller.isDisposed, isTrue);
    });

    test('manager changes no longer notify or rebuild', () {
      var notified = 0;
      controller.addChangeListener(() => notified++);
      controller.dispose();
      group.add(GroupOption<_R, int>(id: 'n', valueBuilder: (r) => r.n));
      sort.setCurrent(
        ValueSortOption<_R, int>(id: 'n', sortIdentifier: (r) => r.n),
      );
      expect(notified, 0);
      expect(controller.root.isEmpty, isTrue);
    });
  });

  group('CollectionController in-flight work at dispose', () {
    test('a load that fails after dispose completes quietly', () async {
      final response = Completer<PageResponse<_R>>();
      final controller = CollectionController<_R>(
        keyOf: (r) => r.id,
        dataLoader: (_) => response.future,
      );
      final load = controller.load();
      controller.dispose();
      response.completeError(StateError('server down'));
      await load;
      expect(controller.length, 0);
    });

    test('a sliced rebuild abandoned by dispose never notifies', () async {
      final sort = SortManager<_R>();
      addTearDown(sort.close);
      final controller = CollectionController<_R>(
        keyOf: (r) => r.id,
        sort: sort,
        sliceThreshold: 0,
        sliceBudget: Duration.zero,
      )..addAll([for (var i = 0; i < 3000; i++) _r('$i', 'x', -i)]);
      var notified = 0;
      controller.addChangeListener(() => notified++);
      sort.setCurrent(
        ValueSortOption<_R, int>(id: 'n', sortIdentifier: (r) => r.n),
      );
      expect(controller.isRebuilding, isTrue);
      final settled = controller.whenSettled();
      controller.dispose();
      await settled;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(notified, 0);
      expect(controller.isRebuilding, isFalse);
    });
  });

  group('CollectionProjection', () {
    late GroupManager<_R> group;
    late CollectionController<_R> controller;
    late CollectionProjection<_R> projection;

    setUp(() {
      group = _byG();
      controller = CollectionController<_R>(keyOf: (r) => r.id, group: group)
        ..addAll([_r('a', 'x', 1), _r('b', 'y', 2), _r('c', 'x', 3)]);
      projection = CollectionProjection<_R>(controller: controller);
      addTearDown(() {
        projection.dispose();
        controller.dispose();
        group.close();
      });
    });

    void expectEmpty() {
      expect(projection.totalSlots, 0);
      expect(projection.isEmpty, isTrue);
      for (var i = 0; i < 5; i++) {
        expect(projection.getItem(i), isNull);
        expect(projection.headerAt(i), isNull);
        expect(projection.isHeader(i), isFalse);
        expect(projection.sectionAt(i), isNull);
        expect(projection.depthAt(i), -1);
      }
      expect(projection.indexOfKey('a'), -1);
      expect(projection.adjacentItem('a'), isNull);
      expect(projection.slotIds(), isEmpty);
      expect(() => projection.slotIdAt(0), throwsRangeError);
      var runs = 0;
      projection.forEachRun((start, count, {required header, section}) {
        runs++;
      });
      expect(runs, 0);
    }

    test('reads nothing once its controller is disposed', () {
      expect(projection.totalSlots, 5);
      controller.dispose();
      expectEmpty();
      expect(projection.changes, const [ProjectionReset()]);
      // Structural calls stay harmless.
      projection
        ..toggleCollapse('x')
        ..expandAll()
        ..rebuild();
      expectEmpty();
    });

    test('reads nothing and stays quiet after its own dispose', () {
      var notified = 0;
      projection
        ..addChangeListener(() => notified++)
        ..dispose()
        ..dispose();
      expect(projection.isDisposed, isTrue);
      expectEmpty();
      controller.add(_r('d', 'y', 4));
      projection
        ..collapse('x')
        ..collapseAll()
        ..collapseToLevel(0)
        ..rebuild();
      expect(notified, 0);
      expect(() => projection.addChangeListener(() {}), throwsStateError);
      // The controller no longer drives the projection.
      expect(controller.hasListeners, isFalse);
    });

    test('cannot observe a disposed controller', () {
      final closed = CollectionController<_R>(keyOf: (r) => r.id)..dispose();
      expect(
        () => CollectionProjection<_R>(controller: closed),
        throwsStateError,
      );
    });
  });

  group('CollectionEdits', () {
    late CollectionController<_R> controller;
    late CollectionEdits<_R> edits;

    bool setN(String key, int n) =>
        edits.setField(key, 'n', n, read: (r) => r.n, write: _withN);

    setUp(() {
      controller = CollectionController<_R>(keyOf: (r) => r.id)
        ..addAll([_r('a', 'x', 1), _r('b', 'y', 2)]);
      edits = CollectionEdits<_R>(controller);
      addTearDown(() {
        edits.dispose();
        controller.dispose();
      });
    });

    test('dispose drops history and dirty state', () {
      setN('a', 5);
      edits.remove('b');
      expect(edits.isDirty, isTrue);
      edits.dispose();
      expect(edits.isDisposed, isTrue);
      expect(edits.isDirty, isFalse);
      expect(edits.dirtyKeys, isEmpty);
      expect(edits.removedKeys, isEmpty);
      expect(edits.canUndo, isFalse);
    });

    test('writes after dispose throw without touching the controller', () {
      edits.dispose();
      expect(() => setN('a', 7), throwsStateError);
      expect(controller['a']!.n, 1);
      expect(() => edits.add(_r('q', 'x', 0)), throwsStateError);
      expect(controller.containsKey('q'), isFalse);
      expect(() => edits.remove('b'), throwsStateError);
      expect(controller.containsKey('b'), isTrue);
      expect(
        () => edits.record(undo: () {}, redo: () {}),
        throwsStateError,
      );
      var ran = false;
      expect(() => edits.transaction(() => ran = true), throwsStateError);
      expect(ran, isFalse);
      expect(edits.undo, throwsStateError);
      expect(edits.redo, throwsStateError);
      expect(edits.revert, throwsStateError);
      expect(() => edits.addChangeListener(() {}), throwsStateError);
    });

    test('close is terminal too', () {
      setN('a', 5);
      edits.close();
      expect(edits.isDisposed, isTrue);
      expect(edits.canUndo, isFalse);
      expect(() => setN('a', 6), throwsStateError);
    });

    test('dispose during a transaction records nothing', () {
      edits.transaction(() {
        setN('a', 5);
        edits.dispose();
      });
      expect(edits.canUndo, isFalse);
      expect(controller['a']!.n, 5);
    });

    test('edits of a disposed controller', () {
      controller.dispose();
      expect(setN('a', 5), isFalse);
      expect(() => edits.add(_r('q', 'x', 0)), throwsStateError);
      expect(() => edits.remove('a'), throwsStateError);
      expect(edits.canUndo, isFalse);
    });
  });
}
