import 'dart:async' show Timer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_gesture_builder.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// Cell tooltips and notes of a table (`MzSliverTable.tooltips`).
///
/// With these settings a painted cell or a widget cell shows, when the
/// mouse rests on it, the keyboard's cursor rests on it (in cell or row
/// focus) or a finger presses it long, in one bubble and each
/// on a line of its own: its column's `MzColumn.tooltip` (or, with
/// `MzColumn.overflowTooltip`, its whole text when it is cut off) and its
/// note (`MzColumn.noteOf`). A painted cell with a note also paints a
/// marker in its top end corner (`MzTableCellThemeData.noteMarkerColor`),
/// and screen readers hear the note and the tooltip in the cell's hint.
///
/// Follows `Tooltip` / `RawTooltip` (widgets/raw_tooltip.dart): each cell
/// waits its own [waitDuration] as the pointer rests on it (as each
/// `Tooltip` waits in its own State), then the table shows one
/// `RawTooltip` at that cell, with its exit and its dismissal (a tap
/// anywhere, as a tooltip is dismissed).
/// Widget cells may also use `Tooltip` in their own builder.
@immutable
class MzCellTooltips with Diagnosticable {
  /// Cell tooltips that show after [waitDuration] (200 ms hover-intent by
  /// default: snappy on rest while keeping pointer sweeps across cells at zero
  /// rebuilds; pass [Duration.zero] for instant tooltips matching Flutter's
  /// `Tooltip`) and, for columns that do not choose
  /// (`MzColumn.overflowTooltip` null), show cut-off text when [overflow].
  const MzCellTooltips({
    this.waitDuration = const Duration(milliseconds: 200),
    this.overflow = false,
  });

  /// How long the pointer or the keyboard's cursor rests in a cell before
  /// its tooltip shows.
  final Duration waitDuration;

  /// Whether cut-off text shows whole in a tooltip in columns that leave
  /// it to the table (`MzColumn.overflowTooltip` null). Text that fits
  /// shows none.
  final bool overflow;

  @override
  bool operator ==(Object other) =>
      other is MzCellTooltips &&
      other.waitDuration == waitDuration &&
      other.overflow == overflow;

  @override
  int get hashCode => Object.hash(waitDuration, overflow);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(
        DiagnosticsProperty(
          'waitDuration',
          waitDuration,
          defaultValue: const Duration(milliseconds: 200),
        ),
      )
      ..add(
        DiagnosticsProperty<bool>('overflow', overflow, defaultValue: false),
      );
  }
}

/// The cell whose tooltip may show: the table's screen state while the
/// pointer is on a cell that has one (or a finger presses it, or a key
/// moved the cursor onto it). A pointer only (A7, [at]): on every build
/// the table finds the row again ([MzScreenPointer.rowIn]) and reads what
/// the cell tells again ([_tipMessage]), as a `Tooltip` in a list item
/// rebuilds with its item; a gone row, or a cell that tells nothing now,
/// shows no tip. The overlay layer puts the anchor over the cell (§2.16 of
/// the design).
@internal
@immutable
class MzCellTip {
  /// The tooltip of the cell [at] points at (its row -1 for the header);
  /// [MzOpenedBy.press] shows it at the press's deadline,
  /// [MzOpenedBy.keys] once the cursor rested there for
  /// `MzCellTooltips.waitDuration`, as a hover's shows (WCAG 1.4.13).
  MzCellTip(this.at);

  /// The cell.
  final MzScreenPointer at;

  /// The key of this tip's `RawTooltip`: a new tip is a new tooltip.
  final GlobalKey<RawTooltipState> key = GlobalKey<RawTooltipState>();
}

