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
// and the shown columns each time it reads it (R21). Only the user, or the
// app through the controller, ends it.

/// A rectangle of cells between an anchor cell and a focus (extent) cell,
/// by row index and column id.
///
/// Follows `TextSelection`'s base and extent (services/text_editing.dart):
/// Shift+arrow moves the [focusRow]/[focusColumn] end while the anchor
/// stays. The address is raw: rows past the table's end are clamped where
/// the range is read ([clampTo], [MzCellRangeController.ranges]).
@immutable
class MzCellRange {
  /// The range from the anchor cell to the focus cell.
  const MzCellRange(
    this.anchorRow,
    this.anchorColumn,
    this.focusRow,
    this.focusColumn,
  );

  /// The range of the one cell at [row] in [column].
  const MzCellRange.cell(int row, Object column)
    : this(row, column, row, column);

  /// A row index past every table's end, for a range that reaches the last
  /// row whatever rows come (select all): clamped on read.
  static const int lastRow = 9007199254740991;

  /// The row the range was started at.
  final int anchorRow;

  /// The column the range was started at.
  final Object anchorColumn;

  /// The row the range extends to.
  final int focusRow;

  /// The column the range extends to.
  final Object focusColumn;

  /// The first and last row, in order.
  (int, int) get rows =>
      anchorRow <= focusRow ? (anchorRow, focusRow) : (focusRow, anchorRow);

  /// This range extended to [row] in [column] (the anchor stays).
  MzCellRange withFocus(int row, Object column) =>
      MzCellRange(anchorRow, anchorColumn, row, column);

  /// This range with its rows clamped to a table of [rowCount] rows; null
  /// when the table has none.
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

  /// The range's rows and its columns' places in the shown [leaves] (first,
  /// last row; first, last column). An end on a column that does not show
  /// keeps its place between its shown neighbours in the app's order [all]
  /// (all its leaf columns, hidden ones too; [leaves] when null), as
  /// [mzColumnPlaceOf] reads it: the range clamps to the shown columns
  /// inside it, as in a spreadsheet. Null when no shown column is inside
  /// it, or the columns no longer have an end's. A pure function of the
  /// address and the columns.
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

/// The cell ranges, whole columns and single cells a table highlights: its
/// raw address (R21), with no tie to a table.
///
/// Follows `TextEditingController`'s selection (widgets/editable_text.dart):
/// a holder of an address that never clamps; `EditableText` clamps where it
/// uses the selection, as the table clamps a range to its rows and shown
/// columns where it paints, reports or copies it ([MzCellRange.clampTo],
/// [MzCellRange.rectIn]). Setting it from code reports nothing; the
/// table's input handlers report their changes through
/// [MzTableSelection.onRangeChanged].
class MzCellRangeController extends ChangeNotifier {
  /// An empty selection.
  MzCellRangeController();

  List<MzCellRange> _ranges = <MzCellRange>[];
  Set<Object> _columns = <Object>{};
  Set<(int, Object)> _cells = <(int, Object)>{};
  MzTableVicinity? _columnAnchor;

  /// The ranges, oldest first, as set (not clamped).
  List<MzCellRange> get ranges => UnmodifiableListView(_ranges);

  /// The last (active) range, or null.
  MzCellRange? get range => _ranges.lastOrNull;

  /// The whole columns selected, by id.
  Set<Object> get columns => UnmodifiableSetView(_columns);

  /// The cells selected one by one (row index, column id).
  Set<(int, Object)> get cells => UnmodifiableSetView(_cells);

  /// Whether nothing is selected.
  bool get isEmpty => _ranges.isEmpty && _columns.isEmpty && _cells.isEmpty;

  /// Whether column [id] is selected as a whole.
  bool isColumnSelected(Object id) => _columns.contains(id);

  /// Whether the cell at [row] in [column] is selected by itself.
  bool isCellSelected(int row, Object column) => _cells.contains((row, column));

