import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The direction the page's table runs in.
enum _Direction { app, ltr, rtl }

/// What kind of expandable rows show their toggle icon.
enum _Rows { groups, detail, tree }

/// A table under its own Directionality: pins, scrolled-past columns, resize
/// handles, reorder, the filter row, the selection column and the
/// group / detail / tree toggles all mirror in right-to-left.
class RtlPage extends StatefulWidget {
  const RtlPage({super.key});

  @override
  State<RtlPage> createState() => _RtlPageState();
}

class _RtlPageState extends State<RtlPage> with EmployeeTableData {
  late final IndexTableData<Employee> _tree;
  late final Listenable _dataChanges;
  final _horizontal = ScrollController();
  String _searchQuery = '';
  _Direction _direction = _Direction.rtl;
  _Rows _rows = _Rows.groups;
  bool _filterRow = true;
  bool _rowNavigation = true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(pin: MzColumnPin.leading),
    columns.column(
      MzColumn(
        id: 'name',
        title: 'Name (scrolled-past)',
        width: columns.width('name', 180),
        pin: MzColumnPin.leadingWhenScrolledPast,
      ),
      text: (e) => e.name,
    ),
    columns.department(),
    columns.role(),
    columns.level(),
    columns.city(),
    columns.country(),
    columns.startDate(),
    columns.salary(),
    columns.column(
      MzColumn(
        id: 'rating',
        title: 'Rating',
        width: columns.width('rating', 110),
        pin: MzColumnPin.trailing,
        cellStyle: MzCellStyle.from(
          textStyle: TextStyle(color: columns.colors.warning),
        ),
      ),
      value: (e) => e.rating,
      text: (e) => '★' * e.rating,
    ),
    columns.active(),
  ];

  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      super.createData(items)..groupBy = const ['department'];

  /// The same employees as a tree under their managers.
  @override
  void didCreateData() {
    _tree = IndexTableData<Employee>(
      keyOf: (e) => '${e.id}',
      parentKeyOf: (e) => e.managerId == null ? null : '${e.managerId}',
      copy: (e) => e.copy(),
      columns: data.columns,
      items: data.items,
    );
    _dataChanges = Listenable.merge([data, _tree]);
  }

  /// The data the table shows: the tree's in tree mode.
  IndexTableData<Employee> get _shown => _rows == _Rows.tree ? _tree : data;

  /// The columns' cells read the rows the table shows: the tree's in tree
  /// mode.
  @override
  Employee? itemAt(int row) => _shown.itemAt(row);

  @override
  void dispose() {
    _tree.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  void _setRows(_Rows value) {
    setState(() => _rows = value);
    data.groupBy = value == _Rows.groups ? const ['department'] : const [];
    _shown.search = _searchQuery;
  }

  TextDirection _resolve(BuildContext context) => switch (_direction) {
    _Direction.app => Directionality.of(context),
    _Direction.ltr => TextDirection.ltr,
    _Direction.rtl => TextDirection.rtl,
  };

  MzRowDetails get _detail => MzRowDetails(
    expanded: data.openDetails,
    onExpansionChanged: data.onDetailsChanged,
    builder: (context, index) => switch (data.itemAt(index)) {
      null => const SizedBox.shrink(),
      final e => Container(
        height: 72,
        padding: const EdgeInsetsDirectional.fromSTEB(48, 8, 16, 8),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            '${e.name} · ${e.role}, ${e.city}\n${e.bio}',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    },
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _dataChanges,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final direction = _resolve(context);
    final rtl = direction == TextDirection.rtl;
    final tree = _rows == _Rows.tree;
    final table = MzTableTheme.merge(
      data: const MzTableThemeData(scrollbars: MzTableScrollbars()),
      child: MzTable(
        delegate: _shown.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        horizontalDetails: ScrollableDetails.horizontal(
          controller: _horizontal,
        ),
        sorting: _shown.sorting,
        filtering: _shown.filtering(filterRow: _filterRow),
        grouping: data.grouping(),
        tree: tree
            ? MzTableTree(
                column: 'name',
                onExpansionChanged: _tree.onExpansionChanged,
              )
            : null,
        rowDetails: _rows == _Rows.detail ? _detail : null,
        columnMenu: const MzColumnMenu(filterDialog: true, columnChooser: true),
        columnReordering: columnReordering(),
        columnResizing: columnResizing,
        selection: _shown.rowSelection(
          checkboxColumn: const MzCheckboxColumn(),
        ),
        navigation: _rowNavigation ? const MzTableNavigation.rows() : null,
      ),
    );
    return GalleryPage(
      title: 'Right-to-left',
      description:
          'This table sits under its own Directionality (independent of the '
          'global direction toggle in the app bar). In right-to-left the '
          'whole row mirrors: leading pins (Select, ID) stick to the right '
          'edge and trailing pins (Rating) to the left, the scrolled-past Name '
          'column sticks on the right, the body scrolls the other way, '
          'resize handles move to each header’s left edge (drag left to '
          'widen), drop indicators and the reorder drag follow, filter row '
          'inputs and text align right, and group / detail / tree chevrons '
          'point left when collapsed. Switch the direction and compare.',
      above: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Directionality(
          textDirection: direction,
          child: TextField(
            textAlignVertical: TextAlignVertical.center,
            onChanged: (v) {
              _searchQuery = v;
              _shown.search = v;
            },
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search, size: 18),
              hintText: 'Search',
            ),
          ),
        ),
      ),
      table: Directionality(textDirection: direction, child: table),
      controls: [
        ControlSection(
          title: 'Direction',
          children: [
            ChoiceControl<_Direction>(
              label: 'Table direction',
              help: 'Directionality(textDirection:) around MzTable',
              value: _direction,
              options: const {
                _Direction.app: 'Follow the app toggle',
                _Direction.ltr: 'Left to right',
                _Direction.rtl: 'Right to left',
              },
              onChanged: (v) => setState(() => _direction = v),
            ),
            HintControl(
              rtl
                  ? 'Now right-to-left: drag a header’s LEFT edge to the '
                        'left to widen it; Arrow Left moves to the next '
                        'cell in reading order.'
                  : 'Now left-to-right: drag a header’s right edge to the '
                        'right to widen it.',
            ),
          ],
        ),
        ControlSection(
          title: 'Expandable rows',
          children: [
            ChoiceControl<_Rows>(
              label: 'Toggle icons',
              help: 'MzTable.grouping / detail / tree (MzTableTree)',
              value: _rows,
              options: const {
                _Rows.groups: 'Group rows (by department)',
                _Rows.detail: 'Detail panels',
                _Rows.tree: 'Org chart tree',
              },
              onChanged: _setRows,
            ),
          ],
        ),
        ControlSection(
          title: 'Features that mirror',
          children: [
            SwitchControl(
              label: 'Filter row',
              help: 'MzTableFiltering(filterRow:)',
              value: _filterRow,
              onChanged: (v) => setState(() => _filterRow = v),
            ),
            SwitchControl(
              label: 'Keyboard row navigation',
              help: 'MzTable.navigation: MzTableNavigation.rows()',
              value: _rowNavigation,
              onChanged: (v) => setState(() => _rowNavigation = v),
            ),
            const HintControl(
              'Pins: the selection column and ID use '
              'MzColumnPin.leading, Name leadingWhenScrolledPast, Rating '
              'trailing. Drag a header '
              'sideways to reorder within its section '
              '(MzColumnReorderBehavior.sameSection).',
            ),
            ActionsControl(
              actions: {
                'Scroll to end': () =>
                    _horizontal.jumpTo(_horizontal.position.maxScrollExtent),
                'Scroll to start': () => _horizontal.jumpTo(0),
                'Expand all trees': () => _tree.setAllExpanded(expanded: true),
              },
            ),
            ReadoutControl(
              listenable: _dataChanges,
              text: () {
                final order = [for (final c in data.shownColumns) c.id];
                final picked = _shown.selected;
                final selected = picked.all
                    ? 'all except ${picked.keys.length}'
                    : '${picked.keys.length}';
                return 'direction: ${direction.name}\n'
                    'order: ${order.join(', ')}\n'
                    'selected rows: $selected';
              },
            ),
          ],
        ),
      ],
    );
  }
}
