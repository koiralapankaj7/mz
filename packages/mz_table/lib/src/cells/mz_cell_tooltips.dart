/// @docImport 'package:mz_table/src/cells/mz_cell_marks.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'dart:async' show Timer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart' show mzHoldMinus;
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_gesture_builder.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// Contextual details passed to [MzCellTooltipBuilder] for a hovered, focused,
/// or long-pressed data cell.
///
/// Supplies the cell's coordinates, assembled default [message], editing
/// [validation], saving/dirty/truncation flags, and a [dismiss] callback so
/// builders can render custom tooltips or interactive action popovers.
///
/// See also:
///
///  * [MzCellTooltips], which enables cell tooltips and interactive popovers.
///  * [MzCellTooltipBuilder], which receives instances of this class.
@immutable
final class MzCellTooltipDetails with Diagnosticable {
  /// Creates an [MzCellTooltipDetails] describing a data cell's tooltip state.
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

  /// The delegate row index of the targeted data cell.
  final int row;

  /// The stable row key from [MzTableDelegate.rowKey], or `null` when rows are
  /// keyless.
  final Object? rowKey;

  /// The identifier of the targeted column ([MzColumn.id]).
  final Object columnId;

  /// The assembled default tooltip text combining validation, saving status,
  /// column tooltip or overflow text, and note lines, or `null` when none
  /// apply.
  final String? message;

  /// The active [MzValidation] entry from [MzTableEditing.errors], or `null` if
  /// the cell has no validation message.
  final MzValidation? validation;

  /// Whether this cell currently has an in-flight asynchronous save via
  /// [MzTableEditing.saving] or [MzCellMarks.isSavingAt].
  final bool isSaving;

  /// Whether this cell has staged or dirty edits via [MzTableEditing.pending]
  /// or [MzCellMarks.isDirtyAt].
  final bool isDirty;

  /// Whether the cell's painted text was truncated by its column width.
  final bool isCut;

  /// Callback that immediately dismisses the active tooltip or interactive
  /// popover.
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

/// Signature for [MzCellTooltips.builder], creating a custom tooltip or
/// interactive hover popover for a data cell.
///
/// Returning `null` suppresses the tooltip for that cell.
typedef MzCellTooltipBuilder = Widget? Function(
  BuildContext context,
  MzCellTooltipDetails details,
);

/// Cell tooltip and note configuration for an [MzTable] or [MzSliverTable].
///
/// When enabled via [MzTable.tooltips] or [MzSliverTable.tooltips], hovering,
/// focusing via keyboard navigation, or long-pressing a cell displays a tooltip
/// combining its validation message, saving status, [MzColumn.tooltip] (or full
/// text when truncated and overflow tooltips are enabled), and
/// [MzColumn.noteOf]. Painted cells with notes also display a corner marker in
/// [MzTableCellThemeData.noteMarkerColor], and assistive technologies announce
/// notes and tooltips as cell hints.
///
/// Providing [builder] replaces the default tooltip bubble (returning `null`
/// suppresses display for a cell). Enabling [interactive] keeps the overlay
/// open while the pointer moves onto the popover within [exitDuration].
///
/// ```dart
/// MzCellTooltips(
///   overflow: true,
///   waitDuration: const Duration(milliseconds: 250),
/// )
/// ```
///
/// See also:
///
///  * [MzCellTooltipDetails], the metadata passed to [builder].
///  * [MzTableSlots.tooltipBuilder], which customizes the default tooltip
///    bubble appearance.
///  * [MzTable.tooltips], where this configuration is attached.
@immutable
class MzCellTooltips with Diagnosticable {
  /// Creates an [MzCellTooltips] configuration.
  ///
  /// [waitDuration] defaults to `200ms` (`Duration.zero` shows tooltips
  /// immediately on hover), [overflow] defaults to `false`, [interactive]
  /// defaults to `false`, and [exitDuration] defaults to `180ms`.
  const MzCellTooltips({
    this.waitDuration = const Duration(milliseconds: 200),
    this.overflow = false,
    this.builder,
    this.interactive = false,
    this.exitDuration = const Duration(milliseconds: 180),
  });

  /// The delay the pointer or keyboard cursor must rest on a cell before its
  /// tooltip appears.
  ///
  /// Defaults to `200ms`.
  final Duration waitDuration;

