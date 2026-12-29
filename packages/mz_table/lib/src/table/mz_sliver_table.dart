/// @docImport 'package:mz_table/src/material/mz_table_material_context_menu.dart';
/// @docImport 'package:mz_table/src/table/mz_table.dart';
library;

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
import 'package:mz_table/src/editing/mz_table_edit_scope.dart';
import 'package:mz_table/src/editing/mz_table_editing.dart';
import 'package:mz_table/src/filtering/mz_filter_row.dart';
import 'package:mz_table/src/filtering/mz_table_filtering.dart';
import 'package:mz_table/src/footer/mz_table_footer.dart';
import 'package:mz_table/src/grouping/mz_group_decoration.dart';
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
import 'package:mz_table/src/table/mz_table_semantics.dart';
import 'package:mz_table/src/theme/mz_table_style.dart';
import 'package:mz_table/src/theme/mz_table_theme.dart';
import 'package:mz_table/src/theme/mz_table_theme_data.dart';
import 'package:mz_table/src/theme/mz_table_tokens.dart' show MzTableTokens;

/// Signature for [MzSliverTable.itemExtentBuilder] and
/// [MzTable.itemExtentBuilder] returning the height of the data row at [index].
///
/// Returning `null` falls back to the table's default row height (expanding as
/// needed to fit measured cell content).
typedef MzTableItemExtentBuilder = double? Function(int index);

