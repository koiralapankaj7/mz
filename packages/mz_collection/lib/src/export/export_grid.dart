// XML parts are written as adjacent literals split at tag boundaries.
// ignore_for_file: missing_whitespace_between_adjacent_strings
part of '../../export.dart';

/// One exported cell with display [text] and an optional typed [value].
///
/// Text formats such as CSV, TSV, and HTML write [text], whereas
/// [ExportGrid.toXlsx], [ExportGrid.toMaps], and [ExportGrid.toJson] preserve
/// typed [value]s (numbers, dates, or booleans) when supported.
@immutable
final class ExportCell {
  /// Creates an [ExportCell] showing [text] and holding an optional [value].
  ///
  /// When [value] is a finite [num], [DateTime], or [bool],
  /// [ExportGrid.toXlsx] writes it with its native spreadsheet type.
  const ExportCell(this.text, [this.value]);

  /// An empty cell with blank [text] and a `null` [value].
  static const empty = ExportCell('');

  /// The display text written by CSV, TSV, and HTML exports.
  final String text;

  /// The optional typed value written by [ExportGrid.toXlsx].
  ///
  /// A finite [num] is written as a number, a [DateTime] as a date, and a
  /// [bool] as a boolean. Any other value (including `null` or a non-finite
  /// number) falls back to [text].
  final Object? value;

  @override
  bool operator ==(Object other) =>
      other is ExportCell && other.text == text && other.value == value;

  @override
  int get hashCode => Object.hash(text, value);

  @override
  String toString() => 'ExportCell($text, $value)';
}

/// Tabular cell data that encodes to CSV, TSV, HTML, JSON, or Excel (`.xlsx`).
///
/// An [ExportGrid] consists of an optional [header] row, body [rows] (data,
/// group, and total rows alike), and optional [columnWidths] for workbook
/// exports.
///
/// ```dart
/// final grid = ExportGrid(
///   header: ['Name', 'Amount'],
///   rows: [
///     [ExportCell('Widget'), ExportCell('12.50', 12.5)],
///   ],
/// );
/// final csv = grid.toCsv();
/// final xlsx = grid.toXlsx(sheetName: 'Report');
/// ```
///
/// See also:
///
/// * [ExportCell], which represents a single cell in [rows].
@immutable
final class ExportGrid {
  /// Creates an [ExportGrid] containing [rows] under an optional [header].
  const ExportGrid({required this.rows, this.header, this.columnWidths});

  /// The column header titles, or `null` to omit the header row.
  final List<String>? header;

  /// The exported rows, each represented as a list of [ExportCell]s.
  final List<List<ExportCell>> rows;

  /// Each column's width in logical pixels for [toXlsx].
  ///
  /// A `null` entry (or `null` list) uses the spreadsheet's default column
  /// width.
  final List<double?>? columnWidths;

  /// The UTF-8 byte-order mark (`U+FEFF`) prepended by [toCsv] when `bom` is
  /// `true`.
  static const byteOrderMark = '﻿';

  /// The maximum number of characters a workbook cell holds before [toXlsx]
  /// truncates it.
  static const maxXlsxText = 32767;

  /// Encodes this grid as RFC 4180 CSV text with CRLF line endings.
  ///
  /// [bom] defaults to `false`; when `true`, [byteOrderMark] is prepended so
  /// Excel detects UTF-8 encoding.
  ///
  /// When [escapeFormulas] is `true` (the default), any non-numeric text cell
  /// starting with `=`, `+`, `-`, `@`, a tab, a carriage return, a line feed,
  /// or a full-width equals sign (`＝`) receives a leading `'` to prevent
  /// spreadsheet formula injection. A cell whose [ExportCell.value] is a [num]
  /// keeps its leading minus sign.
  String toCsv({bool bom = false, bool escapeFormulas = true}) {
    final out = StringBuffer();
    if (bom) out.write(byteOrderMark);
    var hasRows = false;
    var lastWasSingleEmpty = false;
    void writeRow(int length, String Function(int c) cellText) {
      if (hasRows) out.write('\r\n');
      hasRows = true;
      lastWasSingleEmpty = false;
      for (var c = 0; c < length; c++) {
        if (c > 0) out.write(',');
        final cell = cellText(c);
        if (length == 1 && cell.isEmpty) lastWasSingleEmpty = true;
        if (cell.contains(_csvSpecial)) {
          out
            ..write('"')
            ..write(cell.replaceAll('"', '""'))
            ..write('"');
        } else {
          out.write(cell);
        }
      }
    }

    if (header case final titles?) {
      writeRow(
        titles.length,
        (c) => _escapeFormulaText(titles[c], escapeFormulas: escapeFormulas),
      );
    }
    for (final row in rows) {
      writeRow(
        row.length,
        (c) => _cellText(row[c], escapeFormulas: escapeFormulas),
      );
    }
    // A last row of one empty cell would vanish without its line break.
    if (lastWasSingleEmpty) out.write('\r\n');
    return out.toString();
  }

