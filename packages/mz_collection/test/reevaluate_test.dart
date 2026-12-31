import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Item = ({String id, int price, String team, String? parent});

List<_Item> _items(int count) => [
  for (var i = 0; i < count; i++)
    (
      id: '$i',
      price: i * 7 % 10,
      team: 'team ${i % 3}',
      parent: i < 4 ? null : '${i % 4}',
    ),
];

/// What the closures of a collection read.
class _Reads {
  int min = 0;
  int sign = 1;
  int parts = 3;
  bool nested = true;
}

CollectionController<_Item> _collection(
  _Reads reads, {
  bool grouped = false,
  bool tree = false,
  int? sliceThreshold,
}) => CollectionController<_Item>(
  keyOf: (item) => item.id,
  sliceThreshold: sliceThreshold,
  filter: FilterManager(
    filters: [
      Filter<_Item, bool>(
        id: 'price',
        values: const {true},
        test: (item, _) => item.price >= reads.min,
      ),
    ],
  ),
  sort: SortManager(
    options: [
      ValueSortOption<_Item, num>(
        id: 'price',
        sortIdentifier: (item) => reads.sign * item.price,
        sortOrder: SortOrder.ascending,
      ),
    ],
  ),
  group: grouped
      ? GroupManager(
          options: [
            GroupOption<_Item, int>(
              id: 'part',
              valueBuilder: (item) => int.parse(item.id) % reads.parts,
            ),
          ],
        )
      : null,
  parentKeyOf: tree ? (item) => reads.nested ? item.parent : null : null,
);

List<String> _rows(CollectionController<_Item> collection) => [
  for (final node in [collection.root, ...collection.root.descendants()])
    for (var i = 0; i < node.length; i++) '${node.id}/${node.at(i).id}',
];

void main() {
  group('CollectionController.reevaluate', () {
    test('filters, sorts and groups by what the closures read now', () {
      final reads = _Reads();
      final collection = _collection(reads, grouped: true)..addAll(_items(12));
      addTearDown(collection.dispose);
      final before = _rows(collection);
      final changes = <CollectionChange>[];
      collection.addChangeListener(() => changes.addAll(collection.changes));

      reads
        ..min = 5
        ..sign = -1
        ..parts = 2;
      collection.reevaluate();

      final fresh = _collection(reads, grouped: true)..addAll(_items(12));
      addTearDown(fresh.dispose);
      expect(_rows(collection), isNot(before));
      expect(_rows(collection), _rows(fresh));
      expect(changes, [
        isA<CollectionRebuilt>().having(
          (change) => change.cause,
          'cause',
          CollectionRebuildCause.filter,
        ),
      ]);
    });

    test('keeps the selection and the closed sections', () {
      final reads = _Reads();
      final collection = _collection(reads, grouped: true)..addAll(_items(12));
      addTearDown(collection.dispose);
      final section = collection.root.children.first.id;
      collection
        ..selection.select('9')
        ..setExpanded(section, expanded: false);

      reads.sign = -1;
      collection.reevaluate();

      expect(collection.selection.isSelected('9'), isTrue);
      expect(collection.isExpanded(section), isFalse);
    });

    for (final sliceThreshold in [null, 1]) {
      test('keeps a branch closed that the filter had opened '
          '(sliceThreshold: $sliceThreshold)', () async {
        final reads = _Reads();
        final collection = _collection(
          reads,
          tree: true,
          sliceThreshold: sliceThreshold,
        )..addAll(_items(12));
        addTearDown(collection.dispose);
        expect(collection.isExpanded('1'), isTrue);
        collection.setExpanded('1', expanded: false);

        reads.min = 1;
        collection.reevaluate();
        await collection.whenSettled();
        expect(collection.isExpanded('1'), isFalse);
        expect(collection.isExpanded('2'), isTrue);

        collection.filter!['price']!.replaceAll([false]);
        await collection.whenSettled();
        expect(collection.isExpanded('1'), isTrue);
      });
    }

    test('works in slices above the threshold', () async {
      final reads = _Reads();
      final collection = _collection(reads, sliceThreshold: 10)
        ..addAll(_items(5000));
      addTearDown(collection.dispose);

      reads.min = 9;
      collection.reevaluate();
      await collection.whenSettled();

      expect(collection.root.length, 500);
    });

    for (final seed in fuzzSeeds(30)) {
      test('shows what a new collection would show (seed $seed)', () {
        final random = Random(seed);
        final reads = _Reads();
        final grouped = random.nextBool();
        final tree = !grouped && random.nextBool();
        final items = _items(5 + random.nextInt(30));
        final collection = _collection(reads, grouped: grouped, tree: tree)
          ..addAll(items);
        addTearDown(collection.dispose);
        for (var step = 0; step < 8; step++) {
          switch (random.nextInt(4)) {
            case 0:
              reads.min = random.nextInt(10);
            case 1:
              reads.sign = -reads.sign;
            case 2:
              reads.parts = 1 + random.nextInt(4);
            default:
              reads.nested = !reads.nested;
          }
          collection.reevaluate();
          final fresh = _collection(reads, grouped: grouped, tree: tree)
            ..addAll(items);
          expect(_rows(collection), _rows(fresh), reason: 'step $step');
          fresh.dispose();
        }
      });
    }
  });

  group('Filter.adoptClosuresOf', () {
    test('keeps the values, the listeners and the expressions', () {
      final told = <String>[];
      Filter<_Item, int> atLeast(int plus, String name) => Filter(
        id: 'min',
        values: const {5},
        test: (item, min) => item.price >= min + plus,
        onChanged: (_) => told.add(name),
      );
      final live = atLeast(0, 'old')..replaceAll([1]);
      final manager = FilterManager<_Item>(filters: [live])
        ..setExpression(live.ref);
      addTearDown(manager.dispose);
      told.clear();
      var notified = 0;
      manager.addChangeListener(() => notified++);

      live.adoptClosuresOf(atLeast(2, 'new'));
      expect(live.values, {1});
      expect((told.length, notified), (0, 0));
      expect(manager.filter(_items(10)).map((item) => item.price), [
        7,
        4,
        8,
        5,
        9,
        6,
        3,
      ]);

      live.add(4);
      expect(told, ['new']);
      expect(notified, 1);
    });
  });
}
