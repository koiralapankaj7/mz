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
import 'package:mz_table/src/theme/mz_table_slots.dart';

// ============================================================================
// Columns tool panel
// ============================================================================
//
// Every column in display order with its visibility, position, pin and
// grouping, editable in one place beside the table. Every change is
// reported to the callbacks of the settings it is given, the table's; the
// app's columns change it.

/// Builds the contents of a columns tool panel from [details].
typedef MzColumnPanelBuilder = Widget Function(
  BuildContext context,
  MzColumnPanelDetails details,
);

/// Shows a side sheet built by [MzSideSheetDetails.builder]
/// (`MzTableSlots.showSideSheet`); completes when it closes.
typedef MzShowSideSheet = Future<void> Function(
  BuildContext context,
  MzSideSheetDetails details,
);

/// What a side sheet shows ([MzShowSideSheet]): its title, for semantics
/// and its barrier, and its contents, given the sheet's close callback.
@immutable
class MzSideSheetDetails {
  /// A sheet titled [title] showing what [builder] builds.
  const MzSideSheetDetails({required this.title, required this.builder});

  /// Localized title, for semantics and the sheet's barrier label.
  final String title;

  /// Builds the sheet's contents; given a close callback.
  final Widget Function(BuildContext context, VoidCallback close) builder;
}

/// Opens a columns tool panel ([MzColumnPanel]) in a side sheet, as
/// `showDialog` opens a dialog; completes when it closes. [builder] makes
/// the panel, given the sheet's close callback (for
/// [MzColumnPanel.onClose]): build it from the app's columns and settings,
/// under a `ListenableBuilder` of the app's data, so the open sheet shows
/// the changes it reports once the app applies them, as a dialog's
/// content follows its model. The sheet is the `MzTableSlots.showSideSheet`
/// in scope at [context] (none without one; `MzMaterialTableTheme` gives
/// Material's), and the panel's look the `MzTableSlots.columnPanelBuilder`,
/// which the sheet carries.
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

/// What a columns tool panel shows and changes ([MzColumnPanel.builder]).
/// A snapshot: the panel is rebuilt with new details whenever the columns
/// or the grouping change.
@immutable
class MzColumnPanelDetails {
  /// Creates columns panel details.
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
  });

  /// Localized title ([MzTableLocalizations.columns]).
  final String title;

  /// Every leaf column, hidden ones included, in display order.
  final List<MzColumn> columns;

  /// Whether the column with an id is shown (not `MzColumn.hidden`).
  final bool Function(Object id) isVisible;

  /// Shows or hides the column with an id; null when the table reports
  /// no hiding (`MzColumnHiding.onChanged`), and the panel shows no
  /// visibility toggles.
  final void Function(Object id, {required bool visible})? setVisible;

  /// The pin of the column with an id.
  final MzColumnPin Function(Object id) pinOf;

  /// Pins the column with an id: [MzColumnPin.leading],
  /// [MzColumnPin.trailing] or [MzColumnPin.none]; null when the table
  /// reports no pins (`MzTablePinning.onPinChanged`), and the panel shows
  /// no pin choice.
  final void Function(Object id, MzColumnPin pin)? setPin;

  /// Whether the column with an id can move (`MzColumn.actions`).
  final bool Function(Object id) canMove;

  /// Moves the column with an id to an index of [columns]: reported to
  /// `MzColumnReordering.onReorder` (nothing without it).
  final void Function(Object id, int toIndex) move;

  /// Whether rows can be grouped by the column with an id.
  final bool Function(Object id) canGroup;

  /// Whether rows are grouped by the column with an id.
  final bool Function(Object id) isGrouped;

  /// Groups (appended last) or ungroups rows by the column with an id:
  /// reported to `MzTableGrouping.onGroupingChanged` (nothing without
  /// it).
  final void Function(Object id, {required bool grouped}) setGrouped;

  /// Closes the sheet the panel is shown in; null when embedded.
  final VoidCallback? onClose;
}

/// The columns tool panel of a table: every column in display order
/// with a visibility toggle, a move, a pin choice (start, end, none) and a
/// group-by toggle, as [builder] lays them out from the
/// [MzColumnPanelDetails]. Embed it in a side bar next to the table.
///
/// A controlled widget, as a `Checkbox` with `value` and `onChanged`, or a
/// `ReorderableListView` with `onReorder`: it shows the app's [columns]
/// (the list the table gets, `MzSliverTable.columns`) and reports each
/// change the user asks for through the settings the table gets, with the
/// events the table's own header reports: [hiding]'s `onChanged`,
/// [pinning]'s `onPinChanged`, [reordering]'s `onReorder` and
/// [grouping]'s `onGroupingChanged`. A control is offered only where its
/// callback is set. The app applies the change and builds the panel and
/// the table with the new columns; the panel keeps nothing.
class MzColumnPanel extends StatelessWidget {
  /// Creates a columns panel for [columns].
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

  /// The app's columns, the ones the table beside the panel gets
  /// (`MzSliverTable.columns`): pass the same list to both, the way a
  /// `TabBar` and a `TabBarView` both get their tabs from the parent.
  final List<MzColumnNode> columns;

  /// Lays the panel out from its details, as `RawAutocomplete` takes its
  /// `optionsViewBuilder`; the `MzTableSlots.columnPanelBuilder` in scope
  /// when null (Material's under `MzMaterialTableTheme`), else nothing.
  final MzColumnPanelBuilder? builder;

  /// The table's column hiding (`MzSliverTable.columnHiding`): the
  /// visibility toggles report through its `onChanged`; none without it.
  final MzColumnHiding? hiding;

  /// The table's pin settings (`MzSliverTable.pinning`): the pin choice
  /// reports through its `onPinChanged`; no choice without it.
  final MzTablePinning? pinning;

  /// The table's column reordering (`MzSliverTable.columnReordering`): a
  /// move reports through its `onReorder`; columns stay without it.
  final MzColumnReordering? reordering;

  /// The table's grouping (`MzSliverTable.grouping`): the group toggles
  /// show its `groupedColumns` and report through its
  /// `onGroupingChanged`; none without it.
  final MzTableGrouping? grouping;

  /// Closes the enclosing sheet; shows a close action when set.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final builder =
        this.builder ?? MzTableSlots.maybeOf(context)?.columnPanelBuilder;
    if (builder == null) return const SizedBox.shrink();
    return builder(context, _details(MzTableLocalizations.of(context).columns));
  }

  /// The panel's details, titled [title]: what [builder] lays out.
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
