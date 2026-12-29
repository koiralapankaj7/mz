// A timeline column's editing: the app's settings and callbacks
// (MzTimelineEditing), what they report (a bar's new days, a link drawn
// or removed), and the column's edits the keys, the cells' semantics
// actions and the drags go through (MzTimelineEdits, Enter and Escape on
// the cursor's cell). The cells that people edit are in
// timeline/mz_timeline_cell.dart.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/extension.dart';
import 'package:mz_table/mz_table.dart';
import 'package:mz_table/src/columns/mz_column_type.dart';
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';
import 'package:mz_table/src/timeline/mz_time_scale.dart';
import 'package:mz_table/src/timeline/mz_timeline_bar.dart';
import 'package:mz_table/src/timeline/mz_timeline_controller.dart';
import 'package:mz_table/src/timeline/mz_timeline_localizations.dart';

/// A bar's new days, reported to [MzTimelineEditing.onChanged] and
/// [MzTimelineEditing.onCreated]: the bar of [cell]'s row now runs from
/// [start] to [end], both days included.
///
/// A changed bar's edges keep the time of day and the zone (local or
/// UTC) of the dates the bar had, on their new days: an edge that did not
/// move is reported as it was. A new bar's are calendar days as UTC
/// midnights ([mzDateOfDay]): read their year, month and day, or store
/// them as they are.
@immutable
final class MzTimelineBarChange {
  /// The bar of [cell]'s row, from [start] to [end].
  const MzTimelineBarChange(this.cell, this.start, this.end);

  /// The bar's cell.
  final MzTableVicinity cell;

  /// The bar's first day.
  final DateTime start;

  /// The bar's last day.
  final DateTime end;

  @override
  bool operator ==(Object other) =>
      other is MzTimelineBarChange &&
      other.cell == cell &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(cell, start, end);

  @override
  String toString() => 'MzTimelineBarChange($cell, $start, $end)';
}

/// Builds the hover card of row [row]'s [bar] (its drag preview while
/// dragged); see [MzTimelineEditing.hoverCardBuilder].
typedef MzTimelineHoverCardBuilder = Widget Function(
  BuildContext context,
  int row,
  MzTimelineBar bar,
);

/// A new dependency, reported to [MzTimelineEditing.onLinkCreated]: drawn
/// from the row keyed [from] to the row keyed [to] (the rows' keys,
/// `MzTableDelegate.rowKey`, or their indexes when the table names no
/// rows).
@immutable
final class MzTimelineLinkChange {
  /// A dependency from [from] to [to].
  const MzTimelineLinkChange(this.from, this.to);

  /// The key of the row the dependency starts at.
  final Object from;

  /// The key of the row the dependency ends at.
  final Object to;

  @override
  bool operator ==(Object other) =>
      other is MzTimelineLinkChange && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);

  @override
  String toString() => 'MzTimelineLinkChange($from -> $to)';
}

/// How a touch (or a stylus) starts editing timeline bars
/// ([MzTimelineEditing.touchDrag]). A mouse always drags at once.
enum MzTimelineTouchDrag {
  /// A long press picks up a bar (or one of its ends, which then take a
  /// finger-wide area), starts drawing a bar in a row without one, or
  /// starts a dependency from a bar's dot; a swipe scrolls the timeline and
  /// the rows.
  longPress,

  /// A drag starts at once, as with a mouse: a swipe over a bar moves it,
  /// and a swipe over a row without one draws one, so the timeline scrolls
  /// by touch only where nothing can be edited.
  immediate,
}

