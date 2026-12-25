import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart' show MzDismissIntent;
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/cells/mz_cell_tooltips.dart';
import 'package:mz_table/src/clipboard/mz_table_clipboard.dart';
import 'package:mz_table/src/clipboard/mz_table_clipboard_actions.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart'
    show MzColumnDialogBuilder;
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_width.dart';
import 'package:mz_table/src/columns/mz_column_width_solve.dart';
import 'package:mz_table/src/context_menu/mz_table_context_menu.dart';
import 'package:mz_table/src/editing/mz_cell_editors.dart'
    show MzCellEditorKind;
import 'package:mz_table/src/editing/mz_table_edit_actions.dart';
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/editing/mz_table_text_input.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/header/mz_header_keys.dart';
import 'package:mz_table/src/header/mz_table_header.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/navigation/mz_cell_moves.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/navigation/mz_table_navigation.dart';
import 'package:mz_table/src/navigation/mz_table_tab_stop.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_swiping.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/selection/mz_selection_resolution.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/selection/mz_table_selection_keys.dart';
import 'package:mz_table/src/sorting/mz_table_sorting.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';

/// The keys of a table: its [Shortcuts] and one [Action] per intent over
/// its focus node, the cursor moves, the cell ranges, the clipboard and
/// the context menu.
///
/// Follows `EditableText`: one overridable action per intent
/// (`Action.overridable`), made once and reading the current widget when
/// called. The rows in view, a cell's rect and a reveal come from its
/// table ([view]), as `ScrollAction` reads its `Scrollable`'s position. It
/// reports only
/// from its input handlers. [builder] gets the overlay box over the
/// table's visible part (null when it takes no keys).
///
/// A built-in action whose key should go on (Tab past the last cell,
/// Escape with nothing to cancel) is not enabled, so the key goes up.
@internal
class MzTableKeys extends StatefulWidget {
  /// Creates an [MzTableKeys] representing the keys of a table of [delegate]'s
  /// rows in [plan]'s columns.
  const MzTableKeys({
    required this.delegate,
    required this.plan,
    required this.columnsWidth,
    required this.controller,
    required this.view,
    required this.focusNode,
    required this.policy,
    required this.generation,
    required this.rowOf,
    required this.builder,
    super.key,
    this.style,
    this.navigation,
    this.selection,
    this.clipboard,
    this.contextMenuBuilder,
    this.contextMenuAnimationStyle,
    this.columnMenu = false,
    this.columnResizing = false,
    this.onColumnMenuKey,
    this.columnDialog,
    this.swiping,
    this.editing,
    this.filterRow = false,
    this.filterBoxOf,
    this.autofocus = false,
    this.groups = false,
    this.groupsStick = false,
    this.tree = false,
    this.onFold,
    this.onEnterDetail,
    this.onStrip,
    this.geometry,
    this.header,
    this.sorting,
    this.rowSelection,
    this.focusOutline,
    this.onTip,
  });

  /// Whether the table takes the focus without [navigation], for the keys
  /// that resize a column.
  final bool columnResizing;

  /// The table's columns.
  final MzColumnPlan plan;

  /// The table's row selection input (the anchor a click and the keys
  /// share), or null: Space and Shift+arrow on rows go through it.
  final MzRowSelectionInput? rowSelection;

  /// The table's outline while it holds the keyboard with no focused cell
  /// (WCAG 2.4.7), or null: it paints inside the keys' box, which covers
  /// the visible part, so the box stays the overlay's own child.
  final Widget? focusOutline;

  /// Shows a tip at its cell; with `null` dismisses any active or waiting
  /// tooltip, as an edit starts or a cell is clicked to edit.
  final ValueChanged<MzCellTip?>? onTip;

  /// The width the table's rows lay out at now; null before its first
  /// layout.
  final ValueGetter<double?> columnsWidth;

  /// The solved columns at [columnsWidth], or null before first layout.
  MzColumnSolution? get solvedColumns => switch (columnsWidth()) {
    final w? when w.isFinite => plan.solve(w),
    _ => null,
  };

  /// The table's column tree, whose collapsible groups the header's
  /// cursor reaches ([MzHeaderKeys]).
  List<MzColumnNode> get columns => plan.columns;

  /// The table's header, which the cursor reaches from the first row;
  /// null for none.
  final MzTableHeader? header;

  /// The table's sorting: Enter on a header cell sorts its column.
  final MzTableSorting? sorting;

  /// The rows' merged cells: the keys pass over the cells a span covers.
  final MzCellGeometry? geometry;

  /// Left / Right on the focused cell of a row that opens (a group row, a tree
  /// branch, a detail row), or Enter and Space on a group row: whether the
  /// table opens (`expand` true), closes (false) or flips (null) the row at
  /// `row` from its cell of `column`, doing it when `run`.
  ///
  /// The key then folds the row instead of moving, as a tree view's arrows do.
  final bool Function(
    int row,
    Object column, {
    required bool? expand,
    required bool run,
  })?
  onFold;

  /// Down (or Tab past the last cell) from the data row at `row` whose
  /// detail area shows controls, Up from the row after it: whether the
  /// focus goes to the area's first control (its `last` one), moving it
  /// there when `run`.
  final bool Function(int row, {required bool last, required bool run})?
  onEnterDetail;

  /// Enter or Space on the header of a minimized column's strip: whether the
  /// strip opens its column, opening it when `run`.
  ///
  /// The header's arrows stop at strips while it is set.
  final bool Function(Object column, {required bool run})? onStrip;

  /// Whether the table has group rows (`MzTableGrouping`): the plain moves
  /// stop at them, and they hold the focus as a row.
  final bool groups;

  /// Whether the group rows stick under the header as their rows scroll
  /// by (`MzTableGrouping.pinned`): the first key may land on one.
  final bool groupsStick;

  /// Whether the rows are a tree (`MzTableTree`): Left and Right in row
  /// focus walk to a row's parent and first child.
  final bool tree;

  /// The table's rows.
  final MzTableDelegate delegate;

  /// The shown leaf columns in the order they show at the table's width
  /// (`MzColumnPlan.displayLeavesAt`: the pinned ones at their edges), as
  /// the rows lay them out: what the cursor, Tab, the header keys and the
  /// ranges walk.
  List<MzColumn> get leaves =>
      plan.displayLeavesAt(columnsWidth() ?? double.infinity);

  /// The table's row styles: a disabled row takes no focus.
  final MzTableStyle? style;

  /// The table's keys, or null for none.
  final MzTableNavigation? navigation;

  /// What the user may select.
  final MzTableSelection? selection;

  /// The clipboard keys.
  final MzTableClipboard? clipboard;

  /// The context menu.
  final MzTableContextMenuBuilder? contextMenuBuilder;

  /// How the context menu opens and closes: a popup menu's timing when
  /// null, at once with [AnimationStyle.noAnimation] (as
  /// `PopupMenuButton.popUpAnimationStyle`).
  final AnimationStyle? contextMenuAnimationStyle;

  /// Whether the table has a column menu, which opens through the same
  /// anchor ([MzTableMenuAnchor.openColumnMenu]).
  final bool columnMenu;

  /// The context menu key (or Shift+F10) on a header cell, or on a body
  /// cell without a context menu: opens the column menu of that column,
  /// given its id and a fallback anchor (global), as a focused header
  /// cell's key did ([MzHeaderKeys.openColumnMenuByKey]).
  final void Function(Object column, Offset at)? onColumnMenuKey;

  /// Builds the column chooser the column menu opened from the table as
  /// it is, in the same anchor
  /// ([MzTableMenuAnchor.openColumnDialog]); null without a column menu.
  final MzColumnDialogBuilder? columnDialog;

  /// The rows' swipe actions, which the context menu offers too.
  final MzRowSwiping? swiping;

