// `CollectionProjection.indexOfKey` finds an item's place without a pass
// over every run of the projection. Counted, not timed:
// `debugScannedElements` (assert-only) counts the items and projection runs
// that lookups visit one by one.

import 'package:mz_collection/mz_collection.dart';
// The scan counter is internal to the package.
import 'package:mz_collection/src/utils/list_utils.dart';
import 'package:test/test.dart';

typedef _Node = ({String id, String? parent, int v});
typedef _Row = ({String id, int g, int v});

const _lookups = 50;

/// An item tree of [n] rows, three levels like the playground's (every
/// 100th row a root, every 10th a branch under it, the rest leaves).
List<_Node> _treeRows(int n) => [
  for (var i = 0; i < n; i++)
    (
      id: 'r$i',
      parent: i % 100 == 0
          ? null
          : i % 10 == 0
          ? 'r${i - i % 100}'
          : 'r${i - i % 10}',
      v: (i * 7919) % n,
    ),
];

/// Elements scanned per `indexOfKey` of a key not looked up before, after
/// one warm-up lookup, in [projection] over [n] rows.
double _perLookup(CollectionProjection<Object?> projection, int n) {
  projection.totalSlots;
  var k = 1;
  String next() => 'r${k++ * 7919 % n}';
  expect(projection.indexOfKey(next()), greaterThanOrEqualTo(0));
  debugScannedElements = 0;
  for (var i = 0; i < _lookups; i++) {
    expect(projection.indexOfKey(next()), greaterThanOrEqualTo(0));
  }
  return debugScannedElements / _lookups;
}

double _treeCost(int n) {
  final controller = CollectionController<_Node>(
    keyOf: (r) => r.id,
    parentKeyOf: (r) => r.parent,
    initiallyExpanded: true,
  )..addAll(_treeRows(n));
  final projection = CollectionProjection<_Node>(controller: controller);
  addTearDown(() {
    projection.dispose();
    controller.dispose();
  });
  return _perLookup(projection, n);
}

double _groupedCost(int n, {required int groups}) {
  final controller = CollectionController<_Row>(
    keyOf: (r) => r.id,
    group: GroupManager<_Row>(
      options: [GroupOption<_Row, int>(id: 'g', valueBuilder: (r) => r.g)],
    ),
  )..addAll([for (var i = 0; i < n; i++) (id: 'r$i', g: i % groups, v: i)]);
  final projection = CollectionProjection<_Row>(controller: controller);
  addTearDown(() {
    projection.dispose();
    controller.dispose();
  });
  return _perLookup(projection, n);
}

double _flatCost(int n) {
  final controller = CollectionController<_Row>(keyOf: (r) => r.id)
    ..addAll([for (var i = 0; i < n; i++) (id: 'r$i', g: 0, v: i)]);
  final projection = CollectionProjection<_Row>(controller: controller);
  addTearDown(() {
    projection.dispose();
    controller.dispose();
  });
  return _perLookup(projection, n);
}

/// Every key's first visible position, read slot by slot.
Map<String, int> _expected<T>(
  CollectionProjection<T> projection,
  String Function(T) keyOf,
) {
  final out = <String, int>{};
  for (var i = 0; i < projection.totalSlots; i++) {
    if (projection.isHeader(i) || projection.loadMoreAt(i) != null) continue;
    out.putIfAbsent(keyOf(projection.getItem(i) as T), () => i);
  }
  return out;
}

/// Checks `indexOfKey` for [keys] in [live] (patched since it was made)
/// and in a projection made now, against a slot-by-slot read.
void _check<T>(
  CollectionController<T> controller,
  CollectionProjection<T> live,
  Iterable<String> keys,
  String Function(T) keyOf,
  String step,
) {
  final fresh = CollectionProjection<T>(controller: controller);
  try {
    final expected = _expected(fresh, keyOf);
    expect(_expected(live, keyOf), expected, reason: step);
    for (final key in keys) {
      expect(live.indexOfKey(key), expected[key] ?? -1, reason: '$step $key');
      expect(fresh.indexOfKey(key), expected[key] ?? -1, reason: '$step $key');
    }
  } finally {
    fresh.dispose();
  }
}