  /// Encodes this grid as tab-separated text suitable for pasting into
  /// spreadsheets.
  ///
  /// When [escapeFormulas] is `true` (the default), cells starting with
  /// formula characters are escaped as in [toCsv].
  String toTsv({bool escapeFormulas = true}) {
    final out = StringBuffer();
    var hasRows = false;
    var lastWasSingleEmpty = false;
    void writeRow(int length, String Function(int c) cellText) {
      if (hasRows) out.write('\n');
      hasRows = true;
      lastWasSingleEmpty = false;
      for (var c = 0; c < length; c++) {
        if (c > 0) out.write('\t');
        final cell = cellText(c);
        if (length == 1 && cell.isEmpty) lastWasSingleEmpty = true;
        if (cell.contains(_tsvSpecial)) {
          out
            ..write('"')
            ..write(cell.replaceAll('"', '""'))
            ..write('"');
        } else {
          out.write(cell);
        }
      }
    }

    if (header case final titles?) {
      writeRow(
        titles.length,
        (c) => _escapeFormulaText(titles[c], escapeFormulas: escapeFormulas),
      );
    }
    for (final row in rows) {
      writeRow(
        row.length,
        (c) => _cellText(row[c], escapeFormulas: escapeFormulas),
      );
    }
    // A last row of one empty cell would vanish without its line break.
    if (lastWasSingleEmpty) out.write('\n');
    return out.toString();
  }

  /// Encodes this grid as a standalone HTML `<table>` element.
  ///
  /// Cell contents are HTML-escaped and line breaks are converted to `<br>`.
  /// When [escapeFormulas] is `true` (the default), cells starting with
  /// formula characters are escaped as in [toCsv].
  String toHtml({bool escapeFormulas = true}) {
    String escape(String text) => const HtmlEscape()
        .convert(text)
        .replaceAll('\r\n', '<br>')
        .replaceAll('\n', '<br>')
        .replaceAll('\r', '<br>');
    final out = StringBuffer('<table>\n');
    if (header case final titles?) {
      out.write('<thead><tr>');
      for (final title in titles) {
        out
          ..write('<th>')
          ..write(
            escape(_escapeFormulaText(title, escapeFormulas: escapeFormulas)),
          )
          ..write('</th>');
      }
      out.write('</tr></thead>\n');
    }
    out.write('<tbody>\n');
    for (final row in rows) {
      out.write('<tr>');
      for (final cell in row) {
        out
          ..write('<td>')
          ..write(escape(_cellText(cell, escapeFormulas: escapeFormulas)))
          ..write('</td>');
      }
      out.write('</tr>\n');
    }
    out.write('</tbody>\n</table>');
    return out.toString();
  }

  /// Converts each row of this grid into a JSON-safe `Map<String, Object?>`
  /// keyed by column header label.
  ///
  /// When [header] is `null`, contains an empty title, or a row has more cells
  /// than [header], missing header names fall back to `'column_1'`,
  /// `'column_2'`, etc. Duplicate header labels are disambiguated with
  /// `' (2)'`, `' (3)'`, etc.
  ///
  /// When [useDisplayText] is `false` (the default), each cell's
  /// [ExportCell.value] is preserved when JSON-safe: finite [num], [bool],
  /// [String], or [DateTime] (encoded with [DateTime.toIso8601String]). Any
  /// other value (including `null` or non-finite numbers) falls back to
  /// [ExportCell.text] when non-empty, or `null` when empty.
  ///
  /// When [useDisplayText] is `true`, every cell writes its [ExportCell.text]
  /// string directly (and missing cells in shorter rows write `''`).
  List<Map<String, Object?>> toMaps({bool useDisplayText = false}) {
    if (rows.isEmpty) return <Map<String, Object?>>[];
    var width = header?.length ?? 0;
    for (final row in rows) {
      if (row.length > width) width = row.length;
    }
    final keys = _columnKeys(width);
    final headerCount = header?.length ?? 0;
    return [
      for (final row in rows)
        <String, Object?>{
          for (
            var c = 0;
            c < (row.length > headerCount ? row.length : headerCount);
            c++
          )
            keys[c]: c < row.length
                ? _jsonValue(row[c], useDisplayText: useDisplayText)
                : (useDisplayText ? '' : null),
        },
    ];
  }

