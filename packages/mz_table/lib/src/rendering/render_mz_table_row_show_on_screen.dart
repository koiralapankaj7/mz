import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

/// Where a [RenderMzTableRow]'s regions scroll sideways to show one of its
/// cells: the body beside the pins, a scroll area inside its own region, as
/// each region is a viewport of its own (`RenderViewportBase`'s
/// `getOffsetToReveal`).
///
/// The row, a `RenderAbstractViewport` for the horizontal axis, answers its
/// reveals and moves its offsets from these (its `showOnScreen`,
/// `showCellOnScreen`).
@internal
final class MzRowReveal {
  /// Creates an [MzRowReveal] representing the reveals of [row].
  MzRowReveal(this.row);

  /// The row whose regions scroll.
  final RenderMzTableRow row;

  // The cell of the window that [target] is in, or null.
  MzRowCell? _cellHolding(RenderObject target) {
    RenderObject? child = target;
    while (child != null && child.parent != row) {
      child = child.parent;
    }
    return child is RenderBox ? row.cellOf(child) : null;
  }

  /// The offset that scrolls [region]: the body's for a body cell, a
  /// scroll area's own for its cells; null for a region that does not
  /// scroll (the plain pins).
  ViewportOffset? scrollOf(MzColumnPin region) => switch (region) {
    .leadingScrollArea => row.horizontal.leading,
    .trailingScrollArea => row.horizontal.trailing,
    _ when mzIsBody(region) => row.horizontal.body,
    _ => null,
  };

  /// The offset of [region]'s scroll that shows [rect] (row-local, physical) of
  /// one of its cells inside the region, or the current one when it shows,
  /// within the scroll's extent (as `ScrollPosition.ensureVisible` clamps).
  ///
  /// The body shows beside the pins; a scroll area inside its own region, as
  /// each region is a viewport of its own. A body cell of [column] shows clear
  /// of the scrolled-past columns that stay over it once it shows (the 1.x
  /// table's `scrollToColumn`).
  double offsetToShow(Rect rect, MzColumnPin region, {Object? column}) {
    final solution = row.solution!;
    final shown = row.regionRect(solution, mzIsBody(region) ? .none : region);
    final pixels = mzPixelsOf(scrollOf(region));
    // In logical terms (from the leading edge).
    final (w, rtl) = (row.size.width, row.rtl);
    final (start, end) = rtl
        ? (w - rect.right, w - rect.left)
        : (rect.left, rect.right);
    var (shownStart, shownEnd) = rtl
        ? (w - shown.right, w - shown.left)
        : (shown.left, shown.right);
    final area = !mzIsBody(region);
    final max = area
        ? (region == .leadingScrollArea
              ? solution.leadingScrollAreaContentWidth -
                    solution.leadingScrollAreaWidth
              : solution.trailingScrollAreaContentWidth -
                    solution.trailingScrollAreaWidth)
        : solution.bodyContentWidth - (shownEnd - shownStart);
    double within(double to) => to.clamp(0, math.max(0, max)).toDouble();
    if (area) {
      if (end > shownEnd) return within(pixels + (end - shownEnd));
      if (start < shownStart) return within(pixels - (shownStart - start));
      return pixels;
    }
    // The body less the scrolled-past columns that stay over [column]
    // once it shows: those before it at the leading edge, those after it
    // at the trailing edge (where the body puts one not yet stuck).
    if (column != null) {
      var after = false;
      var trailingWidth = 0.0;
      var trailingSpan = shownEnd;
      for (final other in solution.bodyIds) {
        if (other == column) {
          after = true;
          continue;
        }
        final width = solution.widthById[other] ?? 0;
        switch (solution.pinById[other]) {
          case .leadingWhenScrolledPast when !after:
            shownStart += width;
          case .trailingWhenScrolledPast when after:
            trailingWidth += width;
            if (solution.shownSpanOf(other, scroll: pixels)?.$1
                case final edge?) {
              trailingSpan = math.min(trailingSpan, edge);
            }
          case _:
        }
      }
      shownEnd = math.min(shownEnd - trailingWidth, trailingSpan);
    }
    // The body shows the cell's start first, as a column reveal does.
    if (start < shownStart) return within(pixels - (shownStart - start));
    if (end > shownEnd) {
      // A scrolled-past column stuck at its edge, with the columns after
      // it over it: the body scrolls back to where it unsticks.
      if (column != null) {
        final stuck = solution.shownSpanOf(column, scroll: pixels)?.$1;
        final natural = solution.spanOf(column, scroll: pixels)?.$1;
        if (stuck != null && natural != null && stuck > natural) {
          return within(pixels - (stuck - natural));
        }
      }
      return within(pixels + math.min(end - shownEnd, start - shownStart));
    }
    return pixels;
  }

