// ignore_for_file: cascade_invocations, one step per line

/// @docImport 'package:mz_slivers/src/widgets/sliver.dart';
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/src/data/mz_sliver_index.dart';
import 'package:mz_slivers/src/layout/mz_sliver_layout.dart';
import 'package:mz_slivers/src/render/pin_chains.dart';
import 'package:mz_slivers/src/render/render_mz_sliver.dart';
import 'package:mz_slivers/src/render/render_parent_data.dart';
import 'package:mz_slivers/src/reorder/paint_state.dart';
import 'package:mz_slivers/src/reorder/types.dart';
import 'package:mz_slivers/src/widgets/section_decoration.dart';
import 'package:mz_slivers/src/widgets/tree_guides.dart';

/// Painting of a [RenderMzSliver]: section backgrounds and decorations,
/// skeletons, rows, dividers, pinned items, the rows' clip at pinned edges,
/// ghosts and drop indicators.
@internal
mixin MzSliverPainting on RenderMzSliverBase, MzPinChains
    implements MzInternalPaintContext {
  // The decoration of the section that starts at item [header].
  MzSectionDecoration? _decorationOf(int header, {int? next}) =>
      sectionDecoration?.resolve(sectionInfoOf(header, next: next));

  // The section header enclosing [item] (or [item] itself when it starts a
  // section), or -1.
  int _enclosingHeader(int item) =>
      compiledIndex.isPinnedHeaderAt(item) || compiledIndex.isLooseHeader(item)
      ? item
      : compiledIndex.sectionParentAt(item);

  /// Effective visual bounds and surface fill from the enclosing
  /// [sectionDecoration]s covering [index], for matching a lifted drag proxy,
  /// ghost base, or drop indicator to the item's on-screen card geometry.
  @internal
  ({EdgeInsets clipInset, Color? fillColor, Gradient? gradient})?
  sectionVisualForItem(int index) {
    if (sectionDecoration == null ||
        index < 0 ||
        index >= itemCount ||
        index >= items.length ||
        geometry == null) {
      return null;
    }
    final compiled = compiledIndex;
    final headers = <int>[];
    for (
      var cur = _enclosingHeader(index);
      cur >= 0;
      cur = compiled.sectionParentAt(cur)
    ) {
      headers.add(cur);
    }
    if (headers.isEmpty) return null;

    final isVertical = constraints.axis == .vertical;
    final crossExtent = constraints.crossAxisExtent;
    final itemCrossStart = items.crossOffsetOf(index);
    final itemCrossSize = items.crossExtentOf(index);
    var cardStart = 0.0;
    var cardEnd = crossExtent;
    Color? fillColor;
    Gradient? gradient;
    var matched = false;

    for (var i = headers.length - 1; i >= 0; i--) {
      final h = headers[i];
      final dec = _decorationOf(h, next: sectionEnd(compiled, h));
      if (dec == null ||
          (index == h && !dec.includeHeader) ||
          (isOwnFooter(h, index) && !dec.includeFooter)) {
        continue;
      }
      matched = true;
      final m = dec.margin.resolve(textDirection);
      cardStart = math.max(cardStart, isVertical ? m.left : m.top);
      cardEnd = math.min(
        cardEnd,
        crossExtent - math.max<double>(0, isVertical ? m.right : m.bottom),
      );
      if (dec.decoration case final BoxDecoration box) {
        if (box.color case final c?) {
          fillColor = fillColor == null ? c : Color.alphaBlend(c, fillColor);
          gradient = null;
        } else if (box.gradient case final g?) {
          gradient = g;
        }
      }
    }
    if (!matched) return null;

    final clipLead = math.max<double>(0, cardStart - itemCrossStart);
    final clipTrail = math.max<double>(
      0,
      itemCrossStart + itemCrossSize - cardEnd,
    );
    final total = clipLead + clipTrail;
    final scale = total > itemCrossSize && total > 0
        ? math.max<double>(0, itemCrossSize) / total
        : 1.0;
    return (
      clipInset: isVertical
          ? EdgeInsets.only(left: clipLead * scale, right: clipTrail * scale)
          : EdgeInsets.only(top: clipLead * scale, bottom: clipTrail * scale),
      fillColor: fillColor,
      gradient: gradient,
    );
  }

  int _decoratedEnd(int header, int next, MzSectionDecoration section) =>
      !section.includeFooter && isOwnFooter(header, next - 1) ? next - 1 : next;

  // The painters of [sectionDecoration], while it is given.
  _SectionPaint? _sections;

  void disposeSectionPainters() {
    _sections?.dispose();
    _sections = null;
  }

  // ---- Painting --------------------------------------------------------

  final LayerHandle<ClipRectLayer> _selfClipLayer = LayerHandle();
  final LayerHandle<ClipRectLayer> _rowsClipLayer = LayerHandle();
  final List<LayerHandle<ClipRectLayer>> _pinClipLayers = [];
  final List<LayerHandle<ClipRectLayer>> _rowCardClipLayers = [];
  final List<LayerHandle<ClipRRectLayer>> _cornerClipLayers = [];
  final List<LayerHandle<ClipRRectLayer>> _pinnedCornerClipLayers = [];

  static void _trimHandles(List<LayerHandle<Layer>> handles, [int from = 0]) {
    for (var i = from; i < handles.length; i++) {
      handles[i].layer = null;
    }
  }

  static LayerHandle<T> _acquireHandle<T extends Layer>(
    List<LayerHandle<T>> pool,
    int index,
  ) {
    if (index == pool.length) pool.add(LayerHandle<T>());
    return pool[index];
  }

  /// Drops the clip layers, as the list is disposed.
  void disposePaintLayers({bool clearSections = false}) {
    _selfClipLayer.layer = null;
    _rowsClipLayer.layer = null;
    _trimHandles(_pinClipLayers);
    _trimHandles(_rowCardClipLayers);
    _trimHandles(_cornerClipLayers);
    _trimHandles(_pinnedCornerClipLayers);
    if (clearSections) _sections?.clearState();
  }

  @visibleForTesting
  ClipRectLayer? get debugSelfClipLayer => _selfClipLayer.layer;

  double get _paintOverlap => math.max<double>(0, constraints.overlap);

  // The paint direction and extent of the paint or hit test in progress.
  AxisDirection _axis = .down;
  double _extent = 0;

  void _syncPaintMetrics() {
    _axis = paintAxisDirection;
    _extent = geometry!.paintExtent;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    childManager.didPaint();
    reorderPaint?.decorationsFollowDrag = false;
    if (itemCount == 0 || !geometry!.visible) {
      treeGuidesController?.pauseForOffscreen();
      return disposePaintLayers(clearSections: true);
    }
    _syncPaintMetrics();
    final clipStart = _paintOverlap;
    if (!hasPinnedItems) {
      _trimHandles(_pinClipLayers);
      _trimHandles(_pinnedCornerClipLayers);
      if (clipStart == 0 && sectionDecoration == null) {
        _selfClipLayer.layer = null;
        return _paintContents(context, offset);
      }
    }
    if (clipStart >= _extent) {
      treeGuidesController?.pauseForOffscreen();
      return disposePaintLayers(clearSections: true);
    }
    _selfClipLayer.layer = context.pushClipRect(
      needsCompositing,
      offset,
      _mainAxisRect(clipStart, _extent),
      _paintContents,
      oldLayer: _selfClipLayer.layer,
    );
  }

  Rect _mainAxisRect(double start, double end) =>
      paintRect(_axis, _extent, start, end, 0, constraints.crossAxisExtent);

  @override
  bool isDividerBoundary(int index) =>
      compiledIndex.isBoundary(index) ||
      compiledIndex.isBoundary(index + 1) ||
      spaceBefore(index + 1) > 0;

  @override
  void fillItemSpan(
    int item,
    double start,
    double end,
    double crossStart,
    double crossEnd,
    Color color,
  ) {
    final clip = _sections?.dividerClipFor(item);
    if (clip == null) return fillSpan(start, end, crossStart, crossEnd, color);
    if (clip.isEmpty) return;
    canvas
      ..save()
      ..clipRRect(clip.shift(_rows!.offset));
    fillSpan(start, end, crossStart, crossEnd, color);
    canvas.restore();
  }

  @override
  void fillSpan(
    double start,
    double end,
    double crossStart,
    double crossEnd,
    Color color,
  ) {
    assert(
      _rows != null,
      'MzSliverPaintContext.fillSpan may only be called during '
      'MzSliverLayout.paint.',
    );
    if (reorderPaint case final r? when r.dragSourceItem >= 0) {
      r.decorationsFollowDrag = true;
    }
    final from = math.max<double>(start - constraints.scrollOffset, 0);
    final to = math.min<double>(end - constraints.scrollOffset, _extent);
    if (to <= from || crossEnd <= crossStart) return;
    final crossExtent = constraints.crossAxisExtent;
    final rtl = axisDirectionIsReversed(constraints.crossAxisDirection);
    final rect = paintRect(
      _axis,
      _extent,
      from,
      to,
      rtl ? crossExtent - crossEnd : crossStart,
      rtl ? crossExtent - crossStart : crossEnd,
    );
    canvas.drawRect(rect.shift(_rows!.offset), _scratchPaint..color = color);
  }

  double _spanStart = 0;
  double _spanEnd = 0;

  int _sectionSpan(int header, int next, MzSectionDecoration? decoration) {
    var end = next;
    _spanStart = items.offsetAt(header);
    if (decoration != null) {
      if (!decoration.includeHeader) {
        _spanStart += items.extentAt(header) + spaceBefore(header + 1);
      }
      end = _decoratedEnd(header, next, decoration);
    }
    _spanEnd =
        (end < itemCount ? items.offsetAt(end) : items.totalExtent) -
        spaceBefore(end);
    return end;
  }

  Rect? _sectionRect(
    int first,
    int last, {
    required bool follow,
    bool clamp = false,
    double? minFrom,
    double? maxFrom,
    double? maxTo,
    double? minTo,
  }) {
    if (_spanEnd <= _spanStart) return null;
    var from = _spanStart - constraints.scrollOffset;
    var to = _spanEnd - constraints.scrollOffset;
    if (follow) {
      final (startShift, endShift) = reorderPaint!.followShifts(first, last);
      final sign = axisDirectionIsReversed(_axis) ? -1 : 1;
      from += sign * startShift;
      to += sign * endShift;
    }
    if (minFrom != null && from < minFrom) from = minFrom;
    if (maxFrom != null && from > maxFrom) from = maxFrom;
    if (maxTo != null && to > maxTo) to = maxTo;
    if (minTo != null && to < minTo) to = minTo;
    if (clamp) {
      from = math.max(from, 0);
      to = math.min(to, _extent);
    }
    return (to <= from || to <= 0 || from >= _extent)
        ? null
        : _mainAxisRect(from, to);
  }

  double _edgeOf(Rect rect, {bool end = false}) => switch (_axis) {
    .down => end ? rect.bottom : rect.top,
    .up => _extent - (end ? rect.top : rect.bottom),
    .right => end ? rect.right : rect.left,
    .left => _extent - (end ? rect.left : rect.right),
  };

  final Paint _scratchPaint = Paint();

  void _paintSkeletons(
    Canvas canvas,
    Offset offset,
    MzSliverSkeleton skeleton,
    _SectionPaint? sections,
  ) {
    if (skeleton.color.a == 0) return;
    final scroll = constraints.scrollOffset;
    final first = firstItemIntersecting(scroll);
    final last = lastItemIntersecting(scroll + _extent);
    if (first < 0) return;
    final padding = skeleton.padding.resolve(textDirection);
    final rtl = textDirection == .rtl;
    final lines = math.max(1, skeleton.lines);
    final paint = _scratchPaint..color = skeleton.color;
    final hasClips = sections != null && sections.hasCornerClips;
    for (var i = first; i <= last; i++) {
      if (compiledIndex.flagsAt(i) != 0) continue;
      if (skipEmpty(i) case final next when next > i) {
        i = next - 1;
        continue;
      }
      final child = itemChildren[i];
      if (child != null && isLaidOut(child) && !childManager.isPlaceholder(i)) {
        continue;
      }
      final clip = hasClips ? sections.dividerClipFor(i) : null;
      if (clip != null && clip.isEmpty) continue;
      final main = items.offsetAt(i) - scroll;
      final cross = items.crossOffsetOf(i);
      final area = padding.deflateRect(
        paintRect(
          _axis,
          _extent,
          main,
          main + items.extentAt(i),
          cross,
          cross + items.crossExtentOf(i),
        ),
      );
      if (area.width <= 0 || area.height <= 0) continue;
      if (clip != null) {
        canvas
          ..save()
          ..clipRRect(clip.shift(offset));
      }
      final pitch = area.height / lines;
      final h = math.min(skeleton.lineExtent, lines == 1 ? pitch : pitch * 0.6);
      for (var k = 0; k < lines; k++) {
        final f = k == 0 ? 1.0 : (k == lines - 1 ? 0.6 : 0.85);
        final w = area.width * f;
        final top = area.top + k * pitch + (pitch - h) / 2;
        final left = rtl ? area.right - w : area.left;
        final bar = RRect.fromLTRBR(
          left,
          top,
          left + w,
          top + h,
          skeleton.radius,
        );
        canvas.drawRRect(bar.shift(offset), paint);
      }
      if (clip != null) canvas.restore();
    }
  }

  // ---- What the layout paints with ([MzSliverLayout.paint]) -----------

  @override
  Canvas get canvas {
    assert(
      _rows != null,
      'MzSliverPaintContext.canvas may only be read during '
      'MzSliverLayout.paint.',
    );
    return _rows!.context.canvas;
  }

  ({PaintingContext context, Offset offset})? _rows;

  final List<int> _painted = [];
  late final List<int> _paintedView = UnmodifiableListView<int>(_painted);
  bool _paintedPopulated = false;
  final List<RenderBox> _rectClipBatch = [];

  @override
  List<int> get paintedItems {
    if (_rows == null || !_paintedPopulated) {
      if (_rows != null) _paintedPopulated = true;
      _painted.clear();
      final reorder = reorderPaint;
      for (final child in mountedChildren) {
        if (!isLaidOut(child)) continue;
        final pd = pdOf(child);
        if (reorder != null && reorder.hides(pd)) continue;
        _painted.add(pd.itemIndex);
      }
    }
    return _paintedView;
  }

  @override
  bool pinsAt(int index) => compiledIndex.flagsAt(index) != 0;

  @override
  double paintedEndOf(int index) {
    final pd = pdOf(itemChildren[index]!);
    return pd.mainAxisOffset +
        items.extentAt(index) +
        scrollMainDisplacement(pd);
  }

  void _paintContents(PaintingContext context, Offset offset) {
    final (baseRowsClip, rowClipStart) = clipRowsAtPinnedEdges
        ? _rowsClip()
        : (null, _paintOverlap);
    final hasDecorated =
        sectionDecoration != null &&
        (compiledIndex.hasHeaders || compiledIndex.hasLooseSections);
    final sections = hasDecorated ? (_sections ??= _SectionPaint(this)) : null;
    if (sections == null) {
      _sections?.clearState();
    } else {
      sections.prepare(clipped: clipRowsAtPinnedEdges);
      sections.paintBackgrounds(context.canvas, offset, pinned: true);
    }
    final rowsClip = sections?.tightenRowsClip(baseRowsClip) ?? baseRowsClip;
    _usedCornerClips = _usedPinnedCornerClips = _usedRowCardClips = 0;
    if (rowsClip == null) {
      _rowsClipLayer.layer = null;
      _paintRows(context, offset, sections, rowClipStart);
    } else {
      _rowsClipLayer.layer = context.pushClipRect(
        needsCompositing,
        offset,
        rowsClip,
        (ctx, off) => _paintRows(ctx, off, sections, rowClipStart),
        oldLayer: _rowsClipLayer.layer,
      );
    }
    _paintPinnedItems(
      context,
      offset,
      sections,
      clipOverlaps: baseRowsClip != null,
    );
    _trimHandles(_rowCardClipLayers, _usedRowCardClips);
    _trimHandles(_cornerClipLayers, _usedCornerClips);
    _trimHandles(_pinnedCornerClipLayers, _usedPinnedCornerClips);
    sections?.paintTopBorders(context.canvas, pinned: true);
  }

  int _usedCornerClips = 0;
  int _usedPinnedCornerClips = 0;
  int _usedRowCardClips = 0;

  void _paintWithCorner(
    PaintingContext context,
    Offset offset,
    RenderBox child,
    (RRect, Clip)? corner, {
    bool pinned = false,
  }) {
    final hasPinnedGuides = pinned && treeGuidesController != null;
    if (corner == null) {
      if (!hasPinnedGuides) return _paintChild(context, offset, child);
      return _paintPinnedChildWithGuides(context, offset, child);
    }
    final (rrect, clip) = corner;
    if (rrect.isEmpty) return;
    final pool = pinned ? _pinnedCornerClipLayers : _cornerClipLayers;
    final handle = _acquireHandle(
      pool,
      pinned ? _usedPinnedCornerClips++ : _usedCornerClips++,
    );
    handle.layer = context.pushClipRRect(
      needsCompositing,
      offset,
      rrect.outerRect,
      rrect,
      (ctx, off) => hasPinnedGuides
          ? _paintPinnedChildWithGuides(ctx, off, child)
          : _paintChild(ctx, off, child),
      clipBehavior: clip,
      oldLayer: handle.layer,
    );
  }

  void _paintPinnedChildWithGuides(
    PaintingContext ctx,
    Offset off,
    RenderBox child,
  ) {
    final guides = treeGuidesController!;
    if (guides.guides.paintOrder == MzTreeGuidePaintOrder.behindItems) {
      guides.paintPinnedChild(ctx.canvas, off, child);
    }
    _paintChild(ctx, off, child);
    if (guides.guides.paintOrder == MzTreeGuidePaintOrder.aboveItems) {
      guides.paintPinnedChild(ctx.canvas, off, child);
    }
  }

  ({int index, bool isHeader, int depthPos}) _pinnedAtPaintOrder(int k) {
    final headers = pinnedHeaders.length;
    final isHeader = k < headers;
    final depthPos = isHeader
        ? headers - 1 - k
        : pinnedFooters.length - 1 - (k - headers);
    return (
      index: isHeader ? pinnedHeaders[depthPos] : pinnedFooters[depthPos],
      isHeader: isHeader,
      depthPos: depthPos,
    );
  }

  void _paintPinnedItems(
    PaintingContext context,
    Offset offset,
    _SectionPaint? sections, {
    required bool clipOverlaps,
  }) {
    final scroll = constraints.scrollOffset;
    final overlap = _paintOverlap;
    final hasClips = sections != null && sections.hasCornerClips;
    var usedClips = 0;
    for (var k = 0; k < pinnedCount; k++) {
      final (:index, :isHeader, :depthPos) = _pinnedAtPaintOrder(k);
      final child = itemChildren[index];
      if (child == null || !isLaidOut(child)) continue;
      final pd = pdOf(child);
      Rect? clip;
      if (clipOverlaps && depthPos > 0) {
        final pos = pd.mainAxisOffset - scroll;
        if (isHeader) {
          final end = _heldHeaderEndBefore(depthPos, scroll);
          if (pos < end - kEps) {
            clip = _mainAxisRect(end.clamp(overlap, _extent), _extent);
          }
        } else {
          final start = _heldFooterStartBefore(depthPos, scroll);
          if (pos + items.extentAt(index) > start + kEps) {
            clip = _mainAxisRect(overlap, start.clamp(overlap, _extent));
          }
        }
      }
      var rrect = hasClips ? sections.cornerClipFor(pd, child.size) : null;
      if (rrect != null && rrect.$1.isEmpty) {
        pd.releaseDisplaceLayer();
        continue;
      }
      if (rrect != null && rrect.$1.isRect) {
        final rect = rrect.$1.outerRect;
        clip = clip == null ? rect : clip.intersect(rect);
        rrect = null;
        if (clip.isEmpty) {
          pd.releaseDisplaceLayer();
          continue;
        }
      }
      if (clip == null) {
        _paintWithCorner(context, offset, child, rrect, pinned: true);
      } else {
        final h = _acquireHandle(_pinClipLayers, usedClips++);
        h.layer = context.pushClipRect(
          needsCompositing,
          offset,
          clip,
          (ctx, off) => _paintWithCorner(ctx, off, child, rrect, pinned: true),
          oldLayer: h.layer,
        );
      }
    }
    _trimHandles(_pinClipLayers, usedClips);
  }

  double _heldHeaderEndBefore(int limit, double scrollOffset) {
    var end = _paintOverlap;
    for (var i = 0; i < limit; i++) {
      final h = pinnedHeaders[i];
      final pd = itemChildren[h]?.parentData as MzSliverParentData?;
      if (pd == null || !pd.isHeldByPin) continue;
      end = math.max(end, pd.mainAxisOffset - scrollOffset + items.extentAt(h));
    }
    return end;
  }

  double _heldFooterStartBefore(
    int limit,
    double scrollOffset, [
    double? paintExtent,
  ]) {
    var start = paintExtent ?? _extent;
    for (var i = 0; i < limit; i++) {
      final f = pinnedFooters[i];
      final pd = itemChildren[f]?.parentData as MzSliverParentData?;
      if (pd == null || !pd.isHeldByPin) continue;
      start = math.min(start, pd.mainAxisOffset - scrollOffset);
    }
    return start;
  }

  /// Trailing edge in sliver paint coordinates covered by active held pinned
  /// headers and any preceding pinned sliver overlap.
  @internal
  double heldHeaderEnd(double scrollOffset) =>
      _heldHeaderEndBefore(pinnedHeaders.length, scrollOffset);

  /// Leading edge in sliver paint coordinates covered by active held pinned
  /// footers, or [paintExtent] when none are held pinned.
  @internal
  double heldFooterStart(double scrollOffset, double paintExtent) =>
      _heldFooterStartBefore(pinnedFooters.length, scrollOffset, paintExtent);

  void _paintRows(
    PaintingContext context,
    Offset offset,
    _SectionPaint? sections,
    double clipStart,
  ) {
    sections?.paintBackgrounds(context.canvas, offset, pinned: false);
    final guides = treeGuidesController;
    if (guides != null &&
        guides.guides.paintOrder == MzTreeGuidePaintOrder.behindItems) {
      guides.paintVisibleUnpinned(
        context.canvas,
        offset,
        clipStart: clipStart,
        clipEnd: _extent,
      );
    }
    if (skeleton case final s?) {
      _paintSkeletons(context.canvas, offset, s, sections);
    }
    _deferredDropIndicator = null;
    _deferDropIndicator = true;
    final hasClips = sections != null && sections.hasCornerClips;
    final isVertical = constraints.axis == .vertical;
    final scroll = constraints.scrollOffset;
    final transition = transitionActive;
    final batch = _rectClipBatch..clear();
    Rect? batchRect;
    void flush() {
      if (batch.isEmpty) return;
      final h = _acquireHandle(_rowCardClipLayers, _usedRowCardClips++);
      h.layer = context.pushClipRect(needsCompositing, offset, batchRect!, (
        ctx,
        off,
      ) {
        for (final c in batch) {
          _paintChild(ctx, off, c);
        }
      }, oldLayer: h.layer);
      batch.clear();
      batchRect = null;
    }

    for (final child in mountedChildren) {
      final pd = pdOf(child);
      if (pd.isPinned || !isLaidOut(child)) continue;
      if (!transition) {
        final main = pd.mainAxisOffset - scroll + scrollMainDisplacement(pd);
        final ext = isVertical ? child.size.height : child.size.width;
        if (main + ext <= clipStart || main >= _extent) {
          pd.releaseDisplaceLayer();
          continue;
        }
      }
      final corner = hasClips ? sections.cornerClipFor(pd, child.size) : null;
      if (corner != null && corner.$1.isEmpty) {
        pd.releaseDisplaceLayer();
        continue;
      }
      if (corner != null && corner.$1.isRect) {
        final rect = corner.$1.outerRect;
        if (batchRect != rect) {
          flush();
          batchRect = rect;
        }
        batch.add(child);
        continue;
      }
      flush();
      _paintWithCorner(context, offset, child, corner);
    }
    flush();
    if (guides != null &&
        guides.guides.paintOrder == MzTreeGuidePaintOrder.aboveItems) {
      guides.paintVisibleUnpinned(
        context.canvas,
        offset,
        clipStart: clipStart,
        clipEnd: _extent,
      );
    }
    _rows = (context: context, offset: offset);
    _paintedPopulated = false;
    try {
      sliverLayout.paint(this);
    } finally {
      _rows = null;
      _paintedPopulated = false;
      _painted.clear();
    }
    _deferDropIndicator = false;
    _deferredDropIndicator?.call(context);
    _deferredDropIndicator = null;
    sections?.paintTopBorders(context.canvas, pinned: false);
    if (reorderPaint case final r? when r.dropSectionItem != null) {
      _paintDropSection(context.canvas, offset, r);
    }
  }

  (Rect?, double) _rowsClip() {
    final scroll = constraints.scrollOffset;
    final overlap = _paintOverlap;
    if (overlap >= _extent) return (.zero, _extent);
    final start = _heldHeaderEndBefore(pinnedHeaders.length, scroll);
    final end = _heldFooterStartBefore(pinnedFooters.length, scroll);
    if (start <= overlap && end >= _extent) return (null, overlap);
    final s = start.clamp(overlap, _extent);
    return (_mainAxisRect(s, math.max(s, end.clamp(overlap, _extent))), s);
  }

  Rect? _rowsClipRect() => _rowsClip().$1;

  bool rowsClippedAt(double x, double y) {
    if (!clipRowsAtPinnedEdges || !hasPinnedItems) return false;
    _syncPaintMetrics();
    final base = _rowsClipRect();
    final rows = _sections?.tightenRowsClip(base) ?? base;
    return rows != null && !rows.contains(Offset(x, y));
  }

  bool pinnedClippedAt(int k, double mainAxisPosition) {
    if (!clipRowsAtPinnedEdges) return false;
    final (:index, :isHeader, :depthPos) = _pinnedAtPaintOrder(k);
    if (depthPos <= 0) return false;
    _syncPaintMetrics();
    final scroll = constraints.scrollOffset;
    return isHeader
        ? mainAxisPosition < _heldHeaderEndBefore(depthPos, scroll)
        : mainAxisPosition > _heldFooterStartBefore(depthPos, scroll);
  }

  void _paintChild(PaintingContext context, Offset offset, RenderBox child) {
    final pd = pdOf(child);
    final reorder = reorderPaint;
    if (reorder != null && reorder.hides(pd)) return;
    final size = child.size;
    final ext = constraints.axis == .vertical ? size.height : size.width;
    final origin = paintOrigin(
      _axis,
      _extent,
      pd.mainAxisOffset - constraints.scrollOffset,
      ext,
      pd.crossAxisOffset,
      offset,
    );
    final paintOffset = transitionActive
        ? origin + transitionOffset(child)
        : origin;
    if (reorder == null) {
      context.paintChild(child, paintOffset);
    } else if (reorder.paintChild(context, child, pd, paintOffset)) {
      final painted =
          paintOffset +
          Offset(pd.paintedDisplacementDx, pd.paintedDisplacementDy);
      _maybePaintDropIndicator(context, reorder, pd, painted, ext, size);
    }
  }

  void _paintDropSection(
    Canvas canvas,
    Offset offset,
    MzSliverReorderPaint reorder,
  ) {
    final start = reorder.dropSectionItem;
    final indicator = reorder.dropSectionIndicator;
    if (start == null || indicator == null || start >= itemCount) return;
    final next = sectionEnd(compiledIndex, start);
    final decorated =
        indicator is MzSectionDropIndicator && indicator.area == .decoration
        ? _decorationOf(start, next: next)
        : null;
    final end = _sectionSpan(start, next, decorated);
    final dragging = reorder.dragSourceItem >= 0;
    if (dragging) reorder.decorationsFollowDrag = true;
    var rect = _sectionRect(start, end, follow: dragging, clamp: true);
    if (rect == null) return;
    final dpr = _devicePixelRatio;
    if (decorated != null) {
      rect = decorated.margin.resolve(textDirection).deflateRect(rect);
      if (rect.isEmpty) return;
      (indicator as MzSectionDropIndicator).paintSection(
        canvas,
        snapRectToDevicePixels(rect.shift(offset), dpr),
        borderRadius: _SectionPaint._borderRadiusOf(
          decorated.decoration,
          textDirection,
        ),
      );
      return;
    }
    indicator.paintAligned(
      canvas,
      snapRectToDevicePixels(rect.shift(offset), dpr),
      .onto,
      _axis,
      dpr,
    );
  }

  bool _deferDropIndicator = false;
  void Function(PaintingContext)? _deferredDropIndicator;

  void _maybePaintDropIndicator(
    PaintingContext context,
    MzSliverReorderPaint reorder,
    MzSliverParentData pd,
    Offset origin,
    double childExtent,
    Size size,
  ) {
    final indicator =
        reorder.dropIndicator ??
        (reorder.dropTargetEdge == .onto
            ? const MzHighlightDropIndicator()
            : null);
    if (indicator == null || pd.itemIndex != reorder.dropTargetItem) return;
    if (_deferDropIndicator) {
      _deferredDropIndicator = (outer) => _maybePaintDropIndicator(
        outer,
        reorder,
        pd,
        origin,
        childExtent,
        size,
      );
      return;
    }
    final isVertical = constraints.axis == .vertical;
    final cross = items.crossExtentOf(pd.itemIndex);
    var rect = isVertical
        ? Rect.fromLTWH(origin.dx, origin.dy, cross, childExtent)
        : Rect.fromLTWH(origin.dx, origin.dy, childExtent, cross);
    if (sectionVisualForItem(pd.itemIndex) case final v?
        when v.clipInset != .zero) {
      final inset = v.clipInset.deflateRect(rect);
      if (!inset.isEmpty) rect = inset;
    }
    final dpr = _devicePixelRatio;
    indicator.paintAligned(
      context.canvas,
      snapRectToDevicePixels(rect, dpr),
      reorder.dropTargetEdge,
      _axis,
      dpr,
    );
  }

  double get _devicePixelRatio {
    final root = owner?.rootNode;
    return root is RenderView ? root.configuration.devicePixelRatio : 1.0;
  }
}

