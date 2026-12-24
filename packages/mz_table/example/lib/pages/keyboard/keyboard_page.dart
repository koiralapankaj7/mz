import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table_example/data/employee.dart';
import 'package:mz_table_example/data/employee_index_table.dart';
import 'package:mz_table_example/data/employee_index_table_data.dart';
import 'package:mz_table_example/shell/controls.dart';
import 'package:mz_table_example/shell/event_log.dart';
import 'package:mz_table_example/shell/gallery_page.dart';

/// Keyboard row mode, keyboard cell mode with the cell cursor, and
/// focusable headers.
class KeyboardPage extends StatefulWidget {
  const KeyboardPage({super.key});

  @override
  State<KeyboardPage> createState() => _KeyboardPageState();
}

/// How the keyboard moves through the table.
enum _Mode { rows, cells, cellsByRow }

class _KeyboardPageState extends State<KeyboardPage> with EmployeeTableData {
  final _log = EventLog();
  _Mode _mode = _Mode.cells;
  bool _vimKeys = false;
  bool _ownCopy = false;

  /// `MzTableNavigation.shortcuts`: h j k l move, g and Shift+G go to the
  /// first and last row, over the table's default keys.
  static const _vim = <ShortcutActivator, Intent>{
    SingleActivator(LogicalKeyboardKey.keyH): MzMoveIntent(MzTableMove.left),
    SingleActivator(LogicalKeyboardKey.keyJ): MzMoveIntent(MzTableMove.down),
    SingleActivator(LogicalKeyboardKey.keyK): MzMoveIntent(MzTableMove.up),
    SingleActivator(LogicalKeyboardKey.keyL): MzMoveIntent(MzTableMove.right),
    SingleActivator(LogicalKeyboardKey.keyG): MzMoveIntent(
      MzTableMove.firstRow,
    ),
    SingleActivator(LogicalKeyboardKey.keyG, shift: true): MzMoveIntent(
      MzTableMove.lastRow,
    ),
  };

