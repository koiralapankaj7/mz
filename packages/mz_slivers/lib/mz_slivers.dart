/// One lazy sliver for lists, grids, and masonry with nested pinned headers
/// and footers, drag reorder, and scroll anchoring.
///
/// Provides a virtualized sliver supporting multi-level pinned headers and
/// footers per section, list, grid, masonry, and custom layouts, pin-aware
/// scroll-to-reveal, painted section cards, paint-only tree guides, and an
/// opt-in drag-and-drop reorder pipeline.
///
/// ## Public Surface
///
/// * **Data:** [MzSliverChildDelegate] ([MzSliverChildBuilderDelegate],
///   [MzSliverChildListDelegate]), [MzSliverItemKind], [MzSliverItemRuns],
///   [MzSliverHeader], [MzSliverFooter], and [MzSliverGroup].
/// * **Layout:** [MzSliverLayout] ([MzListLayout], [MzGridLayout],
///   [MzMasonryLayout]), [MzMasonryGridDelegate]
///   ([MzMasonryGridDelegateWithFixedCrossAxisCount],
///   [MzMasonryGridDelegateWithMaxCrossAxisExtent]), [MzItemExtentSource],
///   [MzItemLayoutSink], [MzSliverPaintContext], and [MzSliverDivider].
/// * **Widget & Features:** [MzSliver], [MzSliverState], [MzSliverPinning],
///   [MzPinRelease], [MzSliverFocus], [MzTabStopCallback],
///   [MzDismissIntent], [MzSectionDecoration], [MzSectionSpacing],
///   [MzSectionInfo],
///   [MzSliverSkeleton], [MzSliverItemReuse], [MzExtentEasing],
///   [MzMountPacing], [MzTreeGuides], [MzSemanticsResolver],
///   [MzSemanticsAnnotation], [MzSliverSemanticsAnnotation],
///   [MzLazySemanticsMixin], [MzSliverSemantics],
///   [MzSliverSemanticsResolver], and [MzSliverSemanticTarget]
///   ([MzSliverViewTarget], [MzSliverDragHandleTarget]).
/// * **Reorder:** [MzReorderConfig], [MzReorderMotion],
///   [MzReorderableItemInfo], [MzItemPickup], [MzReorderTarget],
///   [MzReorderDrop], [MzReorderEnd], [MzIndexRange], [MzDragHandle],
///   [MzOverlayDragHandle], [MzEscapeHandler], [MzReorderSemanticActions],
///   [MzProxyDecorators],
///   [MzDragSourceMode], and [MzDropIndicator] ([MzLineDropIndicator],
///   [MzHighlightDropIndicator], [MzSectionDropIndicator],
///   [MzSectionDropArea]).
/// * **Diagnostics:** [MzSliverCounters], [debugMzSliverCounters],
///   [debugMzSliverMountClock], and [debugAssertAllMzSliverVarsUnset].
///
/// Header pinning and footer pinning are independently auto-detected from item
/// kinds so slivers without pinned headers or footers pay zero per-frame cost
/// for unused pinning paths.
///
/// @docImport 'src/data/mz_sliver_child_delegate.dart';
/// @docImport 'src/data/mz_sliver_index.dart';
/// @docImport 'src/data/mz_sliver_item_kind.dart';
/// @docImport 'src/debug.dart';
/// @docImport 'src/layout/item_extents.dart';
/// @docImport 'src/layout/mz_sliver_layout.dart';
/// @docImport 'src/reorder/config.dart';
/// @docImport 'src/reorder/escape_handler.dart';
/// @docImport 'src/reorder/handle.dart';
/// @docImport 'src/reorder/reorderable_item.dart';
/// @docImport 'src/reorder/types.dart';
/// @docImport 'src/widgets/dismiss_intent.dart';
/// @docImport 'src/widgets/extent_easing.dart';
/// @docImport 'src/widgets/item_focus.dart';
/// @docImport 'src/widgets/mount_pacing.dart';
/// @docImport 'src/widgets/mz_semantics.dart';
/// @docImport 'src/widgets/row_keeper.dart';
/// @docImport 'src/widgets/section_decoration.dart';
/// @docImport 'src/widgets/sliver.dart';
/// @docImport 'src/widgets/sliver_semantics.dart';
/// @docImport 'src/widgets/tree_guides.dart';
library;

export 'src/data/mz_sliver_child_delegate.dart'
    show
        MzItemExtentBuilder,
        MzItemKindBuilder,
        MzSliverChildBuilderDelegate,
        MzSliverChildDelegate,
        MzSliverChildListDelegate;
export 'src/data/mz_sliver_index.dart' show MzItemRunAdder, MzSliverItemRuns;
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
export 'src/reorder/escape_handler.dart' show MzEscapeHandler;
export 'src/reorder/handle.dart' show MzDragHandle, MzOverlayDragHandle;
export 'src/reorder/reorderable_item.dart' show MzReorderSemanticActions;
export 'src/reorder/types.dart'
    show
        MzDropEdge,
        MzDropIndicator,
        MzHighlightDropIndicator,
        MzIndexRange,
        MzItemPickup,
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
export 'src/widgets/dismiss_intent.dart' show MzDismissIntent;
export 'src/widgets/extent_easing.dart' show MzExtentEasing;
export 'src/widgets/item_focus.dart' show MzSliverFocus, MzTabStopCallback;
export 'src/widgets/menu_focus.dart' show MzMenuFocus;
export 'src/widgets/mount_pacing.dart' show MzMountPacing;
export 'src/widgets/mz_semantics.dart'
    show
        MzLazySemanticsMixin,
        MzSemanticsAnnotation,
        MzSemanticsResolver,
        MzSliverSemanticsAnnotation,
        RenderMzSemanticsAnnotation,
        RenderMzSliverSemanticsAnnotation,
        mzApplySemanticsProperties,
        mzMergeSemanticsProperties;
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
export 'src/widgets/sliver_semantics.dart'
    show
        MzSliverDragHandleTarget,
        MzSliverSemanticTarget,
        MzSliverSemantics,
        MzSliverSemanticsResolver,
        MzSliverViewTarget;
export 'src/widgets/tree_guide_row_painter.dart' show MzTreeGuideRowPainter;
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
