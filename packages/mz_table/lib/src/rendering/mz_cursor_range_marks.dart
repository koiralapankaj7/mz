/// @docImport 'package:mz_table/src/rendering/render_mz_table_row.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';

/// What a table's data rows show of its keyboard cursor and cell range:
/// the [cursor], the [range] and whether the table holds the focus
/// ([focused]), with the looks of a focused and a selected cell.
///
/// Follows `CustomPainter.repaint` (`RenderCustomPaint` listens to it while
/// attached and repaints): each [RenderMzTableRow] listens to [listenable]
/// and repaints only when what it shows of the cursor or range changed
/// ([signatureOf]), so a cursor move repaints two rows. A value the State
/// makes as it builds; `==` by its fields. The row that shows a gone
/// cursor row's focus ([standInRow]) is the table's answer ([shownRowOf]),
/// which it keys on the rows stamp.
@immutable
@internal
class MzCursorRangeMarks {
  /// Creates an [MzCursorRangeMarks] representing the marks of [cursor] and
  /// [range] in a table whose focus is [focused].
  const MzCursorRangeMarks({
    required this.cursor,
    required this.range,
    required this.focused,
    required this.listenable,
    required this.focusMode,
    required this.rowCount,
    this.allLeaves = const [],
    this.highlights,
    this.geometry,
    this.shownRowOf,
    this.handsFocusOn = false,
    this.selectedColor,
    this.focusColor,
    this.focusRing,
    this.rangeBorder,
    this.fillHandleColor,
    this.fillPreview,
  });

  /// The table's keyboard cursor ([MzTableController.cursor]).
  final MzCellCursor cursor;

  /// The table's cell ranges ([MzTableController.range]).
  final MzCellRangeController range;

  /// Whether the table's focus node has the focus.
  final ValueListenable<bool> focused;

  /// Whether a focus shows outside touch mode (the focus manager's
  /// highlight mode); null counts as true.
  final ValueListenable<bool>? highlights;

  /// Whether the focused cell shows its focus: the table has it, the cursor
  /// moved there by a key and the highlight mode is not touch ([highlights]).
  ///
  /// The cell takes `WidgetState.focused` only then, as the 1.x table's focused
  /// cell did (an `InkWell`'s focus highlight follows the same mode).
  bool get focusShows =>
      focused.value &&
      (cursor.value?.byKeyboard ?? false) &&
      (highlights?.value ?? true);

  /// [cursor], [range], [focused] and [highlights] as one, made once by
  /// the State.
  final Listenable listenable;

  /// Where the cursor shows: on a cell, on the row, or nowhere.
  final MzCellFocusMode focusMode;

  /// The table's rows, which the ranges are clamped to (R21).
  final int rowCount;

  /// The app's leaf columns, hidden ones too, in its order
  /// (`MzColumnPlan.allLeaves`): a range's end on a column that does not
  /// show keeps its place among them ([MzCellRange.rectIn]).
  final List<MzColumn> allLeaves;

  /// The rows' merged cells, which the ranges widen over.
  final MzCellGeometry? geometry;

  /// The ranges as the table shows them (`mzShownRanges`): read once by
  /// a row's paint and handed to the reads below.
  List<MzCellRange> get shownRanges => shownRangesFor();

  /// The ranges as the table shows them for the solved columns [solution].
  List<MzCellRange> shownRangesFor([MzColumnSolution? solution]) =>
      mzShownRanges(range.ranges, rowCount, geometry, solution);

  /// The row of the table's rows now that shows the focus of the cursor at a
  /// position, by the keys' one rule: the table's, keyed on the rows stamp, so
  /// a source without a key index searches once per data change and cursor
  /// position (contract rule 6), not once per row or frame.
  ///
  /// One function for the State's life (new rows make no other marks); null for
  /// none.
  final int? Function(MzCellPosition position)? shownRowOf;

  /// Whether a cursor whose row is gone shows its focus on the row that
  /// takes its place (`MzTableNavigation.handsFocusOn`).
  final bool handsFocusOn;

  /// The row that shows the focus of the cursor at [position]
  /// ([shownRowOf]); null for a header position.
  int? standInRow(MzCellPosition position) =>
      position.isHeader ? null : shownRowOf?.call(position);

  /// A selected cell's fill.
  final Color? selectedColor;

  /// The focused cell's fill.
  final Color? focusColor;

  /// The ring around the focused cell.
  final BorderSide? focusRing;

  /// The outline of a selected range.
  final BorderSide? rangeBorder;

  /// The fill handle's color, while the table fills
  /// (`MzTableEditing.onFill`); null shows no handle.
  final Color? fillHandleColor;

  /// The live target range while the user drags the fill handle, or null.
  final ValueListenable<MzCellRange?>? fillPreview;

  /// The side of the fill handle square.
  static const double fillHandleSize = 7;

  /// How far from the fill handle's corner a pointer is on it: a press
  /// there drags the handle.
  static const double fillHandleReach = 8;

