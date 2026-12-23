// ExportGrid writers: ported from mz_table's mz_table_export_test and
// mz_table_xlsx_test (the writer half; which columns and rows a table
// exports is collection_view's), plus review M14: formula escaping in
// HTML, XLSX dates as dates, column widths and long strings cut.

// XML parts are written as adjacent literals split at tag boundaries.
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:mz_collection/export.dart';
import 'package:test/test.dart';

/// The stored entries of a ZIP archive written without compression.
Map<String, String> _entries(Uint8List zip) {
  final data = ByteData.sublistView(zip);
  final out = <String, String>{};
  var at = 0;
  while (data.getUint32(at, Endian.little) == 0x04034b50) {
    final size = data.getUint32(at + 18, Endian.little);
    final nameLength = data.getUint16(at + 26, Endian.little);
    final extra = data.getUint16(at + 28, Endian.little);
    final name = utf8.decode(zip.sublist(at + 30, at + 30 + nameLength));
    final start = at + 30 + nameLength + extra;
    out[name] = utf8.decode(zip.sublist(start, start + size));
    at = start + size;
  }
  return out;
}

List<ExportCell> _row(String name, String city, double amount) => [
  ExportCell(name),
  ExportCell(city),
  ExportCell(
    amount.toStringAsFixed(amount == amount.truncate() ? 0 : 2),
    amount,
  ),
];

final _grid = ExportGrid(
  header: const ['Name', 'City', 'Amount'],
  rows: [
    _row('Ada, "the first"', 'Oslo', 10),
    _row('Bo\nB', 'Rome', 2.5),
    _row('Cy', 'Oslo', 4),
  ],
);