  /// Encodes this grid as a JSON array of row objects using [toMaps].
  ///
  /// When [pretty] is `true`, formats the JSON output with
  /// [JsonEncoder.withIndent] using [indent] (defaults to two spaces `'  '`).
  /// When [pretty] is `false` (the default), encodes compact JSON via
  /// [jsonEncode].
  ///
  /// Pass [useDisplayText] as `true` to serialize formatted display text
  /// instead of typed [ExportCell.value]s.
  String toJson({
    bool pretty = false,
    String indent = '  ',
    bool useDisplayText = false,
  }) {
    final data = toMaps(useDisplayText: useDisplayText);
    return pretty
        ? JsonEncoder.withIndent(indent).convert(data)
        : jsonEncode(data);
  }

  List<String> _columnKeys(int width) {
    final used = <String>{};
    final keys = <String>[];
    final titles = header;
    for (var c = 0; c < width; c++) {
      final base = titles != null && c < titles.length && titles[c].isNotEmpty
          ? titles[c]
          : 'column_${c + 1}';
      var key = base;
      if (!used.add(key)) {
        var n = 2;
        while (!used.add('$base ($n)')) {
          n++;
        }
        key = '$base ($n)';
      }
      keys.add(key);
    }
    return keys;
  }

  static Object? _jsonValue(ExportCell cell, {required bool useDisplayText}) {
    if (useDisplayText) return cell.text;
    return switch (cell) {
      ExportCell(value: final num n) when n.isFinite => n,
      ExportCell(value: final bool b) => b,
      ExportCell(value: final String s) => s,
      ExportCell(value: final DateTime date) => date.toIso8601String(),
      ExportCell(:final text) when text.isNotEmpty => text,
      _ => null,
    };
  }

  /// Encodes this grid as an Excel workbook (`.xlsx`) with one sheet named
  /// [sheetName] (defaults to `'Sheet1'`).
  ///
  /// The worksheet includes a bold, frozen header row when [header] is
  /// present, applies [columnWidths], writes finite numbers, dates (with time
  /// components when non-zero), and booleans using native types, and
  /// truncates text cells to [maxXlsxText] characters. Invalid characters in
  /// [sheetName] are sanitized to produce a valid Excel sheet name.
  ///
  /// Numbers are written in the General format rather than as display text: a
  /// value shown as `12.50` opens as `12.5` and still sums and sorts
  /// numerically. Dates from 1900 onward are written as native Excel serial
  /// dates; earlier dates are written as text so Excel never receives an
  /// invalid negative serial. The ZIP archive is stored uncompressed (so it
  /// works identically on the web without `dart:io` compression), which
  /// standard spreadsheet apps read.
  ///
  /// For very large grids on the Dart VM, this immutable [ExportGrid] can be
  /// encoded off the UI thread with `Isolate.run(grid.toXlsx)`. On the web (or
  /// single-isolate runtimes), prefer [toXlsxAsync] to yield between slices.
  Uint8List toXlsx({String sheetName = 'Sheet1'}) {
    final sheet = _ZipFile('xl/worksheets/sheet1.xml');
    _xlsxWork(sheet).finish();
    return _workbook(sheet, sheetName);
  }

  /// Asynchronous variant of [toXlsx] that encodes in slices of a few
  /// milliseconds and yields to the event loop between them, so animations and
  /// progress indicators keep running while exporting large workbooks.
  ///
  /// On the Dart VM, encoding in a background isolate with
  /// `Isolate.run(grid.toXlsx)` is also supported because [ExportGrid] is
  /// immutable.
  Future<Uint8List> toXlsxAsync({String sheetName = 'Sheet1'}) async {
    final sheet = _ZipFile('xl/worksheets/sheet1.xml');
    await _xlsxWork(sheet).run();
    return _workbook(sheet, sheetName);
  }

