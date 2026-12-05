import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Drag-to-group: an [MzTableGroupPanel] above the table shows the grouped
/// columns as chips; header cells drag onto it. The page's
/// [EmployeeTableData] groups and selects its rows.
class GroupPanelPage extends StatefulWidget {
  const GroupPanelPage({super.key});

  @override
  State<GroupPanelPage> createState() => _GroupPanelPageState();
}

class _GroupPanelPageState extends State<GroupPanelPage>
    with EmployeeTableData {
  final _log = EventLog();
  bool _panel = true;
  bool _customHint = false;
  bool _customHeight = false;
  double _height = 48;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.name(pin: MzColumnPin.leading),
    columns.department(),
    columns.level(),
    columns.city(),
    columns.country(),
    columns.startDate(),
    columns.salary(),
    columns.rating(),
    columns.active(),
    columns.remote(),
  ];

  /// The grouping reported by the panel, a header drag or the code below.
  void _setGroupBy(List<Object> ids) {
    _log.add('onGroupingChanged($ids)');
    data.groupBy = ids;
  }

  /// The settings the table and the panel share.
  MzTableGrouping get _grouping => MzTableGrouping(
    groupedColumns: data.groupBy,
    onGroupingChanged: (change) => _setGroupBy(change.columnIds),
    onExpansionChanged: data.onExpansionChanged,
  );

  void _group(Object id, {int? index}) {
    final next = [...data.groupBy]..remove(id);
    _setGroupBy(next..insert(index ?? next.length, id));
  }

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final grouping = _grouping;
    return GalleryPage(
      title: 'Group panel',
      description:
          'MzTableGroupPanel(columns:, grouping:) is a drop target above '
          "the table, given the app's columns and the same MzTableGrouping "
          'as the table. While the grouping reports (onGroupingChanged) '
          'header cells can be dragged vertically: drag the Department '
          'header down or up onto the panel to group by it, then drop City '
          'too. Drag a chip onto another chip to reorder the levels; its × '
          'ungroups. Click group rows to collapse them. Every change reaches '
          'onGroupingChanged; the page groups and selects its rows '
          '(TableData over mz_collection).',
      above: _panel
          ? Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MzTableGroupPanel(
                columns: data.columns,
                grouping: grouping,
                height: _customHeight ? _height : null,
                hint: _customHint
                    ? Text(
                        'Drop a column header here to group employees',
                        style: TextStyle(color: colors.primary),
                      )
                    : null,
              ),
            )
          : null,
      table: MzTable(
        delegate: data.rows,
        columns: data.columns,
        controller: controller,
        sorting: data.sorting,
        grouping: grouping,
        selection: data.rowSelection(checkboxColumn: const MzCheckboxColumn()),
        columnReordering: MzColumnReordering(onReorder: data.onColumnReorder),
      ),
      below: EventLogView(log: _log),
      controls: [
        ControlSection(
          title: 'Panel',
          children: [
            SwitchControl(
              label: 'Show group panel',
              help: 'MzTableGroupPanel (registers a drop target)',
              value: _panel,
              onChanged: (v) => setState(() => _panel = v),
            ),
            SwitchControl(
              label: 'Custom hint',
              help: 'MzTableGroupPanel.hint',
              value: _customHint,
              onChanged: (v) => setState(() => _customHint = v),
            ),
            SwitchControl(
              label: 'Custom height',
              help: 'MzTableGroupPanel.height (theme groupPanelTheme)',
              value: _customHeight,
              onChanged: (v) => setState(() => _customHeight = v),
            ),
            if (_customHeight)
              SliderControl(
                label: 'height',
                value: _height,
                min: 32,
                max: 80,
                divisions: 12,
                onChanged: (v) => setState(() => _height = v),
              ),
          ],
        ),
        ControlSection(
          title: 'Grouping in code',
          children: [
            ActionsControl(
              actions: {
                'Group by department': () => _group('department'),
                'Group by level first': () => _group('level', index: 0),
                'Ungroup department': () => _setGroupBy([
                  for (final id in data.groupBy)
                    if (id != 'department') id,
                ]),
                'Ungroup all': () => _setGroupBy(const []),
              },
            ),
          ],
        ),
        ControlSection(
          title: 'State',
          children: [
            ReadoutControl(
              listenable: data,
              text: () => 'groupedColumns: ${data.groupBy}',
            ),
            ReadoutControl(
              listenable: data,
              text: () => data.selected.all
                  ? 'selected: all but ${data.selected.keys.length} rows'
                  : 'selected: ${data.selected.keys.length} rows',
            ),
          ],
        ),
      ],
    );
  }
}
