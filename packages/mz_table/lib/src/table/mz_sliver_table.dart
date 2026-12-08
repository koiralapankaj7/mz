import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mz_slivers/mz_slivers.dart';
import 'package:mz_table/src/cells/mz_cell_geometry.dart';
import 'package:mz_table/src/cells/mz_cell_marks.dart';
import 'package:mz_table/src/cells/mz_cell_tooltips.dart';
import 'package:mz_table/src/clipboard/mz_table_clipboard.dart';
import 'package:mz_table/src/columns/mz_column.dart';
import 'package:mz_table/src/columns/mz_column_hiding.dart';
import 'package:mz_table/src/columns/mz_column_menu.dart';
import 'package:mz_table/src/columns/mz_column_menu_host.dart';
import 'package:mz_table/src/columns/mz_column_plan.dart';
import 'package:mz_table/src/columns/mz_column_reordering.dart';
import 'package:mz_table/src/columns/mz_column_resizing.dart';
import 'package:mz_table/src/context_menu/mz_table_context_menu.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/filtering/mz_filter_row.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart';
import 'package:mz_table/src/footer/mz_table_footer.dart';
import 'package:mz_table/src/grouping/mz_group_rows.dart';
import 'package:mz_table/src/grouping/mz_table_grouping.dart';
import 'package:mz_table/src/header/mz_table_header.dart';
import 'package:mz_table/src/header/mz_table_header_row.dart';
import 'package:mz_table/src/localizations/mz_table_localizations.dart';
import 'package:mz_table/src/navigation/mz_cell_cursor.dart';
import 'package:mz_table/src/navigation/mz_table_intents.dart';
import 'package:mz_table/src/navigation/mz_table_keys.dart';
import 'package:mz_table/src/navigation/mz_table_navigation.dart';
import 'package:mz_table/src/navigation/mz_table_tab_stop.dart';
import 'package:mz_table/src/pinning/mz_table_pinning.dart';
import 'package:mz_table/src/rendering/mz_cursor_range_marks.dart';
import 'package:mz_table/src/rendering/mz_table_node.dart';
import 'package:mz_table/src/rendering/mz_text_cache.dart';
import 'package:mz_table/src/rendering/render_mz_table_row.dart';
import 'package:mz_table/src/rows/mz_row_details.dart';
import 'package:mz_table/src/rows/mz_row_gesture_builder.dart';
import 'package:mz_table/src/rows/mz_row_gestures.dart';
import 'package:mz_table/src/rows/mz_row_reordering.dart';
import 'package:mz_table/src/rows/mz_row_swiping.dart';
import 'package:mz_table/src/rows/mz_table_delegate.dart';
import 'package:mz_table/src/rows/mz_table_placeholder.dart';
import 'package:mz_table/src/rows/mz_table_rows.dart';
import 'package:mz_table/src/rows/mz_table_tree.dart';
import 'package:mz_table/src/scrolling/mz_table_scroll_context.dart';
import 'package:mz_table/src/scrolling/mz_table_scrollbars.dart';
import 'package:mz_table/src/selection/mz_checkbox_column.dart';
import 'package:mz_table/src/selection/mz_table_selection.dart';
import 'package:mz_table/src/sorting/mz_table_sorting.dart';
import 'package:mz_table/src/table/mz_screen_pointer.dart';
import 'package:mz_table/src/table/mz_table_controller.dart';
import 'package:mz_table/src/table/mz_table_scope.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// The declared height of the data row at [index], or null for the
/// table's row height (grown to the cells that drive the height).
///
/// Flutter's `ItemExtentBuilder` (rendering/sliver.dart) without its
/// `SliverLayoutDimensions`: the list under the table reads the extents
/// once per change of the rows, not in each layout.
typedef MzTableItemExtentBuilder = double? Function(int index);

/// A table as a sliver: a header row, the [delegate]'s rows in [columns]
/// and an optional footer, for a [CustomScrollView] of the app's own.
///
/// The sliver form of `MzTable`, as `SliverList` is of `ListView`
/// (widgets/sliver.dart); `MzTable` is this sliver in a
/// [CustomScrollView], so both forms run one code path. The rows read
/// their cells by index as they lay out and paint (`MzColumn.text`,
/// `MzColumn.value`, ...), so a build of the table builds no cell.
///
/// The header (slot 0, with the delegate's first
/// `MzTablePinning.leadingRowCount` rows) and the footer (the last slot,
/// with the last `MzTablePinning.trailingRowCount` rows and the
/// horizontal scrollbar strip) are the list's level-0 pinned header and
/// footer, so the rows scroll between them.
///
/// The columns scroll sideways under the table's own positions: one for
/// the columns between the pins, and one for each pinned scroll area
/// (`MzTablePinning.leadingExtent` / `trailingExtent`). The app drives
/// the body's through [horizontalDetails]' controller, and each area's
/// through [leadingAreaDetails] / [trailingAreaDetails].
class MzSliverTable extends StatefulWidget {
  /// A table of [delegate]'s rows in [columns].
  const MzSliverTable({
    required this.delegate,
    required this.columns,
    super.key,
    this.horizontalDetails,
    this.leadingAreaDetails,
    this.trailingAreaDetails,
    this.header = const MzTableHeader(),
    this.footer,
    this.itemExtent,
    this.itemExtentBuilder,
    this.estimatedItemExtent,
    this.estimatedGroupRowExtent,
    this.style,
    this.pinning,
    this.gestures,
    this.selection,
    this.sorting,
    this.filtering,
    this.cellMarks,
    this.rowSwiping,
    this.tooltips,
    this.mergedCells,
    this.emptyBuilder,
    this.emptyHasScrollBody = false,
    this.foregroundBuilder,
    this.performance = const MzTablePerformance(),
    this.mountOverFrames = false,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this._navigation,
    this.clipboard,
    this.editing,
    this.grouping,
    this.tree,
    this.rowDetails,
    this.placeholder,
    this.contextMenuBuilder,
    this.contextMenuAnimationStyle,
    this.columnMenu,
    this.columnResizing,
    this.columnReordering,
    this.columnHiding,
    this.rowReordering,
  }) : assert(
         itemExtent == null || itemExtentBuilder == null,
         'Give itemExtent or itemExtentBuilder, not both.',
       );

  /// A table of [rowCount] data rows, read by index, as
  /// `SliverList.builder`: [rowKey] gives a row an identity that keeps
  /// its state when it moves, and [indexOfRowKey] finds it again.
  ///
  /// The rows changed when [rowCount] or `dataVersion` did (compared with
  /// `==`, `MzTableDelegate.dataVersion`): a parent rebuild that keeps both
  /// reads no row again. Rows whose data changes with the same count (an
  /// edit, a sort) pass a new `dataVersion`, such as the list they come
  /// from when a new list replaces it, or a counter the data bumps.
  MzSliverTable.builder({
    required int rowCount,
    required this.columns,
    Object? Function(int index)? rowKey,
    int? Function(Object key)? indexOfRowKey,
    Iterable<int>? Function(Object columnId)? fitRows,
    MzTreeNode? Function(int index)? treeAt,
    Object? dataVersion,
    super.key,
    this.horizontalDetails,
    this.leadingAreaDetails,
    this.trailingAreaDetails,
    this.header = const MzTableHeader(),
    this.footer,
    this.itemExtent,
    this.itemExtentBuilder,
    this.estimatedItemExtent,
    this.estimatedGroupRowExtent,
    this.style,
    this.pinning,
    this.gestures,
    this.selection,
    this.sorting,
    this.filtering,
    this.cellMarks,
    this.rowSwiping,
    this.tooltips,
    this.mergedCells,
    this.emptyBuilder,
    this.emptyHasScrollBody = false,
    this.foregroundBuilder,
    this.performance = const MzTablePerformance(),
    this.mountOverFrames = false,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this._navigation,
    this.clipboard,
    this.editing,
    this.grouping,
    this.tree,
    this.rowDetails,
    this.placeholder,
    this.contextMenuBuilder,
    this.contextMenuAnimationStyle,
    this.columnMenu,
    this.columnResizing,
    this.columnReordering,
    this.columnHiding,
    this.rowReordering,
  }) : assert(
         itemExtent == null || itemExtentBuilder == null,
         'Give itemExtent or itemExtentBuilder, not both.',
       ),
       delegate = MzTableBuilderDelegate(
         rowCount: rowCount,
         rowKey: rowKey,
         indexOfRowKey: indexOfRowKey,
         fitRows: fitRows,
         treeAt: treeAt,
         dataVersion: dataVersion,
       );

  /// The rows, read by index.
  final MzTableDelegate delegate;

  /// The columns, and the groups over them.
  final List<MzColumnNode> columns;

  /// The sideways scrolling: the body's controller and physics; null
  /// makes the table's own controller. The direction always comes from
  /// [Directionality] (O7), as today's table takes it: the rows mirror
  /// with the text, so its `direction` is not read.
  final ScrollableDetails? horizontalDetails;

  /// The sideways scrolling of the leading pinned scroll area
  /// (`MzTablePinning.leadingExtent`): its controller; null makes the
  /// table's own. One `ScrollableDetails` per scrolled part, as
  /// `TwoDimensionalScrollView` takes `verticalDetails` and
  /// `horizontalDetails`; the physics and direction are
  /// [horizontalDetails]', so the parts scroll alike.
  final ScrollableDetails? leadingAreaDetails;

  /// The trailing pinned scroll area's (`MzTablePinning.trailingExtent`),
  /// as [leadingAreaDetails].
  final ScrollableDetails? trailingAreaDetails;

  /// The heading row; null for none.
  final MzTableHeader? header;

  /// The row under the rows (totals, or the app's cells); null for none.
  final MzTableFooter? footer;

  /// The height of every data row; null for the theme's.
  final double? itemExtent;

  /// The height of each data row; null for [itemExtent].
  final MzTableItemExtentBuilder? itemExtentBuilder;

  /// The height assumed for rows that measure (no [itemExtent], or an
  /// [itemExtentBuilder] that answers null, or an open detail area) before
  /// they do; null to measure one row first
  /// ([MzSliverLayout.estimatedItemExtent]).
  final double? estimatedItemExtent;

  /// The height assumed for pinned group rows that measure (an
  /// [itemExtentBuilder] that answers null for them) before they do; null
  /// to measure one first ([MzSliverLayout.estimatedHeaderExtent]).
  final double? estimatedGroupRowExtent;

  /// The app's row, column and cell looks.
  final MzTableStyle? style;

