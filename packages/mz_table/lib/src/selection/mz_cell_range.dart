/// @docImport 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';

// The highlighted cells of a table are screen state, as the selection of a
// text field is: rectangles between an anchor and an extent cell, each a
// row index and a column id, and whole columns. They are kept at their
// address. When the rows change (a sort, a filter, rows inserted) a range
// stays where it is, as in a spreadsheet; the table clamps it to the rows
// and the shown columns each time it reads it. Only the user, or the app
// through the controller, ends it.

/// An immutable rectangular range of cells spanning from an anchor cell
/// ([anchorRow], [anchorColumn]) to a focus endpoint ([focusRow],
/// [focusColumn]).
///
/// Mirrors [TextSelection]'s base and extent model: extending a range with
/// Shift+arrow or a drag updates [focusRow] and [focusColumn] while keeping
/// the anchor fixed. Stored coordinates are unclamped; the table clamps them
/// against the active row count and visible columns whenever it paints,
/// copies, or reports ranges via [clampTo] and [rectIn].
///
/// ```dart
/// const range = MzCellRange(0, 'name', 4, 'total');
/// final extended = range.withFocus(6, 'status');
/// final clamped = extended.clampTo(5);
/// ```
///
/// See also:
///
///  * [MzCellRangeController], which manages active ranges, whole columns, and
///    individual cells.
///  * [MzTableSelection.cells], which enables cell range selection on a table.
@immutable
class MzCellRange {
  /// Creates an [MzCellRange] from ([anchorRow], [anchorColumn]) to
  /// ([focusRow], [focusColumn]).
  const MzCellRange(
    this.anchorRow,
    this.anchorColumn,
    this.focusRow,
    this.focusColumn,
  );

  /// Creates an [MzCellRange] covering the single cell at [row] in [column].
  const MzCellRange.cell(int row, Object column)
    : this(row, column, row, column);

  /// Sentinel row index (`9007199254740991`, `2^53 - 1`) representing the end
  /// of any table for select-all ranges.
  ///
  /// Clamped to `rowCount - 1` by [clampTo] whenever the table reads the
  /// range.
  static const int lastRow = 9007199254740991;

  /// The delegate row index where the range started.
  final int anchorRow;

  /// The column identifier where the range started.
  final Object anchorColumn;

  /// The delegate row index to which the range currently extends.
  final int focusRow;

  /// The column identifier to which the range currently extends.
  final Object focusColumn;

  /// The ordered `(firstRow, lastRow)` pair spanning [anchorRow] and
  /// [focusRow], inclusive.
  (int, int) get rows =>
      anchorRow <= focusRow ? (anchorRow, focusRow) : (focusRow, anchorRow);

  /// Returns a new [MzCellRange] keeping this range's anchor and moving its
  /// focus endpoint to [row] in [column].
  MzCellRange withFocus(int row, Object column) =>
      MzCellRange(anchorRow, anchorColumn, row, column);

  /// Returns this range clamped to `[0, rowCount - 1]`, or `null` when
  /// [rowCount] is less than or equal to `0`.
  ///
  /// Returns `this` unchanged when both [anchorRow] and [focusRow] are already
  /// within bounds.
  MzCellRange? clampTo(int rowCount) {
    if (rowCount <= 0) return null;
    final last = rowCount - 1;
    if (anchorRow >= 0 &&
        anchorRow <= last &&
        focusRow >= 0 &&
        focusRow <= last) {
      return this;
    }
    return MzCellRange(
      anchorRow.clamp(0, last),
      anchorColumn,
      focusRow.clamp(0, last),
      focusColumn,
    );
  }

