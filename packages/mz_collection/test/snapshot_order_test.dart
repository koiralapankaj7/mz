// A snapshot of a stream in another order moves the rows that are not in it
// yet, and leaves the others alone.

import 'dart:async';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/utils/list_utils.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String id, String team, int n});

CollectionController<_R> _collection({
  bool sorted = false,
  bool grouped = false,
  void Function()? onKey,
}) {
  final sort = SortManager<_R>(
    options: [
      if (sorted) ValueSortOption<_R, int>(id: 'n', sortIdentifier: (r) => r.n),
    ],
  );
  final group = GroupManager<_R>(
    options: [
      if (grouped)
        GroupOption<_R, String>(id: 't', valueBuilder: (r) => r.team),
    ],
  );
  final controller = CollectionController<_R>(
    keyOf: (r) {
      onKey?.call();
      return r.id;
    },
    sort: sort,
    group: group,
  );
  addTearDown(() {
    controller.dispose();
    sort.close();
    group.close();
  });
  return controller;
}

List<String> _ids(Iterable<_R> items) => [for (final r in items) r.id];

void main() {
  _R row(int i, {int? n}) => (id: '$i', team: 't${i % 5}', n: n ?? i);

  group('a query by last change', () {
    for (final (name, sorted, grouped) in [
      ('a plain list', false, false),
      ('a sorted list', true, false),
      ('groups', false, true),
      ('sorted groups', true, true),
    ]) {
      test('moves the changed row of $name without a rebuild', () async {
        final snapshots = StreamController<List<_R>>();
        addTearDown(snapshots.close);
        final controller = _collection(sorted: sorted, grouped: grouped)
          ..bindStream(snapshots.stream);
        final rows = [for (var i = 0; i < 200; i++) row(i)];
        snapshots.add(rows);
        await pumpEventQueue();
        final told = <CollectionChange>[];
        controller.addChangeListener(() => told.addAll(controller.changes));

        final changed = row(50, n: 7);
        final next = [
          changed,
          for (final r in rows)
            if (r.id != '50') r,
        ];
        snapshots.add(next);
        await pumpEventQueue();

        expect(controller.sourceItems, next);
        expect(told, isNotEmpty);
        expect(told.whereType<CollectionRebuilt>(), isEmpty);
      });
    }

    test('puts a new row in front without a rebuild', () async {
      final snapshots = StreamController<List<_R>>();
      addTearDown(snapshots.close);
      final controller = _collection()..bindStream(snapshots.stream);
      final rows = [for (var i = 0; i < 200; i++) row(i)];
      snapshots.add(rows);
      await pumpEventQueue();
      final told = <CollectionChange>[];
      controller.addChangeListener(() => told.addAll(controller.changes));

      snapshots.add([row(500), ...rows]);
      await pumpEventQueue();

      expect(_ids(controller.items).take(3), ['500', '0', '1']);
      expect(told.whereType<CollectionRebuilt>(), isEmpty);
    });
  });

  test('many rows elsewhere are put in place in one pass', () async {
    for (final (name, sorted, grouped) in [
      ('a plain list', false, false),
      ('a sorted list', true, false),
      ('groups', false, true),
      ('sorted groups', true, true),
    ]) {
      const count = 5000;
      for (final elsewhere in [1, 2, 50, 1000]) {
        var reads = 0;
        final snapshots = StreamController<List<_R>>(sync: true);
        final controller = _collection(
          sorted: sorted,
          grouped: grouped,
          onKey: () => reads++,
        )..bindStream(snapshots.stream);
        final rows = [for (var i = 0; i < count; i++) row(i, n: i % 7)];
        snapshots.add(rows);
        var told = 0;
        controller.addChangeListener(() => told++);
        final next = [...rows];
        for (var i = 0; i < elsewhere; i++) {
          next.insert(
            (i * 7919 + 17) % count,
            next.removeAt((i * 104729) % count),
          );
        }

        reads = 0;
        snapshots.add(next);
        final reason = '$elsewhere of $name';
        // For each row a few times, however many are elsewhere: to compare
        // it, to rank it, to find it, and to merge the others in next to it,
        // in its section and among the sorted items.
        expect(reads, lessThan(10 * count), reason: reason);
        expect(told, 1, reason: reason);
        expect(controller.sourceItems, next, reason: reason);
        await snapshots.close();
      }
    }
  });

  test('random snapshots leave what a new collection holds', () async {
    for (final seed in fuzzSeeds(60)) {
      final random = math.Random(seed);
      final (sorted, grouped) = (random.nextBool(), random.nextBool());
      final snapshots = StreamController<List<_R>>(sync: true);
      final controller = _collection(sorted: sorted, grouped: grouped)
        ..bindStream(snapshots.stream);
      final projection = CollectionProjection<_R>(controller: controller);
      var rows = [for (var i = 0; i < 40; i++) row(i, n: random.nextInt(6))];
      snapshots.add(rows);
      var next = 40;
      for (var step = 0; step < 12; step++) {
        rows = [...rows];
        for (var i = random.nextInt(6); i > 0; i--) {
          final at = random.nextInt(rows.length);
          switch (random.nextInt(4)) {
            case 0:
              rows.insert(at, row(next++, n: random.nextInt(6)));
            case 1 when rows.length > 5:
              rows.removeAt(at);
            case 2:
              final old = rows[at];
              rows[at] = (
                id: old.id,
                team: 't${random.nextInt(5)}',
                n: random.nextInt(6),
              );
            case _:
              rows.insert(random.nextInt(rows.length), rows.removeAt(at));
          }
        }
        snapshots.add(rows);
        final fresh = _collection(sorted: sorted, grouped: grouped)
          ..addAll(rows);
        final expected = CollectionProjection<_R>(controller: fresh);
        final reason = 'seed $seed, step $step';
        expect(controller.sourceItems, rows, reason: reason);
        expect(projection.slotIds(), expected.slotIds(), reason: reason);
        expect(controller.items, fresh.items, reason: reason);
        expected.dispose();
      }
      projection.dispose();
      unawaited(snapshots.close());
    }
  });

  test('the longest increasing series is as long as a search finds it', () {
    for (final seed in fuzzSeeds(300)) {
      final random = math.Random(seed);
      final values = [for (var i = 0; i < random.nextInt(9); i++) i]
        ..shuffle(random);
      final flags = longestIncreasing(values);
      final series = [
        for (final (i, value) in values.indexed)
          if (flags[i]) value,
      ];
      expect(series, [...series]..sort(), reason: 'seed $seed: $values');
      var longest = 0;
      for (var set = 0; set < 1 << values.length; set++) {
        final some = [
          for (final (i, value) in values.indexed)
            if (set & (1 << i) != 0) value,
        ];
        final inOrder = [
          for (var i = 1; i < some.length; i++) some[i - 1] < some[i],
        ].every((ordered) => ordered);
        if (inOrder) longest = math.max(longest, some.length);
      }
      expect(series.length, longest, reason: 'seed $seed: $values');
    }
  });
}