  /// Starts a range at the cell [row], [column]: beside the others when
  /// [add], else in their place.
  void startRange(int row, Object column, {bool add = false}) {
    if (!add) return setRange(MzCellRange.cell(row, column));
    _ranges.add(MzCellRange.cell(row, column));
    notifyListeners();
  }

  /// Extends the active range to [row], [column] (starts one when there is
  /// none).
  void extendRange(int row, Object column) {
    if (_ranges.isEmpty) return startRange(row, column);
    final next = _ranges.last.withFocus(row, column);
    if (next == _ranges.last) return;
    _ranges.last = next;
    notifyListeners();
  }

  /// Makes [range] the only range.
  void setRange(MzCellRange range) {
    if (_ranges.length == 1 && _ranges.first == range) return;
    _ranges
      ..clear()
      ..add(range);
    notifyListeners();
  }

  /// Ends every range (the columns and cells stay).
  void clearRanges() {
    if (_ranges.isEmpty) return;
    _ranges.clear();
    notifyListeners();
  }

  /// Selects (or with [selected] false deselects; null toggles) the cell
  /// [row], [column] under [mode]. Returns whether anything changed.
  bool selectCell(
    int row,
    Object column, {
    bool? selected,
    MzSelectionMode mode = MzSelectionMode.multiple,
  }) => _apply(_cells, mode, (row, column), selected);