  /// Resolves this range's row bounds and visible column indices within
  /// [leaves], returning `(firstRow, lastRow, firstColumn, lastColumn)` or
  /// `null` if no visible column falls inside the range.
  ///
  /// When [all] is provided (all leaf columns including hidden ones), an
  /// endpoint on a hidden column resolves to its position between neighboring
  /// visible columns. Defaults to [leaves] when [all] is `null`.
  (int, int, int, int)? rectIn(List<MzColumn> leaves, [List<MzColumn>? all]) {
    final a = mzColumnPlaceOf(anchorColumn, leaves, all ?? leaves);
    final b = mzColumnPlaceOf(focusColumn, leaves, all ?? leaves);
    if (a == null || b == null) return null;
    final first = math.min(a.$2, b.$2);
    final last = math.max(a.$1, b.$1);
    if (first > last) return null;
    final (r0, r1) = rows;
    return (r0, r1, first, last);
  }

  @override
  bool operator ==(Object other) =>
      other is MzCellRange &&
      other.anchorRow == anchorRow &&
      other.anchorColumn == anchorColumn &&
      other.focusRow == focusRow &&
      other.focusColumn == focusColumn;

  @override
  int get hashCode =>
      Object.hash(anchorRow, anchorColumn, focusRow, focusColumn);

  @override
  String toString() =>
      'MzCellRange($anchorRow/$anchorColumn → $focusRow/$focusColumn)';
}

/// A [ChangeNotifier] holding the active cell ranges, selected whole columns,
/// and individually selected cells of an [MzTable] or [MzSliverTable].
///
/// Stores raw addresses without clamping to a particular table; tables clamp
/// ranges to their active rows and visible columns at paint, copy, and report
/// time via [MzCellRange.clampTo] and [MzCellRange.rectIn]. Programmatic
/// updates notify listeners without triggering
/// [MzTableSelection.onRangeChanged]; that callback fires only in response to
/// user input.
///
/// Callers that instantiate an [MzCellRangeController] directly are
/// responsible for calling [dispose] when finished. When accessed through
/// [MzTableController.range], [MzTableController.dispose] disposes it.
///
/// ```dart
/// final controller = MzCellRangeController();
/// controller
///   ..startRange(0, 'name')
///   ..extendRange(3, 'total')
///   ..selectColumn('status');
/// controller.dispose();
/// ```
///
/// See also:
///
///  * [MzCellRange], which represents a single rectangular cell range.
///  * [MzTableController.range], which exposes this controller on a table
///    controller.
///  * [MzTableSelection.cells], which enables cell range selection.
class MzCellRangeController extends ChangeNotifier {
  /// Creates an empty [MzCellRangeController].
  MzCellRangeController();

  List<MzCellRange> _ranges = <MzCellRange>[];
  Set<Object> _columns = <Object>{};
  Set<(int, Object)> _cells = <(int, Object)>{};
  MzTableVicinity? _columnAnchor;

  /// An unmodifiable view of the stored [MzCellRange]s, ordered oldest first,
  /// without clamping.
  List<MzCellRange> get ranges => UnmodifiableListView(_ranges);

  /// The most recently started (active) [MzCellRange], or `null` when [ranges]
  /// is empty.
  MzCellRange? get range => _ranges.lastOrNull;

  /// An unmodifiable view of the selected whole-column identifiers.
  Set<Object> get columns => UnmodifiableSetView(_columns);

  /// An unmodifiable view of individually selected `(row, column)` cell pairs.
  Set<(int, Object)> get cells => UnmodifiableSetView(_cells);

  /// Whether no ranges, columns, or individual cells are selected.
  bool get isEmpty => _ranges.isEmpty && _columns.isEmpty && _cells.isEmpty;

  /// Whether at least one range, whole column, or individual cell is selected.
  bool get hasSelection => !isEmpty;

