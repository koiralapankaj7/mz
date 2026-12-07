# Custom `MzSliverLayout` Recipes & Testing Guide

All recipes below use only public `package:mz_slivers/mz_slivers.dart` APIs,
handle `itemCount == 0`, `0x0` viewports, RTL, all 4 `AxisDirection`s,
`sectionSpacing`, and pinned/loose headers & footers.

---

## Recipe 1: Measured Variable-Height Waterfall (`offsetsMonotonic => false` + `applyExtentChanges` + `layoutReorderPreview`)

Use this pattern whenever variable-height items pack into multiple columns so a
later item can end above an earlier item (`offsetsMonotonic => false`) and
measured height changes require reflowing columns (`applyExtentChanges`):

```dart
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:mz_slivers/mz_slivers.dart';

class TwoTrackWaterfallLayout extends MzSliverLayout {
  const TwoTrackWaterfallLayout({
    this.mainAxisSpacing = 8,
    this.crossAxisSpacing = 8,
    this.estimatedItemExtent = 120,
    this.estimatedHeaderExtent = 44,
    super.padding,
  }) : assert(mainAxisSpacing >= 0 && mainAxisSpacing < double.infinity),
       assert(crossAxisSpacing >= 0 && crossAxisSpacing < double.infinity),
       assert(estimatedItemExtent > 0 && estimatedItemExtent < double.infinity),
       assert(
         estimatedHeaderExtent == null ||
             (estimatedHeaderExtent > 0 &&
                 estimatedHeaderExtent < double.infinity),
       );

  final double mainAxisSpacing;
  final double crossAxisSpacing;

  @override
  final double estimatedItemExtent;

  @override
  final double? estimatedHeaderExtent;

  @override
  bool get offsetsMonotonic => false;

  @override
  bool get supportsTwoAxisReorder => true;

  @override
  bool get reflowsOnReorder => true;

  double _runPass({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int count,
    required double Function(int) extentOf,
    required MzSliverItemKind Function(int) kindOf,
    required double Function(int) spaceBefore,
    required MzItemLayoutSink sink,
    required bool includeTrailingSpace,
    int start = 0,
    MzItemLayoutSink? laidOut,
  }) {
    if (count == 0) return 0;
    final p = padding.resolve(textDirection);
    final (lead, trail) = switch (applyGrowthDirectionToAxisDirection(
      constraints.axisDirection,
      constraints.growthDirection,
    )) {
      AxisDirection.down => (p.top, p.bottom),
      AxisDirection.up => (p.bottom, p.top),
      AxisDirection.right => (p.left, p.right),
      AxisDirection.left => (p.right, p.left),
    };
    final vertical = constraints.axis == Axis.vertical;
    final padStart = vertical ? p.left : p.top;
    final padCross = vertical ? p.horizontal : p.vertical;
    final cross = constraints.crossAxisExtent;
    final inner = math.max<double>(0, cross - padCross);
    final colWidth = math.max<double>(0, (inner - crossAxisSpacing) / 2);
    final stride = colWidth + crossAxisSpacing;
    final rtlCross = axisDirectionIsReversed(constraints.crossAxisDirection);

    final offsets = sink.naturalOffsets;
    final extents = sink.extents;
    final crossOffsets = sink.crossOffsets;
    final crossExtents = sink.crossExtents;

    var y = 0.0;
    var col0 = 0.0;
    var col1 = 0.0;
    var inRun = false;
    var from = 0;

    // Resume from [laidOut] at [start] in O(1) without querying items[0..start-1].
    if (start > 0 && laidOut != null) {
      from = start;
      final prev = start - 1;
      final prevOffsets = laidOut.naturalOffsets;
      final prevExtents = laidOut.extents;
      final prevCrossOffsets = laidOut.crossOffsets;
      final prevCrossExtents = laidOut.crossExtents;
      final prevIsBoundary =
          cross > 0 && prevCrossExtents[prev] > colWidth + 1e-6;
      if (prevIsBoundary) {
        y = prevOffsets[prev] + prevExtents[prev];
      } else {
        inRun = true;
        var seen0 = false;
        var seen1 = false;
        var runTop = prevOffsets[prev];
        for (var j = prev; j >= 0 && !(seen0 && seen1); j--) {
          if (cross > 0 && prevCrossExtents[j] > colWidth + 1e-6) break;
          runTop = prevOffsets[j];
          final physicalCol = stride > 0
              ? ((prevCrossOffsets[j] - padStart) / stride).round().clamp(0, 1)
              : 0;
          final col = rtlCross ? 1 - physicalCol : physicalCol;
          final end = prevOffsets[j] + prevExtents[j] + mainAxisSpacing;
          if (col == 0 && !seen0) {
            col0 = end;
            seen0 = true;
          } else if (col == 1 && !seen1) {
            col1 = end;
            seen1 = true;
          }
        }
        if (!seen0) col0 = runTop;
        if (!seen1) col1 = runTop;
      }
    }

    void closeRun() {
      if (!inRun) return;
      y = math.max(col0, col1) - mainAxisSpacing + trail;
      inRun = false;
    }

    for (var i = from; i < count; i++) {
      final space = spaceBefore(i);
      final extent = math.max<double>(0, extentOf(i));
      if (!kindOf(i).isItem) {
        closeRun();
        y += space;
        offsets[i] = y;
        extents[i] = extent;
        crossOffsets[i] = 0;
        crossExtents[i] = cross;
        y += extent;
        continue;
      }
      if (!inRun) {
        y += space + lead;
        col0 = y;
        col1 = y;
        inRun = true;
      } else if (space > 0) {
        final next = math.max(col0, col1) - mainAxisSpacing + space;
        col0 = next;
        col1 = next;
      }
      // Pick the shorter column so naturalOffsets[i] stays non-decreasing.
      final col = col0 <= col1 ? 0 : 1;
      final top = col == 0 ? col0 : col1;
      final physicalCol = rtlCross ? 1 - col : col;
      offsets[i] = top;
      extents[i] = extent;
      crossOffsets[i] = padStart + physicalCol * stride;
      crossExtents[i] = colWidth;
      final nextEnd = top + extent + mainAxisSpacing;
      if (col == 0) {
        col0 = nextEnd;
      } else {
        col1 = nextEnd;
      }
    }
    closeRun();
    return y + (includeTrailingSpace ? spaceBefore(count) : 0);
  }

  @override
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) {
    sink.ensureSized(itemCount);
    return _runPass(
      constraints: constraints,
      textDirection: textDirection,
      count: itemCount,
      extentOf: items.extentOf,
      kindOf: items.kindOf,
      spaceBefore: items.spaceBefore,
      sink: sink,
      includeTrailingSpace: true,
    );
  }

  @override
  void applyExtentChanges({
    required Map<int, double> extents,
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) {
    if (extents.isEmpty || itemCount == 0) return;
    final stored = sink.extents;
    for (final MapEntry(:key, :value) in extents.entries) {
      stored[key] = value;
    }
    // Reflow from stored extents and update sink.totalExtent explicitly.
    sink.totalExtent = _runPass(
      constraints: constraints,
      textDirection: textDirection,
      count: itemCount,
      extentOf: (i) => stored[i],
      kindOf: items.kindOf,
      spaceBefore: items.spaceBefore,
      sink: sink,
      includeTrailingSpace: true,
    );
  }

  @override
  void layoutReorderPreview({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int count,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
    int start = 0,
    MzItemLayoutSink? laidOut,
  }) {
    if (count == 0) return;
    if (sink.extents.length < count) sink.ensureSized(count * 2);
    _runPass(
      constraints: constraints,
      textDirection: textDirection,
      count: count,
      extentOf: items.extentOf,
      kindOf: items.kindOf,
      spaceBefore: items.spaceBefore,
      sink: sink,
      includeTrailingSpace: false,
      start: start,
      laidOut: laidOut,
    );
  }

  @override
  bool shouldRelayout(TwoTrackWaterfallLayout oldLayout) =>
      oldLayout.mainAxisSpacing != mainAxisSpacing ||
      oldLayout.crossAxisSpacing != crossAxisSpacing ||
      oldLayout.estimatedItemExtent != estimatedItemExtent ||
      oldLayout.estimatedHeaderExtent != estimatedHeaderExtent ||
      oldLayout.padding != padding;
}
```

