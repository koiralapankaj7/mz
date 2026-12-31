/// @docImport 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
/// @docImport 'package:mz_table/src/table/mz_sliver_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/selection/mz_selection_resolution.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';

// The highlighted cells of a table are screen state, as the selection of a
// text field is: rectangles between an anchor and an extent cell, each a row
// index and a column id, and a whole column one from the first row to the
// last. The table that shows them keeps the keys of the rows they end on, so
// that a range names the same cells when the rows and columns move; the app
// ends it through the controller, the user by selecting something else.

/// An immutable rectangular range of cells spanning from an anchor cell
/// ([anchorRow], [anchorColumn]) to a focus endpoint ([focusRow],
/// [focusColumn]).
///
/// Mirrors [TextSelection]'s base and extent model: extending a range with
/// Shift+arrow or a drag updates [focusRow] and [focusColumn] while keeping
/// the anchor fixed. Stored coordinates are unclamped; the table clamps them
/// against the active row count and visible columns whenever it paints,
/// copies, or reports ranges via [clampTo] and [rectIn].
///
/// ```dart
/// const range = MzCellRange(0, 'name', 4, 'total');
/// final extended = range.withFocus(6, 'status');
/// final clamped = extended.clampTo(5);
/// ```
///
/// See also:
///
///  * [MzCellRangeController], which holds the ranges of a table.
///  * [MzTableSelection.cells], which enables cell range selection on a table.
@immutable
class MzCellRange {
  /// Creates an [MzCellRange] from ([anchorRow], [anchorColumn]) to
  /// ([focusRow], [focusColumn]).
  const MzCellRange(
    this.anchorRow,
    this.anchorColumn,
    this.focusRow,
    this.focusColumn,
  );

  /// Creates an [MzCellRange] covering the single cell at [row] in [column].
  const MzCellRange.cell(int row, Object column)
    : this(row, column, row, column);

  /// Creates an [MzCellRange] covering the whole of [column], whatever rows
  /// the table has.
  const MzCellRange.column(Object column) : this(0, column, lastRow, column);

  /// Sentinel row index (`9007199254740991`, `2^53 - 1`) representing the end
  /// of any table for select-all ranges.
  ///
  /// Clamped to `rowCount - 1` by [clampTo] whenever the table reads the
  /// range.
  static const int lastRow = 9007199254740991;

  /// The delegate row index where the range started.
  final int anchorRow;

  /// The column identifier where the range started.
  final Object anchorColumn;

  /// The delegate row index to which the range currently extends.
  final int focusRow;

  /// The column identifier to which the range currently extends.
  final Object focusColumn;

  /// The ordered `(firstRow, lastRow)` pair spanning [anchorRow] and
  /// [focusRow], inclusive.
  (int, int) get rows =>
      anchorRow <= focusRow ? (anchorRow, focusRow) : (focusRow, anchorRow);

  /// Whether the range covers whole columns: from row `0` to [lastRow], as
  /// [MzCellRange.column] and a select-all range do.
  bool get isColumn => rows == (0, lastRow);

  /// Returns a new [MzCellRange] keeping this range's anchor and moving its
  /// focus endpoint to [row] in [column].
  MzCellRange withFocus(int row, Object column) =>
      MzCellRange(anchorRow, anchorColumn, row, column);

  /// Returns this range clamped to `[0, rowCount - 1]`, or `null` when none of
  /// its rows is among them.
  ///
  /// Returns `this` unchanged when both [anchorRow] and [focusRow] are already
  /// within bounds.
  MzCellRange? clampTo(int rowCount) {
    final last = rowCount - 1;
    final (top, bottom) = rows;
    if (last < 0 || bottom < 0 || top > last) return null;
    if (top >= 0 && bottom <= last) return this;
    return MzCellRange(
      anchorRow.clamp(0, last),
      anchorColumn,
      focusRow.clamp(0, last),
      focusColumn,
    );
  }

