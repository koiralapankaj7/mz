/// @docImport 'package:mz_table/material.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_menu.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_panel.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_resizing.dart';
/// @docImport 'package:mz_table/src/context_menu/mz_table_context_menu.dart';
/// @docImport 'package:mz_table/src/editing/mz_cell_editors.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_details.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_reordering.dart';
/// @docImport 'package:mz_table/src/selection/mz_checkbox_column.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart'
    show MzSemanticsAnnotation, MzSemanticsResolver;

/// Semantic classification of a row inside an [MzTable] or [MzSliverTable].
///
/// Carried on [MzTableRowTarget.kind] so an [MzTableSemanticsResolver] can
/// distinguish data rows from group headers, footers, loading placeholders,
/// and custom rows.
enum MzTableRowSemanticKind {
  /// A regular data row supplied by the table delegate.
  data,

  /// A group header row created by row grouping.
  group,

  /// A table footer or group footer row.
  footer,

  /// A loading placeholder row.
  placeholder,

  /// An application-defined custom row.
  custom,
}

/// Identifies a control inside an [MzTablePager].
///
/// Carried on [MzTablePagerTarget.control].
enum MzTablePagerControl {
  /// The root pager container.
  pager,

  /// The jump-to-first-page button.
  first,

  /// The previous-page button.
  previous,

  /// The next-page button.
  next,

  /// The jump-to-last-page button.
  last,

  /// The rows-per-page selector control.
  pageSize,

  /// A direct page-number jump control.
  pageJump,

  /// The live-region row range summary text.
  summary,
}

/// Identifies a semantic node inside an [MzTable], [MzSliverTable], or its
/// companion controls ([MzTablePager], [MzColumnPanel], menus, dialogs, and
/// editors) so an [MzTableSemanticsResolver] can attach [SemanticsProperties]
/// lazily when accessibility or UI-automation semantics are active.
///
/// Pattern-match on the concrete subtypes to assign identifiers or custom
/// accessibility properties without creating wrapper overhead during `build`.
///
/// See also:
///
///  * [MzTableSemanticsResolver], which maps targets to [SemanticsProperties].
///  * [MzTableSemantics], which supplies a resolver to a subtree and propagates
///    it into overlays, menus, dialogs, and side sheets.
@immutable
sealed class MzTableSemanticTarget {
  /// Creates an [MzTableSemanticTarget] with an optional [scopeId].
  const MzTableSemanticTarget({this.scopeId});

  /// Optional identifier of the enclosing table or [MzTableSemantics] scope
  /// ([MzTable.semanticsId], [MzSliverTable.semanticsId], or
  /// [MzTableSemantics.scopeId]).
  final String? scopeId;
}

/// Semantic target for the root [SemanticsRole.table] node of an [MzTable] or
/// [MzSliverTable].
final class MzTableRootTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableRootTarget] for the table identified by [scopeId].
  const MzTableRootTarget({super.scopeId});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableRootTarget && other.scopeId == scopeId);

  @override
  int get hashCode => Object.hash(MzTableRootTarget, scopeId);

  @override
  String toString() => 'MzTableRootTarget(scopeId: $scopeId)';
}

/// Semantic target for the table's column header [SemanticsRole.row] node.
final class MzTableHeaderRowTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableHeaderRowTarget] for the table identified by [scopeId].
  const MzTableHeaderRowTarget({super.scopeId});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableHeaderRowTarget && other.scopeId == scopeId);

  @override
  int get hashCode => Object.hash(MzTableHeaderRowTarget, scopeId);

  @override
  String toString() => 'MzTableHeaderRowTarget(scopeId: $scopeId)';
}

