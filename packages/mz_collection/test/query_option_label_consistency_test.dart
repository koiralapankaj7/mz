import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

class _Record {
  const _Record(this.id, this.name, this.tags);
  final String id;
  final String name;
  final List<String> tags;
}

void main() {
  group('Query option label consistency', () {
    test('SortOption variants default non-empty label to id', () {
      final valueSort = SortOption<_Record, String>(
        id: 'name',
        sortIdentifier: (r) => r.name,
      );
      final comparableSort = SortOption<_Record, Never>.withComparable(
        id: 'name_id',
        comparables: (r) => [r.name, r.id],
      );
      final comparatorSort = SortOption<_Record, Never>.withComparator(
        id: 'custom_cmp',
        comparator: (a, b) => a.name.compareTo(b.name),
      );
      final sortValue = SortValue<_Record>(id: 'sv', value: (r) => r.name);
      final customSort = SortOption<_Record, Never>.custom(
        id: 'pick',
        values: [sortValue],
      );

      expect(valueSort.label, 'name');
      expect(comparableSort.label, 'name_id');
      expect(comparatorSort.label, 'custom_cmp');
      expect(sortValue.label, 'sv');
      expect(customSort.label, 'pick');

      // Explicit null keeps backward-compatible constructor signature and
      // resolves to id.
      expect(
        SortOption<_Record, String>(
          id: 'explicit_null',
          label: null,
          sortIdentifier: (r) => r.name,
        ).label,
        'explicit_null',
      );
      expect(
        SortOption<_Record, String>(
          id: 'name',
          label: 'Display Name',
          sortIdentifier: (r) => r.name,
        ).label,
        'Display Name',
      );
    });

    test('GroupOption variants default non-empty label to id', () {
      final single = GroupOption<_Record, String>(
        id: 'department',
        valueBuilder: (r) => r.name,
      );
      final multi = GroupOption<_Record, String>.multi(
        id: 'tags',
        valuesBuilder: (r) => r.tags,
      );
      final explicitNull = GroupOption<_Record, String>(
        id: 'region',
        label: null,
        valueBuilder: (r) => r.name,
      );
      final explicitLabel = GroupOption<_Record, String>(
        id: 'department',
        label: 'Department',
        valueBuilder: (r) => r.name,
      );

      expect(single.label, 'department');
      expect(multi.label, 'tags');
      expect(explicitNull.label, 'region');
      expect(explicitLabel.label, 'Department');
    });

    test('Filter variants default non-empty label to id', () {
      final basic = Filter<_Record, String>(
        id: 'status',
        test: (r, v) => r.name == v,
      );
      final field = FieldFilter<_Record>(
        id: 'amount',
        valueOf: (r) => r.name,
      );
      final search = SearchFilter<_Record>(
        valuesRetriever: (r) => [r.name],
      );
      final remoteSearch = SearchFilter<_Record>.remote(id: 'remote_q');
      final fuzzy = FuzzySearchFilter<_Record>(
        valuesRetriever: (r) => [r.name],
      );
      final explicitNull = Filter<_Record, String>(
        id: 'priority',
        label: null,
        test: (r, v) => r.name == v,
      );
      final explicitLabel = Filter<_Record, String>(
        id: 'status',
        label: 'Status',
        test: (r, v) => r.name == v,
      );

      expect(basic.label, 'status');
      expect(field.label, 'amount');
      expect(search.label, 'search');
      expect(remoteSearch.label, 'remote_q');
      expect(fuzzy.label, 'fuzzy_search');
      expect(explicitNull.label, 'priority');
      expect(explicitLabel.label, 'Status');
    });

    test(
      'all query option labels are non-nullable String without fallback',
      () {
        final sort = SortOption<_Record, String>(
          id: 's',
          sortIdentifier: (r) => r.name,
        );
        final group = GroupOption<_Record, String>(
          id: 'g',
          valueBuilder: (r) => r.name,
        );
        final filter = Filter<_Record, String>(
          id: 'f',
          test: (r, v) => r.name == v,
        );

        final labels = <String>[sort.label, group.label, filter.label];
        expect(labels, ['s', 'g', 'f']);
        expect(labels.every((l) => l.isNotEmpty), isTrue);
      },
    );
  });
}