  /// The pinned columns' and rows' settings; null pins nothing beyond the
  /// columns' own `MzColumn.pin`.
  final MzTablePinning? pinning;

  /// The row and cell callbacks (taps, presses, hover); null for none.
  final MzTableGestures? gestures;

  /// What the user may select: rows (the app's, and how input selects
  /// them), cell ranges or whole columns; null selects nothing.
  final MzTableSelection? selection;

  /// The sort the header shows, and header taps that ask for another;
  /// null: headers do not sort.
  final MzTableSorting? sorting;

  /// The filter row under the header (its boxes report what is typed per
  /// column) and the header's filtered columns; null: no filtering.
  final MzTableFiltering? filtering;

  /// The cells' marks from data (formats, find marks, flashes, dirty
  /// marks), which the rows listen to; null for none.
  final MzCellMarks? cellMarks;

  /// Swipe actions of the data rows (touch); null: rows do not swipe.
  final MzRowSwiping? rowSwiping;

  /// Cell tooltips and notes (hover, long press); null: no cell shows a
  /// tooltip (a column's `MzColumn.headerTooltip` still shows).
  final MzCellTooltips? tooltips;

  /// Cells that span columns or continue the cell above
  /// ([MzMergedCells]); a column's [MzColumn.spanRows] merges without it.
  final MzMergedCells? mergedCells;

  /// Shown after the header while [delegate] has no rows, above the
  /// footer, as the table's one row (a row node with one cell for screen
  /// readers); null shows the bare header.
  final WidgetBuilder? emptyBuilder;

  /// Whether the [emptyBuilder] view scrolls itself, as
  /// [SliverFillRemaining.hasScrollBody].
  final bool emptyHasScrollBody;

  /// Builds a widget drawn over the rows' visible part, under the rows
  /// pinned at the top (the header, its bands, the leading pinned rows),
  /// as `CustomPaint.foregroundPainter` paints over its child: a drawing
  /// across rows, such as a timeline's dependency lines. It is as big as
  /// the part of the rows that shows and takes the pointer only where its
  /// own widgets do. It places itself from the table it is in
  /// ([MzSliverTable.planOf], `MzTableForeground.maybeOf`). Null for none.
  final WidgetBuilder? foregroundBuilder;

  /// What the table keeps laid out beyond the screen, and how its list
  /// mounts rows.
  final MzTablePerformance performance;

  /// Whether the rows on screen mount over the table's first
  /// [mountFrames] frames rather than all in its first frame.
  ///
  /// False (the default) mounts them all in the first frame, as a
  /// `ListView` does. A screen of rows with heavy widget cells can take
  /// longer than a frame to mount; an app that must keep every frame
  /// within its budget sets this to true, and each of those frames mounts
  /// a share of the rows on screen, top first (the rows that wait show
  /// the table's background). Rows of a declared height ([itemExtent],
  /// [itemExtentBuilder]) wait so; measured rows mount at once, as their
  /// height comes from their layout. The rows beyond the screen fill in as
  /// [MzTablePerformance.pacing] paces them. It is that pacing with
  /// `MzMountPacing.firstLayoutFrames` set (without one,
  /// `MzMountPacing(mountBudgetIncludesLayout: true)`); off, nothing waits
  /// and nothing more is made.
  final bool mountOverFrames;

  /// How many frames [mountOverFrames] spreads the first rows on screen
  /// over (2 to 3 frames, owner ruling 2026-11-30).
  static const int mountFrames = 3;

  /// The table's screen state shared with the widgets beside it (cursor,
  /// cell ranges, editor draft); null makes the table's own, as
  /// `TextField` makes its own `TextEditingController`.
  final MzTableController? controller;

  /// The table's keyboard focus node; null makes the table's own, as
  /// `EditableText.focusNode`.
  final FocusNode? focusNode;

  /// Whether the table takes the focus as it mounts ([Focus.autofocus]).
  final bool autofocus;

  final MzTableNavigation? _navigation;

  /// The table's keys: a cell or row cursor moved by the arrows and the
  /// other keys ([MzTableNavigation.cells], [MzTableNavigation.rows]).
  ///
  /// When null, a table that selects or edits ([selection], [editing]) takes
  /// the keys of [MzTableNavigation.cells] (WCAG 2.1.1: what the mouse does,
  /// the keyboard does, as in AG Grid and MUI X), and any other table none.
  /// `MzTableNavigation.cells(focusMode: MzCellFocusMode.none)` turns them
  /// off: the table then selects and edits with the pointer only.
  MzTableNavigation? get navigation =>
      _navigation ?? selection?.defaultNavigation ?? editing?.defaultNavigation;

  /// The clipboard keys (copy, cut, paste, clear); null for none.
  final MzTableClipboard? clipboard;

  /// Cell and row editors (`MzColumn.editor`, `MzTableEditing.editorFor`)
  /// and what they report: the table mounts an editor in the cell of its
  /// open edit (Enter, F2, typing on the focused cell, a tap on it),
  /// parses and validates what the user commits and reports it
  /// ([MzTableEditing.onEdit]); the app writes it. Null: the cells are
  /// read-only.
  final MzTableEditing? editing;

  /// The group rows' looks, how they stick and what a tap on one
  /// reports ([MzTableGrouping]). Null leaves every row an item of the
  /// list (no row kinds are read for the list, no group row sticks): group
  /// rows are the delegate's [MzTableDelegate.buildSpecialRow], inert.
  final MzTableGrouping? grouping;

  /// The tree column ([MzTableTree]): the indent and marker of the rows'
  /// [MzTableDelegate.treeAt]; null for none.
  final MzTableTree? tree;

  /// The detail areas under data rows ([MzRowDetails]); null for none.
  final MzRowDetails? rowDetails;

  /// How rows not loaded yet ([MzTableRowKind.placeholder]) look:
  /// skeleton bars where the delegate builds no row; null leaves them to
  /// the delegate ([MzTableDelegate.buildSpecialRow]).
  final MzTablePlaceholder? placeholder;

  /// The table's context menu, opened by the menu key and Shift+F10 at the
  /// focused cell; null for none.
  final MzTableContextMenuBuilder? contextMenuBuilder;

  /// How the context menu opens and closes: a popup menu's timing (its
  /// fade, and the reveal of `MzTableMaterialContextMenu.popup`) when
  /// null, at once with [AnimationStyle.noAnimation]; as
  /// `PopupMenuButton.popUpAnimationStyle`.
  final AnimationStyle? contextMenuAnimationStyle;

  /// The column menu of the header cells (a right click on one), whose
  /// entries report through the table's features; null for none.
  final MzColumnMenu? columnMenu;

  /// Column resizing: a handle at the trailing edge of each resizable
  /// column's header cell, Alt+Left and Alt+Right on the focused cell, a
  /// screen reader's increase and decrease; reported, the app keeps the
  /// widths ([MzColumnResizeEnd.applyTo]). Null: no handles.
  final MzColumnResizing? columnResizing;

  /// Column moves: a header cell dragged sideways (a mouse at once, a
  /// finger after a hold), the header's Ctrl+Shift+Left and Right,
  /// a screen reader's move actions; reported, the app keeps the order
  /// ([MzColumnReorderEnd.applyTo]). Null: the columns do not move.
  final MzColumnReordering? columnReordering;

  /// Column hiding: a tap on a minimized column's strip opens it (one the
  /// pin budget minimized, as screen state); reported, the app keeps the
  /// columns ([MzColumnHidingChange.applyTo]). Null: only the budget's
  /// strips open.
  final MzColumnHiding? columnHiding;

  /// Row moves: a row dragged up or down (a mouse at once, a finger after
  /// a hold, or from an `MzRowDragHandle`), Alt+Up, Alt+Down, Alt+Home and
  /// Alt+End on the focused row, a screen reader's move actions; reported,
  /// the app keeps the order ([MzRowReorderEnd.applyTo]). Null: the rows
  /// do not move.
  final MzRowReordering? rowReordering;

  /// The column plan of the table around [context]: for a header slot,
  /// a special row or another descendant of the table. The descendant
  /// builds again for a new plan only, as `MediaQuery.sizeOf` depends on
  /// the size alone.
  static MzColumnPlan planOf(BuildContext context) =>
      MzTableScope.planOf(context);

  /// [planOf], or null outside a table.
  static MzColumnPlan? maybePlanOf(BuildContext context) =>
      MzTableScope.maybePlanOf(context);

  /// The sideways scroll position of the body of the table around
  /// [context], as `Scrollable.maybeOf` gives a scroll view's; null outside
  /// a table or while the body does not scroll.
  static ScrollPosition? horizontalPositionOf(BuildContext context) =>
      switch (MzTableScope.horizontalOf(context)) {
        final ScrollPosition position => position,
        _ => null,
      };

  /// Where the cursor of the table around [context] shows
  /// ([MzTableNavigation.focusMode]; none outside a table or without
  /// [navigation] or [selection]). [context] builds again when it changes.
  static MzCellFocusMode focusModeOf(BuildContext context) =>
      MzTableScope.focusModeOf(context);

  /// The controller the table around [context] shows (for a cell that
  /// checks it is its own), or null outside a table; no dependency.
  static MzTableController? maybeControllerOf(BuildContext context) =>
      context.findAncestorStateOfType<_MzSliverTableState>()?.controller;

  @override
  State<MzSliverTable> createState() => _MzSliverTableState();

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    void opt(String n, Object? v) =>
        a(DiagnosticsProperty(n, v, defaultValue: null));
    void has<T>(String n, T? v) => a(ObjectFlagProperty<T>.has(n, v));
    void flag(String n, String t, {required bool value}) =>
        a(FlagProperty(n, value: value, ifTrue: t));
    a(DiagnosticsProperty('delegate', delegate));
    a(IntProperty('columns', columns.length));
    opt('horizontalDetails', horizontalDetails);
    opt('leadingAreaDetails', leadingAreaDetails);
    opt('trailingAreaDetails', trailingAreaDetails);
    opt('header', header);
    opt('footer', footer);
    a(DoubleProperty('itemExtent', itemExtent, defaultValue: null));
    has<MzTableItemExtentBuilder>('itemExtentBuilder', itemExtentBuilder);
    a(DoubleProperty('estimatedItemExtent', estimatedItemExtent));
    a(DoubleProperty('estimatedGroupRowExtent', estimatedGroupRowExtent));
    opt('style', style);
    opt('pinning', pinning);
    opt('gestures', gestures);
    opt('selection', selection);
    opt('sorting', sorting);
    opt('filtering', filtering);
    opt('cellMarks', cellMarks);
    opt('rowSwiping', rowSwiping);
    opt('tooltips', tooltips);
    opt('mergedCells', mergedCells);
    has<WidgetBuilder>('emptyBuilder', emptyBuilder);
    has<WidgetBuilder>('foregroundBuilder', foregroundBuilder);
    flag(
      'emptyHasScrollBody',
      'empty view scrolls itself',
      value: emptyHasScrollBody,
    );
    a(DiagnosticsProperty('performance', performance));
    flag('mountOverFrames', 'mounts over frames', value: mountOverFrames);
    opt('controller', controller);
    opt('focusNode', focusNode);
    flag('autofocus', 'autofocus', value: autofocus);
    opt('navigation', navigation);
    opt('clipboard', clipboard);
    opt('editing', editing);
    opt('grouping', grouping);
    opt('tree', tree);
    opt('rowDetails', rowDetails);
    opt('placeholder', placeholder);
    has<MzTableContextMenuBuilder>('contextMenuBuilder', contextMenuBuilder);
    opt('contextMenuAnimationStyle', contextMenuAnimationStyle);
    opt('columnMenu', columnMenu);
    opt('columnResizing', columnResizing);
    opt('columnReordering', columnReordering);
    opt('columnHiding', columnHiding);
    opt('rowReordering', rowReordering);
  }
}

