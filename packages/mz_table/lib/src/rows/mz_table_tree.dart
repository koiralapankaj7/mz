/// @docImport 'package:mz_slivers/mz_slivers.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_style.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table_scope.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzTreeGuides, MzTreeItemInfo;
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/grouping/mz_group_rows.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_details.dart';
import 'package:mz_table/src/rows/mz_row_reordering.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart'
    show MzTableThemeData;
import 'package:mz_table/src/theme/mz_table_tokens.dart'
    show MzTableIcons, MzTableTokens;

const Object _unset = Object();

// ============================================================================
// MzTableTree: the tree column of an MzSliverTable
// ============================================================================

/// Hierarchical metadata describing a data row's position in a tree.
///
/// Returned by [MzTableDelegate.treeAt] to drive per-level indentation,
/// disclosure markers, and optional connector guides in [MzTableTree].
///
/// See also:
///
///  * [MzTableTree], which configures the tree column and expansion callbacks.
///  * [MzTreeGuides], which configures connector lines rendered from this
///    metadata.
@immutable
class MzTreeNode {
  /// Creates an [MzTreeNode] at nesting [depth] with child and expansion
  /// state.
  const MzTreeNode({
    required this.depth,
    required this.hasChildren,
    required this.expanded,
    this.isLastSibling = false,
    this.ancestorLines,
    this.connectsToPrevious = false,
    this.connectsToNext = false,
  });

  /// The zero-based nesting depth of this row, where `0` is a root node.
  final int depth;

  /// Whether this node has child rows and therefore displays a disclosure
  /// toggle marker.
  final bool hasChildren;

  /// Whether this node's child rows are currently expanded.
  final bool expanded;

  /// Whether this node is the last visible sibling under its immediate parent.
  ///
  /// Defaults to `false`. Used by tree connector guides to terminate the
  /// vertical branch line at this row.
  final bool isLastSibling;

  /// Optional vertical trunk continuation flags for ancestor depths
  /// `0 .. depth - 1`.
  ///
  /// Each entry indicates whether a vertical guide rail continues through this
  /// row at the corresponding ancestor depth.
  final List<bool>? ancestorLines;

  /// Whether a vertical thread connector enters from the previous row.
  ///
  /// Defaults to `false`. Used by [MzTreeGuideStyle.thread].
  final bool connectsToPrevious;

  /// Whether a vertical thread connector continues to the next row.
  ///
  /// Defaults to `false`. Used by [MzTreeGuideStyle.thread].
  final bool connectsToNext;

  /// Converts this node into an [MzTreeItemInfo] for guide layout and
  /// painting.
  ///
  /// Any negative [depth] is clamped to `0`.
  MzTreeItemInfo toTreeItemInfo() => MzTreeItemInfo(
    depth: depth < 0 ? 0 : depth,
    hasChildren: hasChildren,
    expanded: expanded,
    isLastSibling: isLastSibling,
    ancestorLines: ancestorLines,
    connectsToPrevious: connectsToPrevious,
    connectsToNext: connectsToNext,
  );

  /// Creates a copy of this node with the given fields replaced.
  ///
  /// Pass `null` explicitly for [ancestorLines] to clear it; omit it to
  /// preserve the existing value.
  MzTreeNode copyWith({
    int? depth,
    bool? hasChildren,
    bool? expanded,
    bool? isLastSibling,
    Object? ancestorLines = _unset,
    bool? connectsToPrevious,
    bool? connectsToNext,
  }) => MzTreeNode(
    depth: depth ?? this.depth,
    hasChildren: hasChildren ?? this.hasChildren,
    expanded: expanded ?? this.expanded,
    isLastSibling: isLastSibling ?? this.isLastSibling,
    ancestorLines: identical(ancestorLines, _unset)
        ? this.ancestorLines
        : ancestorLines as List<bool>?,
    connectsToPrevious: connectsToPrevious ?? this.connectsToPrevious,
    connectsToNext: connectsToNext ?? this.connectsToNext,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTreeNode &&
          other.depth == depth &&
          other.hasChildren == hasChildren &&
          other.expanded == expanded &&
          other.isLastSibling == isLastSibling &&
          other.connectsToPrevious == connectsToPrevious &&
          other.connectsToNext == connectsToNext &&
          listEquals(other.ancestorLines, ancestorLines);

  @override
  int get hashCode => Object.hash(
    depth,
    hasChildren,
    expanded,
    isLastSibling,
    connectsToPrevious,
    connectsToNext,
    ancestorLines == null ? null : Object.hashAll(ancestorLines!),
  );

  @override
  String toString() =>
      'MzTreeNode(depth: $depth${hasChildren ? ', '
                '${expanded ? 'expanded' : 'collapsed'}' : ''})';
}

