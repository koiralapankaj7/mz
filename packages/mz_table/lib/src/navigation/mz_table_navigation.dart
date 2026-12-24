/// @docImport 'package:mz_table/src/navigation/mz_table_intents.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_style.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';

/// Event reported to [MzTableNavigation.onCursorChanged] when user input moves
/// keyboard focus to another cell or out of the rows.
///
/// By the time this event is delivered, [MzTableController.cursor] has already
/// been updated to the new position. Only user input (keyboard navigation or
/// pointer taps) triggers this event; programmatic writes to
/// [MzCellCursor.value] do not.
@immutable
class MzCursorChange {
  /// Creates an [MzCursorChange] recording a cursor move to [row] and [column]
  /// triggered by [cause].
  const MzCursorChange({
    required this.row,
    required this.column,
    required this.cause,
    this.rowKey,
  });

  /// The new focused row index, or `null` when focus left the table rows.
  final int? row;

  /// The row's key from [MzTableDelegate.rowKey], or `null` if the delegate
  /// does not assign keys or focus left the rows.
  final Object? rowKey;

  /// The new focused column identifier, or `null` when focus left the rows.
  final Object? column;

  /// The input mechanism that moved the cursor, such as
  /// [SelectionChangedCause.keyboard] or [SelectionChangedCause.tap].
  final SelectionChangedCause cause;

  @override
  String toString() => _describe(this, 'MzCursorChange', row, rowKey, column);
}

/// Event reported to [MzTableNavigation.onCursorPastEnd] when a navigation key
/// attempts to move focus past the table's last row.
///
/// Emitted on Down, Page Down, or table-end navigation from the final row so
/// applications can trigger incremental loading or move focus elsewhere.
@immutable
class MzCursorPastEnd {
  /// Creates an [MzCursorPastEnd] for a navigation attempt past [row] in
  /// [column].
  const MzCursorPastEnd({
    required this.row,
    required this.column,
    this.rowKey,
    this.cause = SelectionChangedCause.keyboard,
  });

  /// The delegate index of the last row.
  final int row;

  /// The last row's key from [MzTableDelegate.rowKey], or `null` if unkeyed.
  final Object? rowKey;

  /// The identifier of the currently focused column.
  final Object column;

  /// The input mechanism that triggered the event.
  ///
  /// Defaults to [SelectionChangedCause.keyboard].
  final SelectionChangedCause cause;

  @override
  String toString() => _describe(this, 'MzCursorPastEnd', row, rowKey, column);
}

/// Event reported to [MzTableNavigation.onCellActivate] when Enter activates
/// the focused row or cell without an inline editor consuming the event.
///
/// Triggered by the table's built-in [MzActivateIntent] handler.
@immutable
class MzCellActivate {
  /// Creates an [MzCellActivate] for the cell at [row] in [column].
  const MzCellActivate({
    required this.row,
    required this.column,
    this.rowKey,
    this.cause = SelectionChangedCause.keyboard,
  });

  /// The delegate index of the activated row.
  final int row;

  /// The activated row's key from [MzTableDelegate.rowKey], or `null` if
  /// unkeyed.
  final Object? rowKey;

  /// The identifier of the activated column.
  final Object column;

  /// The input mechanism that activated the cell.
  ///
  /// Defaults to [SelectionChangedCause.keyboard].
  final SelectionChangedCause cause;

  @override
  String toString() => _describe(this, 'MzCellActivate', row, rowKey, column);
}

String _describe(
  Object event,
  String name,
  int? row,
  Object? rowKey,
  Object? column,
) =>
    '${objectRuntimeType(event, name)}($row'
    '${rowKey == null ? '' : ' ($rowKey)'}, $column)';

