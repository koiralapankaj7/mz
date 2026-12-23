import 'dart:async';
import 'dart:math';

import 'package:meta/meta.dart';
import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef Order = ({String id, String category, int amount});
Order order(String id, {String category = 'A', int amount = 1}) =>
    (id: id, category: category, amount: amount);

void main() {
  test('mutations identify entities by keys regardless of entity equality', () {
    const first = _EqualEntity('a');
    const second = _EqualEntity('b');
    const replacement = _EqualEntity('b', value: 2);
    final controller = CollectionController<_EqualEntity>(
      keyOf: (item) => item.id,
    )..addAll([first, second]);
    addTearDown(controller.dispose);
    controller.update('b', (_) => replacement);
    expect(identical(controller.sourceItems[0], first), isTrue);
    expect(identical(controller['b'], replacement), isTrue);
    controller.remove('b');
    expect(identical(controller.sourceItems.single, first), isTrue);
  });

  test('updates reject changed identity without corrupting the index', () {
    final controller = CollectionController<Order>(keyOf: (item) => item.id)
      ..add(order('a'));
    addTearDown(controller.dispose);
    expect(
      () => controller.update('a', (_) => order('b')),
      throwsArgumentError,
    );
    expect(controller.containsKey('a'), isTrue);
    expect(controller.containsKey('b'), isFalse);
  });

  test('bulk admission is atomic and consumes one-shot input once', () {
    final controller = CollectionController<Order>(keyOf: (item) => item.id)
      ..add(order('a'));
    addTearDown(controller.dispose);
    Iterable<Order> failing() sync* {
      yield order('b');
      throw StateError('input failed');
    }

    expect(() => controller.addAll(failing()), throwsStateError);
    expect(controller.sourceItems.map((item) => item.id), ['a']);
    var reads = 0;
    Iterable<Order> once() sync* {
      reads++;
      if (reads > 1) throw StateError('second read');
      yield order('a', amount: 9);
      yield order('c');
    }

    controller.upsertAll(once());
    expect(reads, 1);
    expect(controller['a']!.amount, 9);
    expect(controller.sourceItems.map((item) => item.id), ['a', 'c']);
  });

  test(
    'complete insert move diff and replace contracts retain direct references',
    () {
      final a = order('a');
      final b = order('b');
      final c = order('c');
      final controller = CollectionController<Order>(keyOf: (item) => item.id)
        ..addAll([a, b]);
      addTearDown(controller.dispose);
      controller.insert(1, c);
      expect(controller.sourceItems.map((item) => item.id), ['a', 'c', 'b']);
      controller.move(2, 0);
      expect(controller.sourceItems.map((item) => item.id), ['b', 'a', 'c']);
      final changed = order('a', amount: 7);
      controller.applyDiff(upserts: [changed], removals: ['b']);
      expect(controller.sourceItems.map((item) => item.id), ['a', 'c']);
      expect(identical(controller.sourceItems.first, changed), isTrue);
      controller.replaceAll([c, changed]);
      expect(controller.sourceItems.map((item) => item.id), ['c', 'a']);
    },
  );

  test(
    'removed keys prune all selection scopes and hidden selections survive',
    () {
      final filter = Filter<Order, String>(
        id: 'category',
        test: (item, value) => item.category == value,
      );
      final manager = FilterManager<Order>(filters: [filter]);
      final controller = CollectionController<Order>(
        keyOf: (item) => item.id,
        filter: manager,
      )..addAll([order('a'), order('b', category: 'B')]);
      addTearDown(controller.dispose);
      addTearDown(manager.dispose);
      controller.selection.select('b', state: Tristate.yes);
      controller.selection.select('b', scope: 'tab', state: Tristate.yes);
      filter.add('A');
      expect(controller.selection.isSelected('b'), isTrue);
      controller.remove('b');
      expect(controller.selection.allSelected, isEmpty);
    },
  );

  test(
    'group-changing updates preserve collapse for unchanged group identity',
    () {
      final groups = GroupManager<Order>(
        options: [
          GroupOption<Order, String>(
            id: 'category',
            valueBuilder: (item) => item.category,
          ),
        ],
      );
      final controller = CollectionController<Order>(
        keyOf: (item) => item.id,
        group: groups,
      )..addAll([order('a'), order('b', category: 'B')]);
      addTearDown(controller.dispose);
      addTearDown(groups.dispose);
      controller.root.findNode('category:A')!.collapse(state: Tristate.yes);
      controller.update('b', (_) => order('b', category: 'C'));
      expect(controller.root.findNode('category:A')!.isCollapsed, isTrue);
      expect(controller.root.findNode('category:B'), isNull);
      expect(controller.root.findNode('category:C')!.single.id, 'b');
    },
  );

  test('randomized mutations agree with direct keyed reference model', () {
    final random = Random(7129);
    final controller = CollectionController<Order>(keyOf: (item) => item.id);
    addTearDown(controller.dispose);
    final reference = <String, Order>{};
    for (var i = 0; i < 500; i++) {
      final id = '${random.nextInt(60)}';
      if (random.nextBool()) {
        final value = order(id, amount: i);
        reference[id] = value;
        controller.upsert(value);
      } else {
        reference.remove(id);
        controller.remove(id);
      }
      expect(controller.sourceItems.map((item) => item.id), reference.keys);
      for (final MapEntry(:key, :value) in reference.entries) {
        expect(identical(controller[key], value), isTrue);
      }
    }
  });

  test(
    'visible indexed projection is direct and canonical storage has '
    'no item slots',
    () {
      final groups = GroupManager<Order>(
        options: [
          GroupOption<Order, String>(
            id: 'category',
            valueBuilder: (item) => item.category,
          ),
        ],
      );
      final a = order('a');
      final controller = CollectionController<Order>(
        keyOf: (item) => item.id,
        group: groups,
      )..addAll([a, order('b', category: 'B')]);
      final projection = CollectionProjection<Order>(controller: controller);
      addTearDown(controller.dispose);
      addTearDown(groups.dispose);
      addTearDown(projection.dispose);
      expect(projection.isHeader(0), isTrue);
      expect(identical(projection.getItem(1), a), isTrue);
      expect(projection.depthAt(1), 1);
      expect(projection.indexOfKey('a'), 1);
      projection.collapse('category:A');
      expect(projection.indexOfKey('a'), -1);
      projection.expand('category:A');
      expect(
        identical(projection.getItem(projection.indexOfKey('a')), a),
        isTrue,
      );
    },
  );

  test(
    'manager composition preserves search sort aggregates links and '
    'serialization',
    () {
      final search = SearchFilter<Order>(valuesRetriever: (item) => [item.id]);
      final filter = FilterManager<Order>(filters: [search]);
      final sort = SortManager<Order>(
        options: [
          ValueSortOption<Order, int>(
            id: 'amount',
            sortIdentifier: (item) => item.amount,
          ),
        ],
      );
      final controller = CollectionController<Order>(
        keyOf: (item) => item.id,
        filter: filter,
        sort: sort,
      )..addAll([order('b', amount: 3), order('a', amount: 5)]);
      addTearDown(controller.dispose);
      addTearDown(filter.dispose);
      addTearDown(sort.dispose);
      expect(controller.items.first.id, 'b');
      final aggregate = AggregationManager<Order>(
        aggregations: [
          Aggregation.sum<Order>(id: 'sum', valueGetter: (item) => item.amount),
        ],
      );
      addTearDown(aggregate.dispose);
      expect(aggregate.aggregate(controller.sourceItems).get<double>('sum'), 8);
      final links = LinkManager()
        ..add(
          const NodeLink(
            id: 'link',
            sourceId: 'a',
            targetId: 'b',
            type: 'related',
          ),
        );
      addTearDown(links.dispose);
      expect(links.findPath('a', 'b'), ['a', 'b']);
      controller.selection.select('a', state: Tristate.yes);
      final json = controller.captureState().toJson();
      controller.selection.clearAll();
      controller.restoreState(CollectionSnapshot.fromJson(json));
      expect(controller.selection.isSelected('a'), isTrue);
    },
  );

  test(
    'closed controller rejects writes and releases source/projection caches',
    () async {
      final controller = CollectionController<Order>(keyOf: (item) => item.id)
        ..add(order('a'));
      final source = controller.sourceItems;
      controller.dispose();
      expect(source, isEmpty);
      expect(controller.visibleItems, isEmpty);
      expect(() => controller.add(order('b')), throwsStateError);
      expect(() => controller.replaceAll([order('c')]), throwsStateError);
      await Future<void>.delayed(Duration.zero);
      expect(controller.length, 0);
    },
  );

  test(
    'pagination deduplicates initial load and rejects late disposed response',
    () async {
      final response = Completer<PageResponse<Order>>();
      var requests = 0;
      final controller = CollectionController<Order>(
        keyOf: (item) => item.id,
        dataLoader: (request) {
          requests++;
          return response.future;
        },
      );
      final first = controller.load();
      final second = controller.load();
      expect(requests, 1);
      controller.dispose();
      response.complete(
        PageResponse(items: [order('late')], nextToken: PageToken.end),
      );
      await Future.wait([first, second]);
      expect(controller.length, 0);
    },
  );

  test(
    'refresh retires obsolete request before new response applies',
    () async {
      final responses = <Completer<PageResponse<Order>>>[];
      final controller = CollectionController<Order>(
        keyOf: (item) => item.id,
        dataLoader: (request) {
          final completion = Completer<PageResponse<Order>>();
          responses.add(completion);
          return completion.future;
        },
      );
      addTearDown(controller.dispose);
      final obsolete = controller.load();
      final fresh = controller.refresh();
      responses[1].complete(
        PageResponse(items: [order('fresh')], nextToken: PageToken.end),
      );
      await fresh;
      responses[0].complete(
        PageResponse(items: [order('stale')], nextToken: PageToken.end),
      );
      await obsolete;
      expect(controller.sourceItems.map((item) => item.id), ['fresh']);
    },
  );

  test(
    'legacy response prepend replace and consumed offsets use adapter '
    'semantics',
    () async {
      final seen = <PageRequest>[];
      var count = 0;
      final controller = CollectionController<Order>(
        keyOf: (item) => item.id,
        dataLoader: (request) async {
          seen.add(request);
          count++;
          return switch (count) {
            1 => PageResponse(
              items: [order('a')],
              consumedCount: 20,
              nextToken: const PageToken.offset(20),
            ),
            2 => PageResponse(
              items: [order('b')],
              consumedCount: 20,
              nextToken: const PageToken.offset(40),
              application: PageApplication.prepend,
            ),
            _ => PageResponse(
              items: [order('c')],
              nextToken: PageToken.end,
              application: PageApplication.replace,
            ),
          };
        },
      );
      addTearDown(controller.dispose);
      await controller.load();
      await controller.load();
      expect(controller.sourceItems.map((item) => item.id), ['b', 'a']);
      expect((seen[1].token as OffsetToken).offset, 20);
      await controller.load();
      expect((seen[2].token as OffsetToken).offset, 40);
      expect(controller.sourceItems.single.id, 'c');
    },
  );
}

@immutable
class _EqualEntity {
  const _EqualEntity(this.id, {this.value = 0});
  final String id;
  final int value;
  @override
  bool operator ==(Object other) => other is _EqualEntity;
  @override
  int get hashCode => 0;
}
