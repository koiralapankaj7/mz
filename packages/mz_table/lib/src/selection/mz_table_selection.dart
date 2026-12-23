/// @docImport 'package:mz_table/src/editing/mz_table_editing.dart';
/// @docImport 'package:mz_table/src/grouping/mz_table_grouping.dart';
/// @docImport 'package:mz_table/src/rows/mz_row_style.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
/// @docImport 'package:mz_table/src/table/mz_table_controller.dart';
library;

import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/navigation/mz_table_navigation.dart';
import 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_gesture_builder.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/scrolling/mz_edge_auto_scroller.dart';
import 'package:mz_table/src/scrolling/mz_table_horizontal_scroll.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/selection/mz_checkbox_column.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

// The application owns which rows are selected and passes them in as
// MzSelectedRows. A click, the checkbox column, or select-all reports the
// requested change as one MzRowSelectionChange through onChanged; the table
// keeps no copy and renders the rows the application passes back.

/// Cardinality limit for row, cell, or column selection in [MzTableSelection].
enum MzSelectionMode {
  /// Disables selection so nothing can be selected.
  none,

  /// Allows at most one row, range, cell, or column to be selected at a time.
  single,

  /// Allows any number of rows, ranges, cells, or columns to be selected.
  multi,
}

/// Which rows a select-all gesture (Control/Command+A or the checkbox column's
/// header checkbox) targets in [MzTableSelection.rows].
///
/// In both scopes, select-all emits a single [MzRowSelectionChange] with
/// [MzRowSelectionChange.allExcept] set so the table never scans every row;
/// the application resolves the change with [MzRowSelectionChange.applyTo].
/// Disabled rows ([MzRowStyle.enabled] is `false`) never display as selected;
/// passing `keys` and `selectable` to [MzRowSelectionChange.applyTo] excludes
/// them from the application's [MzSelectedRows] as well:
///
/// ```dart
/// MzTableSelection.rows(
///   selected: selectedRows,
///   selectAll: MzSelectAllScope.loaded,
///   onChanged: (change) => setState(
///     () => selectedRows = change.applyTo(
///       selectedRows,
///       keys: [for (final order in orders) order.id],
///       selectable: (id) => !lockedIds.contains(id),
///     ),
///   ),
/// );
/// ```
///
/// See also:
///
///  * [MzTableSelection.selectAll], which sets this scope.
///  * [MzRowSelectionChange.applyTo], which resolves a select-all change into
///    an [MzSelectedRows] value.
enum MzSelectAllScope {
  /// Targets only the rows currently loaded in the application.
  ///
  /// When [MzRowSelectionChange.applyTo] receives `keys`, the resulting
  /// [MzSelectedRows] contains those explicit keys (minus any rejected by
  /// `selectable`), so rows loaded on later pages arrive unselected. Without
  /// `keys`, falls back to [MzSelectedRows.allExcept].
  loaded,

  /// Targets every row of the underlying data source, including rows not yet
  /// loaded or on other pages.
  ///
  /// [MzRowSelectionChange.applyTo] produces an [MzSelectedRows.allExcept]
  /// whose exclusions contain any keys rejected by `selectable`, so newly
  /// loaded rows are selected by default.
  all,
}

/// How tapping a data row modifies row selection when
/// [MzTableSelection.selectOnTap] is configured.
enum MzRowClickSelect {
  /// Tapping a row toggles its selection state without affecting other rows.
  toggle,

  /// Tapping a row selects only that row and deselects all others.
  replace,

  /// Standard desktop list behavior: a plain tap selects only that row,
  /// Control/Command+tap toggles it while keeping others, Shift+tap replaces
  /// selection with the range from the anchor row, and
  /// Control/Command+Shift+tap adds that range.
  desktop,
}

/// A requested change to row selection emitted to [MzTableSelection.onChanged].
///
/// Represents one of four operations: adding [selected] and removing
/// [deselected] keys; replacing the entire selection with [selected] when
/// [only] is `true`; selecting all rows except [allExcept] within [scope]; or
/// selecting/deselecting all rows in a [group] via a group header checkbox.
///
/// Applying this change to the application's current [MzSelectedRows] with
/// [applyTo] produces the updated selection value.
///
/// See also:
///
///  * [MzSelectedRows], the immutable selection value updated by [applyTo].
///  * [MzTableSelection.onChanged], which delivers this event.
@immutable
class MzRowSelectionChange {
  /// Creates an [MzRowSelectionChange] describing a requested row selection
  /// update.
  const MzRowSelectionChange({
    this.selected = const <Object>[],
    this.deselected = const <Object>[],
    this.only = false,
    this.allExcept,
    this.scope,
    this.group,
    this.cause,
  });

  /// The [MzTableGroup.key] of the group whose header checkbox initiated this
  /// change, or `null` for non-group selection changes.
  final Object? group;

  /// The row keys requested to be selected.
  ///
  /// Defaults to an empty list. For group checkbox changes ([group] is
  /// non-null), this iterable yields enabled descendant keys lazily from the
  /// delegate as the caller iterates it.
  final Iterable<Object> selected;

  /// The row keys requested to be deselected.
  ///
  /// Defaults to an empty list.
  final Iterable<Object> deselected;

  /// Whether every row not listed in [selected] should also be deselected.
  ///
  /// Defaults to `false`.
  final bool only;

  /// Exclusion set for a select-all request, selecting every row in [scope]
  /// except these keys, or `null` for non-select-all changes.
  final Set<Object>? allExcept;

  /// The [MzSelectAllScope] targeted when [allExcept] is non-null, or `null`
  /// for other changes.
  final MzSelectAllScope? scope;

  /// The user input mechanism that triggered this change, or `null` for
  /// changes constructed in code.
  final SelectionChangedCause? cause;

