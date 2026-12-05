import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Header builders, the header cell parts (a label of the page's, a
/// wrapper, a sort icon, an arrangement) and the sort indicator's
/// position, label styles, header theme and an external sort source.
class HeaderHooksPage extends StatefulWidget {
  const HeaderHooksPage({super.key});

  @override
  State<HeaderHooksPage> createState() => _HeaderHooksPageState();
}

class _HeaderHooksPageState extends State<HeaderHooksPage>
    with EmployeeTableData {
  static const _icons = <Object, IconData>{
    'name': Icons.badge_outlined,
    'department': Icons.apartment,
    'start': Icons.event,
    'salary': Icons.payments_outlined,
    'rating': Icons.star_outline,
  };

  final _log = EventLog();

  /// A sort the page owns (a server's, say) that the header shows while
  /// it is on, instead of the rows'.
  List<MzSortKey> _pageSort = const [];

  bool _iconLabels = true;
  bool _groupBuilder = true;
  bool _wrapper = true;
  bool _sortIcon = false;
  bool _parts = false;
  MzSortIconPosition _sortPosition = MzSortIconPosition.end;
  bool _external = false;
  bool _labelStyles = true;
  bool _headerDecoration = false;
  double _headerHeight = 48;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.department(),
    columns.level(),
    columns.startDate(),
    MzColumnGroup(
      id: 'pay',
      label: 'Pay',
      children: [columns.salary(), columns.bonus()],
    ),
    columns.rating(),
    columns.active(),
  ];

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  /// A label of the page's (`MzHeaderCellParts.copyWith(label:)`): an
  /// icon before the table's label, which keeps its styles by state; the
  /// icon follows the column's filter, as a `DataColumn.label` the app
  /// builds follows its own state.
  Widget _iconLabel(BuildContext context, MzHeaderCellParts parts) {
    final icon = _icons[parts.column.id];
    if (icon == null) return parts.label;
    final colors = MzTableTokens.of(context).colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 26) return parts.label;
        return Row(
          children: [
            Icon(
              icon,
              size: 16,
              color: parts.filtered ? colors.warning : colors.primary,
            ),
            const SizedBox(width: 6),
            Flexible(child: parts.label),
          ],
        );
      },
    );
  }

  /// The page's sort indicator (`MzHeaderCellParts.copyWith(sortIcon:)`).
  Widget _sortIconOf(BuildContext context, MzSortOrder order) => Icon(
    order == MzSortOrder.ascending
        ? Icons.arrow_circle_up
        : Icons.arrow_circle_down,
    size: 18,
    color: MzTableTokens.of(context).colors.success,
  );

  /// A wrapper around each cell: a Tooltip and Semantics.
  Widget _wrap(MzColumn column, Widget child) => Semantics(
    hint: 'Column ${column.label}',
    child: Tooltip(
      message: 'header cell wrapper: ${column.id}',
      waitDuration: const Duration(milliseconds: 600),
      child: child,
    ),
  );

  /// Every header cell from its parts (MzTableHeader.partsBuilder): the
  /// switched-on hooks change a part (copyWith), arrange the parts and
  /// wrap the cell. A tap on the cell still sorts; the keys and screen
  /// readers still reach it.
  Widget _cell(BuildContext context, MzHeaderCellParts parts) {
    var cell = parts;
    if (_iconLabels) cell = cell.copyWith(label: _iconLabel(context, cell));
    if ((_sortIcon, cell.sortOrder) case (true, final order?)) {
      cell = cell.copyWith(sortIcon: _sortIconOf(context, order));
    }
    final arranged = _parts ? _arrange(context, cell) : cell.arrange();
    return _wrapper ? _wrap(cell.column, arranged) : arranged;
  }

  bool get _usesParts => _iconLabels || _wrapper || _sortIcon || _parts;

  static String _keys(List<MzSortKey> keys) => keys.isEmpty
      ? '-'
      : [for (final k in keys) '${k.columnId} ${k.order.name}'].join(', ');

  /// The header's sort: the rows', or the page's with the external sort
  /// on (a tap then changes the page's sort, and the rows keep theirs).
  MzTableSorting get _sorting => _external
      ? MzTableSorting(
          sortKeys: _pageSort,
          onSort: (change) {
            setState(() => _pageSort = change.keys);
            _log.add('page sort: ${_keys(_pageSort)}');
          },
        )
      : data.sorting;

  /// Rearranges the header parts: the filter marker and a sort badge
  /// (arrow and sort index) before the label, and the menu button always
  /// shown. Gestures, focus and handles stay.
  Widget _arrange(BuildContext context, MzHeaderCellParts parts) {
    final colors = MzTableTokens.of(context).colors;
    final order = parts.sortOrder;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Padding(
      padding: parts.padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          var remaining = constraints.maxWidth;
          final orderWidth = 22 * scale + 6;
          final showOrder = order != null && remaining >= orderWidth;
          if (showOrder) remaining -= orderWidth;
          final showFilter = parts.filterIcon != null && remaining >= 24;
          if (showFilter) remaining -= 24;
          final showMenu = parts.menuButton != null && remaining >= 28;
          return Row(
            children: [
              if (showFilter)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 4),
                  child: parts.filterIcon,
                ),
              if (showOrder)
                Container(
                  margin: const EdgeInsetsDirectional.only(end: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${order == MzSortOrder.ascending ? '↑' : '↓'}'
                    '${parts.sortIndex ?? ''}',
                    style: TextStyle(fontSize: 11, color: colors.primary),
                  ),
                ),
              Expanded(
                child: Align(alignment: parts.alignment, child: parts.label),
              ),
              if (showMenu) ?parts.menuButton,
            ],
          );
        },
      ),
    );
  }

  MzTableThemeData _style(MzTableColors colors) => MzTableThemeData(
    headerTheme: MzTableRowThemeData(
      height: _headerHeight,
      decoration: _headerDecoration
          ? MzRowDecoration(
              color: colors.surfaceVariant,
              border: Border(
                bottom: BorderSide(color: colors.primary, width: 2),
              ),
            )
          : null,
    ),
    headerCellTheme: MzTableHeaderCellThemeData(
      sortIconPosition: _sortPosition,
      labelStyle: _labelStyles
          ? MzHeaderLabelStyle(
              sorted: TextStyle(
                color: colors.primary,
                fontWeight: FontWeight.w700,
              ),
              filtered: TextStyle(
                color: colors.warning,
                fontStyle: FontStyle.italic,
              ),
              hovered: const TextStyle(decoration: TextDecoration.underline),
              focused: TextStyle(color: colors.focus),
            )
          : null,
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Header customization',
    description:
        'Hooks into the header (MzTableHeader): groupCellBuilder draws '
        'the Pay band, and partsBuilder builds every header cell from its '
        'parts (MzHeaderCellParts: label, sort indicator, filter marker, '
        'menu button and the sort and filter they show). A copy of the '
        'parts with one changed (copyWith) puts an icon before some labels '
        '(tinted while the column is filtered) or swaps the sort arrow; '
        'the page wraps each cell (a Tooltip and Semantics: hover a '
        'header) or arranges the parts its own way. '
        'MzTableHeaderCellThemeData.sortIconPosition moves the arrow to the '
        'cell end, right after the label or to the start. '
        'labelStyle styles labels by state: click a header to sort '
        '(sorted), filter Rating (filtered), hover (hovered), or click a '
        'cell and press Up onto the header (focused; Enter sorts, the menu '
        'key or Shift+F10 opens its menu). The header always shows the '
        'sort it is given (MzTableSorting.sortKeys): with the external sort '
        'source on it is a sort the page keeps apart from the rows; header '
        'taps then change that one and the rows keep theirs, as a '
        'server-sorted app would.',
    table: MzTableTheme.merge(
      data: _style(MzTableTokens.of(context).colors),
      child: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        navigation: const MzTableNavigation.cells(),
        sorting: _sorting,
        filtering: data.filtering(filterRow: false),
        columnMenu: const MzColumnMenu(filterDialog: true, columnChooser: true),
        header: MzTableHeader(
          partsBuilder: _usesParts ? _cell : null,
          groupCellBuilder: _groupBuilder
              ? (context, group) => Center(
                  child: Text(
                    '${group.label} · ${group.children.length} columns',
                    style: TextStyle(
                      color: MzTableTokens.of(context).colors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              : null,
        ),
      ),
    ),
    below: EventLogView(log: _log, height: 70),
    controls: [
      ControlSection(
        title: 'Builders',
        children: [
          SwitchControl(
            label: 'Icon labels',
            help:
                'partsBuilder: parts.copyWith(label: ...), an icon before '
                'the label, tinted while filtered',
            value: _iconLabels,
            onChanged: (v) => setState(() => _iconLabels = v),
          ),
          SwitchControl(
            label: 'Group band builder',
            help: 'MzTableHeader.groupCellBuilder',
            value: _groupBuilder,
            onChanged: (v) => setState(() => _groupBuilder = v),
          ),
          SwitchControl(
            label: 'Header cell wrapper',
            help: 'partsBuilder: Tooltip + Semantics around parts.arrange()',
            value: _wrapper,
            onChanged: (v) => setState(() => _wrapper = v),
          ),
          SwitchControl(
            label: 'Custom sort icon',
            help: 'partsBuilder: parts.copyWith(sortIcon: ...)',
            value: _sortIcon,
            onChanged: (v) => setState(() => _sortIcon = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Header parts',
        children: [
          ChoiceControl<MzSortIconPosition>(
            label: 'Sort icon position',
            help: 'MzTableHeaderCellThemeData.sortIconPosition (or per column)',
            value: _sortPosition,
            options: const {
              MzSortIconPosition.end: 'End of cell',
              MzSortIconPosition.afterLabel: 'After the label',
              MzSortIconPosition.start: 'Start of cell',
            },
            onChanged: (v) => setState(() => _sortPosition = v),
          ),
          SwitchControl(
            label: 'Parts builder',
            help:
                'partsBuilder: filter and sort badge first, menu button '
                'always shown',
            value: _parts,
            onChanged: (v) => setState(() => _parts = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Header theme (page style)',
        children: [
          SwitchControl(
            label: 'Label styles by state',
            help: 'MzTableHeaderCellThemeData.labelStyle',
            value: _labelStyles,
            onChanged: (v) => setState(() => _labelStyles = v),
          ),
          SwitchControl(
            label: 'Header decoration',
            help: 'headerTheme.decoration (tokens)',
            value: _headerDecoration,
            onChanged: (v) => setState(() => _headerDecoration = v),
          ),
          SliderControl(
            label: 'headerTheme.height',
            value: _headerHeight,
            min: 32,
            max: 72,
            divisions: 10,
            onChanged: (v) => setState(() => _headerHeight = v),
          ),
          ActionsControl(
            actions: {
              'Filter rating >= 4': () => data.onFilterChanged(
                const MzFilterChange(
                  MzColumnFilterInput(columnId: 'rating', text: '>=4'),
                ),
              ),
              'Clear filter': () => data.onFilterChanged(
                const MzFilterChange(MzColumnFilterInput(columnId: 'rating')),
              ),
            },
          ),
          const HintControl(
            'Keyboard: click a cell and press Up onto the header; the '
            'arrows walk its cells, Enter sorts the focused column (Shift '
            'adds it), the menu key or Shift+F10 opens its column menu.',
          ),
        ],
      ),
      ControlSection(
        title: 'External sort source',
        children: [
          SwitchControl(
            label: 'Header shows page sort',
            help: 'MzTableSorting(sortKeys: page sort, onSort: ...)',
            value: _external,
            onChanged: (v) => setState(() => _external = v),
          ),
          ActionsControl(
            actions: {
              'Salary desc': () => setState(
                () => _pageSort = const [
                  MzSortKey('salary', MzSortOrder.descending),
                ],
              ),
              'Department, Name': () => setState(
                () => _pageSort = const [
                  MzSortKey('department'),
                  MzSortKey('name'),
                ],
              ),
              'Clear page sort': () => setState(() => _pageSort = const []),
            },
          ),
          ReadoutControl(
            listenable: data,
            text: () =>
                'page sort: ${_keys(_pageSort)}\n'
                'data.sortKeys: ${_keys(data.sortKeys)}',
          ),
        ],
      ),
    ],
  );
}
