/// @docImport 'package:mz_table/src/selection/mz_cell_range.dart';
/// @docImport 'package:mz_table/src/selection/mz_table_selection.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart'
    show MzCellEditEndReason;

/// A built-in [MzTable] keyboard action.
///
/// The table maps keys to these intents ([MzTable.defaultShortcuts], with
/// `MzTableNavigation.shortcuts` over them) and registers an [Action] for
/// each one around its focus node, so:
///
///  * `MzTableNavigation.shortcuts` moves or adds bindings;
///  * an [Actions] widget above the table, or `MzTableNavigation.actions`
///    for one table, replaces what an intent does;
///  * [Actions.invoke] with a context inside the table runs one, for
///    example from a toolbar in a cell or a test.
///
/// A built-in action that has nothing to do (Tab past the last cell,
/// Control+A with nothing to select) leaves the key unhandled, so it
/// reaches the [Shortcuts] above the table (Tab moves the focus on).
@immutable
sealed class MzTableIntent extends Intent {
  /// Abstract const constructor, for subclasses.
  const MzTableIntent();
}

/// Moves the focused row or cell ([MzTableMove]).
final class MzMoveIntent extends MzTableIntent {
  /// Moves the focus by [move].
  const MzMoveIntent(this.move) : extendsRange = false;

  /// The move a range extension ([MzExtendRangeIntent]) runs to take the
  /// focus to the range's new end: it goes over group rows, and the
  /// features hear no plain move (the ranges do not give way to it).
  const MzMoveIntent.extendingRange(this.move) : extendsRange = true;

  /// Where the focus goes.
  final MzTableMove move;

  /// Whether this is the move of a range extension
  /// ([MzMoveIntent.extendingRange]).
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

/// Extends the active cell range from its anchor by [move], as Shift with
/// an arrow key does in a spreadsheet.
///
/// In range selection mode (`MzTableSelection.cells(range: true)`) with
/// keyboard cells (`MzTableNavigation.cells`), the end of the active range
/// opposite its anchor moves by [move] and takes the keyboard focus; with
/// no range yet, one starts at the focused cell. Otherwise it moves the
/// focus like an [MzMoveIntent] with the same [move].
///
/// Shift with the arrow keys, Page Up / Down and Home / End (and with the
/// command key, Home / End to the table's corners) are bound to it.
final class MzExtendRangeIntent extends MzTableIntent {
  /// Extends the range by [move].
  const MzExtendRangeIntent(this.move);

  /// Where the range's moving end goes.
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

/// Activates the focused row or cell (`MzCellActivate` to
/// `MzTableNavigation.onCursorChanged`), edits a cell with an editor,
/// toggles a group row. An app's `MzTableNavigation.actions` for it
/// replace what Enter does.
final class MzActivateIntent extends MzTableIntent {
  /// Activates the focused row or cell.
  const MzActivateIntent();
}

/// Starts editing the focused cell when its column has an editor; when the
/// focus rests on rows (`MzCellFocusMode.row`), the row's first editable
/// cell. With a [cell], edits that cell (a screen reader's "Edit" action
/// on it).
final class MzEditCellIntent extends MzTableIntent {
  /// Edits [cell], else the focused cell.
  const MzEditCellIntent({this.cell});

  /// The cell to edit; null for the focused one.
  final MzTableVicinity? cell;
}

/// Drops a row edit `MzTableEditing.validateRow` left pending on the
/// focused row.
///
/// With nothing to drop the key is left unhandled, so it reaches the
/// [Shortcuts] above the table (Escape closes a dialog); the focused cell
/// stays where it is.
final class MzCancelIntent extends MzTableIntent {
  /// Cancels.
  const MzCancelIntent();
}

/// Commits [input] (an editor's text, or the value it picked) as the end
/// of the edit of [cell] by [reason]: the table parses and checks it and
/// reports it (`MzCellEditEnd`), or keeps the editor open with the
/// message that refuses it (the draft's `MzEditDraft.error`). The
/// action's result is that message, or null.
///
/// A cell editor invokes it from its own context ([Actions.invoke]), as
/// `EditableText` invokes the text intents its field's actions answer: an
/// editor (the built-in ones, or an app's `MzColumn.editor`) asks the
/// table through the intents alone. An editor whose cell no longer shows
/// it (its row or column gone) commits nothing.
final class MzCommitEditIntent extends MzTableIntent {
  /// Commits [input] for [cell] by [reason].
  const MzCommitEditIntent(
    this.cell,
    this.input,
    this.reason, {
    this.picked = false,
  });