  /// Returns [rows] updated with this change, or [rows] unchanged when nothing
  /// changes.
  ///
  /// For select-all changes ([allExcept] is non-null), [keys] supplies the
  /// currently loaded row keys and [selectable] filters which of them may be
  /// selected (defaulting to all rows when `null`). Throws an [ArgumentError]
  /// if [allExcept] is non-null, [selectable] is non-null, and [keys] is
  /// `null`.
  ///
  ///  * With [MzSelectAllScope.loaded] and non-null [keys], returns an
  ///    explicit [MzSelectedRows] containing the keys in [keys] not in
  ///    [allExcept] that pass [selectable]. Without [keys], returns
  ///    [MzSelectedRows.allExcept].
  ///  * With [MzSelectAllScope.all], returns [MzSelectedRows.allExcept]
  ///    excluding [allExcept] plus any keys in [keys] rejected by [selectable].
  ///
  /// Non-select-all changes ignore [keys] and [selectable]. When [selectable]
  /// excludes disabled rows, pairing it with
  /// [MzTableSelection.selectableRowCount] keeps the header select-all
  /// checkbox accurate.
  MzSelectedRows applyTo(
    MzSelectedRows rows, {
    Iterable<Object>? keys,
    bool Function(Object key)? selectable,
  }) {
    if (allExcept case final except?) {
      if (selectable != null && keys == null) {
        throw ArgumentError.value(selectable, 'selectable', 'needs keys');
      }
      bool takes(Object key) =>
          !except.contains(key) && (selectable?.call(key) ?? true);
      if (scope == MzSelectAllScope.loaded && keys != null) {
        return MzSelectedRows({
          for (final key in keys)
            if (takes(key)) key,
        });
      }
      if (keys == null || selectable == null) {
        return MzSelectedRows.allExcept(except);
      }
      return MzSelectedRows.allExcept({
        ...except,
        for (final key in keys)
          if (!selectable(key)) key,
      });
    }
    if (only) return MzSelectedRows({...selected});
    final held = rows.keys;
    // What comes into and goes out of the keys ("all rows" lists the
    // rows left out).
    final (put, take) = rows.all
        ? (deselected, selected)
        : (selected, deselected);
    final added = {
      for (final key in put)
        if (!held.contains(key)) key,
    };
    final removed = {
      for (final key in take)
        if (held.contains(key) && !added.contains(key)) key,
    };
    return added.isEmpty && removed.isEmpty ? rows : rows.edit(added, removed);
  }

  @override
  String toString() => allExcept != null
      ? 'MzRowSelectionChange.allExcept(${allExcept!.length}, '
            '${scope?.name}, $cause)'
      : 'MzRowSelectionChange(${only ? 'only, ' : ''}$cause)';
}

/// Configuration for row, cell-range, and whole-column selection in an
/// [MzTable] or [MzSliverTable].
///
/// Three named constructors configure the selection model:
///
///  * [MzTableSelection.rows] displays application-owned [MzSelectedRows] and
///    reports user gestures as [MzRowSelectionChange] events through
///    [onChanged]. Optional [cells] allows combining row selection with cell
///    or column selection.
///  * [MzTableSelection.cells] enables spreadsheet-style cell and rectangular
///    range selection stored in [MzTableController.range] and reported through
///    [onRangeChanged].
///  * [MzTableSelection.columns] enables whole-column selection via header
///    taps and Control/Command+Space.
///
/// ```dart
/// MzTable.builder(
///   rowCount: orders.length,
///   rowKey: (index) => orders[index].id,
///   columns: columns,
///   selection: MzTableSelection.rows(
///     selected: selectedRows,
///     onChanged: (change) =>
///         setState(() => selectedRows = change.applyTo(selectedRows)),
///     checkboxColumn: const MzCheckboxColumn(),
///   ),
/// );
/// ```
///
/// See also:
///
///  * [MzSelectedRows], which represents the selected row keys.
///  * [MzCheckboxColumn], which adds a row-selection checkbox column.
///  * [MzCellRangeController], which holds cell range and column selection.
@immutable
class MzTableSelection with Diagnosticable {
  /// Creates an [MzTableSelection] for selecting rows.
  ///
  /// Displays [selected] and reports user taps ([selectOnTap]), checkbox
  /// column clicks ([checkboxColumn]), keyboard toggles, and select-all
  /// gestures ([selectAll]) through [onChanged]. Rows are keyed by
  /// [MzTableDelegate.rowKey] (falling back to their delegate index).
  ///
  /// Passing an [MzTableSelection.cells] or [MzTableSelection.columns] to
  /// [cells] enables cell or column selection alongside row selection.
  const MzTableSelection.rows({
    required MzSelectedRows this.selected,
    this.onChanged,
    this.checkboxColumn,
    this.mode = MzSelectionMode.multi,
    this.selectOnTap = MzRowClickSelect.desktop,
    this.selectAll = MzSelectAllScope.loaded,
    this.checkboxShiftRange = false,
    this.selectableRowCount,
    this.cells,
  }) : range = false,
       columns = false,
       columnsOnly = false,
       onRangeChanged = null;

  /// Creates an [MzTableSelection] for selecting individual cells, rectangular
  /// cell ranges (when [range] is `true`), and optionally whole [columns].
  ///
  /// Changes are stored in [MzTableController.range] and reported through
  /// [onRangeChanged]. Defaults to `range: true`, `columns: false`, and
  /// `mode: MzSelectionMode.multi`.
  const MzTableSelection.cells({
    this.range = true,
    this.columns = false,
    this.mode = MzSelectionMode.multi,
    this.onRangeChanged,
  }) : columnsOnly = false,
       selected = null,
       onChanged = null,
       checkboxColumn = null,
       selectOnTap = null,
       selectAll = MzSelectAllScope.loaded,
       checkboxShiftRange = false,
       selectableRowCount = null,
       cells = null;

  /// Creates an [MzTableSelection] that selects whole columns only via column
  /// header taps and Control/Command+Space.
  ///
  /// Defaults to `mode: MzSelectionMode.multi`. Changes are reported
  /// through [onRangeChanged].
  const MzTableSelection.columns({
    this.mode = MzSelectionMode.multi,
    this.onRangeChanged,
  }) : range = false,
       columns = true,
       columnsOnly = true,
       selected = null,
       onChanged = null,
       checkboxColumn = null,
       selectOnTap = null,
       selectAll = MzSelectAllScope.loaded,
       checkboxShiftRange = false,
       selectableRowCount = null,
       cells = null;

  /// The currently selected rows for [MzTableSelection.rows], or `null` for
  /// cell-only or column-only selection.
  final MzSelectedRows? selected;

  /// Default keyboard navigation applied when selection is enabled without an
  /// explicit [MzSliverTable.navigation] configuration.
  @internal
  MzTableNavigation get defaultNavigation => const MzTableNavigation.cells();

  /// Callback called when a user gesture requests a change to row selection.
  ///
  /// Never called for programmatic changes to [selected]. Read at event time
  /// rather than compared during build.
  final ValueChanged<MzRowSelectionChange>? onChanged;

  /// Optional built-in checkbox column rendered alongside the table's columns.
  ///
  /// When `null`, no checkbox column is added.
  final MzCheckboxColumn? checkboxColumn;

  /// Whether Shift+clicking a checkbox in [checkboxColumn] applies the clicked
  /// row's new state across all enabled rows between the anchor row and the
  /// clicked row.
  ///
  /// Defaults to `false`.
  final bool checkboxShiftRange;

  /// The selection cardinality limit ([MzSelectionMode.none],
  /// [MzSelectionMode.single], or [MzSelectionMode.multi]).
  ///
  /// Defaults to [MzSelectionMode.multi].
  final MzSelectionMode mode;

  /// How tapping a data row updates row selection.
  ///
  /// Defaults to [MzRowClickSelect.desktop] in [MzTableSelection.rows]. When
  /// `null`, tapping a row body does not change selection (checkboxes still
  /// toggle selection).
  final MzRowClickSelect? selectOnTap;

  /// Which rows a select-all gesture targets.
  ///
  /// Defaults to [MzSelectAllScope.loaded].
  final MzSelectAllScope selectAll;