  // Encodes the worksheet into [sheet] a few rows at a time.
  SlicedWork _xlsxWork(_ZipFile sheet) {
    final buffer = _xlsxSheetPrefix();
    final columns = <String>[];
    var written = 0;
    if (header case final titles?) {
      written = _writeXlsxRow(
        buffer,
        written,
        [for (final title in titles) ExportCell(title)],
        columns,
        bold: true,
      );
    }
    var next = 0;
    return SlicedWork((expired) {
      while (next < rows.length) {
        written = _writeXlsxRow(buffer, written, rows[next++], columns);
        if (next % 32 != 0) continue;
        sheet.write(buffer.toString());
        buffer.clear();
        if (expired()) return false;
      }
      buffer.write('</sheetData></worksheet>');
      sheet.write(buffer.toString());
      return true;
    });
  }

  StringBuffer _xlsxSheetPrefix() {
    final sheet = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
    );
    if (header != null) {
      sheet.write(
        '<sheetViews><sheetView workbookViewId="0">'
        '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" '
        'state="frozen"/></sheetView></sheetViews>',
      );
    }
    if (columnWidths case final widths?
        when widths.any((w) => w != null && w.isFinite && w > 0)) {
      sheet.write('<cols>');
      for (var c = 0; c < widths.length; c++) {
        if (widths[c] case final pixels? when pixels.isFinite && pixels > 0) {
          // Excel's character width for 7-pixel digits (Calibri 11), capped
          // at Excel's maximum column width of 255 characters. Keep positive
          // pixel widths non-zero so narrow columns are not hidden.
          final raw = ((pixels - 5) / 7).clamp(0.1, 255.0);
          final width = (raw * 100).truncate() / 100;
          final fixed = width.toStringAsFixed(2);
          final formatted = fixed.endsWith('0')
              ? fixed.substring(0, fixed.length - 1)
              : fixed;
          sheet.write(
            '<col min="${c + 1}" max="${c + 1}" width="$formatted" '
            'customWidth="1"/>',
          );
        }
      }
      sheet.write('</cols>');
    }
    sheet.write('<sheetData>');
    return sheet;
  }

  int _writeXlsxRow(
    StringBuffer sheet,
    int rowIndex,
    List<ExportCell> cells,
    List<String> columns, {
    bool bold = false,
  }) {
    while (columns.length < cells.length) {
      columns.add(_xlsxColumn(columns.length));
    }
    final r = rowIndex + 1;
    sheet.write('<row r="$r">');
    for (var c = 0; c < cells.length; c++) {
      final ref = '${columns[c]}$r';
      final style = bold ? ' s="1"' : '';
      switch (cells[c]) {
        case ExportCell(value: final num n) when n.isFinite:
          sheet.write('<c r="$ref"$style><v>$n</v></c>');
        case ExportCell(:final text, value: final DateTime date):
          final serial = _serial(date);
          if (date.year < 1900 || serial < 1) {
            final fallback = text.isNotEmpty ? text : date.toIso8601String();
            _writeXlsxInlineString(sheet, ref, style, fallback);
          } else {
            final timed =
                date.hour != 0 ||
                date.minute != 0 ||
                date.second != 0 ||
                date.millisecond != 0;
            sheet.write(
              '<c r="$ref" s="${timed ? 3 : 2}"><v>$serial</v></c>',
            );
          }
        case ExportCell(value: final bool b):
          sheet.write('<c r="$ref" t="b"$style><v>${b ? 1 : 0}</v></c>');
        case ExportCell(:final text) when text.isNotEmpty:
          _writeXlsxInlineString(sheet, ref, style, text);
        case _:
          break;
      }
    }
    sheet.write('</row>');
    return r;
  }

  static void _writeXlsxInlineString(
    StringBuffer sheet,
    String ref,
    String style,
    String text,
  ) {
    final String cut;
    if (text.length > maxXlsxText) {
      final last = text.codeUnitAt(maxXlsxText - 1);
      final end = last >= 0xD800 && last <= 0xDBFF
          ? maxXlsxText - 1
          : maxXlsxText;
      cut = text.substring(0, end);
    } else {
      cut = text;
    }
    sheet.write(
      '<c r="$ref" t="inlineStr"$style><is><t xml:space="preserve">'
      '${_xmlEscape(cut)}</t></is></c>',
    );
  }

  Uint8List _workbook(_ZipFile sheet, String sheetName) {
    final workbook =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="${_xmlEscape(_sheetName(sheetName))}" '
        'sheetId="1" r:id="rId1"/></sheets></workbook>';
    return _storedZip([
      _ZipFile('[Content_Types].xml')..write(_contentTypes),
      _ZipFile('_rels/.rels')..write(_rootRels),
      _ZipFile('xl/workbook.xml')..write(workbook),
      _ZipFile('xl/_rels/workbook.xml.rels')..write(_workbookRels),
      _ZipFile('xl/styles.xml')..write(_styles),
      sheet,
    ]);
  }

  static String _escapeFormulaText(
    String text, {
    required bool escapeFormulas,
  }) => escapeFormulas && _formulaStart.hasMatch(text) ? "'$text" : text;

  static String _cellText(ExportCell cell, {required bool escapeFormulas}) =>
      escapeFormulas && cell.value is! num && _formulaStart.hasMatch(cell.text)
      ? "'${cell.text}"
      : cell.text;

  static final _csvSpecial = RegExp('[,"\n\r]');
  static final _tsvSpecial = RegExp('[\t"\n\r]');

  // The first characters that make a spreadsheet read a cell as a formula.
  static final _formulaStart = RegExp('^[=+\\-@\t\r\n\uFF1D]');

  // date's spreadsheet serial: days since 1899-12-30, with the time of
  // day as a fraction, by its calendar fields (the date it shows).
  static num _serial(DateTime date) {
    final shown = DateTime.utc(
      date.year,
      date.month,
      date.day,
      date.hour,
      date.minute,
      date.second,
      date.millisecond,
    );
    final millis = shown.difference(DateTime.utc(1899, 12, 30)).inMilliseconds;
    final days = millis / Duration.millisecondsPerDay;
    return days == days.truncateToDouble() ? days.toInt() : days;
  }

  static const _contentTypes =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" '
      'ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '</Types>';
  static const _rootRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
      'Target="xl/workbook.xml"/></Relationships>';
  static const _workbookRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
      'Target="worksheets/sheet1.xml"/>'
      '<Relationship Id="rId2" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" '
      'Target="styles.xml"/></Relationships>';

  // Cell styles: 0 plain, 1 bold (header), 2 a date (built-in format 14),
  // 3 a date and time (built-in format 22).
  static const _styles =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
      '<fills count="2"><fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill></fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/>'
      '</border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" '
      'borderId="0"/></cellStyleXfs>'
      '<cellXfs count="4"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" '
      'xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" '
      'xfId="0" applyFont="1"/><xf numFmtId="14" fontId="0" fillId="0" '
      'borderId="0" xfId="0" applyNumberFormat="1"/><xf numFmtId="22" '
      'fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '</cellXfs></styleSheet>';
}

