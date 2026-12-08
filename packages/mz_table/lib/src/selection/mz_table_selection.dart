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
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/selection/mz_checkbox_column.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';

// The app owns which rows are selected and hands them in as
// [MzSelectedRows], as a `DataRow` takes `selected`. A click, the checkbox
// column or select all reports the change it asks for as one
// [MzRowSelectionChange] through `onChanged`; the table keeps no copy and
// shows the rows the app passes back.

/// How many rows, cells or columns a selection may hold.
enum MzSelectionMode {
  /// None: the table selects nothing.
  none,

  /// At most one.
  single,

  /// Any number.
  multiple,
}

/// Which rows "select all" (Ctrl/Cmd+A, the checkbox column's header
/// checkbox) means; see `MzTableSelection.rows(selectAll:)`.
///
/// In both scopes select all is one [MzRowSelectionChange.allExcept]
/// change that reads no row (the table never walks the rows for it), and
/// the app, which owns the rows, applies it with
/// [MzRowSelectionChange.applyTo]. Rows a row style disables
/// (`MzRowStyle.enabled`) never show selected; for the app's own
/// selection to leave them out too, it gives `applyTo` its keys and its
/// own rule for which rows may be selected:
///
/// ```dart
/// onChanged: (change) => setState(
///   () => _selected = change.applyTo(
///     _selected,
///     keys: [for (final order in orders) order.id],
///     selectable: (id) => !locked.contains(id),
///   ),
/// ),
/// ```
enum MzSelectAllScope {
  /// The rows the app has now, and no other. With `applyTo(keys:)` the
  /// app's selection becomes exactly those keys (less the rows
  /// `selectable` refuses), so rows it loads later (a next page) come in
  /// unselected. Without `keys` it becomes "every row"
  /// ([MzSelectedRows.allExcept]), as in the [all] scope: an app that
  /// pages then has to leave its new rows out itself.
  loaded,

  /// Every row of the source, also rows not loaded yet or on other pages:
  /// the app's selection becomes "every row but these"
  /// ([MzSelectedRows.allExcept]), the exceptions being the rows of
  /// `applyTo(keys:)` that `selectable` refuses.
  all,
}

/// What a row click does to the row selection when
/// `MzTableSelection.rows(selectOnTap:)` sets it.
enum MzRowClickSelect {
  /// The click toggles the row; other rows stay selected.
  toggle,

  /// The click selects only that row.
  replace,

  /// Desktop list behavior: a click selects only that row, Ctrl/Cmd+click
  /// toggles it and keeps the others, Shift+click selects the rows from
  /// the last clicked row to it (Ctrl/Cmd+Shift+click adds them).
  desktop,
}

/// The rows one gesture asks to select and deselect: what a click, the
/// checkbox column or select all asks of the app through
/// `MzTableSelection.onChanged`, with its [cause].
///
/// Like `DataRow.onSelectChanged` (material/data_table.dart) it asks and
/// changes nothing; like `TextField.onSelectionChanged` it names the
/// [SelectionChangedCause]. [applyTo] gives the app's rows with the change
/// made, as `Checkbox.onChanged` gives the new value. A change is one of:
/// rows added ([selected]) and removed ([deselected]); exactly some rows
/// ([only]); or every row but some ([allExcept], select all, read by no
/// row of the table); or every row of a [group] (its group row's
/// checkbox).
@immutable
class MzRowSelectionChange {
  /// Creates a description of a row change.
  const MzRowSelectionChange({
    this.selected = const <Object>[],
    this.deselected = const <Object>[],
    this.only = false,
    this.allExcept,
    this.scope,
    this.group,
    this.cause,
  });

  /// The key of the group whose group row's checkbox asked for this
  /// change, or null.
  final Object? group;

  /// The row keys the change selects, read as the user acted (a value:
  /// iterating it reads no row), except a [group]'s: its rows are read
  /// from the table's delegate as the app iterates them, so the tap on a
  /// group's checkbox reads none.
  final Iterable<Object> selected;

