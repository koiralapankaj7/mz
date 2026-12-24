import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/rows/mz_table_tree.dart';

/// What a keyboard move reads of a table: its rows and shown columns as a
/// grid of places, and which places the focus may take.
///
/// A plain value of the table's reads (the delegate's row kinds, the row
/// styles' enabled bits, `MzTableNavigation.canActivate`), handed to the
/// pure [mzMoveCell], as `TextLayoutMetrics` is handed to `EditableText`'s
/// caret moves. Each read is made only for the rows a move passes, and of
/// those only for the ones [nextRow] does not pass over.
@immutable
class MzCellGrid {
  /// Creates an [MzCellGrid]: a grid of [rowCount] rows and [columnCount] shown
  /// columns.
  const MzCellGrid({
    required this.rowCount,
    required this.columnCount,
    required this.isRow,
    required this.canFocus,
    this.isGroup,
    this.nextRow,
    this.cellStart,
    this.treeAt,
    this.pageRows = 10,
    this.rtl = false,
    this.rowMode = false,
  });

  /// The delegate's rows.
  final int rowCount;

  /// The shown columns, in display order.
  final int columnCount;

  /// Whether row `index` is a data row the focus may take (an enabled
  /// data row).
  final bool Function(int index) isRow;

  /// Whether the cell of data row `row` in shown column `column` may take
  /// the focus.
  final bool Function(int row, int column) canFocus;

  /// Whether row `index` is a group row, where the plain moves stop (the
  /// row holds the focus, no cell does); null when they stop at none, as
  /// a range extension goes over them.
  final bool Function(int index)? isGroup;

  /// The first row from `index` on (itself included) in `step` that is one of
  /// the table's, as far as runs of rows tell, and with `focus` one that the
  /// focus may rest on; null for none.
  ///
  /// The rows it passes over are not asked about. Null: each one is.
  final int? Function(int index, int step, {required bool focus})? nextRow;

  /// The column a merged cell over `column` of data row `row` starts at
  /// (`MzCellGeometry.startOf`): Up and Down into a covered column land on the
  /// spanning cell.
  ///
  /// Null: every cell is its own.
  final int Function(int row, int column)? cellStart;

  /// The column of the cell over [column] in [row] ([cellStart]).
  int startOf(int row, int column) => cellStart?.call(row, column) ?? column;

  /// The place in a tree of row `index` (`MzTableDelegate.treeAt`), for
  /// the walks of row focus (Left to the parent, Right to the first
  /// child); null without a tree.
  final MzTreeNode? Function(int index)? treeAt;

  /// How many rows Page Up and Page Down move.
  final int pageRows;

  /// Whether the columns read from right to left (Left and Right swap).
  final bool rtl;

  /// Whether the focus rests on rows ([MzTableMove.nextCell] leaves).
  final bool rowMode;

  /// The next data row from [from] (itself included) in [step], also one closed
  /// to the focus, or -1.
  int itemRow(int from, int step) => rowWhere(from, step, isRow, focus: false);

  /// The next row from [from] (itself included) in [step] that [test]
  /// accepts, with [focus] one that the focus may rest on, or -1: the one walk
  /// over the rows.
  int rowWhere(
    int from,
    int step,
    bool Function(int index) test, {
    bool focus = true,
  }) {
    for (var i = from; i >= 0 && i < rowCount; i += step) {
      if (nextRow case final next?) {
        final to = next(i, step, focus: focus);
        assert(
          to == null || (to - i) * step >= 0,
          'the next row from $i lies the other way: $to',
        );
        if (to == null || to < 0 || to >= rowCount) return -1;
        i = step > 0 ? math.max(i, to) : math.min(i, to);
      }
      if (test(i)) return i;
    }
    return -1;
  }

  /// Returns whether row [index] is a group row the plain moves stop at.
  bool groupAt(int index) =>
      index >= 0 && index < rowCount && (isGroup?.call(index) ?? false);

  /// The next stop from [from] (itself included) in [step]: a data row
  /// whose cell in [column] may take the focus, or a group row; -1 for
  /// none.
  int rowWith(int from, int step, int column) => rowWhere(
    from,
    step,
    (i) => groupAt(i) || (isRow(i) && canFocus(i, startOf(i, column))),
  );

  /// The next group or data row from [from] (itself included) in [step],
  /// or -1.
  int groupOrRow(int from, int step) =>
      rowWhere(from, step, (i) => groupAt(i) || isRow(i));

