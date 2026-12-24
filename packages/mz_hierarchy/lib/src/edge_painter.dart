/// Single-pass Canvas painter for hierarchy edges, low-zoom LOD nodes, and
/// drag-to-reparent drop highlights.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'package:mz_hierarchy/src/layout_engine.dart';
import 'package:mz_hierarchy/src/types.dart';

final class _EdgeTile {
  _EdgeTile({
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
    required this.path,
  });

  final double minX;
  final double minY;
  final double maxX;
  final double maxY;
  final Path path;

  bool overlaps(Rect rect) =>
      maxX >= rect.left &&
      minX <= rect.right &&
      maxY >= rect.top &&
      minY <= rect.bottom;
}

final class _TileBuilder {
  final Path path = Path();
  double minX = double.infinity;
  double minY = double.infinity;
  double maxX = double.negativeInfinity;
  double maxY = double.negativeInfinity;

  void expand(double x0, double y0, double x1, double y1) {
    if (x0 < minX) minX = x0;
    if (x1 < minX) minX = x1;
    if (x0 > maxX) maxX = x0;
    if (x1 > maxX) maxX = x1;
    if (y0 < minY) minY = y0;
    if (y1 < minY) minY = y1;
    if (y0 > maxY) maxY = y0;
    if (y1 > maxY) maxY = y1;
  }

  _EdgeTile build(double pad) => _EdgeTile(
    minX: minX - pad,
    minY: minY - pad,
    maxX: maxX + pad,
    maxY: maxY + pad,
    path: path,
  );
}

final class _SecondaryEdge {
  const _SecondaryEdge({
    required this.x0,
    required this.y0,
    required this.cx1,
    required this.cy1,
    required this.cx2,
    required this.cy2,
    required this.x1,
    required this.y1,
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
  });

  final double x0;
  final double y0;
  final double cx1;
  final double cy1;
  final double cx2;
  final double cy2;
  final double x1;
  final double y1;
  final double minX;
  final double minY;
  final double maxX;
  final double maxY;

  bool overlaps(Rect rect) =>
      maxX >= rect.left &&
      minX <= rect.right &&
      maxY >= rect.top &&
      minY <= rect.bottom;
}

/// Spatially tiled world-space connector [Path] cache built once per
/// `(layout, style)`.
///
/// Grouping primary edges into `1024 × 1024` world tiles with exact expanded
/// bounding boxes and storing secondary/matrix edges as compact cubic curves
/// clipped and dashed only inside the visible viewport makes connector painting
/// strictly O(visible) with zero full-world `PathMetric` slicing.
final class MzHierarchyEdgeCache {
  MzHierarchyEdgeCache._({
    required this.layout,
    required this.edgeStyle,
    required this.edgeCornerRadius,
    required this.dashPattern,
    required List<_EdgeTile> primaryTiles,
    required List<_SecondaryEdge> secondaryEdges,
  }) : _primaryTiles = primaryTiles,
       _secondaryEdges = secondaryEdges;

