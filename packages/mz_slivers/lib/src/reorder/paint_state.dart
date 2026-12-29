/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart'
    show MzSectionSpace, mzItemAtPlace, mzLowerBound;
import 'package:mz_slivers/src/data/mz_sliver_item_kind.dart';
import 'package:mz_slivers/src/layout/item_extents.dart';
import 'package:mz_slivers/src/layout/mz_sliver_layout.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/reorder/config.dart';
import 'package:mz_slivers/src/reorder/drop_geometry.dart';
import 'package:mz_slivers/src/reorder/types.dart';
import 'package:mz_slivers/src/widgets/section_decoration.dart';

/// The reorder drag state a [RenderMzSliver] paints: displaced items,
/// the source and its companions, drop targets and indicators, and the
/// reflow previews of layouts that reflow on reorder.
///
/// A worker of the list's reorder, as [ScrollPhysics] is of a scrollable:
/// the list's reorder engine makes it while reorder is on
/// (`MzReorderEngine.paintOf`), and the renderer holds it as
/// [RenderMzSliverBase.reorderPaint]. A list that does not reorder holds
/// none, and its paint, hit testing and layout run none of this.
@internal
final class MzSliverReorderPaint {
  /// Creates an [MzSliverReorderPaint] controller for [sliver].
  MzSliverReorderPaint(this.sliver);

  /// The list this paints the drag of.
  final RenderMzSliver sliver;

  /// Puts every child back where layout places it and drops its drag
  /// layers: reorder went off, and [sliver] drops this.
  void dispose() {
    endPreview();
    dragSourceItem = -1;
    companionItems = const [];
    for (final child in sliver.mountedChildren.followedBy(
      sliver.keptAliveChildren,
    )) {
      (child.parentData! as MzSliverParentData).resetDrag();
    }
    sliver.syncReorderCompositing();
  }

  // ---- Reorder paint state (controller-facing API) ---------------------

  int dragSourceItem = -1;
  MzDragSourceMode dragSourceMode = MzDragSourceMode.original;
  double dragSourceOpacity = 1;

  /// Opaque fill painted under a ghost source, so items displaced under it
  /// don't show through.
  Color? ghostBase;
  int? dropTargetItem;
  MzDropEdge dropTargetEdge = MzDropEdge.after;

  /// Item [index]'s natural main-axis offset in this sliver, or the end of
  /// the content for [index] == item count.
  ///
  /// Between a data change and the layout that follows, the offsets still
  /// describe the previous items; past their end this returns the end of
  /// the previous content.
  double naturalMainOffsetOf(int index) {
    final n = math.min(sliver.itemCount, sliver.items.length);
    return n == 0
        ? 0
        : index < n
        ? sliver.items.offsetAt(index)
        : sliver.items.offsetAt(n - 1) + sliver.items.extentAt(n - 1);
  }

  /// Item [index]'s natural main-axis end (`offsetAt + extentAt`), clamped to
  /// the laid-out items.
  double naturalMainEndOf(int index) {
    final n = math.min(sliver.itemCount, sliver.items.length);
    if (n == 0) return 0;
    final i = index.clamp(0, n - 1);
    return sliver.items.offsetAt(i) + sliver.items.extentAt(i);
  }

  MzDropIndicator? dropIndicator;

  void setItemDisplacement(int index, double dx, double dy) {
    final child = sliver.itemChildren[index];
    if (child == null) return;
    final pd = child.parentData! as MzSliverParentData;
    final newZero = dx == 0.0 && dy == 0.0;
    if (newZero) pd.releaseDisplaceLayer();
    final (oldDx, oldDy) = (pd.displacementDx, pd.displacementDy);
    if (oldDx == dx && oldDy == dy) return;
    final oldZero = oldDx == 0.0 && oldDy == 0.0;
    pd
      ..displacementDx = dx
      ..displacementDy = dy;
    if (oldZero != newZero) sliver.syncReorderCompositing();
    // An item held at the viewport edge paints without its displacement.
    if (pd.isHeldByPin) return;
    // Semantics rects follow the painted position (applyPaintTransform);
    // free when no semantics owner listens.
    sliver.markNeedsSemanticsUpdate();
    if (pd.displaceLayerOrNull?.layer case final layer?
        when !oldZero && !newZero && layer.attached) {
      layer.offset = Offset(dx, dy);
      if (decorationsFollowDrag ||
          sliver.treeGuidesController != null ||
          (dropIndicator != null && index == dropTargetItem)) {
        sliver.markNeedsPaint();
      }
      return;
    }
    sliver.markNeedsPaint();
  }

