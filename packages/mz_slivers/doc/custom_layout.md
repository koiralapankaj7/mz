# Writing a custom `MzSliverLayout`

The renderer is layout-agnostic: pinning, paint, hit testing and the cache
zone read only the per-item geometry a layout writes into the renderer's
typed arrays. Anything you can express as "for each item, write its
main-axis offset, extent, cross offset and cross extent" works as a layout.
`MzListLayout`, `MzGridLayout` and `MzMasonryLayout` are written this way;
read `mz_sliver_layout.dart` alongside this guide.

## The contract

Extend `MzSliverLayout` and implement:

1. **`computeLayout({constraints, textDirection, itemCount, items, sink})`**:
   call `sink.ensureSized(itemCount)`, then write for every item
   `sink.naturalOffsets[i]`, `sink.extents[i]`, `sink.crossOffsets[i]` and
   `sink.crossExtents[i]`, and return the total extent. Read each item's
   extent from `items.extentOf(i)` (the declared extent, the measured
   extent, or an estimate) and its kind from `items.kindOf(i)`. Add
   `items.spaceBefore(i)` before item `i`, and `items.spaceBefore(itemCount)`
   after the last item: that is `MzSliver.sectionSpacing`, which a layout
   ignoring it silently drops.
2. **`shouldRelayout(covariant MzSliverLayout oldLayout)`**: `true` when
   geometry differs. The renderer calls it only when the old layout has the
   same runtime type, so declare the parameter as your own type.

Override when they apply:

| Member | Default | Override when |
| --- | --- | --- |
| `applyExtentChanges(...)` | Shifts later items by each change | Offsets are not a running sum (masonry reflows) |
| `shouldRepaint(oldLayout)` | `false` | A field changes paint only (a divider) |
| `paint(context)` | paints nothing | The layout paints its own decorations over the rows, like `CustomPainter.paint` (`MzListLayout` paints its dividers): `context` (`MzSliverPaintContext`) gives the canvas, the rows laid out for this paint, their painted ends and `fillSpan` |
| `offsetsMonotonic` | `true` | A later item can end before an earlier one (masonry: a short tile beside a tall one); the renderer then bounds its search by the running maximum of item ends. Offsets must still never decrease |
| `itemsHaveRigidMainExtent` | `false` | Items must take the layout's extent (tight constraints, no measurement) |
| `itemsHaveUniformCrossAxis` | `false` | Every item shares one cross offset/extent (lets the renderer free per-item arrays) |
| `supportsTwoAxisReorder` | `false` | Item order doesn't follow one screen axis (grids); reorder uses rect containment |
| `itemExtent` | `null` | The layout forces the rows that do not pin to one extent, over the delegate's (the precedence is on `MzSliverLayout.itemExtent`) |
| `estimatedItemExtent` | `null` | Unmeasured items need a better guess than `0` (items declare their extents in the delegate, not the layout) |
| `estimatedHeaderExtent` | `null` | Unmeasured headers (pinned or not) and pinned footers need a guess of their own |
| `reflowsOnReorder` | `false` | A drag moves the items after the dragged one along the layout's own flow (masonry) rather than shifting them by its extent |
| `previewsReorder` | `false` | With `reflowsOnReorder`, the drag preview is laid out by `layoutReorderPreview` |
| `layoutReorderPreview(...)` | does nothing | Lays out the places the items would take with the dragged item dropped at the hovered place (asked only when `previewsReorder`) |
| `padding` | zero | Constructor parameter (`EdgeInsetsGeometry`); resolve it with `textDirection` and apply it around runs of items |

Pinned items (headers and footers) and section starts should span the full
cross extent and sit at running offsets: the pin-chain logic expects header
offsets to be monotonic even when items are not.

## Example: two-up spotlight layout

Items alternate between a full-width "spotlight" row and a pair of
half-width tiles.

```dart
import 'package:flutter/rendering.dart';
import 'package:mz_slivers/mz_slivers.dart';

class SpotlightLayout extends MzSliverLayout {
  const SpotlightLayout({this.tileExtent = 120, super.padding});

  final double tileExtent;

  @override
  bool get itemsHaveRigidMainExtent => true;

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
    var y = 0.0;
    var k = 0; // position within the repeating 3-item pattern
    for (var i = 0; i < itemCount; i++) {
      final half = k != 0;
      sink
        ..naturalOffsets[i] = y
        ..extents[i] = tileExtent
        ..crossOffsets[i] = k == 2 ? cross / 2 : 0
        ..crossExtents[i] = half ? cross / 2 : cross;
      if (k != 1) y += tileExtent; // the pair shares one row
      k = (k + 1) % 3;
    }
    return y;
  }

  @override
  bool shouldRelayout(SpotlightLayout oldLayout) =>
      oldLayout.tileExtent != tileExtent || oldLayout.padding != padding;
}
```

This sketch ignores padding and pinned items; a real layout resolves
`padding.resolve(textDirection)`, checks `items.kindOf(i)` and restarts the
pattern after each header. The example app's `custom_layouts.dart` does both.

## Measured extents

When items are not rigid, the renderer measures them as they mount and calls
`applyExtentChanges` with the new extents. Update `sink.extents` and move
the affected offsets; the layout only places. As `RenderSliverList` does,
the renderer keeps the rows it laid out in the previous frame
(`sink.keptRows` to the built-in layouts) and corrects the scroll offset by
how far the first of them moved, so visible content stays still. The
default implementation does this for running-sum layouts;
`MzMasonryLayout` keeps each tile shown before in its column, lets the
tiles not measured yet above a kept one take a change there, and reflows
after any other change.

## Performance checklist

- `computeLayout` runs on every full layout (data structure change, cross
  extent change, layout swap): keep it a single O(n) pass over typed arrays,
  without allocating per item.
- Read kinds from `items.kindOf(i)`: it comes from the compiled index and
  never builds an item.
- Return `false` from `shouldRelayout` for paint-only differences and
  `true` from `shouldRepaint` for them instead.
- Declare `offsetsMonotonic` honestly: claiming `true` for a layout that
  breaks it leaves items unmounted while they are visible.
