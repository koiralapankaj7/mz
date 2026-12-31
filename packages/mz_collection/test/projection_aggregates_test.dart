// CollectionProjection keeps the aggregates of the sections it has read:
// an item change updates its sections' aggregates from the item's old and
// new versions instead of a pass over each section.
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _R = ({String id, String a, String b, int v, List<String> tags});

_R _row(String id, String a, String b, int v, [List<String>? tags]) =>
    (id: id, a: a, b: b, v: v, tags: tags ?? [a]);

_R _withV(_R r, int v) => (id: r.id, a: r.a, b: r.b, v: v, tags: r.tags);

void main() {
  /// Value reads of the counted aggregations.
  var reads = 0;
  int? counted(_R r) {
    reads++;
    return r.v;
  }

  List<Aggregation<_R, dynamic>> definitions({bool custom = false}) => [
    Aggregation.count<_R>(id: 'count'),
    Aggregation.sum<_R>(id: 'sum', valueGetter: counted),
    Aggregation.average<_R>(id: 'avg', valueGetter: (r) => r.v),
    Aggregation.min<_R, num>(id: 'min', valueGetter: (r) => r.v),
    Aggregation.max<_R, num>(id: 'max', valueGetter: (r) => r.v),
    Aggregation.percentage<_R>(id: 'pct', predicate: (r) => r.v.isEven),
    if (custom)
      Aggregation<_R, int>(
        id: 'custom',
        aggregate: (items) => items.fold(0, (sum, r) => sum + counted(r)!),
      ),
  ];

  late GroupManager<_R> group;
  late SortManager<_R> sort;
  late FilterManager<_R> filter;
  late AggregationManager<_R> aggregations;
  late CollectionController<_R> controller;
  late CollectionProjection<_R> projection;

  void make(
    List<_R> rows, {
    bool nested = false,
    bool multi = false,
    bool custom = false,
    bool sorted = false,
  }) {
    group = GroupManager<_R>(
      options: [
        if (multi)
          GroupOption<_R, String>.multi(
            id: 'tags',
            valuesBuilder: (r) => r.tags,
          )
        else
          GroupOption<_R, String>(id: 'a', valueBuilder: (r) => r.a),
        if (nested) GroupOption<_R, String>(id: 'b', valueBuilder: (r) => r.b),
      ],
    );
    sort = SortManager<_R>(
      options: [ValueSortOption<_R, int>(id: 'v', sortIdentifier: (r) => r.v)],
    );
    if (!sorted) sort.clearSorts();
    filter = FilterManager<_R>(
      filters: [Filter<_R, int>(id: 'min', test: (r, v) => r.v >= v)],
    );
    aggregations = AggregationManager<_R>(
      aggregations: definitions(custom: custom),
    );
    controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      group: group,
      sort: sort,
      filter: filter,
    )..addAll(rows);
    projection = CollectionProjection<_R>(
      controller: controller,
      aggregations: aggregations,
    );
    addTearDown(() {
      projection.dispose();
      controller.dispose();
      aggregations.dispose();
      group.close();
      sort.close();
      filter.close();
    });
  }

  /// Every header's aggregates and the totals, read through the projection.
  List<Map<String, dynamic>> readAll() => [
    for (var i = 0; i < projection.totalSlots; i++)
      if (projection.isHeader(i)) projection.aggregatesAt(i)!.toMap(),
    projection.totalAggregates!.toMap(),
  ];

  /// The same, computed afresh over each section's items.
  List<Map<String, dynamic>> oracle() {
    final fresh = AggregationManager<_R>(aggregations: definitions());
    Map<String, dynamic> over(Node<_R> node) {
      final seen = <String>{};
      return fresh.aggregate([
        for (final r in node.flattenedItems)
          if (seen.add(r.id)) r,
      ]).toMap();
    }

    final result = [
      for (var i = 0; i < projection.totalSlots; i++)
        if (projection.headerAt(i) case final info?) over(info.node),
      over(controller.root),
    ];
    fresh.dispose();
    return result;
  }

  List<_R> rows(int groups, int perGroup) => [
    for (var g = 0; g < groups; g++)
      for (var i = 0; i < perGroup; i++)
        _row('$g-$i', 'g$g', 'b${i % 2}', i + g),
  ];

  test('one update reads one item, not its section', () {
    make(rows(4, 500));
    readAll();
    reads = 0;
    controller.update('1-7', (r) => _withV(r, 1000));
    final after = readAll();
    // Remove the old version and add the new one, in its section and the
    // totals: four reads, not 1000.
    expect(reads, 4);
    expect(after, oracle());
  });

  test('an update in a section nobody read costs no pass', () {
    make(rows(4, 500));
    // Only the first header is read.
    projection.aggregatesAt(0);
    reads = 0;
    controller.update('3-7', (r) => _withV(r, 1000));
    projection.aggregatesAt(0);
    expect(reads, 0);
    expect(projection.aggregatesAt(0)!.toMap(), oracle().first);
  });

  test('an aggregation without an accumulator passes over its section '
      'only', () {
    make(rows(4, 500), custom: true);
    readAll();
    reads = 0;
    controller.update('1-7', (r) => _withV(r, 1000));
    readAll();
    // The sum follows (4 reads); the custom one passes over the updated
    // section and the totals (500 + 2000), not over the other sections.
    expect(reads, 4 + 500 + 2000);
  });

  test('a minimum whose item goes is found again', () {
    make(rows(2, 5));
    readAll();
    controller.update('0-0', (r) => _withV(r, 99));
    expect(readAll(), oracle());
    expect(projection.aggregatesAt(0)!['min'], 1);
    controller.remove('0-1');
    expect(readAll(), oracle());
    expect(projection.aggregatesAt(0)!['min'], 2);
  });

  test('inserts, removes and moves in a sorted, nested grouping', () {
    make(rows(3, 20), nested: true, sorted: true);
    readAll();
    var cost = 0;
    void change(void Function() edit) {
      reads = 0;
      edit();
      final after = readAll();
      cost += reads;
      expect(after, oracle());
    }

    // A move within its sections (a removal and an insertion).
    change(() => controller.update('1-3', (r) => _withV(r, -5)));
    change(() => controller.add(_row('new', 'g2', 'b1', 7)));
    change(() => controller.remove('2-4'));
    // Each item read once per section above it (two levels and the
    // totals): 2 for the move, 1 for the add, 1 for the removal.
    expect(cost, 3 * (2 + 1 + 1));
    change(() => controller.insert(0, _row('first', 'g0', 'b0', 3)));
  });

  test('a batch that updates an item twice', () {
    make(rows(2, 50));
    readAll();
    reads = 0;
    controller.batch(() {
      controller
        ..update('0-1', (r) => _withV(r, 500))
        ..update('0-1', (r) => _withV(r, 600))
        ..update('1-2', (r) => _withV(r, 7));
    });
    final after = readAll();
    // Old and new versions, in the section and the totals, per item.
    expect(reads, 8);
    expect(after, oracle());
  });

  test('reads inside a batch see the batch, and keep nothing', () {
    make(rows(2, 50));
    readAll();
    controller.batch(() {
      controller.update('0-1', (r) => _withV(r, 500));
      expect(readAll(), oracle());
      controller.update('0-1', (r) => _withV(r, 600));
    });
    expect(readAll(), oracle());
  });

  test('a filter, a sort and a collapse keep the aggregates right', () {
    make(rows(3, 30), nested: true);
    readAll();
    filter['min']!.add(10);
    expect(readAll(), oracle());
    sort['v']!.sortOrder = SortOrder.descending;
    expect(readAll(), oracle());
    controller.setExpanded(projection.headerAt(0)!.groupId, expanded: false);
    expect(readAll(), oracle());
    controller.update('2-20', (r) => _withV(r, 1));
    expect(readAll(), oracle());
  });

  test('multi-value sections count an item once', () {
    make([
      _row('1', 'x', 'b', 1, ['x', 'y']),
      _row('2', 'x', 'b', 2, ['x']),
      _row('3', 'y', 'b', 3, ['y', 'x']),
    ], multi: true);
    expect(readAll(), oracle());
    controller.update('1', (r) => _withV(r, 10));
    expect(readAll(), oracle());
    expect(projection.totalAggregates!['count'], 3);
  });

  test('new aggregations start over', () {
    make(rows(2, 5));
    readAll();
    aggregations.add(
      Aggregation.sum<_R>(id: 'twice', valueGetter: (r) => 2 * r.v),
    );
    expect(
      projection.totalAggregates!['twice'],
      2 * (oracle().last['sum'] as double),
    );
  });

  // ADR-011 section 5: aggregations a view configures as it builds tell
  // nobody; the projection reads them as its aggregates are read.
  test('configured aggregations tell nobody and are read as configured', () {
    make(rows(2, 5));
    readAll();
    var told = 0;
    void count() => told++;
    aggregations.addChangeListener(count);
    projection.addChangeListener(count);
    final version = aggregations.version;
    aggregations.configure(
      add: [Aggregation.sum<_R>(id: 'twice', valueGetter: (r) => 2 * r.v)],
      remove: ['sum'],
    );
    expect(told, 0);
    expect(aggregations.version, greaterThan(version));
    expect(
      projection.totalAggregates!['twice'],
      2 * (oracle().last['sum'] as double),
    );
    expect(projection.totalAggregates!.keys, isNot(contains('sum')));
    // A removed aggregation costs nothing.
    reads = 0;
    readAll();
    controller.update('0-1', (r) => _withV(r, 7));
    readAll();
    expect(reads, 0);
    // Telling changes still tell.
    aggregations.remove('twice');
    expect(told, greaterThan(0));
  });

  test('a custom accumulator', () {
    make(rows(2, 50));
    aggregations.add(
      Aggregation<_R, int>(
        id: 'even',
        aggregate: (items) => items.where((r) => r.v.isEven).length,
        accumulator: _EvenCount.new,
      ),
    );
    expect(projection.totalAggregates!['even'], 50);
    _EvenCount.adds = 0;
    controller.update('0-1', (r) => _withV(r, 2));
    expect(projection.totalAggregates!['even'], 51);
    // The new version only, not a pass over the items.
    expect(_EvenCount.adds, 1);
  });

  test('random changes match a fresh pass', () {
    for (final seed in fuzzSeeds(30)) {
      final random = math.Random(seed);
      final nested = seed.isOdd;
      make(rows(4, 15), nested: nested, sorted: seed % 3 == 0);
      var next = 0;
      for (var step = 0; step < 80; step++) {
        final keys = [for (final r in controller.sourceItems) r.id];
        String pick() => keys[random.nextInt(keys.length)];
        _R fresh() => _row(
          'n${next++}',
          'g${random.nextInt(5)}',
          'b${random.nextInt(2)}',
          random.nextInt(40),
        );
        switch (keys.isEmpty ? 0 : random.nextInt(9)) {
          case 0:
            controller.add(fresh());
          case 1:
            controller.remove(pick());
          case 2 || 3:
            controller.update(pick(), (r) => _withV(r, random.nextInt(40)));
          case 4:
            // Updates that move items (in sorted sections, or to another
            // group), with a removal and an addition: one notification.
            controller.batch(() {
              for (var i = random.nextInt(4); i >= 0; i--) {
                final r = controller[pick()]!;
                controller.queueUpdate(
                  random.nextBool()
                      ? _withV(r, random.nextInt(40))
                      : _row(r.id, 'g${random.nextInt(5)}', r.b, r.v),
                );
              }
              controller.flushUpdates();
              if (random.nextBool()) controller.remove(pick());
              if (random.nextBool()) controller.add(fresh());
            });
          case 5:
            controller.insert(random.nextInt(keys.length + 1), fresh());
          case 6:
            if (filter['min']!.isNotEmpty) {
              filter['min']!.clear();
            } else {
              filter['min']!.add(random.nextInt(20));
            }
          case 7:
            controller.applyDiff(
              upserts: [fresh(), _withV(controller[pick()]!, 3)],
              removals: [],
            );
          default:
            final i = random.nextInt(projection.totalSlots + 1);
            if (i < projection.totalSlots && projection.isHeader(i)) {
              controller.setExpanded(
                projection.headerAt(i)!.groupId,
                expanded: projection.headerAt(i)!.isCollapsed,
              );
            }
        }
        // Read only some sections, so others are first read later.
        if (random.nextBool()) {
          expect(readAll(), oracle(), reason: 'seed $seed step $step');
        }
      }
      expect(readAll(), oracle(), reason: 'seed $seed');
    }
  });
}

class _EvenCount extends AggregateAccumulator<_R, int> {
  static int adds = 0;

  @override
  int value = 0;

  @override
  void add(_R item) {
    adds++;
    if (item.v.isEven) value++;
  }

  @override
  bool remove(_R item) {
    if (item.v.isEven) value--;
    return true;
  }
}
