import 'dart:async' show AsyncError;

import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

void main() {
  group('PageError.copyWith sentinel clearing', () {
    Future<void> retryA() async {}
    Future<void> retryB() async {}

    final base = PageError(
      asyncError: AsyncError('err', StackTrace.empty),
      request: const BasicPaginationRequest(),
      onRetry: retryA,
      debugKey: 'k1',
    );

    test('preserves nullable fields when omitted', () {
      final copy = base.copyWith();
      expect(copy.onRetry, same(retryA));
      expect(copy.debugKey, 'k1');
    });

    test('clears nullable fields when explicitly null', () {
      final copy = base.copyWith(onRetry: null, debugKey: null);
      expect(copy.onRetry, isNull);
      expect(copy.debugKey, isNull);
      expect(copy.asyncError, same(base.asyncError));
      expect(copy.request, base.request);
    });

    test('replaces nullable fields with new values', () {
      final copy = base.copyWith(onRetry: retryB, debugKey: 'k2');
      expect(copy.onRetry, same(retryB));
      expect(copy.debugKey, 'k2');
    });

    test('throws TypeError on wrong argument types', () {
      expect(() => base.copyWith(onRetry: 123), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(debugKey: 123), throwsA(isA<TypeError>()));
    });
  });

  group('SortOption.copyWith sentinel clearing', () {
    int cmpA(int a, int b) => a.compareTo(b);
    int cmpB(int a, int b) => b.compareTo(a);

    test('ComparatorSortOption preserves, clears, replaces, and validates', () {
      final opt = ComparatorSortOption<int>(
        id: 'p',
        label: 'Primary',
        comparator: cmpA,
        secondaryId: 's',
        secondaryComparator: cmpB,
      );

      final preserved = opt.copyWith() as ComparatorSortOption<int>;
      expect(preserved.label, 'Primary');
      expect(preserved.secondaryComparator, same(cmpB));
      expect(preserved.hasSecondary, isTrue);

      final cleared =
          opt.copyWith(label: null, secondaryComparator: null)
              as ComparatorSortOption<int>;
      expect(cleared.label, isNull);
      expect(cleared.secondaryComparator, isNull);
      expect(cleared.hasSecondary, isFalse);

      final replaced =
          opt.copyWith(label: 'Updated', secondaryComparator: cmpA)
              as ComparatorSortOption<int>;
      expect(replaced.label, 'Updated');
      expect(replaced.secondaryComparator, same(cmpA));

      expect(() => opt.copyWith(label: 42), throwsA(isA<TypeError>()));
      expect(
        () => opt.copyWith(secondaryComparator: 'not-a-fn'),
        throwsA(isA<TypeError>()),
      );
    });

    test('ValueSortOption preserves, clears, replaces, and validates', () {
      final opt = ValueSortOption<int, int>(
        id: 'v',
        label: 'Val',
        sortIdentifier: (i) => i,
      );

      expect(opt.copyWith().label, 'Val');
      expect(opt.copyWith(label: null).label, isNull);
      expect(opt.copyWith(label: 'New').label, 'New');
      expect(() => opt.copyWith(label: 99), throwsA(isA<TypeError>()));
    });

    test('ComparableSortOption preserves, clears, replaces, and validates', () {
      final opt = ComparableSortOption<int>(
        id: 'c',
        label: 'Comp',
        comparables: (i) => [i],
      );

      expect(opt.copyWith().label, 'Comp');
      expect(opt.copyWith(label: null).label, isNull);
      expect(opt.copyWith(label: 'New').label, 'New');
      expect(() => opt.copyWith(label: true), throwsA(isA<TypeError>()));
    });

    test('CustomSortOption preserves, clears, replaces, and validates', () {
      final opt = CustomSortOption<int>(
        id: 'custom',
        label: 'Custom',
        values: [SortValue<int>(id: 'a', value: (i) => i)],
      );

      expect(opt.copyWith().label, 'Custom');
      expect(opt.copyWith(label: null).label, isNull);
      expect(opt.copyWith(label: 'New').label, 'New');
      expect(() => opt.copyWith(label: 0), throwsA(isA<TypeError>()));
    });

    test('SortOption.none accepts null label cleanly', () {
      expect(SortOption.none.copyWith(label: null).label, isNull);
    });
  });

  group('Filter.copyWith sentinel clearing', () {
    final filter = Filter<int, int>(
      id: 'f',
      label: 'Even',
      test: (item, v) => item == v,
    );

    test('preserves, clears, replaces, and validates label', () {
      expect(filter.copyWith().label, 'Even');
      expect(filter.copyWith(label: null).label, isNull);
      expect(filter.copyWith(label: 'Odd').label, 'Odd');
      expect(() => filter.copyWith(label: 123), throwsA(isA<TypeError>()));
    });
  });

  group('CollectionSnapshot.copyWith sentinel clearing', () {
    final filterA = FilterSnapshot.fromValues(const {
      'a': <Object>['1'],
    });
    final filterB = FilterSnapshot.fromValues(const {
      'b': <Object>['2'],
    });
    final sortA = SortSnapshot.fromQueryString('sort=name:asc');
    final groupA = GroupSnapshot.fromQueryString('group=dept');
    final selectionA = SelectionSnapshot.fromKeys(const {'k1'});
    final collapseA = CollapseSnapshot.fromIds(const {'n1'});
    final paginationA = PaginationSnapshot.fromOffsets(const {'trailing': 20});

    final base = CollectionSnapshot(
      filter: filterA,
      sort: sortA,
      group: groupA,
      selection: selectionA,
      collapse: collapseA,
      pagination: paginationA,
    );

    test('preserves all components when omitted', () {
      expect(base.copyWith(), base);
    });

    test('clears each component when explicitly null', () {
      final cleared = base.copyWith(
        filter: null,
        sort: null,
        group: null,
        selection: null,
        collapse: null,
        pagination: null,
      );
      expect(cleared.filter, isNull);
      expect(cleared.sort, isNull);
      expect(cleared.group, isNull);
      expect(cleared.selection, isNull);
      expect(cleared.collapse, isNull);
      expect(cleared.pagination, isNull);
    });

    test('replaces component with new value', () {
      final replaced = base.copyWith(filter: filterB);
      expect(replaced.filter, filterB);
      expect(replaced.sort, sortA);
    });

    test('throws TypeError on wrong component types', () {
      expect(() => base.copyWith(filter: 'bad'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(sort: 'bad'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(group: 'bad'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(selection: 'bad'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(collapse: 'bad'), throwsA(isA<TypeError>()));
      expect(() => base.copyWith(pagination: 'bad'), throwsA(isA<TypeError>()));
    });
  });

  group('NodeLink.copyWith sentinel clearing', () {
    const link = NodeLink(
      id: 'l1',
      sourceId: 'a',
      targetId: 'b',
      type: 'ref',
      metadata: {'k': 'v'},
    );

    test('preserves, clears, replaces, and validates metadata', () {
      expect(link.copyWith().metadata, {'k': 'v'});
      expect(link.copyWith(metadata: null).metadata, isNull);
      expect(link.copyWith(metadata: {'x': 1}).metadata, {'x': 1});
      expect(() => link.copyWith(metadata: 'bad'), throwsA(isA<TypeError>()));
    });
  });

  group('Node.copyWith sentinel clearing', () {
    test('preserves, clears, and replaces extra', () {
      final node = Node<int>(id: 'n1', keyOf: (i) => '$i', extra: 'meta');
      expect(node.copyWith().extra, 'meta');
      expect(node.copyWith(extra: null).extra, isNull);
      expect(node.copyWith(extra: 42).extra, 42);
    });
  });
}