  /// Pre-resolves [shown] into `(r0, r1, c0, c1)` tuples once per row pass,
  /// using O(1) [indexById] lookup instead of per-cell `rectIn` / `indexOf`.
  List<(int, int, int, int)> resolveRects(
    List<MzColumn> leaves,
    List<MzCellRange> shown,
    Map<Object, int> indexById,
  ) {
    if (shown.isEmpty) return const [];
    (int, int)? at(Object id) => switch (indexById[id]) {
      final i? => (i, i),
      null => mzColumnPlaceOf(id, leaves, allLeaves),
    };
    return [
      for (final r in shown)
        if ((at(r.anchorColumn), at(r.focusColumn)) case (final a?, final b?))
          if (math.min(a.$2, b.$2) <= math.max(a.$1, b.$1))
            (r.rows.$1, r.rows.$2, math.min(a.$2, b.$2), math.max(a.$1, b.$1)),
    ];
  }

  /// Pre-resolves [fillPreview]'s current range into `(r0, r1, c0, c1)` once
  /// per row paint pass, or null when no fill drag is active.
  (int, int, int, int)? resolveFillPreview(
    List<MzColumn> leaves,
    Map<Object, int> indexById,
  ) {
    final preview = fillPreview?.value?.clampTo(rowCount);
    if (preview == null) return null;
    final rects = resolveRects(leaves, [preview], indexById);
    return rects.isEmpty ? null : rects.first;
  }

  /// Corner `(bottomRow, trailingPlace)` of the fill handle from pre-resolved
  /// [rects], or null when no handle shows.
  (int, int)? fillHandleFromRects(List<(int, int, int, int)> rects) =>
      fillHandleColor == null ||
          (cursor.value?.active ?? false) ||
          rects.isEmpty
      ? null
      : (rects.last.$2, rects.last.$4);

  /// Returns whether cell `[at..end]` in row [index] is selected, using
  /// pre-resolved [rects].
  bool isSelectedIn(
    int index,
    int at,
    List<MzColumn> leaves,
    List<(int, int, int, int)> rects, {
    int? end,
  }) {
    final last = end ?? at;
    for (var p = at; p <= last; p++) {
      final id = leaves[p].id;
      if (range.isColumnSelected(id) || range.isCellSelected(index, id)) {
        return true;
      }
    }
    return rects.any(
      (r) => index >= r.$1 && index <= r.$2 && last >= r.$3 && at <= r.$4,
    );
  }

  /// Range outline edges for cell `[at..end]` in row [index], using
  /// pre-resolved [rects].
  ({bool top, bool bottom, bool left, bool right}) rangeEdgesIn(
    int index,
    int at,
    List<MzColumn> leaves,
    List<(int, int, int, int)> rects, {
    int? end,
  }) {
    final last = end ?? at;
    for (var p = at; p <= last; p++) {
      if (range.isCellSelected(index, leaves[p].id)) {
        return (top: true, bottom: true, left: true, right: true);
      }
    }
    var (top, bottom, left, right) = (false, false, false, false);
    for (final (r0, r1, c0, c1) in rects) {
      if (index >= r0 && index <= r1 && last >= c0 && at <= c1) {
        top |= index == r0;
        bottom |= index == r1;
        left |= at <= c0;
        right |= last >= c1;
      }
    }
    bool sel(int p) =>
        p >= 0 && p < leaves.length && range.isColumnSelected(leaves[p].id);
    if (range.columns.isNotEmpty) {
      for (var p = at; p <= last; p++) {
        if (sel(p)) {
          top |= index == 0;
          bottom |= index == rowCount - 1;
          left |= !sel(at - 1);
          right |= !sel(last + 1);
          break;
        }
      }
    }
    return (top: top, bottom: bottom, left: left, right: right);
  }

  /// The range whose fill handle shows (the last one that shows in
  /// [leaves]: a range whose columns are hidden has none), and its corner
  /// cell: (range, bottom row, place of its trailing column in [leaves]);
  /// null without a handle.
  (MzCellRange, int, int)? fillHandleOf(
    List<MzColumn> leaves, [
    List<MzCellRange>? shown,
  ]) {
    if (fillHandleColor == null || (cursor.value?.active ?? false)) return null;
    for (final range in (shown ?? shownRanges).reversed) {
      if (range.rectIn(leaves, allLeaves) case final rect?) {
        return (range, rect.$2, rect.$4);
      }
    }
    return null;
  }

  /// Returns whether row [index] (keyed [key]) holds the cursor while the table
  /// has the focus.
  bool holdsCursor(int index, Object? key) =>
      focused.value &&
      focusMode != .none &&
      switch (cursor.value) {
        null => false,
        final p when p.isRow(index, key) => true,
        final p => handsFocusOn && standInRow(p) == index,
      };

  /// The id of the header row's cell the cursor is on
  /// (`MzCellPosition.header`) while the table has the focus, or null.
  Object? get headerColumn => switch (cursor.value) {
    final at? when at.row == -1 && focused.value && focusMode != .none =>
      at.column,
    _ => null,
  };

