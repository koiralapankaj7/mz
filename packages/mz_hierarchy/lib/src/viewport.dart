/// Custom virtualized 2D pan/zoom viewport with separated GPU camera
/// transform and cached world-content layers.
///
/// * **Outer camera (`_RenderMzHierarchyCamera`):** Applies `ClipRectLayer`
///   and `TransformLayer` for pan/zoom, updating only the 4×4 matrix on
///   interactive frames without re-recording any world geometry or node cards.
/// * **Inner world (`RenderMzHierarchyViewport`):** Cached `RepaintBoundary`
///   that mounts only node widgets intersecting the visible world rectangle
///   plus [MzHierarchyViewport.cacheExtent], skips both layout and paint on
///   pan/zoom frames within the cached region, paces mount bursts within a
///   strict per-frame microsecond budget while painting LOD placeholders for
///   pending cards, and paints spatially tiled connector paths in O(visible).
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_hierarchy/src/controller.dart';
import 'package:mz_hierarchy/src/edge_painter.dart';
import 'package:mz_hierarchy/src/layout_engine.dart';
import 'package:mz_hierarchy/src/semantics.dart';
import 'package:mz_hierarchy/src/types.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzLazySemanticsMixin;

/// Parent data stored on each mounted child [RenderBox] of
/// [RenderMzHierarchyViewport].
final class MzHierarchyParentData extends ContainerBoxParentData<RenderBox> {
  /// Index of this child in the current [MzHierarchyLayoutResult.nodes].
  int nodeIndex = -1;

  /// Stable node key matching the element slot.
  String? nodeKey;
}

/// Callback invoked by [RenderMzHierarchyViewport] during `performLayout` to
/// synchronize mounted child elements with visible nodes.
///
/// Returns any visible node indices that were deferred to the next frame by
/// time-budgeted progressive mount pacing (so the painter can draw LOD
/// placeholders for them with zero blank flashes).
typedef MzHierarchySyncChildren =
    List<int> Function(
      List<int> visibleIndices,
      MzHierarchyLayoutResult layout, {
      required bool forceRebuild,
      required int maxNewMounts,
      required int mountBudgetMicros,
      required double centerX,
      required double centerY,
    });

/// Low-level virtualized 2D hierarchy viewport widget.
///
/// Composes a GPU camera transform boundary over a cached world-content
/// boundary so pan and zoom frames within the mounted cache region perform
/// zero layout and zero child/edge repaints on the UI thread.
class MzHierarchyViewport extends StatelessWidget {
  /// Creates an [MzHierarchyViewport].
  const MzHierarchyViewport({
    super.key,
    required this.layout,
    required this.controller,
    required this.vsync,
    required this.style,
    required this.cacheExtent,
    required this.lodThreshold,
    required this.selectedKeys,
    required this.focusedKey,
    required this.dropTargetKey,
    required this.textDirection,
    required this.needsInitialFraming,
    required this.contentPadding,
    required this.onInitialFramed,
    required this.buildNode,
    this.lodColorAt,
    this.lodSemanticLabelAt,
    this.onLodNodeTap,
    this.semanticsResolver,
    this.semanticsScopeId,
  });

  /// Precomputed hierarchy layout.
  final MzHierarchyLayoutResult layout;

  /// Camera controller driving pan and zoom without widget rebuilds.
  final MzHierarchyController controller;

  /// What this view is attached to [controller] with.
  final TickerProvider vsync;

  /// Visual style for edges, LOD nodes, and drop target highlights.
  final MzHierarchyStyle style;

  /// Screen-space cache margin outside the visible viewport for pre-mounting.
  final double cacheExtent;

  /// Zoom scale below which full node widgets are replaced by canvas LOD rects.
  final double lodThreshold;

  /// Currently selected node keys.
  final Set<String> selectedKeys;

  /// Currently focused node key, if any.
  final String? focusedKey;

  /// Active drag-to-reparent drop target key, if any.
  final String? dropTargetKey;

  /// Effective text direction for semantics.
  final TextDirection textDirection;

  /// Whether the first non-empty layout should automatically frame the root(s).
  final bool needsInitialFraming;

  /// Content padding used when framing the initial view.
  final EdgeInsets contentPadding;

  /// Invoked once when initial framing completes inside layout.
  final VoidCallback onInitialFramed;

  /// Builds the widget subtree for the visible node at `nodeIndex`.
  final Widget Function(BuildContext context, int nodeIndex) buildNode;

  /// Optional LOD fill color lookup by `nodeIndex`.
  final Color? Function(int nodeIndex)? lodColorAt;

  /// Optional semantic label lookup for nodes rendered in low-zoom LOD mode.
  final String? Function(int nodeIndex)? lodSemanticLabelAt;

  /// Optional tap activation callback for nodes in low-zoom LOD mode.
  final void Function(int nodeIndex)? onLodNodeTap;

  /// Optional lazy semantics resolver for the viewport target.
  final MzHierarchySemanticsResolver? semanticsResolver;

  /// Optional semantics scope identifier.
  final String? semanticsScopeId;

  @override
  Widget build(BuildContext context) => _MzHierarchyCamera(
    controller: controller,
    backgroundColor: style.backgroundColor,
    lodThreshold: lodThreshold,
    devicePixelRatio: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0,
    textDirection: textDirection,
    semanticsResolver: semanticsResolver,
    semanticsScopeId: semanticsScopeId,
    lodSemanticLabelAt: lodSemanticLabelAt,
    onLodNodeTap: onLodNodeTap,
    child: _MzHierarchyWorld(
      layout: layout,
      controller: controller,
      vsync: vsync,
      style: style,
      cacheExtent: cacheExtent,
      lodThreshold: lodThreshold,
      selectedKeys: selectedKeys,
      focusedKey: focusedKey,
      dropTargetKey: dropTargetKey,
      needsInitialFraming: needsInitialFraming,
      contentPadding: contentPadding,
      onInitialFramed: onInitialFramed,
      buildNode: buildNode,
      lodColorAt: lodColorAt,
    ),
  );
}

class _MzHierarchyCamera extends SingleChildRenderObjectWidget {
  const _MzHierarchyCamera({
    required this.controller,
    required this.backgroundColor,
    required this.lodThreshold,
    required this.devicePixelRatio,
    required this.textDirection,
    required this.semanticsResolver,
    required this.semanticsScopeId,
    required this.lodSemanticLabelAt,
    required this.onLodNodeTap,
    required super.child,
  });

  final MzHierarchyController controller;
  final Color? backgroundColor;
  final double lodThreshold;
  final double devicePixelRatio;
  final TextDirection textDirection;
  final MzHierarchySemanticsResolver? semanticsResolver;
  final String? semanticsScopeId;
  final String? Function(int nodeIndex)? lodSemanticLabelAt;
  final void Function(int nodeIndex)? onLodNodeTap;

  @override
  _RenderMzHierarchyCamera createRenderObject(BuildContext context) =>
      _RenderMzHierarchyCamera(
        controller: controller,
        backgroundColor: backgroundColor,
        lodThreshold: lodThreshold,
        devicePixelRatio: devicePixelRatio,
        textDirection: textDirection,
        semanticsResolver: semanticsResolver,
        semanticsScopeId: semanticsScopeId,
        lodSemanticLabelAt: lodSemanticLabelAt,
        onLodNodeTap: onLodNodeTap,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMzHierarchyCamera renderObject,
  ) {
    renderObject
      ..controller = controller
      ..backgroundColor = backgroundColor
      ..lodThreshold = lodThreshold
      ..devicePixelRatio = devicePixelRatio
      ..textDirection = textDirection
      ..semanticsResolver = semanticsResolver
      ..semanticsScopeId = semanticsScopeId
      ..lodSemanticLabelAt = lodSemanticLabelAt
      ..onLodNodeTap = onLodNodeTap
      // A rebuild may have moved the camera, which the controller must not
      // announce to its listeners during a build.
      .._onCameraMoved();
  }
}

