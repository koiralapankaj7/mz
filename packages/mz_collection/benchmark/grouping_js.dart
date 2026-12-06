// Adding a grouping level to 100k sorted items, compiled to JavaScript:
// the synchronous structure build a grouping toggle costs. Run with
// `dart compile js -O4` and Node (prefix `globalThis.self = globalThis;`).
// Diagnostic only.
// ignore_for_file: avoid_print

import 'dart:js_interop';

import 'package:mz_collection/mz_collection.dart';

@JS('performance.now')
external double _now();

typedef Row = ({String id, String team, int amount});

void main() {
  const count = 100000;
  final rows = List<Row>.generate(
    count,
    (i) => (id: '$i', team: 'team${i % 5}', amount: (i * 7919) % count),
  );
  for (final sorted in [false, true]) {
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
      sort: sorted ? sort : null,
      group: group,
    )..addAll(rows);
    final times = <double>[];
    for (var round = 0; round < 12; round++) {
      final start = _now();
      group.add(
        GroupOption<Row, String>(id: 'team', valueBuilder: (r) => r.team),
      );
      times.add(_now() - start);
      group.remove('team');
    }
    times.sort();
    print(
      '${sorted ? 'sorted' : 'source order'}: add grouping median '
      '${times[times.length ~/ 2].toStringAsFixed(1)} ms, '
      'min ${times.first.toStringAsFixed(1)} ms '
      '(${controller.root.children.length} root sections after remove)',
    );
    controller.dispose();
  }
}
