/// Shared value types, styling, and callback typedefs for `mz_hierarchy`.
///
/// @docImport 'hierarchy_view.dart';
/// @docImport 'semantics.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Visual geometry used when painting primary hierarchy connector edges.
enum MzHierarchyEdgeStyle {
  /// Crisp 90-degree orthogonal connectors.
  orthogonal,

  /// Orthogonal connectors with rounded quadratic corner fillets.
  rounded,

  /// Smooth cubic Bezier curves between parent and child ports.
  bezier,
}

/// Extracts a unique string key from a domain item [T].
typedef MzHierarchyKeyExtractor<T> = String Function(T item);

/// Extracts an optional parent key from a domain item [T].
///
/// Return `null` for root items. Unknown parent keys are promoted to roots.
typedef MzHierarchyParentKeyExtractor<T> = String? Function(T item);

/// Builds the card widget for a single visible domain item [T].
typedef MzHierarchyNodeBuilder<T> = Widget Function(
  BuildContext context,
  T item,
  MzHierarchyNodeInfo info,
);

/// Predicate evaluated on a domain item [T] (for example, assistant detection).
typedef MzHierarchyNodePredicate<T> = bool Function(T item);

/// Returns secondary / matrix parent keys for dashed cross-hierarchy edges.
typedef MzHierarchySecondaryParentsExtractor<T> = Iterable<String> Function(
  T item,
);

/// Returns a custom world-space [Size] for a domain item [T].
typedef MzHierarchyNodeSizeBuilder<T> = Size Function(T item);

/// Returns an optional fill color for a node when rendered in low-zoom LOD
/// canvas mode.
typedef MzHierarchyLodColorBuilder<T> = Color? Function(
  T item,
  MzHierarchyNodeInfo info,
);

/// Returns an optional accessibility label for a node card.
typedef MzHierarchySemanticLabelBuilder<T> = String Function(
  T item,
  MzHierarchyNodeInfo info,
);

/// Callback invoked when a user interacts with a node card.
typedef MzHierarchyNodeCallback<T> = void Function(
  T item,
  MzHierarchyNodeInfo info,
);

/// Callback invoked when a node's expand/collapse state is toggled.
typedef MzHierarchyToggleExpandCallback =
    // Positional bool keeps `(key, expanded)` ergonomic for callers.
    // ignore: avoid_positional_boolean_parameters
    void Function(String key, bool expanded);

/// Callback invoked when a dragged node is dropped onto a new parent target.
///
/// A `null` [newParentKey] indicates dropping onto empty canvas to promote the
/// dragged node to a root.
typedef MzHierarchyReparentCallback = void Function(
  String draggedKey,
  String? newParentKey,
);

/// Predicate deciding whether [draggedKey] may be reparented under
/// [newParentKey].
typedef MzHierarchyCanReparentPredicate = bool Function(
  String draggedKey,
  String? newParentKey,
);

/// Immutable layout and interaction metadata passed to
/// [MzHierarchyView.nodeBuilder].
@immutable
final class MzHierarchyNodeInfo {
  /// Creates metadata describing a visible node in [MzHierarchyView].
  const MzHierarchyNodeInfo({
    required this.key,
    required this.parentKey,
    required this.depth,
    required this.childCount,
    required this.descendantCount,
    required this.isExpanded,
    required this.isSelected,
    required this.isFocused,
    required this.isAssistant,
    required this.isDropTarget,
    required this.size,
    this.onToggleExpand,
  });

  /// Stable key of this node returned by `keyOf`.
  final String key;

  /// Resolved parent key in the normalized tree, or `null` for a root node.
  final String? parentKey;

  /// Zero-based depth from the root level.
  final int depth;

  /// Total direct child count in the full dataset (including hidden collapsed
  /// children).
  final int childCount;

  /// Total descendant count in the full dataset.
  final int descendantCount;

  /// Whether this node is currently expanded.
  final bool isExpanded;

  /// Whether this node's key is present in [MzHierarchyView.selectedKeys].
  final bool isSelected;

  /// Whether this node currently holds keyboard focus.
  final bool isFocused;

  /// Whether this node was classified as an assistant / staff report.
  final bool isAssistant;

  /// Whether this node is currently highlighted as an active reparent drop
  /// target during a drag gesture.
  final bool isDropTarget;

  /// Allocated world-space size of this node.
  final Size size;

  /// Convenience callback that toggles this node's expand/collapse state, or
  /// `null` when [hasChildren] is `false`.
  ///
  /// Pass this to [MzHierarchyExpandToggle] or invoke it from a custom button.
  final VoidCallback? onToggleExpand;

