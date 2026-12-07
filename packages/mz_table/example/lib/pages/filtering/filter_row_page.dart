import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/pages/filtering/filter_text.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The filter row: one input per column under the header, of the kind the
/// page picks ([MzTableFiltering.inputFor]), plus the column menu's filter
/// dialog. The page filters its data (IndexTableData).
class FilterRowPage extends StatefulWidget {
  const FilterRowPage({super.key});

  @override
  State<FilterRowPage> createState() => _FilterRowPageState();
}

/// The Name column's box.
enum _NameBox { text, none }

class _FilterRowPageState extends State<FilterRowPage> with EmployeeTableData {
  bool _filterRow = true;
  double _maxValues = 200;
  _NameBox _nameBox = _NameBox.text;
  bool _customHeight = false;
  double _height = 44;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    // A text column: a text box.
    columns.email(),
    // A choice column: a set of its values.
    columns.department(),
    columns.city(),
    columns.country(),
    columns.startDate(),
    columns.salary(),
    columns.rating(),
    columns.projects(),
    columns.active(),
    columns.remote(),
    columns.bio(),
  ];

  /// The box of each column: the column's kind (number, date, set, yes /
  /// no, text), with the page's choice for Name and none for Bio.
  MzFilterInputKind _inputFor(MzColumn column) => switch (column.id) {
    'name' when _nameBox == _NameBox.none => MzFilterInputKind.none,
    'city' => MzFilterInputKind.set,
    'bio' => MzFilterInputKind.none,
    _ => column.filterKind ?? MzFilterInputKind.text,
  };

  /// The values a set box lists: the City box at most [_maxValues].
  List<Object?> _valuesFor(MzColumn column) {
    final values = data.valuesOf(column);
    return column.id == 'city'
        ? values.take(_maxValues.round()).toList()
        : values;
  }

  void _setSamples() => data.filters = const {
    'salary': MzColumnFilterInput(columnId: 'salary', text: '>=80000'),
    'active': MzColumnFilterInput(columnId: 'active', values: {true}),
    'department': MzColumnFilterInput(
      columnId: 'department',
      values: {'Engineering', 'Sales'},
    ),
  };

  String _kinds() => [
    'inputFor(column):',
    for (final column in data.leaves)
      '  ${column.id}: ${_inputFor(column).name}',
  ].join('\n');

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    return GalleryPage(
      title: 'Filter row',
      description:
          'MzTableFiltering(filterRow: true) puts one box per column under '
          'the header; inputFor picks each box. Try Name (text), Salary / '
          'Rating / Projects (number: >80000, <=2, !=0, 3..5), Start date '
          '(2024-01-01..2025-01-01, or the calendar button for a range '
          'picker), Department / City / Country (set checklists, values '
          'from valuesFor), Active / Remote (any / yes / no). Bio has no '
          'box. A typed box reports 250 ms after the last key (at once on '
          'Enter). The boxes only report what they hold '
          '(MzColumnFilterInput); the page filters its list in plain Dart. '
          'Each header menu also has a "Filter…" entry that opens the '
          'filter dialog.',
      table: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        filtering: MzTableFiltering(
          onChanged: data.onFilterChanged,
          filterRow: _filterRow,
          inputs: data.filters,
          inputFor: _inputFor,
          valuesFor: _valuesFor,
          height: _customHeight ? _height : null,
        ),
        columnMenu: const MzColumnMenu(filterDialog: true, columnChooser: true),
        navigation: const MzTableNavigation.cells(),
        emptyBuilder: (context) => const Center(child: Text('No row matches')),
      ),
      controls: [
        ControlSection(
          title: 'Filter row',
          children: [
            SwitchControl(
              label: 'Show filter row',
              help: 'MzTableFiltering.filterRow',
              value: _filterRow,
              onChanged: (v) => setState(() => _filterRow = v),
            ),
            SwitchControl(
              label: 'Custom row height',
              help: 'MzTableFiltering.height (default: the theme filter row)',
              value: _customHeight,
              onChanged: (v) => setState(() => _customHeight = v),
            ),
            if (_customHeight)
              SliderControl(
                label: 'height',
                value: _height,
                min: 32,
                max: 64,
                divisions: 16,
                onChanged: (v) => setState(() => _height = v),
              ),
          ],
        ),
        ControlSection(
          title: 'Boxes',
          children: [
            SliderControl(
              label: 'City values listed',
              value: _maxValues,
              min: 2,
              max: 200,
              divisions: 99,
              onChanged: (v) => setState(() => _maxValues = v),
            ),
            const HintControl(
              'MzTableFiltering.valuesFor gives each set box its values; '
              'here the City box lists at most that many.',
            ),
            ChoiceControl<_NameBox>(
              label: 'Name column box',
              help: 'MzTableFiltering.inputFor',
              value: _nameBox,
              options: const {
                _NameBox.text: 'MzFilterInputKind.text',
                _NameBox.none: 'MzFilterInputKind.none',
              },
              onChanged: (v) => setState(() => _nameBox = v),
            ),
            ReadoutControl(listenable: data, text: _kinds),
            const HintControl(
              'The column menu\'s "Filter…" entry opens the same box in a '
              'dialog (MzColumnMenu(filterDialog: true)).',
            ),
          ],
        ),
        ControlSection(
          title: 'Filters',
          children: [
            ActionsControl(
              actions: {
                'Set filters in code': _setSamples,
                'Clear filters': () => data.filters = const {},
              },
            ),
            ReadoutControl(
              listenable: data,
              text: () =>
                  '${FilterText.byColumn(data.filters)}\n'
                  'rows: ${data.shown.length} of ${data.items.length}',
            ),
          ],
        ),
      ],
    );
  }
}
