// An item tree shown in groups (CollectionController.treeInGroups): the
// items group as without a tree, and each section shows its items as a
// tree of the parents it holds.

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/structure/group_id.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String id, String? parent, String team});

_R _r(String id, String team, [String? parent]) =>
    (id: id, parent: parent, team: team);

/// e1 (a) > s1 (a) > t1 (a), e1 > s2 (b); e2 (b) > s3 (b).
final List<_R> _items = [
  _r('e1', 'a'),
  _r('s1', 'a', 'e1'),
  _r('s2', 'b', 'e1'),
  _r('t1', 'a', 's1'),
  _r('e2', 'b'),
  _r('s3', 'b', 'e2'),
];

GroupOption<_R, String> _byTeam() =>
    GroupOption<_R, String>(id: 'team', valueBuilder: (r) => r.team);

({
  CollectionController<_R> controller,
  GroupManager<_R> group,
  FilterManager<_R> filter,
})
_setUp({bool grouped = true, bool initiallyExpanded = false}) {
  final group = GroupManager<_R>(options: [if (grouped) _byTeam()]);
  final filter = FilterManager<_R>(
    filters: [
      Filter<_R, String>(id: 'kind', test: (r, v) => r.id.startsWith(v)),
    ],
  );
  final controller = CollectionController<_R>(
    keyOf: (r) => r.id,
    parentKeyOf: (r) => r.parent,
    group: group,
    filter: filter,
    treeInGroups: true,
    initiallyExpanded: initiallyExpanded,
  )..addAll(_items);
  addTearDown(() {
    controller.dispose();
    group.close();
  });
  return (controller: controller, group: group, filter: filter);
}

/// The rows: `H:<section>` for a header, else the item indented two
/// spaces per tree level, `+` for a closed branch and `-` for an open one.
List<String> _rows(CollectionProjection<_R> projection) => [
  for (var i = 0; i < projection.totalSlots; i++)
    if (projection.isHeader(i))
      'H:${groupKeysOf(projection.headerAt(i)!.groupId).join('/')}'
    else
      _row(projection, i),
];

String _row(CollectionProjection<_R> projection, int i) {
  final tree = projection.treeAt(i)!;
  final mark = tree.isBranch ? (tree.isExpanded ? '-' : '+') : '';
  return '${'  ' * tree.depth}${projection.getItem(i)!.id}$mark';
}

/// The rows of a projection made now (what a reader that took every
/// change incrementally must show).
List<String> _fresh(CollectionController<_R> controller) {
  final projection = CollectionProjection<_R>(controller: controller);
  try {
    return _rows(projection);
  } finally {
    projection.dispose();
  }
}

