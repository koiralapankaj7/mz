/// @docImport 'package:mz_table/src/columns/mz_column.dart';
/// @docImport 'package:mz_table/src/navigation/mz_cell_cursor.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_app_row.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';

// ============================================================================
// Merged cells: one geometry for paint, hit tests, keys, editing and
// semantics. Bounded by design: each answer is about one cell and its row
// (TableView's `columnMergeSpan`), or a row and the one above it; nothing
// walks a run of rows, so 100k equal values cost what 100k distinct ones
// do.
// ============================================================================

/// Vertical alignment of content inside a vertically merged cell span.
///
/// Used by [MzColumn.spanRows], [MzColumn.spanRowsWhen], and
/// [MzMergedCells.mergesDown] to position content across merged rows.
enum MzRowSpanAlignment {
  /// Pins content near the top of the visible portion of the merged span as
  /// the table scrolls, moving out smoothly with the final row of the span.
  sticky,

  /// Centers content vertically across the visible merged span height,
  /// spanning inner row seams without clipping to a single row.
  center,

  /// Anchors content strictly within the first row of the merged span.
  top,
}

/// Configuration for horizontal and vertical cell merging in an [MzTable] or
/// [MzSliverTable].
///
/// Horizontal spans ([columnSpan]) combine adjacent columns within the same
/// pinning region; vertical merges ([mergesDown]) collapse consecutive rows
/// into a shared visual cell. Columns that configure [MzColumn.spanRows] or
/// [MzColumn.spanRowsWhen] merge vertically on their own even without an
/// [MzMergedCells] instance.
///
/// ```dart
/// MzMergedCells(
///   columnSpan: (index, column) => column.id == 'notes' && index == 0 ? 4 : 1,
///   mergesDown: (index, column) => column.id == 'region' && index > 0,
/// )
/// ```
///
/// See also:
///
///  * [MzRowSpanAlignment], which controls vertical content placement inside a
///    merged span.
///  * [MzColumn.spanRows] and [MzColumn.spanRowsWhen], per-column vertical
///    merging rules.
///  * [MzTable.mergedCells], where this configuration is attached.
@immutable
class MzMergedCells with Diagnosticable {
  /// Creates an [MzMergedCells] configuration with optional [columnSpan] and
  /// [mergesDown] callbacks.
  const MzMergedCells({this.columnSpan, this.mergesDown});

  /// Callback returning how many visible columns the cell at `(index, column)`
  /// spans horizontally, including itself.
  ///
  /// Returning `1` (or less) produces a standard single-column cell. A span
  /// stops automatically at pinning-region boundaries ([MzColumn.pin]).
  /// Covered cells are not painted, keyboard navigation skips over them, taps
  /// route to the spanning cell, semantics expose a single cell, and copy, cut,
  /// clear, paste and fill take that one cell.
  final int Function(int index, MzColumn column)? columnSpan;

  /// Predicate determining whether the cell at `(index, column)` merges
  /// vertically with the row immediately above it.
  ///
  /// Merged continuation cells omit repeated text and interior horizontal row
  /// dividers, filling with [MzTableCellThemeData.rowSpanColor], while taps,
  /// keyboard focus, and semantics remain per row. When `null`, columns with
  /// [MzColumn.spanRows] or [MzColumn.spanRowsWhen] still merge using their
  /// column-level rules.
  final bool Function(int index, MzColumn column)? mergesDown;

  @override
  bool operator ==(Object other) =>
      other is MzMergedCells &&
      other.columnSpan == columnSpan &&
      other.mergesDown == mergesDown;

  @override
  int get hashCode => Object.hash(columnSpan, mergesDown);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(ObjectFlagProperty<Function>.has('columnSpan', columnSpan))
      ..add(ObjectFlagProperty<Function>.has('mergesDown', mergesDown));
  }
}

