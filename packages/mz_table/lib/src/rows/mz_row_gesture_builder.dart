import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/cells/mz_cell_tooltips.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/header/mz_table_header_row.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/rendering/mz_row_cell.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_gestures.dart';
import 'package:mz_table/src/rows/mz_row_swiping.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/rows/mz_table_row_shape.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

/// The table's own actions the row gestures call ([MzRowGestureBuilder]), which
/// the State of [MzSliverTable] implements, as `TextField`'s State implements
/// `TextSelectionGestureDetectorBuilderDelegate` (widgets/text_selection.dart)
/// with its `editableTextKey` and two flags.
///
/// Everything else (the settings, the plan, the theme, the offsets, the hover,
/// the marks, the controller) the builder reads from the row's [MzTableScope]
/// as the user acts.
@internal
abstract interface class MzRowGestureBuilderDelegate {
  /// The table's keys, which the pointer input calls into, as the builder
  /// reaches `EditableTextState` through `editableTextKey`.
  GlobalKey<MzTableKeysState> get keys;

  /// Asks the app to open or close the group whose row is at [index].
  void toggleGroup(int index);

  /// Returns whether the header cell of [column] shows the mouse on it: its
  /// menu button, its hovered label style (`MzColumnMenuHost.headerHovers`).
  bool headerHovers(MzColumn column);

  /// Opens column [id]'s menu at the global [position]
  /// (`MzColumnMenuHost.openColumnMenu`).
  void openColumnMenu(Object id, Offset position);

  /// Opens column [id]'s menu under its header cell, or at the global
  /// [fallback] (`MzColumnMenuHost.openColumnMenuByKey`, the one opener of
  /// the keys and the touch hold).
  void openColumnMenuByKey(Object id, Offset fallback);

  /// Whether a tap on a minimized column's strip opens it
  /// (`MzColumnStripSession.stripsTap`).
  bool get stripsTap;

  /// Opens column [id] when it shows as a strip: whether it did, and so
  /// took the tap (`MzColumnStripSession.openStrip`).
  bool openStrip(Object id);

  /// Returns whether column [id] shows as a strip now.
  bool isStrip(Object? id);

  /// The pointer-down listener that picks the row at [index] up while rows
  /// move (row reorder), or null.
  PointerDownEventListener? rowPickUp(int index);

  /// Clears hover state when a hovered row detaches or loses row-hover input.
  void clearHover(int index);

  /// Records [columnId] as the keyboard column-resize target when navigation is
  /// disabled and column resizing is active.
  void selectResizeColumn(Object columnId);
}