/// The `RawTooltip` of a cell's tip ([MzCellTip]): with [showsAtMount]
/// (a key's tip, which mounts as its cell's wait ends) it is visible from
/// its first build, as no mouse rests on the cell to show it; otherwise a
/// `RawTooltip` (the mouse on the cell shows a hover's, a long press's
/// deadline a press's).
class _MzCellTooltip extends RawTooltip {
  /// The tooltip of [tip], over its cell, saying [message] (read as its
  /// slot lays out, [MzTipSlot]), keyed by [tip]: a key's tip
  /// mounts as its cell's wait ends and shows from its first build; on
  /// touch the row's long press shows it (no recognizer of its own).
  _MzCellTooltip.of(MzCellTip tip, String message, {bool visible = true})
    : showsAtMount = tip.at.by == MzOpenedBy.keys,
      super(
        key: tip.key,
        semanticsTooltip: message,
        triggerMode: TooltipTriggerMode.manual,
        positionDelegate: _tipPosition,
        tooltipBuilder: (context, animation) => visible
            ? _cellTip(context, animation, message)
            : const SizedBox.shrink(),
        child: const SizedBox.expand(),
      );

  /// Whether the tooltip shows as it mounts.
  final bool showsAtMount;

  @override
  RawTooltipState createState() => _MzCellTooltipState();
}

class _MzCellTooltipState extends RawTooltipState {
  @override
  void initState() {
    super.initState();
    // Shown in the build that mounts it (its overlay child is shown as
    // the portal attaches, `OverlayPortalController.show`): no turn, no
    // frame waited for.
    if ((widget as _MzCellTooltip).showsAtMount) ensureTooltipVisible();
  }
}

/// Where a cell's tooltip shows: below the cell (above it when it does
/// not fit), clear of it, so the pointer on the cell is not on the bubble.
/// `Tooltip`'s default with the cell's half height as its vertical offset.
Offset _tipPosition(TooltipPositionContext context) => positionDependentBox(
  size: context.overlaySize,
  childSize: context.tooltipSize,
  target: context.target,
  verticalOffset: context.targetSize.height / 2,
  preferBelow: context.preferBelow,
);

/// The bubble of a cell's tooltip showing [message], faded in and out by
/// [animation] (the `RawTooltip` animation; [_bubbleOf]).
Widget _cellTip(
  BuildContext context,
  Animation<double> animation,
  String message,
) => IgnorePointer(
  child: FadeTransition(
    // Reduced motion: no fade.
    opacity: (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
        ? kAlwaysCompleteAnimation
        : animation,
    child: _bubbleOf(context, message),
  ),
);

/// The bubble saying [message]: the [MzTableSlots.tooltipBuilder] in
/// scope, else [message] in the surface colour on an on-surface fill.
Widget _bubbleOf(BuildContext context, String message) {
  if (MzTableSlots.maybeOf(context)?.tooltipBuilder case final build?) {
    return build(context, message);
  }
  final tokens = MzTableTokens.of(context);
  final colors = tokens.colors;
  return DecoratedBox(
    decoration: BoxDecoration(
      color: colors.onSurface.withValues(alpha: 0.9),
      borderRadius: BorderRadius.circular(tokens.radii.medium),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spacing,
        vertical: tokens.spacing / 2,
      ),
      child: Text(
        message,
        style: (tokens.typography.caption ?? const TextStyle()).copyWith(
          color: colors.surface,
        ),
      ),
    ),
  );
}

/// What the cell of column [id] (of [plan]) in row [row] of [table] tells
/// now ([cut]: its text is cut off in its row's layout). On the header (a
/// negative [row]): its header tooltip, or a strip's ([isStrip]) restore.
/// On a data row: its validation result (`MzTableEditing.errors`), its
/// tooltip (or its whole text when it is cut off and the column shows
/// that), then its note, each on a line of its own. Null without the
/// column or the row, without `MzSliverTable.tooltips` on a data row, or
/// with nothing to tell. [row] is the header or a data row: the caller's
/// pointer says its kind ([MzScreenPointer.kind], A7). The one rule of
/// the hover, the long press, the keyboard's cursor and the shown tip's
/// every build.
String? _tipMessage(
  BuildContext context,
  MzSliverTable table,
  MzColumnPlan plan,
  Object id,
  int? row, {
  required bool Function(Object id) isStrip,
  required bool cut,
}) {
  final column = plan.columnById(id);
  final (tooltips, delegate) = (table.tooltips, table.delegate);
  if (column == null || row == null) return null;
  if (row < 0) {
    return isStrip(id)
        ? MzTableLocalizations.of(context).restoreColumn
        : column.headerTooltip;
  }
  if (tooltips == null || row >= delegate.rowCount) return null;
  final identity = delegate.rowKey(row) ?? row;
  final pending = table.editing?.pending[identity];
  final lines = [
    if (table.editing?.errors[identity]?[column.id] case final result?)
      mzValidationText(result, MzTableLocalizations.of(context)),
    if (column.tooltip?.call(row) case final tip? when tip.isNotEmpty)
      tip
    else if ((column.overflowTooltip ?? tooltips.overflow) && cut)
      if (pending != null && pending.containsKey(column.id))
        column.format?.call(pending[column.id]) ?? '${pending[column.id] ?? ''}'
      else
        ?mzCellText(column, row, itemIndexOf: delegate.itemIndexOf),
    if (column.noteOf?.call(row) case final note? when note.isNotEmpty) note,
  ];
  return lines.isEmpty ? null : lines.join('\n');
}

