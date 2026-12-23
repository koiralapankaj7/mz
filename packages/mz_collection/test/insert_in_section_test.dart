// CollectionController.insertInSection (stage 3 gap N4): a new item placed
// at a position inside its section, patched in place; the result matches a
// rebuild of the same source order.

import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/structure/group_id.dart';
import 'package:test/test.dart';

typedef _R = ({String id, String team});

_R _r(String id, String team) => (id: id, team: team);

GroupOption<_R, String> _byTeam({bool sorted = true}) =>
    GroupOption<_R, String>(
      id: 'team',
      valueBuilder: (r) => r.team,
      sortOption: sorted
          ? SortOption<String, Never>.withComparator(
              id: 'teamOrder',
              comparator: (a, b) => a.compareTo(b),
            )
          : null,
    );

String _shape(Node<_R> node) {
  final items = [for (final r in node) r.id].join(',');
  final children = [for (final child in node.children) _shape(child)];
  final id = node.hasParent ? groupKeysOf(node.id).join('/') : 'root';
  return '$id[$items]${children.isEmpty ? '' : '(${children.join(' ')})'}';
}

CollectionController<_R> _controller({
  List<GroupOption<_R, dynamic>>? options,
  SortManager<_R>? sort,
  FilterManager<_R>? filter,
}) {
  final group = options == null ? null : GroupManager<_R>(options: options);
  final controller = CollectionController<_R>(
    keyOf: (r) => r.id,
    group: group,
    sort: sort,
    filter: filter,
  );
  addTearDown(() {
    controller.dispose();
    group?.close();
  });
  return controller;
}

/// The structure a rebuild gives for [controller]'s source order.
String _rebuilt(
  CollectionController<_R> controller, {
  List<GroupOption<_R, dynamic>>? options,
}) {
  final fresh = _controller(options: options);
  fresh.addAll(controller.sourceItems);
  return _shape(fresh.root);
}