---

## Recipe 2: Custom Painted Decorations (`paint` + `shouldRepaint`)

Paint timeline rail connectors in the `spacing` gaps between consecutive
non-pinned rows beside an indented gutter (keeping headers full-width, so
`itemsHaveUniformCrossAxis` stays `false`) and repaint without relayout when
only `railColor` or `railWidth` changes.

> Note: `MzSliverPaintContext.pinsAt(i)` reports **pinned** headers/footers only
> (it does not expose `kindOf` for loose `pinned: false` headers/footers), and
> `paint()` fills the inter-row gaps; draw the per-row node/rail segment inside
> each row widget (or paint full spans over stored extents if needed).

```dart
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:mz_slivers/mz_slivers.dart';

class TimelineTrackLayout extends MzSliverLayout {
  const TimelineTrackLayout({
    this.gutterWidth = 36,
    this.spacing = 8,
    this.railWidth = 2,
    this.railColor = const Color(0xFF90A4AE),
    super.padding,
  }) : assert(gutterWidth >= 0 && gutterWidth < double.infinity),
       assert(spacing >= 0 && spacing < double.infinity),
       assert(railWidth >= 0 && railWidth < double.infinity);

  final double gutterWidth;
  final double spacing;
  final double railWidth;
  final Color railColor;

  @override
  double computeLayout({
    required SliverConstraints constraints,
    required TextDirection textDirection,
    required int itemCount,
    required MzItemExtentSource items,
    required MzItemLayoutSink sink,
  }) {
    sink.ensureSized(itemCount);
    if (itemCount == 0) return 0;

    final p = padding.resolve(textDirection);
    final (lead, trail) = switch (applyGrowthDirectionToAxisDirection(
      constraints.axisDirection,
      constraints.growthDirection,
    )) {
      AxisDirection.down => (p.top, p.bottom),
      AxisDirection.up => (p.bottom, p.top),
      AxisDirection.right => (p.left, p.right),
      AxisDirection.left => (p.right, p.left),
    };
    final vertical = constraints.axis == Axis.vertical;
    final padStart = vertical ? p.left : p.top;
    final padCross = vertical ? p.horizontal : p.vertical;
    final cross = constraints.crossAxisExtent;
    final inner = math.max<double>(0, cross - padCross);
    final contentWidth = math.max<double>(0, inner - gutterWidth);
    final rtlCross = axisDirectionIsReversed(constraints.crossAxisDirection);
    final itemCrossOffset = rtlCross
        ? math.max<double>(0, padStart + inner - gutterWidth - contentWidth)
        : padStart + gutterWidth;

    var y = 0.0;
    var inRun = false;
    for (var i = 0; i < itemCount; i++) {
      final space = items.spaceBefore(i);
      final extent = math.max<double>(0, items.extentOf(i));
      if (!items.kindOf(i).isItem) {
        if (inRun) {
          y += trail;
          inRun = false;
        }
        y += space;
        sink
          ..naturalOffsets[i] = y
          ..extents[i] = extent
          ..crossOffsets[i] = 0
          ..crossExtents[i] = cross;
        y += extent;
        continue;
      }
      if (!inRun) {
        y += space + lead;
        inRun = true;
      } else {
        y += spacing + space;
      }
      sink
        ..naturalOffsets[i] = y
        ..extents[i] = extent
        ..crossOffsets[i] = itemCrossOffset
        ..crossExtents[i] = contentWidth;
      y += extent;
    }
    if (inRun) y += trail;
    return y + items.spaceBefore(itemCount);
  }

  @override
  bool shouldRelayout(TimelineTrackLayout oldLayout) =>
      oldLayout.gutterWidth != gutterWidth ||
      oldLayout.spacing != spacing ||
      oldLayout.padding != padding;

  @override
  bool shouldRepaint(TimelineTrackLayout oldLayout) =>
      oldLayout.railWidth != railWidth || oldLayout.railColor != railColor;

  @override
  void paint(MzSliverPaintContext context) {
    if (railWidth <= 0 || railColor.a == 0 || context.paintedItems.isEmpty) {
      return;
    }
    final rtlCross = axisDirectionIsReversed(
      context.constraints.crossAxisDirection,
    );
    final p = padding.resolve(rtlCross ? TextDirection.rtl : TextDirection.ltr);
    final logicalPadStart = context.constraints.axis == Axis.vertical
        ? (rtlCross ? p.right : p.left)
        : p.top;
    // fillSpan takes logical crossStart/crossEnd and mirrors in RTL automatically.
    final railStart =
        logicalPadStart + math.max<double>(0, (gutterWidth - railWidth) / 2);
    final railEnd = railStart + railWidth;
    for (final i in context.paintedItems) {
      // pinsAt skips pinned headers/footers (not loose pinned: false headers/footers).
      if (context.pinsAt(i) || i + 1 >= context.itemCount) continue;
      if (context.pinsAt(i + 1)) continue;
      final end = context.paintedEndOf(i);
      // Paints the connector segment in the spacing gap between row i and i + 1.
      context.fillSpan(end, end + spacing, railStart, railEnd, railColor);
    }
  }
}
```

