import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_decoration.dart';

/// Builds the widget of [column]'s footer cell; null for an empty cell.
typedef MzFooterCellBuilder = Widget? Function(
  BuildContext context,
  MzColumn column,
);

/// A row pinned under the table's rows: the app's cells, or the columns'
/// totals, as `DataTable` has no footer and `PaginatedDataTable` builds
/// its footer row from plain widgets (material/paginated_data_table.dart).
///
/// [MzTableFooter.totals] paints its cells (no widget per column): each
/// column with an `MzColumn.aggregate` shows its total from [totals],
/// formatted by `MzColumn.format`, and the first column (or
/// [labelColumn]) shows [label].
@immutable
class MzTableFooter with Diagnosticable {
  /// A footer of the app's cells.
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

  /// A footer of the columns' totals.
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

  /// The widget of a column's cell; null with [totals].
  final MzFooterCellBuilder? cellBuilder;

  /// The totals by column id, for the columns with an aggregate.
  final Map<Object, Object?>? totals;

  /// The label of the totals ("Total" when null).
  final String? label;

  /// The id of the column that shows [label]; null for the first column.
  final Object? labelColumn;

  /// The footer's height; null for the theme's
  /// (`MzTableThemeData.footerHeight`).
  final double? height;

  /// The footer's decoration, over the theme's footer decoration.
  final MzRowDecoration? decoration;

  /// The default [label].
  static const String defaultLabel = 'Total';

  /// The painted text of the totals; null without [totals]. The row reads
  /// it again on every build and compares what it gives (contract A5).
  @internal
  MzTableRowCellText? get totalsText => switch (totals) {
    null => null,
    final totals => _MzFooterTotals(totals, label, labelColumn),
  };

  /// The painted text of [column]'s total cell in a row [width] wide of
  /// [plan]; null for an empty cell.
  @internal
  String? textOf(MzColumnPlan plan, MzColumn column, double width) =>
      totalsText?.textOf(plan, column, width);

  @override
  bool operator ==(Object other) =>
      other is MzTableFooter &&
      // The builder and the totals (the app's map, maybe changed in place)
      // are read as the table builds, not compared (contract A5).
      (other.cellBuilder == null) == (cellBuilder == null) &&
      (other.totals == null) == (totals == null) &&
      other.label == label &&
      other.labelColumn == labelColumn &&
      other.height == height &&
      other.decoration == decoration;

  @override
  int get hashCode => Object.hash(
    cellBuilder == null,
    totals == null,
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
    if (column.aggregate != null &&
        (labelColumn == null || id != labelColumn || totals.containsKey(id))) {
      return (column.format ?? MzColumn.defaultFormat)(totals[id]);
    }
    final labelled = labelColumn == null
        ? identical(column, plan.displayLeavesAt(width).firstOrNull)
        : id == labelColumn;
    return labelled ? label ?? MzTableFooter.defaultLabel : null;
  }

  @override
  bool operator ==(Object other) =>
      other is _MzFooterTotals &&
      identical(other.totals, totals) &&
      other.label == label &&
      other.labelColumn == labelColumn;

  @override
  int get hashCode => Object.hash(identityHashCode(totals), label, labelColumn);
}