/// What people can do with a timeline column's bars
/// (`MzTimeline.column`'s `editing`). Every callback is optional; the
/// table never changes your data, it reports the new dates with the
/// edited cell (its row and the row's key).
///
/// A drag held near the edge of the timeline scrolls it, and one drawing a
/// dependency near the top or bottom of the rows scrolls them. Escape
/// cancels a drag in progress: nothing is reported and the bar keeps its
/// dates.
///
/// Everything a drag does, the keys do too, reported through the same
/// callbacks: Alt+Left / Alt+Right move the bar a day, Alt+Shift+arrows
/// move its end, Alt+Control+arrows (Alt+Command on Apple platforms) its
/// start, Alt+J scrolls the timeline to the bar, Alt+L starts a dependency
/// on one bar and finishes it on another, Escape cancels an active drag or
/// keyboard dependency, and Enter/Space activate a bar or draw one in a row
/// without one. In a table that navigates they
/// act on the cell under the table's cursor (in row focus, the focused
/// row's timeline cell) and come through the `MzTimeline` around the
/// table; without navigation each editable cell is a Tab stop of its own
/// that hears them and shows the table's focused-cell ring. Screen
/// readers get the same edits as actions of the cell
/// ([MzTimelineLocalizations] names them).
@immutable
class MzTimelineEditing with Diagnosticable {
  /// Creates the editing settings.
  const MzTimelineEditing({
    this.onChanged,
    this.onCreated,
    this.onTap,
    this.canEdit,
    this.newBarDays = 14,
    this.hoverCard = true,
    this.hoverCardBuilder,
    this.hoverCardWaitDuration = const Duration(milliseconds: 350),
    this.handleWidth = 8,
    this.offscreenArrows = true,
    this.onLinkCreated,
    this.touchDrag = MzTimelineTouchDrag.longPress,
  }) : assert(newBarDays > 0, 'newBarDays must be positive'),
       assert(
         handleWidth > 0 && handleWidth < double.infinity,
         'handleWidth must be finite and positive',
       );

  /// A bar was moved (dragged by its middle) or had an end dragged; the
  /// new first and last days. Null keeps the bars where they are.
  final ValueChanged<MzTimelineBarChange>? onChanged;

  /// A bar was drawn in a row without one (dragged across it, or a click
  /// for [newBarDays] days). Null turns drawing off.
  final ValueChanged<MzTimelineBarChange>? onCreated;

  /// A bar was clicked.
  final ValueChanged<MzTableVicinity>? onTap;

  /// Whether row `row`'s bar can be moved, changed or drawn; all can when
  /// null.
  final bool Function(int row)? canEdit;

  /// How many days a clicked new bar spans.
  final int newBarDays;

  /// Whether hovering a bar shows a card with its dates.
  final bool hoverCard;

  /// Builds the hover card instead of the default one.
  final MzTimelineHoverCardBuilder? hoverCardBuilder;

  /// How long the pointer rests on a bar before its card shows (as a
  /// tooltip's wait); a drag shows it at once.
  final Duration hoverCardWaitDuration;

  /// How wide the grab area at each end of a bar is.
  final double handleWidth;

  /// Whether hovering a row whose bar is off screen shows an arrow at
  /// that side; a click scrolls to the bar.
  final bool offscreenArrows;

  /// A dependency was drawn from the bar of the row keyed `from` to the
  /// bar of the row keyed `to` (dragged from the dot after one bar's end
  /// onto the other bar, or from the dot before its start). Null hides the
  /// dots.
  final ValueChanged<MzTimelineLinkChange>? onLinkCreated;

  /// How a touch or a stylus starts moving, stretching or drawing a bar,
  /// or drawing a dependency: by default with a long press, so a swipe
  /// over the timeline scrolls it.
  final MzTimelineTouchDrag touchDrag;

  /// Whether row [row]'s bar can be moved, changed or drawn.
  bool editable(int row) => canEdit?.call(row) ?? true;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzTimelineEditing &&
          other.onChanged == onChanged &&
          other.onCreated == onCreated &&
          other.onTap == onTap &&
          other.canEdit == canEdit &&
          other.newBarDays == newBarDays &&
          other.hoverCard == hoverCard &&
          other.hoverCardBuilder == hoverCardBuilder &&
          other.hoverCardWaitDuration == hoverCardWaitDuration &&
          other.handleWidth == handleWidth &&
          other.offscreenArrows == offscreenArrows &&
          other.onLinkCreated == onLinkCreated &&
          other.touchDrag == touchDrag;

