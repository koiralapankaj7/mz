/// @docImport 'package:mz_slivers/mz_slivers.dart';
/// @docImport 'package:mz_table/src/clipboard/mz_table_clipboard.dart';
/// @docImport 'package:mz_table/src/columns/mz_column.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_reordering.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_resizing.dart';
/// @docImport 'package:mz_table/src/editing/mz_table_editing.dart';
/// @docImport 'package:mz_table/src/navigation/mz_cell_cursor.dart';
/// @docImport 'package:mz_table/src/navigation/mz_table_navigation.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_reordering.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/selection/mz_cell_range.dart';
/// @docImport 'package:mz_table/src/selection/mz_table_selection.dart';
/// @docImport 'package:mz_table/src/sorting/mz_table_sorting.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart'
    show MzCellEditEndReason, MzEditDraft;

/// Base class for built-in keyboard and editing [Intent]s handled by
/// [MzTable] and [MzSliverTable].
///
/// The table binds platform-appropriate shortcuts ([MzTable.defaultShortcuts],
/// merged with [MzTableNavigation.shortcuts]) to these intents and registers
/// overridable [Action] handlers around its focus node:
///
///  * [MzTableNavigation.shortcuts] remaps or adds key bindings.
///  * [MzTableNavigation.actions] or an ancestor [Actions] widget overrides
///    the behavior of any intent.
///  * [Actions.invoke] from a descendant [BuildContext] triggers an intent
///    programmatically (for example from a custom cell editor or toolbar).
///
/// When a built-in action cannot handle an intent (such as Tab past the last
/// cell or Control+A when nothing is selectable), the key event remains
/// unhandled so ancestor [Shortcuts] can process it.
///
/// ```dart
/// MzTableNavigation.cells(
///   actions: {
///     MzActivateIntent: CallbackAction<MzActivateIntent>(
///       onInvoke: (_) {
///         openFocusedItem();
///         return null;
///       },
///     ),
///   },
/// );
/// ```
///
/// See also:
///
///  * [MzTableNavigation], which configures custom shortcuts and action
///    overrides.
///  * [MzTable.defaultShortcuts], which returns the default shortcut map.
@immutable
sealed class MzTableIntent extends Intent {
  /// Creates an [MzTableIntent] for const subclasses.
  const MzTableIntent();
}

/// An [MzTableIntent] that moves keyboard focus in the direction specified by
/// [move].
final class MzMoveIntent extends MzTableIntent {
  /// Creates an [MzMoveIntent] that moves keyboard focus by [move].
  const MzMoveIntent(this.move) : extendsRange = false;

  /// Creates an [MzMoveIntent] used internally by [MzExtendRangeIntent] to
  /// move focus to the extended range endpoint without collapsing active cell
  /// ranges.
  const MzMoveIntent.extendingRange(this.move) : extendsRange = true;

  /// The direction or target to move keyboard focus.
  final MzTableMove move;

  /// Whether this move is part of a range extension created by
  /// [MzMoveIntent.extendingRange].
  final bool extendsRange;

  @override
  bool operator ==(Object other) =>
      other is MzMoveIntent &&
      other.move == move &&
      other.extendsRange == extendsRange;

  @override
  int get hashCode => Object.hash(move, extendsRange);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    a(EnumProperty('move', move));
    a(FlagProperty('extendsRange', value: extendsRange, ifTrue: 'extends'));
  }
}

/// An [MzTableIntent] that extends the active cell selection range from its
/// anchor in the direction of [move].
///
/// When range selection ([MzTableSelection.cells] with `range: true`) and cell
/// focus ([MzTableNavigation.cells]) are active, the moving endpoint of the
/// active range advances by [move] along with keyboard focus (starting a new
/// range at the focused cell if none exists). Otherwise this intent behaves
/// like an [MzMoveIntent] with the same [move].
///
/// Bound by default to Shift with arrow keys, Page Up, Page Down, Home, and
/// End (and with Control or Command for table edges).
final class MzExtendRangeIntent extends MzTableIntent {
  /// Creates an [MzExtendRangeIntent] that extends the active range by [move].
  const MzExtendRangeIntent(this.move);

