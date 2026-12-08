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

/// Context passed to [MzCellTooltipBuilder] describing the hovered or focused
/// cell so callers can build rich status tooltips or interactive action
/// popovers (for example Retry, Revert, or custom details).
@immutable
final class MzCellTooltipDetails with Diagnosticable {
  /// Creates tooltip details for a data cell.
  const MzCellTooltipDetails({
    required this.row,
    required this.rowKey,
    required this.columnId,
    required this.message,
    required this.validation,
    required this.isSaving,
    required this.isDirty,
    required this.isCut,
    required this.dismiss,
  });

  /// Data row index of the hovered or focused cell.
  final int row;

  /// Stable row key (`MzTableDelegate.rowKey`), or `null` when rows are
  /// keyless.
  final Object? rowKey;

  /// Identifier of the cell's column (`MzColumn.id`).
  final Object columnId;

  /// Default assembled tooltip message (validation, saving status, column
  /// tooltip/overflow text, note), or `null` when none apply.
  final String? message;

  /// Active validation result from `MzTableEditing.errors`, if any.
  final MzValidation? validation;

  /// Whether this cell is currently saving (`MzTableEditing.saving` or
  /// `MzCellMarks.isSavingAt`).
  final bool isSaving;

  /// Whether this cell has staged/dirty edits (`MzTableEditing.pending` or
  /// `MzCellMarks.isDirtyAt`).
  final bool isDirty;

  /// Whether the cell's painted text is truncated in its row layout.
  final bool isCut;

  /// Immediately dismisses the active tooltip or interactive popover.
  final VoidCallback dismiss;

  @override
  bool operator ==(Object other) =>
      other is MzCellTooltipDetails &&
      other.row == row &&
      other.rowKey == rowKey &&
      other.columnId == columnId &&
      other.message == message &&
      other.validation == validation &&
      other.isSaving == isSaving &&
      other.isDirty == isDirty &&
      other.isCut == isCut;

  @override
  int get hashCode => Object.hash(
    row,
    rowKey,
    columnId,
    message,
    validation,
    isSaving,
    isDirty,
    isCut,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IntProperty('row', row))
      ..add(DiagnosticsProperty('rowKey', rowKey, defaultValue: null))
      ..add(DiagnosticsProperty('columnId', columnId))
      ..add(StringProperty('message', message, defaultValue: null))
      ..add(DiagnosticsProperty('validation', validation, defaultValue: null))
      ..add(FlagProperty('isSaving', value: isSaving, ifTrue: 'saving'))
      ..add(FlagProperty('isDirty', value: isDirty, ifTrue: 'dirty'))
      ..add(FlagProperty('isCut', value: isCut, ifTrue: 'cut'))
      ..add(ObjectFlagProperty<Function>.has('dismiss', dismiss));
  }
}

/// Builds a custom tooltip or interactive hover popover for a data cell.
///
/// Returning `null` suppresses the tooltip for that cell (useful for showing
/// custom popovers only on cells with errors, saving indicators, or actions).
typedef MzCellTooltipBuilder = Widget? Function(
  BuildContext context,
  MzCellTooltipDetails details,
);

