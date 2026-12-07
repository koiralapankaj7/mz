---
name: mz-sliver-lazy-layouts
description: >-
  Use when building, styling, optimizing, or debugging a Flutter CustomScrollView
  sliver using package:mz_sliver (MzSliver): lazy virtualized lists, grids, or
  masonry layouts over caller-owned objects; multi-level nested pinned headers
  and footers; painted section card decorations, borders, dividers, or section
  spacing; drag-and-drop row/section/multi-item/tree drop-into reordering with
  spring-loaded hover expand; 120 FPS scaling to 100k–1M rows via declared
  extents, lazy section builders, mount pacing, item reuse, or extent easing;
  animated List/Grid/Masonry transitions; scroll anchoring; or pin-aware
  keyboard/arrow focus traversal.
---

# MzSliver — Virtualized Lists, Grids, Masonry, Pinning & Reorder

Import `package:mz_slivers/mz_slivers.dart`. `MzSliver` is a single virtualized
sliver that drops into any `CustomScrollView` (or `NestedScrollView`) with zero
external dependencies beyond Flutter (`>=3.41.7` / Dart `>=3.11.5`).

## Quick Decision Guide

| Goal | Use | Deep Guide |
|---|---|---|
| Indexed lazy list over caller objects | `MzSliver.builder` + `MzListLayout` | `references/layouts-and-delegates.md` |
| Short static list / nested groups | `MzSliver.list` + `MzSliverGroup` / `MzSliverHeader` / `MzSliverFooter` | `references/layouts-and-delegates.md` |
| Grid or variable-height masonry | `MzSliver.builder(..., layout: MzGridLayout.count(...))` or `MzMasonryLayout.extent(...)` | `references/layouts-and-delegates.md` |
| Skip rebuilding unchanged rows | `MzSliver.builder(..., revisionBuilder: ...)` (or `MzSliverChildBuilderDelegate`) | `references/layouts-and-delegates.md` |
| Multi-level pinned headers & footers | `itemKindBuilder` + `MzSliverItemKind` + `pinning: MzSliverPinning(...)` | `references/pinning-and-sections.md` |
| Section cards, rounded borders & spacing | `sectionDecoration: MzSectionDecoration(...)` + `sectionSpacing: MzSectionSpacing(...)` | `references/pinning-and-sections.md` |
| Zero-widget tree & thread connector guides | `treeGuides: MzTreeGuides.rounded(...)` + `treeInfoBuilder` | `references/pinning-and-sections.md` |
| Drag-and-drop reorder / section drag / tree drop-into | `reorder: MzReorderConfig(...)` + `MzDragHandle` / `MzDragHandle.longPress` | `references/reorder.md` |
| Heavy rows / 120 FPS at 100k–1M rows | `itemExtent` / `itemExtentBuilder` + `itemSectionBuilder` + `MzMountPacing` + `MzSliverItemReuse` + `MzExtentEasing` | `references/performance-and-focus.md` |
| Animated layout swap / feed prepend / keyboard arrows | `layoutTransition: AnimationStyle(...)`, `scrollAnchoring: true`, `focus: MzSliverFocus(arrowKeyTraversal: true)` | `references/performance-and-focus.md` |
| Exact constructors, fields & defaults (all 78 exports) | Complete alphabetized surface | `references/api-cheatsheet.md` |
| Writing a custom `MzSliverLayout` subclass (spotlight, waterfall, timeline, painted rails) | Subclass `MzSliverLayout` / `MzMasonryGridDelegate` | Companion skill `mz-sliver-custom-layouts` |

## Golden Rules & Production Pitfalls ("Never Do This")

1. **No wrapper objects**: operate directly on your domain objects `T` via
   indexed builders. Never wrap every item in a package wrapper class.
2. **Revision-cached rows must look up items by identity, never stale indices**:
   pass `revisionBuilder:` on `MzSliver.builder` (or
   `MzSliverChildBuilderDelegate`) when unchanged mounted rows should keep their
   previous widget across rebuilds; callbacks inside cached widgets must read
   the item by identity (or `MzSliver.indexOf(context)`), never a captured index.
3. **Never return negative, `NaN`, or `double.infinity` from `itemExtentBuilder`**
   (or negative/non-finite values in `MzSectionSpacing`, `MzSliverDivider`,
   `MzSliverSkeleton`, or `MzReorderMotion`). Return `null` from
   `itemExtentBuilder` to measure that item dynamically.
4. **Always pair stable widget keys with `findChildIndexCallback`** whenever
   rows can reorder, insert, remove, or anchor (`scrollAnchoring: true`), so
   mounted state and measured extents follow moved items. With
   `MzSliverItemReuse`, leave row content **unkeyed** so pooled elements update
   in place (a per-item root `ValueKey` forces content remounts and only reuses
   outer wrappers; key only a stateful descendant or return `null` from
   `reuseKeyOf` for stateful rows).
