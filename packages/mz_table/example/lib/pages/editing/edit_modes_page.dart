import 'package:material_ui/material_ui.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/pages/editing/editing_widgets.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Cell, row and batch editing; pending values and how they are written.
class EditModesPage extends StatefulWidget {
  const EditModesPage({super.key});

  @override
  State<EditModesPage> createState() => _EditModesPageState();
}

class _EditModesPageState extends State<EditModesPage> with EmployeeTableData {
  final _log = EventLog();
  MzEditMode _mode = MzEditMode.row;
  MzRowEditors _rowEditors = MzRowEditors.active;
  TokenColor? _editingRow;
  TokenColor _dirty = TokenColor.success;

  @override
  bool get editable => true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => [
    columns.id(),
    columns.name(),
    columns.department(),
    columns.level(),
    columns.salary(),
    columns.bonus(),
    columns.active(),
    columns.startDate(),
  ];

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  /// Logs the phases of an edit the table reports (`MzTableEditing.onEdit`;
  /// the rows stage and write them).
  void _logEdit(MzCellEditEvent event) {
    switch (event) {
      case MzCellEditStart(:final rowKey, :final columnId):
        _log.add('MzCellEditStart $rowKey/$columnId');
      case MzCellEditEnd(
        :final rowKey,
        :final columnId,
        :final reason,
        :final value,
      ):
        final how = reason == MzCellEditEndReason.escape
            ? 'cancelled'
            : reason.name;
        _log.add(
          'MzCellEditEnd $rowKey/$columnId $how → '
          '${EmployeeText.value(value)}',
        );
      case MzRowEditEnd(:final rowKey, :final reason, :final values):
        _log.add('MzRowEditEnd $rowKey ${reason.name}: $values');
      default:
    }
  }

  String _selectedText() {
    final selected = data.selected;
    final keys = selected.all
        ? [
            for (final e in data.shown)
              if (selected.contains(data.keyOf(e))) data.keyOf(e),
          ]
        : [...selected.keys];
    if (keys.length <= 8) return keys.join(', ');
    return '${keys.take(8).join(', ')} … (${keys.length})';
  }

  List<Object> get _selectedPending => [
    for (final key in data.pendingRows)
      if (data.selected.contains(key)) key,
  ];

  /// Ends the open edit first, as the user's Enter does
  /// (`MzTableController.endEdit`): the editor commits what it holds; a
  /// value it refuses keeps it open, and nothing is saved.
  bool _endEdit() {
    if (controller.endEdit()) return true;
    _log.add('the open editor holds an invalid value');
    return false;
  }

  void _commitAll() {
    if (!_endEdit()) return;
    _log.add('data.commitAll() → ${data.commitAll()}');
  }

  void _discardAll() {
    controller.endEdit(cancel: true);
    data.discardAll();
    _log.add('data.discardAll()');
  }

  void _commitSelected() {
    if (!_endEdit()) return;
    data.batch(() {
      for (final key in _selectedPending) {
        _log.add('data.commitRow($key) → ${data.commitRow(key)}');
      }
    });
  }

  void _discardSelected() {
    for (final key in _selectedPending) {
      data.discardRow(key);
      _log.add('data.discardRow($key)');
    }
  }