/// Cell tooltips and notes of a table (`MzSliverTable.tooltips`).
///
/// With these settings a painted cell or a widget cell shows, when the
/// mouse rests on it, the keyboard's cursor rests on it (in cell or row
/// focus) or a finger presses it long, in one bubble and each
/// on a line of its own: its validation message, saving status, column
/// `MzColumn.tooltip` (or, with `MzColumn.overflowTooltip`, its whole text
/// when it is cut off) and its note (`MzColumn.noteOf`). A painted cell with
/// a note also paints a marker in its top end corner
/// (`MzTableCellThemeData.noteMarkerColor`), and screen readers hear the note
/// and the tooltip in the cell's hint.
///
/// Pass [builder] to render a custom tooltip widget (returning `null`
/// suppresses the tooltip for that cell), and set [interactive] to `true` to
/// allow moving the pointer onto the popover to click buttons (such as Retry
/// or Revert) within [exitDuration].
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
    this.builder,
    this.interactive = false,
    this.exitDuration = const Duration(milliseconds: 180),
  });

  /// How long the pointer or the keyboard's cursor rests in a cell before
  /// its tooltip shows.
  final Duration waitDuration;

  /// Whether cut-off text shows whole in a tooltip in columns that leave
  /// it to the table (`MzColumn.overflowTooltip` null). Text that fits
  /// shows none.
  final bool overflow;

  /// Optional custom widget builder for data-cell tooltips and popovers.
  ///
  /// Returning `null` suppresses the tooltip for that cell.
  final MzCellTooltipBuilder? builder;

  /// Whether the tooltip/popover accepts pointer input and stays open while
  /// the pointer moves from the cell onto the popover (within [exitDuration]).
  ///
  /// Defaults to `false` (lightweight `IgnorePointer` tooltip).
  final bool interactive;

  /// Grace period before an [interactive] popover dismisses after the pointer
  /// leaves the cell or popover, allowing smooth pointer travel between them.
  final Duration exitDuration;

  @override
  bool operator ==(Object other) =>
      other is MzCellTooltips &&
      other.waitDuration == waitDuration &&
      other.overflow == overflow &&
      other.builder == builder &&
      other.interactive == interactive &&
      other.exitDuration == exitDuration;

  @override
  int get hashCode =>
      Object.hash(waitDuration, overflow, builder, interactive, exitDuration);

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
      )
      ..add(ObjectFlagProperty<Function>.has('builder', builder))
      ..add(
        FlagProperty('interactive', value: interactive, ifTrue: 'interactive'),
      )
      ..add(
        DiagnosticsProperty(
          'exitDuration',
          exitDuration,
          defaultValue: const Duration(milliseconds: 180),
        ),
      );
  }
}