/// The pointer input of a table's rows (§2.6): builds each row's fixed shape
/// (`MzTableRowShape`) with the recognizers its settings take, and handles what
/// they hear (taps, presses, long presses, secondary taps, hover and tooltips;
/// the header row's in [MzHeaderGestures]), reading the settings the table has
/// when the user acts and reporting events.
///
/// The table changes no data.
///
/// As `TextSelectionGestureDetectorBuilder` (widgets/text_selection.dart)
/// holds `EditableText`'s gestures over the delegate its State
/// implements, this holds the table's row gestures over its State. The
/// sideways drag and the wheel stay the table's own (its semantics sliver
/// hands them every pointer).
@internal
class MzRowGestureBuilder
    with MzHeaderGestures, MzCellTipWait, MzCellRangePress {
  /// Creates an [MzRowGestureBuilder] representing the row gestures of the
  /// table [delegate] stands for.
  MzRowGestureBuilder({required this.delegate});

  @override
  final MzRowGestureBuilderDelegate delegate;

  // The table's scope around [context] (a row's, or the rows' list's)
  // now: its settings, plan, theme, offsets and screen state.
  static MzTableScope _scope(BuildContext context) =>
      MzTableScope.eventOf(context);

  /// The shape of the data or special row [row] at [index] (of [kind], with
  /// [rowKey]), keyed by [key] and spaced by [padding], built in [context]
  /// (under the table's scope): the pointer input its settings take.
  ///
  /// A disabled row takes no taps or presses; it still hovers.
  Widget buildDataRow(
    BuildContext context,
    Widget row, {
    required int index,
    required Object? rowKey,
    required MzTableRowKind kind,
    Key? key,
    EdgeInsetsGeometry? padding,
    Widget? detail,
  }) {
    final scope = _scope(context);
    final table = scope.table!;
    final takes = kind.isRow && enabledAt(table, index);
    final swiping = table.rowSwiping;
    final activeSwiping =
        !takes || swiping == null || !(swiping.canSwipe?.call(index) ?? true)
        ? null
        : swiping;
    final sw = activeSwiping != null;
    final menu = table.contextMenuBuilder != null;
    final t = takes && rowTapsOf(table);
    final p = takes && pressesCells(table);
    final sec = takes && (menu || table.gestures?.onRowSecondaryTap != null);
    final l =
        takes &&
        (menu ||
            table.gestures?.onRowLongPress != null ||
            table.tooltips != null);
    final groupTaps =
        kind.isGroup &&
        table.grouping != null &&
        (table.grouping!.onExpansionChanged != null ||
            MzRowSelectionInput.groupCheckboxesOf(table));
    return MzTableRowShape(
      key: key,
      padding: padding,
      detail: detail,
      swiping: activeSwiping,
      index: index,
      rowKey: sw
          ? MzScreenPointer(row: index, rowKey: rowKey, kind: kind)
          : null,
      open: sw ? scope.swipeOpen : null,
      swipes: sw ? () => _swipes(context) : null,
      swipeTheme: sw ? scope.theme.swipeActionTheme : null,
      onSwipeAction: sw
          ? (side, a) => _runSwipe(context, index, side, a)
          : null,
      onTap: t
          ? (row, d) => _rowTap(index, rowKey, row, d)
          : groupTaps
          ? (row, d) => _groupTap(index, row, d)
          : null,
      onSecondaryTap: sec
          ? (row, d) => _rowSecondaryTap(index, rowKey, row, d)
          : null,
      onLongPress: l ? (row, d) => _rowLongPress(index, rowKey, row, d) : null,
      onLongPressDown: l
          ? (row, d) => _rowLongPressDown(index, rowKey, row, d)
          : null,
      onLongPressCancel: l ? (row, _) => _rowLongPressCancel(row) : null,
      onEnter: kind.isRow ? _dataHover : null,
      onHover: kind.isRow ? _dataHover : null,
      onExit: kind.isRow ? (row, e) => _dataExit(index, row, e) : null,
      onPress: p
          ? (row, d) => rowPress(index, row, d)
          : kind.isGroup && table.grouping != null && table.navigation != null
          ? (_, _) => delegate.keys.currentState?.pressRow(index)
          : t && (table.selection?.selectsRows ?? false)
          ? (_, _) =>
                delegate.keys.currentState?.widget.focusNode.requestFocus()
          : null,
      onPressDrag: p ? rowPressDrag : null,
      onPressDragEnd: p ? (_, d) => rowPressDragEnd(d) : null,
      cursorAt: kind.isRow ? _cursorAt : null,
      onPickUp: table.rowReordering == null ? null : delegate.rowPickUp(index),
      child: row,
    );
  }

  // The mouse cursor at shape-local [local] of data row [row]: its
  // cell's style's, else its row style's (`RenderMzTableRow.cursorOver`).
  MouseCursor _cursorAt(BuildContext row, Offset local) {
    final shape = shapeOf(row);
    final box = shape?.row;
    if (shape == null || box is! RenderMzTableRow) return MouseCursor.defer;
    if (box.treeGuides?.onGuideTap != null &&
        box.hitTestGuideLevel(local - shape.rowOffset) != null) {
      return SystemMouseCursors.click;
    }
    final id = columnAt(row, local);
    return box.cursorOver(id == null ? null : _scope(row).plan.columnById(id));
  }

  /// The shape box of the row shape [row].
  static RenderMzRowShape? shapeOf(BuildContext row) {
    final box = row.findRenderObject();
    return box is RenderMzRowShape && box.hasSize ? box : null;
  }

  /// The rows' merged cells in [scope], null when no cell merges.
  static MzCellGeometry? geometryOf(MzTableScope scope, {double? width}) =>
      MzCellGeometry.maybeOf(
        scope.table!.mergedCells,
        scope.table!.delegate,
        scope.plan,
        width: width,
      );

  /// The id of the column under [local] in the row shape [row]: read at
  /// the row's own x, inside the shape's padding.
  @override
  Object? columnAt(BuildContext row, Offset local) {
    final shape = shapeOf(row);
    final box = shape?.row;
    if (shape == null || box == null || !box.hasSize) return null;
    final id = columnAtX(row, local.dx - shape.rowOffset.dx, box.size.width);
    // The columns a merged cell covers are the cell's.
    return box is RenderMzTableRow && box.role == MzTableRowRole.data
        ? geometryOf(
                _scope(row),
                width: box.size.width,
              )?.cellColumnOf(box.index, id) ??
              id
        : id;
  }

  /// The id of the column under row-local [x] in a row [width] wide (the
  /// one "column under the pointer" rule, `MzColumnPlan.columnAtX`), in
  /// the table around [context].
  static Object? columnAtX(BuildContext context, double x, double width) {
    final scope = _scope(context);
    final offsets = scope.horizontal;
    return scope.plan.columnAtX(
      x,
      width,
      textDirection: Directionality.of(context),
      scroll: mzPixelsOf(offsets.body),
      leadingScrollAreaScroll: mzPixelsOf(offsets.leading),
      trailingScrollAreaScroll: mzPixelsOf(offsets.trailing),
    );
  }

  /// Returns whether the data row at [index] of [table] takes input.
  static bool enabledAt(MzSliverTable table, int index) =>
      MzRowSelectionInput.enabledAt(table.delegate, table.style, index);

  // A tap on the group row at [index] (in [row], at [d]): on its checkbox
  // it selects the group's rows, elsewhere it folds the group.
  void _groupTap(int index, BuildContext row, TapDragUpDetails d) {
    final table = _scope(row).table!;
    final checkbox = table.selection?.checkboxColumn?.id;
    if (MzRowSelectionInput.groupCheckboxesOf(table) &&
        checkbox != null &&
        columnAt(row, d.localPosition) == checkbox) {
      return MzRowSelectionInput.selectGroup(table, index);
    }
    delegate.toggleGroup(index);
  }

  /// Returns whether a data row of [table] takes primary taps.
  bool rowTapsOf(MzSliverTable table) {
    final selection = table.selection;
    return (table.gestures?.taps ?? false) ||
        ((table.columnHiding != null || table.pinning?.budget != null) &&
            delegate.stripsTap) ||
        (selection != null &&
            selection.selectsRows &&
            (selection.selectOnTap != null ||
                selection.checkboxColumn != null));
  }

  // Whether rows of the table around [context] swipe now: only while the
  // columns fit the width, so a sideways drag has nothing to scroll.
  static bool _swipes(BuildContext context) =>
      switch (_scope(context).horizontal.body) {
        final ScrollPosition position =>
          !position.hasContentDimensions || position.maxScrollExtent <= 0,
        _ => true,
      };

  /// The swipe actions of the data row at [index] for screen readers, run
  /// as the table around [context] has them when the screen reader acts.
  Map<CustomSemanticsAction, VoidCallback>? swipeActionsAt(
    BuildContext context,
    int index,
  ) {
    final table = _scope(context).table!;
    final swiping = table.rowSwiping;
    if (swiping == null ||
        !enabledAt(table, index) ||
        !(swiping.canSwipe?.call(index) ?? true)) {
      return null;
    }
    // The actions the table has when the screen reader acts: a row kept
    // across a new MzRowSwiping runs its callbacks.
    return {
      for (final side in MzSwipeSide.values)
        for (var i = 0; i < swiping.actionsOn(side).length; i++)
          CustomSemanticsAction(label: swiping.semanticsLabel(side, i)): () =>
              _runSwipe(context, index, side, i),
    };
  }

  // Runs swipe action [action] on [side] for the data row at [index], as
  // the table around [context] has it now (`MzTableGestures`' rule:
  // callbacks are read when the user acts, so a new `MzRowSwiping` with
  // new callbacks for the same actions builds no row).
  static void _runSwipe(
    BuildContext context,
    int index,
    MzSwipeSide side,
    int action,
  ) =>
      _scope(context).table!.rowSwiping
          ?.actionsOn(side)
          .elementAtOrNull(action)
          ?.onPressed(index);

  MzRowTapDetails _details(
    int index,
    Object? key,
    BuildContext row,
    Offset global,
    Offset local,
    PointerDeviceKind? kind, [
    int count = 1,
  ]) => MzRowTapDetails(
    index: index,
    rowKey: key,
    column: columnAt(row, local),
    globalPosition: global,
    localPosition: local,
    kind: kind,
    count: count,
  );

  void _rowTap(int index, Object? key, BuildContext row, TapDragUpDetails d) {
    final details = _details(
      index,
      key,
      row,
      d.globalPosition,
      d.localPosition,
      d.kind,
      d.consecutiveTapCount,
    );
    // A minimized column's strip takes the taps on it.
    if (details.column case final id? when delegate.openStrip(id)) return;
    tapped(row, details);
  }

  /// Returns whether a screen reader's tap on a data cell of [table] does
  /// anything: the press a finger's tap starts, or its tap.
  bool cellTapsOf(MzSliverTable table) =>
      pressesCells(table) || rowTapsOf(table);

  /// A screen reader's tap on the cell of [column] in data row [index]
  /// (key [rowKey]) of the table around [context]: what a finger's tap
  /// there does, its press (the cursor, a range, an edit) and then its
  /// tap, as the 1.x table's cells took it.
  void cellTapped(
    BuildContext context,
    int index,
    Object? rowKey,
    Object column,
  ) {
    final table = _scope(context).table!;
    if (pressesCells(table)) {
      delegate.keys.currentState?.pressCell(
        index,
        rowFocusColumn(context) ?? column,
      );
    }
    if (!context.mounted) return;
    final live = _scope(context).table!;
    if (index >= live.delegate.rowCount) return;
    if (rowTapsOf(live)) {
      tapped(
        context,
        MzRowTapDetails(index: index, rowKey: rowKey, column: column),
      );
    }
  }

  /// A tap on a data row of the table around [context], a finger's or a
  /// screen reader's ([details]).
  void tapped(BuildContext context, MzRowTapDetails details) {
    MzTableScope s() => _scope(context);
    var scope = s();
    final count = details.count;
    final checkbox = scope.table!.selection?.checkboxColumn;
    final isCheckbox = checkbox != null && details.column == checkbox.id;
    if (isCheckbox) {
      if (count == 1 || scope.table!.gestures?.onRowDoubleTap == null) {
        _select(scope, details);
      }
      return;
    }
    // User gesture callbacks run first with zero prior side effects.
    if (details.column case final id?
        when _cellEnabled(scope, id, details.index)) {
      final result =
          scope.table!.gestures?.onCellTap?.call(details) ??
          MzGestureResult.forwarded;
      if (!context.mounted || result == MzGestureResult.handled) return;
      scope = s();
      if (details.index >= scope.table!.delegate.rowCount) return;
    }
    final rowResult =
        scope.table!.gestures?.onRowTap?.call(details) ??
        MzGestureResult.forwarded;
    if (!context.mounted || rowResult == MzGestureResult.handled) return;
    scope = s();
    if (details.index >= scope.table!.delegate.rowCount) return;
    if (count == 2) {
      final doubleResult =
          scope.table!.gestures?.onRowDoubleTap?.call(details) ??
          MzGestureResult.forwarded;
      if (!context.mounted || doubleResult == MzGestureResult.handled) return;
      scope = s();
      if (details.index >= scope.table!.delegate.rowCount) return;
    }
    if (count == 1 || scope.table!.gestures?.onRowDoubleTap == null) {
      _select(scope, details);
    }
  }

  // Whether the cell of column [id] in data row [index] is enabled on
  // its own (`MzColumn.enabledOf`), O(1) per tap.
  static bool _cellEnabled(MzTableScope scope, Object id, int index) =>
      scope.plan.columnById(id)?.enabledOf?.call(index) ?? true;

  static void _select(MzTableScope scope, MzRowTapDetails tap) {
    final table = scope.table!;
    final s = table.selection;
    if (s == null || !s.selectsRows || !enabledAt(table, tap.index)) return;
    final kb = HardwareKeyboard.instance;
    _selectAt(
      scope,
      tap.index,
      checkbox: s.checkboxColumn != null && tap.column == s.checkboxColumn!.id,
      shift: kb.isShiftPressed,
      command: kb.isControlPressed || kb.isMetaPressed,
    );
  }

  /// A screen reader's tap on the checkbox of the row at [index] of the
  /// table around [context]: what a tap on the box asks for, without the
  /// keyboard's modifiers.
  static void checkboxTap(BuildContext context, int index) =>
      _selectAt(_scope(context), index, checkbox: true);

  static void _selectAt(
    MzTableScope scope,
    int index, {
    bool checkbox = false,
    bool shift = false,
    bool command = false,
  }) {
    final t = scope.table!;
    if (checkbox ||
        ((t.selection?.selectsRows ?? false) &&
            t.selection?.selectOnTap != null)) {
      scope.controller?.existingRange?.preferRows = true;
    }
    scope.rowSelection!.tap(
      t.selection,
      t.delegate,
      t.style,
      index,
      checkbox: checkbox,
      shift: shift,
      command: command,
    );
  }

  void _rowSecondaryTap(int i, Object? k, BuildContext row, TapUpDetails d) {
    final details = _details(
      i,
      k,
      row,
      d.globalPosition,
      d.localPosition,
      d.kind,
    );
    final result =
        _scope(row).table!.gestures?.onRowSecondaryTap?.call(details) ??
        MzGestureResult.forwarded;
    if (!row.mounted || result == MzGestureResult.handled) return;
    final table = _scope(row).table!;
    if (table.contextMenuBuilder == null) return;
    _menuPress(row, i, details.column);
    if (!row.mounted) return;
    _openMenu(row, i, k, d.globalPosition, details.column);
  }

  void _openMenu(BuildContext row, int i, Object? k, Offset pos, Object? col) {
    final keys = delegate.keys.currentState;
    if (!row.mounted || keys == null) return;
    if (_liveRow(keys, i, k) case final live?) {
      keys.openContextMenu(pos, live, column: col);
    }
  }

  static int? _liveRow(MzTableKeysState keys, int index, Object? key) =>
      key != null
      ? keys.widget.rowOf(MzScreenPointer(row: index, rowKey: key, kind: .row))
      : (index >= 0 && index < keys.widget.delegate.rowCount ? index : null);

  void _rowLongPress(int i, Object? k, BuildContext row, MzRowLongPress press) {
    final scope = _scope(row);
    final (:start, :kind) = press;
    if (!_longPressTaken(scope.table!, kind)) {
      if (scope.tip!.value case final tip? when tip.at.by == .press) {
        tip.key.currentState?.ensureTooltipVisible();
      }
      return;
    }
    final details = _details(
      i,
      k,
      row,
      start.globalPosition,
      start.localPosition,
      kind,
    );
    final result =
        scope.table!.gestures?.onRowLongPress?.call(details) ??
        MzGestureResult.forwarded;
    if (!row.mounted || result == MzGestureResult.handled) return;
    final liveTable = _scope(row).table!;
    final keys = liveTable.contextMenuBuilder != null && _menuHolds(kind)
        ? delegate.keys.currentState
        : null;
    if (keys != null) {
      if (_liveRow(keys, i, k) case final live?) {
        _menuPress(row, live, details.column);
        if (!row.mounted) return;
        _openMenu(row, live, k, start.globalPosition, details.column);
      }
    }
  }

  void _menuPress(BuildContext row, int index, Object? column) {
    final scope = _scope(row);
    final t = scope.table!;
    final keys = delegate.keys.currentState;
    final cell = rowFocusColumn(row) ?? column;
    final sel = scope.rowSelection;
    if ((sel?.isSelectedAt(t.selection, t.delegate, t.style, index) ?? false) ||
        (cell != null && (keys?.cellSelected(index, cell) ?? false))) {
      return;
    }
    if (cell != null && pressesCells(t)) {
      keys?.pressCell(index, cell, edit: false);
      if (!row.mounted) return;
    }
    final live = _scope(row);
    if (live.rowSelection != null && index < live.table!.delegate.rowCount) {
      _selectAt(live, index);
    }
  }

  // Whether a long press of a pointer of [kind] is the app's or opens the
  // context menu; else it shows the pressed cell's tooltip.
  static bool _longPressTaken(MzSliverTable table, PointerDeviceKind kind) =>
      table.gestures?.onRowLongPress != null ||
      (table.contextMenuBuilder != null && _menuHolds(kind));

  // Whether a long press of a pointer of [kind] opens the context menu.
  static bool _menuHolds(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.touch;

  // A pointer that may become a long press: when the long press is not
  // taken ([_longPressTaken]), the pressed cell's tooltip is made ready
  // (it shows at the deadline, `RawTooltip`'s manual trigger).
  void _rowLongPressDown(
    int index,
    Object? key,
    BuildContext row,
    LongPressDownDetails d,
  ) {
    if (_longPressTaken(
      _scope(row).table!,
      d.kind ?? PointerDeviceKind.touch,
    )) {
      return;
    }
    showTip(row, index, columnAt(row, d.localPosition), byPress: true);
  }

  static void _rowLongPressCancel(BuildContext row) {
    final tip = _scope(row).tip!;
    if (tip.value?.at.by == MzOpenedBy.press) tip.value = null;
  }

  void _dataHover(BuildContext row, PointerEvent e) {
    if (shapeOf(row)?.row case final RenderMzTableRow box) {
      _rowHover(box.index, box.rowKey, row, e);
    }
  }

  void _dropWaiting(int index) {
    if (waitingTip case final tip?
        when tip.at.row == index && tip.at.by != MzOpenedBy.keys) {
      stopWaiting();
    }
  }

  void _dataExit(int index, BuildContext row, PointerExitEvent e) {
    if (row.mounted ? shapeOf(row)?.row : null
        case final RenderMzTableRow box) {
      final scope = _scope(row);
      if (scope.hover!.value?.row == box.index) _setHover(row, null);
      if (scope.treeGuideHover case final gh? when gh.index == box.index) {
        if (gh.setHover(null, null)) {
          scope.treeGuides?.onGuideHover?.call(null, null);
        }
      }
      _dropWaiting(box.index);
      if ((scope.table?.tooltips?.interactive ?? false) &&
          scope.tip?.value != null) {
        scheduleTipExit(scope.tip!, scope.table!.tooltips!.exitDuration);
      }
    } else {
      delegate.clearHover(index);
      _dropWaiting(index);
    }
  }

  void _rowHover(int index, Object? key, BuildContext row, PointerEvent e) {
    final scope = _scope(row);
    final column = columnAt(row, e.localPosition);
    final at = column == null
        ? null
        : MzTableVicinity(row: index, column: column, rowKey: key);
    if (scope.hover!.value != at) _setHover(row, at);
    if (scope.treeGuides case final guides?
        when guides.needsPointerHitTesting) {
      final shape = shapeOf(row);
      final box = shape?.row;
      // Returns the rail column index when over a guide rail, or null when
      // hovering the row body; passing (index, null) matches mz_slivers so
      // hovering anywhere on a row traces its branch to root.
      final level = shape != null && box is RenderMzTableRow
          ? box.hitTestGuideLevel(e.localPosition - shape.rowOffset)
          : null;
      if (scope.treeGuideHover?.setHover(index, level) ?? false) {
        guides.onGuideHover?.call(index, level);
      }
    }
    showTip(row, index, hovers(e.kind) ? column : null);
  }

  /// Returns whether a pointer of [kind] hovers (a mouse or a stylus), as for
  /// `MouseRegion` and `Tooltip`.
  static bool hovers(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.mouse || kind == PointerDeviceKind.stylus;

  static void _setHover(BuildContext row, MzTableVicinity? at) {
    final scope = _scope(row);
    final hover = scope.hover!;
    final prev = hover.value;
    if (prev == at) return;
    hover.value = at;
    final gestures = scope.table!.gestures;
    if (gestures == null) return;
    if (prev?.row != at?.row) gestures.onRowHover?.call(at?.row);
    gestures.onCellHover?.call(at);
  }

  // ---- The table's geometry, from the row's render objects ----------------

  /// The table's sliver (its semantics node) above the row [row].
  static RenderMzTableNode? tableOf(BuildContext row) {
    final sliver = row.findAncestorRenderObjectOfType<RenderMzTableNode>();
    return sliver != null && sliver.attached ? sliver : null;
  }

  /// The width the table's rows lay out at, or null before its layout.
  static double? tableWidth(BuildContext row) =>
      tableOf(row)?.constraints.crossAxisExtent;

  /// In row focus, the column a press on a row of the table around
  /// [context] lands on: the first one that takes keys.
  static Object? rowFocusColumn(BuildContext context) {
    final scope = _scope(context);
    if (scope.table!.navigation?.focusMode != MzCellFocusMode.row) return null;
    final width = tableWidth(context) ?? double.infinity;
    return MzTableKeysState.rowFocusColumn(scope.plan.displayLeavesAt(width))
        ?.id;
  }

  static bool pressesCells(MzSliverTable table) =>
      table.navigation != null ||
      table.editing != null ||
      (table.selection?.selectsCells ?? false);

  /// Stops a press's edge scroll and a tip's wait (the table goes away).
  void dispose() {
    disposePress();
    disposeTipTimers();
  }
}

/// The global rect of the body of a table on screen at the global [table]
/// rect (between the pinned regions of [plan] at its width; [rtl] puts
/// the leading ones on the right), or null.
@internal
Rect? mzBodyViewport(Rect? table, MzColumnPlan plan, {required bool rtl}) {
  if (table == null) return null;
  final s = plan.solve(table.width);
  final l = table.left + (rtl ? s.trailingPinnedWidth : s.leadingPinnedWidth);
  final r = table.right - (rtl ? s.leadingPinnedWidth : s.trailingPinnedWidth);
  return l >= r
      ? Rect.fromLTWH(
          l.clamp(table.left, table.right),
          table.top,
          0,
          table.height,
        )
      : Rect.fromLTRB(l, table.top, r, table.bottom);
}