  /// Whether the last paint drew, while a drag was in flight, a section
  /// decoration that follows it ([MzSectionDecoration.followsDrag]) or the drop
  /// section.
  ///
  /// Only then does a displacement change repaint the sliver; otherwise
  /// displaced items move by their layers alone.
  ///
  /// Paint records it (only paint resolves the decoration builder), and
  /// it is read only on the path that moves an existing displacement
  /// layer, which a paint with that displacement made: the value is that
  /// paint's. Reset at every paint, the early returns included.
  bool decorationsFollowDrag = false;

  // Item [index]'s painted displacement along the main axis in screen
  // terms (positive moves down or right), or zero when it is unmounted
  // or moves with the drag (the source and its companions).
  double _screenMainDisplacementOf(int index) {
    if (index < 0 || index >= sliver.itemCount) return 0;
    if (index == dragSourceItem || isCompanion(index)) return 0;
    final pd = sliver.itemChildren[index]?.parentData;
    if (pd is! MzSliverParentData) return 0;
    return sliver.constraints.axis == Axis.vertical
        ? pd.paintedDisplacementDy
        : pd.paintedDisplacementDx;
  }

  void setItemSourceMode(
    int index,
    MzDragSourceMode? mode,
    double opacity, {
    Color? ghostBase,
  }) {
    if (mode == null) {
      if (dragSourceItem == -1) return;
      final prev = dragSourceItem;
      dragSourceItem = -1;
      dragSourceMode = .original;
      dragSourceOpacity = 1.0;
      this.ghostBase = null;
      (sliver.itemChildren[prev]?.parentData as MzSliverParentData?)
          ?.releaseDragLayers();
      return sliver.markReorderPaintDirty();
    }
    if (dragSourceItem == index &&
        dragSourceMode == mode &&
        dragSourceOpacity == opacity &&
        this.ghostBase == ghostBase) {
      return;
    }
    dragSourceItem = index;
    dragSourceMode = mode;
    dragSourceOpacity = opacity;
    this.ghostBase = ghostBase;
    sliver.markReorderPaintDirty();
  }

  /// Moves the drag's source item and its companions to [source] and
  /// [companions] (the drag set in a new index), keeping how they paint.
  @internal
  void followDragItems(int source, List<int> companions) {
    if (dragSourceItem == -1) return;
    dragSourceItem = source;
    if (companionItems.isNotEmpty) companionItems = companions;
    sliver.markReorderPaintDirty();
  }

  /// The drag set whose items besides the dragged one move with it
  /// ([MzReorderConfig.dragSetOf]), painted as ghosts where they are:
  /// ascending, an [MzIndexRange] for a run (O(1) however long).
  List<int> companionItems = const [];
  double companionOpacity = 1;

  /// Returns whether item [index] moves with the dragged one
  /// ([companionItems]).
  bool isCompanion(int index) =>
      index != dragSourceItem &&
      companionItems.isNotEmpty &&
      MzDropGeometry.sortedContains(companionItems, index);

  /// Paints the items of [items] at [opacity] over [ghostBase] while a
  /// drag moves them with the dragged item; an empty list paints them
  /// normally again.
  void setCompanionItems(List<int> items, double opacity, {Color? ghostBase}) {
    if (items.isEmpty && companionItems.isEmpty) return;
    // The mounted ones only hold drag layers.
    for (final MapEntry(:key, :value) in sliver.itemChildren.entries) {
      if (isCompanion(key)) {
        (value.parentData as MzSliverParentData?)?.releaseDragLayers();
      }
    }
    companionItems = items;
    companionOpacity = opacity;
    if (items.isNotEmpty) this.ghostBase = ghostBase ?? this.ghostBase;
    sliver.markReorderPaintDirty();
  }

  /// The section start whose section a drag would land in, and what paints
  /// over that section ([MzReorderConfig.sectionDropIndicator]).
  int? dropSectionItem;
  MzDropIndicator? dropSectionIndicator;

  void setDropSection(int? index, MzDropIndicator? indicator) {
    final target = indicator == null ? null : index;
    if (dropSectionItem == target && dropSectionIndicator == indicator) {
      return;
    }
    dropSectionItem = target;
    dropSectionIndicator = target == null ? null : indicator;
    sliver.markNeedsPaint();
  }