/// The tooltip slot of [tip] on this build of [host]'s table node (its
/// columns [plan]; A7): its row found again ([MzScreenPointer.rowIn]), and
/// what its cell tells read again as the slot lays out ([_tipMessage],
/// after the row: [MzTipSlot]); null for no tip or a gone row. A tip whose
/// bubble hid leaves the table's [MzTableNodeBuilder.tip]: the cell's next
/// hover makes a new one.
@internal
MzTipSlot? mzShownTip(
  MzTableNodeBuilder host,
  MzCellTip? tip,
  MzColumnPlan plan,
) {
  final id = tip?.at.column;
  final row = tip == null || tip.at.isHeader ? tip?.at.row : host.rowOf(tip.at);
  if (row == null || id == null) return null;
  return MzTipSlot(
    cell: (row, id),
    builder: (context, info) {
      final msg = _tipMessage(
        context,
        host.widget,
        plan,
        id,
        row,
        isStrip: host.isStrip,
        cut: info.cut,
      );
      return msg == null
          ? const SizedBox.shrink()
          : _MzCellTooltip.of(tip!, msg, visible: info.visible);
    },
  );
}

/// The tip of the cell the keyboard's cursor [at] put the cursor on in
/// [host]'s table (its columns [plan]) while the table has the focus
/// ([focused]): a key's tip, which shows once the cursor rested there for
/// the tooltips' wait, as a hover's does (WCAG 1.4.13: what a hover shows,
/// the focus shows). On the header row it is the header's tip
/// (`MzColumn.headerTooltip`, a strip's restore), as the mouse's. Null off
/// a cell, for a cursor the keys did not put there, a gone row, or with
/// nothing to tell ([_tipMessage], the one rule).
@internal
MzCellTip? mzCursorTipOf(
  MzTableNodeBuilder host,
  BuildContext context,
  MzColumnPlan plan,
  MzCellPosition? at, {
  required bool focused,
}) {
  final id = at?.column;
  if (id == null || !at!.byKeyboard || !focused || at.row < -1) return null;
  // A key's tip shows on a data row only.
  final tip = MzCellTip(
    MzScreenPointer(
      row: at.isHeader ? -1 : at.row,
      rowKey: at.isHeader ? null : at.rowKey,
      kind: at.isHeader ? null : MzTableRowKind.row,
      column: id,
      by: MzOpenedBy.keys,
    ),
  );
  final row = at.isHeader ? -1 : host.rowOf(tip.at);
  final message = _tipMessage(
    context,
    host.widget,
    plan,
    id,
    row,
    isStrip: host.isStrip,
    cut: (row ?? -1) >= 0 && (host.renderRowOf(row!)?.isCutAt(id) ?? false),
  );
  return message == null ? null : tip;
}

