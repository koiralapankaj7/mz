import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/cells/mz_cell_tooltips.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_hiding.dart';
import 'package:mz_table/src/columns/mz_column_menu_host.dart';
import 'package:mz_table/src/columns/mz_column_reordering.dart';
import 'package:mz_table/src/columns/mz_column_resizing.dart';
import 'package:mz_table/src/grouping/mz_table_group_panel.dart';
import 'package:mz_table/src/header/mz_header_cell.dart';
import 'package:mz_table/src/header/mz_header_drag.dart';
import 'package:mz_table/src/header/mz_header_keys.dart'
    show mzAnnounceHeaderSort;
import 'package:mz_table/src/header/mz_table_header.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/rendering/render_mz_header_bands.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_gesture_builder.dart';
import 'package:mz_table/src/rows/mz_table_row_shape.dart';
import 'package:mz_table/src/rows/raw_mz_table_row.dart';
import 'package:mz_table/src/selection/mz_cell_range.dart';
import 'package:mz_table/src/table/mz_sliver_table.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';

/// The header row of a table's State ([MzSliverTable.header]): its cells (the
/// app's, a sorted column's label with its indicator, the column menu button,
/// the move and resize sources), the bands of column groups above it, and what
/// each cell says to a screen reader.
///
/// A State mixin over the column sessions whose sources and actions the cells
/// carry, listed in `on` as `RenderProxyBoxMixin` lists the mixins it builds on
/// (rendering/proxy_box.dart).
@internal
mixin MzHeaderRowBuilder
    on
        State<MzSliverTable>,
        MzColumnStripSession,
        MzColumnResizeSession,
        MzColumnMenuHost,
        MzColumnMoveSession {
  /// The cell under the mouse: the table's one hover.
  @protected
  ValueListenable<MzTableVicinity?> get hover;

  /// The header cell the keyboard focuses, or null.
  @protected
  Object? get headerFocus;

  /// The table's keys, which focus a header cell for a screen reader.
  @protected
  GlobalKey<MzTableKeysState> get keys;

  /// The rows' pointer input, which shapes the header row too.
  @protected
  MzRowGestureBuilder get gestures;

  /// The header row's shape: its taps, right click and hover; it builds again
  /// (the header alone) as the mouse moves to another column's menu button or
  /// hovered label (the header cell of the table's one hover,
  /// [MzColumnMenuHost.hoveredColumnOf]), and as the keyboard reaches another
  /// header cell while the theme styles a focused label ([headerFocus]).
  ///
  /// A method, so that its builder keeps nothing of the slot builder's scope.
  Widget headerShape(MzTableHeader header, int bands) {
    final labels = theme.headerCellTheme.labelStyle;
    final focusStyled = labels?.focused != null;
    final tracksHover = widget.columnMenu != null || labels?.hovered != null;
    return MzHeaderLook(
      listenable: focusStyled ? headerLook : hover,
      look: () => (
        tracksHover ? hoveredColumnOf(columnPlan, hover.value) : null,
        focusStyled ? headerFocus : null,
      ),
      builder: (context) =>
          gestures.buildHeader(context, headerRow(header, bands)),
    );
  }

  /// What the header's look follows while the theme styles a focused
  /// label: the hover, the cursor and the table's focus ([headerFocus]);
  /// made with the table's controller.
  late Listenable headerLook;

  bool _isGroupDrag(MzColumn column) =>
      column.id != widget.selection?.checkboxColumn?.id &&
      MzTableGroupPanel.groups(widget.grouping, column);

  // The header's cell of a sorted column: its label with the sort
  // indicator, as `DataTable`'s heading shows an arrow.
  Widget? _headerCell(BuildContext context, MzColumn column) {
    final labelled = _labelsHeaderCell(column);
    final cell = _headerContent(context, column, labelled: labelled);
    final moves = widget.columnReordering != null && movesColumn(column);
    final drags = moves || (widget.grouping != null && _isGroupDrag(column));
    final resizes = widget.columnResizing?.resizes(column) ?? false;
    if (!drags && !resizes) return cell;
    // The cell's node says the label beside its sort tap and move actions:
    // the label widget under the drag and resize sources says nothing again.
    final core = cell ?? ExcludeSemantics(child: MzHeaderLabel(column: column));
    final result = resizes ? resizeSemantics(context, column, core) : core;
    return drags ? columnMoveSources(column, result, moves: moves) : result;
  }

  // The content of [column]'s header cell: the app's widget, else a
  // sorted column's label with its sort indicator (a hovered or focused
  // one's in the theme's hovered or focused label style), else null (the
  // row paints the label).
  Widget? _headerContent(
    BuildContext context,
    MzColumn column, {
    required bool labelled,
  }) {
    final own = widget.header?.cellBuilder?.call(context, column);
    if (own != null) return own;
    final sorting = widget.sorting;
    final labels = theme.headerCellTheme.labelStyle;
    final cm = widget.columnMenu;
    final hoveredId = cm == null && labels?.hovered == null
        ? null
        : hoveredColumnOf(columnPlan, hover.value);
    final hovered = labels?.hovered != null && hoveredId == column.id;
    final focused = labels?.focused != null && headerFocus == column.id;
    if (widget.header?.partsBuilder case final arrange?) {
      final parts = MzHeaderCellParts.of(
        context,
        column,
        order: sorting?.orderOf(column.id),
        index: sorting?.indexOf(column.id),
        filtered: widget.filtering?.isFiltered(column.id) ?? false,
        hovered: hovered,
        focused: focused,
        menuButton: cm == null
            ? null
            : columnMenuButton(context, column, hoveredId, always: true),
        menuShown: hoveredId == column.id,
      );
      if (arrange(context, parts) case final built?) return built;
    }
    final inParts = column.headerBuilder == null;
    final menu = cm == null
        ? null
        : columnMenuButton(context, column, hoveredId, inParts: inParts);
    if (column.headerBuilder case final header?) {
      final child = header(context);
      return menu == null
          ? child
          : MzHeaderPartsClip(
              child: Row(
                children: [
                  Expanded(child: MzHeaderPartsLabel(child: child)),
                  menu,
                ],
              ),
            );
    }
    final order = sorting?.orderOf(column.id);
    final filtered = widget.filtering?.isFiltered(column.id) ?? false;
    if (order == null && !filtered && menu == null && !hovered && !focused) {
      return null;
    }
    return MzSortedHeaderCell(
      column: column,
      order: order,
      filtered: filtered,
      hovered: hovered,
      focused: focused,
      index: sorting?.indexOf(column.id),
      menuButton: menu,
      labelled: labelled,
    );
  }

  // Whether [column]'s header cell node says its label itself
  // (`MzHeaderCellWords.label`): the table's own label, drag source and
  // resize semantics or not, is on the one node with its sort tap and
  // state (labeledTapTargetGuideline), as the 1.x table's header cell was.
  bool _labelsHeaderCell(MzColumn column) =>
      widget.header?.cellBuilder == null &&
      widget.header?.partsBuilder == null &&
      column.headerBuilder == null;

  /// The header row, under [bands] bands of column groups stacked by
  /// [MzHeaderBands].
  Widget headerRow(MzTableHeader header, int bands) {
    final strings = MzTableLocalizations.of(context);
    final labels = strings.semanticsLabels
        .merge(widget.semanticsLabels)
        .merge(header.semanticsLabels);
    final row = RawMzTableRow(
      role: .header,
      extent: header.height,
      autoHeight: header.autoHeight,
      cellText: MzTableHeader.labels,
      cellBuilder: _headerCell,
      onOpenStrip: openStrip,
      headerWords: (column) => _headerWords(column, labels, strings),
    );
    if (columnPlan.firstGroup == null || bands == 0) return row;
    return MzHeaderBands(
      children: [
        for (var band = 0; band < bands; band++)
          RawMzTableRow(
            role: .band,
            autoHeight: header.autoHeight,
            groupCellBuilder: header.bandCellBuilder,
          ),
        row,
      ],
    );
  }

  MzHeaderCellWords? _headerWords(
    MzColumn column,
    MzTableSemanticsLabels labels,
    MzTableLocalizations strings,
  ) {
    if (column.id == widget.selection?.checkboxColumn?.id) return null;
    final sorting = widget.sorting;
    final sorts = sorting != null && sorting.sorts(column);
    final order = sorting?.orderOf(column.id);
    final index = sorting?.indexOf(column.id);
    final value = [
      if (order == .ascending) ?labels.sortedAscending,
      if (order == .descending) ?labels.sortedDescending,
      if (index != null) ?labels.sortPriority?.call(index),
    ].join(', ');
    final menu = widget.columnMenu != null && hasColumnMenu(column);
    final label = _labelsHeaderCell(column) ? column.label : null;
    final nav = widget.navigation;
    final focuses = (nav?.header ?? false) && nav!.focusMode != .none;
    final moveActions =
        widget.columnReordering != null && movesColumn(column)
            ? columnMoveActions(context, column)
            : null;
    if (value.isEmpty &&
        !sorts &&
        !menu &&
        label == null &&
        !focuses &&
        (moveActions == null || moveActions.isEmpty)) {
      return null;
    }
    return (
      label: label,
      value: value.isEmpty ? null : value,
      tapHint: sorts ? labels.sortHint : null,
      onTap: sorts ? () => _semanticHeaderTap(column.id) : null,
      menuLabel: menu ? strings.columnMenu : null,
      onMenu: menu ? () => openColumnMenuByKey(column.id, .zero) : null,
      onFocus: focuses
          ? () => keys.currentState?.focusHeaderCell(column.id)
          : null,
      moveActions: moveActions == null || moveActions.isEmpty
          ? null
          : moveActions,
    );
  }

  void _semanticHeaderTap(Object columnId) {
    if (!mounted ||
        !(keys.currentState?.commitOpenEdit() ?? true) ||
        !mounted) {
      return;
    }
    final column = columnPlan.leavesById[columnId];
    if (column == null ||
        widget.header?.onColumnTap?.call(column) == .handled ||
        !mounted) {
      return;
    }
    final sorting = widget.sorting;
    if (sorting == null || !sorting.sorts(column)) return;
    final change = sorting.changeFor(columnId);
    sorting.onSort(change);
    if (mounted) mzAnnounceHeaderSort(context, widget.header, change);
  }
}