  void setDropIndicator(MzDropIndicator? indicator) {
    if (dropIndicator == indicator) return;
    dropIndicator = indicator;
    if (dropTargetItem != null) sliver.markNeedsPaint();
  }

  void setDropTarget(int? index, MzDropEdge edge) {
    if (dropTargetItem == index && dropTargetEdge == edge) return;
    dropTargetItem = index;
    dropTargetEdge = edge;
    sliver.markNeedsPaint();
  }

  /// Returns the same `BoxConstraints` the sliver imposes on item [index].
  ///
  /// Used by reorder so the floating proxy sees the same constraints as the
  /// original item regardless of inserted wrappers.
  BoxConstraints? constraintsForItemAt(int index) {
    if (sliver.geometry == null) return null;
    // Until the layout after a data change, the geometry arrays may be
    // shorter than the new item count.
    if (index < 0 ||
        index >= sliver.compiledIndex.itemCount ||
        index >= sliver.items.length) {
      return null;
    }
    final isVertical = sliver.constraints.axis == Axis.vertical;
    final cross = sliver.items.crossExtentOf(index);
    if (sliver.compiledIndex.flagsAt(index) == 0 && sliver.isItemRigid(index)) {
      final main = sliver.items.extentAt(index);
      return BoxConstraints.tightFor(
        width: isVertical ? cross : main,
        height: isVertical ? main : cross,
      );
    }
    return isVertical
        ? BoxConstraints(minWidth: cross, maxWidth: cross)
        : BoxConstraints(minHeight: cross, maxHeight: cross);
  }

  /// Items the reorder previews ([reflowShifts]) have visited so far: compared,
  /// laid out, or read back to resume the layout from.
  @visibleForTesting
  int debugPreviewVisits = 0;

  // Scratch geometry of the reorder previews, kept until
  // [endPreview].
  MzItemExtents? _preview;

  // The layout with the item at [_restFrom] dropped last, placed for the
  // items before [_restEnd]: a drop further down leaves the items before it
  // there, so each move of the drag places only the items after the drop.
  MzItemExtents? _rest;
  int _restFrom = -1;
  int _restEnd = 0;

  // The items of [_rest] before this one stand where the list has them.
  int _restStands = 0;

  /// Drops the scratch geometry of the reorder previews, at the end of a
  /// drag.
  void endPreview() {
    _preview = _rest = null;
    _restFrom = -1;
  }

  // Lays out [count] items of the list with the item at [from] moved to
  // [dropAt] into [sink], from item [start] on: the items before it stand in
  // [laidOut].
  void _layoutMoved(
    int from,
    int dropAt, {
    required MzItemExtents sink,
    required int start,
    required int count,
    required MzItemExtents laidOut,
  }) {
    sink
      ..spaceForLayout = sliver.items.spaceForLayout == null
          ? null
          : _reorderedSpace(from, dropAt, count)
      ..sectionEndsBefore = (p) =>
          sliver.compiledIndex.endsSectionBefore(p, from, dropAt);
    sliver.sliverLayout.layoutReorderPreview(
      constraints: sliver.constraints,
      textDirection: sliver.textDirection,
      count: count,
      items: _ReorderedItems(
        this,
        (p) => mzItemAtPlace(p, from, dropAt),
      ),
      sink: sink,
      start: start,
      laidOut: laidOut,
    );
  }

  // [_rest] without the item at [from], placed for the items before [end].
  MzItemExtents _restBefore(int from, int end) {
    final items = sliver.items;
    if (_restFrom != from) _restEnd = _restStands = from;
    _restFrom = from;
    _restEnd = math.max(from, math.min(_restEnd, items.unmovedBefore - 1));
    _restStands = math.min(_restStands, _restEnd);
    items.unmovedBefore = sliver.itemCount;
    final rest = _rest ??= MzItemExtents();
    if (_restStands == _restEnd) {
      _restStands = _standsUntil(end, from, sliver.itemCount - 1, _restEnd);
      _restEnd = math.max(_restEnd, _restStands);
    }
    if (end > _restEnd) {
      _layoutMoved(
        from,
        sliver.itemCount - 1,
        sink: rest,
        start: _restEnd,
        count: end,
        laidOut: _restEnd == _restStands ? items : rest,
      );
      _restEnd = end;
    }
    return rest;
  }

