/// @docImport 'package:flutter/services.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_menu.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_panel.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_reordering.dart';
/// @docImport 'package:mz_table/src/pinning/mz_pin_budget.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_resizing.dart';
import 'package:mz_table/src/columns/mz_column_width.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';

// ============================================================================
// Column hiding: hide and minimize, from the column menu, the panels and a
// tap on a minimized column's strip.
// ============================================================================

/// Configuration for hiding, showing, minimizing, and restoring columns in an
/// [MzTable] or [MzSliverTable].
///
/// Tapping a minimized column strip, toggling checkboxes in an [MzColumnPanel]
/// or column chooser, and choosing "Hide" or "Minimize" in an [MzColumnMenu]
/// all report through [onChanged].
///
/// The table does not mutate column visibility itself: [onChanged] reports
/// user-initiated requests only, and programmatic updates to [MzColumn.hidden]
/// or [MzColumn.minimized] are not echoed back. The application applies a
/// reported change by rebuilding with updated columns (for example using
/// [MzColumnHidingChange.applyTo]). When [onChanged] is `null`, user actions
/// cannot hide, show, minimize, or restore application-owned columns.
///
/// ```dart
/// MzTable(
///   delegate: delegate,
///   columns: columns,
///   columnHiding: MzColumnHiding(
///     onChanged: (change) {
///       setState(() {
///         columns = change.applyTo(columns);
///       });
///     },
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzSliverTable.columnHiding], where this configuration is supplied.
///  * [MzColumn.hidden] and [MzColumn.minimized], which hold each column's
///    current visibility and minimized state.
///  * [MzColumnHidingChange], the base class of changes reported to
///    [onChanged].
@immutable
class MzColumnHiding with Diagnosticable {
  /// Creates an [MzColumnHiding] configuration.
  const MzColumnHiding({this.onChanged});

  /// Callback that reports each [MzColumnVisibilityChange] or
  /// [MzColumnMinimizeChange] requested by the user.
  ///
  /// Read from the table widget when the user initiates a change. When `null`,
  /// column hiding and minimizing actions are disabled.
  final ValueChanged<MzColumnHidingChange>? onChanged;

  /// Reports a user request to show or hide column [id] in [plan].
  ///
  /// Returns whether the request was dispatched to [onChanged] (returning
  /// `false` when [onChanged] is `null`, the column is absent, its visibility
  /// already matches [visible], or hiding is disallowed by [MzColumn.actions]).
  @internal
  bool setVisible(MzColumnPlan plan, Object id, {required bool visible}) {
    final column = plan.columnById(id);
    if (onChanged == null ||
        column == null ||
        column.hidden != visible ||
        (!visible && !column.can(.hide))) {
      return false;
    }
    onChanged!(MzColumnVisibilityChange([id], visible: visible));
    return true;
  }

  /// Reports a user request to minimize or restore column [id] in [plan].
  ///
  /// When [minimized] is `null`, toggles the column's current
  /// [MzColumn.minimized] state. Returns whether the request was dispatched to
  /// [onChanged].
  @internal
  bool setMinimized(MzColumnPlan plan, Object id, {bool? minimized}) {
    final column = plan.columnById(id);
    if (onChanged == null || column == null) return false;
    final minimize = minimized ?? !column.minimized;
    if (column.minimized == minimize || (minimize && !column.can(.minimize))) {
      return false;
    }
    onChanged!(MzColumnMinimizeChange([id], minimized: minimize));
    return true;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(ObjectFlagProperty<Function>.has('onChanged', onChanged));
  }
}

/// Base class for column visibility and minimization changes reported to
/// [MzColumnHiding.onChanged].
///
/// Built-in subclasses are [MzColumnVisibilityChange] and
/// [MzColumnMinimizeChange]. This class is intentionally open (not `sealed`),
/// matching [ScrollNotification], so applications can define custom change
/// subtypes.
///
/// See also:
///
///  * [MzColumnVisibilityChange], which hides or shows columns.
///  * [MzColumnMinimizeChange], which minimizes columns to strips or restores
///    them.
@immutable
abstract class MzColumnHidingChange {
  /// Creates an [MzColumnHidingChange] affecting the columns in [columnIds].
  const MzColumnHidingChange(this.columnIds);

  /// The identifiers of the columns affected by this change.
  final List<Object> columnIds;

  /// Returns a new column tree with this change applied to [columns].
  ///
  /// This is a pure transformation, similar to [TextEditingDelta.apply]. Column
  /// groups are preserved, and nodes unaffected by the change retain their
  /// object identity.
  List<MzColumnNode> applyTo(List<MzColumnNode> columns);
}