  /// Returns the exact de-duplicated count of selected cells across [columns],
  /// [ranges], and [cells] within a table of [rowCount] rows and visible
  /// [columnOrder].
  ///
  /// Whole columns in [columns] that appear in [columnOrder] contribute all
  /// [rowCount] rows and subsume overlapping ranges or individual cells in
  /// those columns. Ranges in [ranges] are clamped to `[0, rowCount - 1]` via
  /// [MzCellRange.clampTo] and span columns between their anchor and focus in
  /// [columnOrder]; ranges referencing columns outside [columnOrder] are
  /// ignored. Individual entries in [cells] outside `[0, rowCount - 1]` or
  /// outside [columnOrder] are ignored.
  int cellCount({required int rowCount, required List<Object> columnOrder}) {
    if (rowCount <= 0 || columnOrder.isEmpty || isEmpty) return 0;
    final colIndex = <Object, int>{};
    for (final id in columnOrder) {
      colIndex.putIfAbsent(id, () => colIndex.length);
    }
    final wholeCols = <int>{};
    for (final id in _columns) {
      if (colIndex[id] case final c?) wholeCols.add(c);
    }
    var total = wholeCols.length * rowCount;
    if (_ranges.isEmpty && _cells.isEmpty) return total;

    final byCol = <int, List<(int, int)>>{};
    for (final range in _ranges) {
      final clamped = range.clampTo(rowCount);
      if (clamped == null) continue;
      final a = colIndex[clamped.anchorColumn];
      final b = colIndex[clamped.focusColumn];
      if (a == null || b == null) continue;
      final (r0, r1) = clamped.rows;
      final (c0, c1) = a <= b ? (a, b) : (b, a);
      for (var c = c0; c <= c1; c++) {
        if (!wholeCols.contains(c)) {
          (byCol[c] ??= []).add((r0, r1));
        }
      }
    }
    for (final (row, col) in _cells) {
      if (row < 0 || row >= rowCount) continue;
      final c = colIndex[col];
      if (c == null || wholeCols.contains(c)) continue;
      (byCol[c] ??= []).add((row, row));
    }
    for (final intervals in byCol.values) {
      if (intervals.length == 1) {
        final (start, end) = intervals.first;
        total += end - start + 1;
        continue;
      }
      intervals.sort((a, b) => a.$1.compareTo(b.$1));
      var (start, end) = intervals.first;
      for (var i = 1; i < intervals.length; i++) {
        final (s, e) = intervals[i];
        if (s <= end + 1) {
          if (e > end) end = e;
        } else {
          total += end - start + 1;
          start = s;
          end = e;
        }
      }
      total += end - start + 1;
    }
    return total;
  }

  /// Returns whether the whole column identified by [id] is selected.
  bool isColumnSelected(Object id) => _columns.contains(id);

  /// Returns whether the cell at [row] in [column] is individually selected in
  /// [cells].
  bool isCellSelected(int row, Object column) => _cells.contains((row, column));

  /// Whether a row-checkbox selection was made more recently than any cell
  /// range/column/cell selection, so clipboard actions prefer selected rows.
  @internal
  bool preferRows = false;

  /// Starts a single-cell range at [row] in [column].
  ///
  /// When [add] is `true`, appends the new range alongside existing [ranges];
  /// otherwise replaces all existing [ranges].
  void startRange(int row, Object column, {bool add = false}) {
    preferRows = false;
    if (!add) return setRange(MzCellRange.cell(row, column));
    _ranges.add(MzCellRange.cell(row, column));
    notifyListeners();
  }

  /// Extends the active [range] to [row] in [column], or starts a new
  /// single-cell range there if [ranges] is empty.
  void extendRange(int row, Object column) {
    preferRows = false;
    if (_ranges.isEmpty) return startRange(row, column);
    final next = _ranges.last.withFocus(row, column);
    if (next == _ranges.last) return;
    _ranges.last = next;
    notifyListeners();
  }

  /// Replaces all stored [ranges] with [range] as the sole active range.
  void setRange(MzCellRange range) {
    preferRows = false;
    if (_ranges.length == 1 && _ranges.first == range) return;
    _ranges
      ..clear()
      ..add(range);
    notifyListeners();
  }