class _MzSliverTableState extends State<MzSliverTable>
    with
        TickerProviderStateMixin<MzSliverTable>,
        MzCellMarksFlash,
        WidgetsBindingObserver,
        MzTableScrollContext,
        MzGroupRowBuilder,
        MzRowExpansion,
        MzColumnStripSession,
        MzColumnResizeSession,
        MzColumnMenuHost,
        MzColumnMoveSession,
        MzHeaderRowBuilder,
        MzRowReorderSession,
        MzColumnPlanning,
        MzTableThemeResolution,
        MzTableNodeBuilder,
        MzFilterRowSlot,
        MzTableRowSlots
    implements MzTableViewClient, MzRowGestureBuilderDelegate {
  @override
  MzTableKeysState? get menuKeys => _keys.currentState;

  // ---- Screen state and the identity-kept derived values (§1) -------------

  /// The rows stamp: bumped when the rows may have changed.
  @override
  int generation = 0;

  /// Sized by [MzSliverTable.performance]'s `textCacheSize`.
  @override
  late final MzTextCache textCache = MzTextCache(
    capacity: widget.performance.textCacheSize,
  );

  /// The cell under the mouse: rows listen to it and only repaint (§2.6).
  final ValueNotifier<MzTableVicinity?> _hover = ValueNotifier(null);

  /// Lazy screen-only hover & glow state for tree guides when enabled.
  MzTreeGuideHoverState? _guideHover;
  AnimationController? _guideGlow;
  int? _lastGuideHoverIndex;
  int? _lastGuideHoverLevel;
  int? _lastGuideActiveIndex;
  int? _lastGuideActiveLevel;
  Duration? _lastGuideDuration;
  bool _lastGuideRepeat = false;
  bool _lastGuideTraceHover = false;
  bool _lastGuideTraceActive = false;
  int _lastGuideEffect = -1;
  int _lastGuideDirection = -1;
  int? _lastGuideGlowColor;
  double _lastGuideBlur = -1;
  double _lastGuidePulse = -1;
  bool _guideGlowRepeating = false;
  bool _suppressingGuideGlowTick = false;
  bool _guideVisible = true;
  bool _hasCondGuideGlow = false;

  static const Color _kDefaultGuideColor = Color(0x33000000);
  static const double _kDefaultGuideStrokeWidth = 1.5;
  static const int _kMaxCondGlowScan = 256;

  MzTreeGuides? _resolvedTreeGuides(MzTableThemeData resolvedTheme) {
    final tree = widget.tree;
    if (tree == null) return null;
    final raw = tree.guides ?? resolvedTheme.toggleTheme.guides;
    if (raw == null) return null;
    final toggle = resolvedTheme.toggleTheme;
    final safeIndent = mzResolvedTreeIndent(tree, resolvedTheme);
    final fromTheme = tree.guides == null;
    final resolvedColor =
        fromTheme &&
            raw.color == _kDefaultGuideColor &&
            toggle.guideColor != null
        ? toggle.guideColor!
        : raw.color;
    final resolvedStroke =
        fromTheme &&
            raw.strokeWidth == _kDefaultGuideStrokeWidth &&
            toggle.guideStrokeWidth != null
        ? toggle.guideStrokeWidth!
        : raw.strokeWidth;
    return raw.copyWith(
      indent: safeIndent,
      color: resolvedColor,
      hoverColor: raw.hoverColor ?? toggle.guideHoverColor,
      activeColor: raw.activeColor ?? toggle.guideActiveColor,
      strokeWidth: resolvedStroke,
      highlight: raw.highlight ?? toggle.guideHighlight,
    );
  }

  (int, int)? _computeGuideSpan(MzTreeGuides? guides, int? target, int? level) {
    if (guides == null || target == null) return null;
    final count = widget.delegate.rowCount;
    if (target < 0 || target >= count) return null;
    final scratch = <int>[0];
    return MzTreeGuides.computeBranchBits(
      itemCount: count,
      rangeStart: target,
      rangeEnd: target,
      treeInfoAt: (i) => widget.delegate.treeAt(i)?.toTreeItemInfo(),
      targetIndex: target,
      targetLevel: level,
      style: guides.style,
      outBits: scratch,
    );
  }

  bool _scanConditionalGuideGlow(MzTreeGuideHighlight hl) {
    final pred = hl.alwaysGlowWhen;
    if (pred == null) return false;
    final count = math.min(widget.delegate.rowCount, _kMaxCondGlowScan);
    for (var i = 0; i < count; i++) {
      final info = widget.delegate.treeAt(i)?.toTreeItemInfo();
      if (info != null && pred(i, info)) return true;
    }
    return false;
  }

  bool _isSuppressingGuideGlowTick() => _suppressingGuideGlowTick;

  void _onConditionalGuideGlowSeen() {
    if (!mounted || !_guideVisible || _hasCondGuideGlow) return;
    _hasCondGuideGlow = true;
    final ctrl = _guideGlow;
    if (ctrl != null && !_guideGlowRepeating) {
      _guideGlowRepeating = true;
      _suppressingGuideGlowTick = true;
      try {
        ctrl.repeat();
      } finally {
        _suppressingGuideGlowTick = false;
      }
    }
  }

  @override
  void onSliverVisibilityChanged({required bool visible}) {
    if (_guideVisible == visible) return;
    _guideVisible = visible;
    if (!visible) {
      _guideGlow?.stop();
      _guideGlowRepeating = false;
      return;
    }
    if (mounted) _syncGuideGlow(_resolvedTreeGuides(theme));
  }

  void _onGuideHoverChanged() {
    if (!mounted) return;
    final guides = _resolvedTreeGuides(theme);
    if (_guideHover case final gh?) {
      gh.span = _computeGuideSpan(guides, gh.index, gh.level);
    }
    _syncGuideGlow(guides);
  }

  void _syncGuideGlow(MzTreeGuides? guides, {bool rescan = false}) {
    if (guides == null || !guides.needsPointerHitTesting) {
      if (_guideHover case final gh?) {
        gh
          ..removeListener(_onGuideHoverChanged)
          ..dispose();
        _guideHover = null;
      }
    } else {
      (_guideHover ??= MzTreeGuideHoverState())
        ..removeListener(_onGuideHoverChanged)
        ..addListener(_onGuideHoverChanged);
    }

    final hl = guides?.highlight;
    final hoverIdx = _guideHover?.index;
    final hoverLvl = _guideHover?.level;
    final activeIdx = guides?.activeIndex;
    final activeLvl = guides?.activeLevel;
    final hoverChanged =
        (hoverIdx != _lastGuideHoverIndex ||
            hoverLvl != _lastGuideHoverLevel) &&
        hoverIdx != null;
    final activeChanged =
        (activeIdx != _lastGuideActiveIndex ||
            activeLvl != _lastGuideActiveLevel) &&
        activeIdx != null;
    final nextDuration = hl?.duration;
    final nextRepeat = hl?.repeat ?? false;
    final nextTraceHover = hl?.traceOnHover ?? false;
    final nextTraceActive = hl?.traceOnActive ?? false;
    final nextEffect = hl?.effect.index ?? -1;
    final nextDirection = hl?.direction.index ?? -1;
    final nextGlowColor = hl?.glowColor?.toARGB32();
    final nextBlur = hl?.blurRadius ?? -1;
    final nextPulse = hl?.pulseLength ?? -1;
    final hlChanged =
        nextDuration != _lastGuideDuration ||
        nextRepeat != _lastGuideRepeat ||
        nextTraceHover != _lastGuideTraceHover ||
        nextTraceActive != _lastGuideTraceActive ||
        nextEffect != _lastGuideEffect ||
        nextDirection != _lastGuideDirection ||
        nextGlowColor != _lastGuideGlowColor ||
        nextBlur != _lastGuideBlur ||
        nextPulse != _lastGuidePulse;
    _lastGuideHoverIndex = hoverIdx;
    _lastGuideHoverLevel = hoverLvl;
    _lastGuideActiveIndex = activeIdx;
    _lastGuideActiveLevel = activeLvl;
    _lastGuideDuration = nextDuration;
    _lastGuideRepeat = nextRepeat;
    _lastGuideTraceHover = nextTraceHover;
    _lastGuideTraceActive = nextTraceActive;
    _lastGuideEffect = nextEffect;
    _lastGuideDirection = nextDirection;
    _lastGuideGlowColor = nextGlowColor;
    _lastGuideBlur = nextBlur;
    _lastGuidePulse = nextPulse;

    if (hl == null || hl.duration <= Duration.zero) {
      _hasCondGuideGlow = false;
      _guideGlowRepeating = false;
      _guideGlow?.dispose();
      _guideGlow = null;
      return;
    }

    // Allocate the controller eagerly whenever highlight is configured (stopped
    // while idle) so MzTableScope always holds a live Animation<double> and
    // hover-triggered glow animates immediately on the first hover with zero
    // widget rebuilds.
    var ctrl = _guideGlow;
    final durationChanged = ctrl == null || ctrl.duration != hl.duration;
    if (ctrl == null) {
      ctrl = _guideGlow = AnimationController(
        vsync: this,
        duration: hl.duration,
      );
      _guideGlowRepeating = false;
    } else if (ctrl.duration != hl.duration) {
      ctrl.duration = hl.duration;
    }

    if (rescan) {
      _hasCondGuideGlow = _scanConditionalGuideGlow(hl);
    }
    if (!_guideVisible) {
      ctrl.stop();
      _guideGlowRepeating = false;
      return;
    }
    final hasAlways = _hasCondGuideGlow;
    final hasInteraction =
        (hl.traceOnHover && hoverIdx != null) ||
        (hl.traceOnActive && activeIdx != null);
    if (!hasAlways && !hasInteraction) {
      ctrl.stop();
      _guideGlowRepeating = false;
      return;
    }
    if (hl.repeat || hasAlways) {
      if (!ctrl.isAnimating || !_guideGlowRepeating || durationChanged) {
        _guideGlowRepeating = true;
        ctrl.repeat();
      }
    } else {
      final wasRepeating = _guideGlowRepeating;
      _guideGlowRepeating = false;
      final restartSweep =
          wasRepeating ||
          durationChanged ||
          hlChanged ||
          (hl.traceOnHover && hoverChanged) ||
          (hl.traceOnActive && activeChanged);
      if (restartSweep) {
        ctrl.forward(from: 0);
      } else if (!ctrl.isCompleted && !ctrl.isAnimating) {
        ctrl.forward(from: ctrl.value == 1 ? 0.0 : ctrl.value);
      }
    }
  }

  @override
  ({int first, int last})? get savingScanRange => rowsInView;

  @override
  void dismissTip() => gestures.dismissTip(tip);

  @override
  void onTipPopoverHover({required bool entered}) => gestures.onPopoverHover(
    entered: entered,
    tips: tip,
    exitDuration:
        widget.tooltips?.exitDuration ?? const Duration(milliseconds: 180),
  );

  @override
  ValueListenable<MzTableVicinity?> get hover => _hover;

  @override
  void clearHover(int index) {
    if (!mounted) return;
    if (_hover.value?.row == index) {
      _hover.value = null;
      widget.gestures?.onCellHover?.call(null);
    }
    if (_guideHover case final gh? when gh.index == index) {
      if (gh.setHover(null, null)) {
        _resolvedTreeGuides(theme)?.onGuideHover?.call(null, null);
      }
    }
  }

  /// The cell whose tooltip may show (under the mouse, or pressed long),
  /// read as the pointer reached it; the overlay layer holds its
  /// `RawTooltip` (§2.16).
  @override
  final ValueNotifier<MzCellTip?> tip = ValueNotifier(null);

  MzRowSelectionInput? _rowSelection;

  /// The row selection's input (its anchor), §2.10; created only while
  /// selection is on so unused selection tree-shakes out of bare bundles.
  @override
  MzRowSelectionInput? get rowSelection => widget.selection == null
      ? null
      : (_rowSelection ??= MzRowSelectionInput());

  /// The key of the row whose swipe actions are open: opening one closes
  /// the others (`MzRowSwiping`).
  final ValueNotifier<MzScreenPointer?> _swipeOpen = ValueNotifier(null);
  ScrollPosition? _swipeScroll;

  void _syncSwipeScroll() {
    final want = _swipeOpen.value != null
        ? Scrollable.maybeOf(context, axis: Axis.vertical)?.position
        : null;
    if (identical(want, _swipeScroll)) return;
    _swipeScroll?.removeListener(_closeSwipeOnScroll);
    _swipeScroll = want;
    _swipeScroll?.addListener(_closeSwipeOnScroll);
  }

  void _closeSwipeOnScroll() {
    if (_swipeOpen.value != null) _swipeOpen.value = null;
  }

  /// Number of mounted tables currently disabling the browser context menu
  /// (web): Flutter's [BrowserContextMenu] is a page-global boolean toggle.
  static int _browserMenuOffCount = 0;

  /// Whether this table currently holds a refcount disabling the browser
  /// context menu (web).
  bool _browserMenuOff = false;

  // ---- The controller and the focus node (TextField) ----------------------

  /// The table's own controller and focus node, made when the app gives
  /// none, as `TextField` makes its `TextEditingController` and
  /// `FocusNode` (an [MzDefaultTableController] above gives one instead).
  MzTableController? _ownController;
  FocusNode? _ownFocusNode;

  bool _listeningHardwareKey = false;
  bool _editingBound = false;
  bool _rangeBound = false;

  void _syncHardwareKey({bool active = true}) {
    final want =
        active &&
        (widget.columnResizing != null ||
            widget.columnReordering != null ||
            widget.editing?.onFill != null);
    if (want == _listeningHardwareKey) return;
    _listeningHardwareKey = want;
    final kb = HardwareKeyboard.instance;
    want ? kb.addHandler(_onHardwareKey) : kb.removeHandler(_onHardwareKey);
  }

  /// The controller the table shows ([_takeController]).
  MzTableController? _controller;

  @override
  MzTableController get controller => _controller!;
  @override
  FocusNode get focusNode => widget.focusNode ?? _ownFocusNode!;

  /// Whether the table's focus node has the focus: the cursor shows only
  /// then. Follows the node, as `TextField._handleFocusChanged` does.
  final ValueNotifier<bool> _focused = ValueNotifier<bool>(false);

  /// Whether a focus shows outside touch mode: follows the focus manager's
  /// highlight mode, as `InkWell` does (`addHighlightModeListener`). A
  /// cell the cursor moved to by a key takes `WidgetState.focused` only
  /// while it is true ([MzCursorRangeMarks.focusShows]).
  final ValueNotifier<bool> _highlights = ValueNotifier<bool>(
    FocusManager.instance.highlightMode != FocusHighlightMode.touch,
  );

  void _highlightModeChanged(FocusHighlightMode mode) =>
      _highlights.value = mode != FocusHighlightMode.touch;

  /// The cursor, the range and the focus as one stable listenable for the
  /// rows and table node: never holds a disposed controller directly, so
  /// reparenting a table whose own controller just gave way to an external one
  /// re-attaches without touching the disposed cursor.
  final ValueNotifier<int> _marks = ValueNotifier<int>(0);

  @override
  Listenable get marksListenable => _marks;

  void _markChanged() => _marks.value++;

  /// The row of [at] now ([MzScreenPointer.rowIn]), or with [standIn] the
  /// row that shows its focus while it is gone ([mzStandInRow]): every
  /// piece of screen state's one row search (A7), made again on new
  /// parameters (a new widget, a listenable delegate's notice) outward
  /// from where the key was last found (A9-2), as
  /// `SliverMultiBoxAdaptorElement.performRebuild` finds keyed children on
  /// every build. A key found gone ends the pointer
  /// ([_screenStateFollows]), so it is searched for once.
  @override
  int? rowOf(MzScreenPointer at, {bool standIn = false}) {
    if (at.isHeader) return null;
    final (rows, kept) = (widget.delegate, (at.row, at.rowKey, widget));
    var last = _rowOf;
    if (last == null || last.$1 != kept) {
      final from = switch (last) {
        ((final row, final key, _), final int own, _)
            when key != null && row == at.row && key == at.rowKey =>
          own,
        _ => at.row,
      };
      final found = at.rowOfKey(rows, from);
      last = _rowOf = (kept, found, found ?? mzStandInRow(at.row, rows));
    }
    final own = at.kindAt(rows, last.$2);
    if (!standIn || own != null) return own;
    return last.$2 == null ? last.$3 : mzStandInRow(at.row, rows);
  }

  /// The last row search: the pointer's place and key with the widget,
  /// the row found then whatever its kind, and the row that shows its
  /// focus while it is gone.
  ((int, Object?, MzSliverTable), int?, int?)? _rowOf;

  /// The row count [_screenStateFollows] last saw: an unkeyed draft goes
  /// as it changes.
  int _rowCount = 0;

  int? _shownRowOf(MzCellPosition position) =>
      rowOf(MzScreenPointer.cursor(position), standIn: true);

  /// The cursor moved, or the table took or lost the focus: the cell a
  /// key put the cursor on readies its tooltip ([mzCursorTipOf]). It is
  /// the pointer's tip value ([tip]), so a hover after it wins; a tap,
  /// another move or the focus leaving drops it, and Escape dismisses it
  /// (`WidgetsApp`'s `RawTooltip.dismissAllToolTips`).
  void _cursorTip() {
    final ctrl = _controller;
    if (ctrl == null ||
        (widget.tooltips == null &&
            !columnPlan.headerTips &&
            widget.pinning?.budget == null &&
            !columnPlan.hasMinimized)) {
      return;
    }
    gestures.showKeyTip(
      tip,
      mzCursorTipOf(
        this,
        context,
        columnPlan,
        ctrl.cursor.value,
        focused: _focused.value,
      ),
      wait: widget.tooltips?.waitDuration ?? Duration.zero,
    );
  }

  /// The header cell the keyboard focuses: the cursor's column on the
  /// header row while the table has the focus, or null, read from the
  /// cursor and the focus as the header's look is ([MzHeaderLook]). The
  /// header builds again as it changes while the theme styles a focused
  /// label (`MzHeaderLabelStyle.focused`), as a focused `InkWell` restyles.
  @override
  Object? get headerFocus => switch (_controller?.cursor.value) {
    final at?
        when at.row == -1 &&
            _focused.value &&
            (widget.navigation?.header ?? false) &&
            widget.navigation!.focusMode != MzCellFocusMode.none =>
      at.column,
    _ => null,
  };

  /// The table's keys (`MzTableKeys`), which the pointer input calls into,
  /// as `TextField` calls its `EditableTextState` through a `GlobalKey`.
  final GlobalKey<MzTableKeysState> _keys = GlobalKey<MzTableKeysState>();

  /// The table's Tab order (one Tab stop), which the rows' sliver follows
  /// too: Tab from a widget in a cell leaves the table.
  late final MzTableTraversalPolicy _tabStops = MzTableTraversalPolicy();
  late final MzSliverFocus _oneTabStop = MzSliverFocus(
    tabStop: _tabStops.entry,
  );

  void _focusNodeChanged() => _focused.value = focusNode.hasFocus;

  // ---- The rows (MzTableViewClient) -----------------------------------------

  /// The rows' list: it reveals rows and reports the rows in view
  /// ([MzSliverState]).
  final GlobalKey<MzSliverState> _sliverKey = GlobalKey(
    debugLabel: 'mz-table rows',
  );

  /// The slots' shape: the leading and trailing pinned rows (at most the
  /// rows there are), the slots before the body rows (one header slot for
  /// the header, the filter row and the leading pinned rows, any of them)
  /// and the body rows: the one rule of every slot to row mapping below.
  @override
  ({int lead, int trail, int top, int body}) get slotShape {
    final count = widget.delegate.rowCount;
    final lead = math.min(widget.pinning?.leadingRowCount ?? 0, count);
    final trail = math.min(widget.pinning?.trailingRowCount ?? 0, count - lead);
    final hasHeader = widget.header != null || showsFilterRow;
    final split = hasHeader && !(widget.header?.pinned ?? true) && lead > 0;
    final top = split ? 2 : (hasHeader || lead > 0 ? 1 : 0);
    return (lead: lead, trail: trail, top: top, body: count - lead - trail);
  }

  /// The body slot of data row [row], or null for a pinned row.
  @override
  int? rowSlotOf(int row) {
    final (:lead, trail: _, :top, :body) = slotShape;
    return row < lead || row >= lead + body ? null : row - lead + top;
  }

  /// [rowSlotOf], and for a row past the rows built so far (added in the
  /// same callback as its reveal) the slot it will have, which the rows'
  /// list keeps for its next layout (`RenderMzSliver.revealItem`): a body
  /// row only, without trailing pins.
  int? _revealSlotOf(int row) {
    final (:lead, trail: _, :top, body: _) = slotShape;
    if (row >= widget.delegate.rowCount &&
        row >= lead &&
        (widget.pinning?.trailingRowCount ?? 0) == 0) {
      return row - lead + top;
    }
    return rowSlotOf(row);
  }

  @override
  int? rowAtSlot(int slot) {
    final (:lead, trail: _, :top, :body) = slotShape;
    final row = slot - top + lead;
    return slot < top || row >= lead + body ? null : row;
  }

  ({int first, int last})? _visibleBody({
    bool whole = false,
    bool underPinned = false,
  }) {
    final s = slotShape;
    if (s.body == 0) return null;
    final r = _sliverKey.currentState?.visibleRange(
      whole: whole,
      underPinned: underPinned,
    );
    final maxSlot = s.top + s.body - 1;
    if (r == null || r.last < s.top || r.first > maxSlot) return null;
    final shift = s.lead - s.top;
    return (
      first: math.max(s.top, r.first) + shift,
      last: math.min(maxSlot, r.last) + shift,
    );
  }

  @override
  ({int first, int last})? get rowsInView => _visibleBody(whole: true);

  @override
  int? get rowAtTop => _visibleBody(underPinned: true)?.first;

  /// The laid-out data row [row], found among the shown rows (O(rows in
  /// view)).
  @override
  RenderMzTableRow? renderRowOf(int row) =>
      mzDataRowWhere(rowsRender, (render) => render.index == row);

  @override
  RenderObject? get rowsRender => _sliverKey.currentContext?.findRenderObject();

  @override
  String? commitOpenEdit() => _keys.currentState?.commitDraft();

  @override
  Rect? cellRect(int row, Object column, {bool clipped = true}) {
    final render = renderRowOf(row);
    if (render == null || !render.attached || !render.hasSize) return null;
    final rect = render.cellRectOf(column, clipped: clipped);
    if (rect == null) return null;
    return MatrixUtils.transformRect(render.getTransformTo(null), rect);
  }

  /// Reveals the rows to row [row] (the list's reveal), and its cell of
  /// [columnId] sideways through the row's own reveal
  /// (`RenderMzTableRow.showOnScreen`, R8): at once while the row shows,
  /// else once the rows brought it, the row found again by its key then
  /// (A7): rows that moved meanwhile move it, a gone one ends it.
  @override
  Future<void> revealCell(
    int row,
    Object columnId, {
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
    double? alignment,
  }) async {
    // With an alignment the rows' list places the row; the row's own
    // reveal then only scrolls sideways.
    final count = widget.delegate.rowCount;
    final at = row < 0 || row < count
        ? MzScreenPointer.at(widget.delegate, row)
        : MzScreenPointer(row: row);
    final shown =
        alignment == null && _showCell(row, columnId, duration, curve);
    if (_revealSlotOf(row) case final slot?) {
      await _sliverKey.currentState?.revealIndex(
        slot,
        duration: duration,
        curve: curve,
        alignment: alignment,
      );
    }
    if (shown || !mounted) return;
    final now = rowOf(at);
    if (now != null) _showCell(now, columnId, duration, curve);
  }

  @override
  void revealHeaderCell(Object columnId) {
    bool ready(RenderMzTableRow? r) => r != null && r.attached && r.hasSize;
    final h = mzDataRowWhere(
      context.findRenderObject(),
      (_) => true,
      role: .header,
    );
    final target = ready(h) ? h : mzDataRowWhere(rowsRender, (_) => true);
    if (ready(target)) target!.showCellOnScreen(columnId);
  }

  @override
  bool get hasActiveDrag =>
      (widget.columnResizing != null && isResizingColumn) ||
      (widget.columnReordering != null && isMovingColumn) ||
      (widget.editing?.onFill != null && gestures.isDraggingFill);

  @override
  bool cancelActiveDrag() =>
      (widget.columnResizing != null && cancelResizeByKey()) ||
      (widget.columnReordering != null && cancelMoveByKey()) ||
      (widget.editing?.onFill != null && gestures.cancelFillDrag());

  bool _onHardwareKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        !focusNode.hasFocus &&
        hasActiveDrag) {
      return cancelActiveDrag();
    }
    return false;
  }

  /// Shows the cell of [column] in the laid-out row [row] through the
  /// row's `showCellOnScreen` (its region scrolls, the body or a pinned
  /// scroll area), as a focused cell's widget shows itself; false when
  /// the row is not laid out.
  bool _showCell(int row, Object column, Duration duration, Curve curve) {
    final render = renderRowOf(row);
    if (render == null || !render.attached || !render.hasSize) return false;
    render.showCellOnScreen(column, duration: duration, curve: curve);
    return true;
  }

  // ---- Lifecycle -----------------------------------------------------------

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncHardwareKey();
    PaintingBinding.instance.systemFonts.addListener(_clearText);
    _setDelegateListening(widget.delegate, add: true);
    _rowCount = widget.delegate.rowCount;
    if (widget.focusNode == null) {
      _ownFocusNode = FocusNode(debugLabel: 'MzTable');
    }
    focusNode.addListener(_focusNodeChanged);
    FocusManager.instance.addHighlightModeListener(_highlightModeChanged);
    _focused
      ..addListener(_cursorTip)
      ..addListener(_markChanged);
    _highlights.addListener(_markChanged);
    gestures.fillPreview.addListener(_markChanged);
    _swipeOpen.addListener(_syncSwipeScroll);
    headerLook = Listenable.merge([_hover, _marks]);
    assert(
      mzDebugCheckRowKeys(widget.delegate, _followsData(widget)),
      'a table whose features follow data has row keys',
    );
    _syncBrowserMenu();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _takeController();
    resolveColumnPlan();
    if (_swipeScroll != null) _syncSwipeScroll();
    _syncGuideGlow(_resolvedTreeGuides(theme), rescan: true);
  }

  @override
  void activate() {
    super.activate();
    _guideVisible = true;
    _syncGuideGlow(_resolvedTreeGuides(theme), rescan: true);
  }

  @override
  void deactivate() {
    _guideGlow?.stop();
    _guideGlowRepeating = false;
    super.deactivate();
  }

  @override
  void didUpdateWidget(MzSliverTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    final delegate = widget.delegate;
    final old = oldWidget.delegate;
    final stamp = generation;
    _rowOf = null;
    if (!identical(delegate, old)) {
      _setDelegateListening(old, add: false);
      _setDelegateListening(delegate, add: true);
      if (mzTableRowsChanged(old, delegate)) generation++;
    }
    textCache.capacity = widget.performance.textCacheSize;
    if (delegate.rowCount == 0 && _rowCount > 0) textCache.clear();
    if (oldWidget.columnResizing != null && widget.columnResizing == null) {
      cancelResize();
    }
    _syncHardwareKey();
    _syncBrowserMenu();
    final columns = resolveColumnPlan();
    _inDraftBuild(_controller?.existingDraft, () {
      _takeController();
      _syncControllerListeners();
      _inDraftBuild(_controller?.existingDraft, () {
        _updateFocusNode(oldWidget);
        _screenStateFollows(rows: generation != stamp, columns: columns);
      });
    });
    assert(
      generation != stamp ||
          _followsData(widget) == _followsData(oldWidget) ||
          mzDebugCheckRowKeys(delegate, _followsData(widget)),
      'a table whose features follow data has row keys',
    );
    final guides = _resolvedTreeGuides(theme);
    if (_guideHover case final gh?) {
      if (gh.index case final hi? when hi >= delegate.rowCount) {
        if (gh.setHover(null, null)) {
          guides?.onGuideHover?.call(null, null);
        }
      } else {
        gh.span = _computeGuideSpan(guides, gh.index, gh.level);
      }
    }
    _syncGuideGlow(guides, rescan: true);
  }

  /// The table that [table] makes, when one of its features follows its
  /// rows' data (editing, row selection, row details, tree expansion, row
  /// drag), for the one debug check of their keys ([mzDebugCheckRowKeys],
  /// as the rows stamp moves or the feature comes); null for none.
  static String? _followsData(MzSliverTable table) => switch (table) {
    MzSliverTable(editing: _?) => 'An editable table',
    MzSliverTable(selection: MzTableSelection(selectsRows: true)) =>
      'A table with row selection',
    MzSliverTable(rowDetails: _?) => 'A table with row details',
    MzSliverTable(tree: MzTableTree(onExpansionChanged: _?)) =>
      'A tree table with expansion',
    MzSliverTable(rowReordering: _?) => 'A table with row reordering',
    _ => null,
  };

  /// Between two builds ([rows]: the stamp moved; [columns]: a new plan)
  /// the screen state that points into rows and columns follows them, once,
  /// as `SliverReorderableList.didUpdateWidget` ends a drag; a keyed cell
  /// is found again on every build (A9-2). The cursor and ranges are
  /// addresses, clamped where read (`mzColumnPlaceOf`).
  ///
  /// Every draft (editor, filter boxes) whose cell leaves the table is
  /// dropped unless the app holds its controller; without row keys the
  /// open edit's draft goes as the row count changes, so it is never
  /// written to another row (the cursor and other pointers stay at their
  /// index, as `ListView` keeps state by index). A cell leaves when
  /// its row is gone or its column is no longer shown (a filter box's
  /// draft: only when its column is removed).
  ///
  /// - The open edit ends (a row edit too): the cursor is no longer
  ///   active, and its draft goes with it ([_draftFollows]).
  /// - The filter boxes' drafts of removed columns go, with the table's
  ///   own controller only: the app's controller keeps them for the
  ///   column's return and is never disposed by the table.
  /// - Screen state a controller's subclass keeps on rows follows them
  ///   ([MzTableController.didChangeRows]), whoever holds the controller.
  ///
  /// Nothing is reported: the app made the change (rule 5), as
  /// `SliverReorderableList` reports no end for the drag it cancels.
  void _screenStateFollows({required bool rows, required bool columns}) {
    assert(
      !rows || mzDebugCheckRowKeys(widget.delegate, _followsData(widget)),
      'a table whose features follow data has row keys',
    );
    final ctrl = controller;
    final own = widget.controller == null;
    if (columns && own) {
      final plan = columnPlan;
      ctrl.dropFilterDrafts((id) => plan.columnById(id) != null);
    }
    // An unkeyed row is its index, as `ListView` keeps state by index:
    // gone past the row count, or when a row of another kind took it.
    const row = MzTableRowKind.row;
    bool rowGone(MzTableVicinity c) =>
        rowOf(MzScreenPointer(row: c.row, rowKey: c.rowKey, kind: row)) == null;
    ctrl.didChangeRows(rowGone);
    final counted = _rowCount != (_rowCount = widget.delegate.rowCount);
    if (gestures.fillDragSource case final source?) {
      final count = widget.delegate.rowCount;
      final leaves = columnPlan.leavesById;
      if (widget.editing?.onFill == null ||
          count == 0 ||
          source.rows.$2 >= count ||
          !rowEnabledAt(source.rows.$1) ||
          !leaves.containsKey(source.anchorColumn) ||
          !leaves.containsKey(source.focusColumn)) {
        if (!gestures.cancelFillDrag(silent: true)) {
          gestures.rowPressDragEnd(null, silent: true);
        }
      } else {
        gestures.clampFillDragTo(count, silent: true);
      }
    }
    final at = ctrl.cursor.value;
    // A keyed cursor whose key is gone ends, as a keyed child's state goes
    // with its key (A9-2): on the row that takes its place
    // (`MzTableNavigation.handsFocusOn`), else nowhere, telling no one
    // (the rows read it as they build); its edit's draft goes (A2). The
    // app's open edit stays for the app, which holds its draft.
    if (at != null &&
        at.rowKey != null &&
        (own || !at.active) &&
        rowOf(MzScreenPointer.cursor(at)) == null) {
      final to = (widget.navigation?.handsFocusOn ?? false)
          ? mzStandInRow(at.row, widget.delegate)
          : null;
      ctrl.cursor.correct(
        to,
        rowKey: to == null ? null : widget.delegate.rowKey(to),
      );
      if (at.active) ctrl.existingDraft?.clear();
      return;
    }
    final cell = ctrl.existingDraft?.cell;
    if (cell == null || at == null || !at.active) return;
    bool columnGone() =>
        widget.editing == null ||
        !columnPlan.leaves.any(
          (c) =>
              c.id == cell.column &&
              MzTableKeysState.takesKeys(c) &&
              (widget.editing!.editorFor?.call(c) ?? c.editor) != null,
        );
    if ((cell.rowKey == null && (counted || rowGone(cell))) ||
        (own && (columnGone() || rowGone(cell)))) {
      ctrl.cursor.correct(at.row, rowKey: at.rowKey);
      ctrl.existingDraft?.clear();
    }
  }

  void _inDraftBuild(MzEditDraft? d, VoidCallback fn) {
    if (d == null) return fn();
    final prev = d.inBuild;
    d.inBuild = true;
    try {
      fn();
    } finally {
      d.inBuild = prev;
    }
  }

  /// The draft's one owner: the edit's draft goes whenever the cursor is
  /// not active, whoever made it so (the user's Enter or Escape,
  /// `MzTableController.endEdit`, the app's code, [_screenStateFollows]),
  /// as an `EditableText` drops its composing text when it loses the
  /// focus. Runs as the cursor changes and as the table takes a
  /// controller.
  void _draftFollows() {
    if (!(controller.cursor.value?.active ?? false)) {
      controller.existingDraft?.clear();
    }
  }

  void _syncControllerListeners({bool active = true}) {
    final ctrl = controller;
    final wantRange =
        active && (widget.navigation != null || widget.selection != null);
    if (wantRange != _rangeBound) {
      _rangeBound = wantRange;
      wantRange
          ? ctrl.range.addListener(_markChanged)
          : ctrl.existingRange?.removeListener(_markChanged);
    }
    final wantEdit = active && widget.editing != null;
    if (wantEdit != _editingBound) {
      _editingBound = wantEdit;
      if (wantEdit) {
        ctrl.cursor.addListener(editMoved);
        ctrl.draft.addListener(editMoved);
      } else {
        ctrl.cursor.removeListener(editMoved);
        ctrl.existingDraft?.removeListener(editMoved);
      }
    }
  }

  void _detachController(MzTableController c) {
    _syncControllerListeners(active: false);
    c.detach(this);
    c.cursor
      ..removeListener(_draftFollows)
      ..removeListener(_markChanged)
      ..removeListener(_cursorTip);
  }

  /// Takes the app's controller, else an [MzDefaultTableController]'s
  /// (own too, rule A2), else its own: attaches to a new one and makes or
  /// drops its own.
  void _takeController() {
    final scoped = MzDefaultTableController.maybeOf(context, widget.columns);
    assert(
      widget.controller == null || !identical(widget.controller, scoped),
      "MzDefaultTableController's controller is the table's own: give the "
      "table no controller (passed in, it counts as the app's, rule A2)",
    );
    final given = widget.controller ?? scoped;
    final current = given ?? (_ownController ??= MzTableController());
    final old = _controller;
    if (identical(old, current)) return;
    if (old != null) _detachController(old);
    if (given != null) {
      _ownController?.dispose();
      _ownController = null;
    }
    _controller = current;
    current.attach(this);
    _inDraftBuild(current.existingDraft, _draftFollows);
    current.cursor
      ..addListener(_draftFollows)
      ..addListener(_markChanged)
      ..addListener(_cursorTip);
    _syncControllerListeners();
  }

  /// The app handed another focus node (or none): the table follows the
  /// new one, and makes its own when the app gives none, as `TextField`.
  void _updateFocusNode(MzSliverTable oldWidget) {
    final old = oldWidget.focusNode ?? _ownFocusNode!;
    if (widget.focusNode == null) {
      _ownFocusNode ??= FocusNode(debugLabel: 'MzTable');
    }
    if (identical(old, focusNode)) return;
    old.removeListener(_focusNodeChanged);
    if (widget.focusNode != null && identical(old, _ownFocusNode)) {
      _ownFocusNode!.dispose();
      _ownFocusNode = null;
    }
    focusNode.addListener(_focusNodeChanged);
    _focused.value = focusNode.hasFocus;
  }

  @override
  void dispose() {
    _rowOf = null;
    _setDelegateListening(widget.delegate, add: false);
    PaintingBinding.instance.systemFonts.removeListener(_clearText);
    _syncHardwareKey(active: false);
    WidgetsBinding.instance.removeObserver(this);
    gestures.fillPreview.removeListener(_markChanged);
    gestures.dispose();
    if (_controller case final c?) _detachController(c);
    _ownController?.dispose();
    focusNode.removeListener(_focusNodeChanged);
    _ownFocusNode?.dispose();
    _focused.dispose();
    FocusManager.instance.removeHighlightModeListener(_highlightModeChanged);
    _highlights.dispose();
    _marks.dispose();
    textCache.dispose();
    _hover.dispose();
    _guideHover?.removeListener(_onGuideHoverChanged);
    _guideHover?.dispose();
    _guideGlow?.dispose();
    tip.dispose();
    _swipeScroll?.removeListener(_closeSwipeOnScroll);
    _swipeScroll = null;
    _swipeOpen
      ..removeListener(_syncSwipeScroll)
      ..dispose();
    _syncBrowserMenu(active: false);
    super.dispose();
  }

  @override
  void didHaveMemoryPressure() => textCache.clear();

  /// The system's fonts changed: the laid-out texts are stale (the rows
  /// lay out again on their own, `RelayoutWhenSystemFontsChangeMixin`).
  void _clearText() => textCache.clear();

  void _setDelegateListening(MzTableDelegate delegate, {required bool add}) {
    if (delegate case final Listenable l) {
      add ? l.addListener(_rowsChanged) : l.removeListener(_rowsChanged);
    }
  }

  /// A `Listenable` delegate notified: its rows changed, as a
  /// `ListenableBuilder` rebuilds (the rows stamp's one other input,
  /// `mzTableRowsChanged`).
  void _rowsChanged() => setState(() {
    generation++;
    _rowOf = null;
    if (widget.delegate.rowCount == 0 && _rowCount > 0) textCache.clear();
    resolveColumnPlan();
    _inDraftBuild(
      _controller?.existingDraft,
      () => _screenStateFollows(rows: true, columns: false),
    );
    final guides = _resolvedTreeGuides(theme);
    if (_guideHover case final gh?) {
      if (gh.index case final hi? when hi >= widget.delegate.rowCount) {
        if (gh.setHover(null, null)) {
          guides?.onGuideHover?.call(null, null);
        }
      } else {
        gh.span = _computeGuideSpan(guides, gh.index, gh.level);
      }
    }
    _syncGuideGlow(guides, rescan: true);
  });

  // ---- Derived values (R12) ------------------------------------------------

  // ---- Pointer input (§2.6, MzRowGestureBuilder) -------------------------

  /// The rows' pointer input, over this State, as `TextField` holds its
  /// `TextSelectionGestureDetectorBuilder`.
  @override
  late final MzRowGestureBuilder gestures = MzRowGestureBuilder(delegate: this);

  /// The checkbox column's painter: the table's settings when a row
  /// paints (a tear-off, equal for the State's life, so the plan keeps it).
  @override
  void paintCheckbox(Canvas canvas, Rect rect, int row) =>
      rowSelection?.paintCheckbox(widget, theme, canvas, rect, row);

  @override
  GlobalKey<MzTableKeysState> get keys => _keys;

  /// The rows' merged cells, one geometry for their paint, taps and keys;
  /// null when no cell merges.
  @override
  MzCellGeometry? get cellGeometry => MzCellGeometry.maybeOf(
    widget.mergedCells,
    widget.delegate,
    columnPlan,
    pending: widget.editing?.pending,
    expandedDetails: widget.rowDetails?.expanded,
  );

  // ---- The list's slots ----------------------------------------------------

  // ---- Column resizing and moves (§2.11, §2.12: the sessions) ----------

  @override
  MzSliverState? get rowList => _sliverKey.currentState;

  @override
  bool rowEnabledAt(int index) =>
      MzRowSelectionInput.enabledAt(widget.style, index);

  @override
  MzCellCursor get rowCursor => controller.cursor;

  @override
  FocusNode get rowFocusNode => focusNode;

  @override
  double? get columnsWidth {
    final sliver = (tableNodeKey.currentContext as Element?)?.renderObject;
    return sliver is RenderSliver && sliver.attached
        ? sliver.constraints.crossAxisExtent
        : null;
  }

  bool get _keysBusy =>
      (keys.currentState?.menuHoldsFocus ?? false) ||
      (_controller?.cursor.value?.active ?? false);

  @override
  bool get rowKeysBusy => _keysBusy;

  @override
  Object? get cursorColumn =>
      _keysBusy ? null : _controller?.cursor.value?.column;

  int _columnActionsMask = 0;
  Map<Type, Action<Intent>> _columnActionsMap = const {};

  /// The column/row keys' actions, populated only for active features so
  /// unused resize/reorder sessions tree-shake out of bare bundles.
  Map<Type, Action<Intent>> get _columnActions {
    final r = widget.columnResizing != null;
    final m = widget.columnReordering != null;
    final rw = widget.rowReordering != null;
    final mask = (r ? 1 : 0) | (m ? 2 : 0) | (rw ? 4 : 0);
    if (mask == _columnActionsMask) return _columnActionsMap;
    _columnActionsMask = mask;
    return _columnActionsMap = {
      if (r) MzResizeColumnIntent: resizeColumnAction,
      if (m) MzMoveColumnIntent: moveColumnAction,
      if (rw) MzMoveRowIntent: moveRowAction,
    };
  }

  /// On the web, the browser's own menu stays off while the pointer is inside
  /// a mounted table that answers a secondary tap or has a context or column
  /// menu, leaving right-click enabled everywhere else on the page.
  bool _pointerInside = false;
  bool _contextMenuOpen = false;

  void _setMenuOpen(bool open) {
    if (_contextMenuOpen == open) return;
    _contextMenuOpen = open;
    if (mounted) _syncBrowserMenu();
  }

  @override
  void onTablePointerPresence({required bool inside}) {
    if (_pointerInside == inside) return;
    _pointerInside = inside;
    _syncBrowserMenu();
  }

  void _syncBrowserMenu({bool active = true}) {
    if (!kIsWeb) return;
    final off =
        active &&
        (_pointerInside || _contextMenuOpen) &&
        (widget.gestures?.onRowSecondaryTap != null ||
            widget.contextMenuBuilder != null ||
            widget.columnMenu != null);
    if (off == _browserMenuOff) return;
    _browserMenuOff = off;
    if (off) {
      if (_browserMenuOffCount++ == 0) BrowserContextMenu.disableContextMenu();
    } else if (--_browserMenuOffCount == 0) {
      BrowserContextMenu.enableContextMenu();
    }
  }

  /// Whether the table holds the keyboard with no cell or row focused yet
  /// (Tab came in): its own node is the focused one, and its outline shows
  /// ([_focusOutline]).
  @override
  bool tableFocused() =>
      widget.navigation != null &&
      focusNode.hasPrimaryFocus &&
      _controller?.cursor.value == null;

  /// While the table holds the keyboard with no cell focused yet (Tab came
  /// in), its outline over the rows in view shows where the keyboard is,
  /// until the first key places the cursor (WCAG 2.4.7), as the 1.x table's.
  Widget? _focusOutline(BorderSide? ring) {
    if (widget.navigation == null || ring == null) return null;
    final outline = BoxDecoration(border: Border.fromBorderSide(ring));
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: marksListenable,
        builder: (context, _) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: tableFocused() ? outline : const BoxDecoration(),
        ),
      ),
    );
  }

  /// Enter or Space on a strip's header: whether column [id] is a strip,
  /// opening it when [run] (as a tap on it does).
  bool _stripKey(Object id, {required bool run}) =>
      isStrip(id) && (!run || openStrip(id));

  /// The [MzSliverTable.emptyBuilder] view after the header, as the
  /// table's one row (a row node of one cell, §2.17), with the footer slot's
  /// rows under it, filling the rest of the viewport as a
  /// [SliverFillRemaining] ([MzSliverTable.emptyHasScrollBody]).
  Widget _emptyView(WidgetBuilder empty) {
    final Widget view = Semantics(
      role: .row,
      container: true,
      explicitChildNodes: true,
      child: Semantics(
        role: .cell,
        container: true,
        child: Builder(builder: empty),
      ),
    );
    Widget buildBody({required bool bounded}) => Builder(
      builder: (context) {
        final rows = trailingRows(context, 0);
        if (rows.isEmpty) return view;
        final footer = pinnedSlot(MzTableTokens.of(context), rows);
        // SliverFillRemaining(hasScrollBody: true) forces exact remaining
        // height onto its child: when the viewport is shorter than the
        // trailing footer/scrollbar slot, clip the footer cleanly instead
        // of letting Column overflow.
        if (bounded && widget.emptyHasScrollBody) {
          return LayoutBuilder(
            builder: (_, box) => Column(
              crossAxisAlignment: .stretch,
              children: [
                Expanded(child: view),
                ClipRect(
                  child: _MzBoundedSlot(
                    maxHeight: box.maxHeight,
                    child: footer,
                  ),
                ),
              ],
            ),
          );
        }
        return Column(
          mainAxisSize: bounded ? .max : .min,
          crossAxisAlignment: .stretch,
          children: [
            if (bounded) Expanded(child: view) else view,
            footer,
          ],
        );
      },
    );
    return SliverLayoutBuilder(
      builder: (context, constraints) =>
          constraints.viewportMainAxisExtent.isFinite
          ? SliverFillRemaining(
              hasScrollBody: widget.emptyHasScrollBody,
              child: buildBody(bounded: true),
            )
          : SliverToBoxAdapter(child: buildBody(bounded: false)),
    );
  }

  /// The height of the rows above the body from what they declare
  /// ([mzPinnedTopExtent]): the header and its bands (a column's
  /// [MzColumn.headerExtent] too), the filter row with [filterRow], and
  /// the first [leadingRows] rows. Without the filter row it is where the
  /// strips' labels, the collapsed body and the resize handles find the
  /// header's bottom; without the leading rows, where the first row
  /// starts under the header.
  @override
  double topExtent({bool filterRow = true, int leadingRows = 0}) =>
      mzPinnedTopExtent(
        header: widget.header,
        filtering: filterRow ? widget.filtering : null,
        headerExtent: columnPlan.headerExtent,
        bandDepth: columnPlan.bandDepth,
        theme: theme,
        scaler: textScaler,
        delegate: widget.delegate,
        leadingRows: leadingRows,
        itemExtent: widget.itemExtent,
        itemExtentBuilder: widget.itemExtentBuilder,
      );

  @override
  double get trailingPinnedExtent => mzPinnedBottomExtent(
    footer: widget.footer,
    theme: theme,
    delegate: widget.delegate,
    trailingRows: slotShape.trail,
    itemExtent: widget.itemExtent,
    itemExtentBuilder: widget.itemExtentBuilder,
  );

  @override
  Widget build(BuildContext context) {
    final delegate = widget.delegate;
    final plan = columnPlan;
    final textDirection = Directionality.of(context);
    Widget sliver = MzSliver(
      key: _sliverKey,
      delegate: rowSlots(delegate),
      layout: MzListLayout(
        estimatedItemExtent: widget.estimatedItemExtent,
        estimatedHeaderExtent: widget.estimatedGroupRowExtent,
      ),
      reorder: rowReorderConfig,
      pinning: widget.grouping?.pinning ?? const MzSliverPinning(),
      sectionDecoration: switch (widget.grouping?.decoration) {
        final d? => MzSectionDecoration.builder(
          (s) => groupSectionOf(s, d, textDirection),
        ),
        null => null,
      },
      sectionSpacing: switch (widget.grouping?.spacing) {
        final sp? => MzSectionSpacing.builder((s) {
          final g = groupOfSlot(s.headerIndex);
          return g == null ? null : sp(g);
        }),
        null => null,
      },
      // One Tab stop where the table is one (MzTableTabStop).
      focus: widget.navigation != null || showsFilterRow
          ? _oneTabStop
          : const MzSliverFocus(),
      pacing: switch (widget.performance.pacing) {
        final pacing when !widget.mountOverFrames => pacing,
        final pacing => MzMountPacing(
          chunkedMountBudget: pacing?.chunkedMountBudget,
          mountTimeBudget: pacing?.mountTimeBudget,
          progressiveMounting: pacing?.progressiveMounting ?? false,
          progressiveJumps: pacing?.progressiveJumps ?? false,
          mountBudgetIncludesLayout: pacing?.mountBudgetIncludesLayout ?? true,
          placeholderBuilder: pacing?.placeholderBuilder,
          firstLayoutFrames: MzSliverTable.mountFrames,
        ),
      },
      // The rows' nodes are the table's children (MzTableNode).
      addSemanticIndexes: false,
    );
    if (widget.emptyBuilder case final empty? when showsEmpty) {
      sliver = SliverMainAxisGroup(slivers: [sliver, _emptyView(empty)]);
    }
    final cells = theme.cellTheme;
    final bg = cells.colorFor;
    final tokens = MzTableTokens.of(context);
    final colors = tokens.colors;
    final geometry = cellGeometry;
    if (MzScrollbarHostScope.maybeOf(context) case final host?) {
      host.slot.publish(
        plan: plan,
        theme: theme,
        horizontal: horizontalOffsets,
        controllers: horizontalControllers,
        barKeys: scrollbarKeys,
        rtl: textDirection == TextDirection.rtl,
        visible: showsScrollbarStrip,
        horizontalPlacement: theme.scrollbars?.horizontalPlacement ?? .overlay,
      );
    }
    final hasMarks = widget.navigation != null || widget.selection != null;
    final words = MzTableLocalizations.of(context);
    // The table's and its rows' position words: the strings', with the
    // header's set ones (`MzTableHeader.semanticsLabels`).
    final rowWords = words.semanticsLabels.merge(
      widget.header?.semanticsLabels,
    );
    // The table takes keys (and its keys' widget is there) only with a
    // setting that needs them, as before the overlay holds their box.
    final hasKeys =
        hasMarks ||
        widget.contextMenuBuilder != null ||
        widget.columnMenu != null ||
        widget.editing != null ||
        showsFilterRow;
    final rowStamp = generation;
    Widget overlay(BuildContext context, Widget? keys) => tableNode(
      context,
      keys,
      sliver,
      rowWords: rowWords,
      leadRows: slotShape.lead,
      rowSpanStamp: rowStamp,
    );
    // The tokens, resolved once here and provided to every row and cell
    // (one inherited read each), as `Theme` provides `ThemeData.fallback`
    // without a `MaterialApp`; the strings, carried into the routes the
    // table opens.
    final cm = widget.columnMenu != null;
    final hasDetails = widget.rowDetails != null;
    final folds = widget.tree != null || hasDetails || widget.grouping != null;
    final rowSel = rowSelection;
    final Widget actionsChild = Actions(
      actions: _columnActions,
      child: hasKeys
          // The app's actions above the keys' own, which are
          // overridable (`Action.overridable`): an app action of a
          // built-in intent overrides it with the built-in as its
          // `callingAction`, as an `Actions` above the table does.
          ? Actions(
              actions: widget.navigation?.actions ?? const {},
              child: MzTableKeys(
                key: _keys,
                delegate: delegate,
                plan: plan,
                columnsWidth: () => columnsWidth,
                geometry: geometry,
                style: widget.style,
                navigation: widget.navigation,
                selection: widget.selection,
                rowSelection: rowSel,
                focusOutline: _focusOutline(cells.focusedBorder),
                onDismissTip: dismissTip,
                clipboard: widget.clipboard,
                editing: widget.editing,
                filterRow: showsFilterRow,
                filterBoxOf: showsFilterRow ? filterBoxOf : null,
                contextMenuBuilder: widget.contextMenuBuilder,
                contextMenuAnimationStyle: widget.contextMenuAnimationStyle,
                columnMenu: cm,
                onColumnMenuKey: cm ? openColumnMenuByKey : null,
                columnDialog: cm ? buildColumnDialog : null,
                swiping: widget.rowSwiping,
                controller: controller,
                view: this,
                focusNode: focusNode,
                policy: _tabStops,
                autofocus: widget.autofocus,
                generation: rowStamp,
                rowOf: rowOf,
                header: widget.header,
                sorting: widget.sorting,
                groups: widget.grouping != null,
                groupsStick: widget.grouping?.pinned ?? false,
                tree: widget.tree != null,
                onFold: folds ? fold : null,
                onEnterDetail: hasDetails ? enterDetail : null,
                onStrip: stripsTap ? _stripKey : null,
                builder: overlay,
              ),
            )
          : overlay(context, null),
    );
    final outerTheme = MzTableTheme.maybeOf(context);
    final scopedTheme = outerTheme?.tokens != null
        ? outerTheme!
        : (outerTheme ?? const MzTableThemeData()).copyWith(tokens: tokens);
    final treeGuides = _resolvedTreeGuides(theme);
    final activeGuideSpan = _computeGuideSpan(
      treeGuides,
      treeGuides?.activeIndex,
      treeGuides?.activeLevel,
    );
    syncCellSaving();
    return MzTableTheme(
      data: scopedTheme,
      child: MzTableLocalizations.scope(
        context,
        child: MzTableScope(
          treeGuides: treeGuides,
          treeGuideHover: _guideHover,
          treeGuideGlow: _guideGlow,
          activeGuideSpan: activeGuideSpan,
          onConditionalGuideGlow: _guideGlow != null
              ? _onConditionalGuideGlowSeen
              : null,
          isSuppressingGuideGlowTick: _guideGlow != null
              ? _isSuppressingGuideGlowTick
              : null,
          cursorMarks: hasMarks
              ? MzCursorRangeMarks(
                  cursor: controller.cursor,
                  range: controller.range,
                  focused: _focused,
                  highlights: _highlights,
                  listenable: marksListenable,
                  focusMode: widget.navigation?.focusMode ?? .none,
                  rowCount: delegate.rowCount,
                  allLeaves: plan.allLeaves,
                  geometry: geometry,
                  shownRowOf: _shownRowOf,
                  handsFocusOn: widget.navigation?.handsFocusOn ?? false,
                  selectedColor: bg(WidgetState.selected) ?? colors.selection,
                  focusColor: bg(WidgetState.focused) ?? colors.focus,
                  focusRing: cells.focusedBorder,
                  rangeBorder: cells.rangeBorder,
                  // The handle shows while the table fills, on the range's
                  // corner (a drag of it reports the fill).
                  fillHandleColor: widget.editing?.onFill == null
                      ? null
                      : cells.fillHandleColor ?? colors.primary,
                  fillPreview: widget.editing?.onFill == null
                      ? null
                      : gestures.fillPreview,
                )
              : null,
          plan: plan,
          textDirection: textDirection,
          columns: planNodes,
          theme: theme,
          textCache: textCache,
          textStyle: textStyle,
          textScaler: textScaler,
          horizontal: horizontalOffsets,
          style: widget.style,
          columnCacheExtent: widget.performance.columnCacheExtent,
          hover: _hover,
          table: widget,
          controller: _controller,
          tip: tip,
          swipeOpen: _swipeOpen,
          rowSelection: rowSel,
          marks: widget.cellMarks,
          flash: cellFlash,
          saving: cellSaving,
          savingReducedMotion: savingReducedMotion,
          onSavingCellSeen: onSavingCellSeen,
          isSuppressingSavingTick: isSuppressingSavingTick,
          tooltips: widget.tooltips,
          child: rowSel == null
              ? actionsChild
              : MzSelectAllCheckboxScope.rows(
                  context,
                  input: rowSel,
                  selection: widget.selection,
                  rows: delegate,
                  style: widget.style,
                  theme: theme,
                  child: actionsChild,
                ),
        ),
      ),
    );
  }
}