  /// Resolves this range's row bounds and visible column indices within
  /// [leaves], returning `(firstRow, lastRow, firstColumn, lastColumn)` or
  /// `null` if no visible column falls inside the range.
  ///
  /// When [all] is provided (all leaf columns including hidden ones), an
  /// endpoint on a hidden column resolves to its position between neighboring
  /// visible columns. Defaults to [leaves] when [all] is `null`. Neighboring is
  /// what the pins make of it, or [solution] where it is given: a pin budget
  /// may release a pinned column into the body.
  (int, int, int, int)? rectIn(
    List<MzColumn> leaves, [
    List<MzColumn>? all,
    MzColumnSolution? solution,
  ]) {
    final a = mzColumnPlaceOf(anchorColumn, leaves, all ?? leaves, solution);
    final b = mzColumnPlaceOf(focusColumn, leaves, all ?? leaves, solution);
    if (a == null || b == null) return null;
    final first = math.min(a.$2, b.$2);
    final last = math.max(a.$1, b.$1);
    if (first > last) return null;
    final (r0, r1) = rows;
    return (r0, r1, first, last);
  }

  @override
  bool operator ==(Object other) =>
      other is MzCellRange &&
      other.anchorRow == anchorRow &&
      other.anchorColumn == anchorColumn &&
      other.focusRow == focusRow &&
      other.focusColumn == focusColumn;

  @override
  int get hashCode =>
      Object.hash(anchorRow, anchorColumn, focusRow, focusColumn);

  @override
  String toString() =>
      'MzCellRange($anchorRow/$anchorColumn → $focusRow/$focusColumn)';
}

/// A [ChangeNotifier] holding the selected cells of an [MzTable] or
/// [MzSliverTable] as one list of [MzCellRange]s, the last one active.
///
/// Every way to select cells ends in [ranges]: a pressed cell is a range of
/// one cell ([MzCellRange.cell]), a selected column a range over all rows
/// ([MzCellRange.column]), select all one over all columns. What the table
/// highlights, copies, cuts, clears and fills is read from this list alone.
///
/// While a table shows the ranges they follow its rows and columns, so that
/// they never come to hold a cell nobody selected. A range moves with its two
/// end rows while the same rows lie between them, in the same order; else the
/// active range is left with its anchor cell and any other goes. A range whose
/// columns were moved apart becomes one range per run of them, a hidden column
/// ([MzColumn.hidden]) keeps its place in it, and one the table no longer has
/// leaves it. Listeners hear of it, [MzTableSelection.onRangeChanged] does not:
/// like a change made here, it is no input of the user. Rows without keys are
/// their positions.
///
/// Callers that instantiate an [MzCellRangeController] directly are
/// responsible for calling [dispose] when finished. When accessed through
/// [MzTableController.range], [MzTableController.dispose] disposes it.
///
/// ```dart
/// final controller = MzCellRangeController();
/// controller
///   ..startRange(0, 'name')
///   ..extendRange(3, 'total')
///   ..setRanges(const [
///     MzCellRange.column('status'),
///     MzCellRange(0, 'name', 3, 'total'),
///   ]);
/// controller.dispose();
/// ```
///
/// See also:
///
///  * [MzCellRange], which represents a single rectangular cell range.
///  * [MzTableController.range], which exposes this controller on a table
///    controller.
///  * [MzTableSelection.cells], which enables cell range selection.
class MzCellRangeController extends ChangeNotifier {
  /// Creates an empty [MzCellRangeController].
  MzCellRangeController();

  List<MzCellRange> _ranges = const [];

  // The rows of each range, taken when the user makes it; null for one made in
  // code until the table's next build ([take]), as code may name rows the table
  // gets with it.
  List<_HeldRows?> _rows = const [];

  /// The table the rows of [ranges] are of, once they are taken from it and
  /// while it is attached: only that one knows where they are.
  @internal
  MzTableViewClient? of;

  bool _isCut = false;

  /// An unmodifiable list of the selected ranges, ordered oldest first,
  /// without clamping.
  ///
  /// A range whose row is gone from the table has rows below `0` and shows
  /// nothing until the row is back.
  List<MzCellRange> get ranges => _ranges;

  /// The active [MzCellRange], the last of [ranges], or `null` when there is
  /// none.
  MzCellRange? get range => _ranges.lastOrNull;

  /// Whether nothing is selected.
  bool get isEmpty => _ranges.isEmpty;

  /// Whether at least one range is selected.
  bool get hasSelection => !isEmpty;

