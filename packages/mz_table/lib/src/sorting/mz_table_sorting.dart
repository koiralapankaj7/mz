import 'package:flutter/foundation.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/rows/mz_row_reordering.dart';

/// The sort a header tap asks for: the column, its new [order] and the
/// whole new list of [keys].
///
/// Like `DataColumn.onSort` (material/data_table.dart), which hands the
/// app the column and the direction, the table asks and sorts nothing:
/// the app sorts its rows and passes the [keys] back.
@immutable
class MzSortChange {
  /// The sort a tap on [columnId] asks for.
  const MzSortChange({
    required this.columnId,
    required this.order,
    required this.keys,
    this.additive = false,
  });

  /// The id of the column whose header was tapped.
  final Object columnId;

  /// The column's new order; null when it is no longer sorted.
  final MzSortOrder? order;

  /// Every sort key after the tap, the first deciding first.
  final List<MzSortKey> keys;

  /// Whether the tap added the column to the sort (Shift held) rather
  /// than sorting by it alone.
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

/// Sorting by header taps for an `MzTable` or `MzSliverTable`
/// (`sorting:`): the header shows [sortKeys], and a tap on a header asks
/// for a new sort through [onSort].
///
/// Follows `DataTable.sortColumnIndex` + `sortAscending` and
/// `DataColumn.onSort` (material/data_table.dart): the app owns the sort
/// keys and sorts its rows; the table shows them and reports taps.
@immutable
class MzTableSorting with Diagnosticable {
  /// Sorting shown from [sortKeys], reported through [onSort].
  const MzTableSorting({
    required this.sortKeys,
    required this.onSort,
    this.multiSort = true,
    this.triState = true,
    this.canSort,
  });

  /// The sort the header shows, the first key deciding first.
  final List<MzSortKey> sortKeys;

  /// Called when a header tap asks for a new sort. Read when the user
  /// acts, not compared.
  final ValueChanged<MzSortChange> onSort;

  /// Whether Shift+tap adds a column to the sort, and the header numbers
  /// the keys.
  final bool multiSort;

  /// Whether a third tap clears a column's sort (ascending, descending,
  /// none); else it flips between the two.
  final bool triState;

  /// Which columns sort; null: every column.
  final bool Function(MzColumn column)? canSort;

  /// The keys the header shows: deduplicated, and one without [multiSort].
  List<MzSortKey> get shownKeys => _normalized(sortKeys, multiple: multiSort);

  /// Whether a header tap on [column] sorts (row-number and row drag handle
  /// columns never do; selection checkbox columns are excluded by the table).
  bool sorts(MzColumn column) =>
      column.id != MzRowReordering.handleColumnId &&
      column.rowNumberStart == null &&
      (canSort?.call(column) ?? true);

  /// The order the header shows for column [id], or null.
  MzSortOrder? orderOf(Object id) =>
      shownKeys.where((k) => k.columnId == id).firstOrNull?.order;

  /// The 1-based place of column [id] among several keys, or null (one key
  /// or none, or not sorted).
  int? indexOf(Object id) {
    final shown = shownKeys;
    if (shown.length < 2) return null;
    final at = shown.indexWhere((key) => key.columnId == id);
    return at < 0 ? null : at + 1;
  }

  /// The change a tap on column [id] asks for (Shift held: [additive]).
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

/// Direction of a sorted column.
enum MzSortOrder {
  /// Smallest first.
  ascending,

  /// Largest first.
  descending,
}

/// One level of a multi-column sort: a column and its order.
@immutable
final class MzSortKey {
  /// Sorts column [columnId] in [order].
  const MzSortKey(this.columnId, [this.order = MzSortOrder.ascending]);

  /// The sorted column.
  final Object columnId;

  /// The column's order.
  final MzSortOrder order;

  /// This key with [order].
  MzSortKey withOrder(MzSortOrder order) => MzSortKey(columnId, order);

  @override
  bool operator ==(Object other) =>
      other is MzSortKey && other.columnId == columnId && other.order == order;

  @override
  int get hashCode => Object.hash(columnId, order);

  @override
  String toString() => 'MzSortKey($columnId, ${order.name})';
}

/// The sort keys a tap on column [id] makes of [keys] (primary first),
/// as `MzTableSorting` reports it.
///
/// Without [additive], [id] becomes the only key: an unsorted column
/// starts ascending, a sorted one cycles ascending, descending, then none
/// (between the two orders without [triState]). With [additive] (and
/// [multiple]) the other keys stay: an unsorted column is appended
/// ascending, a sorted one cycles in place and leaves the keys at the end
/// of its cycle. A repeated column keeps its first key; without
/// [multiple] only the first key counts.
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