  /// The cell whose edit ends.
  final MzTableVicinity cell;

  /// The editor's text, or the value it picked.
  final Object? input;

  /// Why the edit ends.
  final MzCellEditEndReason reason;

  /// Whether [input] was picked from the editor's picker (a choice list,
  /// a date picker): in a row edit (`MzEditMode.row`) the pick joins the
  /// row's values and the row's edit goes on, on the cell, its picker
  /// waiting for Enter, Space or a tap; else the edit ends as by
  /// [reason].
  final bool picked;
}

/// Cancels the edit of [cell] (`MzCellEditEnd` with
/// [MzCellEditEndReason.escape]), as an editor's list closed without a
/// pick does; in a row edit (`MzEditMode.row`) the row's edit goes on, on
/// the cell, its picker waiting (Escape cancels the row). Invoked by an
/// editor, as [MzCommitEditIntent] is.
final class MzCancelEditIntent extends MzTableIntent {
  /// Cancels the edit of [cell].
  const MzCancelEditIntent(this.cell);

  /// The cell whose edit is cancelled.
  final MzTableVicinity cell;
}

/// The text of [cell]'s editor changed to [value] as the user typed: the
/// table reports it (`MzCellEditUpdate`), as `EditableText` calls
/// `onChanged`. Invoked by an editor, as [MzCommitEditIntent] is.
final class MzEditChangedIntent extends MzTableIntent {
  /// [cell]'s editor now holds [value].
  const MzEditChangedIntent(this.cell, this.value);

  /// The cell edited.
  final MzTableVicinity cell;

  /// The editor's text.
  final TextEditingValue value;
}

/// Toggles the selection of the focused row (or a group row's expansion).
final class MzToggleRowIntent extends MzTableIntent {
  /// Toggles the focused row.
  const MzToggleRowIntent();
}

/// Moves the focused row (with `MzTable.rowReordering`) as a drag would drop
/// it: [MzTableMove.up] and [MzTableMove.down] past the row before or
/// after it, [MzTableMove.tableStart] and [MzTableMove.tableEnd] to the
/// first or last place; Alt+Up, Alt+Down, Alt+Home and Alt+End (Option on
/// macOS), as the WAI-ARIA rearrangeable listbox does.
final class MzMoveRowIntent extends MzTableIntent {
  /// Moves the focused row by [move].
  const MzMoveRowIntent(this.move);

  /// Where the row goes.
  final MzTableMove move;

  @override
  bool operator ==(Object other) =>
      other is MzMoveRowIntent && other.move == move;

  @override
  int get hashCode => move.hashCode;
}

/// Moves the focused cell's column's trailing edge the way the arrow
/// points (with `MzTable.columnResizing`), by
/// `MzColumnResizing.keyboardStep`: Alt+Left and Alt+Right, so Alt+Right
/// widens a column in left-to-right text and narrows it in right-to-left
/// text, as `Slider`'s arrow keys step its value.
final class MzResizeColumnIntent extends MzTableIntent {
  /// Moves the edge left, or right without [left].
  const MzResizeColumnIntent({required this.left});

  /// Whether the edge moves left.
  final bool left;

  @override
  bool operator ==(Object other) =>
      other is MzResizeColumnIntent && other.left == left;