final class _RenderMzHierarchyCamera extends RenderProxyBox
    with MzLazySemanticsMixin {
  _RenderMzHierarchyCamera({
    required MzHierarchyController controller,
    required Color? backgroundColor,
    required double lodThreshold,
    required double devicePixelRatio,
    required TextDirection textDirection,
    required MzHierarchySemanticsResolver? semanticsResolver,
    required String? semanticsScopeId,
    required String? Function(int nodeIndex)? lodSemanticLabelAt,
    required void Function(int nodeIndex)? onLodNodeTap,
  }) : _controller = controller,
       _backgroundColor = backgroundColor,
       _lodThreshold = lodThreshold,
       _devicePixelRatio = devicePixelRatio,
       _textDirection = textDirection,
       _semanticsResolver = semanticsResolver,
       _semanticsScopeId = semanticsScopeId,
       _lodSemanticLabelAt = lodSemanticLabelAt,
       _onLodNodeTap = onLodNodeTap;

  static const SemanticsTag _kTransformSemanticsTag = SemanticsTag(
    'mz.hierarchy.transform',
  );
  static const double _kMaxSnapshotPixels = 3072;

  final LayerHandle<ClipRectLayer> _clipLayer = LayerHandle<ClipRectLayer>();
  final LayerHandle<TransformLayer> _transformLayer =
      LayerHandle<TransformLayer>();
  final Map<String, SemanticsNode> _lodSemanticsNodes =
      <String, SemanticsNode>{};

  MzHierarchyController _controller;
  Color? _backgroundColor;
  double _lodThreshold;
  double _devicePixelRatio;
  TextDirection _textDirection;
  MzHierarchySemanticsResolver? _semanticsResolver;
  String? _semanticsScopeId;
  String? Function(int nodeIndex)? _lodSemanticLabelAt;
  void Function(int nodeIndex)? _onLodNodeTap;
  bool _transformSemanticsParity = false;

  // Interactive GPU texture snapshot of the cached world layer: collapses
  // dozens of BoxShadows, Text glyph atlases, and paths into 1 textured quad
  // per pan/zoom frame, then releases back to native vector widgets at rest.
  ui.Image? _snapshotImage;
  Rect _snapshotWorldRect = Rect.zero;
  double _snapshotScale = 1;
  int _snapshotContentVersion = -1;

  // Crisp local-window GPU texture for outer-rim LOD cards + edges when
  // panning/zooming past _snapshotWorldRect (O(1) per frame at 5,000+ nodes).
  ui.Image? _outerRimImage;
  Rect _outerRimWorldRect = Rect.zero;
  int _outerRimContentVersion = -1;

  MzHierarchyController get controller => _controller;
  set controller(MzHierarchyController value) {
    if (identical(_controller, value)) return;
    if (attached) _controller.removeListener(_onCameraMoved);
    _controller = value;
    _clearSnapshot();
    if (attached) _controller.addListener(_onCameraMoved);
    markNeedsPaint();
  }

  Color? get backgroundColor => _backgroundColor;
  set backgroundColor(Color? value) {
    if (_backgroundColor == value) return;
    _backgroundColor = value;
    markNeedsPaint();
  }

  double get lodThreshold => _lodThreshold;
  set lodThreshold(double value) {
    if (_lodThreshold == value) return;
    _lodThreshold = value;
  }

  double get devicePixelRatio => _devicePixelRatio;
  set devicePixelRatio(double value) {
    if (_devicePixelRatio == value) return;
    _devicePixelRatio = value;
    _clearSnapshot();
  }

  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsSemanticsUpdate();
  }

  MzHierarchySemanticsResolver? get semanticsResolver => _semanticsResolver;
  set semanticsResolver(MzHierarchySemanticsResolver? value) {
    if (_semanticsResolver == value) return;
    _semanticsResolver = value;
    markNeedsSemanticsUpdate();
  }

  String? get semanticsScopeId => _semanticsScopeId;
  set semanticsScopeId(String? value) {
    if (_semanticsScopeId == value) return;
    _semanticsScopeId = value;
    markNeedsSemanticsUpdate();
  }

  String? Function(int nodeIndex)? get lodSemanticLabelAt =>
      _lodSemanticLabelAt;
  set lodSemanticLabelAt(String? Function(int nodeIndex)? value) {
    if (_lodSemanticLabelAt == value) return;
    _lodSemanticLabelAt = value;
    if (owner?.semanticsOwner != null && _isLodActive) {
      markNeedsSemanticsUpdate();
    }
  }

  void Function(int nodeIndex)? get onLodNodeTap => _onLodNodeTap;
  set onLodNodeTap(void Function(int nodeIndex)? value) {
    if (_onLodNodeTap == value) return;
    _onLodNodeTap = value;
    if (owner?.semanticsOwner != null && _isLodActive) {
      markNeedsSemanticsUpdate();
    }
  }

  void _clearSnapshot() {
    _snapshotImage?.dispose();
    _snapshotImage = null;
    _snapshotWorldRect = Rect.zero;
    _snapshotContentVersion = -1;
    _clearOuterRim();
  }

  void _clearOuterRim() {
    _outerRimImage?.dispose();
    _outerRimImage = null;
    _outerRimWorldRect = Rect.zero;
    _outerRimContentVersion = -1;
  }

  bool get _isLodActive =>
      _lodThreshold > 0 && _controller.zoomScale < _lodThreshold;

  void _onCameraMoved() {
    markNeedsPaint();
    if (owner?.semanticsOwner == null) return;
    // LOD cards move as one picture. Their semantics nodes, one for everybody
    // in view, would each have to move with every frame of the way, so they
    // follow when the camera has arrived.
    if (_isLodActive && _controller.isInteracting) return;
    // Work around Flutter 3.47 leaving unchanged child SemanticsNode
    // transforms stale when a semantic-boundary parent pans or zooms.
    _transformSemanticsParity = !_transformSemanticsParity;
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _controller.addListener(_onCameraMoved);
  }

  @override
  void detach() {
    _controller.removeListener(_onCameraMoved);
    _clearSnapshot();
    _lodSemanticsNodes.clear();
    stopWaitingForSemantics();
    super.detach();
  }

  @override
  void dispose() {
    _clearSnapshot();
    _lodSemanticsNodes.clear();
    _clipLayer.layer = null;
    _transformLayer.layer = null;
    super.dispose();
  }

  @override
  bool get isRepaintBoundary => true;

  Matrix4 _paintTransform() {
    final pan = _controller.panOffset;
    final scale = _controller.zoomScale;
    return Matrix4.identity()
      ..translateByDouble(pan.dx, pan.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  Rect _visibleWorldRect({double margin = 0}) {
    final scale = _controller.zoomScale;
    if (!scale.isFinite || scale <= 0 || size.isEmpty) return Rect.zero;
    final pan = _controller.panOffset;
    final worldMargin = margin / scale;
    final left = (0.0 - pan.dx) / scale - worldMargin;
    final top = (0.0 - pan.dy) / scale - worldMargin;
    final right = (size.width - pan.dx) / scale + worldMargin;
    final bottom = (size.height - pan.dy) / scale + worldMargin;
    if (!left.isFinite ||
        !top.isFinite ||
        !right.isFinite ||
        !bottom.isFinite) {
      return Rect.zero;
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  ui.Image? _resolveInteractiveSnapshot(RenderMzHierarchyViewport world) {
    final scale = _controller.zoomScale;
    final liveLod = _isLodActive;
    final keepSnapshotForDrain =
        _snapshotImage != null &&
        _snapshotContentVersion == world.contentVersion &&
        (world.hasPendingMounts || _controller.isDrainingMounts);

    // Only use the GPU snapshot while the camera moves by itself (and while
    // draining mounts after it arrives). Drags and pinches, which may rest at
    // any point, composite the live RepaintBoundary directly at native DPR so
    // text stays razor-sharp, newly revealed cards mount live, and dynamic card
    // repaints appear at once.
    if ((!_controller.isAnimating && !keepSnapshotForDrain) ||
        liveLod ||
        world.isLodActive ||
        world.childCount == 0 ||
        !world.hasPaintedLayer) {
      _clearSnapshot();
      return null;
    }

    // While settling and draining newly visible cards in the background, hold
    // the existing GPU snapshot + outer-rim texture so SkWasm never pays a
    // full live-widget raster spike until all cards finish mounting.
    if (keepSnapshotForDrain) {
      return _snapshotImage;
    }

    final worldRect = world.mountedWorldRect;
    if (worldRect.isEmpty || !scale.isFinite || scale <= 0) {
      _clearSnapshot();
      return null;
    }

    // Never allocate a throwaway GPU texture while world is repainting or
    // progressively draining new mounts across frames.
    if (world.worldPaintPending || world.hasPendingMounts) {
      if (_snapshotImage != null &&
          _snapshotContentVersion == world.contentVersion) {
        return _snapshotImage;
      }
      _clearSnapshot();
      return null;
    }

    // Reuse existing GPU snapshot while layout/style/selection is unchanged.
    // When zooming IN substantially (> 1.65x), recapture at higher resolution
    // over the smaller visible rect so zoomed-in cards remain razor-sharp.
    final ratio = _snapshotScale > 0 ? scale / _snapshotScale : 1.0;
    if (_snapshotImage != null &&
        _snapshotContentVersion == world.contentVersion &&
        ratio <= 1.65) {
      return _snapshotImage;
    }

    final desiredRatio = (scale * _devicePixelRatio).clamp(
      1.0,
      math.max<double>(1.5, _devicePixelRatio),
    );
    final visible = _visibleWorldRect(margin: 80);
    final exceedsCapAtNativeDpr =
        worldRect.width * desiredRatio > _kMaxSnapshotPixels ||
        worldRect.height * desiredRatio > _kMaxSnapshotPixels;
    final captureRect =
        !visible.isEmpty &&
            ((_snapshotImage != null && ratio > 1.65) || exceedsCapAtNativeDpr)
        ? visible.intersect(worldRect)
        : worldRect;
    if (captureRect.isEmpty) return _snapshotImage;

    _clearSnapshot();
    final maxRatioW =
        _kMaxSnapshotPixels / math.max<double>(1, captureRect.width);
    final maxRatioH =
        _kMaxSnapshotPixels / math.max<double>(1, captureRect.height);
    final pixelRatio = math.min<double>(
      desiredRatio,
      math.min<double>(maxRatioW, maxRatioH),
    );
    if (!pixelRatio.isFinite || pixelRatio <= 0.05) return null;

    final captured = world.captureWorldSnapshot(captureRect, pixelRatio);
    if (captured == null) return null;
    _snapshotImage = captured;
    _snapshotWorldRect = captureRect;
    _snapshotScale = scale;
    _snapshotContentVersion = world.contentVersion;
    return captured;
  }

  ui.Image? _resolveOuterRimImage(
    RenderMzHierarchyViewport world,
    Rect visibleWorld,
    double zoomScale,
  ) {
    final layoutBounds = world.layoutWorldBounds;
    if (layoutBounds.isEmpty) return null;
    final needed = visibleWorld.intersect(layoutBounds);
    if (needed.isEmpty) return null;

    if (_outerRimImage != null &&
        _outerRimContentVersion == world.contentVersion &&
        needed.left >= _outerRimWorldRect.left - 0.5 &&
        needed.top >= _outerRimWorldRect.top - 0.5 &&
        needed.right <= _outerRimWorldRect.right + 0.5 &&
        needed.bottom <= _outerRimWorldRect.bottom + 0.5) {
      return _outerRimImage;
    }

    _clearOuterRim();
    // Cover a generous local window around the camera (clamped to layout
    // bounds) so a single crisp texture handles long pans and zoom-outs with
    // O(1) per-frame cost even on 5,000+ node trees.
    final expandW = visibleWorld.width * 0.9;
    final expandH = visibleWorld.height * 0.9;
    final desired = Rect.fromLTRB(
      visibleWorld.left - expandW,
      visibleWorld.top - expandH,
      visibleWorld.right + expandW,
      visibleWorld.bottom + expandH,
    );
    final captureRect = desired.intersect(layoutBounds);
    if (captureRect.isEmpty) return null;

    final maxDim = math.max<double>(captureRect.width, captureRect.height);
    if (!maxDim.isFinite || maxDim <= 0) return null;
    final pixelRatio = math.min<double>(1, _kMaxSnapshotPixels / maxDim);
    final captured = world.captureLocalLodImage(
      captureRect,
      pixelRatio: pixelRatio,
      zoomScale: zoomScale,
      excludeLodRect: _snapshotWorldRect,
    );
    if (captured == null) return null;
    _outerRimImage = captured;
    _outerRimWorldRect = captureRect;
    _outerRimContentVersion = world.contentVersion;
    return captured;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) {
      _clearSnapshot();
      _clipLayer.layer = null;
      _transformLayer.layer = null;
      return;
    }

    if (_backgroundColor case final bg?) {
      context.canvas.drawRect(offset & size, Paint()..color = bg);
    }

    final world = child;
    if (world == null) {
      _clearSnapshot();
      _clipLayer.layer = null;
      _transformLayer.layer = null;
      return;
    }

    final worldViewport = world is RenderMzHierarchyViewport ? world : null;
    final scale = _controller.zoomScale;
    final liveLod = _isLodActive;
    final animateDirectLod =
        worldViewport != null &&
        (liveLod
            ? _controller.isInteracting
            : _controller.isAnimating && worldViewport.childCount == 0);
    final snapshot = !animateDirectLod && worldViewport != null
        ? _resolveInteractiveSnapshot(worldViewport)
        : null;
    if (animateDirectLod) {
      _clearSnapshot();
    }

    final transform = _paintTransform();
    _clipLayer.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (clipContext, clipOffset) {
        _transformLayer.layer = clipContext.pushTransform(
          needsCompositing,
          clipOffset,
          transform,
          (transformContext, innerOffset) {
            if (animateDirectLod) {
              if (!worldViewport.paintCachedLodOverview(
                transformContext.canvas,
                innerOffset,
              )) {
                final visible = _visibleWorldRect(margin: 24);
                if (!visible.isEmpty) {
                  worldViewport.paintDirectLod(
                    transformContext.canvas,
                    innerOffset,
                    visibleWorldRect: visible,
                    zoomScale: scale,
                  );
                }
              }
            } else if (snapshot != null && worldViewport != null) {
              // If the user zoomed out past the cached snapshot boundary while
              // still in card mode, draw a crisp cached local-window LOD
              // texture underneath (excluding _snapshotWorldRect so there is
              // zero bleed behind live cards and O(1) cost at 5,000+ nodes).
              final visible = _visibleWorldRect(margin: 24);
              final needsOuterRim =
                  !visible.isEmpty &&
                  (visible.left < _snapshotWorldRect.left ||
                      visible.top < _snapshotWorldRect.top ||
                      visible.right > _snapshotWorldRect.right ||
                      visible.bottom > _snapshotWorldRect.bottom);
              if (needsOuterRim) {
                final rim = _resolveOuterRimImage(
                  worldViewport,
                  visible,
                  scale,
                );
                if (rim != null) {
                  final rimSrc = Rect.fromLTWH(
                    0,
                    0,
                    rim.width.toDouble(),
                    rim.height.toDouble(),
                  );
                  transformContext.canvas.drawImageRect(
                    rim,
                    rimSrc,
                    _outerRimWorldRect.shift(innerOffset),
                    Paint()..filterQuality = FilterQuality.medium,
                  );
                }
              }
              final src = Rect.fromLTWH(
                0,
                0,
                snapshot.width.toDouble(),
                snapshot.height.toDouble(),
              );
              final dst = _snapshotWorldRect.shift(innerOffset);
              transformContext.canvas.drawImageRect(
                snapshot,
                src,
                dst,
                Paint()..filterQuality = FilterQuality.medium,
              );
            } else {
              // Because [world] is its own RepaintBoundary, paintChild simply
              // reuses its cached OffsetLayer on transform-only frames without
              // re-recording edges or node cards.
              transformContext.paintChild(world, innerOffset);
            }
          },
          oldLayer: _transformLayer.layer,
        );
      },
      oldLayer: _clipLayer.layer,
    );
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (_isLodActive) return false;
    final world = child;
    if (world == null) return false;
    return result.addWithPaintTransform(
      transform: _paintTransform(),
      position: position,
      hitTest: (hitResult, transformedPosition) =>
          world.hitTest(hitResult, position: transformedPosition),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(_paintTransform());
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true
      ..textDirection = _textDirection;
    if (_transformSemanticsParity) {
      config.addTagForChildren(_kTransformSemanticsTag);
    }

    if (shouldResolveSemantics) {
      _semanticsResolver?.applyTo(
        config,
        MzHierarchyViewportTarget(scopeId: _semanticsScopeId),
        textDirection: _textDirection,
        preserveBoundary: true,
      );
    }

    if (config.label.isEmpty) {
      config.label = 'Hierarchy view';
    }
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    final world = child;
    final worldViewport = world is RenderMzHierarchyViewport ? world : null;
    if (!_isLodActive ||
        worldViewport == null ||
        worldViewport.hierarchyLayout.isEmpty ||
        size.isEmpty) {
      _lodSemanticsNodes.clear();
      super.assembleSemanticsNode(node, config, children);
      return;
    }

    final visible = _visibleWorldRect();
    final layout = worldViewport.hierarchyLayout;
    final visibleIndices = visible.isEmpty
        ? const <int>[]
        : layout.queryVisibleNodes(
            visible.left,
            visible.top,
            visible.right,
            visible.bottom,
          );

    final activeKeys = <String>{};
    final lodChildren = <SemanticsNode>[];

    for (final idx in visibleIndices) {
      final layoutNode = layout.nodes[idx];
      final tl = _controller.worldToViewport(
        Offset(layoutNode.x, layoutNode.y),
      );
      final br = _controller.worldToViewport(
        Offset(layoutNode.right, layoutNode.bottom),
      );
      if (br.dx <= 0 ||
          br.dy <= 0 ||
          tl.dx >= size.width ||
          tl.dy >= size.height) {
        continue;
      }

      final nodeRect = Rect.fromLTRB(
        tl.dx,
        tl.dy,
        math.max(tl.dx + 1, br.dx),
        math.max(tl.dy + 1, br.dy),
      );
      final isSelected = worldViewport.selectedKeys.contains(layoutNode.key);
      final isFocused = worldViewport.focusedKey == layoutNode.key;
      final customLabel = _lodSemanticLabelAt?.call(idx);

      final childConfig = SemanticsConfiguration()
        ..isSemanticBoundary = true
        ..isSelected = isSelected
        ..isFocused = isFocused
        ..textDirection = _textDirection;
      if (layoutNode.hasChildren) {
        childConfig.isExpanded = layoutNode.isExpanded;
      }
      if (customLabel != null && customLabel.isNotEmpty) {
        childConfig.label = customLabel;
      }
      if (_onLodNodeTap != null) {
        childConfig.onTap = () => _onLodNodeTap!(idx);
      }
      if (shouldResolveSemantics) {
        _semanticsResolver?.applyTo(
          childConfig,
          MzHierarchyNodeTarget(
            scopeId: _semanticsScopeId,
            nodeKey: layoutNode.key,
            depth: layoutNode.depth,
            isSelected: isSelected,
            isExpanded: layoutNode.isExpanded,
            hasChildren: layoutNode.hasChildren,
            isAssistant: layoutNode.isAssistant,
          ),
          textDirection: _textDirection,
          preserveBoundary: true,
        );
      }
      if (childConfig.label.isEmpty) {
        childConfig.label = layoutNode.key;
      }

      activeKeys.add(layoutNode.key);
      final semNode =
          _lodSemanticsNodes.putIfAbsent(layoutNode.key, SemanticsNode.new)
            ..rect = nodeRect
            ..updateWith(config: childConfig);
      lodChildren.add(semNode);
    }

    _lodSemanticsNodes.removeWhere((k, _) => !activeKeys.contains(k));
    super.assembleSemanticsNode(node, config, lodChildren);
  }
}

class _MzHierarchyWorld extends RenderObjectWidget {
  const _MzHierarchyWorld({
    required this.layout,
    required this.controller,
    required this.vsync,
    required this.style,
    required this.cacheExtent,
    required this.lodThreshold,
    required this.selectedKeys,
    required this.focusedKey,
    required this.dropTargetKey,
    required this.needsInitialFraming,
    required this.contentPadding,
    required this.onInitialFramed,
    required this.buildNode,
    this.lodColorAt,
  });

  final MzHierarchyLayoutResult layout;
  final MzHierarchyController controller;
  final TickerProvider vsync;
  final MzHierarchyStyle style;
  final double cacheExtent;
  final double lodThreshold;
  final Set<String> selectedKeys;
  final String? focusedKey;
  final String? dropTargetKey;
  final bool needsInitialFraming;
  final EdgeInsets contentPadding;
  final VoidCallback onInitialFramed;
  final Widget Function(BuildContext context, int nodeIndex) buildNode;
  final Color? Function(int nodeIndex)? lodColorAt;

  @override
  _MzHierarchyViewportElement createElement() =>
      _MzHierarchyViewportElement(this);

  @override
  RenderMzHierarchyViewport createRenderObject(BuildContext context) =>
      RenderMzHierarchyViewport(
        layout: layout,
        controller: controller,
        vsync: vsync,
        style: style,
        cacheExtent: cacheExtent,
        lodThreshold: lodThreshold,
        selectedKeys: selectedKeys,
        focusedKey: focusedKey,
        dropTargetKey: dropTargetKey,
        needsInitialFraming: needsInitialFraming,
        contentPadding: contentPadding,
        onInitialFramed: onInitialFramed,
        lodColorAt: lodColorAt,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMzHierarchyViewport renderObject,
  ) {
    renderObject
      ..hierarchyLayout = layout
      ..controller = controller
      ..vsync = vsync
      ..style = style
      ..cacheExtent = cacheExtent
      ..lodThreshold = lodThreshold
      ..selectedKeys = selectedKeys
      ..focusedKey = focusedKey
      ..dropTargetKey = dropTargetKey
      ..needsInitialFraming = needsInitialFraming
      ..contentPadding = contentPadding
      ..onInitialFramed = onInitialFramed
      ..lodColorAt = lodColorAt
      ..markChildrenNeedRebuild();
  }
}

final class _MzHierarchyViewportElement extends RenderObjectElement {
  _MzHierarchyViewportElement(_MzHierarchyWorld super.widget);

  final Map<String, Element> _children = <String, Element>{};

  @override
  _MzHierarchyWorld get widget => super.widget as _MzHierarchyWorld;

  @override
  RenderMzHierarchyViewport get renderObject =>
      super.renderObject as RenderMzHierarchyViewport;

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    renderObject.onSyncVisibleChildren = _syncVisibleChildren;
  }

  @override
  void update(_MzHierarchyWorld newWidget) {
    super.update(newWidget);
    renderObject.markChildrenNeedRebuild();
  }

  @override
  void performRebuild() {
    super.performRebuild();
    renderObject.markNeedsLayout();
  }

  @override
  void unmount() {
    renderObject.onSyncVisibleChildren = null;
    super.unmount();
    _children.clear();
  }

  @override
  void visitChildren(ElementVisitor visitor) {
    for (final child in _children.values) {
      visitor(child);
    }
  }

  @override
  void forgetChild(Element child) {
    final slot = child.slot;
    if (slot is String) {
      _children.remove(slot);
    }
    super.forgetChild(child);
  }

  @override
  void insertRenderObjectChild(
    covariant RenderBox child,
    covariant String slot,
  ) {
    renderObject.insertChildForKey(slot, child);
  }

  @override
  void moveRenderObjectChild(
    covariant RenderBox child,
    covariant String oldSlot,
    covariant String newSlot,
  ) {
    renderObject.moveChildKey(oldSlot, newSlot, child);
  }

  @override
  void removeRenderObjectChild(
    covariant RenderBox child,
    covariant String slot,
  ) {
    renderObject.removeChildForKey(slot, child);
  }

  List<int> _syncVisibleChildren(
    List<int> visibleIndices,
    MzHierarchyLayoutResult layout, {
    required bool forceRebuild,
    required int maxNewMounts,
    required int mountBudgetMicros,
    required double centerX,
    required double centerY,
  }) {
    var deferred = const <int>[];
    owner!.buildScope(this, () {
      // Build set of desired visible keys -> nodeIndex.
      final desired = <String, int>{};
      for (var i = 0; i < visibleIndices.length; i++) {
        final idx = visibleIndices[i];
        desired[layout.nodes[idx].key] = idx;
      }

      // Unmount children that scrolled out of the visible + cache region.
      if (_children.isNotEmpty) {
        final toRemove = <String>[];
        for (final key in _children.keys) {
          if (!desired.containsKey(key)) {
            toRemove.add(key);
          }
        }
        for (var i = 0; i < toRemove.length; i++) {
          final key = toRemove[i];
          final element = _children.remove(key);
          if (element != null) {
            updateChild(element, null, key);
          }
        }
      }

      // Partition desired visible nodes into already-mounted vs newly-visible.
      final newNodeIndices = <int>[];
      for (final entry in desired.entries) {
        final key = entry.key;
        final nodeIndex = entry.value;
        final existing = _children[key];
        if (existing == null) {
          newNodeIndices.add(nodeIndex);
        } else {
          if (forceRebuild) {
            final built = widget.buildNode(this, nodeIndex);
            final updated = updateChild(existing, built, key);
            if (updated != null) {
              _children[key] = updated;
            } else {
              _children.remove(key);
            }
          }
          renderObject.updateChildNodeIndex(key, nodeIndex);
        }
      }

      if (newNodeIndices.isEmpty) return;

      // When pacing mounts during active zoom/pan animations, sort closest to
      // viewport center first and enforce both a hard count cap and a real
      // microsecond time budget so heavy consumer cards never blow the 120 Hz
      // frame budget.
      final paced = maxNewMounts > 0 && newNodeIndices.length > 1;
      if (paced) {
        newNodeIndices.sort((a, b) {
          final na = layout.nodes[a];
          final nb = layout.nodes[b];
          final da =
              (na.centerX - centerX) * (na.centerX - centerX) +
              (na.centerY - centerY) * (na.centerY - centerY);
          final db =
              (nb.centerX - centerX) * (nb.centerX - centerX) +
              (nb.centerY - centerY) * (nb.centerY - centerY);
          return da.compareTo(db);
        });
      }

      final hardLimit = maxNewMounts > 0 && newNodeIndices.length > maxNewMounts
          ? maxNewMounts
          : newNodeIndices.length;
      final sw = paced && mountBudgetMicros > 0 ? (Stopwatch()..start()) : null;

      var mountedCount = 0;
      for (var i = 0; i < hardLimit; i++) {
        if (sw != null &&
            mountedCount > 0 &&
            sw.elapsedMicroseconds >= mountBudgetMicros) {
          break;
        }
        final nodeIndex = newNodeIndices[i];
        final key = layout.nodes[nodeIndex].key;
        final built = widget.buildNode(this, nodeIndex);
        final created = updateChild(null, built, key);
        if (created != null) {
          _children[key] = created;
        }
        renderObject.updateChildNodeIndex(key, nodeIndex);
        mountedCount++;
      }

      if (mountedCount < newNodeIndices.length) {
        deferred = newNodeIndices.sublist(mountedCount);
      }
    });
    return deferred;
  }
}

/// Custom virtualized 2D world-space [RenderBox] viewport.
///
/// Sits inside [_RenderMzHierarchyCamera] as a cached `RepaintBoundary`. On
/// pan/zoom frames that stay within `_mountedWorldRect` (and same LOD/stroke
/// band), performs zero layout and zero paint — the camera simply updates its
/// GPU `TransformLayer` matrix over this cached layer.
final class RenderMzHierarchyViewport extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, MzHierarchyParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, MzHierarchyParentData> {
  /// Creates a [RenderMzHierarchyViewport].
  RenderMzHierarchyViewport({
    required MzHierarchyLayoutResult layout,
    required MzHierarchyController controller,
    required this.vsync,
    required MzHierarchyStyle style,
    required double cacheExtent,
    required double lodThreshold,
    required Set<String> selectedKeys,
    required String? focusedKey,
    required String? dropTargetKey,
    required this.needsInitialFraming,
    required EdgeInsets contentPadding,
    required this.onInitialFramed,
    Color? Function(int nodeIndex)? lodColorAt,
  }) : _layout = layout,
       _controller = controller,
       _style = style,
       _cacheExtent = cacheExtent,
       _lodThreshold = lodThreshold,
       _selectedKeys = selectedKeys,
       _focusedKey = focusedKey,
       _dropTargetKey = dropTargetKey,
       _contentPadding = contentPadding,
       _lodColorAt = lodColorAt;

  // Pace newly mounted cards during post-zoom settle draining to keep build,
  // layout, and paint under ~2 ms per 120 Hz frame.
  static const int _kMaxNewMountsPerAnimatedFrame = 3;
  static const int _kMountBudgetMicros = 900;

  /// Element-side child sync callback assigned on mount and cleared on unmount.
  MzHierarchySyncChildren? onSyncVisibleChildren;

  /// What the view of this viewport is attached to the controller with.
  TickerProvider vsync;

  /// Whether initial automatic root framing is pending.
  bool needsInitialFraming;

  /// Callback notified once initial framing has positioned the viewport.
  VoidCallback onInitialFramed;

  final Map<String, RenderBox> _childrenByKey = <String, RenderBox>{};

  MzHierarchyLayoutResult _layout;
  MzHierarchyController _controller;
  MzHierarchyStyle _style;
  double _cacheExtent;
  double _lodThreshold;
  Set<String> _selectedKeys;
  String? _focusedKey;
  String? _dropTargetKey;
  EdgeInsets _contentPadding;
  Color? Function(int nodeIndex)? _lodColorAt;

  bool _childrenNeedRebuild = true;

  // Layout-skip & zero-repaint cache state.
  bool _hasSyncedLayout = false;
  bool _lastLodActive = false;
  Rect _mountedWorldRect = Rect.zero;
  double _lastSyncScale = 1;
  int _lastStrokeBand = 0;
  List<int> _pendingMountIndices = const <int>[];
  bool _worldPaintPending = true;
  int _contentVersion = 0;

  /// World-space rectangle covered by the current mounted cards and painted
  /// connector tiles.
  Rect get mountedWorldRect => _mountedWorldRect;

  /// Whether this world viewport has a pending repaint before its layer is
  /// clean to snapshot.
  bool get worldPaintPending => _worldPaintPending;

  /// Monotonic version incremented only when layout, style, selection, focus,
  /// or drop-target state changes (not during background mount draining).
  int get contentVersion => _contentVersion;

  /// Whether a painted [OffsetLayer] is available for GPU snapshot capture.
  bool get hasPaintedLayer => layer is OffsetLayer;

  /// Whether low-zoom canvas LOD mode was active on the last layout pass.
  bool get isLodActive => _lastLodActive;

  /// Whether progressive mount pacing still has deferred nodes queued.
  bool get hasPendingMounts => _pendingMountIndices.isNotEmpty;

  /// Captures a synchronous GPU texture snapshot of the painted world layer.
  ui.Image? captureWorldSnapshot(Rect worldRect, double pixelRatio) {
    final currentLayer = layer;
    if (currentLayer is! OffsetLayer || worldRect.isEmpty) return null;
    if (!pixelRatio.isFinite || pixelRatio <= 0) return null;
    return currentLayer.toImageSync(worldRect, pixelRatio: pixelRatio);
  }

  /// World-space bounds of the entire layout inflated slightly for edges.
  Rect get layoutWorldBounds {
    if (_layout.isEmpty) return Rect.zero;
    final b = _layout.bounds;
    return Rect.fromLTRB(b.minX, b.minY, b.maxX, b.maxY).inflate(24);
  }

  /// Captures a synchronous local-window GPU texture of visible connectors and
  /// LOD cards inside [worldRect] (optionally excluding [excludeLodRect]).
  ui.Image? captureLocalLodImage(
    Rect worldRect, {
    required double pixelRatio,
    required double zoomScale,
    Rect? excludeLodRect,
  }) {
    if (size.isEmpty ||
        _layout.isEmpty ||
        worldRect.isEmpty ||
        !pixelRatio.isFinite ||
        pixelRatio <= 0) {
      return null;
    }
    final pixelW = math.max<int>(1, (worldRect.width * pixelRatio).ceil());
    final pixelH = math.max<int>(1, (worldRect.height * pixelRatio).ceil());
    final edgeCache = _edgeCache != null && _edgeCache!.matches(_layout, _style)
        ? _edgeCache!
        : (_edgeCache = MzHierarchyEdgeCache.build(
            layout: _layout,
            style: _style,
          ));
    final recorder = ui.PictureRecorder();
    final recCanvas =
        Canvas(
            recorder,
            Rect.fromLTWH(0, 0, pixelW.toDouble(), pixelH.toDouble()),
          )
          ..scale(pixelRatio, pixelRatio)
          ..translate(-worldRect.left, -worldRect.top);
    MzHierarchyEdgePainter.paint(
      canvas: recCanvas,
      layout: _layout,
      visibleWorldRect: worldRect,
      style: _style,
      selectedKeys: _selectedKeys,
      focusedKey: _focusedKey,
      dropTargetKey: _dropTargetKey,
      paintLodNodes: true,
      cache: edgeCache,
      zoomScale: zoomScale,
      excludeLodRect: excludeLodRect,
      lodColorAt: _textureLodColor,
    );
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(pixelW, pixelH);
    } finally {
      picture.dispose();
    }
  }

  /// Paints the cached single-quad GPU LOD overview texture covering the whole
  /// layout (built once per layout/style/highlight change).
  ///
  /// Returns `false` if the layout is empty or could not be rasterized.
  bool paintCachedLodOverview(Canvas canvas, Offset offset) {
    if (size.isEmpty || _layout.isEmpty) return false;
    var image = _lodOverviewImage;
    if (image == null) {
      final b = _layout.bounds;
      if (b.isEmpty) return false;
      final bounds = Rect.fromLTRB(b.minX, b.minY, b.maxX, b.maxY).inflate(24);
      final maxDim = math.max<double>(bounds.width, bounds.height);
      if (!maxDim.isFinite || maxDim <= 0) return false;
      final pixelRatio = math.min<double>(1, _kMaxLodOverviewPixels / maxDim);
      final pixelW = math.max<int>(1, (bounds.width * pixelRatio).ceil());
      final pixelH = math.max<int>(1, (bounds.height * pixelRatio).ceil());

      final edgeCache =
          _edgeCache != null && _edgeCache!.matches(_layout, _style)
          ? _edgeCache!
          : (_edgeCache = MzHierarchyEdgeCache.build(
              layout: _layout,
              style: _style,
            ));

      final recorder = ui.PictureRecorder();
      final recCanvas =
          Canvas(
              recorder,
              Rect.fromLTWH(0, 0, pixelW.toDouble(), pixelH.toDouble()),
            )
            ..scale(pixelRatio, pixelRatio)
            ..translate(-bounds.left, -bounds.top);
      MzHierarchyEdgePainter.paint(
        canvas: recCanvas,
        layout: _layout,
        visibleWorldRect: bounds,
        style: _style,
        selectedKeys: _selectedKeys,
        focusedKey: _focusedKey,
        dropTargetKey: _dropTargetKey,
        paintLodNodes: true,
        cache: edgeCache,
        zoomScale: 0.25,
        lodColorAt: _textureLodColor,
      );
      final picture = recorder.endRecording();
      try {
        image = picture.toImageSync(pixelW, pixelH);
      } finally {
        picture.dispose();
      }
      _lodOverviewImage = image;
      _lodOverviewBounds = bounds;
    }

    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    canvas.drawImageRect(
      image,
      src,
      _lodOverviewBounds.shift(offset),
      Paint()..filterQuality = FilterQuality.medium,
    );
    return true;
  }

  /// Paints spatially tiled connectors and LOD card rectangles directly onto
  /// [canvas] during active zoom animations (either for full canvas LOD or
  /// for the newly revealed outer rim outside a cached GPU snapshot).
  void paintDirectLod(
    Canvas canvas,
    Offset offset, {
    required Rect visibleWorldRect,
    required double zoomScale,
    Rect? excludeLodRect,
  }) {
    if (size.isEmpty || _layout.isEmpty) return;
    final edgeCache = _edgeCache != null && _edgeCache!.matches(_layout, _style)
        ? _edgeCache!
        : (_edgeCache = MzHierarchyEdgeCache.build(
            layout: _layout,
            style: _style,
          ));
    if (offset != Offset.zero) {
      canvas
        ..save()
        ..translate(offset.dx, offset.dy);
    }
    MzHierarchyEdgePainter.paint(
      canvas: canvas,
      layout: _layout,
      visibleWorldRect: visibleWorldRect,
      style: _style,
      selectedKeys: _selectedKeys,
      focusedKey: _focusedKey,
      dropTargetKey: _dropTargetKey,
      paintLodNodes: true,
      cache: edgeCache,
      zoomScale: zoomScale,
      excludeLodRect: excludeLodRect,
      lodColorAt: _lodColorAt,
    );
    if (offset != Offset.zero) {
      canvas.restore();
    }
  }

  @override
  void markNeedsPaint() {
    _worldPaintPending = true;
    super.markNeedsPaint();
  }

  // Cached spatially tiled world-space connector paths and LOD overview GPU
  // texture (built once per layout/style/highlight change, disposed cleanly).
  MzHierarchyEdgeCache? _edgeCache;
  ui.Image? _lodOverviewImage;
  Rect _lodOverviewBounds = Rect.zero;
  static const double _kMaxLodOverviewPixels = 2048;

  // What [lodColorAt] answered for the LOD cards in the textures kept so far.
  final Map<int, Color?> _texturedLodColors = <int, Color?>{};

  Color? _textureLodColor(int nodeIndex) =>
      _texturedLodColors[nodeIndex] = _lodColorAt?.call(nodeIndex);

  void _clearLodOverview() {
    _texturedLodColors.clear();
    _lodOverviewImage?.dispose();
    _lodOverviewImage = null;
    _lodOverviewBounds = Rect.zero;
    _contentVersion++;
  }

  void _notifyLodSemanticsIfNeeded() {
    if (owner?.semanticsOwner != null &&
        _lodThreshold > 0 &&
        _controller.zoomScale < _lodThreshold) {
      parent?.markNeedsSemanticsUpdate();
    }
  }

  /// Current precomputed hierarchy layout.
  MzHierarchyLayoutResult get hierarchyLayout => _layout;
  set hierarchyLayout(MzHierarchyLayoutResult value) {
    if (identical(_layout, value)) return;
    _layout = value;
    _edgeCache = null;
    _clearLodOverview();
    _hasSyncedLayout = false;
    _childrenNeedRebuild = true;
    markNeedsLayout();
    _notifyLodSemanticsIfNeeded();
  }

  /// Camera controller driving pan/zoom.
  MzHierarchyController get controller => _controller;
  set controller(MzHierarchyController value) {
    if (identical(_controller, value)) return;
    if (attached) _controller.removeListener(_onControllerChanged);
    _controller = value;
    _hasSyncedLayout = false;
    if (attached) _controller.addListener(_onControllerChanged);
    markNeedsLayout();
  }

  /// Visual styling for edges, LOD cards, and drop highlights.
  MzHierarchyStyle get style => _style;
  set style(MzHierarchyStyle value) {
    if (_style == value) return;
    _style = value;
    if (_edgeCache != null && !_edgeCache!.matches(_layout, value)) {
      _edgeCache = null;
    }
    _clearLodOverview();
    markNeedsPaint();
  }

  /// Viewport cache margin in logical pixels.
  double get cacheExtent => _cacheExtent;
  set cacheExtent(double value) {
    if (_cacheExtent == value) return;
    _cacheExtent = value;
    _hasSyncedLayout = false;
    markNeedsLayout();
  }

  /// Zoom scale below which low-zoom LOD rendering replaces mounted widgets.
  double get lodThreshold => _lodThreshold;
  set lodThreshold(double value) {
    if (_lodThreshold == value) return;
    _lodThreshold = value;
    _hasSyncedLayout = false;
    markNeedsLayout();
  }

  /// Currently selected node keys.
  Set<String> get selectedKeys => _selectedKeys;
  set selectedKeys(Set<String> value) {
    if (setEquals(_selectedKeys, value)) return;
    _selectedKeys = value;
    _clearLodOverview();
    markNeedsPaint();
    _notifyLodSemanticsIfNeeded();
  }

  /// Currently focused node key.
  String? get focusedKey => _focusedKey;
  set focusedKey(String? value) {
    if (_focusedKey == value) return;
    _focusedKey = value;
    _clearLodOverview();
    markNeedsPaint();
    _notifyLodSemanticsIfNeeded();
  }

  /// Currently hovered drop-target node key during reparenting.
  String? get dropTargetKey => _dropTargetKey;
  set dropTargetKey(String? value) {
    if (_dropTargetKey == value) return;
    _dropTargetKey = value;
    _clearLodOverview();
    markNeedsPaint();
  }

  /// Content padding for initial framing.
  EdgeInsets get contentPadding => _contentPadding;
  set contentPadding(EdgeInsets value) {
    if (_contentPadding == value) return;
    _contentPadding = value;
  }

  /// Optional LOD color lookup.
  Color? Function(int nodeIndex)? get lodColorAt => _lodColorAt;
  set lodColorAt(Color? Function(int nodeIndex)? value) {
    _lodColorAt = value;
    if (_texturedLodColors.entries.every(
      (entry) => value?.call(entry.key) == entry.value,
    )) {
      return;
    }
    _clearLodOverview();
    markNeedsPaint();
  }

  /// Marks existing mounted children to be updated on the next layout pass.
  void markChildrenNeedRebuild() {
    _childrenNeedRebuild = true;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! MzHierarchyParentData) {
      child.parentData = MzHierarchyParentData();
    }
  }

  /// Inserts [child] keyed by [nodeKey].
  void insertChildForKey(String nodeKey, RenderBox child) {
    _childrenByKey[nodeKey] = child;
    insert(child, after: lastChild);
    (child.parentData! as MzHierarchyParentData).nodeKey = nodeKey;
  }

  /// Updates the key mapping for [child] if its slot changes.
  void moveChildKey(String oldKey, String newKey, RenderBox child) {
    if (oldKey == newKey) return;
    _childrenByKey
      ..remove(oldKey)
      ..[newKey] = child;
    (child.parentData! as MzHierarchyParentData).nodeKey = newKey;
  }

  /// Removes [child] associated with [nodeKey].
  void removeChildForKey(String nodeKey, RenderBox child) {
    if (identical(_childrenByKey[nodeKey], child)) {
      _childrenByKey.remove(nodeKey);
    }
    remove(child);
  }

  /// Records the current [nodeIndex] in parent data for a mounted child.
  void updateChildNodeIndex(String nodeKey, int nodeIndex) {
    final child = _childrenByKey[nodeKey];
    if (child == null) return;
    (child.parentData! as MzHierarchyParentData)
      ..nodeKey = nodeKey
      ..nodeIndex = nodeIndex;
  }

  bool _canSkipLayoutAndPaintOnTransformChange() {
    if (!_hasSyncedLayout ||
        _childrenNeedRebuild ||
        needsInitialFraming ||
        !hasSize ||
        size.isEmpty) {
      return false;
    }

    // While the camera moves by itself (smooth wheel zoom or animation), defer
    // widget mount/unmount churn until it arrives — _RenderMzHierarchyCamera
    // renders the cached GPU snapshot + local outer-rim texture at 120 Hz.
    // During drags and pinches, skip layout only while visibleNow remains
    // inside _mountedWorldRect; once they expose new world area, run paced
    // layout so new cards mount live under the fingers.
    if (_controller.isAnimating) {
      return true;
    }

    if (_pendingMountIndices.isNotEmpty) {
      return false;
    }

    final scale = _controller.zoomScale;
    final lodActive = _lodThreshold > 0 && scale < _lodThreshold;
    if (lodActive != _lastLodActive) return false;

    final strokeBand = MzHierarchyEdgeCache.strokeBandForScale(scale);
    if (strokeBand != _lastStrokeBand) return false;

    final visibleNow = _visibleWorldRect();
    if (visibleNow.isEmpty) return false;

    if (lodActive) {
      // In LOD mode, skip both layout & paint whenever the visible slice of
      // the layout is already painted inside _mountedWorldRect.
      final b = _layout.bounds;
      if (b.isEmpty) return true;
      final neededLeft = math.max(visibleNow.left, b.minX);
      final neededTop = math.max(visibleNow.top, b.minY);
      final neededRight = math.min(visibleNow.right, b.maxX);
      final neededBottom = math.min(visibleNow.bottom, b.maxY);
      if (neededLeft >= neededRight || neededTop >= neededBottom) return true;
      return neededLeft >= _mountedWorldRect.left &&
          neededTop >= _mountedWorldRect.top &&
          neededRight <= _mountedWorldRect.right &&
          neededBottom <= _mountedWorldRect.bottom;
    }

    // Once an interactive gesture settles, prune off-screen widgets if zoom
    // changed substantially since last sync.
    if (!_controller.isInteracting) {
      final zoomRatio = _lastSyncScale > 0 ? scale / _lastSyncScale : 1.0;
      if (zoomRatio > 1.5 || zoomRatio < 0.67) return false;
    }

    // Fast path: visible viewport is completely covered by the already-mounted
    // and already-painted cached world rect -> ZERO layout AND ZERO paint!
    return visibleNow.left >= _mountedWorldRect.left &&
        visibleNow.top >= _mountedWorldRect.top &&
        visibleNow.right <= _mountedWorldRect.right &&
        visibleNow.bottom <= _mountedWorldRect.bottom;
  }

  void _onControllerChanged() {
    if (_canSkipLayoutAndPaintOnTransformChange()) {
      return;
    }
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _controller.addListener(_onControllerChanged);
  }

  @override
  void detach() {
    _controller.removeListener(_onControllerChanged);
    _clearLodOverview();
    super.detach();
  }

  @override
  void dispose() {
    _clearLodOverview();
    _edgeCache = null;
    _childrenByKey.clear();
    super.dispose();
  }

  Rect _visibleWorldRect({double margin = 0, bool capLowZoomMargin = false}) {
    final scale = _controller.zoomScale;
    if (!scale.isFinite || scale <= 0 || size.isEmpty) return Rect.zero;
    final pan = _controller.panOffset;
    final rawWorldMargin = margin / scale;
    final worldMargin = capLowZoomMargin && margin > 0
        ? math.min<double>(rawWorldMargin, margin * 1.5)
        : rawWorldMargin;
    final left = (0.0 - pan.dx) / scale - worldMargin;
    final top = (0.0 - pan.dy) / scale - worldMargin;
    final right = (size.width - pan.dx) / scale + worldMargin;
    final bottom = (size.height - pan.dy) / scale + worldMargin;
    if (!left.isFinite ||
        !top.isFinite ||
        !right.isFinite ||
        !bottom.isFinite) {
      return Rect.zero;
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => false;

  @override
  Rect get paintBounds {
    if (!_mountedWorldRect.isEmpty) {
      return _mountedWorldRect.inflate(64);
    }
    if (_layout.isEmpty) return super.paintBounds;
    final b = _layout.bounds;
    return Rect.fromLTRB(b.minX, b.minY, b.maxX, b.maxY).inflate(64);
  }

  @override
  void performLayout() {
    final fallbackW = _layout.bounds.isEmpty
        ? 300.0
        : math.min<double>(
            1200,
            _layout.bounds.width + _contentPadding.horizontal,
          );
    final fallbackH = _layout.bounds.isEmpty
        ? 200.0
        : math.min<double>(
            800,
            _layout.bounds.height + _contentPadding.vertical,
          );
    final desiredW = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : fallbackW;
    final desiredH = constraints.hasBoundedHeight
        ? constraints.maxHeight
        : fallbackH;
    size = constraints.constrain(
      Size(
        desiredW.isFinite ? math.max(0, desiredW) : 0,
        desiredH.isFinite ? math.max(0, desiredH) : 0,
      ),
    );

    // Frame the roots cleanly on the very first non-empty layout when no
    // external controller was supplied (zero post-frame flicker).
    if (needsInitialFraming && !size.isEmpty && !_layout.isEmpty) {
      needsInitialFraming = false;
      final bounds = _layout.bounds;
      final scale = _controller.zoomScale;
      final isHorizontal =
          _layout.config.orientation == MzHierarchyOrientation.leftRight;
      final isRtl = _layout.config.rtl;
      final Offset initialPan;
      if (isHorizontal) {
        final panX = isRtl
            ? size.width - _contentPadding.right - bounds.maxX * scale
            : _contentPadding.left - bounds.minX * scale;
        final panY =
            size.height * 0.5 - (bounds.minY + bounds.height * 0.5) * scale;
        initialPan = Offset(panX, panY);
      } else {
        final panX =
            size.width * 0.5 - (bounds.minX + bounds.width * 0.5) * scale;
        final panY = _contentPadding.top - bounds.minY * scale;
        initialPan = Offset(panX, panY);
      }
      _controller
        ..updateViewportMetrics(size, 0, vsync: vsync)
        ..applyInitialFraming(initialPan);
      onInitialFramed();
    }

    final sync = onSyncVisibleChildren;
    final scale = _controller.zoomScale;
    final lodActive = _lodThreshold > 0 && scale < _lodThreshold;

    final Rect cacheWorldRect;
    if (size.isEmpty || _layout.isEmpty) {
      cacheWorldRect = Rect.zero;
    } else if (lodActive) {
      // In LOD mode, cache a generous region clamped to layout bounds so
      // panning and zooming while zoomed-out also hit the zero-repaint path.
      final b = _layout.bounds;
      final expanded = _visibleWorldRect(margin: _cacheExtent * 2);
      cacheWorldRect = Rect.fromLTRB(
        math.max(expanded.left, b.minX - 64),
        math.max(expanded.top, b.minY - 64),
        math.min(expanded.right, b.maxX + 64),
        math.min(expanded.bottom, b.maxY + 64),
      );
    } else {
      cacheWorldRect = _visibleWorldRect(
        margin: _cacheExtent,
        capLowZoomMargin: true,
      );
    }

    final List<int> visibleIndices;
    if (lodActive || cacheWorldRect.isEmpty || sync == null) {
      visibleIndices = const <int>[];
    } else {
      visibleIndices = _layout.queryVisibleNodes(
        cacheWorldRect.left,
        cacheWorldRect.top,
        cacheWorldRect.right,
        cacheWorldRect.bottom,
      );
    }

    var deferred = const <int>[];
    if (sync != null) {
      final forceRebuild = _childrenNeedRebuild;
      _childrenNeedRebuild = false;
      // Pace widget mounts on settle after any interactive drag, scroll, or
      // zoom animation (and while draining), keeping direct programmatic jumps
      // instant for unit tests.
      final paced =
          !forceRebuild &&
          (_controller.isInteracting ||
              _controller.needsPacedSettle ||
              _controller.isDrainingMounts ||
              _pendingMountIndices.isNotEmpty);
      invokeLayoutCallback<BoxConstraints>((_) {
        deferred = sync(
          visibleIndices,
          _layout,
          forceRebuild: forceRebuild,
          maxNewMounts: paced ? _kMaxNewMountsPerAnimatedFrame : 0,
          mountBudgetMicros: paced ? _kMountBudgetMicros : 0,
          centerX: cacheWorldRect.center.dx,
          centerY: cacheWorldRect.center.dy,
        );
      });
    }

    _pendingMountIndices = deferred;
    _hasSyncedLayout = true;
    _lastLodActive = lodActive;
    _mountedWorldRect = cacheWorldRect;
    _lastSyncScale = scale;
    _lastStrokeBand = MzHierarchyEdgeCache.strokeBandForScale(scale);

    // Layout and position mounted visible children in world space.
    var child = firstChild;
    while (child != null) {
      final pd = child.parentData! as MzHierarchyParentData;
      final idx = pd.nodeIndex;
      if (idx >= 0 && idx < _layout.nodes.length) {
        final node = _layout.nodes[idx];
        child.layout(
          BoxConstraints.tightFor(width: node.width, height: node.height),
        );
        pd.offset = Offset(node.x, node.y);
      }
      child = pd.nextSibling;
    }

    if (deferred.isEmpty) {
      _controller.clearPacedSettle();
    }
    _controller.updateViewportMetrics(
      size,
      childCount,
      vsync: vsync,
      hasPendingMounts: deferred.isNotEmpty,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty || _layout.isEmpty) return;

    final edgeCache = _edgeCache != null && _edgeCache!.matches(_layout, _style)
        ? _edgeCache!
        : (_edgeCache = MzHierarchyEdgeCache.build(
            layout: _layout,
            style: _style,
          ));

    final scale = _controller.zoomScale;
    final paintLod = _lodThreshold > 0 && scale < _lodThreshold;
    final paintWorldRect = _mountedWorldRect.isEmpty
        ? _visibleWorldRect(margin: 24)
        : _mountedWorldRect.inflate(24);

    final canvas = context.canvas;
    context.setIsComplexHint();
    if (offset != Offset.zero) {
      canvas
        ..save()
        ..translate(offset.dx, offset.dy);
    }
    MzHierarchyEdgePainter.paint(
      canvas: canvas,
      layout: _layout,
      visibleWorldRect: paintWorldRect,
      style: _style,
      selectedKeys: _selectedKeys,
      focusedKey: _focusedKey,
      dropTargetKey: _dropTargetKey,
      paintLodNodes: paintLod,
      cache: edgeCache,
      zoomScale: scale,
      unmountedLodIndices: paintLod ? null : _pendingMountIndices,
      lodColorAt: _lodColorAt,
    );
    if (offset != Offset.zero) {
      canvas.restore();
    }
    if (!paintLod) {
      defaultPaint(context, offset);
    }
    _worldPaintPending = false;
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      // Children live in world space (extending outside [0..size]) and are
      // bounds-checked against the viewport by _RenderMzHierarchyCamera.
      hitTestChildren(result, position: position);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
