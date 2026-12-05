import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Cell ranges with the mouse and keyboard, and the status bar that sums
/// them.
class RangeSelectionPage extends StatefulWidget {
  const RangeSelectionPage({super.key});

  @override
  State<RangeSelectionPage> createState() => _RangeSelectionPageState();
}

/// Number formats offered for the range aggregates.
enum _Format { column, currency, oneDecimal }

class _RangeSelectionPageState extends State<RangeSelectionPage>
    with EmployeeTableData {
  bool _rangeSelection = true;
  bool _rowCount = true;
  bool _selectedCount = true;
  bool _custom = true;
  final Set<MzRangeAggregate> _aggregates = {
    MzRangeAggregate.count,
    MzRangeAggregate.sum,
    MzRangeAggregate.average,
  };
  _Format _format = _Format.column;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.department(),
    columns.salary(),
    columns.bonus(),
    columns.rating(),
    columns.projects(),
    columns.utilization(),
    columns.startDate(),
  ];

  String Function(num value)? get _formatter => switch (_format) {
    _Format.column => null,
    _Format.currency => (v) => '\$${v.toStringAsFixed(0)}',
    _Format.oneDecimal => (v) => v.toStringAsFixed(1),
  };

  List<MzStatusItem> get _statusItems => [
    if (_rowCount) const MzStatusItem.rowCount(),
    if (_selectedCount) const MzStatusItem.selectedCount(),
    MzStatusItem.range(aggregates: _rangeAggregatesOf, format: _formatter),
    if (_custom)
      MzStatusItem.custom(
        (context) => Text('ranges: ${controller.range.ranges.length}'),
      ),
  ];

  /// The bar's [MzRangeAggregates]: the page reduces the range.
  MzRangeAggregates get _rangeAggregatesOf => _rangeAggregates;

  /// The chosen aggregates of the numbers in [range], computed here: the
  /// table only reports the range. Its cells are the rows between its
  /// ends as the delegate gives them, in the columns between its ends as
  /// they show.
  Map<MzRangeAggregate, num> _rangeAggregates(MzCellRange range) {
    final rows = data.rows;
    final columns = data.shownColumns;
    // The range is by row index, clamped to the rows.
    final (r0, r1) = switch (range.clampTo(rows.rowCount)?.rows) {
      final rows? => rows,
      null => (-1, -1),
    };
    final c0 = columns.indexWhere((c) => c.id == range.anchorColumn);
    final c1 = columns.indexWhere((c) => c.id == range.focusColumn);
    if (r0 < 0 || c0 < 0 || c1 < 0) return const {};
    final numbers = <num>[
      for (var r = math.min(r0, r1); r <= math.max(r0, r1); r++)
        if (rows.rowKindAt(r).isRow)
          for (var c = math.min(c0, c1); c <= math.max(c0, c1); c++)
            if (columns[c].value?.call(r) case final num n when n.isFinite) n,
    ];
    if (numbers.isEmpty) return const {};
    final sum = numbers.fold<num>(0, (a, b) => a + b);
    return {
      for (final a in MzRangeAggregate.values)
        if (_aggregates.contains(a))
          a: switch (a) {
            MzRangeAggregate.count => numbers.length,
            MzRangeAggregate.sum => sum,
            MzRangeAggregate.average => sum / numbers.length,
            MzRangeAggregate.min => numbers.reduce(math.min),
            MzRangeAggregate.max => numbers.reduce(math.max),
          },
    };
  }

  String _ranges() {
    final ranges = controller.range.ranges;
    if (ranges.isEmpty) return 'selection.ranges: []';
    final lines = [
      for (final r in ranges)
        '  ${r.anchorRow}/${r.anchorColumn} → ${r.focusRow}/${r.focusColumn}',
    ];
    return 'selection.ranges (last is active):\n${lines.join('\n')}';
  }

  void _setRange() {
    final shown = data.shown;
    if (shown.length < 5) return;
    controller.range.setRange(const MzCellRange(0, 'salary', 4, 'projects'));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final selection = controller.range;
    return GalleryPage(
      title: 'Range selection & status bar',
      description:
          'selection: MzTableSelection.cells(range: true) selects '
          'rectangles of cells. Drag '
          'across cells to select a range, Shift+click to extend it, '
          'Ctrl/Cmd+click (or Ctrl/Cmd+drag) to add another range, '
          'Ctrl/Cmd+A to select every cell. Select numeric cells (Salary, '
          'Bonus, Rating, Projects, Utilization): MzTableStatusBar below '
          'shows the row count and the chosen aggregates of the active '
          'range. Ranges are stored by row index and column id, as in a '
          'spreadsheet: when rows change (a sort or filter), a range stays '
          'at its address and clamps to the shown rows and columns.',
      table: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        selection: MzTableSelection.cells(range: _rangeSelection),
      ),
      below: MzTableStatusBar(
        controller: controller,
        delegate: data.rows,
        items: _statusItems,
      ),
      controls: [
        ControlSection(
          title: 'Range selection',
          children: [
            SwitchControl(
              label: 'Range selection',
              help: 'MzTableSelection.cells(range:)',
              value: _rangeSelection,
              onChanged: (v) => setState(() => _rangeSelection = v),
            ),
            const HintControl(
              'Drag: select. Shift+click: extend. Ctrl/Cmd+click: add a '
              'range. Ctrl/Cmd+A: all cells. Click the table first so it '
              'has keyboard focus.',
            ),
          ],
        ),
        ControlSection(
          title: 'Status bar items',
          children: [
            SwitchControl(
              label: 'Row count',
              help: 'MzStatusItem.rowCount()',
              value: _rowCount,
              onChanged: (v) => setState(() => _rowCount = v),
            ),
            SwitchControl(
              label: 'Selected rows',
              help: 'MzStatusItem.selectedCount() (hidden while none)',
              value: _selectedCount,
              onChanged: (v) => setState(() => _selectedCount = v),
            ),
            SwitchControl(
              label: 'Custom item',
              help: 'MzStatusItem.custom(builder)',
              value: _custom,
              onChanged: (v) => setState(() => _custom = v),
            ),
            const HintControl(
              'Range aggregates: MzStatusItem.range(aggregates: (range) '
              '=> {...}): the page computes them, the table reports the '
              'range',
            ),
            for (final aggregate in MzRangeAggregate.values)
              SwitchControl(
                label: aggregate.name,
                help: 'MzRangeAggregate.${aggregate.name}',
                value: _aggregates.contains(aggregate),
                onChanged: (v) => setState(
                  () => v
                      ? _aggregates.add(aggregate)
                      : _aggregates.remove(aggregate),
                ),
              ),
            ChoiceControl<_Format>(
              label: 'Aggregate format',
              help: 'MzStatusItem.range(format:)',
              value: _format,
              options: const {
                _Format.column: 'default (MzColumn.defaultFormat)',
                _Format.currency: r'currency ($1234)',
                _Format.oneDecimal: 'one decimal',
              },
              onChanged: (v) => setState(() => _format = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Selection API',
          children: [
            ActionsControl(
              actions: {
                'setRange(rows 1-5, Salary-Projects)': _setRange,
                'clearRanges()': selection.clearRanges,
              },
            ),
            ReadoutControl(listenable: selection, text: _ranges),
          ],
        ),
      ],
    );
  }
}
