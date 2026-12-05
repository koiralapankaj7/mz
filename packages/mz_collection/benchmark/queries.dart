// Query-change latency at 100k items: filter, sort and grouping changes,
// with a projection listening. VM timings, diagnostic only.
// Run: dart run benchmark/queries.dart
// ignore_for_file: avoid_print

import 'package:mz_collection/mz_collection.dart';

typedef Row = ({String id, int group, int amount, String name});

Future<void> main() async {
  const count = 100000;
  final rows = List<Row>.generate(
    count,
    (i) => (
      id: '$i',
      group: i % 100,
      amount: (i * 7919) % count,
      name: 'n${i % 977}',
    ),
  );
  final samples = <String, List<int>>{};
  for (var iteration = 0; iteration < 13; iteration++) {
    final filter = FilterManager<Row>(
      filters: [
        Filter<Row, String>(
          id: 'name',
          test: (r, q) => r.name.contains(q),
          singleSelect: true,
        ),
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
    final group = GroupManager<Row>();
    final controller = CollectionController<Row>(
      keyOf: (r) => r.id,
      filter: filter,
      sort: sort,
      group: group,
    )..addAll(rows);
    final projection = CollectionProjection<Row>(controller: controller);
    Future<void> measure(String name, void Function() body) async {
      final watch = Stopwatch()..start();
      body();
      // Sort changes rebuild asynchronously.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      watch.stop();
      if (iteration >= 3) (samples[name] ??= []).add(watch.elapsedMicroseconds);
    }

    final name = filter['name']! as Filter<Row, String>;
    await measure('filter_set', () => name.setAll(['n1']));
    await measure('filter_narrow', () => name.setAll(['n12']));
    await measure('filter_clear', name.clear);
    await measure('sort_desc', () => sort.setSortOrder(SortOrder.descending));
    await measure(
      'group_add',
      () => group.add(
        GroupOption<Row, int>(id: 'g', valueBuilder: (r) => r.group),
      ),
    );
    await measure('filter_set_grouped', () => name.setAll(['n1']));
    projection.dispose();
    controller.dispose();
    filter.close();
    sort.close();
    group.close();
  }
  for (final MapEntry(:key, :value) in samples.entries) {
    value.sort();
    print('$key median ${value[value.length ~/ 2]} us');
  }
}