/// The row the cursor of the table around [context] is on now, found by its
/// key as the table's keys find it (while that row is gone, the row that
/// took its place, with [MzTableNavigation.handsFocusOn]); null outside a
/// table, with no cursor or with its row gone; no dependency. A widget
/// beside the table that acts on the cursor's row (keys of its own, as a
/// timeline's) reads it here rather than the cursor's stored
/// [MzCellPosition.row], which is where the row was when it was set
/// (`package:mz_table/extension.dart`).
int? mzTableCursorRowOf(BuildContext context) {
  final table = context.findAncestorStateOfType<_MzSliverTableState>();
  return switch (table?._controller?.cursor.value) {
    final position? => table!.rowOf(
      MzScreenPointer.cursor(position),
      standIn: table.widget.navigation?.handsFocusOn ?? false,
    ),
    null => null,
  };
}

/// Reports whether the table for [view] has an open context/column menu so web
/// [BrowserContextMenu] stays disabled while the menu overlay occludes the
/// table.
@internal
void mzTableMenuPresence(MzTableViewClient view, {required bool open}) {
  if (!kIsWeb) return;
  if (view case final _MzSliverTableState table) {
    table._setMenuOpen(open);
  }
}

/// How a table trades memory for frame time: what it keeps laid out
/// beyond the screen, and how the list under it mounts rows.
///
/// A value, as `ScrollView.cacheExtent` is a plain parameter: the table
/// passes [pacing] to its `MzSliver` and gives its rows
/// [columnCacheExtent].
@immutable
class MzTablePerformance with Diagnosticable {
  /// The default costs.
  const MzTablePerformance({
    this.columnCacheExtent = defaultColumnCacheExtent,
    this.pacing,
  }) : textCacheSize = defaultTextCacheSize,
       assert(columnCacheExtent >= 0, 'columnCacheExtent must be >= 0');