/// Configuration for keyboard focus, cursor movement, and shortcut overrides in
/// an [MzTable] or [MzSliverTable].
///
/// Supports either row-level focus ([MzTableNavigation.rows]) or cell-level
/// focus ([MzTableNavigation.cells]), stored in [MzTableController.cursor] by
/// row key (or index) and column identifier.
///
/// Default bindings from [MzTable.defaultShortcuts] are installed in an
/// internal [Shortcuts] widget; [shortcuts] layers additional or replacement
/// bindings on top, and [actions] replaces individual [MzTableIntent]
/// handlers (which are also overridable from ancestor [Actions] widgets via
/// [Action.overridable]).
///
/// ```dart
/// MzTable.builder(
///   rowCount: orders.length,
///   rowKey: (index) => orders[index].id,
///   columns: columns,
///   navigation: MzTableNavigation.cells(
///     focusOnEntry: true,
///     onCellActivate: (event) => openOrder(orders[event.row]),
///   ),
/// );
/// ```
///
/// See also:
///
///  * [MzCellCursor], which holds the active [MzCellPosition].
///  * [MzTableIntent], the set of built-in intents handled by the table.
///  * [MzTable.defaultShortcuts], the platform default key bindings.
@immutable
class MzTableNavigation with Diagnosticable {
  /// Creates an [MzTableNavigation] configured for row-level focus
  /// ([MzCellFocusMode.row]).
  ///
  /// Up, Down, Page Up, Page Down, Home, and End move focus between rows;
  /// Enter activates the focused row via [onCellActivate] (or a custom
  /// [MzActivateIntent] handler in [actions]); Tab and Shift+Tab leave the
  /// table. Sets [canActivate] to `null` and [revealFocusedCells] to `false`.
  const MzTableNavigation.rows({
    this.nextFocusableRow,
    this.focusAfterRows,
    this.onCursorChanged,
    this.onCursorPastEnd,
    this.onCellActivate,
    this.focusOnEntry = false,
    this.handsFocusOn = true,
    this.header = true,
    this.shortcuts,
    this.actions,
  }) : focusMode = MzCellFocusMode.row,
       canActivate = null,
       revealFocusedCells = false;

  /// Creates an [MzTableNavigation] configured for cell-level focus
  /// ([MzCellFocusMode.cell] by default).
  ///
  /// Arrow keys move focus across cells permitted by [canActivate], Tab and
  /// Shift+Tab traverse cells in reading order (exiting the table past the
  /// first or last cell), and Enter activates the focused cell via
  /// [onCellActivate].
  const MzTableNavigation.cells({
    this.canActivate,
    this.nextFocusableRow,
    this.focusMode = MzCellFocusMode.cell,
    this.focusOnEntry = false,
    this.revealFocusedCells = true,
    this.handsFocusOn = true,
    this.header = true,
    this.focusAfterRows,
    this.onCursorChanged,
    this.onCursorPastEnd,
    this.onCellActivate,
    this.shortcuts,
    this.actions,
  });

  /// Predicate that determines whether keyboard focus (and inline editing) can
  /// enter `cell`.
  ///
  /// When `null`, every cell is focusable. Compared by function identity on
  /// editable tables, so supplying a tear-off or top-level function rather
  /// than an inline closure in `build` avoids rebuilding rows unnecessarily.
  ///
  /// A key asks it for each cell it passes on the way to the next one it may
  /// enter, up to the table's end when there is none: a million refused rows
  /// in a row cost that key press a million calls. Give [nextFocusableRow] too
  /// when long runs of rows may be refused.
  final bool Function(MzTableVicinity cell)? canActivate;

  /// The first row from `row` on, `row` itself included, that keyboard focus
  /// may rest on, going down when `forward` is true and up otherwise; `null`
  /// when there is none that way.
  ///
  /// Lets a key pass over a run of rows at once instead of asking about each
  /// of them. Such a row is a data row that is enabled and has a cell
  /// [canActivate] permits, or a group row. A row the table then finds it may
  /// not enter is passed too, so an answer that comes too early only costs
  /// another call; one that comes too late hides the rows before it from the
  /// keyboard.
  ///
  /// When `null`, each row on the way is asked about ([canActivate],
  /// [MzTableDelegate.isRowEnabled], [MzRowStyle.enabled]), except the runs of
  /// placeholders and custom rows that [MzTableDelegate.rowRuns] tells.
  ///
  /// ```dart
  /// // Only the rows still open may be entered; `open` holds them in order.
  /// MzTableNavigation.cells(
  ///   canActivate: (cell) => !orders[cell.row].closed,
  ///   nextFocusableRow: (row, {required forward}) {
  ///     final at = lowerBound(open, row);
  ///     if (at < open.length && open[at] == row) return row;
  ///     final next = forward ? at : at - 1;
  ///     return next < 0 || next >= open.length ? null : open[next];
  ///   },
  /// )
  /// ```
  final int? Function(int row, {required bool forward})? nextFocusableRow;