---

## Recipe 3: Custom Responsive `MzMasonryGridDelegate`

When you only need breakpoint-driven column counts in masonry (without writing a
full `MzSliverLayout`), subclass `MzMasonryGridDelegate` and pass it to
`MzMasonryLayout(gridDelegate: ...)`:

```dart
import 'package:flutter/rendering.dart';
import 'package:mz_slivers/mz_slivers.dart';

class BreakpointMasonryDelegate extends MzMasonryGridDelegate {
  const BreakpointMasonryDelegate({
    this.compact = 2,
    this.medium = 3,
    this.expanded = 5,
  }) : assert(compact > 0 && medium > 0 && expanded > 0);

  final int compact;
  final int medium;
  final int expanded;

  @override
  int getCrossAxisCount(
    SliverConstraints constraints,
    double crossAxisSpacing,
  ) {
    final width = constraints.crossAxisExtent;
    if (width < 600) return compact;
    if (width < 1024) return medium;
    return expanded;
  }

  @override
  bool shouldRelayout(BreakpointMasonryDelegate oldDelegate) =>
      oldDelegate.compact != compact ||
      oldDelegate.medium != medium ||
      oldDelegate.expanded != expanded;
}
```

---

## Direct Unit Testing (No Widget Tree Needed)

Drive `computeLayout` and `applyExtentChanges` directly with public
`MzItemLayoutSink()` and a custom `MzItemExtentSource`:

