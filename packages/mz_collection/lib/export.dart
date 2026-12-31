/// Formula-safe tabular export writers for CSV, TSV, HTML, JSON, and Excel
/// (`.xlsx`) workbooks.
///
/// Pure Dart with no dependency on the collection controller. Callers assemble
/// an [ExportGrid] of [ExportCell] values and write it with
/// [ExportGrid.toCsv], [ExportGrid.toTsv], [ExportGrid.toHtml],
/// [ExportGrid.toMaps], [ExportGrid.toJson], or [ExportGrid.toXlsx].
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
/// final json = grid.toJson(pretty: true);
/// final xlsxBytes = grid.toXlsx();
/// ```
library;

import 'dart:convert' show HtmlEscape, JsonEncoder, jsonEncode, utf8;
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'src/core/sliced_work.dart';

part 'src/export/export_grid.dart';