/// Configuration for a hierarchical tree column in an [MzTable] or
/// [MzSliverTable].
///
/// Reads each row's [MzTreeNode] from [MzTableDelegate.treeAt] and renders
/// per-level indentation plus an expand or collapse disclosure marker for rows
/// with children in [column] (or the first data column when `null`).
///
/// Tapping the disclosure marker, pressing Left or Right, or running a screen
/// reader expand or collapse action calls [onExpansionChanged] with an
/// [MzExpansionChange] carrying the row's key from [MzTableDelegate.rowKey]
/// (or its delegate index when unkeyed). The application owns the flattened
/// visible rows and updates them on expansion changes; the table never hides
/// rows itself.
///
/// ```dart
/// MzTable.builder(
///   rowCount: visibleNodes.length,
///   rowKey: (index) => visibleNodes[index].id,
///   treeAt: (index) => visibleNodes[index].treeNode,
///   columns: columns,
///   tree: MzTableTree(
///     column: 'name',
///     onExpansionChanged: (change) =>
///         setState(() => openIds = change.applyTo(openIds)),
///   ),
/// );
/// ```
///
/// See also:
///
///  * [MzTreeNode], the per-row tree metadata returned by
///    [MzTableDelegate.treeAt].
///  * [MzExpansionChange], the event payload reported to [onExpansionChanged].
///  * [MzTreeGuides], which configures vertical and horizontal connector
///    guides inside the tree column.
@immutable
class MzTableTree with Diagnosticable {
  /// Creates an [MzTableTree] configuration for rendering hierarchical rows.
  const MzTableTree({
    this.column,
    this.indent = kMzTreeIndent,
    this.onExpansionChanged,
    this.guides,
  });

  /// The identifier of the column that renders tree indentation and disclosure
  /// markers.
  ///
  /// When `null`, the first data column (excluding checkbox, row-number, and
  /// drag-handle columns) displays the tree.
  final Object? column;

  /// The horizontal indentation per nesting level in logical pixels.
  ///
  /// Defaults to `16.0`. Overridden by [MzTreeGuides.indent] when [guides] (or
  /// [MzTableToggleThemeData.guides]) specifies a positive finite indent, or
  /// by [MzTableToggleThemeData.indent] when [indent] is left at its default.
  final double indent;

  /// Callback called when the user expands or collapses a tree branch.
  ///
  /// Triggered by tapping the disclosure marker, pressing Left or Right, or
  /// running a screen reader expand or collapse action. Never called for
  /// programmatic tree updates. When `null`, markers render without toggling.
  /// Not compared by [operator ==].
  final ValueChanged<MzExpansionChange>? onExpansionChanged;

  /// Optional paint-only tree connector guide configuration rendered inside
  /// the tree column's clipped cell bounds.
  ///
  /// Defaults to `null`, falling back to [MzTableToggleThemeData.guides] from
  /// the active [MzTableThemeData] when set.
  final MzTreeGuides? guides;

  @override
  bool operator ==(Object other) =>
      other is MzTableTree &&
      other.column == column &&
      other.indent == indent &&
      other.guides == guides;

  @override
  int get hashCode => Object.hash(column, indent, guides);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('column', column, defaultValue: null))
      ..add(DoubleProperty('indent', indent, defaultValue: kMzTreeIndent))
      ..add(
        ObjectFlagProperty<Function>.has(
          'onExpansionChanged',
          onExpansionChanged,
        ),
      )
      ..add(
        DiagnosticsProperty<MzTreeGuides>('guides', guides, defaultValue: null),
      );
  }
}