  /// The nearest cell of row [row] from [column] in [step] that may take
  /// the focus, or null.
  (int, int)? inRow(int row, int column, int step) {
    if (row < 0 || row >= rowCount || !isRow(row)) return null;
    for (var c = column; c >= 0 && c < columnCount; c += step) {
      if (canFocus(row, c)) return (row, c);
    }
    return null;
  }

  /// The nearest cell from [row], [column] in reading order in [step] (the
  /// rest of the row, then the next rows) that may take the focus, or
  /// null.
  (int, int)? from(int row, int column, int step) {
    if (row < 0 || row >= rowCount) return null;
    var cell = inRow(row, column, step);
    if (cell != null) return cell;
    final edge = step > 0 ? 0 : columnCount - 1;
    rowWhere(row + step, step, (i) => (cell = inRow(i, edge, step)) != null);
    return cell;
  }
}

/// Where a move lands: the cell, and whether it was a move past the last
/// row (`MzCursorPastEnd`).
typedef MzCellMove = ({int row, int column, bool pastEnd});

/// The cell the move [key] takes the focus to from [row], [focused] (a data or
/// group row and a shown column's place) in [grid], or null when the move has
/// nowhere to go and the key should go on (Tab past the last cell).
///
/// A pure function, as `EditableText`'s caret moves are.
///
/// - Left / Right go to the next cell in the row that may take the focus
///   (swapped in right-to-left).
/// - Up / Down to the next row whose cell in the column may, or to a group
///   row between ([MzCellGrid.isGroup]).
/// - Page Up / Page Down by [MzCellGrid.pageRows].
/// - Home / End to the row's first / last cell; with the command key
///   ([MzTableMove.tableStart] / [MzTableMove.tableEnd]) to the table's.
/// - The command key with an arrow ([MzTableMove.firstRow],
///   [MzTableMove.lastRow], [MzTableMove.leftEdge],
///   [MzTableMove.rightEdge]) to the data's edge, as in a spreadsheet.
/// - Tab / Shift+Tab through the cells in reading order.
///
/// Nowhere to go (the edge): the focus stays.
///
/// With [between], the focused column does not show (the app hid it) and
/// keeps its place between its shown neighbors (`mzColumnPlaceOf`): the
/// cursor sits in the gap before shown place [focused]. The moves along
/// the row step from the gap (Right and Tab land on the column after it,
/// Left and Shift+Tab on the one before); the others go on in the column
/// after it.
MzCellMove? mzMoveCell(
  MzCellGrid grid,
  int row,
  int focused,
  MzTableMove key, {
  bool between = false,
}) {
  if (grid.rowCount <= 0 ||
      grid.columnCount <= 0 ||
      row < 0 ||
      row >= grid.rowCount ||
      (!between && (focused < 0 || focused >= grid.columnCount))) {
    return null;
  }
  var column = between ? math.min(focused, grid.columnCount - 1) : focused;
  // The first place along the row in [step]: the next one, or from a gap
  // the one beside it.
  int ahead(int step) =>
      !between ? column + step : (step > 0 ? focused : focused - 1);
  // Row focus has one stop per row: Home and End go to the first and last
  // row, the edges are the arrows'.
  final move = !grid.rowMode
      ? key
      : switch (key) {
          MzTableMove.rowStart => MzTableMove.tableStart,
          MzTableMove.rowEnd => MzTableMove.tableEnd,
          MzTableMove.leftEdge => MzTableMove.left,
          MzTableMove.rightEdge => MzTableMove.right,
          _ => key,
        };
  // A group row that holds the focus moves on its own.
  if (grid.groupAt(row)) return _groupMove(grid, row, column, move);
  // A cell the focus may no longer take (the app's new `canActivate`):
  // the keys go on from the next cell of its row that takes it.
  if (!grid.rowMode && !grid.canFocus(row, column)) {
    final cell = grid.inRow(row, column, 1) ?? grid.inRow(row, column, -1);
    if (cell != null) column = cell.$2;
  }
  final last = grid.columnCount - 1;
  (int, int)? target;
  int rowWith(int from, int step) => grid.rowWith(from, step, column);
  switch (move) {
    case MzTableMove.right || MzTableMove.left:
      final forward = (move == MzTableMove.right) != grid.rtl;
      if (grid.rowMode) {
        final to = _treeWalk(grid, row, forward: forward);
        return (row: to ?? row, column: column, pastEnd: false);
      }
      target = grid.inRow(row, ahead(forward ? 1 : -1), forward ? 1 : -1);
    case MzTableMove.down || MzTableMove.up:
      final step = move == MzTableMove.down ? 1 : -1;
      final next = rowWith(row + step, step);
      if (next >= 0) target = (next, column);
    case MzTableMove.pageDown || MzTableMove.pageUp:
      final down = move == MzTableMove.pageDown;
      final step = down ? 1 : -1;
      final aim = (row + step * grid.pageRows).clamp(0, grid.rowCount - 1);
      var next = rowWith(aim, -step);
      if (down ? next <= row : (next < 0 || next >= row)) {
        next = rowWith(row + step, step);
      }
      if (down ? next > row : (next >= 0 && next < row)) {
        target = (next, column);
      }
    case MzTableMove.rowStart || MzTableMove.rowEnd:
      final end = move == MzTableMove.rowEnd;
      target = grid.inRow(row, end ? last : 0, end ? -1 : 1);
    case MzTableMove.leftEdge || MzTableMove.rightEdge:
      final forward = (move == MzTableMove.rightEdge) != grid.rtl;
      target = grid.inRow(row, forward ? last : 0, forward ? -1 : 1);
    case MzTableMove.firstRow || MzTableMove.lastRow:
      target = _edgeRow(grid, column, last: move == MzTableMove.lastRow);
    case MzTableMove.tableStart || MzTableMove.tableEnd:
      final end = move == MzTableMove.tableEnd;
      final edge = end ? grid.rowCount - 1 : 0;
      final step = end ? -1 : 1;
      final col = end ? last : 0;
      final stop = grid.groupOrRow(edge, step);
      target = grid.rowMode
          ? _edgeRow(grid, column, last: end)
          : grid.groupAt(stop)
          ? (stop, col)
          : grid.from(grid.itemRow(edge, step), col, step);
    case MzTableMove.nextCell || MzTableMove.previousCell:
      if (grid.rowMode) return null;
      final step = move == MzTableMove.previousCell ? -1 : 1;
      target = grid.inRow(row, ahead(step), step);
      if (target == null) {
        final next = grid.itemRow(row + step, step);
        if (next >= 0) target = grid.from(next, step > 0 ? 0 : last, step);
      }
      // Past the last cell: the focus leaves the table.
      if (target == null) return null;
  }
  final towardEnd = _towardEnd.contains(move);
  // Nowhere to go: the focus stays in its row, on a cell it may take.
  target ??=
      grid.groupAt(row) || (grid.isRow(row) && grid.canFocus(row, column))
      ? (row, column)
      : grid.from(row, column, 1) ?? grid.from(row, column, -1);
  if (target == null) return null;
  final (r, at) = target;
  final c = grid.groupAt(r) ? at : grid.startOf(r, at);
  return (
    row: r,
    column: c,
    pastEnd: towardEnd && r == row && grid.itemRow(row + 1, 1) < 0,
  );
}

