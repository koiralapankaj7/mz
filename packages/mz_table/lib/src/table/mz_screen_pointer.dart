import 'package:flutter/foundation.dart';
import 'package:meta/meta.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';

/// How a piece of screen state began: a pointer (a click, a hover), a
/// press held (a long press, a held drag) or a key.
enum MzOpenedBy {
  /// A pointer: a click, a hover.
  pointer,

  /// A press held: a long press, a held drag.
  press,

  /// A key.
  keys,
}

/// The key a row goes on with for the one it had, and `null` for `null`
/// (`MzTableController.rekeyRows`).
@internal
typedef MzRowKeyChange = Object? Function(Object? key);

/// What screen state that outlives its event holds (contract A7): a pointer
/// into the table, never a value read from the app.
///
/// A row (its index when the state began, its key when the delegate names rows,
/// and its kind), a column id, and how it began ([by]); a row below zero is the
/// header (as [MzCellPosition.header]).
///
/// The state finds its row again with [rowIn] wherever it builds or acts,
/// and reads everything it shows from the app then, as a `Tooltip` or a
/// `PopupMenuButton` in a `ListView` item rebuilds from its item's
/// current widget. Equal pointers point at the same thing: a keyed row by
/// its key (wherever it is now), an unkeyed one by its index.
@internal
@immutable
final class MzScreenPointer {
  /// Creates an [MzScreenPointer]: a pointer at row [row] (keyed [rowKey], of
  /// [kind]) and [column]; at the header's cell of [column] with [row] below
  /// zero (a column's menu, its drag, its tooltip).
  const MzScreenPointer({
    required this.row,
    this.kind,
    this.rowKey,
    this.column,
    this.by = .pointer,
  });

  /// Creates an [MzScreenPointer]: a pointer at row [row] of [rows] (its key
  /// and kind read now; the header below zero) and [column].
  MzScreenPointer.at(
    MzTableDelegate rows,
    this.row, {
    this.column,
    this.by = .pointer,
  }) : rowKey = row < 0 ? null : rows.rowKey(row),
       kind = row < 0 ? null : rows.rowKindAt(row);

  /// Creates an [MzScreenPointer]: a pointer at the header's cell of [column].
  const MzScreenPointer.header(Object this.column)
    : row = -1,
      rowKey = null,
      kind = null,
      by = .pointer;

  /// Creates an [MzScreenPointer] representing the cursor's [position] (the
  /// controller's value, which has no kind: the keys may rest on any row, so
  /// any kind is its row).
  MzScreenPointer.cursor(MzCellPosition position)
    : row = position.row,
      rowKey = position.rowKey,
      kind = null,
      column = position.column,
      by = position.byKeyboard ? .keys : .pointer;

  /// The row's index when the state began; below zero for the header.
  final int row;

  /// The row's key, or null when the delegate names no rows: the index is
  /// then the row's identity, as `ListView` keeps state by index.
  final Object? rowKey;

  /// The row's kind: a data row's pointer never finds a group, footer or app
  /// row, nor the other way round.
  ///
  /// Null for the header and the cursor.
  final MzTableRowKind? kind;

  /// The column's id, or null for the row alone.
  final Object? column;

  /// How the state began.
  final MzOpenedBy by;

  /// Whether this points at the header.
  bool get isHeader => row < 0;

  /// This, for the key that [newKeyOf] gives for [rowKey].
  MzScreenPointer rekeyed(MzRowKeyChange newKeyOf) => MzScreenPointer(
    row: row,
    kind: kind,
    rowKey: newKeyOf(rowKey),
    column: column,
    by: by,
  );

  /// The row's index in [rows] now, or null when it is gone: by its key when it
  /// has one ([MzTableDelegate.indexOfRowKey], else the row at its old index
  /// when it still has that key, else, for a delegate without a key index, one
  /// search outward from there, rule 6), else its index while the rows reach
  /// it; a row of another kind than [kind] is gone too.
  ///
  /// A delegate that finds the key of the row now at the old place has a key
  /// index: a key it does not find is gone, and one it finds at a row with
  /// another key moved since the index was made. Null for the header. The one
  /// rule every piece of screen state finds its row by (A7).
  int? rowIn(MzTableDelegate rows) => kindAt(rows, rowOfKey(rows, row));

  /// [found] when its row in [rows] is of [kind], else null: the kind
  /// check of [rowIn], for a row found by [rowOfKey].
  int? kindAt(MzTableDelegate rows, int? found) =>
      found == null || (kind != null && rows.rowKindAt(found) != kind)
      ? null
      : found;

  /// The row of [rowKey] (or the index) in [rows], searched from [at],
  /// whatever its kind: [rowIn] without its kind check, for a caller that
  /// keeps the search ([kindAt] checks the kind).
  int? rowOfKey(MzTableDelegate rows, int at) {
    final (count, key) = (rows.rowCount, rowKey);
    if (isHeader || count == 0) return null;
    if (key == null) return at >= 0 && at < count ? at : null;
    final start = at.clamp(0, count - 1);
    final probe = rows.rowKey(start);
    if (probe == key) return start;
    final index = rows.indexOfRowKey(key);
    if (index != null && (index < 0 || index >= count)) return null;
    // A delegate that looks keys up (it finds the key of the row now at the
    // old place, or the last one) and did not find this one no longer has
    // it: no search.
    if (index == null && probe != null && rows.indexOfRowKey(probe) != null) {
      return null;
    }
    // Where the delegate says, or when it cannot say, or names the place the
    // key had before the app sorted its list, one search outward from there,
    // once for the action that reads it.
    final from = index ?? start;
    for (var d = 0; from - d >= 0 || from + d < count; d++) {
      if (from + d < count && rows.rowKey(from + d) == key) return from + d;
      if (from - d >= 0 && rows.rowKey(from - d) == key) return from - d;
    }
    return null;
  }

  // What equal pointers share: a keyed row's key (wherever it is now), an
  // unkeyed row's index, the kind, the column and how it began.
  Object get _identity => (rowKey == null, rowKey ?? row, kind, column, by);

  @override
  bool operator ==(Object other) =>
      other is MzScreenPointer && other._identity == _identity;

  @override
  int get hashCode => _identity.hashCode;
}
