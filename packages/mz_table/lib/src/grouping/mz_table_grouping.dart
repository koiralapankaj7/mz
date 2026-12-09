/// @docImport 'package:mz_slivers/mz_slivers.dart';
/// @docImport 'package:mz_table/src/columns/mz_column.dart';
/// @docImport 'package:mz_table/src/grouping/mz_table_group_panel.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_details.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_tree.dart';
/// @docImport 'package:mz_table/src/selection/mz_table_selection.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzSliverPinning;
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/grouping/mz_group_decoration.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';

// ============================================================================
// MzTableGrouping: group rows of an MzSliverTable
// ============================================================================
//
// The delegate says which rows are group rows (MzTableRowKind.group) and group
// footers, and gives each its group (groupAt). The table draws them: the
// default group row (expand marker, "value (count)" label spanning the columns
// up to the first aggregate, the aggregates), stuck or scrolling, with section
// decorations and spacing from the groups, and reports what the person asks
// for: a group toggled (onExpansionChanged) and a column grouped or ungrouped
// (onGroupingChanged). It stores nothing and never groups rows itself.

/// Signature for callbacks passed to [MzTableGrouping.groupRowBuilder] that
/// build a custom group header row widget at delegate [index] for [group].
///
/// Returning `null` falls back to the table's default group header row.
typedef MzTableGroupRowBuilder = Widget? Function(
  BuildContext context,
  int index,
  MzTableGroup group,
);

/// Signature for callbacks passed to [MzTableGrouping.footerBuilder] that build
/// a custom group footer row widget at delegate [index].
///
/// Receives [group] when supplied by the delegate. Returning `null` falls back
/// to [MzTableDelegate.buildSpecialRow].
typedef MzTableGroupFooterBuilder = Widget? Function(
  BuildContext context,
  int index,
  MzTableGroup? group,
);

/// Configuration for row grouping presentation, pinning, and user interaction
/// in an [MzTable] or [MzSliverTable].
///
/// Grouping of data is owned by the application and exposed through
/// [MzTableDelegate.rowKindAt] and [MzTableDelegate.groupAt]; the table renders
/// the group headers, group footers, decorations, and spacing without storing
/// grouped state itself. Toggling a group calls [onExpansionChanged], and
/// grouping, ungrouping, or reordering grouped columns calls
/// [onGroupingChanged].
///
/// ```dart
/// MzTable(
///   delegate: groupedOrders,
///   columns: columns,
///   grouping: MzTableGrouping(
///     groupedColumns: groupBy,
///     onExpansionChanged: (change) {
///       setState(() => expandedGroups = change.applyTo(expandedGroups));
///     },
///     decoration: (group) => MzGroupDecoration.card(),
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzTableGroup], the metadata supplied by [MzTableDelegate.groupAt] for
///    each group header row.
///  * [MzTableGroupPanel], a drag-to-group chip bar paired with this object.
///  * [MzGroupDecoration], which draws rails, cards, or gutters around groups.
@immutable
class MzTableGrouping with Diagnosticable {
  /// Creates an [MzTableGrouping] configuration.
  const MzTableGrouping({
    this.groupRowBuilder,
    this.footerBuilder,
    this.pinned = true,
    this.pinFooters = false,
    this.pinning = const MzSliverPinning(),
    this.decoration,
    this.spacing,
    this.groupedColumns = const [],
    this.onGroupingChanged,
    this.onExpansionChanged,
  });

  /// Builder for custom group header rows.
  ///
  /// When `null` or returning `null`, renders the default group row containing
  /// the expand marker and `"value (count)"` label indented by
  /// [MzTableGroup.depth] across columns up to the first aggregate column,
  /// followed by formatted [MzTableGroup.aggregates] in their respective
  /// columns.
  final MzTableGroupRowBuilder? groupRowBuilder;

  /// Builder for [MzTableRowKind.groupFooter] rows.
  ///
  /// When `null` or returning `null`, defers to
  /// [MzTableDelegate.buildSpecialRow].
  final MzTableGroupFooterBuilder? footerBuilder;

  /// Whether group header rows pin beneath the table header while their member
  /// rows scroll.
  ///
  /// Defaults to `true`. Nested group headers stack in depth order.
  final bool pinned;

