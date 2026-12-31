/// @docImport 'package:mz_table/src/footer/mz_table_status_bar.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/theme/mz_table_theme_data.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_decoration.dart';

/// Signature for callbacks that build a footer cell widget for [column].
///
/// Returning `null` leaves that column's footer cell empty.
typedef MzFooterCellBuilder = Widget? Function(
  BuildContext context,
  MzColumn column,
);

/// Configuration for a pinned footer row at the bottom of an [MzTable] or
/// [MzSliverTable].
///
/// Supports either custom per-column widgets via [MzTableFooter.new] or painted
/// column totals via [MzTableFooter.totals] without allocating a widget per
/// column. In [MzTableFooter.totals], each column with a total formats it using
/// [MzColumn.format] (or [MzColumn.defaultFormat]), while the first visible
/// data column without one (or [labelColumn] when specified) displays [label]
/// (defaulting to [defaultLabel]).
///
/// ```dart
/// MzTable.builder(
///   rowCount: orders.length,
///   columns: columns,
///   footer: MzTableFooter.totals(
///     totals: {'amount': totalAmount},
///     label: 'Grand total',
///   ),
/// )
/// ```
///
/// See also:
///
///  * [MzTableStatusBar], a standalone summary bar placed outside the table.
///  * [MzTableThemeData.footerTheme], which configures default footer height
///    and decoration.
@immutable
class MzTableFooter with Diagnosticable {
  /// Creates an [MzTableFooter] whose cells are built by [cellBuilder].
  ///
  /// When non-null, [height] must be non-negative and finite.
  const MzTableFooter({
    required MzFooterCellBuilder this.cellBuilder,
    this.height,
    this.decoration,
  }) : assert(
         height == null || (height >= 0 && height < double.infinity),
         'height must be finite and >= 0',
       ),
       totals = null,
       label = null,
       labelColumn = null;

  /// Creates an [MzTableFooter] that paints formatted column [totals] directly.
  ///
  /// When non-null, [height] must be non-negative and finite.
  const MzTableFooter.totals({
    required Map<Object, Object?> this.totals,
    this.label,
    this.labelColumn,
    this.height,
    this.decoration,
  }) : assert(
         height == null || (height >= 0 && height < double.infinity),
         'height must be finite and >= 0',
       ),
       cellBuilder = null;

  /// Builder for each column's footer cell widget, or `null` when created with
  /// [MzTableFooter.totals].
  final MzFooterCellBuilder? cellBuilder;

  /// Precomputed totals keyed by column identifier, or `null` when created with
  /// [MzTableFooter.new].
  ///
  /// A column has a total when it has an entry here or declares an
  /// [MzColumn.aggregate].
  final Map<Object, Object?>? totals;

  /// The label painted in [labelColumn] (or the first visible data column
  /// without a total) for [MzTableFooter.totals].
  ///
  /// Defaults to [defaultLabel] (`'Total'`) when `null`.
  final String? label;

  /// The identifier of the column that displays [label] in
  /// [MzTableFooter.totals].
  ///
  /// When `null`, [label] is painted in the first visible column that holds
  /// data (no row numbers, checkboxes or drag handles) and has no total, in the
  /// order the columns are drawn; with a total in each of them it is not shown.
  /// If [labelColumn] is present as a key in [totals], the formatted total
  /// takes precedence over [label].
  final Object? labelColumn;

  /// The height of the footer row in logical pixels.
  ///
  /// Must be non-negative and finite when non-null. Defaults to
  /// [MzTableThemeData.footerHeight] when `null`.
  final double? height;

  /// Decoration painted behind the footer row, layered over the theme's footer
  /// decoration.
  final MzRowDecoration? decoration;

  /// The default [label] used by [MzTableFooter.totals] when [label] is `null`.
  static const String defaultLabel = 'Total';

  /// The cell-text provider for [MzTableFooter.totals], or `null` when [totals]
  /// is `null`.
  @internal
  MzTableRowCellText? get totalsText => switch (totals) {
    null => null,
    final totals => _MzFooterTotals(totals, label, labelColumn),
  };

  /// Returns the painted text for [column] in a footer row of [width] under
  /// [plan], or `null` when the cell is empty.
  @internal
  String? textOf(MzColumnPlan plan, MzColumn column, double width) =>
      totalsText?.textOf(plan, column, width);

  @override
  bool operator ==(Object other) =>
      other is MzTableFooter &&
      (other.cellBuilder == null) == (cellBuilder == null) &&
      mapEquals(other.totals, totals) &&
      other.label == label &&
      other.labelColumn == labelColumn &&
      other.height == height &&
      other.decoration == decoration;

  @override
  int get hashCode => Object.hash(
    cellBuilder == null,
    totals == null
        ? null
        : Object.hashAllUnordered(
            totals!.entries.map((e) => Object.hash(e.key, e.value)),
          ),
    label,
    labelColumn,
    height,
    decoration,
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    a(ObjectFlagProperty<Function>.has('cellBuilder', cellBuilder));
    a(DiagnosticsProperty('totals', totals, defaultValue: null));
    a(StringProperty('label', label, defaultValue: null));
    a(DiagnosticsProperty('labelColumn', labelColumn, defaultValue: null));
    a(DoubleProperty('height', height, defaultValue: null));
    a(DiagnosticsProperty('decoration', decoration, defaultValue: null));
  }
}

@immutable
final class _MzFooterTotals extends MzTableRowCellText {
  const _MzFooterTotals(this.totals, this.label, this.labelColumn);

  final Map<Object, Object?> totals;
  final String? label;
  final Object? labelColumn;

  @override
  String? textOf(MzColumnPlan plan, MzColumn column, double width) {
    final id = column.id;
    if (isTotal(column) && (id != labelColumn || totals.containsKey(id))) {
      return (column.format ?? MzColumn.defaultFormat)(totals[id]);
    }
    final labelled =
        labelColumn ??
        plan.dataLeavesAt(width).where((c) => !isTotal(c)).firstOrNull?.id;
    return id == labelled ? label ?? MzTableFooter.defaultLabel : null;
  }

  @override
  bool isTotal(MzColumn column) =>
      super.isTotal(column) || totals.containsKey(column.id);

  @override
  bool operator ==(Object other) =>
      other is _MzFooterTotals &&
      identical(other.totals, totals) &&
      other.label == label &&
      other.labelColumn == labelColumn;

  @override
  int get hashCode => Object.hash(identityHashCode(totals), label, labelColumn);
}
