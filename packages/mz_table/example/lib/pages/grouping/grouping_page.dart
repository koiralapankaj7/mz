import 'package:flutter/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Group rows by up to three columns, with aggregates in the group rows
/// and the footer, pinned group rows and load-more paging per group.
class GroupingPage extends StatefulWidget {
  const GroupingPage({super.key});

  @override
  State<GroupingPage> createState() => _GroupingPageState();
}

/// The aggregate choices of a numeric column.
enum _Agg { none, sum, avg, min, max, count }

class _GroupingPageState extends State<GroupingPage> with EmployeeTableData {
  static const _none = '';
  static const Map<String, String> _groupable = {
    _none: '(none)',
    'department': 'Department',
    'level': 'Level',
    'city': 'City',
    'country': 'Country',
    'active': 'Active',
    'remote': 'Remote',
  };

  final Map<Object, _Agg> _aggs = {
    'salary': _Agg.sum,
    'bonus': _Agg.avg,
    'rating': _Agg.max,
    'projects': _Agg.count,
  };
  bool _pinned = true;
  bool _footer = true;
  int _pageSize = 0;
  bool _customHeight = false;
  double _groupHeight = 40;

  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      IndexTableData<Employee>(
        keyOf: (e) => '${e.id}',
        copy: (e) => e.copy(),
        columns: buildColumns(columns),
        items: items,
        groupBy: const ['department'],
      );

  MzAggregate? _aggregateOf(Object id) => switch (_aggs[id]) {
    _Agg.sum => MzAggregate.sum,
    _Agg.avg => MzAggregate.avg,
    _Agg.min => MzAggregate.min,
    _Agg.max => MzAggregate.max,
    _Agg.count => MzAggregate.count,
    _Agg.none || null => null,
  };