  /// The table's editors and what they report; null for none.
  final MzTableEditing? editing;

  /// Whether the table shows a filter row: its boxes are in the table's
  /// one Tab stop, with or without [navigation].
  final bool filterRow;

  /// The first focus node of column `columnId`'s filter box, when the
  /// filter row shows one (Up from the first row goes into it).
  final FocusNode? Function(Object columnId)? filterBoxOf;

  /// The table's controller (the app's, else the table's own).
  final MzTableController controller;

  /// The table these keys are of: its rows in view, cells and reveals.
  final MzTableViewClient view;

  /// The table's focus node (the app's, else the table's own).
  final FocusNode focusNode;

  /// The table's Tab order, the same object for the table's life (its
  /// rows' sliver follows it too).
  final MzTableTraversalPolicy policy;

  /// Whether the table takes the focus as it mounts.
  final bool autofocus;

  /// The rows stamp: a paste that answers after it moved is dropped.
  final int generation;

  /// The row of a pointer now, or with `standIn` the row showing its
  /// focus while it is gone: the table's one row search (A7), kept for the
  /// pointer and the rows stamp (contract rule 6).
  final int? Function(MzScreenPointer at, {bool standIn, bool live}) rowOf;

  /// The table under the keys' box.
  final Widget Function(BuildContext context, Widget? keys) builder;

  @override
  State<MzTableKeys> createState() => MzTableKeysState();
}

