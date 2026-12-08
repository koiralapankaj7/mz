import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Cell tooltips, overflow tooltips and header tooltips.
class TooltipsPage extends StatefulWidget {
  const TooltipsPage({super.key});

  @override
  State<TooltipsPage> createState() => _TooltipsPageState();
}

class _TooltipsPageState extends State<TooltipsPage> with EmployeeTableData {
  bool _cellTooltips = false;
  bool _overflowTooltips = true;
  bool _headerTooltips = true;
  bool _notes = true;
  bool _nameAsWidget = false;
  bool _interactivePopover = false;
  double _waitMs = 200;
  String? _lastAction;

  // Name sorts by name, also while it is a widget cell (no text).
  @override
  IndexTableData<Employee> createData(List<Employee> items) =>
      super.createData(items)
        ..compare = {'name': (a, b) => a.name.compareTo(b.name)};

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) {
    final colors = columns.colors;
    return [
      _number(
        id: 'id',
        title: '#',
        width: columns.width('id', 56, min: 40),
        value: (e) => e.id,
        headerTooltip: 'Employee number',
      ),
      columns.column(
        MzColumn(
          id: 'name',
          title: 'Name',
          width: columns.width('name', 170),
          cellBuilder: _nameAsWidget
              ? itemCell(
                  columns.item,
                  (context, e) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        Icon(
                          Icons.person_outline,
                          size: 18,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(e.name, overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                  ),
                )
              : null,
          tooltip: _cellTooltips
              ? columns.cell((e) => '${e.role}, ${e.department}')
              : null,
          noteOf: _notes ? columns.cell((e) => e.note) : null,
          headerTooltip: _headerTooltips
              ? 'MzColumn.tooltip: role and department'
              : null,
        ),
        text: _nameAsWidget ? null : (e) => e.name,
      ),
      columns.column(
        MzColumn(
          id: 'email',
          title: 'Email',
          width: columns.width('email', 150),
          overflowTooltip: _overflowTooltips,
          headerTooltip: _headerTooltips
              ? 'overflowTooltip: hover a clipped address'
              : null,
        ),
        text: (e) => e.email,
      ),
      columns.column(
        MzColumn(
          id: 'util',
          title: 'Util.',
          width: columns.width('util', 110),
          paint: MzCellPaints.progress(
            (row) => columns.item(row)?.utilization ?? 0,
            color: colors.primary,
            track: colors.surfaceVariant,
            textDirection: columns.direction,
          ),
          tooltip: _cellTooltips
              ? columns.cell((e) => '${(e.utilization * 100).round()} % booked')
              : null,
          headerTooltip: _headerTooltips ? 'Utilization (painted bar)' : null,
        ),
        value: (e) => e.utilization,
      ),
      _number(
        id: 'salary',
        title: 'Sal.',
        width: columns.width('salary', 110),
        value: (e) => e.salary,
        headerTooltip: 'Annual salary',
      ),
      columns.column(
        MzColumn(
          id: 'bio',
          title: 'Bio',
          width: columns.width('bio', 220),
          overflowTooltip: _overflowTooltips,
          headerTooltip: _headerTooltips
              ? 'Long text: the overflow tooltip shows it whole'
              : null,
        ),
        text: (e) => e.bio,
      ),
      MzColumn(
        id: 'flutter',
        title: 'Own Tooltip',
        width: columns.width('flutter', 120),
        cellBuilder: itemCell(
          itemAt,
          (context, e) => Tooltip(
            message: 'A Flutter Tooltip inside a widget cell: ${e.city}',
            child: Center(
              child: Icon(Icons.info_outline, size: 18, color: colors.primary),
            ),
          ),
        ),
        headerTooltip: _headerTooltips
            ? 'A widget cell (cellBuilder) wrapping its own Tooltip'
            : null,
      ),
    ];
  }

  /// A right-aligned number column with a header tooltip
  /// ([MzColumnType.number] takes no header tooltip).
  MzColumn _number({
    required String id,
    required String title,
    required MzColumnWidth width,
    required num Function(Employee e) value,
    required String headerTooltip,
  }) => columns.column(
    MzColumn(
      id: id,
      title: title,
      width: width,
      numeric: true,
      headerTooltip: _headerTooltips ? headerTooltip : null,
    ),
    value: value,
    text: (e) => value(e).toStringAsFixed(0),
  );

  /// The columns a header tap sorts (Bio and the widget column do not).
  static bool _canSort(MzColumn column) =>
      column.id != 'bio' && column.id != 'flutter';

  void _setColumnOption(VoidCallback change) {
    setState(() {
      change();
      data.columns = buildColumns(columns);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Tooltips',
    description:
        'Rest the mouse on a cell: MzColumn.tooltip (Name, Util.) shows '
        'per-cell text from the row hit test, with no widget per cell, '
        'for painted and widget cells alike (switch Name to a widget '
        'cell). Email and Bio use overflowTooltip: only clipped text gets '
        'a tooltip, so widen the column and it stops. Names with a corner '
        'mark also show their note (MzColumn.noteOf). Hover the abbreviated '
        'headers (#, Util., Sal.) for MzColumn.headerTooltip. The wait '
        'time is MzCellTooltips.waitDuration; the table shows them with '
        'tooltips: MzCellTooltips().',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      columnResizing: columnResizing,
      pinning: tablePinning,
      controller: controller,
      sorting: MzTableSorting(
        sortKeys: data.sortKeys,
        onSort: data.onSort,
        canSort: _canSort,
      ),
      tooltips: MzCellTooltips(
        waitDuration: Duration(milliseconds: _waitMs.round()),
        interactive: _interactivePopover,
        builder: _interactivePopover ? _buildInteractivePopover : null,
      ),
    ),
    controls: [
      ControlSection(
        title: 'Cell tooltips',
        children: [
          SwitchControl(
            label: 'Cell tooltips',
            help: 'MzColumn.tooltip (Name, Util.)',
            value: _cellTooltips,
            onChanged: (v) => _setColumnOption(() => _cellTooltips = v),
          ),
          SwitchControl(
            label: 'Overflow tooltips',
            help: 'MzColumn.overflowTooltip (Email, Bio)',
            value: _overflowTooltips,
            onChanged: (v) => _setColumnOption(() => _overflowTooltips = v),
          ),
          SwitchControl(
            label: 'Notes',
            help: 'MzColumn.noteOf (corner mark + tooltip)',
            value: _notes,
            onChanged: (v) => _setColumnOption(() => _notes = v),
          ),
          SwitchControl(
            label: 'Name as widget cell',
            help: 'MzColumn.cellBuilder: tooltip still works',
            value: _nameAsWidget,
            onChanged: (v) => _setColumnOption(() => _nameAsWidget = v),
          ),
          SwitchControl(
            label: 'Interactive custom popover',
            help: 'MzCellTooltips(interactive: true, builder:)',
            value: _interactivePopover,
            onChanged: (v) => setState(() => _interactivePopover = v),
          ),
          if (_lastAction != null)
            HintControl('Last popover action: $_lastAction'),
        ],
      ),
      ControlSection(
        title: 'Header tooltips',
        children: [
          SwitchControl(
            label: 'Header tooltips',
            help: 'MzColumn.headerTooltip',
            value: _headerTooltips,
            onChanged: (v) => _setColumnOption(() => _headerTooltips = v),
          ),
          const HintControl(
            'Header tooltips render through MzTableSlots.headerTooltipBuilder '
            '(Material Tooltip by default).',
          ),
        ],
      ),
      ControlSection(
        title: 'Timing',
        children: [
          SliderControl(
            label: 'waitDuration',
            value: _waitMs,
            min: 0,
            max: 2000,
            divisions: 20,
            format: (v) => '${v.round()} ms',
            onChanged: (v) => setState(() => _waitMs = v),
          ),
          const HintControl('MzCellTooltips.waitDuration: 200 ms by default.'),
        ],
      ),
    ],
  );

  Widget? _buildInteractivePopover(
    BuildContext context,
    MzCellTooltipDetails details,
  ) {
    final employee = itemAt(details.row);
    if (employee == null) return null;
    final text = details.message;
    if (text == null && !details.isSaving && !details.isDirty) return null;
    return Material(
      elevation: 4,
      borderRadius: const BorderRadius.all(Radius.circular(8)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                text ?? '${employee.name} (${details.columnId})',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () {
                setState(
                  () => _lastAction = '${employee.name} · ${details.columnId}',
                );
                details.dismiss();
              },
              child: const Text('Inspect'),
            ),
          ],
        ),
      ),
    );
  }
}