  /// Whether truncated cell text is shown in a tooltip for columns whose
  /// [MzColumn.overflowTooltip] is `null`.
  ///
  /// Defaults to `false`. Text that fits within its column does not show an
  /// overflow tooltip.
  final bool overflow;

  /// Optional builder for custom data-cell tooltips and interactive popovers.
  ///
  /// Returning `null` suppresses the tooltip for that cell.
  final MzCellTooltipBuilder? builder;

  /// Whether the tooltip accepts pointer events and remains open while the
  /// pointer moves between the cell and the popover within [exitDuration].
  ///
  /// Defaults to `false`, rendering a non-interactive [IgnorePointer] tooltip.
  final bool interactive;

  /// The grace period before an [interactive] popover dismisses after the
  /// pointer leaves both the cell and the popover.
  ///
  /// Defaults to `180ms`.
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

/// Internal pointer to the cell whose tooltip is currently active.
@internal
@immutable
class MzCellTip {
  /// Creates an [MzCellTip] targeting [at].
  MzCellTip(this.at, {this.message});

  /// The targeted cell pointer.
  final MzScreenPointer at;

  /// What the table says at the cell in place of its tooltip, or `null`.
  final String? message;

  /// The key for this tip's [RawTooltip] widget.
  final GlobalKey<RawTooltipState> key = GlobalKey<RawTooltipState>();
}

// RawTooltip wrapper that shows immediately on mount for keyboard-triggered
// tips and defers to manual trigger control otherwise.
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

  // Whether the tooltip becomes visible immediately upon mounting.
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

// Interactive hover popover rendered in an OverlayPortal so the pointer can
// move from the cell onto the popover without RawTooltip hiding it.
class _MzInteractiveCellTip extends StatefulWidget {
  const _MzInteractiveCellTip({
    required this.visible,
    required this.content,
    required this.onHoverChanged,
    super.key,
  });

  final bool visible;
  final Widget content;
  final void Function({required bool entered, bool defer}) onHoverChanged;

  @override
  State<_MzInteractiveCellTip> createState() => _MzInteractiveCellTipState();
}

class _MzInteractiveCellTipState extends State<_MzInteractiveCellTip> {
  final OverlayPortalController _portal = OverlayPortalController(
    debugLabel: 'mz_table interactive cell tooltip',
  );
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _portal.show();
  }

  @override
  void didUpdateWidget(_MzInteractiveCellTip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible && !widget.visible && _hovered) {
      _hovered = false;
      widget.onHoverChanged(entered: false, defer: true);
    }
  }

