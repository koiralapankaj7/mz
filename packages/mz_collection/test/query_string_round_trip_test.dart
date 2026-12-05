// Snapshot query strings round-trip ids, keys and values that contain the
// separators (`,` and `:`) or `%`, and malformed parts are skipped instead
// of throwing.

import 'package:mz_collection/mz_collection.dart';
import 'package:test/test.dart';

void main() {
  group('equal snapshots have equal hash codes', _equalSnapshotsHashAlike);

  for (final key in ['a,b', '100%', 'x:y', 'a&b=c', '50%2C', 'a b+c']) {
    group('"$key" round-trips', () {
      test('selection', () {
        final s = SelectionSnapshot.fromKeys({key});
        expect(SelectionSnapshot.fromQueryString(s.toQueryString()).keys, {
          key,
        });
      });

      test('sort', () {
        final s = SortSnapshot.fromEntries([
          SortEntry(id: key, order: SortOrder.descending),
        ]);
        final r = SortSnapshot.fromQueryString(s.toQueryString());
        expect(r.entries.map((e) => '${e.id}/${e.order}'), [
          '$key/SortOrder.descending',
        ]);
      });

      test('filter', () {
        final s = FilterSnapshot.fromValues({
          key: [key],
        });
        expect(FilterSnapshot.fromQueryString(s.toQueryString()).toJson(), {
          key: [key],
        });
      });

      test('group', () {
        final s = GroupSnapshot.fromData(
          activeIds: [key],
          sortOrders: {key: SortOrder.descending},
        );
        expect(GroupSnapshot.fromQueryString(s.toQueryString()), s);
      });

      test('collapse', () {
        final s = CollapseSnapshot.fromIds({key});
        expect(
          CollapseSnapshot.fromQueryString(s.toQueryString()).collapsedIds,
          {key},
        );
      });
    });
  }

  test('malformed parts are skipped, not thrown', () {
    expect(SelectionSnapshot.fromQueryString('selected=a,100%,b').keys, {
      'a',
      'b',
    });
    expect(
      SortSnapshot.fromQueryString('sort=%E0:desc,n:asc').entries.single.id,
      'n',
    );
    expect(GroupSnapshot.fromQueryString('group=%zz,g').activeIds, ['g']);
    expect(
      CollapseSnapshot.fromQueryString('collapsed=%,c').collapsedIds,
      {'c'},
    );
    expect(
      FilterSnapshot.fromQueryString('filter.f=1%,x&filter.%=y').toJson(),
      {
        'f': ['x'],
      },
    );
  });

  test('raw non-ASCII parts are skipped, not thrown', () {
    expect(SelectionSnapshot.fromQueryString('selected=é,a').keys, {'a'});
    expect(SortSnapshot.fromQueryString('sort=é:asc,n:desc').entries, [
      const SortEntry(id: 'n', order: SortOrder.descending),
    ]);
    expect(GroupSnapshot.fromQueryString('group=☃,g').activeIds, ['g']);
    expect(
      CollapseSnapshot.fromQueryString('collapsed=😀,c').collapsedIds,
      {'c'},
    );
    expect(
      FilterSnapshot.fromQueryString('filter.é=x&filter.f=é,y').toJson(),
      {
        'f': ['y'],
      },
    );
    expect(
      CollectionSnapshot.fromQueryString('é=1&selected=a').selection?.keys,
      {'a'},
    );
  });

  group('PageRequest query params', () {
    for (final id in ['a:b', 'x:', 'é:☃', 'ns:key:desc']) {
      test('sort id "$id" round-trips', () {
        const orders = [SortOrder.ascending, SortOrder.descending];
        for (final order in orders) {
          final request = PageRequest(
            sort: [SortCriteria(id: id, order: order)],
          );
          final restored = PageRequest.fromQueryParams(request.toQueryParams());
          expect(restored.sort, [SortCriteria(id: id, order: order)]);
        }
      });

      test('group id "$id" round-trips', () {
        final request = PageRequest(
          groups: [
            GroupCriteria(id: id),
            const GroupCriteria(id: 'b', order: 1),
          ],
        );
        final restored = PageRequest.fromQueryParams(request.toQueryParams());
        expect(restored.groups?.map((g) => '${g.id}@${g.order}'), [
          '$id@0',
          'b@1',
        ]);
      });
    }

    test('adversarial params never throw', () {
      for (final value in ['a:b:c', ':', '::', ',', 'a,,b', '', 'x:y:1']) {
        expect(
          () => PageRequest.fromQueryParams({'sort': value, 'group': value}),
          returnsNormally,
          reason: value,
        );
      }
    });
  });
}

void _equalSnapshotsHashAlike() {
  test('filter snapshots with their filters in another order', () {
    final a = FilterSnapshot.fromValues(const {
      'a': [1],
      'b': [2],
    });
    final b = FilterSnapshot.fromValues(const {
      'b': [2],
      'a': [1],
    });
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });

  test('filter criteria with their values in another order', () {
    const a = FilterCriteria(id: 'f', values: {1, 2});
    const b = FilterCriteria(id: 'f', values: {2, 1});
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });

  test('collapse snapshots with their ids in another order', () {
    final a = CollapseSnapshot.fromJson(const {
      'collapsedIds': ['x', 'y'],
    });
    final b = CollapseSnapshot.fromJson(const {
      'collapsedIds': ['y', 'x'],
    });
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });
}