void main() {
  test('a key just removed is found nowhere with O(1) key reads', () {
    var keys = 0;
    final controller = CollectionController<_Row>(
      keyOf: (r) {
        keys++;
        return r.id;
      },
    )..addAll([for (var i = 0; i < 100000; i++) (id: 'r$i', g: 0, v: i)]);
    final projection = CollectionProjection<_Row>(controller: controller);
    addTearDown(() {
      projection.dispose();
      controller.dispose();
    });
    expect(projection.indexOfKey('r0'), 0);
    controller.remove('r0');
    keys = 0;
    expect(projection.indexOfKey('r0'), -1);
    expect(projection.indexOfKey('never'), -1);
    expect(keys, lessThan(10));
    expect(projection.indexOfKey('r1'), 0);
  });

  test('finding a new key in an item tree is not linear in its runs', () {
    final small = _treeCost(10000);
    final large = _treeCost(100000);
    // The counts, for the report of a run.
    // ignore: avoid_print
    print('SCANS indexOfKey tree: $small / $large');
    // 100k rows make about 20,000 runs (every branch row ends a leaf run).
    expect(large, lessThan(100), reason: '10k: $small, 100k: $large');
    expect(large, lessThanOrEqualTo(small * 2 + 10));
  });

  for (final groups in [40, 1000]) {
    test('finding a new key in a list grouped into $groups groups is not '
        'linear in its runs', () {
      final small = _groupedCost(10000, groups: groups);
      final large = _groupedCost(100000, groups: groups);
      // The counts, for the report of a run.
      // ignore: avoid_print
      print('SCANS indexOfKey grouped $groups: $small / $large');
      expect(large, lessThan(100), reason: '10k: $small, 100k: $large');
      expect(large, lessThanOrEqualTo(small * 2 + 10));
    });
  }

  // An update that hides a row from the filters (the playground's
  // Deactivate with filter=active), then a lookup of that row's place (the
  // focused row leaving): the row is not in its section, which the
  // section's key index says at once; before (cycle 27), the lookup read
  // every shown row of the section once per update.
  for (final grouped in [false, true]) {
    test('finding a row an update hid scans nothing '
        '(${grouped ? 'grouped' : 'flat'})', () {
      double cost(int n) {
        final filter = FilterManager<_Row>(
          filters: [
            Filter<_Row, int>(
              id: 'shown',
              test: (r, v) => r.v >= 0,
              values: const [1],
            ),
          ],
        );
        final controller = CollectionController<_Row>(
          keyOf: (r) => r.id,
          filter: filter,
          group: grouped
              ? GroupManager<_Row>(
                  options: [
                    GroupOption<_Row, int>(id: 'g', valueBuilder: (r) => r.g),
                  ],
                )
              : null,
        )..addAll([for (var i = 0; i < n; i++) (id: 'r$i', g: i % 4, v: i)]);
        final projection = CollectionProjection<_Row>(controller: controller);
        addTearDown(() {
          projection.dispose();
          controller.dispose();
          filter.dispose();
        });
        projection.totalSlots;
        var scanned = 0;
        for (var k = 1; k <= 10; k++) {
          final key = 'r${k * 997 % n}';
          expect(projection.indexOfKey(key), greaterThanOrEqualTo(0));
          debugScannedElements = 0;
          controller.update(key, (r) => (id: r.id, g: r.g, v: -1));
          projection.totalSlots;
          expect(projection.indexOfKey(key), -1);
          scanned += debugScannedElements;
        }
        return scanned / 10;
      }

      final small = cost(10000);
      final large = cost(100000);
      // The counts, for the report of a run.
      // ignore: avoid_print
      print(
        'SCANS indexOfKey hidden ${grouped ? 'grouped' : 'flat'}: '
        '$small / $large',
      );
      expect(large, lessThan(100), reason: '10k: $small, 100k: $large');
    });
  }

  test('finding a new key in a flat list scans nothing', () {
    final small = _flatCost(10000);
    final large = _flatCost(100000);
    // The counts, for the report of a run.
    // ignore: avoid_print
    print('SCANS indexOfKey flat: $small / $large');
    expect(large, lessThanOrEqualTo(1), reason: '10k: $small, 100k: $large');
  });

  test('finding every key after a sort reads each row a few times', () {
    const count = 4000;
    var reads = 0;
    final option = ValueSortOption<_Row, int>(
      id: 'v',
      sortIdentifier: (r) {
        reads++;
        return r.v;
      },
    );
    final controller = CollectionController<_Row>(
      keyOf: (r) => r.id,
      sort: SortManager<_Row>(options: [option]),
    )..addAll([for (var i = 0; i < count; i++) (id: 'r$i', g: 0, v: i)]);
    final projection = CollectionProjection<_Row>(controller: controller);
    addTearDown(() {
      projection.dispose();
      controller.dispose();
    });
    option.sortOrder = SortOrder.descending;
    projection.totalSlots;
    reads = 0;
    for (var i = 0; i < count; i++) {
      expect(projection.indexOfKey('r$i'), count - 1 - i);
    }
    expect(reads, lessThan(3 * count));
  });

  test('tree lookups follow expansion, sorts, inserts, removals and '
      'branch moves', () {
    final sortOption = ValueSortOption<_Node, int>(
      id: 'v',
      sortIdentifier: (r) => r.v,
    );
    final sort = SortManager<_Node>(options: [sortOption]);
    final controller = CollectionController<_Node>(
      keyOf: (r) => r.id,
      parentKeyOf: (r) => r.parent,
      initiallyExpanded: true,
      sort: sort,
    )..addAll(_treeRows(300));
    final projection = CollectionProjection<_Node>(controller: controller);
    addTearDown(() {
      projection.dispose();
      controller.dispose();
      sort.close();
    });
    String keyOf(_Node r) => r.id;
    Iterable<String> keys() => [
      for (var i = 0; i < 300; i += 3) 'r$i',
      'n1',
      'n2',
      'n3',
      'missing',
    ];
    final steps = <String, void Function()>{
      'built': () {},
      'collapse r110': () => controller.setExpanded('r110', expanded: false),
      'collapse r200': () => controller.setExpanded('r200', expanded: false),
      'add leaf': () => controller.add((id: 'n1', parent: 'r20', v: 5)),
      'add root': () => controller.add((id: 'n2', parent: null, v: 1)),
      'add under collapsed': () =>
          controller.add((id: 'n3', parent: 'r110', v: 0)),
      'remove leaf': () => controller.remove('r33'),
      'remove branch': () => controller.remove('r40'),
      'update moves leaf': () =>
          controller.upsert((id: 'r21', parent: 'r20', v: 9999)),
      'update moves branch': () =>
          controller.upsert((id: 'r10', parent: 'r0', v: 9999)),
      'expand r110': () => controller.setExpanded('r110', expanded: true),
      'descending': () => sortOption.sortOrder = SortOrder.descending,
      'collapse root r100': () =>
          controller.setExpanded('r100', expanded: false),
      'expand root r100': () => controller.setExpanded('r100', expanded: true),
      'clear sort': sort.clear,
    };
    for (final MapEntry(key: step, value: run) in steps.entries) {
      // Look some keys up before the step, so the cached runs are patched.
      ['r21', 'r115', 'r209', 'r10'].forEach(projection.indexOfKey);
      run();
      _check(controller, projection, keys(), keyOf, step);
    }
  });

  test('grouped lookups follow collapse, sorts, inserts, removals and '
      'group changes', () {
    final sortOption = ValueSortOption<_Row, int>(
      id: 'v',
      sortIdentifier: (r) => r.v,
    );
    final sort = SortManager<_Row>(options: [sortOption]);
    final controller = CollectionController<_Row>(
      keyOf: (r) => r.id,
      sort: sort,
      group: GroupManager<_Row>(
        options: [GroupOption<_Row, int>(id: 'g', valueBuilder: (r) => r.g)],
      ),
    )..addAll([for (var i = 0; i < 200; i++) (id: 'r$i', g: i % 7, v: -i)]);
    final projection = CollectionProjection<_Row>(controller: controller);
    addTearDown(() {
      projection.dispose();
      controller.dispose();
      sort.close();
    });
    String keyOf(_Row r) => r.id;
    Iterable<String> keys() => [
      for (var i = 0; i < 200; i += 2) 'r$i',
      'n1',
      'n2',
      'missing',
    ];
    projection.totalSlots;
    final group3 = projection.headerIdAt(
      _firstHeaderOf(projection, (r) => r.g == 3),
    )!;
    final steps = <String, void Function()>{
      'built': () {},
      'collapse group': () => projection.toggleCollapse(group3),
      'add': () => controller.add((id: 'n1', g: 2, v: 50)),
      'add to collapsed': () => controller.add((id: 'n2', g: 3, v: 0)),
      'add new group': () => controller.add((id: 'n3', g: 9, v: 0)),
      'remove': () => controller.remove('r14'),
      'move to group': () => controller.upsert((id: 'r20', g: 5, v: -20)),
      'expand group': () => projection.toggleCollapse(group3),
      'descending': () => sortOption.sortOrder = SortOrder.descending,
      'clear sort': sort.clear,
    };
    for (final MapEntry(key: step, value: run) in steps.entries) {
      ['r21', 'r10', 'r3', 'r20'].forEach(projection.indexOfKey);
      run();
      _check(controller, projection, [...keys(), 'n3'], keyOf, step);
    }
  });
}

/// The header slot just before the first item matching [where].
int _firstHeaderOf(
  CollectionProjection<_Row> projection,
  bool Function(_Row) where,
) {
  var header = -1;
  for (var i = 0; i < projection.totalSlots; i++) {
    if (projection.isHeader(i)) {
      header = i;
    } else if (projection.getItem(i) case final r? when where(r)) {
      return header;
    }
  }
  throw StateError('no such row');
}
