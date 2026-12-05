/// @docImport 'package:mz_table/src/navigation/mz_table_navigation.dart';
/// @docImport 'package:mz_table/src/table/mz_screen_pointer.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';

/// How the keyboard's focused cell of a table moves.
enum MzCellFocusMode {
  /// Over the cells (the default).
  cell,

  /// Over rows: the focused cell is always the row's first column that takes
  /// keys (not minimized, not without width), so Up / Down move between rows,
  /// Home / End go to the first / last row, Left / Right scroll the columns,
  /// and Tab and Shift+Tab leave the table. No cell shows the focus; the row
  /// does.
  row,

  /// Nowhere: no cell takes the keyboard focus.
  none,
}

/// Where a table's keyboard cursor is: a row (its index and, when the
/// delegate names rows, its key), a column id, and how it got there; or
/// a header cell ([MzCellPosition.header]).
///
/// An immutable value, as `TextEditingValue` is for a text field. The row
/// is found again by [rowKey] when the delegate gives keys
/// ([MzScreenPointer.rowIn]), else [row] is the index.
@immutable
class MzCellPosition {
  /// The cursor at row [row] (whose key is [rowKey]) in [column].
  const MzCellPosition({
    required this.row,
    this.rowKey,
    this.column,
    this.active = false,
    this.byKeyboard = false,
  }) : assert(
         row >= 0 || (rowKey == null && !active),
         'header row < 0 cannot have rowKey or active',
       );

  /// The cursor on the header's cell of [column], as a grid's header row
  /// takes the keyboard focus (Up from the first row): [level] 0 is the
  /// header row, 1 the band of the column's nearest collapsible group
  /// (`MzColumnGroup.collapsible`, with `MzTableHeader.onFoldChanged`), 2
  /// the next such group out. Its [row] is `-1 - level`.
  const MzCellPosition.header({
    required Object this.column,
    int level = 0,
    this.byKeyboard = false,
  }) : assert(level >= 0, 'level must be >= 0'),
       row = -1 - level,
       rowKey = null,
       active = false;

  /// Whether the cursor is on the header ([MzCellPosition.header]).
  bool get isHeader => row < 0;

  /// The header level of a [MzCellPosition.header] cursor (0 for the
  /// header row).
  int get headerLevel => -1 - row;

  /// The row's index when the cursor was put there; below zero on the
  /// header ([isHeader]).
  final int row;

  /// The row's key (`MzTableDelegate.rowKey`), or null when the delegate
  /// names no rows: the cursor then stays at [row].
  final Object? rowKey;

  /// The column's id, or null for the row alone (row focus).
  final Object? column;

  /// Whether the cell is active: its widget has the keys, or its editor is
  /// open.
  final bool active;

  /// Whether a key put the cursor here (a key shows the focus ring, a tap
  /// does not ask for it).
  final bool byKeyboard;

  /// This position with the fields given replaced.
  MzCellPosition copyWith({
    int? row,
    Object? rowKey,
    Object? column,
    bool? active,
    bool? byKeyboard,
  }) => MzCellPosition(
    row: row ?? this.row,
    rowKey: rowKey ?? this.rowKey,
    column: column ?? this.column,
    active: active ?? this.active,
    byKeyboard: byKeyboard ?? this.byKeyboard,
  );

  /// Whether this is the row [index] whose key is [key]: by key when the
  /// cursor has one, else by index.
  bool isRow(int index, Object? key) =>
      rowKey != null ? rowKey == key : row == index;

  @override
  bool operator ==(Object other) =>
      other is MzCellPosition &&
      other.row == row &&
      other.rowKey == rowKey &&
      other.column == column &&
      other.active == active &&
      other.byKeyboard == byKeyboard;

  @override
  int get hashCode => Object.hash(row, rowKey, column, active, byKeyboard);

  @override
  String toString() =>
      'MzCellPosition($row${rowKey == null ? '' : ' ($rowKey)'}, $column'
      '${active ? ', active' : ''}${byKeyboard ? ', keyboard' : ''})';
}

/// A table's keyboard cursor: a [ValueNotifier] of the [MzCellPosition] it
/// is at, or null before it is anywhere.
///
/// Follows `TextEditingController` (a `ValueNotifier` of an immutable
/// value): setting [value] from code moves the cursor and reports
/// nothing; the table reports the user's moves
/// (`MzTableNavigation.onCursorChanged`). It never clamps: the table finds
/// the row where it reads the cursor ([MzScreenPointer.rowIn]), as
/// `EditableText` clamps the selection where it uses it. The rows listen
/// to it and only repaint.
class MzCellCursor extends ValueNotifier<MzCellPosition?> {
  /// A cursor at [value], or nowhere.
  MzCellCursor([MzCellPosition? value]) : _at = value, super(null);

  MzCellPosition? _at;

  @override
  MzCellPosition? get value => _at;

  @override
  set value(MzCellPosition? value) {
    if (_at == value) return;
    _at = value;
    notifyListeners();
  }

  /// Moves the cursor, in its column, to row [row] keyed [rowKey] (off the
  /// table for null) telling no one, as `ScrollPosition.correctPixels`:
  /// the table's own move as it builds, when the key the cursor was on is
  /// gone (the app's change, rule 5).
  @internal
  void correct(int? row, {Object? rowKey}) => _at = switch ((row, _at)) {
    (final row?, final at?) => MzCellPosition(
      row: row,
      rowKey: rowKey,
      column: at.column,
      byKeyboard: at.byKeyboard,
    ),
    _ => null,
  };

  /// Puts the cursor on the cell at [row] in [column] ([rowKey] is the
  /// row's key, when the delegate names rows).
  void focusCell(int row, Object? column, {Object? rowKey}) =>
      value = MzCellPosition(row: row, rowKey: rowKey, column: column);

  /// Takes the cursor off the table.
  void clear() => value = null;
}

/// The data row that shows the focus of a row gone from index [at], as
/// the 1.x table did: the row now at its index when it is a data
/// row (the next row of its group moved up), else the data row before it
/// (the previous one of its group), else the next data row after it, else
/// the last one before it; null without data rows.
int? mzStandInRow(int at, MzTableDelegate delegate) {
  final count = delegate.rowCount;
  if (count <= 0) return null;
  bool isRow(int i) => delegate.rowKindAt(i).isRow;
  final q = at.clamp(0, count);
  if (q < count && isRow(q)) return q;
  if (q > 0 && isRow(q - 1)) return q - 1;
  for (var i = q + 1; i < count; i++) {
    if (isRow(i)) return i;
  }
  for (var i = q - 2; i >= 0; i--) {
    if (isRow(i)) return i;
  }
  return null;
}