/// Semantic target for a grouped column header band cell
/// ([SemanticsRole.columnHeader]) above the leaf header row.
final class MzTableHeaderBandTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableHeaderBandTarget] for column group [groupId] at
  /// nesting [depth].
  const MzTableHeaderBandTarget({
    required this.groupId,
    required this.depth,
    super.scopeId,
  });

  /// The identifier of the column group (`MzColumnGroup.id`).
  final Object groupId;

  /// Zero-based band depth starting at the outermost top band.
  final int depth;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableHeaderBandTarget &&
          other.scopeId == scopeId &&
          other.groupId == groupId &&
          other.depth == depth);

  @override
  int get hashCode =>
      Object.hash(MzTableHeaderBandTarget, scopeId, groupId, depth);

  @override
  String toString() =>
      'MzTableHeaderBandTarget(scopeId: $scopeId, groupId: $groupId, '
      'depth: $depth)';
}

/// Semantic target for a leaf column header cell
/// ([SemanticsRole.columnHeader]).
final class MzTableHeaderCellTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableHeaderCellTarget] for [columnId] at [columnIndex].
  const MzTableHeaderCellTarget({
    required this.columnId,
    required this.columnIndex,
    super.scopeId,
  });

  /// The identifier of the column (`MzColumn.id`).
  final Object columnId;

  /// Zero-based index of the column among visible leaf columns.
  final int columnIndex;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableHeaderCellTarget &&
          other.scopeId == scopeId &&
          other.columnId == columnId &&
          other.columnIndex == columnIndex);

  @override
  int get hashCode =>
      Object.hash(MzTableHeaderCellTarget, scopeId, columnId, columnIndex);

  @override
  String toString() =>
      'MzTableHeaderCellTarget(scopeId: $scopeId, columnId: $columnId, '
      'columnIndex: $columnIndex)';
}

/// Semantic target for a resizable column's header resize slider/control
/// ([MzColumnResizing]).
final class MzTableHeaderResizeTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableHeaderResizeTarget] for [columnId].
  const MzTableHeaderResizeTarget({required this.columnId, super.scopeId});

  /// The identifier of the resizable column (`MzColumn.id`).
  final Object columnId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableHeaderResizeTarget &&
          other.scopeId == scopeId &&
          other.columnId == columnId);

  @override
  int get hashCode => Object.hash(MzTableHeaderResizeTarget, scopeId, columnId);

  @override
  String toString() =>
      'MzTableHeaderResizeTarget(scopeId: $scopeId, columnId: $columnId)';
}

/// Semantic target for the header select-all checkbox ([MzCheckboxColumn]).
final class MzTableHeaderCheckboxTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableHeaderCheckboxTarget].
  const MzTableHeaderCheckboxTarget({super.scopeId});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableHeaderCheckboxTarget && other.scopeId == scopeId);

  @override
  int get hashCode => Object.hash(MzTableHeaderCheckboxTarget, scopeId);

  @override
  String toString() => 'MzTableHeaderCheckboxTarget(scopeId: $scopeId)';
}

/// Semantic target for the inline filter row container beneath the header.
final class MzTableFilterRowTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableFilterRowTarget].
  const MzTableFilterRowTarget({super.scopeId});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableFilterRowTarget && other.scopeId == scopeId);

  @override
  int get hashCode => Object.hash(MzTableFilterRowTarget, scopeId);

  @override
  String toString() => 'MzTableFilterRowTarget(scopeId: $scopeId)';
}

/// Semantic target for a column's filter input field in the filter row or
/// filter dialog.
final class MzTableFilterFieldTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableFilterFieldTarget] for [columnId].
  const MzTableFilterFieldTarget({required this.columnId, super.scopeId});

  /// The identifier of the column being filtered (`MzColumn.id`).
  final Object columnId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableFilterFieldTarget &&
          other.scopeId == scopeId &&
          other.columnId == columnId);

  @override
  int get hashCode => Object.hash(MzTableFilterFieldTarget, scopeId, columnId);

  @override
  String toString() =>
      'MzTableFilterFieldTarget(scopeId: $scopeId, columnId: $columnId)';
}