typedef _SectionCard = ({
  int start,
  int end,
  Rect card,
  RRect? rrect,
  Clip clip,
  bool followsPin,
});

// Paints a [MzSliverPainting]'s section decorations and caches their painters.
final class _SectionPaint {
  _SectionPaint(this.sliver);

  final MzSliverPainting sliver;
  final Map<Decoration, BoxPainter> _painters = {};
  final Map<BoxDecoration, (BoxDecoration, BoxDecoration)> _splitCache = {};
  final List<(Rect, Decoration, Rect?)> _scrollingTopBorders = [];
  final List<(Rect, Decoration, Rect?)> _pinnedTopBorders = [];
  final List<(Rect, MzSectionDecoration, Rect?)> _pinnedSections = [];
  final List<(Rect, MzSectionDecoration, Rect?)> _scrollingSections = [];
  final Map<int, _SectionCard> _cards = {};
  final List<int> _starts = <int>[];
  final Set<int> _seenHeaders = <int>{};
  final Set<Decoration> _paintedNow = <Decoration>{};

  bool _hasCornerClips = false;
  double _tightStart = -1;
  double _tightEnd = -1;
  MzSliverIndex? _preparedIndex;
  MzSectionDecoration? _preparedDecoration;
  double _preparedScrollOffset = double.nan;
  double _preparedExtent = double.nan;

