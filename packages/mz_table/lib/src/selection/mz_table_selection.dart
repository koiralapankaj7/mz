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
import 'package:mz_table/src/grouping/mz_group_rows.dart';
import 'package:mz_table/src/navigation/mz_table_navigation.dart';
import 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_gesture_builder.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/scrolling/mz_edge_auto_scroller.dart';
import 'package:mz_table/src/scrolling/mz_table_horizontal_scroll.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/selection/mz_checkbox_column.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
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
/// In both scopes, select-all emits a single [MzRowSelectionChange], which the
/// application applies with [MzRowSelectionChange.applyTo]:
///
/// ```dart
/// MzTableSelection.rows(
///   selected: selectedRows,
///   selectAll: MzSelectAllScope.loaded,
///   onChanged: (change) =>
///       setState(() => selectedRows = change.applyTo(selectedRows)),
/// );
/// ```
///
/// See also:
///
///  * [MzTableSelection.selectAll], which sets this scope.
///  * [MzRowSelectionChange.applyTo], which resolves a select-all change into
///    an [MzSelectedRows] value.
enum MzSelectAllScope {
  /// Targets the rows the table shows, and those in its closed groups and tree
  /// branches where the delegate names them ([MzTableDelegate.hiddenRowKeys]).
  ///
  /// The change lists the keys of the enabled ones in
  /// [MzRowSelectionChange.selected]: rows that arrive later are not selected,
  /// and ticks of rows a filter hides stay.
  loaded,

  /// Targets every row of the underlying data source, including rows not yet
  /// loaded or on other pages.
  ///
  /// [MzRowSelectionChange.applyTo] produces an [MzSelectedRows.allExcept], so
  /// newly loaded rows are selected. The table reads no row for it: a disabled
  /// one never displays as selected, and the application that acts on every row
  /// leaves out those its own rule refuses.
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
/// Adds the [selected] keys and removes the [deselected] ones; replaces the
/// entire selection with [selected] when [only] is `true`; or starts from every
/// row except [allExcept]. A select-all names its [scope], a group checkbox its
/// [group].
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
  /// Defaults to an empty list. For a group checkbox ([group]) and a select-all
  /// ([scope]) this iterable reads the keys of the enabled rows from the table,
  /// those of closed groups and branches included
  /// ([MzTableDelegate.hiddenRowKeys]), as the caller iterates it; copy it to
  /// keep it. A key may come twice.
  final Iterable<Object> selected;

  /// The row keys requested to be deselected.
  ///
  /// Defaults to an empty list, and is read as [selected] is.
  final Iterable<Object> deselected;

  /// Whether every row not listed in [selected] should also be deselected.
  ///
  /// Defaults to `false`.
  final bool only;

  /// The keys left out of a request for every row of the data source
  /// ([MzSelectAllScope.all]), or `null` for other changes.
  final Set<Object>? allExcept;

  /// The [MzSelectAllScope] of a request to select or deselect all rows, or
  /// `null` for other changes.
  final MzSelectAllScope? scope;

  /// The user input mechanism that triggered this change, or `null` for
  /// changes constructed in code.
  final SelectionChangedCause? cause;