void main() {
  test('each section shows the tree of the parents it holds', () {
    final (:controller, group: _, filter: _) = _setUp();
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(projection.dispose);
    expect(controller.isGroupedTree, isTrue);
    expect(controller.isTree, isFalse);
    // s2's parent is in the other section: it is a root of its own.
    expect(_rows(projection), ['H:a', 'e1+', 'H:b', 's2', 'e2+']);

    controller.setExpanded('e1', expanded: true);
    expect(controller.isExpanded('e1'), isTrue);
    expect(_rows(projection), ['H:a', 'e1-', '  s1+', 'H:b', 's2', 'e2+']);
    controller
      ..setExpanded('s1', expanded: true)
      ..setExpanded('e2', expanded: true);
    final rows = [
      'H:a',
      'e1-',
      '  s1-',
      '    t1',
      'H:b',
      's2',
      'e2-',
      '  s3',
    ];
    expect(_rows(projection), rows);
    expect(_fresh(controller), rows);

    // Keys find their rows, and rows their sections.
    expect(
      [for (final r in _items) projection.indexOfKey(r.id)],
      [
        1,
        2,
        5,
        3,
        6,
        7,
      ],
    );
    expect(projection.sectionHeaderIndexAt(3), 0);
    expect(projection.sectionHeaderIndexAt(7), 4);
    expect(projection.headerAt(0)!.totalCount, 3);

    controller.setExpanded('e1', expanded: false);
    expect(_rows(projection), ['H:a', 'e1+', 'H:b', 's2', 'e2-', '  s3']);
    expect(projection.indexOfKey('t1'), -1);
    expect(projection.indexOfKey('s3'), 5);
  });

  test('branches keep their state through edits and filters', () {
    final (:controller, group: _, :filter) = _setUp();
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(projection.dispose);
    controller
      ..setExpanded('e1', expanded: true)
      ..add(_r('s4', 'a', 'e1'));
    expect(_rows(projection), [
      'H:a',
      'e1-',
      '  s1+',
      '  s4',
      'H:b',
      's2',
      'e2+',
    ]);

    // A filter keeps the matches only: their parents do not come with them.
    filter['kind']!.add('s');
    expect(_rows(projection), ['H:a', 's1', 's4', 'H:b', 's2', 's3']);
    filter['kind']!.clear();
    expect(_rows(projection), [
      'H:a',
      'e1-',
      '  s1+',
      '  s4',
      'H:b',
      's2',
      'e2+',
    ]);
    expect(_fresh(controller), _rows(projection));
  });

  test('without a grouping it is an item tree, with the same branches', () {
    final (:controller, :group, :filter) = _setUp();
    controller.setExpanded('e1', expanded: true);
    group.clear();
    expect(controller.isTree, isTrue);
    expect(controller.isGroupedTree, isFalse);
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(projection.dispose);
    expect(_rows(projection), ['e1-', '  s1+', '  s2', 'e2+']);

    // The tree's filters keep the parents of matches and open them.
    filter['kind']!.add('t');
    expect(_rows(projection), ['e1-', '  s1-', '    t1']);
    filter['kind']!.clear();

    // A branch closed in the tree stays closed in groups.
    controller.setExpanded('e1', expanded: false);
    group.add(_byTeam());
    expect(controller.isGroupedTree, isTrue);
    expect(controller.isExpanded('e1'), isFalse);
    expect(_fresh(controller), ['H:a', 'e1+', 'H:b', 's2', 'e2+']);
  });

  test('setAllExpanded opens and closes every branch', () {
    final (:controller, group: _, filter: _) = _setUp();
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(projection.dispose);
    controller.setAllExpanded(expanded: true);
    expect(_rows(projection), [
      'H:a',
      'e1-',
      '  s1-',
      '    t1',
      'H:b',
      's2',
      'e2-',
      '  s3',
    ]);
    // Sections close too; the branches stay closed when they open.
    controller.setAllExpanded(expanded: false);
    expect(_rows(projection), ['H:a', 'H:b']);
    expect(controller.isExpanded('team:a'), isFalse);
    controller
      ..setExpanded('team:a', expanded: true)
      ..setExpanded('team:b', expanded: true);
    expect(_rows(projection), ['H:a', 'e1+', 'H:b', 's2', 'e2+']);
  });

  test('initiallyExpanded opens the branches', () {
    final (:controller, group: _, filter: _) = _setUp(initiallyExpanded: true);
    expect(_fresh(controller), [
      'H:a',
      'e1-',
      '  s1-',
      '    t1',
      'H:b',
      's2',
      'e2-',
      '  s3',
    ]);
  });

  test('opening everything reads the parent of each item once', () {
    var reads = 0;
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: (r) {
        reads++;
        return r.parent;
      },
      group: GroupManager<_R>(options: [_byTeam()]),
      treeInGroups: true,
    )..addAll(_items);
    addTearDown(controller.dispose);
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(projection.dispose);
    int readsOf({required bool expanded}) {
      reads = 0;
      controller.setAllExpanded(expanded: expanded);
      expect(projection.totalSlots, expanded ? _items.length + 2 : 2);
      return reads;
    }

    expect(readsOf(expanded: false), 0);
    expect(readsOf(expanded: true), _items.length);
  });

  test('parents on a cycle inside a section show from the first of them', () {
    final group = GroupManager<_R>(options: [_byTeam()]);
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: (r) => r.parent,
      group: group,
      treeInGroups: true,
      initiallyExpanded: true,
    )..addAll([_r('x', 'a', 'y'), _r('y', 'a', 'x'), _r('z', 'a')]);
    addTearDown(() {
      controller.dispose();
      group.close();
    });
    expect(_fresh(controller), ['H:a', 'x-', '  y', 'z']);
  });

  test('levels below parents on a cycle count from the roots shown', () {
    final group = GroupManager<_R>(options: [_byTeam()]);
    final controller =
        CollectionController<_R>(
          keyOf: (r) => r.id,
          parentKeyOf: (r) => r.parent,
          group: group,
          treeInGroups: true,
          initialExpandDepth: 1,
        )..addAll([
          _r('v', 'a', 'w'),
          _r('x', 'a', 'y'),
          _r('y', 'a', 'x'),
          _r('w', 'a', 'y'),
        ]);
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(() {
      projection.dispose();
      controller.dispose();
      group.close();
    });
    expect(_rows(projection), ['H:a', 'v', 'x-', '  y+']);
    expect(controller.isExpanded('x'), isTrue);
    expect(controller.isExpanded('y'), isFalse);
    projection.toggleCollapse('x');
    expect(_rows(projection), ['H:a', 'v', 'x+']);
    projection.toggleCollapse('x');
    expect(_rows(projection), ['H:a', 'v', 'x-', '  y+']);
    expect(controller.expandToKey('w'), isTrue);
    expect(_rows(projection), ['H:a', 'v', 'x-', '  y-', '    w']);
  });

  test('without treeInGroups a grouping is ignored in a tree', () {
    final group = GroupManager<_R>(options: [_byTeam()]);
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: (r) => r.parent,
      group: group,
    )..addAll(_items);
    addTearDown(() {
      controller.dispose();
      group.close();
    });
    expect(controller.isTree, isTrue);
    expect(controller.isGroupedTree, isFalse);
    expect(_fresh(controller), ['e1+', 'e2+']);
  });

  test('random edits show the rows and totals of a projection made now', () {
    for (final seed in fuzzSeeds(60)) {
      final random = math.Random(seed);
      final aggregations = AggregationManager<_R>(
        aggregations: [
          Aggregation<_R, String>(
            id: 'ids',
            aggregate: (items) => [for (final r in items) r.id].join(' '),
          ),
        ],
      );
      final (:controller, group: _, filter: _) = _setUp(
        initiallyExpanded: seed.isEven,
      );
      CollectionProjection<_R> project() => CollectionProjection<_R>(
        controller: controller,
        aggregations: aggregations,
      );
      final followed = project();
      List<String> rowsOf(CollectionProjection<_R> projection) => [
        for (final (i, row) in _rows(projection).indexed)
          '$row ${projection.aggregatesAt(i)?['ids']}',
      ];
      var next = 0;
      for (var step = 0; step < 40; step++) {
        final keys = [for (final r in controller.sourceItems) r.id];
        String pick() => keys[random.nextInt(keys.length)];
        String? parent() =>
            keys.isEmpty || random.nextInt(4) == 0 ? null : pick();
        _R fresh() =>
            _r('n${next++}', ['a', 'b', 'c'][random.nextInt(3)], parent());
        switch (keys.isEmpty ? 0 : random.nextInt(7)) {
          case 0 || 1:
            controller.add(fresh());
          case 2:
            controller.insert(random.nextInt(keys.length), fresh());
          case 3:
            controller.remove(pick());
          case 4:
            final key = pick();
            final team = random.nextBool() ? 'a' : 'b';
            final under = parent();
            controller.update(
              key,
              (r) => random.nextBool()
                  ? _r(key, r.team, under)
                  : _r(key, team, r.parent),
            );
          case 5:
            controller.batch(() {
              controller
                ..remove(pick())
                ..addAll([fresh(), fresh()]);
            });
          case 6:
            final key = random.nextBool()
                ? pick()
                : groupIdOf(
                    null,
                    'team',
                    ['a', 'b', 'c'][random.nextInt(3)],
                  );
            controller.setExpanded(key, expanded: random.nextBool());
        }
        final made = project();
        expect(
          rowsOf(followed),
          rowsOf(made),
          reason: 'seed $seed, step $step',
        );
        made.dispose();
      }
      followed.dispose();
      aggregations.close();
    }
  });
}
