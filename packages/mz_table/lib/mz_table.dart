/// A data table for Flutter: `MzTable` (it scrolls itself) and
/// `MzSliverTable` (a sliver for your own `CustomScrollView`), one engine
/// in a box and in a sliver.
///
/// The table is stateless about the app's data, as `ListView` is: it
/// reads its rows by index from an `MzTableDelegate`, and the rows, their
/// order, the selection, the edits, the columns and the groups are the
/// app's (or collection_view's). The table reports what people do through
/// callbacks and keeps only screen state (hover, a drag preview, scroll,
/// focus). Each optional feature is one settings object (`sorting:`,
/// `filtering:`, `selection:`, `navigation:`, `editing:`, `grouping:`,
/// ...); null means off and costs nothing.
///
/// Material looks (the row context menu, the pager, the table theme kept
/// in `ThemeData.extensions`) are in `package:mz_table/material.dart`;
/// timelines are in the package mz_timeline. What a package that extends
/// the table builds on (the table's text cache, its foreground) is in
/// `package:mz_table/extension.dart`.
library;

export 'package:mz_slivers/mz_slivers.dart'
    show
        MzDragSourceMode,
        MzDropIndicator,
        MzHighlightDropIndicator,
        MzLineDropIndicator,
        MzMountPacing,
        MzPinRelease,
        MzSectionDropArea,
        MzSectionDropIndicator,
        MzSectionSpacing,
        MzSliverPinning,
        MzTreeGlowDirection,
        MzTreeGlowEffect,
        MzTreeGlowEffectBuilder,
        MzTreeGuideDetails,
        MzTreeGuideGlowPredicate,
        MzTreeGuideHighlight,
        MzTreeGuideHoverCallback,
        MzTreeGuidePaintOrder,
        MzTreeGuidePainter,
        MzTreeGuideStyle,
        MzTreeGuideTapCallback,
        MzTreeGuides,
        MzTreeItemInfo;

export 'src/cells/mz_cell_geometry.dart'
    show MzMergedCells, MzRowSpanAlignment, MzTableVicinity;
export 'src/cells/mz_cell_marks.dart'
    show MzCellBar, MzCellIcon, MzCellMarks, MzTextMark;
export 'src/cells/mz_cell_style.dart'
    show MzCellPaints, MzCellSemantics, MzCellStyle, MzCellStyleBuilder;
export 'src/cells/mz_cell_tooltips.dart'
    show MzCellTooltipBuilder, MzCellTooltipDetails, MzCellTooltips;
export 'src/clipboard/mz_table_clipboard.dart'
    show MzCellClear, MzCellCut, MzCellPaste, MzTableClipboard, mzFillRange;
export 'src/columns/mz_column.dart'
    show
        MzAggregate,
        MzAggregateKind,
        MzCellEditorBuilder,
        MzCellMeasure,
        MzCellMeasureCallback,
        MzCellPaintCallback,
        MzColumn,
        MzColumnAction,
        MzColumnCellBuilder,
        MzColumnGroup,
        MzColumnGroupShow,
        MzColumnNode,
        MzColumnStyle,
        MzColumnStyleBuilder,
        MzRowSpanPredicate;
export 'src/columns/mz_column_hiding.dart'
    show
        MzColumnHiding,
        MzColumnHidingChange,
        MzColumnMinimizeChange,
        MzColumnVisibilityChange;
export 'src/columns/mz_column_menu.dart'
    show
        MzColumnMenu,
        MzColumnMenuAction,
        MzColumnMenuBuilder,
        MzColumnMenuDetails,
        MzColumnMenuItem,
        MzColumnMenuRequest,
        MzColumnMenuWidgetBuilder;
export 'src/columns/mz_column_panel.dart'
    show
        MzColumnPanel,
        MzColumnPanelBuilder,
        MzColumnPanelDetails,
        MzShowSideSheet,
        MzSideSheetDetails,
        showMzColumnPanel;
export 'src/columns/mz_column_plan.dart' show MzColumnPlan, MzFitWidthOf;
export 'src/columns/mz_column_reordering.dart'
    show
        MzColumnDragDetails,
        MzColumnReorderBehavior,
        MzColumnReorderEnd,
        MzColumnReorderEvent,
        MzColumnReorderStart,
        MzColumnReorderUpdate,
        MzColumnReordering;
export 'src/columns/mz_column_resizing.dart'
    show
        MzColumnResizeEnd,
        MzColumnResizeEvent,
        MzColumnResizeReason,
        MzColumnResizeStart,
        MzColumnResizeThemeData,
        MzColumnResizeUpdate,
        MzColumnResizing,
        MzResizeBehavior,
        MzResizeVicinity;
