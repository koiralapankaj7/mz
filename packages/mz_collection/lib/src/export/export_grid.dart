// XML parts are written as adjacent literals split at tag boundaries.
// ignore_for_file: missing_whitespace_between_adjacent_strings
part of '../../export.dart';

/// One exported cell: its [text] as the view shows it, and its [value]
/// when a spreadsheet should hold the value rather than the text.
@immutable
final class ExportCell {
  /// A cell showing [text], holding [value] (a [num], [DateTime] or
  /// [bool]) in a workbook.
  const ExportCell(this.text, [this.value]);

  /// An empty cell.
  static const empty = ExportCell('');

  /// The text CSV, TSV and HTML write.
  final String text;

  /// The value a workbook writes: a finite [num] as a number, a
  /// [DateTime] as a date, a [bool] as a boolean; anything else (and
  /// null) writes [text].
  final Object? value;

  @override
  bool operator ==(Object other) =>
      other is ExportCell && other.text == text && other.value == value;

  @override
  int get hashCode => Object.hash(text, value);

  @override
  String toString() => 'ExportCell($text, $value)';
}

/// The cells an export writes: an optional [header] row, then [rows] (data,
/// group and total rows alike), and the [columnWidths] a workbook gives
/// its columns.
@immutable
final class ExportGrid {
  /// A grid of [rows] under [header].
  const ExportGrid({required this.rows, this.header, this.columnWidths});

  /// The column titles; no header row when null.
  final List<String>? header;

  /// The rows, each a list of cells.
  final List<List<ExportCell>> rows;

  /// Each column's width in logical pixels (null for the spreadsheet's
  /// default), for [toXlsx].
  final List<double?>? columnWidths;

  /// The UTF-8 byte-order mark (U+FEFF) [toCsv] writes first with `bom`.
  static const byteOrderMark = '﻿';

  /// The most characters a workbook cell holds; [toXlsx] cuts longer text.
  static const maxXlsxText = 32767;

  /// RFC 4180 CSV (CRLF rows, quoted when needed); [bom] puts a UTF-8
  /// byte-order mark first so Excel detects the encoding.
  ///
  /// With [escapeFormulas] (the default) a text cell starting with `=`,
  /// `+`, `-`, `@`, a tab or a carriage return gets a leading `'`, so a
  /// spreadsheet opening the file shows it as text instead of running it
  /// (CSV injection). A cell whose value is a number keeps its minus.
  String toCsv({bool bom = false, bool escapeFormulas = true}) {
    String quote(String cell) =>
        cell.contains(_csvSpecial) ? '"${cell.replaceAll('"', '""')}"' : cell;
    final text = _texts(
      escapeFormulas,
    ).map((row) => row.map(quote).join(',')).join('\r\n');
    return bom ? '$byteOrderMark$text' : text;
  }

  /// Tab-separated text, as pasted into spreadsheets; [escapeFormulas] as
  /// for [toCsv].
  String toTsv({bool escapeFormulas = true}) {
    final rows = _texts(escapeFormulas);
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
    // A last row of one empty cell would vanish without its line break.
    final blankEnd =
        rows.isNotEmpty && rows.last.length == 1 && rows.last[0] == '';
    return blankEnd ? '$text\n' : text;
  }

  /// A standalone HTML table (escaped), for printing or e-mail.
  /// [escapeFormulas] as for [toCsv]: a spreadsheet opening or pasting the
  /// table would run formulas too.
  String toHtml({bool escapeFormulas = true}) {
    String escape(String text) => const HtmlEscape()
        .convert(text)
        .replaceAll('\r\n', '<br>')
        .replaceAll('\n', '<br>');
    final texts = _texts(escapeFormulas);
    final out = StringBuffer('<table>\n');
    var body = texts;
    if (header != null) {
      out.write('<thead><tr>');
      for (final title in texts.first) {
        out.write('<th>${escape(title)}</th>');
      }
      out.write('</tr></thead>\n');
      body = texts.sublist(1);
    }
    out.write('<tbody>\n');
    for (final row in body) {
      out.write('<tr>');
      for (final cell in row) {
        out.write('<td>${escape(cell)}</td>');
      }
      out.write('</tr>\n');
    }
    out.write('</tbody>\n</table>');
    return out.toString();
  }

