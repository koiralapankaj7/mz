/// @docImport 'package:mz_table/material.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_hiding.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_reordering.dart';
import 'package:mz_table/src/grouping/mz_table_group_panel.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';

// ============================================================================
// Columns tool panel
// ============================================================================
//
// Every column in display order with its visibility, position, pin and
// grouping, editable in one place beside the table. Every change is
// reported to the callbacks of the settings it is given, the table's; the
// app's columns change it.

/// Signature for a builder that constructs the UI of an [MzColumnPanel] from
/// [details].
typedef MzColumnPanelBuilder = Widget Function(
  BuildContext context,
  MzColumnPanelDetails details,
);

/// Signature for a slot function ([MzTableSlots.showSideSheet]) that presents
/// a side sheet described by [details] and completes when the sheet closes.
typedef MzShowSideSheet = Future<void> Function(
  BuildContext context,
  MzSideSheetDetails details,
);

/// Configuration passed to an [MzShowSideSheet] slot describing the side
/// sheet's localized [title] and content [builder].
@immutable
class MzSideSheetDetails {
  /// Creates an [MzSideSheetDetails] with the given [title] and [builder].
  const MzSideSheetDetails({required this.title, required this.builder});

  /// The localized title used for semantics and the sheet's modal barrier
  /// label.
  final String title;

  /// Builder that creates the sheet's content widget, receiving a `close`
  /// callback to dismiss the sheet.
  final Widget Function(BuildContext context, VoidCallback close) builder;
}

/// Displays an [MzColumnPanel] inside a side sheet using the ambient
/// [MzTableSlots.showSideSheet] slot.
///
/// Returns a [Future] that completes when the sheet is dismissed. If no
/// [MzTableSlots.showSideSheet] slot is present in [context] (for example when
/// no [MzMaterialTableTheme] or custom [MzTableSlots] is in scope), this
/// returns an already-completed future without presenting a sheet.
///
/// The [builder] callback receives the sheet's `close` callback (suitable for
/// [MzColumnPanel.onClose]). Building the panel inside a [ListenableBuilder]
/// or stateful wrapper lets the open sheet reflect updated column state as
/// changes are applied.
///
/// ```dart
/// await showMzColumnPanel(
///   context: context,
///   builder: (context, close) => MzColumnPanel(
///     columns: columns,
///     hiding: columnHiding,
///     pinning: pinning,
///     reordering: columnReordering,
///     onClose: close,
///   ),
/// );
/// ```
///
/// See also:
///
///  * [MzColumnPanel], the widget typically returned by [builder].
///  * [MzTableSlots.showSideSheet], the slot called to present the sheet.
///  * [MzTableSlots.columnPanelBuilder], the default builder for the panel's
///    body.
Future<void> showMzColumnPanel({
  required BuildContext context,
  required Widget Function(BuildContext context, VoidCallback close) builder,
}) {
  final slot = MzTableSlots.maybeOf(context)?.showSideSheet;
  if (slot == null) return Future<void>.value();
  return slot(
    context,
    MzSideSheetDetails(
      title: MzTableLocalizations.of(context).columns,
      builder: builder,
    ),
  );
}

/// Snapshot of column state and action callbacks provided to an
/// [MzColumnPanelBuilder].
///
/// Rebuilt whenever the panel's columns or feature configurations change.
///
/// See also:
///
///  * [MzColumnPanel], which constructs these details from its configuration.
///  * [MzColumnPanelBuilder], which consumes these details.
@immutable
class MzColumnPanelDetails {
  /// Creates an [MzColumnPanelDetails] snapshot.
  const MzColumnPanelDetails({
    required this.title,
    required this.columns,
    required this.isVisible,
    required this.setVisible,
    required this.pinOf,
    required this.setPin,
    required this.canMove,
    required this.move,
    required this.canGroup,
    required this.isGrouped,
    required this.setGrouped,
    this.onClose,
  }) : _totalVisibleCount = null;

  const MzColumnPanelDetails._({
    required this.title,
    required this.columns,
    required this.isVisible,
    required this.setVisible,
    required this.pinOf,
    required this.setPin,
    required this.canMove,
    required this.move,
    required this.canGroup,
    required this.isGrouped,
    required this.setGrouped,
    required this.onClose,
    required this._totalVisibleCount,
  });

  final int? _totalVisibleCount;

  /// The localized panel title from [MzTableLocalizations.columns].
  final String title;

  /// The unmodifiable list of all leaf columns in declaration order, including
  /// hidden columns.
  final List<MzColumn> columns;

  /// Predicate that returns whether the column with the given id is visible
  /// (not [MzColumn.hidden]).
  final bool Function(Object id) isVisible;

  /// Callback that requests showing or hiding the column with the given id.
  ///
  /// When `null`, [MzColumnHiding.onChanged] is not configured and the panel
  /// omits visibility toggles.
  final void Function(Object id, {required bool visible})? setVisible;