  bool get hasCornerClips => _hasCornerClips;

  void clearState() {
    _resetFrame();
    _preparedIndex = null;
    _preparedDecoration = null;
    _preparedScrollOffset = _preparedExtent = double.nan;
    _releaseUnpainted();
  }

  void _resetFrame() {
    _scrollingTopBorders.clear();
    _pinnedTopBorders.clear();
    _pinnedSections.clear();
    _scrollingSections.clear();
    _cards.clear();
    _paintedNow.clear();
    _hasCornerClips = false;
    _tightStart = _tightEnd = -1;
  }

  Rect? tightenRowsClip(Rect? base) {
    if (_tightStart < 0 && _tightEnd < 0) return base;
    if (!identical(_preparedIndex, sliver.compiledIndex) ||
        _preparedDecoration != sliver.sectionDecoration ||
        _preparedScrollOffset != sliver.constraints.scrollOffset ||
        _preparedExtent != sliver._extent) {
      return base;
    }
    final baseStart = base == null
        ? sliver._paintOverlap
        : sliver._edgeOf(base);
    final baseEnd = base == null
        ? sliver._extent
        : sliver._edgeOf(base, end: true);
    final start = math.max(baseStart, _tightStart);
    final end = math.max(
      start,
      _tightEnd < 0 ? baseEnd : math.min(baseEnd, _tightEnd),
    );
    return sliver._mainAxisRect(start, end);
  }

