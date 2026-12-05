/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart';

// ============================================================================
// MzRowDetails: an expandable area under data rows
// ============================================================================

/// Builds the detail area of the data row at [index], across the table's
/// width.
typedef MzRowDetailsBuilder = Widget Function(BuildContext context, int index);

/// An expandable detail area under the data rows of an [MzSliverTable] or
/// `MzTable` (master-detail).
///
/// The rows whose keys ([MzTableDelegate.rowKey]: the expanded rows follow
/// their records, so every row needs one, as for editing; checked in
/// debug) are in [expanded] show [builder]'s widget under their cells, as
/// a row of its own for a screen reader (one cell); the toggle column's
/// cells show an expand or collapse marker, and a tap on it (or a screen
/// reader's expand and collapse, or Left / Right) calls
/// [onExpansionChanged] with the row's key. The app keeps the expanded
/// keys.
@immutable
class MzRowDetails with Diagnosticable {
  /// Detail areas built by [builder] under the rows in [expanded].
  const MzRowDetails({
    required this.builder,
    this.expanded = const {},
    this.onExpansionChanged,
    this.toggleColumn,
  });

  /// The area under an expanded row.
  final MzRowDetailsBuilder builder;

  /// The keys of the rows whose area shows.
  final Set<Object> expanded;

  /// Called when the user opens or closes a row's area: a tap on its
  /// marker, Left / Right, a screen reader's expand or collapse. Never for
  /// [expanded] keys the app gives; null shows no marker. Read when the
  /// user acts, not compared, as `ExpansionTile.onExpansionChanged` is.
  final ValueChanged<MzExpansionChange>? onExpansionChanged;

  /// The column whose cells show the marker; null for the first column
  /// that holds data.
  final Object? toggleColumn;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzRowDetails &&
          // The builder is read as the table builds, not compared (A5).
          setEquals(other.expanded, expanded) &&
          other.toggleColumn == toggleColumn;

  @override
  int get hashCode =>
      Object.hash(Object.hashAllUnordered(expanded), toggleColumn);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(ObjectFlagProperty<Function>.has('builder', builder))
      ..add(
        IterableProperty('expanded', expanded, defaultValue: const <Object>{}),
      )
      ..add(
        ObjectFlagProperty<Function>.has(
          'onExpansionChanged',
          onExpansionChanged,
        ),
      )
      ..add(
        DiagnosticsProperty('toggleColumn', toggleColumn, defaultValue: null),
      );
  }
}

/// The open detail area of the data row at [index] of the table whose
/// focus node is [table]: a [FocusTraversalGroup] whose controls the keys
/// reach as the cells (Down from the row goes in, [mzDetailAreaNodes]),
/// and leave at its edges ([onLeave]): Up and Down always, Tab from the
/// last control, Shift+Tab from the first.
///
/// An [InheritedWidget], so a control's context names its area, as
/// `FocusTraversalGroup.maybeOf` names a node's group.
@internal
class MzDetailArea extends InheritedWidget {
  /// The area of row [index] around [child].
  MzDetailArea({
    required this.table,
    required this.index,
    required this.onLeave,
    required Widget child,
    super.key,
  }) : super(
         child: Builder(
           builder: (context) => Actions(
             actions: {
               NextFocusIntent: CallbackAction<NextFocusIntent>(
                 onInvoke: (_) => _tab(context, forward: true),
               ),
               PreviousFocusIntent: CallbackAction<PreviousFocusIntent>(
                 onInvoke: (_) => _tab(context, forward: false),
               ),
               DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
                 onInvoke: (intent) => _arrow(context, intent.direction),
               ),
               DismissIntent: CallbackAction<DismissIntent>(
                 onInvoke: (_) => context
                     .getInheritedWidgetOfExactType<MzDetailArea>()!
                     .onLeave(forward: false, tab: false),
               ),
             },
             child: FocusTraversalGroup(child: child),
           ),
         ),
       );

  /// The table's focus node.
  final FocusNode table;

  /// The row whose area this is.
  final int index;

  /// The keys leave the area: on to the next row (`forward`) or back to
  /// the row, by Tab (`tab`) or an arrow.
  final void Function({required bool forward, required bool tab}) onLeave;

  /// Tab and Shift+Tab: on through the controls, and out past the last
  /// (first), as Flutter's `NextFocusAction` and `PreviousFocusAction`.
  static void _tab(BuildContext context, {required bool forward}) {
    final area = context.getInheritedWidgetOfExactType<MzDetailArea>()!;
    final nodes = mzDetailAreaNodes(area.table, area.index);
    final focused = FocusManager.instance.primaryFocus;
    if (nodes.isEmpty || focused == (forward ? nodes.last : nodes.first)) {
      return area.onLeave(forward: forward, tab: true);
    }
    forward ? focused?.nextFocus() : focused?.previousFocus();
  }

  /// Up and Down leave the area; Left and Right move through it, as
  /// Flutter's `DirectionalFocusAction`.
  static void _arrow(BuildContext context, TraversalDirection direction) {
    final area = context.getInheritedWidgetOfExactType<MzDetailArea>()!;
    switch (direction) {
      case TraversalDirection.up || TraversalDirection.down:
        area.onLeave(forward: direction == TraversalDirection.down, tab: false);
      case TraversalDirection.left || TraversalDirection.right:
        FocusManager.instance.primaryFocus?.focusInDirection(direction);
    }
  }

  @override
  bool updateShouldNotify(MzDetailArea oldWidget) =>
      oldWidget.table != table || oldWidget.index != index;
}

/// The controls of the open detail area of row [index] of the table whose
/// focus node is [table], in traversal order: the nodes of its focus scope
/// whose context is in that area, as `DirectionalFocusTraversalPolicyMixin`
/// picks its candidates from `FocusScopeNode.traversalDescendants`.
@internal
List<FocusNode> mzDetailAreaNodes(FocusNode table, int index) => [
  for (final node
      in table.nearestScope?.traversalDescendants ?? const <FocusNode>[])
    if (node.context?.getInheritedWidgetOfExactType<MzDetailArea>()
        case final area?
        when identical(area.table, table) && area.index == index)
      node,
];

/// The detail area [details] builds under row [index] while it is [open]
/// (null while closed): a row of its own for a screen reader, with one
/// cell (§2.17), an [MzDetailArea] of the table's focus node [table] that
/// the keys leave by [onLeave], padded by [inset] (the row's group
/// inset). The row's shape lays it out under the row (`MzTableRowShape
/// .detail`), as the 1.x table's row frame did, so a closed row has no box of
/// its own for it and opening one keeps the row's element.
@internal
Widget? mzDetailArea(
  BuildContext context, {
  required int index,
  required MzRowDetails? details,
  required bool open,
  required FocusNode table,
  required void Function({required bool forward, required bool tab}) onLeave,
  EdgeInsets? inset,
}) {
  if (details == null || !open) return null;
  return Semantics(
    role: SemanticsRole.row,
    container: true,
    explicitChildNodes: true,
    child: Semantics(
      role: SemanticsRole.cell,
      container: true,
      child: MzDetailArea(
        table: table,
        index: index,
        onLeave: onLeave,
        child: inset == null
            ? details.builder(context, index)
            : Padding(padding: inset, child: details.builder(context, index)),
      ),
    ),
  );
}