  /// Returns the number of cells [ranges] cover in a table of [rowCount] rows
  /// and visible [columnOrder], each cell counted once.
  ///
  /// Ranges are clamped to `[0, rowCount - 1]` via [MzCellRange.clampTo] and
  /// span the columns between their anchor and focus in [columnOrder], so that
  /// has to be the order the table shows them in; ranges referencing columns
  /// outside [columnOrder] are ignored. The cells a command takes, without
  /// disabled rows and columns, are [MzTableController.selectedCells].
  int cellCount({required int rowCount, required List<Object> columnOrder}) {
    final places = <Object, int>{};
    for (final id in columnOrder) {
      places.putIfAbsent(id, () => places.length);
    }
    final rowsOf = <int, List<(int, int)>>{};
    for (final range in _ranges) {
      final a = places[range.anchorColumn];
      final b = places[range.focusColumn];
      final rows = range.clampTo(rowCount)?.rows;
      if (a == null || b == null || rows == null) continue;
      for (var c = math.min(a, b); c <= math.max(a, b); c++) {
        (rowsOf[c] ??= []).add(rows);
      }
    }
    var total = 0;
    for (final runs in rowsOf.values) {
      var next = 0;
      for (final (first, last) in runs..sort((a, b) => a.$1 - b.$1)) {
        total += math.max(0, last + 1 - math.max(first, next));
        next = math.max(next, last + 1);
      }
    }
    return total;
  }

  /// Starts a single-cell range at [row] in [column].
  ///
  /// When [add] is `true`, appends the new range alongside existing [ranges];
  /// otherwise replaces all existing [ranges].
  void startRange(int row, Object column, {bool add = false}) =>
      setRanges([if (add) ..._ranges, MzCellRange.cell(row, column)]);

  /// Extends the active [range] to [row] in [column], or starts a new
  /// single-cell range there if [ranges] is empty.
  void extendRange(int row, Object column) => setRanges(
    _ranges.isEmpty
        ? [MzCellRange.cell(row, column)]
        : [..._ranges.take(_ranges.length - 1), range!.withFocus(row, column)],
  );

  /// Replaces all stored [ranges] with [range] as the sole active range.
  void setRange(MzCellRange range) => setRanges([range]);

  /// Replaces all stored [ranges] with [ranges], the last one active.
  void setRanges(Iterable<MzCellRange> ranges) => put([...ranges]);

  /// Removes [range] from [ranges], returning whether it was one of them.
  bool remove(MzCellRange range) {
    if (!_ranges.contains(range)) return false;
    setRanges(_ranges.where((r) => r != range));
    return true;
  }

  /// Clears all selected [ranges].
  void clear() => setRanges(const []);

  /// Makes [next] the ranges, notifying once when they differ.
  ///
  /// A change the user makes names the table it is made [on], and says whether
  /// it took cells out ([cut]). Where the last range is a cell selected anew it
  /// names the row it is [at], as the table may have given its place to another
  /// row than the one the ranges had there.
  @internal
  void put(
    List<MzCellRange> next, {
    MzTableViewClient? on,
    bool cut = false,
    MzScreenPointer? at,
  }) {
    _isCut = cut;
    final isSame = listEquals(next, _ranges);
    // On a table the user selects rows of that table, also where the ranges
    // were on those of another one.
    final held = {
      if (on == null || on == of)
        for (final (i, range) in _ranges.indexed) range: ?_rows[i],
    };
    of = on ?? (next.any(held.containsKey) ? of : null);
    final known = {
      for (final MapEntry(key: range, value: rows) in held.entries)
        for (final end in {rows.anchor, rows.focus})
          if (range.anchorRow >= 0 && end.rowKey != null) end.row: end,
    };
    final active = switch (_ranges.lastOrNull) {
      final range? when range.anchorRow >= 0 => (range, held[range]?.between),
      _ => null,
    };
    _ranges = List.unmodifiable(next);
    _rows = [
      for (final range in next)
        if (at != null && identical(range, next.last))
          (anchor: at, focus: at, between: const [])
        else
          held[range] ??
              (on == null ? null : _rowsOf(range, on, known, active)),
    ];
    if (!isSame) _tell();
  }

  /// Whether the ranges are where their rows are in [rows], which may tell of a
  /// new order before the table builds with it.
  @internal
  bool isAt(MzTableDelegate rows) => _rows.nonNulls
      .expand((held) => [held.anchor, held.focus])
      .every((end) => end.rowKey == null || end.rowIn(rows) == end.row);