  /// The row keys the change deselects.
  final Iterable<Object> deselected;

  /// Whether every row not in [selected] is deselected too.
  final bool only;

  /// With a value, every row but these is selected (select all, in
  /// either [scope]).
  final Set<Object>? allExcept;

  /// Which rows [allExcept] means: the rows the app has now
  /// ([MzSelectAllScope.loaded]) or every row of the source
  /// ([MzSelectAllScope.all]); null for other changes.
  final MzSelectAllScope? scope;

  /// What the user did; null for a change made in code (an app's own).
  final SelectionChangedCause? cause;

  /// [rows] with this change made; [rows] itself when nothing changes.
  ///
  /// Select all ([allExcept]) is the one change that names no row, so the
  /// app says which rows it means: [keys], the keys of the rows it has now,
  /// and [selectable], its own rule for which of them may be selected (the
  /// rows its row style disables are not; null: every row may). The rule
  /// is read on [keys] only, so select all with [selectable] and without
  /// [keys] throws an [ArgumentError]: there is no row to read it on. Both
  /// are read here, in the app's handler, never by the table. What each
  /// [scope] selects:
  /// - [MzSelectAllScope.loaded], the rows the app has now: exactly the
  ///   [keys] not in [allExcept] that [selectable] takes, so rows loaded
  ///   later come in unselected. Without [keys]: every row but
  ///   [allExcept].
  /// - [MzSelectAllScope.all], every row of the source, loaded or not:
  ///   every row but [allExcept] and the [keys] that [selectable] refuses
  ///   ([MzSelectedRows.allExcept]); a row the app loads later is
  ///   selected.
  ///
  /// An app whose [selectable] refuses rows gives
  /// `MzTableSelection.selectableRowCount` the count it takes, so the
  /// header checkbox shows all. Other changes name their rows and ignore
  /// [keys] and [selectable]: a click or a checkbox never selects a row
  /// the table shows disabled.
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

/// What the user may select in an `MzTable` or `MzSliverTable`
/// (`selection:`): rows ([MzTableSelection.rows]), cell ranges
/// ([MzTableSelection.cells]) or whole columns
/// ([MzTableSelection.columns]).
///
/// Selected rows follow `DataRow.selected` + `DataRow.onSelectChanged` and
/// `DataTable.onSelectAll` (material/data_table.dart): the app owns them,
/// the table shows [selected] and asks for other rows through
/// [onChanged].
///
/// ```dart
/// MzTable.builder(
///   rowCount: orders.length,
///   rowKey: (i) => orders[i].id,
///   columns: columns,
///   selection: MzTableSelection.rows(
///     selected: _selected,
///     onChanged: (change) =>
///         setState(() => _selected = change.applyTo(_selected)),
///     checkboxColumn: const MzCheckboxColumn(),
///   ),
/// )
/// ```
///
/// Cell ranges follow `TextSelection`'s base and extent: a press starts a
/// range, a drag or Shift+click or Shift+arrow extends it, Ctrl/Cmd+click
/// adds one, Ctrl/Cmd+A selects all, Ctrl/Cmd+Space selects the focused
/// cell's column. They are screen state, held by
/// `MzTableController.range` at their address, changed at once by the
/// input and reported through [onRangeChanged].
@immutable
class MzTableSelection with Diagnosticable {
  /// Selected rows: [selected] shows; a click ([selectOnTap]), the
  /// checkbox column and select all ask for a new selection through
  /// [onChanged]. Rows are named by the delegate's `rowKey` (their index
  /// without one).
  const MzTableSelection.rows({
    required MzSelectedRows this.selected,
    this.onChanged,
    this.checkboxColumn,
    this.mode = MzSelectionMode.multiple,
    this.selectOnTap = MzRowClickSelect.desktop,
    this.selectAll = MzSelectAllScope.loaded,
    this.checkboxShiftRange = false,
    this.selectableRowCount,
    this.cells,
  }) : range = false,
       columns = false,
       columnsOnly = false,
       onRangeChanged = null;