  /// Optional count of rows eligible for select-all when some rows are
  /// disabled via [MzRowStyle.enabled].
  ///
  /// When `null`, uses [MzTableDelegate.itemRowCount] (falling back to
  /// [MzTableDelegate.rowCount]). Used by the header select-all checkbox to
  /// determine whether none, some, or all rows are selected.
  final int? selectableRowCount;

  /// Whether pointer drags and Shift+arrow gestures create rectangular cell
  /// ranges instead of single-cell selections.
  ///
  /// Defaults to `true` in [MzTableSelection.cells] and `false` otherwise.
  final bool range;

  /// Whether whole columns can be selected via column headers and
  /// Control/Command+Space.
  ///
  /// Defaults to `false` in [MzTableSelection.cells] and
  /// [MzTableSelection.rows], and `true` in [MzTableSelection.columns].
  final bool columns;

  /// Whether only whole columns (and not individual cells or cell ranges) can
  /// be selected.
  ///
  /// Always `true` for [MzTableSelection.columns] and `false` otherwise.
  final bool columnsOnly;

  /// Callback called when user input changes cell ranges or selected whole
  /// columns.
  final ValueChanged<MzCellRangeChange>? onRangeChanged;

  /// Optional [MzTableSelection.cells] or [MzTableSelection.columns]
  /// configuration combined with [MzTableSelection.rows].
  ///
  /// Allows selecting rows via clicks, checkboxes, and keyboard row shortcuts
  /// while simultaneously selecting cells or columns. When `null`, only rows
  /// are selectable.
  final MzTableSelection? cells;

  /// Whether this configuration selects rows ([selected] is non-null).
  bool get selectsRows => selected != null;

  /// The selection configuration governing cell and column selection: [cells]
  /// when [selectsRows] is `true`, or `this` otherwise.
  MzTableSelection? get cellSelection => selectsRows ? cells : this;

  /// Whether individual cells or cell ranges can be selected under this
  /// configuration (either directly or via [cells]).
  bool get selectsCells => selectsRows
      ? cells?.selectsCells ?? false
      : !columnsOnly && mode != MzSelectionMode.none;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    for (final (name, value) in [
      ('selected', selected),
      ('checkboxColumn', checkboxColumn),
      ('cells', cells),
    ]) {
      properties.add(DiagnosticsProperty(name, value, defaultValue: null));
    }
    final a = properties.add;
    a(ObjectFlagProperty<Function>.has('onChanged', onChanged));
    a(DiagnosticsProperty<bool>('checkboxShiftRange', checkboxShiftRange));
    a(EnumProperty('mode', mode));
    a(EnumProperty('selectOnTap', selectOnTap, defaultValue: null));
    a(EnumProperty('selectAll', selectAll));
    a(
      IntProperty('selectableRowCount', selectableRowCount, defaultValue: null),
    );
    a(DiagnosticsProperty<bool>('range', range));
    a(DiagnosticsProperty<bool>('columns', columns));
    a(ObjectFlagProperty<Function>.has('onRangeChanged', onRangeChanged));
  }
}

/// Event-time snapshot of delegate row metadata and enabled checks consumed by
/// [MzRowSelect].
@internal
typedef MzSelectionRows = ({
  int rowCount,
  bool Function(int index) isDataRow,
  bool Function(int index) enabled,
  Object Function(int index) keyAt,
  int? Function(Object key) indexOf,
  int? itemRowCount,
});

/// Pure helper functions computing [MzRowSelectionChange] values and header
/// checkbox states for row selection.
@internal
abstract final class MzRowSelect {
  static const _tap = SelectionChangedCause.tap;
  static const _keys = SelectionChangedCause.keyboard;

  /// Returns whether the data row at [i] renders as selected (its key is
  /// selected and the row is enabled).
  static bool isSelectedAt(MzTableSelection s, MzSelectionRows rows, int i) {
    final selected = s.selected!;
    return !selected.isEmpty &&
        selected.contains(rows.keyAt(i)) &&
        rows.enabled(i);
  }

  /// Returns a change flipping [on] to selected and [off] to deselected, or
  /// `null` if no row changes state.
  static MzRowSelectionChange? flip(
    MzTableSelection s,
    Iterable<Object> on,
    Iterable<Object> off, {
    SelectionChangedCause cause = _tap,
  }) {
    final current = s.selected!;
    final selected = {
      for (final key in on)
        if (!current.contains(key)) key,
    };
    final deselected = {
      for (final key in off)
        if (current.contains(key) && !selected.contains(key)) key,
    };
    if (selected.isEmpty && deselected.isEmpty) return null;
    return MzRowSelectionChange(
      selected: selected,
      deselected: deselected,
      cause: cause,
    );
  }

  /// Returns a replacement change selecting only [keys] (respecting
  /// [MzTableSelection.mode]), or `null` if the selection is already equal.
  static MzRowSelectionChange? replace(
    MzTableSelection s,
    Iterable<Object> keys, {
    SelectionChangedCause cause = _tap,
  }) {
    final next = switch (s.mode) {
      MzSelectionMode.none => const <Object>{},
      MzSelectionMode.single => {if (keys.isNotEmpty) keys.last},
      MzSelectionMode.multi => keys.toSet(),
    };
    final current = s.selected!;
    if (!current.all &&
        current.keys.length == next.length &&
        next.every(current.keys.contains)) {
      return null;
    }
    return MzRowSelectionChange(selected: next, only: true, cause: cause);
  }

  /// Returns a change toggling [key] within [MzTableSelection.mode], or `null`
  /// when selection is disabled.
  static MzRowSelectionChange? toggle(
    MzTableSelection s,
    Object key, {
    SelectionChangedCause cause = _tap,
  }) {
    final on = !s.selected!.contains(key);
    return switch (s.mode) {
      MzSelectionMode.none => null,
      MzSelectionMode.single => replace(s, [if (on) key], cause: cause),
      MzSelectionMode.multi =>
        on
            ? flip(s, [key], const [], cause: cause)
            : flip(s, const [], [key], cause: cause),
    };
  }

  /// Returns a change setting all [keys] to [selected] within
  /// [MzTableSelection.mode], or `null` if nothing changes.
  static MzRowSelectionChange? setRows(
    MzTableSelection s,
    Iterable<Object> keys, {
    required bool selected,
  }) => switch (s.mode) {
    MzSelectionMode.multi =>
      selected ? flip(s, keys, const []) : flip(s, const [], keys),
    MzSelectionMode.single when selected =>
      keys.isEmpty ? null : replace(s, [keys.last]),
    MzSelectionMode.none when selected => null,
    MzSelectionMode.single || MzSelectionMode.none =>
      keys.any(s.selected!.contains) ? replace(s, const []) : null,
  };

