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
/// Resolvers are invoked strictly inside
/// [RenderObject.describeSemanticsConfiguration] and
/// [RenderObject.assembleSemanticsNode] while semantics are active, so tables
/// pay zero resolver overhead when accessibility and UI-automation semantics
/// are off.
///
/// Use the default constructor for full [SemanticsProperties] control,
/// [MzTableSemanticsResolver.identifiers] for identifier-only annotation,
/// [MzTableSemanticsResolver.disabled] to opt a table or subtree out of
/// inherited resolvers, and [MzTableSemanticsResolver.merge] to layer a child
/// resolver over a parent resolver with target-level fallback and field-level
/// property merging.
///
/// ```dart
/// MzTableSemantics(
///   resolver: MzTableSemanticsResolver.identifiers(
///     (target) => switch (target) {
///       MzTableRootTarget(:final scopeId) =>
///         scopeId == null ? null : 'table.$scopeId',
///       MzTableCellTarget(:final scopeId, :final rowIndex, :final columnId) =>
///         '${scopeId ?? 'table'}.cell.$rowIndex.$columnId',
///       _ => null,
///     },
///   ),
///   child: table,
/// )
/// ```
///
/// See also:
///
///  * [MzTableSemantics], which provides a resolver to descendant tables and
///    overlays.
///  * [MzTable.semantics] and [MzSliverTable.semantics], which override
///    semantics for a single table.
@immutable
class MzTableSemanticsResolver with Diagnosticable {
  /// Creates an [MzTableSemanticsResolver] that delegates to [builder].
  const MzTableSemanticsResolver(
    SemanticsProperties? Function(MzTableSemanticTarget target) builder,
  ) : _builder = builder,
      _identifierBuilder = null,
      _parent = null,
      _child = null,
      isDisabled = false;

  /// Creates an [MzTableSemanticsResolver] that wraps any non-null identifier
  /// returned by [builder] into `SemanticsProperties(identifier: id)`.
  const MzTableSemanticsResolver.identifiers(
    String? Function(MzTableSemanticTarget target) builder,
  ) : _builder = null,
      _identifierBuilder = builder,
      _parent = null,
      _child = null,
      isDisabled = false;

  const MzTableSemanticsResolver._disabled()
    : _builder = null,
      _identifierBuilder = null,
      _parent = null,
      _child = null,
      isDisabled = true;

  const MzTableSemanticsResolver._merged(
    MzTableSemanticsResolver parent,
    MzTableSemanticsResolver child,
  ) : _builder = null,
      _identifierBuilder = null,
      _parent = parent,
      _child = child,
      isDisabled = false;

  /// Sentinel resolver that disables semantics injection and stops inheritance
  /// from ancestor [MzTableSemantics] resolvers.
  static const MzTableSemanticsResolver disabled =
      MzTableSemanticsResolver._disabled();

  final SemanticsProperties? Function(MzTableSemanticTarget target)? _builder;
  final String? Function(MzTableSemanticTarget target)? _identifierBuilder;
  final MzTableSemanticsResolver? _parent;
  final MzTableSemanticsResolver? _child;

  /// Whether this resolver is the [disabled] opt-out sentinel.
  final bool isDisabled;

  /// Layers [child] over [parent] with target-level fallback and field-level
  /// [SemanticsProperties] merging.
  ///
  /// Returns [parent] when [child] is `null`, [disabled] when [child] is
  /// [disabled] (without consulting [parent]), and [child] when [parent] is
  /// `null` or [disabled]. When both [parent] and [child] return non-null
  /// properties for the same target, non-null fields from [child] override
  /// [parent] while omitted fields inherit from [parent] (merging
  /// [SemanticsProperties.customSemanticsActions] maps).
  static MzTableSemanticsResolver? merge(
    MzTableSemanticsResolver? parent,
    MzTableSemanticsResolver? child,
  ) {
    if (child == null) return parent;
    if (child.isDisabled) return disabled;
    if (parent == null || parent.isDisabled) return child;
    return MzTableSemanticsResolver._merged(parent, child);
  }

