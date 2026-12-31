# mz_sliver feature checklist

Every public feature of `package:mz_sliver` (everything
`lib/mz_slivers.dart` exports), mapped to the gallery page that
demonstrates it. Page ids are the navigation keys in
`lib/shell/gallery_catalog.dart`; search the gallery for any API name below.
`test/gallery_test.dart` opens every page and toggles every switch and chip
on small data.

## Rows

- [x] `MzSliver.builder` / `MzSliverChildBuilderDelegate`: `itemCount`, `itemBuilder` → `list`, `items`
- [x] `itemKindBuilder` and `MzSliverItemKind` (`item`, `itemAt`, `header`, `footer`, levels) → `pinned-headers`, `items`
- [x] Nesting at any depth (header levels) → `pinned-headers`, `section-backgrounds`
- [x] `itemExtent` / `itemExtentBuilder` (declared) vs measured rows → `list`, `reveal`
- [x] `revisionBuilder` (reuse unchanged rows) → `indexed-data`, `tree`
- [x] `dataVersion` (skip re-indexing) → `indexed-data`, `feed`
- [x] Keyed rows and `findChildIndexCallback` → `indexed-data`, `large-data`, `feed`, `tree`
- [x] `MzMountPacing.placeholderBuilder` / `hasPlaceholder` / `buildPlaceholder` → `heavy-rows`, `large-data`
- [x] `dataVersion` (each row's kind and extent is read once per version) → `large-data`
- [x] `MzSliver.list`, `MzSliverGroup`, `MzSliverHeader`, `MzSliverFooter` → `items`
- [x] A custom `MzSliverChildDelegate` → `items`
- [x] A custom header widget (a row type of the app's own) → `items`, `pinned-lab`
- [x] `findIndexByKey` → `items`, `indexed-data`
- [x] `structureChanged`, `build`, `revisionOf` (used by the list; behaviour shown by build counters) → `indexed-data`
- [x] Expand / collapse as a data change (keyed rows, a new `dataVersion`) → `tree`
- [x] Large data, 100k+ rows (stress) → `large-data`
- [x] Empty data (0 items) → every page with sample size 0 (`test/gallery_test.dart`)

## Layouts

- [x] `MzListLayout` `spacing`, `padding`, `itemExtent` → `list`
- [x] `MzListLayout.divider` + `MzSliverDivider` (`color`, `thickness`, `indent`, `endIndent`) → `dividers`
- [x] `MzGridLayout` with `SliverGridDelegateWithFixedCrossAxisCount` / `...MaxCrossAxisExtent`, `padding`, sections restart the grid → `grid`
- [x] `MzMasonryLayout` (`gridDelegate`: `MzMasonryGridDelegateWithFixedCrossAxisCount` / `MzMasonryGridDelegateWithMaxCrossAxisExtent`, `mainAxisSpacing`, `crossAxisSpacing`, `estimatedItemExtent`, `padding`) → `masonry`
- [x] Custom `MzSliverLayout` (`computeLayout`, `shouldRelayout`, `shouldRepaint`, `applyExtentChanges` default, `itemsHaveRigidMainExtent`, `supportsTwoAxisReorder`, `offsetsMonotonic`, `itemsHaveUniformCrossAxis`, `itemExtent`) → `custom-layout`
- [x] `MzItemLayoutSink`, `MzItemExtentSource` → `custom-layout`
- [x] Layout swap without row rebuilds → `layout-swap` (build counter)
- [x] `layoutTransition` (`AnimationStyle`) → `layout-swap`, `heavy-rows`
- [x] Horizontal axis and `reverse` scroll views → `list`, `feed`

## Sections, pinning and decoration

- [x] Pinned headers, nested header chains (1-3 levels) → `pinned-headers`, `playground`
- [x] Pinned footers → `pinned-headers`, `sibling-slivers`, `reveal`, `playground`
- [x] Headers that scroll away (plain items) → `pinned-headers` ("Headers pin" off), `playground`
- [x] Pinned headers over grid items → `pinned-headers`, `grid`, `reorder-grid`, `playground`
- [x] `MzSectionDecoration` & `MzSectionDecoration.builder` (`followsPin`, `followsDrag`, `borderOnTop`, `clipBehavior`, `includeHeader`, `includeFooter`) → `section-backgrounds`, `theming`, `playground`
- [x] `MzSectionSpacing` & `MzSectionSpacing.builder` (`before`, `afterHeader`, `beforeFooter`, `after`) → `playground`
- [x] `MzSliverPinning` (`release: MzPinRelease.atEnd / slide`, `clipRows`), composition with `SliverAppBar`, `SliverList`, `SliverToBoxAdapter` and a second `MzSliver` → `sibling-slivers`, `list`, `playground`

## Navigation and focus

- [x] `MzSliverState.revealIndex` (through a `GlobalKey<MzSliverState>` or `MzSliver.of`) (a `Future` that completes when the item lands; `alignment` null / 0..1, `duration`, `curve`, mounted or not, between pin chains) → `reveal`, `tree`, `large-data`
- [x] `MzSliverState.ensureVisible`, `visibleRange` → `reveal`
- [x] Pin-aware Tab traversal and caret reveal → `focus`
- [x] `MzSliverFocus(arrowKeyTraversal: true)` (column-locked Up/Down in grids) → `focus`
- [x] `scrollAnchoring` (insert / remove above the viewport, live feed) → `feed`

## Reorder

- [x] `MzReorderConfig` `onReorder`, `canDrag(index)`, `canDropTo` → `reorder-list`
- [x] `onReorderStart`, `onReorderEnd` → `reorder-list`
- [x] `longPressEnabled` (platform / on / off) → `reorder-list`
- [x] `dragSourceMode` (`MzDragSourceMode.hidden` / `ghost` / `original`), `dragSourceOpacity` → `reorder-list`, `reorder-grid`
- [x] `dropIndicator`: `MzLineDropIndicator`, `MzHighlightDropIndicator`, `MzSectionDropIndicator`, custom `MzDropIndicator` subclass → `reorder-list`, `reorder-grid`, `playground`
- [x] `proxyDecorator`: `MzProxyDecorators.elevated`, `.elevatedWith`, `.original`, `.transparent`, custom → `reorder-list`
- [x] `MzReorderMotion` (`displaceDuringDrag`, `displaceAnimationDuration`, `pickupAnimationDuration`, `autoScrollerVelocityScalar`, `dropIntoHoverDuration`) → `reorder-list`, `playground`
- [x] `dragBoundaryProvider` (`DragBoundary`) → `reorder-list`
- [x] `semanticAnnouncementBuilder`, `MzReorderSemanticEvent`, `MzReorderConfig.englishAnnouncements` → `reorder-list`, `accessibility`
- [x] `allowDropInto`, `onDropIntoHover` (spring-loaded auto-expand), `headerDragMovesSection`, `canDropTo` with `drop.isInto`, `MzDropEdge.onto` → `tree`, `playground`, `reorder-list`
- [x] `MzDragHandle`, `MzDragHandle.longPress`, `MzOverlayDragHandle`, long-press anywhere → `reorder-list`, `masonry`, `tree`, `playground`
- [x] The list's `MzSliverState` through a `GlobalKey` (`isDragging`, `sourceIndex`, `insertIndex`, `currentTarget` / `MzReorderTarget`, `sourceItemSize`, `proxyOrigin`, `scrollDirection`, `reverse`, `moveItem`, `cancelReorder`) → `reorder-list`
- [x] `MzSliver.of` / `maybeOf`, `MzReorderableItemInfo.of` / `maybeOf` → `accessibility`, `reorder-list`
- [x] Two-axis reorder in grids, reflowing reorder in masonry → `reorder-grid`, `masonry`
- [x] Reorder in right-to-left → `rtl`
- [x] The default kind rule (no `canDropTo`; toggled in the page) → `reorder-list`
- [x] Escape mid-drag returns the dragged item → `reorder-list`

## Performance and mounting

- [x] `progressiveMounting` → `heavy-rows`, `large-data`
- [x] `chunkedMountBudget` → `heavy-rows`
- [x] `mountTimeBudget` → `heavy-rows`
- [x] Placeholders while the scrollbar thumb is dragged (no configuration) → `large-data`, `heavy-rows`
- [x] `addRepaintBoundaries`, `addSemanticIndexes`, `addAutomaticKeepAlives` → `large-data`, `accessibility`, `keep-alive`

## State, platform and accessibility

- [x] Row state across scrolling, `AutomaticKeepAliveClientMixin`, focused rows kept alive → `keep-alive`
- [x] Right-to-left (grids and masonry from the start edge, logical divider indents) → `rtl`, plus the global toolbar toggle
- [x] Theming (all colours from the app theme, light / dark, seed) → `theming`, plus the global toolbar toggle
- [x] Text scale → global toolbar, `accessibility`
- [x] Semantics (`IndexedSemantics`, reorder announcements, reorder without dragging) → `accessibility`

## Tree and thread guides

- [x] `MzTreeGuides` presets (`solid`, `dashed`, `rounded`, `rail`, `thread`) & `MzTreeItemInfo` → `tree-guides`
- [x] Zero-widget O(1) guide interaction (`onGuideTap`, `onGuideHover`) & `repaint: Listenable` hook → `tree-guides`
- [x] Gradients, hover/active states, directional glow (`parentToChild`, `childToParent`, `bidirectional`) → `tree-guides`
- [x] `MzTreeGuidePainter` custom Canvas escape hatch & `MzTreeGuideDetails` → `tree-guides`

## All-in-one playground & original lab

- [x] Combined interactive feature playground (list/grid/masonry swap, nested collapsible pinned headers & footers, section decorations & spacing, spring-loaded hover expand, section drag, horizontal/reverse/RTL, scroll anchoring, reveal, focus traversal, mount pacing) → `playground`
- [x] Pinned-section lab ported from the stash demo (list / grid / masonry / tree, every reorder option in a dialog) → `pinned-lab`

## Known library issues found while building the gallery

- Fixed: `MzSliver.revealIndex` used to target estimated offsets once
  and never correct them after the items in between were measured, so with
  measured rows (no `extentAt`) the last item stayed off screen. It now
  corrects once they are measured; `test/pages_behaviour_test.dart` covers
  it on `reveal` ("Declared row extents" off, Last).
- API notes: layout `padding` takes `EdgeInsetsGeometry`, so
  `EdgeInsetsDirectional` mirrors in right-to-left while physical `EdgeInsets`
  keeps its left/right edges.
