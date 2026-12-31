// Configured state (ADR-012): what `CollectionController.configure` changes
// is in place when it returns, versions moved, and no listener of the
// collection or the owners it holds was told. Readers follow by version.

import 'dart:async';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

import '_fuzz/fuzz_seeds.dart';

typedef _Row = ({String id, int a, int rank});

_Row _row(int i, {int? rank}) => (id: '$i', a: i % 3, rank: rank ?? i);

List<_Row> _rows(int count, [int from = 0]) => [
  for (var i = from; i < from + count; i++) _row(i),
];

final _byRank = ValueSortOption<_Row, int>(
  id: 'rank',
  sortIdentifier: (r) => r.rank,
);

/// The ids a projection shows, in order (headers as `#id`).
List<String> _shown(CollectionProjection<_Row> rows) => [
  for (var i = 0; i < rows.totalSlots; i++)
    rows.getItem(i)?.id ?? '#${rows.headerIdAt(i)}',
];

void main() {
  late CollectionController<_Row> collection;
  late SortManager<_Row> sort;
  late FilterManager<_Row> filter;
  late GroupManager<_Row> group;
  final told = <String>[];

  setUp(() {
    told.clear();
    sort = SortManager<_Row>();
    filter = FilterManager<_Row>();
    group = GroupManager<_Row>();
    collection = CollectionController<_Row>(
      keyOf: (r) => r.id,
      sort: sort,
      filter: filter,
      group: group,
    )..addAll(_rows(10));
    collection.addChangeListener(() => told.add('collection'));
    sort.addChangeListener(() => told.add('sort'));
    filter.addChangeListener(() => told.add('filter'));
    group.addChangeListener(() => told.add('group'));
    collection.selection.addChangeListener(() => told.add('selection'));
    collection.pagination.addChangeListener(() => told.add('pagination'));
  });
  tearDown(() {
    collection.dispose();
    sort.dispose();
    filter.dispose();
    group.dispose();
  });

  test('configured items, sorts, filters, grouping and selection tell no '
      'listener; versions move', () {
    final rows = CollectionProjection<_Row>(controller: collection)
      ..addChangeListener(() => told.add('projection'));
    final serial = collection.changeSerial;
    final versions = (
      sort.changeVersion,
      filter.changeVersion,
      group.changeVersion,
      collection.selection.version,
    );
    collection.configure(() {
      collection.replaceAll([
        for (var i = 0; i < 6; i++) _row(i, rank: 10 - i),
      ]);
      sort
        ..add(_byRank)
        ..setCurrent(_byRank);
      filter.add(Filter<_Row, int>(id: 'a', test: (r, a) => r.a != a));
      filter.getFilter<int>('a')!.add(2);
      group.add(GroupOption<_Row, int>(id: 'a', valueBuilder: (r) => r.a));
      collection.selection.select('1');
    });
    expect(told, isEmpty);
    expect(collection.changeSerial, greaterThan(serial));
    expect(sort.changeVersion, isNot(versions.$1));
    expect(filter.changeVersion, isNot(versions.$2));
    expect(group.changeVersion, isNot(versions.$3));
    expect(collection.selection.version, isNot(versions.$4));
    // The collection shows the configuration: grouped by a (0, 1), a == 2
    // filtered out, sorted by rank (descending, the first order).
    expect(collection.items.map((r) => r.id), ['0', '3', '1', '4']);
    // The projection reads it as it is read, telling no one.
    final fresh = CollectionProjection<_Row>(controller: collection);
    addTearDown(fresh.dispose);
    expect(_shown(rows), _shown(fresh));
    expect(told, isEmpty);
    rows.dispose();
  });

  test('a projection applies a configured change in place and reports it '
      'by version', () {
    final rows = CollectionProjection<_Row>(controller: collection);
    addTearDown(rows.dispose);
    var heard = 0;
    rows.addChangeListener(() => heard++);
    final before = rows.version;
    collection.configure(() => collection.add(_row(10)));
    expect(rows.changesSince(before), [const ProjectionInsert(10, 1)]);
    expect(rows.totalSlots, 11);
    expect(rows.changesSince(rows.version), isEmpty);
    expect(heard, 0);
    // A reader two steps behind reads everything again.
    collection.configure(() => collection.add(_row(11)));
    expect(rows.totalSlots, 12);
    expect(rows.changesSince(before), isNull);
  });

  test('a listener hears the configured changes with the next told one', () {
    final rows = CollectionProjection<_Row>(controller: collection);
    addTearDown(rows.dispose);
    final heard = <List<ProjectionChange>>[];
    rows.addChangeListener(() => heard.add(rows.changes));
    collection
      ..configure(() => collection.add(_row(10)))
      ..add(_row(11));
    expect(heard, hasLength(1));
    expect(_shown(rows), [for (var i = 0; i < 12; i++) '$i']);
    expect(told, ['collection']);
  });

  test('a configured load starts telling no one; the page tells', () async {
    final page = Completer<PageResponse<_Row>>();
    final loading = CollectionController<_Row>(
      keyOf: (r) => r.id,
      dataLoader: (_) => page.future,
    );
    addTearDown(loading.dispose);
    final heard = <String>[];
    loading
      ..addChangeListener(() => heard.add('collection'))
      ..pagination.addChangeListener(() => heard.add('pagination'));
    final version = loading.pagination.changeVersion;
    final load = loading.configure(loading.load);
    expect(heard, isEmpty);
    expect(loading.pagination.changeVersion, isNot(version));
    expect(
      loading.pagination.getState(PaginationEdge.trailing.id)?.isLoading,
      isTrue,
    );
    page.complete(PageResponse(items: _rows(3), nextToken: PageToken.end));
    await load;
    expect(heard, containsAll(['collection', 'pagination']));
    expect(loading.length, 3);
  });

  test('toldVersion follows the told changes, not the configured ones', () {
    final versions = <(int, int)>[];
    sort.addChangeListener(
      () => versions.add((sort.changeVersion, sort.toldVersion)),
    );
    sort.add(_byRank);
    // Told: the listeners hear it with both versions equal.
    expect(versions.single.$1, versions.single.$2);
    collection.configure(() => sort.setCurrent(_byRank));
    expect(versions, hasLength(1));
    expect(sort.changeVersion, isNot(sort.toldVersion));
    sort.clear();
    expect(versions.last.$1, versions.last.$2);
    expect(sort.toldVersion, sort.changeVersion);
  });

  test('changes outside configure tell as before', () {
    collection.configure(() {});
    collection.add(_row(10));
    expect(told, ['collection']);
  });

  test('configured changes past the log bound are read again', () {
    final rows = CollectionProjection<_Row>(controller: collection);
    addTearDown(rows.dispose);
    final before = rows.version;
    for (var i = 0; i < 20; i++) {
      collection.configure(() => collection.add(_row(10 + i)));
    }
    // Nobody read in between: the collection kept the last 16 changes,
    // the projection reads the structure again.
    expect(collection.changesSince(collection.changeSerial - 20), isNull);
    expect(rows.totalSlots, 30);
    // One step from the reader's version: a reset.
    expect(rows.changesSince(before), [const ProjectionReset()]);
    expect(told, isEmpty);
  });

  test('random configured and told edits keep a projection equal to a '
      'fresh one', () {
    final random = math.Random(12);
    final rows = CollectionProjection<_Row>(controller: collection);
    addTearDown(rows.dispose);
    var next = 10;
    var tolds = 0;
    rows.addChangeListener(() => tolds++);
    void edit() {
      final ids = collection.sourceItems.map((r) => r.id).toList();
      switch (random.nextInt(6)) {
        case 0:
          collection.add(_row(next++));
        case 1 when ids.isNotEmpty:
          collection.remove(ids[random.nextInt(ids.length)]);
        case 2 when ids.isNotEmpty:
          final id = ids[random.nextInt(ids.length)];
          collection.update(id, (r) => (id: r.id, a: r.a, rank: -r.rank));
        case 3:
          if (group.isEmpty) {
            group.add(
              GroupOption<_Row, int>(id: 'a', valueBuilder: (r) => r.a),
            );
          } else {
            group.clear();
          }
        case 4:
          if (sort.activeSorts.isEmpty) {
            sort
              ..add(_byRank)
              ..setCurrent(_byRank);
          } else {
            sort.clear();
          }
        default:
          collection.addAll([_row(next++), _row(next++)]);
      }
    }

    for (var step = 0; step < 300; step++) {
      final configured = random.nextBool();
      final before = tolds;
      if (configured) {
        collection.configure(edit);
        expect(tolds, before, reason: 'step $step told');
      } else {
        edit();
      }
      if (random.nextInt(3) == 0) {
        final fresh = CollectionProjection<_Row>(controller: collection);
        expect(_shown(rows), _shown(fresh), reason: 'step $step');
        fresh.dispose();
      }
    }
  });

  _managersWithItems();
}