  /// The direction or target to move the range's focus endpoint.
  final MzTableMove move;

  @override
  bool operator ==(Object other) =>
      other is MzExtendRangeIntent && other.move == move;

  @override
  int get hashCode => Object.hash(MzExtendRangeIntent, move);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(EnumProperty('move', move));
  }
}

/// An [MzTableIntent] that activates the focused row or cell.
///
/// Opens an inline editor when the focused cell is editable, toggles a focused
/// group header row, or emits an [MzCellActivate] event to
/// [MzTableNavigation.onCellActivate]. Bound by default to Enter and Numpad
/// Enter.
final class MzActivateIntent extends MzTableIntent {
  /// Creates an [MzActivateIntent] to activate the focused row or cell.
  const MzActivateIntent();
}

/// An [MzTableIntent] that begins inline editing for [cell], or for the
/// currently focused cell when [cell] is `null`.
///
/// In [MzCellFocusMode.row], edits the focused row's first editable cell when
/// [cell] is `null`. Bound by default to F2 and F4.
final class MzEditCellIntent extends MzTableIntent {
  /// Creates an [MzEditCellIntent] targeting [cell], or the focused cell when
  /// [cell] is `null`.
  const MzEditCellIntent({this.cell});

  /// The specific cell to edit, or `null` to edit the focused cell.
  final MzTableVicinity? cell;
}

/// An [MzTableIntent] that cancels what is under way, one thing at a time: a
/// drag, an open edit, a pending row edit left open by
/// [MzTableEditing.validateRow] on the focused row, an open menu, what is open
/// beside the table ([MzDismissIntent]), and last the selected cell ranges.
///
/// When there is nothing to cancel, the key event is left unhandled so
/// enclosing [Shortcuts] (such as closing a dialog on Escape) can handle it
/// without moving the cursor. Bound by default to Escape, whose repeats do
/// nothing while the key is held.
final class MzCancelIntent extends MzTableIntent {
  /// Creates an [MzCancelIntent].
  const MzCancelIntent();
}

/// An [MzTableIntent] sent by an inline cell editor to commit [cell] with
/// [reason]: a new [input], or with [MzCommitEditIntent.draft] what the edit's
/// [MzEditDraft] holds.
///
/// The table parses and validates the input, emitting [MzCellEditEnd] on
/// success or keeping the editor open with the validation message in
/// [MzEditDraft.error]. The action returns that error message, or `null` if
/// the commit succeeded. Calling [Actions.invoke] when [cell] is no longer
/// displayed commits nothing.
final class MzCommitEditIntent extends MzTableIntent {
  /// Creates an [MzCommitEditIntent] committing [input] for [cell] with
  /// [reason].
  const MzCommitEditIntent(
    this.cell,
    this.input,
    this.reason, {
    this.picked = false,
  }) : fromDraft = false;

  /// Creates an [MzCommitEditIntent] committing what the edit's [MzEditDraft]
  /// holds for [cell], as an editor does when the user leaves it.
  ///
  /// An edit whose draft is not [MzEditDraft.changed] keeps the cell's value.
  MzCommitEditIntent.draft(this.cell, MzEditDraft draft, this.reason)
    : input = draft.input.text ?? draft.input.value,
      picked = false,
      fromDraft = true;

  /// The cell whose edit is committing.
  final MzTableVicinity cell;

  /// The edited text or selected value produced by the cell editor.
  final Object? input;

  /// The trigger that caused the edit to finish.
  final MzCellEditEndReason reason;

  /// Whether [input] is what the edit's [MzEditDraft] holds
  /// ([MzCommitEditIntent.draft]).
  final bool fromDraft;

  /// Whether [input] is a value the user chose (in a choice list, date picker
  /// or checkbox) rather than text to parse.
  ///
  /// Defaults to `false`. In [MzEditMode.row], a picked value updates the row
  /// draft and keeps row editing open on the cell; otherwise the edit ends
  /// according to [reason].
  final bool picked;
}

