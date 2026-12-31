// Snapshot query strings round-trip ids, keys and values that contain the
// separators (`,` and `:`) or `%`, also through a router that takes the query
// apart and writes it again, and malformed parts are skipped instead of
// throwing.

import 'dart:math';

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

  test('a router that writes a query again changes no snapshot', () {
    const texts = [
      '', 'a', ',', r'\', r'\0', r'\,', r'a\', ',b', 'null', r'$null', '%', //
      '%2C', '%5C', 'x:y', ':', 'é ☃', '+', '&=', '1', 'true',
    ];
    final random = Random(3);
    String text() => [
      for (var i = random.nextInt(3); i >= 0; i--)
        texts[random.nextInt(texts.length)],
    ].join();
    // An id or key is never empty.
    Set<String> ids() => {
      for (var i = random.nextInt(4); i >= 0; i--) 'i${text()}',
    };
    SortOrder order() => SortOrder.values[random.nextInt(3)];
    for (var i = 0; i < 2000; i++) {
      final snapshot = CollectionSnapshot(
        filter: FilterSnapshot.fromValues({
          for (final id in ids())
            id: [
              for (var j = random.nextInt(4); j >= 0; j--)
                if (random.nextInt(4) == 0) null else _word(text()),
            ],
        }),
        sort: SortSnapshot.fromEntries([
          for (final id in ids()) SortEntry(id: id, order: order()),
        ]),
        group: GroupSnapshot.fromData(
          activeIds: ids().toList(),
          sortOrders: {for (final id in ids()) id: order()},
        ),
        selection: random.nextBool()
            ? SelectionSnapshot.fromKeys(ids())
            : SelectionSnapshot.allExcept(ids()),
        collapse: CollapseSnapshot.fromIds(ids(), expandedIds: ids()),
        pagination: PaginationSnapshot.fromOffsets({
          for (final id in ids()) id: random.nextInt(9),
        }),
      );
      var query = snapshot.toQueryString();
      for (var times = 0; times < 3; times++) {
        expect(CollectionSnapshot.fromQueryString(query), snapshot);
        query = Uri(queryParameters: Uri.splitQueryString(query)).query;
      }
    }
  });

  test('a list as version 0.1 wrote it is read as it was', () {
    final read = CollectionSnapshot.fromQueryString(
      'selected=a%2Cb,o%3Ax%252Fy&sort=a%3Ab:desc,n:asc'
      '&filter.f=C%3A%5Cd,50%25',
    );
    expect(read.selection?.keys, {'a,b', 'o:x%2Fy'});
    expect(read.sort?.entries, const [
      SortEntry(id: 'a:b', order: SortOrder.descending),
      SortEntry(id: 'n', order: SortOrder.ascending),
    ]);
    expect(read.filter?['f'], [r'C:\d', '50%']);
  });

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

// A filter reads a number or a bool as such, which its own tests are about.
String _word(String text) =>
    num.tryParse(text) == null && text != 'true' ? text : 't$text';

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