  // The first place in `[start, end)`, else [end], where an item of another
  // kind or extent comes, or a section ends that did not, once the item at
  // [from] moved to [dropAt]. The items before it stand, as the layout of the
  // drop leaves them ([MzItemExtents.standingBefore]).
  int _standsUntil(int end, int from, int dropAt, int start) {
    final index = sliver.compiledIndex;
    final items = sliver.items;
    var p = start;
    for (; p < end; p++) {
      assert(++debugPreviewVisits > 0, 'a debug count');
      if (items.breaksAt(p) != index.endsSectionBefore(p, from, dropAt)) break;
      final k = mzItemAtPlace(p, from, dropAt);
      if (k == p) continue;
      // A row joins the section it comes to.
      final rows = !index.isBoundary(p) && !index.isBoundary(k);
      if (!rows && index.kindAt(p) != index.kindAt(k)) break;
      if (!items.estimatedAt(k) && items.extentAt(p) != items.extentAt(k)) {
        break;
      }
    }
    return p;
  }

  // The place of item [k] once the item at [from] moved to [dropAt].
  static int _placeOf(int k, int from, int dropAt) =>
      mzItemAtPlace(k, dropAt, from);

  /// For layouts that preview a reorder (masonry, grids): how far each item in
  /// [indices] (and the dragged one) moves on screen if the item at [from]
  /// drops at gap [insert] (a pre-removal index, as in `ReorderableListView`).
  ///
  /// Null for layouts whose items shift into each other's cells along the list
  /// (lists).
  ///
  /// Items before the first place that gets an item of another kind or extent
  /// keep their places, as the drop leaves them, and flow only depends on
  /// earlier items, so only the items from the drop up to the last requested
  /// one lay out, resuming from the layout without the dragged item, which
  /// grows as the drag moves away. A masonry places each item in between once
  /// for that, as the drop will: without the dragged item its columns end apart
  /// from where they did by that item's extent in all, so they cannot line up
  /// again unless it divides among them.
  Map<int, Offset>? reflowShifts(int from, int insert, Iterable<int> indices) {
    final n = sliver.itemCount;
    if (!sliver.sliverLayout.previewsReorder ||
        from < 0 ||
        from >= n ||
        sliver.items.length != n) {
      return null;
    }
    final dropAt = (insert > from ? insert - 1 : insert).clamp(0, n - 1);
    final lo = math.min(from, dropAt);
    int newAt(int k) => _placeOf(k, from, dropAt);

    bool live(int k) {
      if (k < 0 || k >= n) return false;
      final pd = sliver.itemChildren[k]?.parentData;
      return pd is! MzSliverParentData || (!pd.keptAlive && !pd.layoutDeferred);
    }

    // Where each new position is: this list's own places when items shift
    // into each other's cells (grids) and no full-width item lies between
    // the two ends of the move, so every run keeps its items; otherwise a
    // preview of the reordered sequence from the first place it changes on.
    MzItemExtents? preview;
    MzItemExtents? rest;
    var stands = lo;
    var start = lo;
    final reflows = sliver.sliverLayout.reflowsOnReorder;
    if (reflows || _spansWithin(lo, math.max(from, dropAt))) {
      var last = dropAt;
      for (final k in indices) {
        if (live(k)) last = math.max(last, newAt(k));
      }
      if (reflows && dropAt > from) {
        rest = _restBefore(from, start = dropAt);
        stands = _restStands;
      }
      if (reflows && stands >= start) {
        rest = null;
        stands = start = _standsUntil(last + 1, from, dropAt, start);
      }
      if (start <= last) {
        _layoutMoved(
          from,
          dropAt,
          sink: preview = (_preview ??= MzItemExtents())..dropShift(),
          start: start,
          count: last + 1,
          laidOut: rest ?? sliver.items,
        );
      }
    }
    final mainReversed = axisDirectionIsReversed(sliver.paintAxisDirection);
    final axis = sliver.constraints.axis;
    // Cross offsets are already physical (layouts mirror right-to-left
    // themselves, as the grid delegate does); only the main axis flips.
    Offset shiftOf(int k) {
      final p = newAt(k);
      if (p < lo) return Offset.zero;
      final at =
          (p < stands
              ? null
              : p < start
              ? rest
              : preview) ??
          sliver.items;
      final main = at.offsetAt(p) - sliver.items.offsetAt(k);
      final cross = at.crossOffsetOf(p) - sliver.items.crossOffsetOf(k);
      return mzAxisOffset(axis, mainReversed ? -main : main, cross);
    }

    return {
      for (final k in indices)
        if (live(k)) k: shiftOf(k),
      from: shiftOf(from),
    };
  }