  /// Builds spatially tiled world-space primary [Path] caches and compact
  /// secondary edge curves for [layout] and [style].
  factory MzHierarchyEdgeCache.build({
    required MzHierarchyLayoutResult layout,
    required MzHierarchyStyle style,
  }) {
    final nodes = layout.nodes;
    final edges = layout.edges;
    final isHorizontal =
        layout.config.orientation == MzHierarchyOrientation.leftRight;
    final isRtl = layout.config.rtl;
    final levelSpacing = layout.config.levelSpacing;

    final primaryBuilders = <(int, int), _TileBuilder>{};
    final builtSecondary = <_SecondaryEdge>[];

    if (!layout.isEmpty && edges.isNotEmpty) {
      final compactSpinesByParent = <int, List<MzHierarchyEdge>>{};
      final secondaryEdges = <MzHierarchyEdge>[];

      for (var i = 0; i < edges.length; i++) {
        final edge = edges[i];
        if (edge.kind == MzHierarchyEdgeKind.secondary) {
          secondaryEdges.add(edge);
          continue;
        }
        if (edge.kind == MzHierarchyEdgeKind.compactSpine) {
          (compactSpinesByParent[edge.fromIndex] ??= <MzHierarchyEdge>[]).add(
            edge,
          );
          continue;
        }

        final parent = nodes[edge.fromIndex];
        final child = nodes[edge.toIndex];
        final tileKey = _tileKey(
          (parent.centerX + child.centerX) * 0.5,
          (parent.centerY + child.centerY) * 0.5,
        );
        final builder = (primaryBuilders[tileKey] ??= _TileBuilder())
          ..expand(
            math.min(parent.x, child.x),
            math.min(parent.y, child.y),
            math.max(parent.right, child.right),
            math.max(parent.bottom, child.bottom),
          );

        if (edge.kind == MzHierarchyEdgeKind.assistant) {
          MzHierarchyEdgePainter._addAssistantEdge(
            builder.path,
            parent: parent,
            child: child,
            isHorizontal: isHorizontal,
            isRtl: isRtl,
            cornerRadius: style.edgeStyle == MzHierarchyEdgeStyle.orthogonal
                ? 0
                : style.edgeCornerRadius,
          );
        } else {
          MzHierarchyEdgePainter._addPrimaryEdge(
            builder.path,
            parent: parent,
            child: child,
            isHorizontal: isHorizontal,
            isRtl: isRtl,
            levelSpacing: levelSpacing,
            edgeStyle: style.edgeStyle,
            cornerRadius: style.edgeCornerRadius,
          );
        }
      }

      if (compactSpinesByParent.isNotEmpty) {
        final radius = style.edgeStyle == MzHierarchyEdgeStyle.orthogonal
            ? 0.0
            : style.edgeCornerRadius;
        for (final entry in compactSpinesByParent.entries) {
          final parent = nodes[entry.key];
          final groupEdges = entry.value;
          if (groupEdges.isEmpty) continue;

          var minX = parent.x;
          var minY = parent.y;
          var maxX = parent.right;
          var maxY = parent.bottom;
          for (var i = 0; i < groupEdges.length; i++) {
            final child = nodes[groupEdges[i].toIndex];
            if (child.x < minX) minX = child.x;
            if (child.y < minY) minY = child.y;
            if (child.right > maxX) maxX = child.right;
            if (child.bottom > maxY) maxY = child.bottom;
          }
          final tileKey = _tileKey((minX + maxX) * 0.5, (minY + maxY) * 0.5);
          final builder = (primaryBuilders[tileKey] ??= _TileBuilder())
            ..expand(minX, minY, maxX, maxY);

          MzHierarchyEdgePainter._addCompactSpineGroup(
            builder.path,
            parent: parent,
            edges: groupEdges,
            nodes: nodes,
            levelSpacing: levelSpacing,
            cornerRadius: radius,
          );
        }
      }

      if (secondaryEdges.isNotEmpty) {
        for (var i = 0; i < secondaryEdges.length; i++) {
          final edge = secondaryEdges[i];
          final from = nodes[edge.fromIndex];
          final to = nodes[edge.toIndex];
          final curve = MzHierarchyEdgePainter._buildSecondaryCurve(
            from: from,
            to: to,
            isHorizontal: isHorizontal,
            isRtl: isRtl,
          );
          if (curve != null) {
            builtSecondary.add(curve);
          }
        }
      }
    }

    final primaryTiles = primaryBuilders.values
        .map((b) => b.build(16))
        .toList(growable: false);

    return MzHierarchyEdgeCache._(
      layout: layout,
      edgeStyle: style.edgeStyle,
      edgeCornerRadius: style.edgeCornerRadius,
      dashPattern: List<double>.of(style.secondaryEdgeDashPattern),
      primaryTiles: primaryTiles,
      secondaryEdges: builtSecondary,
    );
  }

  static const double _kTileSize = 1024;

  static (int, int) _tileKey(double x, double y) =>
      ((x / _kTileSize).floor(), (y / _kTileSize).floor());

  /// Discrete stroke-width zoom band for [scale].
  ///
  /// Keeping stroke width constant across the entire normal interactive range
  /// (`>= 0.5x`) and quantized below `0.5x` avoids re-recording the cached
  /// world layer on every zoom frame while keeping zoomed-out lines legible.
  static int strokeBandForScale(double scale) {
    if (!scale.isFinite || scale >= 0.5) return 0;
    if (scale >= 0.35) return 1;
    if (scale >= 0.22) return 2;
    return 3;
  }