  /// Whether this node has at least one child in the dataset.
  bool get hasChildren => childCount > 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzHierarchyNodeInfo &&
          other.key == key &&
          other.parentKey == parentKey &&
          other.depth == depth &&
          other.childCount == childCount &&
          other.descendantCount == descendantCount &&
          other.isExpanded == isExpanded &&
          other.isSelected == isSelected &&
          other.isFocused == isFocused &&
          other.isAssistant == isAssistant &&
          other.isDropTarget == isDropTarget &&
          other.size == size);

  @override
  int get hashCode => Object.hash(
    key,
    parentKey,
    depth,
    childCount,
    descendantCount,
    isExpanded,
    isSelected,
    isFocused,
    isAssistant,
    isDropTarget,
    size,
  );

  @override
  String toString() =>
      'MzHierarchyNodeInfo(key: $key, depth: $depth, childCount: $childCount, '
      'isExpanded: $isExpanded, isSelected: $isSelected, '
      'isFocused: $isFocused)';
}

/// Visual configuration for connectors, low-zoom LOD nodes, and drop target
/// highlights in [MzHierarchyView].
@immutable
final class MzHierarchyStyle with Diagnosticable {
  /// Creates an [MzHierarchyStyle].
  const MzHierarchyStyle({
    this.edgeStyle = MzHierarchyEdgeStyle.rounded,
    this.edgeColor = const Color(0xFF94A3B8),
    this.edgeStrokeWidth = 1.5,
    this.edgeCornerRadius = 10.0,
    this.secondaryEdgeColor = const Color(0xFF64748B),
    this.secondaryEdgeStrokeWidth = 1.25,
    this.secondaryEdgeDashPattern = const <double>[6, 4],
    this.lodNodeColor = const Color(0xFFCBD5E1),
    this.lodSelectedNodeColor = const Color(0xFF3B82F6),
    this.lodFocusedNodeColor = const Color(0xFF1D4ED8),
    this.lodAssistantNodeColor = const Color(0xFFE2E8F0),
    this.lodCornerRadius = 6.0,
    this.dropTargetColor = const Color(0xFF2563EB),
    this.dropTargetStrokeWidth = 2.5,
    this.backgroundColor,
  }) : assert(edgeStrokeWidth >= 0, 'edgeStrokeWidth must be non-negative'),
       assert(edgeCornerRadius >= 0, 'edgeCornerRadius must be non-negative'),
       assert(
         secondaryEdgeStrokeWidth >= 0,
         'secondaryEdgeStrokeWidth must be non-negative',
       ),
       assert(lodCornerRadius >= 0, 'lodCornerRadius must be non-negative'),
       assert(
         dropTargetStrokeWidth >= 0,
         'dropTargetStrokeWidth must be non-negative',
       );

  static const Object _sentinel = Object();

  /// Connector line geometry for primary hierarchy edges.
  final MzHierarchyEdgeStyle edgeStyle;

  /// Stroke color for primary, assistant, and compact-spine connectors.
  final Color edgeColor;

  /// Stroke width in world logical pixels for primary connectors.
  final double edgeStrokeWidth;

  /// Corner fillet radius used when [edgeStyle] is
  /// [MzHierarchyEdgeStyle.rounded].
  final double edgeCornerRadius;

  /// Stroke color for dashed secondary / matrix connectors.
  final Color secondaryEdgeColor;

  /// Stroke width in world logical pixels for secondary / matrix connectors.
  final double secondaryEdgeStrokeWidth;

  /// Alternating `[dash, gap]` lengths in world logical pixels for secondary
  /// connectors.
  ///
  /// The ends of a dash are round, so a dash shorter than a pixel is a dot.
  /// Where dash and gap together are shorter than a pixel on screen, the
  /// connector is a line without gaps, as pale as the gaps make it.
  final List<double> secondaryEdgeDashPattern;

  /// Default fill color for nodes painted in low-zoom LOD mode.
  final Color lodNodeColor;

  /// Fill color for selected nodes painted in low-zoom LOD mode.
  final Color lodSelectedNodeColor;

  /// Border / accent color for the focused node in low-zoom LOD mode.
  final Color lodFocusedNodeColor;

  /// Fill color for assistant nodes painted in low-zoom LOD mode.
  final Color lodAssistantNodeColor;

  /// Corner radius for low-zoom LOD node rectangles.
  final double lodCornerRadius;

  /// Highlight color drawn around the active reparent drop target node.
  final Color dropTargetColor;

  /// Stroke width of the reparent drop target highlight ring.
  final double dropTargetStrokeWidth;

  /// Optional canvas background fill color painted behind connectors and nodes.
  final Color? backgroundColor;