/// Semantic target for a data, group, footer, placeholder, or custom row
/// ([SemanticsRole.row]).
final class MzTableRowTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableRowTarget] for a row of [kind] at [rowIndex].
  const MzTableRowTarget({
    required this.kind,
    required this.rowIndex,
    super.scopeId,
    this.rowKey,
    this.groupKey,
    this.depth = 0,
  });

  /// Classification of this row.
  final MzTableRowSemanticKind kind;

  /// Zero-based delegate row index, or `-1` for the table summary footer.
  final int rowIndex;

  /// Optional stable row key returned by `MzTableDelegate.rowKey`.
  final Object? rowKey;

  /// Optional group key for group rows or rows inside a group.
  final Object? groupKey;

  /// Zero-based tree or group nesting depth of this row.
  final int depth;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableRowTarget &&
          other.scopeId == scopeId &&
          other.kind == kind &&
          other.rowIndex == rowIndex &&
          other.rowKey == rowKey &&
          other.groupKey == groupKey &&
          other.depth == depth);

  @override
  int get hashCode => Object.hash(
    MzTableRowTarget,
    scopeId,
    kind,
    rowIndex,
    rowKey,
    groupKey,
    depth,
  );

  @override
  String toString() =>
      'MzTableRowTarget(scopeId: $scopeId, kind: $kind, rowIndex: $rowIndex, '
      'rowKey: $rowKey, groupKey: $groupKey, depth: $depth)';
}

/// Semantic target for a body cell ([SemanticsRole.cell]), whether painted or
/// backed by a widget builder.
final class MzTableCellTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableCellTarget] for [rowIndex] and [columnId].
  const MzTableCellTarget({
    required this.rowIndex,
    required this.columnId,
    required this.columnIndex,
    super.scopeId,
    this.rowKey,
  });

  /// Zero-based delegate row index.
  final int rowIndex;

  /// Optional stable row key returned by `MzTableDelegate.rowKey`.
  final Object? rowKey;

  /// The identifier of the column (`MzColumn.id`).
  final Object columnId;

  /// Zero-based index of the column among visible leaf columns.
  final int columnIndex;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableCellTarget &&
          other.scopeId == scopeId &&
          other.rowIndex == rowIndex &&
          other.rowKey == rowKey &&
          other.columnId == columnId &&
          other.columnIndex == columnIndex);

  @override
  int get hashCode => Object.hash(
    MzTableCellTarget,
    scopeId,
    rowIndex,
    rowKey,
    columnId,
    columnIndex,
  );

  @override
  String toString() =>
      'MzTableCellTarget(scopeId: $scopeId, rowIndex: $rowIndex, '
      'rowKey: $rowKey, columnId: $columnId, columnIndex: $columnIndex)';
}

/// Semantic target for a row's selection checkbox ([MzCheckboxColumn]).
final class MzTableRowCheckboxTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableRowCheckboxTarget] for [rowIndex].
  const MzTableRowCheckboxTarget({
    required this.rowIndex,
    super.scopeId,
    this.rowKey,
  });

  /// Zero-based delegate row index.
  final int rowIndex;

  /// Optional stable row key returned by `MzTableDelegate.rowKey`.
  final Object? rowKey;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableRowCheckboxTarget &&
          other.scopeId == scopeId &&
          other.rowIndex == rowIndex &&
          other.rowKey == rowKey);

  @override
  int get hashCode =>
      Object.hash(MzTableRowCheckboxTarget, scopeId, rowIndex, rowKey);

  @override
  String toString() =>
      'MzTableRowCheckboxTarget(scopeId: $scopeId, rowIndex: $rowIndex, '
      'rowKey: $rowKey)';
}

