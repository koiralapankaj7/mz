// Single-item mutation latency at 100k items (grouped by 100, sorted).
// VM timings, diagnostic only. Run: dart run benchmark/mutations.dart
// ignore_for_file: avoid_print

import 'package:mz_collection/mz_collection.dart';

typedef Row = ({String id, int group, int amount});

void main() {
  const count = 100000;
  final rows = List<Row>.generate(
    count,
    (i) => (id: '$i', group: i % 100, amount: (i * 7919) % count),
  );
  for (final grouped in [false, true]) {
    final samples = <String, List<int>>{};
    for (var iteration = 0; iteration < 13; iteration++) {
      final groups = GroupManager<Row>(
        options: [
          if (grouped)
            GroupOption<Row, int>(id: 'g', valueBuilder: (r) => r.group),
        ],
      );
      final sort = SortManager<Row>(
        options: [
          ValueSortOption<Row, int>(
            id: 'amount',
            sortIdentifier: (r) => r.amount,
          ),
        ],
      );
      final controller = CollectionController<Row>(
        keyOf: (r) => r.id,
        group: groups,
        sort: sort,
      )..addAll(rows);
      final projection = CollectionProjection<Row>(controller: controller);
      void measure(String name, void Function() body) {
        final watch = Stopwatch()..start();
        body();
        watch.stop();
        if (iteration >= 3) {
          (samples[name] ??= []).add(watch.elapsedMicroseconds);
        }
      }

      measure(
        'add_one',
        () => controller.add((id: 'new', group: 5, amount: 42)),
      );
      measure(
        'update_one',
        () => controller.update(
          '500',
          (r) => (id: r.id, group: r.group, amount: 1),
        ),
      );
      measure('remove_one', () => controller.remove('new'));
      // Steady state: the first edits above built lazy indexes.
      for (var i = 0; i < 20; i++) {
        measure(
          'steady_add',
          () => controller.add((id: 's$i', group: i % 100, amount: i * 13)),
        );
        measure(
          'steady_update',
          () => controller.update(
            '${1000 + i}',
            (r) => (id: r.id, group: r.group, amount: r.amount + 1),
          ),
        );
        measure('steady_remove', () => controller.remove('s$i'));
      }
      // A page of 100 arriving (infinite scroll), then removed again.
      for (var page = 0; page < 3; page++) {
        final rows = [
          for (var i = 0; i < 100; i++)
            (id: 'p$page-$i', group: i % 100, amount: (i * 31) % count),
        ];
        measure('page_add_100', () => controller.addAll(rows));
        measure(
          'page_prepend_100',
          () => controller.prependAll([
            for (final r in rows)
              (id: 'pre-${r.id}', group: r.group, amount: r.amount),
          ]),
        );
        measure(
          'page_update_100',
          () => controller.upsertAll([
            for (final r in rows)
              (id: r.id, group: r.group, amount: r.amount + 1),
          ]),
        );
        measure(
          'page_remove_100',
          () => controller.removeWhere((r) => r.id.startsWith('p$page-')),
        );
      }
      if (projection.totalSlots < count) throw StateError('lost rows');
      projection.dispose();
      controller.dispose();
      groups.close();
      sort.close();
    }
    print(grouped ? 'grouped' : 'flat');
    for (final MapEntry(:key, :value) in samples.entries) {
      value.sort();
      print('  $key median ${value[value.length ~/ 2]} us');
    }
  }
}