  @override
  int get hashCode => Object.hash(MzResizeColumnIntent, left);
}

/// Moves the focused cell's column one place the way the arrow points
/// (with `MzTable.columnReordering`), as a drag would drop it: the
/// header's Ctrl+Shift+Left and Ctrl+Shift+Right, as the 1.x table bound them
/// (in the rows Ctrl+Shift with an arrow extends the cell range to the
/// data's edge, as in a spreadsheet).
final class MzMoveColumnIntent extends MzTableIntent {
  /// Moves the column left, or right without [left].
  const MzMoveColumnIntent({required this.left});

  /// Whether the column moves left.
  final bool left;

  @override
  bool operator ==(Object other) =>
      other is MzMoveColumnIntent && other.left == left;

  @override
  int get hashCode => Object.hash(MzMoveColumnIntent, left);
}

/// A column key's action: enabled while its setting is on and a cell has
/// the cursor; it acts on that cell's column.
@internal
class MzColumnKeyAction<T extends Intent> extends Action<T> {
  /// An action that calls [act] on [column] while [on].
  MzColumnKeyAction(this.on, this.act, this.column);

  /// Whether the setting is on.
  final bool Function() on;

  /// Acts on the column.
  final bool Function(T intent, Object column) act;

  /// The column the cursor is on.
  final Object? Function() column;

  @override
  bool isEnabled(T intent) => on() && column() != null;

  @override
  Object? invoke(T intent) => act(intent, column()!);
}

/// Selects every shown row, or every cell in range mode.
final class MzSelectAllIntent extends MzTableIntent {
  /// Selects all.
  const MzSelectAllIntent();
}

/// Copies the active cell range (range mode).
final class MzCopyIntent extends MzTableIntent {
  /// Copies, with the column titles on top when [includeHeaders].
  const MzCopyIntent({this.includeHeaders = false});

  /// Whether the copy starts with a row of column titles.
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

/// Pastes into the active cell range (range mode).
final class MzPasteIntent extends MzTableIntent {
  /// Pastes.
  const MzPasteIntent();
}

/// Copies, then clears the active cell range (range mode).
final class MzCutIntent extends MzTableIntent {
  /// Cuts.
  const MzCutIntent();
}

/// Hands the active cell range to `MzTableClipboard.onClear` (range mode).
final class MzClearIntent extends MzTableIntent {
  /// Clears.
  const MzClearIntent();
}

/// Fills the active cell range down from its top row through
/// `MzTableEditing.onFill`, as the fill handle does (range mode): a range
/// of one row fills from the row above. Bound to Ctrl+D (Command+D on
/// Apple platforms), as in spreadsheets.
final class MzFillDownIntent extends MzTableIntent {
  /// Fills down.
  const MzFillDownIntent();
}

/// Fills the row below the active cell range (above it when [up]) from
/// the range through `MzTableEditing.onFill`, as dragging the fill handle
/// one row does (range mode): the range is the source, so a series goes
/// on, and the range and the filled row end selected, so the next press
/// fills one more. The keyboard's fill series and fill up. Bound to
/// Alt+Shift+Down and Alt+Shift+Up.
final class MzFillRowIntent extends MzTableIntent {
  /// Fills the next row, down or [up].
  const MzFillRowIntent({this.up = false});

  /// Whether the row above the range fills.
  final bool up;
}

/// Undoes the last edit of an `MzTableEditing` source.
final class MzUndoIntent extends MzTableIntent {
  /// Undoes.
  const MzUndoIntent();
}

/// Redoes the last undone edit of an `MzTableEditing` source.
final class MzRedoIntent extends MzTableIntent {
  /// Redoes.
  const MzRedoIntent();
}

/// Moves the keyboard focus out of the table, to the next focusable widget
/// after it ([forward]) or the one before it: the way out of a table whose
/// Tab moves between cells (`MzTableNavigation.cells`).
///
/// Control+Tab and Control+Shift+Tab are bound to it on every platform (as
/// on macOS, where Control+Tab leaves a text view). Browsers keep
/// Control+Tab for their own tabs: on the web, Tab past the last cell (or
/// Shift+Tab before the first) leaves the table.
final class MzLeaveTableIntent extends MzTableIntent {
  /// Leaves the table forward, or backward without [forward].
  const MzLeaveTableIntent({this.forward = true});

