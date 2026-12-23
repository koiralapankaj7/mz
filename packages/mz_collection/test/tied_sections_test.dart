// Sections that tie under their level's group sort are ordered by their
// first items in display order (the local sort, then source order): the
// order a rebuild creates them in. In-place patches keep that order when a
// section's first item changes: removing it, prepending, adding or moving
// an item that sorts before it, re-sorting.
import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/structure/group_id.dart';
import 'package:test/test.dart';

typedef _R = ({String id, String team, String size, int amount});

_R _r(String id, String team, {String size = 's', int amount = 0}) =>
    (id: id, team: team, size: size, amount: amount);

/// Teams sorted by their first letter only: 'a1', 'a2' and 'a3' tie.
GroupOption<_R, String> _byTeam() => GroupOption<_R, String>(
  id: 'team',
  valueBuilder: (r) => r.team,
  sortOption: SortOption<String, Never>.withComparator(
    id: 'team',
    comparator: (a, b) => a[0].compareTo(b[0]),
  ),
);

/// Sizes in one sorted level where every size ties.
GroupOption<_R, String> _bySize() => GroupOption<_R, String>(
  id: 'size',
  order: 1,
  valueBuilder: (r) => r.size,
  sortOption: SortOption<String, Never>.withComparator(
    id: 'size',
    comparator: (a, b) => 0,
  ),
);

/// The structure as nested lists: `id[items](children)`.
String _shape(Node<_R> node) {
  final items = [for (final r in node) r.id].join(',');
  final children = [for (final child in node.children) _shape(child)];
  final id = node.hasParent ? groupKeysOf(node.id).join('/') : 'root';
  return '$id[$items]${children.isEmpty ? '' : '(${children.join(' ')})'}';
}

CollectionController<_R> _controller(
  List<GroupOption<_R, dynamic>> options, {
  bool sortItems = false,
}) {
  final group = GroupManager<_R>(options: options);
  final sort = sortItems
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
    group.close();
    sort?.close();
  });
  return controller;
}

/// The structure a rebuild gives for [controller]'s items.
String _rebuilt(
  CollectionController<_R> controller,
  List<GroupOption<_R, dynamic>> Function() options, {
  bool sortItems = false,
}) {
  final oracle = _controller(options(), sortItems: sortItems);
  oracle.addAll(controller.sourceItems);
  return _shape(oracle.root);
}