void main() {
  test('ungrouped: inserts at the position, in source order too', () {
    final controller = _controller()
      ..addAll([_r('a', ''), _r('b', ''), _r('c', '')]);
    final changes = <List<CollectionChange>>[];
    controller.addChangeListener(() => changes.add(controller.changes));
    expect(controller.insertInSection('root', 1, _r('x', '')), isTrue);
    expect(_shape(controller.root), 'root[a,x,b,c]');
    expect(
      [for (final r in controller.sourceItems) r.id],
      ['a', 'x', 'b', 'c'],
    );
    expect(changes.single.single, isA<CollectionItemInserted>());
    final inserted = changes.single.single as CollectionItemInserted;
    expect((inserted.nodeId, inserted.index), ('root', 1));
    expect(controller.sourceIndexOf('x'), 1);
    expect(controller.sectionIndexOf('x'), 1);
  });

  test('at the start, at the end, and into an empty collection', () {
    final controller = _controller()
      ..insertInSection('root', 0, _r('a', ''))
      ..insertInSection('root', 0, _r('b', ''))
      ..insertInSection('root', 2, _r('c', ''));
    expect(_shape(controller.root), 'root[b,a,c]');
    expect(_rebuilt(controller), _shape(controller.root));
  });

  test('a present key changes nothing', () {
    final controller = _controller()..addAll([_r('a', ''), _r('b', '')]);
    expect(controller.insertInSection('root', 0, _r('b', '')), isFalse);
    expect(_shape(controller.root), 'root[a,b]');
  });

  test('inside a section of a grouped collection', () {
    final options = [_byTeam()];
    final controller = _controller(options: options)
      ..addAll([_r('1', 'a'), _r('2', 'b'), _r('3', 'a'), _r('4', 'b')]);
    controller.insertInSection('team:b', 1, _r('5', 'b'));
    expect(_shape(controller.root), 'root[](a[1,3] b[2,5,4])');
    controller.insertInSection('team:a', 0, _r('6', 'a'));
    expect(_shape(controller.root), 'root[](a[6,1,3] b[2,5,4])');
    expect(_rebuilt(controller, options: options), _shape(controller.root));
  });

  test('a new section takes index 0 only', () {
    final controller = _controller(options: [_byTeam()])
      ..addAll([_r('1', 'a')]);
    expect(
      () => controller.insertInSection('team:c', 1, _r('2', 'c')),
      throwsRangeError,
    );
    controller.insertInSection('team:c', 0, _r('2', 'c'));
    expect(_shape(controller.root), 'root[](a[1] c[2])');
  });

  test('unsorted groups keep the rebuild order (first appearance)', () {
    final options = [_byTeam(sorted: false)];
    final controller = _controller(options: options)
      ..addAll([_r('1', 'a'), _r('2', 'b'), _r('3', 'b')]);
    // 4 becomes b's first item, still after a's (source order).
    controller.insertInSection('team:b', 0, _r('4', 'b'));
    expect(_rebuilt(controller, options: options), _shape(controller.root));
    expect(_shape(controller.root), 'root[](a[1] b[4,2,3])');
  });

  test('a filtered-out item takes its source position, unshown', () {
    final filter = FilterManager<_R>(
      filters: [Filter<_R, String>(id: 'hide', test: (r, v) => r.id != v)],
    );
    addTearDown(filter.close);
    filter['hide']!.add('x');
    final controller = _controller(filter: filter)
      ..addAll([_r('a', ''), _r('b', '')]);
    controller.insertInSection('root', 1, _r('x', ''));
    expect(_shape(controller.root), 'root[a,b]');
    expect([for (final r in controller.sourceItems) r.id], ['a', 'x', 'b']);
  });

  test('throws with a local sort and in an item tree', () {
    final sort = SortManager<_R>(
      options: [
        ValueSortOption<_R, String>(id: 'id', sortIdentifier: (r) => r.id),
      ],
    );
    final sorted = _controller(sort: sort)..addAll([_r('a', '')]);
    expect(
      () => sorted.insertInSection('root', 0, _r('b', '')),
      throwsStateError,
    );
    final tree = CollectionController<_R>(
      keyOf: (r) => r.id,
      parentKeyOf: (_) => null,
    );
    addTearDown(tree.dispose);
    expect(
      () => tree.insertInSection('root', 0, _r('a', '')),
      throwsStateError,
    );
  });

  test('repeated inserts at one spot make room for ranks', () {
    final options = [_byTeam()];
    final controller = _controller(options: options)
      ..addAll([for (var i = 0; i < 6; i++) _r('$i', i.isEven ? 'a' : 'b')]);
    final expected = {
      'a': ['0', '2', '4'],
      'b': ['1', '3', '5'],
    };
    for (var i = 0; i < 40; i++) {
      final team = i % 3 == 0 ? 'b' : 'a';
      controller.insertInSection('team:$team', 1, _r('n$i', team));
      expected[team]!.insert(1, 'n$i');
      expect(_rebuilt(controller, options: options), _shape(controller.root));
    }
    expect(
      _shape(controller.root),
      'root[](a[${expected['a']!.join(',')}] b[${expected['b']!.join(',')}])',
    );
    // Ranks stay in source order.
    final ranks = [
      for (final r in controller.sourceItems) controller.sourceRankOf(r.id)!,
    ];
    for (var i = 1; i < ranks.length; i++) {
      expect(ranks[i], greaterThan(ranks[i - 1]));
    }
    // Later appends and prepends still order after and before.
    controller
      ..add(_r('last', 'a'))
      ..prependAll([_r('first', 'a')]);
    expect(controller.root.child('team:a')!.at(0).id, 'first');
    expect(
      controller.root
          .child('team:a')!
          .at(controller.root.child('team:a')!.length - 1)
          .id,
      'last',
    );
    expect(_rebuilt(controller, options: options), _shape(controller.root));
  });

  test('random inserts match a rebuild', () {
    final random = math.Random(7);
    final options = [_byTeam()];
    final controller = _controller(options: options);
    const teams = ['a', 'b', 'c'];
    for (var i = 0; i < 300; i++) {
      final team = teams[random.nextInt(teams.length)];
      final section = controller.root.child('team:$team');
      final length = section?.length ?? 0;
      controller.insertInSection(
        'team:$team',
        random.nextInt(length + 1),
        _r('$i', team),
      );
      if (i % 25 == 0 && controller.length > 3) {
        final victim =
            controller.sourceItems[random.nextInt(controller.length)];
        controller.remove(victim.id);
      }
    }
    expect(_rebuilt(controller, options: options), _shape(controller.root));
  });
}