  /// Returns a copy with the given fields replaced.
  ///
  /// Nullable fields (such as [backgroundColor]) use a sentinel default so
  /// passing `backgroundColor: null` explicitly clears the field to `null`.
  MzHierarchyStyle copyWith({
    MzHierarchyEdgeStyle? edgeStyle,
    Color? edgeColor,
    double? edgeStrokeWidth,
    double? edgeCornerRadius,
    Color? secondaryEdgeColor,
    double? secondaryEdgeStrokeWidth,
    List<double>? secondaryEdgeDashPattern,
    Color? lodNodeColor,
    Color? lodSelectedNodeColor,
    Color? lodFocusedNodeColor,
    Color? lodAssistantNodeColor,
    double? lodCornerRadius,
    Color? dropTargetColor,
    double? dropTargetStrokeWidth,
    Object? backgroundColor = _sentinel,
  }) => MzHierarchyStyle(
    edgeStyle: edgeStyle ?? this.edgeStyle,
    edgeColor: edgeColor ?? this.edgeColor,
    edgeStrokeWidth: edgeStrokeWidth ?? this.edgeStrokeWidth,
    edgeCornerRadius: edgeCornerRadius ?? this.edgeCornerRadius,
    secondaryEdgeColor: secondaryEdgeColor ?? this.secondaryEdgeColor,
    secondaryEdgeStrokeWidth:
        secondaryEdgeStrokeWidth ?? this.secondaryEdgeStrokeWidth,
    secondaryEdgeDashPattern:
        secondaryEdgeDashPattern ?? this.secondaryEdgeDashPattern,
    lodNodeColor: lodNodeColor ?? this.lodNodeColor,
    lodSelectedNodeColor: lodSelectedNodeColor ?? this.lodSelectedNodeColor,
    lodFocusedNodeColor: lodFocusedNodeColor ?? this.lodFocusedNodeColor,
    lodAssistantNodeColor: lodAssistantNodeColor ?? this.lodAssistantNodeColor,
    lodCornerRadius: lodCornerRadius ?? this.lodCornerRadius,
    dropTargetColor: dropTargetColor ?? this.dropTargetColor,
    dropTargetStrokeWidth: dropTargetStrokeWidth ?? this.dropTargetStrokeWidth,
    backgroundColor: identical(backgroundColor, _sentinel)
        ? this.backgroundColor
        : backgroundColor as Color?,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzHierarchyStyle &&
          other.edgeStyle == edgeStyle &&
          other.edgeColor == edgeColor &&
          other.edgeStrokeWidth == edgeStrokeWidth &&
          other.edgeCornerRadius == edgeCornerRadius &&
          other.secondaryEdgeColor == secondaryEdgeColor &&
          other.secondaryEdgeStrokeWidth == secondaryEdgeStrokeWidth &&
          listEquals(
            other.secondaryEdgeDashPattern,
            secondaryEdgeDashPattern,
          ) &&
          other.lodNodeColor == lodNodeColor &&
          other.lodSelectedNodeColor == lodSelectedNodeColor &&
          other.lodFocusedNodeColor == lodFocusedNodeColor &&
          other.lodAssistantNodeColor == lodAssistantNodeColor &&
          other.lodCornerRadius == lodCornerRadius &&
          other.dropTargetColor == dropTargetColor &&
          other.dropTargetStrokeWidth == dropTargetStrokeWidth &&
          other.backgroundColor == backgroundColor);

  @override
  int get hashCode => Object.hash(
    edgeStyle,
    edgeColor,
    edgeStrokeWidth,
    edgeCornerRadius,
    secondaryEdgeColor,
    secondaryEdgeStrokeWidth,
    Object.hashAll(secondaryEdgeDashPattern),
    lodNodeColor,
    lodSelectedNodeColor,
    lodFocusedNodeColor,
    lodAssistantNodeColor,
    lodCornerRadius,
    dropTargetColor,
    dropTargetStrokeWidth,
    backgroundColor,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(EnumProperty<MzHierarchyEdgeStyle>('edgeStyle', edgeStyle))
      ..add(ColorProperty('edgeColor', edgeColor))
      ..add(DoubleProperty('edgeStrokeWidth', edgeStrokeWidth))
      ..add(DoubleProperty('edgeCornerRadius', edgeCornerRadius))
      ..add(ColorProperty('secondaryEdgeColor', secondaryEdgeColor))
      ..add(
        DoubleProperty('secondaryEdgeStrokeWidth', secondaryEdgeStrokeWidth),
      )
      ..add(
        IterableProperty<double>(
          'secondaryEdgeDashPattern',
          secondaryEdgeDashPattern,
        ),
      )
      ..add(ColorProperty('lodNodeColor', lodNodeColor))
      ..add(ColorProperty('lodSelectedNodeColor', lodSelectedNodeColor))
      ..add(ColorProperty('lodFocusedNodeColor', lodFocusedNodeColor))
      ..add(ColorProperty('lodAssistantNodeColor', lodAssistantNodeColor))
      ..add(DoubleProperty('lodCornerRadius', lodCornerRadius))
      ..add(ColorProperty('dropTargetColor', dropTargetColor))
      ..add(DoubleProperty('dropTargetStrokeWidth', dropTargetStrokeWidth))
      ..add(
        ColorProperty('backgroundColor', backgroundColor, defaultValue: null),
      );
  }
}
