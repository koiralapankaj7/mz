import 'dart:async';
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Item = ({String id, String team, String? parent});

List<_Item> _items(int count) => [
  for (var i = 0; i < count; i++)
    (id: '$i', team: 'team ${i % 3}', parent: i < 4 ? null : '${i % 4}'),
];

String? _parentOf(_Item item) => item.parent;

String? _numberBefore(_Item item) =>
    item.id == '0' ? null : '${int.parse(item.id) - 1}';

/// The shape of a collection: whether and how it nests its items.
typedef _Shape = ({
  bool grouped,
  bool treeInGroups,
  String? Function(_Item)? parentKeyOf,
});

CollectionController<_Item> _collection(
  _Shape shape, {
  int? sliceThreshold,
  DataLoader<_Item>? dataLoader,
}) => CollectionController<_Item>(
  keyOf: (item) => item.id,
  parentKeyOf: shape.parentKeyOf,
  treeInGroups: shape.treeInGroups,
  sliceThreshold: sliceThreshold,
  dataLoader: dataLoader,
  group: GroupManager(options: _groups(shape)),
);

List<GroupOption<_Item, String>> _groups(_Shape shape) => [
  if (shape.grouped) GroupOption(id: 'team', valueBuilder: (item) => item.team),
];

List<Object> _shown(CollectionController<_Item> collection) => [
  collection.isTree,
  collection.isGroupedTree,
  for (final node in [collection.root, ...collection.root.descendants()])
    for (var i = 0; i < node.length; i++) '${node.id}/${node.at(i).id}',
];

const _Shape _flat = (grouped: false, treeInGroups: false, parentKeyOf: null);

void main() {
  group('CollectionController.setTree', () {
    test('nests the items and lets them lie flat again', () {
      final collection = _collection(_flat)..addAll(_items(8));
      addTearDown(collection.dispose);
      collection.selection.select('5');
      final flat = _shown(collection);

      collection.setTree(_parentOf);
      expect(collection.isTree, isTrue);
      expect(collection.root.length, 4);
      expect(collection.root.findNode('1')?.at(0).id, '5');
      expect(collection.selection.isSelected('5'), isTrue);

      collection.setTree(null);
      expect(_shown(collection), flat);
      expect(collection.selection.isSelected('5'), isTrue);
    });

    test('keeps the page that is loading', () async {
      final answer = Completer<PageResponse<_Item>>();
      final collection = _collection(_flat, dataLoader: (_) => answer.future);
      addTearDown(collection.dispose);
      final load = collection.load();

      collection.setTree(_parentOf);
      expect(collection.pagination.isAnyLoading, isTrue);

      answer.complete(PageResponse(items: _items(8)));
      await load;
      expect(collection.length, 8);
      expect(collection.root.length, 4);
    });

    test('takes the items that join and leave with the tree', () {
      final items = _items(8);
      final collection = _collection(_flat)..addAll(items.take(6));
      addTearDown(collection.dispose);
      collection.selection.selectAll(['1', '5']);

      collection.setTree(
        _parentOf,
        items: [...items.skip(5), ...items.take(4)],
      );
      final fresh = _collection((
        grouped: false,
        treeInGroups: false,
        parentKeyOf: _parentOf,
      ))..addAll([...items.skip(5), ...items.take(4)]);
      addTearDown(fresh.dispose);
      expect(_shown(collection), _shown(fresh));
      expect(collection.containsKey('4'), isFalse);
      expect(collection.selection.selectedKeys(), {'1', '5'});
    });

    for (final seed in fuzzSeeds(30)) {
      test('is as if it had been made so (seed $seed)', () {
        final random = Random(seed);
        var items = _items(5 + random.nextInt(20))..shuffle(random);
        var shape = _flat;
        final collection = _collection(shape)..addAll(items);
        addTearDown(collection.dispose);
        for (var step = 0; step < 10; step++) {
          shape = (
            grouped: random.nextBool(),
            treeInGroups: random.nextBool(),
            parentKeyOf: [null, _parentOf, _numberBefore][random.nextInt(3)],
          );
          if (random.nextBool()) {
            collection.group!.setAll(_groups(shape));
            collection.setTree(
              shape.parentKeyOf,
              treeInGroups: shape.treeInGroups,
            );
          } else {
            items = [
              for (final item in _items(25))
                if (random.nextInt(4) > 0) item,
            ]..shuffle(random);
            collection
              ..setTree(
                shape.parentKeyOf,
                treeInGroups: shape.treeInGroups,
                items: items,
              )
              ..group!.setAll(_groups(shape));
          }
          final fresh = _collection(shape)..addAll(items);
          expect(_shown(collection), _shown(fresh), reason: 'step $step');
          fresh.dispose();
        }
      });
    }
  });

  test('defaultPageSize is asked for by the next page', () async {
    final limits = <int>[];
    final collection = _collection(
      _flat,
      dataLoader: (request) async {
        limits.add(request.limit);
        return PageResponse(
          items: _items(limits.length),
          nextToken: PageToken.offset(limits.length),
        );
      },
    );
    addTearDown(collection.dispose);
    await collection.load();
    collection.defaultPageSize = 7;
    await collection.load();
    expect(limits, [20, 7]);
    expect(() => collection.defaultPageSize = 0, throwsArgumentError);
    expect(collection.defaultPageSize, 7);
  });

  test('sliceThreshold decides about the next rebuild', () async {
    final collection = _collection(_flat)..addAll(_items(50));
    addTearDown(collection.dispose);
    collection.reevaluate();
    expect(collection.isRebuilding, isFalse);

    collection.sliceThreshold = 10;
    collection.reevaluate();
    expect(collection.isRebuilding, isTrue);
    await collection.whenSettled();
    expect(collection.length, 50);
  });

  test('revisionOf decides about the updates queued from then on', () {
    final collection = _collection(_flat)..addAll(_items(1));
    addTearDown(collection.dispose);
    _Item named(String team) => (id: '0', team: team, parent: null);

    collection
      ..revisionOf = ((item) => item.team)
      ..queueUpdate(named('z'))
      ..queueUpdate(named('y'))
      ..flushUpdates();
    expect(collection['0']!.team, 'z');

    collection
      ..revisionOf = null
      ..queueUpdate(named('y'))
      ..flushUpdates();
    expect(collection['0']!.team, 'y');
  });
}
