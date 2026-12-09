/// Formula-safe tabular export writers for CSV, TSV, HTML, and Excel
/// (`.xlsx`) workbooks.
///
/// Pure Dart with no dependency on the collection controller. Callers assemble
/// an [ExportGrid] of [ExportCell] values and write it with
/// [ExportGrid.toCsv], [ExportGrid.toTsv], [ExportGrid.toHtml], or
/// [ExportGrid.toXlsx].
///
/// ```dart
/// import 'package:mz_collection/export.dart';
///
/// const grid = ExportGrid(
///   header: ['Order', 'Amount'],
///   rows: [
///     [ExportCell('SO-100'), ExportCell('250', 250)],
///   ],
/// );
/// final csv = grid.toCsv();
/// final xlsxBytes = grid.toXlsx();
/// ```
library;

import 'dart:convert' show HtmlEscape, utf8;
import 'dart:typed_data';

import 'package:meta/meta.dart';

part 'src/export/export_grid.dart';