/// The wait of a table's cell tooltips (§2.16), a part of the rows'
/// gestures (`MzRowGestureBuilder`): a hover's tip, a long press's and the
/// keyboard cursor's go into the table's one tip value
/// (`MzTableScope.tip`), a hover's and a key's after the tooltips' wait,
/// which waits here, as a `Tooltip` waits on its own timer in its State.
@internal
mixin MzCellTipWait {
  /// The table's own actions the gestures call (whether a column shows
  /// as a strip, whose header tip restores it).
  MzRowGestureBuilderDelegate get delegate;

  /// The tooltip of the cell of [id] in [row] (the row of [index], -1 for
  /// the header; no cell when [id] is null), if it has one now: the tip
  /// holds the cell only, the table reads what it says as it builds (A7).
  /// The overlay layer places it.
  ///
  /// A hover's tip shows once the pointer has rested on the cell for the
  /// wait (`MzCellTooltips.waitDuration`, the header's too): until then it
  /// waits here, as a `Tooltip` under the mouse waits in its own State,
  /// so a hover across cells builds nothing (§2.16). A press's tip is
  /// there at once: the press's deadline shows it.
  void showTip(
    BuildContext row,
    int index,
    Object? id, {
    bool byPress = false,
  }) {
    final scope = MzTableScope.eventOf(row);
    final (tips, table, plan) = (scope.tip!, scope.table!, scope.plan);
    if (table.tooltips == null &&
        !plan.headerTips &&
        table.pinning?.budget == null &&
        !plan.hasMinimized) {
      return;
    }
    if (index < -1 || index >= table.delegate.rowCount) {
      stopWaiting();
      tips.value = null;
      return;
    }
    final at = MzScreenPointer.at(
      table.delegate,
      index,
      column: id,
      by: byPress ? .press : .pointer,
    );
    if (tips.value?.at == at || _waiting?.$1.at == at) return;
    stopWaiting();
    final box = MzRowGestureBuilder.shapeOf(row)?.row;
    // A data row's cell or the header's tells; no other row does.
    final message = id == null || !(at.isHeader || (at.kind?.isRow ?? false))
        ? null
        : _tipMessage(
            row,
            table,
            plan,
            id,
            index,
            isStrip: delegate.isStrip,
            cut: box is RenderMzTableRow && box.isCutAt(id),
          );
    final tip = message == null ? null : MzCellTip(at);
    final wait = table.tooltips?.waitDuration ?? Duration.zero;
    if (tip == null || byPress || wait <= Duration.zero) {
      tips.value = tip;
      return;
    }
    tips.value = null;
    _waitFor(tip, wait, tips);
  }

  /// The tip of the cell a key moved the cursor onto ([tip]; null drops a
  /// key's tip), in the table's [tips] after its tooltips' [wait]: the
  /// hover's tip value and its one wait, so a hover after it wins and a
  /// key after a hover takes over. As a hover's, it is set when the wait
  /// ends (the wait builds nothing); no mouse rests on the cell, so its
  /// tooltip shows as it mounts (`_MzCellTooltip.showsAtMount`).
  void showKeyTip(
    ValueNotifier<MzCellTip?> tips,
    MzCellTip? tip, {
    required Duration wait,
  }) {
    if (tip == null) {
      if (_waiting?.$1.at.by == MzOpenedBy.keys) stopWaiting();
      if (tips.value?.at.by == MzOpenedBy.keys) tips.value = null;
      return;
    }
    stopWaiting();
    // The shown tip goes as the cursor reaches another cell.
    tips.value = null;
    if (wait <= Duration.zero) {
      tips.value = tip;
    } else {
      _waitFor(tip, wait, tips);
    }
  }

  /// Waits [wait] for [tip], then shows it in [tips]: the one wait.
  void _waitFor(MzCellTip tip, Duration wait, ValueNotifier<MzCellTip?> tips) {
    _waiting = (
      tip,
      Timer(wait, () {
        _waiting = null;
        tips.value = tip;
      }),
    );
  }

  /// The tip waiting for the pointer (or the cursor) to rest, and its
  /// wait.
  (MzCellTip, Timer)? _waiting;

  /// The tip waiting for the pointer (or the cursor) to rest, or null.
  MzCellTip? get waitingTip => _waiting?.$1;

  /// Drops the tip waiting to show (the pointer left, the table goes
  /// away).
  void stopWaiting() {
    _waiting?.$2.cancel();
    _waiting = null;
  }
}