  @override
  int get hashCode => Object.hash(
    onChanged,
    onCreated,
    onTap,
    canEdit,
    newBarDays,
    hoverCard,
    hoverCardBuilder,
    hoverCardWaitDuration,
    handleWidth,
    offscreenArrows,
    onLinkCreated,
    touchDrag,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(ObjectFlagProperty<Function>.has('onChanged', onChanged))
      ..add(ObjectFlagProperty<Function>.has('onCreated', onCreated))
      ..add(ObjectFlagProperty<Function>.has('onTap', onTap))
      ..add(ObjectFlagProperty<Function>.has('canEdit', canEdit))
      ..add(IntProperty('newBarDays', newBarDays, defaultValue: 14))
      ..add(FlagProperty('hoverCard', value: hoverCard, ifFalse: 'no card'))
      ..add(ObjectFlagProperty.has('hoverCardBuilder', hoverCardBuilder))
      ..add(
        DiagnosticsProperty<Duration>(
          'hoverCardWaitDuration',
          hoverCardWaitDuration,
          defaultValue: const Duration(milliseconds: 350),
        ),
      )
      ..add(DoubleProperty('handleWidth', handleWidth, defaultValue: 8))
      ..add(
        FlagProperty(
          'offscreenArrows',
          value: offscreenArrows,
          ifFalse: 'no offscreen arrows',
        ),
      )
      ..add(ObjectFlagProperty.has('onLinkCreated', onLinkCreated))
      ..add(
        EnumProperty(
          'touchDrag',
          touchDrag,
          defaultValue: MzTimelineTouchDrag.longPress,
        ),
      );
  }
}

/// The edits of one timeline column: what its keys, its cells' semantics
/// actions and its drags report, from the row's bar ([barOf]) and the
/// [editing] callbacks. Made by `MzTimeline.column`; holds nothing.
@internal
@immutable
class MzTimelineEdits {
  /// The edits of the column of [controller] with [editing] over [barOf].
  const MzTimelineEdits(this.controller, this.editing, this.barOf);

  /// The timeline.
  final MzTimelineController controller;

  /// The app's settings and callbacks.
  final MzTimelineEditing editing;

  /// The row's bar.
  final MzTimelineBar? Function(int row) barOf;

  /// The key a dependency names [cell]'s row by.
  static Object keyOf(MzTableVicinity cell) => cell.rowKey ?? cell.row;

  /// Whether row [row]'s bar can be moved and stretched.
  bool canChange(int row) =>
      editing.onChanged != null && editing.editable(row) && barOf(row) != null;

  /// Whether a bar can be drawn in row [row].
  bool canCreate(int row) =>
      editing.onCreated != null && editing.editable(row) && barOf(row) == null;

  /// Whether bars show dependency dots.
  bool get links => editing.onLinkCreated != null;

  /// Whether row [row]'s cell has any keyboard-activatable interaction.
  bool canInteract(int row) {
    if (canChange(row) || canCreate(row)) return true;
    final bar = barOf(row);
    return bar != null && (editing.onTap != null || links);
  }

  /// [date] [days] days later, at its time of day, in its zone.
  static DateTime onDay(DateTime date, int days) => days == 0
      ? date
      : mzOnClock(date, date.copyWith(day: date.day + days, isUtc: true));

  /// Moves [cell]'s bar's start by [startDays] and its end by [endDays];
  /// an end before the start is refused.
  bool shift(
    MzTableVicinity cell,
    int startDays,
    int endDays, {
    BuildContext? context,
    MzTimelineLocalizations? words,
    ValueChanged<String>? onAnnounce,
  }) {
    final bar = barOf(cell.row);
    if (bar == null || !canChange(cell.row)) return false;
    if (bar.milestone && startDays != endDays) {
      final l = _labelsOf(context, words, onAnnounce);
      if (l != null) {
        _announce(context, onAnnounce, l.barMinimumLengthAnnouncement);
      }
      return false;
    }
    final start = onDay(bar.start, startDays);
    final end = onDay(bar.end, endDays);
    if (mzDayOf(end) < mzDayOf(start)) {
      final l = _labelsOf(context, words, onAnnounce);
      if (l != null) {
        _announce(context, onAnnounce, l.barMinimumLengthAnnouncement);
      }
      return false;
    }
    editing.onChanged!(MzTimelineBarChange(cell, start, end));
    final l = _labelsOf(context, words, onAnnounce);
    if (l != null) {
      final dates = bar.milestone ? l.date(start) : l.dateRange(start, end);
      _announce(
        context,
        onAnnounce,
        startDays == endDays
            ? l.barMovedAnnouncement(bar.label, dates)
            : l.barResizedAnnouncement(bar.label, dates),
      );
    }
    return true;
  }