  static RRect _intersectRRect(RRect a, RRect b) {
    if (a.isEmpty || b.isEmpty) return .zero;
    final rect = a.outerRect.intersect(b.outerRect);
    if (rect.isEmpty) return .zero;
    // Bitmask of which input RRect(s) own the intersected corner:
    // 1 = from [a], 2 = from [b], 3 = shared by both.
    Radius cornerRadius(Radius radiusA, Radius radiusB, int ownerMask) =>
        switch (ownerMask) {
          3 => .elliptical(
            math.max(radiusA.x, radiusB.x),
            math.max(radiusA.y, radiusB.y),
          ),
          1 => radiusA,
          2 => radiusB,
          _ => .zero,
        };
    int cornerOwner(
      double x,
      double edgeAx,
      double edgeBx,
      double y,
      double edgeAy,
      double edgeBy,
    ) =>
        (x == edgeAx && y == edgeAy ? 1 : 0) |
        (x == edgeBx && y == edgeBy ? 2 : 0);
    return .fromRectAndCorners(
      rect,
      topLeft: cornerRadius(
        a.tlRadius,
        b.tlRadius,
        cornerOwner(rect.left, a.left, b.left, rect.top, a.top, b.top),
      ),
      topRight: cornerRadius(
        a.trRadius,
        b.trRadius,
        cornerOwner(rect.right, a.right, b.right, rect.top, a.top, b.top),
      ),
      bottomLeft: cornerRadius(
        a.blRadius,
        b.blRadius,
        cornerOwner(rect.left, a.left, b.left, rect.bottom, a.bottom, b.bottom),
      ),
      bottomRight: cornerRadius(
        a.brRadius,
        b.brRadius,
        cornerOwner(
          rect.right,
          a.right,
          b.right,
          rect.bottom,
          a.bottom,
          b.bottom,
        ),
      ),
    );
  }

