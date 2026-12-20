/// @docImport 'package:mz_table/src/rows/mz_row_style.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_tree.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSemanticsAnnotation;
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart';

// ============================================================================
// MzRowDetails: an expandable area under data rows
// ============================================================================

/// Signature for a builder that creates the detail area below the data row at
/// [index].
///
/// The returned widget spans the full width of the table below the row's cells.
typedef MzRowDetailsBuilder = Widget Function(BuildContext context, int index);

/// Configuration for expandable master-detail areas beneath data rows of an
/// [MzTable] or [MzSliverTable].
///
/// Data rows whose keys from [MzTableDelegate.rowKey] (or their row index when
/// no key is provided) appear in [expanded] display the widget built by
/// [builder] directly beneath their cells. Each expanded detail area is
/// exposed as its own single-cell semantics row for screen readers.
///
/// When [onExpansionChanged] is non-null, enabled rows display a disclosure
/// marker in [toggleColumn] (or the first data column when `null`). Tapping
/// the marker, pressing Left or Right, or triggering a screen reader expand or
/// collapse action calls [onExpansionChanged] with an [MzExpansionChange]. The
/// application owns [expanded] and updates it with [MzExpansionChange.applyTo].
///
/// ```dart
/// MzTable.builder(
///   rowCount: orders.length,
///   rowKey: (index) => orders[index].id,
///   columns: columns,
///   rowDetails: MzRowDetails(
///     expanded: expandedIds,
///     onExpansionChanged: (change) =>
///         setState(() => expandedIds = change.applyTo(expandedIds)),
///     builder: (context, index) => Padding(
///       padding: const EdgeInsets.all(12.0),
///       child: Text(orders[index].summary),
///     ),
///   ),
/// );
/// ```
///
/// See also:
///
///  * [MzExpansionChange], which describes an expand or collapse request.
///  * [MzTableTree], which provides hierarchical indentation and branch
///    toggles in a tree column.
///  * [MzRowStyle.enabled], which disables row interaction and hides the
///    detail toggle marker when `false`.
@immutable
class MzRowDetails with Diagnosticable {
  /// Creates an [MzRowDetails] configuration whose expanded areas are built by
  /// [builder].
  const MzRowDetails({
    required this.builder,
    this.expanded = const {},
    this.onExpansionChanged,
    this.toggleColumn,
  });

  /// Builder that creates the widget shown below an expanded data row.
  ///
  /// Not compared by [operator ==]; the table reads the current builder during
  /// build.
  final MzRowDetailsBuilder builder;

  /// The keys of the data rows whose detail areas are currently expanded.
  ///
  /// Keys match [MzTableDelegate.rowKey] (or the row index when
  /// [MzTableDelegate.rowKey] returns `null`). Defaults to an empty set.
  final Set<Object> expanded;

  /// Callback called when the user expands or collapses a row's detail area.
  ///
  /// Triggered by tapping the disclosure marker, pressing Left or Right while
  /// focused on the row or toggle column, or running a screen reader expand or
  /// collapse action. Never called for programmatic changes to [expanded].
  ///
  /// When `null`, no disclosure toggle marker is shown. Not compared by
  /// [operator ==].
  final ValueChanged<MzExpansionChange>? onExpansionChanged;

  /// The column identifier whose cells display the disclosure toggle marker.
  ///
  /// When `null`, the marker appears in the first data column (excluding
  /// checkbox, row-number, and drag-handle columns).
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

/// An [InheritedWidget] wrapping an open row detail area to coordinate focus
/// traversal with the owning table.
///
/// Descendant controls are grouped in a [FocusTraversalGroup]. Up, Down,
/// Escape, Tab past the last control, and Shift+Tab before the first control
/// exit the detail area via [onLeave].
@internal
class MzDetailArea extends InheritedWidget {
  /// Creates an [MzDetailArea] for row [index] within the table owned by
  /// [table].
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

  /// The focus node of the enclosing table.
  final FocusNode table;

  /// The delegate index of the row owning this detail area.
  final int index;

  /// Callback called when keyboard traversal exits the detail area.
  ///
  /// The `forward` flag indicates moving toward the next row rather than back
  /// to the owning row, and `tab` indicates whether Tab traversal triggered
  /// the exit.
  final void Function({required bool forward, required bool tab}) onLeave;

  // Moves focus with Tab or Shift+Tab, leaving the area at its boundaries.
  static void _tab(BuildContext context, {required bool forward}) {
    final area = context.getInheritedWidgetOfExactType<MzDetailArea>()!;
    final nodes = mzDetailAreaNodes(area.table, area.index);
    final focused = FocusManager.instance.primaryFocus;
    if (nodes.isEmpty || focused == (forward ? nodes.last : nodes.first)) {
      return area.onLeave(forward: forward, tab: true);
    }
    forward ? focused?.nextFocus() : focused?.previousFocus();
  }

  // Up and Down exit the area; Left and Right traverse within it.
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

/// Returns the focusable descendant nodes belonging to the open detail area of
/// row [index] in the table identified by [table], in traversal order.
@internal
List<FocusNode> mzDetailAreaNodes(FocusNode table, int index) => [
  for (final node
      in table.nearestScope?.traversalDescendants ?? const <FocusNode>[])
    if (node.context?.getInheritedWidgetOfExactType<MzDetailArea>()
        case final area?
        when identical(area.table, table) && area.index == index)
      node,
];

/// Builds the semantics-wrapped [MzDetailArea] for row [index] when [details]
/// is non-null and [open] is `true`, or returns `null` when closed.
///
/// When [inset] is non-null, the widget built by [MzRowDetails.builder] is
/// padded by [inset] so it aligns with any enclosing group decoration.
@internal
Widget? mzDetailArea(
  BuildContext context, {
  required int index,
  required MzRowDetails? details,
  required bool open,
  required FocusNode table,
  required void Function({required bool forward, required bool tab}) onLeave,
  Object? rowKey,
  EdgeInsets? inset,
}) {
  if (details == null || !open) return null;
  final resolver = MzTableSemantics.maybeOf(context);
  final scopeId = MzTableSemantics.scopeIdOf(context);
  return Semantics(
    role: SemanticsRole.row,
    container: true,
    explicitChildNodes: true,
    child: MzSemanticsAnnotation<MzTableSemanticTarget>(
      resolver: resolver,
      target: MzTableRowDetailsTarget(
        scopeId: scopeId,
        rowIndex: index,
        rowKey: rowKey,
      ),
      preserveRole: true,
      preserveBoundary: true,
      describeBase: (config) {
        config
          ..role = SemanticsRole.cell
          ..isSemanticBoundary = true;
      },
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
