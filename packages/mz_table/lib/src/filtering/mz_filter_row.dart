import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart';
import 'package:mz_table/src/filtering/mz_typed_filter_box.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';
import 'package:mz_table/src/table/mz_table_semantics.dart';
import 'package:mz_table/src/theme/mz_table_slots.dart';

/// The filter row under a table's header: one row over the table's
/// columns, on the rows' sideways offset, whose cells are the columns'
/// filter boxes (`MzTableFiltering.filterRow`).
///
/// It holds screen state only: which box has the focus, and the focus
/// node of each column's cell, as a `TextField`'s State holds its node.
/// The text typed in a box is the controller's draft for its column
/// (`MzTableController.filterDraft`); what a box reports goes to the
/// table's settings of the moment ([settings]). Its cells are children of
/// the one row (keyed by column id, placed at layout), so a pin change or
/// a setting that wraps the rows keeps each box's state.
@internal
class MzFilterRow extends StatefulWidget {
  /// Creates an [MzFilterRow] representing the filter row of [filtering] over
  /// [plan]'s columns.
  const MzFilterRow({
    required this.filtering,
    required this.settings,
    required this.plan,
    required this.controller,
    required this.rowCount,
    required this.onDown,
    required this.onUp,
    super.key,
    this.checkboxColumn,
    this.columnsWidth,
  });

  /// The settings the row shows.
  final MzTableFiltering filtering;

  /// The table's settings when the user acts.
  final ValueGetter<MzTableFiltering?> settings;

  /// The table's columns.
  final MzColumnPlan plan;

  /// The table's controller, which holds the boxes' drafts.
  final MzTableController controller;

  /// The table's row count: a change that follows a box's report, while a
  /// box has the focus, is announced.
  final int rowCount;

  /// Down in the box of a column: the focus goes to the column's first
  /// row; whether it went.
  final bool Function(Object columnId) onDown;

  /// Up in the box of a column: the focus goes to the column's header
  /// cell; whether it went.
  final bool Function(Object columnId) onUp;

  /// The selection's checkbox column, which has no box.
  final Object? checkboxColumn;

  /// The table's laid-out width, or null before layout.
  final ValueGetter<double?>? columnsWidth;

  @override
  State<MzFilterRow> createState() => MzFilterRowState();
}

/// The State of [MzFilterRow]: the keys reach a column's box through it
/// ([boxOf]), as `TextField` reaches its `EditableTextState` by key.
@internal
class MzFilterRowState extends State<MzFilterRow> {
  // The column whose box holds the focus (the boxes beside it stay
  // mounted, so the arrows and Tab reach them).
  final ValueNotifier<Object?> _focused = ValueNotifier<Object?>(null);

  // The node of each shown box's cell, around whatever box it shows (the
  // app's own too), registered by the cell as it mounts, as a
  // `FormField` registers with its `Form`: the arrows, and Up from the
  // first row, put the focus on its first node.
  final Map<Object, FocusNode> _cells = {};

  /// The first node of column [id]'s box, when the row shows one that
  /// takes the focus.
  FocusNode? boxOf(Object id) => _cells[id]?.traversalDescendants.firstOrNull;

  // The row count as a box last reported (the user's input, as an
  // anchor), until a new count follows: a live feed announces nothing.
  int? _reportedAt;
  bool _pendingAnnounce = false;