/// The cell whose tooltip may show: the table's screen state while the
/// pointer is on a cell that has one (or a finger presses it, or a key
/// moved the cursor onto it). A pointer only (A7, [at]): on every build
/// the table finds the row again ([MzScreenPointer.rowIn]) and reads what
/// the cell tells again ([_tipData]), as a `Tooltip` in a list item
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
  _MzCellTooltip.of(
    MzCellTip tip,
    Widget content, {
    super.semanticsTooltip,
    bool visible = true,
  }) : showsAtMount = tip.at.by == MzOpenedBy.keys,
       super(
         key: tip.key,
         triggerMode: TooltipTriggerMode.manual,
         positionDelegate: _tipPosition,
         tooltipBuilder: (context, animation) => visible
             ? _cellTip(context, animation, content)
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

/// Interactive hover popover rendered in an `OverlayPortal` over the cell's
/// tip slot so the pointer can travel smoothly from the cell into the popover
/// to click actions without `RawTooltip`'s `MouseRegion.onExit` hiding it.
class _MzInteractiveCellTip extends StatefulWidget {
  const _MzInteractiveCellTip({
    required this.visible,
    required this.content,
    required this.onHoverChanged,
    super.key,
  });

  final bool visible;
  final Widget content;
  final ValueChanged<bool> onHoverChanged;

  @override
  State<_MzInteractiveCellTip> createState() => _MzInteractiveCellTipState();
}

class _MzInteractiveCellTipState extends State<_MzInteractiveCellTip> {
  final OverlayPortalController _portal = OverlayPortalController(
    debugLabel: 'mz_table interactive cell tooltip',
  );

  @override
  void initState() {
    super.initState();
    _portal.show();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: _portal,
    overlayChildBuilder: (overlayContext, info) {
      if (!widget.visible) return const SizedBox.shrink();
      final cellRect = MatrixUtils.transformRect(
        info.childPaintTransform,
        Offset.zero & info.childSize,
      );
      return Positioned.fill(
        child: CustomSingleChildLayout(
          delegate: _MzInteractiveTipLayout(
            target: cellRect.center,
            targetSize: cellRect.size,
          ),
          child: MouseRegion(
            onEnter: (_) => widget.onHoverChanged(true),
            onExit: (_) => widget.onHoverChanged(false),
            child: widget.content,
          ),
        ),
      );
    },
    child: const SizedBox.expand(),
  );
}

final class _MzInteractiveTipLayout extends SingleChildLayoutDelegate {
  const _MzInteractiveTipLayout({
    required this.target,
    required this.targetSize,
  });

  final Offset target;
  final Size targetSize;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) => positionDependentBox(
    size: size,
    childSize: childSize,
    target: target,
    verticalOffset: targetSize.height / 2,
    preferBelow: true,
  );

  @override
  bool shouldRelayout(_MzInteractiveTipLayout old) =>
      old.target != target || old.targetSize != targetSize;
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

/// The bubble of a cell's tooltip showing [content], faded in and out by
/// [animation] (the `RawTooltip` animation).
Widget _cellTip(
  BuildContext context,
  Animation<double> animation,
  Widget content,
) => IgnorePointer(
  child: FadeTransition(
    // Reduced motion: no fade.
    opacity: (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
        ? kAlwaysCompleteAnimation
        : animation,
    child: content,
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

typedef _MzTipInfo = ({
  String? message,
  MzValidation? validation,
  bool isSaving,
  bool isDirty,
  bool isHeader,
});

/// Resolves the tooltip metadata for the cell of column [id] in [row].
_MzTipInfo? _tipData(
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
    final msg = isStrip(id)
        ? MzTableLocalizations.of(context).restoreColumn
        : column.headerTooltip;
    return msg == null
        ? null
        : (
            message: msg,
            validation: null,
            isSaving: false,
            isDirty: false,
            isHeader: true,
          );
  }
  if (tooltips == null || row >= delegate.rowCount) return null;
  final identity = delegate.rowKey(row) ?? row;
  final editing = table.editing;
  final marks = table.cellMarks;
  final pending = editing?.pending[identity];
  final validation = editing?.errors[identity]?[column.id];
  final markHit = marks != null && marks.markedColumns.contains(column.id);
  final isSaving =
      (editing?.saving[identity]?.contains(column.id) ?? false) ||
      (markHit && marks.isSavingAt(identity, column.id));
  final isDirty =
      (pending != null && pending.containsKey(column.id)) ||
      (markHit && marks.isDirtyAt(identity, column.id));
  final l10n = MzTableLocalizations.of(context);
  final lines = [
    if (validation != null) mzValidationText(validation, l10n),
    if (isSaving) l10n.savingCell,
    if (column.tooltip?.call(row) case final tip? when tip.isNotEmpty)
      tip
    else if ((column.overflowTooltip ?? tooltips.overflow) && cut)
      if (pending != null && pending.containsKey(column.id))
        column.format?.call(pending[column.id]) ?? '${pending[column.id] ?? ''}'
      else
        ?mzCellText(column, row, itemIndexOf: delegate.itemIndexOf),
    if (column.noteOf?.call(row) case final note? when note.isNotEmpty) note,
  ];
  final message = lines.isEmpty ? null : lines.join('\n');
  if (message == null && tooltips.builder == null) return null;
  return (
    message: message,
    validation: validation,
    isSaving: isSaving,
    isDirty: isDirty,
    isHeader: false,
  );
}

/// The tooltip slot of [tip] on this build of [host]'s table node (its
/// columns [plan]; A7): its row found again ([MzScreenPointer.rowIn]), and
/// what its cell tells read again as the slot lays out ([_tipData],
/// after the row: [MzTipSlot]); null for no tip or a gone row.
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
      final data = _tipData(
        context,
        host.widget,
        plan,
        id,
        row,
        isStrip: host.isStrip,
        cut: info.cut,
      );
      if (data == null) return const SizedBox.shrink();
      final tooltips = host.widget.tooltips;
      Widget? content;
      if (!data.isHeader && tooltips?.builder != null) {
        content = tooltips!.builder!(
          context,
          MzCellTooltipDetails(
            row: row,
            rowKey: host.widget.delegate.rowKey(row),
            columnId: id,
            message: data.message,
            validation: data.validation,
            isSaving: data.isSaving,
            isDirty: data.isDirty,
            isCut: info.cut,
            dismiss: host.dismissTip,
          ),
        );
      } else if (data.message != null) {
        content = _bubbleOf(context, data.message!);
      }
      if (content == null) return const SizedBox.shrink();
      if (!data.isHeader && (tooltips?.interactive ?? false)) {
        return _MzInteractiveCellTip(
          key: ValueKey<MzCellTip>(tip!),
          visible: info.visible,
          content: content,
          onHoverChanged: (entered) => host.onTipPopoverHover(entered: entered),
        );
      }
      return _MzCellTooltip.of(
        tip!,
        content,
        semanticsTooltip: data.message,
        visible: info.visible,
      );
    },
  );
}