  /// Draws a bar of [MzTimelineEditing.newBarDays] in [cell]'s row from
  /// [day] (the visible viewport center when null).
  void create(
    MzTableVicinity cell, [
    int? day,
    BuildContext? context,
    MzTimelineLocalizations? words,
    ValueChanged<String>? onAnnounce,
  ]) {
    if (!canCreate(cell.row)) return;
    final from =
        day ??
        switch (controller.centerDate) {
          final center? => mzDayOf(center),
          null => controller.dayAtX(controller.contentWidth / 2).floor(),
        };
    final start = mzDateOfDay(from);
    final end = mzDateOfDay(from + editing.newBarDays - 1);
    editing.onCreated!(MzTimelineBarChange(cell, start, end));
    final l = _labelsOf(context, words, onAnnounce);
    if (l != null) {
      _announce(
        context,
        onAnnounce,
        l.barCreatedAnnouncement(l.dateRange(start, end)),
      );
    }
  }

  /// Starts a dependency from [cell]'s bar, finishes one started on
  /// another bar here, or drops the one started here. The start is the
  /// table's screen state ([from], its controller's `linkFrom`), which the
  /// table drops as its row leaves the rows, so a link is never reported
  /// from a row that went.
  void toggleLink(
    MzTableVicinity cell,
    MzLinkFrom from, {
    BuildContext? context,
    MzTimelineLocalizations? words,
    ValueChanged<String>? onAnnounce,
  }) {
    final bar = barOf(cell.row);
    if (!links || bar == null) return;
    final key = keyOf(cell);
    final source = from.value;
    final l = _labelsOf(context, words, onAnnounce);
    if (source == null) {
      from.value = (cell: cell, label: bar.label);
      if (l != null) {
        _announce(context, onAnnounce, l.linkStartedAnnouncement(bar.label));
      }
    } else {
      from.value = null;
      if (keyOf(source.cell) != key) {
        editing.onLinkCreated!(MzTimelineLinkChange(keyOf(source.cell), key));
        if (l != null) {
          _announce(
            context,
            onAnnounce,
            l.linkCreatedAnnouncement(
              source.label ?? '${keyOf(source.cell)}',
              bar.label ?? '$key',
            ),
          );
        }
      } else if (l != null) {
        _announce(context, onAnnounce, l.linkCancelledAnnouncement);
      }
    }
  }

  /// Scrolls the timeline to row [row]'s bar, respecting reduced motion
  /// when [context] or [disableAnimations] requests it.
  void showBar(
    int row, {
    BuildContext? context,
    bool disableAnimations = false,
    MzTimelineLocalizations? words,
    ValueChanged<String>? onAnnounce,
  }) {
    final bar = barOf(row);
    if (bar == null) return;
    final reduced =
        disableAnimations ||
        (context != null &&
            (MediaQuery.maybeDisableAnimationsOf(context) ?? false));
    unawaited(
      controller.scrollToDay(
        mzDayOf(bar.start),
        alignment: 0.15,
        duration: reduced ? Duration.zero : const Duration(milliseconds: 300),
      ),
    );
    final l = _labelsOf(context, words, onAnnounce);
    if (l != null) {
      _announce(
        context,
        onAnnounce,
        l.scrolledToDateAnnouncement(l.date(bar.start)),
      );
    }
  }

  static MzTimelineLocalizations? _labelsOf(
    BuildContext? context,
    MzTimelineLocalizations? words,
    ValueChanged<String>? onAnnounce,
  ) {
    if (!SemanticsBinding.instance.semanticsEnabled) return null;
    if (words != null && (onAnnounce != null || context != null)) return words;
    if (context == null || !context.mounted) return null;
    return MzTimelineLocalizations.of(context);
  }

  static void _announce(
    BuildContext? context,
    ValueChanged<String>? onAnnounce,
    String message,
  ) {
    if (message.isEmpty || !SemanticsBinding.instance.semanticsEnabled) return;
    if (onAnnounce != null) {
      onAnnounce(message);
    } else {
      mzTimelineAnnounce(context, message);
    }
  }

