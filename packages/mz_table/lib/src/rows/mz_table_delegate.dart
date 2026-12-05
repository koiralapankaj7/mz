/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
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
// (`MzColumn.text`, `value`, ...), as the row render objects lay out and
// paint; the table keeps no copy of the rows and never reorders them.

/// What a row of an [MzTableDelegate] is.
///
/// A data row ([row]) shows its cells in the table's columns. Group rows
/// ([MzTableRowKind.group]) start a group at a level, like headings in a
/// document: the rows after a group row of level 0 belong to it until the
/// next group row of level 0. [MzTableRowKind.groupFooter] ends a group
/// with a row of its own. [custom] and [placeholder] rows are
/// built by [MzTableDelegate.buildSpecialRow] across the table's width.
///
/// Every value is canonical (const), so a builder can return them without
/// allocating, as `SliverChildDelegate` builders return const widgets.
@immutable
final class MzTableRowKind {
  const MzTableRowKind._(this._role) : level = 0;

  /// A group row of [level] (0 for the outermost groups).
  const MzTableRowKind.group({required this.level})
    : assert(level >= 0, 'level must be >= 0'),
      _role = _MzRowRole.group;

  /// The row that ends the group of [level].
  const MzTableRowKind.groupFooter({required this.level})
    : assert(level >= 0, 'level must be >= 0'),
      _role = _MzRowRole.groupFooter;

  /// A data row: the table shows its cells in the columns.
  static const MzTableRowKind row = MzTableRowKind._(_MzRowRole.row);

  /// A row of the source's own (a banner, a sub-header, a load-more trigger,
  /// a drop zone), built by [MzTableDelegate.buildSpecialRow].
  static const MzTableRowKind custom = MzTableRowKind._(_MzRowRole.custom);

  /// A row whose data has not loaded yet, built by
  /// [MzTableDelegate.buildSpecialRow].
  static const MzTableRowKind placeholder = MzTableRowKind._(
    _MzRowRole.placeholder,
  );

  final _MzRowRole _role;

  /// The group level of a [MzTableRowKind.group] or
  /// [MzTableRowKind.groupFooter] row; 0 for the other kinds.
  final int level;

  /// Whether this is a data row ([row]).
  bool get isRow => _role == _MzRowRole.row;

  /// Whether this is a group row ([MzTableRowKind.group]).
  bool get isGroup => _role == _MzRowRole.group;

  /// Whether this is a group footer row ([MzTableRowKind.groupFooter]).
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

/// What an [MzTableRowKind] is, besides its level.
enum _MzRowRole { row, group, groupFooter, custom, placeholder }

/// Builds the row of a kind other than [MzTableRowKind.row], or null for
/// the table's own look of that kind ([MzTableDelegate.buildSpecialRow]).
typedef MzTableSpecialRowBuilder = Widget? Function(
  BuildContext context,
  int index,
  MzTableRowKind kind,
);

/// The rows of an `MzSliverTable` or `MzTable`, read by index: Flutter's
/// `SliverChildDelegate` for a `SliverList`, with no row type.
///
/// [rowCount] rows, each of a kind ([rowKindAt]). A data row shows its
/// cells in the table's columns, which read the app's data by row index
/// (`MzColumn.text`, `MzColumn.value`, ...) as the rows lay out and paint.
/// A row keeps its state when it moves if [rowKey] gives it an identity
/// and [indexOfRowKey] finds it again (`findChildIndexCallback`).
///
/// [MzTableBuilderDelegate] answers from callbacks; a live source
/// implements this class.
///
/// **How the table follows the rows.** Every build of the table reads the
/// rows it shows again, as `ListView.builder` builds its visible children
/// on every build: their keys, kinds and cells, painted and widget cells
/// alike, and shows what differs (contract A5). Nothing the delegate says
/// can make the table skip that. A [Listenable] delegate that notifies (as
/// a `DataTableSource` notifies its `PaginatedDataTable`) builds the table
/// for the app, which then reads the rows it shows. A new delegate also
/// starts the pass over the whole list that the rows off screen need
/// (their places by key, kinds and heights), unless it has the same
/// [rowCount] and [dataVersion] as the one before.
abstract class MzTableDelegate {
  /// Abstract const constructor, so subclasses can be const.
  const MzTableDelegate();