  @override
  void didUpdateWidget(MzFilterRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_reportedAt == null) return;
    final changed = widget.rowCount != _reportedAt;
    if (changed ||
        !mapEquals(widget.filtering.inputs, oldWidget.filtering.inputs)) {
      _reportedAt = null;
      _pendingAnnounce |= changed;
    }
  }

  @override
  void dispose() {
    _focused.dispose();
    super.dispose();
  }

  MzFilterInputKind _kindOf(MzColumn column) =>
      column.id == widget.checkboxColumn
      ? .none
      : widget.filtering.kindOf(column);

  // The columns with a box, in the order they show (the leading pinned
  // ones, the body's, the trailing pinned ones), with their pins: read
  // from the widget (one filter row; the focus handlers read it too).
  List<(Object, MzColumnPin)> get _order {
    final plan = widget.plan;
    final w = widget.columnsWidth?.call();
    final finite = w != null && w.isFinite;
    final solution = finite ? plan.solve(w) : null;
    return [
      for (final c in finite ? plan.displayLeavesAt(w) : plan.displayLeaves)
        if (_kindOf(c) != .none)
          (c.id, solution?.pinById[c.id] ?? plan.pinOf(c)),
    ];
  }

  // The boxes that stay mounted out of the row's window: each region's
  // first and last, so Tab into the row reaches them with the body
  // scrolled the other way, [at] itself (it keeps the focus while
  // it scrolls into view), and the ones before and after it, so
  // the arrows reach them past a column wider than the window (they
  // reveal themselves as they take the focus).
  Set<Object> _kept(List<(Object, MzColumnPin)> boxes, int at) => {
    for (final (i, (id, pin)) in boxes.indexed)
      if (i == 0 ||
          i == boxes.length - 1 ||
          boxes[i - 1].$2 != pin ||
          boxes[i + 1].$2 != pin ||
          (i - at).abs() <= 1)
        id,
  };

  void _report(MzColumnFilterInput input) {
    _reportedAt = widget.rowCount;
    widget.settings()?.onChanged?.call(MzFilterChange(input));
  }

  // The arrows of the box of column [id]: Up to its header cell, Down
  // to its first row, and
  // Left and Right, from the end of a text that way (or a box with no
  // text), to the next box that way on screen (mirrored in right-to-left
  // text). At the row's end the focus stays.
  KeyEventResult _arrows(KeyEvent event, Object id) {
    final (key, kb) = (event.logicalKey, HardwareKeyboard.instance);
    if (event is KeyUpEvent ||
        kb.isShiftPressed ||
        kb.isControlPressed ||
        kb.isAltPressed ||
        kb.isMetaPressed) {
      return .ignored;
    }
    if (key == .arrowUp || key == .arrowDown) {
      return (key == .arrowUp ? widget.onUp(id) : widget.onDown(id))
          ? .handled
          : .ignored;
    }
    if (key != .arrowLeft && key != .arrowRight) return .ignored;
    final forward =
        (key == .arrowRight) != (Directionality.of(context) == .rtl);
    final text = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<EditableText>()
        ?.controller
        .value;
    if (text != null &&
        text.selection.isValid &&
        (!text.selection.isCollapsed ||
            text.selection.baseOffset != (forward ? text.text.length : 0))) {
      return .ignored;
    }
    final boxes = _order;
    final at = boxes.indexWhere((b) => b.$1 == id);
    if (at < 0) return .ignored;
    final step = forward ? 1 : -1;
    for (var i = at + step; i >= 0 && i < boxes.length; i += step) {
      if (boxOf(boxes[i].$1) case final node?) {
        node
          ..requestFocus()
          ..context?.findRenderObject()?.showOnScreen();
        break;
      }
    }
    return .handled;
  }

  Widget? _box(BuildContext context, MzColumn column) {
    final f = widget.filtering;
    final s = MzTableLocalizations.of(context);
    final field = MzColumnFilterField(
      column: column,
      kind: _kindOf(column),
      input: f.inputs[column.id],
      onChanged: _report,
      values: () => widget.settings()?.valuesFor?.call(column),
      label: s.filterRowLabel(column.labelOr(s.untitledColumn)),
      invalid: f.invalid.contains(column.id),
    );
    final slot = MzTableSlots.maybeOf(context)?.filterInputBuilder;
    return f.inputBuilder?.call(context, field) ??
        slot?.call(context, field) ??
        mzPlainFilterField(field, widget.controller, applySemantics: false);
  }

  @override
  Widget build(BuildContext context) {
    if (_pendingAnnounce) {
      _pendingAnnounce = false;
      if (_focused.value != null &&
          SemanticsBinding.instance.semanticsEnabled) {
        unawaited(
          SemanticsService.sendAnnouncement(
            View.of(context),
            MzTableLocalizations.of(context)
                .tableSummary(widget.rowCount, widget.plan.leaves.length),
            Directionality.of(context),
          ),
        );
      }
    }
    final f = widget.filtering;
    final boxes = _order;
    final place = {for (final (i, (id, _)) in boxes.indexed) id: i};
    return ValueListenableBuilder<Object?>(
      valueListenable: _focused,
      builder: (_, focused, _) => RawMzTableRow(
        role: .filter,
        extent: f.height,
        cellBuilder: (_, c) => switch (_kindOf(c)) {
          .none => null,
          final kind => _MzFilterCell(this, c, place[c.id] ?? -1, (
            kind,
            f.inputs[c.id],
            f.invalid.contains(c.id),
            f.inputBuilder != null,
          )),
        },
        keepMounted: _kept(boxes, place[focused] ?? -1),
      ),
    );
  }
}