  // Replaces ranges and clears column/individual cell selections in one
  // notification (used by plain user cell-selection gestures).
  void _replaceWithRange(MzCellRange range) {
    preferRows = false;
    if (_ranges.length == 1 &&
        _ranges.first == range &&
        _columns.isEmpty &&
        _cells.isEmpty) {
      return;
    }
    _ranges
      ..clear()
      ..add(range);
    if (_columns.isNotEmpty) {
      _columns = _columns.length > 64 ? <Object>{} : (_columns..clear());
      _columnAnchor = null;
    }
    if (_cells.isNotEmpty) {
      _cells = _cells.length > 64 ? <(int, Object)>{} : (_cells..clear());
    }
    notifyListeners();
  }

  /// Adjusts stored ranges after a column reorder from [previousOrder] to
  /// [currentOrder] so moving a column never expands a range over columns that
  /// were never selected.
  @internal
  void reconcileColumnOrder(
    List<Object> previousOrder,
    List<Object> currentOrder,
  ) {
    if (_ranges.isEmpty || listEquals(previousOrder, currentOrder)) return;
    final oldIdx = {
      for (var i = 0; i < previousOrder.length; i++) previousOrder[i]: i,
    };
    final newIdx = {
      for (var i = 0; i < currentOrder.length; i++) currentOrder[i]: i,
    };
    var changed = false;
    final updated = <MzCellRange>[];
    for (final r in _ranges) {
      if (r.anchorColumn == r.focusColumn) {
        updated.add(r);
        continue;
      }
      final oa = oldIdx[r.anchorColumn];
      final ob = oldIdx[r.focusColumn];
      final na = newIdx[r.anchorColumn];
      final nb = newIdx[r.focusColumn];
      if (oa == null || ob == null || na == null || nb == null) {
        updated.add(r);
        continue;
      }
      // Keep full-table select-all intact.
      if (r.focusRow == MzCellRange.lastRow &&
          r.anchorRow == 0 &&
          ((oa == 0 && ob == previousOrder.length - 1) ||
              (ob == 0 && oa == previousOrder.length - 1))) {
        updated.add(
          MzCellRange(
            0,
            currentOrder.first,
            MzCellRange.lastRow,
            currentOrder.last,
          ),
        );
        changed = true;
        continue;
      }
      final (oLo, oHi) = oa <= ob ? (oa, ob) : (ob, oa);
      final (nLo, nHi) = na <= nb ? (na, nb) : (nb, na);
      final oldSpan = {
        for (var i = oLo; i <= oHi; i++) previousOrder[i],
      };
      var expanded = false;
      for (var i = nLo; i <= nHi; i++) {
        if (!oldSpan.contains(currentOrder[i])) {
          expanded = true;
          break;
        }
      }
      if (!expanded) {
        updated.add(r);
        continue;
      }
      changed = true;
      // Split into contiguous runs of only the originally selected columns.
      var runStart = -1;
      for (var i = 0; i <= currentOrder.length; i++) {
        final inOld =
            i < currentOrder.length && oldSpan.contains(currentOrder[i]);
        if (inOld) {
          if (runStart < 0) runStart = i;
        } else if (runStart >= 0) {
          updated.add(
            MzCellRange(
              r.anchorRow,
              currentOrder[runStart],
              r.focusRow,
              currentOrder[i - 1],
            ),
          );
          runStart = -1;
        }
      }
    }
    if (!changed) return;
    _ranges
      ..clear()
      ..addAll(updated);
  }

  /// Removes all stored [ranges] while preserving [columns] and [cells].
  void clearRanges() {
    if (_ranges.isEmpty) return;
    _ranges.clear();
    notifyListeners();
  }

  /// Selects, deselects, or toggles the cell at [row] in [column] in [cells]
  /// according to [mode], returning whether the selection changed.
  ///
  /// Passing `true` for [selected] selects the cell, `false` deselects it, and
  /// `null` toggles its current state. Defaults to [MzSelectionMode.multi].
  bool selectCell(
    int row,
    Object column, {
    bool? selected,
    MzSelectionMode mode = MzSelectionMode.multi,
  }) {
    preferRows = false;
    return _apply(_cells, mode, (row, column), selected);
  }