  // Whether a header, footer or section start lies in items
  // `[first, last]`, or a section ends between two of them: binary searches
  // over the index's sorted tables, then a walk of the segments without any.
  bool _spansWithin(int first, int last) {
    bool any(List<int> sorted) {
      final k = mzLowerBound(sorted, first);
      return k < sorted.length && sorted[k] <= last;
    }

    final index = sliver.compiledIndex;
    if (any(index.pinnedIndicesSorted) || any(index.sectionIndices)) {
      return true;
    }
    final limit = math.min(last, index.itemCount - 1);
    for (var i = math.max(0, first); i <= limit; i = index.segmentEndAfter(i)) {
      if (index.isLooseFooter(i)) return true;
      if (i > first && sliver.items.breaksAt(i)) return true;
    }
    return false;
  }

  // Reordered [MzSectionSpace] for a preview of [count] items moving [from]
  // to [dropAt].
  MzSectionSpace _reorderedSpace(int from, int dropAt, int count) {
    int newAt(int k) => _placeOf(k, from, dropAt);
    final index = sliver.compiledIndex;
    final sections = index.sectionIndices;
    if (sections.isEmpty) return MzSectionSpace.empty;
    final lo = math.min(from, dropAt);

    final joined = index.sectionOfMoved(from, dropAt);
    int newEnd(int section) {
      final old = sliver.sectionEnd(index, section);
      if (old == from) return dropAt < from ? old + 1 : old;
      final end = newAt(old);
      if (end - 1 != dropAt) return end;
      var h = joined;
      while (h >= 0 && h != section) {
        h = index.sectionParentAt(h);
      }
      return h == section ? end : dropAt;
    }

    final gaps = <int, double>{};
    void add(int at, double gap) {
      if (gap != 0) gaps[at] = (gaps[at] ?? 0) + gap;
    }

    void applySection(int h) {
      final of = sliver.spacingForSection(h);
      if (of == null) return;
      final oldNext = sliver.sectionEnd(index, h);
      final (newH, newNext) = (newAt(h), newEnd(h));
      add(newH, of.before);
      if (newNext > newH + 1) add(newH + 1, of.afterHeader);
      if (of.beforeFooter != 0 && sliver.isOwnFooter(h, oldNext - 1)) {
        final newF = newAt(oldNext - 1);
        if (newF > newH && newF < newNext) add(newF, of.beforeFooter);
      }
      add(newNext, of.after);
    }

    // The sections that item [lo] is in, or that end before it.
    var k = mzLowerBound(sections, lo);
    var h = k > 0 ? sections[k - 1] : -1;
    for (; h >= 0; h = index.sectionParentAt(h)) {
      applySection(h);
    }
    for (; k < sections.length && sections[k] <= count; k++) {
      applySection(sections[k]);
    }
    return MzSectionSpace.fromGaps(gaps);
  }

  /// Returns item [index]'s **natural** global top-left: where layout places
  /// it, without a drag's displacement or a layout transition's slide.
  ///
  /// Used by the reorder controller's geometry cache.
  Offset? naturalGlobalTopLeftForItem(int index) {
    final child = sliver.itemChildren[index];
    if (child == null || child.parentData is! MzSliverParentData) return null;
    final pd = child.parentData! as MzSliverParentData;
    if (pd.keptAlive || pd.layoutDeferred) return null;
    final painted = child.localToGlobal(.zero);
    final delta = sliver.paintedDelta(child, pd);
    return delta == .zero ? painted : painted - delta;
  }

  /// Item [index]'s natural global top-left in scroll-content coordinates,
  /// undoing drag displacement, layout transition, and any pin clamping that
  /// holds a pinned child away from its natural scroll position.
  Offset? unpinnedGlobalTopLeftForItem(int index) {
    final base = naturalGlobalTopLeftForItem(index);
    if (base == null) return null;
    final pd = sliver.itemChildren[index]?.parentData;
    if (pd is! MzSliverParentData || !pd.isHeldByPin) return base;
    final pinShift = pd.mainAxisOffset - naturalMainOffsetOf(index);
    if (pinShift == 0.0) return base;
    final signed = axisDirectionIsReversed(sliver.paintAxisDirection)
        ? -pinShift
        : pinShift;
    return base - mzAxisOffset(sliver.constraints.axis, signed);
  }

