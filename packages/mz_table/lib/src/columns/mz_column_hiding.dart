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

/// How a table reports columns the user hides, shows, minimizes or opens
/// again (`MzSliverTable.columnHiding`): a tap on a minimized column's
/// strip, the column panel's and the chooser's checkboxes and the column
/// menu's "Hide" and "Minimize" all call [onChanged].
///
/// Like `Checkbox.onChanged`, it reports what the user asked for; a change
/// the app makes is not reported back. The columns are the app's
/// (`MzColumn.hidden`, `MzColumn.minimized`): it keeps a change by passing
/// columns with it ([MzColumnHidingChange.applyTo]). Without [onChanged]
/// nothing hides or opens from the table.
@immutable
class MzColumnHiding with Diagnosticable {
  /// Column hiding settings.
  const MzColumnHiding({this.onChanged});

  /// Called with each [MzColumnVisibilityChange] and
  /// [MzColumnMinimizeChange] the user asks for, read from the table's
  /// widget when the user asks.
  final ValueChanged<MzColumnHidingChange>? onChanged;

  /// Reports that the user asked column [id] of [plan] to show or hide;
  /// returns whether that changes what shows.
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

  /// Reports that the user asked column [id] of [plan] to minimize or open
  /// (a null [minimized] flips it); returns whether that changes what
  /// shows.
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

/// A change of which columns show ([MzColumnHiding.onChanged]): an
/// [MzColumnVisibilityChange] or an [MzColumnMinimizeChange]. Open (not
/// sealed), as Flutter's `ScrollNotification` is.
@immutable
abstract class MzColumnHidingChange {
  /// A change of the columns [columnIds].
  const MzColumnHidingChange(this.columnIds);

  /// The ids of the columns that changed.
  final List<Object> columnIds;

  /// [columns] with this change: a pure function, as
  /// `TextEditingDelta.apply` is. Groups are kept, and nodes it does not
  /// change stay the same objects.
  List<MzColumnNode> applyTo(List<MzColumnNode> columns);
}

/// The user hid or showed columns ([MzColumnHiding.onChanged]).
class MzColumnVisibilityChange extends MzColumnHidingChange {
  /// [columnIds] now show ([visible]) or are hidden.
  const MzColumnVisibilityChange(super.columnIds, {required this.visible});

  /// Whether the columns show now.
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

/// The user minimized columns to strips or opened them again
/// ([MzColumnHiding.onChanged]).
class MzColumnMinimizeChange extends MzColumnHidingChange {
  /// [columnIds] are now [minimized], or open.
  const MzColumnMinimizeChange(super.columnIds, {required this.minimized});

  /// Whether the columns are minimized now.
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

/// The table State's part for minimized columns' strips (§2.19): a tap on
/// a strip opens its column, as `EditableTextState` mixes in the roles it
/// plays. A column the app minimized is reported
/// ([MzColumnHiding.setMinimized]); one the pin budget minimized opens as
/// screen state ([budgetOpened]): the budget minimizes the other columns
/// first, the latest opened last of all.
///
/// The column sessions' base: the resize and the move sessions are on it.
/// It reads the table's settings from its widget, as
/// `MzColumnMenuHost.hasColumnMenu` does, and holds the drag preview the
/// plan reads ([columnPreview]); the State gives the plan and the width
/// its rows lay out at.
@internal
mixin MzColumnStripSession on State<MzSliverTable> {
  /// The table's column hiding (`MzSliverTable.columnHiding`).
  MzColumnHiding? get columnHiding => widget.columnHiding;

  /// The table's column resizing (`MzSliverTable.columnResizing`): a strip
  /// that opens with no room makes it from the columns beside it.
  MzColumnResizing? get columnResizing => widget.columnResizing;

  /// The drag preview the plan reads ([MzColumnPlan.preview]): a resize's
  /// or a move's widths, strips and order until it ends. Screen state, the
  /// State's for its life, so the plan keeps its identity as it changes.
  final ValueNotifier<MzColumnPreview?> columnPreview = ValueNotifier(null);

  @override
  void dispose() {
    columnPreview.dispose();
    super.dispose();
  }

  /// The column plan the rows lay out with.
  @protected
  MzColumnPlan get columnPlan;

  /// The width the table's rows lay out at; null before its first layout
  /// (a chained resize's end and the body's restore).
  @protected
  double? get columnsWidth;

  /// Whether a column resize drag is active (implemented by
  /// `MzColumnResizeSession`).
  @protected
  bool get isResizingColumn;

  /// Whether a column reorder drag is active (implemented by
  /// `MzColumnMoveSession`).
  @protected
  bool get isMovingColumn;

  /// Makes the [columnPlan] again from the table's inputs, [budgetOpened]
  /// among them (inside a `setState`); true when it made a new one.
  @protected
  bool resolveColumnPlan();

  /// The budget-minimized columns the user opened from their strips, the
  /// latest last: screen state the plan takes
  /// ([MzColumnPlan.budgetOpened]).
  List<Object> get budgetOpened => _budgetOpened;
  List<Object> _budgetOpened = const [];

  /// Whether column [id] shows as a strip now.
  bool isStrip(Object? id) => isStripIn(columnPlan, columnsWidth, id);

  /// Whether a tap on a strip may open its column ([tapsStrips]).
  bool get stripsTap => tapsStrips(columnPlan);

  /// Opens column [id] from its strip ([openStripIn]).
  bool openStrip(Object id) => openStripIn(columnPlan, columnsWidth, id);

  /// Whether column [id] of [plan] shows as a strip now, at the rows'
  /// [width] (null before the table's layout).
  static bool isStripIn(MzColumnPlan plan, double? width, Object? id) {
    if (id == null) return false;
    if (plan.isMinimized(id)) return true;
    return width != null && plan.solve(width).budgetMinimizedIds.contains(id);
  }

  /// Whether a tap on a strip of [plan] may open its column: the app
  /// reports its minimized columns, or the pin budget may minimize some.
  bool tapsStrips(MzColumnPlan plan) =>
      widget.columnHiding?.onChanged != null ||
      (plan.pinBudget?.minimizeFirst ?? false);

  /// Opens column [id] of [plan] from its strip (a tap, a screen reader's
  /// tap) at the rows' [width]; returns whether [id] is a strip, which
  /// takes the tap.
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

  /// When the budget still minimizes [id] of [plan] once it is opened (no
  /// other column of its side can be minimized), the resizable pinned
  /// columns outside it on its side give up the width it needs, nearest
  /// first: reported to `MzSliverTable.columnResizing` as an
  /// [MzColumnResizeEnd] for [MzColumnResizeReason.restore]; the app's
  /// widths open it.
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

  /// The width [column] opens at: its spec's.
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