void main() {
  group('a section whose group value changes moves', _groupValueChanges);

  group('a rebuild orders tied sections by their first items', () {
    test('in source order', () {
      final controller = _controller([_byTeam()])
        ..addAll([
          _r('1', 'a2'),
          _r('2', 'b1'),
          _r('3', 'a1'),
          _r('4', 'a3'),
          _r('5', 'a1'),
        ]);
      expect(_shape(controller.root), 'root[](a2[1] a1[3,5] a3[4] b1[2])');
    });

    test('in display order when a local sort orders items', () {
      // Amounts list the items in reverse source order.
      final controller = _controller([_byTeam()], sortItems: true)
        ..addAll([
          _r('1', 'a2', amount: 3),
          _r('2', 'a1', amount: 2),
          _r('3', 'a3', amount: 1),
        ]);
      expect(_shape(controller.root), 'root[](a3[3] a1[2] a2[1])');
    });

    test('with more tied sections than an insertion sort handles', () {
      // 40 sections, first seen in a scrambled order (List.sort is not
      // stable beyond 32 elements); the amounts reverse the display order.
      final order = [for (var i = 0; i < 40; i++) (i * 17) % 40];
      for (final sortItems in [false, true]) {
        final controller = _controller([_byTeam()], sortItems: sortItems)
          ..addAll([
            for (final (index, team) in order.indexed)
              _r('$index', 'a$team', amount: 40 - index),
          ]);
        final expected = [for (final team in order) 'a$team'];
        expect(
          [
            for (final child in controller.root.children)
              groupKeysOf(child.id).join('/'),
          ],
          sortItems ? expected.reversed : expected,
          reason: 'sortItems: $sortItems',
        );
      }
    });

    test('a sort change re-sorts tied sections in place', () {
      final controller = _controller([_byTeam()], sortItems: true)
        ..addAll([
          _r('1', 'a2', amount: 3),
          _r('2', 'a1', amount: 2),
          _r('3', 'a1', amount: 1),
          _r('4', 'b1', amount: 0),
        ]);
      expect(_shape(controller.root), 'root[](a1[3,2] a2[1] b1[4])');
      final root = controller.root;
      controller.sort!.current!.sortOrder = SortOrder.descending;
      expect(identical(controller.root, root), isTrue, reason: 'in place');
      expect(_shape(controller.root), 'root[](a2[1] a1[2,3] b1[4])');
      final oracle = _controller([_byTeam()], sortItems: true);
      oracle.sort!.current!.sortOrder = SortOrder.descending;
      oracle.addAll(controller.sourceItems);
      expect(_shape(controller.root), _shape(oracle.root));
    });
  });

  group('with a local sort, patched in place', () {
    CollectionController<_R> setUp(List<_R> items) =>
        _controller([_byTeam()], sortItems: true)..addAll(items);
    String rebuilt(CollectionController<_R> controller) =>
        _rebuilt(controller, () => [_byTeam()], sortItems: true);

    test('an added item that sorts first moves its section', () {
      final controller = setUp([
        _r('1', 'a1', amount: 5),
        _r('2', 'a2', amount: 6),
        _r('3', 'a3', amount: 7),
      ]);
      expect(_shape(controller.root), 'root[](a1[1] a2[2] a3[3])');
      final root = controller.root;
      controller.add(_r('4', 'a3', amount: 1));
      expect(identical(controller.root, root), isTrue, reason: 'patched');
      expect(_shape(controller.root), 'root[](a3[4,3] a1[1] a2[2])');
      expect(_shape(controller.root), rebuilt(controller));
      controller.addAll([_r('5', 'a2', amount: 0), _r('6', 'a1', amount: 9)]);
      expect(_shape(controller.root), 'root[](a2[5,2] a3[4,3] a1[1,6])');
      expect(_shape(controller.root), rebuilt(controller));
    });

    test('an update that re-sorts a first item moves its section', () {
      final controller = setUp([
        _r('1', 'a1', amount: 5),
        _r('2', 'a2', amount: 6),
        _r('3', 'a3', amount: 7),
        _r('4', 'a1', amount: 8),
      ]);
      final root = controller.root;
      controller.upsert(_r('1', 'a1', amount: 9));
      expect(identical(controller.root, root), isTrue, reason: 'patched');
      expect(_shape(controller.root), 'root[](a2[2] a3[3] a1[4,1])');
      expect(_shape(controller.root), rebuilt(controller));
      controller.upsertAll([
        _r('3', 'a3', amount: 0),
        _r('2', 'a2', amount: 1),
      ]);
      expect(_shape(controller.root), 'root[](a3[3] a2[2] a1[4,1])');
      expect(_shape(controller.root), rebuilt(controller));
    });
  });

  for (final sortItems in [false, true]) {
    group('patched in place (sortItems: $sortItems)', () {
      CollectionController<_R> setUp(List<_R> items) =>
          _controller([_byTeam()], sortItems: sortItems)..addAll(items);
      String rebuilt(CollectionController<_R> controller) =>
          _rebuilt(controller, () => [_byTeam()], sortItems: sortItems);

      test("removing a section's first item moves it after its ties", () {
        final controller = setUp([
          _r('1', 'a1'),
          _r('2', 'a2'),
          _r('3', 'a3'),
          _r('4', 'a1'),
          _r('5', 'b1'),
        ]);
        final root = controller.root;
        controller.remove('1');
        expect(identical(controller.root, root), isTrue, reason: 'patched');
        expect(_shape(controller.root), 'root[](a2[2] a3[3] a1[4] b1[5])');
        expect(_shape(controller.root), rebuilt(controller));
        // Its other items keep it where it is.
        controller.remove('3');
        expect(_shape(controller.root), 'root[](a2[2] a1[4] b1[5])');
        expect(_shape(controller.root), rebuilt(controller));
      });

      test('removing several first items re-sorts the tied sections', () {
        final controller = setUp([
          _r('1', 'a1'),
          _r('2', 'a2'),
          _r('3', 'a3'),
          _r('4', 'a2'),
          _r('5', 'a1'),
          _r('6', 'a3'),
          for (var i = 0; i < 20; i++) _r('x$i', 'b1'),
        ]);
        final root = controller.root;
        controller.removeAll(['1', '2']);
        expect(identical(controller.root, root), isTrue, reason: 'patched');
        expect(
          _shape(controller.root),
          startsWith('root[](a3[3,6] a2[4] a1[5]'),
        );
        expect(_shape(controller.root), rebuilt(controller));
      });

      test('prepending moves a section before its ties', () {
        final controller = setUp([
          for (var i = 0; i < 10; i++) _r('$i', 'a${i % 3 + 1}'),
        ]);
        expect(
          _shape(controller.root),
          'root[](a1[0,3,6,9] a2[1,4,7] a3[2,5,8])',
        );
        final root = controller.root;
        controller.prependAll([_r('p', 'a3')]);
        expect(identical(controller.root, root), isTrue, reason: 'patched');
        expect(
          _shape(controller.root),
          'root[](a3[p,2,5,8] a1[0,3,6,9] a2[1,4,7])',
        );
        expect(_shape(controller.root), rebuilt(controller));
        // Two at once: each section by its first prepended item.
        controller.prependAll([_r('q', 'a2'), _r('r', 'a1')]);
        expect(
          _shape(controller.root),
          'root[](a2[q,1,4,7] a1[r,0,3,6,9] a3[p,2,5,8])',
        );
        expect(_shape(controller.root), rebuilt(controller));
      });

      test('an update into a section it appears before moves it', () {
        final controller = setUp([
          _r('1', 'b1'),
          _r('2', 'a1'),
          _r('3', 'a2'),
          _r('4', 'b1'),
        ]);
        controller.upsert(_r('1', 'a2'));
        expect(_shape(controller.root), 'root[](a2[1,3] a1[2] b1[4])');
        expect(_shape(controller.root), rebuilt(controller));
      });

      test('a new tied section goes by its first item', () {
        final controller = setUp([
          _r('1', 'b1'),
          _r('2', 'a1'),
          _r('3', 'a2'),
          _r('4', 'b1'),
        ]);
        final root = controller.root;
        // Appended: after its ties.
        controller.add(_r('5', 'a0'));
        expect(identical(controller.root, root), isTrue, reason: 'patched');
        expect(_shape(controller.root), 'root[](a1[2] a2[3] a0[5] b1[1,4])');
        expect(_shape(controller.root), rebuilt(controller));
        // Moved there by an item that appears first: before them.
        controller.upsert(_r('1', 'a3'));
        expect(identical(controller.root, root), isTrue, reason: 'patched');
        expect(
          _shape(controller.root),
          'root[](a3[1] a1[2] a2[3] a0[5] b1[4])',
        );
        expect(_shape(controller.root), rebuilt(controller));
      });

      test('tied subsections and their parents move together', () {
        List<GroupOption<_R, dynamic>> options() => [_byTeam(), _bySize()];
        final controller = _controller(options(), sortItems: sortItems)
          ..addAll([
            _r('1', 'a1', size: 'm'),
            _r('2', 'a2', size: 's'),
            _r('3', 'a1', size: 's'),
            _r('4', 'a2', size: 'm'),
          ]);
        expect(
          _shape(controller.root),
          'root[](a1[](a1/m[1] a1/s[3]) a2[](a2/s[2] a2/m[4]))',
        );
        controller.remove('1');
        expect(
          _shape(controller.root),
          'root[](a2[](a2/s[2] a2/m[4]) a1[](a1/s[3]))',
        );
        expect(
          _shape(controller.root),
          _rebuilt(controller, options, sortItems: sortItems),
        );
        controller.prependAll([_r('p', 'a1', size: 'l')]);
        expect(
          _shape(controller.root),
          'root[](a1[](a1/l[p] a1/s[3]) a2[](a2/s[2] a2/m[4]))',
        );
        expect(
          _shape(controller.root),
          _rebuilt(controller, options, sortItems: sortItems),
        );
      });
    });
  }

  group('a single edit reports the section move', () {
    test('removing a first item', () {
      final controller = _controller([_byTeam()])
        ..addAll([
          _r('1', 'a1'),
          _r('2', 'a2'),
          _r('3', 'a3'),
          _r('4', 'a1'),
          _r('5', 'b1'),
        ]);
      final projection = CollectionProjection<_R>(controller: controller);
      addTearDown(projection.dispose);
      List<CollectionChange>? changes;
      controller.addChangeListener(() => changes ??= controller.changes);
      controller.remove('1');
      expect(changes, [
        isA<CollectionItemRemoved>()
            .having((c) => c.nodeId, 'nodeId', 'team:a1')
            .having((c) => c.index, 'index', 0),
        isA<CollectionSectionMoved>()
            .having((c) => c.nodeId, 'nodeId', 'team:a1')
            .having((c) => c.from, 'from', 0)
            .having((c) => c.to, 'to', 2),
      ]);
      // Rows: a2, 2, a3, 3, a1, 4, b1, 5. The item's row goes, then a1's
      // rows move after a3's.
      expect(projection.changes, const [
        ProjectionRemove(1, 1),
        ProjectionRemove(0, 2),
        ProjectionInsert(4, 2),
      ]);
      _expectProjection(projection);
    });

    test('an add that sorts first', () {
      final controller = _controller([_byTeam()], sortItems: true)
        ..addAll([
          _r('1', 'a1', amount: 5),
          _r('2', 'a2', amount: 6),
          _r('3', 'a3', amount: 7),
        ]);
      final projection = CollectionProjection<_R>(controller: controller);
      addTearDown(projection.dispose);
      List<CollectionChange>? changes;
      controller.addChangeListener(() => changes ??= controller.changes);
      controller.add(_r('4', 'a3', amount: 1));
      expect(changes, [
        isA<CollectionItemInserted>().having((c) => c.index, 'index', 0),
        isA<CollectionSectionMoved>()
            .having((c) => c.from, 'from', 2)
            .having((c) => c.to, 'to', 0),
      ]);
      expect(projection.changes, isNot(contains(const ProjectionReset())));
      _expectProjection(projection);
    });

    test('an update that re-sorts a first item, with subsections', () {
      List<GroupOption<_R, dynamic>> options() => [_byTeam(), _bySize()];
      final controller = _controller(options(), sortItems: true)
        ..addAll([
          _r('1', 'a1', size: 'm', amount: 1),
          _r('2', 'a2', size: 's', amount: 2),
          _r('3', 'a1', size: 's', amount: 3),
          _r('4', 'a2', size: 'm', amount: 4),
          _r('5', 'a1', size: 'm', amount: 5),
        ]);
      final projection = CollectionProjection<_R>(controller: controller);
      addTearDown(projection.dispose);
      List<CollectionChange>? changes;
      controller.addChangeListener(() => changes ??= controller.changes);
      controller.upsert(_r('1', 'a1', size: 'm', amount: 9));
      expect(
        _shape(controller.root),
        'root[](a2[](a2/s[2] a2/m[4]) a1[](a1/s[3] a1/m[5,1]))',
      );
      // The subsection, then its parent.
      expect(changes, [
        isA<CollectionItemRemoved>(),
        isA<CollectionItemInserted>(),
        isA<CollectionSectionMoved>().having(
          (c) => c.nodeId,
          'id',
          'team:a1/size:m',
        ),
        isA<CollectionSectionMoved>().having((c) => c.nodeId, 'id', 'team:a1'),
      ]);
      expect(projection.changes, isNot(contains(const ProjectionReset())));
      _expectProjection(projection);
    });

    test('a collapsed section moves with its header row only', () {
      final controller = _controller([_byTeam(), _bySize()])
        ..addAll([
          _r('1', 'a1'),
          _r('2', 'a2'),
          _r('3', 'a1'),
          _r('5', 'a1', size: 'm'),
        ])
        ..setExpanded('team:a1', expanded: false);
      final projection = CollectionProjection<_R>(controller: controller);
      addTearDown(projection.dispose);
      controller.remove('1');
      expect(projection.changes, const [
        ProjectionRemove(0, 1),
        ProjectionInsert(3, 1),
      ]);
      _expectProjection(projection);
      // Under a collapsed parent: nothing visible moves.
      controller
        ..add(_r('6', 'a1'))
        ..remove('3');
      expect(
        _shape(controller.root),
        'root[](a2[](a2/s[2]) a1[](a1/m[5] a1/s[6]))',
      );
      expect(projection.changes, isEmpty);
      _expectProjection(projection);
      controller.setExpanded('team:a1', expanded: true);
      _expectProjection(projection);
    });
  });
}

