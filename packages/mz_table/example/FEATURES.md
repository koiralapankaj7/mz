# mz_table feature inventory

Every public name of `package:mz_table` (`mz_table.dart`, `material.dart`,
`extension.dart`), by source folder, with the gallery pages whose code uses it
(`lib/pages/<folder>/<file>`, or `shell/<file>` for the shell around every
page, such as the app's theme). A name no page names is unticked: many of
those are value types and callbacks reached through another name
(`MzFixedColumnWidth` through `MzColumnWidth.fixed`), the rest are what the
gallery does not show yet.

The list below is generated from the barrels by
`test/features_inventory_test.dart`, which fails when they part; run
`UPDATE_FEATURES=1 flutter test test/features_inventory_test.dart` after an
API change.

Run the gallery: `cd packages/mz_table/example && flutter run -d chrome`.
Global toggles (app bar, every page): light / dark theme, LTR / RTL, text
scale, look (Material or Cupertino tokens), density (`MzTableTokens`),
sample row count.

## Known library issues found while building the gallery

- Tree and detail-row expand markers in data rows are painted glyphs, so
  they use `MzTableIcons.expand` / `collapse` but not `MzTableIcons.builder`
  (group rows use the builder).

<!-- generated inventory: do not edit below -->

## package:mz_table/mz_table.dart

### cells

- [x] `MzCellBar`: cells/highlight_rules_page
- [x] `MzCellIcon`: cells/highlight_rules_page
- [x] `MzCellMarks`: editing/undo_redo_page
- [x] `MzCellPaints`: basics/painted_cells_page, basics/tooltips_page, cells/cell_notes_page (+2)
- [ ] `MzCellSemantics`: no page
- [x] `MzCellStyle`: basics/painted_cells_page, cells/cell_notes_page, cells/conditional_formatting_page (+24)
- [ ] `MzCellStyleBuilder`: no page
- [ ] `MzCellTooltipBuilder`: no page
- [x] `MzCellTooltipDetails`: basics/tooltips_page
- [x] `MzCellTooltips`: basics/painted_cells_page, basics/playground_page, basics/tooltips_page (+4)
- [x] `MzMergedCells`: basics/playground_page, rows/custom_rows_page, spans/column_spans_page
- [x] `MzRowSpanAlignment`: basics/playground_page, spans/row_spans_page
- [x] `MzTableVicinity`: basics/painted_cells_page, editing/editing_widgets, editing/editors_page (+3)
- [ ] `MzTextMark`: no page

### clipboard

- [x] `MzCellClear`: clipboard/clipboard_page
- [x] `MzCellCut`: clipboard/clipboard_page
- [x] `MzCellPaste`: clipboard/clipboard_page, editing/immutable_items_page
- [ ] `MzCopiedCell`: no page
- [x] `MzTableClipboard`: basics/playground_page, clipboard/clipboard_page, editing/immutable_items_page (+4)
- [ ] `mzFillRange`: no page
- [ ] `mzParseTsv`: no page
- [ ] `mzToTsv`: no page

### columns

- [x] `MzAggregate`: grouping/budget_statement_page, grouping/grouping_page, rows/group_drag_page (+4)
- [ ] `MzAggregateKind`: no page
- [x] `MzCellEditorBuilder`: clipboard/clipboard_page
- [ ] `MzCellMeasure`: no page
- [ ] `MzCellMeasureCallback`: no page
- [x] `MzCellPaintCallback`: basics/painted_cells_page
- [x] `MzColumn`: basics/painted_cells_page, basics/playground_page, basics/tooltips_page (+51)
- [x] `MzColumnAction`: columns/column_reorder_page, columns/column_widths_page, columns/section_columns_page (+8)
- [x] `MzColumnCellBuilder`: showcase/advanced_log_page, showcase/checklists_page, showcase/meeting_agenda_page (+2)
- [ ] `MzColumnDragDetails`: no page
- [x] `MzColumnGroup`: basics/playground_page, columns/column_groups_page, columns/column_reorder_page (+5)
- [x] `MzColumnGroupShow`: basics/playground_page, columns/column_groups_page, grouping/budget_statement_page
- [x] `MzColumnHiding`: basics/quick_start_page, filtering/quick_filter_page, menus/column_menu_page (+1)
- [ ] `MzColumnHidingChange`: no page
- [x] `MzColumnMenu`: basics/playground_page, basics/quick_start_page, clipboard/export_page (+16)
- [x] `MzColumnMenuAction`: menus/column_menu_page, showcase/advanced_log_page, theming/demo_slots
- [ ] `MzColumnMenuBuilder`: no page
- [x] `MzColumnMenuDetails`: theming/demo_slots
- [x] `MzColumnMenuItem`: menus/column_menu_page, showcase/advanced_log_page
- [x] `MzColumnMenuRequest`: menus/column_menu_page, showcase/advanced_log_page
- [ ] `MzColumnMenuWidgetBuilder`: no page
- [x] `MzColumnMinimizeChange`: columns/section_columns_page
- [x] `MzColumnNode`: basics/gestures_page, basics/painted_cells_page, basics/playground_page (+85)
- [x] `MzColumnPanel`: basics/playground_page, menus/column_panel_page, theming/slots_page
- [ ] `MzColumnPanelBuilder`: no page
- [x] `MzColumnPanelDetails`: theming/demo_slots
- [x] `MzColumnPlan`: columns/column_groups_page, columns/column_widths_page, composition/linked_tables_page (+3)
- [x] `MzColumnReorderBehavior`: columns/column_reorder_page
- [x] `MzColumnReorderEnd`: columns/column_reorder_page
- [x] `MzColumnReorderEvent`: columns/column_reorder_page
- [ ] `MzColumnReorderStart`: no page
- [ ] `MzColumnReorderUpdate`: no page
- [x] `MzColumnReordering`: basics/playground_page, basics/quick_start_page, columns/column_reorder_page (+1)
- [x] `MzColumnResizeEnd`: columns/column_widths_page, menus/column_menu_page, showcase/showcase_widgets
- [x] `MzColumnResizeEvent`: columns/column_widths_page, shell/gallery_settings, theming/table_theme_spec
- [ ] `MzColumnResizeReason`: no page
- [ ] `MzColumnResizeStart`: no page
- [x] `MzColumnResizeThemeData`: columns/column_widths_page, theming/table_theme_spec
- [ ] `MzColumnResizeUpdate`: no page
- [x] `MzColumnResizing`: basics/playground_page, basics/quick_start_page, columns/column_widths_page (+9)
- [ ] `MzColumnSolution`: no page
- [x] `MzColumnStyle`: basics/row_states_page, grouping/budget_statement_page
- [ ] `MzColumnStyleBuilder`: no page
- [x] `MzColumnType`: basics/painted_cells_page, basics/playground_page, cells/conditional_formatting_page (+10)
- [x] `MzColumnVisibilityChange`: showcase/advanced_log_page
- [x] `MzColumnWidth`: basics/tooltips_page, columns/column_widths_page, editing/fill_series_page (+17)
- [ ] `MzFitColumnWidth`: no page
- [ ] `MzFitWidthOf`: no page
- [ ] `MzFixedColumnWidth`: no page
- [ ] `MzFlexColumnWidth`: no page
- [ ] `MzFractionColumnWidth`: no page
- [x] `MzResizableColumnWidth`: columns/section_columns_page
- [x] `MzResizeBehavior`: basics/playground_page, columns/column_widths_page, columns/section_columns_page (+2)
- [x] `MzResizeVicinity`: columns/column_widths_page, theming/table_theme_page, theming/table_theme_spec
- [ ] `MzRowSpanPredicate`: no page
- [ ] `MzShowSideSheet`: no page
- [x] `MzSideSheetDetails`: theming/demo_slots
- [ ] `MzSpanColumnWidth`: no page
- [x] `showMzColumnPanel`: basics/playground_page, menus/column_panel_page, theming/slots_page

### context_menu

- [x] `MzTableContextMenu`: menus/context_menu_page
- [ ] `MzTableContextMenuBuilder`: no page
- [x] `MzTableContextMenuDetails`: i18n/localization_page, menus/context_menu_page, pinning/pinned_rows_page (+2)

### editing

- [x] `MzCellCheckboxEditor`: showcase/advanced_log_page
- [x] `MzCellChoiceEditor`: showcase/advanced_log_page
- [x] `MzCellDateEditor`: showcase/advanced_log_page
- [x] `MzCellEditEnd`: editing/edit_modes_page, editing/editors_page, editing/immutable_items_page
- [x] `MzCellEditEndReason`: editing/edit_modes_page, editing/editing_widgets
- [x] `MzCellEditEvent`: editing/edit_modes_page, editing/immutable_items_page
- [x] `MzCellEditStart`: editing/edit_modes_page
- [ ] `MzCellEditUpdate`: no page
- [x] `MzCellEditorController`: editing/editors_page
- [x] `MzCellEditorHost`: editing/editors_page
- [ ] `MzCellEditorHostBuilder`: no page
- [x] `MzCellEditorKind`: editing/editor_styles_page, showcase/advanced_log_page
- [x] `MzCellEditorStyle`: editing/editor_styles_page, showcase/advanced_log_page
- [x] `MzCellEditorThemeData`: editing/editor_styles_page, showcase/advanced_log_page
- [x] `MzCellFill`: basics/playground_page, editing/fill_series_page
- [ ] `MzCellSavingPainter`: no page
- [x] `MzCellSavingStyle`: editing/editors_page
- [x] `MzCellTextEditor`: editing/editors_page, editing/fill_series_page, editing/immutable_items_page (+1)
- [ ] `MzCellValidator`: no page
- [x] `MzDeferredEditor`: cells/deferred_editor_page
- [ ] `MzDeferredEditorBuilder`: no page
- [x] `MzEditDraft`: editing/editing_widgets, editing/editors_page, editing/fill_series_page (+2)
- [x] `MzEditMode`: basics/playground_page, editing/edit_modes_page, editing/editing_widgets (+3)
- [ ] `MzEditRedo`: no page
- [x] `MzEditTrigger`: editing/editors_page
- [ ] `MzEditUndo`: no page
- [x] `MzEnterMove`: editing/editors_page
- [x] `MzRowEditEnd`: editing/edit_modes_page
- [x] `MzRowEditors`: basics/playground_page, editing/edit_modes_page, editing/editor_styles_page (+1)
- [ ] `MzRowValidator`: no page
- [x] `MzTableEditing`: clipboard/clipboard_page, editing/undo_redo_page
- [x] `MzValidation`: basics/playground_page, clipboard/clipboard_page, editing/validation_page
- [x] `MzValidationSeverity`: editing/validation_page

### filtering

- [x] `MzColumnFilterDetails`: theming/demo_slots
- [x] `MzColumnFilterField`: theming/demo_slots
- [ ] `MzColumnFilterFieldBuilder`: no page
- [x] `MzColumnFilterInput`: columns/header_hooks_page, filtering/filter_row_page, filtering/filter_text (+8)
- [x] `MzFilterChange`: columns/header_hooks_page, filtering/value_filter_page, i18n/accessibility_page (+5)
- [x] `MzFilterInputKind`: basics/playground_page, filtering/filter_row_page, showcase/advanced_log_page (+1)
- [x] `MzTableFiltering`: filtering/filter_row_page, menus/column_menu_page, theming/slots_page
- [x] `MzValueChecklist`: basics/playground_page, filtering/value_filter_page
- [ ] `MzValueChecklistEntry`: no page

### footer

- [ ] `MzFooterCellBuilder`: no page
- [x] `MzRangeAggregate`: basics/playground_page, i18n/table_translations, selection/range_selection_page
- [x] `MzRangeAggregates`: selection/range_selection_page
- [x] `MzStatusItem`: basics/playground_page, selection/range_selection_page
- [x] `MzTableFooter`: basics/playground_page, basics/quick_start_page, composition/frame_page (+7)
- [x] `MzTableStatusBar`: basics/playground_page, i18n/localization_page, selection/range_selection_page (+1)

### grouping

- [x] `MzExpansionChange`: basics/playground_page, tree/detail_rows_page, tree/tree_rows_page
- [ ] `MzGroupChip`: no page
- [ ] `MzGroupChipBuilder`: no page
- [x] `MzGroupChipDetails`: theming/demo_slots
- [x] `MzGroupDecoration`: rows/custom_rows_page, rows/group_drag_page, rows/group_rows_page (+2)
- [ ] `MzGroupDecorationBuilder`: no page
- [x] `MzGroupSpacingBuilder`: rows/custom_rows_page
- [x] `MzGroupingChange`: menus/column_menu_page
- [x] `MzTableGroup`: composition/frame_page, rows/custom_rows_page, rows/group_drag_page (+5)
- [ ] `MzTableGroupFooterBuilder`: no page
- [x] `MzTableGroupPanel`: basics/playground_page, grouping/group_panel_page, i18n/localization_page (+1)
- [ ] `MzTableGroupRowBuilder`: no page
- [x] `MzTableGrouping`: composition/frame_page, grouping/group_panel_page, menus/column_menu_page

### header

- [x] `MzBandLayout`: basics/playground_page
- [x] `MzColumnFoldChange`: columns/column_groups_page, grouping/budget_statement_page, views/saved_views_page
- [ ] `MzHeaderCellBuilder`: no page
- [x] `MzHeaderCellParts`: columns/header_hooks_page, showcase/showcase_widgets
- [ ] `MzHeaderCellState`: no page
- [ ] `MzHeaderGroupCellBuilder`: no page
- [x] `MzHeaderLabelStyle`: columns/header_hooks_page, showcase/showcase_widgets
- [ ] `MzHeaderPartsBuilder`: no page
- [x] `MzSortIconPosition`: columns/header_hooks_page, showcase/showcase_widgets
- [x] `MzTableHeader`: basics/gestures_page, basics/playground_page, basics/quick_start_page (+10)

### localizations

- [x] `DefaultMzTableLocalizations`: i18n/localization_page, i18n/table_translations
- [ ] `MzCellPositionLabel`: no page
- [x] `MzTableLocalizations`: clipboard/export_page, i18n/accessibility_page, i18n/localization_page (+2)
- [x] `MzTableSemanticsLabels`: i18n/accessibility_page, i18n/localization_page

### mz_slivers

- [ ] `MzDismissIntent`: no page
- [x] `MzDragSourceMode`: basics/playground_page, columns/column_reorder_page
- [x] `MzDropIndicator`: showcase/showcase_widgets
- [x] `MzHighlightDropIndicator`: basics/playground_page, columns/column_reorder_page, rows/group_drag_page
- [x] `MzLineDropIndicator`: basics/playground_page, columns/column_reorder_page, rows/group_drag_page
- [ ] `MzMountPacing`: no page
- [ ] `MzPinRelease`: no page
- [x] `MzSectionDropArea`: rows/group_drag_page
- [x] `MzSectionDropIndicator`: rows/group_drag_page
- [x] `MzSectionSpacing`: rows/custom_rows_page
- [ ] `MzSemanticsResolver`: no page
- [ ] `MzSliverPinning`: no page
- [x] `MzTreeGlowDirection`: tree/tree_rows_page
- [x] `MzTreeGlowEffect`: tree/tree_rows_page
- [ ] `MzTreeGlowEffectBuilder`: no page
- [x] `MzTreeGuideDetails`: tree/tree_rows_page
- [ ] `MzTreeGuideGlowPredicate`: no page
- [x] `MzTreeGuideHighlight`: tree/tree_rows_page
- [x] `MzTreeGuideHoverCallback`: tree/tree_rows_page
- [x] `MzTreeGuidePaintOrder`: tree/tree_rows_page
- [x] `MzTreeGuidePainter`: tree/tree_rows_page
- [x] `MzTreeGuideStyle`: tree/tree_rows_page
- [x] `MzTreeGuideTapCallback`: tree/tree_rows_page
- [x] `MzTreeGuides`: tree/tree_rows_page
- [x] `MzTreeItemInfo`: tree/tree_rows_page

### navigation

- [x] `MzActivateIntent`: keyboard/keyboard_page
- [ ] `MzCancelEditIntent`: no page
- [ ] `MzCancelIntent`: no page
- [x] `MzCellActivate`: keyboard/keyboard_page
- [ ] `MzCellCursor`: no page
- [x] `MzCellFocusMode`: keyboard/keyboard_page
- [x] `MzCellPosition`: editing/editor_styles_page, editing/editors_page, keyboard/keyboard_page
- [ ] `MzClearIntent`: no page
- [x] `MzColumnIntent`: basics/gestures_page, selection/cell_column_selection_page
- [x] `MzCommitEditIntent`: editing/editing_widgets
- [ ] `MzContextMenuIntent`: no page
- [x] `MzCopyIntent`: keyboard/keyboard_page
- [x] `MzCursorChange`: tree/tree_rows_page
- [x] `MzCursorPastEnd`: data_loading/load_more_page
- [ ] `MzCutIntent`: no page
- [ ] `MzEditCellIntent`: no page
- [ ] `MzEditChangedIntent`: no page
- [ ] `MzExtendRangeIntent`: no page
- [ ] `MzFillDownIntent`: no page
- [ ] `MzFillRowIntent`: no page
- [ ] `MzLeaveTableIntent`: no page
- [ ] `MzMoveColumnIntent`: no page
- [x] `MzMoveIntent`: keyboard/keyboard_page
- [ ] `MzMoveRowIntent`: no page
- [ ] `MzPasteIntent`: no page
- [ ] `MzRedoIntent`: no page
- [ ] `MzResizeColumnIntent`: no page
- [ ] `MzSelectAllIntent`: no page
- [ ] `MzSelectColumnIntent`: no page
- [ ] `MzTableIntent`: no page
- [x] `MzTableMove`: keyboard/keyboard_page
- [x] `MzTableNavigation`: basics/playground_page, clipboard/clipboard_page, columns/header_hooks_page (+37)
- [ ] `MzToggleGroupIntent`: no page
- [ ] `MzToggleRowIntent`: no page
- [ ] `MzUndoIntent`: no page

### pinning

- [x] `MzColumnPin`: basics/playground_page, cells/highlight_rules_page, cells/mz_text_page (+40)
- [x] `MzColumnPinChange`: showcase/advanced_log_page
- [x] `MzPinBudget`: basics/quick_start_page, grouping/budget_statement_page, pinning/pin_budget_page (+5)
- [x] `MzPinExtent`: pinning/pin_budget_page, pinning/scroll_areas_page, pinning/scrollbars_page (+2)
- [x] `MzPinReleaseOrder`: pinning/pin_budget_page
- [ ] `MzPinReleasePicker`: no page
- [x] `MzPinShadow`: grouping/budget_statement_page, pinning/pin_sides_page, pinning/scrollbars_page (+2)
- [ ] `MzPinShadowPainter`: no page
- [ ] `MzPinShadowSide`: no page
- [x] `MzPinShadowVisibility`: grouping/budget_statement_page, pinning/scrollbars_page, showcase/showcase_widgets
- [x] `MzRowPin`: showcase/forecasting_page
- [ ] `MzRowPinBuilder`: no page
- [ ] `MzScrollAreaFit`: no page
- [x] `MzTablePinThemeData`: grouping/budget_statement_page, pinning/pin_sides_page, pinning/scrollbars_page (+2)
- [x] `MzTablePinning`: basics/playground_page, basics/quick_start_page, columns/section_columns_page (+12)

### rows

- [ ] `MzGestureResult`: no page
- [x] `MzRowDecoration`: basics/quick_start_page, basics/row_states_page, columns/header_hooks_page (+16)
- [ ] `MzRowDecorationScope`: no page
- [x] `MzRowDetails`: basics/playground_page, i18n/rtl_page, tree/detail_rows_page
- [ ] `MzRowDetailsBuilder`: no page
- [x] `MzRowDragDetails`: rows/group_drag_page, showcase/meeting_agenda_page
- [x] `MzRowDragHandle`: composition/app_rows_page, rows/row_reorder_page, showcase/meeting_agenda_page (+1)
- [ ] `MzRowGestureCallback`: no page
- [x] `MzRowMove`: rows/group_drag_page, rows/row_reorder_page
- [ ] `MzRowNeighbour`: no page
- [x] `MzRowPickup`: composition/app_rows_page, showcase/meeting_agenda_page, showcase/requisitions_page
- [x] `MzRowReorderEnd`: composition/app_rows_page, rows/group_drag_page, rows/row_reorder_page (+1)
- [x] `MzRowReorderEvent`: composition/app_rows_page, rows/group_drag_page, rows/row_reorder_page (+1)
- [ ] `MzRowReorderStart`: no page
- [ ] `MzRowReorderUpdate`: no page
- [x] `MzRowReordering`: basics/playground_page, composition/app_rows_page, rows/group_drag_page (+3)
- [x] `MzRowStyle`: basics/row_states_page, cells/cell_notes_page, composition/frame_page (+6)
- [x] `MzRowStyleBuilder`: basics/row_states_page, cells/cell_notes_page, touch/swipe_actions_page (+1)
- [x] `MzRowSwiping`: basics/playground_page, theming/slots_page, touch/swipe_actions_page
- [x] `MzRowTapDetails`: basics/gestures_page, pinning/pinned_rows_page
- [ ] `MzScopeBodyOnly`: no page
- [ ] `MzScopeCellRange`: no page
- [ ] `MzScopeFull`: no page
- [x] `MzSwipeAction`: basics/playground_page, theming/slots_page, touch/swipe_actions_page
- [x] `MzSwipeActionThemeData`: touch/swipe_actions_page
- [ ] `MzSwipeActionsBuilder`: no page
- [x] `MzSwipeActionsDetails`: theming/demo_slots, touch/swipe_actions_page
- [ ] `MzSwipeSide`: no page
- [x] `MzTableBuilderDelegate`: data_loading/load_more_page, showcase/documents_page
- [x] `MzTableDelegate`: composition/app_rows_page, data_loading/lazy_data_page, data_loading/load_more_page (+10)
- [x] `MzTableGestures`: basics/gestures_page, basics/row_states_page, cells/cell_notes_page (+6)
- [x] `MzTablePlaceholder`: data_loading/lazy_data_page, selection/select_all_except_page, showcase/documents_page
- [x] `MzTableRow`: composition/app_rows_page, composition/frame_page, composition/linked_tables_page (+6)
- [x] `MzTableRowKind`: composition/app_rows_page, data_loading/lazy_data_page, data_loading/load_more_page (+7)
- [ ] `MzTableRowRunAdder`: no page
- [ ] `MzTableRowRuns`: no page
- [ ] `MzTableSpecialRowBuilder`: no page
- [x] `MzTableTree`: i18n/rtl_page, tree/tree_rows_page
- [x] `MzTreeNode`: tree/tree_rows_page

### scrolling

- [ ] `MzScrollbarBuilder`: no page
- [ ] `MzScrollbarDetails`: no page
- [x] `MzScrollbarPlacement`: basics/playground_page, pinning/scrollbars_page
- [x] `MzScrollbarSpan`: basics/playground_page, pinning/scrollbars_page
- [x] `MzScrollbarStyle`: pinning/scrollbars_page
- [x] `MzTableHorizontalScroll`: composition/linked_tables_page, spans/column_spans_page
- [x] `MzTableScrollbars`: basics/playground_page, basics/quick_start_page, composition/linked_tables_page (+5)

### selection

- [x] `MzCellRange`: basics/playground_page, editing/fill_series_page, selection/cell_column_selection_page (+1)
- [x] `MzCellRangeChange`: selection/cell_column_selection_page
- [ ] `MzCellRangeController`: no page
- [x] `MzCheckboxColumn`: data_loading/pagination_page, editing/edit_modes_page, editing/row_editing_page (+15)
- [x] `MzCheckboxStyle`: selection/row_selection_page, showcase/showcase_widgets
- [x] `MzRowClickSelect`: basics/gestures_page, selection/row_selection_page, spans/row_spans_page
- [x] `MzRowSelectionChange`: showcase/advanced_log_page, showcase/forecasting_page, showcase/requisitions_page
- [x] `MzSelectAllScope`: data_loading/lazy_data_page, data_loading/pagination_page, i18n/localization_page (+1)
- [x] `MzSelectedRows`: basics/gestures_page, composition/frame_page, data_loading/lazy_data_page (+10)
- [x] `MzSelectionMode`: selection/cell_column_selection_page, selection/row_selection_page
- [x] `MzTableSelection`: basics/gestures_page, basics/playground_page, clipboard/clipboard_page (+9)

### sorting

- [x] `MzSortChange`: menus/column_menu_page, sorting/sorting_page
- [x] `MzSortKey`: basics/playground_page, cells/flashing_page, clipboard/export_page (+17)
- [x] `MzSortOrder`: cells/flashing_page, columns/header_hooks_page, data_loading/pagination_page (+6)
- [x] `MzTableSorting`: basics/tooltips_page, columns/header_hooks_page, menus/column_menu_page (+2)

### table

- [ ] `MzDefaultTableController`: no page
- [x] `MzSliverTable`: composition/app_rows_page, composition/frame_page, rows/custom_rows_page (+4)
- [x] `MzTable`: basics/gestures_page, basics/painted_cells_page, basics/playground_page (+83)
- [ ] `MzTableCellEditorTarget`: no page
- [ ] `MzTableCellTarget`: no page
- [ ] `MzTableColumnMenuTarget`: no page
- [ ] `MzTableColumnPanelTarget`: no page
- [ ] `MzTableContextMenuTarget`: no page
- [x] `MzTableController`: composition/linked_tables_page, editing/fill_series_page, grouping/budget_statement_page (+3)
- [ ] `MzTableFilterFieldTarget`: no page
- [ ] `MzTableFilterRowTarget`: no page
- [ ] `MzTableHeaderBandTarget`: no page
- [ ] `MzTableHeaderCellTarget`: no page
- [ ] `MzTableHeaderCheckboxTarget`: no page
- [ ] `MzTableHeaderResizeTarget`: no page
- [ ] `MzTableHeaderRowTarget`: no page
- [ ] `MzTableItemExtentBuilder`: no page
- [ ] `MzTablePagerControl`: no page
- [ ] `MzTablePagerTarget`: no page
- [x] `MzTablePerformance`: basics/painted_cells_page, basics/quick_start_page, performance/stress_page (+1)
- [ ] `MzTableRootTarget`: no page
- [ ] `MzTableRowCheckboxTarget`: no page
- [ ] `MzTableRowDetailsTarget`: no page
- [ ] `MzTableRowDragHandleTarget`: no page
- [ ] `MzTableRowSemanticKind`: no page
- [ ] `MzTableRowTarget`: no page
- [ ] `MzTableSemanticTarget`: no page
- [ ] `MzTableSemantics`: no page
- [ ] `MzTableSemanticsResolver`: no page

### theme

- [x] `MzAnimatedTableTheme`: tree/tree_rows_page
- [ ] `MzCellEditorBoxBuilder`: no page
- [ ] `MzCellEditorBoxDetails`: no page
- [x] `MzCellPaintDetails`: basics/painted_cells_page
- [ ] `MzCellPainter`: no page
- [ ] `MzCheckboxBuilder`: no page
- [ ] `MzChoicePickerBuilder`: no page
- [x] `MzChoicePickerDetails`: theming/demo_slots
- [x] `MzDatePickerDetails`: editing/editor_styles_page, theming/demo_slots
- [ ] `MzFilterBoxBuilder`: no page
- [ ] `MzFilterBoxDetails`: no page
- [ ] `MzShowColumnFilter`: no page
- [ ] `MzShowDatePicker`: no page
- [ ] `MzShowFilterBox`: no page
- [x] `MzTableBorder`: basics/playground_page, pinning/pin_sides_page, pinning/scroll_areas_page (+6)
- [x] `MzTableCellThemeData`: basics/playground_page, basics/row_states_page, cells/cell_notes_page (+9)
- [x] `MzTableColors`: basics/row_states_page, cells/cell_notes_page, cells/conditional_formatting_page (+22)
- [x] `MzTableDensity`: shell/gallery_app, shell/gallery_settings, shell/gallery_shell (+2)
- [x] `MzTableHeaderCellThemeData`: basics/playground_page, columns/header_hooks_page, showcase/showcase_widgets (+3)
- [ ] `MzTableIconBuilder`: no page
- [x] `MzTableIconRole`: theming/theme_tokens_page
- [x] `MzTableIcons`: shell/gallery_app, shell/gallery_settings, theming/theme_tokens_page
- [x] `MzTableMotion`: cells/flashing_page
- [ ] `MzTableRadii`: no page
- [x] `MzTableRowThemeData`: columns/header_hooks_page, grouping/grouping_page, showcase/showcase_widgets (+4)
- [x] `MzTableSlots`: basics/playground_page, editing/editor_styles_page, menus/column_panel_page (+3)
- [x] `MzTableState`: basics/row_states_page, editing/edit_modes_page, editing/undo_redo_page (+2)
- [x] `MzTableStates`: cells/highlight_rules_page
- [x] `MzTableStyle`: basics/painted_cells_page, basics/row_states_page, cells/cell_notes_page (+8)
- [x] `MzTableTheme`: basics/painted_cells_page, basics/playground_page, basics/quick_start_page (+42)
- [x] `MzTableThemeData`: basics/playground_page, basics/quick_start_page, basics/row_states_page (+34)
- [ ] `MzTableThemeDataTween`: no page
- [x] `MzTableToggleThemeData`: showcase/showcase_widgets, theming/dark_mode_page, theming/table_theme_spec
- [x] `MzTableTokens`: basics/playground_page, basics/quick_start_page, basics/row_states_page (+46)
- [x] `MzTableTypography`: shell/gallery_app
- [ ] `MzTooltipBuilder`: no page

## package:mz_table/material.dart

### material

- [ ] `MzCellEditorDecorationBuilder`: no page
- [x] `MzMaterialTableSlots`: editing/editor_styles_page, showcase/advanced_log_page
- [x] `MzMaterialTableTheme`: shell/gallery_app
- [x] `MzTableMaterialContextMenu`: basics/playground_page, i18n/localization_page, menus/context_menu_page (+3)
- [x] `MzTablePager`: data_loading/pagination_page, i18n/accessibility_page, i18n/localization_page (+1)
- [x] `MzTableThemeExtension`: theming/dark_mode_page
- [ ] `mzCellStyleFromInputDecoration`: no page
- [x] `mzTableColorsFromColorScheme`: theming/dark_mode_page
- [x] `mzTableTokensFromMaterial`: shell/gallery_app, showcase/showcase_widgets, theming/dark_mode_page
- [ ] `mzTableTypographyFromTextTheme`: no page

## package:mz_table/extension.dart

### rendering

- [ ] `MzCachedParagraph`: no page
- [ ] `MzTableForeground`: no page
- [ ] `MzTextCache`: no page

### table

- [ ] `mzTableCursorRowOf`: no page