typedef _FilterCellKey = (MzFilterInputKind, MzColumnFilterInput?, bool, bool);

class _MzFilterCell extends StatefulWidget {
  const _MzFilterCell(this.row, this.column, this.order, this.spec);
  final MzFilterRowState row;
  final MzColumn column;
  final int order;
  final _FilterCellKey spec;

  @override
  StatefulElement createElement() => _MzFilterCellElement(this);

  @override
  State<_MzFilterCell> createState() => _MzFilterCellState();
}

class _MzFilterCellElement extends StatefulElement {
  _MzFilterCellElement(_MzFilterCell super.widget);
  Widget? _cached;

  @override
  void update(_MzFilterCell newWidget) {
    final old = widget as _MzFilterCell;
    if (newWidget.spec.$4 ||
        old.spec.$4 ||
        !identical(old.row, newWidget.row) ||
        !identical(old.column, newWidget.column) ||
        (old.order, old.spec) != (newWidget.order, newWidget.spec)) {
      _cached = null;
    }
    super.update(newWidget);
  }

  @override
  void didChangeDependencies() {
    _cached = null;
    super.didChangeDependencies();
  }

  @override
  Widget build() => _cached ??= super.build();
}

class _MzFilterCellState extends State<_MzFilterCell> {
  final _node = FocusNode(
    canRequestFocus: false,
    skipTraversal: true,
    debugLabel: 'MzTable filter cell',
  );

  @override
  void initState() {
    super.initState();
    widget.row._cells[widget.column.id] = _node;
  }

  @override
  void didUpdateWidget(_MzFilterCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final (oldRow, oldId) = (oldWidget.row, oldWidget.column.id);
    if (oldRow == widget.row && oldId == widget.column.id) return;
    if (identical(oldRow._cells[oldId], _node)) oldRow._cells.remove(oldId);
    widget.row._cells[widget.column.id] = _node;
  }

  @override
  void dispose() {
    if (identical(widget.row._cells[widget.column.id], _node)) {
      widget.row._cells.remove(widget.column.id);
    }
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (row, col) = (widget.row, widget.column);
    final id = col.id;
    return FocusTraversalOrder(
      order: NumericFocusOrder(widget.order.toDouble()),
      child: Focus(
        focusNode: _node,
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: (_, e) => row._arrows(e, id),
        onFocusChange: (has) => row._focused.value = has
            ? id
            : (row._focused.value == id ? null : row._focused.value),
        child: switch (row._box(context, col)) {
          final box? => mzWrapTableSemantics(
            context,
            target: (scopeId) =>
                MzTableFilterFieldTarget(scopeId: scopeId, columnId: id),
            child: box,
          ),
          null => const SizedBox.shrink(),
        },
      ),
    );
  }
}