  /// Whether group footer rows pin to the bottom edge while their group's rows
  /// scroll through the viewport.
  ///
  /// Defaults to `false`. Requires [MzTableDelegate.groupEndOf] to identify
  /// each group's footer row index.
  final bool pinFooters;

  /// Behavior controlling how pinned group headers and footers clip and release
  /// scrolling rows.
  ///
  /// Defaults to `const MzSliverPinning()`.
  final MzSliverPinning pinning;

  /// Builder resolving an [MzGroupDecoration] (such as a rail, card, or gutter)
  /// for each group.
  ///
  /// Painted behind the rows by the sliver using one painter per visible group.
  /// When `null` or returning `null`, groups render without extra decoration.
  final MzGroupDecorationBuilder? decoration;

  /// Builder resolving [MzSectionSpacing] gaps around each group.
  ///
  /// When `null` or returning `null`, no extra spacing is inserted.
  final MzGroupSpacingBuilder? spacing;

  /// The ordered list of column identifiers currently grouped by, outermost
  /// first.
  ///
  /// Defaults to an empty list. Displayed as chips by [MzTableGroupPanel].
  final List<Object> groupedColumns;

  /// Callback called when the user groups by a column, ungroups a column, or
  /// reorders grouped columns (such as via [MzTableGroupPanel] or a column
  /// menu).
  ///
  /// When `null`, grouping is read-only.
  final ValueChanged<MzGroupingChange>? onGroupingChanged;

  /// Callback called when the user expands or collapses a group via tap,
  /// keyboard (Enter, Space, Left, or Right), or semantics action.
  ///
  /// Never called for programmatic collapse changes supplied by the delegate.
  /// When `null`, group rows do not toggle on interaction.
  final ValueChanged<MzExpansionChange>? onExpansionChanged;

  Object get _fields => (
    groupRowBuilder == null,
    footerBuilder == null,
    onGroupingChanged == null,
    onExpansionChanged == null,
    pinned,
    pinFooters,
    pinning,
    decoration,
    spacing,
  );

  @override
  bool operator ==(Object other) =>
      other is MzTableGrouping &&
      other._fields == _fields &&
      listEquals(other.groupedColumns, groupedColumns);

  @override
  int get hashCode => Object.hash(_fields, Object.hashAll(groupedColumns));

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    void has(String n, Function? f) =>
        a(ObjectFlagProperty<Function>.has(n, f));
    has('groupRowBuilder', groupRowBuilder);
    has('footerBuilder', footerBuilder);
    a(DiagnosticsProperty('pinned', pinned, defaultValue: true));
    a(DiagnosticsProperty('pinFooters', pinFooters, defaultValue: false));
    a(
      DiagnosticsProperty(
        'pinning',
        pinning,
        defaultValue: const MzSliverPinning(),
      ),
    );
    a(
      IterableProperty(
        'groupedColumns',
        groupedColumns,
        defaultValue: const [],
      ),
    );
    has('decoration', decoration);
    has('spacing', spacing);
    has('onGroupingChanged', onGroupingChanged);
    has('onExpansionChanged', onExpansionChanged);
  }
}

/// User request to expand or collapse a group, tree node, or row detail panel.
///
/// Delivered to `onExpansionChanged` on [MzTableGrouping], [MzTableTree], and
/// [MzRowDetails].
@immutable
class MzExpansionChange {
  /// Creates an [MzExpansionChange] setting [key] to [expanded].
  const MzExpansionChange(this.key, {required this.expanded});

  /// The stable identifier of the group ([MzTableGroup.key]), tree branch, or
  /// detail row being toggled.
  final Object key;

  /// Whether the target should become expanded (`true`) or collapsed (`false`).
  final bool expanded;

  /// Returns a new set copied from [keys] with [key] added when [expanded] is
  /// `true` or removed when [expanded] is `false`.
  Set<Object> applyTo(Set<Object> keys) =>
      expanded ? {...keys, key} : ({...keys}..remove(key));

  @override
  bool operator ==(Object other) =>
      other is MzExpansionChange &&
      other.key == key &&
      other.expanded == expanded;

  @override
  int get hashCode => Object.hash(key, expanded);

  @override
  String toString() => 'MzExpansionChange($key, expanded: $expanded)';
}