  /// The id of the focused cell's column in row [index], or null.
  Object? cursorColumnOf(int index, Object? key) =>
      focusMode == .cell && holdsCursor(index, key)
      ? cursor.value?.column
      : null;

  /// The edges of the selection outline the cell of row [index] over places
  /// [at] to [end] (a merged cell's last; [at] for a plain cell) of [leaves]
  /// lies on: (top, bottom, left, right), in display order.
  ///
  /// The shown ranges, the selected columns (a run of them outlined as one,
  /// from the first row to the last) and the cells selected one by one are
  /// outlined: a selection's tint alone is under 3:1.
  ({bool top, bool bottom, bool left, bool right}) rangeEdgesOf(
    int index,
    int at,
    List<MzColumn> leaves, {
    int? end,
    List<MzCellRange>? shown,
  }) => rangeEdgesIn(index, at, leaves, [
    for (final r in shown ?? shownRanges) ?r.rectIn(leaves, allLeaves),
  ], end: end);

  /// Returns whether the cell of row [index] in [column] (the [at]th of
  /// [leaves], over places [at] to [end] when merged) is selected: in a shown
  /// range, a selected column or a selected cell.
  ///
  /// A merged cell a range reaches in its row is selected whole (the row's own
  /// widening).
  bool isSelected(
    int index,
    MzColumn column,
    int at,
    List<MzColumn> leaves, {
    int? end,
    List<MzCellRange>? shown,
  }) => isSelectedIn(index, at, leaves, [
    for (final r in shown ?? shownRanges) ?r.rectIn(leaves, allLeaves),
  ], end: end);

  /// What row [index] (keyed [key]) shows of the marks: when it changes, the
  /// row repaints.
  ///
  /// A range the row is in counts by its part in the row (its columns, whether
  /// the row is its top or bottom, and on its bottom whether it is the last,
  /// which shows the fill handle), so a range that grows repaints only the rows
  /// whose part changed.
  Object? signatureOf(int index, Object? key) {
    final cursorAt = holdsCursor(index, key);
    final preview = fillPreview?.value?.clampTo(rowCount);
    final inPreview =
        preview != null && index >= preview.rows.$1 && index <= preview.rows.$2;
    if (!cursorAt && range.isEmpty && !inPreview) return null;
    final shown = range.ranges.isEmpty ? const <MzCellRange>[] : shownRanges;
    final active = cursor.value?.active ?? false;
    final touching = [
      for (final (i, r) in shown.indexed)
        if (index >= r.rows.$1 && index <= r.rows.$2)
          (
            Object.hashAllUnordered([r.anchorColumn, r.focusColumn]),
            index == r.rows.$1,
            index == r.rows.$2 && i == shown.length - 1 && !active,
            index == r.rows.$2,
          ),
    ];
    final cells = [
      for (final (row, column) in range.cells)
        if (row == index) column,
    ];
    final hasCols = range.columns.isNotEmpty;
    if (!cursorAt &&
        touching.isEmpty &&
        cells.isEmpty &&
        !hasCols &&
        !inPreview) {
      return null;
    }
    return Object.hash(
      cursorAt ? cursor.value?.column ?? cursor : null,
      cursorAt && focusShows,
      Object.hashAll(touching),
      Object.hashAllUnordered(cells),
      Object.hashAllUnordered(range.columns),
      hasCols && index == 0,
      hasCols && index == rowCount - 1,
      inPreview
          ? (
              Object.hashAllUnordered([
                preview.anchorColumn,
                preview.focusColumn,
              ]),
              index == preview.rows.$1,
              index == preview.rows.$2,
            )
          : null,
    );
  }

  Object get _paintFields => (
    focusMode,
    handsFocusOn,
    selectedColor,
    focusColor,
    focusRing,
    rangeBorder,
    fillHandleColor,
  );

  /// Returns whether `other` paints a row as these do for the same signature
  /// ([signatureOf]): all but the rows they read ([rowCount], [geometry],
  /// [shownRowOf]), which the signature itself follows.
  ///
  /// A row compares its new marks so (contract A5): a new rows stamp repaints
  /// only the rows whose marks moved.
  bool paintsLike(MzCursorRangeMarks other) =>
      identical(other.cursor, cursor) &&
      identical(other.range, range) &&
      identical(other.focused, focused) &&
      identical(other.highlights, highlights) &&
      identical(other.listenable, listenable) &&
      identical(other.fillPreview, fillPreview) &&
      other._paintFields == _paintFields &&
      listEquals(other.allLeaves, allLeaves);

  @override
  bool operator ==(Object other) =>
      other is MzCursorRangeMarks &&
      paintsLike(other) &&
      other.rowCount == rowCount &&
      other.geometry == geometry &&
      other.shownRowOf == shownRowOf;

  @override
  int get hashCode => Object.hash(
    cursor,
    range,
    focused,
    listenable,
    fillPreview,
    _paintFields,
    rowCount,
    Object.hashAll(allLeaves),
    geometry,
    shownRowOf,
  );
}
