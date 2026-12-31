/// A lightweight, 120 FPS virtualized 2D org chart and hierarchy renderer for
/// Flutter.
///
/// Built purely on `package:flutter/widgets.dart` with zero Material/Cupertino
/// coupling and direct domain objects (`T`) without node/edge wrapper
/// boilerplate.
///
/// ## Public Surface
///
/// * **Widget & Controls:** [MzHierarchyView], [MzHierarchyViewState],
///   [MzHierarchyController], and [MzHierarchyExpandToggle].
/// * **Data & Style:** [MzHierarchyNodeInfo], [MzHierarchyStyle],
///   [MzHierarchyEdgeStyle], and extractor/intent callback typedefs.
/// * **Pure-Dart Layout Engine:** [MzHierarchyLayoutEngine],
///   [MzHierarchyLayoutConfig], [MzHierarchyLayoutResult],
///   [MzHierarchyLayoutNode], [MzHierarchyEdge], [MzHierarchyEdgeKind],
///   [MzHierarchyBounds], and [MzHierarchyOrientation].
/// * **Accessibility & QA Semantics:** [MzHierarchySemantics],
///   [MzHierarchySemanticsResolver], and [MzHierarchySemanticsTarget]
///   ([MzHierarchyViewportTarget], [MzHierarchyNodeTarget],
///   [MzHierarchyToggleTarget]).
///
/// @docImport 'src/controller.dart';
/// @docImport 'src/hierarchy_view.dart';
/// @docImport 'src/layout_engine.dart';
/// @docImport 'src/semantics.dart';
/// @docImport 'src/types.dart';
library;

export 'package:mz_slivers/mz_slivers.dart'
    show MzSemanticsResolver, mzMergeSemanticsProperties;

export 'src/controller.dart' show MzHierarchyController;
export 'src/hierarchy_view.dart' show MzHierarchyView, MzHierarchyViewState;
export 'src/layout_engine.dart'
    show
        MzHierarchyBounds,
        MzHierarchyEdge,
        MzHierarchyEdgeKind,
        MzHierarchyLayoutConfig,
        MzHierarchyLayoutEngine,
        MzHierarchyLayoutNode,
        MzHierarchyLayoutResult,
        MzHierarchyOrientation;
export 'src/semantics.dart'
    show
        MzHierarchyExpandToggle,
        MzHierarchyNodeTarget,
        MzHierarchySemantics,
        MzHierarchySemanticsResolver,
        MzHierarchySemanticsTarget,
        MzHierarchyToggleTarget,
        MzHierarchyViewportTarget;
export 'src/types.dart'
    show
        MzHierarchyCanReparentPredicate,
        MzHierarchyEdgeStyle,
        MzHierarchyKeyExtractor,
        MzHierarchyLodColorBuilder,
        MzHierarchyNodeBuilder,
        MzHierarchyNodeCallback,
        MzHierarchyNodeInfo,
        MzHierarchyNodePredicate,
        MzHierarchyNodeSizeBuilder,
        MzHierarchyParentKeyExtractor,
        MzHierarchyReparentCallback,
        MzHierarchySecondaryParentsExtractor,
        MzHierarchySemanticLabelBuilder,
        MzHierarchyStyle,
        MzHierarchyToggleExpandCallback;