  /// Cell selection: one cell per press, and with [range] ranges of cells;
  /// with [columns] whole columns too. [mode] limits how many.
  const MzTableSelection.cells({
    this.range = true,
    this.columns = false,
    this.mode = MzSelectionMode.multiple,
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

  /// Whole columns only (the column header and Ctrl/Cmd+Space select
  /// them).
  const MzTableSelection.columns({
    this.mode = MzSelectionMode.multiple,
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

  /// The selected rows ([MzTableSelection.rows]); null for cell or column
  /// selection.
  final MzSelectedRows? selected;

  /// Default keyboard navigation enabled when a table turns on selection
  /// without explicit `navigation:` (kept on the settings object so unused
  /// selection tree-shakes `MzTableNavigation` and `MzTableKeys` out of bare
  /// web bundles).
  @internal
  MzTableNavigation get defaultNavigation => const MzTableNavigation.cells();

  /// Called when a click, the checkbox column or select all asks for
  /// other rows: the rows it selects and deselects, and its cause
  /// ([MzRowSelectionChange.applyTo] gives the new rows). Never called for
  /// a change the app made. Read when the user acts, so a new closure each
  /// build costs nothing.
  final ValueChanged<MzRowSelectionChange>? onChanged;

  /// The table's checkbox column, whose checkboxes select rows (its header
  /// checkbox every row); none when null.
  final MzCheckboxColumn? checkboxColumn;

  /// Whether Shift+click on a checkbox of the [checkboxColumn] sets every
  /// row from the last clicked row to it the way the clicked one goes.
  final bool checkboxShiftRange;

  /// How many rows, ranges, cells or columns may be selected.
  final MzSelectionMode mode;

  /// What a click on a row does to the selection; null: clicks select
  /// nothing (the checkbox column still does).
  final MzRowClickSelect? selectOnTap;

  /// Which rows select all (the header checkbox, Ctrl/Cmd+A) means: the
  /// rows the app has now, or every row of the source. Either way it is
  /// one [MzRowSelectionChange.allExcept] change that reads no row, which
  /// the app applies with its keys and its own rule for disabled rows
  /// ([MzRowSelectionChange.applyTo]; see [MzSelectAllScope]).
  final MzSelectAllScope selectAll;

  /// How many rows select all selects, when the table cannot count them
  /// itself: rows a row style disables (`MzRowStyle.enabled`) are not
  /// selected by select all, so the header checkbox shows all when this
  /// many rows are. Null: the table's rows
  /// (`MzTableDelegate.itemRowCount`, else `rowCount`).
  ///
  /// The header checkbox shows none, some or all from [selected] and this
  /// count alone, in O(1), as `ScrollView.semanticChildCount` is the
  /// app's count of what the view cannot count cheaply: it reads no row
  /// and looks up no key, so the app gives the keys of the rows it shows.
  final int? selectableRowCount;

  /// Whether presses and keys make ranges of cells (else single cells).
  final bool range;

  /// Whether whole columns are selected (the header, Ctrl/Cmd+Space).
  final bool columns;

  /// Whether only whole columns are (no cells).
  final bool columnsOnly;

  /// The user changed the ranges or the selected columns.
  final ValueChanged<MzCellRangeChange>? onRangeChanged;

  /// Cells selected beside these rows ([MzTableSelection.rows]): an
  /// [MzTableSelection.cells] (or `.columns`), so a table selects rows (a
  /// click, the checkbox column, the keys) and cells (a press, a drag, a
  /// Shift+click) at once; the keys (Space, Shift+arrow in row focus,
  /// Ctrl/Cmd+A) act on the rows. Null: rows alone.
  final MzTableSelection? cells;

  /// Whether this selects rows.
  bool get selectsRows => selected != null;

  /// The selection that holds the cell settings ([range], [columns],
  /// [mode] of the cells, [onRangeChanged]): this one, or the [cells]
  /// beside the rows; null for rows alone.
  MzTableSelection? get cellSelection => selectsRows ? cells : this;

  /// Whether cells are selected (by this selection, or by the [cells]
  /// beside its rows), not only whole columns.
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

/// The rows of one table as row selection reads them: pure reads of the
/// delegate and the row styles, made by the table at event time.
@internal
typedef MzSelectionRows = ({
  int rowCount,
  bool Function(int index) isDataRow,
  bool Function(int index) enabled,
  Object Function(int index) keyAt,
  int? Function(Object key) indexOf,
  int? itemRowCount,
});

/// What a row selection asks for: pure functions of (settings, rows,
/// input), as `DataTable` computes `onSelectAll` from its rows. Each
/// returns the change to report, or null when nothing changes.
@internal
abstract final class MzRowSelect {
  static const _tap = SelectionChangedCause.tap;
  static const _keys = SelectionChangedCause.keyboard;

  /// Whether the data row at [i] shows selected: the app's rows hold
  /// its key and it is enabled.
  static bool isSelectedAt(MzTableSelection s, MzSelectionRows rows, int i) {
    final selected = s.selected!;
    return !selected.isEmpty &&
        selected.contains(rows.keyAt(i)) &&
        rows.enabled(i);
  }

  /// Rows [on] selected and [off] deselected: only the rows that flip.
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

  /// Exactly the rows [keys] (single mode the last, none mode none).
  static MzRowSelectionChange? replace(
    MzTableSelection s,
    Iterable<Object> keys, {
    SelectionChangedCause cause = _tap,
  }) {
    final next = switch (s.mode) {
      MzSelectionMode.none => const <Object>{},
      MzSelectionMode.single => {if (keys.isNotEmpty) keys.last},
      MzSelectionMode.multiple => keys.toSet(),
    };
    final current = s.selected!;
    if (!current.all &&
        current.keys.length == next.length &&
        next.every(current.keys.contains)) {
      return null;
    }
    return MzRowSelectionChange(selected: next, only: true, cause: cause);
  }

  /// The row keyed [key] flipped, within the mode.
  static MzRowSelectionChange? toggle(
    MzTableSelection s,
    Object key, {
    SelectionChangedCause cause = _tap,
  }) {
    final on = !s.selected!.contains(key);
    return switch (s.mode) {
      MzSelectionMode.none => null,
      MzSelectionMode.single => replace(s, [if (on) key], cause: cause),
      MzSelectionMode.multiple =>
        on
            ? flip(s, [key], const [], cause: cause)
            : flip(s, const [], [key], cause: cause),
    };
  }

  /// Every row of [keys] selected (or deselected), within the mode.
  static MzRowSelectionChange? setRows(
    MzTableSelection s,
    Iterable<Object> keys, {
    required bool selected,
  }) => switch (s.mode) {
    MzSelectionMode.multiple =>
      selected ? flip(s, keys, const []) : flip(s, const [], keys),
    MzSelectionMode.single when selected =>
      keys.isEmpty ? null : replace(s, [keys.last]),
    MzSelectionMode.none when selected => null,
    MzSelectionMode.single || MzSelectionMode.none =>
      keys.any(s.selected!.contains) ? replace(s, const []) : null,
  };

  /// The keys of the enabled data rows from the row keyed [anchor] to the
  /// row at [index], both included.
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

  /// What a tap on the data row at [index] asks for. [checkbox] is a tap
  /// on the checkbox column; [anchor] is the key of the row the last
  /// click selected from. The new anchor is the tapped row's key.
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
          s.mode == MzSelectionMode.multiple &&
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

  /// Whether a tap with these keys moves the anchor (a Shift+click
  /// extends from the old one).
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

  /// The rows select all selects: the app's count, else the table's rows.
  static int selectableCount(MzTableSelection s, MzSelectionRows rows) =>
      s.selectableRowCount ?? rows.itemRowCount ?? rows.rowCount;

  /// Maximum number of loaded rows scanned to compute the exact intersection
  /// of `selected.keys` with the current page's row keys for
  /// [MzSelectAllScope.loaded]. Larger unpaged tables keep O(1) header state.
  static const int _exactScanLimit = 1000;

  /// What the header checkbox shows: none (false), all (true) or some (null).
  ///
  /// For [MzSelectAllScope.loaded] tables up to [_exactScanLimit] rows (such as
  /// paged tables where [MzSelectedRows.keys] may include keys from other
  /// pages), intersects `selected.keys` with the loaded data rows' keys so a
  /// page with 0 selected rows shows unchecked. For larger datasets or
  /// [MzSelectAllScope.all], falls back to O(1) key-count comparison.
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
      return count >= selectable ? false : null;
    }
    return count >= selectable ? true : null;
  }

  /// Whether select all can act: multiple selection, with rows to select.
  static bool canSelectAll(MzTableSelection s, MzSelectionRows rows) =>
      s.mode == MzSelectionMode.multiple &&
      (s.selectableRowCount != null
          ? s.selectableRowCount! > 0
          : s.selectAll == MzSelectAllScope.all ||
                (rows.itemRowCount ?? rows.rowCount) > 0);

  /// Select all in [s]'s scope: every row but none, read by no row (the
  /// app resolves it; rows a row style disables stay unselected wherever
  /// the table reads a row).
  static MzRowSelectionChange _all(
    MzTableSelection s,
    SelectionChangedCause cause,
  ) => MzRowSelectionChange(
    allExcept: const <Object>{},
    scope: s.selectAll,
    cause: cause,
  );

  /// What select all from the keys (Ctrl+A) asks for with row selection:
  /// every row ([_all]), O(1); null when every row is selected already.
  static MzRowSelectionChange? selectAllRows(MzTableSelection s) {
    final current = s.selected!;
    if (current.all && current.keys.isEmpty) return null;
    return _all(s, _keys);
  }

  /// What the header checkbox asks for: every row ([_all]), or none when
  /// it shows all; O(1), it reads no row.
  static MzRowSelectionChange toggleAll(
    MzTableSelection s,
    MzSelectionRows rows,
  ) => (selectAllState(s, rows) ?? false)
      ? const MzRowSelectionChange(only: true, cause: _tap)
      : _all(s, _tap);
}

/// A table's row selection input: the anchor a Shift+click extends from
/// (screen state, as `TextSelection.baseOffset` is the base a Shift+click
/// extends), and the change a tap, the checkbox column or the header
/// checkbox asks for, read from the table's rows at event time through the
/// pure [MzRowSelect] and reported through `MzTableSelection.onChanged`.
///
/// The table's State keeps one and calls it from its pointer input, as
/// `EditableTextState` keeps a `TextSelectionGestureDetectorBuilder`. It
/// holds the anchor only; the selected rows are the app's.
@internal
class MzRowSelectionInput {
  /// The key of the row a click (or Space) last selected from, with the
  /// index it had then.
  Object? _anchor;
  int? _anchorIndex;

  /// The rows the keys' Shift+arrow range asked selected (the rows
  /// selected before it stay as they were), and the row its last step
  /// ended on: the gesture's own record, as a drag holds what it picked
  /// up, never a copy of the app's selection. A step from where the last
  /// one ended, while the app's rows still hold the added ones, walks
  /// only the rows between the two ends.
  Set<Object> _added = <Object>{};
  Object? _extendedTo;

  /// A new anchor starts a new Shift+arrow range.
  void _restart() {
    _extendedTo = null;
    if (_added.isNotEmpty) _added = <Object>{};
  }

  void _anchorAt(MzTableDelegate delegate, int index) {
    _anchor = delegate.rowKey(index) ?? index;
    _anchorIndex = index;
    _restart();
  }

  /// Whether data row [index] is enabled by [style] (a disabled row is
  /// never shown or reported selected).
  static bool enabledAt(MzTableStyle? style, int index) =>
      style?.row?.call(index)?.enabled ?? true;

  /// The checkbox of the checkbox column's cell of [row] of [table], in
  /// [theme], selected by this input: painted by the row (no widget per
  /// cell), as `DataTable` shows one per row.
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

  /// Whether group rows of [table] show a checkbox: it selects several
  /// rows with a checkbox column.
  static bool groupCheckboxesOf(MzSliverTable table) {
    final selection = table.selection;
    return selection != null &&
        selection.selectsRows &&
        selection.mode == MzSelectionMode.multiple &&
        selection.checkboxColumn != null;
  }

  /// A tap on the checkbox of the group row at [index] of [table]: one
  /// change naming the group ([MzRowSelectionChange.group]) that asks for
  /// its rows (none of them when all are selected, `MzTableGroup.selected`)
  /// through `MzTableSelection.onChanged`. The rows are the enabled data
  /// rows the delegate has under the group row, read only as the app
  /// iterates them (`applyTo` does), so the tap reads no row of the group;
  /// a folded group has none there, and the app selects its rows by the
  /// group's key.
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
        if (kind.isRow && MzRowSelectionInput.enabledAt(style, i)) {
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

  /// The rows of [delegate] as row selection reads them, at event time.
  MzSelectionRows rowsOf(MzTableDelegate delegate, MzTableStyle? style) {
    Object keyAt(int index) => delegate.rowKey(index) ?? index;
    return (
      rowCount: delegate.rowCount,
      isDataRow: (i) => delegate.rowKindAt(i).isRow,
      enabled: (i) => enabledAt(style, i),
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
        return null;
      },
      itemRowCount: delegate.itemRowCount,
    );
  }

  /// Whether the data row at [index] shows selected.
  bool isSelectedAt(
    MzTableSelection? selection,
    MzTableDelegate delegate,
    MzTableStyle? style,
    int index,
  ) =>
      selection != null &&
      selection.selectsRows &&
      MzRowSelect.isSelectedAt(selection, rowsOf(delegate, style), index);

  /// A tap on the data row at [index] ([checkbox]: on its checkbox), with
  /// these keys held: reports the change it asks for and moves the anchor.
  void tap(
    MzTableSelection? s,
    MzTableDelegate d,
    MzTableStyle? style,
    int index, {
    required bool checkbox,
    required bool shift,
    required bool command,
  }) {
    if (s == null || !s.selectsRows || !enabledAt(style, index)) return;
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

  /// A Shift+arrow moved the keyboard from the data row at [start] to
  /// [landed]: in multiple mode the rows from the anchor to [landed] are
  /// asked selected, and the rows this range added that it no longer
  /// covers deselected (rows selected before it stay), as lists and
  /// spreadsheets do (as in the 1.x table). An anchor whose row went
  /// gives way to [start]. Returns whether [landed] is asked selected, or
  /// null outside multiple mode.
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
    if (selection.mode != MzSelectionMode.multiple) return null;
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

  /// What the header checkbox shows (O(1)); false without row selection.
  bool? selectAllValue(
    MzTableSelection? selection,
    MzTableDelegate delegate,
    MzTableStyle? style,
  ) {
    if (selection == null || !selection.selectsRows) return false;
    return MzRowSelect.selectAllState(selection, rowsOf(delegate, style));
  }

  bool selectAllEnabled(
    MzTableSelection? s,
    MzTableDelegate d,
    MzTableStyle? style,
  ) =>
      s != null &&
      s.selectsRows &&
      MzRowSelect.canSelectAll(s, rowsOf(d, style));

  void toggleAll(MzTableSelection? s, MzTableDelegate d, MzTableStyle? style) {
    if (selectAllEnabled(s, d, style)) {
      s!.onChanged?.call(MzRowSelect.toggleAll(s, rowsOf(d, style)));
    }
  }
}

/// The press on a table's data cells (§2.10), a part of the rows'
/// gestures (`MzRowGestureBuilder`): a press puts the cursor on its cell
/// and starts a range, its drag grows the range (or drags the fill
/// handle) across the rows, and held at an edge it scrolls the rows and
/// the columns. As `TextSelectionGestureDetectorBuilder` drags a text
/// selection, it reads the table from the pressed row's scope as the
/// user acts and asks the table's keys to move the cursor and the range.
@internal
mixin MzCellRangePress {
  /// The table's own actions the gestures call (its keys).
  MzRowGestureBuilderDelegate get delegate;

  /// The id of the column under [local] in the row shape [row].
  Object? columnAt(BuildContext row, Offset local);

  static MzTableScope _scope(BuildContext context) =>
      MzTableScope.eventOf(context);

  /// The global rect of the table on screen, or null before its layout.
  static Rect? _tableViewport(BuildContext row) =>
      MzRowGestureBuilder.tableOf(row)?.globalViewport;

  /// The render object of the rows' list above the row [row], whose rows
  /// a drag held past them reaches.
  static RenderObject? _rowsBox(BuildContext row) =>
      row.findAncestorRenderObjectOfType<RenderSliver>();

  /// The global rect of the data rows on screen (from the first whole one,
  /// under the pinned header and rows, to the table's end), or null.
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

  /// The global rect of the body (between the pinned regions), or null.
  static Rect? _bodyViewport(BuildContext row) => mzBodyViewport(
    _tableViewport(row),
    _scope(row).plan,
    rtl: Directionality.of(row) == TextDirection.rtl,
  );

  /// The shown data row under the global [position] (its index) and the
  /// column of its cell there (in row focus, the first column anywhere on
  /// the row), looked up in the table's laid-out rows, O(visible), never by
  /// a hit test of the whole view (the 1.x table's SIZE-8): a pinned row (the
  /// header, a band, the filter row, a pinned group row) over it there
  /// takes the pointer, as it paints over it. [context] is a row of the
  /// table.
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

  /// A primary press on the data row at [index] (its tap's down, in the
  /// gesture arena): the cursor moves to the pressed cell and a range
  /// starts there (Shift extends it, Ctrl/Cmd adds one). The tap that may
  /// follow is the same recognizer's (the row's tap), a right click or a
  /// long press the menu's: one path per pointer action.
  void rowPress(int index, BuildContext row, TapDragDownDetails d) {
    _fillCancelled = false;
    if (!MzRowGestureBuilder.pressesCells(_scope(row).table!)) return;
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

  /// A press on [row] dragged across the data rows, once its drag won the
  /// arena over the scrolls: the range grows to the cell under the
  /// pointer.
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

  /// Held at an edge, the rows and the columns scroll (§2.11).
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

  /// The active fill-handle drag target range while dragging, or null.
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

  /// Clamps an active fill-handle drag target row to `0 .. rowCount - 1`
  /// when the table shrinks while the source range stays valid.
  void clampFillDragTo(int rowCount, {bool silent = false}) {
    final fill = _fillDrag;
    if (fill == null || rowCount <= 0) return;
    final clamped = fill.to.clamp(0, rowCount - 1);
    if (clamped == fill.to) return;
    _fillDrag = (source: fill.source, to: clamped, dragging: fill.dragging);
    _syncFillPreview(silent: silent);
  }

  /// Disposes press drag resources.
  void disposePress() {
    _pressDisposed = true;
    _pressAt = null;
    _pressRow = null;
    _fillDrag = null;
    stopPressScroll();
    _fillPreview.dispose();
  }

  /// Whether a fill-handle drag is active.
  bool get isDraggingFill => _fillDrag?.dragging ?? false;

  /// The source range of an active fill-handle press or drag, or null.
  MzCellRange? get fillDragSource => _fillDrag?.source;

  /// Cancels an active fill-handle drag (e.g. on Escape); returns whether one
  /// was active.
  bool cancelFillDrag({bool silent = false}) {
    if (!isDraggingFill) return false;
    _fillCancelled = true;
    rowPressDragEnd(null, silent: silent);
    return true;
  }

  /// Stops a press's edge scroll.
  void stopPressScroll() {
    if (_pressScrollers case (final a, final b)) {
      a.stopAutoScroll();
      b.stopAutoScroll();
    }
  }

  /// The press's drag over [cell] (its row and column).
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

  /// The press's drag ended ([details]) or was cancelled (null): a fill
  /// handle's drag reports its fill (`MzTableEditing.onFill`) as it ends.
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

  /// Where a press's drag is now, and the row it pressed (whose recognizer
  /// holds the drag), while it lasts, as `ScrollableState` holds its
  /// `Drag`.
  Offset? _pressAt;
  BuildContext? _pressRow;

  /// The pressed row, while its drag lasts and it is mounted.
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

  /// The fill handle's drag: the range it fills from and the row the
  /// pointer is over, while the press that took the handle drags, as
  /// `ScrollableState` holds its `Drag` while a drag lasts.
  ({MzCellRange source, int to, bool dragging})? _fillDrag;

  /// The range whose fill handle a press at the global [position] on the
  /// data row [row] at [index] is on (within
  /// `MzCursorRangeMarks.fillHandleReach` of the bottom trailing corner of
  /// the range the rows paint the handle on,
  /// `MzCursorRangeMarks.fillHandleOf`), or null.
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

// The selection values an app hands a table: the selected rows (some keys,
// or all rows but some).

/// The rows a table shows as selected, the app's data, as a `DataRow`
/// takes `selected`: some row keys, or every row of the source except
/// some ([MzSelectedRows.allExcept], "select all" over rows not loaded
/// yet, as mz_collection's `SelectionManager.selectAllExcept` keeps it).
///
/// The table reads it as it builds and keeps no copy: to show other rows,
/// the app passes new ones (`MzRowSelectionChange.applyTo` makes them).
@immutable
class MzSelectedRows {
  /// The rows keyed [keys].
  const MzSelectedRows([this.keys = const {}]) : all = false;

  /// Every row of the source except those keyed [keys].
  const MzSelectedRows.allExcept([this.keys = const {}]) : all = true;

  const MzSelectedRows._(this.all, this.keys);

  /// No row.
  static const MzSelectedRows none = MzSelectedRows();

  /// Whether every row is selected except [keys].
  final bool all;

  /// The selected row keys, or with [all] the rows left out.
  final Set<Object> keys;

  /// Whether the row keyed [key] is selected.
  bool contains(Object key) => all != keys.contains(key);

  /// Whether no row is selected.
  bool get isEmpty => !all && keys.isEmpty;

  /// These rows with [added] put into [keys] (none of them is in it) and
  /// [removed] taken out of them (all of them are): the keys stay and the
  /// flips are added ([_MzEditedKeys]), so a click on one row of 100,000
  /// selected rows copies no set.
  @internal
  MzSelectedRows edit(Set<Object> added, Set<Object> removed) =>
      MzSelectedRows._(all, _MzEditedKeys.edit(keys, added, removed));

  /// Equal rows: the same kind and keys (a set comparison, which reads
  /// every key of two equal sets; the same object reads none), as
  /// `TextSelection` is a value. For the app: the table never compares
  /// rows (a new `MzTableSelection` is new settings, by identity).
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

/// The keys of rows selected from other rows by a few flips: [_base] (not
/// copied) with [_added] put in and [_removed] taken out, so that a click
/// on one row of 100,000 selected rows copies no set. An edit copies the
/// flips only; the flips stay fewer than the square root of the base's
/// size, and the edit that would pass it makes a set of its own, paid for
/// by the edits before it. Unmodifiable, as the keys of [MzSelectedRows].
final class _MzEditedKeys extends SetBase<Object> {
  _MzEditedKeys(this._base, this._added, this._removed);

  /// [keys] with [added] (none of them in [keys]) put in and [removed]
  /// (all of them in [keys]) taken out.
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