  /// Selects, deselects, or toggles the whole column identified by [id] in
  /// [columns] according to [mode], returning whether the selection changed.
  ///
  /// Passing `true` for [selected] selects the column, `false` deselects it,
  /// and `null` toggles its current state. Defaults to
  /// [MzSelectionMode.multi].
  bool selectColumn(
    Object id, {
    bool? selected,
    MzSelectionMode mode = MzSelectionMode.multi,
  }) {
    preferRows = false;
    final changed = _apply(_columns, mode, id, selected);
    if (changed) {
      if (_columns.contains(id)) {
        _columnAnchor = MzTableVicinity(row: 0, column: id);
      } else if (_columnAnchor?.column == id) {
        _columnAnchor = _columns.isEmpty
            ? null
            : MzTableVicinity(row: 0, column: _columns.last);
      }
    }
    return changed;
  }

  /// Clears all selected [ranges], [columns], and [cells].
  void clear() {
    if (isEmpty) return;
    _ranges = _ranges.length > 64 ? <MzCellRange>[] : (_ranges..clear());
    _columns = _columns.length > 64 ? <Object>{} : (_columns..clear());
    _cells = _cells.length > 64 ? <(int, Object)>{} : (_cells..clear());
    _columnAnchor = null;
    notifyListeners();
  }

  // Replaces, toggles, or Shift-extends selected columns in one notification,
  // clearing cell ranges/individual cells so column selection takes effect.
  bool _tapColumn(
    Object id, {
    required bool add,
    required MzSelectionMode mode,
    bool extend = false,
    List<Object>? columnOrder,
  }) {
    if (mode == MzSelectionMode.none) return false;
    preferRows = false;
    final hadOther = _ranges.isNotEmpty || _cells.isNotEmpty;
    void dropOther() {
      if (_ranges.isNotEmpty) {
        _ranges = _ranges.length > 64 ? <MzCellRange>[] : (_ranges..clear());
      }
      if (_cells.isNotEmpty) {
        _cells = _cells.length > 64 ? <(int, Object)>{} : (_cells..clear());
      }
    }

    if (extend && mode == MzSelectionMode.multi && columnOrder != null) {
      final anchorId = _columnAnchor?.column ?? _columns.lastOrNull;
      final from = anchorId == null ? -1 : columnOrder.indexOf(anchorId);
      final to = columnOrder.indexOf(id);
      if (from >= 0 && to >= 0) {
        final (lo, hi) = from <= to ? (from, to) : (to, from);
        final range = columnOrder.sublist(lo, hi + 1);
        if (!add) {
          if (!hadOther &&
              _columns.length == range.length &&
              range.every(_columns.contains)) {
            return false;
          }
          dropOther();
          _columns = _columns.length > 64 ? <Object>{} : (_columns..clear());
          _columns.addAll(range);
        } else {
          final before = _columns.length;
          dropOther();
          _columns.addAll(range);
          if (!hadOther && _columns.length == before) return false;
        }
        _columnAnchor ??= MzTableVicinity(row: 0, column: anchorId!);
        notifyListeners();
        return true;
      }
    }
    if (add) {
      dropOther();
      final changed = _apply(_columns, mode, id, null);
      if (changed) {
        _columnAnchor = _columns.contains(id)
            ? MzTableVicinity(row: 0, column: id)
            : (_columns.isEmpty
                  ? null
                  : MzTableVicinity(row: 0, column: _columns.last));
      } else if (hadOther) {
        notifyListeners();
      }
      return changed || hadOther;
    }
    dropOther();
    final had = _columns.contains(id);
    _columns = _columns.length > 64 ? <Object>{} : (_columns..clear());
    if (!had) {
      _columns.add(id);
      _columnAnchor = MzTableVicinity(row: 0, column: id);
    } else {
      _columnAnchor = null;
    }
    notifyListeners();
    return true;
  }