/// The merged-cell geometry of a table's rows: where each cell starts and ends
/// across the shown [leaves] (display order within a region), and whether a
/// cell continues the one above.
///
/// A pure value of the table's settings and rows, as `MzCellGrid` is of its
/// keys: the rows read it as they lay out and paint, the table as it hit-tests
/// a tap, the keys as they move. Its answers read the app's rows as they are
/// now, so a row compares them with the ones it laid out with (contract A6, as
/// `TableView` reads `rowMergeSpan` in every layout).
@internal
@immutable
class MzCellGeometry {
  /// Creates an [MzCellGeometry] representing the geometry of [merged] over
  /// [delegate]'s rows in [leaves].
  const MzCellGeometry(
    this.merged,
    this.delegate,
    this.leaves, {
    this.plan,
    this.solution,
    this.editing,
    this.draft,
    this.expandedDetails,
  });

  /// The geometry of [merged] over [delegate]'s rows in [plan]'s shown
  /// columns, or null when no cell merges (no [merged] and no column that
  /// spans rows).
  static MzCellGeometry? maybeOf(
    MzMergedCells? merged,
    MzTableDelegate delegate,
    MzColumnPlan plan, {
    double? width,
    MzTableEditing? editing,
    MzEditDraft? draft,
    Set<Object>? expandedDetails,
  }) {
    if (merged == null && !plan.spansRows) return null;
    final solved = width != null && width.isFinite ? plan.solve(width) : null;
    return MzCellGeometry(
      merged,
      delegate,
      solved != null
          ? plan.displayLeavesAt(solved.viewportWidth)
          : plan.displayLeaves,
      plan: plan,
      solution: solved,
      editing: editing,
      draft: draft,
      expandedDetails: expandedDetails,
    );
  }

  /// The app's settings, or null.
  final MzMergedCells? merged;

  /// The table's rows.
  final MzTableDelegate delegate;

  /// The shown leaf columns in display order.
  final List<MzColumn> leaves;

  /// The column plan this geometry reads display order and pins from, or null.
  final MzColumnPlan? plan;

  /// The solved column regions when built at a known viewport width, or null.
  final MzColumnSolution? solution;

  /// The table's editing settings, or null when it does not edit: a `spanRows`
  /// column merges by the values its rows hold ([MzTableEditScope.stagedIn]).
  final MzTableEditing? editing;

  /// The table's draft (`MzTableController.draft`), or null with [editing].
  final MzEditDraft? draft;

  /// Keys of rows with expanded detail panels (`MzRowDetails.expanded`),
  /// which break `spanRows` vertical runs below them.
  final Set<Object>? expandedDetails;

  /// Whether any cell spans columns.
  bool get spansColumns => merged?.columnSpan != null;

  /// Whether any cell may continue the one above.
  bool get mergesRows =>
      merged?.mergesDown != null || leaves.any((c) => c.spansRows);

  /// The leaves corresponding to [startsOf] at [solution].
  List<MzColumn> leavesFor(MzColumnSolution? solution) {
    final s = solution ?? this.solution;
    return s != null && plan != null
        ? plan!.displayLeavesAt(s.viewportWidth)
        : leaves;
  }

  /// For each display leaf, the place of the first leaf of the cell over it
  /// in the data row at [row] (its own place for a plain cell); null when
  /// no cell of the row spans columns.
  List<int>? startsOf(int row, {MzColumnSolution? solution}) {
    final span = merged?.columnSpan;
    if (span == null || row < 0 || row >= delegate.rowCount) return null;
    if (!delegate.rowKindAt(row).isRow) return null;
    final s = solution ?? this.solution;
    return mzSpanStarts(
      leavesFor(s),
      (c) => span(row, c),
      regionOf: s != null
          ? (c) => s.regionOf(c.id)
          : (plan != null ? (c) => _regionOfPin(plan!.pinOf(c)) : null),
    );
  }

