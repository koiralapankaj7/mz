import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Equal adjacent cells merged vertically, like merged spreadsheet cells.
class RowSpansPage extends StatefulWidget {
  const RowSpansPage({super.key});

  @override
  State<RowSpansPage> createState() => _RowSpansPageState();
}

/// When the City column merges cells.
enum _CityRule {
  off('Off'),
  equal('Equal cities (spanRows)'),
  sameDepartment('Same department and city (spanRowsWhen)');

  const _CityRule(this.label);

  final String label;
}

/// Token colours offered for [MzTableCellThemeData.rowSpanColor].
enum _SpanFill {
  surface('tokens.surface (default)'),
  surfaceVariant('tokens.surfaceVariant'),
  primary('tokens.primary at 8 %'),
  selection('tokens.selection');

  const _SpanFill(this.label);

  final String label;

  Color of(MzTableColors colors) => switch (this) {
    surface => colors.surface,
    surfaceVariant => colors.surfaceVariant,
    primary => Color.alphaBlend(
      colors.primary.withValues(alpha: 0.08),
      colors.surface,
    ),
    selection => colors.selection,
  };
}

class _RowSpansPageState extends State<RowSpansPage> with EmployeeTableData {
  bool _spanDepartment = true;
  _CityRule _cityRule = _CityRule.sameDepartment;
  _SpanFill _fill = _SpanFill.surface;
  MzRowSpanAlignment _alignment = MzRowSpanAlignment.sticky;
  bool _selectOnTap = true;
  Object? _groupBy;

  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      IndexTableData<Employee>(
        keyOf: (e) => '${e.id}',
        copy: (e) => e.copy(),
        columns: buildColumns(columns),
        items: items,
        sortKeys: const [MzSortKey('department'), MzSortKey('city')],
      );

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.column(
      MzColumn(
        id: 'department',
        title: 'Department',
        width: columns.width('department', 140),
        spanRows: _spanDepartment,
      ),
      text: (e) => e.department,
    ),
    columns.column(
      MzColumn(
        id: 'city',
        title: 'City',
        width: columns.width('city', 130),
        spanRows: _cityRule == _CityRule.equal,
        spanRowsWhen: _cityRule == _CityRule.sameDepartment
            ? (above, below) {
                final a = data.itemAt(above);
                final b = data.itemAt(below);
                return a != null &&
                    b != null &&
                    a.department == b.department &&
                    a.city == b.city;
              }
            : null,
      ),
      text: (e) => e.city,
    ),
    columns.id(),
    columns.name(),
    columns.role(),
    columns.level(),
    columns.salary(),
    columns.rating(),
  ];

  void _rebuildColumns(VoidCallback change) {
    setState(() {
      change();
      data.columns = buildColumns(columns);
    });
  }

  String _sortText() =>
      data.sortKeys.map((k) => '${k.columnId} ${k.order.name}').join(', ');

  String _selectedRowsText() {
    final selected = data.selected;
    final keys = selected.all
        ? [
            for (final e in data.shown)
              if (selected.contains(data.keyOf(e))) data.keyOf(e),
          ]
        : [...selected.keys];
    if (keys.length <= 8) return keys.join(', ');
    return '${keys.take(8).join(', ')} … (${keys.length})';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    return GalleryPage(
      title: 'Row spans',
      description:
          "MzColumn.spanRows merges a column's equal cells of adjacent "
          'rows into one continuous merged cell while keeping O(visible) row '
          'virtualization underneath; MzColumn.spanRowsWhen merges by a rule '
          'of your own. MzTableCellThemeData.rowSpanAlignment controls where '
          'the merged label sits: sticky (default, stays pinned under the '
          'header while scrolling through tall runs), center (vertically '
          'centered across the merged height), or top (first row only). Rows '
          'start sorted by department then city so long runs form; scroll '
          'down to see sticky/centered merged cells in action.',
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          cellTheme: MzTableCellThemeData(
            rowSpanColor: _fill.of(colors),
            rowSpanAlignment: _alignment,
          ),
        ),
        child: MzTable(
          delegate: data.rows,
          columns: data.columns,
          columnHiding: columnHiding,
          pinning: tablePinning,
          controller: controller,
          sorting: data.sorting,
          grouping: data.grouping(),
          selection: data.rowSelection(
            selectOnTap: _selectOnTap ? MzRowClickSelect.desktop : null,
          ),
        ),
      ),
      controls: [
        ControlSection(
          title: 'Spans',
          children: [
            SwitchControl(
              label: 'Department spans rows',
              help: 'MzColumn.spanRows',
              value: _spanDepartment,
              onChanged: (v) => _rebuildColumns(() => _spanDepartment = v),
            ),
            ChoiceControl<_CityRule>(
              label: 'City merge rule',
              help: 'spanRows / spanRowsWhen: (above, below) => ...',
              value: _cityRule,
              options: {for (final r in _CityRule.values) r: r.label},
              onChanged: (v) => _rebuildColumns(() => _cityRule = v),
            ),
            ChoiceControl<_SpanFill>(
              label: 'Merged cell fill',
              help: 'MzTableCellThemeData.rowSpanColor',
              value: _fill,
              options: {for (final f in _SpanFill.values) f: f.label},
              onChanged: (v) => setState(() => _fill = v),
            ),
            ChoiceControl<MzRowSpanAlignment>(
              label: 'Merged label alignment',
              help: 'MzTableCellThemeData.rowSpanAlignment',
              value: _alignment,
              options: const {
                MzRowSpanAlignment.sticky: 'Sticky (pins on scroll)',
                MzRowSpanAlignment.center: 'Center (merged height)',
                MzRowSpanAlignment.top: 'Top (first row)',
              },
              onChanged: (v) => setState(() => _alignment = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Sort (runs follow the shown order)',
          children: [
            ReadoutControl(
              listenable: data,
              text: () => 'sortKeys: ${_sortText()}',
            ),
            ActionsControl(
              actions: {
                'Department, city': () => data.sortKeys = const [
                  MzSortKey('department'),
                  MzSortKey('city'),
                ],
                'City, department': () => data.sortKeys = const [
                  MzSortKey('city'),
                  MzSortKey('department'),
                ],
                'By salary': () => data.sortKeys = const [MzSortKey('salary')],
                'Clear sort': () => data.sortKeys = const [],
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Selection',
          children: [
            SwitchControl(
              label: 'Click selects rows',
              help: 'MzTableSelection.rows(selectOnTap:)',
              value: _selectOnTap,
              onChanged: (v) => setState(() => _selectOnTap = v),
            ),
            Text('selected rows: ${_selectedRowsText()}'),
            ActionsControl(
              actions: {'Clear': () => data.selected = MzSelectedRows.none},
            ),
          ],
        ),
        ControlSection(
          title: 'Grouping',
          children: [
            ChoiceControl<Object?>(
              label: 'Group by',
              help: 'MzTableGrouping(groupedColumns:); group rows end runs',
              value: _groupBy,
              options: const {
                null: 'None',
                'level': 'Level',
                'department': 'Department',
              },
              onChanged: (v) {
                _groupBy = v;
                data.groupBy = [?v];
              },
            ),
          ],
        ),
      ],
    );
  }
}