/// Resolves the canonical per-depth indent step shared by tree disclosure
/// leads, fit-column measurement, guide painting, and guide hit-testing so
/// chevrons, text, and connector rails stay aligned.
@internal
double mzResolvedTreeIndent(MzTableTree tree, MzTableThemeData theme) {
  final guideIndent = tree.guides?.indent ?? theme.toggleTheme.guides?.indent;
  if (guideIndent != null && guideIndent.isFinite && guideIndent > 0) {
    return guideIndent;
  }
  if (tree.indent != kMzTreeIndent && tree.indent.isFinite && tree.indent > 0) {
    return tree.indent;
  }
  final themeIndent = theme.toggleTheme.indent;
  if (themeIndent != null && themeIndent.isFinite && themeIndent > 0) {
    return themeIndent;
  }
  return tree.indent.isFinite && tree.indent > 0 ? tree.indent : kMzTreeIndent;
}

/// Screen-only hover target state for tree guide rails shared through
/// [MzTableScope].
@internal
final class MzTreeGuideHoverState extends ChangeNotifier {
  int? _index;
  int? _level;

  /// The precomputed inclusive `(startIndex, endIndex)` branch span for the
  /// currently hovered target, updated on hover changes by [MzSliverTable].
  (int, int)? span;

  /// The delegate index of the currently hovered row, or `null`.
  int? get index => _index;

  /// The depth level of the currently hovered guide rail, or `null`.
  int? get level => _level;

  /// Updates the hovered `(nextIndex, nextLevel)` target and notifies
  /// listeners only when the target changes.
  ///
  /// Returns `true` if the target changed and `false` otherwise.
  bool setHover(int? nextIndex, int? nextLevel) {
    if (_index == nextIndex && _level == nextLevel) return false;
    _index = nextIndex;
    _level = nextLevel;
    if (nextIndex == null) span = null;
    notifyListeners();
    return true;
  }
}

