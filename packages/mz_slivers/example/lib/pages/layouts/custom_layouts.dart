import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:mz_slivers/mz_slivers.dart';

/// The two-up spotlight layout from `doc/custom_layout.md`, extended to
/// restart its pattern after each header: one full-width tile, then a pair
/// of half-width tiles sharing a row.
class SpotlightLayout extends MzSliverLayout {
  /// Creates the layout.
  const SpotlightLayout({this.tileExtent = 120, this.gap = 8, super.padding});

  /// Main-axis extent of every tile.
  final double tileExtent;

  /// Space between tiles.
  final double gap;

  @override
  bool get itemsHaveRigidMainExtent => true;

  @override
  bool get supportsTwoAxisReorder => true;

  @override
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) {
    sink.ensureSized(itemCount);
    // A vertical list scrolling down: top, bottom, left and right are the
    // leading, trailing, start and end edges.
    final pad = padding.resolve(textDirection);
    final cross = constraints.crossAxisExtent;
    final inner = math.max<double>(0, cross - pad.horizontal);
    final half = math.max<double>(0, (inner - gap) / 2);
    var y = 0.0;
    var k = 0;
    for (var i = 0; i < itemCount; i++) {
      if (items.kindOf(i).isHeader) {
        if (k == 2) y += tileExtent + gap; // close an unpaired half row
        final extent = items.extentOf(i);
        sink
          ..naturalOffsets[i] = y
          ..extents[i] = extent
          ..crossOffsets[i] = 0
          ..crossExtents[i] = cross;
        y += extent + pad.top;
        k = 0;
        continue;
      }
      sink
        ..naturalOffsets[i] = y
        ..extents[i] = tileExtent
        ..crossOffsets[i] = pad.left + (k == 2 ? half + gap : 0)
        ..crossExtents[i] = k == 0 ? inner : half;
      if (k != 1) y += tileExtent + gap; // the pair shares one row
      k = (k + 1) % 3;
    }
    if (k == 2) y += tileExtent + gap;
    return y + pad.bottom;
  }

  @override
  bool shouldRelayout(SpotlightLayout oldLayout) =>
      oldLayout.tileExtent != tileExtent ||
      oldLayout.gap != gap ||
      oldLayout.padding != padding;
}

/// A reading column: measured items centred at most [maxWidth] wide,
/// headers full width. Offsets are a running sum, so the base
/// `applyExtentChanges` keeps measured rows consistent.
class CenteredColumnLayout extends MzSliverLayout {
  /// Creates the layout.
  const CenteredColumnLayout({this.maxWidth = 520, this.spacing = 0});

  /// Widest an item may be.
  final double maxWidth;

  /// Gap between consecutive items.
  final double spacing;

  @override
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) {
    sink.ensureSized(itemCount);
    final cross = constraints.crossAxisExtent;
    final width = math.min(maxWidth, cross);
    final start = (cross - width) / 2;
    bool isHeader(int i) => items.kindOf(i).isHeader;
    var y = 0.0;
    for (var i = 0; i < itemCount; i++) {
      final header = isHeader(i);
      final extent = items.extentOf(i);
      sink
        ..naturalOffsets[i] = y
        ..extents[i] = extent
        ..crossOffsets[i] = header ? 0 : start
        ..crossExtents[i] = header ? cross : width;
      y += extent;
      if (!header && i + 1 < itemCount && !isHeader(i + 1)) y += spacing;
    }
    return y;
  }

  @override
  bool shouldRelayout(CenteredColumnLayout oldLayout) =>
      oldLayout.maxWidth != maxWidth || oldLayout.spacing != spacing;
}