  /// The timeline's keys on [cell] (see [MzTimelineEditing]); Alt+L links
  /// through [linkFrom] (the table's, none outside a table).
  KeyEventResult key(
    KeyEvent event,
    MzTableVicinity cell, {
    required bool rtl,
    MzLinkFrom? linkFrom,
    BuildContext? context,
    MzTimelineLocalizations? words,
  }) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final row = cell.row;
    if (!keys.isAltPressed) {
      if (event is KeyDownEvent) {
        if (key == LogicalKeyboardKey.escape && linkFrom?.value != null) {
          linkFrom!.value = null;
          final l = _labelsOf(context, words, null);
          if (l != null) {
            mzTimelineAnnounce(context, l.linkCancelledAnnouncement);
          }
          return KeyEventResult.handled;
        }
        final isEnter =
            key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter;
        final isSpace = key == LogicalKeyboardKey.space;
        if (isEnter || isSpace) {
          final bar = barOf(row);
          if (bar != null && editing.onTap != null) {
            editing.onTap!(cell);
            return KeyEventResult.handled;
          }
          if (isEnter && canCreate(row)) {
            create(cell, null, context, words);
            return KeyEventResult.handled;
          }
        }
      }
      return KeyEventResult.ignored;
    }
    final command = keys.isControlPressed || keys.isMetaPressed;
    final bar = barOf(row);
    if (!command && event is KeyDownEvent && bar != null) {
      if (key == LogicalKeyboardKey.keyL && links && linkFrom != null) {
        toggleLink(cell, linkFrom, context: context, words: words);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyJ) {
        showBar(row, context: context, words: words);
        return KeyEventResult.handled;
      }
    }
    final left = key == LogicalKeyboardKey.arrowLeft;
    if ((!left && key != LogicalKeyboardKey.arrowRight) ||
        !canChange(row) ||
        (command && keys.isShiftPressed)) {
      return KeyEventResult.ignored;
    }
    // Timeline days always run left to right visually, even in RTL locales.
    final days = left ? -1 : 1;
    if (command) {
      shift(cell, days, 0, context: context, words: words);
    } else if (keys.isShiftPressed) {
      shift(cell, 0, days, context: context, words: words);
    } else {
      shift(cell, days, days, context: context, words: words);
    }
    return KeyEventResult.handled;
  }

  /// The semantics actions of [cell]: the same edits as its keys, in
  /// [words] (a link through [linkFrom], as [key]).
  Map<CustomSemanticsAction, VoidCallback>? actions(
    MzTableVicinity cell,
    MzTimelineLocalizations words, [
    MzLinkFrom? linkFrom,
    BuildContext? context,
  ]) => actionsFor(
    cell,
    bar: barOf(cell.row),
    canChange: canChange(cell.row),
    canCreate: canCreate(cell.row),
    words: words,
    linkFrom: linkFrom,
    context: context,
  );

  /// The semantics actions of [cell] for an already-resolved [bar] and
  /// permission flags, safe to call from render-object semantics updates
  /// without re-indexing the delegate's row list.
  Map<CustomSemanticsAction, VoidCallback>? actionsFor(
    MzTableVicinity cell, {
    required MzTimelineBar? bar,
    required bool canChange,
    required bool canCreate,
    required MzTimelineLocalizations words,
    MzLinkFrom? linkFrom,
    BuildContext? context,
    ValueChanged<String>? onAnnounce,
    bool disableAnimations = false,
  }) {
    final source = linkFrom?.value;
    final actions = <CustomSemanticsAction, VoidCallback>{
      if (bar != null && canChange) ...{
        CustomSemanticsAction(label: words.moveBarEarlier): () => shift(
          cell,
          -1,
          -1,
          context: context,
          words: words,
          onAnnounce: onAnnounce,
        ),
        CustomSemanticsAction(label: words.moveBarLater): () => shift(
          cell,
          1,
          1,
          context: context,
          words: words,
          onAnnounce: onAnnounce,
        ),
        if (!bar.milestone)
          CustomSemanticsAction(label: words.extendBar): () => shift(
            cell,
            0,
            1,
            context: context,
            words: words,
            onAnnounce: onAnnounce,
          ),
        if (!bar.milestone && mzDayOf(bar.end) > mzDayOf(bar.start)) ...{
          CustomSemanticsAction(label: words.shortenBar): () => shift(
            cell,
            0,
            -1,
            context: context,
            words: words,
            onAnnounce: onAnnounce,
          ),
          CustomSemanticsAction(label: words.startBarLater): () => shift(
            cell,
            1,
            0,
            context: context,
            words: words,
            onAnnounce: onAnnounce,
          ),
        },
        if (!bar.milestone)
          CustomSemanticsAction(label: words.startBarEarlier): () => shift(
            cell,
            -1,
            0,
            context: context,
            words: words,
            onAnnounce: onAnnounce,
          ),
      },
      if (bar != null)
        CustomSemanticsAction(label: words.showBar): () => showBar(
          cell.row,
          context: context,
          disableAnimations: disableAnimations,
          words: words,
          onAnnounce: onAnnounce,
        ),
      if (canCreate)
        CustomSemanticsAction(label: words.addBar): () =>
            create(cell, null, context, words, onAnnounce),
      if (links && bar != null && linkFrom != null)
        CustomSemanticsAction(
          label: switch (source) {
            null => words.startLink,
            final source when keyOf(source.cell) == keyOf(cell) =>
              words.cancelLink,
            final source => words.linkFrom(source.label),
          },
        ): () => toggleLink(
          cell,
          linkFrom,
          context: context,
          words: words,
          onAnnounce: onAnnounce,
        ),
    };
    return actions.isEmpty ? null : actions;
  }
}

