/// @docImport 'package:mz_table/src/localizations/mz_table_localizations.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_delegate.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'package:flutter/foundation.dart';

/// Configuration that paints skeleton bars for unloaded
/// [MzTableRowKind.placeholder] rows in an [MzTable] or [MzSliverTable].
///
/// The table still calls [MzTableDelegate.buildSpecialRow] for each visible
/// placeholder row so the data source knows which indices are on screen and
/// can trigger loading. When [MzTableDelegate.buildSpecialRow] returns a
/// widget, that widget renders in place of the skeleton at the theme's row
/// height; when it returns `null`, the row paints skeleton bars directly in
/// each column using [MzTableCellThemeData.placeholderColor] without building
/// per-cell widgets.
///
/// When [MzSliverTable.placeholder] is `null`, placeholder rows are rendered
/// solely by [MzTableDelegate.buildSpecialRow] like any other special row.
///
/// Screen readers announce each skeleton row using
/// [MzTableLocalizations.loadingRow].
///
/// ```dart
/// MzTable(
///   delegate: pagedDelegate,
///   columns: columns,
///   placeholder: const MzTablePlaceholder(),
/// );
/// ```
///
/// See also:
///
///  * [MzTableRowKind.placeholder], the row kind for unloaded rows.
///  * [MzTableCellThemeData.placeholderColor], which configures the skeleton
///    bar fill color.
@immutable
class MzTablePlaceholder with Diagnosticable {
  /// Creates an [MzTablePlaceholder] configuration that paints skeleton bars
  /// for unloaded placeholder rows.
  const MzTablePlaceholder();

  @override
  bool operator ==(Object other) => other is MzTablePlaceholder;

  @override
  int get hashCode => (MzTablePlaceholder).hashCode;
}
