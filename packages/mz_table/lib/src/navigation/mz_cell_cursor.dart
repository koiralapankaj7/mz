/// @docImport 'package:mz_table/src/columns/mz_column.dart';
/// @docImport 'package:mz_table/src/header/mz_table_header.dart';
/// @docImport 'package:mz_table/src/navigation/mz_table_navigation.dart';
/// @docImport 'package:mz_table/src/table/mz_screen_pointer.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';

const Object _unset = Object();

/// How keyboard focus moves across cells and rows of a table.
///
/// See also:
///
///  * [MzTableNavigation.focusMode], which configures this mode on a table.
enum MzCellFocusMode {
  /// Focus moves individually across visible cells.
  ///
  /// This is the default for [MzTableNavigation.cells].
  cell,

  /// Focus moves across rows rather than individual cells.
  ///
  /// The cursor rests on each row's first focusable column (neither minimized
  /// nor zero-width). Up and Down move between rows, Home and End jump to the
  /// first or last row, Left and Right scroll columns horizontally (or toggle
  /// tree/detail expansion), and Tab / Shift+Tab leave the table. The focus
  /// ring highlights the row instead of an individual cell.
  row,

  /// No cell or row accepts keyboard focus.
  none,
}

/// An immutable address identifying where a table's keyboard cursor currently
/// rests.
///
/// Represents either a body cell (by [row] index, optional [rowKey], and
/// [column] identifier) or a header cell constructed with
/// [MzCellPosition.header]. When the table's [MzTableDelegate] provides row
/// keys, the table tracks the cursor by [rowKey] across row reorders and
/// updates; otherwise it tracks by [row].
///
/// See also:
///
///  * [MzCellCursor], the [ValueNotifier] that holds the active
///    [MzCellPosition].
///  * [MzTableController.cursor], which exposes the cursor on a table
///    controller.
@immutable
class MzCellPosition {
  /// Creates an [MzCellPosition] at [row] (optionally keyed by [rowKey]) in
  /// [column].
  ///
  /// When [row] is negative (representing a header position), [rowKey] must be
  /// `null` and [active] must be `false`.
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

  /// Creates an [MzCellPosition] targeting the header cell of [column] at
  /// header [level].
  ///
  /// The [level] must be greater than or equal to `0`, where `0` is the main
  /// header row, `1` is the nearest enclosing collapsible [MzColumnGroup] band
  /// (when [MzTableHeader.onFoldChanged] is configured), and higher levels
  /// walk outward to outer collapsible bands. The resulting [row] is
  /// `-1 - level`, [rowKey] is `null`, and [active] is `false`.
  const MzCellPosition.header({
    required Object this.column,
    int level = 0,
    this.byKeyboard = false,
  }) : assert(level >= 0, 'level must be >= 0'),
       row = -1 - level,
       rowKey = null,
       active = false;

  /// Whether this position targets a header row or header group band created
  /// with [MzCellPosition.header] (`row < 0`).
  bool get isHeader => row < 0;

  /// The zero-based header level (`-1 - row`) when [isHeader] is `true`.
  int get headerLevel => -1 - row;

  /// The delegate row index when this position was created, or `-1 - level`
  /// when [isHeader] is `true`.
  final int row;

  /// The row's key from [MzTableDelegate.rowKey], or `null` when rows are
  /// unkeyed or [isHeader] is `true`.
  final Object? rowKey;

  /// The column identifier, or `null` when addressing a row without a specific
  /// column.
  final Object? column;

  /// Whether the cell is currently active, such as when its embedded widget
  /// holds keyboard focus or its inline editor is open.
  ///
  /// Defaults to `false`.
  final bool active;

  /// Whether keyboard input placed the cursor at this position.
  ///
  /// Defaults to `false`. Keyboard placement displays the focus ring, whereas
  /// pointer taps do not automatically request keyboard focus styling.
  final bool byKeyboard;

  /// Creates a copy of this position with the given fields replaced.
  ///
  /// Pass `null` explicitly for [rowKey] or [column] to clear them; omit them
  /// to preserve the existing values.
  MzCellPosition copyWith({
    int? row,
    Object? rowKey = _unset,
    Object? column = _unset,
    bool? active,
    bool? byKeyboard,
  }) => MzCellPosition(
    row: row ?? this.row,
    rowKey: identical(rowKey, _unset) ? this.rowKey : rowKey,
    column: identical(column, _unset) ? this.column : column,
    active: active ?? this.active,
    byKeyboard: byKeyboard ?? this.byKeyboard,
  );

