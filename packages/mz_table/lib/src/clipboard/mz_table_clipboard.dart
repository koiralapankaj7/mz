/// @docImport 'package:flutter/services.dart';
/// @docImport 'package:flutter/widgets.dart';
/// @docImport 'package:mz_table/src/columns/mz_column.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart'
    show MzCellEditorKind;
import 'package:mz_table/src/selection/mz_cell_range.dart';

/// Clipboard shortcut configuration for an [MzTable] or [MzSliverTable].
///
/// Enables keyboard copy (Ctrl/Cmd+C, or Ctrl/Cmd+Shift+C with column
/// titles), paste (Ctrl/Cmd+V via [onPaste]), cut (Ctrl/Cmd+X via [onCut]),
/// and clear (Delete/Backspace via [onClear]) over the active cell
/// selection.
///
/// Copy writes selected cells to the system [Clipboard] as tab-separated
/// values using each column's text representation, the format for other
/// applications. The values behind that text stay with the app, and a paste
/// into any of its tables reports them in [MzCellPaste.sourceAt].
///
/// Because paste, cut, and clear mutate application data, each action is active
/// only when its corresponding callback is non-null: without [onPaste] pasting
/// is ignored, without [onClear] Delete and Backspace do nothing, and without
/// [onCut] or [onClear] cutting performs a copy only.
///
/// On web platforms, [Clipboard.getData] may prompt for browser clipboard
/// permission when called outside a native paste event.
///
/// ```dart
/// MzTableClipboard(
///   copyHeaders: true,
///   onPaste: (paste) {
///     // Write paste.values[i][j] into the cell of paste.targetRows[i] in
///     // paste.targetColumns[j].
///   },
///   onClear: (clear) {
///     for (final (row, columns) in clear.cells) {
///       // Empty the cells of the row in these columns, in one go.
///     }
///   },
/// )
/// ```
///
/// See also:
///
///  * [MzCellPaste], [MzCellCut], and [MzCellClear], the payloads reported by
///    clipboard actions.
///  * [mzFillRange], which tiles pasted grids across a target selection.
///  * [MzTable.clipboard], where this configuration is attached.
@immutable
class MzTableClipboard with Diagnosticable {
  /// Creates an [MzTableClipboard] configuration.
  ///
  /// Copying works even when [onPaste], [onCut], and [onClear] are all `null`.
  const MzTableClipboard({
    this.onPaste,
    this.onCut,
    this.onClear,
    this.copyHeaders = false,
  });

  /// Callback that runs when clipboard text is pasted into the table.
  ///
  /// When `null`, paste shortcuts are ignored.
  final ValueChanged<MzCellPaste>? onPaste;

  /// Callback that runs when selected cells are cut after their text has been
  /// written to the clipboard.
  ///
  /// When `null`, cutting falls back to [onClear] if provided, or copies only.
  final ValueChanged<MzCellCut>? onCut;

  /// Callback that runs when selected cells are cleared with Delete or
  /// Backspace, or when cells are cut without [onCut].
  ///
  /// When `null`, clear shortcuts are ignored.
  final ValueChanged<MzCellClear>? onClear;

  /// Whether standard copy (Ctrl/Cmd+C) prepends column header titles to the
  /// copied tab-separated output.
  ///
  /// Defaults to `false`. Ctrl/Cmd+Shift+C always includes headers.
  final bool copyHeaders;

  /// Whether cutting cells reports a mutation via [onCut] or [onClear].
  ///
  /// When `false`, cut shortcuts copy cells without reporting a clear.
  bool get reportsCut => onCut != null || onClear != null;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(ObjectFlagProperty<Function>.has('onPaste', onPaste))
      ..add(ObjectFlagProperty<Function>.has('onCut', onCut))
      ..add(ObjectFlagProperty<Function>.has('onClear', onClear))
      ..add(
        DiagnosticsProperty<bool>(
          'copyHeaders',
          copyHeaders,
          defaultValue: false,
        ),
      );
  }
}