export 'src/columns/mz_column_type.dart' show MzColumnType;
export 'src/columns/mz_column_width.dart'
    show
        MzColumnWidth,
        MzFitColumnWidth,
        MzFixedColumnWidth,
        MzFlexColumnWidth,
        MzFractionColumnWidth,
        MzResizableColumnWidth,
        MzSpanColumnWidth;
export 'src/columns/mz_column_width_solve.dart' show MzColumnSolution;
export 'src/context_menu/mz_table_context_menu.dart'
    show
        MzTableContextMenu,
        MzTableContextMenuBuilder,
        MzTableContextMenuDetails;
export 'src/editing/mz_cell_editor_theme.dart'
    show MzCellEditorStyle, MzCellEditorThemeData;
export 'src/editing/mz_cell_editors.dart'
    show
        MzCellCheckboxEditor,
        MzCellChoiceEditor,
        MzCellDateEditor,
        MzCellEditorController,
        MzCellEditorHost,
        MzCellEditorHostBuilder,
        MzCellEditorKind,
        MzCellTextEditor;
export 'src/editing/mz_deferred_editor.dart'
    show MzDeferredEditor, MzDeferredEditorBuilder;
export 'src/editing/mz_table_editing.dart'
    show
        MzCellEditEnd,
        MzCellEditEndReason,
        MzCellEditEvent,
        MzCellEditStart,
        MzCellEditUpdate,
        MzCellFill,
        MzCellSavingPainter,
        MzCellSavingStyle,
        MzCellValidator,
        MzEditDraft,
        MzEditMode,
        MzEditRedo,
        MzEditTrigger,
        MzEditUndo,
        MzEnterMove,
        MzRowEditEnd,
        MzRowEditors,
        MzRowValidator,
        MzTableEditing,
        MzValidation,
        MzValidationSeverity;
export 'src/filtering/mz_table_filtering.dart'
    show
        MzColumnFilterField,
        MzColumnFilterFieldBuilder,
        MzColumnFilterInput,
        MzFilterChange,
        MzFilterInputKind,
        MzTableFiltering;
export 'src/filtering/mz_value_checklist.dart'
    show MzColumnFilterDetails, MzValueChecklist, MzValueChecklistEntry;
export 'src/footer/mz_table_footer.dart'
    show MzFooterCellBuilder, MzTableFooter;
export 'src/footer/mz_table_status_bar.dart'
    show MzRangeAggregate, MzRangeAggregates, MzStatusItem, MzTableStatusBar;
export 'src/grouping/mz_group_decoration.dart'
    show MzGroupDecoration, MzGroupDecorationBuilder, MzGroupSpacingBuilder;
export 'src/grouping/mz_table_group_panel.dart'
    show MzGroupChip, MzGroupChipBuilder, MzGroupChipDetails, MzTableGroupPanel;
export 'src/grouping/mz_table_grouping.dart'
    show
        MzExpansionChange,
        MzGroupingChange,
        MzTableGroup,
        MzTableGroupFooterBuilder,
        MzTableGroupRowBuilder,
        MzTableGrouping;
export 'src/header/mz_header_cell.dart'
    show
        MzBandLayout,
        MzHeaderCellParts,
        MzHeaderCellState,
        MzHeaderLabelStyle,
        MzHeaderPartsBuilder,
        MzSortIconPosition;
export 'src/header/mz_table_header.dart'
    show
        MzColumnFoldChange,
        MzHeaderCellBuilder,
        MzHeaderGroupCellBuilder,
        MzTableHeader;
export 'src/localizations/mz_table_localizations.dart'
    show
        DefaultMzTableLocalizations,
        MzCellPositionLabel,
        MzTableLocalizations,
        MzTableSemanticsLabels;
export 'src/navigation/mz_cell_cursor.dart'
    show MzCellCursor, MzCellFocusMode, MzCellPosition;
export 'src/navigation/mz_table_intents.dart'
    show
        MzActivateIntent,
        MzCancelEditIntent,
        MzCancelIntent,
        MzClearIntent,
        MzColumnIntent,
        MzCommitEditIntent,
        MzContextMenuIntent,
        MzCopyIntent,
        MzCutIntent,
        MzEditCellIntent,
        MzEditChangedIntent,
        MzExtendRangeIntent,
        MzFillDownIntent,
        MzFillRowIntent,
        MzLeaveTableIntent,
        MzMoveColumnIntent,
        MzMoveIntent,
        MzMoveRowIntent,
        MzPasteIntent,
        MzRedoIntent,
        MzResizeColumnIntent,
        MzSelectAllIntent,
        MzSelectColumnIntent,
        MzTableIntent,
        MzTableMove,
        MzToggleGroupIntent,
        MzToggleRowIntent,
        MzUndoIntent;
export 'src/navigation/mz_table_navigation.dart'
    show MzCellActivate, MzCursorChange, MzCursorPastEnd, MzTableNavigation;