/// A virtualized data table sliver for embedding inside a [CustomScrollView].
///
/// Renders an optional pinned [header], lazy rows read from [delegate] in
/// [columns], and an optional pinned [footer]. [MzTable] is built directly on
/// top of [MzSliverTable] inside a [CustomScrollView], so box and sliver forms
/// share one virtualization and interaction engine.
///
/// Rows read cell values lazily during layout and paint (via [MzColumn.text],
/// [MzColumn.value], and siblings) rather than eagerly building widget subtrees
/// for every cell. Horizontal scrolling is managed independently for the
/// scrollable body ([horizontalDetails]) and optional leading or trailing
/// pinned scroll areas ([leadingAreaDetails], [trailingAreaDetails]).
///
/// ```dart
/// CustomScrollView(
///   slivers: [
///     MzSliverTable.builder(
///       rowCount: 100,
///       rowKey: (row) => row,
///       columns: [
///         MzColumn(id: 'name', title: 'Name', text: (row) => 'Row $row'),
///       ],
///     ),
///   ],
/// )
/// ```
///
/// See also:
///
///  * [MzTable], the self-scrolling box counterpart.
///  * [MzSliverTable.builder], a convenience constructor for index-addressed
///    data rows.
///  * [MzTableController], which exposes cursor, range, draft, and cell reveal
///    control.
class MzSliverTable extends StatefulWidget {
  /// Creates an [MzSliverTable] backed by [delegate] and displaying [columns].
  ///
  /// Asserts that [itemExtent] and [itemExtentBuilder] are not both non-null.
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
    this.emptyFillsViewport = true,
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
    this.semantics,
    this.semanticsId,
    this.semanticsLabels,
  }) : assert(
         itemExtent == null || itemExtentBuilder == null,
         'Give itemExtent or itemExtentBuilder, not both.',
       );

  /// Creates an [MzSliverTable] of [rowCount] index-addressed data rows backed
  /// by an [MzTableBuilderDelegate].
  ///
  /// Providing [rowKey] (and optionally [indexOfRowKey] for `O(1)` lookup)
  /// preserves focus, selection, pending edits, and hover state across row
  /// reorders. Updating [dataVersion] notifies the table that row contents or
  /// ordering changed even when [rowCount] is unchanged; keeping both equal
  /// avoids re-reading rows on parent rebuilds. Without a [dataVersion], every
  /// build may show other rows, so each one reads what is asked for every row
  /// again: with an [itemExtentBuilder], its height, about 25 ms for a million
  /// rows in release Chrome on a laptop. Give one for a long table, such as the
  /// list the rows come from when each change makes a new list.
  ///
  /// Asserts that [itemExtent] and [itemExtentBuilder] are not both non-null.
  MzSliverTable.builder({
    required int rowCount,
    required this.columns,
    Object? Function(int index)? rowKey,
    int? Function(Object key)? indexOfRowKey,
    Iterable<int>? Function(Object columnId)? fitRows,
    MzTreeNode? Function(int index)? treeAt,
    bool Function(int index)? isRowEnabled,
    Iterable<Object> Function(int start, int end)? hiddenRowKeys,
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
    this.emptyFillsViewport = true,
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
    this.semantics,
    this.semanticsId,
    this.semanticsLabels,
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
         isRowEnabled: isRowEnabled,
         hiddenRowKeys: hiddenRowKeys,
         dataVersion: dataVersion,
       );

  /// {@template mz_table.MzSliverTable.delegate}
  /// The delegate providing row count, keys, row kinds, and special rows.
  /// {@endtemplate}
  final MzTableDelegate delegate;

  /// {@template mz_table.MzSliverTable.columns}
  /// The column definitions and optional [MzColumnGroup] headers.
  /// {@endtemplate}
  final List<MzColumnNode> columns;

  /// The horizontal scroll configuration (controller and physics) for the
  /// unpinned scrolling body columns.
  ///
  /// When `null`, the table creates and owns an internal horizontal
  /// [ScrollController]. Scroll direction always follows the ambient
  /// [Directionality] rather than [ScrollableDetails.direction].
  final ScrollableDetails? horizontalDetails;

  /// {@template mz_table.MzSliverTable.leadingAreaDetails}
  /// The horizontal scroll configuration for the leading pinned scroll area
  /// ([MzTablePinning.leadingExtent]).
  ///
  /// When `null`, the table creates its own controller. Physics and direction
  /// inherit from [horizontalDetails].
  /// {@endtemplate}
  final ScrollableDetails? leadingAreaDetails;

  /// {@template mz_table.MzSliverTable.trailingAreaDetails}
  /// The horizontal scroll configuration for the trailing pinned scroll area
  /// ([MzTablePinning.trailingExtent]).
  ///
  /// When `null`, the table creates its own controller. Physics and direction
  /// inherit from [horizontalDetails].
  /// {@endtemplate}
  final ScrollableDetails? trailingAreaDetails;

  /// {@template mz_table.MzSliverTable.header}
  /// The header row configuration, or `null` to omit the header row.
  ///
  /// Defaults to `const MzTableHeader()`.
  /// {@endtemplate}
  final MzTableHeader? header;

  /// {@template mz_table.MzSliverTable.footer}
  /// The pinned footer row configuration (such as totals or custom cells), or
  /// `null` to omit the footer.
  /// {@endtemplate}
  final MzTableFooter? footer;

  /// {@template mz_table.MzSliverTable.itemExtent}
  /// The uniform logical pixel height of every row, or `null` to use the theme
  /// default or measured height.
  ///
  /// A row with open [rowDetails] is as much taller as its detail area, and a
  /// group row that pins is as tall as its content. Give group rows a height of
  /// their own with [itemExtentBuilder].
  ///
  /// Mutually exclusive with [itemExtentBuilder].
  /// {@endtemplate}
  final double? itemExtent;

  /// {@template mz_table.MzSliverTable.itemExtentBuilder}
  /// Optional per-row height callback for variable-height data rows.
  ///
  /// Asked once for every row when the rows change, so scrolling to an offset
  /// or a row is exact: about 25 ms for a million rows in release Chrome on a
  /// laptop. Keep [MzTableDelegate.dataVersion] while they stay the same: then
  /// a rebuild, scrolling and opening [rowDetails] ask for the rows on screen
  /// alone, also with another callback, and all rows again only once one of
  /// those has another height. Without a version, every new delegate counts as
  /// new rows. A row it returns `null` for, or one with open [rowDetails], is
  /// measured as it is laid out.
  ///
  /// Mutually exclusive with [itemExtent].
  /// {@endtemplate}
  final MzTableItemExtentBuilder? itemExtentBuilder;

  /// {@template mz_table.MzSliverTable.estimatedItemExtent}
  /// The estimated height used for unmeasured variable-height data rows before
  /// layout.
  ///
  /// When `null`, the first laid-out row's height is used as the estimate.
  /// {@endtemplate}
  final double? estimatedItemExtent;

  /// {@template mz_table.MzSliverTable.estimatedGroupRowExtent}
  /// The estimated height used for unmeasured pinned group header rows before
  /// layout.
  ///
  /// When `null`, the first laid-out group row's height is used.
  /// {@endtemplate}
  final double? estimatedGroupRowExtent;

  /// {@template mz_table.MzSliverTable.style}
  /// Optional table-level row, column, cell, and custom painter styling
  /// overrides.
  /// {@endtemplate}
  final MzTableStyle? style;

  /// {@template mz_table.MzSliverTable.pinning}
  /// Optional column-pinning budget, scroll-area extents, and leading/trailing
  /// pinned row counts.
  ///
  /// When `null`, only per-column [MzColumn.pin] declarations apply.
  /// {@endtemplate}
  final MzTablePinning? pinning;

  /// {@template mz_table.MzSliverTable.gestures}
  /// Optional pointer gesture callbacks for row and cell taps, secondary taps,
  /// long presses, double taps, and hover events.
  /// {@endtemplate}
  final MzTableGestures? gestures;

  /// {@template mz_table.MzSliverTable.selection}
  /// Optional row, cell-range, or whole-column selection configuration.
  ///
  /// When `null`, selection is disabled.
  /// {@endtemplate}
  final MzTableSelection? selection;

  /// {@template mz_table.MzSliverTable.sorting}
  /// Optional column header sorting configuration and [MzTableSorting.onSort]
  /// callback.
  ///
  /// When `null`, header taps do not sort.
  /// {@endtemplate}
  final MzTableSorting? sorting;

  /// {@template mz_table.MzSliverTable.filtering}
  /// Optional column filter row and active-filter indicator configuration.
  ///
  /// When `null`, filtering UI is disabled.
  /// {@endtemplate}
  final MzTableFiltering? filtering;

  /// {@template mz_table.MzSliverTable.cellMarks}
  /// Optional [MzCellMarks] listenable driving conditional formatting, find
  /// highlights, change flashes, dirty markers, saving indicators, icons, and
  /// data bars without rebuilding row widgets.
  /// {@endtemplate}
  final MzCellMarks? cellMarks;

  /// {@template mz_table.MzSliverTable.rowSwiping}
  /// Optional horizontal swipe-action configuration for data rows.
  ///
  /// When `null`, row swiping is disabled.
  /// {@endtemplate}
  final MzRowSwiping? rowSwiping;

  /// {@template mz_table.MzSliverTable.tooltips}
  /// Optional data-cell tooltip, overflow-tooltip, and note configuration.
  ///
  /// When `null`, data-cell tooltips are disabled (column
  /// [MzColumn.headerTooltip] tooltips still display).
  /// {@endtemplate}
  final MzCellTooltips? tooltips;

  /// {@template mz_table.MzSliverTable.mergedCells}
  /// Optional horizontal and vertical cell-merging rules.
  ///
  /// Columns using [MzColumn.spanRows] or [MzColumn.spanRowsWhen] still merge
  /// vertically even when this property is `null`.
  /// {@endtemplate}
  final MzMergedCells? mergedCells;

  /// {@template mz_table.MzSliverTable.emptyBuilder}
  /// Optional builder for the empty-state widget displayed below the header
  /// when [delegate] has zero rows.
  ///
  /// When `null`, only the header (and optional footer) is shown.
  /// {@endtemplate}
  final WidgetBuilder? emptyBuilder;

  /// {@template mz_table.MzSliverTable.emptyHasScrollBody}
  /// Whether the widget returned by [emptyBuilder] contains its own scrollable
  /// body, matching [SliverFillRemaining.hasScrollBody].
  ///
  /// Defaults to `false`.
  /// {@endtemplate}
  final bool emptyHasScrollBody;

  /// Whether the [emptyBuilder] view takes the rest of the viewport.
  ///
  /// When `false` it is as tall as its content, so that the slivers below the
  /// table stay in view, and [emptyHasScrollBody] has no effect. Defaults to
  /// `true`.
  final bool emptyFillsViewport;

  /// {@template mz_table.MzSliverTable.foregroundBuilder}
  /// Optional builder for a foreground overlay widget painted above visible
  /// rows and below pinned top chrome (header, filter row, and leading pinned
  /// rows).
  ///
  /// Receives the visible body bounds and can query row coordinates via
  /// [MzSliverTable.planOf] and [MzTableForeground.maybeOf] (for example, to
  /// paint cross-row dependency lines).
  /// {@endtemplate}
  final WidgetBuilder? foregroundBuilder;

  /// {@template mz_table.MzSliverTable.performance}
  /// Performance tuning parameters controlling column cache extent and row
  /// mount pacing.
  ///
  /// Defaults to `const MzTablePerformance()`.
  /// {@endtemplate}
  final MzTablePerformance performance;

  /// {@template mz_table.MzSliverTable.mountOverFrames}
  /// Whether initially visible rows mount progressively across the first
  /// [MzSliverTable.mountFrames] frames instead of all in the first frame.
  ///
  /// Defaults to `false`, mounting all visible rows on the first frame.
  /// Enabling this spreads heavy widget-cell rows with declared extents
  /// ([itemExtent] or [itemExtentBuilder]) over [MzSliverTable.mountFrames]
  /// frames to protect frame budgets; unmeasured rows still mount immediately
  /// to determine their height. After a jump to another screen, such as a
  /// `jumpTo`, the rows there also appear over as many frames as they need
  /// ([MzMountPacing.progressiveJumps]), unless [MzTablePerformance.pacing] is
  /// set without it.
  /// {@endtemplate}
  final bool mountOverFrames;

  /// The number of initial frames over which [mountOverFrames] distributes
  /// first-viewport row mounting.
  static const int mountFrames = 3;

  /// {@template mz_table.MzSliverTable.controller}
  /// Optional [MzTableController] exposing cursor, cell range, editor draft,
  /// and filter drafts to surrounding widgets.
  ///
  /// When `null`, the table adopts a matching enclosing
  /// [MzDefaultTableController] or creates and disposes its own controller.
  /// {@endtemplate}
  final MzTableController? controller;

  /// {@template mz_table.MzSliverTable.focusNode}
  /// Optional [FocusNode] for table keyboard focus.
  ///
  /// While a cell is edited, its editor takes the focus given to this node.
  /// When `null`, the table creates and disposes its own focus node.
  /// {@endtemplate}
  final FocusNode? focusNode;

  /// {@template mz_table.MzSliverTable.autofocus}
  /// Whether the table automatically requests keyboard focus when mounted,
  /// matching [Focus.autofocus].
  ///
  /// Defaults to `false`.
  /// {@endtemplate}
  final bool autofocus;

  final MzTableNavigation? _navigation;

  /// {@template mz_table.MzSliverTable.navigation}
  /// The effective keyboard navigation configuration for this table.
  ///
  /// When not explicitly supplied to the constructor, tables with [selection]
  /// or [editing] enabled default to [MzTableNavigation.cells] so pointer
  /// interactions remain keyboard accessible; read-only tables without
  /// selection default to `null`. Passing
  /// `MzTableNavigation.cells(focusMode: MzCellFocusMode.none)` disables
  /// keyboard cursor navigation explicitly.
  /// {@endtemplate}
  MzTableNavigation? get navigation =>
      _navigation ?? selection?.defaultNavigation ?? editing?.defaultNavigation;

  /// {@template mz_table.MzSliverTable.clipboard}
  /// Optional clipboard configuration enabling copy, paste, cut, and clear
  /// shortcuts.
  /// {@endtemplate}
  final MzTableClipboard? clipboard;

  /// {@template mz_table.MzSliverTable.editing}
  /// Optional inline cell and row editing configuration.
  ///
  /// When `null`, cells are read-only.
  /// {@endtemplate}
  final MzTableEditing? editing;

  /// {@template mz_table.MzSliverTable.grouping}
  /// Optional group header/footer styling, pinning, and expansion callbacks.
  ///
  /// When `null`, group rows do not pin and are rendered only through
  /// [MzTableDelegate.buildSpecialRow].
  /// {@endtemplate}
  final MzTableGrouping? grouping;

  /// {@template mz_table.MzSliverTable.tree}
  /// Optional hierarchical tree column indentation, expand/collapse toggle,
  /// and guide-line configuration driven by [MzTableDelegate.treeAt].
  /// {@endtemplate}
  final MzTableTree? tree;

  /// {@template mz_table.MzSliverTable.rowDetails}
  /// Optional expandable per-row detail panel configuration.
  /// {@endtemplate}
  final MzRowDetails? rowDetails;

  /// {@template mz_table.MzSliverTable.placeholder}
  /// Optional placeholder styling for unloaded [MzTableRowKind.placeholder]
  /// rows when [MzTableDelegate.buildSpecialRow] returns `null`.
  /// {@endtemplate}
  final MzTablePlaceholder? placeholder;

  /// {@template mz_table.MzSliverTable.contextMenuBuilder}
  /// Optional builder for row and cell context menus opened via secondary tap,
  /// long press, or the context menu keyboard shortcut (Shift+F10 / Menu).
  ///
  /// The menu has the keyboard focus while it is open, and the table has it
  /// again when it closes.
  /// {@endtemplate}
  final MzTableContextMenuBuilder? contextMenuBuilder;

  /// {@template mz_table.MzSliverTable.contextMenuAnimationStyle}
  /// Optional [AnimationStyle] controlling context menu open and close
  /// transitions.
  ///
  /// When `null`, uses the default popup menu transition timing. Passing
  /// [AnimationStyle.noAnimation] disables the transition.
  /// {@endtemplate}
  final AnimationStyle? contextMenuAnimationStyle;

  /// {@template mz_table.MzSliverTable.columnMenu}
  /// Optional column header menu configuration.
  /// {@endtemplate}
  final MzColumnMenu? columnMenu;

  /// {@template mz_table.MzSliverTable.columnResizing}
  /// Optional interactive column resizing configuration (drag handles,
  /// keyboard resize shortcuts, and accessibility resize actions).
  /// {@endtemplate}
  final MzColumnResizing? columnResizing;

  /// {@template mz_table.MzSliverTable.columnReordering}
  /// Optional drag-and-drop and keyboard column reordering configuration.
  /// {@endtemplate}
  final MzColumnReordering? columnReordering;

  /// {@template mz_table.MzSliverTable.columnHiding}
  /// Optional column hiding and minimized-strip restore configuration.
  /// {@endtemplate}
  final MzColumnHiding? columnHiding;

  /// {@template mz_table.MzSliverTable.rowReordering}
  /// Optional drag-and-drop and keyboard row reordering configuration.
  /// {@endtemplate}
  final MzRowReordering? rowReordering;

  /// {@template mz_table.MzSliverTable.semantics}
  /// Optional widget-level semantics resolver layered over any enclosing
  /// [MzTableSemantics] via [MzSemanticsResolver.merge].
  ///
  /// Pass [MzSemanticsResolver.disabled] to opt this table and its
  /// overlays out of inherited resolvers. Defaults to `null`.
  /// {@endtemplate}
  final MzTableSemanticsResolver? semantics;

  /// {@template mz_table.MzSliverTable.semanticsId}
  /// Optional scope identifier forwarded to [MzTableSemanticTarget.scopeId]
  /// for this table and its overlays, menus, and dialogs.
  ///
  /// When `null`, inherits [MzTableSemantics.scopeId] from an enclosing
  /// [MzTableSemantics], if any.
  /// {@endtemplate}
  final String? semanticsId;

  /// {@template mz_table.MzSliverTable.semanticsLabels}
  /// Overrides for the semantic strings announced by the table, its rows,
  /// cells, and headers.
  ///
  /// Any field left `null` inherits from
  /// [MzTableLocalizations.semanticsLabels]. Applies even when [header] is
  /// `null`.
  /// {@endtemplate}
  final MzTableSemanticsLabels? semanticsLabels;

  /// Returns the current [MzColumnPlan] from the nearest enclosing table for
  /// [context].
  ///
  /// Registers a dependency so [context] rebuilds only when the column plan
  /// changes. Throws if [context] has no enclosing [MzSliverTable].
  static MzColumnPlan planOf(BuildContext context) =>
      MzTableScope.planOf(context);

  /// Returns the current [MzColumnPlan] from the nearest enclosing table for
  /// [context], or `null` when outside a table.
  static MzColumnPlan? maybePlanOf(BuildContext context) =>
      MzTableScope.maybePlanOf(context);

  /// Returns the horizontal body [ScrollPosition] of the nearest enclosing
  /// table for [context], or `null` when outside a table or while not
  /// horizontally scrollable.
  static ScrollPosition? horizontalPositionOf(BuildContext context) =>
      switch (MzTableScope.horizontalOf(context)) {
        final ScrollPosition position => position,
        _ => null,
      };

  /// Returns the active [MzCellFocusMode] of the nearest enclosing table for
  /// [context], or [MzCellFocusMode.none] when outside a table or when
  /// navigation is disabled.
  ///
  /// Registers a dependency so [context] rebuilds when the focus mode changes.
  static MzCellFocusMode focusModeOf(BuildContext context) =>
      MzTableScope.focusModeOf(context);

  /// Returns the active [MzTableController] of the nearest enclosing table for
  /// [context], or `null` when outside a table.
  ///
  /// Does not register an inherited dependency.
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
    flag('emptyHasScrollBody', 'empty view scrolls', value: emptyHasScrollBody);
    a(
      FlagProperty(
        'emptyFillsViewport',
        value: emptyFillsViewport,
        ifFalse: 'empty view does not fill the viewport',
      ),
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
    opt('semantics', semantics);
    a(StringProperty('semanticsId', semanticsId, defaultValue: null));
    opt('semanticsLabels', semanticsLabels);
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

  // ---- Screen state and the identity-kept derived values -------------

  /// The rows stamp: bumped when the rows may have changed.
  @override
  int generation = 0;

  /// Sized by [MzSliverTable.performance]'s `textCacheSize`.
  @override
  late MzTextCache textCache = MzTextCache(
    capacity: widget.performance.textCacheSize,
  );

  // The cell under the mouse: rows listen to it and only repaint.
  final ValueNotifier<MzTableVicinity?> _hover = ValueNotifier(null);

  // Lazy screen-only hover & glow state for tree guides when enabled.
  MzTreeGuideHoverState? _guideHover;
  AnimationController? _guideGlow;
  // What [_syncGuideGlow] saw last: the hovered line, the active one, and all
  // of the highlight that starts a sweep anew when it changes.
  ({
    (int?, int?) hover,
    (int?, int?) active,
    (Duration, bool, bool, bool, int, int, int?, double, double)? look,
  })
  _guideGlowSeen = const (
    hover: (null, null),
    active: (null, null),
    look: null,
  );
  bool _guideGlowRepeating = false;
  bool _suppressingGuideGlowTick = false;
  bool _guideVisible = true;
  bool _hasCondGuideGlow = false;

  static const double _kDefaultGuideStrokeWidth = 1.5;
  static const int _kMaxCondGlowScan = 256;

  MzTreeGuides? _resolvedTreeGuides(MzTableThemeData resolvedTheme) {
    final tree = widget.tree;
    if (tree == null) return null;
    final raw = tree.guides ?? resolvedTheme.toggleTheme.guides;
    if (raw == null) return null;
    final toggle = resolvedTheme.toggleTheme;
    final safeIndent = mzResolvedTreeIndent(tree, resolvedTheme);
    final resolvedStroke =
        tree.guides == null &&
            raw.strokeWidth == _kDefaultGuideStrokeWidth &&
            toggle.guideStrokeWidth != null
        ? toggle.guideStrokeWidth!
        : raw.strokeWidth;
    return raw.copyWith(
      indent: safeIndent,
      color: raw.color ?? toggle.guideColor,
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

  bool _scanConditionalGuideGlow(MzTreeGuides guides, MzTreeGuideHighlight hl) {
    final pred = hl.alwaysGlowWhen;
    if (pred == null) return false;
    final all = guides.painter != null || guides.style == .thread;
    final count = math.min(widget.delegate.rowCount, _kMaxCondGlowScan);
    for (var i = 0; i < count; i++) {
      final n = widget.delegate.treeAt(i)?.toTreeItemInfo();
      if (n != null && (all || n.depth > 0 || n.connectsToNext) && pred(i, n)) {
        return true;
      }
    }
    return false;
  }

  bool _isSuppressingGuideGlowTick() => _suppressingGuideGlowTick;

  void _onConditionalGuideGlowSeen() {
    if (!mounted || !_guideVisible || savingReducedMotion) return;
    if (_hasCondGuideGlow) return;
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
  bool get isSliverVisible => _guideVisible;

  @override
  void onSliverVisibilityChanged({required bool visible}) {
    if (_guideVisible == visible) return;
    _guideVisible = visible;
    if (!visible) {
      _guideGlow?.stop();
      _guideGlowRepeating = false;
      syncCellSaving();
      return;
    }
    if (mounted) {
      _syncGuideGlow(_resolvedTreeGuides(theme));
      syncCellSaving();
    }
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
      // Kept until the table goes: rows that move in the tree are attached,
      // and listen to it again, before they are updated.
      _guideHover
        ?..removeListener(_onGuideHoverChanged)
        ..setHover(null, null);
    } else {
      (_guideHover ??= MzTreeGuideHoverState())
        ..removeListener(_onGuideHoverChanged)
        ..addListener(_onGuideHoverChanged);
    }

    final hl = guides?.highlight;
    final hover = (_guideHover?.index, _guideHover?.level);
    final active = (guides?.activeIndex, guides?.activeLevel);
    final look = hl == null
        ? null
        : (
            hl.duration,
            hl.repeat,
            hl.traceOnHover,
            hl.traceOnActive,
            hl.effect.index,
            hl.direction.index,
            hl.glowColor?.toARGB32(),
            hl.blurRadius,
            hl.pulseLength,
          );
    final seen = _guideGlowSeen;
    _guideGlowSeen = (hover: hover, active: active, look: look);

    if (hl == null || hl.duration <= Duration.zero) {
      // Kept until the table goes: mounted or reparented rows may still hold a
      // reference from the previous MzTableScope before updating.
      _hasCondGuideGlow = false;
      _guideGlowRepeating = false;
      if (_guideGlow case final ctrl?) {
        ctrl.stop();
        if (ctrl.value != 0) {
          _suppressingGuideGlowTick = true;
          try {
            ctrl.reset();
          } finally {
            _suppressingGuideGlowTick = false;
          }
        }
      }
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

    if (rescan) _hasCondGuideGlow = _scanConditionalGuideGlow(guides!, hl);
    if (!_guideVisible || savingReducedMotion) {
      ctrl.stop();
      _guideGlowRepeating = false;
      return;
    }
    final hasAlways = _hasCondGuideGlow;
    final hasInteraction =
        (hl.traceOnHover && hover.$1 != null) ||
        (hl.traceOnActive && active.$1 != null);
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
          look != seen.look ||
          (hl.traceOnHover && hover.$1 != null && hover != seen.hover) ||
          (hl.traceOnActive && active.$1 != null && active != seen.active);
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
  void onTipPopoverHover({
    required bool entered,
    MzCellTip? forTip,
    bool defer = false,
  }) {
    if (!mounted) return;
    gestures.onPopoverHover(
      entered: entered,
      tips: tip,
      exitDuration:
          widget.tooltips?.exitDuration ?? const Duration(milliseconds: 180),
      forTip: forTip,
      defer: defer,
    );
  }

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
  /// `RawTooltip`.
  @override
  final ValueNotifier<MzCellTip?> tip = ValueNotifier(null);

  MzRowSelectionInput? _rowSelection;

  /// The row selection's input (its anchor); created only while
  /// selection is on so unused selection tree-shakes out of bare bundles.
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  @override
  MzRowSelectionInput? get rowSelection =>
      widget.selection == null ? null : _madeRowSelection;

  MzRowSelectionInput get _madeRowSelection =>
      _rowSelection ??= MzRowSelectionInput(() => controller.existingRange);

  // The row whose swipe actions are open ([MzTableRowShape.row]): opening one
  // closes the others (`MzRowSwiping`).
  final ValueNotifier<Key?> _swipeOpen = ValueNotifier(null);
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

  void _closeSwipeOnScroll() => _swipeOpen.value = null;

  // Number of mounted tables currently disabling the browser context menu
  // (web): Flutter's [BrowserContextMenu] is a page-global boolean toggle.
  static int _browserMenuOffCount = 0;

  // Whether this table currently holds a refcount disabling the browser
  // context menu (web).
  bool _browserMenuOff = false;

  // ---- The controller and the focus node (TextField) ----------------------

  // The table's own controller and focus node, made when the app gives
  // none, as `TextField` makes its `TextEditingController` and
  // `FocusNode` (an [MzDefaultTableController] above gives one instead).
  MzTableController? _ownController;
  FocusNode? _ownFocusNode;

  // Escape ends a drag of the table, also without the focus.
  late final _escape = MzEscapeHandler(cancelActiveDrag);
  bool _editingBound = false;
  bool _rangeBound = false;

  void _syncEscape() =>
      widget.columnResizing != null ||
          widget.columnReordering != null ||
          widget.editing?.onFill != null
      ? _escape.start()
      : _escape.stop();

  // The controller the table shows ([_takeController]).
  MzTableController? _controller;

  @override
  MzTableController get controller => _controller!;
  @override
  FocusNode get focusNode => widget.focusNode ?? _ownFocusNode!;

  // Whether the table's focus node has the focus: the cursor shows only
  // then. Follows the node, as `TextField._handleFocusChanged` does.
  final ValueNotifier<bool> _focused = ValueNotifier<bool>(false);

  // Whether a focus shows outside touch mode: follows the focus manager's
  // highlight mode, as `InkWell` does (`addHighlightModeListener`). A
  // cell the cursor moved to by a key takes `WidgetState.focused` only
  // while it is true ([MzCursorRangeMarks.focusShows]).
  final ValueNotifier<bool> _highlights = ValueNotifier<bool>(
    FocusManager.instance.highlightMode != FocusHighlightMode.touch,
  );

  void _highlightModeChanged(FocusHighlightMode mode) =>
      _highlights.value = mode != FocusHighlightMode.touch;

  // The cursor, the range and the focus as one stable listenable for the
  // rows and table node: never holds a disposed controller directly, so
  // reparenting a table whose own controller just gave way to an external one
  // re-attaches without touching the disposed cursor.
  final ValueNotifier<int> _marks = ValueNotifier<int>(0);

  @override
  Listenable get marksListenable => _marks;

  bool _markDeferred = false;

  void _markChanged() {
    if (WidgetsBinding.instance.schedulerPhase == .persistentCallbacks) {
      if (_markDeferred) return;
      _markDeferred = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _markDeferred = false;
        if (mounted) _markChanged();
      });
      return;
    }
    _marks.value++;
    _controller?.existingRange?.tellFollowed();
  }

  /// The row of [at] now ([MzScreenPointer.rowIn]), or with [standIn] the row
  /// that shows its focus while it is gone ([mzStandInRow]): every piece of
  /// screen state's one row search (A7), made again on new parameters (a new
  /// widget, a listenable delegate's notice) outward from where the key was
  /// last found (A9-2), as `SliverMultiBoxAdaptorElement.performRebuild` finds
  /// keyed children on every build.
  ///
  /// A key found gone ends the pointer ([_screenStateFollows]), so it is
  /// searched for once. With [live], one that was found is looked at again
  /// there: an app that keeps its rows in one list may have sorted that list as
  /// it heard of something, and answers of its new order before it builds.
  @override
  int? rowOf(MzScreenPointer at, {bool standIn = false, bool live = false}) {
    if (at.isHeader) return null;
    final (rows, kept) = (widget.delegate, (at.row, at.rowKey, widget));
    var last = _rowOf;
    if (last == null || last.$1 != kept || (live && last.$2 != null)) {
      final same = last?.$1.$1 == at.row && last?.$1.$2 == at.rowKey;
      final found = at.rowOfKey(rows, (same ? last?.$2 : null) ?? at.row);
      last = _rowOf = (kept, found, found ?? mzStandInRow(at.row, rows));
    }
    final own = at.kindAt(rows, last.$2);
    if (!standIn || own != null) return own;
    return last.$2 == null ? last.$3 : mzStandInRow(at.row, rows);
  }

  // The last row search: the pointer's place and key with the widget,
  // the row found then whatever its kind, and the row that shows its
  // focus while it is gone.
  ((int, Object?, MzSliverTable), int?, int?)? _rowOf;

  // The row count [_screenStateFollows] last saw: an unkeyed draft goes
  // as it changes.
  int _rowCount = 0;

  int? _shownRowOf(MzCellPosition position) =>
      rowOf(MzScreenPointer.cursor(position), standIn: true);

  // The cursor moved, or the table took or lost the focus: the cell a
  // key put the cursor on readies its tooltip ([mzCursorTipOf]). It is
  // the pointer's tip value ([tip]), so a hover after it wins; a tap,
  // another move or the focus leaving drops it, and Escape dismisses it
  // (`WidgetsApp`'s `RawTooltip.dismissAllToolTips`).
  void _cursorTip() {
    final ctrl = _controller;
    if (ctrl == null ||
        (widget.tooltips == null &&
            !columnPlan.headerTips &&
            widget.pinning?.budget == null &&
            !columnPlan.hasMinimized)) {
      return dismissTip();
    }
    if (ctrl.cursor.value?.active ?? false) return dismissTip();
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

  /// The header cell the keyboard focuses: the cursor's column on the header
  /// row while the table has the focus, or null, read from the cursor and the
  /// focus as the header's look is ([MzHeaderLook]).
  ///
  /// The header builds again as it changes while the theme styles a focused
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

  // The table's keys (`MzTableKeys`), which the pointer input calls into,
  // as `TextField` calls its `EditableTextState` through a `GlobalKey`.
  final GlobalKey<MzTableKeysState> _keys = GlobalKey<MzTableKeysState>();

  // The table's Tab order (one Tab stop), which the rows' sliver follows
  // too: Tab from a widget in a cell leaves the table.
  late final MzTableTraversalPolicy _tabStops = MzTableTraversalPolicy();
  late final MzSliverFocus _oneTabStop = MzSliverFocus(
    tabStop: _tabStops.entry,
  );

  void _focusNodeChanged() => _focused.value = focusNode.hasFocus;

  // ---- The rows (MzTableViewClient) -----------------------------------------

  // The rows' list: it reveals rows and reports the rows in view
  // ([MzSliverState]).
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

  // [rowSlotOf], and for a row past the rows built so far (added in the
  // same callback as its reveal) the slot it will have, which the rows'
  // list keeps for its next layout (`RenderMzSliver.revealItem`): a body
  // row only, without trailing pins.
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
  MzTableDelegate get delegate => widget.delegate;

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

  // The names of the rows that have widgets, on screen or kept alive, and of
  // those in a drag, which it finds by them.
  Set<Object> _namesInUse() {
    final names = <Object>{};
    void visit(Element element) => switch (element.widget.key) {
      MzRowKey(:final value) => names.add(value),
      _ => element.visitChildren(visit),
    };
    (_sliverKey.currentContext as Element?)?.visitChildren(visit);
    rowList?.rekeyItems((key) {
      if (key is MzRowKey) names.add(key.value);
      return key;
    });
    return names;
  }

  @override
  void rekeyRows(MzRowKeyChange newKeyOf) {
    _rowSelection?.rekey(newKeyOf);
    _keys.currentState?.rekeyMenu(newKeyOf);
    rekeyRowMove(newKeyOf);
    rowNames.rekey(_namesInUse(), newKeyOf);
  }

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

  // Shows the cell of [column] in the laid-out row [row] through the
  // row's `showCellOnScreen` (its region scrolls, the body or a pinned
  // scroll area), as a focused cell's widget shows itself; false when
  // the row is not laid out.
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
    _syncEscape();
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
    textCache = textCache.forContext(context);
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
    textCache.treeGuides?.invalidate();
    textCache.capacity = widget.performance.textCacheSize;
    if (delegate.rowCount == 0 && _rowCount > 0) textCache.clear();
    if (oldWidget.columnResizing != null && widget.columnResizing == null) {
      cancelResize();
    }
    if ((oldWidget.filtering?.filterRow ?? false) &&
        !(widget.filtering?.filterRow ?? false)) {
      _controller?.dropPendingFilterDrafts();
    }
    _syncEscape();
    _syncBrowserMenu();
    final prevPlan = activeColumnPlan;
    final was = resolveColumnPlan() ? prevPlan : null;
    _inDraftBuild(_controller?.existingDraft, () {
      _takeController();
      _syncControllerListeners();
      _inDraftBuild(_controller?.existingDraft, () {
        _updateFocusNode(oldWidget);
        _screenStateFollows(rows: generation != stamp, was: was);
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

  // The table that [table] makes, when one of its features follows its
  // rows' data (editing, row selection, row details, tree expansion, row
  // drag), for the one debug check of their keys ([mzDebugCheckRowKeys],
  // as the rows stamp moves or the feature comes); null for none.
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

  // Between two builds ([rows]: the stamp moved; [was]: the plan before a new
  // one) the screen state that points into rows and columns follows them,
  // once, as `SliverReorderableList.didUpdateWidget` ends a drag; a keyed cell
  // is found again on every build (A9-2). The cursor and ranges are
  // addresses, clamped where read (`mzColumnPlaceOf`).
  //
  // Every draft (editor, filter boxes) whose cell leaves the table is
  // dropped unless the app holds its controller; without row keys the
  // open edit's draft goes as the row count changes, and else belongs to
  // its index like the cursor and other pointers, as `ListView` keeps
  // state by index: rows that only change places are not told apart. A
  // cell leaves when its row is gone or its column is no longer shown (a
  // filter box's draft: only when its column is removed).
  //
  // - The open edit ends (a row edit too): the cursor is no longer
  //   active, and its draft goes with it ([_draftFollows]).
  // - The filter boxes' drafts of removed columns go, with the table's
  //   own controller only: the app's controller keeps them for the
  //   column's return and is never disposed by the table.
  // - Screen state a controller's subclass keeps on rows follows them
  //   ([MzTableController.didChangeRows]), whoever holds the controller.
  //
  // Nothing is reported: the app made the change (rule 5). Only a drag the
  // app heard start is told over ([MzDragReport]).
  void _screenStateFollows({required bool rows, MzColumnPlan? was}) {
    assert(
      !rows || mzDebugCheckRowKeys(widget.delegate, _followsData(widget)),
      'a table whose features follow data has row keys',
    );
    final ctrl = controller;
    final own = widget.controller == null;
    final plan = columnPlan;
    final cursor = ctrl.cursor;
    if (rows || was != null) rangesFollow(columnsWidth, rows: rows, was: was);
    if (was != null && own) {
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
      if (widget.editing?.onFill == null ||
          source.rows.$2 >= _rowCount ||
          !rowEnabledAt(source.rows.$1) ||
          plan.leavesById[source.anchorColumn] == null ||
          plan.leavesById[source.focusColumn] == null) {
        if (!gestures.cancelFillDrag(silent: true)) {
          gestures.rowPressDragEnd(null, silent: true);
        }
      } else {
        gestures.clampFillDragTo(_rowCount, silent: true);
      }
    }
    final at = cursor.value;
    if (at == null || (cursor.of ?? this) != this) return;
    // A keyed cursor whose key is gone ends, as a keyed child's state goes
    // with its key (A9-2): on the row that takes its place
    // (`MzTableNavigation.handsFocusOn`), else nowhere, telling no one
    // (the rows read it as they build); its edit's draft goes (A2). The
    // app's open edit stays for the app, which holds its draft.
    if (at.rowKey != null &&
        (own || !at.active) &&
        rowOf(MzScreenPointer.cursor(at)) == null) {
      final to = (widget.navigation?.handsFocusOn ?? false)
          ? mzStandInRow(at.row, widget.delegate)
          : null;
      cursor.handOn(to, rowKey: to == null ? null : delegate.rowKey(to));
      if (at.active) ctrl.existingDraft?.clear();
      return;
    }
    final cell = ctrl.existingDraft?.cell;
    if (cell == null || !at.active) return;
    bool columnGone() => switch (plan.leavesById[cell.column]) {
      final column? when MzTableKeysState.takesKeys(column) =>
        MzTableEditScope.editorOf(widget.editing, column) == null,
      _ => true,
    };
    if ((cell.rowKey == null && (counted || rowGone(cell))) ||
        (own && (columnGone() || rowGone(cell)))) {
      cursor.correct(at.row, rowKey: at.rowKey);
      ctrl.existingDraft?.clear();
    }
  }

  @override
  List<Object>? get columnOrder => switch (columnsWidth) {
    final width? => columnPlan.columnOrderAt(width),
    null => null,
  };

  @override
  void rangesFollow(double? width, {required bool rows, MzColumnPlan? was}) {
    final (ranges, at) = (controller.existingRange, controller.cursor);
    if (ranges?.follow(this, at, rows: rows, width: width, was: was) ?? false) {
      _markChanged();
    }
  }

  @override
  Iterable<(int, List<Object>)> selectedCells(MzTableDelegate? rows) =>
      _keys.currentState?.selectedCells(rows) ?? const [];

  void _inDraftBuild(MzEditDraft? d, VoidCallback fn) =>
      d == null ? fn() : d.whileBuilding(fn);

  // The draft's one owner: the edit's draft goes whenever the cursor is
  // not active, whoever made it so (the user's Enter or Escape,
  // `MzTableController.endEdit`, the app's code, [_screenStateFollows]),
  // as an `EditableText` drops its composing text when it loses the
  // focus. Runs as the cursor changes and as the table takes a
  // controller.
  void _draftFollows() {
    if (!(controller.cursor.value?.active ?? false)) {
      controller.existingDraft?.clear();
    }
  }

  // The row that edits holds other values: rows merge by these
  // (`MzColumn.spanRows`), as they do by those the app stages.
  void _heldChanged() {
    final inBuild = controller.existingDraft?.inBuild ?? false;
    if (columnPlan.spansRows && !inBuild) setState(() {});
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
        ctrl.draft
          ..addListener(editMoved)
          ..reported.addListener(_heldChanged);
      } else {
        ctrl.cursor.removeListener(editMoved);
        ctrl.existingDraft
          ?..removeListener(editMoved)
          ..reported.removeListener(_heldChanged);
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

  // Takes the app's controller, else an [MzDefaultTableController]'s
  // (own too, rule A2), else its own: attaches to a new one and makes or
  // drops its own.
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

  // The app handed another focus node (or none): the table follows the
  // new one, and makes its own when the app gives none, as `TextField`.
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
    _sectionDecorationMemo = null;
    _sectionSpacingMemo = null;
    _setDelegateListening(widget.delegate, add: false);
    PaintingBinding.instance.systemFonts.removeListener(_clearText);
    _escape.stop();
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

  // The system's fonts changed: the laid-out texts are stale (the rows
  // lay out again on their own, `RelayoutWhenSystemFontsChangeMixin`). Also
  // invalidate cached `fit` width samples so auto-fit columns resize cleanly.
  void _clearText() {
    textCache.clear();
    if (invalidateFitWidths() && mounted) {
      setState(resolveColumnPlan);
    }
  }

  void _setDelegateListening(MzTableDelegate delegate, {required bool add}) {
    if (delegate case final Listenable l) {
      add ? l.addListener(_rowsChanged) : l.removeListener(_rowsChanged);
    }
  }

  // A `Listenable` delegate notified: its rows changed, as a
  // `ListenableBuilder` rebuilds (the rows stamp's one other input,
  // `mzTableRowsChanged`).
  void _rowsChanged() => setState(() {
    generation++;
    _rowOf = null;
    if (widget.delegate.rowCount == 0 && _rowCount > 0) textCache.clear();
    textCache.treeGuides?.invalidate();
    resolveColumnPlan();
    _inDraftBuild(
      _controller?.existingDraft,
      () => _screenStateFollows(rows: true),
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

  // ---- Pointer input (MzRowGestureBuilder) -------------------------------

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
    editing: widget.editing,
    draft: controller.existingDraft,
    expandedDetails: widget.rowDetails?.expanded,
  );

  // ---- The list's slots ----------------------------------------------------

  // ---- Column resizing and moves -----------------------------------------

  @override
  MzSliverState? get rowList => _sliverKey.currentState;

  @override
  bool rowEnabledAt(int index) =>
      MzRowSelectionInput.enabledAt(widget.delegate, widget.style, index);

  @override
  MzCellCursor get rowCursor => controller.cursor;

  @override
  FocusNode get rowFocusNode => focusNode;

  @override
  double? get columnsWidth =>
      switch ((tableNodeKey.currentContext as Element?)?.renderObject) {
        RenderMzTableNode(attached: true, :final columnsWidth) => columnsWidth,
        _ => null,
      };

  bool get _keysBusy =>
      (keys.currentState?.menuHoldsFocus ?? false) ||
      (_controller?.cursor.value?.active ?? false);

  @override
  bool get rowKeysBusy => _keysBusy;

  // Whether Alt+Left and Alt+Right resize a column of a table without
  // navigation, which then takes the keyboard for them alone.
  bool get _resizesByKey =>
      widget.navigation == null &&
      columnPlan.leaves.any(widget.columnResizing?.resizes ?? (_) => false);

  Object? _resizeColumn;

  @override
  void selectResizeColumn(Object columnId) => _resizeColumn = columnId;

  @override
  Object? get cursorColumn {
    if (_keysBusy) return null;
    if (_controller?.cursor.value?.column case final id?) return id;
    if (!_resizesByKey) return null;
    // The column whose header was pressed, wherever it is now, or the first
    // that resizes while that one does not.
    final resizes = widget.columnResizing!.resizes;
    final pressed = columnPlan.leavesById[_resizeColumn];
    return pressed != null && resizes(pressed)
        ? _resizeColumn
        : columnPlan.leaves.firstWhere(resizes).id;
  }

  int _columnActionsMask = 0;
  Map<Type, Action<Intent>> _columnActionsMap = const {};

  // The column/row keys' actions, populated only for active features so
  // unused resize/reorder sessions tree-shake out of bare bundles.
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

  // On the web, the browser's own menu stays off while the pointer is inside
  // a mounted table that answers a secondary tap or has a context or column
  // menu, leaving right-click enabled everywhere else on the page.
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
      if (_browserMenuOffCount++ == 0) {
        unawaited(BrowserContextMenu.disableContextMenu());
      }
    } else if (--_browserMenuOffCount == 0) {
      unawaited(BrowserContextMenu.enableContextMenu());
    }
  }

  /// Returns whether the table holds the keyboard with no cell or row focused
  /// yet (Tab came in): its own node is the focused one, and its outline shows
  /// ([_focusOutline]).
  @override
  bool tableFocused() =>
      focusNode.hasPrimaryFocus && _controller?.cursor.value == null;

  // While the table holds the keyboard with no cell focused yet (Tab came
  // in), its outline over the rows in view shows where the keyboard is,
  // until the first key places the cursor (WCAG 2.4.7), as the 1.x table's.
  Widget? _focusOutline(BorderSide? ring) {
    if ((widget.navigation == null && !_resizesByKey) || ring == null) {
      return null;
    }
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

  // Enter or Space on a strip's header: whether column [id] is a strip,
  // opening it when [run] (as a tap on it does).
  bool _stripKey(Object id, {required bool run}) =>
      isStrip(id) && (!run || openStrip(id));

  // The [MzSliverTable.emptyBuilder] view after the header, as the
  // table's one row (a row node of one cell), with the footer slot's
  // rows under it, filling the rest of the viewport as a
  // [SliverFillRemaining] ([MzSliverTable.emptyHasScrollBody]), or not
  // ([MzSliverTable.emptyFillsViewport]).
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
        Widget body(Widget footer) => Column(
          mainAxisSize: bounded ? .max : .min,
          crossAxisAlignment: .stretch,
          children: [
            if (bounded) Expanded(child: view) else view,
            footer,
          ],
        );
        // SliverFillRemaining(hasScrollBody: true) forces exact remaining
        // height onto its child: when the viewport is shorter than the
        // trailing footer/scrollbar slot, clip the footer cleanly instead
        // of letting Column overflow.
        if (!bounded || !widget.emptyHasScrollBody) return body(footer);
        return LayoutBuilder(
          builder: (_, box) => body(
            ClipRect(
              child: _MzBoundedSlot(maxHeight: box.maxHeight, child: footer),
            ),
          ),
        );
      },
    );
    return SliverLayoutBuilder(
      builder: (context, constraints) =>
          widget.emptyFillsViewport &&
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
  /// [MzColumn.headerExtent] too), the filter row with [filterRow], and the
  /// first [leadingRows] rows.
  ///
  /// Without the filter row it is where the strips' labels, the collapsed body
  /// and the resize handles find the header's bottom; without the leading rows,
  /// where the first row starts under the header.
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

  (MzGroupDecorationBuilder, TextDirection, MzSectionDecoration)?
  _sectionDecorationMemo;
  (MzGroupSpacingBuilder, MzSectionSpacing)? _sectionSpacingMemo;

  MzSectionDecoration? _sectionDecorationFor(TextDirection textDirection) {
    final d = widget.grouping?.decoration;
    if (d == null) return _sectionDecorationMemo = null;
    if (_sectionDecorationMemo case (final prev, final dir, final built)
        when prev == d && dir == textDirection) {
      return built;
    }
    final built = MzSectionDecoration.builder(
      (s) => groupSectionOf(s, d, textDirection),
    );
    _sectionDecorationMemo = (d, textDirection, built);
    return built;
  }

  MzSectionSpacing? _sectionSpacingFor() {
    final sp = widget.grouping?.spacing;
    if (sp == null) return _sectionSpacingMemo = null;
    if (_sectionSpacingMemo case (final prev, final built) when prev == sp) {
      return built;
    }
    final built = MzSectionSpacing.builder((s) {
      final g = groupOfSlot(s.headerIndex);
      return g == null ? null : sp(g);
    });
    _sectionSpacingMemo = (sp, built);
    return built;
  }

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
      sectionDecoration: _sectionDecorationFor(textDirection),
      sectionSpacing: _sectionSpacingFor(),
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
          progressiveJumps: pacing?.progressiveJumps ?? true,
          mountBudgetIncludesLayout: pacing?.mountBudgetIncludesLayout ?? true,
          placeholderBuilder: pacing?.placeholderBuilder,
          skeleton: pacing?.skeleton,
          firstLayoutFrames:
              pacing?.firstLayoutFrames ?? MzSliverTable.mountFrames,
        ),
      },
      // The rows' nodes are the table's children (MzTableNode).
      addSemanticIndexes: false,
      // Prevent any ancestor MzSliverSemantics from injecting a node between
      // RenderMzTableNode (role: table) and its RenderMzTableRow children.
      semantics: MzSliverSemanticsResolver.disabled,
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
    assert(
      widget.selection?.cells == null || !widget.selection!.cells!.selectsRows,
      'MzTableSelection.rows.cells must be a cell or column selection, '
      'not another row selection.',
    );
    final words = MzTableLocalizations.of(context);
    // The table's and its rows' position words: the strings', with the
    // header's set ones (`MzTableHeader.semanticsLabels`).
    final rowWords = words.semanticsLabels
        .merge(widget.semanticsLabels)
        .merge(widget.header?.semanticsLabels);
    // The table takes keys (and its keys' widget is there) only with a
    // setting that needs them, as before the overlay holds their box.
    final hasKeys =
        hasMarks ||
        widget.contextMenuBuilder != null ||
        widget.columnMenu != null ||
        widget.editing != null ||
        widget.columnResizing != null ||
        showsFilterRow;
    final rowStamp = generation;
    final parentSemantics = MzTableSemantics.maybeOf(context);
    final effectiveSemantics = MzTableSemanticsResolver.merge(
      parentSemantics,
      widget.semantics,
    );
    final effectiveScopeId =
        widget.semanticsId ?? MzTableSemantics.scopeIdOf(context);
    final activeSemantics =
        effectiveSemantics == null || effectiveSemantics.isDisabled
        ? null
        : effectiveSemantics;
    ({Object? groupKey, int depth}) Function(int index)? rowSemanticsMeta;
    if (activeSemantics != null &&
        (widget.grouping != null || widget.tree != null)) {
      final MzSliverTable(:delegate, :grouping, :tree) = widget;
      rowSemanticsMeta = (index) {
        // Rows laid out before the data got shorter ask once more.
        if (index >= delegate.rowCount) return (groupKey: null, depth: 0);
        final groupRow = grouping == null ? null : delegate.groupRowOf(index);
        return (
          groupKey: groupRow == null ? null : delegate.groupAt(groupRow)?.key,
          depth: tree == null ? 0 : (delegate.treeAt(index)?.depth ?? 0),
        );
      };
    }
    Widget overlay(BuildContext context, Widget? keys) => tableNode(
      context,
      keys,
      sliver,
      rowWords: rowWords,
      leadRows: slotShape.lead,
      rowSpanStamp: rowStamp,
      semantics: activeSemantics,
      semanticsId: effectiveScopeId,
      rowSemanticsMeta: rowSemanticsMeta,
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
                onTip: (next) => gestures.tell(tip, next),
                clipboard: widget.clipboard,
                editing: widget.editing,
                filterRow: showsFilterRow,
                filterBoxOf: showsFilterRow ? filterBoxOf : null,
                contextMenuBuilder: widget.contextMenuBuilder,
                contextMenuAnimationStyle: widget.contextMenuAnimationStyle,
                columnMenu: cm,
                columnResizing: _resizesByKey,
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
    final hasGuideGlow =
        _guideGlow != null &&
        treeGuides?.highlight != null &&
        treeGuides!.highlight!.duration > Duration.zero;
    syncCellSaving();
    final Widget scopedTable = MzTableTheme(
      data: scopedTheme,
      child: MzTableLocalizations.scope(
        context,
        child: MzTableScope(
          treeGuides: treeGuides,
          treeGuideHover: _guideHover,
          treeGuideGlow: hasGuideGlow ? _guideGlow : null,
          activeGuideSpan: activeGuideSpan,
          onConditionalGuideGlow: hasGuideGlow
              ? _onConditionalGuideGlowSeen
              : null,
          isSuppressingGuideGlowTick: hasGuideGlow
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
                  stamp: rowStamp,
                  style: widget.style,
                  theme: theme,
                  child: actionsChild,
                ),
        ),
      ),
    );
    // Keep MzTableSemantics fixed in the widget tree so toggling widget-level
    // semantics never remounts rows, and routes opened from inside the table
    // automatically capture the effective merged resolver and scopeId.
    return effectiveSemantics != null || effectiveScopeId != null
        ? MzTableSemantics(
            resolver: effectiveSemantics ?? MzTableSemanticsResolver.disabled,
            scopeId: effectiveScopeId,
            child: scopedTable,
          )
        : MzTableSemantics.empty(child: scopedTable);
  }
}

/// Returns the current delegate row index holding the cursor in the enclosing
/// table for [context], or `null` outside a table, without a cursor, or if the
/// targeted row is no longer present.
///
/// Resolves keyed rows against the latest delegate state (honoring
/// [MzTableNavigation.handsFocusOn] when the original row was removed) instead
/// of returning the stale stored [MzCellPosition.row]. Does not register an
/// inherited dependency. Exported by `package:mz_table/extension.dart`.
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

/// Memory and frame-budget tuning parameters for an [MzTable] or
/// [MzSliverTable].
///
/// Controls how far beyond the visible horizontal viewport rows keep cells laid
/// out and widget cells mounted ([columnCacheExtent]), and optionally paces
/// row mounting across frames during large jumps ([pacing]).
///
/// ```dart
/// const MzTablePerformance(
///   columnCacheExtent: 300,
///   pacing: MzMountPacing(mountBudgetIncludesLayout: true),
/// )
/// ```
///
/// See also:
///
///  * [MzSliverTable.performance] and [MzTable.performance], where this
///    configuration is attached.
///  * [MzSliverTable.mountOverFrames], which spreads initial first-viewport
///    row mounting across frames.
@immutable
class MzTablePerformance with Diagnosticable {
  /// Creates an [MzTablePerformance] configuration.
  ///
  /// [columnCacheExtent] defaults to [defaultColumnCacheExtent] (`200`) and
  /// must be non-negative.
  const MzTablePerformance({
    this.columnCacheExtent = defaultColumnCacheExtent,
    this.pacing,
  }) : textCacheSize = defaultTextCacheSize,
       assert(columnCacheExtent >= 0, 'columnCacheExtent must be >= 0');

  /// Creates an [MzTablePerformance] with an explicit [textCacheSize] for
  /// internal tests and benchmarks.
  @internal
  const MzTablePerformance.engine({
    this.columnCacheExtent = defaultColumnCacheExtent,
    this.pacing,
    this.textCacheSize = defaultTextCacheSize,
  }) : assert(columnCacheExtent >= 0, 'columnCacheExtent must be >= 0'),
       assert(textCacheSize >= 0, 'textCacheSize must be >= 0');

  /// The default [columnCacheExtent] (`200.0` logical pixels).
  static const double defaultColumnCacheExtent = 200;

  /// The horizontal pixel distance beyond the visible scrolling column edges
  /// within which cells remain laid out and widget cells remain mounted.
  ///
  /// Defaults to [defaultColumnCacheExtent] (`200.0`) and must be non-negative.
  /// Widget cells mount as their column enters this extent and unmount after
  /// leaving it.
  final double columnCacheExtent;

  /// Optional [MzMountPacing] controlling how newly scrolled rows mount across
  /// frames during large jumps such as scrollbar drags or distant reveals.
  ///
  /// Defaults to `null`, mounting every newly visible row within the same
  /// frame. For table rows, `MzMountPacing(mountBudgetIncludesLayout: true)`
  /// accounts for layout-time text shaping.
  final MzMountPacing? pacing;

  /// The default [textCacheSize] (`4096`).
  @internal
  static const int defaultTextCacheSize = 4096;

  /// The capacity passed to the table's internal [MzTextCache].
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

// Lays out its child at its natural height and caps its own size to
// [maxHeight], so a pinned footer/scrollbar slot inside a short
// `SliverFillRemaining(hasScrollBody: true)` clips instead of overflowing
// while keeping the footer's semantics directly under the table.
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