/// An [MzTableIntent] sent by an inline cell editor to cancel editing [cell].
///
/// Emits [MzCellEditEnd] with [MzCellEditEndReason.escape] in cell edit mode.
/// In [MzEditMode.row], closing a picker keeps the row edit open until Escape
/// cancels the entire row. Sent via [Actions.invoke] from the editor's
/// context.
final class MzCancelEditIntent extends MzTableIntent {
  /// Creates an [MzCancelEditIntent] canceling the edit of [cell].
  const MzCancelEditIntent(this.cell);

  /// The cell whose edit is canceled.
  final MzTableVicinity cell;
}

/// An [MzTableIntent] sent by an inline cell editor whenever its text changes
/// to [value].
///
/// Causes the table to report an [MzCellEditUpdate]. Sent via [Actions.invoke]
/// from the editor's context.
final class MzEditChangedIntent extends MzTableIntent {
  /// Creates an [MzEditChangedIntent] reporting that [cell]'s editor now holds
  /// [value].
  const MzEditChangedIntent(this.cell, this.value);

  /// The cell currently being edited.
  final MzTableVicinity cell;

  /// The latest [TextEditingValue] in the editor.
  final TextEditingValue value;
}

/// An [MzTableIntent] that toggles selection of the focused data row or
/// expansion of a focused group header row.
///
/// Bound by default to Space.
final class MzToggleRowIntent extends MzTableIntent {
  /// Creates an [MzToggleRowIntent].
  const MzToggleRowIntent();
}

/// An [MzTableIntent] that reorders the focused row when
/// [MzTable.rowReordering] is enabled.
///
/// Supports [MzTableMove.up], [MzTableMove.down], [MzTableMove.tableStart],
/// and [MzTableMove.tableEnd], bound by default to Alt+Up, Alt+Down, Alt+Home,
/// and Alt+End (Option on macOS).
final class MzMoveRowIntent extends MzTableIntent {
  /// Creates an [MzMoveRowIntent] moving the focused row by [move].
  const MzMoveRowIntent(this.move);

  /// The direction or boundary to move the focused row.
  final MzTableMove move;

  @override
  bool operator ==(Object other) =>
      other is MzMoveRowIntent && other.move == move;

  @override
  int get hashCode => move.hashCode;
}

/// An [MzTableIntent] that adjusts the trailing edge of the focused cell's
/// column by [MzColumnResizing.keyboardStep] when [MzTable.columnResizing] is
/// enabled.
///
/// Bound by default to Alt+Left (`left: true`) and Alt+Right (`left: false`),
/// widening on Alt+Right in left-to-right text and narrowing in right-to-left
/// text.
final class MzResizeColumnIntent extends MzTableIntent {
  /// Creates an [MzResizeColumnIntent] moving the column edge left when [left]
  /// is `true`, or right when [left] is `false`.
  const MzResizeColumnIntent({required this.left});

  /// Whether the column's trailing edge moves toward the left.
  final bool left;

  @override
  bool operator ==(Object other) =>
      other is MzResizeColumnIntent && other.left == left;

  @override
  int get hashCode => Object.hash(MzResizeColumnIntent, left);
}

/// An [MzTableIntent] that moves the focused header cell's column one position
/// left or right when [MzTable.columnReordering] is enabled.
///
/// Triggered in the header by Control+Shift+Left and Control+Shift+Right
/// (Command+Shift on Apple platforms).
final class MzMoveColumnIntent extends MzTableIntent {
  /// Creates an [MzMoveColumnIntent] moving the focused column left when
  /// [left] is `true`, or right when [left] is `false`.
  const MzMoveColumnIntent({required this.left});

  /// Whether the column moves toward the left.
  final bool left;

  @override
  bool operator ==(Object other) =>
      other is MzMoveColumnIntent && other.left == left;

  @override
  int get hashCode => Object.hash(MzMoveColumnIntent, left);
}

