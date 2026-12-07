/// One lazy sliver for lists, grids and masonry with nested pinned headers
/// and footers, drag reorder and scroll anchoring.
///
/// A virtualised sliver list with pinned headers and footers per group,
/// grid and masonry layouts, pin-aware scroll-to-reveal, and an opt-in
/// drag-and-drop reorder pipeline.
///
/// Public surface:
///
///   * **Data**
///       - `MzSliverChildDelegate` (+ `MzSliverChildBuilderDelegate`,
///         `MzSliverChildListDelegate`) — the items, like
///         `SliverChildDelegate`.
///       - `MzSliverItemKind` — whether an item is a plain item, a header or a
///         footer, and at which level.
///       - `MzSliverHeader`, `MzSliverFooter`, `MzSliverGroup` — the
///         children of `MzSliver.list`.
///   * **Layout**
///       - `MzSliverLayout` base — `computeLayout`, `applyExtentChanges`,
///         layout-strategy flags.
///       - `MzListLayout`, `MzGridLayout`, `MzMasonryLayout` — built-in
///         strategies; `MzMasonryGridDelegate` (+
///         `MzMasonryGridDelegateWithFixedCrossAxisCount`,
///         `MzMasonryGridDelegateWithMaxCrossAxisExtent`) — masonry columns.
///       - `MzItemExtentSource`, `MzItemLayoutSink`, `MzSliverPaintContext`.
///       - `MzSliverDivider` — a painted divider of `MzListLayout`.
///   * **Widget**
///       - `MzSliver` — drop into any `CustomScrollView`.
///       - `MzSliverState` — the list's state (`MzSliver.of`, or a
///         `GlobalKey`): reveals items, moves them, tells the drag in
///         flight.
///       - `MzSliverPinning`, `MzPinRelease`, `MzSliverFocus`,
///         `MzTabStopCallback` — pinning and keyboard focus settings.
///       - `MzSectionDecoration`, `MzSectionSpacing`, `MzSectionInfo`,
///         `MzSliverSkeleton` — painted section backgrounds, section spacing
///         and unbuilt-item skeletons.
///       - `MzSliverItemReuse` — opt-in reuse of the items that leave the list
///         by the items that come into view.
///       - `MzExtentEasing` — opt-in gentle corrections of the estimated
///         extent of items not measured yet, and lists laid out from their
///         end when scrolled to it.
///       - `MzMountPacing` — opt-in mounting of items spread over frames.
///   * **Reorder**
///       - `MzReorderConfig`, `MzReorderMotion`, `MzReorderableItemInfo`,
///         `MzReorderTarget`, `MzReorderDrop`, `MzReorderEnd`, `MzIndexRange`.
///       - `MzDragHandle` (and `MzDragHandle.longPress`),
///         `MzOverlayDragHandle`, `MzReorderSemanticActions`.
///       - `MzProxyDecorators`, `MzDragSourceMode`, `MzDropIndicator`
///         subclasses `MzLineDropIndicator`, `MzHighlightDropIndicator`,
///         `MzSectionDropIndicator` (`MzSectionDropArea`).
///   * **Diagnostics**
///       - `MzSliverCounters` — opt-in counts of the paths the lists ran
///         (items built, mounted, reused, parked; layout passes; index
///         copies).
///
/// Header pinning and footer pinning are independently auto-detected
/// from the item kinds. Lists with no pinned items — or with only one
/// kind — pay zero per-frame cost for unused pin features (the renderer
/// gates every related code path on whether it has headers or footers).
///
/// The render object, its element and the reorder internals are not
/// exported; their libraries live under `src/` and mark the members other
/// libraries of this package use `@internal`.
library;

export 'src/data/mz_sliver_child_delegate.dart'
    show
        MzItemExtentBuilder,
        MzItemKindBuilder,
        MzSliverChildBuilderDelegate,
        MzSliverChildDelegate,
        MzSliverChildListDelegate;
export 'src/data/mz_sliver_item_kind.dart' show MzSliverItemKind;
export 'src/debug.dart'
    show
        MzSliverCounters,
        debugAssertAllMzSliverVarsUnset,
        debugMzSliverCounters,
        debugMzSliverMountClock;
export 'src/layout/item_extents.dart' show MzItemLayoutSink;
export 'src/layout/mz_sliver_layout.dart'
    show
        MzGridLayout,
        MzItemExtentSource,
        MzListLayout,
        MzMasonryGridDelegate,
        MzMasonryGridDelegateWithFixedCrossAxisCount,
        MzMasonryGridDelegateWithMaxCrossAxisExtent,
        MzMasonryLayout,
        MzSliverDivider,
        MzSliverLayout,
        MzSliverPaintContext;
export 'src/reorder/config.dart'
    show MzDragSourceMode, MzProxyDecorators, MzReorderConfig, MzReorderMotion;
export 'src/reorder/handle.dart' show MzDragHandle, MzOverlayDragHandle;
export 'src/reorder/reorderable_item.dart' show MzReorderSemanticActions;
export 'src/reorder/types.dart'
    show
        MzDropEdge,
        MzDropIndicator,
        MzHighlightDropIndicator,
        MzIndexRange,
        MzLineDropIndicator,
        MzReorderDragPredicate,
        MzReorderDragSetResolver,
        MzReorderDrop,
        MzReorderDropCallback,
        MzReorderDropPredicate,
        MzReorderEnd,
        MzReorderEndCallback,
        MzReorderMovePredicate,
        MzReorderRangeResolver,
        MzReorderSemanticAnnouncer,
        MzReorderSemanticEvent,
        MzReorderTarget,
        MzSectionDropArea,
        MzSectionDropIndicator,
        MzSectionDropIndicatorResolver;
export 'src/widgets/extent_easing.dart' show MzExtentEasing;
export 'src/widgets/item_focus.dart' show MzSliverFocus, MzTabStopCallback;
export 'src/widgets/mount_pacing.dart' show MzMountPacing;
export 'src/widgets/row_keeper.dart' show MzSliverItemReuse;
export 'src/widgets/section_decoration.dart'
    show
        MzPinRelease,
        MzSectionDecoration,
        MzSectionDecorationResolver,
        MzSectionInfo,
        MzSectionSpacing,
        MzSectionSpacingResolver,
        MzSliverPinning,
        MzSliverSkeleton;
export 'src/widgets/sliver.dart'
    show
        MzReorderableItemInfo,
        MzSliver,
        MzSliverFooter,
        MzSliverGroup,
        MzSliverHeader,
        MzSliverState;
export 'src/widgets/tree_guides.dart'
    show
        MzTreeGlowDirection,
        MzTreeGlowEffect,
        MzTreeGlowEffectBuilder,
        MzTreeGuideDetails,
        MzTreeGuideGlowPredicate,
        MzTreeGuideHighlight,
        MzTreeGuideHoverCallback,
        MzTreeGuidePaintOrder,
        MzTreeGuidePainter,
        MzTreeGuideStyle,
        MzTreeGuideTapCallback,
        MzTreeGuides,
        MzTreeItemInfo,
        MzTreeItemInfoBuilder;