/// Clipboard payload reported to [MzTableClipboard.onPaste] when text is pasted
/// into a table.
///
/// `values[i][j]` goes into row `targetRows[i]` of column `targetColumns[j]`:
/// enabled data rows and selectable columns only, as a copy takes them. A
/// `null` is a cell to leave alone. The table selects the written cells before
/// it calls [MzTableClipboard.onPaste].
///
/// See also:
///
///  * [mzFillRange], which tiles single values or exact sub-blocks across a
///    larger selected range.
///  * [MzTableClipboard], which enables clipboard shortcuts.
@immutable
class MzCellPaste {
  /// Creates an [MzCellPaste] of [values] into [targetRows] and
  /// [targetColumns], neither of them empty.
  const MzCellPaste({
    required this.targetRows,
    required this.targetColumns,
    required this.values,
    this.rowKey,
    this.overflow = const [],
    this.sourceAt,
  });

  /// The row index each line of [values] goes to, in order.
  final List<int> targetRows;

  /// The identifier of the column each cell of a line goes to, in display
  /// order.
  ///
  /// A line longer than this has more cells than there are columns left.
  final List<Object> targetColumns;

  /// The pasted cell texts, one inner list for each of [targetRows]; `null`
  /// where the paste leaves the cell as it is.
  ///
  /// A cell is left alone when it is not selected itself (one value pasted
  /// over cells picked one by one), when a merged cell covers it, or when the
  /// copied cell was not selected.
  final List<List<String?>> values;

  /// The pasted lines past the last enabled data row, in order: rows the
  /// application may add.
  final List<List<String?>> overflow;

  /// The first of [targetRows].
  int get row => targetRows.first;

  /// The key of the row at [row], or `null` when the delegate does not assign
  /// row keys.
  final Object? rowKey;

  /// The first of [targetColumns].
  Object get column => targetColumns.first;

  /// Returns the copied cell behind `values[line][index]`, the lines of
  /// [overflow] counted after those of [values], or `null` when only its text
  /// is known (a copied column title, or a cell covered by another).
  ///
  /// The callback itself is `null` unless the clipboard still holds the text
  /// last copied from a table of this app. A value read here is the one the
  /// cell had when it was copied. Text loses what a column's format leaves out,
  /// so prefer the value when the target column can store it.
  final MzCopiedCell? Function(int line, int index)? sourceAt;

  @override
  String toString() => 'MzCellPaste($row, $column, ${values.length} lines)';
}

/// A cell copied from a table of this app, reported to a paste by
/// [MzCellPaste.sourceAt].
@immutable
class MzCopiedCell {
  /// Creates an [MzCopiedCell] holding [value].
  const MzCopiedCell(this.value, {this.columnId, this.kind});

  /// The cell's value ([MzColumn.value]), or its text for a column without one.
  final Object? value;

  /// The column the cell was copied from, or `null` when that column is in
  /// another table than the one pasted into.
  final Object? columnId;

  /// The [MzColumn.editorKind] of the column the cell was copied from.
  final MzCellEditorKind? kind;

  @override
  String toString() => 'MzCopiedCell($value, $columnId, $kind)';
}

/// Clipboard payload reported to [MzTableClipboard.onCut] after selected cells
/// are copied to the system clipboard.
///
/// The application is responsible for clearing the [cells].
///
/// See also:
///
///  * [MzCellClear], reported when clearing without copying or when
///    [MzTableClipboard.onCut] is `null`.
@immutable
class MzCellCut {
  /// Creates an [MzCellCut] for [ranges], which hold [cells], with the copied
  /// cell text [grid].
  const MzCellCut(this.ranges, this.grid, {required this.cells});

  /// The cut cell ranges resolved against current row indices.
  ///
  /// When rows carry keys and move while the clipboard write is in flight,
  /// ranges follow their keys and drop rows that were removed. Prefer iterating
  /// [cells] in `onCut` handlers so narrow-viewport released pins and merged
  /// cells match the highlighted selection exactly.
  final List<MzCellRange> ranges;

  /// The cells of [ranges]: the index of each row, once, with the columns to
  /// clear in it, in display order.
  final Iterable<(int row, List<Object> columns)> cells;

  /// The copied cell strings written to the clipboard, one inner list per row.
  final List<List<String>> grid;