/// Semantic target for a row's drag-reorder handle ([MzRowDragHandle]).
final class MzTableRowDragHandleTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableRowDragHandleTarget] for [rowIndex].
  const MzTableRowDragHandleTarget({
    required this.rowIndex,
    super.scopeId,
    this.rowKey,
  });

  /// Zero-based delegate row index.
  final int rowIndex;

  /// Optional stable row key returned by `MzTableDelegate.rowKey`.
  final Object? rowKey;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableRowDragHandleTarget &&
          other.scopeId == scopeId &&
          other.rowIndex == rowIndex &&
          other.rowKey == rowKey);

  @override
  int get hashCode =>
      Object.hash(MzTableRowDragHandleTarget, scopeId, rowIndex, rowKey);

  @override
  String toString() =>
      'MzTableRowDragHandleTarget(scopeId: $scopeId, rowIndex: $rowIndex, '
      'rowKey: $rowKey)';
}

/// Semantic target for an expanded row details area ([MzRowDetails]).
final class MzTableRowDetailsTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableRowDetailsTarget] for [rowIndex].
  const MzTableRowDetailsTarget({
    required this.rowIndex,
    super.scopeId,
    this.rowKey,
  });

  /// Zero-based delegate row index.
  final int rowIndex;

  /// Optional stable row key returned by `MzTableDelegate.rowKey`.
  final Object? rowKey;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableRowDetailsTarget &&
          other.scopeId == scopeId &&
          other.rowIndex == rowIndex &&
          other.rowKey == rowKey);

  @override
  int get hashCode =>
      Object.hash(MzTableRowDetailsTarget, scopeId, rowIndex, rowKey);

  @override
  String toString() =>
      'MzTableRowDetailsTarget(scopeId: $scopeId, rowIndex: $rowIndex, '
      'rowKey: $rowKey)';
}

/// Semantic target for an active inline cell editor ([MzCellTextEditor] and
/// sibling editors).
final class MzTableCellEditorTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableCellEditorTarget] for [rowIndex] and [columnId].
  const MzTableCellEditorTarget({
    required this.rowIndex,
    required this.columnId,
    super.scopeId,
    this.rowKey,
  });

  /// Zero-based delegate row index.
  final int rowIndex;

  /// Optional stable row key returned by `MzTableDelegate.rowKey`.
  final Object? rowKey;

  /// The identifier of the column being edited (`MzColumn.id`).
  final Object columnId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableCellEditorTarget &&
          other.scopeId == scopeId &&
          other.rowIndex == rowIndex &&
          other.rowKey == rowKey &&
          other.columnId == columnId);

  @override
  int get hashCode =>
      Object.hash(MzTableCellEditorTarget, scopeId, rowIndex, rowKey, columnId);

  @override
  String toString() =>
      'MzTableCellEditorTarget(scopeId: $scopeId, rowIndex: $rowIndex, '
      'rowKey: $rowKey, columnId: $columnId)';
}

/// Semantic target for an open column menu overlay ([MzColumnMenu]).
final class MzTableColumnMenuTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableColumnMenuTarget] for [columnId].
  const MzTableColumnMenuTarget({required this.columnId, super.scopeId});

  /// The identifier of the column whose menu is open (`MzColumn.id`).
  final Object columnId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableColumnMenuTarget &&
          other.scopeId == scopeId &&
          other.columnId == columnId);

  @override
  int get hashCode => Object.hash(MzTableColumnMenuTarget, scopeId, columnId);

  @override
  String toString() =>
      'MzTableColumnMenuTarget(scopeId: $scopeId, columnId: $columnId)';
}

/// Semantic target for a column management panel ([MzColumnPanel]).
final class MzTableColumnPanelTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableColumnPanelTarget].
  const MzTableColumnPanelTarget({super.scopeId});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableColumnPanelTarget && other.scopeId == scopeId);

  @override
  int get hashCode => Object.hash(MzTableColumnPanelTarget, scopeId);

  @override
  String toString() => 'MzTableColumnPanelTarget(scopeId: $scopeId)';
}