/// An [Action] that dispatches a column keyboard intent to the currently
/// focused column while its feature is enabled.
@internal
class MzColumnKeyAction<T extends Intent> extends Action<T> {
  /// Creates an [MzColumnKeyAction] guarded by [on] that runs [act] on the
  /// column returned by [column].
  MzColumnKeyAction(this.on, this.act, this.column);

  /// Predicate returning whether the associated column feature is enabled.
  final bool Function() on;

  /// Callback performing the column action for the intent and column id.
  final bool Function(T intent, Object column) act;

  /// Callback returning the currently focused column identifier, or `null`.
  final Object? Function() column;

  @override
  bool isEnabled(T intent) => on() && column() != null;

  @override
  Object? invoke(T intent) => act(intent, column()!);
}

/// An [MzTableIntent] that selects all rows in row selection mode or all cells
/// in cell range selection mode.
///
/// Bound by default to Control+A (Command+A on Apple platforms).
final class MzSelectAllIntent extends MzTableIntent {
  /// Creates an [MzSelectAllIntent].
  const MzSelectAllIntent();
}

/// An [MzTableIntent] that copies the active cell range to the clipboard.
///
/// Bound by default to Control+C (Command+C on Apple platforms) without
/// headers, and Control+Shift+C (Command+Shift+C) with [includeHeaders] set
/// to `true`.
final class MzCopyIntent extends MzTableIntent {
  /// Creates an [MzCopyIntent], optionally prefixing copied data with column
  /// titles when [includeHeaders] is `true`.
  const MzCopyIntent({this.includeHeaders = false});

  /// Whether the copied output starts with a header row of column titles.
  ///
  /// Defaults to `false`.
  final bool includeHeaders;

  @override
  bool operator ==(Object other) =>
      other is MzCopyIntent && other.includeHeaders == includeHeaders;

  @override
  int get hashCode => includeHeaders.hashCode;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(
      FlagProperty('includeHeaders', value: includeHeaders, ifTrue: 'headers'),
    );
  }
}

/// An [MzTableIntent] that pastes clipboard data into the active cell range.
///
/// Bound by default to Control+V (Command+V on Apple platforms).
final class MzPasteIntent extends MzTableIntent {
  /// Creates an [MzPasteIntent].
  const MzPasteIntent();
}

/// An [MzTableIntent] that copies and then clears the active cell range.
///
/// Bound by default to Control+X (Command+X on Apple platforms).
final class MzCutIntent extends MzTableIntent {
  /// Creates an [MzCutIntent].
  const MzCutIntent();
}

/// An [MzTableIntent] that clears the active cell range through
/// [MzTableClipboard.onClear].
///
/// Bound by default to Delete and Backspace.
final class MzClearIntent extends MzTableIntent {
  /// Creates an [MzClearIntent].
  const MzClearIntent();
}

/// An [MzTableIntent] that fills the active cell range downward from its top
/// row through [MzTableEditing.onFill].
///
/// When the active range spans a single row, fills from the row immediately
/// above it. Bound by default to Control+D (Command+D on Apple platforms).
final class MzFillDownIntent extends MzTableIntent {
  /// Creates an [MzFillDownIntent].
  const MzFillDownIntent();
}

/// An [MzTableIntent] that extends and fills one row below (or above when [up]
/// is `true`) the active cell range through [MzTableEditing.onFill].
///
/// Expands the active range to include the newly filled row so repeated
/// presses continue filling a series. Bound by default to Alt+Shift+Down
/// (`up: false`) and Alt+Shift+Up (`up: true`).
final class MzFillRowIntent extends MzTableIntent {
  /// Creates an [MzFillRowIntent] filling downward by default, or upward when
  /// [up] is `true`.
  const MzFillRowIntent({this.up = false});

  /// Whether to fill the row immediately above the active range instead of the
  /// row below it.
  ///
  /// Defaults to `false`.
  final bool up;
}

/// An [MzTableIntent] that undoes the most recent edit through
/// [MzTableEditing.onUndo].
///
/// Bound by default to Control+Z (Command+Z on Apple platforms).
final class MzUndoIntent extends MzTableIntent {
  /// Creates an [MzUndoIntent].
  const MzUndoIntent();
}

