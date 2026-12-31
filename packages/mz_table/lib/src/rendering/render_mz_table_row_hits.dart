import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show HitTestTarget;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart'
    show
        MouseTrackerAnnotation,
        PointerEnterEventListener,
        PointerExitEventListener;
import 'package:mz_slivers/mz_slivers.dart' show MzTreeGuideStyle;
import 'package:mz_table/src/rendering/mz_cell_parent_data.dart';
import 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

/// Where a pointer lands on a [RenderMzTableRow]: its widget cells in
/// the order they paint, the fill handle's and an app row's pointer
/// annotations, and the disclosure marker's tap target, as
/// `RenderParagraph` hit tests its spans.
@internal
final class MzRowHits {
  /// Creates an [MzRowHits] representing the hit testing of [row].
  MzRowHits(this.row);

  /// The row it hit tests.
  final RenderMzTableRow row;

  // The app row's pointer annotation, made for an app row only.
  late final _MzHitAnnotation _rowHover = _MzHitAnnotation(row: row);

  (MzRowCell, double, double)? _disclosedCell(Offset local) {
    for (final cell in row.windowCells) {
      if (!row.disclosesIn(cell)) continue;
      final place = row.cellPlaceOf(cell);
      if (place == null || (cell.region == .none && _underStuck(local))) {
        return null;
      }
      final clip = row.regionRect(row.solution!, cell.region);
      return local.dx < clip.left || local.dx >= clip.right
          ? null
          : (cell, place.$1, place.$2);
    }
    return null;
  }

  /// Returns whether [local] is on the row's disclosure marker: from its cell's
  /// start (or from the marker itself when [excludeRails] is true so clickable
  /// guide rails to its left remain distinct) through the marker and its gap,
  /// at least [_kMinTouchTarget] wide for a finger.
  bool onDisclosure(
    Offset local, {
    required bool touch,
    bool excludeRails = false,
  }) {
    final disclosure = row.disclosure;
    // A group row toggles from a tap anywhere on it (its row shape's).
    if (disclosure?.expanded == null || row.role == .group) return false;
    final found = _disclosedCell(local);
    if (found == null) return false;
    final (cell, left, width) = found;
    final into = row.rtl ? left + width - local.dx : local.dx - left;
    final pad = row.texts.paddingOf(cell);
    final leadStart = (row.rtl ? pad.right : pad.left) + disclosure!.lead;
    final extent = leadStart + row.texts.toggleSize + kMzToggleGap;
    final limit = math.min(
      width,
      touch ? math.max(extent, _kMinTouchTarget) : extent,
    );
    return into >= (excludeRails ? leadStart : 0.0) && into < limit;
  }

  /// Resolves the guide column level (`0 .. depth - 1`, or `0` for a root
  /// [MzTreeGuideStyle.thread] item with `connectsToNext`) under row-local
  /// [local] inside the disclosed tree cell, or `null` when guides are
  /// disabled or the pointer is outside all ancestor guide rails.
  int? onGuideLevel(Offset local) {
    final guides = row.treeGuides;
    if (guides == null || row.role != .data || row.disclosure == null) {
      return null;
    }
    final info = row.treeInfoAt(row.index);
    if (info == null) return null;
    if (info.depth <= 0 &&
        !(guides.style == MzTreeGuideStyle.thread &&
            (info.connectsToNext || info.connectsToPrevious))) {
      return null;
    }
    final found = _disclosedCell(local);
    if (found == null) return null;
    final (cell, left, width) = found;
    final pad = row.texts.paddingOf(cell);
    return guides.hitTestLevel(
      localPosition: local,
      gutterRect: .fromLTRB(
        left + (row.rtl ? 0 : pad.left),
        0,
        left + width - (row.rtl ? pad.right : 0),
        row.size.height,
      ),
      info: info,
      textDirection: row.textDirection,
      defaultIndent: row.resolvedTreeIndent,
      defaultAnchorX: row.texts.toggleSize * 0.5,
    );
  }