/// Every position of [actual] matches a projection built from scratch.
void _expectProjection(CollectionProjection<_R> actual) {
  final fresh = CollectionProjection<_R>(controller: actual.controller);
  addTearDown(fresh.dispose);
  expect(actual.totalSlots, fresh.totalSlots);
  for (var i = 0; i < fresh.totalSlots; i++) {
    expect(actual.isHeader(i), fresh.isHeader(i), reason: 'header at $i');
    expect(identical(actual.getItem(i), fresh.getItem(i)), isTrue);
    expect(actual.depthAt(i), fresh.depthAt(i), reason: 'depth at $i');
    expect(actual.headerAt(i)?.groupId, fresh.headerAt(i)?.groupId);
  }
}

typedef _J = ({String id, Object code, int amount});

void _groupValueChanges() {
  // JSON codes: 10 and '10' share the section '10' (keys are text), whose
  // group value is its first item's code: the number 10 sorts before '0'
  // and the text '10' after it, so the section moves when its first item
  // changes.
  CollectionController<_J> controller({required bool descending}) =>
      CollectionController<_J>(
        keyOf: (r) => r.id,
        group: GroupManager<_J>(
          options: [
            GroupOption<_J, Object>(
              id: 'code',
              valueBuilder: (r) => r.code,
              sortOption: ValueSortOption<Object, Object>(
                id: 'code',
                sortIdentifier: (v) => v,
              ),
            ),
          ],
        ),
        sort: SortManager<_J>(
          options: [
            ValueSortOption<_J, int>(
              id: 'amount',
              sortIdentifier: (r) => r.amount,
              sortOrder: descending
                  ? SortOrder.descending
                  : SortOrder.ascending,
            ),
          ],
        ),
      );
  const items = <_J>[
    (id: 'n', code: 10, amount: 1),
    (id: 's', code: '10', amount: 3),
    (id: 'x', code: '0', amount: 2),
  ];
  List<String> sections(CollectionController<_J> c) => [
    for (final node in c.root.children) groupKeysOf(node.id).join('/'),
  ];

  test('a sorted section moves when a new first item changes its value', () {
    final flipped = controller(descending: false)..addAll(items);
    addTearDown(flipped.dispose);
    expect(sections(flipped), ['10', '0']);
    flipped.sort!['amount']!.sortOrder = SortOrder.descending;
    final fresh = controller(descending: true)..addAll(items);
    addTearDown(fresh.dispose);
    expect(sections(fresh), ['0', '10']);
    expect(sections(flipped), sections(fresh));
  });
}
