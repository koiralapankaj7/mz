/// @docImport 'package:mz_table/src/navigation/mz_table_intents.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';

/// The keyboard focus moved to another cell, by a key or a tap: the new
/// cell, reported to [MzTableNavigation.onCursorChanged]. The cursor
/// (`MzTableController.cursor`) has moved already: screen state changes
/// at once, as a `TextField`'s selection does, and `onChanged`-style
/// callbacks carry the new value (`TextField.onSelectionChanged`).
///
/// Only the user's input is reported (a key, a tap), never a change the
/// app makes ([MzCellCursor.value]), as `TextField.onChanged` is not
/// called for its controller's changes.
@immutable
class MzCursorChange {
  /// The focus is at [row], [column] now.
  const MzCursorChange({
    required this.row,
    required this.column,
    required this.cause,
    this.rowKey,
  });

  /// The cell's row index; null when the focus left the rows.
  final int? row;

  /// The row's key (`MzTableDelegate.rowKey`), when the delegate names
  /// rows.
  final Object? rowKey;

  /// The cell's column id; null when the focus left the rows.
  final Object? column;

  /// How the user did it: [SelectionChangedCause.keyboard] or
  /// [SelectionChangedCause.tap].
  final SelectionChangedCause cause;

  @override
  String toString() => _describe(this, 'MzCursorChange', row, rowKey, column);
}

/// A key moved the focus past the table's last row (Down, Page Down, the
/// table's end key on it), reported to [MzTableNavigation.onCursorPastEnd]:
/// the app may load more rows, as a list loads more on its
/// `ScrollEndNotification`. [row] is the last row's.
///
/// A one-shot user action that carries no new value (a subject and a
/// verb, D14).
@immutable
class MzCursorPastEnd {
  /// A key went past [row], the last row.
  const MzCursorPastEnd({
    required this.row,
    required this.column,
    this.rowKey,
    this.cause = SelectionChangedCause.keyboard,
  });

  /// The last row's index.
  final int row;

  /// The row's key (`MzTableDelegate.rowKey`), when the delegate names
  /// rows.
  final Object? rowKey;

  /// The focused cell's column id.
  final Object column;

  /// How the user did it: a key.
  final SelectionChangedCause cause;

  @override
  String toString() => _describe(this, 'MzCursorPastEnd', row, rowKey, column);
}

/// Enter activated the focused cell, and no editor took it: the table's
/// [MzActivateIntent], as a focused `InkWell` hears Enter, reported to
/// [MzTableNavigation.onCellActivate].
///
/// A one-shot user action that carries no new value (D14).
@immutable
class MzCellActivate {
  /// The cell at [row], [column] is activated.
  const MzCellActivate({
    required this.row,
    required this.column,
    this.rowKey,
    this.cause = SelectionChangedCause.keyboard,
  });

  /// The cell's row index.
  final int row;

  /// The row's key (`MzTableDelegate.rowKey`), when the delegate names
  /// rows.
  final Object? rowKey;

  /// The cell's column id.
  final Object column;

  /// How the user did it: a key.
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

/// Keyboard navigation for an [MzTable] or [MzSliverTable] (`navigation:`):
/// a focused row ([MzTableNavigation.rows]) or cell
/// ([MzTableNavigation.cells]) the keys move, shown while the table holds
/// the focus. The focus is the table's cell cursor
/// ([MzTableController.cursor]), by row key (else index) and column id.
///
/// The keys are the table's defaults ([MzTable.defaultShortcuts]: arrows,
/// Page Up / Down, Home / End, Tab, Enter, Escape, Space, the command
/// keys) in a `Shortcuts` widget, over which [shortcuts] binds others, and
/// [actions] replaces what an intent does, as `DefaultTextEditingShortcuts`
/// and `EditableText`'s overridable actions work. Enter in row mode is
/// [MzActivateIntent]: an app overrides it through [actions].
@immutable
class MzTableNavigation with Diagnosticable {
  /// A focused row: Up and Down (Page Up / Down, Home / End) move it, Enter
  /// activates it ([MzCellActivate] to [onCellActivate]; an app's
  /// [actions] for [MzActivateIntent] replace it), Tab leaves the table.
  const MzTableNavigation.rows({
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

  /// A focused cell: the arrows move it over the cells [canActivate]
  /// allows, Tab and Shift+Tab go through them in reading order (past the
  /// last one the focus leaves the table), Enter activates the cell
  /// ([MzCellActivate]).
  const MzTableNavigation.cells({
    this.canActivate,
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

  /// Which cells the keyboard's focus may take; every cell when null.
  ///
  /// An editable table also asks it which cells edit. It is compared by
  /// identity, as `SliverChildBuilderDelegate` compares its builder: a new
  /// function rebuilds every row of an editable table, so keep it stable
  /// (a method tear-off or a top-level function, not a closure made in
  /// `build`).
  final bool Function(MzTableVicinity cell)? canActivate;

  /// How the focus moves: over cells, over rows (resting on the first
  /// column) or nowhere.
  final MzCellFocusMode focusMode;

  /// Whether the table taking the focus (Tab into it, code) brings the
  /// focused cell along: the last one when its row still shows, else the
  /// first cell, scrolled into view. Off: the first key places it.
  final bool focusOnEntry;

  /// Whether a widget inside a body cell taking the focus scrolls its cell
  /// into view.
  final bool revealFocusedCells;

  /// Whether a focused row the rows no longer have (removed, filtered
  /// out) gives the next key the row now at its index, clamped to the
  /// rows. Off, the first key places the focus again.
  final bool handsFocusOn;

  /// Whether the keys (Up from the first row) and a screen reader's focus
  /// reach the header row; off, the header is the mouse's only (AG Grid's
  /// `suppressHeaderFocus`).
  final bool header;

  /// Down on the last row hands the focus on to what follows the rows (a
  /// "load more" after them): true when it took the focus, else
  /// [onCursorPastEnd] hears of the key.
  final bool Function()? focusAfterRows;

  /// Called when a key or a tap moves the keyboard focus, with the new
  /// cell, as `TextField.onSelectionChanged` gets the new selection.
  ///
  /// Only input is reported, never a move the app makes.
  final ValueChanged<MzCursorChange>? onCursorChanged;

  /// Called when Down, Page Down or the table's end key is pressed on the
  /// last row.
  final ValueChanged<MzCursorPastEnd>? onCursorPastEnd;

  /// Called when Enter activates the focused cell (no editor took it).
  final ValueChanged<MzCellActivate>? onCellActivate;

  /// Key bindings over the table's defaults.
  final Map<ShortcutActivator, Intent>? shortcuts;

  /// Actions over the table's own: an [Action] here replaces what the
  /// table does for its intent type (an `Actions` widget above the table
  /// does too: the table's actions are overridable, `Action.overridable`).
  final Map<Type, Action<Intent>>? actions;

  /// Whether the focus rests on rows.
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
      ('focusAfterRows', focusAfterRows),
      ('onCursorChanged', onCursorChanged),
      ('onCursorPastEnd', onCursorPastEnd),
      ('onCellActivate', onCellActivate),
    ]) {
      a(ObjectFlagProperty<Function>.has(name, fn));
    }
  }
}