/// User request to update the ordered list of grouped columns, delivered to
/// [MzTableGrouping.onGroupingChanged].
@immutable
class MzGroupingChange {
  /// Creates an [MzGroupingChange] with the requested [columnIds].
  const MzGroupingChange(this.columnIds);

  /// The updated list of grouped column identifiers, outermost first, intended
  /// for [MzTableGrouping.groupedColumns].
  final List<Object> columnIds;

  @override
  bool operator ==(Object other) =>
      other is MzGroupingChange && listEquals(other.columnIds, columnIds);

  @override
  int get hashCode => Object.hashAll(columnIds);

  @override
  String toString() => 'MzGroupingChange($columnIds)';
}

/// Formats the localized display label for [group] using [column]'s formatter
/// and [strings] (falling back to [DefaultMzTableLocalizations]).
@internal
String mzGroupLabelText(
  MzTableGroup group,
  MzColumn? column, [
  MzTableLocalizations? strings,
]) {
  final value =
      column?.format?.call(group.value) ?? MzColumn.defaultFormat(group.value);
  return (strings ?? const DefaultMzTableLocalizations()).groupLabel(
    value,
    group.count,
  );
}

/// Cell-text provider exposing [MzTableGroup.aggregates] formatted per column
/// for default group header rows.
@internal
@immutable
final class MzGroupRowCells extends MzTableRowCellText {
  /// Creates an [MzGroupRowCells] for [group].
  const MzGroupRowCells(this.group);

  /// The group whose aggregate cells are painted.
  final MzTableGroup group;

  @override
  String? textOf(MzColumnPlan plan, MzColumn column, double width) {
    if (column.aggregate == null) return null;
    final value = group.aggregates[column.id];
    return column.format?.call(value) ?? MzColumn.defaultFormat(value);
  }

  @override
  bool operator ==(Object other) =>
      other is MzGroupRowCells && other.group == group;

  @override
  int get hashCode => group.hashCode;
}

/// Descriptor for a single group header row returned by
/// [MzTableDelegate.groupAt].
///
/// Represents the contiguous section of rows sharing [value] in column
/// [columnId], along with its nesting [depth], item [count], collapse state,
/// precomputed [aggregates], and tristate selection state.
///
/// ```dart
/// const group = MzTableGroup(
///   key: 'region:APAC',
///   columnId: 'region',
///   value: 'APAC',
///   depth: 0,
///   count: 42,
///   collapsed: false,
///   aggregates: {'amount': 12500.0},
/// );
/// ```
///
/// See also:
///
///  * [MzTableGrouping], which configures how group rows render and pin.
///  * [MzTableDelegate.groupAt], which supplies instances for group rows.
@immutable
class MzTableGroup {
  /// Creates an [MzTableGroup] describing a group header row.
  const MzTableGroup({
    required this.key,
    required this.columnId,
    required this.value,
    required this.depth,
    required this.count,
    required this.collapsed,
    this.aggregates = const {},
    this.selected = false,
  });

  /// Stable identity of this group, reported in [MzExpansionChange.key].
  final Object key;

  /// The identifier of the grouped column.
  final Object columnId;

  /// The shared column value represented by this group.
  final Object? value;

  /// Zero-based nesting depth (`0` for outermost groups).
  final int depth;

  /// Total number of data items contained in this group, including nested
  /// subgroups.
  final int count;

  /// Whether the group's child rows are currently hidden.
  final bool collapsed;

  /// Precomputed aggregate values for this group keyed by column identifier
  /// for columns declaring [MzColumn.aggregate].
  ///
  /// Defaults to an empty map.
  final Map<Object, Object?> aggregates;

  /// Tristate selection status of the group's rows: `true` when all are
  /// selected, `false` when none are selected, and `null` when partially
  /// selected.
  ///
  /// Defaults to `false`. Rendered in the group row's checkbox when row
  /// checkbox selection is active; toggling it reports through
  /// [MzTableSelection.onChanged].
  final bool? selected;

  Object get _fields =>
      (key, columnId, value, depth, count, collapsed, selected);

  @override
  bool operator ==(Object other) =>
      other is MzTableGroup &&
      other._fields == _fields &&
      mapEquals(other.aggregates, aggregates);

  @override
  int get hashCode => _fields.hashCode;

  @override
  String toString() =>
      'MzTableGroup($key, $columnId: $value, depth: $depth, '
      'count: $count${collapsed ? ', collapsed' : ''})';
}
