/// @docImport 'package:mz_table/src/columns/mz_column.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_width.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_placeholder.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/rows/mz_table_tree.dart';

// ============================================================================
// MzTableDelegate: the rows of MzSliverTable and MzTable, read by index
// ============================================================================
//
// Like SliverChildDelegate for a SliverList: the table asks how many rows
// there are, what each one is (a data row, a group row, a custom row) and
// its identity. Cells are read by row index through the columns
// (MzColumn.text, value, ...), as the row render objects lay out and
// paint; the table keeps no copy of the rows and never reorders them.

/// The classification of a row supplied by an [MzTableDelegate].
///
/// Data rows ([row]) display their cells in the table's columns. Group headers
/// ([MzTableRowKind.group]) open a group at a nesting [level], and group
/// footers ([MzTableRowKind.groupFooter]) close one. Both [custom] and
/// [placeholder] rows span the table width and are built by
/// [MzTableDelegate.buildSpecialRow] (or painted as skeletons when
/// [MzTablePlaceholder] is active).
///
/// Every value is `const`-constructible so [MzTableDelegate.rowKindAt] can
/// return canonical instances without allocating.
@immutable
final class MzTableRowKind {
  const MzTableRowKind._(this._role) : level = 0;

  /// Creates an [MzTableRowKind] representing a group header row at nesting
  /// [level].
  ///
  /// The [level] must be greater than or equal to `0`, where `0` is the
  /// outermost grouping level.
  const MzTableRowKind.group({required this.level})
    : assert(level >= 0, 'level must be >= 0'),
      _role = _MzRowRole.group;

  /// Creates an [MzTableRowKind] representing a group footer row closing a
  /// group at nesting [level].
  ///
  /// The [level] must be greater than or equal to `0`.
  const MzTableRowKind.groupFooter({required this.level})
    : assert(level >= 0, 'level must be >= 0'),
      _role = _MzRowRole.groupFooter;

  /// A standard data row whose cells are rendered in the table's columns.
  static const MzTableRowKind row = MzTableRowKind._(_MzRowRole.row);

  /// A custom full-width row (such as a banner, sub-header, or load-more
  /// control) built by [MzTableDelegate.buildSpecialRow].
  static const MzTableRowKind custom = MzTableRowKind._(_MzRowRole.custom);

  /// A row whose data has not yet loaded, built by
  /// [MzTableDelegate.buildSpecialRow] or painted as skeleton bars when
  /// [MzSliverTable.placeholder] is configured.
  static const MzTableRowKind placeholder = MzTableRowKind._(
    _MzRowRole.placeholder,
  );

  final _MzRowRole _role;

  /// The zero-based nesting level for [MzTableRowKind.group] and
  /// [MzTableRowKind.groupFooter] rows, or `0` for all other kinds.
  final int level;

  /// Whether this kind is [MzTableRowKind.row].
  bool get isRow => _role == _MzRowRole.row;

  /// Whether this kind is an [MzTableRowKind.group] header row.
  bool get isGroup => _role == _MzRowRole.group;

  /// Whether this kind is an [MzTableRowKind.groupFooter] row.
  bool get isGroupFooter => _role == _MzRowRole.groupFooter;

  @override
  bool operator ==(Object other) =>
      other is MzTableRowKind && other._role == _role && other.level == level;

  @override
  int get hashCode => Object.hash(_role, level);

  @override
  String toString() =>
      'MzTableRowKind.${_role.name}'
      '${isGroup || isGroupFooter ? '(level: $level)' : ''}';
}

// Internal discriminant for MzTableRowKind independent of nesting level.
enum _MzRowRole { row, group, groupFooter, custom, placeholder }

/// Signature for a builder that creates a widget for rows whose kind is not
/// [MzTableRowKind.row].
///
/// Returning `null` falls back to the table's built-in appearance for that
/// [MzTableRowKind].
///
/// See also:
///
///  * [MzTableDelegate.buildSpecialRow], the delegate method with this
///    signature.
typedef MzTableSpecialRowBuilder = Widget? Function(
  BuildContext context,
  int index,
  MzTableRowKind kind,
);

