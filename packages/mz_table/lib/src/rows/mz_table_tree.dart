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

// ============================================================================
// MzTableTree: the tree column of an MzSliverTable
// ============================================================================

/// A row's place in a tree ([MzTableDelegate.treeAt]): its depth, whether
/// it has children and whether they show, plus optional sibling/ancestor
/// continuation hints for painting tree connector guides.
@immutable
class MzTreeNode {
  /// The place of a row at [depth].
  const MzTreeNode({
    required this.depth,
    required this.hasChildren,
    required this.expanded,
    this.isLastSibling = false,
    this.ancestorLines,
    this.connectsToPrevious = false,
    this.connectsToNext = false,
  });

  /// Nesting level, 0 for roots.
  final int depth;

  /// Whether the node has children (shows an expand marker).
  final bool hasChildren;

  /// Whether its children are shown.
  final bool expanded;

  /// Whether this node is the last visible sibling under its immediate parent.
  final bool isLastSibling;

  /// Optional vertical trunk continuation flags for ancestor depths
  /// `0 .. depth - 1`.
  final List<bool>? ancestorLines;

  /// Whether a vertical thread connector enters from the previous row
  /// (used by `MzTreeGuideStyle.thread`).
  final bool connectsToPrevious;

  /// Whether a vertical thread connector continues to the next row
  /// (used by `MzTreeGuideStyle.thread`).
  final bool connectsToNext;

  /// Converts this node metadata into a sliver [MzTreeItemInfo] for guide
  /// layout and painting.
  MzTreeItemInfo toTreeItemInfo() => MzTreeItemInfo(
    depth: depth < 0 ? 0 : depth,
    hasChildren: hasChildren,
    expanded: expanded,
    isLastSibling: isLastSibling,
    ancestorLines: ancestorLines,
    connectsToPrevious: connectsToPrevious,
    connectsToNext: connectsToNext,
  );

