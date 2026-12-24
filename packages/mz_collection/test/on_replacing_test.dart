// [CollectionController.onReplacing]: an owner that gets other closures all the
// time puts the last ones to use when all items are other ones, and only then.
import 'dart:async';
import 'dart:math';

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Item = ({String id, int price});

_Item _item(int id, [int price = 0]) => (id: '$id', price: price);

/// A collection whose filter, sort and keys read the [given] numbers only from
/// the next time on that all items are replaced.
class _Owner {
  _Owner({bool isTree = false, DataLoader<_Item>? dataLoader}) {
    collection = CollectionController<_Item>(
      keyOf: (item) {
        reads++;
        return '${taken.prefix}${item.id}';
      },
      dataLoader: dataLoader,
      parentKeyOf: isTree ? (_) => null : null,
      filter: FilterManager(
        filters: [
          Filter<_Item, bool>(
            id: 'price',
            values: const {true},
            test: (item, _) => item.price >= taken.min,
          ),
        ],
      ),
      sort: SortManager(
        options: [
          ValueSortOption<_Item, num>(
            id: 'price',
            sortIdentifier: (item) => taken.sign * item.price,
            sortOrder: SortOrder.ascending,
          ),
        ],
      ),
    )..onReplacing = _take;
  }

  late final CollectionController<_Item> collection;

  ({int min, int sign, String prefix}) given = (min: 0, sign: 1, prefix: '');
  late ({int min, int sign, String prefix}) taken = given;

  /// How often it was asked for them.
  int asked = 0;

  /// How often a key was read, and how often before it was first asked.
  int reads = 0;
  int readsBefore = 0;

  bool _take() {
    if (asked++ == 0) readsBefore = reads;
    final isOther = given != taken;
    taken = given;
    return isOther;
  }

  /// Runs [change] and returns how often it was asked in it.
  Future<int> askedIn(FutureOr<void> Function() change) async {
    asked = reads = readsBefore = 0;
    await change();
    expect(readsBefore, 0, reason: 'an item was read before');
    return asked;
  }

  List<String> get rows => [
    for (final item in collection.visibleItems)
      '${collection.keyOf(item)}=${item.price}',
  ];
}

void main() {
  test('is called before the items are read', () async {
    final owner = _Owner(
      dataLoader: (_) async =>
          PageResponse(items: [_item(1, 5)], nextToken: PageToken.end),
    );
    final collection = owner.collection;
    addTearDown(collection.dispose);
    final stream = StreamController<List<_Item>>(sync: true);
    addTearDown(stream.close);
    collection.bindStream(stream.stream);

    final changes = <String, FutureOr<void> Function()>{
      'the first item': () => collection.add(_item(1)),
      'another list': () => collection.replaceAll([_item(2), _item(3)]),
      'a refresh': collection.refresh,
      'a snapshot of a stream': () => stream.add([_item(4)]),
    };
    for (final MapEntry(:key, value: change) in changes.entries) {
      expect(await owner.askedIn(change), greaterThan(0), reason: key);
    }
  });

  test('is not called for some of the items, or the same ones', () async {
    final owner = _Owner();
    final collection = owner.collection..replaceAll([_item(1), _item(2)]);
    addTearDown(collection.dispose);

    expect(
      await owner.askedIn(() {
        collection
          ..add(_item(3))
          ..upsertAll([_item(1, 4), _item(5)])
          ..remove('2')
          ..applyDiff(upserts: [_item(6)], removals: ['3']);
        collection.filter!['price']!.replaceAll({});
        collection
          ..reevaluate()
          ..setTree(null);
      }),
      0,
    );
  });

  test('a snapshot reads the items that stay by the other closures', () async {
    final owner = _Owner();
    addTearDown(owner.collection.dispose);
    final stream = StreamController<List<_Item>>(sync: true);
    addTearDown(stream.close);
    owner.collection.bindStream(stream.stream);
    final items = [_item(1, 1), _item(2, 2), _item(3, 3)];
    stream.add(items);
    expect(owner.rows, ['1=1', '2=2', '3=3']);

    owner.given = (min: 2, sign: -1, prefix: 'k');
    expect(owner.rows, ['1=1', '2=2', '3=3']);
    stream.add(items);
    expect(owner.rows, ['k3=3', 'k2=2']);
    expect(owner.collection.containsKey('1'), isFalse);
  });

  test('a snapshot is patched in when the closures stay', () async {
    final owner = _Owner();
    addTearDown(owner.collection.dispose);
    final stream = StreamController<List<_Item>>(sync: true);
    addTearDown(stream.close);
    owner.collection.bindStream(stream.stream);
    stream.add([_item(1, 1), _item(2, 2)]);
    final changes = <CollectionChange>[];
    owner.collection.addChangeListener(
      () => changes.addAll(owner.collection.changes),
    );
    stream.add([_item(1, 1), _item(2, 3)]);
    expect(changes, [isA<CollectionItemUpdated>()]);
  });

  for (final seed in fuzzSeeds(40)) {
    test('no two items are read by different closures (seed $seed)', () async {
      final random = Random(seed);
      List<_Item> someItems() => [
        for (var i = 0; i < 6; i++)
          if (random.nextBool()) _item(i, random.nextInt(8)),
      ];
      var page = <_Item>[];
      final owner = _Owner(
        isTree: seed.isOdd,
        dataLoader: (_) async =>
            PageResponse(items: page, nextToken: PageToken.end),
      );
      final collection = owner.collection;
      addTearDown(collection.dispose);
      final stream = StreamController<List<_Item>>(sync: true);
      addTearDown(stream.close);
      collection.bindStream(stream.stream);

      var items = <_Item>[];
      for (var step = 0; step < 25; step++) {
        owner.given = (
          min: random.nextInt(4),
          sign: random.nextBool() ? 1 : -1,
          prefix: random.nextInt(4) == 0 ? 'k$step ' : owner.given.prefix,
        );
        final before = items;
        final String what;
        switch (random.nextInt(5)) {
          case 0:
            what = 'replaceAll';
            collection.replaceAll(items = someItems());
          case 1:
            what = 'snapshot';
            stream.add(items = someItems());
          case 2:
            what = 'refresh';
            page = items = someItems();
            await collection.refresh();
          case 3:
            what = 'clear';
            collection.clear();
            items = [];
          default:
            what = 'add';
            final item = _item(10 + step, random.nextInt(8));
            collection.add(item);
            items = [...items, item];
        }
        final reason = 'seed $seed, step $step: $what';
        final used = owner.taken;
        if (what != 'clear' && (what != 'add' || before.isEmpty)) {
          expect(used, owner.given, reason: reason);
        }
        final expected = [
          for (final item in items)
            if (item.price >= used.min) item,
        ]..sort((a, b) => (a.price - b.price) * used.sign);
        expect(
          owner.rows.toSet(),
          {
            for (final item in expected)
              '${used.prefix}${item.id}=${item.price}',
          },
          reason: reason,
        );
        expect(
          [for (final row in owner.rows) row.split('=').last],
          [for (final item in expected) '${item.price}'],
          reason: reason,
        );
      }
    });
  }
}