/// The filter row of a table's State ([MzSliverTable.filtering]): the row
/// the rows' slots put under the header, and its boxes' way to the
/// table's keys (Down to the column's first row, Up to its header cell),
/// reached by key as `TextField` reaches its `EditableTextState`.
@internal
mixin MzFilterRowSlot on State<MzSliverTable> {
  /// The table's columns.
  @protected
  MzColumnPlan get columnPlan;

  /// The width the table's rows lay out at, or null before its layout.
  @protected
  double? get columnsWidth;

  /// The table's controller, which holds the cursor and the boxes' drafts.
  @protected
  MzTableController get controller;

  /// The table's focus node.
  @protected
  FocusNode get rowFocusNode;

  /// The table's keys, which focus a header cell.
  @protected
  GlobalKey<MzTableKeysState> get keys;

  // The filter row, whose boxes the keys go up into, as `TextField`
  // reaches its `EditableTextState` by key.
  final _filterRowKey = GlobalKey<MzFilterRowState>(
    debugLabel: 'mz-table filter row',
  );

  /// Whether the filter row shows under the header.
  bool get showsFilterRow => widget.filtering?.filterRow ?? false;

  // Down in column [id]'s filter box: the keyboard goes to the column's
  // cell of the first row, when the table takes keys there.
  bool _filterDown(Object id) {
    final nav = widget.navigation;
    if (nav == null || nav.focusMode == .none) return false;
    final rows = widget.delegate;
    final leaves = columnPlan.displayLeavesAt(columnsWidth ?? double.infinity);
    final col = nav.focusMode == .row
        ? MzTableKeysState.rowFocusColumn(leaves)?.id ?? id
        : id;
    final state = keys.currentState;
    final grid = state?.cellGrid();
    final colPlace = leaves.indexWhere((c) => c.id == col);
    var row = grid != null && colPlace >= 0 ? grid.rowWith(0, 1, colPlace) : -1;
    if (grid == null || colPlace < 0) {
      for (var r = 0; r < rows.rowCount && row < 0; r++) {
        if (rows.rowKindAt(r).isRow) row = r;
      }
    }
    if (row < 0) return false;
    final at = grid != null && colPlace >= 0 && !grid.groupAt(row)
        ? grid.startOf(row, colPlace)
        : colPlace;
    if (state != null && at >= 0) {
      state.focusCell(row, at);
    } else {
      controller.cursor.value = MzCellPosition(
        row: row,
        rowKey: rows.rowKey(row),
        column: at >= 0 ? leaves[at].id : col,
        byKeyboard: true,
      );
    }
    rowFocusNode.requestFocus();
    return true;
  }

  // Up in column [id]'s filter box: the keyboard goes to the column's
  // header cell, when the header takes keys (the 1.x table's
  // `focusHeaderCell`).
  bool _filterUp(Object id) {
    final nav = widget.navigation;
    final state = widget.header == null ? null : keys.currentState;
    final ok =
        state != null && nav != null && nav.header && nav.focusMode != .none;
    if (ok) state.focusHeaderCell(id);
    return ok;
  }

  /// The filter row of [filtering] over the table's [rowCount] rows.
  Widget filterRow(MzTableFiltering filtering, int rowCount) => MzFilterRow(
    key: _filterRowKey,
    filtering: filtering,
    // The filtering settings when the user acts in a filter box.
    settings: () => widget.filtering,
    plan: columnPlan,
    controller: controller,
    rowCount: rowCount,
    onDown: _filterDown,
    onUp: _filterUp,
    checkboxColumn: widget.selection?.checkboxColumn?.id,
    columnsWidth: () => columnsWidth,
  );

  /// The first node of column [id]'s box in the filter row, or null.
  FocusNode? filterBoxOf(Object id) => _filterRowKey.currentState?.boxOf(id);
}
