// Sliced rebuilds can be awaited and finished early.
import 'dart:async';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _T = ({String id, int points});

void main() {
  CollectionController<_T> sliced(SortManager<_T> sort) =>
      CollectionController<_T>(
        keyOf: (r) => r.id,
        sort: sort,
        sliceThreshold: 10,
        sliceBudget: Duration.zero,
      )..addAll([for (var i = 0; i < 50; i++) (id: '$i', points: 50 - i)]);

  final byPoints = ValueSortOption<_T, int>(
    id: 'points',
    sortIdentifier: (r) => r.points,
  );

  test('whenSettled completes after the sliced rebuild', () async {
    final sort = SortManager<_T>();
    final controller = sliced(sort);
    addTearDown(controller.dispose);
    sort.setCurrent(byPoints);
    expect(controller.isRebuilding, isTrue);
    expect(controller.items.first.id, '0', reason: 'not sorted yet');
    await controller.whenSettled();
    expect(controller.isRebuilding, isFalse);
    expect(controller.items.first.id, '49');
  });

  test('settle finishes the rebuild synchronously', () async {
    final sort = SortManager<_T>();
    final controller = sliced(sort);
    addTearDown(controller.dispose);
    var rebuilt = 0;
    controller.addChangeListener(() {
      if (controller.changes.whereType<CollectionRebuilt>().isNotEmpty) {
        rebuilt++;
      }
    });
    sort.setCurrent(byPoints);
    final settled = controller.whenSettled();
    controller.settle();
    expect(controller.isRebuilding, isFalse);
    expect(controller.items.first.id, '49');
    await settled;
    // The abandoned slices do not notify again.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(rebuilt, 1);
  });

  test('a synchronous rebuild that replaces it settles the waiters', () async {
    final sort = SortManager<_T>();
    final controller = sliced(sort);
    addTearDown(controller.dispose);
    sort.setCurrent(byPoints);
    final waiting = controller.whenSettled();
    // Below sliceThreshold, the next sort change rebuilds synchronously.
    controller.removeWhere((r) => int.parse(r.id) >= 5);
    sort.setSortOrder(SortOrder.descending);
    expect(controller.isRebuilding, isFalse);
    await waiting.timeout(const Duration(seconds: 2));
    expect(controller.items.map((r) => r.id), ['0', '1', '2', '3', '4']);
  });

  test('a newer sliced rebuild keeps the waiters until it ends', () async {
    final sort = SortManager<_T>();
    final controller = sliced(sort);
    addTearDown(controller.dispose);
    sort.setCurrent(byPoints);
    final waiting = controller.whenSettled();
    sort.setSortOrder(SortOrder.descending);
    await waiting;
    expect(controller.isRebuilding, isFalse);
    expect(controller.items.first.id, '0');
  });

  test('a rebuild started by a listener keeps the waiters', () async {
    final sort = SortManager<_T>();
    final controller = sliced(sort);
    addTearDown(controller.dispose);
    var flipped = false;
    controller.addChangeListener(() {
      if (flipped || controller.changes.isEmpty) return;
      flipped = true;
      sort.setSortOrder(SortOrder.descending);
    });
    sort.setCurrent(byPoints);
    await controller.whenSettled();
    expect(flipped, isTrue);
    expect(controller.isRebuilding, isFalse);
    expect(controller.items.first.id, '0');
  });

  test('a failing sliced rebuild completes the waiters with its error', () {
    var fail = false;
    final sort = SortManager<_T>();
    final controller = sliced(sort);
    addTearDown(controller.dispose);
    final first = controller.items.first;
    sort.setCurrent(
      ValueSortOption<_T, int>(
        id: 'points',
        sortIdentifier: (r) => fail ? throw StateError('bad key') : r.points,
      ),
    );
    return controller.whenSettled().then((_) async {
      fail = true;
      sort.setSortOrder(SortOrder.descending);
      await expectLater(controller.whenSettled(), throwsStateError);
      expect(controller.isRebuilding, isFalse);
      expect(controller.items.first, isNot(first), reason: 'last good sort');
      // Recovers once the data is sortable again.
      fail = false;
      sort.setSortOrder(SortOrder.ascending);
      await controller.whenSettled();
      expect(controller.items.first.id, '49');
    });
  });

  test('settle rethrows a failure and completes the waiters with it', () async {
    var fail = false;
    final filter = FilterManager<_T>(
      filters: [
        Filter<_T, int>(
          id: 'min',
          test: (r, v) => fail ? throw StateError('bad filter') : r.points >= v,
        ),
      ],
    );
    final controller = CollectionController<_T>(
      keyOf: (r) => r.id,
      filter: filter,
      sliceThreshold: 10,
      sliceBudget: Duration.zero,
      // Never resumes on its own: only settle can finish the rebuild.
      yieldSlice: () => Completer<void>().future,
    )..addAll([for (var i = 0; i < 3000; i++) (id: '$i', points: i)]);
    addTearDown(controller.dispose);
    filter['min']!.add(10);
    expect(controller.isRebuilding, isTrue);
    final waiting = controller.whenSettled();
    fail = true;
    expect(controller.settle, throwsStateError);
    await expectLater(waiting, throwsStateError);
    expect(controller.isRebuilding, isFalse);
    expect(controller.length, 3000, reason: 'previous structure kept');
  });

  test(
    'whenSettled is immediate when idle and dispose releases waiters',
    () async {
      final sort = SortManager<_T>();
      final controller = sliced(sort);
      await controller.whenSettled();
      sort.setCurrent(byPoints);
      final waiting = controller.whenSettled();
      controller.dispose();
      await waiting;
    },
  );
}
