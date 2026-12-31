// The items, the items shown, the totals and the matches of a search all go by
// the one order in which a collection shows its rows.

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({
  String id,
  String? parent,
  String? team,
  List<String> tags,
  int n,
});

_R _r(
  String id, {
  String? parent,
  String? team,
  List<String> tags = const [],
  int n = 0,
}) => (id: id, parent: parent, team: team, tags: tags, n: n);

GroupOption<_R, String?> _byTeam({int order = 0}) => GroupOption<_R, String?>(
  id: 'team',
  order: order,
  valueBuilder: (r) => r.team,
);

GroupOption<_R, String> _byTags({int order = 0}) =>
    GroupOption<_R, String>.multi(
      id: 'tags',
      order: order,
      valuesBuilder: (r) => r.tags,
    );

CollectionController<_R> _collection({
  List<GroupOption<_R, dynamic>> levels = const [],
  bool isTree = false,
  bool expanded = true,
  SortManager<_R>? sort,
  String Function(_R r)? keyOf,
}) {
  final group = GroupManager<_R>(options: levels);
  final controller = CollectionController<_R>(
    keyOf: keyOf ?? (r) => r.id,
    parentKeyOf: isTree ? (r) => r.parent : null,
    treeInGroups: true,
    initiallyExpanded: expanded,
    group: group,
    sort: sort,
  );
  addTearDown(() {
    controller.dispose();
    group.close();
  });
  return controller;
}

CollectionProjection<_R> _totalsOf(CollectionController<_R> controller) {
  final aggregations = AggregationManager<_R>(
    aggregations: [
      Aggregation.first<_R, String>(id: 'first', valueGetter: (r) => r.id),
      Aggregation.last<_R, String>(id: 'last', valueGetter: (r) => r.id),
      Aggregation.count<_R>(id: 'count'),
      Aggregation.sum<_R>(id: 'sum', valueGetter: (r) => r.n),
    ],
  );
  final projection = CollectionProjection<_R>(
    controller: controller,
    aggregations: aggregations,
  );
  addTearDown(() {
    projection.dispose();
    aggregations.close();
  });
  return projection;
}

CellSearch<_R> _searchIn(
  CollectionController<_R> controller,
  bool Function(_R r) matches,
) {
  final search = CellSearch<_R>.collection(
    controller,
    textOf: (r, _) => matches(r) ? 'hit' : 'miss',
  )..search('hit', fields: ['text']);
  addTearDown(search.dispose);
  return search;
}

List<String> _ids(Iterable<_R> items) => [for (final r in items) r.id];

List<String> _shown(CollectionProjection<_R> projection) => [
  for (var i = 0; i < projection.totalSlots; i++)
    if (!projection.isHeader(i)) projection.getItem(i)!.id,
];

(Object?, Object?) _ends(CollectionProjection<_R> projection) {
  final totals = projection.totalAggregates!;
  return (totals['first'], totals['last']);
}

