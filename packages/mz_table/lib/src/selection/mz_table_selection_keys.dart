import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/editing/mz_table_edit_actions.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';

/// The selection of a table's keys (`MzTableSelection`), mixed into the keys'
/// State as `EditableTextState` mixes in its role parts: the ranges a key or a
/// drag makes and their report, select all (rows or cells), the focused
/// column's selection, and which row Space and Shift+arrow select.
///
/// Each reports through the table's `MzTableSelection` callbacks, from the
/// input handler that asked.
@internal
mixin MzTableSelectionKeys on State<MzTableKeys>, MzTableEditActions {
  @override
  bool get cellsSelectable => MzRangeSelect.selectsCells(
    widget.selection,
    rowFocus: widget.navigation?.focusMode == MzCellFocusMode.row,
  );

  @override
  bool get rangesSelectable =>
      cellsSelectable &&
      (widget.selection?.cellSelection?.range ?? false) &&
      widget.selection?.cellSelection?.mode == MzSelectionMode.multi;

  @override
  void reportRange(
    List<MzCellRange> before, {
    bool columns = false,
    SelectionChangedCause cause = SelectionChangedCause.keyboard,
  }) => MzRangeSelect.report(
    widget.selection,
    widget.controller.range,
    before,
    widget.delegate.rowCount,
    columns: columns,
    geometry: widget.geometry,
    solution: widget.solvedColumns,
    cause: cause,
  );

  /// Returns whether the cell of [row] in [column] is selected: in a range as
  /// the table shows it (a merged cell at its edge whole), in a selected column
  /// or selected by itself.
  ///
  /// A right click there keeps the selection.
  bool cellSelected(int row, Object column) {
    final range = widget.controller.range;
    if (range.isColumnSelected(column) || range.isCellSelected(row, column)) {
      return true;
    }
    final leaves = widget.leaves;
    final at = leaves.indexWhere((c) => c.id == column);
    return mzShownRanges(
      range.ranges,
      widget.delegate.rowCount,
      widget.geometry,
      widget.solvedColumns,
    ).any(
      (r) => switch (r.rectIn(leaves, widget.plan.allLeaves)) {
        (final r0, final r1, final c0, final c1) =>
          row >= r0 && row <= r1 && at >= c0 && at <= c1,
        null => false,
      },
    );
  }

  // ---- Rows ---------------------------------------------------------------

  /// Whether the keys select rows (Space, Shift+arrow): a row selection
  /// and the table's row selection input.
  @protected
  bool get keysSelectRows =>
      widget.rowSelection != null &&
      (widget.selection?.selectsRows ?? false) &&
      widget.selection!.onChanged != null;

  /// Whether Shift+arrow extends the row selection: in row focus, or with
  /// no cells selected beside the rows; in cell focus, the cells beside
  /// the rows ([MzTableSelection.cells]) take it and the rows stay.
  @protected
  bool get extendsRows =>
      widget.navigation?.focusMode == MzCellFocusMode.row || !cellsSelectable;

  /// The data row Space toggles: the cursor's, when enabled; null on a
  /// cell that takes typing in cell focus (an editor, with no checkbox
  /// column), where Space types into it (as in the 1.x table).
  @protected
  int? toggledRow() {
    final at = keysSelectRows ? cursorAt() : null;
    if (at == null) return null;
    final (row, column) = at;
    if (!widget.delegate.rowKindAt(row).isRow || !rowEnabled(row)) return null;
    if (widget.navigation?.focusMode == MzCellFocusMode.cell &&
        widget.selection!.checkboxColumn == null &&
        widget.editing != null &&
        editsAt(row, widget.leaves[column].id)) {
      return null;
    }
    return row;
  }

  @protected
  void toRangeEnd() {
    final range = cellsSelectable ? widget.controller.range.range : null;
    if (range == null) return;
    final leaves = widget.leaves;
    final end = leaves.indexWhere((c) => c.id == range.focusColumn);
    final start = leaves.indexWhere((c) => c.id == range.anchorColumn);
    if (end < 0 ||
        start < 0 ||
        range.focusRow < 0 ||
        range.focusRow >= widget.delegate.rowCount ||
        !widget.delegate.rowKindAt(range.focusRow).isRow) {
      return;
    }
    if (cursorAt() case (final row, final column)) {
      bool within(int v, int a, int b) =>
          v >= math.min(a, b) && v <= math.max(a, b);
      if ((row == range.focusRow && column == end) ||
          !within(row, range.anchorRow, range.focusRow) ||
          !within(column, start, end)) {
        return;
      }
    }
    focusCell(range.focusRow, end);
  }

  void dragToCell(int row, Object column) {
    if (!cellsSelectable ||
        !(widget.selection?.cellSelection?.range ?? false) ||
        row < 0 ||
        row >= widget.delegate.rowCount) {
      return;
    }
    final leaf = leafOf(column);
    if (leaf == null) return;
    var end = column;
    if (isFeatureColumn(leaf)) {
      final beside = dataColumnAt(widget.leaves.indexOf(leaf));
      if (beside == null) return;
      end = widget.leaves[beside].id;
    }
    final ranges = widget.controller.range;
    final before = ranges.ranges.toList();
    ranges.extendRange(row, end);
    if (mounted) reportRange(before, cause: SelectionChangedCause.drag);
  }

  // ---- Select all, select the column --------------------------------------

  /// Whether select all selects rows: multiple row selection with rows to
  /// select (the 1.x table's `selectsRows` branch of [selectAll]).
  @protected
  bool get selectsAllRows =>
      widget.rowSelection?.selectAllEnabled(
        widget.selection,
        widget.delegate,
        widget.style,
      ) ??
      false;

  /// Whether Ctrl/Cmd+A selects anything: a table that selects rows asks
  /// for every row ([selectsAllRows]; none in single mode, its cells
  /// kept), any other every data cell.
  @protected
  bool get canSelectAll => widget.selection?.selectsRows ?? false
      ? selectsAllRows
      : rangesSelectable &&
            widget.delegate.rowCount > 0 &&
            widget.leaves.any((c) => !isFeatureColumn(c));

  /// Ctrl/Cmd+A: every row ([selectsAllRows]), else every data cell.
  @protected
  void selectAll() {
    if (widget.selection?.selectsRows ?? false) {
      if (selectsAllRows) _selectAllRows();
      return;
    }
    // Every data cell: the feature columns hold no data.
    final leaves = [
      for (final c in widget.leaves)
        if (!isFeatureColumn(c)) c,
    ];
    if (leaves.isEmpty || widget.delegate.rowCount == 0) return;
    final ranges = widget.controller.range;
    final before = ranges.ranges.toList();
    MzRangeSelect.selectAll(ranges, leaves);
    reportRange(before);
  }

  void _selectAllRows() {
    final selection = widget.selection!;
    final change = MzRowSelect.selectAllRows(selection);
    if (change == null) return;
    selection.onChanged?.call(change);
    final live = mounted ? widget.selection : null;
    if (live == null ||
        defaultTargetPlatform != TargetPlatform.iOS ||
        !WidgetsBinding.instance.semanticsEnabled) {
      return;
    }
    final label = MzTableLocalizations.of(context).selectedRowCount(
      MzRowSelect.selectableCount(
        live,
        widget.rowSelection!.rowsOf(widget.delegate, widget.style),
      ),
    );
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        label,
        Directionality.of(context),
      ),
    );
  }

  MzColumn? get _selectableColumn {
    if (!(widget.selection?.cellSelection?.columns ?? false)) return null;
    final at = cursorAt();
    if (at == null) return null;
    final col = widget.leaves[at.$2];
    return !isFeatureColumn(col) && col.actions.contains(MzColumnAction.select)
        ? col
        : null;
  }

  /// Whether Ctrl/Cmd+Space may select the cursor's column.
  @protected
  bool get canSelectColumn => _selectableColumn != null;

  /// Ctrl/Cmd+Space: selects the cursor's column.
  @protected
  void selectColumn() {
    final col = _selectableColumn;
    if (col == null) return;
    final mode = widget.selection!.cellSelection!.mode;
    final ranges = widget.controller.range;
    final before = ranges.ranges.toList();
    if (ranges.ranges.isNotEmpty) ranges.clearRanges();
    if ((ranges.selectColumn(col.id, mode: mode) || before.isNotEmpty) &&
        mounted) {
      reportRange(before, columns: true);
    }
  }
}

/// Ctrl/Cmd+Space (with or without Shift) selects the focused column,
/// while the selection takes whole columns.
@internal
const Map<ShortcutActivator, Intent> mzColumnSelectKeys = {
  SingleActivator(LogicalKeyboardKey.space, control: true):
      MzSelectColumnIntent(),
  SingleActivator(LogicalKeyboardKey.space, meta: true): MzSelectColumnIntent(),
  SingleActivator(LogicalKeyboardKey.space, control: true, shift: true):
      MzSelectColumnIntent(),
  SingleActivator(LogicalKeyboardKey.space, meta: true, shift: true):
      MzSelectColumnIntent(),
};