  /// Goes on with the keys that [newKeyOf] gives for those of the rows.
  @internal
  void rekey(MzRowKeyChange newKeyOf) => _rows = [
    for (final held in _rows)
      if (held == null)
        null
      else
        (
          anchor: held.anchor.rekeyed(newKeyOf),
          focus: held.focus.rekeyed(newKeyOf),
          between: [...held.between.map(newKeyOf)],
        ),
  ];

  /// Whether the last change took cells out of the ranges: none of them is the
  /// one a drag or Shift goes on with.
  @internal
  bool get isCut => _isCut;

  /// Takes the rows of ranges made in code from those of [table].
  @internal
  void take(MzTableViewClient table) {
    if (!_rows.contains(null) || (of ?? table) != table) return;
    of = table;
    _rows = [
      for (final (i, range) in _ranges.indexed)
        _rows[i] ?? _rowsOf(range, table),
    ];
  }

  // The rows of [range] in [table], read but for the ends that are [known] and
  // the rows of the range that was [active], from its first on, which a drag or
  // Shift changes by a few and new data mostly not at all: none for a range of
  // places.
  static _HeldRows _rowsOf(
    MzCellRange range,
    MzTableViewClient table, [
    Map<int, MzScreenPointer> known = const {},
    (MzCellRange, List<Object?>?)? active,
  ]) {
    final rows = table.delegate;
    final (first, last) = range.rows;
    final places = _isPlaces(range, rows);
    MzScreenPointer at(int row) => places
        ? MzScreenPointer(row: row)
        : known[row] ?? MzScreenPointer.at(rows, row);
    final (top, keys) = (active?.$1.rows.$1 ?? 0, active?.$2 ?? const []);
    return (
      anchor: at(range.anchorRow),
      focus: at(range.focusRow),
      between: !places && top == first && keys.length == last - first - 1
          ? keys
          : [
              if (!places)
                for (var row = first + 1; row < last; row++)
                  if (row > top && row <= top + keys.length)
                    keys[row - top - 1]
                  else
                    rows.rowKey(row),
            ],
    );
  }

  // Whether [range] is over places of [rows], whatever is there: a whole
  // column, and a range the rows do not reach the end of.
  static bool _isPlaces(MzCellRange range, MzTableDelegate rows) =>
      range.isColumn || range.rows.$1 < 0 || range.rows.$2 >= rows.rowCount;

  /// Makes the ranges made on [table] follow their rows to where they are in
  /// it, when [rows] changed, and their columns to the order it shows them in
  /// now from the one at [width] (null before the first layout) in the plan
  /// [was], its own if it has no new one. The [cursor] goes from the end of an
  /// active range that came apart to the anchor cell it is left with, once that
  /// is there. Returns whether a range changed, or may hold other columns: with
  /// others shown than those of [was], or at the first order.
  ///
  /// The table's, as it builds and as it lays out its columns for another
  /// width, which may release a pinned one into the body: the listeners hear of
  /// it from [tellFollowed].
  /// The ranges of another table on the same controller are left to that one.
  @internal
  bool follow(
    MzTableViewClient table,
    MzCellCursor cursor, {
    required bool rows,
    required double? width,
    MzColumnPlan? was,
  }) {
    if (_ranges.isEmpty || (of ?? table) != table) return false;
    Set<Object> shown(MzColumnPlan plan) => {for (final c in plan.leaves) c.id};
    final from = width == null
        ? null
        : (was ?? table.activeColumnPlan!).columnOrderAt(width);
    final to = table.columnOrder;
    final moved = from != null && to != null && !listEquals(from, to);
    final delegate = table.delegate;
    final now = Map.fromEntries([
      if (rows)
        ...mzRowsOfKeys(delegate, [
          for (final held in _rows.nonNulls)
            for (final end in {held.anchor, held.focus})
              if (end.rowKey case final key?) (key, end.row),
        ]),
    ]);
    final next = <(MzCellRange, _HeldRows?)>[];
    for (final (i, range) in _ranges.indexed) {
      final held = _rows[i];
      var (at, holds) = (range, held);
      if (rows && held == null) {
        of = table;
        holds = _rowsOf(range, table);
      } else if (rows && held != null) {
        int? rowOf(MzScreenPointer end) => end.rowKey == null
            ? end.row
            : end.kindAt(delegate, now[end.rowKey]);
        final row = rowOf(held.anchor);
        if (row != null) of = table;
        final whole = _movedTo(row, rowOf(held.focus), range, held, table);
        // The active range keeps its anchor's cell, gone or not: with no range
        // at all a command would take the ticked rows.
        if (whole == null && i < _ranges.length - 1) continue;
        at = whole?.$1 ?? MzCellRange.cell(row ?? -1, range.anchorColumn);
        holds = row == null ? held : whole?.$2 ?? _rowsOf(at, table);
        final (end, on) = (held.focus, cursor.value);
        if ((whole == null || range.anchorRow < 0 && at.anchorRow >= 0) &&
            row != null &&
            on != null &&
            !on.active &&
            (cursor.standsFor ?? on.rowKey ?? on.row) ==
                (end.rowKey ?? end.row)) {
          cursor.correct(
            row,
            rowKey: delegate.rowKey(row),
            column: range.anchorColumn,
          );
        }
      }
      for (final part in moved ? _runsOf(at, from, to) : [at]) {
        next.add((part, holds));
      }
    }
    _rows = [for (final (_, held) in next) held];
    final ranges = [for (final (range, _) in next) range];
    final reshown = was == null
        ? from == null && to != null
        : !setEquals(shown(was), shown(table.activeColumnPlan!));
    if (listEquals(ranges, _ranges) && !reshown) return false;
    _ranges = List.unmodifiable(ranges);
    return _untold = true;
  }