  /// `MzTableNavigation.actions`: the page's own copy in place of the
  /// table's (Ctrl/Cmd+C still sends MzCopyIntent).
  late final _copy = <Type, Action<Intent>>{
    MzCopyIntent: CallbackAction<MzCopyIntent>(
      onInvoke: (_) {
        final at = controller.cursor.value;
        _log.add(
          'MzCopyIntent: the page copies '
          '${at?.column == null ? 'nothing' : '${_name(at!.rowKey)} / '
                    '${at.column}'}',
        );
        return null;
      },
    ),
  };

  @override
  bool get editable => true;

  @override
  List<MzColumnNode> buildColumns(EmployeeColumns columns) => columns.compact();

  @override
  void dispose() {
    _log.dispose();
    super.dispose();
  }

  /// The cursor names a row by its key (an employee's id).
  static String _name(Object? row) => '$row';

  String _readout() {
    final at = controller.cursor.value;
    final cell = at?.column != null;
    final active = at?.active ?? false;
    return 'cursor.value.rowKey: ${at?.rowKey}\n'
        'a focused cell: $cell\n'
        'cursor rowKey / column: '
        '${cell ? '${_name(at!.rowKey)} / ${at.column}' : '-'}\n'
        'cursor.value.active (editing): $active\n'
        'editing rowKey / column: '
        '${active ? '${_name(at!.rowKey)} / ${at.column}' : '-'}';
  }

  Employee? _shown(int index) =>
      index < data.shown.length ? data.shown[index] : null;

  /// `MzTableNavigation.onCellActivate`: Enter on a cell no editor
  /// takes ([MzCellActivate], by row index, row key and column id).
  void _activate(MzCellActivate event) {
    final index = event.row;
    final e = data.itemAt(index);
    if (e == null) return;
    _log.add(
      _mode == _Mode.rows
          ? 'MzCellActivate row #$index ${e.name}'
          : 'MzCellActivate #$index ${event.column}: ${e.id}',
    );
  }

  /// Where the focus rests on rows, Enter would edit the row's first
  /// editable cell: the page's own action activates the row instead, as a
  /// [MzCellActivate] at the focus.
  late final _activateRow = <Type, Action<Intent>>{
    MzActivateIntent: CallbackAction<MzActivateIntent>(
      onInvoke: (_) {
        final at = controller.cursor.value;
        if (at == null || at.isHeader) return null;
        _activate(
          MzCellActivate(
            row: at.row,
            rowKey: at.rowKey,
            column: at.column ?? 'name',
          ),
        );
        return null;
      },
    ),
  };

  MzTableNavigation get _navigation {
    final shortcuts = _vimKeys ? _vim : null;
    final copy = _ownCopy ? _copy : const <Type, Action<Intent>>{};
    final rowActions = {...copy, ..._activateRow};
    return switch (_mode) {
      _Mode.rows => MzTableNavigation.rows(
        shortcuts: shortcuts,
        actions: rowActions,
      ),
      _Mode.cells => MzTableNavigation.cells(
        onCellActivate: _activate,
        shortcuts: shortcuts,
        actions: _ownCopy ? _copy : null,
      ),
      _Mode.cellsByRow => MzTableNavigation.cells(
        focusMode: MzCellFocusMode.row,
        shortcuts: shortcuts,
        actions: rowActions,
      ),
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final cursor = controller.cursor;

    /// Focuses row [index] (in [column], or the row itself).
    void focus(int index, [Object? column]) {
      if (_shown(index) case final e?) {
        cursor.focusCell(index, column, rowKey: data.keyOf(e));
      }
    }

    return GalleryPage(
      title: 'Keyboard navigation & cell cursor',
      description:
          'Click a cell, then drive the table with the keyboard. Cell mode '
          '(navigation: MzTableNavigation.cells()) moves a focused cell with '
          'the arrows, Tab / Shift+Tab, Home / End, Ctrl/Cmd+Home / End and '
          'Page Up / Down; Enter or F2 edits editor columns (Name, City, '
          'Salary, Rating, Department...), typing a letter starts editing '
          'with it, Escape cancels; Enter on ID reports MzCellActivate '
          '(onCellActivate). Row mode (MzTableNavigation.rows()) moves a '
          "focused row; Space selects, Enter runs the page's own activate "
          '(MzActivateIntent in actions). Arrow Up from the first row reaches '
          'the header (Left / Right move across header cells, Down returns to '
          'the rows): Enter or Space sorts, Shift+F10 or the ContextMenu key '
          'opens the column menu. Ctrl/Cmd+Z '
          "undoes edits (MzTableEditing.onUndo: the undo is the data's).",
      table: MzTable(
        delegate: data.rows,
        columns: data.columns,
        columnHiding: columnHiding,
        pinning: tablePinning,
        controller: controller,
        sorting: data.sorting,
        columnMenu: const MzColumnMenu(filterDialog: true, columnChooser: true),
        filtering: data.filtering(filterRow: false),
        navigation: _navigation,
        editing: data.editing(),
        selection: data.rowSelection(),
      ),
      below: EventLogView(log: _log, height: 96),
      controls: [
        ControlSection(
          title: 'Keyboard mode',
          children: [
            ChoiceControl<_Mode>(
              label: 'Mode',
              help: 'MzTable.navigation',
              value: _mode,
              options: const {
                _Mode.rows: 'rows (MzTableNavigation.rows)',
                _Mode.cells: 'cells (MzTableNavigation.cells)',
                _Mode.cellsByRow: 'cells, focusMode: row',
              },
              onChanged: (v) => setState(() => _mode = v),
            ),
            const HintControl(
              'Cell mode: arrows move · Tab / Shift+Tab next / previous '
              '(wraps rows) · Home / End row start / end · Ctrl/Cmd+Home / '
              'End first / last row · Page Up / Down · Enter / F2 edit (or '
              'MzCellActivate) · type to edit · Escape cancel / unfocus.\n'
              'Row mode: Arrow Up / Down · Page Up / Down · Home / End · '
              'Space select · Ctrl/Cmd+A select all · Enter MzCellActivate.\n'
              'Header (Arrow Up from the first row): Left / Right move · '
              'Enter / Space sort · Shift+F10 / ContextMenu key column menu.\n'
              'Editing: Ctrl/Cmd+Z undo · Ctrl/Cmd+Shift+Z / Y redo.',
            ),
          ],
        ),
        ControlSection(
          title: 'Key bindings',
          children: [
            SwitchControl(
              label: 'Vim keys (h j k l, g / Shift+G)',
              help:
                  'MzTableNavigation.shortcuts: {SingleActivator(keyJ): '
                  'MzMoveIntent(MzTableMove.down), ...}',
              value: _vimKeys,
              onChanged: (v) => setState(() => _vimKeys = v),
            ),
            SwitchControl(
              label: "The page's own copy",
              help:
                  'MzTableNavigation.actions: {MzCopyIntent: '
                  "CallbackAction(...)} replaces the table's copy",
              value: _ownCopy,
              onChanged: (v) => setState(() => _ownCopy = v),
            ),
          ],
        ),
        ControlSection(
          title: 'Focused row',
          children: [
            ActionsControl(
              actions: {
                'focusCell(first)': () => focus(0),
                'focusCell(10th)': () {
                  focus(9);
                  unawaited(controller.revealCell(9, 'id'));
                },
                'clear()': cursor.clear,
              },
            ),
            const HintControl(
              'The focused row paints only while the table has keyboard '
              'focus: click the table after a button.',
            ),
          ],
        ),
        ControlSection(
          title: 'Cell cursor',
          children: [
            ActionsControl(
              actions: {
                'focusCell(3rd, salary)': () => focus(2, 'salary'),
                'focusCell(3rd, row)': () => focus(2),
                'active: true (1st, name)': () {
                  if (_shown(0) case final e?) {
                    cursor.value = MzCellPosition(
                      row: 0,
                      rowKey: data.keyOf(e),
                      column: 'name',
                      active: true,
                    );
                  }
                },
                'endEdit()': controller.endEdit,
                'clear()': cursor.clear,
              },
            ),
            ReadoutControl(listenable: cursor, text: _readout),
          ],
        ),
      ],
    );
  }
}