  /// Whether the focus goes to the widget after the table.
  final bool forward;

  @override
  bool operator ==(Object other) =>
      other is MzLeaveTableIntent && other.forward == forward;

  @override
  int get hashCode => Object.hash(MzLeaveTableIntent, forward);
}

/// Opens the context menu of the focused row or cell.
final class MzContextMenuIntent extends MzTableIntent {
  /// Opens the context menu.
  const MzContextMenuIntent();
}

// The default bindings. Every key binds exactly (Flutter's
// SingleActivator), so each modifier variant the table answers is listed:
// Shift and the command key (Command on Apple platforms, Control elsewhere,
// as Flutter's DefaultTextEditingShortcuts) leave most keys doing what they
// do alone, and Shift with a move key extends the cell range.

/// A modifier combination of a binding: none, Shift, the command key, or
/// both.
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

/// The default [MzTable] key bindings on [platform]: the command keys use
/// Command on macOS and iOS and Control elsewhere.
@internal
Map<ShortcutActivator, Intent> mzTableShortcutsFor(TargetPlatform platform) =>
    platform == TargetPlatform.macOS || platform == TargetPlatform.iOS
    ? _appleShortcuts
    : _controlShortcuts;

/// A move of the keyboard focus in an `MzTable`, for `MzMoveIntent`.
enum MzTableMove {
  /// The row (or cell) above.
  up,

  /// The row (or cell) below.
  down,

  /// The cell to the left; in row mode, collapses a tree or detail row.
  left,

  /// The cell to the right; in row mode, expands a tree or detail row.
  right,

  /// One page of rows up.
  pageUp,

  /// One page of rows down.
  pageDown,

  /// The first cell of the row (the first row in row mode).
  rowStart,

  /// The last cell of the row (the last row in row mode).
  rowEnd,

  /// The first cell of the first row.
  tableStart,

  /// The last cell of the last row.
  tableEnd,

  /// The next cell, wrapping to the next row; past the last cell focus
  /// leaves the table.
  nextCell,

  /// The previous cell, wrapping to the previous row.
  previousCell,

  /// The first row, in the focused column (Control+Up, Command+Up on Apple
  /// platforms).
  firstRow,

  /// The last row, in the focused column (Control+Down).
  lastRow,

  /// The leftmost cell of the row (Control+Left); in row mode as [left].
  leftEdge,

  /// The rightmost cell of the row (Control+Right); in row mode as
  /// [right].
  rightEdge,
}

/// Asks to fold or unfold the group row keyed [key] at [index] (Enter,
/// Space, or Left / Right on the group row that holds the keyboard focus).
///
/// The table holds no grouping: the table's grouping feature handles the
/// intent first, then any [Action] for it above the table, which writes
/// the grouping (the app's or its collection's). [expand] is true for
/// unfold, false for fold, null for flip.
@immutable
class MzToggleGroupIntent extends Intent {
  /// Asks to fold, unfold ([expand]) or flip the group row keyed [key].
  const MzToggleGroupIntent({
    required this.key,
    required this.index,
    this.expand,
  });

  /// The group row's key: its group's key (`MzTableDelegate.groupAt`),
  /// else its row key, else its index.
  final Object key;

  /// The group row's index in the delegate.
  final int index;

  /// True: unfold; false: fold; null: flip.
  final bool? expand;
}

/// Ctrl/Cmd+Space in a table that selects columns
/// ([MzTableSelection.cells] with `columns: true`): selects the focused
/// cell's column (Shift adds it to the selected columns).
final class MzSelectColumnIntent extends Intent {
  /// Selects the focused cell's column.
  const MzSelectColumnIntent();
}

/// What a header tap does.
enum MzColumnIntent {
  /// Sort by the column (with `MzTableSorting`).
  sort,

  /// Toggle the column in [MzCellRangeController].
  select,

  /// Nothing more; the callback handled it.
  handled,
}