  /// Returns [rows] updated with this change, or [rows] unchanged when nothing
  /// changes.
  MzSelectedRows applyTo(MzSelectedRows rows) {
    if (allExcept case final except?) return MzSelectedRows.allExcept(except);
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
      ? 'MzRowSelectionChange.allExcept(${allExcept!.length}, $cause)'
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
  ///
  /// Needs a table that moves from cell to cell: with
  /// [MzTableNavigation.rows] no cell can be selected. Moving the cursor to the
  /// header, a group row, or a non-selectable column leaves the existing cell
  /// selection unchanged.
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
  ///
  /// The header select-all checkbox is worked out from the rows of the table
  /// again when this is another object, so keep the object while the selection
  /// and the rows that can be selected stay the same.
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

  /// Optional count of the rows of the whole data source that select-all may
  /// select in [MzSelectAllScope.all], where the table may not show them all.
  ///
  /// With it, the header select-all checkbox speaks for that many rows. When
  /// `null`, and in [MzSelectAllScope.loaded], it speaks for the enabled rows
  /// the table shows and those its closed groups and branches hide.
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

/// The rows of a table as [MzRowSelect] reads them: an enabled data row is
/// selectable, shown or hidden ([MzTableDelegate.hiddenRowKeys]).
@internal
typedef MzSelectionRows = ({
  int rowCount,
  bool Function(int index) selectable,
  Object Function(int index) keyAt,
  Iterable<int> Function(Iterable<Object> keys) placesOf,
  Iterable<Object> Function(int start, int end) hidden,
  int? itemRowCount,
});

/// Pure helper functions computing [MzRowSelectionChange] values and header
/// checkbox states for row selection.
@internal
abstract final class MzRowSelect {
  static const SelectionChangedCause _tap = SelectionChangedCause.tap;
  static const SelectionChangedCause _keys = SelectionChangedCause.keyboard;

  /// Returns whether the data row at [i] renders as selected (its key is
  /// selected and the row is enabled).
  static bool isSelectedAt(MzTableSelection s, MzSelectionRows rows, int i) {
    final selected = s.selected!;
    return !selected.isEmpty &&
        selected.contains(rows.keyAt(i)) &&
        rows.selectable(i);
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

  /// Returns the keys of all selectable rows from [from] to [to], either way.
  static Iterable<Object> keysBetween(MzSelectionRows rows, int from, int to) =>
      _keysOf(rows, first: math.min(from, to), last: math.max(from, to));

  static Iterable<Object> _keysOf(
    MzSelectionRows rows, {
    int first = 0,
    int? last,
  }) sync* {
    for (var i = first; i <= (last ?? rows.rowCount - 1); i++) {
      if (rows.selectable(i)) yield rows.keyAt(i);
    }
  }

  /// Returns the keys of the selectable rows from [start] up to [end], and of
  /// those that closed groups and branches among them hide.
  static Iterable<Object> keysUnder(
    MzSelectionRows rows,
    int start,
    int end,
  ) sync* {
    yield* _keysOf(rows, first: start, last: end - 1);
    yield* rows.hidden(start, end);
  }

  // The rows "select all" speaks for in the scope loaded.
  static Iterable<Object> _everyKey(MzSelectionRows rows) =>
      keysUnder(rows, 0, rows.rowCount);

  /// Returns the selection change produced by tapping the data row at [index],
  /// or `null` when the tap has no effect.
  static MzRowSelectionChange? tap(
    MzTableSelection s,
    MzSelectionRows rows,
    int index, {
    required bool checkbox,
    required int? anchor,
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
    required int? anchor,
  }) =>
      checkbox ||
      (s.selectOnTap != null &&
          !(shift &&
              anchor != null &&
              s.selectOnTap == MzRowClickSelect.desktop));

  /// Returns the tri-state header checkbox value over the rows "select all"
  /// selects, or over the [MzTableSelection.selectableRowCount] rows of the
  /// source: `false` for none selected, `true` for all, or `null` for partial
  /// selection.
  static bool? selectAllState(MzTableSelection s, MzSelectionRows rows) =>
      selectAllStateFrom(s, rows, const []).$1;

  /// Returns [selectAllState], and the first of those rows found that is not
  /// among the selection's keys. The rows [known] to be of them are asked
  /// first, to spare reading the others.
  static (bool?, Object?) selectAllStateFrom(
    MzTableSelection s,
    MzSelectionRows rows,
    List<Object> known,
  ) {
    final MzSelectedRows(:keys, :all) = s.selected!;
    final places = rows.placesOf(keys);
    if (s.selectableRowCount case final total? when s.selectAll == .all) {
      if (keys.length < total && places.any(rows.selectable)) {
        return (null, null);
      }
      // A disabled row is no row to select, listed or not.
      final refused = places.where((i) => !rows.selectable(i));
      final listed = keys.length - refused.length;
      if (listed == 0) return (all, null);
      return (listed < total ? null : !all, null);
    }
    // A row shown that the selection lists is looked for on the shorter side.
    final listed =
        keys.isNotEmpty &&
        ((keys.length < rows.rowCount
                ? places.any(rows.selectable)
                : _keysOf(rows).any(keys.contains)) ||
            rows.hidden(0, rows.rowCount).any(keys.contains));
    final open = known
        .followedBy(_everyKey(rows))
        .where((key) => !keys.contains(key))
        .firstOrNull;
    if (!listed) return (all && open != null, open);
    return (open == null ? !all : null, open);
  }

  /// Returns whether select-all has a row to select in [s] and [rows].
  static bool canSelectAll(MzTableSelection s, MzSelectionRows rows) =>
      s.mode == .multi &&
      switch (s.selectAll) {
        .loaded => _everyKey(rows).isNotEmpty,
        .all => s.selectableRowCount != 0,
      };

  /// Returns how many rows select-all selects in [s] and [rows].
  static int selectAllCount(MzTableSelection s, MzSelectionRows rows) =>
      switch (s.selectAll) {
        // A row shown in several groups counts once.
        .loaded => _everyKey(rows).toSet().length,
        .all => s.selectableRowCount ?? rows.itemRowCount ?? rows.rowCount,
      };

  // Every row of s's scope: in loaded by their keys, read as the app applies
  // the change.
  static MzRowSelectionChange _all(
    MzTableSelection s,
    MzSelectionRows rows,
    SelectionChangedCause cause,
  ) => MzRowSelectionChange(
    selected: s.selectAll == .loaded ? _everyKey(rows) : const [],
    allExcept: s.selectAll == .all ? const {} : null,
    scope: s.selectAll,
    cause: cause,
  );

  /// Returns the select-all change for Control/Command+A, or `null` when every
  /// row is already selected.
  static MzRowSelectionChange? selectAllRows(
    MzTableSelection s,
    MzSelectionRows rows,
  ) {
    final current = s.selected!;
    final held = switch (s.selectAll) {
      .loaded => selectAllState(s, rows) ?? false,
      .all => current.all && current.keys.isEmpty,
    };
    return held ? null : _all(s, rows, _keys);
  }

  /// Returns the change requested by tapping the header select-all checkbox
  /// that shows [value]: every row of its scope, or when they are selected,
  /// none of them.
  static MzRowSelectionChange toggleAll(
    MzTableSelection s,
    MzSelectionRows rows, {
    required bool? value,
  }) => !(value ?? false)
      ? _all(s, rows, _tap)
      : MzRowSelectionChange(
          deselected: s.selectAll == .loaded ? _everyKey(rows) : const [],
          only: s.selectAll == .all,
          scope: s.selectAll,
          cause: _tap,
        );
}

/// Stateful gesture coordinator tracking the row-selection Shift anchor and
/// dispatching [MzRowSelectionChange] callbacks for a table state.
@internal
class MzRowSelectionInput {
  /// Creates the row selection's input, whose ticks empty [ranges].
  MzRowSelectionInput([this.ranges]);

  /// The selected cells, if any were yet: they give way to an input that
  /// selects rows for their own sake, even one that changes none of them; not
  /// to a tap on a row's body, which selects its cell too.
  final ValueGetter<MzCellRangeController?>? ranges;

  // The row a Shift-range starts at.
  MzScreenPointer? _anchor;

  // Keys added during the current Shift+arrow range and its last endpoint.
  Set<Object> _added = <Object>{};
  Object? _extendedTo;

  void _anchorAt(MzTableDelegate delegate, int index) {
    _anchor = MzScreenPointer.at(delegate, index);
    // A Shift+arrow range starts over at a new anchor.
    _extendedTo = null;
    if (_added.isNotEmpty) _added = <Object>{};
  }

  /// Goes on with the keys that [newKeyOf] gives for those of the rows.
  void rekey(MzRowKeyChange newKeyOf) {
    _anchor = _anchor?.rekeyed(newKeyOf);
    _added = {for (final key in _added) newKeyOf(key)!};
    _extendedTo = newKeyOf(_extendedTo);
  }

  void _tick(
    MzTableSelection s,
    MzRowSelectionChange? change,
    SelectionChangedCause cause,
  ) {
    final changed = s.onChanged;
    if (changed == null) return;
    if (ranges?.call() case final cells? when !cells.isEmpty) {
      cells.clear();
      s.cellSelection?.onRangeChanged?.call(
        MzCellRangeChange(
          ranges: const [],
          widened: const [],
          columns: const {},
          cause: cause,
        ),
      );
    }
    if (change != null) changed(change);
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

  /// Whether a selection holds row [index] of [rows], as a row or by its cells:
  /// an enabled data row.
  static bool takesRowAt(
    MzTableDelegate rows,
    MzTableStyle? style,
    int index,
  ) => rows.rowKindAt(index).isRow && enabledAt(rows, style, index);

  final Paint _checkboxFill = Paint();
  final Paint _checkboxStroke = Paint()..style = PaintingStyle.stroke;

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
    mzPaintCheckbox(
      canvas,
      rect,
      mzCheckboxStyle(table.selection?.checkboxColumn?.style, theme),
      _checkboxFill,
      _checkboxStroke,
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
  /// at [index] is tapped: for its rows, shown or not.
  void selectGroup(MzSliverTable table, int index) {
    final rows = table.delegate;
    final group = rows.groupAt(index);
    if (group == null) return;
    Iterable<Object> keys() sync* {
      final (all, end) = (rowsOf(rows, table.style), mzGroupEnd(rows, index));
      yield* MzRowSelect.keysUnder(all, index, end);
    }

    final select = !(group.selected ?? false);
    _tick(
      table.selection!,
      MzRowSelectionChange(
        selected: select ? keys() : const <Object>[],
        deselected: select ? const <Object>[] : keys(),
        group: group.key,
        cause: SelectionChangedCause.tap,
      ),
      SelectionChangedCause.tap,
    );
  }

  /// Builds an [MzSelectionRows] view over [delegate] and [style].
  MzSelectionRows rowsOf(MzTableDelegate delegate, MzTableStyle? style) => (
    rowCount: delegate.rowCount,
    selectable: (i) => takesRowAt(delegate, style, i),
    keyAt: (i) => delegate.rowKey(i) ?? i,
    placesOf: (keys) => mzRowsOfKeys(
      delegate,
      keys.map((key) => (key, key is int ? key : -1)),
    ).map((at) => at.value),
    hidden: delegate.hiddenRowKeys,
    itemRowCount: delegate.itemRowCount,
  );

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
    final anchor = _anchor?.rowIn(d);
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
    if (checkbox) return _tick(s, change, .tap);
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
    _anchorAt(d, index);
    _tick(s, MzRowSelect.toggle(s, key, cause: .keyboard), .keyboard);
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
    var anchor = _anchor?.rowIn(delegate);
    if (anchor == null) _anchorAt(delegate, anchor = start);
    if (selection.mode != MzSelectionMode.multi) return null;
    final from = anchor;
    final current = selection.selected!;
    final (on, off, added) = (<Object>{}, <Object>{}, _added);
    if (_extendedTo case final ended?
        when ended == rows.keyAt(start) && added.every(current.contains)) {
      bool within(int i, int end) =>
          end >= from ? i >= from && i <= end : i <= from && i >= end;
      final step = landed >= start ? 1 : -1;
      for (var i = start; i != landed + step; i += step) {
        if (!rows.selectable(i)) continue;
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
      final range = MzRowSelect.keysBetween(rows, from, landed).toSet();
      off.addAll(added.where((k) => !range.contains(k)));
      added.removeAll(off);
      on.addAll(range.where((key) => !current.contains(key)));
      added.addAll(on);
    }
    final change = MzRowSelect.flip(
      selection,
      on,
      off,
      cause: SelectionChangedCause.keyboard,
    );
    final to = _extendedTo = rows.keyAt(landed);
    _tick(selection, change, .keyboard);
    return rows.selectable(landed) && (current.contains(to) || on.contains(to));
  }

  // The header checkbox, and what it was read from: the selected rows, the rows
  // stamp, the rule of the disabled rows and the scope.
  ({bool? value, bool enabled}) _allBox = _noBox;
  MzSelectedRows? _allOf;
  Object? _allFrom;

  // A row that was not among the selected keys then. It mostly still is not,
  // and else the row ticked last tells: the rows are read through only where
  // every one of them is ticked.
  Object? _allOpen;

  static const ({bool enabled, bool value}) _noBox = (
    value: false,
    enabled: false,
  );

  /// Returns the header checkbox: its tri-state value, and whether it has a row
  /// to select. The rows off screen are read again when [stamp] moves, as the
  /// table's other passes over them, and for another object of selected rows.
  ({bool? value, bool enabled}) selectAllBox(
    MzTableSelection? s,
    MzTableDelegate delegate,
    MzTableStyle? style, {
    required int stamp,
  }) {
    if (!(s?.checkboxColumn?.selectAll ?? false)) return _noBox;
    final from = (
      stamp,
      style?.row,
      s!.selectAll,
      s.mode,
      s.selectableRowCount,
    );
    if (_allFrom != from || !identical(_allOf, s.selected)) {
      final rows = rowsOf(delegate, style);
      final last = _anchor?.row ?? rows.rowCount;
      final (value, open) = MzRowSelect.selectAllStateFrom(s, rows, [
        if (_allFrom == from) ?_allOpen,
        if (last < rows.rowCount && rows.selectable(last)) rows.keyAt(last),
      ]);
      _allFrom = from;
      _allOf = s.selected;
      _allOpen = open;
      _allBox = (value: value, enabled: MzRowSelect.canSelectAll(s, rows));
    }
    return _allBox;
  }

  /// Returns whether Control/Command+A selects rows.
  bool selectAllEnabled(
    MzTableSelection? s,
    MzTableDelegate d,
    MzTableStyle? style,
  ) =>
      s != null &&
      s.selectsRows &&
      MzRowSelect.canSelectAll(s, rowsOf(d, style));

  /// Requests every row, as Control/Command+A does.
  void selectAllByKey(
    MzTableSelection s,
    MzTableDelegate d,
    MzTableStyle? style,
  ) => _tick(s, MzRowSelect.selectAllRows(s, rowsOf(d, style)), .keyboard);

  /// Toggles the select-all checkbox that shows [value] when
  /// [selectAllEnabled] is `true`.
  void toggleAll(
    MzTableSelection? s,
    MzTableDelegate d,
    MzTableStyle? style, {
    required bool? value,
  }) {
    if (!selectAllEnabled(s, d, style)) return;
    final rows = rowsOf(d, style);
    _tick(s!, MzRowSelect.toggleAll(s, rows, value: value), .tap);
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
      if (child is! RenderMzTableRow) return mzVisitPainted(child, visit);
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

    if (_rowsBox(context) case final box?) mzVisitPainted(box, visit);
    return covered ? null : _cellInRow(context, data, position);
  }

  bool _fillCancelled = false;
  bool _pressDisposed = false;

  /// Handles a primary pointer press on data row [index], initiating either a
  /// fill-handle drag or a cursor/range press.
  void rowPress(int index, BuildContext row, TapDragDownDetails d) {
    _fillCancelled = false;
    if (!MzRowGestureBuilder.pressesCells(_scope(row).table!)) return;
    if (MzTableHorizontalScroll.hitsScrollbarAt(row, d.globalPosition)) return;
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

  void _syncFillPreview({bool silent = false}) =>
      _fillPreview.update(_filled, silent: silent);

  // What a fill drag past its source covers, the source included.
  MzCellRange? get _filled {
    final fill = _fillDrag;
    if (fill == null || !fill.dragging) return null;
    final (:source, :to, dragging: _) = fill;
    final (top, bottom) = source.rows;
    if (to >= top && to <= bottom) return null;
    final from = to > bottom ? top : bottom;
    return MzCellRange(from, source.anchorColumn, to, source.focusColumn);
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
    stopPressScroll(cancelAnimation: false);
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
  void stopPressScroll({bool cancelAnimation = true}) {
    if (_pressScrollers case (final a, final b)) {
      a.stopAutoScroll(cancelAnimation: cancelAnimation);
      b.stopAutoScroll(cancelAnimation: cancelAnimation);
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
    stopPressScroll(cancelAnimation: !quiet);
    _pressAt = null;
    _pressRow = null;
    final fill = _fillDrag;
    _fillDrag = null;
    _syncFillPreview(silent: quiet);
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
      if (child is! RenderMzTableRow) return mzVisitPainted(child, visit);
      final rect = mzGlobalRectOf(child);
      if (child.role != MzTableRowRole.data || rect == null) return;
      final away = math.max(rect.top - position.dy, position.dy - rect.bottom);
      if (away < distance) (nearest, distance) = (child, away);
    }

    if (_rowsBox(context) case final box?) mzVisitPainted(box, visit);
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
    final handle = marks?.fillHandleOf(leaves, sol);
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

  void update(MzCellRange? next, {required bool silent}) {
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