  /// Returns the keys of all enabled data rows inclusively between [anchor]
  /// and [index].
  static List<Object> keysBetween(
    MzSelectionRows rows,
    Object anchor,
    int index,
  ) {
    final from = rows.indexOf(anchor) ?? index;
    final (lo, hi) = from <= index ? (from, index) : (index, from);
    return {
      for (var i = lo; i <= hi; i++)
        if (rows.isDataRow(i) && rows.enabled(i)) rows.keyAt(i),
    }.toList();
  }

  /// Returns the selection change produced by tapping the data row at [index],
  /// or `null` when the tap has no effect.
  static MzRowSelectionChange? tap(
    MzTableSelection s,
    MzSelectionRows rows,
    int index, {
    required bool checkbox,
    required Object? anchor,
    required bool shift,
    required bool command,
  }) {
    final key = rows.keyAt(index);
    if (checkbox) {
      if (s.checkboxShiftRange &&
          s.mode == MzSelectionMode.multi &&
          shift &&
          anchor != null) {
        return setRows(
          s,
          keysBetween(rows, anchor, index),
          selected: !s.selected!.contains(key),
        );
      }
      return toggle(s, key);
    }
    return switch (s.selectOnTap) {
      null => null,
      MzRowClickSelect.toggle => toggle(s, key),
      MzRowClickSelect.replace => replace(s, [key]),
      MzRowClickSelect.desktop when shift && anchor != null =>
        command
            ? setRows(s, keysBetween(rows, anchor, index), selected: true)
            : replace(s, keysBetween(rows, anchor, index)),
      MzRowClickSelect.desktop when command => toggle(s, key),
      MzRowClickSelect.desktop => replace(s, [key]),
    };
  }

  /// Returns whether a tap with the given modifiers updates the Shift-range
  /// anchor to the tapped row.
  static bool movesAnchor(
    MzTableSelection s, {
    required bool checkbox,
    required bool shift,
    required Object? anchor,
  }) =>
      checkbox ||
      (s.selectOnTap != null &&
          !(shift &&
              anchor != null &&
              s.selectOnTap == MzRowClickSelect.desktop));

  /// Returns the number of rows considered selectable by select-all.
  static int selectableCount(MzTableSelection s, MzSelectionRows rows) =>
      s.selectableRowCount ?? rows.itemRowCount ?? rows.rowCount;

  // Max loaded rows scanned for exact page-intersection header checkbox state.
  static const int _exactScanLimit = 1000;

  /// Returns the tri-state header checkbox value: `false` for none, `true` for
  /// all, or `null` for partial selection.
  static bool? selectAllState(MzTableSelection s, MzSelectionRows rows) {
    final selected = s.selected!;
    if (selected.isEmpty) return false;
    final selectable = selectableCount(s, rows);
    if (selectable <= 0) return false;
    if (s.selectAll == MzSelectAllScope.loaded &&
        rows.rowCount <= _exactScanLimit) {
      var hits = 0;
      var total = 0;
      for (var i = 0; i < rows.rowCount; i++) {
        if (!rows.isDataRow(i) || !rows.enabled(i)) continue;
        total++;
        if (selected.keys.contains(rows.keyAt(i))) hits++;
      }
      final target = s.selectableRowCount == null
          ? total
          : math.min(s.selectableRowCount!, total);
      if (target <= 0) return false;
      if (selected.all) {
        if (hits == 0) return true;
        return hits >= target ? false : null;
      }
      if (hits == 0) return false;
      return hits >= target ? true : null;
    }
    final count = selected.keys.length;
    if (selected.all) {
      // Every row but the keys: all with none left out, none with every
      // row left out.
      if (count == 0) return true;
      if (count < selectable) return null;
      if (s.selectAll == MzSelectAllScope.loaded && rows.rowCount > 0) {
        final (hits, misses) = _sampleSelected(rows, selected.keys);
        if (hits > 0 && misses > 0) return null;
        if (hits == 0 && misses > 0) return true;
        if (misses == 0 && hits > 0) return false;
      }
      return false;
    }
    if (count < selectable) return null;
    if (s.selectAll == MzSelectAllScope.loaded && rows.rowCount > 0) {
      final (hits, misses) = _sampleSelected(rows, selected.keys);
      if (hits > 0 && misses > 0) return null;
      if (hits == 0 && misses > 0) return false;
      if (misses == 0 && hits > 0) return true;
    }
    return true;
  }

  // O(1) bounded sample (at most 16 rows across front, back, and stride)
  // verifying that `count >= selectable` is not composed purely of stale keys,
  // with immediate early exit once both a hit and a miss are observed.
  static const int _sampleCap = 16;

  static (int hits, int misses) _sampleSelected(
    MzSelectionRows rows,
    Set<Object> keys,
  ) {
    var hits = 0;
    var misses = 0;
    final n = rows.rowCount;
    final step = math.max(1, n ~/ _sampleCap);
    for (var k = 0; k < _sampleCap; k++) {
      final idx = k == _sampleCap - 1 ? n - 1 : math.min(n - 1, k * step);
      if (!rows.isDataRow(idx) || !rows.enabled(idx)) continue;
      if (keys.contains(rows.keyAt(idx))) {
        hits++;
      } else {
        misses++;
      }
      if (hits > 0 && misses > 0) return (hits, misses);
    }
    return (hits, misses);
  }

  /// Returns whether select-all is enabled for [s] and [rows].
  static bool canSelectAll(MzTableSelection s, MzSelectionRows rows) =>
      s.mode == MzSelectionMode.multi &&
      (s.selectableRowCount != null
          ? s.selectableRowCount! > 0
          : s.selectAll == MzSelectAllScope.all ||
                (rows.itemRowCount ?? rows.rowCount) > 0);

  // Builds a select-all change in s's scope without scanning delegate rows.
  static MzRowSelectionChange _all(
    MzTableSelection s,
    SelectionChangedCause cause,
  ) => MzRowSelectionChange(
    allExcept: const <Object>{},
    scope: s.selectAll,
    cause: cause,
  );

  /// Returns the select-all change for Control/Command+A, or `null` when every
  /// row is already selected.
  static MzRowSelectionChange? selectAllRows(MzTableSelection s) {
    final current = s.selected!;
    if (current.all && current.keys.isEmpty) return null;
    return _all(s, _keys);
  }

  /// Returns the change requested by tapping the header select-all checkbox.
  static MzRowSelectionChange toggleAll(
    MzTableSelection s,
    MzSelectionRows rows,
  ) => (selectAllState(s, rows) ?? false)
      ? const MzRowSelectionChange(only: true, cause: _tap)
      : _all(s, _tap);
}

/// Stateful gesture coordinator tracking the row-selection Shift anchor and
/// dispatching [MzRowSelectionChange] callbacks for a table state.
@internal
class MzRowSelectionInput {
  // Key and index of the most recent anchor row for Shift-range selection.
  Object? _anchor;
  int? _anchorIndex;

  // Keys added during the current Shift+arrow range and its last endpoint.
  Set<Object> _added = <Object>{};
  Object? _extendedTo;