  /// Effective world-space stroke width for [baseWidth] at [scale].
  static double effectiveStrokeWidth(double baseWidth, double scale) {
    final band = strokeBandForScale(scale);
    if (band == 0) return baseWidth;
    final boosted = switch (band) {
      1 => math.max<double>(baseWidth, 2.2),
      2 => math.max<double>(baseWidth, 3.6),
      _ => math.max<double>(baseWidth, 5.2),
    };
    return math.min<double>(baseWidth * 3.5, boosted);
  }

  /// Layout instance this cache was built from.
  final MzHierarchyLayoutResult layout;

  /// Edge geometry style used to build the cached tiles.
  final MzHierarchyEdgeStyle edgeStyle;

  /// Corner radius used to build the cached tiles.
  final double edgeCornerRadius;

  /// Dash pattern snapshot used to build secondary tiles.
  final List<double> dashPattern;

  final List<_EdgeTile> _primaryTiles;
  final List<_SecondaryEdge> _secondaryEdges;

  /// Whether this cache is still valid for [nextLayout] and [nextStyle].
  bool matches(MzHierarchyLayoutResult nextLayout, MzHierarchyStyle nextStyle) {
    if (!identical(layout, nextLayout)) return false;
    if (edgeStyle != nextStyle.edgeStyle) return false;
    if (edgeCornerRadius != nextStyle.edgeCornerRadius) return false;
    final nextDash = nextStyle.secondaryEdgeDashPattern;
    if (dashPattern.length != nextDash.length) return false;
    for (var i = 0; i < dashPattern.length; i++) {
      if (dashPattern[i] != nextDash[i]) return false;
    }
    return true;
  }
}

