import 'package:mz_collection/mz_collection.dart';
import 'package:mz_collection/pagination.dart';
import 'package:test/test.dart';

void main() {
  group('Wave 2 mz_collection SRP & P0 regressions', () {
    test('GroupManager supports operator [] consistently with peers', () {
      final option = GroupOption<String, String>(
        id: 'first',
        valueBuilder: (s) => s[0],
      );
      final manager = GroupManager<String>(options: [option]);
      addTearDown(manager.close);

      expect(manager['first'], same(option));
      expect(manager['missing'], isNull);
    });

    test(
      'FilterManager.dispose does not dispose caller-owned borrowed filters',
      () {
        final filter = Filter<String, String>(
          id: 'f',
          test: (item, value) => item == value,
        );
        addTearDown(filter.close);

        var externalNotifications = 0;
        filter.addChangeListener(() => externalNotifications++);

        final manager = FilterManager<String>(filters: [filter])..dispose();

        // Borrower disposal must leave external filter listeners intact.
        filter.add('hello');
        expect(externalNotifications, 1);
        expect(manager.filters, isEmpty);
      },
    );

    test('SortOption factory forwards nullsLast and caseSensitive', () {
      final sort = SortOption<String?, String>(
        id: 'name',
        sortIdentifier: (s) => s,
        nullsLast: true,
        caseSensitive: true,
      );
      addTearDown(sort.close);

      expect(sort.nullsLast, isTrue);
      expect(sort.caseSensitive, isTrue);
      expect(sort.compare(null, 'a'), greaterThan(0));
      expect(sort.compare('B', 'a'), lessThan(0));
    });

    test(
      'Paginator exposes store and items when using default internal store',
      () {
        final paginator = Paginator<String>.manual();
        addTearDown(paginator.dispose);

        const request = BasicPaginationRequest(limit: 10);
        final gen = paginator.onStart(request);
        expect(gen, isNotNull);
        paginator.onComplete(
          request,
          const PageResponse(items: ['x', 'y'], nextToken: EndToken()),
          generation: gen,
        );

        expect(paginator.items, ['x', 'y']);
        expect(paginator.store.itemCount, 2);
      },
    );

    test('EdgeState and AggregateResult implement value equality', () {
      const e1 = EdgeState(
        token: OffsetToken(10),
        status: LoadingStatus.idle,
        retryCount: 1,
      );
      const e2 = EdgeState(
        token: OffsetToken(10),
        status: LoadingStatus.idle,
        retryCount: 1,
      );
      const e3 = EdgeState(
        token: OffsetToken(20),
        status: LoadingStatus.idle,
        retryCount: 1,
      );
      expect(e1, equals(e2));
      expect(e1.hashCode, equals(e2.hashCode));
      expect(e1, isNot(equals(e3)));

      const a1 = AggregateResult({'sum': 10, 'count': 2});
      const a2 = AggregateResult({'count': 2, 'sum': 10});
      const a3 = AggregateResult({'sum': 11, 'count': 2});
      expect(a1, equals(a2));
      expect(a1.hashCode, equals(a2.hashCode));
      expect(a1, isNot(equals(a3)));
    });
  });
}