/// Sends a screen-reader announcement when semantics are enabled.
@internal
void mzTimelineAnnounce(BuildContext? context, String message) {
  if (context == null ||
      !context.mounted ||
      message.isEmpty ||
      !SemanticsBinding.instance.semanticsEnabled) {
    return;
  }
  final view = View.maybeOf(context);
  if (view == null) return;
  unawaited(
    SemanticsService.sendAnnouncement(
      view,
      message,
      Directionality.maybeOf(context) ?? TextDirection.ltr,
    ),
  );
}

const MzTimelineEditing _kReadOnlyEditing = MzTimelineEditing(
  hoverCard: false,
  offscreenArrows: false,
);

/// The edits and the cell under the cursor of the table whose focus node
/// is [focus] (in row focus, the row's cell of [controller]'s column),
/// with the editing its header attached (or read-only defaults when none)
/// and the table's focus mode; null when the cursor is elsewhere or the
/// table is not the one that shows [controller].
/// The row is the one the table's keys find for the cursor now
/// ([mzTableCursorRowOf], by its key), never the index it was set
/// at, as `EditableText` reads its selection against the text it has.
(MzTimelineEdits, MzTableVicinity, MzCellFocusMode)? _cursorCell(
  MzTimelineController controller,
  BuildContext? focus,
) {
  final scope = focus?.getInheritedWidgetOfExactType<MzTableEditScope>();
  if (!(scope?.focusNode?.hasPrimaryFocus ?? false)) return null;
  final table = focus!.findAncestorWidgetOfExactType<MzSliverTable>();
  final tableController = controller.effectiveTableController;
  final position = tableController.cursor.value;
  final attached = controller.attachedColumn;
  final row = mzTableCursorRowOf(focus);
  if (table == null ||
      !identical(MzSliverTable.maybeControllerOf(focus), tableController) ||
      (table.navigation == null && table.selection == null) ||
      position == null ||
      row == null ||
      attached == null) {
    return null;
  }
  final focusMode = table.navigation?.focusMode ?? MzCellFocusMode.none;
  if (focusMode == MzCellFocusMode.cell &&
      position.column != attached.columnId) {
    return null;
  }
  final value = attached.plan.columnById(attached.columnId)?.value;
  MzTimelineBar? bar(int row) => switch (value?.call(row)) {
    final MzTimelineBar bar => bar,
    _ => null,
  };
  return (
    MzTimelineEdits(controller, attached.editing ?? _kReadOnlyEditing, bar),
    MzTableVicinity(
      row: row,
      column: attached.columnId,
      rowKey: table.delegate.rowKey(row),
    ),
    focusMode,
  );
}

/// The timeline's keys on the cell under the cursor of the table whose
/// focus node is [focus] ([_cursorCell]); ignored elsewhere.
@internal
KeyEventResult mzTimelineCursorKey(
  MzTimelineController controller,
  BuildContext focus,
  KeyEvent event,
) => switch (_cursorCell(controller, focus)) {
  (final edits, final cell, _) => edits.key(
    event,
    cell,
    rtl: Directionality.of(focus) == TextDirection.rtl,
    linkFrom: controller.linkFrom,
    context: focus,
  ),
  null => KeyEventResult.ignored,
};