  /// Returns a copy of this node with the given fields replaced.
  MzTreeNode copyWith({
    int? depth,
    bool? hasChildren,
    bool? expanded,
    bool? isLastSibling,
    List<bool>? ancestorLines,
    bool? connectsToPrevious,
    bool? connectsToNext,
  }) => MzTreeNode(
    depth: depth ?? this.depth,
    hasChildren: hasChildren ?? this.hasChildren,
    expanded: expanded ?? this.expanded,
    isLastSibling: isLastSibling ?? this.isLastSibling,
    ancestorLines: ancestorLines ?? this.ancestorLines,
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

/// The tree column of an [MzSliverTable] or `MzTable`: the rows' place in
/// a tree ([MzTableDelegate.treeAt]: depth, children, expanded) shows in
/// one column as an indent per level and, on a row with children, an
/// expand or collapse marker before the text, as `TreeSliver` indents its
/// nodes.
///
/// A tap on the marker (or a screen reader's expand and collapse, or
/// Left / Right) calls [onExpansionChanged] with the row's key
/// ([MzTableDelegate.rowKey], else its index); the app opens or closes the
/// branch in its rows. The table never hides rows itself.
///
/// ```dart
/// MzTable.builder(
///   rowCount: shown.length,
///   rowKey: (i) => shown[i].id,
///   treeAt: (i) => shown[i].treeNode,
///   columns: columns,
///   tree: MzTableTree(
///     column: 'name',
///     onExpansionChanged: (change) =>
///         setState(() => open = change.applyTo(open)),
///   ),
/// )
/// ```
@immutable
class MzTableTree with Diagnosticable {
  /// The tree in the column [column] (the first data column when null).
  const MzTableTree({
    this.column,
    this.indent = kMzTreeIndent,
    this.onExpansionChanged,
    this.guides,
  });

  /// The id of the column that shows the tree; null for the first column
  /// that holds data (not a checkbox or row-number column).
  final Object? column;

  /// The indent per tree level.
  final double indent;

  /// Called when the user opens or closes a branch: a tap on its marker,
  /// Left / Right, a screen reader's expand or collapse. Never for
  /// branches the app gives. Null shows the markers without toggling.
  /// Read when the user acts, not compared, as
  /// `ExpansionTile.onExpansionChanged` is.
  final ValueChanged<MzExpansionChange>? onExpansionChanged;

  /// Optional paint-only tree connector configuration rendered inside the
  /// tree column's clipped cell rect; defaults to `null` (or
  /// `MzTableToggleThemeData.guides` when set in the active theme).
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

/// Screen-only hover target for tree guide rails (`MzTableScope`), storing
/// primitive coordinates without holding app configuration objects.
@internal
final class MzTreeGuideHoverState extends ChangeNotifier {
  int? _index;
  int? _level;

  /// Precomputed inclusive `[startIndex, endIndex]` branch span for the
  /// currently hovered target, updated once per hover change by
  /// `MzSliverTable`.
  (int, int)? span;

  int? get index => _index;
  int? get level => _level;

  /// Updates the hovered `(rowIndex, guideLevel)` and notifies listeners only
  /// when the target changed. Returns `true` if changed.
  bool setHover(int? nextIndex, int? nextLevel) {
    if (_index == nextIndex && _level == nextLevel) return false;
    _index = nextIndex;
    _level = nextLevel;
    if (nextIndex == null) span = null;
    notifyListeners();
    return true;
  }
}

/// The tree branches and the detail areas of a table's State
/// ([MzSliverTable.tree], [MzSliverTable.rowDetails]): the table stores no
/// branch or detail state; the delegate tells each row's place in the
/// tree (`treeAt`), the settings the open details
/// (`MzRowDetails.expanded`), and a toggle reports an [MzExpansionChange]
/// the app applies to its rows. A State mixin, as `EditableTextState`'s
/// role mixins are, over the group rows' ([MzGroupRowBuilder.toggleGroup]).
@internal
mixin MzRowExpansion on State<MzSliverTable>, MzGroupRowBuilder {
  /// Whether row [index] is enabled (`MzRowStyle.enabled`).
  @protected
  bool rowEnabledAt(int index);

  /// The table's focus node.
  @protected
  FocusNode get rowFocusNode;

  /// The id of the first column of the plan that holds data: not the
  /// checkbox or a row-number column. It goes by the pins the columns
  /// declare (leading edge, body, trailing edge), not by a solved width:
  /// a fit column's measure asks for it ([disclosureRoom]) while the
  /// plan solves, and the marker keeps its column as the table resizes.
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

  /// Whether the data row keyed [key] (its index when null) shows its
  /// detail area.
  bool detailOpen(int index, Object? key) =>
      widget.rowDetails?.expanded.contains(key ?? index) ?? false;

  double _treeLead(MzTreeNode node, MzTableTree tree) =>
      math.max(0, node.depth) * mzResolvedTreeIndent(tree, theme);

  /// The expand marker of the data row at [index]: its tree branch's in
  /// the tree column, else its detail toggle (with a details callback).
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

  /// The room [disclosureAt]'s indent and marker take before the text of
  /// the data row at [index] in [column] (none in another column), for a
  /// fit column's measure.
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

  /// What a toggle of the data row at [index] reports: its branch, else
  /// its detail area; null when it toggles nothing.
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

  /// Left / Right on the cell of [column] in the data row at [index]: opens
  /// ([expand]) or closes its tree branch, else its detail area, when the
  /// key changes it (in cell focus, only on the column of its marker),
  /// reporting it when [run]. Whether it does.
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

  /// Moves the focus into the open detail area of the data row at
  /// [index], to its first control (its [last] one), when [run]: whether
  /// the area has one.
  bool enterDetail(int index, {required bool last, required bool run}) {
    if (!detailOpen(index, widget.delegate.rowKey(index))) return false;
    final nodes = mzDetailAreaNodes(rowFocusNode, index);
    if (nodes.isEmpty) return false;
    if (run) (last ? nodes.last : nodes.first).requestFocus();
    return true;
  }
}
