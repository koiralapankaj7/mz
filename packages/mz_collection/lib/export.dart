/// Export writers: a grid of cells ([ExportGrid]) as CSV, TSV, HTML or an
/// Excel workbook (`.xlsx`).
///
/// Pure Dart with no dependency on the collection controller. The writers
/// know nothing of tables: the view builds the grid (which columns, their
/// titles and texts, group and total rows).
library;

import 'dart:convert' show HtmlEscape, utf8;
import 'dart:typed_data';

import 'package:meta/meta.dart';

part 'src/export/export_grid.dart';
