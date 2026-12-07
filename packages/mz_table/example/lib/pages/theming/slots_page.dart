import 'package:material_ui/material_ui.dart';
import 'package:mz_table/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/pages/theming/demo_slots.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Replacing the table's built-in UI (menus, dialogs, editors, tooltips,
/// panels) through [MzTableSlots], for this page only.
class SlotsPage extends StatefulWidget {
  const SlotsPage({super.key});

  @override
  State<SlotsPage> createState() => _SlotsPageState();
}

class _SlotsPageState extends State<SlotsPage> with EmployeeTableData {
  static const _extraColumns = [
    'start',
    'utilization',
    'country',
    'salary',
    'email',
  ];

  final _log = EventLog();
  final Set<SlotKind> _enabled = {...SlotKind.values};
  bool _filterRow = true;
  bool _fitForSwipe = false;

  @override
  bool get editable => true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.column(
      MzColumn(
        id: 'name',
        title: 'Name',
        width: columns.width('name', 170),
        overflowTooltip: true,
        headerTooltip: 'Full name (MzColumn.headerTooltip)',
        editor: columns.textEditor,
      ),
      text: (e) => e.name,
      write: (e, value) => e..name = '${value ?? ''}',
    ),
    columns.department(),
    columns.level(),
    columns.active(),
    columns.startDate(),
    columns.utilization(),
    columns.country(),
    columns.salary(),
    columns.email(),
  ];

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  void _setAll({required bool on}) => setState(() {
    _enabled.clear();
    if (on) _enabled.addAll(SlotKind.values);
  });

  Widget _contextMenu(BuildContext context, MzTableContextMenuDetails details) {
    final row = data.itemAt(details.index)!;
    final column = details.cell?.column;
    final log = ContextMenuButtonItem(
      label: 'Log ${row.name}',
      onPressed: () {
        details.hide();
        _log.add('context menu on ${row.name}, column $column');
      },
    );
    const disabled = ContextMenuButtonItem(
      label: 'Disabled entry',
      onPressed: null,
    );
    final rowActions = [
      for (final action in details.rowActions)
        ContextMenuButtonItem(
          label: action.label,
          onPressed: () {
            details.hide();
            action.onPressed(details.index);
          },
        ),
    ];
    if (!_enabled.contains(SlotKind.contextMenu)) {
      return MzTableMaterialContextMenu(
        details: details,
        buttonItems: [log, ...rowActions],
      );
    }
    return DemoSlots.contextMenu(context, details, [
      if (details.copy case final copy?)
        [ContextMenuButtonItem(label: 'Copy', onPressed: copy)],
      [log, disabled],
      if (rowActions.isNotEmpty) rowActions,
    ]);
  }

  void _swiped(String action, int row) =>
      _log.add('swipe $action ${data.itemAt(row)?.name}');

  MzRowSwiping get _swipe => MzRowSwiping(
    start: [
      MzSwipeAction(
        label: 'Star',
        icon: Icons.star_outline,
        onPressed: (row) => _swiped('Star', row),
      ),
    ],
    end: [
      MzSwipeAction(
        label: 'Archive',
        icon: Icons.archive_outlined,
        onPressed: (row) => _swiped('Archive', row),
      ),
      MzSwipeAction(
        label: 'Delete',
        icon: Icons.delete_outline,
        destructive: true,
        onPressed: (row) => _swiped('Delete', row),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    // Page-local slots over the app root's (MzTableSlots.merge).
    return DemoSlots.merge(_enabled, child: Builder(builder: _page));
  }

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Slots (replace built-in UI)',
    description:
        'MzTableSlots (an inherited theme beside MzTableTheme) swaps the '
        'built-in Material UI for your own: the table works out what to '
        'show and what each choice does (the *Details objects) and the slot '
        'only renders it. This page wraps itself in MzTableSlots.merge with '
        'custom, '
        'token-styled versions (lib/pages/theming/demo_slots.dart); switch '
        'one off to get the Material default back. Put the same slots in '
        'the app-root theme to restyle every table. Try: hover a header and '
        'open its menu (columnMenu; Filter… opens filterDialog, Columns… '
        'columnChooser), hover the Name header (headerTooltip) and a '
        'Utilization cell (both use tooltipBuilder), type in the filter row '
        '(filterInput), '
        'drag a header onto the group panel (groupChip), right-click a row '
        '(contextMenu), press Enter or double-click a Department / Level '
        '(choicePicker), Start date (datePicker) or Active cell (checkbox), '
        'open the columns panel (sideSheet + columnPanel) from the right, '
        'and swipe a row on a '
        'touch device (swipeActions).',
    above: MzTableGroupPanel(columns: data.columns, grouping: data.grouping()),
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
        valuesFor: data.valuesOf,
        countsFor: data.countsOf,
        inputBuilder: _enabled.contains(SlotKind.filterInput)
            ? DemoSlots.filterInput
            : null,
      ),
      grouping: data.grouping(),
      editing: data.editing(),
      columnResizing: columnResizing,
      tooltips: const MzCellTooltips(),
      columnMenu: const MzColumnMenu(filterDialog: true, columnChooser: true),
      selection: data.rowSelection(checkboxColumn: const MzCheckboxColumn()),
      contextMenuBuilder: _contextMenu,
      rowSwiping: _swipe,
    ),
    below: EventLogView(log: _log, height: 90),
    controls: [
      ControlSection(
        title: 'Open',
        children: [
          ActionsControl(
            actions: {
              'Columns panel':
                  MzTableSlots.maybeOf(context)?.showSideSheet != null
                  ? () => showMzColumnPanel(
                      context: context,
                      builder: (context, close) => ListenableBuilder(
                        listenable: data,
                        builder: (context, _) => MzColumnPanel(
                          columns: data.columns,
                          hiding: columnHiding,
                          pinning: tablePinning,
                          grouping: data.grouping(),
                          onClose: close,
                        ),
                      ),
                    )
                  : null,
              // The chooser the column menu opens (Columns…), from code: a
              // panel built by the columnChooserBuilder slot, in a dialog.
              'Column chooser': () => showDialog<void>(
                context: context,
                builder: (dialog) => Center(
                  child: ListenableBuilder(
                    listenable: data,
                    builder: (_, _) => MzColumnPanel(
                      columns: data.columns,
                      hiding: columnHiding,
                      builder: MzTableSlots.maybeOf(context)
                          ?.columnChooserBuilder,
                      onClose: () => Navigator.pop(dialog),
                    ),
                  ),
                ),
              ),
            },
          ),
          SwitchControl(
            label: 'Filter row',
            help: 'MzTableFiltering.filterRow',
            value: _filterRow,
            onChanged: (v) => setState(() => _filterRow = v),
          ),
          SwitchControl(
            label: 'Fit columns (enable swipe)',
            help:
                'Hides extra columns so touch swiping fits without horizontal '
                'scrolling',
            value: _fitForSwipe,
            onChanged: (v) {
              setState(() => _fitForSwipe = v);
              data.setColumnsVisible(_extraColumns, visible: !v);
            },
          ),
        ],
      ),
      ControlSection(
        title: 'Slots (on: custom, off: Material)',
        children: [
          ActionsControl(
            actions: {
              'All custom': () => _setAll(on: true),
              'All Material': () => _setAll(on: false),
            },
          ),
          for (final kind in SlotKind.values)
            SwitchControl(
              label: kind.label,
              help: kind.api,
              value: _enabled.contains(kind),
              onChanged: (v) => setState(
                () => v ? _enabled.add(kind) : _enabled.remove(kind),
              ),
            ),
        ],
      ),
    ],
  );
}
