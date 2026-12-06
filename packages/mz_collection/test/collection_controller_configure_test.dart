// Configured state (ADR-012): what `CollectionController.configure` changes
// is in place when it returns, versions moved, and no listener of the
// collection or the owners it holds was told. Readers follow by version.

import 'dart:async';
import 'dart:math' as math;

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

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
}
