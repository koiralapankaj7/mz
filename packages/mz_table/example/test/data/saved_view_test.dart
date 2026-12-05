import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/data/saved_view.dart';

typedef _Row = ({int id, String name});

IndexTableData<_Row> _rows() {
  late final IndexTableData<_Row> rows;
  rows = IndexTableData<_Row>(
    items: [for (var i = 0; i < 5; i++) (id: i, name: 'n$i')],
    keyOf: (r) => '${r.id}',
  );
  rows.columns = [
    rows.itemColumn(const MzColumn(id: 'id'), text: (r) => '${r.id}'),
    rows.itemColumn(const MzColumn(id: 'name'), text: (r) => r.name),
  ];
  addTearDown(rows.dispose);
  return rows;
}

void main() {
  test('a view round-trips through JSON', () {
    const view = SavedView(
      layout: ColumnsView(hidden: {'name'}, order: ['name', 'id']),
      query: {
        'search': 'n',
        'grouping': ['name'],
      },
      selection: MzSelectedRows.allExcept({2}),
      scroll: 40,
      parts: {'highlight': 'Sales'},
    );
    final back = SavedView.fromJson(
      jsonDecode(jsonEncode(view.toJson())) as Map<String, Object?>,
    );
    expect(back.layout, view.layout);
    expect(back.query, view.query);
    expect(back.selection, view.selection);
    expect(back.scroll, 40);
    expect(back.parts, view.parts);
  });

  test('what a view cannot read is left out', () {
    final view = SavedView.fromJson(const {
      'layout': 'no',
      'selection': {'all': 'x'},
      'scroll': 'far',
    });
    expect(view.layout, const ColumnsView());
    expect(view.selection, isNull);
    expect(view.scroll, isNull);
  });

  test('the rows query saves and restores, and clears what it leaves out', () {
    final source = _rows()
      ..sortKeys = const [MzSortKey('name', MzSortOrder.descending)]
      ..filters = const {
        'name': MzColumnFilterInput(columnId: 'name', text: 'n'),
      }
      ..search = 'n'
      ..groupBy = const ['name'];
    final query =
        jsonDecode(jsonEncode(source.saveQuery())) as Map<String, Object?>;
    final target = _rows()..restoreQuery(query);
    expect(target.sortKeys, source.sortKeys);
    expect(target.filters, source.filters);
    expect(target.search, 'n');
    expect(target.groupBy, ['name']);
    target.restoreQuery(const {});
    expect(target.sortKeys, isEmpty);
    expect(target.filters, isEmpty);
    expect(target.search, isEmpty);
    expect(target.groupBy, isEmpty);
  });
}