  /// Returns whether this position matches the row at [index] with key [key].
  ///
  /// Compares by [rowKey] when [rowKey] is non-null, and by [row] index
  /// otherwise.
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

/// A [ValueNotifier] holding a table's current keyboard cursor
/// [MzCellPosition], or `null` when no cell or header is focused.
///
/// Updating [value] programmatically (or calling [focusCell] or [clear])
/// notifies listening rows to repaint without firing
/// [MzTableNavigation.onCursorChanged]; that callback fires only for user
/// input. The cursor never clamps its stored [MzCellPosition]; the table
/// resolves [MzCellPosition.rowKey] and bounds against the active delegate
/// when reading it.
///
/// Where cells are selected ([MzTableController.range]), a cursor put on a cell
/// that is none of them selects that cell alone, so the clipboard commands act
/// where the cursor is; on one of them it leaves the selection. This is not
/// reported either, and where nothing is selected nothing gets selected.
///
/// Callers that instantiate an [MzCellCursor] directly are responsible for
/// calling [dispose] when it is no longer needed. When accessed through
/// [MzTableController.cursor], [MzTableController.dispose] disposes it.
///
/// ```dart
/// final controller = MzTableController();
/// controller.cursor.focusCell(0, 'name', rowKey: 'order-1');
/// controller.cursor.clear();
/// controller.dispose();
/// ```
///
/// See also:
///
///  * [MzCellPosition], the immutable value held by this notifier.
///  * [MzTableController.cursor], which owns a table's cursor.
///  * [MzTableNavigation], which configures keyboard navigation behavior.
class MzCellCursor extends ValueNotifier<MzCellPosition?> {
  /// Creates an [MzCellCursor] initially positioned at [value], or `null` when
  /// omitted.
  MzCellCursor([MzCellPosition? value]) : _at = value, super(null);

  MzCellPosition? _at;

  @override
  MzCellPosition? get value => _at;

  /// The table the cursor's row is of, where a table put it there and is still
  /// attached: only that one knows whether the row is gone.
  @internal
  MzTableViewClient? of;

  /// Whether the last change was code that put the cursor on another cell; the
  /// user's input on a table says itself what it selects.
  @internal
  bool isMovedByCode = false;

  @override
  set value(MzCellPosition? value) {
    final moves =
        (value?.row, value?.rowKey, value?.column) !=
        (_at?.row, _at?.rowKey, _at?.column);
    put(value, value?.rowKey == _at?.rowKey ? of : null, byCode: moves);
  }

  /// Sets [value] to [at], on a row of the table [on].
  @internal
  void put(MzCellPosition? at, MzTableViewClient? on, {bool byCode = false}) {
    of = on;
    isMovedByCode = byCode;
    if (_at == at) return;
    _at = at;
    notifyListeners();
  }

  /// Updates the stored row, [rowKey] and [column] (the same one when `null`)
  /// without notifying listeners, or clears the cursor when [row] is `null`.
  ///
  /// Called by the table during build when an open edit ends, or the range the
  /// cursor is on came apart.
  @internal
  void correct(int? row, {Object? rowKey, Object? column}) =>
      _at = switch ((row, _at)) {
        (final row?, final at?) => MzCellPosition(
          row: row,
          rowKey: rowKey,
          column: column ?? at.column,
          byKeyboard: at.byKeyboard,
        ),
        _ => null,
      };

  // The position the table handed the cursor to, and the key of the gone row
  // it was on.
  (MzCellPosition?, Object?)? _handed;

  /// The key of the gone row the cursor stands in for, or `null` once it moved.
  @internal
  Object? get standsFor => identical(_handed?.$1, _at) ? _handed?.$2 : null;

  /// Moves the cursor from its row, which is gone, to the one at [row] in its
  /// place, or clears it when [row] is `null`, as [correct] does.
  @internal
  void handOn(int? row, {Object? rowKey}) {
    final gone = standsFor ?? _at?.rowKey;
    correct(row, rowKey: rowKey);
    _handed = (_at, gone);
  }

  /// Goes on with the key that [newKeyOf] gives for that of the row, telling no
  /// one, as [correct] does.
  @internal
  void rekey(MzRowKeyChange newKeyOf) {
    final gone = newKeyOf(standsFor);
    _at = _at?.copyWith(rowKey: newKeyOf(_at?.rowKey));
    _handed = (_at, gone);
  }

  /// Moves the cursor to the cell at [row] in [column] with optional [rowKey].
  void focusCell(int row, Object? column, {Object? rowKey}) =>
      value = MzCellPosition(row: row, rowKey: rowKey, column: column);

  /// Clears the cursor by setting [value] to `null`.
  void clear() => value = null;
}

/// Returns the fallback data row index for a row removed from index [at], or
/// `null` if [delegate] contains no data rows.
///
/// Prefers the row currently at [at] if it is a data row, then the data row
/// immediately before [at], then the next data row after [at], and finally the
/// last data row preceding [at].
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
