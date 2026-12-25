import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';

/// Rows `top` to `bottom` and the shown columns selected in all of them, by
/// their places in order.
typedef MzSelectionBlock = ({int top, int bottom, List<int> columns});

/// Rows from the top down and the shown columns selected in each of them, by
/// their places in order.
typedef MzTakenCells = (List<int> rows, List<int> columns);

/// The cells a table's commands act on, worked out in one place: those of its
/// ranges, else of its ticked rows, else the focused cell (in row focus, its
/// row).
///
/// Copy, cut, clear, paste, fill and the menus read the selection from here
/// and nowhere else, and the rows paint a range by the same two rules
/// ([takesColumn], [MzRowSelectionInput.takesRowAt]), so what is highlighted is
/// what a command takes. It is worked out when a command asks and never kept.
@internal
class MzSelectionResolution {
  /// Creates the resolution of [ranges] in the shown columns [leaves] of
  /// [plan].
  MzSelectionResolution(
    Iterable<MzCellRange> ranges, {
    required this.leaves,
    required this.delegate,
    required MzColumnPlan plan,
    this.style,
    MzCellGeometry? geometry,
    MzColumnSolution? solution,
  }) : ticked = false,
       _rects = (() => [
         for (final range in mzShownRanges(
           ranges,
           delegate.rowCount,
           geometry,
           solution,
         ))
           ?range.rectIn(leaves, plan.allLeaves, solution),
       ]);

  /// Creates the resolution of the ticked [rows]: all their cells.
  MzSelectionResolution.ticked(
    MzSelectedRows rows, {
    required this.leaves,
    required this.delegate,
    this.style,
  }) : ticked = true,
       _rects = (() => [
         for (final (top, bottom) in _runsOf(rows, delegate))
           (top, bottom, 0, leaves.length - 1),
       ]);

  /// Whether the cells are those of ticked rows.
  final bool ticked;

  /// Whether the cells are those of one range.
  bool get isRange => !ticked && _places.length == 1;

  /// The shown columns, in display order.
  final List<MzColumn> leaves;

  /// The table's rows.
  final MzTableDelegate delegate;

  /// The table's style, which disables rows.
  final MzTableStyle? style;

  final List<(int, int, int, int)> Function() _rects;
  late final List<(int, int, int, int)> _places = _rects();

  /// Whether a selection may hold cells of [column]: one the user may select
  /// and that shows data of its own.
  static bool takesColumn(MzColumn column) =>
      column.can(.select) && column.rowNumberStart == null;

  /// Whether the cell of [row] in [column] is selected; without a column,
  /// whether any cell of [row] is.
  bool contains(int row, Object? column) {
    final at = column == null ? null : leaves.indexWhere((c) => c.id == column);
    if (at != null && (at < 0 || !takesColumn(leaves[at]))) return false;
    return MzRowSelectionInput.takesRowAt(delegate, style, row) &&
        _places.any(
          (r) =>
              row >= r.$1 &&
              row <= r.$2 &&
              (at == null || at >= r.$3 && at <= r.$4),
        );
  }

  /// The cells as blocks from the top down, no row in two of them.
  late final List<MzSelectionBlock> blocks = _blocks();

  List<MzSelectionBlock> _blocks() {
    final places = [..._places]..sort((a, b) => a.$1 - b.$1);
    final blocks = <MzSelectionBlock>[];
    var open = <(int, int, int, int)>[];
    for (var (next, top) = (0, 0); next < places.length || open.isNotEmpty;) {
      if (open.isEmpty) top = math.max(top, places[next].$1);
      while (next < places.length && places[next].$1 <= top) {
        open.add(places[next++]);
      }
      final bottom = open.fold(
        next < places.length ? places[next].$1 - 1 : delegate.rowCount - 1,
        (end, r) => math.min(end, r.$2),
      );
      final columns = [
        for (final (i, column) in leaves.indexed)
          if (takesColumn(column) && open.any((r) => i >= r.$3 && i <= r.$4)) i,
      ];
      if (blocks.lastOrNull case final last?
          when last.bottom == top - 1 && listEquals(last.columns, columns)) {
        blocks.last = (top: last.top, bottom: bottom, columns: columns);
      } else if (columns.isNotEmpty) {
        blocks.add((top: top, bottom: bottom, columns: columns));
      }
      open = [
        for (final r in open)
          if (r.$2 > bottom) r,
      ];
      top = bottom + 1;
    }
    return blocks;
  }

  /// Whether a command has no cell to act on. Ticked rows are not looked up for
  /// it.
  bool get isEmpty => !ticked && blocks.every((b) => rowsOf(b).isEmpty);

  /// The cells a command takes: the enabled data rows of each block, from the
  /// top down, with the columns selected in all of them.
  List<MzTakenCells> get taken => [
    for (final block in blocks)
      if (rowsOf(block).toList() case final rows when rows.isNotEmpty)
        (rows, block.columns),
  ];

  /// The first to the last cell of cells that are one block.
  MzCellRange get outline {
    final (:top, :bottom, :columns) = blocks.single;
    return MzCellRange(
      top,
      leaves[columns.first].id,
      bottom,
      leaves[columns.last].id,
    );
  }

  /// The rows of [block] a command takes, from the top down.
  Iterable<int> rowsOf(MzSelectionBlock block) sync* {
    for (var row = block.top; row <= block.bottom; row++) {
      if (MzRowSelectionInput.takesRowAt(delegate, style, row)) yield row;
    }
  }

  // The runs of the rows of [ticked], from the top down.
  static List<(int, int)> _runsOf(MzSelectedRows ticked, MzTableDelegate rows) {
    final listed = mzRowsOfKeys(rows, [
      for (final key in ticked.keys) (key, key is int ? key : -1),
    ]).map((at) => at.value).toList()..sort();
    if (!ticked.all) return mzRunsOf(listed);
    final ends = [-1, ...listed, rows.rowCount];
    return [
      for (var i = 1; i < ends.length; i++)
        if (ends[i] > ends[i - 1] + 1) (ends[i - 1] + 1, ends[i] - 1),
    ];
  }
}

/// The [taken] cells as ranges, each in one of them: runs of rows by runs of
/// the shown columns [leaves].
@internal
List<MzCellRange> mzRangesOf(List<MzTakenCells> taken, List<MzColumn> leaves) =>
    [
      for (final (rows, columns) in taken)
        for (final (top, bottom) in mzRunsOf(rows))
          for (final (first, last) in mzRunsOf(columns))
            MzCellRange(top, leaves[first].id, bottom, leaves[last].id),
    ];

/// The [taken] cells by row: its index with the ids of its columns.
@internal
Iterable<(int, List<Object>)> mzCellsOf(
  List<MzTakenCells> taken,
  List<MzColumn> leaves,
) => taken.expand((cells) {
  final ids = [for (final c in cells.$2) leaves[c].id];
  return cells.$1.map((row) => (row, ids));
});
