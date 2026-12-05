import 'package:flutter/foundation.dart';
import 'package:mz_table/mz_table.dart';

/// Cell marks a page works out in plain Dart, for `MzTable.cellMarks`:
/// conditional formats, icons, data bars and dirty cells from callbacks,
/// and flashes the page names with [flash] when it changes a value.
///
/// The table asks only the cells of [markedColumns], by row key and
/// column id. Call [changed] after the marks change (new rules, a value
/// changed in place): the table lays out the rows of `rowKeys` again, or
/// every shown row without them, and starts its flash over the cells
/// [flash] named since the last [changed].
class CellMarks extends MzCellMarks with ChangeNotifier {
  CellMarks({
    this._markedColumns = const {},
    this.formatOf,
    this.iconOf,
    this.barOf,
    this.dirtyOf,
  });

  Set<Object> _markedColumns;

  /// The format of a cell, merged over its column's; null for none.
  MzCellStyle? Function(Object rowKey, Object columnId)? formatOf;

  /// The icon at the start of a cell; null for none.
  MzCellIcon? Function(Object rowKey, Object columnId)? iconOf;

  /// The data bar under a cell's text; null for none.
  MzCellBar? Function(Object rowKey, Object columnId)? barOf;

  /// Whether a cell holds a change not saved yet (the theme's dirty
  /// colour).
  bool Function(Object rowKey, Object columnId)? dirtyOf;

  /// The cells [flash] named since the last [changed], by row key and
  /// column id.
  Set<(Object, Object)> _named = {};

  /// The cells the flash the last [changed] started covers.
  Set<(Object, Object)> _flashing = const {};

  Iterable<Object>? _changedRowKeys;

  @override
  Set<Object> get markedColumns => _markedColumns;
  set markedColumns(Set<Object> value) {
    _markedColumns = value;
    changed();
  }

  /// Names the cell of [columnId] in the row keyed [rowKey] (its value
  /// changed) for the flash the next [changed] starts. Its column must be
  /// one of [markedColumns].
  void flash(Object rowKey, Object columnId) => _named.add((rowKey, columnId));

  /// Tells the table the marks changed: of the rows keyed [rowKeys] only,
  /// or of any row. The table's flash starts over the cells [flash] named.
  void changed([Iterable<Object>? rowKeys]) {
    _changedRowKeys = rowKeys;
    _flashing = _named;
    _named = {};
    notifyListeners();
  }

  @override
  Iterable<Object>? get changedRowKeys => _changedRowKeys;

  @override
  MzCellStyle? formatAt(Object rowKey, Object columnId) =>
      formatOf?.call(rowKey, columnId);

  @override
  MzCellIcon? iconAt(Object rowKey, Object columnId) =>
      iconOf?.call(rowKey, columnId);

  @override
  MzCellBar? barAt(Object rowKey, Object columnId) =>
      barOf?.call(rowKey, columnId);

  @override
  bool isDirtyAt(Object rowKey, Object columnId) =>
      dirtyOf?.call(rowKey, columnId) ?? false;

  @override
  bool flashesAt(Object rowKey, Object columnId) =>
      _flashing.contains((rowKey, columnId));
}