// The moves toward the table's end, the ones a move past the last row
// (`MzCursorPastEnd`) is made by.
const _towardEnd = {
  MzTableMove.down,
  MzTableMove.pageDown,
  MzTableMove.lastRow,
  MzTableMove.tableEnd,
};

// The keys on the focused group row at [index] (the keys go on in the
// shown column [column]): Up / Down, Page Up / Down and the table's
// start and end move as from a cell, to data and group rows; Tab and
// Shift+Tab to the next or previous data row's cells (past the last, the
// focus leaves); Home, End and Left / Right keep the row (the arrows
// fold it, `MzTableKeys.onFold`).
MzCellMove? _groupMove(
  MzCellGrid grid,
  int index,
  int column,
  MzTableMove move,
) {
  final last = grid.columnCount - 1;
  final count = grid.rowCount;
  var col = column;
  var step = 1;
  // From a group row a data row is a stop when any of its cells takes the
  // keys: the move lands on the first one ([from]), as the 1.x table's.
  int stop(int from, int step) => grid.rowWhere(
    from,
    step,
    (i) => grid.groupAt(i) || grid.inRow(i, 0, 1) != null,
  );

  final int target;
  switch (move) {
    case MzTableMove.right ||
        MzTableMove.left ||
        MzTableMove.rowStart ||
        MzTableMove.rowEnd ||
        MzTableMove.leftEdge ||
        MzTableMove.rightEdge:
      target = index;
    case MzTableMove.firstRow:
      target = stop(0, 1);
    case MzTableMove.lastRow:
      step = -1;
      target = stop(count - 1, -1);
    case MzTableMove.down:
      target = stop(index + 1, 1);
    case MzTableMove.up:
      step = -1;
      target = stop(index - 1, -1);
    case MzTableMove.pageDown:
      final to = stop(math.min(count - 1, index + grid.pageRows), -1);
      target = to > index ? to : stop(index + 1, 1);
    case MzTableMove.pageUp:
      step = -1;
      final to = stop(math.max(0, index - grid.pageRows), 1);
      target = to >= 0 && to < index ? to : stop(index - 1, -1);
    case MzTableMove.tableStart:
      if (!grid.rowMode) col = 0;
      target = grid.rowMode ? stop(0, 1) : grid.groupOrRow(0, 1);
    case MzTableMove.tableEnd:
      if (!grid.rowMode) col = last;
      step = -1;
      target = grid.rowMode
          ? stop(count - 1, -1)
          : grid.groupOrRow(count - 1, -1);
    case MzTableMove.nextCell || MzTableMove.previousCell:
      // Row focus: Tab leaves the table, as from a data row.
      if (grid.rowMode) return null;
      step = move == MzTableMove.previousCell ? -1 : 1;
      final next = grid.itemRow(index + step, step);
      // No cell that way: the focus leaves the table.
      if (next < 0) return null;
      col = step < 0 ? last : 0;
      target = next;
  }
  if (target < 0 || target == index) {
    return (
      row: index,
      column: column,
      pastEnd: _towardEnd.contains(move) && grid.itemRow(index + 1, 1) < 0,
    );
  }
  if (grid.groupAt(target) || grid.rowMode) {
    return (row: target, column: col, pastEnd: false);
  }
  final startCol = grid.startOf(target, col);
  final cell = grid.canFocus(target, startCol)
      ? (target, startCol)
      : grid.from(target, startCol, step) ?? grid.from(target, startCol, -step);
  return cell == null
      ? (row: index, column: column, pastEnd: false)
      : (row: cell.$1, column: cell.$2, pastEnd: false);
}

