/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_slivers/src/render/render_mz_sliver.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

// ============================================================================
// Parent data
// ============================================================================

/// Shared floating-point layout tolerance for `render/` internals.
@internal
const double kEps = precisionErrorTolerance;

/// Returns [child]'s [MzSliverParentData].
@internal
@pragma('vm:prefer-inline')
MzSliverParentData pdOf(RenderObject child) =>
    child.parentData! as MzSliverParentData;

/// Per-mounted-item metadata attached to each `RenderBox` child by the
/// [RenderMzSliver].
///
/// Holds the item's identity (index), its current main-axis offset (which
/// the renderer rewrites for active pinned items so they paint at the
/// viewport edge), and the reorder-displacement vector applied during
/// paint.
///
/// Mixed with [KeepAliveParentDataMixin] so [AutomaticKeepAlive]-driven
/// keep-alive requests are honored — see Phase 1's drop diff in
/// [RenderMzSliver.performLayout].
@internal
class MzSliverParentData extends ParentData with KeepAliveParentDataMixin {
  /// Item index this child renders: its element's [Element.slot], negative
  /// while the child is parked.
  int itemIndex = -1;

  /// Main-axis offset in scroll-content coords.
  ///
  /// For active pinned children this is rewritten to
  /// `scrollOffset + pinItemTop` so the child paints at the viewport edge
  /// regardless of its natural scroll position.
  double mainAxisOffset = 0;

  /// Cross-axis offset from the sliver's cross-axis start, written by
  /// layout next to [mainAxisOffset].
  ///
  /// Like [SliverGridParentData.crossAxisOffset], paint, hit testing and
  /// the layout transition read it here rather than from the renderer's
  /// per-item tables, which a configuration change (new data) can edit
  /// before the next layout repositions this child.
  double crossAxisOffset = 0;

  /// Whether this fixed-extent child's cross-axis relayout was deferred to a
  /// later frame under mount pacing (`staleRelayoutBudget`).
  bool layoutDeferred = false;

  /// Whether the child is currently in an active pin chain.
  ///
  /// Read by [RenderMzSliver.paint] (pinned-pass culling) and by
  /// [RenderMzSliver.showOnScreen] (already-visible early-return).
  bool isPinned = false;

  /// Whether this pinned child sits away from its natural position, held at
  /// the viewport edge.
  ///
  /// Meaningful only while [isPinned] is `true`.
  bool pinnedAwayFromNatural = false;

  /// Whether this pinned child is held away from its natural position.
  ///
  /// A child pinned at its natural position (such as the first header at the
  /// start of the list) still scrolls with the content.
  bool get isHeldByPin => isPinned && pinnedAwayFromNatural;

  /// Reorder displacement applied at paint time.
  ///
  /// Stored as raw doubles to avoid one `Offset` allocation per hot-path
  /// write (~1800 alloc/sec at 30 mounted items × 60 fps during a drag).
  /// Always zero when reorder is disabled.
  double displacementDx = 0;

  /// See [displacementDx].
  double displacementDy = 0;

  /// [displacementDx] as painted: an item held at the viewport edge by its
  /// pin stays in place while the rows under it shift.
  double get paintedDisplacementDx => isHeldByPin ? 0 : displacementDx;

  /// [displacementDy] as painted; see [paintedDisplacementDx].
  double get paintedDisplacementDy => isHeldByPin ? 0 : displacementDy;

  // Lazy per-item `OffsetLayer` for reorder displacement.
  //
  // Allocated on first install (paint sees a non-zero displacement) so
  // reorder-off / never-displaced items cost zero memory. The layer's
  // own `offset` field is mutated directly on subsequent updates — that
  // triggers `markNeedsAddToScene` without re-running the sliver's
  // `paint`. Same trick `Transform.translate` uses.
  LayerHandle<OffsetLayer>? _displaceLayerHandle;

  /// Returns the lazy layer handle, allocating it on first access.
  LayerHandle<OffsetLayer> get displaceLayer =>
      _displaceLayerHandle ??= LayerHandle<OffsetLayer>();

  /// Returns the layer handle without forcing allocation.
  ///
  /// Use this when checking whether a layer has ever been installed —
  /// `null` means the item has never been displaced.
  LayerHandle<OffsetLayer>? get displaceLayerOrNull => _displaceLayerHandle;

  /// Detaches the displacement layer if one was ever installed.
  void releaseDisplaceLayer() => _displaceLayerHandle?.layer = null;

  /// Detaches the ghost layer if one was ever installed.
  void releaseGhostLayer() => _ghostLayerHandle?.layer = null;

  /// Detaches every drag layer: the displacement and the ghost layer.
  void releaseDragLayers() {
    releaseDisplaceLayer();
    releaseGhostLayer();
  }

  /// Puts the child back where layout places it, without drag layers.
  void resetDrag() {
    displacementDx = 0;
    displacementDy = 0;
    releaseDragLayers();
  }

  LayerHandle<OpacityLayer>? _ghostLayerHandle;

  /// Lazy per-item `OpacityLayer` for painting the item as a drag ghost,
  /// reused across drag frames like [displaceLayer].
  LayerHandle<OpacityLayer> get ghostLayer =>
      _ghostLayerHandle ??= LayerHandle<OpacityLayer>();

  /// Whether the child is in the list's keep-alive bucket: kept alive outside
  /// the cache area, it is not laid out, painted, hit-tested or exposed to
  /// semantics, as in `RenderSliverMultiBoxAdaptor`'s bucket.
  ///
  /// Set by [RenderMzSliver] only.
  @override
  bool keptAlive = false;

  @override
  void detach() {
    releaseDragLayers();
    super.detach();
  }

  @override
  String toString() {
    final displaced = displacementDx != 0 || displacementDy != 0;
    return 'itemIndex=$itemIndex; '
        'mainAxisOffset=${mainAxisOffset.toStringAsFixed(1)}; '
        'crossAxisOffset=${crossAxisOffset.toStringAsFixed(1)}'
        '${isPinned ? (isHeldByPin ? '; pinned (held)' : '; pinned') : ''}'
        '${keepAlive ? '; keepAlive' : ''}'
        '${keptAlive ? ' (offstage)' : ''}'
        '${displaced ? '; displacement=(${displacementDx.toStringAsFixed(1)}, '
                  '${displacementDy.toStringAsFixed(1)})' : ''}';
  }
}
