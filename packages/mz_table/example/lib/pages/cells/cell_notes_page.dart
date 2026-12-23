import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Cell notes ([MzColumn.noteOf]): a corner marker on cells with a note,
/// the note on hover and in the cell's semantics.
class CellNotesPage extends StatefulWidget {
  const CellNotesPage({super.key});

  @override
  State<CellNotesPage> createState() => _CellNotesPageState();
}

/// The design token the note marker takes its colour from.
enum _MarkerToken { warning, error, primary, success }

class _CellNotesPageState extends State<CellNotesPage> with EmployeeTableData {
  final _log = EventLog();
  final _noteText = TextEditingController();
  Employee? _selected;
  bool _nameNotes = true;
  bool _salaryNotes = true;
  bool _ratingNotes = true;
  bool _utilizationNotes = true;
  bool _tooltips = true;
  _MarkerToken _marker = _MarkerToken.warning;
  double _salaryCap = 110000;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) {
    final colors = columns.colors;
    return [
      columns.id(),
      columns.column(
        MzColumn(
          id: 'name',
          title: 'Name',
          width: columns.width('name', 180),
          overflowTooltip: true,
          noteOf: _nameNotes ? columns.cell((e) => e.note) : null,
        ),
        text: (e) => e.name,
      ),
      columns.department(),
      columns.level(),
      columns.column(
        MzColumn(
          id: 'salary',
          title: 'Salary',
          width: columns.width('salary', 130),
          numeric: true,
          format: (v) => v is num ? v.toStringAsFixed(0) : '',
          noteOf: _salaryNotes
              ? columns.cell(
                  (e) => e.salary > _salaryCap
                      ? 'Above the band cap of ${_salaryCap.round()}'
                      : null,
                )
              : null,
        ),
        value: (e) => e.salary,
      ),
      columns.column(
        MzColumn(
          id: 'rating',
          title: 'Rating',
          width: columns.width('rating', 120),
          cellStyle: MzCellStyle.from(
            textStyle: TextStyle(color: colors.warning),
          ),
          tooltip: _tooltips ? columns.cell((e) => '${e.rating} of 5') : null,
          noteOf: _ratingNotes
              ? columns.cell(
                  (e) => e.rating <= 1 ? 'On a performance plan' : null,
                )
              : null,
        ),
        value: (e) => e.rating,
        text: (e) => '★' * e.rating,
      ),
      columns.column(
        MzColumn(
          id: 'utilization',
          title: 'Utilization',
          width: columns.width('utilization', 140),
          format: (v) => v is num ? '${(v * 100).round()} %' : '',
          paint: MzCellPaints.progress(
            (row) => columns.item(row)?.utilization ?? 0,
            color: colors.primary,
            track: colors.surfaceVariant,
            textDirection: columns.direction,
          ),
          tooltip: _tooltips
              ? columns.cell((e) => '${(e.utilization * 100).round()} % booked')
              : null,
          noteOf: _utilizationNotes
              ? columns.cell(
                  (e) => e.utilization > 0.9 ? 'Overbooked: rebalance' : null,
                )
              : null,
        ),
        value: (e) => e.utilization,
      ),
      columns.city(),
      columns.active(),
    ];
  }

  @override
  void dispose() {
    _noteText.dispose();
    _log.dispose();
    super.dispose();
  }

  /// Rebuilds the columns after a note option changed.
  void _rebuildColumns(VoidCallback change) {
    setState(() {
      change();
      data.columns = buildColumns(columns);
    });
  }

  void _select(Employee employee) {
    setState(() => _selected = employee);
    _noteText.text = employee.note;
    _log.add('selected ${employee.name}');
  }

  void _writeNote(String text) {
    final employee = _selected;
    if (employee == null) return;
    employee.note = text;
    data.changed(employee);
  }

  Color _markerColor(MzTableColors colors) => switch (_marker) {
    _MarkerToken.warning => colors.warning,
    _MarkerToken.error => colors.error,
    _MarkerToken.primary => colors.primary,
    _MarkerToken.success => colors.success,
  };

  /// The selected employee's row highlighted; a new builder for each
  /// selection (the table rebuilds its rows for a new one).
  MzRowStyleBuilder? _rowSpans(Employee? selected) {
    if (selected == null) return null;
    return (index) => identical(itemAt(index), selected)
        ? const MzRowStyle(highlighted: true)
        : null;
  }

  int _noteCount() => data.items.where((e) => e.note.isNotEmpty).length;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final selected = _selected;
    return GalleryPage(
      title: 'Cell notes',
      description:
          'MzColumn.noteOf gives a cell a note (comment): the table paints '
          'a small triangle in its top end corner '
          '(MzTableCellThemeData.noteMarkerColor) and shows the note on '
          'hover, after the column tooltip when there is one. Screen '
          'readers hear it after the cell position. Name shows each '
          "employee's note field; Salary notes pay above the cap; Rating "
          'notes 1-star rows; Utilization (with a tooltip too) notes '
          'overbooked rows. Hover a marked cell; click a row and edit its '
          'note on the right to see the marker come and go.',
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          cellTheme: MzTableCellThemeData(
            noteMarkerColor: _markerColor(colors),
          ),
        ),
        child: MzTable(
          delegate: data.rows,
          columns: data.columns,
          columnHiding: columnHiding,
          pinning: tablePinning,
          controller: controller,
          sorting: data.sorting,
          tooltips: const MzCellTooltips(),
          style: MzTableStyle(row: _rowSpans(selected)),
          gestures: MzTableGestures(
            onRowTap: (tap) {
              if (itemAt(tap.index) case final e?) _select(e);
              return .forwarded;
            },
          ),
        ),
      ),
      below: EventLogView(log: _log, height: 80),
      controls: [
        ControlSection(
          title: 'Columns with notes',
          children: [
            SwitchControl(
              label: 'Name: employee.note',
              help: 'MzColumn.noteOf: (e) => e.note',
              value: _nameNotes,
              onChanged: (v) => _rebuildColumns(() => _nameNotes = v),
            ),
            SwitchControl(
              label: 'Salary: above the cap',
              help: 'noteOf returns null for no note',
              value: _salaryNotes,
              onChanged: (v) => _rebuildColumns(() => _salaryNotes = v),
            ),
            SliderControl(
              label: 'Salary cap',
              value: _salaryCap,
              min: 60000,
              max: 140000,
              divisions: 16,
              onChanged: (v) => _rebuildColumns(() => _salaryCap = v),
            ),
            SwitchControl(
              label: 'Rating: 1-star rows',
              help: 'noteOf on a painted text column',
              value: _ratingNotes,
              onChanged: (v) => _rebuildColumns(() => _ratingNotes = v),
            ),
            SwitchControl(
              label: 'Utilization: over 90 %',
              help: 'noteOf on a painted progress column',
              value: _utilizationNotes,
              onChanged: (v) => _rebuildColumns(() => _utilizationNotes = v),
            ),
            SwitchControl(
              label: 'Column tooltips too',
              help: 'MzColumn.tooltip shows first, the note after it',
              value: _tooltips,
              onChanged: (v) => _rebuildColumns(() => _tooltips = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Marker colour',
          children: [
            ChoiceControl<_MarkerToken>(
              label: 'noteMarkerColor token',
              help: 'MzTableCellThemeData.noteMarkerColor',
              value: _marker,
              options: const {
                _MarkerToken.warning: 'warning (default)',
                _MarkerToken.error: 'error',
                _MarkerToken.primary: 'primary',
                _MarkerToken.success: 'success',
              },
              onChanged: (v) => setState(() => _marker = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Edit a note',
          children: [
            HintControl(
              selected == null
                  ? 'Click a row to edit its note.'
                  : 'Note of ${selected.name} (#${selected.id}); empty '
                        'removes it. Writes employee.note, then '
                        'data.changed(employee).',
            ),
            TextField(
              key: const ValueKey('note-field'),
              controller: _noteText,
              enabled: selected != null,
              decoration: const InputDecoration(
                labelText: 'Note',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: _writeNote,
            ),
            ActionsControl(
              actions: {
                'Clear note': selected == null
                    ? null
                    : () {
                        _noteText.clear();
                        _writeNote('');
                      },
              },
            ),
            ReadoutControl(
              listenable: data,
              text: () => 'employees with a note: ${_noteCount()}',
            ),
          ],
        ),
      ],
    );
  }
}