// Left / Right in row focus on the tree row at [row]: Right to an open
// branch's first child, Left to the row's parent ([forward] is the arrow
// along the reading direction); null when the arrow goes nowhere.
int? _treeWalk(MzCellGrid grid, int row, {required bool forward}) {
  final treeAt = grid.treeAt;
  final node = treeAt?.call(row);
  if (treeAt == null || node == null) return null;
  if (forward) {
    final next = row + 1;
    return node.hasChildren &&
            node.expanded &&
            next < grid.rowCount &&
            (treeAt(next)?.depth ?? 0) > node.depth &&
            grid.isRow(next)
        ? next
        : null;
  }
  for (var at = row - 1; node.depth > 0 && at >= 0; at--) {
    if (treeAt(at) case final up? when up.depth < node.depth) {
      return grid.isRow(at) ? at : null;
    }
  }
  return null;
}

// The first ([last] false) or last row whose cell in [column] takes the
// focus, a group row included, or null.
(int, int)? _edgeRow(MzCellGrid grid, int column, {required bool last}) =>
    switch (grid.rowWith(last ? grid.rowCount - 1 : 0, last ? -1 : 1, column)) {
      -1 => null,
      final r => (r, column),
    };

/// Where the focus comes in on the first key (no focused cell yet, or its
/// row or column gone), one rule for every table: row [row] (the focused
/// row, else the topmost row the viewport shows, a stuck group row
/// included) when it takes the focus, a group row as a row and a data row
/// at its nearest cell from [column]; else the nearest row below it that
/// does, else above.
(int, int)? mzEntryCell(MzCellGrid grid, int row, int column) {
  if (grid.rowCount == 0 || grid.columnCount == 0) return null;
  final at = row.clamp(0, grid.rowCount - 1);
  final c = column.clamp(0, grid.columnCount - 1);
  (int, int)? cell;
  bool enters(int i) {
    cell = grid.groupAt(i)
        ? (i, c)
        : grid.inRow(i, c, 1) ?? grid.inRow(i, c, -1);
    return cell != null;
  }

  if (grid.rowWhere(at, 1, enters) < 0) grid.rowWhere(at - 1, -1, enters);
  return cell;
}