void main() {
  group('a move of a section together with an expansion', () {
    for (final opens in [false, true]) {
      test('reaches the totals (opens: $opens)', () {
        final controller = _collection(levels: [_byTeam()])
          ..addAll([_r('a', team: 'x'), _r('b', team: 'y')]);
        final x = controller.groupIdFor(['x']);
        if (opens) controller.setExpanded(x, expanded: false);
        final projection = _totalsOf(controller);
        expect(_ends(projection), ('a', 'b'));

        controller.batch(() {
          controller
            ..move(0, 1)
            ..setAllExpanded(expanded: opens);
        });

        expect(_ends(projection), ('b', 'a'));
      });
    }

    test('reaches a search', () {
      final controller = _collection(levels: [_byTeam()])
        ..addAll([_r('a', team: 'x'), _r('b', team: 'y')]);
      final search = _searchIn(controller, (_) => true);
      expect([for (final match in search.matches) match.key], ['a', 'b']);

      controller.batch(() {
        controller
          ..move(0, 1)
          ..setExpanded(controller.groupIdFor(['x']), expanded: false);
      });

      expect([for (final match in search.matches) match.key], ['b', 'a']);
    });
  });

  test('a match in a grouped tree follows its row below another parent', () {
    final controller = _collection(levels: [_byTeam()], isTree: true)
      ..addAll([
        _r('a', team: 'x'),
        _r('b', team: 'x'),
        _r('child', team: 'x', parent: 'a'),
      ]);
    final search = _searchIn(controller, (r) => r.id == 'child');
    expect(search.matches.single.index, 1);

    controller.update('child', (_) => _r('child', team: 'x', parent: 'b'));

    expect(_ids(controller.items), ['a', 'b', 'child']);
    expect(search.matches.single.index, 2);
  });

  test('a match follows its row below another parent, changed in place', () {
    final parents = {'child': 'a'};
    final group = GroupManager<String>(
      options: [GroupOption<String, int>(id: 'all', valueBuilder: (_) => 0)],
    );
    final controller = CollectionController<String>(
      keyOf: (id) => id,
      parentKeyOf: (id) => parents[id],
      treeInGroups: true,
      initiallyExpanded: true,
      group: group,
    )..addAll(['a', 'b', 'child']);
    final search = CellSearch<String>.collection(
      controller,
      textOf: (id, _) => id,
    )..search('child', fields: ['id']);
    addTearDown(() {
      search.dispose();
      controller.dispose();
      group.close();
    });
    expect(search.matches.single.index, 1);

    parents['child'] = 'b';
    controller.update('child', (id) => id);

    expect(controller.items, ['a', 'b', 'child']);
    expect(search.matches.single.index, 2);
  });

  group('a grouped tree without a group', () {
    final items = [_r('child', parent: 'a'), _r('a')];

    test('lists its items as the tree', () {
      final controller = _collection(levels: [_byTeam()], isTree: true)
        ..addAll(items);
      expect(_ids(controller.items), ['a', 'child']);
      expect(_ids(controller.visibleItems), ['a', 'child']);
    });

    test('leaves out what a closed branch hides', () {
      final controller = _collection(
        levels: [_byTeam()],
        isTree: true,
        expanded: false,
      )..addAll(items);
      expect(_ids(controller.items), ['a', 'child']);
      expect(_ids(controller.visibleItems), ['a']);
      expect(controller.visibleItems.length, 1);
    });
  });

  test('the last total is the last row of a tree', () {
    final controller = _collection(isTree: true)
      ..addAll([_r('a'), _r('child', parent: 'a'), _r('b')]);
    expect(_ends(_totalsOf(controller)), ('a', 'b'));
  });

  test('the last total is the last row next to groups', () {
    final controller = _collection(levels: [_byTeam()])
      ..addAll([_r('grouped', team: 'x'), _r('loose')]);
    expect(_ends(_totalsOf(controller)), ('grouped', 'loose'));
  });

  group('reading the items', () {
    for (final (name, isTree) in [('grouped list', false), ('tree', true)]) {
      test('of a $name does not go past the first for the first', () {
        var reads = 0;
        final controller =
            _collection(
              levels: [if (!isTree) _byTeam()],
              isTree: isTree,
              keyOf: (r) {
                reads++;
                return r.id;
              },
            )..addAll([
              for (var i = 0; i < 1000; i++)
                _r('$i', team: '${i ~/ 10}', parent: i % 10 == 0 ? null : '0'),
            ]);
        reads = 0;
        expect(controller.items.first.id, '0');
        expect(controller.items.isNotEmpty, isTrue);
        expect(reads, lessThan(10));
      });
    }

    for (final isTree in [false, true]) {
      test('tells of a change on the way (tree: $isTree)', () {
        final controller =
            _collection(levels: [if (!isTree) _byTeam()], isTree: isTree)
              ..addAll([
                _r('a', team: 'x'),
                _r('b', team: 'x', parent: 'a'),
                _r('c', team: 'y'),
              ]);
        expect(() {
          for (final item in controller.items) {
            controller.remove(item.id);
          }
        }, throwsA(isA<ConcurrentModificationError>()));
      });
    }
  });

  group('one changed item in groups that share items', () {
    late int reads;
    late CollectionController<_R> controller;
    late CollectionProjection<_R> projection;

    void fill(int count) {
      controller =
          _collection(
            levels: [_byTags()],
            keyOf: (r) {
              reads++;
              return r.id;
            },
          )..addAll([
            for (var i = 0; i < count; i++) _r('$i', tags: ['all', '${i % 9}']),
          ]);
      final aggregations = AggregationManager<_R>(
        aggregations: [Aggregation.sum<_R>(id: 'sum', valueGetter: (r) => r.n)],
      );
      projection = CollectionProjection<_R>(
        controller: controller,
        aggregations: aggregations,
      );
      addTearDown(() {
        projection.dispose();
        aggregations.close();
      });
      expect(projection.totalAggregates!['sum'], 0);
      reads = 0;
    }

    test('does not read the others for the totals', () {
      int cost(int count) {
        reads = 0;
        fill(count);
        controller.update('5', (_) => _r('5', tags: ['all', '1'], n: 7));
        expect(projection.totalAggregates!['sum'], 7);
        return reads;
      }

      final few = cost(1000);
      expect(cost(16000), lessThan(few + 100));
    });

    test('counts once in the totals wherever it goes', () {
      reads = 0;
      fill(20);
      num? sum() => projection.totalAggregates!['sum'] as num?;
      controller.update('5', (_) => _r('5', tags: ['all'], n: 7));
      expect(sum(), 7);
      controller.update('5', (_) => _r('5', tags: ['1', '2'], n: 8));
      expect(sum(), 8);
      controller.batch(() {
        controller
          ..update('5', (_) => _r('5', tags: ['2', 'all'], n: 9))
          ..update('6', (_) => _r('6', tags: ['all', '1'], n: 1));
      });
      expect(sum(), 10);
      controller.remove('5');
      expect(sum(), 1);
    });
  });

  test('every reader shows the order of the specification', () {
    fuzzSeeds(150).forEach(_run);
  });
}

