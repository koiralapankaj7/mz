// Longest uninterrupted block of query-change work at 100k items, sliced
// (sliceThreshold) versus synchronous, compiled to JavaScript. Run with
// `dart compile js -O4` and Node (prefix `globalThis.self = globalThis;`)
// or in Chrome. Diagnostic only.
// ignore_for_file: avoid_print

import 'dart:js_interop';

import 'package:mz_collection/mz_collection.dart';

@JS('performance.now')
external double _now();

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
  for (final sliced in [false, true]) {
    var longest = 0.0;
    var last = _now();
    Future<void> yieldSlice() {
      final now = _now();
      if (now - last > longest) longest = now - last;
      return Future<void>.delayed(Duration.zero).then((_) => last = _now());
    }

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
      sliceThreshold: sliced ? 10000 : null,
      yieldSlice: yieldSlice,
    )..addAll(rows);
    final projection = CollectionProjection<Row>(controller: controller);
    Future<void> run(String name, void Function() change) async {
      longest = 0;
      final start = _now();
      last = start;
      change();
      final sync = _now() - start;
      if (sync > longest) longest = sync;
      for (var i = 0; i < 400; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      print(
        '${sliced ? 'sliced' : 'sync  '} $name: longest block '
        '${longest.toStringAsFixed(1)} ms, rows ${projection.totalSlots}',
      );
    }

    final name = filter['name']! as Filter<Row, String>;
    await run('set filter', () => name.setAll(['n1']));
    await run('clear filter', name.clear);
    await run(
      'sort by amount desc',
      () => sort.setSortOrder(SortOrder.descending),
    );
    await run(
      'add grouping',
      () => group.add(
        GroupOption<Row, int>(id: 'g', valueBuilder: (r) => r.group),
      ),
    );
    await run('set filter grouped', () => name.setAll(['n2']));
    projection.dispose();
    controller.dispose();
    filter.close();
    sort.close();
    group.close();
  }
}