  /// What of the row is under [position], as the row's
  /// `hitTestChildren`: the fill handle's and an app row's annotations,
  /// then its widget cells in the order they paint, front first.
  bool hitTestCells(BoxHitTestResult result, Offset position) {
    if (onFillHandle(position)) result.add(HitTestEntry(_mzFillHandleCursor));
    if (row.role == .custom) result.add(HitTestEntry(_rowHover));
    if (row.firstChild == null) return false;
    final underStuck = _underStuck(position);
    for (var pass = 0; pass < 5; pass++) {
      for (final cell in row.windowCells.reversed) {
        final child = cell.child;
        if (child == null) continue;
        final reg = cell.region;
        final place =
            (switch (pass) {
              0 => reg == .leading || reg == .trailing,
              1 => reg == .leadingScrollArea || reg == .trailingScrollArea,
              2 => reg == .trailingWhenScrolledPast,
              3 => reg == .leadingWhenScrolledPast,
              _ => reg == .none && !underStuck,
            })
            ? row.cellPlaceOf(cell)
            : null;
        if (place == null) continue;
        final clip = row.visibleClipOf(row.solution!, reg);
        if (position.dx < clip.left ||
            position.dx >= clip.right ||
            position.dy < -cell.rise ||
            position.dy >= row.size.height) {
          continue;
        }
        if (result.addWithPaintOffset(
          offset:
              Offset(place.$1, -cell.rise) +
              (child.parentData! as MzCellParentData).offset,
          position: position,
          hitTest: (r, p) => child.hitTest(r, position: p),
        )) {
          return true;
        }
      }
    }
    return false;
  }

  // Whether [position] is over a scrolled-past cell stuck at the edge of
  // the pins: it covers the body cells under it.
  bool _underStuck(Offset pos) => row.windowCells.any(
    (c) =>
        mzIsScrolledPast(c.region) &&
        row.isStuck(c.column.id) &&
        switch (row.cellPlaceOf(c)) {
          (final l, final w) => pos.dx >= l && pos.dx < l + w,
          null => false,
        },
  );

  /// Returns whether the row-local [pos] is on the fill handle this row
  /// paints (within `MzCursorRangeMarks.fillHandleReach` of its corner).
  bool onFillHandle(Offset pos) {
    final marks = row.role == .data && row.hasSize ? row.cursorMarks : null;
    if (marks?.fillHandleColor == null) return false;
    final leaves = row.markLeaves ?? row.plan.displayLeavesAt(row.size.width);
    final h = marks!.fillHandleOf(leaves, row.solution);
    if (h == null || (h.$2 != row.index && h.$2 != row.index - 1)) return false;
    final id = leaves[h.$3].id;
    final (vis, full) = (
      row.cellRectOf(id),
      row.cellRectOf(id, clipped: false),
    );
    if (vis == null || full == null) return false;
    final c = h.$2 == row.index - 1
        ? Offset(row.rtl ? full.left : full.right, 0)
        : (row.rtl ? full.bottomLeft : full.bottomRight);
    if (c.dx < vis.left - 0.5 || c.dx > vis.right + 0.5) return false;
    if (row.windowCells.any(
      (x) =>
          (x.column.id == id || x.ids.contains(id)) &&
          x.region == .none &&
          (_underStuck(pos) || _underStuck(c)),
    )) {
      return false;
    }
    const r = MzCursorRangeMarks.fillHandleReach;
    return (pos.dx - c.dx).abs() <= r && (pos.dy - c.dy).abs() <= r;
  }
}

const _mzFillHandleCursor = _MzHitAnnotation(
  cursor: SystemMouseCursors.precise,
);

class _MzHitAnnotation
    with Diagnosticable
    implements MouseTrackerAnnotation, HitTestTarget {
  const _MzHitAnnotation({this.row, this.cursor = MouseCursor.defer});
  final RenderMzTableRow? row;
  @override
  final MouseCursor cursor;
  @override
  PointerEnterEventListener? get onEnter =>
      row == null ? null : (_) => row!.mouseOver = true;
  @override
  PointerExitEventListener? get onExit =>
      row == null ? null : (_) => row!.mouseOver = false;
  @override
  bool get validForMouseTracker => row?.attached ?? true;
  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {}
}

// The smallest box a finger hits reliably (Material's
// `kMinInteractiveDimension`).
const double _kMinTouchTarget = 48;