  bool _untold = false;

  /// Tells the listeners of ranges that followed their rows or columns.
  @internal
  void tellFollowed() {
    if (_untold) _tell();
  }

  void _tell() {
    _untold = false;
    notifyListeners();
  }

  // [range] from [row] to [end], where its two end rows are in [table] now,
  // with the rows it has there; null when those between are not the rows it
  // [held], in any order. A row without a key (one still to load) is its
  // place, whatever is there, and so are those a range of places has none of.
  static (MzCellRange, _HeldRows)? _movedTo(
    int? row,
    int? end,
    MzCellRange range,
    _HeldRows held,
    MzTableViewClient table,
  ) {
    final length = range.focusRow - range.anchorRow;
    if (row == null || end == null || end - row != length) return null;
    final at = MzCellRange(row, range.anchorColumn, end, range.focusColumn);
    final (rows, first) = (table.delegate, at.rows.$1);
    // The keys there now: a list of their own only once one is another.
    var between = _isPlaces(at, rows) ? const <Object?>[] : held.between;
    final (gone, came) = (<Object>{}, <Object>{});
    for (var i = 0; i < between.length; i++) {
      final (was, now) = (held.between[i], rows.rowKey(first + i + 1));
      if (was == now) continue;
      if (identical(between, held.between)) between = [...between];
      between[i] = now;
      if (was == null || now == null) continue;
      gone.add(was);
      came.add(now);
    }
    if (!setEquals(gone, came)) return null;
    return (at, _rowsOf(at, table, const {}, (at, between)));
  }

  // [range] as ranges of the same columns once their order is [to]: one per
  // run of them, the one its focus is on last. With none of them left it keeps
  // its anchor's column and shows nothing until that is back.
  static List<MzCellRange> _runsOf(
    MzCellRange range,
    List<Object> from,
    List<Object> to,
  ) {
    final a = from.indexOf(range.anchorColumn);
    final b = from.indexOf(range.focusColumn);
    if (a < 0 || b < 0) return [range];
    final held = from.sublist(math.min(a, b), math.max(a, b) + 1).toSet();
    final runs = mzRunsOf([
      for (final (i, id) in to.indexed)
        if (held.contains(id)) i,
    ]);
    if (runs.isEmpty) {
      return [range.withFocus(range.focusRow, range.anchorColumn)];
    }
    final focus = to.indexOf(range.focusColumn);
    final parts = [
      for (final (first, last) in runs)
        if (focus < first || focus > last) (first, last),
      for (final (first, last) in runs)
        if (focus >= first && focus <= last) (first, last),
    ];
    final ahead = a <= b;
    return [
      for (final (first, last) in parts)
        MzCellRange(
          range.anchorRow,
          to[ahead ? first : last],
          range.focusRow,
          to[ahead ? last : first],
        ),
    ];
  }

