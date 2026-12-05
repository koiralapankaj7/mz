import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/pages/editing/editing_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Undo / redo, dirty marks, batches and a validated save, all kept by the
/// page's [EmployeeTableData] (mz_collection's `CollectionEdits`).
class UndoRedoPage extends StatefulWidget {
  const UndoRedoPage({super.key});

  @override
  State<UndoRedoPage> createState() => _UndoRedoPageState();
}

class _UndoRedoPageState extends State<UndoRedoPage> with EmployeeTableData {
  static const _raiseBy = 1.03;

  final _log = EventLog();
  TokenColor _dirty = TokenColor.success;

  @override
  bool get editable => true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.department(),
    columns.level(),
    columns.city(),
    columns.startDate(),
    columns.salary(),
    columns.bonus(),
    columns.active(),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = MzTableTokens.of(context).colors;
    data.invalidStyle = MzCellStyle.from(
      background: colors.error.withValues(alpha: 0.18),
    );
  }

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  /// The first [count] data rows shown, with their keys.
  List<(String, Employee)> _shown([int? count]) {
    final rows = data.rows;
    return [
      for (var i = 0; i < rows.rowCount; i++)
        if (data.itemAt(i) case final e?) ('${rows.rowKey(i)}', e),
    ].take(count ?? rows.rowCount).toList();
  }

  void _raise(List<(String, Employee)> employees) {
    for (final (_, e) in employees) {
      data.write(e, 'salary', (e.salary * _raiseBy).roundToDouble());
    }
  }

  /// Every shown salary +3 % inside data.batch: one undo step.
  void _raiseAll() {
    final shown = _shown();
    data.batch(() => _raise(shown));
    _log.add('batch: ${shown.length} salaries +3 % (one undo step)');
  }

  /// The first five salaries +3 %, one edit each: five undo steps.
  void _raiseFive() {
    final shown = _shown(5);
    _raise(shown);
    _log.add('${shown.length} salaries +3 % without a batch');
  }

  /// Clears the first shown name, which its column refuses on save.
  void _clearName() {
    final (key, e) = _shown(1).single;
    data.write(e, 'name', '');
    _log.add('name of $key cleared');
  }

  void _undo() {
    data.undo();
    _log.add('data.undo()');
  }

  void _redo() {
    data.redo();
    _log.add('data.redo()');
  }

  void _save() {
    final saved = data.save();
    _log.add(
      saved
          ? 'saved: no cell is dirty'
          : 'not saved: ${data.refusedCount} cells refused',
    );
  }

  Future<void> _discard() async {
    await data.discard();
    _log.add('discarded: every edited cell is back');
  }

  /// How many cells differ from their accepted value.
  int get _dirtyCells => [
    for (final key in data.edits.dirtyKeys)
      for (final column in data.leaves)
        if (data.edits.isDirtyAt(key, column.id)) column,
  ].length;

  /// The table's editing and dirty marks, both kept by [data].
  MzTableEditing get _editing => data.editing();
  MzCellMarks get _marks => data.marks;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    final edits = data.edits;
    return GalleryPage(
      title: 'Undo, redo & dirty cells',
      description:
          "Undo is the data's: the page's IndexTableData "
          '(lib/data/index_table_data.dart, '
          "over mz_collection's CollectionEdits) records every edit "
          'MzTableEditing.onEdit reports (MzCellEditEnd), and the table calls '
          'MzTableEditing.onUndo for Ctrl/Cmd+Z and onRedo for '
          'Ctrl/Cmd+Shift+Z or Ctrl+Y while it has focus. Edited cells get a '
          'dirty mark (MzCellMarks.isDirtyAt, drawn in '
          'MzTableCellThemeData.color for MzTableState.dirty) while they '
          'differ from their accepted value: an undo back to it clears the '
          'mark. Accept changes validates every edited cell (each column’s '
          'MzColumn.validate) and accepts them only when none is refused; '
          'refused cells take an error look until fixed. Discard gives every '
          'cell its accepted value back. '
          'Click a cell, click again (or type) to edit, Enter to commit, then '
          'Ctrl/Cmd+Z. The batch button raises every salary as one '
          'undo step; the other raises five as five steps.',
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          cellTheme: MzTableCellThemeData(
            color: WidgetStateProperty.fromMap({
              MzTableState.dirty: _dirty.of(colors),
            }),
          ),
        ),
        child: MzTable(
          delegate: data.rows,
          columns: data.columns,
          sorting: data.sorting,
          columnResizing: MzColumnResizing(onResize: data.onColumnResize),
          navigation: const MzTableNavigation.cells(),
          editing: _editing,
          // A paste is the data's to parse, check and write (one step).
          clipboard: MzTableClipboard(onPaste: data.paste(context)),
          cellMarks: _marks,
        ),
      ),
      below: EventLogView(log: _log, height: 90),
      controls: [
        ControlSection(
          title: 'History',
          children: [
            ActionsControl(
              actions: {
                'Undo': edits.canUndo ? _undo : null,
                'Redo': edits.canRedo ? _redo : null,
              },
            ),
            ActionsControl(
              actions: {
                'Raise all salaries 3 % (batch)': _raiseAll,
                'Raise 5 salaries 3 % (5 steps)': _raiseFive,
              },
            ),
            const HintControl(
              'data.batch(() { … data.write(…) … }) groups edits; '
              'a row edit (MzRowEditEnd) and a paste (data.paste) are one '
              'step the same way.',
            ),
          ],
        ),
        ControlSection(
          title: 'Save',
          children: [
            ActionsControl(
              actions: {
                'Clear the first name': _clearName,
                'Accept changes': _save,
                'Discard changes': edits.isDirty ? _discard : null,
              },
            ),
            ReadoutControl(
              listenable: data,
              text: () => [
                'canUndo: ${edits.canUndo}',
                'canRedo: ${edits.canRedo}',
                'dirty cells: $_dirtyCells',
                'refused cells: ${data.refusedCount}',
              ].join('\n'),
            ),
            ChoiceControl<TokenColor>(
              label: 'Dirty mark colour',
              help: 'MzTableCellThemeData.color (MzTableState.dirty)',
              value: _dirty,
              onChanged: (v) => setState(() => _dirty = v),
              options: TokenColor.options,
            ),
          ],
        ),
      ],
    );
  }
}
