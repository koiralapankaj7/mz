// Behaviours the legacy collection_view data layer relies on (ADR-005).
import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

typedef _R = ({String id, int? rank});

void main() {
  test('sort changes apply before they return (no async gap)', () {
    final sort = SortManager<_R>(
      options: [
        ValueSortOption<_R, int>(id: 'rank', sortIdentifier: (r) => r.rank),
      ],
    );
    final controller = CollectionController<_R>(keyOf: (r) => r.id, sort: sort)
      ..addAll([(id: 'a', rank: 2), (id: 'b', rank: 1), (id: 'c', rank: 3)]);
    addTearDown(() {
      controller.dispose();
      sort.close();
    });
    var notified = 0;
    controller.addChangeListener(() => notified++);
    sort.setSortOrder(SortOrder.descending);
    expect([for (final r in controller.items) r.id], ['c', 'a', 'b']);
    expect(notified, greaterThan(0));
  });

  for (final size in [5, 1500]) {
    test('nullsLast puts nulls after values when ascending ($size)', () {
      final rows = [
        for (var i = 0; i < size; i++) (id: '$i', rank: i.isEven ? null : i),
      ];
      List<int?> ranks(SortOrder order, {required bool nullsLast}) {
        final sort = SortManager<_R>(
          options: [
            ValueSortOption<_R, int>(
              id: 'rank',
              sortIdentifier: (r) => r.rank,
              sortOrder: order,
              nullsLast: nullsLast,
            ),
          ],
        );
        addTearDown(sort.close);
        return [for (final r in sort.sort(rows)) r.rank];
      }

      final up = ranks(SortOrder.ascending, nullsLast: true);
      expect(up.first, isNotNull);
      expect(up.last, isNull);
      final down = ranks(SortOrder.descending, nullsLast: true);
      expect(down.first, isNull);
      expect(down.last, isNotNull);
      // Default: nulls are smallest.
      expect(ranks(SortOrder.ascending, nullsLast: false).first, isNull);
      // copyWith keeps the setting.
      final option = ValueSortOption<_R, int>(
        id: 'r',
        sortIdentifier: (r) => r.rank,
        nullsLast: true,
      );
      expect(option.copyWith(label: 'x').nullsLast, isTrue);
    });
  }

  test('GroupManager.setAll swaps levels with one rebuild', () {
    final group = GroupManager<_R>();
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      group: group,
    )..addAll([(id: 'a', rank: 1), (id: 'b', rank: 2), (id: 'c', rank: 1)]);
    addTearDown(() {
      controller.dispose();
      group.close();
    });
    var rebuilds = 0;
    controller.addChangeListener(() => rebuilds++);
    group.setAll([
      GroupOption<_R, int>(id: 'rank', valueBuilder: (r) => r.rank),
      GroupOption<_R, bool>(
        id: 'even',
        order: 1,
        valueBuilder: (r) => r.id == 'b',
      ),
    ]);
    expect(rebuilds, 1);
    expect([for (final o in group.options) o.id], ['rank', 'even']);
    expect(controller.root.children, hasLength(2));
    group.setAll(const []);
    expect(rebuilds, 2);
    expect(controller.root.children, isEmpty);
  });

  test('sections expose their option and typed value; groupPathOf', () {
    final group = GroupManager<_R>(
      options: [
        GroupOption<_R, int>(id: 'rank', valueBuilder: (r) => r.rank),
        GroupOption<_R, bool>(
          id: 'b',
          order: 1,
          valueBuilder: (r) => r.id == 'b',
        ),
      ],
    );
    final controller = CollectionController<_R>(
      keyOf: (r) => r.id,
      group: group,
    )..addAll([(id: 'a', rank: 1), (id: 'b', rank: 2)]);
    final projection = CollectionProjection<_R>(controller: controller);
    addTearDown(() {
      projection.dispose();
      controller.dispose();
      group.close();
    });
    final header = projection.headerAt(0)!;
    expect(header.option?.id, 'rank');
    expect(header.value, 1);
    expect(projection.headerAt(1)!.value, false);
    expect(controller.groupPathOf((id: 'b', rank: 2)), [
      'rank:2',
      'rank:2/b:true',
    ]);
    expect(controller.groupPathOf((id: 'x', rank: 9)), [
      'rank:9',
      'rank:9/b:false',
    ]);
  });

  test('SearchFilter.matches and matchEmptyValues', () {
    expect(SearchFilter.matches(['Alpha', null], 'ph'), isTrue);
    expect(SearchFilter.matches(const [], 'x'), isFalse);
    expect(SearchFilter.matches(const [], 'x', matchEmptyValues: true), isTrue);
    expect(SearchFilter.matches(const [], ''), isTrue);
    final search = SearchFilter<_R>(
      valuesRetriever: (r) => r.rank == null ? const [] : ['${r.rank}'],
      matchEmptyValues: true,
      query: '7',
    );
    addTearDown(search.dispose);
    expect(search.apply((id: 'a', rank: null)), isTrue);
    expect(search.apply((id: 'b', rank: 17)), isTrue);
    expect(search.apply((id: 'c', rank: 2)), isFalse);
  });

  test('SearchFilter.matchesItem reads values only for a query', () {
    var reads = 0;
    Iterable<String?> values(_R r) {
      reads++;
      return r.rank == null ? const [] : ['${r.rank}'];
    }

    expect(SearchFilter.matchesItem((id: 'a', rank: 1), values, null), isTrue);
    expect(SearchFilter.matchesItem((id: 'a', rank: 1), values, ''), isTrue);
    expect(reads, 0);
    expect(SearchFilter.matchesItem((id: 'a', rank: 17), values, '7'), isTrue);
    expect(SearchFilter.matchesItem((id: 'a', rank: 2), values, '7'), isFalse);
    expect(
      SearchFilter.matchesItem((id: 'a', rank: null), values, '7'),
      isFalse,
    );
    expect(
      SearchFilter.matchesItem(
        (id: 'a', rank: null),
        values,
        '7',
        matchEmptyValues: true,
      ),
      isTrue,
    );
    expect(reads, 4);
  });
}