  // A narrower mode than the one [set] was filled under trims it at the
  // first change: single mode leaves at most one entry, none mode only
  // deselects.
  bool _apply<E>(Set<E> set, MzSelectionMode mode, E entry, bool? selected) {
    final select = selected ?? !set.contains(entry);
    if (select && mode == MzSelectionMode.none) return false;
    if (select == set.contains(entry) &&
        (!select || mode == MzSelectionMode.multi || set.length == 1)) {
      return false;
    }
    if (mode != MzSelectionMode.multi) set.clear();
    select ? set.add(entry) : set.remove(entry);
    notifyListeners();
    return true;
  }

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzCellRangeController')}('
      '${_ranges.length} ranges, ${_columns.length} columns, '
      '${_cells.length} cells)';
}

/// Returns an unmodifiable list of [ranges] clamped to [rowCount] rows and,
/// when [geometry] defines column spans, widened horizontally across any
/// merged cells intersected by each range's top and bottom rows.
///
/// Interior rows widen their own cells during painting via
/// [MzCursorRangeMarks.isSelected].
List<MzCellRange> mzShownRanges(
  Iterable<MzCellRange> ranges,
  int rowCount, [
  MzCellGeometry? geometry,
  MzColumnSolution? solution,
]) => List.unmodifiable([
  for (final range in ranges)
    if (range.clampTo(rowCount) case final clamped?)
      if (geometry == null || !geometry.spansColumns)
        clamped
      else
        _widened(clamped, geometry, solution),
]);

// Widens range horizontally across merged cells on its top and bottom rows.
MzCellRange _widened(
  MzCellRange range,
  MzCellGeometry geometry, [
  MzColumnSolution? solution,
]) {
  final leaves = geometry.leavesFor(solution);
  final rect = range.rectIn(leaves);
  if (rect == null) return range;
  final (top, bottom, first, last) = rect;
  var lo = first;
  var hi = last;
  for (final row in {top, bottom}) {
    final starts = geometry.startsOf(row, solution: solution);
    if (starts == null) continue;
    lo = math.min(lo, starts[first]);
    var end = last;
    while (end + 1 < starts.length && starts[end + 1] <= end) {
      end++;
    }
    hi = math.max(hi, end);
  }
  if (lo == first && hi == last) return range;
  final anchorFirst = leaves[first].id == range.anchorColumn;
  return MzCellRange(
    range.anchorRow,
    leaves[anchorFirst ? lo : hi].id,
    range.focusRow,
    leaves[anchorFirst ? hi : lo].id,
  );
}

/// Event reported to [MzTableSelection.onRangeChanged] when user input changes
/// a table's cell ranges or selected whole columns.
///
/// Carries the updated, clamped selection state alongside the [cause] of the
/// user interaction.
@immutable
class MzCellRangeChange {
  /// Creates an [MzCellRangeChange] with the updated [ranges], [widened]
  /// ranges, [columns], and [cause].
  const MzCellRangeChange({
    required this.ranges,
    required this.widened,
    required this.columns,
    required this.cause,
  });

  /// The updated cell ranges clamped to the table's row count.
  final List<MzCellRange> ranges;

  /// The [ranges] widened horizontally across any intersected merged cells.
  final List<MzCellRange> widened;

  /// The identifiers of all currently selected whole columns.
  final Set<Object> columns;

  /// The input mechanism that caused this change, such as a tap, drag, or key
  /// press.
  final SelectionChangedCause cause;

  /// The active (most recent) [MzCellRange] in [ranges], or `null` when empty.
  MzCellRange? get range => ranges.lastOrNull;

  @override
  String toString() =>
      'MzCellRangeChange(${range ?? 'none'}, ${ranges.length} ranges, '
      '${columns.length} columns, $cause)';
}

/// Internal helpers translating pointer and keyboard range gestures into
/// updates on [MzCellRangeController] and [MzTableSelection.onRangeChanged].
@internal
abstract final class MzRangeSelect {
  /// Returns whether [selection] enables cell selection when row focus is
  /// [rowFocus].
  static bool selectsCells(
    MzTableSelection? selection, {
    required bool rowFocus,
  }) => (selection?.selectsCells ?? false) && !rowFocus;