  /// Resolves [SemanticsProperties] for [target], or returns `null` when this
  /// resolver is [disabled] or leaves [target] unannotated.
  SemanticsProperties? resolve(MzTableSemanticTarget target) {
    if (isDisabled) return null;
    if (_builder case final builder?) return builder(target);
    if (_identifierBuilder case final idBuilder?) {
      final id = idBuilder(target);
      return id == null ? null : SemanticsProperties(identifier: id);
    }
    final base = _parent?.resolve(target);
    final override = _child?.resolve(target);
    if (base == null) return override;
    if (override == null) return base;
    return mzMergeTableSemanticsProperties(base, override);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MzTableSemanticsResolver &&
          other.isDisabled == isDisabled &&
          other._builder == _builder &&
          other._identifierBuilder == _identifierBuilder &&
          other._parent == _parent &&
          other._child == _child);

  @override
  int get hashCode =>
      Object.hash(isDisabled, _builder, _identifierBuilder, _parent, _child);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(FlagProperty('disabled', value: isDisabled, ifTrue: 'disabled'))
      ..add(ObjectFlagProperty<Function>.has('builder', _builder))
      ..add(
        ObjectFlagProperty<Function>.has(
          'identifierBuilder',
          _identifierBuilder,
        ),
      )
      ..add(
        DiagnosticsProperty<MzTableSemanticsResolver>(
          'parent',
          _parent,
          defaultValue: null,
        ),
      )
      ..add(
        DiagnosticsProperty<MzTableSemanticsResolver>(
          'child',
          _child,
          defaultValue: null,
        ),
      );
  }
}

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
    : resolver = MzTableSemanticsResolver.disabled,
      scopeId = null,
      _empty = true;

  final bool _empty;

  /// Layers [resolver] and/or [scopeId] over the nearest enclosing
  /// [MzTableSemantics] via [MzTableSemanticsResolver.merge].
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
      final merged = MzTableSemanticsResolver.merge(parentResolver, resolver);
      return MzTableSemantics(
        resolver: merged ?? MzTableSemanticsResolver.disabled,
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
  /// [MzTableSemanticsResolver.disabled] if no [MzTableSemantics] ancestor
  /// exists.
  static MzTableSemanticsResolver of(BuildContext context) =>
      maybeOf(context) ?? MzTableSemanticsResolver.disabled;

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

/// Merges [child] over [parent] field-by-field so non-null fields from [child]
/// override [parent] while omitted fields inherit from [parent].
@internal
SemanticsProperties mzMergeTableSemanticsProperties(
  SemanticsProperties parent,
  SemanticsProperties child,
) {
  final hasChildLabel = child.label != null || child.attributedLabel != null;
  final hasChildValue = child.value != null || child.attributedValue != null;
  final hasChildInc =
      child.increasedValue != null || child.attributedIncreasedValue != null;
  final hasChildDec =
      child.decreasedValue != null || child.attributedDecreasedValue != null;
  final hasChildHint = child.hint != null || child.attributedHint != null;
  final link = child.link ?? parent.link;
  final linkUrl = (link ?? false) ? (child.linkUrl ?? parent.linkUrl) : null;
  final hintOverrides = switch ((parent.hintOverrides, child.hintOverrides)) {
    (final p?, final c?) => SemanticsHintOverrides(
      onTapHint: c.onTapHint ?? p.onTapHint,
      onLongPressHint: c.onLongPressHint ?? p.onLongPressHint,
    ),
    (final p, final c) => c ?? p,
  };
  final customActions = switch ((
    parent.customSemanticsActions,
    child.customSemanticsActions,
  )) {
    (final p?, final c?) => <CustomSemanticsAction, VoidCallback>{...p, ...c},
    (final p, final c) => c ?? p,
  };
  return SemanticsProperties(
    enabled: child.enabled ?? parent.enabled,
    checked: child.checked ?? parent.checked,
    mixed: child.mixed ?? parent.mixed,
    expanded: child.expanded ?? parent.expanded,
    selected: child.selected ?? parent.selected,
    toggled: child.toggled ?? parent.toggled,
    button: child.button ?? parent.button,
    link: link,
    linkUrl: linkUrl,
    header: child.header ?? parent.header,
    headingLevel: child.headingLevel ?? parent.headingLevel,
    textField: child.textField ?? parent.textField,
    slider: child.slider ?? parent.slider,
    keyboardKey: child.keyboardKey ?? parent.keyboardKey,
    readOnly: child.readOnly ?? parent.readOnly,
    focused: child.focused ?? parent.focused,
    accessibilityFocusBlockType:
        child.accessibilityFocusBlockType ?? parent.accessibilityFocusBlockType,
    inMutuallyExclusiveGroup:
        child.inMutuallyExclusiveGroup ?? parent.inMutuallyExclusiveGroup,
    hidden: child.hidden ?? parent.hidden,
    obscured: child.obscured ?? parent.obscured,
    multiline: child.multiline ?? parent.multiline,
    scopesRoute: child.scopesRoute ?? parent.scopesRoute,
    namesRoute: child.namesRoute ?? parent.namesRoute,
    image: child.image ?? parent.image,
    liveRegion: child.liveRegion ?? parent.liveRegion,
    isRequired: child.isRequired ?? parent.isRequired,
    maxValueLength: child.maxValueLength ?? parent.maxValueLength,
    currentValueLength: child.currentValueLength ?? parent.currentValueLength,
    identifier: child.identifier ?? parent.identifier,
    traversalParentIdentifier:
        child.traversalParentIdentifier ?? parent.traversalParentIdentifier,
    traversalChildIdentifier:
        child.traversalChildIdentifier ?? parent.traversalChildIdentifier,
    label: hasChildLabel ? child.label : parent.label,
    attributedLabel: hasChildLabel
        ? child.attributedLabel
        : parent.attributedLabel,
    value: hasChildValue ? child.value : parent.value,
    attributedValue: hasChildValue
        ? child.attributedValue
        : parent.attributedValue,
    increasedValue: hasChildInc ? child.increasedValue : parent.increasedValue,
    attributedIncreasedValue: hasChildInc
        ? child.attributedIncreasedValue
        : parent.attributedIncreasedValue,
    decreasedValue: hasChildDec ? child.decreasedValue : parent.decreasedValue,
    attributedDecreasedValue: hasChildDec
        ? child.attributedDecreasedValue
        : parent.attributedDecreasedValue,
    hint: hasChildHint ? child.hint : parent.hint,
    attributedHint: hasChildHint ? child.attributedHint : parent.attributedHint,
    tooltip: child.tooltip ?? parent.tooltip,
    hintOverrides: hintOverrides,
    textDirection: child.textDirection ?? parent.textDirection,
    sortKey: child.sortKey ?? parent.sortKey,
    tagForChildren: child.tagForChildren ?? parent.tagForChildren,
    role: child.role ?? parent.role,
    controlsNodes: child.controlsNodes ?? parent.controlsNodes,
    inputType: child.inputType ?? parent.inputType,
    validationResult: child.validationResult != SemanticsValidationResult.none
        ? child.validationResult
        : parent.validationResult,
    hitTestBehavior: child.hitTestBehavior ?? parent.hitTestBehavior,
    minValue: child.minValue ?? parent.minValue,
    maxValue: child.maxValue ?? parent.maxValue,
    onTap: child.onTap ?? parent.onTap,
    onLongPress: child.onLongPress ?? parent.onLongPress,
    onScrollLeft: child.onScrollLeft ?? parent.onScrollLeft,
    onScrollRight: child.onScrollRight ?? parent.onScrollRight,
    onScrollUp: child.onScrollUp ?? parent.onScrollUp,
    onScrollDown: child.onScrollDown ?? parent.onScrollDown,
    onIncrease: child.onIncrease ?? parent.onIncrease,
    onDecrease: child.onDecrease ?? parent.onDecrease,
    onCopy: child.onCopy ?? parent.onCopy,
    onCut: child.onCut ?? parent.onCut,
    onPaste: child.onPaste ?? parent.onPaste,
    onMoveCursorForwardByCharacter:
        child.onMoveCursorForwardByCharacter ??
        parent.onMoveCursorForwardByCharacter,
    onMoveCursorBackwardByCharacter:
        child.onMoveCursorBackwardByCharacter ??
        parent.onMoveCursorBackwardByCharacter,
    onMoveCursorForwardByWord:
        child.onMoveCursorForwardByWord ?? parent.onMoveCursorForwardByWord,
    onMoveCursorBackwardByWord:
        child.onMoveCursorBackwardByWord ?? parent.onMoveCursorBackwardByWord,
    onSetSelection: child.onSetSelection ?? parent.onSetSelection,
    onSetText: child.onSetText ?? parent.onSetText,
    onDidGainAccessibilityFocus:
        child.onDidGainAccessibilityFocus ?? parent.onDidGainAccessibilityFocus,
    onDidLoseAccessibilityFocus:
        child.onDidLoseAccessibilityFocus ?? parent.onDidLoseAccessibilityFocus,
    onFocus: child.onFocus ?? parent.onFocus,
    onDismiss: child.onDismiss ?? parent.onDismiss,
    onExpand: child.onExpand ?? parent.onExpand,
    onCollapse: child.onCollapse ?? parent.onCollapse,
    customSemanticsActions: customActions,
  );
}

/// Overlays non-null fields from [properties] onto [config] without wiping
/// built-in annotations already configured on [config].
///
/// When [preserveRole] is `true`, keeps the existing
/// [SemanticsConfiguration.role] intact so structural
/// `table -> row -> columnHeader/cell` invariants cannot be broken. When
/// [preserveBoundary] is `true`, keeps
/// [SemanticsConfiguration.isSemanticBoundary] and
/// [SemanticsConfiguration.explicitChildNodes] intact.
@internal
void mzApplySemanticsProperties(
  SemanticsConfiguration config,
  SemanticsProperties properties, {
  TextDirection? textDirection,
  bool preserveRole = false,
  bool preserveBoundary = false,
}) {
  final savedRole = config.role;
  final savedBoundary = config.isSemanticBoundary;
  final savedExplicit = config.explicitChildNodes;
  if (properties.enabled case final v?) config.isEnabled = v;
  if (properties.checked case final v?) config.isChecked = v;
  if (properties.mixed case final v?) config.isCheckStateMixed = v;
  if (properties.expanded case final v?) config.isExpanded = v;
  if (properties.selected case final v?) config.isSelected = v;
  if (properties.toggled case final v?) config.isToggled = v;
  if (properties.button case final v?) config.isButton = v;
  if (properties.link case final v?) config.isLink = v;
  if (properties.linkUrl case final v?) config.linkUrl = v;
  if (properties.header case final v?) config.isHeader = v;
  if (properties.headingLevel case final v?) config.headingLevel = v;
  if (properties.textField case final v?) config.isTextField = v;
  if (properties.slider case final v?) config.isSlider = v;
  if (properties.keyboardKey case final v?) config.isKeyboardKey = v;
  if (properties.readOnly case final v?) config.isReadOnly = v;
  if (properties.focused case final v?) config.isFocused = v;
  if (properties.accessibilityFocusBlockType case final v?) {
    config.accessibilityFocusBlockType = v;
  }
  if (properties.inMutuallyExclusiveGroup case final v?) {
    config.isInMutuallyExclusiveGroup = v;
  }
  if (properties.hidden case final v?) config.isHidden = v;
  if (properties.obscured case final v?) config.isObscured = v;
  if (properties.multiline case final v?) config.isMultiline = v;
  if (properties.scopesRoute case final v?) {
    config.scopesRoute = v;
    if (v && !preserveBoundary) config.explicitChildNodes = true;
  }
  if (properties.namesRoute case final v?) config.namesRoute = v;
  if (properties.image case final v?) config.isImage = v;
  if (properties.liveRegion case final v?) config.liveRegion = v;
  if (properties.isRequired case final v?) config.isRequired = v;
  if (properties.maxValueLength case final v?) config.maxValueLength = v;
  if (properties.currentValueLength case final v?) {
    config.currentValueLength = v;
  }
  if (properties.identifier case final v?) {
    config.identifier = v;
    if (!preserveBoundary) config.isSemanticBoundary = true;
  }
  if (properties.traversalParentIdentifier case final v?) {
    config.traversalParentIdentifier = v;
  }
  if (properties.traversalChildIdentifier case final v?) {
    config.traversalChildIdentifier = v;
  }
  var needsDirection = false;
  if (properties.attributedLabel case final v?) {
    config.attributedLabel = v;
    needsDirection = true;
  } else if (properties.label case final v?) {
    config.label = v;
    needsDirection = true;
  }
  if (properties.attributedValue case final v?) {
    config.attributedValue = v;
    needsDirection = true;
  } else if (properties.value case final v?) {
    config.value = v;
    needsDirection = true;
  }
  if (properties.attributedIncreasedValue case final v?) {
    config.attributedIncreasedValue = v;
    needsDirection = true;
  } else if (properties.increasedValue case final v?) {
    config.increasedValue = v;
    needsDirection = true;
  }
  if (properties.attributedDecreasedValue case final v?) {
    config.attributedDecreasedValue = v;
    needsDirection = true;
  } else if (properties.decreasedValue case final v?) {
    config.decreasedValue = v;
    needsDirection = true;
  }
  if (properties.attributedHint case final v?) {
    config.attributedHint = v;
    needsDirection = true;
  } else if (properties.hint case final v?) {
    config.hint = v;
    needsDirection = true;
  }
  if (properties.tooltip case final v?) {
    config.tooltip = v;
    needsDirection = true;
  }
  if (properties.hintOverrides case final v? when v.isNotEmpty) {
    config.hintOverrides = v;
  }
  if (properties.textDirection case final v?) {
    config.textDirection = v;
  } else if (needsDirection &&
      config.textDirection == null &&
      textDirection != null) {
    config.textDirection = textDirection;
  }
  if (properties.sortKey case final v?) config.sortKey = v;
  if (properties.tagForChildren case final v?) config.addTagForChildren(v);
  if (!preserveRole) {
    if (properties.role case final v?) config.role = v;
  }
  if (properties.controlsNodes case final v?) config.controlsNodes = v;
  if (properties.inputType case final v?) config.inputType = v;
  if (properties.validationResult != SemanticsValidationResult.none) {
    config.validationResult = properties.validationResult;
  }
  if (properties.hitTestBehavior case final v?) config.hitTestBehavior = v;
  if (properties.minValue case final v?) config.minValue = v;
  if (properties.maxValue case final v?) config.maxValue = v;
  if (properties.onTap case final v?) config.onTap = v;
  if (properties.onLongPress case final v?) config.onLongPress = v;
  if (properties.onScrollLeft case final v?) config.onScrollLeft = v;
  if (properties.onScrollRight case final v?) config.onScrollRight = v;
  if (properties.onScrollUp case final v?) config.onScrollUp = v;
  if (properties.onScrollDown case final v?) config.onScrollDown = v;
  if (properties.onIncrease case final v?) config.onIncrease = v;
  if (properties.onDecrease case final v?) config.onDecrease = v;
  if (properties.onCopy case final v?) config.onCopy = v;
  if (properties.onCut case final v?) config.onCut = v;
  if (properties.onPaste case final v?) config.onPaste = v;
  if (properties.onMoveCursorForwardByCharacter case final v?) {
    config.onMoveCursorForwardByCharacter = v;
  }
  if (properties.onMoveCursorBackwardByCharacter case final v?) {
    config.onMoveCursorBackwardByCharacter = v;
  }
  if (properties.onMoveCursorForwardByWord case final v?) {
    config.onMoveCursorForwardByWord = v;
  }
  if (properties.onMoveCursorBackwardByWord case final v?) {
    config.onMoveCursorBackwardByWord = v;
  }
  if (properties.onSetSelection case final v?) config.onSetSelection = v;
  if (properties.onSetText case final v?) config.onSetText = v;
  if (properties.onDidGainAccessibilityFocus case final v?) {
    config.onDidGainAccessibilityFocus = v;
  }
  if (properties.onDidLoseAccessibilityFocus case final v?) {
    config.onDidLoseAccessibilityFocus = v;
  }
  if (properties.onFocus case final v?) config.onFocus = v;
  if (properties.onDismiss case final v?) config.onDismiss = v;
  if (properties.onExpand case final v?) config.onExpand = v;
  if (properties.onCollapse case final v?) config.onCollapse = v;
  if (properties.customSemanticsActions case final actions?
      when actions.isNotEmpty) {
    config.customSemanticsActions = config.customSemanticsActions.isEmpty
        ? actions
        : <CustomSemanticsAction, VoidCallback>{
            ...config.customSemanticsActions,
            ...actions,
          };
  }
  if (preserveRole) config.role = savedRole;
  if (preserveBoundary) {
    config
      ..isSemanticBoundary = savedBoundary
      ..explicitChildNodes = savedExplicit;
  }
}

/// Mixin for [RenderObject]s that defer [MzTableSemanticsResolver] calls until
/// semantics are active (`owner?.semanticsOwner != null`), while still
/// invalidating cached empty configurations when semantics turn on later.
@internal
mixin MzTableLazySemanticsMixin on RenderObject {
  bool _waitingForSemantics = false;

  /// Returns `true` when semantics are currently active and the resolver may
  /// run. Otherwise registers a one-shot listener (once attached) to re-run
  /// [describeSemanticsConfiguration] if semantics turn on later, and returns
  /// `false`.
  bool get shouldResolveSemantics {
    if (owner?.semanticsOwner != null) {
      stopWaitingForSemantics();
      return true;
    }
    if (!_waitingForSemantics && attached) {
      _waitingForSemantics = true;
      SemanticsBinding.instance.addSemanticsEnabledListener(
        _onSemanticsEnabledChanged,
      );
    }
    return false;
  }

  /// Called when semantics flip from disabled to enabled while waiting.
  ///
  /// Subclasses may override to also dirty descendant render objects.
  @protected
  void onSemanticsActivated() {
    if (attached) markNeedsSemanticsUpdate();
  }

  void _onSemanticsEnabledChanged() {
    if (!SemanticsBinding.instance.semanticsEnabled) return;
    stopWaitingForSemantics();
    onSemanticsActivated();
  }

  /// Removes any pending semantics-enabled listener.
  void stopWaitingForSemantics() {
    if (!_waitingForSemantics) return;
    _waitingForSemantics = false;
    SemanticsBinding.instance.removeSemanticsEnabledListener(
      _onSemanticsEnabledChanged,
    );
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    // Work around Flutter 3.47.x where SemanticsNode diffing omits identifier
    // changes, causing identifier-only updates to skip
    // SemanticsOwner.sendSemanticsUpdate().
    if (node.identifier != config.identifier) {
      node.areUserActionsBlocked = !node.areUserActionsBlocked;
    }
    super.assembleSemanticsNode(node, config, children);
  }

  @override
  void detach() {
    stopWaitingForSemantics();
    super.detach();
  }
}

/// Lazy single-child render widget that optionally populates a built-in
/// [SemanticsConfiguration] via [describeBase] and then overlays resolved
/// [SemanticsProperties] for [target] (or [targetBuilder]) strictly inside
/// [RenderObject.describeSemanticsConfiguration] when semantics are active.
@internal
class MzTableSemanticsSlot extends SingleChildRenderObjectWidget {
  /// Creates an [MzTableSemanticsSlot] wrapping [child].
  const MzTableSemanticsSlot({
    required this.resolver,
    this.target,
    this.targetBuilder,
    this.describeBase,
    this.baseSignature,
    this.preserveRole = false,
    this.preserveBoundary = false,
    this.textDirection,
    super.child,
    super.key,
  }) : assert(
         target != null || targetBuilder != null,
         'Either target or targetBuilder must be provided.',
       );

  /// Active resolver, or `null` / disabled when no overlay applies.
  final MzTableSemanticsResolver? resolver;

  /// Static target passed to [resolver].
  final MzTableSemanticTarget? target;

  /// Lazy target builder invoked only inside `describeSemanticsConfiguration`
  /// (for targets that read render-tree state such as ancestor row indices).
  final MzTableSemanticTarget? Function(RenderObject renderObject)?
  targetBuilder;

  /// Optional callback populating built-in semantics onto `config` before the
  /// resolver overlay is applied.
  final void Function(SemanticsConfiguration config)? describeBase;

  /// Value compared with `==` to detect built-in config changes for
  /// [describeBase].
  final Object? baseSignature;

  /// Whether [mzApplySemanticsProperties] preserves the built-in role.
  final bool preserveRole;

  /// Whether [mzApplySemanticsProperties] preserves built-in boundary flags.
  final bool preserveBoundary;

  /// Optional explicit text direction fallback.
  final TextDirection? textDirection;

  @override
  RenderMzTableSemanticsSlot createRenderObject(BuildContext context) =>
      RenderMzTableSemanticsSlot(
        resolver: resolver,
        target: target,
        targetBuilder: targetBuilder,
        describeBase: describeBase,
        baseSignature: baseSignature,
        preserveRole: preserveRole,
        preserveBoundary: preserveBoundary,
        textDirection: textDirection ?? Directionality.maybeOf(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMzTableSemanticsSlot renderObject,
  ) => renderObject.update(
    resolver: resolver,
    target: target,
    targetBuilder: targetBuilder,
    describeBase: describeBase,
    baseSignature: baseSignature,
    preserveRole: preserveRole,
    preserveBoundary: preserveBoundary,
    textDirection: textDirection ?? Directionality.maybeOf(context),
  );
}

/// Render object backing [MzTableSemanticsSlot].
@internal
class RenderMzTableSemanticsSlot extends RenderProxyBox
    with MzTableLazySemanticsMixin {
  /// Creates a [RenderMzTableSemanticsSlot].
  RenderMzTableSemanticsSlot({
    required this._resolver,
    required this._target,
    required this._targetBuilder,
    required this._describeBase,
    required this._baseSignature,
    required this._preserveRole,
    required this._preserveBoundary,
    required this._textDirection,
  });

  MzTableSemanticsResolver? _resolver;
  MzTableSemanticTarget? _target;
  MzTableSemanticTarget? Function(RenderObject renderObject)? _targetBuilder;
  void Function(SemanticsConfiguration config)? _describeBase;
  Object? _baseSignature;
  bool _preserveRole;
  bool _preserveBoundary;
  TextDirection? _textDirection;

  /// Updates the slot fields and calls [markNeedsSemanticsUpdate] only when a
  /// semantics-affecting input changed.
  void update({
    required MzTableSemanticsResolver? resolver,
    required MzTableSemanticTarget? target,
    required MzTableSemanticTarget? Function(RenderObject renderObject)?
    targetBuilder,
    required void Function(SemanticsConfiguration config)? describeBase,
    required Object? baseSignature,
    required bool preserveRole,
    required bool preserveBoundary,
    required TextDirection? textDirection,
  }) {
    _describeBase = describeBase;
    _targetBuilder = targetBuilder;
    if (_resolver == resolver &&
        _target == target &&
        _baseSignature == baseSignature &&
        _preserveRole == preserveRole &&
        _preserveBoundary == preserveBoundary &&
        _textDirection == textDirection) {
      return;
    }
    _resolver = resolver;
    _target = target;
    _baseSignature = baseSignature;
    _preserveRole = preserveRole;
    _preserveBoundary = preserveBoundary;
    _textDirection = textDirection;
    if (resolver == null || resolver.isDisabled) {
      stopWaitingForSemantics();
    }
    markNeedsSemanticsUpdate();
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    _describeBase?.call(config);
    final resolver = _resolver;
    if (resolver == null || resolver.isDisabled) return;
    if (!shouldResolveSemantics) return;
    final target = _target ?? _targetBuilder?.call(this);
    if (target == null) return;
    final props = resolver.resolve(target);
    if (props == null) return;
    mzApplySemanticsProperties(
      config,
      props,
      textDirection: _textDirection,
      preserveRole: _preserveRole,
      preserveBoundary: _preserveBoundary,
    );
  }
}

/// Convenience helper that wraps [child] in an [MzTableSemanticsSlot] reading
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
  return MzTableSemanticsSlot(
    resolver: resolver,
    target: target(scopeId),
    child: child,
  );
}