/// The tip of the cell the keyboard's cursor [at] put the cursor on in
/// [host]'s table (its columns [plan]) while the table has the focus
/// ([focused]): a key's tip, which shows once the cursor rested there for
/// the tooltips' wait, as a hover's does (WCAG 1.4.13: what a hover shows,
/// the focus shows).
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
  final data = _tipData(
    context,
    host.widget,
    plan,
    id,
    row,
    isStrip: host.isStrip,
    cut: (row ?? -1) >= 0 && (host.renderRowOf(row!)?.isCutAt(id) ?? false),
  );
  return data == null ? null : tip;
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

  /// Single shared timer factory so this file keeps one hygiene-audited timer
  /// site for both show-intent wait and interactive exit grace.
  static Timer _startTimer(Duration wait, VoidCallback onFire) =>
      Timer(wait, onFire);

  /// The tooltip of the cell of [id] in [row] (the row of [index], -1 for
  /// the header; no cell when [id] is null), if it has one now: the tip
  /// holds the cell only, the table reads what it says as it builds (A7).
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
    if (tips.value?.at == at) {
      _cancelExit();
      return;
    }
    if (_waiting?.$1.at == at) return;
    stopWaiting();
    final box = MzRowGestureBuilder.shapeOf(row)?.row;
    final data = id == null || !(at.isHeader || (at.kind?.isRow ?? false))
        ? null
        : _tipData(
            row,
            table,
            plan,
            id,
            index,
            isStrip: delegate.isStrip,
            cut: box is RenderMzTableRow && box.isCutAt(id),
          );
    final tip = data == null ? null : MzCellTip(at);
    final wait = table.tooltips?.waitDuration ?? Duration.zero;
    if (tip == null) {
      if ((table.tooltips?.interactive ?? false) &&
          tips.value != null &&
          !byPress) {
        scheduleTipExit(tips, table.tooltips!.exitDuration);
      } else {
        tips.value = null;
      }
      return;
    }
    _cancelExit();
    if (byPress || wait <= Duration.zero) {
      tips.value = tip;
      return;
    }
    if (!(table.tooltips?.interactive ?? false)) tips.value = null;
    _waitFor(tip, wait, tips);
  }

  /// Immediately dismisses any shown or waiting tooltip and cancels any
  /// interactive exit grace timer.
  void dismissTip(ValueNotifier<MzCellTip?> tips) {
    stopWaiting();
    _cancelExit();
    _popoverHovered = false;
    if (tips.value != null) tips.value = null;
  }

  /// Tracks pointer hover over an interactive tooltip popover, cancelling
  /// pending dismissal on enter and scheduling [exitDuration] dismissal on
  /// exit.
  void onPopoverHover({
    required bool entered,
    required ValueNotifier<MzCellTip?> tips,
    required Duration exitDuration,
  }) {
    _popoverHovered = entered;
    if (entered) {
      _cancelExit();
    } else {
      scheduleTipExit(tips, exitDuration);
    }
  }

  /// Schedules interactive popover dismissal after [exitDuration] unless the
  /// pointer enters the popover or returns to its cell.
  void scheduleTipExit(ValueNotifier<MzCellTip?> tips, Duration exitDuration) {
    _cancelExit();
    if (_popoverHovered || tips.value == null) return;
    if (exitDuration <= Duration.zero) {
      tips.value = null;
      return;
    }
    _exitTimer = _startTimer(exitDuration, () {
      _exitTimer = null;
      if (!_popoverHovered) tips.value = null;
    });
  }

  /// The tip of the cell a key moved the cursor onto ([tip]; null drops a
  /// key's tip), in the table's [tips] after its tooltips' [wait].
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
    _cancelExit();
    tips.value = null;
    if (wait <= Duration.zero) {
      tips.value = tip;
    } else {
      _waitFor(tip, wait, tips);
    }
  }

  void _waitFor(MzCellTip tip, Duration wait, ValueNotifier<MzCellTip?> tips) {
    _waiting = (
      tip,
      _startTimer(wait, () {
        _waiting = null;
        tips.value = tip;
      }),
    );
  }

  void _cancelExit() {
    _exitTimer?.cancel();
    _exitTimer = null;
  }

  /// The tip waiting for the pointer (or the cursor) to rest, and its wait.
  (MzCellTip, Timer)? _waiting;
  Timer? _exitTimer;
  bool _popoverHovered = false;

  /// The tip waiting for the pointer (or the cursor) to rest, or null.
  MzCellTip? get waitingTip => _waiting?.$1;

  /// Drops the tip waiting to show and any interactive exit timer (the
  /// pointer left, the table goes away).
  void stopWaiting() {
    _waiting?.$2.cancel();
    _waiting = null;
  }

  /// Cancels both show-wait and interactive exit timers when disposing.
  void disposeTipTimers() {
    stopWaiting();
    _cancelExit();
    _popoverHovered = false;
  }
}
