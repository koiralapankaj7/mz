---
name: mz-sliver-custom-layouts
description: >-
  Use when authoring a custom MzSliverLayout subclass (or custom
  SliverGridDelegate / MzMasonryGridDelegate) for package:mz_sliver (MzSliver):
  hero+grid / spotlight layouts, asymmetric bento or waterfall layouts, centered
  reading columns, multi-track timelines with custom painted rails/dividers,
  variable-height reflowing layouts overriding applyExtentChanges, custom drag
  reorder previews via layoutReorderPreview, or debugging monotonicity, RTL,
  axis/padding, 0-width, or pinning invariants in a custom MzSliverLayout.
---

# Authoring Custom `MzSliverLayout` Subclasses

`MzSliver`'s renderer is layout-agnostic: pinning, painting, hit-testing,
virtualization, `layoutTransition` FLIP animations, and reorder all read the
per-item geometry arrays written by an `MzSliverLayout`. Import only
`package:mz_slivers/mz_slivers.dart` and `package:flutter/rendering.dart` (or
`widgets.dart`).

## Quick Decision Guide (Pick the Simplest Extension Point)

| Need | Best Extension Point | Guide |
|---|---|---|
| Single column with spacing/dividers | Built-in `MzListLayout` | Companion skill `mz-sliver-lazy-layouts` |
| Custom rigid cell grid (even variable row heights) | `MzGridLayout(gridDelegate: CustomSliverGridDelegate())` | Companion skill `mz-sliver-lazy-layouts` |
| Custom responsive masonry column count only | `MzMasonryLayout(gridDelegate: CustomMzMasonryGridDelegate())` | `references/recipes-and-testing.md` |
| Custom multi-pattern, bento, centered column, waterfall, or painted rail | **Extend `MzSliverLayout`** | `references/layout-contract.md` + `references/recipes-and-testing.md` |

## 12 Non-Negotiable Invariants ("Never Do This")

1. **Public API only**: extend `MzSliverLayout` using ONLY exported
   `MzItemExtentSource`, `MzItemLayoutSink`, `MzSliverPaintContext`, and
   `MzSliverItemKind`. Never import `package:mz_slivers/src/...` or cast `sink`
   to `@internal` classes.
2. **Always call `sink.ensureSized(itemCount)` first** and handle `itemCount == 0`
   cleanly without indexing empty `Float64List` buffers.
3. **`naturalOffsets[i]` MUST be monotonically non-decreasing**
   (`naturalOffsets[i] <= naturalOffsets[i + 1]`) in **every** layout, and all
   offsets, extents, crossOffsets, and crossExtents must be **finite and `>= 0`**.
   Clamp `innerCross = math.max(0.0, crossExtent - pad.cross)` so `0x0`
   viewports or padding wider than the viewport never yield negative widths,
   `NaN`, or `Infinity`.
4. **Return `offsetsMonotonic => false` whenever a later item can end before an
   earlier one** (e.g. waterfall/bento where a tall item at `i` sits beside a
   shorter item at `i + 1`). Claiming `true` breaks binary search in visible-range
   queries and leaves visible items unmounted.
5. **Honor `items.spaceBefore(i)` before item `i` AND `items.spaceBefore(itemCount)`
   at the end** — ignoring `spaceBefore` silently drops `MzSliver.sectionSpacing`.
6. **Handle ALL non-item boundaries via `!items.kindOf(i).isItem`** (both pinned
   AND loose headers and footers): close any open multi-column row, place the
   boundary full-width (`crossOffsets[i] = 0`,
   `crossExtents[i] = constraints.crossAxisExtent`), read its main extent from
   `items.extentOf(i)` (never hardcode a tile extent on headers/footers), and
   reset your column pattern after it.
7. **Resolve `padding` for ALL 4 scroll directions + `TextDirection` +
   `GrowthDirection`**: resolve `padding.resolve(textDirection)` and map physical
   sides onto `(lead, trail, start, cross)` using
   `applyGrowthDirectionToAxisDirection(constraints.axisDirection, constraints.growthDirection)`.
8. **Mirror multi-column `crossOffsets` yourself in RTL**: `sink.crossOffsets[i]`
   is **physical** (from left in vertical lists, top in horizontal lists). Check
   `axisDirectionIsReversed(constraints.crossAxisDirection)` and mirror column
   positions accordingly. (Inside `paint()`, `context.fillSpan(...)` mirrors
   logical `crossStart`/`crossEnd` automatically.)
9. **Only override `itemsHaveUniformCrossAxis => true` when ALL non-pinned items
   (including loose headers/footers) share one `(crossOffset, crossExtent)` AND
   all pinned items share one** — otherwise the renderer frees per-item cross
   arrays after `computeLayout` and collapses distinct item widths/offsets.
