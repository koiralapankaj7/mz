import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Where custom group band content comes from.
enum _BandBuilder {
  none('Label (MzColumnGroup.label)'),
  table('MzTableHeader.groupCellBuilder'),
  group('MzColumnGroup.headerBuilder');

  const _BandBuilder(this.label);

  final String label;
}

/// Header bands, nested groups and collapsible groups.
class ColumnGroupsPage extends StatefulWidget {
  const ColumnGroupsPage({super.key});

  @override
  State<ColumnGroupsPage> createState() => _ColumnGroupsPageState();
}

class _ColumnGroupsPageState extends State<ColumnGroupsPage>
    with EmployeeTableData {
  /// Collapsible groups, with their titles.
  static const _collapsible = {
    'comp': 'Compensation',
    'perf': 'Performance',
    'place': 'Location',
  };

  bool _collapsibleOn = true;
  _BandBuilder _bands = _BandBuilder.none;

  /// The app's columns as the table plans them (open groups, leaves).
  MzColumnPlan get _layout => data.plan;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(pin: MzColumnPin.leading),
    _group(
      'job',
      'Job',
      collapsible: false,
      children: [columns.department(), columns.role(), columns.level()],
    ),
    _group(
      'comp',
      'Compensation',
      children: [
        _number(
          columns,
          'total',
          'Total (closed)',
          (e) => e.salary * (1 + e.bonus / 100),
          show: MzColumnGroupShow.closed,
          width: 130,
        ),
        _group(
          'base',
          'Base pay',
          collapsible: false,
          children: [
            _number(
              columns,
              'salary',
              'Salary',
              (e) => e.salary,
              show: MzColumnGroupShow.open,
            ),
            _number(
              columns,
              'bonus',
              'Bonus %',
              (e) => e.bonus,
              decimals: 1,
              show: MzColumnGroupShow.open,
            ),
          ],
        ),
        _group(
          'perf',
          'Performance',
          expanded: false,
          children: [
            _number(columns, 'rating', 'Rating', (e) => e.rating),
            _number(
              columns,
              'utilization',
              'Util. %',
              (e) => e.utilization * 100,
              show: MzColumnGroupShow.open,
            ),
            _number(
              columns,
              'projects',
              'Projects',
              (e) => e.projects,
              show: MzColumnGroupShow.open,
            ),
          ],
        ),
      ],
    ),
    _group(
      'place',
      'Location',
      children: [
        columns.city(),
        columns.column(
          MzColumn(
            id: 'country',
            title: 'Country (open)',
            width: columns.width('country', 130),
            groupShow: MzColumnGroupShow.open,
          ),
          text: (e) => e.country,
        ),
      ],
    ),
  ];

  MzColumnGroup _group(
    String id,
    String label, {
    required List<MzColumnNode> children,
    bool collapsible = true,
    bool expanded = true,
  }) => MzColumnGroup(
    id: id,
    label: label,
    collapsible: collapsible && _collapsibleOn,
    expanded: expanded,
    headerBuilder: _bands == _BandBuilder.group
        ? (context) => _BandLabel(icon: Icons.layers_outlined, text: label)
        : null,
    children: children,
  );

  MzColumn _number(
    EmployeeColumns columns,
    String id,
    String title,
    num Function(Employee e) value, {
    MzColumnGroupShow show = MzColumnGroupShow.always,
    int decimals = 0,
    double width = 110,
  }) => columns.column(
    MzColumn(
      id: id,
      title: title,
      width: columns.width(id, width),
      numeric: true,
      groupShow: show,
    ),
    value: value,
    text: (e) => value(e).toStringAsFixed(decimals),
  );

  /// The most column groups one leaf of [nodes] sits in.
  static int _depthOf(List<MzColumnNode> nodes) => nodes.fold(
    0,
    (most, node) => switch (node) {
      MzColumnGroup(:final children) => math.max(most, 1 + _depthOf(children)),
      _ => most,
    },
  );

  void _update(VoidCallback change) {
    setState(() {
      change();
      data.columns = buildColumns(columns);
    });
  }

  String _stateText() {
    final groups = [
      for (final MapEntry(:key, :value) in _collapsible.entries)
        '$value: isGroupExpanded = ${_layout.isGroupExpanded(key)}',
    ];
    final leaves = [for (final c in _layout.leaves) c.id].join(', ');
    return '${groups.join('\n')}\n'
        'columns.depth: ${_depthOf(_layout.columns)}\n'
        'layout.leaves:\n  $leaves';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Column groups',
    description:
        'MzColumnGroup nodes add header bands above their columns; groups '
        'nest (Compensation holds Base pay and Performance, two band rows). '
        'Collapsible groups show a toggle in their band: click it, or use '
        'the buttons (the page applies MzColumnFoldChange). Each column shows '
        'by MzColumn.groupShow: always (Rating, City), only while open '
        '(Salary, Bonus %, Util. %, Projects, Country), or only while closed '
        '(Total, a summary column). Collapsing a parent group collapses its '
        'nested collapsible child groups too: closing Performance leaves only '
        'Rating, and closing Compensation collapses both Base pay and '
        'Performance down to Total alone. Performance starts expanded: false. '
        'Turn collapsible off and on to re-apply the declared states, and '
        'swap the band content builder.',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      header: MzTableHeader(
        onFoldChanged: data.onFoldChanged,
        groupCellBuilder: _bands == _BandBuilder.table
            ? (context, group) => _BandLabel(
                icon: Icons.view_column_outlined,
                text: '${group.label} (${group.children.length})',
              )
            : null,
      ),
    ),
    controls: [
      ControlSection(
        title: 'Collapsible groups',
        children: [
          SwitchControl(
            label: 'Collapsible',
            help: 'MzColumnGroup.collapsible (+ expanded)',
            value: _collapsibleOn,
            onChanged: (v) => _update(() => _collapsibleOn = v),
          ),
          for (final MapEntry(key: id, value: title) in _collapsible.entries)
            ActionsControl(
              key: ValueKey('group-$id'),
              actions: {
                'Open $title': () =>
                    data.onFoldChanged(MzColumnFoldChange(id, expanded: true)),
                'Close': () =>
                    data.onFoldChanged(MzColumnFoldChange(id, expanded: false)),
                'Toggle': () => data.onFoldChanged(
                  MzColumnFoldChange(
                    id,
                    expanded: !_layout.isGroupExpanded(id),
                  ),
                ),
              },
            ),
          ReadoutControl(listenable: data, text: _stateText),
        ],
      ),
      ControlSection(
        title: 'Band content',
        children: [
          ChoiceControl<_BandBuilder>(
            label: 'Band builder',
            help: 'headerGroupCellBuilder wins over headerBuilder',
            value: _bands,
            options: {for (final b in _BandBuilder.values) b: b.label},
            onChanged: (v) => _update(() => _bands = v),
          ),
        ],
      ),
    ],
  );
}

/// A group band's custom content: an icon and a label.
class _BandLabel extends StatelessWidget {
  const _BandLabel({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: colors.primary),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
