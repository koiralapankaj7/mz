/// @docImport 'package:mz_table/src/columns/mz_column.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';

// ============================================================================
// Merged cells: one geometry for paint, hit tests, keys, editing and
// semantics. Bounded by design: each answer is about one cell and its row
// (TableView's `columnMergeSpan`), or a row and the one above it; nothing
// walks a run of rows, so 100k equal values cost what 100k distinct ones
// do.
// ============================================================================

/// Where a vertically merged cell (`MzColumn.spanRows`,
/// `MzColumn.spanRowsWhen`, or `MzMergedCells.mergesDown`) places its content
/// within the merged span.
enum MzRowSpanAlignment {
  /// Pins the content at the top of the visible portion of the merged span as
  /// the table scrolls through a tall run, riding out smoothly with the last
  /// row.
  sticky,

  /// Centers the content vertically across the visible merged span height,
  /// spanning across inner row seams without clipping to a single row.
  center,

  /// Anchors the content in the first row of the merged span only.
  top,
}

/// The merged cells of an [MzSliverTable] or `MzTable`.
///
/// ```dart
/// mergedCells: MzMergedCells(
///   // A note row spans every column from 'notes' on.
///   columnSpan: (index, column) =>
///       column.id == 'notes' && rows[index].isNote ? 4 : 1,
///   // The region shows once per run of equal regions.
///   mergesDown: (index, column) =>
///       column.id == 'region' && index > 0 &&
///       rows[index].region == rows[index - 1].region,
/// )
/// ```
///
/// A column that spans rows ([MzColumn.spanRows], [MzColumn.spanRowsWhen])
/// merges by its own rule without these settings.
@immutable
class MzMergedCells with Diagnosticable {
  /// Merged cells; both callbacks are optional.
  const MzMergedCells({this.columnSpan, this.mergesDown});

  /// How many shown columns the cell of `column` in the data row at
  /// `index` spans, counting itself; 1 for a plain cell. A span ends where
  /// the columns' region (their [MzColumn.pin]) changes. The cells it
  /// covers are not painted, the keys pass over them, a tap on them is
  /// the spanning cell's and screen readers hear one cell.
  final int Function(int index, MzColumn column)? columnSpan;

