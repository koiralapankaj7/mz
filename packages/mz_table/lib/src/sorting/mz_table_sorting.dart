/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/rows/mz_row_reordering.dart';

/// A sort change requested by tapping a column header.
///
/// Describes the tapped column ([columnId]), its resulting [order], and the
/// complete updated list of active sort [keys]. The table does not reorder rows
/// itself; the application applies [keys] to its own data and passes the
/// updated sort keys back through [MzTableSorting.sortKeys].
///
/// See also:
///
///  * [MzTableSorting], which configures header sort indicators and
///    [MzTableSorting.onSort] reporting.
///  * [MzSortKey], which represents one column-order pair in [keys].
@immutable
class MzSortChange {
  /// Creates an [MzSortChange] for a tap on [columnId].
  const MzSortChange({
    required this.columnId,
    required this.order,
    required this.keys,
    this.additive = false,
  });

  /// The identifier of the column whose header was tapped.
  final Object columnId;

  /// The resulting sort direction for [columnId], or `null` when the column is
  /// no longer sorted.
  final MzSortOrder? order;

  /// The complete list of sort keys after the tap, ordered from primary to
  /// lowest priority.
  final List<MzSortKey> keys;

  /// Whether the tap modified the multi-column sort list (for example while
  /// holding Shift) instead of replacing all sort keys with [columnId].
  final bool additive;

  Object get _fields => (columnId, order, additive);

  @override
  bool operator ==(Object other) =>
      other is MzSortChange &&
      other._fields == _fields &&
      listEquals(other.keys, keys);

  @override
  int get hashCode => Object.hash(_fields, Object.hashAll(keys));

  @override
  String toString() =>
      'MzSortChange($columnId, ${order?.name}, keys: $keys'
      '${additive ? ', additive' : ''})';
}

/// Sorting configuration for an [MzTable] or [MzSliverTable].
///
/// The table renders sort indicators in column headers according to [sortKeys]
/// and reports header taps through [onSort]. The application owns the row data,
/// applies the requested sort order, and supplies the updated [sortKeys] on the
/// next build.
///
/// ```dart
/// MzTableSorting(
///   sortKeys: const [MzSortKey('name')],
///   onSort: (change) {
///     // Update state with change.keys and re-sort rows.
///   },
/// )
/// ```
///
/// See also:
///
///  * [MzSortChange], the payload reported to [onSort].
///  * [MzSortKey], which pairs a column identifier with an [MzSortOrder].
///  * [MzTable.sorting], where this configuration is attached.
@immutable
class MzTableSorting with Diagnosticable {
  /// Creates an [MzTableSorting] displaying [sortKeys] and reporting taps via
  /// [onSort].
  const MzTableSorting({
    required this.sortKeys,
    required this.onSort,
    this.multiSort = true,
    this.triState = true,
    this.canSort,
  });

  /// The active sort keys displayed in column headers, ordered from primary to
  /// lowest priority.
  final List<MzSortKey> sortKeys;

  /// Callback that runs when a header tap requests a new sort configuration.
  ///
  /// Read when the interaction occurs and not compared for equality.
  final ValueChanged<MzSortChange> onSort;

  /// Whether Shift+tap adds or cycles a column in a multi-column sort and
  /// displays 1-based priority numbers in sorted headers.
  ///
  /// Defaults to `true`. When `false`, only the first entry in [sortKeys] is
  /// shown and every tap replaces the active sort.
  final bool multiSort;

  /// Whether a third tap on a sorted column clears its sort key.
  ///
  /// Defaults to `true`, cycling [MzSortOrder.ascending],
  /// [MzSortOrder.descending], and unsorted. When `false`, taps alternate
  /// between [MzSortOrder.ascending] and [MzSortOrder.descending].
  final bool triState;

  /// Optional predicate deciding whether a given [MzColumn] can be sorted by
  /// tapping its header.
  ///
  /// When `null`, every column except row-number, row drag-handle, and
  /// selection checkbox columns is sortable.
  final bool Function(MzColumn column)? canSort;

  /// The normalized, unmodifiable list of sort keys displayed by the header.
  ///
  /// Duplicate column identifiers keep their first occurrence; when [multiSort]
  /// is `false`, at most the first key is included.
  List<MzSortKey> get shownKeys => _normalized(sortKeys, multiple: multiSort);

  /// Returns whether a header tap on [column] triggers a sort change.
  ///
  /// Always returns `false` for row-number columns and row drag-handle columns;
  /// selection checkbox columns are additionally excluded by the table.
  bool sorts(MzColumn column) =>
      column.id != MzRowReordering.handleColumnId &&
      column.rowNumberStart == null &&
      (canSort?.call(column) ?? true);