  /// The place of the first leaf of the cell over leaf [at] in row [row]
  /// ([startsOf]); [at] for a plain cell.
  int startOf(int row, int at, {MzColumnSolution? solution}) {
    final cols = leavesFor(solution);
    if (at < 0 || at >= cols.length) return at;
    return startsOf(row, solution: solution)?[at] ?? at;
  }

  /// The id of the column whose cell covers column [id] in row [row]; [id]
  /// for a plain cell or a column not shown.
  Object? cellColumnOf(int row, Object? id, {MzColumnSolution? solution}) {
    if (id == null || !spansColumns) return id;
    final cols = leavesFor(solution);
    final at = cols.indexWhere((c) => c.id == id);
    return at < 0 ? id : cols[startOf(row, at, solution: solution)].id;
  }

  int get _leadRows =>
      math.min(plan?.pinning?.leadingRowCount ?? 0, delegate.rowCount);

  int get _trailStart =>
      delegate.rowCount -
      math.min(
        plan?.pinning?.trailingRowCount ?? 0,
        delegate.rowCount - _leadRows,
      );

  /// Returns whether the cell of [column] in the data row at [row] continues
  /// the one above it ([MzMergedCells.mergesDown], else the column's rule:
  /// [MzColumn.spanRowsWhen], else equal [MzColumn.value]s, else equal
  /// [MzColumn.text]s).
  ///
  /// Group, special, and pinned row boundaries end a run.
  bool mergesUp(
    int row,
    MzColumn column, {
    List<int>? Function()? aboveStarts,
    List<int>? Function()? rowStarts,
    List<MzColumn>? resolvedLeaves,
    Map<Object, int>? leafIndex,
  }) {
    if (row <= 0 || row >= delegate.rowCount) return false;
    // Never merge a scrolling body row with an adjacent pinned leading or
    // trailing row so pinned rows always keep their own label and divider.
    if (row == _leadRows || row == _trailStart) return false;
    final merges = merged?.mergesDown;
    if (merges == null && !column.spansRows) return false;
    if (!delegate.rowKindAt(row).isRow || !delegate.rowKindAt(row - 1).isRow) {
      return false;
    }
    if (spansColumns) {
      final cols = resolvedLeaves ?? leavesFor(solution);
      final at =
          leafIndex?[column.id] ?? cols.indexWhere((c) => c.id == column.id);
      if (at >= 0) {
        final a = aboveStarts != null ? aboveStarts() : startsOf(row - 1);
        final b = rowStarts != null ? rowStarts() : startsOf(row);
        if (a != null || b != null) {
          if ((a?[at] ?? at) != at || (b?[at] ?? at) != at) return false;
          for (var i = at + 1; i < cols.length; i++) {
            final inA = (a?[i] ?? i) == at;
            final inB = (b?[i] ?? i) == at;
            if (inA != inB) return false;
            if (!inA) break;
          }
        }
      }
    }
    if (expandedDetails case final open?
        when open.isNotEmpty &&
            open.contains(delegate.rowKey(row - 1) ?? (row - 1))) {
      return false;
    }
    if (merges != null) return merges(row, column);
    if (column.spanRowsWhen case final joins?) return joins(row - 1, row);
    final above = MzTableEditScope.stagedIn(delegate, row - 1, editing, draft);
    final own = MzTableEditScope.stagedIn(delegate, row, editing, draft);
    if ((above?.containsKey(column.id) ?? false) ||
        (own?.containsKey(column.id) ?? false)) {
      return MzTableEditScope.startOf(column, row - 1, above).$1 ==
          MzTableEditScope.startOf(column, row, own).$1;
    }
    if (column.value case final value?) return value(row - 1) == value(row);
    if (column.text case final text?) return text(row - 1) == text(row);
    return false;
  }

  // Which of [merged]'s callbacks are set.
  (bool, bool)? get _settings => merged == null
      ? null
      : (merged!.columnSpan != null, merged!.mergesDown != null);