```dart
import 'package:flutter/rendering.dart';
import 'package:mz_slivers/mz_slivers.dart';

class FakeExtentSource extends MzItemExtentSource {
  const FakeExtentSource(this.extents, this.kinds, [this.spaces]);

  final List<double> extents;
  final List<MzSliverItemKind> kinds;
  final List<double>? spaces;

  @override
  double extentOf(int index) => extents[index];

  @override
  MzSliverItemKind kindOf(int index) => kinds[index];

  @override
  double spaceBefore(int index) =>
      spaces != null && index < spaces!.length ? spaces![index] : 0;
}

void assertLayoutInvariants(
  MzSliverLayout layout,
  int count,
  MzItemExtentSource items,
  SliverConstraints constraints,
) {
  final sink = MzItemLayoutSink();
  final total = layout.computeLayout(
    constraints: constraints,
    textDirection: TextDirection.ltr,
    itemCount: count,
    items: items,
    sink: sink,
  );
  if (!total.isFinite || total < 0) {
    throw StateError('Invalid totalExtent: $total');
  }
  for (var i = 0; i < count; i++) {
    final o = sink.naturalOffsets[i];
    final e = sink.extents[i];
    final co = sink.crossOffsets[i];
    final ce = sink.crossExtents[i];
    if (!o.isFinite || o < 0 || !e.isFinite || e < 0) {
      throw StateError('Bad main geometry at $i: offset=$o extent=$e');
    }
    if (!co.isFinite || co < 0 || !ce.isFinite || ce < 0) {
      throw StateError('Bad cross geometry at $i: offset=$co extent=$ce');
    }
    if (o + e > total + 1e-6) {
      throw StateError('Item $i end (${o + e}) exceeds totalExtent ($total)');
    }
    if (i > 0 && o < sink.naturalOffsets[i - 1]) {
      throw StateError('Non-monotonic naturalOffsets at $i');
    }
    if (layout.offsetsMonotonic &&
        i > 0 &&
        o + e < sink.naturalOffsets[i - 1] + sink.extents[i - 1]) {
      throw StateError('offsetsMonotonic=true violated at $i');
    }
  }
}
```

## Enterprise Custom-Layout Verification Checklist

Before shipping any custom `MzSliverLayout`, test all 10 scenarios:

1. **Empty & boundary counts**: `itemCount == 0`, `1`, `2`, `3`, and `10,000` (verify single-pass O(N) speed & zero allocations per item).
2. **Degenerate viewports**: `0x0` viewport and `crossAxisExtent < padding.horizontal` (no negative widths, `NaN`, or `Infinity`).
3. **Monotonicity**: assert `naturalOffsets[i] >= naturalOffsets[i - 1]` for all `i`, and if `offsetsMonotonic == true`, assert `naturalOffsets[i] + extents[i]` is non-decreasing.
4. **All axes & directions**: `Axis.vertical`, `Axis.horizontal`, `reverse: true`, `TextDirection.rtl`, and `GrowthDirection.reverse` (sliver before `CustomScrollView.center`).
5. **Headers, footers & pinning**: pinned headers, loose headers (`pinned: false`), pinned footers, loose footers, and nested multi-level groups (`MzSliverGroup` / `itemKindBuilder`) all span full width and close open rows cleanly.
6. **`MzSectionSpacing` & `MzSectionDecoration`**: verify `items.spaceBefore(i)` and `items.spaceBefore(itemCount)` both contribute to offsets and `totalExtent`.
7. **Dynamic resize / measurement**: if `itemsHaveRigidMainExtent == false`, pump variable-height children that resize mid-scroll and verify `applyExtentChanges` keeps `sink.totalExtent` exact and produces zero scroll jumps.
8. **Layout swap & `layoutTransition`**: swap `MzListLayout` ↔ your custom layout with `layoutTransition: AnimationStyle(...)` and confirm smooth animation with zero exceptions.
9. **Drag reorder**: if `supportsTwoAxisReorder` or `previewsReorder` is `true`, drag across rows and across section headers and verify clean preview + drop + cancel.
10. **Widget & memory hygiene**: unmount cleanly (`pumpWidget(const SizedBox.shrink())`) with zero leaked tickers/layers and `debugAssertAllMzSliverVarsUnset`.
