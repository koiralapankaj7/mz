/// @docImport 'package:mz_table/src/columns/mz_column.dart';
/// @docImport 'package:mz_table/src/columns/mz_column_width.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_style.dart';
/// @docImport 'package:mz_table/src/rows/mz_table_placeholder.dart';
/// @docImport 'package:mz_table/src/selection/mz_table_selection.dart';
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
  static const MzTableRowKind row = MzTableRowKind._(.row);

  /// A custom full-width row (such as a banner, sub-header, or load-more
  /// control) built by [MzTableDelegate.buildSpecialRow].
  static const MzTableRowKind custom = MzTableRowKind._(.custom);

  /// A row whose data has not yet loaded, built by
  /// [MzTableDelegate.buildSpecialRow] or painted as skeleton bars when
  /// [MzSliverTable.placeholder] is configured.
  static const MzTableRowKind placeholder = MzTableRowKind._(.placeholder);

  final _MzRowRole _role;

  /// The zero-based nesting level for [MzTableRowKind.group] and
  /// [MzTableRowKind.groupFooter] rows, or `0` for all other kinds.
  final int level;

  /// Whether this kind is [MzTableRowKind.row].
  bool get isRow => _role == .row;

  /// Whether this kind is an [MzTableRowKind.group] header row.
  bool get isGroup => _role == .group;

  /// Whether this kind is an [MzTableRowKind.groupFooter] row.
  bool get isGroupFooter => _role == .groupFooter;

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

/// The first index in [from] to [to] where [test] is false, which must be true
/// before it and false from it on.
@internal
int mzSearch(int from, int to, bool Function(int at) test) {
  var (lo, hi) = (from, to);
  while (lo < hi) {
    final mid = (lo + hi) >>> 1;
    test(mid) ? lo = mid + 1 : hi = mid;
  }
  return lo;
}

/// Adds [count] rows of one [kind] to the [MzTableRowRuns] being built, data
/// rows by default.
///
/// Rows are in the last group that is still open. Rows of a group that come
/// after the groups nested in it name their [level], one more than the level of
/// their group; 0 is outside every group.
typedef MzTableRowRunAdder = void Function(
  int count, {
  MzTableRowKind kind,
  int? level,
});

/// The kinds of the rows of an [MzTableDelegate] as runs: how many rows in a
/// row are of one kind, and which group they are in.
///
/// A data layer that knows its groups gives them here
/// ([MzTableDelegate.rowRuns]) instead of being asked for each row: expanding a
/// group of a million rows then costs the groups, not the rows. The kind and
/// the group row of a row follow from the runs ([kindAt], [groupRowOf]).
///
/// ```dart
/// final runs = MzTableRowRuns.build((add) {
///   for (final group in groups) {
///     add(1, kind: const MzTableRowKind.group(level: 0));
///     if (!group.collapsed) add(group.rows.length);
///   }
/// });
/// ```
///
/// Immutable: build it as the data changes and keep it with the data, not in
/// `build`.
class MzTableRowRuns {
  /// Creates the [MzTableRowRuns] that [build] adds in row order.
  ///
  /// A group row and a group footer are a run of one row each.
  MzTableRowRuns.build(void Function(MzTableRowRunAdder add) build) {
    // The run of the innermost open group.
    var open = -1;
    void close(int level) {
      while (open >= 0 && _kinds[open].level >= level) {
        open = _groups[open];
      }
    }

    build((count, {kind = MzTableRowKind.row, level}) {
      final footer = kind.isGroupFooter;
      final single = footer || kind.isGroup;
      assert(single ? count == 1 : count >= 0, 'a group row is one row');
      final at = single ? kind.level + (footer ? 1 : 0) : level;
      if (at != null) close(at);
      final (run, end) = (_kinds.length, _starts[_kinds.length] + count);
      final beside = !single && run > 0 && _groups[run - 1] == open;
      if (beside && _kinds[run - 1] == kind) {
        _starts[run] = end;
        return;
      }
      _groups.add(open);
      if (footer) close(kind.level);
      if (kind.isGroup) open = run;
      _kinds.add(kind);
      _starts.add(end);
    });
  }

