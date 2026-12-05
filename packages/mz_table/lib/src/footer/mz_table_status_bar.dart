/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// An aggregate of the selected cell range in an [MzTableStatusBar], as
/// the app computed it ([MzRangeAggregates]).
enum MzRangeAggregate {
  /// Number of numeric cells.
  count,

  /// Their sum.
  sum,

  /// Their mean.
  average,

  /// The smallest.
  min,

  /// The largest.
  max,
}

/// The aggregates of [range] (clamped to the table's rows), by name: the
/// app reads its own values for the cells; the table never reduces them.
typedef MzRangeAggregates = Map<MzRangeAggregate, num> Function(
  MzCellRange range,
);

/// One part of an [MzTableStatusBar].
sealed class MzStatusItem {
  const MzStatusItem();

  /// The number of rows.
  const factory MzStatusItem.rowCount() = _MzRowCountItem;

  /// The number of selected rows; hidden while none is.
  const factory MzStatusItem.selectedCount() = _MzSelectedCountItem;

  /// The [aggregates] the app computes for the active cell range, each
  /// value shown by [format] (a count as a whole number); hidden without
  /// a range or values.
  const factory MzStatusItem.range({
    required MzRangeAggregates aggregates,
    String Function(num value)? format,
  }) = _MzRangeItem;

  /// Any widget, rebuilt with the bar.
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

/// A status bar for a table: row counts, the selection and the app's
/// aggregates of the selected cell range ([MzStatusItem.range]), updated
/// as the range changes.
///
/// A plain widget placed under (or over) a table, as a `DataTable`'s
/// footer is the app's: it listens to the [controller]'s range with a
/// [ListenableBuilder], and reads the [delegate]'s item row count
/// ([MzTableDelegate.itemRowCount], else its `rowCount`). Its words are
/// [MzTableLocalizations]'.
class MzTableStatusBar extends StatelessWidget {
  /// A status bar over [delegate]'s rows and [controller]'s range.
  const MzTableStatusBar({
    required this.controller,
    required this.delegate,
    super.key,
    this.items = const [MzStatusItem.rowCount(), MzStatusItem.selectedCount()],
    this.totalRows,
    this.selectedRowCount,
  });

  /// The table's controller (its cell range).
  final MzTableController controller;

  /// The table's rows, as the table shows them.
  final MzTableDelegate delegate;

  /// Rows in the whole source when [delegate] holds only some of them (one
  /// page of a paged source). The delegate's item rows when null.
  final int? totalRows;

  /// What the bar shows, in order.
  final List<MzStatusItem> items;

  /// The number of rows the app selected; no selected count shows when
  /// null or 0.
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
                            : (format ?? MzColumn.defaultFormat)(value),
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