  /// Handles a column header tap for [id] by selecting, toggling ([add]), or
  /// extending ([extend] across [columnOrder]) the column selection and
  /// reporting any change.
  static void tapHeader(
    MzTableSelection selection,
    MzCellRangeController ranges,
    Object id,
    int rowCount, {
    required bool add,
    bool extend = false,
    List<Object>? columnOrder,
    MzCellGeometry? geometry,
    MzColumnSolution? solution,
  }) {
    final mode = (selection.cellSelection ?? selection).mode;
    if (mode == MzSelectionMode.none) return;
    final before = ranges.ranges.toList();
    if (ranges._tapColumn(
      id,
      add: add,
      mode: mode,
      extend: extend,
      columnOrder: columnOrder,
    )) {
      report(
        selection,
        ranges,
        before,
        rowCount,
        columns: true,
        geometry: geometry,
        solution: solution,
        cause: SelectionChangedCause.tap,
      );
    }
  }

  /// Reports an [MzCellRangeChange] to [MzTableSelection.onRangeChanged] when
  /// [ranges] differs from [before] or [columns] is `true`.
  static void report(
    MzTableSelection? selection,
    MzCellRangeController ranges,
    List<MzCellRange> before,
    int rowCount, {
    bool columns = false,
    MzCellGeometry? geometry,
    MzColumnSolution? solution,
    SelectionChangedCause cause = SelectionChangedCause.keyboard,
  }) {
    final after = ranges.ranges;
    if (!columns && listEquals(before, after)) return;
    final callback = selection?.cellSelection?.onRangeChanged;
    if (callback == null) return;
    final clamped = mzShownRanges(after, rowCount);
    final widened = geometry == null || !geometry.spansColumns
        ? clamped
        : mzShownRanges(after, rowCount, geometry, solution);
    callback(
      MzCellRangeChange(
        ranges: clamped,
        widened: widened,
        columns: Set<Object>.unmodifiable(ranges.columns),
        cause: cause,
      ),
    );
  }

  /// Selects all cells across [leaves] from row `0` through
  /// [MzCellRange.lastRow].
  static void selectAll(MzCellRangeController ranges, List<MzColumn> leaves) =>
      ranges.setRange(
        MzCellRange(0, leaves.first.id, MzCellRange.lastRow, leaves.last.id),
      );

  /// Handles a primary press on the cell at [row] in [column] by starting,
  /// extending ([extend]), or adding ([add]) a range in [ranges].
  static void press(
    MzTableSelection selection,
    MzCellRangeController ranges,
    int row,
    Object column, {
    required bool extend,
    required bool add,
  }) {
    final cells = selection.cellSelection ?? selection;
    if (extend && cells.range && ranges.range != null) {
      ranges.extendRange(row, column);
    } else if (add && cells.mode == MzSelectionMode.multi) {
      ranges.startRange(row, column, add: true);
    } else {
      ranges._replaceWithRange(MzCellRange.cell(row, column));
    }
  }

  /// Updates [ranges] after keyboard navigation moves from [from] to [row] in
  /// [column], extending the active range when [extend] is `true` and both
  /// endpoints remain visible according to [shows].
  static void move(
    MzTableSelection selection,
    MzCellRangeController ranges,
    int row,
    Object column, {
    required bool extend,
    required (int, Object)? from,
    required bool Function(Object column) shows,
  }) {
    if (!(selection.cellSelection?.range ?? false)) return;
    if (extend) {
      final range = ranges.range;
      final goesOn =
          range != null &&
          shows(range.anchorColumn) &&
          shows(range.focusColumn) &&
          (from == null ||
              (range.focusRow == from.$1 && range.focusColumn == from.$2));
      if (goesOn) {
        ranges.extendRange(row, column);
      } else {
        ranges._replaceWithRange(
          from != null
              ? MzCellRange(from.$1, from.$2, row, column)
              : MzCellRange.cell(row, column),
        );
      }
    } else if (ranges.ranges.isNotEmpty || ranges.columns.isNotEmpty) {
      ranges._replaceWithRange(MzCellRange.cell(row, column));
    }
  }
}