  /// Function that returns the resolved [MzColumnPin] of the column with the
  /// given id.
  final MzColumnPin Function(Object id) pinOf;

  /// Callback that requests changing the [MzColumnPin] of the column with the
  /// given id.
  ///
  /// When `null`, [MzTablePinning.onPinChanged] is not configured and the panel
  /// omits pin controls.
  final void Function(Object id, MzColumnPin pin)? setPin;

  /// Predicate that returns whether the column with the given id can be
  /// reordered.
  final bool Function(Object id) canMove;

  /// Callback that moves the column with the given id to `toIndex` in
  /// [columns], reporting through [MzColumnReordering.onReorder].
  ///
  /// Does nothing when column reordering is not configured or the column does
  /// not permit [MzColumnAction.reorder].
  final void Function(Object id, int toIndex) move;

  /// Predicate that returns whether rows can be grouped by the column with the
  /// given id.
  final bool Function(Object id) canGroup;

  /// Predicate that returns whether rows are currently grouped by the column
  /// with the given id.
  final bool Function(Object id) isGrouped;

  /// Callback that appends or removes the column with the given id from row
  /// grouping, reporting through [MzTableGrouping.onGroupingChanged].
  ///
  /// Does nothing when grouping changes are not configured or the column
  /// cannot be grouped.
  final void Function(Object id, {required bool grouped}) setGrouped;

  /// Callback that closes the enclosing side sheet, or `null` when the panel is
  /// embedded inline.
  final VoidCallback? onClose;

  /// Number of visible columns across the full table, falling back to the
  /// visible count in [columns] when not filtered.
  int get visibleCount =>
      _totalVisibleCount ?? columns.where((c) => isVisible(c.id)).length;

  /// Returns a copy of these details narrowed to [columns] while preserving
  /// [visibleCount] (or [totalVisibleCount] when given), remapping [move]
  /// target indices from [columns] back into this snapshot's column order, and
  /// optionally replacing [title].
  MzColumnPanelDetails filtered(
    List<MzColumn> columns, {
    int? totalVisibleCount,
    String? title,
  }) {
    final next = List<MzColumn>.unmodifiable(columns);
    final full = this.columns;
    return MzColumnPanelDetails._(
      title: title ?? this.title,
      columns: next,
      isVisible: isVisible,
      setVisible: setVisible,
      pinOf: pinOf,
      setPin: setPin,
      canMove: canMove,
      move: (id, toIndex) {
        if (next.isEmpty) return;
        final targetId = next[toIndex.clamp(0, next.length - 1)].id;
        final fullTo = full.indexWhere((c) => c.id == targetId);
        if (fullTo >= 0) move(id, fullTo);
      },
      canGroup: canGroup,
      isGrouped: isGrouped,
      setGrouped: setGrouped,
      onClose: onClose,
      totalVisibleCount: totalVisibleCount ?? visibleCount,
    );
  }
}

/// A controlled tool panel for managing a table's column visibility, order,
/// pinning, and row grouping in one place.
///
/// The panel renders all leaf columns from [columns] (the same list passed to
/// [MzSliverTable.columns]) using [builder] or the ambient
/// [MzTableSlots.columnPanelBuilder]. When neither is present, the panel
/// renders [SizedBox.shrink].
///
/// Each interactive control is enabled only when its corresponding feature
/// configuration provides a change callback: [hiding] (`onChanged`), [pinning]
/// (`onPinChanged`), [reordering] (`onReorder`), and [grouping]
/// (`onGroupingChanged`). The panel holds no internal column state; the
/// application applies reported changes and rebuilds both the table and the
/// panel.
///
/// ```dart
/// Row(
///   children: [
///     Expanded(
///       child: MzTable(
///         delegate: delegate,
///         columns: columns,
///         columnHiding: hiding,
///         pinning: pinning,
///         columnReordering: reordering,
///       ),
///     ),
///     SizedBox(
///       width: 280,
///       child: MzColumnPanel(
///         columns: columns,
///         hiding: hiding,
///         pinning: pinning,
///         reordering: reordering,
///       ),
///     ),
///   ],
/// )
/// ```
///
/// See also:
///
///  * [showMzColumnPanel], which presents an [MzColumnPanel] in a side sheet.
///  * [MzColumnPanelDetails], the snapshot passed to [builder].
///  * [MzTableSlots.columnPanelBuilder], which supplies the default panel UI.
class MzColumnPanel extends StatelessWidget {
  /// Creates an [MzColumnPanel] for [columns].
  const MzColumnPanel({
    required this.columns,
    super.key,
    this.builder,
    this.hiding,
    this.pinning,
    this.reordering,
    this.grouping,
    this.onClose,
  });

  /// The column tree shared with the table ([MzSliverTable.columns]).
  final List<MzColumnNode> columns;