/// The header row's pointer input (§2.6), a part of the rows' gestures
/// ([MzRowGestureBuilder]): a tap sorts or selects its column, a double tap, a
/// right click and a hold report it or open its menu, and the mouse shows its
/// tooltip, its menu button and its hovered label.
///
/// As `TextSelectionGestureDetectorBuilder` keeps each input's handler beside
/// the others, these read the table's settings as the user acts.
@internal
mixin MzHeaderGestures {
  /// The table's own actions the gestures call.
  MzRowGestureBuilderDelegate get delegate;

  /// The id of the column under [local] in the row shape [row].
  Object? columnAt(BuildContext row, Offset local);

  /// Readies the tooltip of column [id]'s cell in the row of [index] (-1:
  /// the header) under [row]; null [id] drops it.
  void showTip(BuildContext row, int index, Object? id);

  /// The tooltip currently waiting to appear (`MzCellTipWait.waitingTip`).
  MzCellTip? get waitingTip;

  /// Cancels any waiting tooltip (`MzCellTipWait.stopWaiting`).
  void stopWaiting();

  static MzTableScope _scope(BuildContext context) =>
      MzTableScope.eventOf(context);

  /// The shape of the header row [header], built in [context] (under the
  /// table's scope): a tap sorts (with sorting on), a right click opens
  /// the column menu (with one), the mouse shows a column's header
  /// tooltip, its menu button and its hovered label style.
  Widget buildHeader(BuildContext context, Widget header) {
    final scope = _scope(context);
    final table = scope.table!;
    final settings = table.header;
    final holds =
        table.columnMenu != null || settings?.onColumnLongPress != null;
    final (plan, budget) = (scope.plan, table.pinning?.budget);
    final menus =
        (table.columnMenu != null ||
            scope.theme.headerCellTheme.labelStyle?.hovered != null) &&
        plan.appLeaves.any(delegate.headerHovers);
    final trackMouse = menus || table.columnResizing != null || plan.headerTips;
    final strips =
        (table.columnHiding != null || budget != null) && delegate.stripsTap;
    return MzTableRowShape(
      onTap:
          table.sorting == null &&
              !strips &&
              settings?.onColumnTap == null &&
              !(table.selection?.cellSelection?.columns ?? false) &&
              table.columnResizing == null
          ? null
          : _headerTap,
      onDoubleTap: settings?.onColumnDoubleTap == null
          ? null
          : _headerDoubleTap,
      onSecondaryTap:
          table.columnMenu == null && settings?.onColumnSecondaryTap == null
          ? null
          : _headerSecondaryTap,
      onLongPress: holds ? _headerHoldStart : null,
      onLongPressEnd: holds ? _headerHold : null,
      longPressDevices: mzHoldDevices,
      onEnter: trackMouse ? _headerEnter : null,
      onHover: trackMouse || budget != null || plan.hasMinimized
          ? _headerHover
          : null,
      onExit: trackMouse || budget != null || plan.hasMinimized
          ? (row, _) => _headerExit(row)
          : null,
      child: header,
    );
  }

  void _headerEnter(BuildContext row, PointerEnterEvent e) =>
      _headerPointerAt(row, e.localPosition, e.position, e.kind);

  void _headerHover(BuildContext row, PointerHoverEvent e) =>
      _headerPointerAt(row, e.localPosition, e.position, e.kind);

  bool _overBands(BuildContext row, Offset global) =>
      _scope(row).plan.firstGroup != null &&
      switch (MzRowGestureBuilder.shapeOf(row)?.row) {
        final RenderMzHeaderBands b => b.isOverBands(b.globalToLocal(global)),
        _ => false,
      };

  void _headerPointerAt(
    BuildContext row,
    Offset local,
    Offset global,
    PointerDeviceKind kind,
  ) {
    final id = !_overBands(row, global) && MzRowGestureBuilder.hovers(kind)
        ? columnAt(row, local)
        : null;
    showTip(row, -1, id);
    final scope = _scope(row);
    if (scope.table!.columnMenu == null &&
        scope.theme.headerCellTheme.labelStyle?.hovered == null) {
      return;
    }
    final hover = scope.hover!;
    final at = id == null ? null : MzTableVicinity(row: -1, column: id);
    if (at != null || hover.value?.row == -1) hover.value = at;
  }

  void _headerExit(BuildContext row) {
    if (row.mounted && _scope(row).hover!.value?.row == -1) {
      _scope(row).hover!.value = null;
    }
    if (waitingTip case final tip?
        when tip.at.row == -1 && tip.at.by != .keys) {
      stopWaiting();
    }
  }

  Object? _held;

  void _headerHoldStart(BuildContext row, MzRowLongPress press) {
    final d = press.start;
    final col = _headerColumnAt(row, d.localPosition, d.globalPosition);
    final report = _scope(row).table!.header?.onColumnLongPress;
    if (report != null) {
      _held = null;
      if (col != null) report(col);
    } else {
      _held = col?.id;
    }
  }

  MzColumn? _headerColumnAt(BuildContext row, Offset local, Offset global) {
    if (_overBands(row, global)) return null;
    final id = columnAt(row, local);
    return id == null ? null : _scope(row).plan.columnById(id);
  }

  void _headerDoubleTap(BuildContext row, TapDownDetails d) {
    if (_headerColumnAt(row, d.localPosition, d.globalPosition) case final c?) {
      _scope(row).table!.header?.onColumnDoubleTap?.call(c);
    }
  }

  void _headerHold(BuildContext row, LongPressEndDetails d) {
    final id = _held;
    _held = null;
    if (id != null &&
        _headerColumnAt(row, d.localPosition, d.globalPosition)?.id == id) {
      delegate.openColumnMenu(id, d.globalPosition);
    }
  }

  bool _commitEdit(BuildContext row) =>
      (delegate.keys.currentState?.commitOpenEdit() ?? true) && row.mounted;

  void _headerSecondaryTap(BuildContext row, TapUpDetails d) {
    final column = _headerColumnAt(row, d.localPosition, d.globalPosition);
    if (column == null || !_commitEdit(row)) return;
    final table = _scope(row).table!;
    if (table.header?.onColumnSecondaryTap case final report?) {
      report(column, d.globalPosition);
    } else if (table.columnMenu != null) {
      delegate.openColumnMenu(column.id, d.globalPosition);
    }
  }

  void _headerTap(BuildContext row, TapDragUpDetails d) {
    final column = _headerColumnAt(row, d.localPosition, d.globalPosition);
    if (column == null || delegate.openStrip(column.id) || !row.mounted) return;
    final initTable = _scope(row).table!;
    if (column.id == initTable.selection?.checkboxColumn?.id ||
        !_commitEdit(row)) {
      return;
    }
    final kb = HardwareKeyboard.instance;
    final shift = kb.isShiftPressed;
    final add = kb.isControlPressed || kb.isMetaPressed;
    final intent = _scope(row).table!.header?.onColumnTap?.call(column);
    if (!row.mounted) return;
    final scope = _scope(row);
    final table = scope.table!;
    final sorting = table.sorting;
    switch (intent) {
      case .handled:
        return;
      case null when sorting != null && sorting.sorts(column):
      case .sort:
        sorting?.onSort(sorting.changeFor(column.id, additive: shift));
      case null || .select:
        final selection = table.selection;
        if ((selection?.cellSelection?.columns ?? false) &&
            column.can(.select)) {
          final order = shift
              ? [
                  for (final c in scope.plan.displayLeaves)
                    if (c.can(.select) &&
                        !c.minimized &&
                        c.id != selection?.checkboxColumn?.id)
                      c.id,
                ]
              : null;
          MzRangeSelect.tapHeader(
            selection!,
            scope.controller!.range,
            column.id,
            table.delegate.rowCount,
            add: add,
            extend: shift,
            columnOrder: order,
          );
          delegate.keys.currentState?.widget.focusNode.requestFocus();
        } else if (table.columnResizing != null && table.navigation == null) {
          delegate.selectResizeColumn(column.id);
          delegate.keys.currentState?.widget.focusNode.requestFocus();
        }
    }
  }
}