/// State mixin implementing tree branch disclosure and row detail expansion
/// for [MzSliverTable.tree] and [MzSliverTable.rowDetails].
@internal
mixin MzRowExpansion on State<MzSliverTable>, MzGroupRowBuilder {
  /// Returns whether the data row at [index] is enabled according to
  /// [MzRowStyle.enabled].
  @protected
  bool rowEnabledAt(int index);

  /// The active [FocusNode] for the table.
  @protected
  FocusNode get rowFocusNode;

  // First data column by declared pin order (leading, leadingScrollArea, body,
  // trailingScrollArea, trailing), skipping checkbox, row-number, and handle
  // columns.
  Object? get _firstDataColumn {
    final checkbox = widget.selection?.checkboxColumn?.id;
    // The edges in the order they show: leading, its scroll area, the
    // body, the trailing scroll area, trailing.
    int edge(MzColumnPin pin) => switch (pin) {
      MzColumnPin.leading => 0,
      MzColumnPin.leadingScrollArea => 1,
      _ when pin.isBodyLaid => 2,
      MzColumnPin.trailingScrollArea => 3,
      _ => 4,
    };
    MzColumn? first;
    for (final column in columnPlan.leaves) {
      if (column.id == checkbox ||
          column.rowNumberStart != null ||
          column.id == MzRowReordering.handleColumnId) {
        continue;
      }
      if (first == null || edge(column.pin) < edge(first.pin)) first = column;
    }
    return first?.id;
  }

  /// Returns whether the data row at [index] (identified by [key], or [index]
  /// when [key] is `null`) currently shows its detail area.
  bool detailOpen(int index, Object? key) =>
      widget.rowDetails?.expanded.contains(key ?? index) ?? false;

  double _treeLead(MzTreeNode node, MzTableTree tree) =>
      math.max(0, node.depth) * mzResolvedTreeIndent(tree, theme);

  /// Returns the [MzRowDisclosure] for the data row at [index], preferring
  /// tree disclosure over row-details disclosure, or `null` when neither
  /// applies.
  MzRowDisclosure? disclosureAt(BuildContext context, int index, Object? key) {
    MzTableIcons icons() => MzTableTokens.of(context).icons;
    if (widget.tree case final tree?) {
      if (widget.delegate.treeAt(index) case final node?) {
        final expanded = node.hasChildren ? node.expanded : null;
        return MzRowDisclosure(
          column: tree.column ?? _firstDataColumn,
          lead: _treeLead(node, tree),
          expanded: expanded,
          icon: expanded == null
              ? null
              : expanded
              ? icons().collapse
              : icons().expand,
        );
      }
    }
    final details = widget.rowDetails;
    // A disabled row shows no detail marker.
    if (details == null ||
        details.onExpansionChanged == null ||
        !rowEnabledAt(index)) {
      return null;
    }
    final open = detailOpen(index, key);
    return MzRowDisclosure(
      column: details.toggleColumn ?? _firstDataColumn,
      expanded: open,
      icon: open ? icons().collapse : icons().expand,
    );
  }

  /// Returns the leading logical pixel width reserved for disclosure indent
  /// and marker in [column] for row [index], used during fit-column
  /// measurement.
  double disclosureRoom(int index, Object column) {
    final marker = (theme.toggleTheme.iconSize ?? 16) + kMzToggleGap;
    if (widget.tree case final tree?) {
      if (widget.delegate.treeAt(index) case final node?) {
        if ((tree.column ?? _firstDataColumn) != column) return 0;
        return _treeLead(node, tree) + (node.hasChildren ? marker : 0);
      }
    }
    final details = widget.rowDetails;
    return details?.onExpansionChanged != null &&
            rowEnabledAt(index) &&
            (details!.toggleColumn ?? _firstDataColumn) == column
        ? marker
        : 0;
  }

  /// Returns the toggle callback for the data row at [index], or `null` when
  /// the row cannot expand or collapse.
  VoidCallback? toggleAt(int index, Object? key) {
    if (widget.tree case final tree?) {
      if (widget.delegate.treeAt(index) case final node?) {
        final changed = tree.onExpansionChanged;
        return changed == null || !node.hasChildren
            ? null
            : () => changed(
                MzExpansionChange(key ?? index, expanded: !node.expanded),
              );
      }
    }
    final changed = widget.rowDetails?.onExpansionChanged;
    if (changed == null || !rowEnabledAt(index)) return null;
    return () => changed(
      MzExpansionChange(key ?? index, expanded: !detailOpen(index, key)),
    );
  }

  /// Evaluates or executes a keyboard fold or unfold on row [index] in
  /// [column], returning whether the key changed or would change expansion
  /// state.
  ///
  /// Performs the toggle only when [run] is `true`.
  bool fold(
    int index,
    Object column, {
    required bool? expand,
    required bool run,
  }) {
    final delegate = widget.delegate;
    final kind = delegate.rowKindAt(index);
    if (kind.isGroup) {
      final group = delegate.groupAt(index);
      if (widget.grouping?.onExpansionChanged == null ||
          group == null ||
          (expand != null && expand != group.collapsed)) {
        return false;
      }
      if (run) toggleGroup(index);
      return true;
    }
    if (!kind.isRow || expand == null) return false;
    final key = delegate.rowKey(index);
    final cells = widget.navigation?.focusMode != MzCellFocusMode.row;
    final disclosure = disclosureAt(context, index, key);
    final toggle = toggleAt(index, key);
    if (disclosure == null ||
        toggle == null ||
        disclosure.expanded == null ||
        disclosure.expanded == expand ||
        (cells && disclosure.column != column)) {
      return false;
    }
    if (run) toggle();
    return true;
  }

  /// Moves focus into the open detail area of row [index] when [run] is `true`
  /// and returns whether the detail area contains any focusable controls.
  ///
  /// Focuses the last control when [last] is `true`, or the first control
  /// otherwise.
  bool enterDetail(int index, {required bool last, required bool run}) {
    if (!detailOpen(index, widget.delegate.rowKey(index))) return false;
    final nodes = mzDetailAreaNodes(rowFocusNode, index);
    if (nodes.isEmpty) return false;
    if (run) (last ? nodes.last : nodes.first).requestFocus();
    return true;
  }
}