/// An [MzTableIntent] that redoes the most recently undone edit through
/// [MzTableEditing.onRedo].
///
/// Bound by default to Control+Y and Control+Shift+Z (Command+Y and
/// Command+Shift+Z on Apple platforms).
final class MzRedoIntent extends MzTableIntent {
  /// Creates an [MzRedoIntent].
  const MzRedoIntent();
}

/// An [MzTableIntent] that moves keyboard focus out of the table to the next
/// focusable widget ([forward] `true`) or previous focusable widget
/// ([forward] `false`).
///
/// Bound by default to Control+Tab and Control+Shift+Tab on all platforms so
/// keyboard users can exit tables where Tab moves between cells. On web
/// browsers that reserve Control+Tab, Tab past the last cell or Shift+Tab
/// before the first cell also exits the table.
final class MzLeaveTableIntent extends MzTableIntent {
  /// Creates an [MzLeaveTableIntent] moving focus forward by default, or
  /// backward when [forward] is `false`.
  const MzLeaveTableIntent({this.forward = true});

  /// Whether keyboard focus advances to the focusable widget after the table
  /// rather than the widget before it.
  ///
  /// Defaults to `true`.
  final bool forward;

  @override
  bool operator ==(Object other) =>
      other is MzLeaveTableIntent && other.forward == forward;

  @override
  int get hashCode => Object.hash(MzLeaveTableIntent, forward);
}

/// An [MzTableIntent] that opens the context menu for the focused row or cell.
///
/// Bound by default to the Context Menu key and Shift+F10.
final class MzContextMenuIntent extends MzTableIntent {
  /// Creates an [MzContextMenuIntent].
  const MzContextMenuIntent();
}

// The default bindings. Every key binds exactly (Flutter's
// SingleActivator), so each modifier variant the table answers is listed:
// Shift and the command key (Command on Apple platforms, Control elsewhere,
// as Flutter's DefaultTextEditingShortcuts) leave most keys doing what they
// do alone, and Shift with a move key extends the cell range.

// Modifier combination for a shortcut binding.
enum _Mods {
  none,
  shift,
  command,
  commandShift;

  bool get hasShift => this == _Mods.shift || this == _Mods.commandShift;
  bool get hasCommand => this == _Mods.command || this == _Mods.commandShift;
}