10. **Override `applyExtentChanges` whenever offsets are NOT a running sum**
    (e.g. variable-height multi-column/waterfall/bento) and always update
    **`sink.totalExtent`**. The renderer automatically anchors scroll position
    and invalidates range bounds around `applyExtentChanges`.
11. **Keep `computeLayout` a single O(N) zero-allocation pass** over `sink`'s
    `Float64List`s. Declare `bool shouldRelayout(MyLayout oldLayout)` (the
    renderer checks `runtimeType` first) and return `false` for paint-only field
    changes (handling those in `shouldRepaint` instead).
12. **`layoutTransition` works out of the box (no `lerp` needed)**: swapping
    between any two `MzSliverLayout` subclasses (or changing geometry fields
    where `shouldRelayout` returns `true`) automatically FLIP-animates visible
    rows at 120 FPS with zero widget rebuilds.

## Progressive-Disclosure References

Read only the guide you need:

- [`references/layout-contract.md`](references/layout-contract.md) —
  Exact member-by-member API for `MzSliverLayout`, `MzItemExtentSource`,
  `MzItemLayoutSink`, `MzSliverPaintContext`, padding/RTL/axis resolution,
  pinning/rigid constraints, `applyExtentChanges`, `layoutReorderPreview`, and
  `paint`.
- [`references/recipes-and-testing.md`](references/recipes-and-testing.md) —
  Full production recipes (variable-height waterfall with `applyExtentChanges`
  and O(visible) `layoutReorderPreview`, Timeline rail connectors with custom
  `paint` + `shouldRepaint`, custom `MzMasonryGridDelegate`), direct
  `MzItemLayoutSink` unit testing, and the edge-case verification checklist.

## Minimal Executable Example

A complete axis-, RTL-, pinning-, `sectionSpacing`-, and 0-width-safe
`SpotlightLayout` (1 full-width hero, then pairs of half-width tiles, restarting
at every header/footer):

```dart
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart';

class SpotlightLayout extends MzSliverLayout {
  const SpotlightLayout({
    this.tileExtent = 120,
    this.gap = 8,
    super.padding,
  }) : assert(tileExtent >= 0 && tileExtent < double.infinity),
       assert(gap >= 0 && gap < double.infinity);

  final double tileExtent;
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
    final half = math.max<double>(0, (inner - gap) / 2);
    final rtlCross = axisDirectionIsReversed(constraints.crossAxisDirection);

    var y = 0.0;
    var k = 0; // 0: hero, 1: first half, 2: second half
    var inRun = false;

    void closeRun() {
      if (!inRun) return;
      if (k == 2) y += tileExtent;
      y += trail;
      k = 0;
      inRun = false;
    }

    for (var i = 0; i < itemCount; i++) {
      final space = items.spaceBefore(i);
      if (!items.kindOf(i).isItem) {
        closeRun();
        y += space;
        final extent = math.max<double>(0, items.extentOf(i));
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
      } else if (space > 0) {
        if (k == 2) y += tileExtent;
        y += space;
        k = 0;
      } else if (k == 0 || k == 1) {
        y += gap;
      }
      final cellWidth = k == 0 ? inner : half;
      final logicalX = k == 2 ? half + gap : 0.0;
      final crossOffset = rtlCross
          ? math.max<double>(0, padStart + inner - logicalX - cellWidth)
          : padStart + logicalX;
      sink
        ..naturalOffsets[i] = y
        ..extents[i] = tileExtent
        ..crossOffsets[i] = crossOffset
        ..crossExtents[i] = cellWidth;
      if (k == 0 || k == 2) y += tileExtent;
      k = (k + 1) % 3;
    }
    closeRun();
    return y + items.spaceBefore(itemCount);
  }

  @override
  bool shouldRelayout(SpotlightLayout oldLayout) =>
      oldLayout.tileExtent != tileExtent ||
      oldLayout.gap != gap ||
      oldLayout.padding != padding;
}

class SpotlightDemo extends StatelessWidget {
  const SpotlightDemo({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: CustomScrollView(
      slivers: [
        MzSliver.list(
          layout: const SpotlightLayout(
            tileExtent: 80,
            gap: 8,
            padding: EdgeInsets.all(8),
          ),
          children: const [
            MzSliverGroup(
              header: MzSliverHeader(child: SizedBox(height: 40, child: Text('Spotlight'))),
              children: [Text('Hero'), Text('Pair A'), Text('Pair B')],
            ),
          ],
        ),
      ],
    ),
  );
}
```