  /// The engine's settings as well, measured constants everywhere else:
  /// for the package's own tests and benches, which pin the text cache's
  /// size ([textCacheSize]) on any platform.
  @internal
  const MzTablePerformance.engine({
    this.columnCacheExtent = defaultColumnCacheExtent,
    this.pacing,
    this.textCacheSize = defaultTextCacheSize,
  }) : assert(columnCacheExtent >= 0, 'columnCacheExtent must be >= 0'),
       assert(textCacheSize >= 0, 'textCacheSize must be >= 0');

  /// The default [columnCacheExtent].
  static const double defaultColumnCacheExtent = 200;

  /// How far past the scrolling columns' edges, in pixels, the rows keep
  /// cells laid out and their widget cells mounted, so a short sideways
  /// scroll only paints.
  ///
  /// A widget cell is mounted as its column comes within this
  /// extent and unmounted as it leaves it, as a list's children are.
  final double columnCacheExtent;

  /// How the list spreads the mounting of new rows over frames; null (the
  /// default) mounts every row a frame shows in that frame.
  ///
  /// An opt-in for jumps (a scrollbar thumb drag, a reveal far away), set
  /// as `MzMountPacing(mountBudgetIncludesLayout: true)` for tables: a
  /// table row's build is cheap because its text is laid out in its layout.
  final MzMountPacing? pacing;