  RRect? dividerClipFor(int item) {
    final index = sliver.compiledIndex;
    RRect? out;
    for (
      var cur = sliver._enclosingHeader(item);
      cur >= 0;
      cur = index.sectionParentAt(cur)
    ) {
      final c = _cards[cur];
      if (c == null || c.rrect == null || item < c.start || item >= c.end) {
        continue;
      }
      out = out == null ? c.rrect : _intersectRRect(out, c.rrect!);
      if (out!.isEmpty) return .zero;
    }
    return out;
  }

  (RRect, Clip)? cornerClipFor(MzSliverParentData pd, Size size) {
    final idx = pd.itemIndex;
    final vertical = sliver.constraints.axis == .vertical;
    final reversed = axisDirectionIsReversed(sliver._axis);
    final start =
        pd.mainAxisOffset -
        sliver.constraints.scrollOffset +
        sliver.scrollMainDisplacement(pd);
    final end = start + (vertical ? size.height : size.width);
    final isDisplacedSource =
        sliver.reorderPaint?.dragSourceItem == idx &&
        (pd.paintedDisplacementDx != 0 || pd.paintedDisplacementDy != 0);
    RRect? merged;
    var mergedClip = Clip.hardEdge;
    bool addClip(RRect rrect, Clip clip) {
      if (rrect.isEmpty) return false;
      if (merged == null) {
        merged = rrect;
        mergedClip = clip;
      } else if ((merged = _intersectRRect(merged!, rrect)).isEmpty) {
        return false;
      }
      return true;
    }

    if (isDisplacedSource) {
      final mid = (start + end) / 2;
      for (final c in _cards.values) {
        final rrect = c.rrect;
        if (rrect == null ||
            rrect.isEmpty ||
            (pd.isHeldByPin && !c.followsPin)) {
          continue;
        }
        final rect = rrect.outerRect;
        if (mid < sliver._edgeOf(rect) ||
            mid > sliver._edgeOf(rect, end: true)) {
          continue;
        }
        if (!addClip(rrect, c.clip)) return (.zero, .hardEdge);
      }
    } else {
      final index = sliver.compiledIndex;
      for (
        var cur = sliver._enclosingHeader(idx);
        cur >= 0;
        cur = index.sectionParentAt(cur)
      ) {
        final c = _cards[cur];
        if (c == null || c.rrect == null || idx < c.start || idx >= c.end) {
          continue;
        }
        if (pd.isHeldByPin && !c.followsPin) continue;
        if (!addClip(c.rrect!, c.clip)) return (.zero, .hardEdge);
      }
    }
    if (merged == null) return null;
    final m = merged!;
    final rect = m.outerRect;
    final lead = sliver._edgeOf(rect);
    final trail = sliver._edgeOf(rect, end: true);
    final r0 = vertical
        ? math.max(m.tlRadiusY, m.trRadiusY)
        : math.max(m.tlRadiusX, m.blRadiusX);
    final r1 = vertical
        ? math.max(m.blRadiusY, m.brRadiusY)
        : math.max(m.trRadiusX, m.brRadiusX);
    final leadR = reversed ? r1 : r0;
    final trailR = reversed ? r0 : r1;
    if ((leadR > 0 && start < lead + leadR) ||
        (trailR > 0 && end > trail - trailR)) {
      return (m, mergedClip);
    }
    final cStart =
        pd.crossAxisOffset +
        (vertical ? pd.paintedDisplacementDx : pd.paintedDisplacementDy);
    final cEnd = cStart + (vertical ? size.width : size.height);
    final crossOverflow = vertical
        ? cStart < rect.left - kEps || cEnd > rect.right + kEps
        : cStart < rect.top - kEps || cEnd > rect.bottom + kEps;
    if (crossOverflow || start < lead - kEps || end > trail + kEps) {
      return (RRect.fromRectXY(rect, 0, 0), .hardEdge);
    }
    return null;
  }

