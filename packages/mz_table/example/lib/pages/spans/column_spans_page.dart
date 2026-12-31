import 'package:flutter/material.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/data/index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Cells that span several columns: merged cells, note rows and a total
/// row.
class ColumnSpansPage extends StatefulWidget {
  const ColumnSpansPage({super.key});

  @override
  State<ColumnSpansPage> createState() => _ColumnSpansPageState();
}

/// Which data rows merge City and Country.
enum _LocationMerge {
  off('Off'),
  remote('Remote employees'),
  all('Every row');

  const _LocationMerge(this.label);

  final String label;
}

class _ColumnSpansPageState extends State<ColumnSpansPage>
    with EmployeeTableData {
  _LocationMerge _merge = _LocationMerge.remote;
  bool _notes = true;
  bool _showTotal = true;
  bool _band = true;

  bool _merges(Employee e) => switch (_merge) {
    _LocationMerge.off => false,
    _LocationMerge.remote => e.remote,
    _LocationMerge.all => true,
  };

  static const _bold = MzCellStyle(
    textStyle: WidgetStatePropertyAll(TextStyle(fontWeight: FontWeight.bold)),
  );

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.column(
      MzColumn(
        id: 'id',
        title: 'ID',
        width: columns.width('id', 72, min: 48),
        // The total row's label, merged over ID and Name.
        cellFormat: (row) => identical(itemAt(row), _total) ? _bold : null,
      ),
      text: (e) => identical(e, _total)
          ? 'Total salary of ${data.shownCount} employees'
          : '${e.id}',
      value: (e) => e.id,
    ),
    columns.name(),
    columns.column(
      MzColumn(id: 'city', title: 'City', width: columns.width('city', 130)),
      // A merged cell shows its first column's content.
      text: (e) => _merges(e) ? '${e.city}, ${e.country}' : e.city,
      value: (e) => e.city,
    ),
    columns.country(),
    columns.department(),
    columns.role(),
    columns.salary(),
    columns.column(
      MzColumn(
        id: 'start',
        title: 'Start date',
        width: columns.width('start', 130),
        type: MzColumnType.date(
          value: columns.cell((e) => identical(e, _total) ? null : e.startDate),
          lastDate: EmployeeData.today,
        ),
      ),
      value: (e) => identical(e, _total) ? null : e.startDate,
    ),
    columns.rating(),
  ];

  void _setMerge(_LocationMerge merge) {
    setState(() {
      _merge = merge;
      data.columns = buildColumns(columns);
    });
  }

  /// The total row: a blank employee holding the salary sum.
  final Employee _total = EmployeeData.blank(-1);

  /// Rows, a note row (custom) after each row with a note, and the total
  /// row last: the order the table shows them.
  _Lines? _lines;

  @override
  Employee? itemAt(int row) => _lines?.itemAt(row);

  MzTableDelegate get _rows {
    final shown = data.shown;
    _total
      ..salary = shown.fold(0, (sum, e) => sum + e.salary)
      ..city = ''
      ..country = ''
      ..department = ''
      ..role = ''
      ..rating = 0;
    return _lines = _Lines(
      [
        for (final e in shown) ...[
          e,
          if (_notes && e.note.isNotEmpty) _Note(e),
        ],
        if (_showTotal) _total,
      ],
      noteBuilder: _noteRow,
      version: (data.dataVersion, _notes, _showTotal, _merge),
    );
  }

  /// City and Country merge for [_merges] rows; the total row's label
  /// spans ID and Name.
  int _columnSpan(int index, MzColumn column) {
    final line = _lines!.lines[index];
    if (identical(line, _total)) return column.id == 'id' ? 2 : 1;
    return column.id == 'city' && line is Employee && _merges(line) ? 2 : 1;
  }

  /// A full-width row under an employee showing its note.
  Widget _noteRow(BuildContext context, _Note note) {
    final e = note.employee;
    return Semantics(
      label: 'Note: ${e.note}',
      child: Container(
        height: 32,
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsetsDirectional.only(start: 32, end: 8),
        child: Text(
          'Note on ${e.name}: ${e.note}',
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontStyle: FontStyle.italic,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  /// The band's columns: each spans the widths of the columns under it.
  List<MzColumnNode> _bandColumns() => [
    _bandColumn('person', 'Person', ['id', 'name']),
    _bandColumn('place', 'Location', ['city', 'country']),
    _bandColumn('work', 'Work', [
      'department',
      'role',
      'salary',
      'start',
      'rating',
    ]),
  ];

  MzColumn _bandColumn(String id, String label, List<String> parts) => MzColumn(
    id: id,
    title: label,
    width: MzColumnWidth.span([
      for (final id in parts)
        data.column(id)?.width ?? const MzColumnWidth.fixed(0),
    ]),
  );

  /// A band cell: the label of the columns under it.
  Widget _bandCell(BuildContext context, MzColumn column) => ColoredBox(
    color: MzTableTokens.of(context).colors.surfaceVariant,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          column.title ?? '',
          style: Theme.of(context).textTheme.labelLarge,
          overflow: TextOverflow.clip,
          maxLines: 1,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _table() {
    final table = MzTable(
      delegate: _rows,
      columns: data.columns,
      columnHiding: columnHiding,
      pinning: tablePinning,
      controller: controller,
      sorting: data.sorting,
      columnResizing: columnResizing,
      mergedCells: MzMergedCells(columnSpan: _columnSpan),
    );
    if (!_band) return table;
    final band = MzColumnPlan(_bandColumns());
    return MzTableHorizontalScroll(
      scrollbar: true,
      plans: [
        MzColumnPlan(data.columns, pinning: tablePinning),
        band,
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MzTableRow.cells(plan: band, height: 32, cellBuilder: _bandCell),
          Expanded(child: table),
        ],
      ),
    );
  }

  Widget _buildPage(BuildContext context) => GalleryPage(
    title: 'Column spans',
    description:
        'mergedCells: MzMergedCells(columnSpan: (index, column) => n) '
        'merges a cell with the next n - 1 shown columns. Remote employees '
        'merge City and Country into one cell; rows with a note get a '
        'full-width note row under them (a custom row of the delegate, '
        'MzTableRowKind.custom: not part of the data), and a total row '
        "merges ID and Name into its label (the ID column's text, bold "
        'through cellFormat). The band above the header is a row of the '
        "app's own (MzTableRow.cells) whose MzColumnWidth.span widths sum "
        "the page's column widths: drag a header edge (columnResizing) and "
        'the band follows when the page applies the resize; scroll sideways '
        'and it scrolls along (one MzTableHorizontalScroll over both).',
    table: _table(),
    controls: [
      ControlSection(
        title: 'MzMergedCells.columnSpan',
        children: [
          ChoiceControl<_LocationMerge>(
            label: 'Merge City + Country',
            help: 'columnSpan: (i, c) => c.id == "city" ? 2 : 1',
            value: _merge,
            options: {for (final m in _LocationMerge.values) m: m.label},
            onChanged: _setMerge,
          ),
          SwitchControl(
            label: 'Full-width note rows',
            help: 'MzTableRowKind.custom + specialRowBuilder',
            value: _notes,
            onChanged: (v) => setState(() => _notes = v),
          ),
          SwitchControl(
            label: 'Total row (ID + Name merged)',
            help: 'columnSpan: id -> 2 on the total row',
            value: _showTotal,
            onChanged: (v) => setState(() => _showTotal = v),
          ),
          const HintControl(
            'A span stops at the first column with a different pin '
            'policy, so it never crosses a pinned section.',
          ),
        ],
      ),
      ControlSection(
        title: 'Ad-hoc slot row',
        children: [
          SwitchControl(
            label: 'Band row above the header',
            help: 'MzTableRow.cells + MzColumnWidth.span([widths])',
            value: _band,
            onChanged: (v) => setState(() => _band = v),
          ),
        ],
      ),
    ],
  );
}

/// A note row in the table's lines.
final class _Note {
  const _Note(this.employee);
  final Employee employee;
}

/// The table's lines: employee rows (the total row among them, an
/// employee holding the sum) and note rows (custom rows) after them.
final class _Lines extends ItemRows<Employee> {
  _Lines(this.lines, {required this.noteBuilder, required this.version});

  final List<Object> lines;

  final Widget Function(BuildContext context, _Note note) noteBuilder;

  final Object version;

  @override
  int get rowCount => lines.length;

  @override
  Employee? itemAt(int index) => switch (lines.elementAtOrNull(index)) {
    final Employee e => e,
    _ => null,
  };

  @override
  MzTableRowKind rowKindAt(int index) =>
      lines[index] is _Note ? MzTableRowKind.custom : MzTableRowKind.row;

  @override
  Object? rowKey(int index) => switch (lines[index]) {
    final Employee e => e.id,
    final _Note note => 'note ${note.employee.id}',
    _ => null,
  };

  @override
  Widget? buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => switch (lines[index]) {
    final _Note note => noteBuilder(context, note),
    _ => null,
  };

  @override
  Object get dataVersion => version;
}
