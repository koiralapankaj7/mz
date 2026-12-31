import 'package:flutter/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// What a header tap returns from `MzTableHeader.onColumnTap`.
enum _ColumnTapChoice {
  off('No onColumnTap (default: sortable columns sort)'),
  fallback('Return null (falls back to the default)'),
  sort('MzColumnIntent.sort'),
  select('MzColumnIntent.select'),
  handled('MzColumnIntent.handled');

  const _ColumnTapChoice(this.label);

  final String label;

  MzColumnIntent? get intent => switch (this) {
    _ColumnTapChoice.off || _ColumnTapChoice.fallback => null,
    _ColumnTapChoice.sort => MzColumnIntent.sort,
    _ColumnTapChoice.select => MzColumnIntent.select,
    _ColumnTapChoice.handled => MzColumnIntent.handled,
  };
}

/// Every row, cell and header callback of [MzTable] and [MzTableHeader],
/// switchable, logged to an event log.
class GesturesPage extends StatefulWidget {
  const GesturesPage({super.key});

  @override
  State<GesturesPage> createState() => _GesturesPageState();
}

class _GesturesPageState extends State<GesturesPage> with EmployeeTableData {
  final _log = EventLog();

  bool _rowTap = true;
  bool _rowDoubleTap = false;
  bool _rowLongPress = true;
  bool _rowSecondaryTap = true;
  bool _cellTap = true;
  bool _selectRowOnTap = false;
  bool _selectCellOnTap = false;
  _ColumnTapChoice _columnTap = _ColumnTapChoice.fallback;
  bool _columnLongPress = true;
  bool _columnSecondaryTap = true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  /// The name of the employee a tap is on.
  String? _name(MzRowTapDetails d) => itemAt(d.index)?.name;

  static String _at(Offset position) =>
      '(${position.dx.toStringAsFixed(0)}, '
      '${position.dy.toStringAsFixed(0)})';

  MzTableHeader get _header => MzTableHeader(
    onColumnTap: _columnTap == _ColumnTapChoice.off
        ? null
        : (column) {
            final intent = _columnTap.intent;
            _log.add('onColumnTap ${column.id} -> ${intent?.name ?? 'null'}');
            return intent;
          },
    onColumnLongPress: _columnLongPress
        ? (column) => _log.add('onColumnLongPress ${column.id}')
        : null,
    onColumnSecondaryTap: _columnSecondaryTap
        ? (column, position) =>
              _log.add('onColumnSecondaryTap ${column.id} at ${_at(position)}')
        : null,
  );