  // Resets incremental Shift+arrow tracking when the anchor moves.
  void _restart() {
    _extendedTo = null;
    if (_added.isNotEmpty) _added = <Object>{};
  }

  void _anchorAt(MzTableDelegate delegate, int index) {
    _anchor = delegate.rowKey(index) ?? index;
    _anchorIndex = index;
    _restart();
  }

  /// Returns whether the data row at [index] is enabled according to [delegate]
  /// and [style].
  static bool enabledAt(
    MzTableDelegate? delegate,
    MzTableStyle? style,
    int index,
  ) =>
      (delegate?.isRowEnabled(index) ?? true) &&
      (style?.row?.call(index)?.enabled ?? true);

  /// Paints the selection checkbox for [row] inside [rect] on [canvas].
  void paintCheckbox(
    MzSliverTable table,
    MzTableThemeData theme,
    Canvas canvas,
    Rect rect,
    int row,
  ) {
    final rows = table.delegate;
    // A group row's box shows its group's selection (MzTableGroup.selected).
    final group = table.grouping != null && rows.rowKindAt(row).isGroup;
    mzCheckboxStyle(table.selection?.checkboxColumn?.style, theme).paint(
      canvas,
      rect,
      value: group
          ? rows.groupAt(row)?.selected
          : isSelectedAt(table.selection, rows, table.style, row),
    );
  }

  /// Returns whether group header rows of [table] display selection
  /// checkboxes.
  static bool groupCheckboxesOf(MzSliverTable table) {
    final selection = table.selection;
    return selection != null &&
        selection.selectsRows &&
        selection.mode == MzSelectionMode.multi &&
        selection.checkboxColumn != null;
  }

  /// Dispatches a lazy group selection change when the group header checkbox
  /// at [index] is tapped.
  static void selectGroup(MzSliverTable table, int index) {
    final rows = table.delegate;
    final style = table.style;
    final group = rows.groupAt(index);
    final changed = table.selection?.onChanged;
    if (group == null || changed == null) return;
    Iterable<Object> keys() sync* {
      final level = rows.rowKindAt(index).level;
      for (var i = index + 1; i < rows.rowCount; i++) {
        final kind = rows.rowKindAt(i);
        if ((kind.isGroup || kind.isGroupFooter) && kind.level <= level) break;
        if (kind.isRow && MzRowSelectionInput.enabledAt(rows, style, i)) {
          yield rows.rowKey(i) ?? i;
        }
      }
    }

    final select = !(group.selected ?? false);
    changed(
      MzRowSelectionChange(
        selected: select ? keys() : const <Object>[],
        deselected: select ? const <Object>[] : keys(),
        group: group.key,
        cause: SelectionChangedCause.tap,
      ),
    );
  }

  /// Builds an [MzSelectionRows] view over [delegate] and [style].
  MzSelectionRows rowsOf(MzTableDelegate delegate, MzTableStyle? style) {
    Object keyAt(int index) => delegate.rowKey(index) ?? index;
    return (
      rowCount: delegate.rowCount,
      isDataRow: (i) => delegate.rowKindAt(i).isRow,
      enabled: (i) => enabledAt(delegate, style, i),
      keyAt: keyAt,
      indexOf: (key) {
        if (delegate.indexOfRowKey(key) case final i?) return i;
        if (key is int &&
            key >= 0 &&
            key < delegate.rowCount &&
            keyAt(key) == key) {
          return key;
        }
        final at = _anchorIndex;
        if ((identical(key, _anchor) || key == _anchor) &&
            at != null &&
            at < delegate.rowCount &&
            keyAt(at) == key) {
          return at;
        }
        if (delegate.rowCount <= MzRowSelect._exactScanLimit) {
          for (var i = 0; i < delegate.rowCount; i++) {
            if (keyAt(i) == key) return i;
          }
        }
        return null;
      },
      itemRowCount: delegate.itemRowCount,
    );
  }

  /// Returns whether the data row at [index] renders as selected.
  bool isSelectedAt(
    MzTableSelection? selection,
    MzTableDelegate delegate,
    MzTableStyle? style,
    int index,
  ) =>
      selection != null &&
      selection.selectsRows &&
      MzRowSelect.isSelectedAt(selection, rowsOf(delegate, style), index);

  /// Processes a tap on data row [index] (or its checkbox when [checkbox] is
  /// `true`), updates the anchor, and reports any change.
  void tap(
    MzTableSelection? s,
    MzTableDelegate d,
    MzTableStyle? style,
    int index, {
    required bool checkbox,
    required bool shift,
    required bool command,
  }) {
    if (s == null || !s.selectsRows || !enabledAt(d, style, index)) return;
    final anchor = _anchor;
    final change = MzRowSelect.tap(
      s,
      rowsOf(d, style),
      index,
      checkbox: checkbox,
      anchor: anchor,
      shift: shift,
      command: command,
    );
    if (MzRowSelect.movesAnchor(
      s,
      checkbox: checkbox,
      shift: shift,
      anchor: anchor,
    )) {
      _anchorAt(d, index);
    }
    if (change != null) s.onChanged?.call(change);
  }

  /// Toggles selection of row [index] from keyboard Space input, returning the
  /// new selected state or `null` when selection is disabled.
  bool? toggleByKey(
    MzTableSelection s,
    MzTableDelegate d,
    MzTableStyle? style,
    int index,
  ) {
    final key = d.rowKey(index) ?? index;
    final on = !s.selected!.contains(key);
    final change = MzRowSelect.toggle(
      s,
      key,
      cause: SelectionChangedCause.keyboard,
    );
    _anchorAt(d, index);
    if (change != null) s.onChanged?.call(change);
    return s.mode == MzSelectionMode.none ? null : on;
  }

  /// Extends keyboard row selection from [start] to [landed] on Shift+arrow,
  /// returning whether [landed] is selected or `null` outside multiple mode.
  bool? extendByKey(
    MzTableSelection selection,
    MzTableDelegate delegate,
    MzTableStyle? style,
    int start,
    int landed,
  ) {
    final rows = rowsOf(delegate, style);
    if (_anchor case final anchor
        when anchor == null || rows.indexOf(anchor) == null) {
      _anchorAt(delegate, start);
    }
    if (selection.mode != MzSelectionMode.multi) return null;
    final from = rows.indexOf(_anchor!)!;
    final current = selection.selected!;
    final (on, off, added) = (<Object>{}, <Object>{}, _added);
    if (_extendedTo case final ended?
        when ended == rows.keyAt(start) && added.every(current.contains)) {
      bool within(int i, int end) =>
          end >= from ? i >= from && i <= end : i <= from && i >= end;
      final step = landed >= start ? 1 : -1;
      for (var i = start; i != landed + step; i += step) {
        if (!rows.isDataRow(i) || !rows.enabled(i)) continue;
        final now = within(i, landed);
        if (now == within(i, start)) continue;
        final key = rows.keyAt(i);
        if (now && !current.contains(key)) {
          on.add(key);
          added.add(key);
        } else if (!now && added.remove(key)) {
          off.add(key);
        }
      }
    } else {
      final range = MzRowSelect.keysBetween(rows, _anchor!, landed).toSet();
      off.addAll(added.where((k) => !range.contains(k)));
      added.removeAll(off);
      for (final key in range) {
        if (!current.contains(key)) {
          on.add(key);
          added.add(key);
        }
      }
    }
    final change = MzRowSelect.flip(
      selection,
      on,
      off,
      cause: SelectionChangedCause.keyboard,
    );
    final to = _extendedTo = rows.keyAt(landed);
    if (change != null) selection.onChanged?.call(change);
    return rows.isDataRow(landed) &&
        rows.enabled(landed) &&
        (current.contains(to) || on.contains(to));
  }