/// Enter on the timeline cell under a navigating table's cursor, as
/// Enter on a cell with an editor: in a table of cells it first activates
/// the cell (the cursor's [MzCellPosition.active], its widget has the
/// keys), then activates its bar or draws a bar on a row without one; in a
/// table of rows it acts at once. Elsewhere it does what the table does
/// (an override of the table's overridable action, `Action.overridable`).
@internal
class MzTimelineActivateAction extends ContextAction<MzActivateIntent> {
  /// Enter for the column of the timeline [controller] gives.
  MzTimelineActivateAction(this.controller);

  /// The timeline (the `MzTimeline`'s, which may change).
  final ValueGetter<MzTimelineController> controller;

  /// What Enter does on the cursor's cell: activate it, tap its bar, draw
  /// a bar, or nothing of the timeline's.
  VoidCallback? _enter(BuildContext? context) {
    final timeline = controller();
    final focus = primaryFocus?.context;
    final at = _cursorCell(timeline, focus);
    if (at == null) return null;
    final (edits, cell, focusMode) = at;
    if (!edits.canInteract(cell.row)) return null;
    final cursor = timeline.effectiveTableController.cursor;
    if (focusMode == MzCellFocusMode.cell && !(cursor.value?.active ?? false)) {
      return () => cursor.value = cursor.value?.copyWith(active: true);
    }
    final bar = edits.barOf(cell.row);
    if (bar != null && edits.editing.onTap != null) {
      return () => edits.editing.onTap!(cell);
    }
    return edits.canCreate(cell.row)
        ? () => edits.create(cell, null, focus ?? context)
        : null;
  }

  @override
  bool isEnabled(MzActivateIntent intent, [BuildContext? context]) =>
      _enter(context) != null || (callingAction?.isEnabled(intent) ?? false);

  @override
  Object? invoke(MzActivateIntent intent, [BuildContext? context]) {
    if (_enter(context) case final enter?) {
      enter();
      return null;
    }
    return callingAction?.invoke(intent);
  }
}

/// Escape on the active timeline cell under a table's cursor (or while a
/// keyboard dependency is pending): clears any pending link start, or
/// gives the keys back to the table while keeping the cursor on the cell.
/// Elsewhere it does what the table does.
@internal
class MzTimelineCancelAction extends ContextAction<MzCancelIntent> {
  /// Escape for the column of the timeline [controller] gives.
  MzTimelineCancelAction(this.controller);

  /// The timeline (the `MzTimeline`'s, which may change).
  final ValueGetter<MzTimelineController> controller;

  bool get _hasPendingLink => controller().linkFrom.value != null;

  MzCellCursor? get _active {
    final timeline = controller();
    final tableController = timeline.effectiveTableController;
    return switch (_cursorCell(timeline, primaryFocus?.context)) {
      (_, _, MzCellFocusMode.cell)
          when tableController.cursor.value?.active ?? false =>
        tableController.cursor,
      _ => null,
    };
  }

  @override
  bool isEnabled(MzCancelIntent intent, [BuildContext? context]) =>
      _hasPendingLink ||
      _active != null ||
      (callingAction?.isEnabled(intent) ?? false);

  @override
  Object? invoke(MzCancelIntent intent, [BuildContext? context]) {
    final timeline = controller();
    if (timeline.linkFrom.value != null) {
      timeline.linkFrom.value = null;
      final ctx = primaryFocus?.context ?? context;
      if (ctx != null && SemanticsBinding.instance.semanticsEnabled) {
        mzTimelineAnnounce(
          ctx,
          MzTimelineLocalizations.of(ctx).linkCancelledAnnouncement,
        );
      }
      return null;
    }
    if (_active case final cursor?) {
      cursor.value = cursor.value?.copyWith(active: false);
      return null;
    }
    return callingAction?.invoke(intent);
  }
}

/// Where a keyboard link starts: the table's screen state
/// (`MzTimelineController.linkFrom`), the cell it was started on and its
/// bar's label.
@internal
typedef MzLinkFrom = ValueNotifier<({MzTableVicinity cell, String? label})?>;