  @override
  String toString() =>
      '${objectRuntimeType(this, 'MzCellRangeController')}('
      '${_ranges.length} ranges)';
}

// The rows of a range: the two it ends on, and the keys of those between; none
// for places, whatever rows are there.
typedef _HeldRows = ({
  MzScreenPointer anchor,
  MzScreenPointer focus,
  List<Object?> between,
});

/// The runs of consecutive numbers in [sorted], as (first, last).
@internal
List<(int, int)> mzRunsOf(Iterable<int> sorted) {
  final runs = <(int, int)>[];
  for (final i in sorted) {
    final goesOn = runs.isNotEmpty && runs.last.$2 == i - 1;
    runs.add((goesOn ? runs.removeLast().$1 : i, i));
  }
  return runs;
}

/// The rows of [keys] in [rows] now, by key, each found as it is asked for:
/// through the delegate's key index, else at the place it was last seen at
/// (beside its key); those a delegate without a key index has elsewhere come
/// last, in one walk of its rows, however many they are.
///
/// An unkeyed row's key is its index. A key that is not in the result is gone.
@internal
Iterable<MapEntry<Object, int>> mzRowsOfKeys(
  MzTableDelegate rows,
  Iterable<(Object key, int near)> keys,
) sync* {
  final count = rows.rowCount;
  final moved = <Object>{};
  for (final (key, near) in keys) {
    final at = rows.indexOfRowKey(key) ?? near;
    if (at >= 0 && at < count && (rows.rowKey(at) ?? at) == key) {
      yield MapEntry(key, at);
    } else {
      moved.add(key);
    }
  }
  for (var i = 0; i < count && moved.isNotEmpty; i++) {
    final key = rows.rowKey(i);
    if (key == null) continue;
    // A delegate that finds a key it has says so of one it has not.
    if (rows.indexOfRowKey(key) != null) break;
    if (moved.remove(key)) yield MapEntry(key, i);
  }
}

/// Returns an unmodifiable list of [ranges] clamped to [rowCount] rows and,
/// when [geometry] defines column spans, widened horizontally across any
/// merged cells intersected by each range's top and bottom rows.
///
/// Interior rows widen their own cells during painting via
/// [MzCursorRangeMarks.isSelectedIn].
List<MzCellRange> mzShownRanges(
  Iterable<MzCellRange> ranges,
  int rowCount, [
  MzCellGeometry? geometry,
  MzColumnSolution? solution,
]) => List.unmodifiable([
  for (final range in ranges)
    if (range.clampTo(rowCount) case final clamped?)
      if (geometry == null || !geometry.spansColumns)
        clamped
      else
        _widened(clamped, geometry, solution),
]);

// Widens range horizontally across merged cells on its top and bottom rows.
MzCellRange _widened(
  MzCellRange range,
  MzCellGeometry geometry, [
  MzColumnSolution? solution,
]) {
  final leaves = geometry.leavesFor(solution);
  final rect = range.rectIn(leaves);
  if (rect == null) return range;
  final (top, bottom, first, last) = rect;
  var lo = first;
  var hi = last;
  for (final row in {top, bottom}) {
    final starts = geometry.startsOf(row, solution: solution);
    if (starts == null) continue;
    lo = math.min(lo, starts[first]);
    var end = last;
    while (end + 1 < starts.length && starts[end + 1] <= end) {
      end++;
    }
    hi = math.max(hi, end);
  }
  if (lo == first && hi == last) return range;
  final anchorFirst = leaves[first].id == range.anchorColumn;
  return MzCellRange(
    range.anchorRow,
    leaves[anchorFirst ? lo : hi].id,
    range.focusRow,
    leaves[anchorFirst ? hi : lo].id,
  );
}

/// Event reported to [MzTableSelection.onRangeChanged] when user input changes
/// a table's selected cells.
///
/// Carries the updated, clamped selection state alongside the [cause] of the
/// user interaction.
@immutable
class MzCellRangeChange {
  /// Creates an [MzCellRangeChange] with the updated [ranges], [widened]
  /// ranges, [columns], and [cause].
  const MzCellRangeChange({
    required this.ranges,
    required this.widened,
    required this.columns,
    required this.cause,
  });