/// Semantic target for an open row context menu overlay ([MzTableContextMenu]
/// or [MzTableMaterialContextMenu]).
final class MzTableContextMenuTarget extends MzTableSemanticTarget {
  /// Creates an [MzTableContextMenuTarget].
  const MzTableContextMenuTarget({super.scopeId});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableContextMenuTarget && other.scopeId == scopeId);

  @override
  int get hashCode => Object.hash(MzTableContextMenuTarget, scopeId);

  @override
  String toString() => 'MzTableContextMenuTarget(scopeId: $scopeId)';
}

/// Semantic target for a pagination bar or one of its controls
/// ([MzTablePager]).
final class MzTablePagerTarget extends MzTableSemanticTarget {
  /// Creates an [MzTablePagerTarget] for [control].
  const MzTablePagerTarget({required this.control, super.scopeId});

  /// Which control inside the pager this target represents.
  final MzTablePagerControl control;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTablePagerTarget &&
          other.scopeId == scopeId &&
          other.control == control);

  @override
  int get hashCode => Object.hash(MzTablePagerTarget, scopeId, control);

  @override
  String toString() =>
      'MzTablePagerTarget(scopeId: $scopeId, control: $control)';
}

/// Resolves [SemanticsProperties] for [MzTableSemanticTarget] nodes on demand.
///
/// Typedef alias for `MzSemanticsResolver<MzTableSemanticTarget>`. Resolvers
/// are invoked strictly inside [RenderObject.describeSemanticsConfiguration]
/// and [RenderObject.assembleSemanticsNode] while semantics are active, so
/// tables pay zero resolver overhead when accessibility and UI-automation
/// semantics are off.
///
/// Use the default constructor for full [SemanticsProperties] control,
/// [MzSemanticsResolver.identifiers] for identifier-only annotation,
/// [MzSemanticsResolver.disabled] to opt a table or subtree out of inherited
/// resolvers, and [MzSemanticsResolver.merge] to layer a child resolver over a
/// parent resolver with target-level fallback and field-level property merging.
///
/// When passing an inline closure inside `build`, supply a stable
/// [MzSemanticsResolver.identity] token so parent rebuilds do not trigger
/// spurious semantics updates.
///
/// ```dart
/// MzTableSemantics(
///   resolver: MzSemanticsResolver<MzTableSemanticTarget>.identifiers(
///     (target) => switch (target) {
///       MzTableRootTarget(:final scopeId) =>
///         scopeId == null ? null : 'table.$scopeId',
///       MzTableCellTarget(:final scopeId, :final rowIndex, :final columnId) =>
///         '${scopeId ?? 'table'}.cell.$rowIndex.$columnId',
///       _ => null,
///     },
///     identity: 'table-ids',
///   ),
///   child: table,
/// )
/// ```
///
/// See also:
///
///  * [MzSemanticsResolver], the generic resolver engine.
///  * [MzTableSemantics], which provides a resolver to descendant tables and
///    overlays.
///  * [MzTable.semantics] and [MzSliverTable.semantics], which override
///    semantics for a single table.
typedef MzTableSemanticsResolver = MzSemanticsResolver<MzTableSemanticTarget>;

/// Supplies an [MzTableSemanticsResolver] and optional [scopeId] to descendant
/// [MzTable], [MzSliverTable], [MzTablePager], [MzColumnPanel], and table
/// overlay widgets.
///
/// Extends [InheritedTheme] so routes, menus, dialogs, and side sheets opened
/// via [InheritedTheme.capture] inherit the effective semantics resolver and
/// scope automatically. Use [MzTableSemantics.merge] to layer overrides onto an
/// ancestor resolver.
///
/// Kept independent from `MzTableThemeData` so theme lerping and paint caches
/// remain untouched.
///
/// See also:
///
///  * [MzTableSemanticsResolver], which resolves [SemanticsProperties] for each
///    [MzTableSemanticTarget].
///  * [MzTable.semantics] and [MzSliverTable.semantics], which layer
///    widget-level overrides on one table.
class MzTableSemantics extends InheritedTheme {
  /// Creates an [MzTableSemantics] that supplies [resolver] and optional
  /// [scopeId] to [child].
  const MzTableSemantics({
    required this.resolver,
    required super.child,
    this.scopeId,
    super.key,
  }) : _empty = false;

