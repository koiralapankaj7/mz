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
import 'package:mz_table/src/selection/mz_selection_resolution.dart';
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

  /// The user's input on the cells.
  MzRangeSelect get rangeInput => MzRangeSelect(
    widget.selection,
    widget.controller.range,
    plan: widget.plan,
    rows: widget.delegate,
    geometry: widget.geometry,
    solution: widget.solvedColumns,
  );

  @override
  void reportRange(
    List<MzCellRange> before, {
    SelectionChangedCause cause = SelectionChangedCause.keyboard,
  }) => rangeInput.report(before, cause: cause);

  /// Returns whether the cell of [row] in [column] (without one, any cell of
  /// [row]) is in a range as the table shows it.
  bool cellSelected(int row, Object? column) =>
      resolveRanges(widget.controller.range.ranges).contains(row, column);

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
    final ranges = widget.controller.range;
    if (!cellsSelectable ||
        !(widget.selection?.cellSelection?.range ?? false) ||
        ranges.isCut ||
        row < 0 ||
        row >= widget.delegate.rowCount) {
      return;
    }
    final beside = dataColumnAt(
      widget.leaves.indexWhere((c) => c.id == column),
    );
    if (beside == null) return;
    final before = ranges.ranges;
    rangeInput.press(row, widget.leaves[beside].id, extend: true, add: false);
    if (mounted) reportRange(before, cause: SelectionChangedCause.drag);
  }

  /// A press on the cell of [row] in the selectable [column] while the cursor
  /// is at [focused].
  @protected
  void pressRange(
    int row,
    Object column,
    (int, int)? focused, {
    required bool extend,
    required bool add,
  }) {
    final multi = widget.selection!.cellSelection!.mode == .multi;
    if (add && !extend && multi && cellSelected(row, column)) {
      return rangeInput.takeOut(row, _cellColumns(row, column));
    }
    final from = switch (focused) {
      (final row, final at) when dataColumnAt(at) == at => (
        row,
        widget.leaves[at].id,
      ),
      _ => null,
    };
    rangeInput.press(row, column, extend: extend, add: add, from: from);
  }

  // The columns the cell of [row] at [column] lies over: more than its own when
  // merged.
  Set<Object> _cellColumns(int row, Object column) {
    Object cellOf(Object id) =>
        widget.geometry?.cellColumnOf(
          row,
          id,
          solution: widget.solvedColumns,
        ) ??
        id;
    final cell = cellOf(column);
    return {
      for (final c in widget.leaves)
        if (cellOf(c.id) == cell) c.id,
    };
  }

  /// The ranges Escape leaves: the focused cell (without one, the active
  /// range's first), or none where cells are not selected by themselves; `null`
  /// when they are that already.
  @protected
  List<MzCellRange>? reducedRanges() {
    final ranges = widget.controller.range.ranges;
    if (ranges.isEmpty) return null;
    final at = cursorAt();
    final column = at == null ? null : dataColumnAt(at.$2);
    final cell = column == null || !widget.delegate.rowKindAt(at!.$1).isRow
        ? MzCellRange.cell(ranges.last.anchorRow, ranges.last.anchorColumn)
        : MzCellRange.cell(at.$1, widget.leaves[column].id);
    final next = [if (cellsSelectable) cell];
    return listEquals(next, ranges) ? null : next;
  }

  /// Escape on the ranges.
  @protected
  void reduceRanges() {
    final before = widget.controller.range.ranges;
    if (reducedRanges() case final next?) {
      widget.controller.range.put(next, on: widget.delegate);
      if (mounted) reportRange(before);
    }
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
            widget.leaves.any(MzSelectionResolution.takesColumn);

  /// Ctrl/Cmd+A: every row ([selectsAllRows]), else every data cell.
  @protected
  void selectAll() {
    if (widget.selection?.selectsRows ?? false) {
      if (selectsAllRows) _selectAllRows();
      return;
    }
    if (!canSelectAll) return;
    final before = widget.controller.range.ranges;
    rangeInput.selectAll();
    if (mounted) reportRange(before);
  }

  void _selectAllRows() {
    widget.rowSelection!.selectAllByKey(
      widget.selection!,
      widget.delegate,
      widget.style,
    );
    final live = mounted ? widget.selection : null;
    if (live == null ||
        defaultTargetPlatform != TargetPlatform.iOS ||
        !WidgetsBinding.instance.semanticsEnabled) {
      return;
    }
    final label = MzTableLocalizations.of(context).selectedRowCount(
      MzRowSelect.selectAllCount(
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
    return MzSelectionResolution.takesColumn(col) ? col : null;
  }

  /// Whether Ctrl/Cmd+Space may select the cursor's column.
  @protected
  bool get canSelectColumn => _selectableColumn != null;

  /// Ctrl/Cmd+Space: selects the cursor's column.
  @protected
  void selectColumn() {
    final col = _selectableColumn;
    if (col == null) return;
    final before = widget.controller.range.ranges;
    rangeInput.selectColumn(col.id);
    if (mounted) reportRange(before);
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