/// Paints visible hierarchy connectors, optional low-zoom LOD rectangles, and
/// drop-target highlights directly onto a [Canvas] in world coordinates.
abstract final class MzHierarchyEdgePainter {
  /// Paints visible cached connector tiles overlapping [visibleWorldRect],
  /// optional LOD rectangles (either for the full visible set when
  /// [paintLodNodes] is `true`, or for any pending progressively-mounting
  /// nodes in [unmountedLodIndices]), and drop-target highlights.
  static void paint({
    required Canvas canvas,
    required MzHierarchyLayoutResult layout,
    required Rect visibleWorldRect,
    required MzHierarchyStyle style,
    required Set<String> selectedKeys,
    required String? focusedKey,
    required String? dropTargetKey,
    required bool paintLodNodes,
    MzHierarchyEdgeCache? cache,
    double zoomScale = 1.0,
    List<int>? unmountedLodIndices,
    Rect? excludeLodRect,
    Color? Function(int nodeIndex)? lodColorAt,
  }) {
    if (layout.isEmpty) return;

    final effectiveCache =
        cache ?? MzHierarchyEdgeCache.build(layout: layout, style: style);
    final safeScale = zoomScale.isFinite && zoomScale > 0 ? zoomScale : 1.0;

    // 1. Visible primary, assistant, and compact-spine connector tiles.
    if (style.edgeStrokeWidth > 0 && effectiveCache._primaryTiles.isNotEmpty) {
      final strokeWidth = MzHierarchyEdgeCache.effectiveStrokeWidth(
        style.edgeStrokeWidth,
        safeScale,
      );
      final primaryPaint = Paint()
        ..color = style.edgeColor
        ..strokeWidth = strokeWidth
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final tiles = effectiveCache._primaryTiles;
      for (var i = 0; i < tiles.length; i++) {
        final tile = tiles[i];
        if (tile.overlaps(visibleWorldRect)) {
          canvas.drawPath(tile.path, primaryPaint);
        }
      }
    }

    // 2. Visible secondary / matrix dashed connectors (clipped and dashed
    //    strictly inside visibleWorldRect with zoom-adaptive dash density).
    if (style.secondaryEdgeStrokeWidth > 0 &&
        effectiveCache._secondaryEdges.isNotEmpty) {
      final strokeWidth = MzHierarchyEdgeCache.effectiveStrokeWidth(
        style.secondaryEdgeStrokeWidth,
        safeScale,
      );
      final dashPattern = style.secondaryEdgeDashPattern;
      final rawDash =
          dashPattern.isNotEmpty &&
              dashPattern[0].isFinite &&
              dashPattern[0] > 0
          ? dashPattern[0]
          : 6.0;
      final rawGap =
          dashPattern.length > 1 &&
              dashPattern[1].isFinite &&
              dashPattern[1] > 0
          ? dashPattern[1]
          : 4.0;
      final dashScale = safeScale < 0.5 ? (0.5 / safeScale) : 1.0;
      final dash = rawDash * dashScale;
      final gap = rawGap * dashScale;
      final period = dash + gap;
      // Dashes that repeat within a pixel cannot be told apart: every pixel of
      // the line gets the share of it that they cover.
      final isLine = period * safeScale < 1;
      final share = isLine ? _shareOfDashes(dash, gap, strokeWidth) : 1.0;
      final clipRect = visibleWorldRect.inflate(strokeWidth + dash);
      final flatnessTol = math.max<double>(0.75 / safeScale, 0.5);
      final flatnessThresholdSq = 16.0 * flatnessTol * flatnessTol;

      Path? secondaryPath;
      final secEdges = effectiveCache._secondaryEdges;
      for (var i = 0; i < secEdges.length; i++) {
        final edge = secEdges[i];
        if (!edge.overlaps(clipRect)) continue;
        secondaryPath ??= Path();
        _appendClippedDashedCubic(
          secondaryPath,
          edge: edge,
          clipRect: clipRect,
          dashes: isLine ? null : (dash: dash, period: period),
          flatnessThresholdSq: flatnessThresholdSq,
        );
      }
      if (secondaryPath != null) {
        final secondaryPaint = Paint()
          ..color = style.secondaryEdgeColor.withValues(
            alpha: style.secondaryEdgeColor.a * share,
          )
          ..strokeWidth = strokeWidth
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round;
        canvas.drawPath(secondaryPath, secondaryPaint);
      }
    }

    // 3. Low-zoom LOD rectangles OR placeholder rectangles for nodes queued
    //    for progressive mounting on the next 120 Hz frame.
    final List<int> lodIndices;
    if (paintLodNodes) {
      lodIndices = layout.queryVisibleNodes(
        visibleWorldRect.left,
        visibleWorldRect.top,
        visibleWorldRect.right,
        visibleWorldRect.bottom,
      );
    } else if (unmountedLodIndices != null && unmountedLodIndices.isNotEmpty) {
      lodIndices = unmountedLodIndices;
    } else {
      lodIndices = const <int>[];
    }

    if (lodIndices.isNotEmpty) {
      final nodes = layout.nodes;
      final fillPaint = Paint()..style = PaintingStyle.fill;
      final focusBorderPaint = Paint()
        ..color = style.lodFocusedNodeColor
        ..strokeWidth = math.max<double>(2, style.edgeStrokeWidth * 1.5)
        ..style = PaintingStyle.stroke;
      final radius = Radius.circular(style.lodCornerRadius);

      for (var i = 0; i < lodIndices.length; i++) {
        final idx = lodIndices[i];
        final node = nodes[idx];
        final rect = Rect.fromLTWH(node.x, node.y, node.width, node.height);
        if (excludeLodRect != null &&
            rect.left >= excludeLodRect.left &&
            rect.top >= excludeLodRect.top &&
            rect.right <= excludeLodRect.right &&
            rect.bottom <= excludeLodRect.bottom) {
          continue;
        }
        final isSelected = selectedKeys.contains(node.key);
        final isFocused = focusedKey == node.key;
        final customColor = lodColorAt?.call(idx);
        fillPaint.color =
            customColor ??
            (isSelected
                ? style.lodSelectedNodeColor
                : node.isAssistant
                ? style.lodAssistantNodeColor
                : style.lodNodeColor);

        if (style.lodCornerRadius > 0) {
          final rrect = RRect.fromRectAndRadius(rect, radius);
          canvas.drawRRect(rrect, fillPaint);
          if (isFocused) canvas.drawRRect(rrect, focusBorderPaint);
        } else {
          canvas.drawRect(rect, fillPaint);
          if (isFocused) canvas.drawRect(rect, focusBorderPaint);
        }
      }
    }

    // 4. Drag-to-reparent drop target highlight ring.
    if (dropTargetKey != null && style.dropTargetStrokeWidth > 0) {
      final targetNode = layout.nodeForKey(dropTargetKey);
      if (targetNode != null) {
        final rect = Rect.fromLTWH(
          targetNode.x,
          targetNode.y,
          targetNode.width,
          targetNode.height,
        ).inflate(4);
        if (rect.overlaps(visibleWorldRect)) {
          final dropPaint = Paint()
            ..color = style.dropTargetColor
            ..strokeWidth = style.dropTargetStrokeWidth
            ..style = PaintingStyle.stroke;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              rect,
              Radius.circular(style.lodCornerRadius + 4),
            ),
            dropPaint,
          );
        }
      }
    }
  }

  static void _addPrimaryEdge(
    Path path, {
    required MzHierarchyLayoutNode parent,
    required MzHierarchyLayoutNode child,
    required bool isHorizontal,
    required bool isRtl,
    required double levelSpacing,
    required MzHierarchyEdgeStyle edgeStyle,
    required double cornerRadius,
  }) {
    if (isHorizontal) {
      final startX = isRtl ? parent.x : parent.right;
      final startY = parent.centerY;
      final endX = isRtl ? child.right : child.x;
      final endY = child.centerY;
      final halfGap = levelSpacing * 0.5;
      final midX = isRtl
          ? math.min(startX, math.max(endX + halfGap, (startX + endX) * 0.5))
          : math.max(startX, math.min(endX - halfGap, (startX + endX) * 0.5));

      path.moveTo(startX, startY);
      if (edgeStyle == MzHierarchyEdgeStyle.bezier) {
        path.cubicTo(midX, startY, midX, endY, endX, endY);
      } else if (edgeStyle == MzHierarchyEdgeStyle.orthogonal ||
          cornerRadius <= 0 ||
          (startY - endY).abs() < 0.5) {
        path
          ..lineTo(midX, startY)
          ..lineTo(midX, endY)
          ..lineTo(endX, endY);
      } else {
        final dx1 = (midX - startX).abs();
        final dx2 = (endX - midX).abs();
        final dy = (endY - startY).abs();
        final r = math.min(
          cornerRadius,
          math.min(math.min(dx1, dx2), dy * 0.5),
        );
        final dirX = endX >= startX ? 1.0 : -1.0;
        final dirY = endY >= startY ? 1.0 : -1.0;
        path
          ..lineTo(midX - dirX * r, startY)
          ..quadraticBezierTo(midX, startY, midX, startY + dirY * r)
          ..lineTo(midX, endY - dirY * r)
          ..quadraticBezierTo(midX, endY, midX + dirX * r, endY)
          ..lineTo(endX, endY);
      }
      return;
    }

    final startX = parent.centerX;
    final startY = parent.bottom;
    final endX = child.centerX;
    final endY = child.y;
    final midY = math.max(
      startY,
      math.max((startY + endY) * 0.5, endY - levelSpacing * 0.5),
    );

    path.moveTo(startX, startY);
    if (edgeStyle == MzHierarchyEdgeStyle.bezier) {
      path.cubicTo(startX, midY, endX, midY, endX, endY);
    } else if (edgeStyle == MzHierarchyEdgeStyle.orthogonal ||
        cornerRadius <= 0 ||
        (startX - endX).abs() < 0.5) {
      path
        ..lineTo(startX, midY)
        ..lineTo(endX, midY)
        ..lineTo(endX, endY);
    } else {
      final dy1 = (midY - startY).abs();
      final dy2 = (endY - midY).abs();
      final dx = (endX - startX).abs();
      final r = math.min(cornerRadius, math.min(math.min(dy1, dy2), dx * 0.5));
      final dirX = endX >= startX ? 1.0 : -1.0;
      final dirY = endY >= startY ? 1.0 : -1.0;
      path
        ..lineTo(startX, midY - dirY * r)
        ..quadraticBezierTo(startX, midY, startX + dirX * r, midY)
        ..lineTo(endX - dirX * r, midY)
        ..quadraticBezierTo(endX, midY, endX, midY + dirY * r)
        ..lineTo(endX, endY);
    }
  }

  static void _addAssistantEdge(
    Path path, {
    required MzHierarchyLayoutNode parent,
    required MzHierarchyLayoutNode child,
    required bool isHorizontal,
    required bool isRtl,
    required double cornerRadius,
  }) {
    if (isHorizontal) {
      final trunkY = parent.centerY;
      final startX = isRtl ? parent.x : parent.right;
      final endX = child.centerX;
      final endY = child.centerY >= trunkY ? child.y : child.bottom;
      final dx = (endX - startX).abs();
      final dy = (endY - trunkY).abs();
      final r = math.min(cornerRadius, math.min(dx, dy));
      final dirX = endX >= startX ? 1.0 : -1.0;
      final dirY = endY >= trunkY ? 1.0 : -1.0;
      path.moveTo(startX, trunkY);
      if (r > 0.5) {
        path
          ..lineTo(endX - dirX * r, trunkY)
          ..quadraticBezierTo(endX, trunkY, endX, trunkY + dirY * r)
          ..lineTo(endX, endY);
      } else {
        path
          ..lineTo(endX, trunkY)
          ..lineTo(endX, endY);
      }
      return;
    }

    final trunkX = parent.centerX;
    final startY = parent.bottom;
    final endY = child.centerY;
    final endX = child.centerX >= trunkX ? child.x : child.right;
    final dx = (endX - trunkX).abs();
    final dy = (endY - startY).abs();
    final r = math.min(cornerRadius, math.min(dx, dy));
    final dirX = endX >= trunkX ? 1.0 : -1.0;

    path.moveTo(trunkX, startY);
    if (r > 0.5) {
      path
        ..lineTo(trunkX, endY - r)
        ..quadraticBezierTo(trunkX, endY, trunkX + dirX * r, endY)
        ..lineTo(endX, endY);
    } else {
      path
        ..lineTo(trunkX, endY)
        ..lineTo(endX, endY);
    }
  }

  static void _addCompactSpineGroup(
    Path path, {
    required MzHierarchyLayoutNode parent,
    required List<MzHierarchyEdge> edges,
    required List<MzHierarchyLayoutNode> nodes,
    required double levelSpacing,
    required double cornerRadius,
  }) {
    if (edges.isEmpty) return;

    final spineX = edges.first.spineX.isFinite
        ? edges.first.spineX
        : parent.centerX;

    var minChildTop = double.infinity;
    var maxCenterY = double.negativeInfinity;

    for (var i = 0; i < edges.length; i++) {
      final child = nodes[edges[i].toIndex];
      if (child.y < minChildTop) minChildTop = child.y;
      if (child.centerY > maxCenterY) maxCenterY = child.centerY;
    }

    final startX = parent.centerX;
    final startY = parent.bottom;
    final busJoinY = math.max(
      startY,
      math.max((startY + minChildTop) * 0.5, minChildTop - levelSpacing * 0.5),
    );

    path.moveTo(startX, startY);
    if ((startX - spineX).abs() < 0.5) {
      path.lineTo(spineX, maxCenterY);
    } else {
      final r = math.min(
        cornerRadius,
        math.min(
          (busJoinY - startY).abs(),
          math.min(
            (maxCenterY - busJoinY).abs(),
            (spineX - startX).abs() * 0.5,
          ),
        ),
      );
      final dirX = spineX >= startX ? 1.0 : -1.0;
      if (r > 0.5) {
        path
          ..lineTo(startX, busJoinY - r)
          ..quadraticBezierTo(startX, busJoinY, startX + dirX * r, busJoinY)
          ..lineTo(spineX - dirX * r, busJoinY)
          ..quadraticBezierTo(spineX, busJoinY, spineX, busJoinY + r)
          ..lineTo(spineX, maxCenterY);
      } else {
        path
          ..lineTo(startX, busJoinY)
          ..lineTo(spineX, busJoinY)
          ..lineTo(spineX, maxCenterY);
      }
    }

    for (var i = 0; i < edges.length; i++) {
      final child = nodes[edges[i].toIndex];
      final cy = child.centerY;
      final stubEndX = child.centerX >= spineX ? child.x : child.right;
      path
        ..moveTo(spineX, cy)
        ..lineTo(stubEndX, cy);
    }
  }

  static _SecondaryEdge? _buildSecondaryCurve({
    required MzHierarchyLayoutNode from,
    required MzHierarchyLayoutNode to,
    required bool isHorizontal,
    required bool isRtl,
  }) {
    final double x0;
    final double y0;
    final double x1;
    final double y1;
    final double cx1;
    final double cy1;
    final double cx2;
    final double cy2;

    if (isHorizontal) {
      x0 = isRtl ? from.x : from.right;
      y0 = from.centerY;
      x1 = isRtl ? to.right : to.x;
      y1 = to.centerY;
      final midX = (x0 + x1) * 0.5;
      final bow = (from.centerY - to.centerY).abs() < 20 ? 36.0 : 0.0;
      cx1 = midX;
      cy1 = y0 + bow;
      cx2 = midX;
      cy2 = y1 + bow;
    } else {
      x0 = from.centerX;
      y0 = from.bottom;
      x1 = to.centerX;
      y1 = to.y;
      final midY = (y0 + y1) * 0.5;
      final bow = (from.centerX - to.centerX).abs() < 20 ? 44.0 : 0.0;
      cx1 = x0 + bow;
      cy1 = midY;
      cx2 = x1 + bow;
      cy2 = midY;
    }

    if (!x0.isFinite ||
        !y0.isFinite ||
        !x1.isFinite ||
        !y1.isFinite ||
        (x0 == x1 && y0 == y1)) {
      return null;
    }

    final minX = math.min(math.min(x0, x1), math.min(cx1, cx2));
    final minY = math.min(math.min(y0, y1), math.min(cy1, cy2));
    final maxX = math.max(math.max(x0, x1), math.max(cx1, cx2));
    final maxY = math.max(math.max(y0, y1), math.max(cy1, cy2));

    return _SecondaryEdge(
      x0: x0,
      y0: y0,
      cx1: cx1,
      cy1: cy1,
      cx2: cx2,
      cy2: cy2,
      x1: x1,
      y1: y1,
      minX: minX,
      minY: minY,
      maxX: maxX,
      maxY: maxY,
    );
  }

  /// The share of a line [width] wide that dashes with round caps cover.
  static double _shareOfDashes(double dash, double gap, double width) {
    final radius = width / 2;
    // Caps that are wider than the gap meet in the middle of it.
    final reach = math.min(gap / 2, radius);
    final caps =
        2 *
        (reach * math.sqrt(radius * radius - reach * reach) +
            radius * radius * math.asin(reach / radius));
    return math.min(1, (dash + caps / width) / (dash + gap));
  }

  /// Clips a cubic Bezier curve to [clipRect] via iterative de Casteljau
  /// subdivision + Liang-Barsky segment clipping, emitting only the visible
  /// [dashes], or a line without gaps when null, into [targetPath].
  static void _appendClippedDashedCubic(
    Path targetPath, {
    required _SecondaryEdge edge,
    required Rect clipRect,
    required _Dashes? dashes,
    required double flatnessThresholdSq,
  }) {
    const maxDepth = 12;

    final clipL = clipRect.left;
    final clipT = clipRect.top;
    final clipR = clipRect.right;
    final clipB = clipRect.bottom;

    // Iterative stack storing 8 control coords + depth per frame (flat lists
    // avoid per-subdivision object allocations).
    final stack = <double>[
      edge.x0,
      edge.y0,
      edge.cx1,
      edge.cy1,
      edge.cx2,
      edge.cy2,
      edge.x1,
      edge.y1,
    ];
    final depths = <int>[0];
    // How far along the edge the piece at hand starts.
    var walked = 0.0;

    while (depths.isNotEmpty) {
      final depth = depths.removeLast();
      final y1 = stack.removeLast();
      final x1 = stack.removeLast();
      final cy2 = stack.removeLast();
      final cx2 = stack.removeLast();
      final cy1 = stack.removeLast();
      final cx1 = stack.removeLast();
      final y0 = stack.removeLast();
      final x0 = stack.removeLast();

      // Convex hull AABB cull against clipRect.
      var bMinX = x0;
      var bMaxX = x0;
      if (cx1 < bMinX) bMinX = cx1;
      if (cx1 > bMaxX) bMaxX = cx1;
      if (cx2 < bMinX) bMinX = cx2;
      if (cx2 > bMaxX) bMaxX = cx2;
      if (x1 < bMinX) bMinX = x1;
      if (x1 > bMaxX) bMaxX = x1;

      var bMinY = y0;
      var bMaxY = y0;
      if (cy1 < bMinY) bMinY = cy1;
      if (cy1 > bMaxY) bMaxY = cy1;
      if (cy2 < bMinY) bMinY = cy2;
      if (cy2 > bMaxY) bMaxY = cy2;
      if (y1 < bMinY) bMinY = y1;
      if (y1 > bMaxY) bMaxY = y1;

      final dx = x1 - x0;
      final dy = y1 - y0;

      if (bMaxX < clipL || bMinX > clipR || bMaxY < clipT || bMinY > clipB) {
        walked += math.sqrt(dx * dx + dy * dy);
        continue;
      }

      // Exact flatness bound: ||B(t) - L(t)|| <= 1/4 * max(||d1||, ||d2||).
      final d1x = 3 * cx1 - 2 * x0 - x1;
      final d1y = 3 * cy1 - 2 * y0 - y1;
      final d2x = 3 * cx2 - x0 - 2 * x1;
      final d2y = 3 * cy2 - y0 - 2 * y1;
      final dev1Sq = d1x * d1x + d1y * d1y;
      final dev2Sq = d2x * d2x + d2y * d2y;
      final maxDevSq = dev1Sq > dev2Sq ? dev1Sq : dev2Sq;

      if (depth >= maxDepth || maxDevSq <= flatnessThresholdSq) {
        final segLen = math.sqrt(dx * dx + dy * dy);
        if (segLen > 1e-6) {
          _appendClippedDashedSegment(
            targetPath,
            x0: x0,
            y0: y0,
            dx: dx,
            dy: dy,
            segLen: segLen,
            clipL: clipL,
            clipT: clipT,
            clipR: clipR,
            clipB: clipB,
            dashes: dashes,
            walked: walked,
          );
          walked += segLen;
        }
        continue;
      }

      // De Casteljau midpoint subdivision (push right first, then left so left
      // is popped first and phase advances monotonically along the curve).
      final m01x = (x0 + cx1) * 0.5;
      final m01y = (y0 + cy1) * 0.5;
      final m12x = (cx1 + cx2) * 0.5;
      final m12y = (cy1 + cy2) * 0.5;
      final m23x = (cx2 + x1) * 0.5;
      final m23y = (cy2 + y1) * 0.5;
      final m012x = (m01x + m12x) * 0.5;
      final m012y = (m01y + m12y) * 0.5;
      final m123x = (m12x + m23x) * 0.5;
      final m123y = (m12y + m23y) * 0.5;
      final midx = (m012x + m123x) * 0.5;
      final midy = (m012y + m123y) * 0.5;

      final nextDepth = depth + 1;
      // Right sub-curve: (mid, m123, m23, p1)
      stack.addAll(<double>[midx, midy, m123x, m123y, m23x, m23y, x1, y1]);
      depths.add(nextDepth);
      // Left sub-curve: (p0, m01, m012, mid)
      stack.addAll(<double>[x0, y0, m01x, m01y, m012x, m012y, midx, midy]);
      depths.add(nextDepth);
    }
  }

  /// Clips a straight segment against `[clipL, clipT, clipR, clipB]` using
  /// Liang-Barsky and emits dashes only along the visible span.
  static void _appendClippedDashedSegment(
    Path targetPath, {
    required double x0,
    required double y0,
    required double dx,
    required double dy,
    required double segLen,
    required double clipL,
    required double clipT,
    required double clipR,
    required double clipB,
    required _Dashes? dashes,
    required double walked,
  }) {
    var t0 = 0.0;
    var t1 = 1.0;

    bool clipTest(double p, double q) {
      if (p == 0) return q >= 0;
      final r = q / p;
      if (p < 0) {
        if (r > t1) return false;
        if (r > t0) t0 = r;
      } else {
        if (r < t0) return false;
        if (r < t1) t1 = r;
      }
      return true;
    }

    if (!clipTest(-dx, x0 - clipL) ||
        !clipTest(dx, clipR - x0) ||
        !clipTest(-dy, y0 - clipT) ||
        !clipTest(dy, clipB - y0) ||
        t1 <= t0) {
      return;
    }

    final startDist = t0 * segLen;
    final endDist = t1 * segLen;
    void append(double from, double to) => targetPath
      ..moveTo(x0 + dx * from / segLen, y0 + dy * from / segLen)
      ..lineTo(x0 + dx * to / segLen, y0 + dy * to / segLen);

    if (dashes == null) return append(startDist, endDist);
    final (:dash, :period) = dashes;
    final first = startDist - (walked + startDist) % period;
    final count = ((endDist - first) / period).ceil();
    for (var i = 0; i < count; i++) {
      final from = first + i * period;
      if (from + dash < startDist) continue;
      append(math.max(from, startDist), math.min(from + dash, endDist));
    }
  }
}

/// How long a dash is, and how far after it the next one starts.
typedef _Dashes = ({double dash, double period});