/// The State of [MzTableKeys]: the traversal policy and the input
/// handlers the table's pointer input calls (as `TextField` calls its
/// `EditableTextState` through a `GlobalKey`), with its role parts mixed
/// in as `EditableTextState`'s are: editing ([MzTableEditActions]), the
/// selection ([MzTableSelectionKeys]), the text input client
/// ([MzTableTextInput]), the clipboard ([MzTableClipboardActions]), the
/// menu anchor ([MzTableMenuAnchor]) and the header's keys
/// ([MzHeaderKeys]).
@internal
class MzTableKeysState extends State<MzTableKeys>
    with
        TextInputClient,
        MzTableClipboardActions,
        MzTableEditActions,
        MzTableSelectionKeys,
        MzTableTextInput,
        SingleTickerProviderStateMixin,
        MzTableMenuAnchor,
        MzHeaderKeys {
  // The cursor and the draft, which the open edit is read from, and the
  // ranges, which take their rows.
  late Listenable _screen;

  @override
  void initState() {
    super.initState();
    widget.policy.home = widget.focusNode;
    _follow(widget.controller);
  }

  @override
  void didUpdateWidget(MzTableKeys oldWidget) {
    super.didUpdateWidget(oldWidget);
    widget.policy.home = widget.focusNode;
    if (!identical(widget.controller, oldWidget.controller)) {
      oldWidget.controller.cursor.removeListener(cursorChanged);
      _follow(widget.controller);
    }
    // New rows (the rows stamp moved: a new delegate's or a notifying
    // one's): a cursor code made active on a row the old rows did not have
    // (added and activated in one turn) starts its draft now, as the
    // cursor's listener would have (cursorChanged seeds only a cell the
    // draft does not hold yet). The table's State has already dropped a
    // draft the new rows or columns took away (its didUpdateWidget).
    if (widget.generation != oldWidget.generation) {
      widget.controller.draft.whileBuilding(cursorChanged);
    }
  }

  void _follow(MzTableController controller) {
    controller.cursor.addListener(cursorChanged);
    final MzTableController(:cursor, :draft, :range) = controller;
    _screen = Listenable.merge([cursor, draft, range]);
  }

  @override
  void dispose() {
    widget.controller.cursor.removeListener(cursorChanged);
    if (identical(widget.policy.home, widget.focusNode)) {
      widget.policy.home = null;
    }
    super.dispose();
  }

  /// Returns whether row [index] takes the focus (an enabled data row).
  @override
  bool rowEnabled(int index) =>
      widget.delegate.isRowEnabled(index) &&
      (widget.style?.row?.call(index)?.enabled ?? true);

  // The rows a page key moves by: the rows that show between the pinned
  // rows (the first one whole, the last perhaps in part), as the 1.x table's
  // `pageRows`.
  int get _pageRows {
    final range = widget.view.rowsInView;
    return range == null ? 10 : math.max(1, range.last - range.first + 1);
  }

  // The first row in view, where the first key enters.
  int get _firstRowInView => widget.view.rowsInView?.first ?? 0;

  // The topmost row the viewport shows: the first row in view, or, with
  // sticking group rows, the outermost one stuck at the top: that of the
  // section of the row there (`MzTableDelegate.groupRowOf`).
  int get _topRowShown {
    if (!widget.groups || !widget.groupsStick) return _firstRowInView;
    final rows = widget.delegate;
    var top = widget.view.rowAtTop ?? 0;
    if (top < 0 || top >= rows.rowCount) return _firstRowInView;
    for (var g = rows.groupRowOf(top); g != null && g >= 0 && g < top;) {
      top = g;
      g = rows.groupRowOf(g);
    }
    return top;
  }

  // ---- Reading the cursor (clamped where it is read, R21) -----------------

  /// The rows and columns a move reads; [groups]: the plain moves stop at
  /// group rows (a range extension goes over them).
  @override
  MzCellGrid cellGrid({bool groups = true}) {
    final rows = widget.delegate;
    final leaves = widget.leaves;
    // Row focus rests on one column: only its cells take the focus
    // (the 1.x table's `mayFocus`).
    final only = _rowFocus ? rowFocusColumn(leaves) : null;
    return MzCellGrid(
      rowCount: rows.rowCount,
      columnCount: leaves.length,
      isRow: (i) => rows.rowKindAt(i).isRow && rowEnabled(i),
      // The cells the keyboard's focus may take (`canActivate`).
      canFocus: (row, column) =>
          (only == null || identical(leaves[column], only)) &&
          takesKeys(leaves[column]) &&
          startsCell(row, column) &&
          _allows(row, leaves[column].id),
      cellStart: switch (widget.geometry) {
        final g? => (r, c) => g.startOf(r, c, solution: widget.solvedColumns),
        null => null,
      },
      isGroup: groups && widget.groups
          ? (i) => rows.rowKindAt(i).isGroup
          : null,
      nextRow: _nextRow(groups: groups && widget.groups),
      treeAt: widget.tree ? rows.treeAt : null,
      pageRows: math.max(1, _pageRows),
      rtl: Directionality.of(context) == TextDirection.rtl,
      rowMode: widget.navigation?.focusMode == MzCellFocusMode.row,
    );
  }

  // The rows a move passes over unasked: those the app says it may
  // (`MzTableNavigation.nextFocusableRow`), and the delegate's runs of rows
  // of a kind that takes no focus. Null when neither tells runs.
  int? Function(int index, int step, {required bool focus})? _nextRow({
    required bool groups,
  }) {
    final next = widget.navigation?.nextFocusableRow;
    final runs = widget.delegate.rowRuns;
    if (next == null && runs == null) return null;
    return (index, step, {required focus}) {
      var at = focus && next != null ? next(index, forward: step > 0) : index;
      while (runs != null && at != null && at >= 0 && at < runs.rowCount) {
        final (:first, :end, :kind) = runs.runAt(at);
        if (kind.isRow || (groups && kind.isGroup)) break;
        at = step > 0 ? end : first - 1;
      }
      return at;
    };
  }

  /// Returns whether shown column [column] of [row] starts its cell (no merged
  /// cell before it covers it, `MzCellGeometry.startOf`).
  @override
  bool startsCell(int row, int column) {
    final g = widget.geometry;
    return g == null ||
        g.startOf(row, column, solution: widget.solvedColumns) == column;
  }

  /// The cursor's row and column place, or null when it is nowhere (or
  /// its row or column is gone, or its column does not show: a hidden
  /// column's cell is never edited, copied or activated).
  @override
  (int, int)? cursorAt() => switch (_cursorPlace()) {
    (final row, final column, between: false) => (row, column),
    _ => null,
  };

  // The cursor's row and column place, the moves' read: a column that
  // does not show keeps its place between its shown neighbours
  // ([mzColumnPlaceOf]), as the gap before shown place `column`
  // (`between`); null when it is nowhere or its row or column is gone.
  (int, int, {bool between})? _cursorPlace() {
    final position = widget.controller.cursor.value;
    if (position == null) return null;
    // A gone row's focus shows on the row in its place: the keys go on
    // from there (MzTableNavigation.handsFocusOn).
    final row = widget.rowOf(
      MzScreenPointer.cursor(position),
      standIn: widget.navigation?.handsFocusOn ?? false,
    );
    if (row == null) return null;
    final leaves = widget.leaves;
    if (leaves.isEmpty) return null;
    // Row focus rests on its one column, also while the cursor still
    // names the cell it had in cell focus (the 1.x table's `rowFocusColumn`).
    if (_rowFocus) {
      return (row, leaves.indexOf(rowFocusColumn(leaves)!), between: false);
    }
    final id = position.column;
    if (id == null) return (row, 0, between: false);
    return switch (mzColumnPlaceOf(
      id,
      leaves,
      widget.plan.allLeaves,
      widget.solvedColumns,
    )) {
      (final before, final after) => (row, after, between: before != after),
      null => null,
    };
  }

  (int, int)? _entry() {
    final position = widget.controller.cursor.value;
    final row = switch (position) {
      final p? => widget.rowOf(MzScreenPointer.cursor(p)) ?? p.row,
      null => _topRowShown,
    };
    return mzEntryCell(cellGrid(), row, 0);
  }

  bool get _rowFocus => widget.navigation?.focusMode == MzCellFocusMode.row;

  /// Returns whether the keys stop at [column]'s cells: it shows them (not
  /// minimized to a strip, not without width), as in the 1.x table.
  static bool takesKeys(MzColumn column) =>
      !column.minimized && !_noWidth(column);

  /// Of the shown [leaves], the column row focus rests on: the first that
  /// takes keys, else the first (as in the 1.x table); null for none.
  static MzColumn? rowFocusColumn(Iterable<MzColumn> leaves) =>
      leaves.where(takesKeys).firstOrNull ?? leaves.firstOrNull;

  // Whether [column] is declared with no width (a fixed width of zero,
  // or a range that ends at zero): it shows no cell, so no key stops
  // there and it never edits.
  static bool _noWidth(MzColumn column) => switch (column.width) {
    MzFixedColumnWidth(:final pixels) => pixels <= 0,
    MzResizableColumnWidth(:final maxExtent) ||
    MzFlexColumnWidth(:final maxExtent) ||
    MzFitColumnWidth(:final maxExtent) => maxExtent <= 0,
    _ => false,
  };

  // ---- Moving the cursor --------------------------------------------------

  /// Puts the cursor on the cell of row [row] at place [column], reveals
  /// it and reports the move: every move the user makes ends here.
  ///
  /// The selection goes with the cursor, as the commands act on it, unless the
  /// caller [selects] itself.
  @override
  void focusCell(
    int row,
    int column, {
    SelectionChangedCause cause = SelectionChangedCause.keyboard,
    bool announce = true,
    bool selects = true,
  }) {
    final navigation = widget.navigation;
    // With no focus mode no cell takes the cursor; in row focus the
    // cursor rests on the row's first column that takes keys, whichever
    // cell the press, the move or the edit came from (the pointer's rule
    // too).
    if (navigation?.focusMode == MzCellFocusMode.none) return;
    final rows = widget.delegate;
    final leaves = widget.leaves;
    if (row < 0 || row >= rows.rowCount || leaves.isEmpty) return;
    final id = _rowFocus
        ? rowFocusColumn(leaves)?.id
        : (column >= 0 && column < leaves.length ? leaves[column].id : null);
    if (id == null) return;
    final key = rows.rowKey(row);
    final position = MzCellPosition(
      row: row,
      rowKey: key,
      column: id,
      byKeyboard: cause == SelectionChangedCause.keyboard,
    );
    final cursor = widget.controller.cursor;
    final keyboard = cause == SelectionChangedCause.keyboard;
    final group = _isGroupRow(row);
    // A key reveals the focused cell, also when it stays (a range's end
    // that cannot go further shows again, as the 1.x table's).
    if (keyboard &&
        navigation != null &&
        (group || _rowFocus || navigation.revealFocusedCells)) {
      unawaited(widget.controller.revealCell(row, id));
    }
    final (at, before) = (cursor.value, widget.controller.range.ranges);
    cursor.put(position, widget.view);
    final moves = at != null && (at.column != id || !at.isRow(row, key));
    if (selects) _selectFocused(alone: moves);
    if (at != position && mounted) {
      navigation?.onCursorChanged?.call(
        MzCursorChange(row: row, rowKey: key, column: id, cause: cause),
      );
    }
    if (selects && mounted) reportRange(before, cause: cause);
    if (at == position || !mounted || !keyboard || !announce) return;
    if (row >= widget.delegate.rowCount) return;
    if (group) {
      _announceGroupRow(row);
    } else if (column >= 0 && column < widget.leaves.length) {
      _announce(row, column);
    }
  }

  /// Code moves the cursor too, and has no word on the selection then.
  @override
  void cursorChanged() {
    final byCode = widget.controller.cursor.isMovedByCode && !draft.inBuild;
    if (byCode) _selectFocused(alone: false);
    super.cursorChanged();
  }

  // Selects the cell the cursor is on [alone], or only where cells are selected
  // and it is none of them: what the commands act on is where the cursor is.
  //
  // A group row and a cell the user may not select leave the selection.
  void _selectFocused({required bool alone}) {
    final position = widget.controller.cursor.value;
    if (position == null || position.isHeader || !cellsSelectable) return;
    final range = widget.controller.range;
    final column = widget.plan.columnById(position.column ?? #none);
    if (column == null || !MzSelectionResolution.takesColumn(column)) return;
    final at = MzScreenPointer.cursor(position);
    // Null for a row that comes with the next build.
    final row = widget.rowOf(at, live: true);
    bool selected() => row != null && cellSelected(row, column.id);
    if (_isGroupRow(row ?? -1) ||
        !alone &&
            (range.isEmpty || range.isAt(widget.delegate) && selected())) {
      return;
    }
    final cell = MzCellRange.cell(row ?? at.row, column.id);
    range.put([cell], on: widget.view, at: at);
  }

  // Whether row [index] is a group row that holds the focus as a row.
  bool _isGroupRow(int index) =>
      widget.groups &&
      index >= 0 &&
      index < widget.delegate.rowCount &&
      widget.delegate.rowKindAt(index).isGroup;

  // Space on the focused row: flips its selection.
  void _toggleRow() {
    final row = toggledRow();
    if (row == null) return;
    final col = cursorAt()?.$2;
    final on = widget.rowSelection!.toggleByKey(
      widget.selection!,
      widget.delegate,
      widget.style,
      row,
    );
    if (!mounted) return;
    // VoiceOver reads no node's new selected state.
    if (on != null && row < widget.delegate.rowCount) {
      if (cursorAt()?.$2 ?? col case final at?
          when at >= 0 && at < widget.leaves.length) {
        _announce(row, at, selected: on);
      }
    }
  }

  // The index of the group row the cursor is on, or null.
  int? get _focusedGroup => switch (cursorAt()) {
    (final row, _) when _isGroupRow(row) => row,
    _ => null,
  };

  /// A press on the row at [index] that is on no cell of it (a group row,
  /// a branch's disclosure in row focus): it takes the cursor (and the
  /// table the focus), as a press on a cell does.
  void pressRow(int index) {
    if (index < 0 || index >= widget.delegate.rowCount) return;
    final pointer = MzScreenPointer.at(widget.delegate, index);
    if (!commitOpenEdit() || !mounted) return;
    if (widget.navigation == null || widget.leaves.isEmpty) return;
    final resolved = widget.rowOf(pointer);
    if (resolved == null || resolved >= widget.delegate.rowCount) return;
    widget.focusNode.requestFocus();
    final at = cursorAt();
    focusCell(resolved, at?.$2 ?? 0, cause: SelectionChangedCause.tap);
  }

  // Where [move] takes the cursor. Each call looks for the cell, over as many
  // rows as it takes: a key that is known to be the table's ([_rests]) asks
  // once, as it moves.
  MzCellMove? _target(MzTableMove move, {bool groups = true}) {
    // In row focus Tab and Shift+Tab leave the table.
    if (_rowFocus && _tabs(move)) return null;
    final at = _cursorPlace();
    final grid = cellGrid(groups: groups);
    if (at != null) {
      return mzMoveCell(grid, at.$1, at.$2, move, between: at.between);
    }
    // Row focus: the first key moves as from before the first row, as a
    // list's keys do: End, Ctrl+End and Page Down go on from the first
    // row (the 1.x table's `entering`). Any other first key brings the focus
    // in and is spent doing it.
    if (_rowFocus &&
        (move == MzTableMove.rowEnd ||
            move == MzTableMove.tableEnd ||
            move == MzTableMove.pageDown)) {
      final first = grid.from(grid.itemRow(0, 1), 0, 1);
      if (first != null) return mzMoveCell(grid, first.$1, first.$2, move);
    }
    final entry = _entry();
    return entry == null
        ? null
        : (row: entry.$1, column: entry.$2, pastEnd: false);
  }

  static bool _tabs(MzTableMove move) =>
      move == MzTableMove.nextCell || move == MzTableMove.previousCell;

  // Whether Left / Right [move] folds the focused row
  // ([MzTableKeys.onFold]), doing it when [run].
  bool _folds(MzTableMove move, {bool run = false}) {
    if (move != MzTableMove.left && move != MzTableMove.right) return false;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return _fold(expand: (move == MzTableMove.right) != rtl, run: run);
  }

  // Whether the focused row folds to [expand] (null flips it), doing it
  // when [run].
  bool _fold({required bool? expand, required bool run}) {
    final fold = widget.onFold;
    final at = cursorAt();
    if (at == null) return false;
    if (_isGroupRow(at.$1)) return _foldGroup(at.$1, expand: expand, run: run);
    if (fold == null) return false;
    return fold(at.$1, widget.leaves[at.$2].id, expand: expand, run: run);
  }

  // Folds, unfolds ([expand]) or flips the group row at [row] when [run]
  // (Enter, Space, Left / Right): an [MzToggleGroupIntent] through the
  // actions from under the table's own, whose built-in one
  // ([MzTableKeys.onFold]) an [Action] above the table overrides, as
  // the 1.x table dispatched it. Whether an action takes it.
  bool _foldGroup(int row, {required bool? expand, required bool run}) {
    final delegate = widget.delegate;
    return takes(
      MzToggleGroupIntent(
        key: delegate.groupAt(row)?.key ?? delegate.rowKey(row) ?? row,
        index: row,
        expand: expand,
      ),
      run: run,
    );
  }

  @override
  bool takes<T extends Intent>(T intent, {required bool run}) {
    final under = widget.focusNode.context ?? context;
    final action = Actions.maybeFind<T>(under, intent: intent);
    if (action == null || !action.isEnabled(intent)) return false;
    if (run) Actions.invoke(under, intent);
    return true;
  }

  // The table's own fold of a group row ([MzToggleGroupIntent]).
  bool _foldGroupRow(MzToggleGroupIntent intent, {required bool run}) =>
      widget.leaves.isNotEmpty &&
      (widget.onFold?.call(
            intent.index,
            widget.leaves.first.id,
            expand: intent.expand,
            run: run,
          ) ??
          false);

  // Whether [move] goes into an open detail area
  // ([MzTableKeys.onEnterDetail]) instead of [to], moving the focus there
  // when [run].
  bool _entersDetail(MzTableMove move, MzCellMove? to, {bool run = false}) {
    final onEnter = widget.onEnterDetail;
    bool enter(int row, {required bool last}) =>
        onEnter!(row, last: last, run: run);
    final at = cursorAt();
    if (onEnter == null || at == null || _isGroupRow(at.$1)) return false;
    final (row, column) = at;
    final grid = cellGrid();
    return switch (move) {
      MzTableMove.down => enter(row, last: false),
      MzTableMove.up =>
        to != null &&
            to.row < row &&
            !_isGroupRow(to.row) &&
            enter(to.row, last: true),
      MzTableMove.nextCell when !_rowFocus =>
        grid.inRow(row, column + 1, 1) == null && enter(row, last: false),
      MzTableMove.previousCell when !_rowFocus =>
        grid.inRow(row, column - 1, -1) == null &&
            grid.itemRow(row - 1, -1) >= 0 &&
            enter(grid.itemRow(row - 1, -1), last: true),
      _ => false,
    };
  }

  /// The keys left the open detail area of the data row at [index]: back
  /// to the row, or ([forward]) on to the next row (else the row itself);
  /// by an arrow in the focused column, or by Tab ([tab]): from the last
  /// control on to the next row's first cell, from the first back to the
  /// row's last cell.
  void leaveDetail(int index, {required bool forward, required bool tab}) {
    widget.focusNode.requestFocus();
    final leaves = widget.leaves;
    if (leaves.isEmpty || index >= widget.delegate.rowCount) return;
    final grid = cellGrid();
    final at = cursorAt();
    var column = at == null ? 0 : at.$2;
    var to = index;
    if (tab && !_rowFocus) {
      final cell = forward
          ? grid.from(grid.itemRow(index + 1, 1), 0, 1)
          : grid.from(index, leaves.length - 1, -1);
      // Past the last row's area: the focus rests on the row.
      if (cell != null) (to, column) = cell;
    } else if (forward) {
      final next = grid.rowWith(index + 1, 1, column);
      if (next >= 0) to = next;
    }
    if (!_isGroupRow(to)) {
      column = grid.startOf(to, column);
      if (!grid.canFocus(to, column)) {
        final cell = grid.from(to, column, 1);
        if (cell == null) return;
        (to, column) = cell;
      }
    }
    focusCell(to, column);
  }

  // Row focus, Left or Right with nothing to fold and, in a tree, no row
  // to walk to: scrolls the body
  // columns to show the next column that way, as a list's arrows do (the
  // key stays the table's), as in the 1.x table. Whether the move was
  // this one.
  bool _scrollsColumns(MzTableMove move, {bool run = false}) {
    if (!_rowFocus || (move != MzTableMove.left && move != MzTableMove.right)) {
      return false;
    }
    // A tree walks first, before the columns scroll (as in the 1.x
    // table): Right to an open branch's first child, Left to
    // a child's parent; the columns scroll when the arrow goes nowhere.
    if (widget.tree) {
      final at = _cursorPlace();
      final to = _target(move);
      if (at != null && to != null && to.row != at.$1) return false;
    }
    if (!run) return true;
    final width = widget.columnsWidth();
    final position = widget.view.horizontalPosition;
    if (width == null || !width.isFinite || !position.hasPixels) return true;
    // In logical terms (from the leading edge), over the body as the rows
    // lay it out (a pin past the pin budget scrolls with it).
    final solution = widget.plan.solve(width);
    final offset = position.pixels;
    final left = solution.leadingPinnedWidth;
    final right = solution.viewportWidth - solution.trailingPinnedWidth;
    final forward =
        (move == MzTableMove.right) !=
        (Directionality.of(context) == TextDirection.rtl);
    // The first column past the body's edge that way, where it lies
    // unstuck (a scrolled-past column stuck there has what it covers
    // before it), comes to that edge: a step always moves, also to a
    // column wider than the body.
    final ids = forward ? solution.bodyIds : solution.bodyIds.reversed;
    for (final id in ids) {
      final span = solution.spanOf(id, scroll: offset);
      if (span == null) continue;
      if (forward
          ? span.$2 > right + kMzEdgeTolerance
          : span.$1 < left - kMzEdgeTolerance) {
        final to = forward
            ? offset + (span.$2 - right)
            : offset - (left - span.$1);
        position.jumpTo(
          clampDouble(to, position.minScrollExtent, position.maxScrollExtent),
        );
        return true;
      }
    }
    return true;
  }

  // Whether the cursor is on a cell that may keep it when [move] finds no
  // other. Only Tab leaves the table there, so any other move is the table's.
  bool _rests(MzTableMove move) {
    if (!_movesFocus || _tabs(move)) return false;
    final at = cursorAt();
    if (at == null) return false;
    final (row, column) = at;
    final grid = cellGrid();
    return grid.groupAt(row) || (grid.isRow(row) && grid.canFocus(row, column));
  }

  bool get _movesFocus =>
      widget.navigation != null &&
      widget.navigation!.focusMode != MzCellFocusMode.none &&
      widget.leaves.isNotEmpty;

  bool _canMove(MzTableMove move) =>
      _rests(move) || (_movesFocus && _target(move) != null);

  // Whether the table takes [intent].
  bool _takesMove(MzMoveIntent intent) {
    final MzMoveIntent(:move, extendsRange: extend) = intent;
    if (openCell != null) return movesFromEditor(move);
    if (_rests(move) || (!extend && _boxOverNoRows(move) != null)) return true;
    if (headerMove(move, run: false, extend: extend) case final takes?) {
      return takes;
    }
    if (extend) return _canMove(move);
    final to = _movesFocus ? _target(move) : null;
    return to != null ||
        _folds(move) ||
        _leavesRows(move, to) ||
        _entersDetail(move, to) ||
        _scrollsColumns(move);
  }

  void _move(MzMoveIntent intent) {
    final MzMoveIntent(:move, extendsRange: extend) = intent;
    if (openCell != null) return moveFromEditor(move);
    if (!extend) {
      if (_boxOverNoRows(move) case final box?) return box.requestFocus();
    }
    if (headerMove(move, run: true, extend: extend) != null) return;
    if (!extend &&
        (_folds(move, run: true) || _scrollsColumns(move, run: true))) {
      return;
    }
    moveCursor(move, extend: extend);
  }

  @override
  void moveCursor(MzTableMove move, {required bool extend}) {
    if (extend) toRangeEnd();
    final target = _target(move, groups: !extend);
    // A move out of the cells: Up from the first row, or into an open detail
    // area: Down (Tab past the last cell) from its row, Up (Shift+Tab from
    // the first cell) from the row after it.
    if (!extend &&
        (_leavesRows(move, target, run: true) ||
            _entersDetail(move, target, run: true))) {
      return;
    }
    if (target != null) {
      _moveTo(target, extend: extend, down: move == MzTableMove.down);
    }
  }

  void _moveTo(MzCellMove target, {required bool extend, bool down = false}) {
    final MzCellMove(:row, :column, :pastEnd) = target;
    final before = widget.controller.range.ranges;
    final leaves = widget.leaves;
    final id = leaves[column].id;
    final from = cursorAt();
    final extendsCells = extend && extendsRanges;
    if (dataColumnAt(column) case final end? when extendsCells) {
      final start = from == null ? null : dataColumnAt(from.$2);
      rangeInput.extend(
        row,
        leaves[end].id,
        from: start == null ? null : (from!.$1, leaves[start].id),
      );
    }
    final selectsRows = extend && from != null && keysSelectRows && extendsRows;
    focusCell(row, column, announce: !selectsRows, selects: false);
    if (!mounted) return;
    if (!extendsCells) _selectFocused(alone: true);
    if (selectsRows) {
      final MzTableKeys(:rowSelection, :selection, :delegate, :style) = widget;
      if (rowSelection == null || selection == null) return;
      if (math.max(from.$1, row) >= delegate.rowCount) return;
      final selected = rowSelection.extendByKey(
        selection,
        delegate,
        style,
        from.$1,
        row,
      );
      if (!mounted) return;
      if (row < widget.delegate.rowCount && column < widget.leaves.length) {
        _announce(row, column, selected: selected);
      }
    }
    reportRange(before);
    if (pastEnd && from != null) _pastEnd(row, id, down: down);
  }

  void _pastEnd(int row, Object id, {required bool down}) {
    if (!mounted || row >= widget.delegate.rowCount) return;
    final navigation = widget.navigation;
    if (navigation == null) return;
    if (down && (navigation.focusAfterRows?.call() ?? false)) return;
    navigation.onCursorPastEnd?.call(
      MzCursorPastEnd(
        row: row,
        rowKey: widget.delegate.rowKey(row),
        column: id,
      ),
    );
  }

  FocusNode? _firstFilterBox() {
    final boxOf = widget.filterBoxOf;
    if (boxOf == null) return null;
    for (final col in widget.leaves) {
      if (boxOf(col.id) case final box?) return box;
    }
    return null;
  }

  // Up on a table without rows: its first filter box, when the filter row
  // shows one; null for any other move.
  FocusNode? _boxOverNoRows(MzTableMove move) =>
      move == MzTableMove.up &&
          widget.delegate.rowCount == 0 &&
          cursorAt() == null
      ? _firstFilterBox()
      : null;

  // Whether Up finds no row above the cursor's ([to] is where it goes in the
  // rows) and so leaves them, doing it when [run]: for the filter box of the
  // cursor's column, else for the header.
  bool _leavesRows(MzTableMove move, MzCellMove? to, {bool run = false}) {
    if (move != MzTableMove.up) return false;
    final at = cursorAt();
    if (at == null || (to != null && to.row < at.$1)) return false;
    final column = widget.leaves[at.$2].id;
    if (widget.filterBoxOf?.call(column) case final box?) {
      if (run) box.requestFocus();
      return true;
    }
    return enterHeader(column, run: run);
  }

  // ---- The header row (MzHeaderKeys) ---------------------------------------

  @override
  MzCellGrid keysGrid() => cellGrid();

  @override
  int get keysFirstRowInView => _topRowShown;

  @override
  void keysMoveTo(MzCellMove target) => _moveTo(target, extend: false);

  int? _resolveDataRow(int row, Object? rowKey) => rowKey != null
      ? widget.rowOf(
          MzScreenPointer(row: row, rowKey: rowKey, kind: MzTableRowKind.row),
        )
      : (row >= 0 && row < widget.delegate.rowCount ? row : null);

  /// A press on the cell of row [row] in column [column] (the pointer
  /// handlers call it): moves the cursor there, and with cell selection makes
  /// it the range, extends the active one to it with [extend] (Shift), or with
  /// [add] (Ctrl/Cmd) adds it or takes it out.
  ///
  /// Without [edit] (a right click's, which opens the menu) the press edits
  /// nothing.
  void pressCell(
    int row,
    Object column, {
    bool extend = false,
    bool add = false,
    bool edit = true,
    int tapCount = 1,
  }) {
    if (row < 0 || row >= widget.delegate.rowCount) return;
    final targetKey = widget.delegate.rowKey(row);
    var target = row;
    final open = openCell;
    final sameRow =
        open != null &&
        MzTableEditScope.identityOf(row, targetKey) ==
            MzTableEditScope.identityOf(open.row, open.rowKey);
    final keepsRowEdit =
        sameRow &&
        rowMode &&
        edit &&
        !extend &&
        !add &&
        rowEnabled(row) &&
        editsAt(row, column);
    // Without the keys the press that edits may start a range: a picker waits
    // for a press on its field.
    final moved = _keysOff && extendsRanges;
    var focuses = true;
    // The pressed cell, once the row's edit went on there.
    MzTableVicinity? into;
    if (open != null) {
      if (open.row == row && open.column == column) return;
      if (keepsRowEdit) {
        final to = widget.leaves.indexWhere((c) => c.id == column);
        if (!pressInRow(open, to, moved: moved)) return;
        into = openCell;
      } else {
        final ended = endForPress();
        if (ended == null) return;
        focuses = ended;
      }
      final resolved = _resolveDataRow(row, targetKey);
      if (resolved == null) return;
      target = resolved;
    }
    final at = widget.leaves.indexWhere((c) => c.id == column);
    if (at < 0 || !rowEnabled(target)) return;
    final before = widget.controller.range.ranges;
    // A press on the cell that had the focus edits it, as a second click
    // on a spreadsheet's cell does; without the keys, any press does.
    final focused = cursorAt();
    final trigger = widget.editing?.trigger ?? MzEditTrigger.focusedTap;
    final triggerAllows = switch (trigger) {
      MzEditTrigger.tap => true,
      MzEditTrigger.doubleTap => tapCount >= 2,
      MzEditTrigger.manual => false,
      MzEditTrigger.focusedTap =>
        _keysOff ||
            (open == null &&
                focused != null &&
                focused.$1 == target &&
                (_rowFocus || widget.leaves[focused.$2].id == column)),
    };
    final edits =
        !keepsRowEdit &&
        edit &&
        focuses &&
        widget.editing != null &&
        !extend &&
        !add &&
        triggerAllows;
    if (edits) widget.onTip?.call(null);
    // A press on a cell takes the keyboard focus to the table, as a
    // spreadsheet's cell does (from a filter box or a field elsewhere
    // too): the keys and the clipboard then act on the table. Not when the
    // app gave it to something else as the open edit ended.
    if (focuses) widget.focusNode.requestFocus();
    // A cell of a column the user may not select takes the cursor alone.
    if (cellsSelectable &&
        MzSelectionResolution.takesColumn(widget.leaves[at])) {
      pressRange(target, column, focused, extend: extend, add: add);
    }
    if (!mounted || target >= widget.delegate.rowCount) return;
    // A cell the focus may not take takes no cursor (the 1.x table's taps).
    if (!keepsRowEdit && widget.navigation != null && _allows(target, column)) {
      final liveAt = widget.leaves.indexWhere((c) => c.id == column);
      if (liveAt >= 0) {
        focusCell(target, liveAt, cause: .tap, selects: false);
      }
    }
    if (!mounted) return;
    reportRange(before, cause: SelectionChangedCause.tap);
    if (!mounted || target >= widget.delegate.rowCount) return;
    if (edits) {
      beginEdit(target, column, cause: SelectionChangedCause.tap, moved: moved);
    }
    // Of the pressed cell alone: the app may have opened another editor as it
    // heard of the range.
    if (into != null &&
        widget.editing?.rowEditors == MzRowEditors.all &&
        leafOf(column)?.editorKind == MzCellEditorKind.checkbox) {
      toggleOpen(into);
    }
  }

  // Whether the table takes no keys (focus mode none): a press edits.
  bool get _keysOff =>
      (widget.navigation?.focusMode ?? MzCellFocusMode.none) ==
      MzCellFocusMode.none;

  // ---- Activate, cancel, leave ---------------------------------------------

  // Whether the focus may take the cell of [row] in column [column]
  // (`MzTableNavigation.canActivate`), for the keys and the pointer.
  bool _allows(int row, Object column) =>
      widget.navigation?.canActivate?.call(
        MzTableVicinity(
          row: row,
          column: column,
          rowKey: widget.delegate.rowKey(row),
        ),
      ) ??
      true;

  bool _canActivate() => switch (cursorAt()) {
    (final row, final c) when widget.navigation != null => _allows(
      row,
      widget.leaves[c].id,
    ),
    _ => false,
  };

  // The index of the data row that [node] is in: also in a table that is in it,
  // but in no detail area of it.
  int? _rowOf(FocusNode? node) {
    final table = menuAnchorKey.currentContext
        ?.findAncestorRenderObjectOfType<RenderMzTableNode>();
    RenderMzTableRow? row;
    var at = node?.context?.findRenderObject();
    for (; at != null && at != table; at = at.parent) {
      if (at is RenderMzTableRow) row = at;
    }
    return at != null && row?.role == .data ? row!.index : null;
  }

  // Whether the focus is in a menu that a cell opened.
  bool get _holdsOpenMenu => MzDismissIntent.isOpenInside(context);

  // Whether a control inside a row holds the focus (no editor open), also away
  // from the cursor, as after a press on it: Enter is the control's, Escape
  // brings the focus back to the table, as in the grid pattern.
  bool get _inCellControl =>
      openCell == null && _rowOf(FocusManager.instance.primaryFocus) != null;

  // Enter on a widget cell with controls moves the focus to its first
  // one in traversal order (the grid pattern); whether it did.
  bool _enterCell() {
    final at = cursorAt();
    if (at == null || _isGroupRow(at.$1)) return false;
    final column = widget.leaves[at.$2];
    if (column.cellBuilder == null) return false;
    final rect = widget.view.cellRect(at.$1, column.id);
    final control = widget.focusNode.nearestScope?.traversalDescendants
        .where((node) => _rowOf(node) == at.$1)
        .where((node) => rect?.contains(node.rect.center) ?? false)
        .firstOrNull;
    control?.requestFocus();
    return control != null;
  }

  // Reports the cell at the cursor activated; true.
  bool _activate() {
    if (cursorAt() case (final row, final column)) {
      widget.navigation?.onCellActivate?.call(
        MzCellActivate(
          row: row,
          rowKey: widget.delegate.rowKey(row),
          column: widget.leaves[column].id,
        ),
      );
    }
    return true;
  }

  @override
  void dismiss() {
    if (menuOpen) return closeMenu();
    if (!MzDismissIntent.dismiss(context)) reduceRanges();
  }

  void _leave({required bool forward}) {
    final node = widget.focusNode;
    forward ? node.nextFocus() : node.previousFocus();
  }

  // ---- Announcements --------------------------------------------------------

  // Says the data row [row] the keys reached, on iOS only, while
  // semantics are on: its cell of place [column] (in row focus, the
  // row's first content cell, past the feature columns), its selected
  // state ([selected], else the app's) and its place; the 1.x table's
  // `announceFocus`.
  //
  // The focused cell's or row's node holds the input focus, which screen
  // readers read elsewhere (the web moves the DOM focus to it; Android,
  // macOS, Windows and Linux send a focus event), as the ARIA grid
  // pattern does: an announcement there would read each move twice.
  // VoiceOver on iOS does not follow that focus.
  void _announce(int row, int column, {bool? selected}) {
    final rows = widget.delegate;
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.iOS ||
        !WidgetsBinding.instance.semanticsEnabled ||
        !rows.rowKindAt(row).isRow) {
      return;
    }
    final words = MzTableLocalizations.of(context);
    final leaves = widget.leaves;
    final rowFocus = _rowFocus;
    final selection = widget.selection;
    var text = '';
    for (final c in rowFocus ? leaves : [leaves[column]]) {
      if (rowFocus
          ? isFeatureColumn(c)
          : c.id == selection?.checkboxColumn?.id) {
        continue;
      }
      text =
          c.semanticsText?.call(context, row) ??
          mzCellText(c, row, itemIndexOf: rows.itemIndexOf) ??
          '';
      if (text.isNotEmpty || !rowFocus) break;
    }
    // The position in the table's words, with table and header overrides.
    final labels = words.semanticsLabels
        .merge(MzTableScope.eventOf(context).table?.semanticsLabels)
        .merge(widget.header?.semanticsLabels);
    final on =
        selected ??
        ((selection?.selectsRows ?? false) &&
            (selection!.selected?.contains(rows.rowKey(row) ?? row) ?? false));
    final c = leaves[column];
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        [
          if (text.isNotEmpty) text,
          if (on) words.rowSelected,
          if (rowFocus)
            labels.rowPosition!(row + 1, rows.rowCount)
          else
            labels.cellPosition!(
              header: c.labelOr(words.untitledColumn),
              row: row + 1,
              rowCount: rows.rowCount,
              column: column + 1,
              columnCount: leaves.length,
            ),
        ].join(', '),
        Directionality.of(context),
      ),
    );
  }

  // Says the group row at [index] with its state and place as the keys
  // reach it, while semantics are on (from input handlers; a fold
  // is said by the row the fold reaches).
  void _announceGroupRow(int index) {
    final group = widget.delegate.groupAt(index);
    if (group == null || !WidgetsBinding.instance.semanticsEnabled) return;
    final words = MzTableLocalizations.of(context);
    final label = mzGroupLabelText(group, leafOf(group.columnId), words);
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        '${words.toggleLabel(label, expanded: !group.collapsed)}'
        ', ${words.rowPosition(index + 1, widget.delegate.rowCount)}',
        Directionality.of(context),
      ),
    );
  }

  // ---- The widgets ----------------------------------------------------------

  // One action per intent, made once (at the first build) and reading
  // the current settings when the keys ask, as `EditableTextState`'s
  // `_actions` map is: a new settings object needs no new map.
  late final Map<Type, Action<Intent>> _actions = _builtInActions();

  Map<Type, Action<Intent>> _builtInActions() {
    // The table's actions wait while an open menu (under its shortcuts)
    // holds the focus.
    Action<T> act<T extends Intent>(
      bool Function(T) enabled,
      void Function(T) run,
    ) => _MzTableAction<T>(
      this,
      _MzAction<T>((i) => !menuHoldsFocus && enabled(i), run),
    );
    Action<T> editAct<T extends Intent>(void Function(T) run) =>
        _MzTableAction<T>(this, _MzAction<T>((_) => true, run));
    return {
      MzMoveIntent: act<MzMoveIntent>(_takesMove, _move),
      MzExtendRangeIntent: act<MzExtendRangeIntent>(
        (i) =>
            headerExtend(i.move, run: false) ??
            ((openCell == null || draft.entering) &&
                (_scrollsColumns(i.move) || _canMove(i.move))),
        (i) {
          if (headerExtend(i.move, run: true) != null) return;
          if (_scrollsColumns(i.move, run: true)) return;
          extendRange(i);
        },
      ),
      MzToggleGroupIntent: act<MzToggleGroupIntent>(
        (i) => _foldGroupRow(i, run: false),
        (i) => _foldGroupRow(i, run: true),
      ),
      MzSelectAllIntent: act<MzSelectAllIntent>(
        (_) => canSelectAll,
        (_) => selectAll(),
      ),
      MzSelectColumnIntent: act<MzSelectColumnIntent>(
        (_) => canSelectColumn,
        (_) => selectColumn(),
      ),
      MzCopyIntent: act<MzCopyIntent>(
        (_) => canCopy,
        (i) => unawaited(copyCells(headers: i.includeHeaders)),
      ),
      MzCutIntent: act<MzCutIntent>(
        (_) => canCopy,
        (_) =>
            unawaited(widget.clipboard!.reportsCut ? cutCells() : copyCells()),
      ),
      MzPasteIntent: act<MzPasteIntent>(
        (_) => canPaste,
        (_) => unawaited(pasteCells()),
      ),
      MzClearIntent: act<MzClearIntent>(
        (_) => widget.clipboard?.onClear != null && canCopy,
        (_) => clearCells(),
      ),
      MzActivateIntent: act<MzActivateIntent>(
        (_) =>
            !_inCellControl &&
            (headerActivate(space: false, run: false) ??
                (_focusedGroup != null ||
                    focusedEditCell() != null ||
                    _canActivate())),
        (_) =>
            headerActivate(space: false, run: true) ??
            (_focusedGroup != null
                ? _fold(expand: null, run: true)
                : editFocused() || _enterCell() || _activate()),
      ),
      MzEditCellIntent: act<MzEditCellIntent>(
        (i) => i.cell != null
            ? editsAt(i.cell!.row, i.cell!.column)
            : openCell != null || focusedEditCell() != null,
        (i) {
          if (i.cell case final cell?) {
            var targetRow = cell.row;
            if (openCell != null && !draft.holds(cell)) {
              if (!(endForPress() ?? false)) return;
              final resolved = _resolveDataRow(cell.row, cell.rowKey);
              if (resolved == null) return;
              targetRow = resolved;
            }
            beginEdit(
              targetRow,
              cell.column,
              cause: SelectionChangedCause.keyboard,
            );
          } else if (openCell != null) {
            draft.entering = !draft.entering;
          } else {
            editFocused();
          }
        },
      ),
      MzMoveRowIntent: act<MzMoveRowIntent>(
        (i) => i.move == MzTableMove.down && focusedEditCell() != null,
        (_) => editFocused(),
      ),
      MzToggleRowIntent: act<MzToggleRowIntent>(
        (_) =>
            headerActivate(space: true, run: false) ??
            (_focusedGroup != null ||
                focusedCheckbox() != null ||
                toggledRow() != null),
        (_) {
          if (headerActivate(space: true, run: true) != null) return;
          if (_focusedGroup != null) {
            _fold(expand: null, run: true);
          } else if (focusedCheckbox() != null) {
            toggleFocusedCheckbox();
          } else {
            _toggleRow();
          }
        },
      ),
      MzCancelIntent: act<MzCancelIntent>(
        (_) =>
            openCell != null ||
            pendingRowEdit() != null ||
            menuOpen ||
            widget.view.hasActiveDrag ||
            (MzDismissIntent.takesKey(context) ?? reducedRanges() != null),
        (_) => cancelNow(),
      ),
      // Those of a table with movable columns are above these. Without one here
      // the table around would take the key.
      MzResizeColumnIntent: act<MzResizeColumnIntent>((_) => false, (_) {}),
      MzMoveColumnIntent: act<MzMoveColumnIntent>((_) => false, (_) {}),
      _MzLeaveCellIntent: _MzAction<_MzLeaveCellIntent>(
        (i) => i.table._inCellControl || i.table._holdsOpenMenu,
        (i) => i.table._holdsOpenMenu
            ? MzDismissIntent.dismiss(i.table.context)
            : i.table.widget.focusNode.requestFocus(),
      ),
      MzUndoIntent: act<MzUndoIntent>(
        (_) => widget.editing?.onUndo != null,
        (_) => widget.editing!.onUndo!(const MzEditUndo()),
      ),
      MzRedoIntent: act<MzRedoIntent>(
        (_) => widget.editing?.onRedo != null,
        (_) => widget.editing!.onRedo!(const MzEditRedo()),
      ),
      MzFillDownIntent: act<MzFillDownIntent>(
        (_) => fillDownPlan() != null,
        (_) => fillDown(),
      ),
      MzFillRowIntent: act<MzFillRowIntent>(
        (i) => fillRowPlan(up: i.up) != null,
        (i) => fillRow(up: i.up),
      ),
      MzLeaveTableIntent: act<MzLeaveTableIntent>(
        (_) => widget.navigation != null,
        (i) => _leave(forward: i.forward),
      ),
      MzCommitEditIntent: editAct<MzCommitEditIntent>(commitEdit),
      MzCancelEditIntent: editAct<MzCancelEditIntent>(
        (i) => cancelEdit(i.cell),
      ),
      MzEditChangedIntent: editAct<MzEditChangedIntent>(
        (i) => editTyped(i.cell, i.value),
      ),
      MzContextMenuIntent: act<MzContextMenuIntent>(
        (_) => headerMenu(run: false) ?? menuKeyActs,
        (_) {
          if (headerMenu(run: true) == null) openMenuAtCursor();
        },
      ),
    };
  }

  // The focus came in: with `focusOnEntry`, the cell the cursor holds
  // comes back, scrolled into view; a cursor on a row and no cell (the
  // app's, or row navigation's) or none goes to the row's first cell the
  // keys take (the first row shown without a cursor), as the 1.x table's
  // `focusCellOnEntry`.
  void _focusChanged(bool focused) {
    tableFocusMoved(focused: focused);
    if (!focused || onHeader) return;
    if (!(widget.navigation?.focusOnEntry ?? false)) return;
    final position = widget.controller.cursor.value;
    // The row its key is at now, not the one it was set on (a sort).
    if ((position?.column, cursorAt()) case (final id?, (final row, _))) {
      unawaited(widget.controller.revealCell(row, id));
      return;
    }
    if (_entry() case (final row, final column)) focusCell(row, column);
  }

  // The box the table's overlay layer holds over its visible part
  // (`MzTableNode.overlay`): the focus node, shortcuts and menu
  // anchor, so taking the focus scrolls nothing. The table builds its
  // keys only with a setting that takes them (`MzSliverTable`'s build).
  Widget _keysBox() {
    final navigation = widget.navigation;
    var box = menuAnchor(
      SizedBox.expand(key: menuAnchorKey, child: widget.focusOutline),
    );
    if (navigation != null || widget.columnResizing) {
      box = Focus(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        includeSemantics: false,
        onFocusChange: _focusChanged,
        child: box,
      );
      final base = navigation == null
          ? const <ShortcutActivator, Intent>{
              SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true):
                  MzResizeColumnIntent(left: true),
              SingleActivator(LogicalKeyboardKey.arrowRight, alt: true):
                  MzResizeColumnIntent(left: false),
            }
          : mzTableShortcutsFor(defaultTargetPlatform);
      final custom = navigation?.shortcuts;
      final col =
          navigation != null &&
          (widget.selection?.cellSelection?.columns ?? false);
      box = Shortcuts(
        // The table's node holds its focus (MzTableNode.onFocus): the
        // shortcuts' focus node adds no node of its own.
        includeSemantics: false,
        // The first binding that accepts a key wins (ShortcutManager), and
        // activators are not equal by value: the app's come first.
        shortcuts: (custom?.isEmpty ?? true) && !col
            ? base
            : {...?custom, if (col) ...mzColumnSelectKeys, ...base},
        child: box,
      );
    }
    // Typing on the focused cell edits it, once no shortcut took the key
    // (it is above the table's Shortcuts). Always the box's root, with no
    // focus of its own: a setting that wraps the box keeps the box's slot
    // child, so the menu anchor's keyed box moves under it, not out of
    // the overlay layer's slot.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: navigation == null ? null : typedKey,
      child: box,
    );
  }

  /// The table (the overlay layer over the table's sliver, with the keys'
  /// box) with the table's keys: one Tab stop around it and the actions
  /// over it.
  @override
  Widget build(BuildContext context) {
    var table = widget.builder(context, _keysBox());
    // The open edit, read from the cursor and the draft as they change,
    // for the rows below (an InheritedModel: only the rows of the old and
    // the new cell rebuild), as a ValueListenableBuilder caches its child.
    final leaves = widget.plan.leaves;
    final editors = MzTableEditScope.editableColumnsOf(widget.editing, leaves);
    table = ListenableBuilder(
      listenable: _screen,
      child: table,
      builder: (context, table) {
        widget.controller.range.take(widget.view);
        draft.whileBuilding(editingBuilt);
        return MzTableEditScope(
          focusNode: widget.focusNode,
          draft: draft,
          editing: widget.editing,
          canActivate: widget.navigation?.canActivate,
          open: openCell,
          editors: editors,
          editorsLeaves: leaves,
          child: table!,
        );
      },
    );
    final navigation = widget.navigation;
    // The app's actions (MzTableNavigation.actions) are above this State
    // (MzSliverTable puts them there): they override these.
    Widget keys = Actions(actions: _actions, child: table);
    if (navigation != null) {
      // Escape in a control of a widget cell (the rows are not under the
      // table's Shortcuts) brings the focus back to the cell. While it is held
      // the rest of the press is for nothing in the table or around it, also
      // when a menu closed by it that the table does not know of.
      keys = Shortcuts(
        includeSemantics: false,
        shortcuts: {
          const SingleActivator(.escape, includeRepeats: false):
              _MzLeaveCellIntent(this),
          const SingleActivator(.escape): const DoNothingIntent(),
        },
        child: keys,
      );
    }
    return navigation == null && !widget.filterRow
        ? keys
        : MzTableTabStop(
            policy: widget.policy,
            revealFocused: navigation?.revealFocusedCells ?? false,
            child: keys,
          );
  }
}

