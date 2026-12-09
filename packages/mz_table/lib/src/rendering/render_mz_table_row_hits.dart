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
  late final _MzRowHover _rowHover = _MzRowHover(row);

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
    for (final cell in row.windowCells) {
      if (!row.disclosesIn(cell)) continue;
      final place = row.cellPlaceOf(cell);
      if (place == null) return false;
      final (left, width) = place;
      if (cell.region == .none && _underStuck(local)) return false;
      final clip = row.regionRect(row.solution!, cell.region);
      if (local.dx < clip.left || local.dx >= clip.right) return false;
      final into = row.rtl ? left + width - local.dx : local.dx - left;
      final pad = row.texts.paddingOf(cell);
      final leadStart = (row.rtl ? pad.right : pad.left) + disclosure!.lead;
      final extent = leadStart + row.texts.toggleSize + kMzToggleGap;
      final limit = math.min(
        width,
        touch ? math.max(extent, _kMinTouchTarget) : extent,
      );
      final start = excludeRails ? leadStart : 0.0;
      return into >= start && into < limit;
    }
    return false;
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
    for (final cell in row.windowCells) {
      if (!row.disclosesIn(cell)) continue;
      final place = row.cellPlaceOf(cell);
      if (place == null) return null;
      final (left, width) = place;
      if (cell.region == .none && _underStuck(local)) return null;
      final clip = row.regionRect(row.solution!, cell.region);
      if (local.dx < clip.left || local.dx >= clip.right) return null;
      final pad = row.texts.paddingOf(cell);
      final gutter = Rect.fromLTRB(
        left + (row.rtl ? 0 : pad.left),
        0,
        left + width - (row.rtl ? pad.right : 0),
        row.size.height,
      );
      return guides.hitTestLevel(
        localPosition: local,
        gutterRect: gutter,
        info: info,
        textDirection: row.textDirection,
        defaultIndent: row.resolvedTreeIndent,
        defaultAnchorX: row.texts.toggleSize * 0.5,
      );
    }
    return null;
  }

  /// What of the row is under [position], as the row's
  /// `hitTestChildren`: the fill handle's and an app row's annotations,
  /// then its widget cells in the order they paint, front first.
  bool hitTestCells(BoxHitTestResult result, Offset position) {
    // Over the fill handle the pointer shows the precise cursor: the
    // handle is an annotation of its own in the hit path, as a
    // `RenderParagraph` adds the `TextSpan` under the pointer (its
    // `MouseTrackerAnnotation.cursor`); deeper than the row's
    // `MouseRegion`, so it wins.
    if (onFillHandle(position)) result.add(HitTestEntry(_mzFillHandleCursor));
    if (row.role == .custom) result.add(HitTestEntry(_rowHover));
    // The plain pins over the scroll areas over the body, and in the body
    // the scrolled-past cells over the rest, as painted: a body cell
    // under a stuck scrolled-past cell (painted or not) takes nothing.
    final underStuck = _underStuck(position);
    for (final pass in const [0, 1, 2, 3, 4]) {
      for (final cell in row.windowCells.reversed) {
        final child = cell.child;
        if (child == null) continue;
        final region = cell.region;
        final inPass = switch (pass) {
          0 => region == .leading || region == .trailing,
          1 => region == .leadingScrollArea || region == .trailingScrollArea,
          2 => region == .trailingWhenScrolledPast,
          3 => region == .leadingWhenScrolledPast,
          _ => region == .none && !underStuck,
        };
        if (!inPass) continue;
        final place = row.cellPlaceOf(cell);
        if (place == null) continue;
        // A rising cell takes pointers over the rows above too.
        final clip = row.visibleClipOf(row.solution!, region);
        if (position.dx < clip.left ||
            position.dx >= clip.right ||
            position.dy < -cell.rise ||
            position.dy >= row.size.height) {
          continue;
        }
        final at =
            Offset(place.$1, -cell.rise) +
            (child.parentData! as MzCellParentData).offset;
        final hit = result.addWithPaintOffset(
          offset: at,
          position: position,
          hitTest: (result, transformed) =>
              child.hitTest(result, position: transformed),
        );
        if (hit) return true;
      }
    }
    return false;
  }

  // Whether [position] is over a scrolled-past cell stuck at the edge of
  // the pins: it covers the body cells under it.
  bool _underStuck(Offset position) {
    for (final cell in row.windowCells) {
      if (!mzIsScrolledPast(cell.region) || !row.isStuck(cell.column.id)) {
        continue;
      }
      if (row.cellPlaceOf(cell) case (final left, final width)
          when position.dx >= left && position.dx < left + width) {
        return true;
      }
    }
    return false;
  }

  /// Returns whether the row-local [position] is on the fill handle this row
  /// paints (within `MzCursorRangeMarks.fillHandleReach` of its corner).
  bool onFillHandle(Offset position) {
    if (row.role != .data || !row.hasSize) return false;
    final marks = row.cursorMarks;
    if (marks == null || marks.fillHandleColor == null) return false;
    final leaves = row.markLeaves ?? row.plan.displayLeavesAt(row.size.width);
    final handle = marks.fillHandleOf(
      leaves,
      marks.shownRangesFor(row.solution),
    );
    if (handle == null ||
        (handle.$2 != row.index && handle.$2 != row.index - 1)) {
      return false;
    }
    final id = leaves[handle.$3].id;
    final visible = row.cellRectOf(id);
    final full = row.cellRectOf(id, clipped: false);
    if (visible == null || full == null) return false;
    final corner = handle.$2 == row.index - 1
        ? Offset(row.rtl ? full.left : full.right, 0)
        : (row.rtl ? full.bottomLeft : full.bottomRight);
    if (corner.dx < visible.left - 0.5 || corner.dx > visible.right + 0.5) {
      return false;
    }
    for (final cell in row.windowCells) {
      if ((cell.column.id == id || cell.ids.contains(id)) &&
          cell.region == .none &&
          (_underStuck(position) || _underStuck(corner))) {
        return false;
      }
    }
    final off = position - corner;
    const reach = MzCursorRangeMarks.fillHandleReach;
    return off.dx.abs() <= reach && off.dy.abs() <= reach;
  }
}