  /// Selects (or deselects; null toggles) column [id] under [mode].
  /// Returns whether anything changed.
  bool selectColumn(
    Object id, {
    bool? selected,
    MzSelectionMode mode = MzSelectionMode.multiple,
  }) {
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

  /// Ends every range, column and cell.
  void clear() {
    if (isEmpty) return;
    _ranges = _ranges.length > 64 ? <MzCellRange>[] : (_ranges..clear());
    _columns = _columns.length > 64 ? <Object>{} : (_columns..clear());
    _cells = _cells.length > 64 ? <(int, Object)>{} : (_cells..clear());
    _columnAnchor = null;
    notifyListeners();
  }

  /// Replaces, toggles ([add]), or extends a contiguous range ([extend] over
  /// [columnOrder]) of selected columns in one notification (for header taps).
  bool _tapColumn(
    Object id, {
    required bool add,
    required MzSelectionMode mode,
    bool extend = false,
    List<Object>? columnOrder,
  }) {
    if (mode == MzSelectionMode.none) return false;
    if (extend && mode == MzSelectionMode.multiple && columnOrder != null) {
      final anchorId = _columnAnchor?.column ?? _columns.lastOrNull;
      final from = anchorId == null ? -1 : columnOrder.indexOf(anchorId);
      final to = columnOrder.indexOf(id);
      if (from >= 0 && to >= 0) {
        final (lo, hi) = from <= to ? (from, to) : (to, from);
        final range = columnOrder.sublist(lo, hi + 1);
        if (!add) {
          if (_columns.length == range.length &&
              range.every(_columns.contains)) {
            return false;
          }
          _columns = _columns.length > 64 ? <Object>{} : (_columns..clear());
          _columns.addAll(range);
        } else {
          final before = _columns.length;
          _columns.addAll(range);
          if (_columns.length == before) return false;
        }
        _columnAnchor ??= MzTableVicinity(row: 0, column: anchorId!);
        notifyListeners();
        return true;
      }
    }
    if (add) {
      final changed = _apply(_columns, mode, id, null);
      if (changed) {
        _columnAnchor = _columns.contains(id)
            ? MzTableVicinity(row: 0, column: id)
            : (_columns.isEmpty
                  ? null
                  : MzTableVicinity(row: 0, column: _columns.last));
      }
      return changed;
    }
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
        (!select || mode == MzSelectionMode.multiple || set.length == 1)) {
      return false;
    }
    if (mode != MzSelectionMode.multiple) set.clear();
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

/// The ranges of a table of [rowCount] rows as the table reads them (its
/// paint, events, clipboard and fill handle): clamped to its rows (a
/// range past the end reads as reaching the last row), each widened
/// sideways over the merged cells of [geometry] its top and bottom rows
/// cut, so a range takes a merged cell at its edge whole. Two rows are
/// read, whatever the range's height; a row inside the range widens its
/// own cells as it paints (`MzCursorRangeMarks.isSelected`).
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

/// [range] with its columns widened over the merged cells its top and
/// bottom rows cut; each end moves out on its own side. A range with an
/// end on a column that does not show widens nothing (it reads as clamped).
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

/// The user changed a table's cell ranges or its selected columns.
///
/// One-shot change event (a subject and the word Change, D14): it carries
/// the new value, as `TextField.onChanged` does, clamped to the table's
/// rows.
@immutable
class MzCellRangeChange {
  /// A change to [ranges] and [columns] made by [cause].
  const MzCellRangeChange({
    required this.ranges,
    required this.widened,
    required this.columns,
    required this.cause,
  });

  /// The ranges, clamped to the table's rows.
  final List<MzCellRange> ranges;

  /// [ranges] widened over the merged cells they cut.
  final List<MzCellRange> widened;

  /// The whole columns selected.
  final Set<Object> columns;

  /// What made the change: a tap, a drag or a key.
  final SelectionChangedCause cause;

  /// The active range, or null.
  MzCellRange? get range => ranges.lastOrNull;

  @override
  String toString() =>
      'MzCellRangeChange(${range ?? 'none'}, ${ranges.length} ranges, '
      '${columns.length} columns, $cause)';
}

/// What the range input does to a table's cell ranges (its controller's
/// `MzTableController.range`, screen state) and reports through
/// [MzTableSelection.onRangeChanged]: a press, a drag, select all, a
/// column. As `TextSelection`'s base and extent move by input, here at
/// once, and only the input handlers (the table's keys) call these.
@internal
abstract final class MzRangeSelect {
  /// Whether [selection] makes ranges of cells (not with the focus on
  /// rows, [rowFocus]).
  static bool selectsCells(
    MzTableSelection? selection, {
    required bool rowFocus,
  }) => (selection?.selectsCells ?? false) && !rowFocus;

  /// A tap on the header of column [id] that the tap does not sort
  /// (`MzColumnAction.select`): selects it alone, toggles it with [add]
  /// (Ctrl/Cmd), or extends a contiguous range from the anchor column with
  /// [extend] (Shift) across [columnOrder]; a change is reported.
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

  /// Reports [ranges] when they differ from [before] (or [columns]
  /// changed), clamped to [rowCount] rows (R21), with the ranges that are
  /// new, as the user's [cause] made them.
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
    final shown = mzShownRanges(after, rowCount, geometry, solution);
    callback(
      MzCellRangeChange(
        ranges: shown,
        widened: shown,
        columns: Set<Object>.unmodifiable(ranges.columns),
        cause: cause,
      ),
    );
  }

  /// Every cell of [leaves], to the last row whatever the count (the
  /// sentinel is clamped where it is read), so the range stays all of
  /// the rows as they come and go.
  static void selectAll(MzCellRangeController ranges, List<MzColumn> leaves) =>
      ranges.setRange(
        MzCellRange(0, leaves.first.id, MzCellRange.lastRow, leaves.last.id),
      );

  /// A press on the cell of [row] in [column]: starts a range there,
  /// extends it with [extend] (Shift) or adds one with [add] (Ctrl/Cmd).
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
    } else {
      ranges.startRange(
        row,
        column,
        add: add && cells.mode == MzSelectionMode.multiple,
      );
    }
  }

  /// A key moved the cursor to the cell of [row] in [column] from
  /// [from] (the cursor's cell, or null): with [extend] (Shift) the range
  /// grows from [from] to it (the active range when [from] is its moving
  /// end and both its columns [shows], else a new one, as the 1.x table's
  /// `startRange` off the range's end and over a range whose columns
  /// went), else it collapses to that cell.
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
        ranges.setRange(
          from != null
              ? MzCellRange(from.$1, from.$2, row, column)
              : MzCellRange.cell(row, column),
        );
      }
    } else if (ranges.ranges.isNotEmpty) {
      ranges.setRange(MzCellRange.cell(row, column));
    }
  }
}