  String _selectionText() {
    final selected = data.selected;
    final selectedKeys = selected.all
        ? [
            for (final e in data.shown)
              if (selected.contains(data.keyOf(e))) data.keyOf(e),
          ]
        : [...selected.keys];
    final rowKeys = selectedKeys.take(8).join(', ');
    final sortKeys = [
      for (final k in data.sortKeys) '${k.columnId} ${k.order.name}',
    ].join(', ');
    final ranges = controller.range.ranges;
    final columns = [
      for (final r in ranges)
        if (r.isColumn) r.focusColumn,
    ];
    return 'selected rows (${selectedKeys.length}): $rowKeys\n'
        'selected cell ranges: ${ranges.length}\n'
        'selected columns: ${columns.join(', ')}\n'
        'sortKeys: $sortKeys';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) => GalleryPage(
    title: 'Gestures & callbacks',
    description:
        'MzTableGestures takes row and cell callbacks (onRowTap, onCellTap, '
        '...) '
        'and MzTableHeader the header ones; each one fired shows in the '
        'log below. Click, '
        'double-click, long-press and right-click rows and headers. With '
        'onRowDoubleTap on, single taps still fire immediately and a quick '
        'second tap also fires onRowDoubleTap. The page owns the selected rows '
        '(MzTableSelection.rows, selectOnTap) and hears the selected '
        'cells and columns (MzTableSelection.rows(cells: ...)); see '
        'the read-out. Pick what '
        'onColumnTap returns: sort, select the column, or handled '
        '(nothing more happens).',
    table: MzTable(
      delegate: data.rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      header: _header,
      selection: data.rowSelection(
        selectOnTap: _selectRowOnTap ? MzRowClickSelect.toggle : null,
        cells: _selectCellOnTap
            ? MzTableSelection.cells(
                columns: true,
                onRangeChanged: (change) => _log.add(
                  'onRangeChanged: ${change.ranges.length} range(s), '
                  '${change.columns.length} column(s)',
                ),
              )
            : null,
      ),
      gestures: MzTableGestures(
        onRowTap: _rowTap
            ? (d) {
                _log.add('onRowTap row ${d.index}: ${_name(d)}');
                return .forwarded;
              }
            : null,
        onRowDoubleTap: _rowDoubleTap
            ? (d) {
                _log.add('onRowDoubleTap row ${d.index}: ${_name(d)}');
                return .forwarded;
              }
            : null,
        onRowLongPress: _rowLongPress
            ? (d) {
                _log.add('onRowLongPress row ${d.index}: ${_name(d)}');
                return .forwarded;
              }
            : null,
        onRowSecondaryTap: _rowSecondaryTap
            ? (d) {
                _log.add(
                  'onRowSecondaryTap row ${d.index}: ${_name(d)} at '
                  '${_at(d.globalPosition)}',
                );
                return .forwarded;
              }
            : null,
        onCellTap: _cellTap
            ? (d) {
                _log.add('onCellTap row ${d.index}, column ${d.column}');
                return .forwarded;
              }
            : null,
      ),
    ),
    below: EventLogView(log: _log),
    controls: [
      ControlSection(
        title: 'Rows',
        children: [
          SwitchControl(
            label: 'Row tap',
            help: 'MzTableGestures.onRowTap',
            value: _rowTap,
            onChanged: (v) => setState(() => _rowTap = v),
          ),
          SwitchControl(
            label: 'Row double tap',
            help: 'MzTableGestures.onRowDoubleTap (single taps stay immediate)',
            value: _rowDoubleTap,
            onChanged: (v) => setState(() => _rowDoubleTap = v),
          ),
          SwitchControl(
            label: 'Row long press',
            help: 'MzTableGestures.onRowLongPress',
            value: _rowLongPress,
            onChanged: (v) => setState(() => _rowLongPress = v),
          ),
          SwitchControl(
            label: 'Row secondary tap',
            help: 'onRowSecondaryTap (with the position)',
            value: _rowSecondaryTap,
            onChanged: (v) => setState(() => _rowSecondaryTap = v),
          ),
          SwitchControl(
            label: 'Cell tap',
            help: 'MzTableGestures.onCellTap (its column)',
            value: _cellTap,
            onChanged: (v) => setState(() => _cellTap = v),
          ),
        ],
      ),
      ControlSection(
        title: 'Selection on tap',
        children: [
          SwitchControl(
            label: 'Select row on tap',
            help: 'MzTableSelection.rows(selectOnTap: toggle)',
            value: _selectRowOnTap,
            onChanged: (v) => setState(() => _selectRowOnTap = v),
          ),
          SwitchControl(
            label: 'Select cell on tap',
            help: 'MzTableSelection.rows(cells: MzTableSelection.cells())',
            value: _selectCellOnTap,
            onChanged: (v) => setState(() => _selectCellOnTap = v),
          ),
          ActionsControl(
            actions: {
              'Clear selection': () => setState(() {
                data.selected = MzSelectedRows.none;
                controller.range.clear();
              }),
            },
          ),
          ReadoutControl(
            listenable: Listenable.merge([controller.range, data]),
            text: _selectionText,
          ),
        ],
      ),
      ControlSection(
        title: 'Headers',
        children: [
          ChoiceControl<_ColumnTapChoice>(
            label: 'Header tap returns',
            help: 'MzTableHeader.onColumnTap -> MzColumnIntent?',
            value: _columnTap,
            options: {for (final c in _ColumnTapChoice.values) c: c.label},
            onChanged: (v) => setState(() => _columnTap = v),
          ),
          SwitchControl(
            label: 'Header long press',
            help: 'MzTableHeader.onColumnLongPress',
            value: _columnLongPress,
            onChanged: (v) => setState(() => _columnLongPress = v),
          ),
          SwitchControl(
            label: 'Header secondary tap',
            help: 'onColumnSecondaryTap (replaces the menu)',
            value: _columnSecondaryTap,
            onChanged: (v) => setState(() => _columnSecondaryTap = v),
          ),
          ActionsControl(actions: {'Clear log': _log.clear}),
        ],
      ),
    ],
  );
}
