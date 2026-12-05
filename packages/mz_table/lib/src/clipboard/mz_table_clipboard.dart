/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';

/// The clipboard keys of an [MzTable] or [MzSliverTable] (`clipboard:`):
/// Ctrl/Cmd+C copies (Ctrl/Cmd+Shift+C with the column titles), Ctrl/Cmd+V
/// pastes ([onPaste]), Ctrl/Cmd+X cuts ([onCut]) and Delete or Backspace
/// clears ([onClear]) the selected cells.
///
/// Follows `EditableText`'s copy, cut and paste actions over Flutter's
/// `Clipboard` (services/clipboard.dart): copy puts the cells on the
/// clipboard as tab separated text, each cell its column's text. Paste,
/// cut and clear are data changes the app makes, so each is off without
/// its report: without [onPaste] nothing pastes, without [onClear] Delete
/// and Backspace clear nothing, and without [onCut] (or [onClear]) a cut
/// only copies. The table writes no cell.
///
/// On the web, `Clipboard.getData` asks for the browser's permission when
/// it is called outside a paste event (Chrome).
@immutable
class MzTableClipboard with Diagnosticable {
  /// Clipboard keys with these reports; copy needs none.
  const MzTableClipboard({
    this.onPaste,
    this.onCut,
    this.onClear,
    this.copyHeaders = false,
  });

  /// The user pasted text: the app writes the cells.
  final ValueChanged<MzCellPaste>? onPaste;

  /// The user cut cells, once the clipboard holds their text: the app
  /// clears them.
  final ValueChanged<MzCellCut>? onCut;

  /// The user cleared cells (Delete, Backspace, or a cut without
  /// [onCut]): the app clears them.
  final ValueChanged<MzCellClear>? onClear;

  /// Whether a copy puts the column titles first (Ctrl/Cmd+Shift+C always
  /// does).
  final bool copyHeaders;

  /// Whether a cut is reported (else it only copies).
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

/// Clipboard text the user pasted into a table
/// ([MzTableClipboard.onPaste]): [values] from the cell at [row] in
/// [column] on, the pasted columns continuing rightward in display order.
///
/// A one-shot user action (a subject and a verb, D14). The range grows to
/// the pasted block (screen state) before the app hears it.
@immutable
class MzCellPaste {
  /// A paste of [values] whose top-left cell is [column] in row [row].
  const MzCellPaste({
    required this.row,
    required this.column,
    required this.values,
    this.rowKey,
  });

  /// The top-left target row's index.
  final int row;

  /// That row's key, when the delegate names rows.
  final Object? rowKey;

  /// The top-left target column's id.
  final Object column;

  /// Rows of cell texts: one value fills the range, a block that fits it
  /// an exact number of times repeats, else it pastes once.
  final List<List<String>> values;

  @override
  String toString() => 'MzCellPaste($row, $column, ${values.length} lines)';
}

/// A cut the user made (Ctrl/Cmd+X), once the clipboard holds the cells
/// ([MzTableClipboard.onCut]): the app clears [ranges], as `TextField`
/// cuts through its `onChanged`.
@immutable
class MzCellCut {
  /// The cut of [ranges], copied as [grid].
  const MzCellCut(this.ranges, this.grid);

  /// The ranges cut, by row index and column id: the data rows of the
  /// selected range as it showed (widened to its columns, clamped to the
  /// rows), where they are as the clipboard took the text, found by their
  /// keys: rows that moved meanwhile move the ranges, gone rows leave
  /// them. The app skips the ones it keeps (disabled rows).
  final List<MzCellRange> ranges;

  /// The cells' text as the clipboard holds it, rows of cells.
  final List<List<String>> grid;

  @override
  String toString() => 'MzCellCut(${ranges.length} ranges)';
}

/// A clear the user made (Delete or Backspace; a cut without
/// [MzTableClipboard.onCut]) ([MzTableClipboard.onClear]): the app clears
/// [ranges].
@immutable
class MzCellClear {
  /// The clear of [ranges].
  const MzCellClear(this.ranges);

  /// The ranges cleared, by row index and column id: the selected range
  /// as it shows (widened to its columns, clamped to the rows). The table
  /// reads none of its rows; the app skips the ones it keeps (disabled,
  /// group or special rows).
  final List<MzCellRange> ranges;

  @override
  String toString() => 'MzCellClear(${ranges.length} ranges)';
}

/// [grid] (pasted lines of values) for a selected range [height] rows by
/// [width] columns, as a spreadsheet pastes: one value fills the range; a
/// block repeats over a range that is an exact multiple of it in both
/// directions; otherwise it pastes once, from the range's top-left cell.
List<List<String>> mzFillRange(
  List<List<String>> grid, {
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
  return [
    for (var i = 0; i < height; i++)
      [
        for (var j = 0; j < width; j++)
          if (j % columns < grid[i % rows].length)
            grid[i % rows][j % columns]
          else
            '',
      ],
  ];
}

/// Parses tab-separated text (Excel / Sheets clipboard): tabs between
/// cells, newlines (LF or CRLF) between rows, double-quoted cells may hold
/// tabs, newlines and doubled quotes. A quote that is never closed is
/// text, as in a spreadsheet: it does not take the rest of the paste into
/// its cell.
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

/// Formats rows of cells as tab-separated text, quoting cells that hold
/// tabs, newlines or quotes.
///
/// A last row of one empty cell ends in a newline, so that [mzParseTsv]
/// reads it back (a blank cell at the end of a copied column pastes as
/// blank).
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
