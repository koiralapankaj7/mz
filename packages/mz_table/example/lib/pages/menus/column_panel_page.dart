import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// The columns tool panel: every column's visibility, order, pin and
/// grouping in one list, embedded beside the table or in a side sheet.
class ColumnPanelPage extends StatefulWidget {
  const ColumnPanelPage({super.key});

  @override
  State<ColumnPanelPage> createState() => _ColumnPanelPageState();
}

enum _PanelSide { start, end }

class _ColumnPanelPageState extends State<ColumnPanelPage>
    with EmployeeTableData {
  bool _embedded = true;
  _PanelSide _side = _PanelSide.end;
  double _panelWidth = 260;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.all();

  String _pinName(MzColumn column) => switch (column.pin) {
    MzColumnPin.leading => 'left',
    MzColumnPin.trailing => 'right',
    MzColumnPin.none => '-',
    _ => 'other',
  };

  String _line(int index, MzColumn column) {
    final number = '${index + 1}'.padLeft(2);
    final shown = column.hidden ? '[ ]' : '[x]';
    final grouped = data.groupBy.contains(column.id) ? ' grouped' : '';
    return '$number $shown ${(column.title ?? '${column.id}').padRight(11)} '
        'pin:${_pinName(column)}$grouped';
  }

  String _layoutText() {
    final lines = [
      for (final (i, c) in mzLeaves(data.columns).indexed) _line(i, c),
    ];
    return 'columns, in order:\n${lines.join('\n')}';
  }

  void _reset() {
    setState(() => data.columns = buildColumns(columns));
    data.groupBy = const [];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    // The table and the panel share the grouping settings.
    final grouping = data.grouping();
    final table = MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      columnReordering: columnReordering(),
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      grouping: grouping,
    );
    final panel = SizedBox(
      key: const ValueKey('embedded-column-panel'),
      width: _panelWidth,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: BorderDirectional(
            start: _side == _PanelSide.end
                ? BorderSide(color: Theme.of(context).dividerColor)
                : BorderSide.none,
            end: _side == _PanelSide.start
                ? BorderSide(color: Theme.of(context).dividerColor)
                : BorderSide.none,
          ),
        ),
        child: MzColumnPanel(
          columns: data.columns,
          hiding: columnHiding,
          pinning: tablePinning,
          reordering: columnReordering(),
          grouping: grouping,
        ),
      ),
    );
    return GalleryPage(
      title: 'Columns tool panel',
      description:
          'MzColumnPanel lists every column (hidden ones too) in display '
          'order with a visibility checkbox, a drag handle to reorder, a '
          'pin choice (left / right / none) and a group-by toggle. It '
          "takes the app's columns and the table's settings and reports "
          'each change to their callbacks, as the header does (the page '
          'applies them), so the table, the panel and the read-out stay in '
          'sync. Try: untick Email, drag '
          'Salary to the top, pin Rating right, group by Department. '
          'Embed it next to the table (switch on the right) or open it '
          'in a side sheet with showMzColumnPanel.',
      table: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_embedded && _side == _PanelSide.start) panel,
          Expanded(key: const ValueKey('table'), child: table),
          if (_embedded && _side == _PanelSide.end) panel,
        ],
      ),
      controls: [
        ControlSection(
          title: 'Embedded panel',
          children: [
            SwitchControl(
              label: 'Show panel beside the table',
              help:
                  'MzColumnPanel(columns:, hiding:, pinning:, reordering:, '
                  'grouping:)',
              value: _embedded,
              onChanged: (v) => setState(() => _embedded = v),
            ),
            ChoiceControl<_PanelSide>(
              label: 'Side',
              value: _side,
              options: const {
                _PanelSide.start: 'Start (left in LTR)',
                _PanelSide.end: 'End (right in LTR)',
              },
              onChanged: (v) => setState(() => _side = v),
            ),
            SliderControl(
              label: 'Panel width',
              value: _panelWidth,
              min: 200,
              max: 360,
              divisions: 8,
              onChanged: (v) => setState(() => _panelWidth = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Side sheet',
          children: [
            ActionsControl(
              actions: {
                'Open side sheet':
                    MzTableSlots.maybeOf(context)?.showSideSheet != null
                    ? () => showMzColumnPanel(
                        context: context,
                        // The open sheet follows the changes the page applies.
                        builder: (context, close) => ListenableBuilder(
                          listenable: data,
                          builder: (context, _) => MzColumnPanel(
                            columns: data.columns,
                            hiding: columnHiding,
                            pinning: tablePinning,
                            reordering: columnReordering(),
                            grouping: data.grouping(),
                            onClose: close,
                          ),
                        ),
                      )
                    : null,
                'Reset columns': _reset,
              },
            ),
            const HintControl(
              'showMzColumnPanel(context:, builder:) opens the panel the '
              'builder makes in MzTableSlots.showSideSheet with a close '
              'button, like showDialog; the panel itself is '
              'MzTableSlots.columnPanelBuilder.',
            ),
          ],
        ),
        ControlSection(
          title: 'Layout',
          children: [ReadoutControl(listenable: data, text: _layoutText)],
        ),
      ],
    );
  }
}