  void dispose() {
    for (final painter in _painters.values) {
      painter.dispose();
    }
    _painters.clear();
    _splitCache.clear();
  }

  void _paintBox(
    Canvas canvas,
    Decoration decoration,
    Rect rect, [
    Rect? clip,
  ]) {
    if (clip != null) {
      canvas
        ..save()
        ..clipRect(clip);
    }
    _sectionPainter(decoration).paint(
      canvas,
      rect.topLeft,
      ImageConfiguration(size: rect.size, textDirection: sliver.textDirection),
    );
    if (clip != null) canvas.restore();
  }

  void paintTopBorders(Canvas canvas, {required bool pinned}) {
    final list = pinned ? _pinnedTopBorders : _scrollingTopBorders;
    for (final (rect, dec, clip) in list) {
      _paintBox(canvas, dec, rect, clip);
    }
    list.clear();
    if (pinned) _releaseUnpainted();
  }

  void paintBackgrounds(Canvas canvas, Offset offset, {required bool pinned}) {
    final list = pinned ? _pinnedSections : _scrollingSections;
    for (final (rect, section, clip) in list) {
      if (rect.isEmpty) continue;
      final shifted = rect.shift(offset);
      final pinnedClip = clip?.shift(offset);
      var decoration = section.decoration;
      if (section.borderOnTop &&
          decoration is BoxDecoration &&
          decoration.border != null) {
        final box = decoration;
        final (back, border) = _splitCache.putIfAbsent(
          box,
          () => (
            BoxDecoration(
              color: box.color,
              image: box.image,
              borderRadius: box.borderRadius,
              boxShadow: box.boxShadow,
              gradient: box.gradient,
              backgroundBlendMode: box.backgroundBlendMode,
              shape: box.shape,
            ),
            BoxDecoration(
              border: box.border,
              borderRadius: box.borderRadius,
              shape: box.shape,
            ),
          ),
        );
        (pinned ? _pinnedTopBorders : _scrollingTopBorders).add((
          shifted,
          border,
          pinnedClip,
        ));
        _paintedNow.add(border);
        decoration = back;
      }
      _paintBox(canvas, decoration, shifted, pinnedClip);
    }
    list.clear();
  }

