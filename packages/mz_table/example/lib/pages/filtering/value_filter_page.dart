import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/pages/filtering/filter_text.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The Excel-style value filter: the column menu's filter box with an
/// [MzValueChecklist] lists a column's values with a search box, the
/// number of rows of each (counted by the page over the rows every other
/// filter keeps), "(Select all)" and "(Blanks)".
class ValueFilterPage extends StatefulWidget {
  const ValueFilterPage({super.key});

  @override
  State<ValueFilterPage> createState() => _ValueFilterPageState();
}

class _ValueFilterPageState extends State<ValueFilterPage>
    with EmployeeTableData {
  bool _checklist = true;
  double _maxValues = 1000;
  String _timing = 'not measured yet';

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.department(),
    columns.role(),
    columns.level(),
    columns.city(),
    columns.country(),
    columns.salary(),
  ];

  MzColumnMenu get _menu => MzColumnMenu(
    filterDialog: true,
    checklist: _checklist
        ? MzValueChecklist(maxValues: _maxValues.round())
        : null,
  );

  /// Times the count the dialog asks for as it opens, for the City column.
  void _measure() {
    final city = data.column('city')!;
    final watch = Stopwatch()..start();
    final counts = data.countsOf(city);
    watch.stop();
    setState(
      () => _timing =
          '${counts.length} cities over ${data.items.length} rows: '
          '${watch.elapsedMicroseconds / 1000} ms',
    );
  }

  String _readout() => [
    FilterText.byColumn(data.filters),
    'rows shown: ${data.shown.length} of ${data.items.length}',
  ].join('\n');

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Value filter',
    description:
        'Right-click a header (or use its menu button) and pick "Filter…". '
        'With MzColumnMenu(filterDialog: true, checklist: MzValueChecklist()) '
        'the dialog '
        "lists the column's values with a search box, the number of rows "
        'of each, "(Select all)" and "(Blanks)". The counts follow every '
        "other filter but not the column's own: filter Department to "
        'Engineering, then open City: each city shows its engineers, and a '
        'city you uncheck keeps its count. Typing in the search box and '
        'applying keeps the checked cities it shows, as in Excel. The '
        'table counts nothing: MzTableFiltering.countsFor asks the page '
        'once, when the dialog opens. Turn the checklist off for the plain '
        'dialog.',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      filtering: data.filtering(filterRow: false),
      columnMenu: _menu,
    ),
    controls: [
      ControlSection(
        title: 'Dialog',
        children: [
          SwitchControl(
            label: 'Value checklist',
            help: 'MzColumnMenu(checklist: MzValueChecklist())',
            value: _checklist,
            onChanged: (v) => setState(() => _checklist = v),
          ),
          SliderControl(
            label: 'maxValues',
            value: _maxValues,
            min: 10,
            max: 2000,
            divisions: 199,
            onChanged: (v) => setState(() => _maxValues = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Filters from code',
        children: [
          ActionsControl(
            actions: {
              'Engineering only': () => data.onFilterChanged(
                const MzFilterChange(
                  MzColumnFilterInput(
                    columnId: 'department',
                    values: {'Engineering'},
                  ),
                ),
              ),
              'Clear all': () => data.filters = const {},
            },
          ),
        ],
      ),
      ControlSection(
        title: 'Cost',
        children: [
          const HintControl(
            'The count the dialog asks for as it opens (countsFor). '
            'Set the gallery to 50000 rows to measure it at size.',
          ),
          ActionsControl(actions: {'Count City values': _measure}),
          ReadoutControl(listenable: data, text: () => _timing),
        ],
      ),
      ControlSection(
        title: 'State',
        children: [ReadoutControl(listenable: data, text: _readout)],
      ),
    ],
  );
}