  /// How keyboard focus moves across the table.
  ///
  /// Fixed to [MzCellFocusMode.row] in [MzTableNavigation.rows] and defaults
  /// to [MzCellFocusMode.cell] in [MzTableNavigation.cells].
  final MzCellFocusMode focusMode;

  /// Whether focusing the table (such as via Tab entry or
  /// [FocusNode.requestFocus]) immediately places and reveals a focused cell.
  ///
  /// Defaults to `false`, waiting for the first navigation key before placing
  /// the cursor. When `true`, restores the last focused row if still present
  /// or focuses the first cell.
  final bool focusOnEntry;

  /// Whether a focusable widget inside a body cell automatically scrolls its
  /// cell into view upon gaining focus.
  ///
  /// Defaults to `true` in [MzTableNavigation.cells] and is `false` in
  /// [MzTableNavigation.rows].
  final bool revealFocusedCells;

  /// Whether removing or filtering out the currently focused row hands focus
  /// to the stand-in row at the clamped index on the next key press.
  ///
  /// Defaults to `true`. When `false`, the next navigation key places focus
  /// from the beginning.
  final bool handsFocusOn;

  /// Whether keyboard navigation (Up from the first row) and screen reader
  /// focus can enter the header row.
  ///
  /// Defaults to `true`. When `false`, the header responds only to pointer
  /// interaction.
  final bool header;

  /// Callback called when pressing Down on the last row to optionally transfer
  /// focus to a widget below the table (such as a load-more control).
  ///
  /// Returning `true` indicates that focus was consumed; returning `false` (or
  /// omitting this callback) falls through to [onCursorPastEnd].
  final bool Function()? focusAfterRows;

  /// Callback called when user input (keyboard or tap) moves the cursor.
  ///
  /// Not called for programmatic changes to [MzTableController.cursor].
  final ValueChanged<MzCursorChange>? onCursorChanged;

  /// Callback called when Down, Page Down, or table-end navigation is pressed
  /// on the last row and [focusAfterRows] does not consume focus.
  final ValueChanged<MzCursorPastEnd>? onCursorPastEnd;

  /// Callback called when Enter activates the focused row or cell and no
  /// inline editor consumes the event.
  final ValueChanged<MzCellActivate>? onCellActivate;

  /// Additional or replacement shortcut bindings layered over
  /// [MzTable.defaultShortcuts].
  final Map<ShortcutActivator, Intent>? shortcuts;

  /// Custom [Action] overrides layered over the table's built-in intent
  /// handlers.
  ///
  /// Built-in table actions are also overridable from an ancestor [Actions]
  /// widget via [Action.overridable].
  ///
  /// These are for this table alone: a table inside it (in a detail area, in a
  /// cell) has its own.
  final Map<Type, Action<Intent>>? actions;

  /// Whether [focusMode] is [MzCellFocusMode.row].
  bool get rows => focusMode == MzCellFocusMode.row;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    a(EnumProperty('focusMode', focusMode));
    a(DiagnosticsProperty<bool>('focusOnEntry', focusOnEntry));
    a(DiagnosticsProperty<bool>('revealFocusedCells', revealFocusedCells));
    a(DiagnosticsProperty<bool>('handsFocusOn', handsFocusOn));
    a(FlagProperty('header', value: header, ifFalse: 'header off'));
    for (final (name, fn) in <(String, Function?)>[
      ('canActivate', canActivate),
      ('nextFocusableRow', nextFocusableRow),
      ('focusAfterRows', focusAfterRows),
      ('onCursorChanged', onCursorChanged),
      ('onCursorPastEnd', onCursorPastEnd),
      ('onCellActivate', onCellActivate),
    ]) {
      a(ObjectFlagProperty<Function>.has(name, fn));
    }
  }
}
