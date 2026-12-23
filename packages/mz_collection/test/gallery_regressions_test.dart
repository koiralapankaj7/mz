// Defects found by the example gallery (2026-10-08), one test each.

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

class _Item {
  _Item(this.id, this.value);
  final String id;
  int value;
  String get kind => 'a';
}

void main() {
  test('a tri-state sort cycle comes back to source order', () {
    final sort = SortManager<_Item>(triState: true);
    final controller =
        CollectionController<_Item>(
          keyOf: (i) => i.id,
          sort: sort,
        )..addAll([
          for (final v in [3, 1, 2, 5, 4]) _Item('$v', v),
        ]);
    addTearDown(() {
      controller.dispose();
      sort.close();
    });
    List<int> values() => [for (final i in controller.items) i.value];
    sort.setCurrent(
      ValueSortOption<_Item, int>(
        id: 'v',
        sortIdentifier: (i) => i.value,
      ),
    );
    expect(values(), [1, 2, 3, 4, 5]);
    sort.toggleOrder();
    expect(values(), [5, 4, 3, 2, 1]);
    sort.toggleOrder();
    expect(values(), [3, 1, 2, 5, 4]);
    sort.toggleOrder();
    expect(values(), [1, 2, 3, 4, 5]);
  });

  test('a tri-state cycle on 1,000 items comes back to source order', () {
    final option = ValueSortOption<_Item, int>(
      id: 'v',
      sortIdentifier: (i) => i.value,
    );
    final sort = SortManager<_Item>(options: [option]);
    final source = [for (var i = 0; i < 1000; i++) _Item('$i', i % 100)];
    final controller = CollectionController<_Item>(
      keyOf: (i) => i.id,
      sort: sort,
    )..replaceAll(source);
    addTearDown(() {
      controller.dispose();
      sort.close();
    });
    option
      ..toggle()
      ..toggle();
    expect(option.sortOrder, SortOrder.none);
    expect(controller.items, orderedEquals(source));
  });

  test('toggle keeps one value in a single-select filter', () {
    final filter = Filter<_Item, String>(
      id: 'kind',
      test: (i, v) => i.kind == v,
      singleSelect: true,
    );
    addTearDown(filter.close);
    filter
      ..toggle('Lead')
      ..toggle('Senior');
    expect(filter.values, {'Senior'});
  });

  test('deselecting in an unused scope leaves no scope behind', () {
    final selection = SelectionManager();
    addTearDown(selection.close);
    selection.select('k', scope: 'tab', state: Tristate.no);
    expect(selection.isNotEmpty, isFalse);
    expect(selection.scopes, isEmpty);
  });

  test('undoing a removal brings the row back with its field edits', () async {
    final items = [_Item('a', 1), _Item('b', 2)];
    final controller = CollectionController<_Item>(keyOf: (i) => i.id)
      ..addAll(items);
    final edits = CollectionEdits(controller);
    addTearDown(() {
      edits.dispose();
      controller.dispose();
    });
    edits
      ..setField(
        'a',
        'value',
        9,
        read: (i) => i.value,
        write: (i, v) => i..value = v! as int,
      )
      ..remove('a');
    await edits.undo();
    expect(controller['a']?.value, 9);
    expect(edits.isDirtyAt('a', 'value'), isTrue);
    await edits.undo();
    expect(controller['a']?.value, 1);
    expect(edits.isDirtyAt('a', 'value'), isFalse);
  });

  test('a local filter change does not ask the server again', () async {
    var loads = 0;
    final filter = FilterManager<_Item>(
      filters: [
        Filter<_Item, String>(
          id: 'remote',
          test: (i, v) => true,
          source: TransformSource.remote,
        ),
        Filter<_Item, String>(id: 'kind', test: (i, v) => i.kind == v),
      ],
    );
    final controller = CollectionController<_Item>(
      keyOf: (i) => i.id,
      filter: filter,
      dataLoader: (request) async {
        loads++;
        return PageResponse(items: [_Item('a', 1)]);
      },
    );
    addTearDown(controller.dispose);
    await controller.load();
    loads = 0;
    filter['kind']!.add('b');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(loads, 0);
    filter['remote']!.add('x');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(loads, greaterThan(0));
  });

  test('an incoming link is followed from its target', () {
    final links = LinkManager()
      ..add(
        const NodeLink(
          id: 'l',
          sourceId: 'a',
          targetId: 'b',
          type: 'ref',
          direction: LinkDirection.incoming,
        ),
      );
    addTearDown(links.close);
    expect(links.getLinkedNodeIds('b'), ['a']);
    expect(links.getLinkedNodeIds('a'), isEmpty);
  });

  test('removing a bidirectional link forgets both of its nodes', () {
    final links = LinkManager()
      ..add(
        const NodeLink(
          id: 'l',
          sourceId: 'a',
          targetId: 'b',
          type: 'ref',
          direction: LinkDirection.bidirectional,
        ),
      );
    addTearDown(links.close);
    links.remove('l');
    expect(links.linkedNodes, isEmpty);
    expect(links.sourceNodes, isEmpty);
    expect(links.targetNodes, isEmpty);
  });

  group('a node subtree keeps its depths', () {
    Node<String> branch() => Node<String>(
      id: 'fruit',
      keyOf: (s) => s,
      children: [Node<String>(id: 'citrus', keyOf: (s) => s)],
    );

    test('when built with children', () {
      final root = Node<String>(
        id: 'root',
        keyOf: (s) => s,
        children: [branch()],
      );
      addTearDown(root.dispose);
      expect(root.findNode('citrus')!.depth, 2);
    });

    test('when added or inserted', () {
      final root = Node<String>(id: 'root', keyOf: (s) => s)
        ..addChild(branch())
        ..insertChildAt(
          0,
          Node(
            id: 'a',
            keyOf: (s) => s,
            children: [
              Node<String>(id: 'a1', keyOf: (s) => s),
            ],
          ),
        )
        ..addChildren([
          Node(
            id: 'b',
            keyOf: (s) => s,
            children: [
              Node<String>(id: 'b1', keyOf: (s) => s),
            ],
          ),
        ]);
      addTearDown(root.dispose);
      expect(root.findNode('citrus')!.depth, 2);
      expect(root.findNode('a1')!.depth, 2);
      expect(root.findNode('b1')!.depth, 2);
    });

    test('when removed', () {
      final root = Node<String>(id: 'root', keyOf: (s) => s)
        ..addChild(branch());
      addTearDown(root.dispose);
      final removed = root.removeChild('fruit')!;
      addTearDown(removed.dispose);
      expect(removed.depth, 0);
      expect(removed.findNode('citrus')!.depth, 1);
    });
  });

  test('setCurrent on the primary sort notifies once', () {
    final option = ValueSortOption<_Item, int>(
      id: 'v',
      sortIdentifier: (i) => i.value,
    );
    var callbacks = 0;
    final sort = SortManager<_Item>(
      options: [option],
      onSortChanged: (_) => callbacks++,
    );
    addTearDown(sort.close);
    var notifications = 0;
    sort
      ..addChangeListener(() => notifications++)
      ..setCurrent(option);
    expect(option.sortOrder, SortOrder.descending);
    expect(notifications, 1);
    expect(callbacks, 1);
  });

  group('a remote sort change asks the server once', () {
    late int loads;
    late ValueSortOption<_Item, int> option;
    late SortManager<_Item> sort;
    late CollectionController<_Item> controller;

    setUp(() async {
      loads = 0;
      option = ValueSortOption<_Item, int>(
        id: 'v',
        sortIdentifier: (i) => i.value,
        source: TransformSource.remote,
      );
      sort = SortManager<_Item>(options: [option]);
      controller = CollectionController<_Item>(
        keyOf: (i) => i.id,
        sort: sort,
        dataLoader: (request) async {
          loads++;
          return PageResponse(items: [_Item('a', 1)]);
        },
      );
      await controller.load();
      loads = 0;
    });

    tearDown(() {
      controller.dispose();
      sort.close();
    });

    test('when its order toggles', () async {
      sort.setCurrent(option);
      await Future<void>.delayed(Duration.zero);
      expect(loads, 1);
    });

    test('when the last remote sort is cleared', () async {
      sort.clearSorts();
      await Future<void>.delayed(Duration.zero);
      expect(loads, 1);
    });

    test('not when a local sort is added', () async {
      sort.add(
        ValueSortOption<_Item, String>(id: 'id', sortIdentifier: (i) => i.id),
      );
      await Future<void>.delayed(Duration.zero);
      expect(loads, 0);
    });
  });

  group('a snapshot of a clean controller resets another one', () {
    CollectionController<_Item> make() {
      final filter = FilterManager<_Item>(
        filters: [
          Filter<_Item, int>(id: 'value', test: (i, v) => i.value == v),
        ],
      );
      final sort = SortManager<_Item>(
        options: [
          ValueSortOption<_Item, int>(id: 'v', sortIdentifier: (i) => i.value),
        ],
        currentOptionIndex: -1,
      );
      final controller = CollectionController<_Item>(
        keyOf: (i) => i.id,
        filter: filter,
        sort: sort,
      )..addAll([_Item('a', 2), _Item('b', 1)]);
      addTearDown(() {
        controller.dispose();
        filter.close();
        sort.close();
      });
      return controller;
    }

    CollectionController<_Item> dirty() {
      final controller = make();
      controller.filter!['value']!.add(2);
      controller.sort!.setCurrentById('v');
      controller.selection.select('a');
      return controller;
    }

    void expectClean(CollectionController<_Item> controller) {
      expect(controller.filter!['value']!.values, isEmpty);
      expect(controller.sort!.activeSorts, isEmpty);
      expect(controller.selection.count, 0);
    }

    test('through JSON', () {
      final json = make().captureState().toJson();
      final target = dirty()..restoreState(CollectionSnapshot.fromJson(json));
      expectClean(target);
    });

    test('through a query string', () {
      final query = make().captureState().toQueryString();
      final target = dirty()
        ..restoreState(CollectionSnapshot.fromQueryString(query));
      expectClean(target);
    });
  });

  test('projection collapseToLevel counts section depth from zero', () {
    final group = GroupManager<_Item>(
      options: [
        GroupOption<_Item, String>(id: 'kind', valueBuilder: (i) => i.kind),
        GroupOption<_Item, int>(
          id: 'value',
          order: 1,
          valueBuilder: (i) => i.value,
        ),
      ],
    );
    final controller = CollectionController<_Item>(
      keyOf: (i) => i.id,
      group: group,
    )..addAll([_Item('x', 1), _Item('y', 2)]);
    final projection = CollectionProjection<_Item>(controller: controller);
    addTearDown(() {
      projection.dispose();
      controller.dispose();
      group.close();
    });
    List<String> headers() => [
      for (var i = 0; i < projection.totalSlots; i++)
        if (projection.headerAt(i) case final info?)
          '${info.depth}:${info.label}',
    ];

    projection.collapseToLevel(1);
    expect(projection.totalSlots, 3);
    expect(headers(), ['0:a', '1:1', '1:2']);

    projection.collapseToLevel(0);
    expect(headers(), ['0:a']);
  });

  test('flipping a comparator sort keeps its secondary order', () {
    // Ranks 0..2, secondary "joined" values 0..10: rank ties need it.
    final source = [for (var i = 0; i < 30; i++) _Item('$i', i)];
    ComparatorSortOption<_Item> option() => ComparatorSortOption<_Item>(
      id: 'rank',
      comparator: (a, b) => (a.value % 3).compareTo(b.value % 3),
      secondaryId: 'joined',
      secondaryComparator: (a, b) =>
          (a.value * 7 % 11).compareTo(b.value * 7 % 11),
    );
    final sort = SortManager<_Item>(options: [option()]);
    final controller = CollectionController<_Item>(
      keyOf: (i) => i.id,
      sort: sort,
    )..replaceAll(source);
    addTearDown(() {
      controller.dispose();
      sort.close();
    });
    final descending = option()..sortOrder = SortOrder.descending;
    final expected = [...source]..sort(descending.compare);

    sort.toggleOrder();

    expect(sort.currentOrder, SortOrder.descending);
    expect(controller.items, orderedEquals(expected));
  });

  group('adding a child node', () {
    Node<String> node(String id) => Node<String>(id: id, keyOf: (s) => s);

    test('rejects the node itself or an ancestor, unchanged', () {
      final root = node('root');
      final a = node('a');
      final b = node('b');
      root.addChild(a);
      a.addChild(b);
      for (final add in <void Function()>[
        () => b.addChild(b),
        () => b.addChild(root),
        () => b.insertChildAt(0, a),
        () => b.addChildren([node('ok'), a]),
      ]) {
        expect(add, throwsArgumentError);
      }
      expect(root.parent, isNull);
      expect(a.parent, same(root));
      expect(b.parent, same(a));
      expect(b.childCount, 0);
      expect([for (final n in root.descendants()) n.id], ['root', 'a', 'b']);
    });
  });

  test('a custom filter expression applies while no filter has values', () {
    final big = Filter<_Item, bool>(id: 'big', test: (i, v) => i.value > 2);
    final filter = FilterManager<_Item>(filters: [big]);
    final controller =
        CollectionController<_Item>(
          keyOf: (i) => i.id,
          filter: filter,
        )..addAll([
          for (final v in [1, 2, 3]) _Item('$v', v),
        ]);
    addTearDown(() {
      controller.dispose();
      filter.dispose();
    });
    List<int> values() => [for (final i in controller.items) i.value];
    filter.setExpression(const FilterNever<_Item>());
    expect(filter.filter(controller.sourceItems), isEmpty);
    expect(values(), isEmpty);
    // An empty filter passes every item, so its negation passes none.
    filter.setExpression(~big.ref);
    expect(values(), isEmpty);
    big.add(true);
    expect(values(), [1, 2]);
    filter.setExpression(null);
    expect(values(), [3]);
  });

  test('section aggregates count an item in several multi-value '
      'subsections once', () {
    final group = GroupManager<_Tagged>(
      options: [
        GroupOption<_Tagged, String>(id: 'dept', valueBuilder: (r) => r.dept),
        GroupOption<_Tagged, String>.multi(
          id: 'tags',
          valuesBuilder: (r) => r.tags,
          order: 1,
        ),
      ],
    );
    final controller =
        CollectionController<_Tagged>(
          keyOf: (r) => r.id,
          group: group,
        )..addAll([
          (id: '1', dept: 'd', tags: ['x', 'y']),
          (id: '2', dept: 'd', tags: ['x']),
        ]);
    final aggregations = AggregationManager<_Tagged>(
      aggregations: [Aggregation.count<_Tagged>(id: 'count')],
    );
    final projection = CollectionProjection<_Tagged>(
      controller: controller,
      aggregations: aggregations,
    );
    addTearDown(() {
      projection.dispose();
      controller.dispose();
      group.close();
      aggregations.close();
    });
    expect(projection.headerAt(0)!.groupId, 'dept:d');
    expect(projection.headerAt(0)!.totalCount, 3, reason: 'references');
    expect(projection.aggregatesAt(0)!['count'], 2);
    // Each tag section counts its own items.
    expect(projection.headerAt(1)!.label, 'x');
    expect(projection.aggregatesAt(1)!['count'], 2);
  });

  test('a group label keeps a slash of its group key', () {
    final group = GroupManager<_Tagged>(
      options: [
        GroupOption<_Tagged, String>(id: 'dept', valueBuilder: (r) => r.dept),
        GroupOption<_Tagged, String>(
          id: 'month',
          valueBuilder: (r) => r.tags.first,
          order: 1,
        ),
      ],
    );
    final controller =
        CollectionController<_Tagged>(
          keyOf: (r) => r.id,
          group: group,
        )..addAll([
          (id: '1', dept: 'R&D/QA', tags: ['2024/01']),
        ]);
    final slots = CollectionProjection<_Tagged>(controller: controller);
    addTearDown(() {
      slots.dispose();
      controller.dispose();
      group.close();
    });
    expect(slots.headerAt(0)!.groupId, 'dept:R&D%2FQA');
    expect(slots.headerAt(0)!.label, 'R&D/QA');
    expect(slots.headerAt(1)!.groupId, 'dept:R&D%2FQA/month:2024%2F01');
    expect(slots.headerAt(1)!.label, '2024/01');
  });
}

typedef _Tagged = ({String id, String dept, List<String> tags});
