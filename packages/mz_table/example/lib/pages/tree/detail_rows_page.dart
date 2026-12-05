import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/pages/tree/employee_detail_panel.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Master / detail: [MzRowDetails] opens a panel under a row; which rows
/// are open is the page's set of keys.
class DetailRowsPage extends StatefulWidget {
  const DetailRowsPage({super.key});

  @override
  State<DetailRowsPage> createState() => _DetailRowsPageState();
}

/// How tall a detail panel is.
enum _Height { fixed160, fixed240, perItem }

class _DetailRowsPageState extends State<DetailRowsPage>
    with EmployeeTableData {
  static const _first = '';

  bool _detail = true;
  bool _nested = true;
  _Height _height = _Height.perItem;
  Object _toggleColumn = 'name';
  bool _rowNavigation = true;

  /// Opens or closes the panel of the row keyed [key].
  void _toggle(Object key) => data.onDetailsChanged(
    MzExpansionChange(key, expanded: !data.openDetails.contains(key)),
  );

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.department(),
    columns.role(),
    columns.level(),
    columns.city(),
    columns.salary(),
    columns.projects(),
    columns.active(),
  ];

  /// A panel per item: taller for employees with more projects.
  double _perItem(Employee e) =>
      _nested && e.projects > 0 ? 96.0 + e.projects * 28 : 120;

  MzRowDetails get _tableDetail => MzRowDetails(
    toggleColumn: _toggleColumn == _first ? null : _toggleColumn,
    expanded: data.openDetails,
    onExpansionChanged: data.onDetailsChanged,
    // The table measures an open row; the panel's height is its own.
    builder: (context, index) => switch (data.itemAt(index)) {
      final e? => SizedBox(
        height: switch (_height) {
          _Height.fixed160 => 160,
          _Height.fixed240 => 240,
          _Height.perItem => _perItem(e),
        },
        child: EmployeeDetailPanel(employee: e, nestedTable: _nested),
      ),
      null => const SizedBox.shrink(),
    },
  );

  List<Object> get _shownKeys => [for (final e in data.shown) data.keyOf(e)];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final leaves = data.leaves.toList();
    return GalleryPage(
      title: 'Master / detail rows',
      description:
          'MzTable.rowDetails = MzRowDetails(builder:, expanded:, '
          'onExpansionChanged:, toggleColumn:) '
          'puts an expandable panel under each data row. Click the marker '
          'in the toggle column (Name by default) to open one: it shows the '
          "employee's bio, stats and a nested MzTable of projects (no "
          'controller, its own sorted list). With MzTableNavigation.rows() '
          'focus a row and press Arrow Right / Left to open / close it. '
          'Open rows are a set of row keys the page keeps; the buttons '
          'change it from code. Sorting keeps panels open by row key.',
      table: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        navigation: _rowNavigation ? const MzTableNavigation.rows() : null,
        rowDetails: _detail ? _tableDetail : null,
      ),
      controls: [
        ControlSection(
          title: 'Detail',
          children: [
            SwitchControl(
              label: 'Detail panels',
              help: 'MzTable.rowDetails',
              value: _detail,
              onChanged: (v) => setState(() => _detail = v),
            ),
            ChoiceControl<Object>(
              label: 'Toggle column',
              help: 'MzRowDetails.toggleColumn (null: first visible)',
              value: _toggleColumn,
              options: {
                _first: 'null (first visible)',
                for (final column in leaves)
                  column.id: column.title ?? '${column.id}',
              },
              onChanged: (v) => setState(() => _toggleColumn = v),
            ),
            ChoiceControl<_Height>(
              label: 'Panel height',
              help: 'the height of the built widget (rows are measured)',
              value: _height,
              options: const {
                _Height.fixed160: '160 for every row',
                _Height.fixed240: '240 for every row',
                _Height.perItem: 'Per item (by project count)',
              },
              onChanged: (v) => setState(() => _height = v),
            ),
            SwitchControl(
              label: 'Nested projects table',
              help: 'An MzTable inside MzRowDetails.builder',
              value: _nested,
              onChanged: (v) => setState(() => _nested = v),
            ),
            SwitchControl(
              label: 'Row navigation',
              help: 'MzTableNavigation.rows() (arrows open / close)',
              value: _rowNavigation,
              onChanged: (v) => setState(() => _rowNavigation = v),
            ),
          ],
        ),
        ControlSection(
          title: 'MzRowDetails.expanded',
          children: [
            ActionsControl(
              actions: {
                'expand all shown': () => data.openDetails = _shownKeys.toSet(),
                'expand first 3': () => data.openDetails = {
                  ...data.openDetails,
                  ..._shownKeys.take(3),
                },
                'collapse all': () => data.openDetails = {},
                'toggle(2)': () => _toggle('2'),
              },
            ),
            Builder(
              builder: (context) {
                final keys = [for (final k in data.openDetails) int.parse('$k')]
                  ..sort();
                final shown = keys.take(20).join(', ');
                return Text(
                  'expanded (${keys.length}): '
                  '${keys.length > 20 ? '$shown, …' : shown}',
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}
