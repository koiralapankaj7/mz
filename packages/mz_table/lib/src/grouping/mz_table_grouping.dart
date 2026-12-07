/// @docImport 'package:mz_slivers/mz_slivers.dart';
/// @docImport 'package:mz_table/src/columns/mz_column.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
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
// footers, and gives each its group (groupAt). The table
// draws them: the default group row (expand marker, "value (count)" label
// spanning the columns up to the first aggregate, the aggregates), stuck or
// scrolling, with section decorations and spacing from the groups, and
// reports what the person asks for: a group toggled (onExpansionChanged)
// and a column grouped or ungrouped (onGroupingChanged). It stores nothing
// and never groups rows itself, as `DataRow.selected` is the app's.

/// Builds the row of the group at [index] of the table's delegate; null
/// builds the table's default group row.
typedef MzTableGroupRowBuilder = Widget? Function(
  BuildContext context,
  int index,
  MzTableGroup group,
);

/// Builds the group footer row at [index] of the table's delegate, for
/// [group] when the delegate tells it; null leaves the row to the
/// delegate's [MzTableDelegate.buildSpecialRow].
typedef MzTableGroupFooterBuilder = Widget? Function(
  BuildContext context,
  int index,
  MzTableGroup? group,
);

/// The group rows of an [MzSliverTable] or [MzTable]: how they look and
/// stick, and what a tap on one reports.
///
/// The rows come grouped from the delegate ([MzTableDelegate.rowKindAt],
/// [MzTableDelegate.groupAt]); the table only draws them. A tap on a group
/// row calls [onExpansionChanged] with the group's key, and the app
/// collapses or expands it in its rows.
///
/// ```dart
/// MzTable(
///   delegate: groupedOrders,          // rowKindAt + groupAt
///   columns: columns,
///   grouping: MzTableGrouping(
///     groupedColumns: _groupBy,
///     onExpansionChanged: (change) =>
///         setState(() => _open = change.applyTo(_open)),
///     decoration: (group) => MzGroupDecoration.card(),
///   ),
/// )
/// ```
@immutable
class MzTableGrouping with Diagnosticable {
  /// Group row settings; all optional.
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

  /// Builds a group row; null (or a null result) builds the default row:
  /// the expand marker and "value (count)" label (indented by the group's
  /// depth) across the columns up to the first one with an aggregate, then
  /// the aggregates ([MzTableGroup.aggregates]) in their columns.
  final MzTableGroupRowBuilder? groupRowBuilder;

  /// Builds the group footer rows ([MzTableRowKind.groupFooter]); null
  /// leaves them to the delegate.
  final MzTableGroupFooterBuilder? footerBuilder;

  /// Whether group rows stay under the header while their rows scroll
  /// (nested groups stick as a chain).
  final bool pinned;

  /// Whether a group's footer row stays at the bottom while the group's
  /// rows scroll; the delegate then tells each row's footer
  /// ([MzTableDelegate.groupEndOf]).
  final bool pinFooters;

  /// How the pinned rows hold and let go ([MzSliverPinning]); by default
  /// they clip the rows that scroll under them.
  final MzSliverPinning pinning;

  /// The decoration of each group: a rail, an inset card, a tint behind
  /// the group row and its rows ([MzGroupDecoration]); null leaves groups
  /// plain. Painted by the list behind the rows, one painter per group in
  /// view.
  final MzGroupDecorationBuilder? decoration;

  /// The space around each group's parts ([MzSectionSpacing]); null adds
  /// none.
  final MzGroupSpacingBuilder? spacing;

  /// The ids of the columns the rows are grouped by, outermost first.
  final List<Object> groupedColumns;

  /// Called with the new grouped column ids when the person groups by a
  /// column, ungroups or reorders the grouping; the app groups its rows
  /// and gives the new [groupedColumns]. Null makes the grouping
  /// read-only.
  final ValueChanged<MzGroupingChange>? onGroupingChanged;

  /// Called when the user opens or closes a group: a tap on its row,
  /// Enter, Space or Left / Right, a screen reader's expand or collapse.
  /// Never for folds the app gives. Null leaves group rows inert. Read
  /// when the user acts, not compared, as
  /// `ExpansionTile.onExpansionChanged` is.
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

/// A group, tree branch or row detail the user opened or closed
/// (`onExpansionChanged` of [MzTableGrouping], `MzTableTree` and
/// `MzRowDetails`), as `ExpansionTile.onExpansionChanged` tells it.
@immutable
class MzExpansionChange {
  /// The section or row keyed [key] asked [expanded].
  const MzExpansionChange(this.key, {required this.expanded});

  /// The group's section key, or the branch's or detail row's row key.
  final Object key;

  /// Whether it is to show open.
  final bool expanded;

  /// The open keys [keys] with this change: a new set.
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

/// The columns the user grouped the rows by, outermost first
/// ([MzTableGrouping.onGroupingChanged]).
@immutable
class MzGroupingChange {
  /// The grouping by [columnIds].
  const MzGroupingChange(this.columnIds);

  /// The grouped column ids, outermost first: the new
  /// [MzTableGrouping.groupedColumns].
  final List<Object> columnIds;

  @override
  bool operator ==(Object other) =>
      other is MzGroupingChange && listEquals(other.columnIds, columnIds);

  @override
  int get hashCode => Object.hashAll(columnIds);

  @override
  String toString() => 'MzGroupingChange($columnIds)';
}

/// The label of [group] ([MzTableLocalizations.groupLabel]), the value
/// formatted by [column]; English words when [strings] is null.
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

/// The aggregates of a default group row: [group]'s
/// ([MzTableGroup.aggregates]) in the columns that have one, formatted by
/// each column; `==` by group, as `RenderParagraph` compares its span.
@internal
@immutable
final class MzGroupRowCells extends MzTableRowCellText {
  /// The cells of [group]'s row.
  const MzGroupRowCells(this.group);

  /// The group the row shows.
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

/// A group header row: the rows sharing a grouped column's [value].
@immutable
class MzTableGroup {
  /// Creates a group header row.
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

  /// Stable identity, reported in `MzExpansionChange.key`.
  final Object key;

  /// The grouped column.
  final Object columnId;

  /// The shared value.
  final Object? value;

  /// Nesting level, 0 for the outermost grouping.
  final int depth;

  /// Number of items in the group (nested groups included).
  final int count;

  /// Whether the group's rows are hidden.
  final bool collapsed;

  /// Aggregates of the group's items by column id ([MzColumn.aggregate]).
  final Map<Object, Object?> aggregates;

  /// Whether all (true), none (false) or some (null) of the group's rows
  /// are selected, as a tristate `Checkbox.value`: the app's selection,
  /// which the group row's checkbox shows in a table that selects rows
  /// with a checkbox column. A tap on it asks for the group's rows (or for
  /// none of them when all are selected) through the selection's
  /// `onChanged`.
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
