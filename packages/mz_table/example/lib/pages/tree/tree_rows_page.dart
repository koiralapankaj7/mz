import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Tree rows: an org chart (an [IndexTableData] with each employee under its
/// manager) gives each row an [MzTreeNode] (depth, children, expanded)
/// through `MzTableDelegate.treeAt`.
class TreeRowsPage extends StatefulWidget {
  const TreeRowsPage({super.key});

  @override
  State<TreeRowsPage> createState() => _TreeRowsPageState();
}

class _TreeRowsPageState extends State<TreeRowsPage> with EmployeeTableData {
  static const _first = '';

  final _log = EventLog();
  Object _treeColumn = _first;
  bool _filterRow = true;
  bool _rowNavigation = true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.name(),
    columns.role(),
    columns.department(),
    columns.level(),
    columns.city(),
    columns.salary(aggregate: null),
    columns.id(),
  ];

  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      IndexTableData<Employee>(
        keyOf: (e) => '${e.id}',
        parentKeyOf: (e) => e.managerId == null ? null : '${e.managerId}',
        copy: (e) => e.copy(),
        columns: buildColumns(columns),
        items: items,
      );

  Object? _focusLogged;

  /// Logs each new focused row the user moves to
  /// (`MzTableNavigation.onCursorChanged`, by key).
  void _logFocus(MzCursorChange event) {
    if (event.rowKey == _focusLogged) return;
    _focusLogged = event.rowKey;
    final rows = data.rows;
    final index = rows.indexOfRowKey(event.rowKey ?? '');
    _log.add(
      'cursor.focusRow = ${event.rowKey}'
      '${index == null ? '' : ' (${_describe(rows.treeAt(index))})'}',
    );
  }

  /// A row's place in the tree, as the delegate gives it.
  static String _describe(MzTreeNode? node) => switch (node) {
    null => 'not a tree row',
    MzTreeNode(:final depth, hasChildren: false) => 'depth $depth',
    MzTreeNode(:final depth, :final expanded) =>
      'depth $depth, ${expanded ? 'open' : 'closed'}',
  };

  void _toggle(Object key, {bool? expanded}) => data.onExpansionChanged(
    MzExpansionChange(key, expanded: expanded ?? !data.isExpanded(key)),
  );

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  String _readout() {
    final rows = data.rows;
    var roots = 0;
    var open = 0;
    for (var i = 0; i < rows.rowCount; i++) {
      final node = rows.treeAt(i);
      if (node == null) continue;
      if (node.depth == 0) roots++;
      if (node.expanded) open++;
    }
    final sort = [
      for (final key in data.sortKeys) '${key.columnId} ${key.order.name}',
    ];
    return [
      'rows shown: ${rows.rowCount} (roots: $roots, expanded: $open)',
      'sort.keys: ${sort.isEmpty ? 'none' : sort.join(', ')}',
      'filters active: ${data.filters.isNotEmpty}',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final leaves = data.leaves;
    return GalleryPage(
      title: 'Tree rows',
      description:
          'A delegate can return tree rows: MzTableDelegate.treeAt(index) '
          'gives each row an MzTreeNode (depth, hasChildren, expanded); '
          'tree: MzTableTree(column:) indents that column and paints the '
          'expand marker. Click a manager’s marker to show its reports (the '
          'table reports MzTableTree.onExpansionChanged; the page opens the '
          'branch). With MzTableNavigation.rows(), click a row and use '
          'Arrow Up / Down to move, Arrow Right / Left to expand / collapse. '
          'Click a header to sort: siblings sort within their manager. Type '
          'in the filter row: matching reports stay visible under their '
          'manager (IndexTableData in lib/data, over mz_collection).',
      table: MzTable(
        delegate: data.rows,
        columns: data.columns,
        controller: controller,
        tree: MzTableTree(
          column: _treeColumn == _first ? null : _treeColumn,
          onExpansionChanged: (change) {
            _log.add('onExpansionChanged $change');
            data.onExpansionChanged(change);
          },
        ),
        sorting: data.sorting,
        filtering: data.filtering(filterRow: _filterRow),
        navigation: _rowNavigation
            ? MzTableNavigation.rows(onCursorChanged: _logFocus)
            : null,
        gestures: MzTableGestures(
          onRowTap: (tap) => _log.add(
            'onRowTap ${data.itemAt(tap.index)?.name} (row ${tap.index})',
          ),
        ),
      ),
      below: EventLogView(log: _log),
      controls: [
        ControlSection(
          title: 'Tree',
          children: [
            ChoiceControl<Object>(
              label: 'Tree column',
              help: 'MzTableTree.column (null: first visible column)',
              value: _treeColumn,
              options: {
                _first: 'null (first visible)',
                for (final column in leaves) column.id: column.label,
              },
              onChanged: (v) => setState(() => _treeColumn = v),
            ),
            ActionsControl(
              actions: {
                'Expand all': () => data.setAllExpanded(expanded: true),
                'Collapse all': () => data.setAllExpanded(expanded: false),
              },
            ),
            ActionsControl(
              actions: {
                'Expand manager 1': () => _toggle(1, expanded: true),
                'Toggle manager 9': () => _toggle(9),
              },
            ),
            const HintControl(
              'IndexTableData.onExpansionChanged on the page; the table '
              'reports marker taps and arrow keys to '
              'MzTableTree.onExpansionChanged.',
            ),
          ],
        ),
        ControlSection(
          title: 'Sort and filter',
          children: [
            ActionsControl(
              actions: {
                'Sort by name': () => data.sortKeys = const [MzSortKey('name')],
                'Sort by salary': () =>
                    data.sortKeys = const [MzSortKey('salary')],
                'Clear sort': () => data.sortKeys = const [],
              },
            ),
            SwitchControl(
              label: 'Filter row',
              help: 'MzTableFiltering(filterRow:) (matches keep ancestors)',
              value: _filterRow,
              onChanged: (v) => setState(() => _filterRow = v),
            ),
            ActionsControl(
              actions: {
                'Filter role "Developer"': () => data.onFilterChanged(
                  const MzFilterChange(
                    MzColumnFilterInput(columnId: 'role', text: 'Developer'),
                  ),
                ),
                'Clear filters': () => data.filters = const {},
              },
            ),
          ],
        ),
        ControlSection(
          title: 'Keyboard',
          children: [
            SwitchControl(
              label: 'Row navigation',
              help: 'MzTableNavigation.rows() (arrows expand / collapse)',
              value: _rowNavigation,
              onChanged: (v) => setState(() => _rowNavigation = v),
            ),
            ReadoutControl(listenable: data, text: _readout),
          ],
        ),
      ],
    );
  }
}