  MzColumn _number(
    EmployeeColumns columns,
    String id,
    String title,
    num Function(Employee e) value, {
    int decimals = 0,
  }) => columns.column(
    MzColumn(
      id: id,
      title: title,
      width: columns.width(id, 120),
      aggregate: _aggregateOf(id),
      type: MzColumnType.number(
        value: columns.cell(value),
        format: (v) => v is int ? '$v' : v.toStringAsFixed(decimals),
      ),
    ),
    value: value,
  );

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.name(pin: MzColumnPin.leading),
    columns.department(),
    columns.level(),
    columns.city(),
    columns.country(),
    _number(columns, 'salary', 'Salary', (e) => e.salary),
    _number(columns, 'bonus', 'Bonus %', (e) => e.bonus, decimals: 1),
    _number(columns, 'rating', 'Rating', (e) => e.rating, decimals: 1),
    _number(columns, 'projects', 'Projects', (e) => e.projects),
    columns.active(),
    columns.remote(),
  ];

  void _setAggregate(Object id, _Agg agg) {
    setState(() {
      _aggs[id] = agg;
      data.columns = buildColumns(columns);
    });
  }

  /// Puts [id] at grouping level [level], or (for none) removes the
  /// levels from [level] on.
  void _setLevel(int level, Object id) {
    final current = data.groupBy;
    final next = [...current.take(level)];
    if (id != _none) {
      next
        ..remove(id)
        ..add(id);
      for (final rest in current.skip(level + 1)) {
        if (!next.contains(rest)) next.add(rest);
      }
    }
    data.groupBy = next;
  }

  /// Groups by [id] as the innermost level.
  void _group(Object id) => data.groupBy = [
    for (final other in data.groupBy)
      if (other != id) other,
    id,
  ];

  void _ungroup(Object id) => data.groupBy = [
    for (final other in data.groupBy)
      if (other != id) other,
  ];

  /// Grand totals of the shown rows, from each column's aggregate.
  MzTableFooter get _totals => MzTableFooter.totals(
    totals: data.totals,
    label: 'All (${data.shown.length})',
  );

  Widget _loadMore(BuildContext context, Object key) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Padding(
      padding: const EdgeInsetsDirectional.only(start: 32),
      child: TextButton(
        onPressed: () => data.loadMore(key),
        child: Text('Load $_pageSize more'),
      ),
    ),
  );

  String _readout() {
    final totals = [
      for (final MapEntry(:key, :value) in data.totals.entries)
        '  $key: ${value is double ? value.toStringAsFixed(1) : value}',
    ];
    return [
      'data.groupBy: ${data.groupBy}',
      'data.items.length: ${data.items.length}',
      'data.shown.length: ${data.shown.length}',
      'data.totals:',
      ...totals,
    ].join('\n');
  }

  List<Widget> _groupLevels() {
    final grouped = data.groupBy;
    return [
      for (var level = 0; level < 3; level++)
        if (level <= grouped.length)
          ChoiceControl<Object>(
            label: level == 0 ? 'Group by' : 'Then by (level ${level + 1})',
            help: level == 0 ? 'MzTableGrouping.groupedColumns' : null,
            value: level < grouped.length ? grouped[level] : _none,
            options: _groupable,
            onChanged: (id) => _setLevel(level, id),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Grouping & aggregates',
    description:
        'The 2.0 table never groups: the page groups its data with '
        'mz_collection (TableData) and hands the table a delegate whose rowKindAt / '
        'groupAt tell the group rows (MzTableGroup: value, count, '
        'aggregates). MzTableGrouping draws them and reports a tap '
        '(onExpansionChanged) and the header menu\'s "Group by" '
        '(onGroupingChanged). Pick up to three levels, click a group row '
        '(or focus it and press Space / Enter) to collapse it, change each '
        "number column's MzColumn.aggregate and watch the group rows and "
        'footer totals follow. With a group page size each group shows that '
        'many rows then a custom load-more row built by the delegate. '
        'Scroll with pinned group rows on: the current groups stay pinned.',
    table: MzTableTheme.merge(
      data: MzTableThemeData(
        groupTheme: _customHeight
            ? MzTableRowThemeData(height: _groupHeight)
            : null,
      ),
      child: MzTable(
        delegate: (data..loadMoreBuilder = _loadMore).rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        filtering: data.filtering(),
        grouping: data.grouping(pinned: _pinned),
        columnMenu: const MzColumnMenu(filterDialog: true, columnChooser: true),
        navigation: const MzTableNavigation.rows(),
        footer: _footer ? _totals : null,
      ),
    ),
    controls: [
      ControlSection(
        title: 'Grouping',
        children: [
          ..._groupLevels(),
          ActionsControl(
            actions: {
              'Group by city': () => _group('city'),
              'Ungroup city': () => _ungroup('city'),
              'Ungroup all': () => data.groupBy = const [],
            },
          ),
          ActionsControl(
            actions: {
              'Collapse all': data.collapseAll,
              'Expand all': () => data.collapseAll(collapsed: false),
            },
          ),
          const HintControl(
            "Which groups are collapsed is the data's state: "
            'onExpansionChanged (MzExpansionChange) flips one.',
          ),
        ],
      ),
      ControlSection(
        title: 'Aggregates',
        children: [
          for (final id in const ['salary', 'bonus', 'rating', 'projects'])
            ChoiceControl<_Agg>(
              label: '$id aggregate',
              help: id == 'salary' ? 'MzColumn.aggregate (MzAggregate)' : null,
              value: _aggs[id] ?? _Agg.none,
              options: const {
                _Agg.none: 'none',
                _Agg.sum: 'MzAggregate.sum',
                _Agg.avg: 'MzAggregate.avg',
                _Agg.min: 'MzAggregate.min',
                _Agg.max: 'MzAggregate.max',
                _Agg.count: 'MzAggregate.count',
              },
              onChanged: (agg) => _setAggregate(id, agg),
            ),
          SwitchControl(
            label: 'Footer totals',
            help: 'MzTableFooter.totals(totals: data.totals)',
            value: _footer,
            onChanged: (v) => setState(() => _footer = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Rows',
        children: [
          SwitchControl(
            label: 'Pinned group rows',
            help: 'MzTableGrouping.pinned',
            value: _pinned,
            onChanged: (v) => setState(() => _pinned = v),
          ),
          ChoiceControl<int>(
            label: 'Rows per group, then load more',
            help: 'data.groupPageSize + MzTableRowKind.custom',
            value: _pageSize,
            options: const {0: 'all', 2: '2', 3: '3', 5: '5', 10: '10'},
            onChanged: (v) {
              _pageSize = v;
              data.groupPageSize = v == 0 ? null : v;
            },
          ),
          SwitchControl(
            label: 'Custom group row height',
            help: 'MzTableThemeData.groupTheme',
            value: _customHeight,
            onChanged: (v) => setState(() => _customHeight = v),
          ),
          if (_customHeight)
            SliderControl(
              label: 'groupTheme.height',
              value: _groupHeight,
              min: 28,
              max: 64,
              divisions: 18,
              onChanged: (v) => setState(() => _groupHeight = v),
            ),
        ],
      ),
      ControlSection(
        title: 'State',
        children: [ReadoutControl(listenable: data, text: _readout)],
      ),
    ],
  );
}