  /// The rows of [delegate] as its [MzTableDelegate.rowKindAt] and
  /// [MzTableDelegate.groupRowOf] tell them, each read once.
  @internal
  MzTableRowRuns.of(MzTableDelegate delegate)
    : this.build((add) {
        int? around;
        var (level, count) = (0, 0);
        MzTableRowKind? run;
        for (var i = 0; i < delegate.rowCount; i++) {
          final kind = delegate.rowKindAt(i);
          final single = kind.isGroup || kind.isGroupFooter;
          final group = kind.isGroup ? around : delegate.groupRowOf(i);
          if (!single && group == around && identical(kind, run)) {
            count++;
            continue;
          }
          if (count > 0) add(count, kind: run!, level: level);
          if (group != around) {
            around = group;
            level = group == null ? 0 : delegate.rowKindAt(group).level + 1;
          }
          if (single) add(1, kind: kind, level: level);
          (count, run) = (single ? 0 : 1, kind);
        }
        if (count > 0) add(count, kind: run!, level: level);
      });

  // Of each run its kind, the run of the group row around it, or -1, and its
  // first row, with the row after the last run at the end.
  final _kinds = <MzTableRowKind>[];
  final _groups = <int>[];
  final _starts = <int>[0];

  /// The number of rows.
  int get rowCount => _starts.last;

  /// The kind of the row at [index].
  MzTableRowKind kindAt(int index) => _kinds[_runOf(index)];

  /// The group row of the group the row at [index] is in, or `null` outside
  /// every group: for a group row the group around it, for a group footer the
  /// group it closes.
  int? groupRowOf(int index) {
    final group = _groups[_runOf(index)];
    return group < 0 ? null : _starts[group];
  }

  /// Calls [visit] with each run in row order: its first row, its rows, their
  /// kind and the level they are at, one more than that of the group around
  /// them, 0 outside every group.
  void forEach(
    void Function(int start, int count, MzTableRowKind kind, int level) visit,
  ) {
    for (var k = 0; k < _kinds.length; k++) {
      final group = _groups[k];
      final level = group < 0 ? 0 : _kinds[group].level + 1;
      visit(_starts[k], _starts[k + 1] - _starts[k], _kinds[k], level);
    }
  }

  /// The run that holds the row at [index]: its first row, the row after its
  /// last and the kind of them all.
  @internal
  ({int first, int end, MzTableRowKind kind}) runAt(int index) {
    final k = _runOf(index);
    return (first: _starts[k], end: _starts[k + 1], kind: _kinds[k]);
  }