/// A delegate that supplies row metadata by index to an [MzTable] or
/// [MzSliverTable], analogous to [SliverChildDelegate].
///
/// A table asks its delegate for [rowCount], each row's [MzTableRowKind] via
/// [rowKindAt], and optional row keys, grouping links, tree metadata, and
/// special rows. Cell values themselves are read by index through each
/// [MzColumn] ([MzColumn.text], [MzColumn.value], [MzColumn.cellBuilder]).
///
/// On every build, the table re-reads visible rows—their keys, kinds, and
/// cells—and updates whatever changed. A delegate that also mixes in
/// [Listenable] (such as [ChangeNotifier]) notifies the table to rebuild
/// automatically. Passing a new delegate also re-scans off-screen row metadata
/// (key lookups, kinds, heights, and [MzColumnWidth.fit] samples) unless the
/// new delegate reports the same [rowCount] and an equal non-null
/// [dataVersion].
///
/// ```dart
/// class OrdersDelegate extends MzTableDelegate {
///   const OrdersDelegate(this.orders);
///
///   final List<Order> orders;
///
///   @override
///   int get rowCount => orders.length;
///
///   @override
///   Object? rowKey(int index) => orders[index].id;
/// }
/// ```
///
/// See also:
///
///  * [MzTableBuilderDelegate], a callback-backed [MzTableDelegate] used by
///    [MzTable.builder].
///  * [MzTableRowKind], which classifies each row in the delegate.
abstract class MzTableDelegate {
  /// Creates an [MzTableDelegate] for const subclasses.
  const MzTableDelegate();

  /// The total number of rows of all kinds supplied by this delegate.
  int get rowCount;

  /// Returns the [MzTableRowKind] of the row at [index].
  ///
  /// Defaults to [MzTableRowKind.row]. Called frequently as rows scroll into
  /// view and should execute in constant time.
  MzTableRowKind rowKindAt(int index) => MzTableRowKind.row;

  /// Returns a stable identity key for the row at [index], or `null` when rows
  /// are identified by index.
  ///
  /// Providing stable keys along with [indexOfRowKey] lets rows preserve
  /// widget state, selection, cursor position, and open edits when rows move.
  Object? rowKey(int index) => null;

  /// Returns the current index of the row whose [rowKey] equals [key], or
  /// `null` if no row matches or the delegate does not maintain a reverse
  /// lookup.
  ///
  /// Analogous to [SliverChildBuilderDelegate.findChildIndexCallback].
  int? indexOfRowKey(Object key) => null;

  /// Returns the delegate index of the immediate enclosing group header row
  /// for the row at [index], or `null` when the row is not inside a group.
  ///
  /// Required when the table displays grouped rows.
  int? groupRowOf(int index) => null;

  /// Returns the delegate index of the group footer row closing the group that
  /// contains the row at [index], or `null` when none exists.
  ///
  /// Queried only when [MzTableGrouping.pinFooters] is `true`.
  int? groupEndOf(int index) => null;

  /// Returns the [MzTableGroup] metadata for a group header or group footer
  /// row at [index], or `null` for other row kinds.
  ///
  /// Required for [MzTableRowKind.group] rows.
  MzTableGroup? groupAt(int index) => null;

  /// Returns the [MzTreeNode] metadata for the row at [index] when displaying
  /// a tree column ([MzTableTree]), or `null` for rows outside the tree.
  MzTreeNode? treeAt(int index) => null;

  /// The number of data rows (excluding group headers, footers, and other
  /// special rows), or `null` if the delegate does not track a separate count.
  ///
  /// Used by status bars and select-all calculations when non-null.
  int? get itemRowCount => null;

  /// Returns whether the data row at [index] participates in table
  /// interactions (selection, gestures, editing, swiping, dragging, and focus).
  ///
  /// Defaults to `true`. Disabled rows receive [WidgetState.disabled] and
  /// skip interactive actions.
  bool isRowEnabled(int index) => true;

  /// Returns the zero-based position of the data row at [index] among data
  /// rows only, for [MzColumn.rowNumber].
  ///
  /// Defaults to returning [index], which is accurate when every row is a data
  /// row. Grouped delegates override this to exclude non-data rows.
  int itemIndexOf(int index) => index;

  /// Returns the row indices to sample when solving an [MzColumnWidth.fit]
  /// column identified by [columnId], or `null` to sample the leading data
  /// rows up to `sampleSize`.
  ///
  /// Also consulted in addition to visible rows when the user triggers
  /// auto-fit from a resize handle double-tap or column menu.
  Iterable<int>? fitRows(Object columnId) => null;

