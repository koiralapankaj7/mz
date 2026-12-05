// Acceptance 2.0, items A1 (a sort is stable for equal values) and A3
// (empty groups are gone): the rules the checklist names, each in one
// place. Tagged with the item id so tool/acceptance/report.py finds them.
import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, String team, int amount});

_R _r(int i, {String? team, int? amount}) =>
    (id: 'r$i', team: team ?? 't${i % 3}', amount: amount ?? i % 3);

CollectionController<_R> _controller({
  List<GroupOption<_R, dynamic>> groups = const [],
  bool sorted = true,
}) {
  final group = groups.isEmpty ? null : GroupManager<_R>(options: groups);
  final sort = sorted
      ? SortManager<_R>(
          options: [
            ValueSortOption<_R, int>(
              id: 'amount',
              sortIdentifier: (r) => r.amount,
            ),
          ],
        )
      : null;
  final controller = CollectionController<_R>(
    keyOf: (r) => r.id,
    group: group,
    sort: sort,
  );
  addTearDown(() {
    controller.dispose();
    group?.close();
    sort?.close();
  });
  return controller;
}

/// The ids shown in order, groups flattened.
List<String> _ids(Node<_R> node) => [
  for (final r in node) r.id,
  for (final child in node.children) ..._ids(child),
];

/// Within each amount, the ids in the order they come in [ids].
Map<int, List<String>> _byAmount(List<String> ids, Map<String, _R> items) {
  final out = <int, List<String>>{};
  for (final id in ids) {
    (out[items[id]!.amount] ??= []).add(id);
  }
  return out;
}

void main() {
  group('[A1] a sort is stable for equal values', () {
    // 100 items over 3 amounts: far more ties than an insertion sort
    // handles (List.sort is not stable beyond 32 elements).
    final items = [for (var i = 0; i < 100; i++) _r(i)];
    final byId = {for (final r in items) r.id: r};
    final source = [for (final r in items) r.id];

    for (final order in [SortOrder.ascending, SortOrder.descending]) {
      test('[A1] ${order.name}: ties keep their source order', () {
        final controller = _controller()..addAll(items);
        if (order == SortOrder.descending) {
          controller.sort!.current!.sortOrder = order;
        }
        final shown = _ids(controller.root);
        final amounts = [for (final id in shown) byId[id]!.amount];
        expect(
          amounts,
          order == SortOrder.ascending
              ? (List.of(amounts)..sort())
              : (List.of(amounts)..sort((a, b) => b - a)),
        );
        expect(_byAmount(shown, byId), _byAmount(source, byId));
      });
    }

    test('[A1] a flip to descending and back gives the same rows', () {
      final controller = _controller()..addAll(items);
      final before = _ids(controller.root);
      controller.sort!.current!.sortOrder = SortOrder.descending;
      controller.sort!.current!.sortOrder = SortOrder.ascending;
      expect(_ids(controller.root), before);
    });

    test('[A1] an update that keeps its value keeps its place among ties', () {
      final controller = _controller()..addAll(items);
      final before = _ids(controller.root);
      controller.update(
        'r50',
        (r) => (id: r.id, team: 'renamed', amount: r.amount),
      );
      expect(_ids(controller.root), before);
    });

    test('[A1] in groups, ties keep their source order in each group', () {
      final controller = _controller(
        groups: [
          GroupOption<_R, String>(id: 'team', valueBuilder: (r) => r.team),
        ],
      )..addAll([for (var i = 0; i < 100; i++) _r(i, amount: i % 2)]);
      for (final child in controller.root.children) {
        final ids = [for (final r in child) r.id];
        final ties = <int, List<int>>{};
        for (final r in child) {
          (ties[r.amount] ??= []).add(int.parse(r.id.substring(1)));
        }
        for (final run in ties.values) {
          expect(run, List.of(run)..sort(), reason: '${child.id}: $ids');
        }
      }
    });
  });

  group('[A3] empty groups are gone', () {
    GroupOption<_R, String> byTeam() =>
        GroupOption<_R, String>(id: 'team', valueBuilder: (r) => r.team);

    List<String> groups(CollectionController<_R> controller) => [
      for (final child in controller.root.children) child.id,
    ];

    test('[A3] removing the last item of a group removes the group', () {
      final controller = _controller(groups: [byTeam()], sorted: false)
        ..addAll([
          _r(0, team: 'a'),
          _r(1, team: 'b'),
          _r(2, team: 'a'),
        ]);
      expect(groups(controller), hasLength(2));
      controller.remove('r1');
      expect(groups(controller), hasLength(1));
      expect(_ids(controller.root), ['r0', 'r2']);
    });

    test('[A3] an update that moves the last item out removes its group', () {
      final controller = _controller(groups: [byTeam()], sorted: false)
        ..addAll([_r(0, team: 'a'), _r(1, team: 'b')]);
      controller.update('r1', (r) => (id: r.id, team: 'a', amount: r.amount));
      expect(groups(controller), hasLength(1));
      expect(_ids(controller.root), ['r0', 'r1']);
    });

    test('[A3] a filter that hides every item of a group hides the group', () {
      final filter = FilterManager<_R>(
        filters: [
          Filter<_R, String>(id: 'team', test: (r, v) => r.team == v),
        ],
      );
      addTearDown(filter.close);
      final group = GroupManager<_R>(options: [byTeam()]);
      addTearDown(group.close);
      final controller = CollectionController<_R>(
        keyOf: (r) => r.id,
        group: group,
        filter: filter,
      )..addAll([_r(0, team: 'a'), _r(1, team: 'b'), _r(2, team: 'b')]);
      addTearDown(controller.dispose);
      expect(groups(controller), hasLength(2));
      filter['team']!.add('b');
      expect(groups(controller), hasLength(1));
      expect(_ids(controller.root), ['r1', 'r2']);
      filter['team']!.clear();
      expect(groups(controller), hasLength(2));
    });

    test('[A3] with an inner level, an emptied inner group goes and its '
        'outer group stays while it has items', () {
      final controller =
          _controller(
            groups: [
              byTeam(),
              GroupOption<_R, int>(
                id: 'amount',
                order: 1,
                valueBuilder: (r) => r.amount,
              ),
            ],
            sorted: false,
          )..addAll([
            _r(0, team: 'a', amount: 1),
            _r(1, team: 'a', amount: 2),
          ]);
      final outer = controller.root.children.single;
      expect(outer.children, hasLength(2));
      controller.remove('r1');
      expect(controller.root.children.single.children, hasLength(1));
      controller.remove('r0');
      expect(controller.root.children, isEmpty);
    });
  });
}
