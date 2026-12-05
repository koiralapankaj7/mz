/// Export writers: a grid of cells ([ExportGrid]) as CSV, TSV, HTML or an
/// Excel workbook (`.xlsx`).
///
/// Pure Dart: it imports only `meta` and the Dart SDK, never the
/// collection code (`python3 tool/workspace.py check` enforces this). The
/// writers know nothing of tables: the view builds the grid (which
/// columns, their titles and texts, group and total rows).
library;

import 'dart:convert' show HtmlEscape, utf8;
import 'dart:typed_data';

import 'package:meta/meta.dart';

part 'src/export/export_grid.dart';