  /// An Excel workbook (`.xlsx` bytes) with one sheet named [sheetName]
  /// (cleaned to a valid name): a bold, frozen header row, numbers as
  /// numbers, dates as dates (with their time when they have one),
  /// booleans as booleans, other cells as their text (cut to
  /// [maxXlsxText] characters), and the [columnWidths]. Needs no package.
  ///
  /// Numbers are written in the General format, not as the view formats
  /// them: a value shown as `12.50` opens as `12.5`, and still sums and
  /// sorts as a number. Dates are written by their calendar date and
  /// clock time, as shown. The archive is stored uncompressed (no deflate
  /// in the Dart SDK on the web), which every spreadsheet reads.
  Uint8List toXlsx({String sheetName = 'Sheet1'}) {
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
          // at Excel's maximum column width of 255 characters.
          final raw = ((pixels - 5) / 7).clamp(0.0, 255.0);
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
    var r = 0;
    void row(List<ExportCell> cells, {bool bold = false}) {
      r++;
      sheet.write('<row r="$r">');
      for (var c = 0; c < cells.length; c++) {
        final ref = '${_xlsxColumn(c)}$r';
        final style = bold ? ' s="1"' : '';
        switch (cells[c]) {
          case ExportCell(value: final num n) when n.isFinite:
            sheet.write('<c r="$ref"$style><v>$n</v></c>');
          case ExportCell(value: final DateTime date):
            final timed =
                date.hour != 0 ||
                date.minute != 0 ||
                date.second != 0 ||
                date.millisecond != 0;
            sheet.write(
              '<c r="$ref" s="${timed ? 3 : 2}"><v>${_serial(date)}</v></c>',
            );
          case ExportCell(value: final bool b):
            sheet.write('<c r="$ref" t="b"$style><v>${b ? 1 : 0}</v></c>');
          case ExportCell(:final text) when text.isNotEmpty:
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
          case _:
            break;
        }
      }
      sheet.write('</row>');
    }

    if (header case final titles?) {
      row([for (final title in titles) ExportCell(title)], bold: true);
    }
    rows.forEach(row);
    sheet.write('</sheetData></worksheet>');

    final workbook =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="${_xmlEscape(_sheetName(sheetName))}" '
        'sheetId="1" r:id="rId1"/></sheets></workbook>';
    return _storedZip({
      '[Content_Types].xml': _contentTypes,
      '_rels/.rels': _rootRels,
      'xl/workbook.xml': workbook,
      'xl/_rels/workbook.xml.rels': _workbookRels,
      'xl/styles.xml': _styles,
      'xl/worksheets/sheet1.xml': sheet.toString(),
    });
  }

  /// The header and rows as text, formulas escaped with [escapeFormulas].
  List<List<String>> _texts(bool escapeFormulas) {
    String text(ExportCell cell) =>
        escapeFormulas &&
            cell.value is! num &&
            _formulaStart.hasMatch(cell.text)
        ? "'${cell.text}"
        : cell.text;
    return [
      if (header case final titles?)
        [for (final title in titles) text(ExportCell(title))],
      for (final row in rows) [for (final cell in row) text(cell)],
    ];
  }

  static final _csvSpecial = RegExp('[,"\n\r]');
  static final _tsvSpecial = RegExp('[\t"\n\r]');

  /// The first characters that make a spreadsheet read a cell as a
  /// formula.
  static final _formulaStart = RegExp('^[=+\\-@\t\r]');

  /// [date]'s spreadsheet serial: days since 1899-12-30, with the time of
  /// day as a fraction, by its calendar fields (the date it shows).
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

  /// Cell styles: 0 plain, 1 bold (header), 2 a date (built-in format 14),
  /// 3 a date and time (built-in format 22).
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

/// Spreadsheet column letters for a zero-based [index]: A … Z, AA ….
String _xlsxColumn(int index) {
  var n = index + 1;
  final letters = <int>[];
  while (n > 0) {
    final rem = (n - 1) % 26;
    letters.insert(0, 65 + rem);
    n = (n - 1) ~/ 26;
  }
  return String.fromCharCodes(letters);
}

/// XML text escaping, dropping characters XML 1.0 does not allow.
String _xmlEscape(String text) {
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
      case < 0x20:
        break;
      default:
        out.writeCharCode(rune);
    }
  }
  return out.toString();
}

/// A valid worksheet name: at most 31 characters, none of `[]:*?/\`.
String _sheetName(String name) {
  final clean = name.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
  final short = clean.length > 31 ? clean.substring(0, 31) : clean;
  return short.isEmpty ? 'Sheet1' : short;
}

/// A ZIP archive of [files] (name to UTF-8 text), stored without
/// compression.
Uint8List _storedZip(Map<String, String> files) {
  final out = BytesBuilder(copy: false);
  final central = BytesBuilder(copy: false);
  var offset = 0;
  void u16(BytesBuilder b, int v) => b.add([v & 0xff, (v >> 8) & 0xff]);
  void u32(BytesBuilder b, int v) =>
      b.add([v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff]);
  for (final MapEntry(key: name, value: text) in files.entries) {
    final nameBytes = utf8.encode(name);
    final data = utf8.encode(text);
    final crc = _crc32(data);
    final local = BytesBuilder(copy: false);
    u32(local, 0x04034b50);
    u16(local, 20); // version needed
    u16(local, 0x0800); // UTF-8 names
    u16(local, 0); // stored
    u16(local, 0); // time
    u16(local, 0x21); // date: 1980-01-01
    u32(local, crc);
    u32(local, data.length);
    u32(local, data.length);
    u16(local, nameBytes.length);
    u16(local, 0);
    local
      ..add(nameBytes)
      ..add(data);
    u32(central, 0x02014b50);
    u16(central, 20); // version made by
    u16(central, 20);
    u16(central, 0x0800);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0x21);
    u32(central, crc);
    u32(central, data.length);
    u32(central, data.length);
    u16(central, nameBytes.length);
    u16(central, 0); // extra
    u16(central, 0); // comment
    u16(central, 0); // disk
    u16(central, 0); // internal attributes
    u32(central, 0); // external attributes
    u32(central, offset);
    central.add(nameBytes);
    final bytes = local.takeBytes();
    offset += bytes.length;
    out.add(bytes);
  }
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

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc = _crcTable[(crc ^ b) & 0xff] ^ (crc >> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