/// Changes of a manager and of the items in one configure.
void _managersWithItems() {
  /// Runs [edits] on two collections of [_rows], as a batch and configured;
  /// they show the same then, and after another edit.
  void check(
    void Function(_Bench bench) edits, {
    void Function(_Bench bench)? before,
    String? reason,
  }) {
    final batched = _Bench();
    final configured = _Bench();
    for (final bench in [batched, configured]) {
      addTearDown(bench.dispose);
      before?.call(bench);
    }
    batched.collection.batch(() => edits(batched));
    configured.collection.configure(() => edits(configured));
    expect(configured.shown, batched.shown, reason: reason);
    for (final bench in [batched, configured]) {
      bench.collection.add(_row(90, rank: 4));
    }
    expect(configured.shown, batched.shown, reason: '$reason, then an add');
  }

  void turnRound(_Bench bench) => bench.sort.setSortOrder(
    bench.sort.currentOrder.isAscending
        ? SortOrder.descending
        : SortOrder.ascending,
  );

  final edits = <String, void Function(CollectionController<_Row>)>{
    'an update': (c) => c.update('2', (r) => _row(2, rank: 99)),
    'a move': (c) => c.move(0, 3),
    'an added item': (c) => c.add(_row(20, rank: -1)),
    'a removal': (c) => c.remove('4'),
    'several edits': (c) => c
      ..upsertAll([_row(1, rank: 50), _row(21)])
      ..removeAll(['0', '7'])
      ..insert(1, _row(22, rank: 3)),
    'other items': (c) => c.replaceAll(_rows(4, 5)),
  };
  for (final MapEntry(key: name, value: edit) in edits.entries) {
    test('a sort that turns round, then $name', () {
      check(
        before: (bench) => bench.sort
          ..add(_byRank)
          ..setCurrent(_byRank),
        (bench) {
          turnRound(bench);
          edit(bench.collection);
        },
      );
    });

    test('a filter of a grouped collection, then $name', () {
      check(before: (bench) => bench.byA.enabled = true, (bench) {
        bench.odd.add(1);
        edit(bench.collection);
      });
    });
  }

  test('no sort any more, then a declared section', () {
    check(
      before: (bench) {
        bench.sort
          ..add(_byRank)
          ..setCurrent(_byRank)
          ..setSortOrder(SortOrder.descending);
        bench.byA.enabled = true;
      },
      (bench) {
        bench.sort.clearSorts();
        bench.collection.declareSection([7]);
      },
    );
  });

  test('inserts into a section of a grouping that has just begun', () {
    check((bench) {
      bench.byA.enabled = true;
      final section = bench.collection.groupIdFor([1]);
      bench.collection.insertInSection(section, 1, _row(31));
    });
  });

  test('edits after one within another', () {
    check((bench) {
      bench.odd.add(1);
      bench.collection.configure(() => bench.collection.remove('1'));
      bench.collection.insert(0, _row(33));
    });
  });

  test('random ones', () {
    for (final seed in fuzzSeeds(300)) {
      check(
        reason: 'seed $seed',
        before: (bench) => bench.edit(math.Random(seed), 4),
        (bench) => bench.edit(math.Random(seed + 1000), 2 + seed % 6),
      );
    }
  });
}