// Escape in a control of a widget cell of [table] closes its menu, else the
// focus goes back to the table (the grid pattern). The control can be a table,
// whose actions are the first to hear it.
class _MzLeaveCellIntent extends Intent {
  const _MzLeaveCellIntent(this.table);

  final MzTableKeysState table;
}

// A built-in table action: [enabled] says whether the key is the table's
// (else it goes on), [run] does it.
class _MzAction<T extends Intent> extends Action<T> {
  _MzAction(this.enabled, this.run);

  final bool Function(T intent) enabled;
  final Object? Function(T intent) run;

  // Whether the actions above its table are asked to override it right now.
  bool isAsking = false;

  @override
  bool isEnabled(T intent) => enabled(intent);

  @override
  Object? invoke(T intent) => run(intent);
}

// A table's action on the intents from inside it, which the app's actions above
// it override (`Action.overridable`).
//
// An intent from a table inside this one (in a detail area, in a cell) comes
// with that table's action as the `callingAction`. It is not for this table,
// nor for the actions that the app gives it
// (`MzTableNavigation.actions`): only those above this table override it.
class _MzTableAction<T extends Intent> extends ContextAction<T> {
  _MzTableAction(this._keys, this._action);

  final MzTableKeysState _keys;
  final _MzAction<T> _action;

  R _ask<R>(R Function(ContextAction<T> action) ask) {
    // An error leaves it behind when it does not ask any more.
    final calling = callingAction;
    final inner = calling is _MzAction<T> && !calling.isAsking ? null : calling;
    final wasAsking = _action.isAsking;
    _action.isAsking = true;
    try {
      return ask(
        Action<T>.overridable(
          defaultAction: inner ?? _action,
          context: inner == null ? _keys.context : _keys.widget.view.context,
        ) as ContextAction<T>,
      );
    } finally {
      _action.isAsking = wasAsking;
    }
  }

  @override
  bool isEnabled(T intent, [BuildContext? context]) =>
      _ask((action) => action.isEnabled(intent, context));

  @override
  bool consumesKey(T intent) => _ask((action) => action.consumesKey(intent));

  @override
  Object? invoke(T intent, [BuildContext? context]) =>
      _ask((action) => action.invoke(intent, context));
}
