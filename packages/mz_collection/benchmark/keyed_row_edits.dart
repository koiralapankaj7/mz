// Row edits at 100k items as collection_view's CollectionTableRows
// (insertRows, removeRows, moveRow) and CollectionEdits.remove make them.
//
// 1. Source positions by key: a scan of the source list
//    (`sourceItems.indexWhere`, before) against the keyed lookup
//    (`CollectionController.sourceIndexOf`, after).
// 2. Inserting and moving a row while the shown order is the source order
//    (no sort, filter or grouping): `insert` / `move`, which rebuild
//    (before), against `insertInSection` on the root and a batched
//    remove + insertInSection, patched in place (after).
// VM timings, diagnostic only. Run: dart run benchmark/keyed_row_edits.dart
// ignore_for_file: avoid_print

import 'package:mz_collection/mz_collection.dart';

typedef Row = ({String id, int group, int amount});

void main() {
  const count = 100000;
  const lookups = 200;
  final rows = List<Row>.generate(
    count,
    (i) => (id: '$i', group: i % 100, amount: (i * 7919) % count),
  );
  final keys = [for (var i = 0; i < lookups; i++) '${(i * 7919) % count}'];
  final samples = <String, List<int>>{};
  for (var iteration = 0; iteration < 6; iteration++) {
    final groups = GroupManager<Row>(
      options: [GroupOption<Row, int>(id: 'g', valueBuilder: (r) => r.group)],
    );
    final controller = CollectionController<Row>(
      keyOf: (r) => r.id,
      group: groups,
    )..addAll(rows);
    final edits = CollectionEdits<Row>(controller);
    void measure(String name, void Function() body) {
      final watch = Stopwatch()..start();
      body();
      watch.stop();
      if (iteration >= 1) (samples[name] ??= []).add(watch.elapsedMicroseconds);
    }

    var sink = 0;
    // One row position per edit (insertRows, moveRow).
    measure('position of one row, before (scan)', () {
      for (final key in keys) {
        sink += controller.sourceItems.indexWhere(
          (item) => controller.keyOf(item) == key,
        );
      }
    });
    measure('position of one row, after (sourceIndexOf)', () {
      for (final key in keys) {
        sink += controller.sourceIndexOf(key);
      }
    });
    // removeRows of 10 rows: their positions for undo.
    final ten = keys.take(10).toSet();
    measure('positions of 10 rows, before (scan)', () {
      for (var r = 0; r < lookups; r++) {
        final positions = <(int, Row)>[
          for (final (index, item) in controller.sourceItems.indexed)
            if (ten.contains(controller.keyOf(item))) (index, item),
        ];
        sink += positions.length;
      }
    });
    measure('positions of 10 rows, after (sourceIndexOf)', () {
      for (var r = 0; r < lookups; r++) {
        final positions = <(int, Row)>[
          for (final key in ten)
            if (controller.sourceIndexOf(key) case final index when index >= 0)
              (index, controller.sourceItems[index]),
        ]..sort((a, b) => a.$1.compareTo(b.$1));
        sink += positions.length;
      }
    });
    // CollectionEdits.remove: the old code scanned before removing.
    const half = lookups ~/ 2;
    measure('CollectionEdits.remove, before (scan + remove)', () {
      for (final key in keys.take(half)) {
        sink += controller.sourceItems.indexWhere(
          (item) => controller.keyOf(item) == key,
        );
        edits.remove(key);
      }
    });
    measure(
      'CollectionEdits.remove, after',
      () => keys.skip(half).forEach(edits.remove),
    );
    if (sink == -1) print(sink);
    edits.dispose();
    controller.dispose();
    groups.close();
  }
  print('100k rows, grouped by 100; $lookups operations per sample');
  _report(samples, lookups);
  _sourceOrderEdits(rows);
}

void _report(Map<String, List<int>> samples, int operations) {
  for (final MapEntry(:key, :value) in samples.entries) {
    value.sort();
    final median = value[value.length ~/ 2];
    print(
      '  $key: median ${(median / 1000).toStringAsFixed(2)} ms '
      '(${(median / operations).toStringAsFixed(1)} us each)',
    );
  }
}

/// Single row inserts and moves in an unsorted, ungrouped collection.
void _sourceOrderEdits(List<Row> rows) {
  const edits = 10;
  final samples = <String, List<int>>{};
  for (var iteration = 0; iteration < 4; iteration++) {
    final controller = CollectionController<Row>(keyOf: (r) => r.id)
      ..addAll(rows);
    final projection = CollectionProjection<Row>(controller: controller);
    void measure(String name, void Function() body) {
      final watch = Stopwatch()..start();
      body();
      watch.stop();
      if (iteration >= 1) (samples[name] ??= []).add(watch.elapsedMicroseconds);
    }

    final root = controller.root.id;
    measure('insert one row, before (insert: rebuild)', () {
      for (var i = 0; i < edits; i++) {
        controller.insert(50000 + i, (id: 'a$i', group: 0, amount: 0));
      }
    });
    measure('insert one row, after (insertInSection: patch)', () {
      for (var i = 0; i < edits; i++) {
        controller.insertInSection(
          root,
          50000 + i,
          (id: 'b$i', group: 0, amount: 0),
        );
      }
    });
    measure('move one row, before (move: rebuild)', () {
      for (var i = 0; i < edits; i++) {
        controller.move(60000 + i, 100 + i);
      }
    });
    measure('move one row, after (batched remove + insertInSection)', () {
      for (var i = 0; i < edits; i++) {
        final item = controller.sourceItems[70000 + i];
        controller.batch(() {
          controller.remove(item.id);
          controller.insertInSection(root, 200 + i, item);
        });
      }
    });
    projection.dispose();
    controller.dispose();
  }
  print('100k rows, unsorted and ungrouped; $edits edits per sample');
  _report(samples, edits);
}