Map<ShortcutActivator, Intent> _buildShortcuts({required bool apple}) {
  final map = <ShortcutActivator, Intent>{};
  void bind(LogicalKeyboardKey key, _Mods mods, Intent intent) {
    map[SingleActivator(
          key,
          shift: mods.hasShift,
          control: mods.hasCommand && !apple,
          meta: mods.hasCommand && apple,
          includeRepeats: key != LogicalKeyboardKey.escape,
        )] =
        intent;
  }

  // Keys that do the same with or without Shift and the command key.
  void every(LogicalKeyboardKey key, Intent intent) {
    for (final mods in _Mods.values) {
      bind(key, mods, intent);
    }
  }

  // Moves: Shift extends the range; with the command key the arrows go to
  // the data's edge (the first or last row or column, as in a
  // spreadsheet), Home and End to the table's first and last cell.
  for (final (key, move, commandMove) in const [
    (LogicalKeyboardKey.arrowUp, MzTableMove.up, MzTableMove.firstRow),
    (LogicalKeyboardKey.arrowDown, MzTableMove.down, MzTableMove.lastRow),
    (LogicalKeyboardKey.arrowLeft, MzTableMove.left, MzTableMove.leftEdge),
    (LogicalKeyboardKey.arrowRight, MzTableMove.right, MzTableMove.rightEdge),
    (LogicalKeyboardKey.pageUp, MzTableMove.pageUp, MzTableMove.pageUp),
    (LogicalKeyboardKey.pageDown, MzTableMove.pageDown, MzTableMove.pageDown),
    (LogicalKeyboardKey.home, MzTableMove.rowStart, MzTableMove.tableStart),
    (LogicalKeyboardKey.end, MzTableMove.rowEnd, MzTableMove.tableEnd),
  ]) {
    bind(key, _Mods.none, MzMoveIntent(move));
    bind(key, _Mods.shift, MzExtendRangeIntent(move));
    bind(key, _Mods.command, MzMoveIntent(commandMove));
    bind(key, _Mods.commandShift, MzExtendRangeIntent(commandMove));
  }
  // Control+Tab leaves the table (below): with the command key Tab moves
  // between cells only where that key is Command.
  for (final mods in apple ? _Mods.values : const [_Mods.none, _Mods.shift]) {
    bind(
      LogicalKeyboardKey.tab,
      mods,
      MzMoveIntent(
        mods.hasShift ? MzTableMove.previousCell : MzTableMove.nextCell,
      ),
    );
  }
  void alt(LogicalKeyboardKey key, Intent intent, {bool shift = false}) =>
      map[SingleActivator(key, alt: true, shift: shift)] = intent;

  map[const SingleActivator(LogicalKeyboardKey.tab, control: true)] =
      const MzLeaveTableIntent();
  map[const SingleActivator(
    LogicalKeyboardKey.tab,
    control: true,
    shift: true,
  )] = const MzLeaveTableIntent(
    forward: false,
  );
  alt(LogicalKeyboardKey.arrowUp, const MzMoveRowIntent(MzTableMove.up));
  alt(LogicalKeyboardKey.arrowDown, const MzMoveRowIntent(MzTableMove.down));
  alt(LogicalKeyboardKey.home, const MzMoveRowIntent(MzTableMove.tableStart));
  alt(LogicalKeyboardKey.end, const MzMoveRowIntent(MzTableMove.tableEnd));
  alt(LogicalKeyboardKey.arrowLeft, const MzResizeColumnIntent(left: true));
  alt(LogicalKeyboardKey.arrowRight, const MzResizeColumnIntent(left: false));
  every(LogicalKeyboardKey.enter, const MzActivateIntent());
  every(LogicalKeyboardKey.numpadEnter, const MzActivateIntent());
  every(LogicalKeyboardKey.f2, const MzEditCellIntent());
  every(LogicalKeyboardKey.f4, const MzEditCellIntent());
  every(LogicalKeyboardKey.escape, const MzCancelIntent());
  every(LogicalKeyboardKey.space, const MzToggleRowIntent());
  every(LogicalKeyboardKey.contextMenu, const MzContextMenuIntent());
  bind(LogicalKeyboardKey.f10, _Mods.shift, const MzContextMenuIntent());
  for (final mods in const [_Mods.none, _Mods.shift]) {
    bind(LogicalKeyboardKey.delete, mods, const MzClearIntent());
    bind(LogicalKeyboardKey.backspace, mods, const MzClearIntent());
  }
  for (final mods in const [_Mods.command, _Mods.commandShift]) {
    bind(LogicalKeyboardKey.keyA, mods, const MzSelectAllIntent());
    bind(LogicalKeyboardKey.keyV, mods, const MzPasteIntent());
    bind(LogicalKeyboardKey.keyX, mods, const MzCutIntent());
    bind(LogicalKeyboardKey.keyY, mods, const MzRedoIntent());
  }
  bind(LogicalKeyboardKey.keyC, _Mods.command, const MzCopyIntent());
  bind(
    LogicalKeyboardKey.keyC,
    _Mods.commandShift,
    const MzCopyIntent(includeHeaders: true),
  );
  bind(LogicalKeyboardKey.keyD, _Mods.command, const MzFillDownIntent());
  alt(LogicalKeyboardKey.arrowDown, const MzFillRowIntent(), shift: true);
  alt(LogicalKeyboardKey.arrowUp, const MzFillRowIntent(up: true), shift: true);
  bind(LogicalKeyboardKey.keyZ, _Mods.command, const MzUndoIntent());
  bind(LogicalKeyboardKey.keyZ, _Mods.commandShift, const MzRedoIntent());
  return Map.unmodifiable(map);
}

final Map<ShortcutActivator, Intent> _controlShortcuts = _buildShortcuts(
  apple: false,
);