  @override
  String toString() => 'MzCellCut(${ranges.length} ranges)';
}

/// Payload reported to [MzTableClipboard.onClear] when cells are cleared with
/// Delete or Backspace, or cut when [MzTableClipboard.onCut] is `null`.
///
/// See also:
///
///  * [MzCellCut], reported when [MzTableClipboard.onCut] is provided.
@immutable
class MzCellClear {
  /// Creates an [MzCellClear] for [ranges], which hold [cells].
  const MzCellClear(this.ranges, {required this.cells});

  /// The selected cell ranges.
  ///
  /// Prefer iterating [cells] in `onClear` handlers so narrow-viewport released
  /// pins and merged cells match the highlighted selection exactly.
  final List<MzCellRange> ranges;

  /// The cells of [ranges]: the index of each row, once, with the columns to
  /// clear in it, in display order.
  final Iterable<(int row, List<Object> columns)> cells;

  @override
  String toString() => 'MzCellClear(${ranges.length} ranges)';
}

/// Expands [grid] to fill a target selection of [height] rows by [width]
/// columns using spreadsheet tiling rules.
///
/// A single-cell grid fills every cell in the target area, and a rectangular
/// grid whose dimensions divide [height] and [width] evenly repeats across the
/// selection. Otherwise [grid] is returned unchanged. Repeated rows share one
/// unmodifiable list.
List<List<T>> mzFillRange<T extends String?>(
  List<List<T>> grid, {
  required int height,
  required int width,
}) {
  final rows = grid.length;
  final columns = grid.fold(0, (most, line) => math.max(most, line.length));
  if (rows == 0 ||
      columns == 0 ||
      height <= 0 ||
      width <= 0 ||
      (height <= rows && width <= columns) ||
      height % rows != 0 ||
      width % columns != 0) {
    return grid;
  }
  final lines = [
    for (final line in grid)
      List<T>.unmodifiable([
        for (var j = 0; j < width; j++)
          if (j % columns < line.length) line[j % columns] else '' as T,
      ]),
  ];
  return [for (var i = 0; i < height; i++) lines[i % rows]];
}

/// Parses tab-separated clipboard text into a two-dimensional list of cell
/// strings.
///
/// Tabs separate cells, LF or CRLF separates rows, and double-quoted cells may
/// contain embedded tabs, newlines, and escaped double quotes (`""`). An
/// unclosed leading quote is treated as literal text rather than consuming the
/// remainder of [text].
List<List<String>> mzParseTsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var (quoted, hasCell, quoteAt, i) = (false, false, -1, 0);
  void flushCell() {
    row.add(cell.toString());
    cell.clear();
    hasCell = false;
  }

  while (i < text.length || quoted) {
    if (i >= text.length) {
      cell
        ..clear()
        ..write('"');
      (quoted, i) = (false, quoteAt + 1);
      continue;
    }
    final c = text[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i += 2;
          continue;
        }
        quoted = false;
      } else {
        cell.write(c);
      }
    } else if (c == '"' && cell.isEmpty) {
      (quoted, hasCell, quoteAt) = (true, true, i);
    } else if (c == '\t') {
      flushCell();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      flushCell();
      rows.add(row);
      row = <String>[];
    } else {
      cell.write(c);
    }
    i++;
  }
  if (cell.isNotEmpty || hasCell || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return rows;
}

final RegExp _tsvSpecial = RegExp('[\t\n\r"]');

/// Formats [rows] of cell strings as tab-separated text, quoting cells that
/// contain tabs, newlines, or double quotes.
///
/// When the last row contains a single empty cell, a trailing newline is
/// appended so [mzParseTsv] round-trips the trailing blank cell accurately.
String mzToTsv(List<List<String>> rows) {
  final text = [
    for (final row in rows)
      [
        for (final cell in row)
          if (cell.contains(_tsvSpecial))
            '"${cell.replaceAll('"', '""')}"'
          else
            cell,
      ].join('\t'),
  ].join('\n');
  final blankEnd =
      rows.isNotEmpty && rows.last.length == 1 && rows.last[0] == '';
  return blankEnd ? '$text\n' : text;
}