  /// Builds the widget for the row at [index] when [kind] is not
  /// [MzTableRowKind.row], or returns `null` to use the table's default
  /// rendering for [kind].
  Widget? buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => null;

  /// An optional change token compared with `==` alongside [rowCount] to skip
  /// full-list metadata re-scans when a new delegate instance is supplied.
  ///
  /// When `null` (the default), every new delegate instance triggers a full
  /// scan of key positions, row kinds, heights, and [MzColumnWidth.fit]
  /// samples. When non-null, a new delegate with an equal [dataVersion] and
  /// the same [rowCount] skips that scan; therefore, [dataVersion] must change
  /// whenever row order, kinds, or heights change. Visible rows are always
  /// re-read on every build regardless of [dataVersion].
  Object? get dataVersion => null;

  @override
  String toString() => '${describeIdentity(this)}(rowCount: $rowCount)';
}

/// An [MzTableDelegate] that delegates its methods to callbacks, analogous to
/// [SliverChildBuilderDelegate].
///
/// Created automatically by [MzTable.builder] and [MzSliverTable.builder], or
/// instantiated directly when custom row kinds, groups, or special row
/// builders are needed without subclassing [MzTableDelegate].
///
/// ```dart
/// final delegate = MzTableBuilderDelegate(
///   rowCount: orders.length,
///   rowKey: (index) => orders[index].id,
///   rowKindAt: (index) => MzTableRowKind.row,
/// );
/// ```
///
/// See also:
///
///  * [MzTableDelegate], the abstract base class implemented by this delegate.
///  * [MzTable.builder], which constructs an [MzTableBuilderDelegate] from its
///    parameters.
class MzTableBuilderDelegate extends MzTableDelegate {
  /// Creates an [MzTableBuilderDelegate] of [rowCount] rows backed by the
  /// provided callbacks.
  ///
  /// The [rowCount] must be greater than or equal to `0`.
  const MzTableBuilderDelegate({
    required this.rowCount,
    this._rowKey,
    this._indexOfRowKey,
    this._rowKindAt,
    this._groupRowOf,
    this._groupEndOf,
    this._groupAt,
    this._treeAt,
    this._fitRows,
    this._specialRowBuilder,
    this._isRowEnabled,
    this.itemRowCount,
    this._itemIndexOf,
    this.dataVersion,
  }) : assert(rowCount >= 0, 'rowCount must be >= 0');

  @override
  final int rowCount;

  @override
  final int? itemRowCount;

  @override
  final Object? dataVersion;

  final Object? Function(int index)? _rowKey;
  final int? Function(Object key)? _indexOfRowKey;
  final MzTableRowKind Function(int index)? _rowKindAt;
  final int? Function(int index)? _groupRowOf;
  final int? Function(int index)? _groupEndOf;
  final MzTableGroup? Function(int index)? _groupAt;
  final MzTreeNode? Function(int index)? _treeAt;
  final Iterable<int>? Function(Object columnId)? _fitRows;
  final int Function(int index)? _itemIndexOf;

  @override
  int itemIndexOf(int index) => _itemIndexOf?.call(index) ?? index;
  final MzTableSpecialRowBuilder? _specialRowBuilder;
  final bool Function(int index)? _isRowEnabled;

  @override
  bool isRowEnabled(int index) => _isRowEnabled?.call(index) ?? true;

  @override
  MzTableRowKind rowKindAt(int index) =>
      _rowKindAt?.call(index) ?? MzTableRowKind.row;

  @override
  Object? rowKey(int index) => _rowKey?.call(index);

  @override
  int? indexOfRowKey(Object key) => _indexOfRowKey?.call(key);

  @override
  int? groupRowOf(int index) => _groupRowOf?.call(index);

  @override
  int? groupEndOf(int index) => _groupEndOf?.call(index);

  @override
  MzTableGroup? groupAt(int index) => _groupAt?.call(index);

  @override
  MzTreeNode? treeAt(int index) => _treeAt?.call(index);

  @override
  Iterable<int>? fitRows(Object columnId) => _fitRows?.call(columnId);

  @override
  Widget? buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => _specialRowBuilder?.call(context, index, kind);
}