/// A column hiding change requesting that [columnIds] be shown or hidden.
///
/// Reported through [MzColumnHiding.onChanged].
///
/// See also:
///
///  * [MzColumnMinimizeChange], which minimizes or restores columns.
///  * [MzColumn.hidden], which controls whether a column is hidden.
class MzColumnVisibilityChange extends MzColumnHidingChange {
  /// Creates an [MzColumnVisibilityChange] for [columnIds] with target
  /// visibility [visible].
  const MzColumnVisibilityChange(super.columnIds, {required this.visible});

  /// Whether the columns in [columnIds] are requested to be visible.
  ///
  /// When `true`, matching columns have [MzColumn.hidden] set to `false`; when
  /// `false`, matching columns have [MzColumn.hidden] set to `true`.
  final bool visible;

  @override
  List<MzColumnNode> applyTo(List<MzColumnNode> columns) => mzMapLeaves(
    columns,
    (c) => columnIds.contains(c.id) && c.hidden == visible
        ? c.copyWith(hidden: !visible)
        : c,
  );

  @override
  bool operator ==(Object other) =>
      other is MzColumnVisibilityChange &&
      listEquals(other.columnIds, columnIds) &&
      other.visible == visible;

  @override
  int get hashCode => Object.hash(Object.hashAll(columnIds), visible);

  @override
  String toString() => 'MzColumnVisibilityChange($columnIds, $visible)';
}

/// A column hiding change requesting that [columnIds] be minimized to strips
/// or restored to full width.
///
/// Reported through [MzColumnHiding.onChanged].
///
/// See also:
///
///  * [MzColumnVisibilityChange], which hides or shows columns.
///  * [MzColumn.minimized], which controls whether a column is minimized.
class MzColumnMinimizeChange extends MzColumnHidingChange {
  /// Creates an [MzColumnMinimizeChange] for [columnIds] with target
  /// [minimized] state.
  const MzColumnMinimizeChange(super.columnIds, {required this.minimized});

  /// Whether the columns in [columnIds] are requested to be minimized.
  ///
  /// When `true`, matching columns collapse to a narrow strip; when `false`,
  /// matching columns restore to their configured [MzColumn.width].
  final bool minimized;

  @override
  List<MzColumnNode> applyTo(List<MzColumnNode> columns) => mzMapLeaves(
    columns,
    (c) => columnIds.contains(c.id) && c.minimized != minimized
        ? c.copyWith(minimized: minimized)
        : c,
  );

  @override
  bool operator ==(Object other) =>
      other is MzColumnMinimizeChange &&
      listEquals(other.columnIds, columnIds) &&
      other.minimized == minimized;

  @override
  int get hashCode => Object.hash(Object.hashAll(columnIds), minimized);

  @override
  String toString() => 'MzColumnMinimizeChange($columnIds, $minimized)';
}

