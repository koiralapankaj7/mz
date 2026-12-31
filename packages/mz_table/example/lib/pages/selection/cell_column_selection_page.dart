import 'package:flutter/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Cell and column selection: tap cells and headers to select them, the
/// selection modes and the selection API.
class CellColumnSelectionPage extends StatefulWidget {
  const CellColumnSelectionPage({super.key});

  @override
  State<CellColumnSelectionPage> createState() =>
      _CellColumnSelectionPageState();
}

/// Fills for selected cells offered by the page.
enum _CellLook { tokens, primary, warning, success }

class _CellColumnSelectionPageState extends State<CellColumnSelectionPage>
    with EmployeeTableData {
  final _log = EventLog();
  MzSelectionMode _cellMode = MzSelectionMode.multi;
  bool _columns = true;
  bool _headerSelects = true;
  _CellLook _look = _CellLook.tokens;

  static const Map<MzSelectionMode, String> _modes = {
    MzSelectionMode.none: 'none',
    MzSelectionMode.single: 'single',
    MzSelectionMode.multi: 'multiple',
  };

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  /// The selected cells, as `row/column` (a range: `from → to`).
  List<String> _selectedCells() => [
    for (final r in controller.range.ranges.where((r) => !r.isColumn))
      if (r.anchorRow == r.focusRow && r.anchorColumn == r.focusColumn)
        '${r.anchorRow}/${r.anchorColumn}'
      else
        '${r.anchorRow}/${r.anchorColumn} → ${r.focusRow}/${r.focusColumn}',
  ];

  String _readout() {
    final cells = _selectedCells();
    final columns = [
      for (final r in controller.range.ranges)
        if (r.isColumn) r.focusColumn,
    ];
    final shown = cells.take(10).join(', ');
    return 'cell mode: ${_cellMode.name}, columns: $_columns\n'
        'ranges: ${cells.length}\n'
        'cells: ${cells.length > 10 ? '$shown, ...' : shown}\n'
        'columns: ${columns.join(', ')}';
  }

  Color? _cellColor(MzTableColors colors) => switch (_look) {
    _CellLook.tokens => null,
    _CellLook.primary => colors.primary.withValues(alpha: 0.35),
    _CellLook.warning => colors.warning.withValues(alpha: 0.35),
    _CellLook.success => colors.success.withValues(alpha: 0.3),
  };

  MzTableSelection? get _cellSelection => switch (_cellMode) {
    MzSelectionMode.none =>
      _columns ? MzTableSelection.columns(onRangeChanged: _logRange) : null,
    final mode => MzTableSelection.cells(
      range: false,
      columns: _columns,
      mode: mode,
      onRangeChanged: _logRange,
    ),
  };

  void _logRange(MzCellRangeChange change) =>
      _log.add('onRangeChanged $change');

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final selection = controller.range;
    final first = data.shown.isEmpty ? null : data.shown.first;
    return GalleryPage(
      title: 'Cell & column selection',
      description:
          'selection: MzTableSelection.cells(range: false, columns: '
          'true) keeps cells and whole columns as ranges in '
          "the controller's MzCellRangeController. Click a cell to select it, Ctrl/Cmd+click to add one or take it out; "
          'click a header to select its column (MzTableHeader(onColumnTap:) '
          'returning MzColumnIntent.select instead of sorting). Switch the '
          'mode to single to keep only the last one, or none for no cell '
          'selection (MzTableSelection.columns() then selects columns '
          'only). Selected cells and columns are filled with '
          'MzTableCellThemeData.color (WidgetState.selected).',
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          cellTheme: MzTableCellThemeData(
            color: WidgetStateProperty.fromMap({
              WidgetState.selected: _cellColor(colors),
            }),
          ),
        ),
        child: MzTable(
          delegate: data.rows,
          columns: data.columns,
          columnHiding: columnHiding,
          pinning: tablePinning,
          controller: controller,
          sorting: data.sorting,
          header: MzTableHeader(
            onColumnTap: _headerSelects
                ? (column) {
                    _log.add('onColumnTap ${column.id} -> select');
                    return MzColumnIntent.select;
                  }
                : null,
          ),
          selection: _cellSelection,
          gestures: MzTableGestures(
            onCellTap: (d) {
              _log.add(
                'onCellTap #${d.index} ${d.column}: ${itemAt(d.index)?.name}',
              );
              return .forwarded;
            },
          ),
        ),
      ),
      below: EventLogView(log: _log, height: 96),
      controls: [
        ControlSection(
          title: 'Modes',
          children: [
            ChoiceControl<MzSelectionMode>(
              label: 'Cell selection mode',
              help: 'MzTableSelection.cells(mode:)',
              value: _cellMode,
              options: _modes,
              onChanged: (v) => setState(() => _cellMode = v),
            ),
            SwitchControl(
              label: 'Columns too',
              help: 'MzTableSelection.cells(columns:) / .columns()',
              value: _columns,
              onChanged: (v) => setState(() => _columns = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Gestures',
          children: [
            SwitchControl(
              label: 'Header tap selects the column',
              help: 'onColumnTap: (c) => MzColumnIntent.select (off: sort)',
              value: _headerSelects,
              onChanged: (v) => setState(() => _headerSelects = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Look',
          children: [
            ChoiceControl<_CellLook>(
              label: 'Selected cell fill',
              help: 'MzTableCellThemeData.color (WidgetState.selected)',
              value: _look,
              options: const {
                _CellLook.tokens: 'tokens.selection (default)',
                _CellLook.primary: 'primary 35 %',
                _CellLook.warning: 'warning 35 %',
                _CellLook.success: 'success 30 %',
              },
              onChanged: (v) => setState(() => _look = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Selection API',
          children: [
            ActionsControl(
              actions: {
                'startRange(first, name)': first == null
                    ? null
                    : () => selection.startRange(0, 'name'),
                'startRange(first, salary, add: true)': first == null
                    ? null
                    : () => selection.startRange(0, 'salary', add: true),
                'setRange(column salary)': () =>
                    selection.setRange(const MzCellRange.column('salary')),
                'setRanges(+ column city)': () => selection.setRanges([
                  ...selection.ranges,
                  const MzCellRange.column('city'),
                ]),
                'clear()': selection.clear,
              },
            ),
            ReadoutControl(
              listenable: Listenable.merge([selection, data]),
              text: _readout,
            ),
          ],
        ),
      ],
    );
  }
}