  BoxPainter _sectionPainter(Decoration decoration) {
    _paintedNow.add(decoration);
    return _painters.putIfAbsent(
      decoration,
      () => decoration.createBoxPainter(sliver.markNeedsPaint),
    );
  }

  void prepare({required bool clipped}) {
    _resetFrame();
    final index = sliver.compiledIndex;
    final scroll = sliver.constraints.scrollOffset;
    _preparedIndex = index;
    _preparedDecoration = sliver.sectionDecoration;
    _preparedScrollOffset = scroll;
    _preparedExtent = sliver._extent;
    if (sliver.itemCount == 0 || index.sectionIndices.isEmpty) return;
    final dragging = (sliver.reorderPaint?.dragSourceItem ?? -1) >= 0;
    for (final h in _collectVisibleHeaders(index, scroll, dragging: dragging)) {
      _prepareSection(h, clipped: clipped, dragging: dragging);
    }
  }

  List<int> _collectVisibleHeaders(
    MzSliverIndex index,
    double scroll, {
    required bool dragging,
  }) {
    final starts = index.sectionIndices;
    final n = sliver.itemCount;
    final viewEnd = scroll + sliver._extent;
    final rawFirst = sliver.firstItemIntersecting(scroll);
    final rawLast = sliver.lastItemIntersecting(viewEnd);
    final first = rawFirst < 0 ? 0 : math.min(rawFirst, n - 1);
    final last = rawLast < 0 ? -1 : math.min(rawLast, n - 1);
    final headers = _starts..clear();
    final seen = _seenHeaders..clear();
    void addEnclosing(int item, {bool checkOverlap = false}) {
      if (item < 0 || item >= n) return;
      for (
        var cur = sliver._enclosingHeader(item);
        cur >= 0 && !seen.contains(cur);
        cur = index.sectionParentAt(cur)
      ) {
        if (checkOverlap) {
          final next = sliver.sectionEnd(index, cur);
          final end =
              (next < n
                  ? sliver.items.offsetAt(next)
                  : sliver.items.totalExtent) -
              sliver.spaceBefore(next);
          if (end <= scroll || sliver.items.offsetAt(cur) >= viewEnd) continue;
        }
        seen.add(cur);
        headers.add(cur);
      }
    }

    addEnclosing(first - 1, checkOverlap: true);
    addEnclosing(first, checkOverlap: last < first);
    if (last >= first) {
      for (
        var k = mzLowerBound(starts, first + 1);
        k < starts.length && starts[k] <= last;
        k++
      ) {
        addEnclosing(starts[k]);
      }
    }
    sliver.pinnedHeaders.forEach(addEnclosing);
    sliver.pinnedFooters.forEach(addEnclosing);
    if (sliver.transitionActive || dragging) {
      for (final c in sliver.mountedChildren) {
        final pd = pdOf(c);
        if (sliver.isLaidOut(c) && !pd.isPinned) addEnclosing(pd.itemIndex);
      }
    }
    headers.sort((a, b) {
      final d = index.sectionDepthAt(a) - index.sectionDepthAt(b);
      return d != 0 ? d : a - b;
    });
    return headers;
  }