  /// Returns the tri-state header checkbox value, or `false` when row
  /// selection is inactive.
  bool? selectAllValue(
    MzTableSelection? selection,
    MzTableDelegate delegate,
    MzTableStyle? style,
  ) {
    if (selection == null || !selection.selectsRows) return false;
    return MzRowSelect.selectAllState(selection, rowsOf(delegate, style));
  }

  /// Returns whether the header select-all control is enabled.
  bool selectAllEnabled(
    MzTableSelection? s,
    MzTableDelegate d,
    MzTableStyle? style,
  ) =>
      s != null &&
      s.selectsRows &&
      MzRowSelect.canSelectAll(s, rowsOf(d, style));

  /// Toggles select-all when [selectAllEnabled] is `true`.
  void toggleAll(MzTableSelection? s, MzTableDelegate d, MzTableStyle? style) {
    if (selectAllEnabled(s, d, style)) {
      s!.onChanged?.call(MzRowSelect.toggleAll(s, rowsOf(d, style)));
    }
  }
}

/// Mixin handling pointer press, drag-selection, fill-handle drags, and edge
/// auto-scrolling on data rows for [MzRowGestureBuilder].
@internal
mixin MzCellRangePress {
  /// The table gesture delegate used to dispatch cursor, range, and fill
  /// updates.
  MzRowGestureBuilderDelegate get delegate;

  /// Returns the column identifier at row-local offset [local] inside [row],
  /// or `null` outside cell bounds.
  Object? columnAt(BuildContext row, Offset local);

  static MzTableScope _scope(BuildContext context) =>
      MzTableScope.eventOf(context);

  // Global viewport rect of the enclosing table, or null before layout.
  static Rect? _tableViewport(BuildContext row) =>
      MzRowGestureBuilder.tableOf(row)?.globalViewport;

  // Enclosing sliver render object whose laid-out rows are hit-tested.
  static RenderObject? _rowsBox(BuildContext row) =>
      row.findAncestorRenderObjectOfType<RenderSliver>();

  // Global viewport rect covering the visible scrollable data rows.
  Rect? _rowsViewport(BuildContext row) {
    final rows = delegate.keys.currentState?.widget.view.rowsInView;
    final table = _tableViewport(row);
    if (rows == null || table == null) return null;
    final box = _rowsBox(row);
    final first = mzGlobalRectOf(
      mzDataRowWhere(box, (render) => render.index == rows.first),
    );
    final last = mzGlobalRectOf(
      mzDataRowWhere(box, (render) => render.index == rows.last),
    );
    if (first == null || last == null) return null;
    return Rect.fromLTRB(
      table.left,
      math.max(table.top, first.top),
      table.right,
      math.min(table.bottom, last.bottom),
    );
  }

  // Global viewport rect of the scrollable body between pinned column regions.
  static Rect? _bodyViewport(BuildContext row) => mzBodyViewport(
    _tableViewport(row),
    _scope(row).plan,
    rtl: Directionality.of(row) == TextDirection.rtl,
  );

  // Resolves the (rowIndex, columnId) under global position within row.
  static (int, Object)? _cellInRow(
    BuildContext context,
    RenderMzTableRow? row,
    Offset position,
  ) {
    if (row == null) return null;
    final raw =
        MzRowGestureBuilder.rowFocusColumn(context) ??
        MzRowGestureBuilder.columnAtX(
          context,
          row.globalToLocal(position).dx,
          row.size.width,
        );
    final col = raw == null
        ? null
        : row.geometry?.cellColumnOf(row.index, raw, solution: row.solution) ??
              raw;
    return col == null ? null : (row.index, col);
  }

  static (int, Object)? _cellAt(BuildContext context, Offset position) {
    // Out of the table, no row of it (nor one kept in its cache area).
    if (!(_tableViewport(context)?.contains(position) ?? false)) return null;
    final table = _scope(context).table;
    final leading = table?.pinning?.leadingRowCount ?? 0;
    final trailing = table?.pinning?.trailingRowCount ?? 0;
    final rowCount = table?.delegate.rowCount ?? 0;
    RenderMzTableRow? data;
    var dataPinned = false;
    var covered = false;
    void visit(RenderObject child) {
      if (covered || child is RenderMzTableNode) return;
      if (child is! RenderMzTableRow) return child.visitChildren(visit);
      if (!(mzGlobalRectOf(child)?.contains(position) ?? false)) return;
      if (child.role != MzTableRowRole.data) {
        covered = true;
        return;
      }
      final pinned =
          child.index < leading ||
          (trailing > 0 && child.index >= rowCount - trailing);
      if (data == null || (pinned && !dataPinned)) {
        data = child;
        dataPinned = pinned;
      }
    }

    _rowsBox(context)?.visitChildren(visit);
    return covered ? null : _cellInRow(context, data, position);
  }

  bool _fillCancelled = false;
  bool _pressDisposed = false;

  /// Handles a primary pointer press on data row [index], initiating either a
  /// fill-handle drag or a cursor/range press.
  void rowPress(int index, BuildContext row, TapDragDownDetails d) {
    _fillCancelled = false;
    if (!MzRowGestureBuilder.pressesCells(_scope(row).table!)) return;
    if ((MzScrollbarHostScope.maybeOf(row)?.hitsScrollbarAt(d.globalPosition) ??
            false) ||
        MzTableHorizontalScroll.hitsScrollbarAt(row, d.globalPosition)) {
      return;
    }
    // A press on the fill handle drags it: the drag that follows is the
    // fill's, not the range's.
    if (_fillHandleAt(row, index, d.globalPosition) case final source?) {
      _fillDrag = (source: source, to: source.rows.$2, dragging: false);
      return;
    }
    _fillDrag = null;
    final clicked = columnAt(row, d.localPosition);
    final column = clicked != null && _scope(row).table?.editing != null
        ? clicked
        : MzRowGestureBuilder.rowFocusColumn(row) ?? clicked;
    if (column == null) return;
    final keys = HardwareKeyboard.instance;
    delegate.keys.currentState?.pressCell(
      index,
      column,
      extend: keys.isShiftPressed,
      add: keys.isControlPressed || keys.isMetaPressed,
      tapCount: d.consecutiveTapCount,
    );
  }

  /// Updates an active cell-range or fill-handle drag as the pointer moves
  /// across the table.
  void rowPressDrag(BuildContext row, TapDragUpdateDetails d) {
    if (_fillCancelled ||
        !MzRowGestureBuilder.pressesCells(_scope(row).table!)) {
      return;
    }
    if (_fillDrag case (:final source, :final to, dragging: false)) {
      _fillDrag = (source: source, to: to, dragging: true);
      _syncFillPreview();
    }
    _pressAt = d.globalPosition;
    _pressRow = row;
    _pressScroll();
    _pressDragTo(_cellAt(row, d.globalPosition));
  }

  // Starts edge auto-scrolling when the dragged pointer approaches an edge.
  void _pressScroll() {
    final reach = Rect.fromCircle(
      center: _pressAt!,
      radius: kMzEdgeAutoScrollReach,
    );
    final scrollers = _pressScrollers ??= _makePressScrollers();
    scrollers.$1.startAutoScrollIfNecessary(reach);
    scrollers.$2.startAutoScrollIfNecessary(reach);
  }

  final _MzFillPreview _fillPreview = _MzFillPreview();

  /// The live target [MzCellRange] previewed during an active fill-handle
  /// drag, or `null`.
  ValueListenable<MzCellRange?> get fillPreview => _fillPreview;

  void _syncFillPreview({bool silent = false}) {
    final fill = _fillDrag;
    if (fill == null || !fill.dragging) {
      _fillPreview.update(null, silent: silent);
      return;
    }
    final (top, bottom) = fill.source.rows;
    if (fill.to >= top && fill.to <= bottom) {
      _fillPreview.update(null, silent: silent);
      return;
    }
    final from = fill.to > bottom ? top : bottom;
    _fillPreview.update(
      MzCellRange(
        from,
        fill.source.anchorColumn,
        fill.to,
        fill.source.focusColumn,
      ),
      silent: silent,
    );
  }

  /// Clamps an active fill-handle drag target row to `0 .. rowCount - 1` when
  /// the table shrinks while the source range remains valid.
  void clampFillDragTo(int rowCount, {bool silent = false}) {
    final fill = _fillDrag;
    if (fill == null || rowCount <= 0) return;
    final clamped = fill.to.clamp(0, rowCount - 1);
    if (clamped == fill.to) return;
    _fillDrag = (source: fill.source, to: clamped, dragging: fill.dragging);
    _syncFillPreview(silent: silent);
  }

  /// Disposes edge auto-scrollers and fill-preview resources.
  void disposePress() {
    _pressDisposed = true;
    _pressAt = null;
    _pressRow = null;
    _fillDrag = null;
    stopPressScroll();
    _fillPreview.dispose();
  }

  /// Whether a fill-handle drag is currently active.
  bool get isDraggingFill => _fillDrag?.dragging ?? false;

  /// The source [MzCellRange] of an active fill-handle press or drag, or
  /// `null`.
  MzCellRange? get fillDragSource => _fillDrag?.source;

  /// Cancels an active fill-handle drag (such as on Escape), returning whether
  /// one was active.
  bool cancelFillDrag({bool silent = false}) {
    if (!isDraggingFill) return false;
    _fillCancelled = true;
    rowPressDragEnd(null, silent: silent);
    return true;
  }

  /// Stops any active edge auto-scrolling started during a press drag.
  void stopPressScroll() {
    if (_pressScrollers case (final a, final b)) {
      a.stopAutoScroll();
      b.stopAutoScroll();
    }
  }

  // Advances the active fill or cell-range drag to cell.
  void _pressDragTo((int, Object)? cell) {
    final (row, column) = cell ?? (null, null);
    if (row == null || column == null) return;
    if (_fillDrag case (:final source, to: _, dragging: _)) {
      _fillDrag = (source: source, to: row, dragging: true);
      _syncFillPreview();
      return;
    }
    delegate.keys.currentState?.dragToCell(row, column);
  }

  /// Finishes or cancels an active press drag, emitting [MzTableEditing.onFill]
  /// when a fill-handle drag completes with non-null [details].
  void rowPressDragEnd(TapDragEndDetails? details, {bool silent = false}) {
    if (_pressDisposed) return;
    if (details != null) _fillCancelled = false;
    final quiet = silent || (_pressRow != null && !_pressRow!.mounted);
    _pressAt = null;
    _pressRow = null;
    stopPressScroll();
    final fill = _fillDrag;
    _fillDrag = null;
    quiet ? _fillPreview.clearSilently() : _fillPreview.value = null;
    if (fill == null || !fill.dragging || details == null) return;
    delegate.keys.currentState?.fillTo(fill.source, fill.to);
  }

  // Latest global pointer coordinate and originating row context during drag.
  Offset? _pressAt;
  BuildContext? _pressRow;

  // Originating row context while still mounted.
  BuildContext? get _pressed =>
      _pressRow != null && _pressRow!.mounted ? _pressRow : null;

  (MzEdgeAutoScroller, MzEdgeAutoScroller)? _pressScrollers;

  (MzEdgeAutoScroller, MzEdgeAutoScroller) _makePressScrollers() => (
    MzEdgeAutoScroller(
      position: () => _pressed == null
          ? null
          : switch (_scope(_pressed!).horizontal.body) {
              final ScrollPosition p => p,
              _ => null,
            },
      viewport: () => _pressed == null ? null : _bodyViewport(_pressed!),
      onScrolled: _pressScrolled,
    ),
    MzEdgeAutoScroller(
      position: () =>
          _pressed == null ? null : Scrollable.maybeOf(_pressed!)?.position,
      viewport: () => _pressed == null ? null : _rowsViewport(_pressed!),
      onScrolled: _pressScrolled,
    ),
  );

  void _pressScrolled() {
    final (at, pressed) = (_pressAt, _pressed);
    if (pressed == null || at == null) return;
    _pressScroll();
    final (rows, table) = (_rowsViewport(pressed), _tableViewport(pressed));
    if (rows == null || table == null) return;
    _pressDragTo(
      _cellNear(
        pressed,
        Offset(
          at.dx.clamp(table.left, math.max(table.left, table.right - 1)),
          at.dy.clamp(rows.top, math.max(rows.top, rows.bottom - 1)),
        ),
      ),
    );
  }

  static (int, Object)? _cellNear(BuildContext context, Offset position) {
    RenderMzTableRow? nearest;
    var distance = double.infinity;
    void visit(RenderObject child) {
      if (child is RenderMzTableNode) return;
      if (child is! RenderMzTableRow) return child.visitChildren(visit);
      final rect = mzGlobalRectOf(child);
      if (child.role != MzTableRowRole.data || rect == null) return;
      final away = math.max(rect.top - position.dy, position.dy - rect.bottom);
      if (away < distance) (nearest, distance) = (child, away);
    }

    _rowsBox(context)?.visitChildren(visit);
    return _cellInRow(context, nearest, position);
  }

  // Active fill-handle drag state (source range, target row, dragging flag).
  ({MzCellRange source, int to, bool dragging})? _fillDrag;

  // Hit-tests the fill handle corner for row at global position.
  MzCellRange? _fillHandleAt(BuildContext row, int index, Offset position) {
    final scope = _scope(row);
    final w = MzRowGestureBuilder.tableWidth(row);
    final sol = w != null && w.isFinite ? scope.plan.solve(w) : null;
    final leaves = scope.plan.displayLeavesAt(w ?? double.infinity);
    final marks = scope.cursorMarks;
    final handle = marks?.fillHandleOf(leaves, marks.shownRangesFor(sol));
    if (handle == null || (handle.$2 != index && handle.$2 != index - 1)) {
      return null;
    }
    final id = leaves[handle.$3].id;
    final view = delegate.keys.currentState?.widget.view;
    final vis = view?.cellRect(handle.$2, id);
    final full = view?.cellRect(handle.$2, id, clipped: false);
    if (vis == null || full == null) return null;
    final corner = Directionality.of(row) == TextDirection.rtl
        ? full.bottomLeft
        : full.bottomRight;
    if (corner.dx < vis.left - 0.5 || corner.dx > vis.right + 0.5) return null;
    final off = position - corner;
    const reach = MzCursorRangeMarks.fillHandleReach;
    return off.dx.abs() <= reach && off.dy.abs() <= reach ? handle.$1 : null;
  }
}