  /// The updated cell ranges clamped to the table's row count, those of whole
  /// columns among them.
  final List<MzCellRange> ranges;

  /// The [ranges] widened horizontally across any intersected merged cells.
  final List<MzCellRange> widened;

  /// The identifiers of the shown columns a range covers from the first row to
  /// the last, whatever rows come ([MzCellRange.isColumn]).
  ///
  /// Their cells are in [ranges] too.
  final Set<Object> columns;

  /// The input mechanism that caused this change, such as a tap, drag, or key
  /// press.
  final SelectionChangedCause cause;

  /// The active (most recent) [MzCellRange] in [ranges], or `null` when empty.
  MzCellRange? get range => ranges.lastOrNull;

  @override
  String toString() =>
      'MzCellRangeChange(${range ?? 'none'}, ${ranges.length} ranges, '
      '${columns.length} columns, $cause)';
}

/// The user's input on the cells of a table: what a press, a key or a header
/// tap makes of its [ranges], as its [selection] allows, and the report of it
/// ([MzTableSelection.onRangeChanged]).
@internal
class MzRangeSelect {
  /// Creates the input of the [table] that shows the columns of [plan].
  const MzRangeSelect(
    this.selection,
    this.ranges, {
    required this.plan,
    required this.leaves,
    required this.table,
    this.geometry,
    this.solution,
  });

  /// What the table lets the user select.
  final MzTableSelection? selection;

  /// The ranges of the table.
  final MzCellRangeController ranges;

  /// The table's columns.
  final MzColumnPlan plan;

  /// The shown ones, in the order they show in.
  final List<MzColumn> leaves;

  /// The table, on whose rows the ranges made here end.
  final MzTableViewClient table;

  /// The table's merged cells.
  final MzCellGeometry? geometry;

  /// The table's columns as solved for its width.
  final MzColumnSolution? solution;

  MzTableSelection? get _cells => selection?.cellSelection;
  bool get _multi => _cells?.mode == MzSelectionMode.multi;
  Iterable<MzCellRange> get _others =>
      ranges.ranges.take(ranges.ranges.length - 1);

  void _put(List<MzCellRange> next, {MzScreenPointer? at}) =>
      ranges.put(next, on: table, at: at);

  /// Returns whether [selection] enables cell selection when row focus is
  /// [rowFocus].
  static bool selectsCells(
    MzTableSelection? selection, {
    required bool rowFocus,
  }) => (selection?.selectsCells ?? false) && !rowFocus;

  /// A tap on the header of column [id]: the column becomes the selection, or
  /// none when it was all of it; with [add] it joins the ranges or is taken
  /// out of them; with [extend] the active range becomes the columns from its
  /// anchor's to [id]. Reports what changed.
  void tapHeader(Object id, {required bool add, bool extend = false}) {
    if ((_cells?.mode ?? MzSelectionMode.none) == MzSelectionMode.none) return;
    final before = ranges.ranges;
    final column = MzCellRange.column(id);
    if (_multi && extend && before.isNotEmpty) {
      final from = MzCellRange.column(before.last.anchorColumn);
      _put([..._others, from.withFocus(MzCellRange.lastRow, id)]);
    } else if (_multi && add) {
      final held = _wholeColumns().contains(id);
      _put(held ? _without(null, {id}) : [...before, column]);
    } else {
      _put([if (before.length != 1 || before.single != column) column]);
    }
    report(before, cause: SelectionChangedCause.tap);
  }

  /// A press on the cell of [row] in [column]: it becomes the selection, or
  /// with [add] joins the ranges; with [extend] the active range goes to it,
  /// or where none can go on, a new one from the focused cell [from].
  void press(
    int row,
    Object column, {
    required bool extend,
    required bool add,
    (int, Object)? from,
  }) {
    final range = ranges.range;
    if (!extend || range == null || !(_cells?.range ?? false)) {
      return _put([
        if (add && _multi) ...ranges.ranges,
        MzCellRange.cell(row, column),
      ], at: MzScreenPointer.at(table.delegate, row));
    }
    final start = from ?? (row, column);
    _put([
      ...ranges.isCut ? ranges.ranges : _others,
      if (ranges.isCut || range.anchorRow < 0)
        MzCellRange(start.$1, start.$2, row, column)
      else
        range.withFocus(row, column),
    ]);
  }