  // The last run that starts at or before [index], which skips empty ones.
  int _runOf(int index) {
    RangeError.checkValidIndex(index, this, 'index', rowCount);
    return mzSearch(0, _starts.length, (k) => _starts[k] <= index) - 1;
  }
}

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
  /// Defaults to that of [rowRuns], else [MzTableRowKind.row]. Called
  /// frequently as rows scroll into view and should execute in constant time. A
  /// grouped table without [rowRuns] also calls it for every row when the rows
  /// are new.
  MzTableRowKind rowKindAt(int index) =>
      rowRuns?.kindAt(index) ?? MzTableRowKind.row;

  /// The kinds and groups of the rows as runs, or `null` when they are only
  /// known row by row ([rowKindAt], [groupRowOf]).
  ///
  /// Defaults to `null`. When given, [rowKindAt] and [groupRowOf] follow from
  /// the runs: leave them as they are. New rows then cost a grouped table its
  /// groups instead of a call per row, about 20 ms for a million rows in
  /// release Chrome on a laptop. Its [MzTableRowRuns.rowCount] must be
  /// [rowCount]; other runs than the last delegate's are new rows, so keep the
  /// object with the data.
  MzTableRowRuns? get rowRuns => null;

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
  /// Defaults to that of [rowRuns]; without them, required when the table
  /// displays grouped rows.
  /// A row it returns `null` for is in no group, so the group rows above it
  /// neither pin nor decorate it.
  int? groupRowOf(int index) => rowRuns?.groupRowOf(index);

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

  /// Returns the keys ([rowKey]) of the enabled data rows that the closed
  /// groups and tree branches among the rows from [start] up to [end] hide, in
  /// any order.
  ///
  /// The box of a closed group ([MzTableGroup.collapsed]) and a "select all"
  /// ([MzSelectAllScope.loaded]) then speak for these rows too: the table names
  /// their keys in the [MzRowSelectionChange], and the header checkbox counts
  /// them. Rows a filter hides are not among them. Defaults to none, so only
  /// the rows shown are selected.
  ///
  /// Leave out the rows that [isRowEnabled] would refuse if they were shown:
  /// the table cannot ask about a row without an index, and neither can its
  /// style ([MzRowStyle.enabled]). Read when the user selects, and once per
  /// change of the rows or the selection where the header shows a checkbox.
  ///
  /// ```dart
  /// @override
  /// Iterable<Object> hiddenRowKeys(int start, int end) => [
  ///   for (var i = start; i < end; i++)
  ///     if (groupAt(i) case final group? when group.collapsed)
  ///       for (final order in ordersOf(group)) order.id,
  /// ];
  /// ```
  Iterable<Object> hiddenRowKeys(int start, int end) => const [];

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
  /// samples, and of the rows the header select-all checkbox speaks for. When
  /// non-null, a new delegate with an equal [dataVersion] and the same
  /// [rowCount] skips that scan; therefore, [dataVersion] must change whenever
  /// row order, kinds, heights, [isRowEnabled] or [hiddenRowKeys] change (for
  /// the last two, another `MzTableSelection.selected` object does too).
  /// Visible rows are always re-read on every build regardless of
  /// [dataVersion].
  ///
  /// The scan asks an `itemExtentBuilder` and, without [rowRuns], [rowKindAt]
  /// and [groupRowOf] of a grouped table for every row. Leave closures out of
  /// the version: one made in `build` is another on every build.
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
  /// The [rowCount] must be greater than or equal to `0`. [rowRuns] stand in
  /// for [rowKindAt] and [groupRowOf], which must then be `null`.
  const MzTableBuilderDelegate({
    required this.rowCount,
    this._rowKey,
    this._indexOfRowKey,
    this._rowKindAt,
    this._groupRowOf,
    this.rowRuns,
    this._groupAt,
    this._treeAt,
    this._fitRows,
    this._specialRowBuilder,
    this._isRowEnabled,
    this._hiddenRowKeys,
    this.itemRowCount,
    this._itemIndexOf,
    this.dataVersion,
  }) : assert(rowCount >= 0, 'rowCount must be >= 0'),
       assert(
         rowRuns == null || (_rowKindAt == null && _groupRowOf == null),
         'rowKindAt and groupRowOf follow from rowRuns: leave them out',
       );

  @override
  final int rowCount;

  @override
  final MzTableRowRuns? rowRuns;

  @override
  final int? itemRowCount;

  @override
  final Object? dataVersion;

  final Object? Function(int index)? _rowKey;
  final int? Function(Object key)? _indexOfRowKey;
  final MzTableRowKind Function(int index)? _rowKindAt;
  final int? Function(int index)? _groupRowOf;
  final MzTableGroup? Function(int index)? _groupAt;
  final MzTreeNode? Function(int index)? _treeAt;
  final Iterable<int>? Function(Object columnId)? _fitRows;
  final int Function(int index)? _itemIndexOf;

  @override
  int itemIndexOf(int index) => _itemIndexOf?.call(index) ?? index;
  final MzTableSpecialRowBuilder? _specialRowBuilder;
  final bool Function(int index)? _isRowEnabled;

  final Iterable<Object> Function(int start, int end)? _hiddenRowKeys;

  @override
  bool isRowEnabled(int index) => _isRowEnabled?.call(index) ?? true;

  @override
  Iterable<Object> hiddenRowKeys(int start, int end) =>
      _hiddenRowKeys?.call(start, end) ?? super.hiddenRowKeys(start, end);

  @override
  MzTableRowKind rowKindAt(int index) =>
      _rowKindAt?.call(index) ?? super.rowKindAt(index);

  @override
  Object? rowKey(int index) => _rowKey?.call(index);

  @override
  int? indexOfRowKey(Object key) => _indexOfRowKey?.call(key);

  @override
  int? groupRowOf(int index) =>
      _groupRowOf?.call(index) ?? super.groupRowOf(index);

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
