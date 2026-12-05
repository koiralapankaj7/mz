import 'package:flutter/foundation.dart';

/// How the rows of a table that have not loaded yet look: the
/// `MzTableRowKind.placeholder` rows of its delegate, painted as skeleton
/// bars in the table's columns (`MzTableCellThemeData.placeholderColor`)
/// by the row itself, with no widget per cell.
///
/// Loading is the app's: the table asks the delegate for each placeholder
/// row it shows (`MzTableDelegate.buildSpecialRow`), so the delegate knows
/// which rows to load, as a `SliverChildBuilderDelegate` is asked for its
/// children. A row the delegate builds (at the theme's row height) shows
/// in place of the skeleton. Without these settings a placeholder row is
/// the delegate's alone, as any special row.
///
/// A screen reader hears one row that says it is loading
/// (`MzTableLocalizations.loadingRow`).
///
/// ```dart
/// placeholder: const MzTablePlaceholder(), // skeleton bars
/// ```
@immutable
class MzTablePlaceholder with Diagnosticable {
  /// Placeholder rows painted as skeleton bars.
  const MzTablePlaceholder();

  @override
  bool operator ==(Object other) => other is MzTablePlaceholder;

  @override
  int get hashCode => (MzTablePlaceholder).hashCode;
}