// Spreadsheet column letters for a zero-based index: A … Z, AA ….
String _xlsxColumn(int index) {
  var n = index + 1;
  if (n <= 26) return String.fromCharCode(64 + n);
  final reversed = <int>[];
  while (n > 0) {
    final rem = (n - 1) % 26;
    reversed.add(65 + rem);
    n = (n - 1) ~/ 26;
  }
  return String.fromCharCodes(reversed.reversed);
}

bool _xmlNeedsEscape(String text) {
  final len = text.length;
  for (var i = 0; i < len; i++) {
    final u = text.codeUnitAt(i);
    if (u == 0x26 || u == 0x3C || u == 0x3E || u == 0x22) return true;
    if (u < 0x20 && u != 0x09 && u != 0x0A && u != 0x0D) return true;
    if (u >= 0xD800 && (u <= 0xDFFF || u == 0xFFFE || u == 0xFFFF)) return true;
  }
  return false;
}

// XML text escaping, dropping characters XML 1.0 does not allow
// (control chars except TAB/LF/CR, unpaired surrogates, and U+FFFE/U+FFFF).
String _xmlEscape(String text) {
  if (!_xmlNeedsEscape(text)) return text;
  final out = StringBuffer();
  for (final rune in text.runes) {
    switch (rune) {
      case 0x26:
        out.write('&amp;');
      case 0x3C:
        out.write('&lt;');
      case 0x3E:
        out.write('&gt;');
      case 0x22:
        out.write('&quot;');
      case 0x09 || 0x0A || 0x0D:
        out.writeCharCode(rune);
      case < 0x20 || (>= 0xD800 && <= 0xDFFF) || 0xFFFE || 0xFFFF:
        break;
      default:
        out.writeCharCode(rune);
    }
  }
  return out.toString();
}