final Map<ShortcutActivator, Intent> _appleShortcuts = _buildShortcuts(
  apple: true,
);

/// Returns an unmodifiable map of default [MzTable] key bindings for
/// [platform].
///
/// Uses Command on [TargetPlatform.macOS] and [TargetPlatform.iOS] and Control
/// on all other platforms.
@internal
Map<ShortcutActivator, Intent> mzTableShortcutsFor(TargetPlatform platform) =>
    platform == TargetPlatform.macOS || platform == TargetPlatform.iOS
    ? _appleShortcuts
    : _controlShortcuts;

/// A keyboard focus movement target used by [MzMoveIntent],
/// [MzExtendRangeIntent], and [MzMoveRowIntent].
enum MzTableMove {
  /// One row or cell upward.
  up,

  /// One row or cell downward.
  down,

  /// One cell to the left, or collapses a tree branch or detail row in
  /// [MzCellFocusMode.row].
  left,

  /// One cell to the right, or expands a tree branch or detail row in
  /// [MzCellFocusMode.row].
  right,

  /// One viewport page of rows upward.
  pageUp,

  /// One viewport page of rows downward.
  pageDown,

  /// The first cell of the current row, or the first row in
  /// [MzCellFocusMode.row].
  rowStart,

  /// The last cell of the current row, or the last row in
  /// [MzCellFocusMode.row].
  rowEnd,

  /// The first cell of the first row.
  tableStart,

  /// The last cell of the last row.
  tableEnd,

  /// The next cell in reading order, wrapping to the next row and leaving the
  /// table past the last cell.
  nextCell,

  /// The previous cell in reading order, wrapping to the previous row and
  /// leaving the table before the first cell.
  previousCell,

  /// The first row in the current column (Control+Up, or Command+Up on Apple
  /// platforms).
  firstRow,

  /// The last row in the current column (Control+Down, or Command+Down on
  /// Apple platforms).
  lastRow,

  /// The leftmost cell of the current row (Control+Left, or Command+Left on
  /// Apple platforms); behaves like [left] in [MzCellFocusMode.row].
  leftEdge,

  /// The rightmost cell of the current row (Control+Right, or Command+Right on
  /// Apple platforms); behaves like [right] in [MzCellFocusMode.row].
  rightEdge,
}

/// An [Intent] requesting that the group header row keyed [key] at [index] be
/// expanded, collapsed, or toggled.
///
/// Dispatched on Enter, Space, or Left / Right when a group header row holds
/// keyboard focus. Handled first by the table's grouping configuration and
/// then by any enclosing [Action] registered above the table.
@immutable
final class MzToggleGroupIntent extends MzTableIntent {
  /// Creates an [MzToggleGroupIntent] for the group row keyed [key] at
  /// [index].
  const MzToggleGroupIntent({
    required this.key,
    required this.index,
    this.expand,
  });

  /// The identifier of the group row: its group key from
  /// [MzTableDelegate.groupAt], falling back to [MzTableDelegate.rowKey] or
  /// [index].
  final Object key;

  /// The zero-based index of the group row in the [MzTableDelegate].
  final int index;

  /// The requested expansion state: `true` to expand, `false` to collapse, or
  /// `null` to toggle the current state.
  final bool? expand;
}

/// An [Intent] bound to Control+Space (Command+Space on Apple platforms) that
/// selects the focused cell's column when column selection is enabled.
///
/// Applies when [MzTableSelection.cells] has `columns: true` or when
/// [MzTableSelection.columns] is active. Holding Shift adds the column to the
/// existing column selection.
final class MzSelectColumnIntent extends MzTableIntent {
  /// Creates an [MzSelectColumnIntent].
  const MzSelectColumnIntent();
}

/// The default action performed when a column header cell is tapped.
enum MzColumnIntent {
  /// Sorts the table by the tapped column when [MzTableSorting] is active.
  sort,

  /// Toggles selection of the tapped column in [MzCellRangeController].
  select,

  /// Performs no built-in action because a custom callback already handled the
  /// tap.
  handled,
}