  /// Internal pass-through sentinel keeping the widget tree shape fixed when
  /// toggling widget-level semantics between `null` and non-null.
  @internal
  const MzTableSemantics.empty({required super.child, super.key})
    : resolver = MzSemanticsResolver.disabled,
      scopeId = null,
      _empty = true;

  final bool _empty;

  /// Layers [resolver] and/or [scopeId] over the nearest enclosing
  /// [MzTableSemantics] via [MzSemanticsResolver.merge].
  static Widget merge({
    required Widget child,
    MzTableSemanticsResolver? resolver,
    String? scopeId,
    Key? key,
  }) => Builder(
    key: key,
    builder: (context) {
      final parent = context
          .dependOnInheritedWidgetOfExactType<MzTableSemantics>();
      final parentResolver = parent == null || parent._empty
          ? null
          : parent.resolver;
      final parentScope = parent == null || parent._empty
          ? null
          : parent.scopeId;
      final merged = MzSemanticsResolver.merge(parentResolver, resolver);
      return MzTableSemantics(
        resolver: merged ?? MzSemanticsResolver.disabled,
        scopeId: scopeId ?? parentScope,
        child: child,
      );
    },
  );

  /// The semantics resolver applied to descendant tables and controls.
  final MzTableSemanticsResolver resolver;

  /// Optional scope identifier forwarded to resolved
  /// [MzTableSemanticTarget.scopeId] values unless overridden by a descendant.
  final String? scopeId;

  /// Returns the nearest [MzTableSemanticsResolver] from [context], or
  /// [MzSemanticsResolver.disabled] if no [MzTableSemantics] ancestor exists.
  static MzTableSemanticsResolver of(BuildContext context) =>
      maybeOf(context) ?? MzSemanticsResolver.disabled;

  /// Returns the nearest [MzTableSemanticsResolver] from [context], or `null`
  /// if no [MzTableSemantics] ancestor exists.
  static MzTableSemanticsResolver? maybeOf(BuildContext context) {
    final widget = context
        .dependOnInheritedWidgetOfExactType<MzTableSemantics>();
    return widget == null || widget._empty ? null : widget.resolver;
  }

  /// Returns the nearest inherited [scopeId] from [context], or `null` if none
  /// is set.
  static String? scopeIdOf(BuildContext context) {
    final widget = context
        .dependOnInheritedWidgetOfExactType<MzTableSemantics>();
    return widget == null || widget._empty ? null : widget.scopeId;
  }

  @override
  Widget wrap(BuildContext context, Widget child) => _empty
      ? MzTableSemantics.empty(child: child)
      : MzTableSemantics(resolver: resolver, scopeId: scopeId, child: child);

  @override
  bool updateShouldNotify(MzTableSemantics oldWidget) =>
      _empty != oldWidget._empty ||
      resolver != oldWidget.resolver ||
      scopeId != oldWidget.scopeId;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<MzTableSemanticsResolver>('resolver', resolver))
      ..add(StringProperty('scopeId', scopeId, defaultValue: null));
  }
}

/// Convenience helper that wraps [child] in an [MzSemanticsAnnotation] reading
/// the ambient [MzTableSemantics] from [context], keeping the widget tree
/// overhead minimal when no active resolver exists.
@internal
Widget mzWrapTableSemantics(
  BuildContext context, {
  required MzTableSemanticTarget Function(String? scopeId) target,
  required Widget child,
}) {
  final resolver = MzTableSemantics.maybeOf(context);
  if (resolver == null || resolver.isDisabled) return child;
  final scopeId = MzTableSemantics.scopeIdOf(context);
  return MzSemanticsAnnotation<MzTableSemanticTarget>(
    resolver: resolver,
    target: target(scopeId),
    child: child,
  );
}
