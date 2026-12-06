// Item-tree costs at 100k items: 1,000 roots × 9 children × 10 grandchildren.
// VM timings, diagnostic only. Run: dart run benchmark/tree.dart
// ignore_for_file: avoid_print

import 'package:mz_collection/mz_collection.dart';

typedef Node3 = ({String id, String? parent, int value});

void main() {
  final items = <Node3>[];
  for (var r = 0; r < 1000; r++) {
    items.add((id: 'r$r', parent: null, value: r));
    for (var c = 0; c < 9; c++) {
      items.add((id: 'r$r.$c', parent: 'r$r', value: c));
      for (var g = 0; g < 10; g++) {
        items.add((id: 'r$r.$c.$g', parent: 'r$r.$c', value: g));
      }
    }
  }
  final samples = <String, List<int>>{};
  for (var iteration = 0; iteration < 13; iteration++) {
    void measure(String name, void Function() body) {
      final watch = Stopwatch()..start();
      body();
      watch.stop();
      if (iteration >= 3) (samples[name] ??= []).add(watch.elapsedMicroseconds);
    }

    final filter = FilterManager<Node3>(
      filters: [Filter<Node3, int>(id: 'v', test: (n, v) => n.value == v)],
    );
    final controller = CollectionController<Node3>(
      keyOf: (n) => n.id,
      parentKeyOf: (n) => n.parent,
      filter: filter,
    );
    late CollectionProjection<Node3> projection;
    measure('addAll_100k', () => controller.addAll(items));
    measure('projection_build', () {
      projection = CollectionProjection<Node3>(controller: controller);
    });
    measure('expand_root', () => projection.expand('r500'));
    measure('expand_child', () => projection.expand('r500.4'));
    measure('collapse_root', () => projection.collapse('r500'));
    measure('expand_all', projection.expandAll);
    if (projection.totalSlots != items.length) {
      throw StateError('expandAll shows ${projection.totalSlots}');
    }
    measure(
      'add_leaf',
      () => controller.add((id: 'x', parent: 'r500.4', value: 3)),
    );
    measure(
      'update_leaf',
      () =>
          controller.update('x', (n) => (id: n.id, parent: n.parent, value: 0)),
    );
    measure(
      'move_leaf',
      () => controller.update('x', (n) => (id: n.id, parent: 'r7', value: 0)),
    );
    measure('remove_leaf', () => controller.remove('x'));
    measure('filter_keep_ancestors', () => filter['v']!.add(7));
    measure('clear_filter', () => filter['v']!.clear());
    projection.dispose();
    controller.dispose();
    filter.close();
  }
  print('operation,median_us');
  for (final MapEntry(:key, :value) in samples.entries) {
    value.sort();
    print('$key,${value[value.length ~/ 2]}');
  }
}
