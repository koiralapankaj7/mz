import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Extra rows inside each group, from a delegate of the page's: an
/// averages sub-row under every group row and an "Add" row after every
/// group's last row; plus a gutter down each group with the expand marker
/// in it ([MzGroupDecoration.gutter]).
class GroupRowsPage extends StatefulWidget {
  const GroupRowsPage({super.key});

  @override
  State<GroupRowsPage> createState() => _GroupRowsPageState();
}

class _GroupRowsPageState extends State<GroupRowsPage> with EmployeeTableData {
  bool _averages = true;
  bool _add = true;
  bool _inCollapsed = false;
  bool _gutter = true;

  static const _gutterWidth = 40.0;

  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      IndexTableData<Employee>(
        keyOf: (e) => '${e.id}',
        copy: (e) => e.copy(),
        columns: buildColumns(columns),
        items: items,
        groupBy: const ['department'],
      );

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    _name(columns),
    columns.department(),
    columns.role(),
    columns.level(),
    columns.salary(),
    columns.bonus(),
    columns.city(),
  ];

  /// The name column; with the gutter its text starts after it.
  MzColumn _name(EmployeeColumns columns) {
    final padding = EdgeInsetsDirectional.only(
      start: _gutter ? _gutterWidth + 8 : 8,
      end: 8,
    ).resolve(columns.direction);
    return columns
        .name(pin: MzColumnPin.leading)
        .copyWith(
          overflowTooltip: true,
          headerStyle: MzCellStyle.from(padding: padding),
          cellStyle: MzCellStyle.from(padding: padding),
        );
  }

  // ---- Extra rows ----------------------------------------------------------

  /// The averages row under a group row: salary and bonus over the
  /// group's people (`MzTableGroup.aggregates`), painted per column.
  Widget _averagesRow(BuildContext context, MzTableGroup group) {
    final muted = TextStyle(
      color: MzTableTokens.of(context).colors.outline,
      fontStyle: FontStyle.italic,
    );
    final padding = EdgeInsetsDirectional.only(
      start: _gutter ? _gutterWidth + 8 : 24,
      end: 8,
    );
    const end = EdgeInsets.symmetric(horizontal: 8);
    return MzTableRow.cells(
      plan: MzSliverTable.planOf(context),
      height: 32,
      cellText: (column) => switch (column.id) {
        'name' => 'Average of ${group.count}',
        'salary' => switch (group.aggregates['salary']) {
          final num sum => (sum / math.max(group.count, 1)).toStringAsFixed(0),
          _ => '',
        },
        'bonus' => switch (group.aggregates['bonus']) {
          final num avg => '${avg.toStringAsFixed(1)} %',
          _ => '',
        },
        _ => '',
      },
      cellFormat: (column) => switch (column.id) {
        'name' => MzCellStyle.from(textStyle: muted, padding: padding),
        'salary' || 'bonus' => MzCellStyle.from(
          textStyle: muted,
          alignment: AlignmentDirectional.centerEnd,
          padding: end,
        ),
        _ => null,
      },
    );
  }

  Widget _addRow(MzTableGroup group) => SizedBox(
    height: 36,
    child: _AddRow(group: '${group.value}', start: _gutter ? _gutterWidth : 0),
  );

  /// The group row with its marker centred in the gutter
  /// (`MzTableGrouping.groupRowBuilder`).
  Widget? _gutterGroupRow(BuildContext context, int index, MzTableGroup group) {
    if (!_gutter) return null;
    final colors = MzTableTokens.of(context).colors;
    return MzTableRow.cells(
      plan: MzSliverTable.planOf(context),
      cellFormat: (column) => column.id == 'name'
          ? const MzCellStyle(padding: EdgeInsets.zero)
          : null,
      cellBuilder: (context, column) => column.id != 'name'
          ? const SizedBox.shrink()
          : Row(
              children: [
                SizedBox(
                  width: _gutterWidth,
                  child: Icon(
                    group.collapsed ? Icons.chevron_right : Icons.expand_more,
                    size: 18,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${group.value} (${group.count})',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
      columnSpan: (column) => column.id == 'name' ? 3 : 1,
    );
  }

  MzGroupDecoration? _groupDecoration(MzTableGroup group) => _gutter
      ? MzGroupDecoration.gutter(
          color: MzTableTokens.of(context).colors.surfaceVariant,
          side: BorderSide(
            color: MzTableTokens.of(context).colors.outline
                .withValues(alpha: 0.4),
          ),
        )
      : null;

  void _set(VoidCallback change) => setState(change);

  /// Whether [group] has its extra rows.
  bool _shows(MzTableGroup group) => !group.collapsed || _inCollapsed;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Group sub-rows & gutter',
    description:
        'The data adds rows of the page inside every group '
        '(IndexTableData.rowsWith, ExtraRows.underGroup and endOfGroup): '
        'one '
        'under each group row (here an '
        'averages row painted per column with MzTableRow.cells) and one '
        "after each group's last row (an Add button across the row). They "
        'are MzTableRowKind.custom rows the rows build '
        '(buildSpecialRow); selection, copy, export and keyboard rows skip '
        'them. MzGroupDecoration.gutter paints a band down each group, and '
        'MzTableGrouping.groupRowBuilder puts the expand marker in it, the '
        'tablet layout.',
    table: MzTable(
      delegate: data.rowsWith(
        ExtraRows<Employee>(
          underGroup: _averages
              ? (g) => [if (_shows(g)) ('averages', g.key)]
              : null,
          endOfGroup: _add ? (g) => [if (_shows(g)) ('add', g.key)] : null,
          builder: (context, row) => switch (row.value) {
            ('averages', _) => _averagesRow(context, row.group!),
            _ => _addRow(row.group!),
          },
          version: _inCollapsed,
        ),
      ),
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      columnResizing: columnResizing,
      navigation: const MzTableNavigation.rows(),
      grouping: data.grouping(
        groupRowBuilder: _gutterGroupRow,
        decoration: _groupDecoration,
      ),
    ),
    controls: [
      ControlSection(
        title: 'Rows inside groups (ExtraRows)',
        children: [
          SwitchControl(
            label: 'Averages under each group row',
            help: 'a custom row after each group row',
            value: _averages,
            onChanged: (v) => _set(() => _averages = v),
          ),
          SwitchControl(
            label: 'Add row after each group',
            help: "a custom row after each group's last row",
            value: _add,
            onChanged: (v) => _set(() => _add = v),
          ),
          SwitchControl(
            label: 'Also in collapsed groups',
            help: 'the extra rows of collapsed groups too',
            value: _inCollapsed,
            onChanged: (v) => _set(() => _inCollapsed = v),
          ),
          ActionsControl(
            actions: {
              'Collapse all': data.collapseAll,
              'Expand all': () => data.collapseAll(collapsed: false),
            },
          ),
        ],
      ),
      ControlSection(
        title: 'Gutter',
        children: [
          SwitchControl(
            label: 'Gutter with the marker',
            help: 'MzGroupDecoration.gutter + MzTableGrouping.groupRowBuilder',
            value: _gutter,
            onChanged: (v) {
              _set(() => _gutter = v);
              data.columns = buildColumns(columns);
            },
          ),
          const HintControl(
            'The gutter is painted by the list behind the rows; rows keep '
            'their columns, so the first column pads its text past it.',
          ),
        ],
      ),
    ],
  );
}

/// An "Add" row at the end of a group.
class _AddRow extends StatelessWidget {
  const _AddRow({required this.group, required this.start});

  final String group;
  final double start;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.only(start: start + 4),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: () {},
        icon: const Icon(Icons.add, size: 18),
        label: Text('Add employee to $group'),
      ),
    ),
  );
}