  /// The number of rows, of every kind.
  int get rowCount;

  /// The kind of row [index]. Read as rows show, so it must be cheap.
  MzTableRowKind rowKindAt(int index) => MzTableRowKind.row;

  /// The identity of row [index] (its data's key), or null when rows are
  /// identified by index.
  Object? rowKey(int index) => null;

  /// The index of the row whose [rowKey] is [key], or null when no row has
  /// it or the delegate cannot say: Flutter's
  /// `SliverChildBuilderDelegate.findChildIndexCallback`.
  int? indexOfRowKey(Object key) => null;

  /// The group row the row at [index] belongs to, or null when there are no
  /// groups. Required when groups exist.
  int? groupRowOf(int index) => null;

  /// The footer row that ends the group of the row at [index], or null. Only
  /// read with pinned group footers (`MzTableGrouping.pinFooters`).
  int? groupEndOf(int index) => null;

  /// The group of the group or group footer row at [index]
  /// (its key, value, count, aggregates, whether it is collapsed); null
  /// for other rows. Required for group rows.
  MzTableGroup? groupAt(int index) => null;

  /// The place in a tree of the row at [index] (`MzTableTree`); null for a
  /// row outside the tree.
  MzTreeNode? treeAt(int index) => null;

  /// The number of data rows, for the status bar; null when the delegate
  /// does not count them.
  int? get itemRowCount => null;

  /// The place of the data row at [index] among the data rows (from 0),
  /// for its `MzColumn.rowNumber`: group, footer and other rows the
  /// delegate puts between data rows are not counted. Asked only for the
  /// data rows the table shows (and copies or measures), so a grouped
  /// delegate answers it from its own layout of the rows. The default,
  /// [index], is right for a delegate whose rows are all data rows.
  int itemIndexOf(int index) => index;

  /// The rows a `MzColumnWidth.fit` column [columnId] measures (null: its
  /// first `MzColumnWidth.fit(sampleSize:)` data rows), and those a fit by
  /// the user (a double tap on a resize handle, the column menu's
  /// auto-fit) measures besides the rows on screen: the app's sample of
  /// the rows off screen, as the table never measures every row.
  Iterable<int>? fitRows(Object columnId) => null;

  /// Builds row [index] of a [kind] other than [MzTableRowKind.row]; null
  /// for the table's own look of that kind.
  Widget? buildSpecialRow(
    BuildContext context,
    int index,
    MzTableRowKind kind,
  ) => null;

  /// An optional token that spares the pass over the whole list (the
  /// places of the rows the table follows by key, their kinds and
  /// heights): a new delegate with the same [rowCount] and an equal
  /// version (`==`) skips it, so the version must move whenever the
  /// order, kinds or heights of the rows change. Null (the default): every
  /// new delegate starts the pass, as `SliverChildBuilderDelegate
  /// .shouldRebuild` is true, so the table is correct without one. Never
  /// needed for what the rows on screen show: every build reads them
  /// again. The same pass samples the fit columns again
  /// (`MzColumnWidth.fit`): an off-screen row counts toward a fit width
  /// once it is sampled or scrolls on screen.
  Object? get dataVersion => null;

  @override
  String toString() => '${describeIdentity(this)}(rowCount: $rowCount)';
}

/// An [MzTableDelegate] whose rows are answered by callbacks, as
/// `SliverChildBuilderDelegate` builds its children: `MzTable.builder`
/// makes one.
class MzTableBuilderDelegate extends MzTableDelegate {
  /// A delegate of [rowCount] rows.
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