  // Of a body cell at [rect] wider than the [body]: the body-wide part at
  // the side its cells align to (a start-aligned column's start, an
  // end-aligned one's end, such as amounts), which its reveal shows; null
  // when [rect] is no body cell's.
  Rect? _alignedEdge(Rect rect, Rect body) {
    for (final cell in row.windowCells) {
      if (!mzIsBody(cell.region)) continue;
      if (row.cellPlaceOf(cell) case (final left, final width)
          when left == rect.left && width == rect.width) {
        return _edgeOf(cell.column, rect, body);
      }
    }
    return null;
  }

  // The body-wide part of [rect] (a cell of [column] wider than the
  // [body]) at the side [column]'s cells align to.
  Rect _edgeOf(MzColumn column, Rect rect, Rect body) {
    final right = column.textAlignment.resolve(row.textDirection).x > 0;
    return right
        ? Rect.fromLTRB(rect.right - body.width, 0, rect.right, row.size.height)
        : Rect.fromLTWH(rect.left, 0, body.width, row.size.height);
  }

  /// The body offset that shows [target] (or its [rect]) beside the pins,
  /// and where [target] then shows (`RenderAbstractViewport.getOffsetToReveal`
  /// for the horizontal axis); a target outside the body's cells keeps the
  /// body where it is.
  RevealedOffset bodyOffsetToReveal(RenderObject target, Rect? rect) {
    final local = MatrixUtils.transformRect(
      target.getTransformTo(row),
      rect ?? target.paintBounds,
    );
    final cell = _cellHolding(target);
    if (cell == null || !mzIsBody(cell.region)) {
      return RevealedOffset(offset: row.bodyPixels, rect: local);
    }
    final to = offsetToShow(local, cell.region, column: cell.column.id);
    final delta = to - row.bodyPixels;
    return RevealedOffset(
      offset: to,
      rect: local.shift(Offset(row.rtl ? delta : -delta, 0)),
    );
  }

  /// What `showOnScreen` of [descendant] (or of the row's own [rect])
  /// shows: the row-local rect its region scrolls to (null: none scrolls),
  /// the region, and the column of the cell holding it.
  ({Rect? local, MzColumnPin region, Object? column}) targetOf(
    RenderObject? descendant,
    Rect? rect,
  ) {
    final solution = row.solution;
    Rect? local;
    var region = MzColumnPin.none;
    Object? column;
    if (descendant == null || descendant == row) {
      // A rect of the row itself, such as a painted cell's that a screen
      // reader asks for: the body scrolls when the rect is a body cell's
      // (narrower than the body, past its edges).
      final body = solution == null ? null : row.regionRect(solution, .none);
      if (rect != null && body != null) {
        local = rect.width <= body.width ? rect : _alignedEdge(rect, body);
      }
    } else {
      // A cell of the body or of a scroll area scrolls its own region.
      final cell = _cellHolding(descendant);
      if (cell != null && scrollOf(cell.region) != null && solution != null) {
        region = cell.region;
        column = cell.column.id;
        local = MatrixUtils.transformRect(
          descendant.getTransformTo(row),
          rect ?? descendant.paintBounds,
        );
        // Anything in a scroll area cell (a caret, a focused field)
        // reveals the whole cell in its area, as today's rows do; so does
        // anything in a body cell that fits the body (an editor's caret
        // shows its whole cell, as the 1.x table's key moves along an edit did,
        // so the caret's reveal and the cell's agree).
        if (row.cellPlaceOf(cell) case (final left, final width)) {
          final body = row.regionRect(solution, .none);
          if (!mzIsBody(region) || width <= body.width) {
            local = .fromLTWH(left, 0, width, row.size.height);
          }
        }
      }
    }
    return (local: local, region: region, column: column);
  }

  /// The whole cell of column [id] (its row-local `rect`), the part of it
  /// its region scrolls to show (`local`) and its `region`; null for a
  /// column the row does not show.
  ({Rect local, Rect rect, MzColumnPin region})? cellTargetOf(Object id) {
    final solution = row.solution;
    if (solution == null) return null;
    // A cell out of the row's window (past the column cache extent) shows
    // where the solution places it, as a list reveals a child it has not
    // built.
    final cell =
        row.windowCells.where((cell) => cell.column.id == id).firstOrNull ??
        switch ((row.plan.columnById(id), solution.widthById[id])) {
          (final col?, final w?) => MzRowCell(
            col,
            solution.regionOf(id),
            w,
            null,
          ),
          _ => null,
        };
    final place = cell == null ? null : row.cellPlaceOf(cell);
    if (place == null) return null;
    final rect = Rect.fromLTWH(place.$1, 0, place.$2, row.size.height);
    var local = rect;
    if (mzIsBody(cell!.region)) {
      // A cell wider than the body shows the body-wide part at the side
      // its cells align to.
      final body = row.regionRect(solution, .none);
      if (rect.width > body.width) local = _edgeOf(cell.column, rect, body);
    }
    return (local: local, rect: rect, region: cell.region);
  }
}