5. **Pass a new `dataVersion` when mutating an underlying list in place** (or
   reuse the same non-null `dataVersion` when only `layout` or non-structural
   row content changes, avoiding an unnecessary re-index). Without a
   `dataVersion`, every new delegate instance re-reads structure.
6. **For 100k–1M row grouped lists at 120 FPS**, provide `itemExtent` (plain
   items) or `itemExtentBuilder` (all item kinds) **and** `itemSectionBuilder`
   (plus `itemSectionEndBuilder` when using pinned footers). Remember:
   `itemSectionBuilder(headerIdx)` MUST return the **enclosing** header (`-1` or
   `null` at top level, never `headerIdx` itself), and `itemSectionEndBuilder`
   MUST return **`-1`** (not `null`) when a section has no footer — returning
   `null` triggers an O(N) full scan on the first pinned footer.
7. **Prefer `layout.padding` + `MzSectionDecoration.margin` over `SliverPadding`**
   when painting full-bleed or inset section cards. Keeping
   `layout.padding` equal to or wider than `sectionDecoration.margin` (with
   square or non-overflowing rows) hits the zero-clip fast paint path at 120 FPS.
8. **Tree drop-into lives in `onReorder` (`drop.isInto`)**: set
   `MzReorderConfig(allowDropInto: true, onDropIntoHover: ...)` and check
   `drop.isInto` / `drop.intoIndex` inside `onReorder` and `canDropTo` (always
   reject dropping an ancestor into its own descendant). There is no separate
   `onDropInto` or `canDropInto` callback.
9. **Pinned footers are non-draggable by default** when `canDrag == null`
   (headers and plain/unpinned items remain draggable; pass `canDrag` to
   override). `headerDragMovesSection` defaults to `true` and moves both pinned
   and loose (`pinned: false`) headers with their entire section.
10. **Overlay drag proxies stay context-aware**: `MzReorderableItemInfo.of(context)`,
    `MzReorderableItemInfo.maybeOf(context)`, `MzSliver.of(context)`, and
    `MzSliver.indexOf(context)` resolve live values even inside the lifted
    overlay proxy (`proxyDecorator`). All user reorder callbacks are re-entrancy
    safe (calling `cancelReorder()` or unmounting inside a callback is guarded).
11. **Disable unused overhead**: set `addAutomaticKeepAlives: false` for
    read-only display lists; keep `pinning.clipRows: true` (default) unless
    using translucent/frosted headers that intentionally reveal rows underneath.
12. **There is no `MzSliver.grid` or `MzSliver.masonry` constructor**: swap
    `layout:` (`MzListLayout`, `MzGridLayout`, `MzMasonryLayout`, or a custom
    `MzSliverLayout`) on `MzSliver` / `MzSliver.builder` / `MzSliver.list`.
    Swapping `layout` never rebuilds mounted item widgets.

## Progressive-Disclosure References

Read only the reference file relevant to the user's task:

- [`references/layouts-and-delegates.md`](references/layouts-and-delegates.md) —
  Constructors, delegates, list/grid/masonry/custom layouts, dividers, and `MzSliverState`.
- [`references/pinning-and-sections.md`](references/pinning-and-sections.md) —
  Multi-level pinned/loose headers & footers, `MzSliverPinning`, `MzSectionDecoration`,
  `MzSectionSpacing`, `MzSectionInfo`, and 0-clip card layout rules.
- [`references/reorder.md`](references/reorder.md) —
  `MzReorderConfig`, `MzReorderMotion`, drag handles, proxy decorators, drop
  indicators, section/multi-item/tree drop-into reorder, and semantics.
- [`references/performance-and-focus.md`](references/performance-and-focus.md) —
  120 FPS scaling, `MzMountPacing`, `MzSliverSkeleton`, `MzSliverItemReuse`,
  `MzExtentEasing`, `layoutTransition`, `scrollAnchoring`, `MzSliverFocus`,
  scroll-container integration, and `MzSliverCounters`.
- [`references/api-cheatsheet.md`](references/api-cheatsheet.md) —
  Complete symbol-by-symbol reference for all 67 exports in `package:mz_slivers/mz_slivers.dart`.

## Minimal Executable Example

A minimal direct-object `MzSliver.builder` with declared extents and stable
keys (see `references/` for grouped, grid, masonry, decorated, and reorderable
recipes):

```dart
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart';

typedef Order = ({int id, String title});

void main() => runApp(const OrderRows());

class OrderRows extends StatelessWidget {
  const OrderRows({super.key});
  static const orders = <Order>[
    (id: 7, title: 'Invoice'),
    (id: 9, title: 'Shipment'),
  ];
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: CustomScrollView(
      slivers: [
        MzSliver.builder(
          itemCount: orders.length,
          itemExtent: 48,
          itemBuilder: (context, index) => Text(
            orders[index].title,
            key: ValueKey(orders[index].id),
          ),
        ),
      ],
    ),
  );
}
```