  void _prepareSection(
    int header, {
    required bool clipped,
    required bool dragging,
  }) {
    final index = sliver.compiledIndex;
    final scroll = sliver.constraints.scrollOffset;
    final next = sliver.sectionEnd(index, header);
    final decoration = sliver._decorationOf(header, next: next);
    if (decoration == null) return;
    final items = sliver.items;
    final pinnedHeaders = sliver.pinnedHeaders;
    final pinnedFooters = sliver.pinnedFooters;
    final followDrag = dragging && decoration.followsDrag;
    if (followDrag) sliver.reorderPaint!.decorationsFollowDrag = true;
    final end = sliver._sectionSpan(header, next, decoration);

    // 1. Resolve pin-edge bounds when the card tracks held headers/footers.
    final headerPinPos = _heldIndexIn(pinnedHeaders, header);
    final ownFooter = sliver.isOwnFooter(header, next - 1) ? next - 1 : -1;
    final footerPinPos = ownFooter >= 0
        ? _heldIndexIn(pinnedFooters, ownFooter)
        : -1;
    double heldEdgeOf(int i) =>
        pdOf(sliver.itemChildren[i]!).mainAxisOffset - scroll;
    final pinFrom = !decoration.followsPin
        ? null
        : headerPinPos >= 0
        ? heldEdgeOf(header) +
              (decoration.includeHeader
                  ? 0
                  : items.extentAt(header) + sliver.spaceBefore(header + 1))
        : sliver._heldHeaderEndBefore(pinnedHeaders.length, scroll);
    final pinTo = !decoration.followsPin
        ? null
        : footerPinPos >= 0
        ? heldEdgeOf(ownFooter) +
              (decoration.includeFooter
                  ? items.extentAt(ownFooter)
                  : -sliver.spaceBefore(ownFooter))
        : sliver._heldFooterStartBefore(pinnedFooters.length, scroll);
    final clampedStart =
        pinFrom != null && sliver._spanStart - scroll < pinFrom;
    final clampedEnd = pinTo != null && sliver._spanEnd - scroll > pinTo;
    final rect = sliver._sectionRect(
      header,
      end,
      follow: followDrag,
      minFrom: pinFrom,
      maxFrom:
          decoration.followsPin && footerPinPos >= 0 && decoration.includeFooter
          ? heldEdgeOf(ownFooter)
          : null,
      maxTo: pinTo,
      minTo:
          decoration.followsPin && headerPinPos >= 0 && decoration.includeHeader
          ? heldEdgeOf(header) + items.extentAt(header)
          : null,
    );

    // 2. Deflate by margin and intersect with enclosing section cards.
    final borderRadius =
        _borderRadiusOf(decoration.decoration, sliver.textDirection) ?? .zero;
    final clipMode =
        decoration.clipBehavior ?? (borderRadius != .zero ? .antiAlias : .none);
    final firstItem = decoration.includeHeader ? header : header + 1;
    var card = rect == null
        ? Rect.zero
        : decoration.margin.resolve(sliver.textDirection).deflateRect(rect);
    if (card.isEmpty) card = .zero;
    for (
      var ancestorHeader = index.sectionParentAt(header);
      ancestorHeader >= 0 && !card.isEmpty;
      ancestorHeader = index.sectionParentAt(ancestorHeader)
    ) {
      final ancestor = _cards[ancestorHeader];
      if (ancestor == null ||
          header < ancestor.start ||
          header >= ancestor.end) {
        continue;
      }
      if ((headerPinPos >= 0 || footerPinPos >= 0) &&
          decoration.followsPin &&
          !ancestor.followsPin) {
        continue;
      }
      card = ancestor.card.isEmpty ? .zero : card.intersect(ancestor.card);
      if (card.isEmpty) card = .zero;
    }

    // 3. Register card geometry so rows/dividers clip cleanly to rounded corners.
    if (firstItem < end) {
      final rrect = clipMode == .none
          ? null
          : (card.isEmpty ? RRect.zero : borderRadius.toRRect(card));
      if (rrect != null) _hasCornerClips = true;
      _cards[header] = (
        start: firstItem,
        end: end,
        card: card,
        rrect: rrect,
        clip: clipMode,
        followsPin: decoration.followsPin,
      );
    }
    if (card.isEmpty) return;

    // 4. Route background to scrolling vs pinned layer and tighten row clip.
    final pinsAtStart =
        (headerPinPos >= 0 && decoration.includeHeader) || clampedStart;
    final pinsAtEnd =
        (footerPinPos >= 0 && decoration.includeFooter) || clampedEnd;
    if (!clipped || !(pinsAtStart || pinsAtEnd)) {
      return _scrollingSections.add((card, decoration, null));
    }
    final overlap = sliver._paintOverlap;
    final paintExtent = sliver._extent;
    final headerClipLimit = headerPinPos < 0
        ? pinnedHeaders.length
        : headerPinPos + (decoration.includeHeader ? 0 : 1);
    final footerClipLimit = footerPinPos < 0
        ? pinnedFooters.length
        : footerPinPos + (decoration.includeFooter ? 0 : 1);
    final clipStart = sliver
        ._heldHeaderEndBefore(headerClipLimit, scroll)
        .clamp(overlap, paintExtent);
    final clipEnd = math.max(
      clipStart,
      sliver
          ._heldFooterStartBefore(footerClipLimit, scroll)
          .clamp(overlap, paintExtent),
    );
    _pinnedSections.add((
      card,
      decoration,
      clipStart > overlap || clipEnd < paintExtent
          ? sliver._mainAxisRect(clipStart, clipEnd)
          : null,
    ));
    if (clampedStart && !(decoration.includeHeader && headerPinPos >= 0)) {
      final lead = sliver._edgeOf(card);
      _tightStart = _tightStart < 0 ? lead : math.max(_tightStart, lead);
    }
    if (clampedEnd && !(decoration.includeFooter && footerPinPos >= 0)) {
      final trail = sliver._edgeOf(card, end: true);
      _tightEnd = _tightEnd < 0 ? trail : math.min(_tightEnd, trail);
    }
  }

  static BorderRadius? _borderRadiusOf(Decoration d, TextDirection dir) =>
      switch (d) {
        BoxDecoration(:final borderRadius?) => borderRadius.resolve(dir),
        ShapeDecoration(shape: RoundedRectangleBorder(:final borderRadius)) =>
          borderRadius.resolve(dir),
        _ => null,
      };

  int _heldIndexIn(List<int> chain, int item) {
    final pos = chain.indexOf(item);
    if (pos < 0) return -1;
    final pd = sliver.itemChildren[item]?.parentData as MzSliverParentData?;
    return pd != null && pd.isHeldByPin ? pos : -1;
  }

  void _releaseUnpainted() {
    final painted = _paintedNow;
    _painters.removeWhere((decoration, painter) {
      if (painted.contains(decoration)) return false;
      painter.dispose();
      return true;
    });
    _splitCache.removeWhere((_, pair) => !painted.contains(pair.$1));
  }
}