export 'src/pinning/mz_pin_budget.dart'
    show
        MzPinBudget,
        MzPinExtent,
        MzPinReleaseOrder,
        MzPinReleasePicker,
        MzScrollAreaFit;
export 'src/pinning/mz_pin_shadow.dart'
    show MzPinShadow, MzPinShadowSide, MzPinShadowVisibility;
export 'src/pinning/mz_table_pinning.dart'
    show
        MzColumnPin,
        MzColumnPinChange,
        MzRowPin,
        MzRowPinBuilder,
        MzTablePinThemeData,
        MzTablePinning;
export 'src/rows/mz_row_decoration.dart'
    show
        MzRowDecoration,
        MzRowDecorationScope,
        MzScopeBodyOnly,
        MzScopeCellRange,
        MzScopeFull;
export 'src/rows/mz_row_details.dart' show MzRowDetails, MzRowDetailsBuilder;
export 'src/rows/mz_row_gestures.dart' show MzRowTapDetails, MzTableGestures;
export 'src/rows/mz_row_reordering.dart'
    show
        MzRowDragDetails,
        MzRowDragHandle,
        MzRowMove,
        MzRowNeighbour,
        MzRowPickup,
        MzRowReorderEnd,
        MzRowReorderEvent,
        MzRowReorderStart,
        MzRowReorderUpdate,
        MzRowReordering;
export 'src/rows/mz_row_style.dart' show MzRowStyle, MzRowStyleBuilder;
export 'src/rows/mz_row_swiping.dart'
    show
        MzRowSwiping,
        MzSwipeAction,
        MzSwipeActionThemeData,
        MzSwipeActionsBuilder,
        MzSwipeActionsDetails,
        MzSwipeSide;
export 'src/rows/mz_table_app_row.dart' show MzTableRow;
export 'src/rows/mz_table_delegate.dart'
    show
        MzTableBuilderDelegate,
        MzTableDelegate,
        MzTableRowKind,
        MzTableSpecialRowBuilder;
export 'src/rows/mz_table_placeholder.dart' show MzTablePlaceholder;
export 'src/rows/mz_table_tree.dart' show MzTableTree, MzTreeNode;
export 'src/scrolling/mz_table_horizontal_scroll.dart'
    show MzTableHorizontalScroll;
export 'src/scrolling/mz_table_scrollbars.dart'
    show
        MzScrollbarBuilder,
        MzScrollbarDetails,
        MzScrollbarPlacement,
        MzScrollbarSpan,
        MzScrollbarStyle,
        MzTableScrollbars;
export 'src/selection/mz_cell_range.dart'
    show MzCellRange, MzCellRangeChange, MzCellRangeController;
export 'src/selection/mz_checkbox_column.dart'
    show MzCheckboxColumn, MzCheckboxStyle;
export 'src/selection/mz_table_selection.dart'
    show
        MzRowClickSelect,
        MzRowSelectionChange,
        MzSelectAllScope,
        MzSelectedRows,
        MzSelectionMode,
        MzTableSelection;
export 'src/sorting/mz_table_sorting.dart'
    show MzSortChange, MzSortKey, MzSortOrder, MzTableSorting;
export 'src/table/mz_sliver_table.dart'
    show MzSliverTable, MzTableItemExtentBuilder, MzTablePerformance;
export 'src/table/mz_table.dart' show MzTable;
export 'src/table/mz_table_controller.dart'
    show MzDefaultTableController, MzTableController;
export 'src/theme/mz_animated_table_theme.dart'
    show MzAnimatedTableTheme, MzTableThemeDataTween;
export 'src/theme/mz_table_border.dart' show MzTableBorder;
export 'src/theme/mz_table_slots.dart'
    show
        MzCellEditorBoxBuilder,
        MzCellEditorBoxDetails,
        MzCheckboxBuilder,
        MzChoicePickerBuilder,
        MzChoicePickerDetails,
        MzDatePickerDetails,
        MzFilterBoxBuilder,
        MzFilterBoxDetails,
        MzShowColumnFilter,
        MzShowDatePicker,
        MzShowFilterBox,
        MzTableSlots,
        MzTooltipBuilder;
export 'src/theme/mz_table_style.dart'
    show
        MzCellPaintDetails,
        MzCellPainter,
        MzTableState,
        MzTableStates,
        MzTableStyle;
export 'src/theme/mz_table_theme.dart' show MzTableTheme;
export 'src/theme/mz_table_theme_data.dart'
    show
        MzTableCellThemeData,
        MzTableHeaderCellThemeData,
        MzTableRowThemeData,
        MzTableThemeData,
        MzTableToggleThemeData;
export 'src/theme/mz_table_tokens.dart'
    show
        MzTableColors,
        MzTableDensity,
        MzTableIconBuilder,
        MzTableIconRole,
        MzTableIcons,
        MzTableMotion,
        MzTableRadii,
        MzTableTokens,
        MzTableTypography;
