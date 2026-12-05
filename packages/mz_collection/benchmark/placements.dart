// Declared sections (ADR-005 gap G6) against a plain grouped collection:
// bulk admission, single adds and removes (patched in place) and single
// moves between groups, at 100k items in 20 groups.
// VM timings, diagnostic only; compare AOT with
//   dart compile exe benchmark/placements.dart -o /tmp/pl && /tmp/pl
// ignore_for_file: avoid_print

import 'package:mz_collection/mz_collection.dart';

typedef _R = ({String id, int team});

const _count = 100000;
const _teams = 20;

final List<_R> _items = [
  for (var i = 0; i < _count; i++) (id: 'k$i', team: i % _teams),
];

({CollectionController<_R> controller, GroupManager<_R> group}) _setUp({
  required bool g6,
}) {
  final group = GroupManager<_R>(
    options: [GroupOption<_R, int>(id: 'team', valueBuilder: (r) => r.team)],
  );
  final controller = CollectionController<_R>(keyOf: (r) => r.id, group: group);
  if (g6) {
    for (var i = 0; i < 5; i++) {
      controller.declareSection([_teams + i]);
    }
  }
  return (controller: controller, group: group);
}

double _time(void Function() body) {
  final watch = Stopwatch()..start();
  body();
  return watch.elapsedMicroseconds / 1000;
}

void _run({required bool g6}) {
  final label = g6 ? 'declared' : 'plain';
  final (:controller, :group) = _setUp(g6: g6);
  final admit = _time(() => controller.addAll(_items));
  final adds = _time(() {
    for (var i = 0; i < 200; i++) {
      controller.add((id: 'n$i', team: i % _teams));
    }
  });
  final removes = _time(() {
    for (var i = 0; i < 200; i++) {
      controller.remove('n$i');
    }
  });
  final moves = _time(() {
    for (var i = 1; i < 200; i++) {
      controller.upsert((id: 'k$i', team: (i + 1) % _teams));
    }
  });
  print(
    '$label: addAll ${admit.toStringAsFixed(1)}ms, '
    '200 adds ${adds.toStringAsFixed(1)}ms, '
    '200 removes ${removes.toStringAsFixed(1)}ms, '
    '199 moves ${moves.toStringAsFixed(1)}ms',
  );
  controller.dispose();
  group.close();
}

void main() {
  for (var round = 0; round < 3; round++) {
    print('round $round');
    _run(g6: false);
    _run(g6: true);
  }
}
