// CollectionController.insert patches in place: one CollectionItemInserted
// for an insert anywhere in the source order, the same structure a
// rebuild from the same source order gives, and O(log n) key reads.
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, String g, int n});

/// A controller over [items] grouped by `g` when [grouped], sorted by `n`
/// when [sorted], keeping even `n` when [filtered].
CollectionController<_R> _make(
  Iterable<_R> items, {
  required bool grouped,
  required bool sorted,
  required bool filtered,
  void Function()? onKey,
}) {
  final filter = FilterManager<_R>(
    filters: [Filter<_R, int>(id: 'even', test: (r, m) => r.n % m == 0)],
  );
  if (filtered) filter['even']!.add(2);
  final sort = SortManager<_R>();
  if (sorted) {
    sort.add(
      ValueSortOption<_R, int>(id: 'n', sortIdentifier: (r) => r.n),
      order: SortOrder.ascending,
    );
  }
  return CollectionController<_R>(
    keyOf: (r) {
      onKey?.call();
      return r.id;
    },
    group: GroupManager<_R>(
      options: [
        if (grouped) GroupOption<_R, String>(id: 'g', valueBuilder: (r) => r.g),
      ],
    ),
    sort: sort,
    filter: filter,
  )..addAll(items);
}

void main() {
  for (final grouped in [false, true]) {
    for (final sorted in [false, true]) {
      for (final filtered in [false, true]) {
        test('inserts anywhere match a rebuild '
            '(grouped: $grouped, sorted: $sorted, filtered: $filtered)', () {
          final random = math.Random(grouped ? 11 : 5);
          _R item(int i) => (
            id: 'k$i',
            g: 'g${random.nextInt(5)}',
            n: random.nextInt(9),
          );
          final controller = _make(
            [for (var i = 0; i < 20; i++) item(i)],
            grouped: grouped,
            sorted: sorted,
            filtered: filtered,
          );
          final projection = CollectionProjection<_R>(controller: controller);
          addTearDown(() {
            projection.dispose();
            controller.dispose();
          });
          var rebuilds = 0;
          controller.addChangeListener(() {
            if (controller.changes.any((c) => c is CollectionRebuilt)) {
              rebuilds++;
            }
          });
          for (var i = 20; i < 80; i++) {
            final at = random.nextInt(controller.sourceItems.length + 1);
            controller.insert(at, item(i));
            expect(controller.sourceItems[at].id, 'k$i');
            final fresh = _make(
              controller.sourceItems,
              grouped: grouped,
              sorted: sorted,
              filtered: filtered,
            );
            final oracle = CollectionProjection<_R>(controller: fresh);
            expect(projection.slotIds(), oracle.slotIds(), reason: 'step $i');
            oracle.dispose();
            fresh.dispose();
          }
          // A new unsorted group that would show before others rebuilds;
          // every other insert patches.
          if (!grouped) expect(rebuilds, 0);
        });
      }
    }
  }

  test('an insert at the top of 100,000 items reads O(log n) keys', () {
    var keys = 0;
    final controller = _make(
      [for (var i = 0; i < 100000; i++) (id: '$i', g: 'g${i % 2}', n: i)],
      grouped: true,
      sorted: false,
      filtered: false,
      onKey: () => keys++,
    );
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(() {
      projection.dispose();
      controller.dispose();
    });
    projection.totalSlots;
    keys = 0;
    controller.insert(0, (id: 'top', g: 'g0', n: -1));
    expect(keys, lessThan(200));
    expect(projection.changes, [const ProjectionInsert(1, 1)]);
    expect(projection.getItem(1)!.id, 'top');
  });

  for (final (place, of) in [
    ('always between the last two', (int i, math.Random _) => (i + 1) ~/ 2 + 1),
    ('at one place', (int i, math.Random _) => 1),
    ('near one place', (int i, math.Random r) => 1 + r.nextInt(i.clamp(1, 9))),
  ]) {
    test('inserts and moves $place read O(log n) keys', () {
      const count = 4000;
      var keys = 0;
      final controller = _make(
        [for (var i = 0; i < 3; i++) (id: 'old$i', g: '', n: 0)],
        grouped: false,
        sorted: false,
        filtered: false,
        onKey: () => keys++,
      );
      addTearDown(controller.dispose);
      final expected = [for (final item in controller.sourceItems) item.id];
      final random = math.Random(7);
      keys = 0;
      for (var i = 0; i < count; i++) {
        final at = of(i, random);
        controller.insert(at, (id: '$i', g: '', n: i));
        expected.insert(at, '$i');
        if (i % 4 == 3) {
          final from = random.nextInt(expected.length);
          controller.move(from, at);
          expected.insert(at, expected.removeAt(from));
        }
      }
      expect(keys / count, lessThan(150));
      expect([for (final item in controller.sourceItems) item.id], expected);
      final ranks = [for (final id in expected) controller.sourceRankOf(id)!];
      expect(ranks, [...ranks.toSet()]..sort());
    });
  }
}
