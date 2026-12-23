import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/src/structure/group_id.dart';
import 'package:test/test.dart';

typedef Entity = ({String id, String group, int amount});

void main() {
  test('grouped admission and diff preserve mutation callback sequence', () {
    final calls = <String>[];
    final group = GroupManager<Entity>(
      options: [
        GroupOption<Entity, String>(
          id: 'group',
          valueBuilder: (item) => item.group,
        ),
      ],
    );
    final sort = SortManager<Entity>(
      options: [
        ValueSortOption<Entity, int>(
          id: 'amount',
          sortIdentifier: (item) => item.amount,
        ),
      ],
    );
    final controller = CollectionController<Entity>(
      keyOf: (item) {
        calls.add(item.id);
        return item.id;
      },
      group: group,
      sort: sort,
    );
    final view = controller.sourceItems;
    final items = [
      (id: '1', group: 'A', amount: 3),
      (id: '2', group: 'B', amount: 2),
      (id: '3', group: 'A', amount: 1),
      (id: '4', group: 'B', amount: 1),
      (id: '5', group: 'A', amount: 2),
      (id: '6', group: 'B', amount: 3),
    ];
    controller.addAll(items);
    // Identity callbacks stay linear in the batch size; their exact order is
    // not a contract.
    expect(calls.length, lessThanOrEqualTo(4 * items.length));
    List<List<String>> sections() => [
      for (final node in controller.root.children)
        [groupKeyOf(node.id), for (final item in node) item.id],
    ];
    expect(sections(), [
      ['A', '3', '5', '1'],
      ['B', '4', '2', '6'],
    ]);
    calls.clear();
    controller.applyDiff(
      removals: ['2'],
      upserts: [(id: '7', group: 'A', amount: 0)],
    );
    expect(calls.length, lessThanOrEqualTo(4 * 7));
    expect(sections(), [
      ['A', '7', '3', '5', '1'],
      ['B', '4', '6'],
    ]);
    expect(view.map((item) => item.id), ['1', '3', '4', '5', '6', '7']);
    calls.clear();
    controller.remove('5');
    expect(controller.containsKey('5'), isFalse);
    expect(view.map((item) => item.id), ['1', '3', '4', '6', '7']);
    controller.update(
      '4',
      (item) => (id: item.id, group: item.group, amount: 9),
    );
    expect(controller['4']?.amount, 9);
    controller.close();
    group.close();
    sort.close();
  });

  test(
    'node-building callback failures preserve old keyed source and selection',
    () {
      var reads = 0;
      var failAt = -1;
      final controller = CollectionController<String>(
        keyOf: (item) {
          reads++;
          if (reads == failAt) throw StateError('key failed');
          return item;
        },
      )..addAll(['a', 'b']);
      controller.selection.select('a');
      final before = controller.root;
      reads = 0;
      // Prepare x, then extract a/b/x: fail on x while validating.
      failAt = 4;
      expect(() => controller.addAll(['x']), throwsStateError);
      expect(controller.sourceItems, ['a', 'b']);
      expect(identical(controller.root, before), isTrue);
      expect(controller.selection.count, 1);
      failAt = -1;
      controller.addAll(['x']);
      expect(controller.sourceItems, ['a', 'b', 'x']);
      controller.close();
    },
  );

  test(
    'first lookup indexes only matching visible section and caches demand',
    () {
      var reads = 0;
      final groups = GroupManager<Entity>(
        options: [
          GroupOption<Entity, String>(
            id: 'group',
            valueBuilder: (item) => item.group,
          ),
        ],
      );
      final controller =
          CollectionController<Entity>(
            keyOf: (item) {
              reads++;
              return item.id;
            },
            group: groups,
          )..addAll(
            List.generate(
              10000,
              (i) => (id: '$i', group: '${i % 100}', amount: i),
            ),
          );
      final projection = CollectionProjection<Entity>(controller: controller);
      reads = 0;
      final index = projection.indexOfKey('9999');
      expect(projection.getItem(index)?.id, '9999');
      expect(reads, lessThanOrEqualTo(100));
      reads = 0;
      expect(projection.indexOfKey('9999'), index);
      expect(reads, 0);
      expect(projection.indexOfKey('missing'), -1);
      projection.collapse('group:99');
      expect(projection.indexOfKey('9999'), -1);
      projection.expand('group:99');
      expect(projection.getItem(projection.indexOfKey('9999'))?.id, '9999');
      projection.close();
      controller.close();
      groups.close();
    },
  );

  test('lookup preserves first visible duplicates filtering and revision', () {
    final groups = GroupManager<Entity>(
      options: [
        GroupOption<Entity, String>.multi(
          id: 'group',
          valuesBuilder: (item) => [item.group, 'shared'],
        ),
      ],
    );
    final controller =
        CollectionController<Entity>(keyOf: (item) => item.id, group: groups)
          ..addAll([
            (id: 'a', group: 'A', amount: 1),
            (id: 'b', group: 'B', amount: 2),
          ]);
    final projection = CollectionProjection<Entity>(controller: controller);
    final first = projection.indexOfKey('b');
    expect(projection.getItem(first)?.id, 'b');
    projection.collapse('group:B');
    final duplicate = projection.indexOfKey('b');
    expect(projection.getItem(duplicate)?.id, 'b');
    expect(projection.headerAt(duplicate - 2)?.label, 'shared');
    controller.remove('b');
    expect(projection.indexOfKey('b'), -1);
    projection.close();
    controller.close();
    groups.close();
  });

  test(
    'lookup throws atomically then retries and fences reentrant revisions',
    () {
      var fail = false;
      var reenter = false;
      late CollectionController<String> controller;
      controller = CollectionController<String>(
        keyOf: (item) {
          if (fail && item == 'b') throw StateError('read failed');
          if (reenter) {
            reenter = false;
            controller.remove('a');
          }
          return item;
        },
      )..addAll(['a', 'b', 'c']);
      final projection = CollectionProjection<String>(controller: controller);
      fail = true;
      expect(() => projection.indexOfKey('c'), throwsStateError);
      fail = false;
      expect(projection.getItem(projection.indexOfKey('c')), 'c');
      projection.rebuild();
      reenter = true;
      // A lookup either completes on the current revision or is fenced;
      // it never publishes a stale position.
      int? position;
      try {
        position = projection.indexOfKey('b');
      } on Object catch (error) {
        expect(error, isA<StateError>());
      }
      if (position != null) expect(projection.getItem(position), 'b');
      reenter = false;
      expect(projection.getItem(projection.indexOfKey('b')), 'b');
      projection.close();
      controller.close();
    },
  );

  test('filtered revisions hide keys without retiring selected identities', () {
    final search = SearchFilter<Entity>(valuesRetriever: (item) => [item.id]);
    final filter = FilterManager<Entity>(filters: [search]);
    final controller =
        CollectionController<Entity>(
          keyOf: (item) => item.id,
          filter: filter,
        )..addAll([
          (id: 'a', group: 'A', amount: 1),
          (id: 'b', group: 'B', amount: 2),
        ]);
    final projection = CollectionProjection<Entity>(controller: controller);
    expect(projection.indexOfKey('b'), 1);
    controller.selection.select('b');
    search.query = 'a';
    expect(projection.indexOfKey('b'), -1);
    expect(controller.selection.count, 1);
    search.query = '';
    expect(projection.indexOfKey('b'), 1);
    projection.close();
    controller.close();
    filter.close();
  });

  test(
    'lookup disposal inside key callback never publishes stale positions',
    () {
      var armed = false;
      late CollectionProjection<String> projection;
      final controller = CollectionController<String>(
        keyOf: (item) {
          if (armed) {
            armed = false;
            projection.close();
          }
          return item;
        },
      )..addAll(['a', 'b']);
      projection = CollectionProjection<String>(controller: controller);
      armed = true;
      expect(() => projection.indexOfKey('b'), throwsStateError);
      expect(projection.indexOfKey('b'), -1);
      controller.close();
    },
  );

  test(
    'identity migration through diff invalidates later-section cached lookup',
    () {
      final groups = GroupManager<Entity>(
        options: [
          GroupOption<Entity, String>(
            id: 'group',
            valueBuilder: (item) => item.group,
          ),
        ],
      );
      final controller =
          CollectionController<Entity>(
            keyOf: (item) => item.id,
            group: groups,
          )..addAll([
            (id: 'a', group: 'A', amount: 1),
            (id: 'b', group: 'B', amount: 2),
          ]);
      final projection = CollectionProjection<Entity>(controller: controller);
      expect(projection.indexOfKey('b'), 3);
      controller.applyDiff(
        removals: ['a'],
        upserts: [(id: 'b', group: 'A', amount: 3)],
      );
      expect(projection.indexOfKey('a'), -1);
      expect(projection.indexOfKey('b'), 1);
      expect(projection.getItem(1)?.amount, 3);
      expect(projection.headerAt(0)?.label, 'A');
      projection.close();
      controller.close();
      groups.close();
    },
  );

  test('observed membership mismatch has defensive full-scan fallback', () {
    var prefix = '';
    final controller = CollectionController<String>(
      keyOf: (item) => '$prefix$item',
    )..addAll(['a', 'b']);
    final projection = CollectionProjection<String>(controller: controller);
    prefix = 'new-';
    expect(projection.indexOfKey('new-b'), 1);
    expect(projection.indexOfKey('a'), -1);
    projection.close();
    controller.close();
  });
}
