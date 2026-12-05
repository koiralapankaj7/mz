import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The table as a sliver ([MzSliverTable]) in a [CustomScrollView] of the
/// page's own: a banner sliver above, content around it, the table's
/// header, footer, horizontal scrolling, selection and keyboard, and the
/// rows' looks per row.
class FramePage extends StatefulWidget {
  const FramePage({super.key});

  @override
  State<FramePage> createState() => _FramePageState();
}

class _FramePageState extends State<FramePage> with EmployeeTableData {
  static const _bannerHeight = 64.0;
  static const _tallHeight = 64.0;

  final _scroll = ScrollController();
  final _hovered = ValueNotifier<Object?>(null);

  bool _banner = true;
  bool _pinnedSections = true;
  bool _subtotals = true;
  bool _customHeader = false;
  bool _footerRow = true;
  bool _rowNavigation = true;
  bool _inPageScroll = false;
  bool _highlightManagers = true;
  bool _disableInactive = true;
  bool _tallLeads = false;
  bool _tintRemote = false;
  bool _selectTopRated = false;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(pin: MzColumnPin.leading),
    columns.department(),
    columns.role(),
    columns.level(),
    columns.city(),
    columns.country(),
    columns.startDate(),
    columns.salary(),
    columns.rating(),
    columns.utilization(),
    columns.active(),
  ];

  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      IndexTableData<Employee>(
        keyOf: (e) => '${e.id}',
        copy: (e) => e.copy(),
        columns: buildColumns(columns),
        items: items,
        groupBy: const ['department'],
        groupFooters: true,
      );

  @override
  void dispose() {
    _scroll.dispose();
    _hovered.dispose();
    super.dispose();
  }

  bool _isLead(Employee e) =>
      e.level == Level.lead || e.level == Level.principal;

  String _total(MzColumn column, Iterable<Employee> items) {
    final list = items.toList();
    if (list.isEmpty) return '';
    double avg(num Function(Employee e) of) =>
        list.fold<double>(0, (sum, e) => sum + of(e)) / list.length;
    return switch (column.id) {
      'name' => '${list.length} people',
      'salary' => _money(list.fold(0, (sum, e) => sum + e.salary)),
      'rating' => 'avg ${avg((e) => e.rating).toStringAsFixed(1)}',
      'utilization' => 'avg ${(avg((e) => e.utilization) * 100).round()} %',
      'active' => '${list.where((e) => e.active).length} active',
      _ => '',
    };
  }

  static String _money(double value) => value
      .round()
      .toString()
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

  /// The data row at [index] of the rows' delegate, or null for another
  /// kind of row.
  Employee? _employeeAt(int index) => itemAt(index);

  /// Per-row looks (`MzTableStyle.row`): managers highlighted, inactive
  /// people disabled, remote workers tinted.
  MzRowStyle? _span(int index, MzTableColors colors) {
    final e = _employeeAt(index);
    if (e == null) return null;
    final highlighted = _highlightManagers && e.managerId == null;
    final enabled = !_disableInactive || e.active;
    final tinted = _tintRemote && e.remote;
    if (!highlighted && enabled && !tinted) return null;
    return MzRowStyle(
      highlighted: highlighted,
      enabled: enabled,
      decoration: WidgetStatePropertyAll(
        tinted ? MzRowDecoration(color: colors.surfaceVariant) : null,
      ),
    );
  }

  /// The selection the table shows: the app's, plus every 5-star row
  /// while that switch is on (the selection is the app's to give).
  MzSelectedRows get _shownSelection {
    final selected = data.selected;
    if (!_selectTopRated) return selected;
    final topRated = {
      for (final e in data.shown)
        if (e.rating == 5) data.keyOf(e),
    };
    return selected.all
        ? MzSelectedRows.allExcept(selected.keys.difference(topRated))
        : MzSelectedRows({...selected.keys, ...topRated});
  }

  /// A department's subtotal (`MzTableGrouping.footerBuilder`).
  Widget? _subtotal(BuildContext context, int index, MzTableGroup? group) {
    if (group == null) return null;
    if (!_subtotals) return const SizedBox.shrink();
    final members = [
      for (final e in data.shown)
        if (e.department == group.value) e,
    ];
    final colors = MzTableTokens.of(context).colors;
    final style = TextStyle(fontWeight: FontWeight.w600, color: colors.primary);
    return MzTableRow.cells(
      plan: MzSliverTable.planOf(context),
      semanticsLabel: '${group.value} subtotal',
      decoration: MzRowDecoration(color: colors.surfaceVariant),
      cellText: (column) => column.id == 'department'
          ? '${group.value} subtotal'
          : _total(column, members),
      cellFormat: (_) => MzCellStyle.from(
        textStyle: style,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
    );
  }

  MzTableHeader get _header => _customHeader
      ? MzTableHeader(
          height: 44,
          cellBuilder: (context, column) => Row(
            children: [
              Icon(
                Icons.label_outline,
                size: 14,
                color: MzTableTokens.of(context).colors.primary,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  column.label.toUpperCase(),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ],
          ),
        )
      : const MzTableHeader();

  MzTableFooter? get _footer => _footerRow
      ? MzTableFooter(
          height: 36,
          cellBuilder: (context, column) {
            final text = _total(column, data.shown);
            if (text.isEmpty) return null;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  text,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            );
          },
        )
      : null;

  Widget _table(MzTableColors colors) => MzSliverTable(
    delegate: data.rows,
    columns: data.columns,
    controller: controller,
    header: _header,
    footer: _footer,
    sorting: data.sorting,
    columnResizing: columnResizing,
    navigation: _rowNavigation ? const MzTableNavigation.rows() : null,
    selection: MzTableSelection.rows(
      selected: _shownSelection,
      onChanged: (change) => data.selected = change.applyTo(_shownSelection),
    ),
    grouping: MzTableGrouping(
      groupedColumns: data.groupBy,
      onExpansionChanged: data.onExpansionChanged,
      pinned: _pinnedSections,
      footerBuilder: _subtotal,
    ),
    style: MzTableStyle(row: (index) => _span(index, colors)),
    itemExtentBuilder: _tallLeads
        ? (index) => switch (_employeeAt(index)) {
            final e? when _isLead(e) => _tallHeight,
            _ => null,
          }
        : null,
    gestures: MzTableGestures(
      onCellHover: (cell) => _hovered.value = cell?.column,
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final theme = Theme.of(context);
    final table = CustomScrollView(
      controller: _scroll,
      slivers: [
        if (_inPageScroll)
          SliverPadding(
            padding: const EdgeInsets.all(12),
            sliver: SliverToBoxAdapter(
              child: Text(
                'Content above the table, in the same scroll view.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ),
        if (_banner)
          SliverToBoxAdapter(
            child: Container(
              height: _bannerHeight,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: AlignmentDirectional.centerStart,
              color: colors.primary,
              child: Text(
                'A SliverToBoxAdapter banner above the table sliver: '
                '${data.shown.length} employees. It scrolls away with the '
                'rows; the header stays pinned under it.',
                style: TextStyle(color: colors.onPrimary),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        _table(colors),
        if (_inPageScroll)
          SliverPadding(
            padding: const EdgeInsets.all(12),
            sliver: SliverToBoxAdapter(
              child: SizedBox(
                height: 400,
                child: Text(
                  'Content below the table: the table sliver takes its rows '
                  'and the page scrolls on past them.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ),
          ),
      ],
    );
    return GalleryPage(
      title: 'Custom body (MzSliverTable)',
      description:
          'MzSliverTable is the table as a sliver in a CustomScrollView of '
          "the app's own: here a banner sliver above it (and, switched on, "
          'content above and below in the same scroll view). It keeps the '
          'table chrome: the header pinned under the banner, the footer, '
          'horizontal scroll, resizing, selection, keyboard and theme. '
          'Departments are group rows that stick (MzTableGrouping.pinned) '
          'with a subtotal footer each (MzTableGrouping.footerBuilder + '
          'MzTableRow.cells). Per-row looks come from MzTableStyle.row '
          '(MzRowStyle: highlighted, enabled, decoration) and heights '
          'from itemExtentBuilder. Click a header to sort, scroll sideways '
          '(Name stays pinned), click a row then use Arrow Up / Down, Page '
          'Up / Down: the table scrolls the page to the focused row.',
      table: table,
      controls: [
        ControlSection(
          title: 'Slivers',
          children: [
            SwitchControl(
              label: 'Banner sliver',
              help: 'SliverToBoxAdapter before the table sliver',
              value: _banner,
              onChanged: (v) => setState(() => _banner = v),
            ),
            SwitchControl(
              label: 'Scrolled-past department rows',
              help: 'MzTableGrouping.pinned',
              value: _pinnedSections,
              onChanged: (v) => setState(() => _pinnedSections = v),
            ),
            SwitchControl(
              label: 'Subtotal rows',
              help: 'MzTableGrouping.footerBuilder: MzTableRow.cells',
              value: _subtotals,
              onChanged: (v) => setState(() => _subtotals = v),
            ),
            SwitchControl(
              label: 'Content around the table',
              help: 'more slivers before and after MzSliverTable',
              value: _inPageScroll,
              onChanged: (v) => setState(() => _inPageScroll = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Per-row looks',
          children: [
            SwitchControl(
              label: 'Highlight managers',
              help: 'MzRowStyle.highlighted',
              value: _highlightManagers,
              onChanged: (v) => setState(() => _highlightManagers = v),
            ),
            SwitchControl(
              label: 'Disable inactive people',
              help: 'MzRowStyle.enabled',
              value: _disableInactive,
              onChanged: (v) => setState(() => _disableInactive = v),
            ),
            SwitchControl(
              label: 'Tall rows for leads',
              help: 'itemExtentBuilder: 64',
              value: _tallLeads,
              onChanged: (v) => setState(() => _tallLeads = v),
            ),
            SwitchControl(
              label: 'Tint remote workers',
              help: 'MzRowStyle.decoration',
              value: _tintRemote,
              onChanged: (v) => setState(() => _tintRemote = v),
            ),
            SwitchControl(
              label: 'Select 5-star rows',
              help: 'the app adds them to MzTableSelection.rows(selected:)',
              value: _selectTopRated,
              onChanged: (v) => setState(() => _selectTopRated = v),
            ),
            ReadoutControl(
              listenable: _hovered,
              text: () => 'onCellHover: ${_hovered.value ?? '-'}',
            ),
          ],
        ),
        ControlSection(
          title: 'Table parts',
          children: [
            SwitchControl(
              label: 'Custom header',
              help: 'header: MzTableHeader(cellBuilder:, height:)',
              value: _customHeader,
              onChanged: (v) => setState(() => _customHeader = v),
            ),
            SwitchControl(
              label: 'Footer row with totals',
              help: 'footer: MzTableFooter(cellBuilder:, height:)',
              value: _footerRow,
              onChanged: (v) => setState(() => _footerRow = v),
            ),
            SwitchControl(
              label: 'Keyboard row navigation',
              help: 'navigation: MzTableNavigation.rows()',
              value: _rowNavigation,
              onChanged: (v) => setState(() => _rowNavigation = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Controller',
          children: [
            ActionsControl(
              actions: {
                'Reveal last row': () =>
                    controller.revealCell(data.rows.rowCount - 1, 'name'),
                'Reveal first row': () => controller.revealCell(0, 'name'),
                'Clear sort': () => data.sortKeys = const [],
                'Clear selection': () => data.selected = MzSelectedRows.none,
              },
            ),
            ReadoutControl(
              listenable: data,
              text: () {
                final shown = _shownSelection;
                final selectedCount = data.shown
                    .where((e) => shown.contains(data.keyOf(e)))
                    .length;
                final keys = [
                  for (final k in data.sortKeys)
                    '${k.columnId} ${k.order.name}',
                ];
                return 'selected rows: $selectedCount\n'
                    'sort keys: ${keys.join(', ')}';
              },
            ),
          ],
        ),
      ],
    );
  }
}