final _sheetControlChars = RegExp(r'[\x00-\x1F\x7F]');
final _sheetInvalidChars = RegExp(r'[\[\]:*?/\\]');

// A valid worksheet name: at most 31 UTF-16 code units, none of []:*?/\ or
// control characters, no leading/trailing single quotes, and never split
// mid-surrogate pair.
String _sheetName(String name) {
  var clean = name
      .replaceAll(_sheetControlChars, '')
      .replaceAll(_sheetInvalidChars, ' ')
      .trim();
  while (clean.startsWith("'")) {
    clean = clean.substring(1).trimLeft();
  }
  while (clean.endsWith("'")) {
    clean = clean.substring(0, clean.length - 1).trimRight();
  }
  if (clean.length > 31) {
    var end = 31;
    final last = clean.codeUnitAt(end - 1);
    if (last >= 0xD800 && last <= 0xDBFF) end--;
    clean = clean.substring(0, end).trimRight();
    while (clean.endsWith("'")) {
      clean = clean.substring(0, clean.length - 1).trimRight();
    }
  }
  return clean.isEmpty ? 'Sheet1' : clean;
}

// One file of a ZIP archive: UTF-8 text written in parts, with its checksum.
final class _ZipFile {
  _ZipFile(this.name);

  final String name;
  final parts = <Uint8List>[];
  int length = 0;
  int _crc = 0xFFFFFFFF;

  int get checksum => (_crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;

  void write(String text) {
    final bytes = utf8.encode(text);
    var crc = _crc;
    for (final byte in bytes) {
      crc = _crcTable[(crc ^ byte) & 0xff] ^ (crc >> 8);
    }
    _crc = crc;
    length += bytes.length;
    parts.add(bytes);
  }
}

// A ZIP archive of [files], stored without compression.
Uint8List _storedZip(List<_ZipFile> files) {
  final out = BytesBuilder(copy: false);
  final central = BytesBuilder(copy: false);
  void u16(BytesBuilder b, int v) => b.add([v & 0xff, (v >> 8) & 0xff]);
  void u32(BytesBuilder b, int v) =>
      b.add([v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff]);
  for (final file in files) {
    final nameBytes = utf8.encode(file.name);
    final offset = out.length;
    u32(out, 0x04034b50);
    u16(out, 20); // version needed
    u16(out, 0x0800); // UTF-8 names
    u16(out, 0); // stored
    u16(out, 0); // time
    u16(out, 0x21); // date: 1980-01-01
    u32(out, file.checksum);
    u32(out, file.length);
    u32(out, file.length);
    u16(out, nameBytes.length);
    u16(out, 0);
    out.add(nameBytes);
    file.parts.forEach(out.add);
    u32(central, 0x02014b50);
    u16(central, 20); // version made by
    u16(central, 20);
    u16(central, 0x0800);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0x21);
    u32(central, file.checksum);
    u32(central, file.length);
    u32(central, file.length);
    u16(central, nameBytes.length);
    u16(central, 0); // extra
    u16(central, 0); // comment
    u16(central, 0); // disk
    u16(central, 0); // internal attributes
    u32(central, 0); // external attributes
    u32(central, offset);
    central.add(nameBytes);
  }
  final offset = out.length;
  final directory = central.takeBytes();
  out.add(directory);
  final end = BytesBuilder(copy: false);
  u32(end, 0x06054b50);
  u16(end, 0);
  u16(end, 0);
  u16(end, files.length);
  u16(end, files.length);
  u32(end, directory.length);
  u32(end, offset);
  u16(end, 0);
  out.add(end.takeBytes());
  return out.takeBytes();
}

final Uint32List _crcTable = () {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    table[n] = c;
  }
  return table;
}();