  /// The default [textCacheSize].
  @internal
  static const int defaultTextCacheSize = 4096;

  /// How many laid-out cell texts the table's text cache keeps
  /// (`MzTextCache.capacity`).
  @internal
  final int textCacheSize;

  Object get _fields => (columnCacheExtent, textCacheSize, pacing);

  @override
  bool operator ==(Object other) =>
      other is MzTablePerformance && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    final a = properties.add;
    a(
      DoubleProperty(
        'columnCacheExtent',
        columnCacheExtent,
        defaultValue: defaultColumnCacheExtent,
      ),
    );
    a(DiagnosticsProperty('pacing', pacing, defaultValue: null));
  }
}

/// Lays out its child at its natural height and caps its own size to
/// [maxHeight], so a pinned footer/scrollbar slot inside a short
/// `SliverFillRemaining(hasScrollBody: true)` clips instead of overflowing
/// while keeping the footer's semantics directly under the table.
class _MzBoundedSlot extends SingleChildRenderObjectWidget {
  const _MzBoundedSlot({required this.maxHeight, required super.child});

  final double maxHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMzBoundedSlot(maxHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderMzBoundedSlot box) =>
      box.maxHeight = maxHeight;
}

class _RenderMzBoundedSlot extends RenderProxyBox {
  _RenderMzBoundedSlot(this._maxHeight);

  double _maxHeight;
  double get maxHeight => _maxHeight;
  set maxHeight(double value) {
    if (_maxHeight == value) return;
    _maxHeight = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints.widthConstraints(), parentUsesSize: true);
    size = constraints.constrain(
      Size(child.size.width, math.min(child.size.height, _maxHeight)),
    );
  }
}
