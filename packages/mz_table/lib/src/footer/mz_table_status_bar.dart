/// @docImport 'package:mz_table/src/footer/mz_table_footer.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart' show mzHoldMinus;
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// Summary statistic displayed for the selected cell range in an
/// [MzTableStatusBar].
///
/// Computed by the application in [MzRangeAggregates] and formatted with
/// [MzTableLocalizations.rangeAggregate].
enum MzRangeAggregate {
  /// Number of numeric cells in the range.
  count,

  /// Sum of numeric values in the range.
  sum,

  /// Arithmetic mean of numeric values in the range.
  average,

  /// Minimum numeric value in the range.
  min,

  /// Maximum numeric value in the range.
  max,
}

/// Signature for callbacks that compute summary statistics for an active cell
/// [range] (clamped to [MzTableDelegate.rowCount]).
///
/// The table never aggregates domain data directly; the application reads its
/// own values for the cells of [MzTableController.selectedCells], which has
/// them as the table shows them, and returns the desired [MzRangeAggregate]
/// map.
typedef MzRangeAggregates = Map<MzRangeAggregate, num> Function(
  MzCellRange range,
);

/// An item displayed inside an [MzTableStatusBar].
sealed class MzStatusItem {
  /// Creates an [MzStatusItem] for const subclasses.
  const MzStatusItem();

  /// Creates an [MzStatusItem] displaying the total row count.
  const factory MzStatusItem.rowCount() = _MzRowCountItem;

  /// Creates an [MzStatusItem] displaying the selected row count.
  ///
  /// Hidden when [MzTableStatusBar.selectedRowCount] is `null` or `0`.
  const factory MzStatusItem.selectedCount() = _MzSelectedCountItem;

  /// Creates an [MzStatusItem] displaying statistics computed by [aggregates]
  /// for the active cell range.
  ///
  /// Finite [MzRangeAggregate.count] values are formatted as whole numbers via
  /// [MzTableLocalizations.formatCount]; all other values use [format] (falling
  /// back to [MzColumn.defaultFormat]). Hidden when there is no active range or
  /// [aggregates] returns an empty map.
  const factory MzStatusItem.range({
    required MzRangeAggregates aggregates,
    String Function(num value)? format,
  }) = _MzRangeItem;

  /// Creates an [MzStatusItem] displaying a custom widget built by [builder].
  const factory MzStatusItem.custom(WidgetBuilder builder) = _MzCustomItem;
}

final class _MzRowCountItem extends MzStatusItem {
  const _MzRowCountItem();
}

final class _MzSelectedCountItem extends MzStatusItem {
  const _MzSelectedCountItem();
}

final class _MzRangeItem extends MzStatusItem {
  const _MzRangeItem({required this.aggregates, this.format});
  final MzRangeAggregates aggregates;
  final String Function(num value)? format;
}

final class _MzCustomItem extends MzStatusItem {
  const _MzCustomItem(this.builder);
  final WidgetBuilder builder;
}

/// Summary bar displaying row counts, selection counts, and live cell-range
/// aggregates for an [MzTable] or [MzSliverTable].
///
/// Placed outside the table (typically directly below or above it), this widget
/// subscribes to [MzTableController.range] with a [ListenableBuilder] and
/// resolves its row count from [totalRows], falling back to
/// [MzTableDelegate.itemRowCount] and then [MzTableDelegate.rowCount]. All
/// labels are localized through [MzTableLocalizations].
///
/// ```dart
/// MzTableStatusBar(
///   controller: controller,
///   delegate: delegate,
///   selectedRowCount: selectedKeys.length,
///   items: [
///     const MzStatusItem.rowCount(),
///     const MzStatusItem.selectedCount(),
///     MzStatusItem.range(
///       aggregates: (range) => computeRangeStats(range),
///     ),
///   ],
/// )
/// ```
///
/// See also:
///
///  * [MzStatusItem], which defines the items rendered in [items].
///  * [MzTableFooter], which pins a column-aligned footer row inside the table.
class MzTableStatusBar extends StatelessWidget {
  /// Creates an [MzTableStatusBar] tracking [delegate] and [controller].
  const MzTableStatusBar({
    required this.controller,
    required this.delegate,
    super.key,
    this.items = const [MzStatusItem.rowCount(), MzStatusItem.selectedCount()],
    this.totalRows,
    this.selectedRowCount,
  });

  /// The table controller whose [MzTableController.range] drives
  /// [MzStatusItem.range] updates.
  final MzTableController controller;

  /// The table delegate providing [MzTableDelegate.rowCount] and
  /// [MzTableDelegate.itemRowCount].
  final MzTableDelegate delegate;

  /// The total number of rows in the underlying dataset when [delegate]
  /// represents a single page or subset.
  ///
  /// When `null`, falls back to [MzTableDelegate.itemRowCount] and then
  /// [MzTableDelegate.rowCount].
  final int? totalRows;

  /// The ordered list of [MzStatusItem] elements rendered in the bar.
  ///
  /// Defaults to `[MzStatusItem.rowCount(), MzStatusItem.selectedCount()]`.
  final List<MzStatusItem> items;

  /// The number of currently selected rows in the application.
  ///
  /// When `null` or `0`, [MzStatusItem.selectedCount] is omitted.
  final int? selectedRowCount;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller.range,
    builder: (context, _) {
      final tokens = MzTableTokens.of(context);
      final words = MzTableLocalizations.of(context);
      final total = totalRows ?? delegate.itemRowCount ?? delegate.rowCount;
      final parts = <Widget>[
        for (final item in items)
          ?switch (item) {
            _MzRowCountItem() => Text(words.rowCount(total)),
            _MzSelectedCountItem() when (selectedRowCount ?? 0) > 0 => Text(
              words.selectedRowCount(selectedRowCount!),
            ),
            _MzSelectedCountItem() => null,
            _MzRangeItem(:final aggregates, :final format) => () {
              final r = controller.range.range?.clampTo(delegate.rowCount);
              final map = r == null ? null : aggregates(r);
              if (map == null || map.isEmpty) return null;
              return Wrap(
                spacing: tokens.spacing * 3,
                children: [
                  for (final MapEntry(key: k, :value) in map.entries)
                    Text(
                      words.rangeAggregate(
                        k,
                        k == .count && value.isFinite
                            ? words.formatCount(value.round())
                            : mzHoldMinus(
                                (format ?? MzColumn.defaultFormat)(value),
                                Directionality.of(context),
                              ),
                      ),
                    ),
                ],
              );
            }(),
            _MzCustomItem(:final builder) => Builder(builder: builder),
          },
      ];
      return DefaultTextStyle(
        style: (tokens.typography.caption ?? DefaultTextStyle.of(context).style)
            .copyWith(color: tokens.colors.onSurface),
        child: Padding(
          padding: .symmetric(
            horizontal: tokens.spacing * 2,
            vertical: tokens.spacing,
          ),
          child: Wrap(spacing: tokens.spacing * 3, children: parts),
        ),
      );
    },
  );

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty('controller', controller))
      ..add(DiagnosticsProperty('delegate', delegate))
      ..add(IntProperty('rows', delegate.rowCount))
      ..add(IntProperty('totalRows', totalRows, defaultValue: null))
      ..add(
        IntProperty('selectedRowCount', selectedRowCount, defaultValue: null),
      )
      ..add(IterableProperty<MzStatusItem>('items', items));
  }
}