void main() {
  test('csv quotes cells and uses CRLF rows', () {
    expect(
      _grid.toCsv(),
      'Name,City,Amount\r\n"Ada, ""the first""",Oslo,10\r\n'
      '"Bo\nB",Rome,2.50\r\nCy,Oslo,4',
    );
    expect(
      ExportGrid(rows: _grid.rows).toCsv().split('\r\n')[1],
      '"Bo\nB",Rome,2.50',
    );
  });

  test('bom, group and total rows are rows', () {
    final csv = ExportGrid(
      header: const ['Name', 'City', 'Amount'],
      rows: [
        const [
          ExportCell('Oslo (2)'),
          ExportCell.empty,
          ExportCell('14', 14),
        ],
        _grid.rows[0],
        const [
          ExportCell('Total'),
          ExportCell.empty,
          ExportCell('16.50', 16.5),
        ],
      ],
    ).toCsv(bom: true);
    expect(csv.split('\r\n'), [
      '${ExportGrid.byteOrderMark}Name,City,Amount',
      'Oslo (2),,14',
      '"Ada, ""the first""",Oslo,10',
      'Total,,16.50',
    ]);
  });

  test('tsv and html', () {
    expect(
      _grid.toTsv(),
      'Name\tCity\tAmount\n"Ada, ""the first"""\tOslo\t10\n'
      '"Bo\nB"\tRome\t2.50\nCy\tOslo\t4',
    );
    final html = _grid.toHtml();
    expect(html, contains('<th>Name</th><th>City</th>'));
    expect(html, contains('<td>Ada, &quot;the first&quot;</td>'));
    expect(html, contains('<td>Bo<br>B</td>'));
    expect(ExportGrid(rows: _grid.rows).toHtml(), isNot(contains('<thead>')));
  });

  test(
    'csv, tsv and html escape cells a spreadsheet would run as formulas',
    () {
      const grid = ExportGrid(
        rows: [
          [
            ExportCell('=HYPERLINK("x")'),
            ExportCell('+1'),
            ExportCell('-3', -3),
          ],
          [ExportCell('@SUM(A1)'), ExportCell('Oslo'), ExportCell('1', 1)],
        ],
      );
      expect(
        grid.toCsv(),
        '"\'=HYPERLINK(""x"")",\'+1,-3\r\n\'@SUM(A1),Oslo,1',
      );
      final tsv = grid.toTsv();
      expect(tsv.split('\t').first, contains("'=HYPERLINK"));
      expect(tsv, contains("\t'+1\t-3"));
      expect(grid.toCsv(escapeFormulas: false), startsWith('"=HYPERLINK'));
      // Review M14: HTML pasted into a spreadsheet runs formulas too.
      final html = grid.toHtml();
      expect(html, contains('<td>&#39;=HYPERLINK(&quot;x&quot;)</td>'));
      expect(html, contains('<td>&#39;+1</td><td>-3</td>'));
      expect(grid.toHtml(escapeFormulas: false), contains('<td>=HYPERLINK'));
    },
  );

  test('a tsv ending in one empty cell keeps its last line', () {
    const grid = ExportGrid(
      rows: [
        [ExportCell('a')],
        [ExportCell.empty],
      ],
    );
    expect(grid.toTsv(), 'a\n\n');
  });

  test('xlsx: a bold frozen header, numbers and escaped text', () {
    final entries = _entries(
      const ExportGrid(
        header: ['Name', 'Qty'],
        rows: [
          [ExportCell('A & <b>'), ExportCell('3', 3)],
          [ExportCell('B'), ExportCell('40', 40)],
          // A mark shown instead of a value stays the mark.
          [ExportCell('✓'), ExportCell.empty],
        ],
      ).toXlsx(sheetName: 'Q1/Report'),
    );
    expect(
      entries.keys,
      containsAll(<String>[
        '[Content_Types].xml',
        '_rels/.rels',
        'xl/workbook.xml',
        'xl/worksheets/sheet1.xml',
        'xl/styles.xml',
      ]),
    );
    final sheet = entries['xl/worksheets/sheet1.xml']!;
    expect(sheet, contains('<c r="A1" t="inlineStr" s="1">'));
    expect(sheet, contains('A &amp; &lt;b&gt;'));
    expect(sheet, contains('<c r="B2"><v>3</v></c>'));
    expect(sheet, contains('<c r="B3"><v>40</v></c>'));
    expect(
      sheet,
      contains('<c r="A4" t="inlineStr"><is><t xml:space="preserve">✓</t>'),
    );
    expect(sheet, isNot(contains('r="B4"')));
    expect(sheet, contains('state="frozen"'));
    expect(sheet, isNot(contains('<cols>')));
    expect(entries['xl/workbook.xml'], contains('name="Q1 Report"'));
  });

  test('xlsx (review M14): dates, booleans, widths and long text', () {
    final long = 'x' * (ExportGrid.maxXlsxText + 10);
    final sheet = _entries(
      ExportGrid(
        rows: [
          [
            ExportCell('2024-03-01', DateTime(2024, 3)),
            ExportCell('2024-03-01 18:00', DateTime.utc(2024, 3, 1, 18)),
            const ExportCell('Yes', true),
            ExportCell(long),
          ],
        ],
        columnWidths: const [100, null, 40, 200],
      ).toXlsx(),
    )['xl/worksheets/sheet1.xml']!;
    // 2024-03-01 is day 45352 after 1899-12-30; 18:00 is 0.75 of a day.
    expect(sheet, contains('<c r="A1" s="2"><v>45352</v></c>'));
    expect(sheet, contains('<c r="B1" s="3"><v>45352.75</v></c>'));
    expect(sheet, contains('<c r="C1" t="b"><v>1</v></c>'));
    expect(sheet, contains('x' * ExportGrid.maxXlsxText));
    expect(sheet, isNot(contains('x' * (ExportGrid.maxXlsxText + 1))));
    expect(
      sheet,
      contains(
        '<cols><col min="1" max="1" width="13.57" customWidth="1"/>'
        '<col min="3" max="3" width="5.0" customWidth="1"/>'
        '<col min="4" max="4" width="27.85" customWidth="1"/></cols>',
      ),
    );
    expect(sheet, isNot(contains('state="frozen"')));
  });

  group('toMaps and toJson', () {
    test('empty grid produces empty list and empty JSON array', () {
      const empty = ExportGrid(rows: []);
      expect(empty.toMaps(), isEmpty);
      expect(empty.toJson(), '[]');
      expect(empty.toJson(pretty: true), '[]');

      const headerOnly = ExportGrid(header: ['Name', 'Amount'], rows: []);
      expect(headerOnly.toMaps(), isEmpty);
      expect(headerOnly.toJson(), '[]');
    });

    test('serializes primitives, null, DateTime, non-finite nums, and custom '
        'objects', () {
      final date = DateTime.utc(2026, 3, 15, 9, 30);
      const custom = _CustomValue('tag-42');
      final grid = ExportGrid(
        header: const [
          'Int',
          'Double',
          'Bool',
          'Text',
          'ExplicitString',
          'Empty',
          'Date',
          'Custom',
          'NaN',
        ],
        rows: [
          [
            const ExportCell('42', 42),
            const ExportCell('12.50', 12.5),
            const ExportCell('Yes', true),
            const ExportCell('Widget'),
            const ExportCell('formatted', 'raw'),
            ExportCell.empty,
            ExportCell('2026-03-15', date),
            const ExportCell('Tag 42', custom),
            const ExportCell('N/A', double.nan),
          ],
          const [
            ExportCell('0', 0),
            ExportCell('-3.25', -3.25),
            ExportCell('No', false),
            ExportCell.empty,
            ExportCell('', ''),
            ExportCell.empty,
            ExportCell.empty,
            ExportCell('', Object()),
            ExportCell('', double.infinity),
          ],
        ],
      );

      final maps = grid.toMaps();
      expect(maps, [
        <String, Object?>{
          'Int': 42,
          'Double': 12.5,
          'Bool': true,
          'Text': 'Widget',
          'ExplicitString': 'raw',
          'Empty': null,
          'Date': date.toIso8601String(),
          'Custom': 'Tag 42',
          'NaN': 'N/A',
        },
        <String, Object?>{
          'Int': 0,
          'Double': -3.25,
          'Bool': false,
          'Text': null,
          'ExplicitString': '',
          'Empty': null,
          'Date': null,
          'Custom': null,
          'NaN': null,
        },
      ]);

      final decoded = jsonDecode(grid.toJson()) as List<Object?>;
      expect(decoded, maps);
    });

    test('useDisplayText emits display strings for every cell', () {
      final date = DateTime.utc(2026, 3, 15);
      final grid = ExportGrid(
        header: const ['Name', 'Amount', 'Active', 'Date', 'Notes'],
        rows: [
          [
            const ExportCell('Widget'),
            const ExportCell(r'$12.50', 12.5),
            const ExportCell('Yes', true),
            ExportCell('Mar 15, 2026', date),
            ExportCell.empty,
          ],
        ],
      );

      expect(grid.toMaps(useDisplayText: true), [
        <String, Object?>{
          'Name': 'Widget',
          'Amount': r'$12.50',
          'Active': 'Yes',
          'Date': 'Mar 15, 2026',
          'Notes': '',
        },
      ]);

      final decoded =
          jsonDecode(grid.toJson(useDisplayText: true)) as List<Object?>;
      expect(decoded, [
        <String, Object?>{
          'Name': 'Widget',
          'Amount': r'$12.50',
          'Active': 'Yes',
          'Date': 'Mar 15, 2026',
          'Notes': '',
        },
      ]);
    });

    test(
      'pretty formatting uses indent and round-trips through jsonDecode',
      () {
        const grid = ExportGrid(
          header: ['Name', 'Qty'],
          rows: [
            [ExportCell('Bolt'), ExportCell('5', 5)],
          ],
        );

        final compact = grid.toJson();
        expect(compact, '[{"Name":"Bolt","Qty":5}]');

        final pretty = grid.toJson(pretty: true);
        expect(
          pretty,
          '[\n'
          '  {\n'
          '    "Name": "Bolt",\n'
          '    "Qty": 5\n'
          '  }\n'
          ']',
        );
        expect(jsonDecode(pretty), grid.toMaps());

        final tabbed = grid.toJson(pretty: true, indent: '\t');
        expect(
          tabbed,
          '[\n'
          '\t{\n'
          '\t\t"Name": "Bolt",\n'
          '\t\t"Qty": 5\n'
          '\t}\n'
          ']',
        );
        expect(jsonDecode(tabbed), grid.toMaps());
      },
    );

    test('disambiguates duplicate, empty, missing, and ragged headers', () {
      const duplicate = ExportGrid(
        header: ['Amount', 'Amount', 'Amount (2)', 'Amount'],
        rows: [
          [
            ExportCell('1', 1),
            ExportCell('2', 2),
            ExportCell('3', 3),
            ExportCell('4', 4),
          ],
        ],
      );
      expect(duplicate.toMaps(), [
        <String, Object?>{
          'Amount': 1,
          'Amount (2)': 2,
          'Amount (2) (2)': 3,
          'Amount (3)': 4,
        },
      ]);

      const headerless = ExportGrid(
        rows: [
          [ExportCell('A'), ExportCell('10', 10)],
        ],
      );
      expect(headerless.toMaps(), [
        <String, Object?>{'column_1': 'A', 'column_2': 10},
      ]);

      const ragged = ExportGrid(
        header: ['Name', '', 'Extra'],
        rows: [
          [ExportCell('Short')],
          [
            ExportCell('Wide'),
            ExportCell('Mid'),
            ExportCell('Three'),
            ExportCell('Four', 4),
          ],
        ],
      );
      expect(ragged.toMaps(), [
        <String, Object?>{'Name': 'Short', 'column_2': null, 'Extra': null},
        <String, Object?>{
          'Name': 'Wide',
          'column_2': 'Mid',
          'Extra': 'Three',
          'column_4': 4,
        },
      ]);
      expect(ragged.toMaps(useDisplayText: true).first, <String, Object?>{
        'Name': 'Short',
        'column_2': '',
        'Extra': '',
      });
    });
  });

  test(
    'toXlsxAsync writes the same workbook',
    () async {
      for (final count in [0, 1, 31, 32, 33, 20000]) {
        final header = count.isEven ? const ['Name 😀', 'Amount'] : null;
        final grid = ExportGrid(
          header: header,
          rows: [
            for (var i = 0; i < count; i++)
              [ExportCell('Zoë 東京 😀 $i'), ExportCell('$i', i)],
          ],
        );
        final bytes = grid.toXlsx();
        expect(await grid.toXlsxAsync(), bytes);
        final sheet = _entries(bytes)['xl/worksheets/sheet1.xml']!;
        expect(
          '<row '.allMatches(sheet),
          hasLength(header == null ? count : count + 1),
        );
        expect(sheet, endsWith('</sheetData></worksheet>'));
      }
    },
  );

  test('toXlsxAsync lets other work run every few milliseconds', () async {
    final grid = ExportGrid(rows: _SlowRows(320));
    var turns = 0;
    var done = false;
    final job = grid.toXlsxAsync().whenComplete(() => done = true);
    while (!done) {
      await Future<void>.delayed(Duration.zero);
      turns++;
    }
    await job;
    // At least 80 ms of work, in ten blocks that each use up a slice.
    expect(turns, greaterThanOrEqualTo(9));
  });
}

// Rows that take a quarter of a millisecond each to read, on any machine.
final class _SlowRows extends ListBase<List<ExportCell>> {
  _SlowRows(this.length);

  @override
  int length;

  @override
  List<ExportCell> operator [](int index) {
    final watch = Stopwatch()..start();
    while (watch.elapsedMicroseconds < 250) {}
    return [ExportCell('$index', index)];
  }

  @override
  void operator []=(int index, List<ExportCell> value) =>
      throw UnsupportedError('read only');
}

final class _CustomValue {
  const _CustomValue(this.code);
  final String code;
}