/// A collection with managers of its own.
class _Bench {
  _Bench() {
    collection.addAll(_rows(10));
  }

  final odd = Filter<_Row, int>(id: 'odd', test: (r, v) => r.rank % 2 == v);
  final byA = GroupOption<_Row, int>(
    id: 'a',
    valueBuilder: (r) => r.a,
    enabled: false,
  );
  late final sort = SortManager<_Row>();
  late final collection = CollectionController<_Row>(
    keyOf: (r) => r.id,
    sort: sort,
    filter: FilterManager<_Row>(filters: [odd]),
    group: GroupManager<_Row>(options: [byA]),
  );

  List<String> get shown {
    final rows = CollectionProjection<_Row>(controller: collection);
    final shown = _shown(rows);
    rows.dispose();
    return shown;
  }

  /// Makes [count] changes of the managers and the items.
  void edit(math.Random random, int count) {
    for (var i = 0; i < count; i++) {
      final ids = [for (final row in collection.sourceItems) row.id];
      String any() => ids[random.nextInt(ids.length)];
      switch (random.nextInt(ids.length < 4 ? 6 : 10)) {
        case 0:
          sort
            ..add(_byRank.copyWith())
            ..setSortOrder(
              random.nextBool() ? SortOrder.ascending : SortOrder.descending,
            );
        case 1:
          sort.clearSorts();
        case 2:
          odd.toggle(random.nextInt(2));
        case 3:
          byA.enabled = !byA.enabled;
        case 4 || 5:
          collection.insert(
            random.nextInt(ids.length + 1),
            _row(random.nextInt(9000) + 100, rank: random.nextInt(12)),
          );
        case 6 || 7:
          final rank = random.nextInt(12);
          collection.update(any(), (r) => (id: r.id, a: r.a, rank: rank));
        case 8:
          collection.removeAll([any(), any()]);
        default:
          collection.move(
            random.nextInt(ids.length),
            random.nextInt(ids.length),
          );
      }
    }
  }

  void dispose() {
    collection.dispose();
    sort.dispose();
  }
}
