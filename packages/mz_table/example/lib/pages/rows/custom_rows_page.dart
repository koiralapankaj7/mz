import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// How the page decorates its groups ([MzTableGrouping.decoration]).
enum _GroupLook { plain, rail, card, tint }

/// Rows of every kind: a delegate of the page's adds custom rows (a banner,
/// review warnings, inactive people as one widget across the row) to the
/// rows' own, [MzTableGrouping.groupRowBuilder] redraws group rows,
/// [MzMergedCells] merges cells of some data rows, and
/// [MzTableGrouping.decoration] draws a rail or an inset card around each
/// group.
class CustomRowsPage extends StatefulWidget {
  const CustomRowsPage({super.key});

  @override
  State<CustomRowsPage> createState() => _CustomRowsPageState();
}

class _CustomRowsPageState extends State<CustomRowsPage>
    with EmployeeTableData {
  bool _banner = true;
  bool _warnings = true;
  bool _groupExtras = true;
  bool _mergeRemote = true;
  bool _inactiveFullWidth = true;
  _GroupLook _groupLook = _GroupLook.card;
  bool _pinnedGroups = false;
  double _spaceUnderGroupRow = 0;
  double _spaceAfterGroup = 0;

  /// [MzTableGrouping.spacing], made again only when a slider moves, so the
  /// table lays its groups out again only then.
  MzGroupSpacingBuilder? _groupSpacing;

  void _setSpacing({double? underGroupRow, double? afterGroup}) {
    setState(() {
      _spaceUnderGroupRow = underGroupRow ?? _spaceUnderGroupRow;
      _spaceAfterGroup = afterGroup ?? _spaceAfterGroup;
      final spacing = MzSectionSpacing(
        afterHeader: _spaceUnderGroupRow,
        after: _spaceAfterGroup,
      );
      _groupSpacing = spacing.isEmpty ? null : (_) => spacing;
    });
  }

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
    columns.name(pin: MzColumnPin.leading),
    columns.department(),
    _role(columns),
    columns.level(),
    columns.city(),
    columns.salary(),
    columns.rating(),
  ];

  /// Role; for remote people (while merged) it shows Role and Level in one
  /// cell that [_merged] spans over the Level column.
  MzColumn _role(EmployeeColumns columns) {
    final base = columns.role();
    final primary = columns.colors.primary;
    bool merged(Employee e) => _mergeRemote && e.remote;
    return columns.column(
      MzColumn(
        id: base.id,
        title: base.title,
        width: base.width,
        cellFormat: (row) => switch (itemAt(row)) {
          final e? when merged(e) => MzCellStyle.from(
            textStyle: TextStyle(color: primary),
          ),
          _ => null,
        },
      ),
      text: (e) => merged(e) ? '${e.role} · ${e.level.label} · remote' : e.role,
      value: (e) => e.role,
    );
  }

  /// A setting the columns read changed.
  void _setColumns(VoidCallback change) => setState(() {
    change();
    data.columns = buildColumns(columns);
  });

  // ---- Rows --------------------------------------------------------------

  /// The rows' own with the page's custom rows ([ExtraRows]): the banner
  /// first, a review warning after each employee rated 1, and inactive
  /// people as one widget across the row.
  MzTableDelegate _delegate() => data.rowsWith(
    ExtraRows<Employee>(
      builder: _special,
      leading: [if (_banner) 'banner'],
      afterItem: _warnings
          ? (e) => [if (e.rating == 1) ('review', data.keyOf(e))]
          : null,
      kindOf: _inactiveFullWidth
          ? (e) => e.active ? null : MzTableRowKind.custom
          : null,
    ),
  );

  String get _bannerText =>
      '${data.shown.length} people, '
      '${data.shown.where((e) => e.rating == 1).length} rated 1 need '
      'a review. This banner is a custom row of the rows source.';

  /// Remote people: Role spans the Level column.
  MzMergedCells get _merged => MzMergedCells(
    columnSpan: (index, column) =>
        column.id == 'role' && _mergeRemote && (itemAt(index)?.remote ?? false)
        ? 2
        : 1,
  );

  /// A review warning under an employee rated 1: painted, with the message
  /// across the scrolling columns.
  Widget _review(BuildContext context, Employee employee, int depth) =>
      MzTableRow.cells(
        plan: MzSliverTable.planOf(context),
        height: 32,
        decoration: MzRowDecoration(
          color: MzTableTokens.of(context).colors.warning
              .withValues(alpha: 0.12),
        ),
        columnSpan: (column) => column.id == 'department' ? 99 : 1,
        cellText: (column) => switch (column.id) {
          'name' => '⚠ Review',
          'department' =>
            '${employee.name} is rated ${employee.rating} / 5: '
                'schedule a check-in',
          _ => '',
        },
        cellFormat: (column) => switch (column.id) {
          'name' => MzCellStyle.from(
            padding: EdgeInsetsDirectional.only(start: 8 + 16.0 * depth),
            textStyle: const TextStyle(fontWeight: FontWeight.w600),
          ),
          'department' => MzCellStyle.from(
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          _ => null,
        },
      );

  /// The group row: its label with a badge of the selected people and a
  /// button, and the group's sums painted in their columns.
  Widget? _groupRow(BuildContext context, int index, MzTableGroup group) {
    if (!_groupExtras) return null;
    final selected = data.shown
        .where(
          (e) =>
              e.department == group.value &&
              data.selected.contains(data.keyOf(e)),
        )
        .length;
    return MzTableRow.cells(
      plan: MzSliverTable.planOf(context),
      columnSpan: (column) => column.id == 'name' ? 2 : 1,
      cellText: (column) => switch (group.aggregates[column.id]) {
        final num value when column.id != 'name' =>
          column.format?.call(value) ?? value.toStringAsFixed(0),
        _ when column.id == 'name' => null,
        _ => '',
      },
      cellFormat: (column) => column.id == 'name'
          ? null
          : MzCellStyle.from(
              alignment: AlignmentDirectional.centerEnd,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              textStyle: const TextStyle(fontWeight: FontWeight.w600),
            ),
      cellBuilder: (context, column) => column.id == 'name'
          ? _GroupLabel(group: group, selected: selected)
          : const SizedBox.shrink(),
    );
  }

  // ---- Group decoration ----------------------------------------------------
  /// A rail down each group's start edge (indented per level), an inset
  /// card under each group row, or a tint per level. Painted by the
  /// table's list, one painter per visible group.
  MzGroupDecoration? _groupDecoration(MzTableGroup group) {
    final colors = MzTableTokens.of(context).colors;
    final level = group.depth.toDouble();
    return switch (_groupLook) {
      _GroupLook.plain => null,
      _GroupLook.rail => MzGroupDecoration.rail(
        color: group.collapsed
            ? colors.outline.withValues(alpha: 0.5)
            : colors.primary,
        indent: 4 + 16 * level,
        // Row fills (selection, hover, warnings) start right of the rail.
        rowInset: EdgeInsetsDirectional.only(start: 10 + 16 * level),
      ),
      _GroupLook.card => MzGroupDecoration.card(
        color: colors.surfaceVariant.withValues(alpha: 0.6),
        side: BorderSide(color: colors.outline.withValues(alpha: 0.4)),
        margin: EdgeInsets.symmetric(horizontal: 8 + 8 * level),
      ),
      _GroupLook.tint => MzGroupDecoration(
        decoration: BoxDecoration(
          color: colors.primary.withValues(alpha: 0.04 + 0.04 * level),
        ),
      ),
    };
  }

  String _readout(MzTableDelegate delegate) {
    final selected = data.selected;
    var custom = 0;
    var items = 0;
    var selectedCount = 0;
    for (var i = 0; i < delegate.rowCount; i++) {
      final kind = delegate.rowKindAt(i);
      if (kind == MzTableRowKind.custom) custom++;
      if (kind.isRow) {
        items++;
        if (selected.contains(delegate.rowKey(i) ?? i)) selectedCount++;
      }
    }
    return [
      'rowCount: ${delegate.rowCount}',
      'data rows: $items',
      'custom rows: $custom',
      'selected rows: $selectedCount',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final delegate = _delegate();
    return GalleryPage(
      title: 'Custom rows',
      description:
          'Every row of a 2.0 table is of a kind (MzTableRowKind): data rows '
          "show their item in the table's columns, the others are built by "
          "the delegate (buildSpecialRow). The data adds the page's custom "
          'rows to its own (TableData.rowsWith with ExtraRows): a summary '
          'banner, a review '
          'warning under each employee rated 1 (MzTableRow.cells paints it '
          "in the table's columns), and inactive people as one widget "
          'across the row. Custom rows are not items: select all, keyboard '
          'rows (Up / Down skip them), copy and export leave them out. '
          'MzTableGrouping.groupRowBuilder redraws group rows with a badge '
          'and a button; MzMergedCells merges Role and Level for '
          'remote people. MzTableGrouping.decoration paints a rail, an '
          'inset card or a tint behind each group (scrolled-past or not), and '
          "MzGroupDecoration.rowInset keeps the rows' fills inside the "
          'card.',
      table: MzTable(
        delegate: delegate,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        columnResizing: columnResizing,
        navigation: const MzTableNavigation.rows(),
        selection: data.rowSelection(checkboxColumn: const MzCheckboxColumn()),
        grouping: data.grouping(
          groupRowBuilder: _groupRow,
          pinned: _pinnedGroups,
          decoration: _groupDecoration,
          spacing: _groupSpacing,
        ),
        mergedCells: _merged,
      ),
      controls: [
        ControlSection(
          title: 'Custom rows (the delegate)',
          children: [
            SwitchControl(
              label: 'Summary banner',
              help: 'a custom row at index 0, one widget across the row',
              value: _banner,
              onChanged: (v) => setState(() => _banner = v),
            ),
            SwitchControl(
              label: 'Review warnings',
              help: 'a custom row after rating-1 rows, MzTableRow.cells',
              value: _warnings,
              onChanged: (v) => setState(() => _warnings = v),
            ),
            SwitchControl(
              label: 'Inactive people as a full-width notice',
              help: 'MzTableRowKind.custom in place of the data row',
              value: _inactiveFullWidth,
              onChanged: (v) => setState(() => _inactiveFullWidth = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Rows',
          children: [
            SwitchControl(
              label: 'Group by department',
              help: 'MzTableGrouping.groupedColumns (the rows group)',
              value: data.groupBy.isNotEmpty,
              onChanged: (v) =>
                  data.groupBy = v ? const ['department'] : const [],
            ),
            SwitchControl(
              label: 'Group rows with badge and button',
              help: 'MzTableGrouping.groupRowBuilder + MzTableRow.cells',
              value: _groupExtras,
              onChanged: (v) => setState(() => _groupExtras = v),
            ),
            SwitchControl(
              label: 'Merge Role and Level for remote people',
              help: 'MzMergedCells.columnSpan + MzColumn.cellFormat',
              value: _mergeRemote,
              onChanged: (v) => _setColumns(() => _mergeRemote = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Group decoration',
          children: [
            ChoiceControl<_GroupLook>(
              label: 'Group look',
              help: 'MzTableGrouping.decoration',
              value: _groupLook,
              options: const {
                _GroupLook.plain: 'Plain',
                _GroupLook.rail: 'Rail (MzGroupDecoration.rail)',
                _GroupLook.card: 'Inset card (MzGroupDecoration.card)',
                _GroupLook.tint: 'Tint per level',
              },
              onChanged: (v) => setState(() => _groupLook = v),
            ),
            SwitchControl(
              label: 'Pinned group rows',
              help: 'MzTableGrouping.pinned',
              value: _pinnedGroups,
              onChanged: (v) => setState(() => _pinnedGroups = v),
            ),
            SliderControl(
              label: 'Space under each group row',
              value: _spaceUnderGroupRow,
              min: 0,
              max: 24,
              divisions: 12,
              onChanged: (v) => _setSpacing(underGroupRow: v),
            ),
            SliderControl(
              label: 'Space after each group',
              value: _spaceAfterGroup,
              min: 0,
              max: 24,
              divisions: 12,
              onChanged: (v) => _setSpacing(afterGroup: v),
            ),
            const HintControl(
              'Decorations are painted by the list behind the rows: no '
              'widget per group or row. Row content keeps its columns; '
              "rowInset only moves the rows' own fills and lines. "
              'MzTableGrouping.spacing (MzSectionSpacing) moves the rows: '
              'the inset card sits apart from its group row and from the '
              'next group, and the space stays unpainted.',
            ),
          ],
        ),
        ControlSection(
          title: 'State',
          children: [
            ReadoutControl(listenable: data, text: () => _readout(delegate)),
          ],
        ),
      ],
    );
  }

  Widget _special(BuildContext context, ExtraRow<Employee> row) =>
      switch (row.value) {
        'banner' => SizedBox(height: 52, child: _Banner(text: _bannerText)),
        ('review', final String key) => _review(
          context,
          data.itemOf(key)!,
          row.depth,
        ),
        final Employee e => _InactiveNotice(employee: e),
        _ => const SizedBox.shrink(),
      };
}

/// A group row's label, a badge with the group's selected people and an
/// actions button.
class _GroupLabel extends StatelessWidget {
  const _GroupLabel({required this.group, required this.selected});

  final MzTableGroup group;
  final int selected;

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 8),
      child: Row(
        children: [
          Icon(
            group.collapsed ? Icons.chevron_right : Icons.expand_more,
            size: 18,
            color: colors.onSurface,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              '${group.value} (${group.count})',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          // The label shares its cell with the badge: in a narrow cell the
          // badge shortens too, rather than overflow.
          if (selected > 0)
            Flexible(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 4),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      '$selected selected',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.onPrimary, fontSize: 11),
                    ),
                  ),
                ),
              ),
            ),
          IconButton(
            tooltip: 'Group actions',
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            icon: const Icon(Icons.more_horiz),
            onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(content: Text('Actions for ${group.value}')),
            ),
          ),
        ],
      ),
    );
  }
}

/// The full-width summary banner.
class _Banner extends StatelessWidget {
  const _Banner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    return ColoredBox(
      color: colors.primary.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Icon(Icons.info_outline, size: 18, color: colors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}

/// An inactive employee's row as one widget across the table.
class _InactiveNotice extends StatelessWidget {
  const _InactiveNotice({required this.employee});

  final Employee employee;

  @override
  Widget build(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Icon(Icons.person_off_outlined, size: 18, color: colors.onSurface),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${employee.name} (${employee.role}, ${employee.city}) is '
              'inactive: a full-width row, not split by pinned columns.',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.onSurface.withValues(alpha: 0.7)),
            ),
          ),
        ],
      ),
    );
  }
}