final class _MzFillPreview extends ChangeNotifier
    implements ValueListenable<MzCellRange?> {
  MzCellRange? _value;

  @override
  MzCellRange? get value => _value;

  set value(MzCellRange? next) {
    if (_value == next) return;
    _value = next;
    notifyListeners();
  }

  void clearSilently() => _value = null;

  void update(MzCellRange? next, {bool silent = false}) {
    if (_value == next) return;
    _value = next;
    if (!silent) notifyListeners();
  }
}

// The selection values an application hands a table: the selected rows (an
// explicit set of keys, or all rows except an excluded set).

/// An immutable set of selected row keys owned by the application and passed
/// to [MzTableSelection.rows].
///
/// Represents either an explicit set of selected row keys
/// ([MzSelectedRows.new]) or every row in the data source except an excluded
/// set ([MzSelectedRows.allExcept]), allowing select-all across paged or
/// unloaded datasets without enumerating every key. Value equality compares
/// [all] and set equality of [keys].
///
/// ```dart
/// const explicit = MzSelectedRows({'order-1', 'order-2'});
/// const inverted = MzSelectedRows.allExcept({'order-locked'});
/// ```
///
/// See also:
///
///  * [MzRowSelectionChange.applyTo], which returns updated [MzSelectedRows]
///    values in response to user gestures.
///  * [MzTableSelection.rows], which displays this selection in a table.
@immutable
class MzSelectedRows {
  /// Creates an [MzSelectedRows] selecting the rows identified by [keys].
  ///
  /// Defaults to an empty selection.
  const MzSelectedRows([this.keys = const {}]) : all = false;