  /// Whether the cell of `column` in the data row at `index` continues
  /// the cell above it: it paints no text, so the run shows its value once,
  /// in its first row, and the row lines between the run's cells are
  /// covered; the cells fill with [MzTableCellThemeData.rowSpanColor].
  /// Taps, the cursor and screen readers stay per row.
  ///
  /// Null: a column that spans rows ([MzColumn.spanRows],
  /// [MzColumn.spanRowsWhen]) continues the cell above when the two rows
  /// join by its rule.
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

/// The merged-cell geometry of a table's rows: where each cell starts and
/// ends across the shown [leaves] (display order within a region), and
/// whether a cell continues the one above. A pure value of the table's
/// settings and rows, as `MzCellGrid` is of its keys: the rows read it as
/// they lay out and paint, the table as it hit-tests a tap, the keys as
/// they move. Its answers read the app's rows as they are now, so a row
/// compares them with the ones it laid out with (contract A6, as
/// `TableView` reads `rowMergeSpan` in every layout).
@internal
@immutable
class MzCellGeometry {
  /// The geometry of [merged] over [delegate]'s rows in [leaves].
  const MzCellGeometry(
    this.merged,
    this.delegate,
    this.leaves, {
    this.plan,
    this.solution,
    this.pending,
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
    Map<Object, Map<Object, Object?>>? pending,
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
      pending: pending,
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

  /// Staged edits (`MzTableEditing.pending`), so `spanRows` columns reflect
  /// pending edits before commit.
  final Map<Object, Map<Object, Object?>>? pending;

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

  /// Whether the cell of [column] in the data row at [row] continues the
  /// one above it ([MzMergedCells.mergesDown], else the column's rule:
  /// [MzColumn.spanRowsWhen], else equal [MzColumn.value]s, else equal
  /// [MzColumn.text]s). Group, special, and pinned row boundaries end a run.
  bool mergesUp(int row, MzColumn column) {
    if (row <= 0 || row >= delegate.rowCount) return false;
    // Never merge a scrolling body row with an adjacent pinned leading or
    // trailing row so pinned rows always keep their own label and divider.
    if (row == _leadRows || row == _trailStart) return false;
    final merges = merged?.mergesDown;
    if (merges == null && !column.spansRows) return false;
    if (!delegate.rowKindAt(row).isRow || !delegate.rowKindAt(row - 1).isRow) {
      return false;
    }
    if (expandedDetails case final open?
        when open.isNotEmpty &&
            open.contains(delegate.rowKey(row - 1) ?? (row - 1))) {
      return false;
    }
    if (merges != null) return merges(row, column);
    if (column.spanRowsWhen case final joins?) return joins(row - 1, row);
    if (pending case final staged? when staged.isNotEmpty) {
      final a = staged[delegate.rowKey(row - 1) ?? (row - 1)];
      final b = staged[delegate.rowKey(row) ?? row];
      if ((a?.containsKey(column.id) ?? false) ||
          (b?.containsKey(column.id) ?? false)) {
        Object? val(int r, Map<Object, Object?>? p) =>
            p != null && p.containsKey(column.id)
            ? p[column.id]
            : (column.value != null ? column.value!(r) : column.text?.call(r));
        return val(row - 1, a) == val(row, b);
      }
    }
    if (column.value case final value?) return value(row - 1) == value(row);
    if (column.text case final text?) return text(row - 1) == text(row);
    return false;
  }

  /// Which of [merged]'s functions are set.
  (bool, bool)? get _settings => merged == null
      ? null
      : (merged!.columnSpan != null, merged!.mergesDown != null);

  /// Equal for the same leaves and functions set: the shape a row's cells
  /// take. What the functions answer is no part of it: a row compares
  /// those answers with the ones it laid out with as it reads its cells
  /// (`RenderMzTableRow.readCells`, contract A6).
  @override
  bool operator ==(Object other) =>
      other is MzCellGeometry &&
      other._settings == _settings &&
      identical(other.leaves, leaves) &&
      identical(other.solution, solution) &&
      other._leadRows == _leadRows &&
      other._trailStart == _trailStart &&
      _pendingEquals(other.pending, pending) &&
      setEquals(other.expandedDetails, expandedDetails);

  @override
  int get hashCode => Object.hash(
    _settings,
    leaves,
    solution,
    _leadRows,
    _trailStart,
    pending?.length,
    expandedDetails?.length,
  );
}

bool _pendingEquals(
  Map<Object, Map<Object, Object?>>? a,
  Map<Object, Map<Object, Object?>>? b,
) => a == null || b == null
    ? a == b
    : a.length == b.length &&
          a.entries.every((e) => mapEquals(b[e.key], e.value));

MzColumnPin _regionOfPin(MzColumnPin pin) => switch (pin) {
  MzColumnPin.leadingWhenScrolledPast ||
  MzColumnPin.trailingWhenScrolledPast => MzColumnPin.none,
  _ => pin,
};

/// For each of [leaves], the place of the first leaf of the cell over it
/// when each cell spans [span] shown columns (counting itself; a span ends
/// where the columns' region changes); null when no cell spans. One rule
/// for a data row's merged cells ([MzCellGeometry.startsOf]) and an app
/// row's (`MzTableRow.cells` `columnSpan`).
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

/// Where a cell is in an `MzTable`: its [row] index into the table's
/// delegate, its [column] id and the row's key.
///
/// Follows `ChildVicinity` (widgets/two_dimensional_viewport.dart), the
/// value a two-dimensional delegate builds a child for, but names the
/// column by its id ([MzColumn.id]), which stays put when columns move,
/// pin or hide.
///
/// A column's [MzColumn.cellBuilder] gets one for each cell it builds.
@immutable
class MzTableVicinity {
  /// The cell of [column] in row [row], whose key is [rowKey].
  const MzTableVicinity({required this.row, required this.column, this.rowKey})
    : assert(row >= -1, 'row must be >= -1');

  /// The row's index into the table's delegate; -1 for the header row's
  /// cell, as `MzCellPosition.header` (the table's hover holds the header
  /// cell under the mouse so; data cells' callbacks never get it).
  final int row;

  /// The column's id ([MzColumn.id]).
  final Object column;

  /// The row's key (`MzTableDelegate.rowKey`), or null when the delegate
  /// gives none.
  final Object? rowKey;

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
