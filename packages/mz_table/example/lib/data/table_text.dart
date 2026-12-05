import 'dart:convert';

import 'package:mz_table/mz_table.dart';

/// A table's rows as text, in plain Dart: the grid of cell texts a copy or
/// an export writes, and CSV, TSV and HTML writers (with a TSV reader for
/// pasted text). Export is data, not the table's: an app writes its own,
/// like this.
abstract final class TableText {
  /// The text [column] shows in row [row]: its text, else its formatted
  /// value.
  static String cell(MzColumn column, int row) {
    if (column.text case final text?) return text(row);
    final value = column.value?.call(row);
    if (value == null) return '';
    return (column.format ?? MzColumn.defaultFormat)(value);
  }

  /// The rows of [rows] in [columns] (the shown ones, in display order),
  /// as cell texts: a row of titles first when [headers], a line per group
  /// row when [groupRows] (its label, value and count), and a last row of
  /// [totals] (by column id) after [totalLabel] when given.
  static List<List<String>> grid(
    MzTableDelegate rows,
    List<MzColumn> columns, {
    bool headers = true,
    bool groupRows = true,
    Map<Object, Object?>? totals,
    String totalLabel = 'Total',
  }) => [
    if (headers) [for (final column in columns) column.title ?? '${column.id}'],
    for (var i = 0; i < rows.rowCount; i++)
      if (rows.rowKindAt(i).isRow)
        [for (final column in columns) cell(column, i)]
      else if (groupRows && rows.rowKindAt(i).isGroup)
        if (rows.groupAt(i) case final group?) [_groupLine(group, columns)],
    if (totals != null)
      [
        for (final (i, column) in columns.indexed)
          switch (totals[column.id]) {
            final value? => (column.format ?? MzColumn.defaultFormat)(value),
            null => i == 0 ? totalLabel : '',
          },
      ],
  ];

  static String _groupLine(MzTableGroup group, List<MzColumn> columns) {
    final column = columns.where((c) => c.id == group.columnId).firstOrNull;
    final value = column == null
        ? '${group.value ?? ''}'
        : (column.format ?? MzColumn.defaultFormat)(group.value);
    final label = column?.title ?? '${group.columnId}';
    return '$label: $value (${group.count})';
  }

  static final _csvSpecial = RegExp('[,\n\r"]');
  static final _tsvSpecial = RegExp('[\t\n\r"]');

  static String _quoted(String cell, RegExp special) =>
      cell.contains(special) ? '"${cell.replaceAll('"', '""')}"' : cell;

  /// Comma-separated text (RFC 4180), with a byte-order mark for Excel
  /// when [bom].
  static String csv(List<List<String>> grid, {bool bom = false}) {
    final text = grid
        .map((r) => r.map((c) => _quoted(c, _csvSpecial)).join(','))
        .join('\r\n');
    return bom ? '\uFEFF$text' : text;
  }

  /// Tab-separated text, as a spreadsheet copies it.
  static String tsv(List<List<String>> grid) => grid
      .map((r) => r.map((c) => _quoted(c, _tsvSpecial)).join('\t'))
      .join('\n');

  /// The rows of cells in tab-separated [text] (quoted cells may hold
  /// tabs, newlines and doubled quotes).
  static List<List<String>> parseTsv(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (quoted) {
        if (c != '"') {
          cell.write(c);
        } else if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else if (c == '"' && cell.isEmpty) {
        quoted = true;
      } else if (c == '\t') {
        row.add(cell.toString());
        cell.clear();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        rows.add([...row, cell.toString()]);
        row = [];
        cell.clear();
      } else {
        cell.write(c);
      }
    }
    if (cell.isNotEmpty || row.isNotEmpty) rows.add([...row, cell.toString()]);
    return rows;
  }

  /// An HTML table; the first row is its header row when [headerRow].
  static String html(List<List<String>> grid, {bool headerRow = true}) {
    const escape = HtmlEscape();
    String line(List<String> row, String tag) =>
        '<tr>${row.map((c) => '<$tag>${escape.convert(c)}</$tag>').join()}</tr>';
    return [
      '<table>',
      if (headerRow && grid.isNotEmpty)
        '<thead>${line(grid.first, 'th')}</thead>',
      '<tbody>',
      for (final row in headerRow ? grid.skip(1) : grid) line(row, 'td'),
      '</tbody>',
      '</table>',
    ].join('\n');
  }
}