/// State mixin on [MzSliverTable] that manages minimized column strips and
/// holds the shared drag preview notifier for column sessions.
///
/// Tapping a strip opens its column: application-minimized columns report
/// through [MzColumnHiding.setMinimized], whereas columns minimized by an
/// [MzPinBudget] open as transient screen state tracked in [budgetOpened] so
/// the budget minimizes other columns before the most recently opened one.
///
/// Serves as the base mixin for [MzColumnResizeSession] and
/// [MzColumnMoveSession].
@internal
mixin MzColumnStripSession on State<MzSliverTable> {
  /// The table's column hiding configuration ([MzSliverTable.columnHiding]).
  MzColumnHiding? get columnHiding => widget.columnHiding;

  /// The table's column resizing configuration
  /// ([MzSliverTable.columnResizing]).
  ///
  /// Used when opening a budget-minimized strip requires reclaiming width from
  /// outer resizable pinned columns.
  MzColumnResizing? get columnResizing => widget.columnResizing;

  /// Notifier holding the active drag preview read by [MzColumnPlan.preview].
  ///
  /// Owned by this state for its entire lifetime and disposed in [dispose] so
  /// the plan preserves its identity while drag previews update.
  final ValueNotifier<MzColumnPreview?> columnPreview = ValueNotifier(null);

  @override
  void dispose() {
    columnPreview.dispose();
    super.dispose();
  }

  /// The current column plan used to lay out rows.
  @protected
  MzColumnPlan get columnPlan;

  /// The current viewport width at which rows lay out, or `null` before the
  /// first layout.
  @protected
  double? get columnsWidth;

  /// Whether a column resize drag is currently active.
  @protected
  bool get isResizingColumn;

  /// Whether a column reorder drag is currently active.
  @protected
  bool get isMovingColumn;

  /// Recomputes [columnPlan] from the table's current inputs and returns
  /// whether a new plan instance was created.
  @protected
  bool resolveColumnPlan();

  /// The unmodifiable list of budget-minimized column ids opened from their
  /// strips, ordered oldest to most recently opened.
  List<Object> get budgetOpened => _budgetOpened;
  List<Object> _budgetOpened = const [];

  /// Returns whether column [id] currently renders as a minimized strip.
  bool isStrip(Object? id) => isStripIn(columnPlan, columnsWidth, id);

  /// Whether tapping a minimized strip can open its column.
  bool get stripsTap => tapsStrips(columnPlan);

  /// Opens column [id] from its minimized strip and returns whether [id] was a
  /// strip that consumed the tap.
  bool openStrip(Object id) => openStripIn(columnPlan, columnsWidth, id);

  /// Returns whether column [id] in [plan] renders as a minimized strip at
  /// viewport [width] (`null` before initial layout).
  static bool isStripIn(MzColumnPlan plan, double? width, Object? id) {
    if (id == null) return false;
    if (plan.isMinimized(id)) return true;
    return width != null && plan.solve(width).budgetMinimizedIds.contains(id);
  }

  /// Returns whether tapping a minimized strip in [plan] can open its column.
  bool tapsStrips(MzColumnPlan plan) =>
      widget.columnHiding?.onChanged != null ||
      (plan.pinBudget?.minimizeFirst ?? false);

  /// Opens column [id] in [plan] from its minimized strip at viewport [width].
  ///
  /// Returns `true` if [id] was a strip and handled the tap, or `false`
  /// otherwise.
  bool openStripIn(MzColumnPlan plan, double? width, Object id) {
    if (plan.isMinimized(id)) {
      widget.columnHiding?.setMinimized(plan, id, minimized: false);
      return true;
    }
    if (!isStripIn(plan, width, id)) return false;
    setState(() {
      _budgetOpened = List.unmodifiable([
        for (final other in _budgetOpened)
          if (other != id && plan.columnById(other) != null) other,
        id,
      ]);
      resolveColumnPlan();
    });
    _makeRoom(columnPlan, width, id);
    return true;
  }

  // When the budget still minimizes id once it is opened (no other column of
  // its side can be minimized), the resizable pinned columns outside it on its
  // side give up the width it needs, nearest first: reported to
  // MzSliverTable.columnResizing as an MzColumnResizeEnd for
  // MzColumnResizeReason.restore.
  void _makeRoom(MzColumnPlan plan, double? width, Object id) {
    final budget = plan.pinBudget;
    final resizing = widget.columnResizing;
    if (width == null || budget == null || resizing == null) return;
    final solution = plan.solve(width);
    if (!solution.budgetMinimizedIds.contains(id)) return;
    final leading = solution.leadingIds.contains(id);
    final full = _widthOf(plan, plan.columnById(id));
    if (full == null) return;
    final limit = (leading ? budget.maxLeading : budget.maxTrailing)?.resolve(
      width,
    );
    final pinned = leading
        ? solution.leadingPinnedWidth
        : solution.trailingPinnedWidth;
    final minBody = plan.minBodyOf(budget, width);
    final rawRoom = math.min(
      limit == null || !limit.isFinite
          ? double.infinity
          : math.max<double>(0, limit - pinned),
      minBody == null || !minBody.isFinite
          ? double.infinity
          : math.max<double>(
              0,
              width -
                  solution.leadingPinnedWidth -
                  solution.trailingPinnedWidth -
                  minBody,
            ),
    );
    var needed = full - plan.minimizedExtent - (rawRoom.isFinite ? rawRoom : 0);
    final ids = leading ? solution.leadingIds : solution.trailingIds;
    final at = ids.indexOf(id);
    final outer = leading
        ? ids.take(math.max(0, at)).toList().reversed
        : ids.skip(at + 1);
    final widths = <Object, double>{};
    for (final other in outer) {
      if (needed <= 0) break;
      final column = plan.columnById(other);
      final spec = column?.width;
      if (column == null ||
          spec is! MzResizableColumnWidth ||
          !resizing.resizes(column) ||
          isStripIn(plan, width, other)) {
        continue;
      }
      final pixels = solution.widthById[other] ?? spec.clampedInitial;
      final give = math.min(needed, pixels - spec.minExtent);
      if (give <= 0) continue;
      widths[other] = pixels - give;
      needed -= give;
    }
    if (widths.isEmpty) return;
    resizing.onResize(
      MzColumnResizeEnd(
        columnId: id,
        widths: Map.unmodifiable(widths),
        reason: .restore,
        leadingPinnedExtent: solution.leadingPinnedWidth,
        trailingPinnedExtent: solution.trailingPinnedWidth,
        bodyFloor: plan.bodyFloor,
      ),
    );
  }

  // The full width at which column opens, derived from its width spec.
  static double? _widthOf(MzColumnPlan plan, MzColumn? column) =>
      switch (column?.width) {
        final MzFixedColumnWidth w => w.pixels,
        final MzResizableColumnWidth w => w.clampedInitial,
        final MzFitColumnWidth w => MzColumnPlan.fitWidthOf(
          column!,
          w,
          plan.fit,
        ),
        _ => null,
      };
}