/// Random edits in one shape, each compared with [_Model].
void _run(int seed) {
  final random = math.Random(seed);
  final shape = seed % 7;
  final isTree = shape >= 4;
  final levels = switch (shape) {
    1 || 5 => [_byTeam()],
    2 || 6 => [_byTags()],
    3 => [_byTeam(), _byTags(order: 1)],
    _ => <GroupOption<_R, dynamic>>[],
  };
  final isSorted = random.nextBool();
  final sort = SortManager<_R>(
    options: [
      if (isSorted)
        ValueSortOption<_R, int>(id: 'n', sortIdentifier: (r) => r.n),
    ],
  );
  addTearDown(sort.close);
  final controller = _collection(levels: levels, isTree: isTree, sort: sort);
  final projection = _totalsOf(controller);
  final search = _searchIn(controller, (r) => r.n.isEven);
  final source = <_R>[];

  _R make(String id) => _r(
    id,
    // Below an item with a lower number, so without a cycle.
    parent: isTree && random.nextInt(3) > 0
        ? '${random.nextInt(math.max(1, int.parse(id)))}'
        : null,
    team: random.nextInt(4) == 0 ? null : 't${random.nextInt(3)}',
    tags: [
      for (final tag in ['a', 'b', 'c'])
        if (random.nextBool()) tag,
    ],
    n: random.nextInt(4),
  );

  var next = 1;
  void edit() {
    final at = source.isEmpty ? 0 : random.nextInt(source.length);
    switch (random.nextInt(source.length < 4 ? 2 : 8)) {
      case 0 || 1:
        final item = make('${next++}');
        source.insert(at, item);
        controller.insert(at, item);
      case 2:
        controller.remove(source.removeAt(at).id);
      case 3 || 4:
        final item = make(source[at].id);
        source[at] = item;
        controller.update(item.id, (_) => item);
      case 5 || 6:
        final to = random.nextInt(source.length);
        source.insert(to, source.removeAt(at));
        controller.move(at, to);
      case _:
        final open = random.nextBool();
        if (random.nextInt(4) == 0) {
          controller.setAllExpanded(expanded: open);
        } else if (isTree) {
          controller.setBranchExpanded(source[at].id, expanded: open);
        } else if (levels.isNotEmpty && controller.root.hasChildren) {
          final sections = controller.root.children.toList();
          controller.setExpanded(
            sections[random.nextInt(sections.length)].id,
            expanded: open,
          );
        }
    }
  }

  for (var step = 0; step < 40; step++) {
    if (random.nextInt(3) == 0) {
      controller.batch(() {
        for (var i = 1 + random.nextInt(3); i > 0; i--) {
          edit();
        }
      });
    } else {
      edit();
    }
    final reason = 'seed $seed, step $step, shape $shape, sorted: $isSorted';
    final expected = _Model(
      levels: [for (final level in levels) level.id],
      isTree: isTree,
      isSorted: isSorted,
    ).rows(source);
    expect(_ids(controller.items), expected, reason: reason);
    expect(_ids(controller.visibleItems), _shown(projection), reason: reason);
    expect(
      controller.visibleItems.length,
      projection.itemSlotCount,
      reason: reason,
    );
    final byId = {for (final r in source) r.id: r};
    final unique = {...expected};
    expect(
      projection.totalAggregates!.toMap(),
      {
        'first': unique.firstOrNull,
        'last': unique.lastOrNull,
        'count': unique.length,
        'sum': unique.fold<num>(0, (sum, id) => sum + byId[id]!.n),
      },
      reason: reason,
    );
    expect(
      [for (final match in search.matches) (match.index, match.key)],
      [
        for (final (index, id) in expected.indexed)
          if (byId[id]!.n.isEven) (index, id),
      ],
      reason: reason,
    );
  }
}

/// The order as specified, worked out from the source items alone: sort, then
/// group, then nest.
final class _Model {
  _Model({required this.levels, required this.isTree, required this.isSorted});

  final List<String> levels;
  final bool isTree;
  final bool isSorted;

  List<String> rows(List<_R> source) => _section(source, 0);

  // [items] are in source order.
  List<String> _section(List<_R> items, int level) {
    if (level == levels.length) return _nested(_sorted(items));
    final sections = <String, List<_R>>{};
    final loose = <_R>[];
    for (final item in items) {
      final keys = levels[level] == 'team' ? [?item.team] : item.tags;
      if (keys.isEmpty) loose.add(item);
      for (final key in keys) {
        (sections[key] ??= []).add(item);
      }
    }
    return [
      for (final section in sections.values) ..._section(section, level + 1),
      ..._nested(_sorted(loose)),
    ];
  }

  List<_R> _sorted(List<_R> items) {
    if (!isSorted) return items;
    return [
      for (var n = 0; n < 4; n++)
        for (final item in items)
          if (item.n == n) item,
    ];
  }

  List<String> _nested(List<_R> items) {
    if (!isTree) return _ids(items);
    final ids = {for (final item in items) item.id};
    List<String> below(String? parent) => [
      for (final item in items)
        if ((ids.contains(item.parent) ? item.parent : null) == parent) ...[
          item.id,
          ...below(item.id),
        ],
    ];
    return below(null);
  }
}