  @override
  void dispose() {
    if (_hovered) {
      _hovered = false;
      widget.onHoverChanged(entered: false, defer: true);
    }
    super.dispose();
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
            onEnter: (_) => widget.onHoverChanged(entered: _hovered = true),
            onExit: (_) => widget.onHoverChanged(entered: _hovered = false),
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

// Positions a cell tooltip below (or above if needed) the cell bounds.
Offset _tipPosition(TooltipPositionContext context) => positionDependentBox(
  size: context.overlaySize,
  childSize: context.tooltipSize,
  target: context.target,
  verticalOffset: context.targetSize.height / 2,
  preferBelow: context.preferBelow,
);

// Wraps tooltip content in a fade transition honoring reduced-motion settings.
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

// Renders the default tooltip bubble using MzTableSlots.tooltipBuilder or
// surface/onSurface theme tokens.
Widget _bubbleOf(BuildContext context, String text) {
  final message = mzHoldMinus(text, Directionality.of(context));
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
});

// Resolves the tooltip metadata for the cell of column [id] in [row].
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
        : (message: msg, validation: null, isSaving: false, isDirty: false);
  }
  if (tooltips == null || row >= delegate.rowCount) return null;
  final identity = delegate.rowKey(row) ?? row;
  final editing = table.editing;
  final marks = table.cellMarks;
  final pending = MzTableEditScope.stagedOf(
    editing,
    MzTableEditScope.maybeOf(context)?.draft,
    identity,
  );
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
      if (tip!.message case final said?) {
        return _MzCellTooltip.of(
          tip,
          _bubbleOf(context, said),
          semanticsTooltip: said,
        );
      }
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
      if (row >= 0 && tooltips?.builder != null) {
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
      if (row >= 0 && (tooltips?.interactive ?? false)) {
        return _MzInteractiveCellTip(
          key: ValueKey<MzCellTip>(tip),
          visible: info.visible,
          content: content,
          onHoverChanged: ({required entered, defer = false}) => host
              .onTipPopoverHover(entered: entered, forTip: tip, defer: defer),
        );
      }
      return _MzCellTooltip.of(
        tip,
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

/// The wait of a table's cell tooltips, a part of the rows'
/// gestures (`MzRowGestureBuilder`): a hover's tip, a long press's and the
/// keyboard cursor's go into the table's one tip value
/// (`MzTableScope.tip`), a hover's and a key's after the tooltips' wait,
/// which waits here, as a `Tooltip` waits on its own timer in its State.
@internal
mixin MzCellTipWait {
  /// The table's own actions the gestures call (whether a column shows
  /// as a strip, whose header tip restores it).
  MzRowGestureBuilderDelegate get delegate;

  // Single shared timer factory for both show-intent wait and exit grace.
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
        !plan.hasAnyMinimized) {
      return;
    }
    if (index < -1 || index >= table.delegate.rowCount) {
      dismissTip(tips);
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
        _setTip(tips, null);
      }
      return;
    }
    _cancelExit();
    if (byPress || wait <= Duration.zero) {
      _setTip(tips, tip);
      return;
    }
    if (!(table.tooltips?.interactive ?? false)) _setTip(tips, null);
    _waitFor(tip, wait, tips);
  }

  void _setTip(ValueNotifier<MzCellTip?> tips, MzCellTip? next) {
    _cancelExit();
    _popoverHovered = false;
    tips.value = next;
  }

  /// Immediately dismisses any shown or waiting tooltip and cancels any
  /// interactive exit grace timer.
  void dismissTip(ValueNotifier<MzCellTip?> tips) {
    stopWaiting();
    _cancelExit();
    _popoverHovered = false;
    if (tips.value != null) tips.value = null;
  }

  /// Tracks pointer hover over an interactive tooltip popover, canceling
  /// pending dismissal on enter and scheduling [exitDuration] dismissal on
  /// exit.
  void onPopoverHover({
    required bool entered,
    required ValueNotifier<MzCellTip?> tips,
    required Duration exitDuration,
    MzCellTip? forTip,
    bool defer = false,
  }) {
    if (forTip != null && !identical(tips.value, forTip)) {
      if (!entered && tips.value == null) _popoverHovered = false;
      return;
    }
    _popoverHovered = entered;
    if (entered) {
      stopWaiting();
      _cancelExit();
    } else {
      scheduleTipExit(tips, exitDuration, defer: defer);
    }
  }

  /// Schedules interactive popover dismissal after [exitDuration] unless the
  /// pointer enters the popover or returns to its cell.
  void scheduleTipExit(
    ValueNotifier<MzCellTip?> tips,
    Duration exitDuration, {
    bool defer = false,
  }) {
    if (_popoverHovered || tips.value == null) return;
    if (exitDuration <= Duration.zero && !defer) {
      _cancelExit();
      tips.value = null;
      return;
    }
    if (_exitTimer != null) {
      if (exitDuration > Duration.zero) return;
      _cancelExit();
    }
    final delay = exitDuration <= Duration.zero ? Duration.zero : exitDuration;
    _exitTimer = _startTimer(delay, () {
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
      if (tips.value?.at.by == MzOpenedBy.keys) _setTip(tips, null);
      return;
    }
    stopWaiting();
    _setTip(tips, null);
    if (wait <= Duration.zero) {
      _setTip(tips, tip);
    } else {
      _waitFor(tip, wait, tips);
    }
  }

  /// Shows [tip] at once, or with `null` dismisses the one shown or waiting.
  void tell(ValueNotifier<MzCellTip?> tips, MzCellTip? tip) => tip == null
      ? dismissTip(tips)
      : showKeyTip(tips, tip, wait: Duration.zero);

  void _waitFor(MzCellTip tip, Duration wait, ValueNotifier<MzCellTip?> tips) {
    _waiting = (
      tip,
      _startTimer(wait, () {
        _waiting = null;
        _setTip(tips, tip);
      }),
    );
  }

  void _cancelExit() {
    _exitTimer?.cancel();
    _exitTimer = null;
  }

  // Pending tooltip waiting for the hover/cursor delay timer.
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