// An app row's pointer annotation (`RenderMzTableRow.hitTestChildren`):
// the mouse entering and leaving the row, for its hovered layer, as a
// `RenderMouseRegion` is told; its cursor is the row's ancestors'.
class _MzRowHover
    with Diagnosticable
    implements MouseTrackerAnnotation, HitTestTarget {
  _MzRowHover(this.row);

  final RenderMzTableRow row;

  @override
  MouseCursor get cursor => MouseCursor.defer;

  @override
  PointerEnterEventListener? get onEnter =>
      (_) => row.mouseOver = true;

  @override
  PointerExitEventListener? get onExit =>
      (_) => row.mouseOver = false;

  @override
  bool get validForMouseTracker => row.attached;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {}
}

// The fill handle's pointer annotation (`RenderMzTableRow.hitTestChildren`):
// the precise cursor, as a `TextSpan` with a `mouseCursor` is one, and
// nothing else (the handle's drag is the row's press recognizer's).
const _MzFillHandleCursor _mzFillHandleCursor = _MzFillHandleCursor();

class _MzFillHandleCursor
    with Diagnosticable
    implements MouseTrackerAnnotation, HitTestTarget {
  const _MzFillHandleCursor();

  @override
  MouseCursor get cursor => SystemMouseCursors.precise;

  @override
  PointerEnterEventListener? get onEnter => null;

  @override
  PointerExitEventListener? get onExit => null;

  @override
  bool get validForMouseTracker => true;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {}
}

// The smallest box a finger hits reliably (Material's
// `kMinInteractiveDimension`).
const double _kMinTouchTarget = 48;