  @override
  bool operator ==(Object other) =>
      other is MzCellGeometry &&
      other._settings == _settings &&
      identical(other.leaves, leaves) &&
      identical(other.solution, solution) &&
      other._leadRows == _leadRows &&
      other._trailStart == _trailStart &&
      setEquals(other.expandedDetails, expandedDetails);

  @override
  int get hashCode => Object.hash(
    _settings,
    leaves,
    solution,
    _leadRows,
    _trailStart,
    expandedDetails?.length,
  );
}

MzColumnPin _regionOfPin(MzColumnPin pin) => switch (pin) {
  MzColumnPin.leadingWhenScrolledPast ||
  MzColumnPin.trailingWhenScrolledPast => MzColumnPin.none,
  _ => pin,
};

/// For each of [leaves], the place of the first leaf of the cell over it when
/// each cell spans [span] shown columns (counting itself; a span ends where the
/// columns' region changes); null when no cell spans.
///
/// One rule for a data row's merged cells ([MzCellGeometry.startsOf]) and an
/// app row's (`MzTableRow.cells` `columnSpan`).
@internal
List<int>? mzSpanStarts(
  List<MzColumn> leaves,
  int Function(MzColumn column) span, {
  MzColumnPin Function(MzColumn column)? regionOf,
}) {
  MzColumnPin region(MzColumn c) =>
      regionOf != null ? regionOf(c) : _regionOfPin(c.pin);
  final starts = List<int>.filled(leaves.length, 0);
  var spans = false;
  var i = 0;
  while (i < leaves.length) {
    final pin = region(leaves[i]);
    final want = math.max(1, span(leaves[i]));
    var n = 1;
    while (n < want && i + n < leaves.length && region(leaves[i + n]) == pin) {
      n++;
    }
    if (n > 1) spans = true;
    for (var k = i; k < i + n; k++) {
      starts[k] = i;
    }
    i += n;
  }
  return spans ? starts : null;
}

/// The logical address of a cell in an [MzTable] or [MzSliverTable].
///
/// Identifies a cell by its delegate [row] index, column identifier ([column]),
/// and optional stable [rowKey]. Naming columns by [MzColumn.id] keeps cell
/// addresses stable across column reordering, pinning, and hiding.
///
/// Passed to [MzColumn.cellBuilder], cell editor builders, and context menu
/// details.
///
/// See also:
///
///  * [MzColumn.cellBuilder], which receives an [MzTableVicinity] for each
///    built widget cell.
///  * [MzCellPosition], which tracks keyboard focus cursor coordinates.
@immutable
class MzTableVicinity {
  /// Creates an [MzTableVicinity] for [column] in [row] with optional [rowKey].
  ///
  /// [row] must be greater than or equal to `-1` (`-1` identifies the header
  /// row).
  const MzTableVicinity({required this.row, required this.column, this.rowKey})
    : assert(row >= -1, 'row must be >= -1');

  /// The row index in the table's [MzTableDelegate], or `-1` for the header
  /// row (matching [MzCellPosition.header]).
  ///
  /// Data-cell callbacks only receive non-negative row indices.
  final int row;

  /// The identifier of the cell's column ([MzColumn.id]).
  final Object column;

  /// The stable key of the row from [MzTableDelegate.rowKey], or `null` when
  /// the delegate does not provide row keys.
  final Object? rowKey;

  /// This cell, with the key that [newKeyOf] gives for [rowKey].
  @internal
  MzTableVicinity rekeyed(Object? Function(Object? key) newKeyOf) =>
      MzTableVicinity(row: row, column: column, rowKey: newKeyOf(rowKey));

  @override
  bool operator ==(Object other) =>
      other is MzTableVicinity &&
      other.row == row &&
      other.column == column &&
      other.rowKey == rowKey;

  @override
  int get hashCode => Object.hash(row, column, rowKey);

  @override
  String toString() =>
      'MzTableVicinity(row: $row, column: $column, rowKey: $rowKey)';
}