  /// Stages a bonus raise without an editor: the values show as pending
  /// until committed or discarded.
  void _stageSalesBonus() {
    final bonus = data.column('bonus');
    if (bonus == null) return;
    var count = 0;
    for (final e in data.shown) {
      if (e.department != 'Sales') continue;
      final current = data.stagedValueOf(e.id, 'bonus');
      final base = current is num ? current : e.bonus;
      data.stage(e, bonus.id, (base + 5).clamp(0, 50));
      count++;
    }
    _log.add('data.stage(…) bonus +5 for $count Sales rows');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final colors = MzTableTokens.of(context).colors;
    return GalleryPage(
      title: 'Edit modes',
      description:
          'MzTableEditing.mode decides when editor values are reported. Cell: '
          'each cell writes on commit. Row: editing a row keeps its values '
          'pending (dirty mark, editing-row tint); Tab / Shift+Tab wrap '
          'within the row, Enter or leaving the row writes it as one undo '
          'step, Escape cancels the whole row; with "All editors" '
          '(MzTableEditing.rowEditors) the whole row opens as a form, every '
          'editable cell with its editor. Batch: every edit stays '
          'pending until Commit all (one transaction) or Discard all. The '
          "staged values are the data's (lib/data/index_table_data.dart): each "
          'end the table reports (MzTableEditing.onEdit) is staged there and '
          'handed back (MzTableEditing.pending). Click a cell to focus it, '
          'click again or type to edit. "Stage +5 % Sales bonus" stages '
          'values from code (data.stage).',
      table: MzTableTheme.merge(
        data: MzTableThemeData(
          rowDecoration: switch (_editingRow) {
            final token? => WidgetStateProperty.fromMap({
              MzTableState.editing: MzRowDecoration(
                color: token.of(colors).withValues(alpha: 0.14),
              ),
            }),
            null => null,
          },
          cellTheme: MzTableCellThemeData(
            color: WidgetStateProperty.fromMap({
              MzTableState.dirty: _dirty.of(colors),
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
          columnResizing: columnResizing,
          navigation: const MzTableNavigation.cells(),
          selection: data.rowSelection(
            checkboxColumn: const MzCheckboxColumn(),
          ),
          editing: data.editing(
            mode: _mode,
            rowEditors: _rowEditors,
            log: _logEdit,
          ),
        ),
      ),
      below: EventLogView(log: _log, height: 90),
      controls: [
        ControlSection(
          title: 'Mode',
          children: [
            ChoiceControl<MzEditMode>(
              label: 'Edit mode',
              help: 'MzTableEditing.mode',
              value: _mode,
              options: EditReadouts.modes,
              onChanged: (v) => setState(() => _mode = v),
            ),
            if (_mode == MzEditMode.row)
              ChoiceControl<MzRowEditors>(
                label: 'Row editors',
                help: 'MzTableEditing.rowEditors',
                value: _rowEditors,
                options: const {
                  MzRowEditors.active: 'Active cell only',
                  MzRowEditors.all: 'All editors',
                },
                onChanged: (v) => setState(() => _rowEditors = v),
              ),
            HintControl(switch (_mode) {
              MzEditMode.cell =>
                'Each commit reports MzTableEditing.onEdit (MzCellEditEnd); '
                    'the rows write it (one undo step per cell).',
              MzEditMode.row =>
                'Tab wraps inside the row; Enter commits the row; Escape '
                    'drops all of its pending values. With all editors, '
                    'Tab or a click moves between the open editors.',
              MzEditMode.batch =>
                'Edit many rows; nothing is written until Commit all.',
            }),
          ],
        ),
        ControlSection(
          title: 'Pending values',
          children: [
            ActionsControl(
              actions: {
                'Commit all': _commitAll,
                'Discard all': _discardAll,
                'Commit selected rows': _commitSelected,
                'Discard selected rows': _discardSelected,
                'Stage +5 % Sales bonus': _stageSalesBonus,
              },
            ),
            const HintControl(
              'Tick rows in the checkbox column for the selected-row '
              'actions (data.commitRow / discardRow).',
            ),
            ReadoutControl(
              listenable: data,
              text: () => [
                EditReadouts.pending(data),
                'selected: ${_selectedText()}',
              ].join('\n'),
            ),
          ],
        ),
        ControlSection(
          title: 'Look (theme)',
          children: [
            ChoiceControl<TokenColor?>(
              label: 'Editing row tint',
              help: 'MzTableThemeData.rowDecoration (MzTableState.editing)',
              value: _editingRow,
              options: {
                null: 'theme default',
                for (final MapEntry(:key, :value) in TokenColor.options.entries)
                  key: value,
              },
              onChanged: (v) => setState(() => _editingRow = v),
            ),
            ChoiceControl<TokenColor>(
              label: 'Dirty mark colour',
              help: 'MzTableCellThemeData.color (MzTableState.dirty)',
              value: _dirty,
              options: TokenColor.options,
              onChanged: (v) => setState(() => _dirty = v),
            ),
          ],
        ),
      ],
    );
  }
}