  /// Builder that lays out the panel from its [MzColumnPanelDetails].
  ///
  /// When `null`, falls back to [MzTableSlots.columnPanelBuilder] from the
  /// ambient [MzTableSlots] (provided by [MzMaterialTableTheme]), or renders
  /// [SizedBox.shrink] if no slot builder is in scope.
  final MzColumnPanelBuilder? builder;

  /// The table's column hiding configuration ([MzSliverTable.columnHiding]).
  ///
  /// Visibility toggles report through [MzColumnHiding.onChanged]; omitted when
  /// `null` or when [MzColumnHiding.onChanged] is `null`.
  final MzColumnHiding? hiding;

  /// The table's pinning configuration ([MzSliverTable.pinning]).
  ///
  /// Pin controls report through [MzTablePinning.onPinChanged]; omitted when
  /// `null` or when [MzTablePinning.onPinChanged] is `null`.
  final MzTablePinning? pinning;

  /// The table's column reordering configuration
  /// ([MzSliverTable.columnReordering]).
  ///
  /// Column moves report through [MzColumnReordering.onReorder]; disabled when
  /// `null`.
  final MzColumnReordering? reordering;

  /// The table's row grouping configuration ([MzSliverTable.grouping]).
  ///
  /// Group toggles reflect [MzTableGrouping.groupedColumns] and report through
  /// [MzTableGrouping.onGroupingChanged]; omitted when `null` or when
  /// [MzTableGrouping.onGroupingChanged] is `null`.
  final MzTableGrouping? grouping;

  /// Callback that dismisses the enclosing side sheet.
  ///
  /// When non-null, panel builders typically display a close button.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final builder =
        this.builder ?? MzTableSlots.maybeOf(context)?.columnPanelBuilder;
    if (builder == null) return const SizedBox.shrink();
    return mzWrapTableSemantics(
      context,
      target: (scopeId) => MzTableColumnPanelTarget(scopeId: scopeId),
      child: builder(
        context,
        _details(MzTableLocalizations.of(context).columns),
      ),
    );
  }

  // Builds the snapshot of column state and callbacks passed to the builder.
  MzColumnPanelDetails _details(String title) {
    // A plan of the app's columns gives their order and pins.
    final plan = MzColumnPlan(columns, pinning: pinning);
    final order = mzLeafOrder(plan);
    final moves = reordering != null;
    final groups = grouping?.onGroupingChanged != null;
    bool groupsCol(Object id) =>
        MzTableGroupPanel.groups(grouping, plan.columnById(id));
    return MzColumnPanelDetails(
      title: title,
      columns: plan.allLeaves,
      isVisible: (id) => !(plan.columnById(id)?.hidden ?? true),
      setVisible: hiding?.onChanged == null
          ? null
          : (id, {required visible}) =>
                hiding!.setVisible(plan, id, visible: visible),
      pinOf: (id) => switch (plan.columnById(id)) {
        final c? => plan.pinOf(c),
        null => .none,
      },
      setPin: pinning?.onPinChanged == null
          ? null
          : (id, pin) {
              final c = plan.columnById(id);
              if (c == null || !c.can(.pin) || plan.pinOf(c) == pin) return;
              pinning!.onPinChanged!(MzColumnPinChange({id: pin}));
            },
      canMove: (id) => moves && (plan.columnById(id)?.can(.reorder) ?? false),
      move: (id, toIndex) {
        final c = plan.columnById(id);
        if (!moves || c == null || !c.can(.reorder)) return;
        final from = order.indexOf(id);
        final to = toIndex.clamp(0, order.length - 1);
        if (from == to) return;
        final moved = [...order]
          ..removeAt(from)
          ..insert(to, id);
        reordering!.onReorder(
          MzColumnReorderEnd(
            columnId: id,
            from: from,
            to: to,
            pin: plan.pinOf(c),
            order: .unmodifiable(moved),
          ),
        );
      },
      canGroup: (id) => groups && groupsCol(id),
      isGrouped: (id) => grouping?.groupedColumns.contains(id) ?? false,
      setGrouped: (id, {required grouped}) {
        if (!groups || (grouped && !groupsCol(id))) return;
        final next = [
          for (final other in grouping!.groupedColumns)
            if (other != id) other,
          if (grouped) id,
        ];
        if (!listEquals(next, grouping!.groupedColumns)) {
          grouping!.onGroupingChanged!(MzGroupingChange(.unmodifiable(next)));
        }
      },
      onClose: onClose,
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IterableProperty<MzColumnNode>('columns', columns))
      ..add(ObjectFlagProperty<Function>.has('builder', builder))
      ..add(DiagnosticsProperty('hiding', hiding, defaultValue: null))
      ..add(DiagnosticsProperty('pinning', pinning, defaultValue: null))
      ..add(DiagnosticsProperty('reordering', reordering, defaultValue: null))
      ..add(DiagnosticsProperty('grouping', grouping, defaultValue: null))
      ..add(ObjectFlagProperty<Function>.has('onClose', onClose));
  }
}