  /// Creates an [MzSelectedRows] selecting every row except those identified
  /// by [keys].
  ///
  /// Defaults to selecting all rows with no exclusions.
  const MzSelectedRows.allExcept([this.keys = const {}]) : all = true;

  const MzSelectedRows._(this.all, this.keys);

  /// An empty [MzSelectedRows] with no rows selected.
  static const MzSelectedRows none = MzSelectedRows();

  /// Whether every row is selected except those in [keys] (`true` for
  /// [MzSelectedRows.allExcept], `false` for [MzSelectedRows.new]).
  final bool all;

  /// The selected row keys when [all] is `false`, or the excluded row keys
  /// when [all] is `true`.
  final Set<Object> keys;

  /// Returns whether the row identified by [key] is selected.
  bool contains(Object key) => all != keys.contains(key);

  /// Whether no rows are selected (`!all && keys.isEmpty`).
  bool get isEmpty => !all && keys.isEmpty;

  /// Returns a new [MzSelectedRows] with [added] inserted into [keys] and
  /// [removed] removed from [keys] using a persistent delta wrapper so single
  /// flips on large selections avoid copying the full set.
  @internal
  MzSelectedRows edit(Set<Object> added, Set<Object> removed) =>
      MzSelectedRows._(all, _MzEditedKeys.edit(keys, added, removed));

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MzSelectedRows &&
          other.all == all &&
          (identical(other.keys, keys) || setEquals(other.keys, keys));

  @override
  int get hashCode => Object.hash(all, Object.hashAllUnordered(keys));

  @override
  String toString() => all
      ? 'MzSelectedRows.allExcept(${keys.length})'
      : 'MzSelectedRows(${keys.length})';
}

// Persistent delta-backed unmodifiable SetBase avoiding O(n) copies on single
// row flips; compacts once delta^2 exceeds base length.
final class _MzEditedKeys extends SetBase<Object> {
  _MzEditedKeys(this._base, this._added, this._removed);

  // Applies disjoint added/removed flips to keys.
  factory _MzEditedKeys.edit(
    Set<Object> keys,
    Set<Object> added,
    Set<Object> removed,
  ) {
    final (base, on, off) = switch (keys) {
      final _MzEditedKeys edited => (
        edited._base,
        {...edited._added},
        {...edited._removed},
      ),
      _ => (keys, <Object>{}, <Object>{}),
    };
    for (final key in added) {
      if (!off.remove(key)) on.add(key);
    }
    for (final key in removed) {
      if (!on.remove(key)) off.add(key);
    }
    final flips = on.length + off.length;
    if (flips * flips <= base.length) return _MzEditedKeys(base, on, off);
    return _MzEditedKeys(
      {
        for (final key in base)
          if (!off.contains(key)) key,
        ...on,
      },
      const {},
      const {},
    );
  }

  final Set<Object> _base;
  final Set<Object> _added;
  final Set<Object> _removed;

  @override
  bool contains(Object? element) =>
      _added.contains(element) ||
      (_base.contains(element) && !_removed.contains(element));

  @override
  int get length => _base.length + _added.length - _removed.length;

  @override
  Iterator<Object> get iterator => _keys().iterator;

  // A generator, not where().followedBy(): the base may be a set of a
  // narrower type (an app's Set<int>), which takes no Object keys.
  Iterable<Object> _keys() sync* {
    for (final key in _base) {
      if (!_removed.contains(key)) yield key;
    }
    yield* _added;
  }

  @override
  Object? lookup(Object? element) => contains(element)
      ? _added.lookup(element) ?? _base.lookup(element)
      : null;

  @override
  Set<Object> toSet() => {...this};

  @override
  bool add(Object value) => throw UnsupportedError('Unmodifiable keys');

  @override
  bool remove(Object? value) => throw UnsupportedError('Unmodifiable keys');
}