  /// Returns the [MzSortOrder] currently displayed for column [id], or `null`
  /// if that column is not sorted.
  MzSortOrder? orderOf(Object id) =>
      shownKeys.where((k) => k.columnId == id).firstOrNull?.order;

  /// Returns the 1-based sort priority of column [id] among multiple active
  /// keys, or `null` if fewer than two columns are sorted or [id] is unsorted.
  int? indexOf(Object id) {
    final shown = shownKeys;
    if (shown.length < 2) return null;
    final at = shown.indexWhere((key) => key.columnId == id);
    return at < 0 ? null : at + 1;
  }

  /// Computes the [MzSortChange] produced by tapping the header of column [id].
  ///
  /// When [additive] is `true` and [multiSort] is `true`, existing sort keys on
  /// other columns are preserved. The returned [MzSortChange.keys] list is
  /// unmodifiable.
  MzSortChange changeFor(Object id, {bool additive = false}) {
    final keys = mzToggleSortKeys(
      sortKeys,
      id,
      additive: additive,
      triState: triState,
      multiple: multiSort,
    );
    return MzSortChange(
      columnId: id,
      order: keys.where((key) => key.columnId == id).lastOrNull?.order,
      keys: .unmodifiable(keys),
      additive: additive && multiSort,
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    a(IterableProperty('sortKeys', sortKeys));
    a(ObjectFlagProperty<Function>.has('onSort', onSort));
    a(DiagnosticsProperty('multiSort', multiSort));
    a(DiagnosticsProperty('triState', triState));
    a(ObjectFlagProperty<Function>.has('canSort', canSort));
  }
}

// ============================================================================
// The sort keys of a table
// ============================================================================

/// The sort direction of a sorted column.
enum MzSortOrder {
  /// Orders smaller values before larger values.
  ascending,

  /// Orders larger values before smaller values.
  descending,
}

/// One column-and-direction entry in a table sort configuration.
///
/// See also:
///
///  * [MzTableSorting.sortKeys], which holds an ordered list of sort keys.
///  * [MzSortOrder], the available sort directions.
@immutable
final class MzSortKey {
  /// Creates an [MzSortKey] sorting column [columnId] in [order].
  ///
  /// Defaults [order] to [MzSortOrder.ascending].
  const MzSortKey(this.columnId, [this.order = MzSortOrder.ascending]);

  /// The identifier of the sorted column.
  final Object columnId;

  /// The sort direction for [columnId].
  final MzSortOrder order;

  /// Returns a copy of this sort key with [order].
  MzSortKey withOrder(MzSortOrder order) => MzSortKey(columnId, order);

  @override
  bool operator ==(Object other) =>
      other is MzSortKey && other.columnId == columnId && other.order == order;

  @override
  int get hashCode => Object.hash(columnId, order);

  @override
  String toString() => 'MzSortKey($columnId, ${order.name})';
}

/// Computes the next unmodifiable list of sort keys after tapping column [id].
///
/// When [additive] or [multiple] is `false`, [id] becomes the sole sort key: an
/// unsorted column starts at [MzSortOrder.ascending], while a sorted column
/// cycles through [MzSortOrder.ascending], [MzSortOrder.descending], and
/// removed (or alternates between ascending and descending when [triState] is
/// `false`). When both [additive] and [multiple] are `true`, other keys remain
/// in place while [id] is appended or cycled in place. Duplicate column entries
/// retain their first occurrence.
@internal
List<MzSortKey> mzToggleSortKeys(
  List<MzSortKey> keys,
  Object id, {
  bool additive = false,
  bool triState = true,
  bool multiple = true,
}) {
  final shown = _normalized(keys, multiple: multiple);
  final current = shown.where((k) => k.columnId == id).lastOrNull?.order;
  final next = switch (current) {
    null => MzSortOrder.ascending,
    .ascending => MzSortOrder.descending,
    .descending => triState ? null : MzSortOrder.ascending,
  };
  if (!(additive && multiple)) {
    return .unmodifiable([if (next != null) MzSortKey(id, next)]);
  }
  return _normalized([
    for (final k in shown)
      if (k.columnId != id) k else if (next != null) k.withOrder(next),
    if (current == null) MzSortKey(id),
  ], multiple: multiple);
}

List<MzSortKey> _normalized(List<MzSortKey> keys, {required bool multiple}) {
  final seen = <Object>{};
  final unique = [
    for (final k in keys)
      if (seen.add(k.columnId)) k,
  ];
  return .unmodifiable(multiple || unique.isEmpty ? unique : [unique.first]);
}