  /// Takes the cells of [columns] in [row] out of the ranges that hold them;
  /// the last selected cells stay.
  void takeOut(int row, Set<Object> columns) {
    final left = _without(row, columns);
    if (left.isNotEmpty) ranges.put(left, on: table, cut: true);
  }

  /// Shift with a key that moves the cursor from [from] to [row] in [column]:
  /// the active range goes on to it, a whole column by columns only, when it
  /// ends where the cursor was and both its columns show; else a new one starts
  /// there.
  void extend(int row, Object column, {required (int, Object)? from}) {
    final range = ranges.range;
    final shown = plan.leavesById;
    final whole = range?.isColumn ?? false;
    if (range != null &&
        !ranges.isCut &&
        shown.containsKey(range.anchorColumn) &&
        shown.containsKey(range.focusColumn) &&
        (from == null ||
            range.focusColumn == from.$2 &&
                (whole || range.focusRow == from.$1))) {
      final end = whole ? range.focusRow : row;
      return _put([..._others, range.withFocus(end, column)]);
    }
    final start = from ?? (row, column);
    _put([
      if (ranges.isCut) ...ranges.ranges,
      MzCellRange(start.$1, start.$2, row, column),
    ]);
  }

  /// The ids of the shown, selectable columns a range covers whole.
  Set<Object> _wholeColumns() {
    return {
      for (final range in ranges.ranges)
        if (range.isColumn)
          if (range.rectIn(leaves, plan.allLeaves, solution) case final rect?)
            for (final column in leaves.sublist(rect.$3, rect.$4 + 1))
              if (MzSelectionResolution.takesColumn(column)) column.id,
    };
  }

  // The ranges with the cells of [columns] in [row] (null for all rows) cut
  // out: what is left of a range takes its place, above the cut, beside it and
  // below it. A whole column stays one under a cut of all rows; one with a
  // cell cut out ends at the last row there is.
  List<MzCellRange> _without(int? row, Set<Object> columns) {
    final order = table.columnOrder ?? const [];
    final left = order.indexWhere(columns.contains);
    final right = order.lastIndexWhere(columns.contains);
    final next = <MzCellRange>[];
    for (final range in ranges.ranges) {
      final a = order.indexOf(range.anchorColumn);
      final b = order.indexOf(range.focusColumn);
      final (first, last) = (math.min(a, b), math.max(a, b));
      final (top, bottom) = row == null
          ? range.rows
          : range.clampTo(table.delegate.rowCount)?.rows ?? range.rows;
      final (from, to) = (row ?? top, row ?? bottom);
      if (first < 0 ||
          from < top ||
          to > bottom ||
          right < first ||
          left > last) {
        next.add(range);
        continue;
      }
      next.addAll([
        if (from > top) MzCellRange(top, order[first], from - 1, order[last]),
        if (left > first) MzCellRange(from, order[first], to, order[left - 1]),
        if (right < last) MzCellRange(from, order[right + 1], to, order[last]),
        if (to < bottom) MzCellRange(to + 1, order[first], bottom, order[last]),
      ]);
    }
    return next;
  }

  /// Selects the whole of [column] and nothing else.
  void selectColumn(Object column) => _put([MzCellRange.column(column)]);

  /// Selects every cell the user may select.
  void selectAll() {
    final taken = leaves.where(MzSelectionResolution.takesColumn);
    _put([
      MzCellRange.column(taken.first.id)
          .withFocus(MzCellRange.lastRow, taken.last.id),
    ]);
  }

  /// Reports the ranges when they differ from [before].
  void report(
    List<MzCellRange> before, {
    SelectionChangedCause cause = SelectionChangedCause.keyboard,
  }) {
    final callback = _cells?.onRangeChanged;
    if (callback == null || listEquals(before, ranges.ranges)) return;
    final count = table.delegate.rowCount;
    callback(
      MzCellRangeChange(
        ranges: mzShownRanges(ranges.ranges, count),
        widened: mzShownRanges(ranges.ranges, count, geometry, solution),
        columns: Set.unmodifiable(_wholeColumns()),
        cause: cause,
      ),
    );
  }
}