  /// Returns whether a drag in flight keeps [pd]'s child from painting: the
  /// hidden source ([MzDragSourceMode.hidden]), or a ghost at zero opacity.
  ///
  /// Such a child is not hit-tested either.
  bool hides(MzSliverParentData pd) =>
      (pd.itemIndex == dragSourceItem && dragSourceMode == .hidden) ||
      _opacityOf(pd.itemIndex) <= 0.0;

  // The opacity item [index] paints at: a companion's, a ghost source's,
  // else 1.
  double _opacityOf(int index) => isCompanion(index)
      ? companionOpacity
      : index == dragSourceItem && dragSourceMode == .ghost
      ? dragSourceOpacity
      : 1.0;

  /// Paints [child] at [offset] as the drag shows it: displaced by its own
  /// layer, faded as a ghost, or both.
  ///
  /// False when the drag hides it entirely ([hides]), so it is not painted at
  /// all.
  bool paintChild(
    PaintingContext context,
    RenderBox child,
    MzSliverParentData pd,
    Offset offset,
  ) {
    final opacity = _opacityOf(pd.itemIndex);
    if (opacity <= 0.0) {
      pd.releaseDragLayers();
      return false;
    }
    final isGhost = opacity < 1.0;
    final (dx, dy) = (pd.paintedDisplacementDx, pd.paintedDisplacementDy);
    if (dx != 0.0 || dy != 0.0) {
      assert(sliver.debugAssertReorderCompositing(this), 'compositing');
      final layer = (pd.displaceLayer.layer ?? OffsetLayer())
        ..offset = Offset(dx, dy);
      pd.displaceLayer.layer = layer;
      context.pushLayer(
        layer,
        isGhost
            ? (c, at) => _paintGhost(c, at, child, opacity)
            : (c, at) => c.paintChild(child, at),
        offset,
      );
    } else {
      pd.releaseDisplaceLayer();
      isGhost
          ? _paintGhost(context, offset, child, opacity)
          : context.paintChild(child, offset);
    }
    if (!isGhost) pd.releaseGhostLayer();
    return true;
  }

  final Paint _ghostBasePaint = Paint();

  // Paints a ghost (the source, or an item moving with it): [ghostBase]
  // under the child at [opacity].
  void _paintGhost(
    PaintingContext context,
    Offset offset,
    RenderBox child,
    double opacity,
  ) {
    final pd = child.parentData! as MzSliverParentData;
    final paint = _ghostBasePaint;
    if (ghostBase case final base?) {
      final visual = sliver.sectionVisualForItem(pd.itemIndex);
      if (visual == null) {
        context.canvas.drawRect(offset & child.size, paint..color = base);
      } else if (visual.fillColor != null || visual.gradient == null) {
        final rect = visual.clipInset.deflateRect(offset & child.size);
        if (!rect.isEmpty) {
          final fill = visual.fillColor;
          paint.color = fill != null ? Color.alphaBlend(fill, base) : base;
          context.canvas.drawRect(rect, paint);
        }
      }
    }
    assert(sliver.debugAssertReorderCompositing(this), 'compositing');
    pd.ghostLayer.layer = context.pushOpacity(
      offset,
      (opacity * 255).round(),
      (oc, oo) => oc.paintChild(child, oo),
      oldLayer: pd.ghostLayer.layer,
    );
  }

  /// Main-axis screen shifts of the start and end edges of a span from
  /// item [first] up to item [after] (exclusive) while a drag displaces
  /// rows: the edges follow [first] and the item the span ends at (else
  /// its own last item), so the span opens and closes with the gap.
  (double, double) followShifts(int first, int after) {
    if (first == dragSourceItem || isCompanion(first)) return (0, 0);
    // The content's end never moves: a drag only moves space around.
    final endShift = after >= sliver.itemCount
        ? 0.0
        : _screenMainDisplacementOf(
            after == dragSourceItem ||
                    isCompanion(after) ||
                    sliver.itemChildren[after] == null
                ? after - 1
                : after,
          );
    return (_screenMainDisplacementOf(first), endShift);
  }
}

// The items of [paint]'s list in a reordered sequence, for its reorder
// previews: [oldAt] gives the item shown at each place.
final class _ReorderedItems extends MzItemExtentSource {
  _ReorderedItems(this.paint, this.oldAt);

  final MzSliverReorderPaint paint;
  final int Function(int place) oldAt;

  @override
  double extentOf(int index) => paint.sliver.extentOf(oldAt(index));

  @override
  MzSliverItemKind kindOf(int index) {
    assert(++paint.debugPreviewVisits > 0, 'a debug count');
    return paint.sliver.kindOf(oldAt(index));
  }
}
