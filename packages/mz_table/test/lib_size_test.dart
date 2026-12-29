// The size gates of lib/src (blueprint §8, "Review gate": the estimate
// plus 15% for each folder group), as a test: a folder group over its
// gate fails, and so does a lib/src folder in no group, and so does all
// of lib (its barrels too) over [_libCap]. The gates count code lines
// ([codeLinesOf]): no blank line, no comment or doc comment and no import
// or export directive (ruling A9-4: a fix wave never pays for code by
// deleting docs, and a split by subject never pays for its imports). A
// group the owner has yet to rule on is listed in [_knownOver] with the
// pending decision; the gate itself is never raised (audit 7 S7-1), and
// the cap only comes down (audit 8 M4: growth moved into the loose groups
// unseen).
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The §8 folder groups and their gates, in code lines: each group's code
/// at int29 (4d2def71f) with the audit-10 fix wave's own changes, no spare
/// (audit 10 L10-4: the spare the gates kept after deletions let growth
/// move between groups unseen). A gate moves with the lines a move takes
/// and comes down with the lines a change deletes.
const _gates = <String, (List<String>, int)>{
  // Down by the glyph atlas's lines; the one screen pointer (A7, fix wave 2)
  // took navigation's key search (mzCursorRowOf, 21 lines) into
  // table/mz_screen_pointer.dart. Fix wave 2 round 2: table, rows, cells
  // and clipboard down to their lines (the row drag holds a pointer), and
  // down by the speed devices that wave deleted (cell reuse, the
  // widget-column hold, read-later rows, the style hash memo), and by the
  // body chunks' lines.
  // +67: MzTableScrollbarHost wiring, _pinnedBottom, _hasColumn, and
  // MzScrollbarHostScope publication. +4: pass editing.pending to geometry.
  // +77: revealHeaderCell, hasActiveDrag/cancelActiveDrag/Escape handler,
  // _keysBusy, _hover cleanup, expandedDetails forwarding, autoHeader inset.
  // +4: unified MzTableTheme scoped token propagation in MzSliverTable.
  // +16: table-scoped pointer tracking for BrowserContextMenu, fillPreview
  // listener, Escape hardware-key focus guard, rowSpanStamp wiring.
  // +19: lazy vertical scroll listener closing open swipe strip.
  // +24: fill-drag cancel on row shrink & web BrowserContextMenu open-menu
  // hold.
  // +5: fill-drag source column disappear cancel & row-count shrink clamp.
  // +130: native tree guide resolution, lazy hover/glow state, precomputed
  // activeGuideSpan, and MzTableScope wiring; +57: interaction sweep restart,
  // cached alwaysGlowWhen & toggleTheme.guideHighlight inheritance.
  // +121: 0.2.1 eager glow controller, offscreen visibility pause, bounded
  // alwaysGlowWhen scan, paint-safe glow tick guard, precomputed hover span.
  // +3: table-owned controller clears open edit when editing disabled or
  // column loses its editor.
  // +21: 0.3.0 MzSliverTable/MzTableScope cell saving ticker wiring &
  // savingScanRange.
  // +10: 0.3.0 dismissTip / onTipPopoverHover delegation & MzTableKeys wiring.
  // +35: QA hardening: MzTableController post-dispose guards, sliver saving
  // visibility pause, programmatic edit tooltip dismissal, mounted guard on
  // deferred tooltip popover hover.
  // +1: API hardening: public MzTableController.isDisposed getter.
  // +1063: root-level zero-overhead inheritable MzTableSemantics,
  // MzTableSemanticsResolver, 18 MzTableSemanticTarget subtypes, and
  // MzTable/MzSliverTable semantics/semanticsId wiring.
  // +23: Flutter 3.47 identifier-only semantics dirty workaround (+11) and
  // web flushSemantics re-entrant _markChanged deferral (+12).
  // -575: unified semantics engine moved to mz_slivers (MzSemanticsResolver,
  // mzMergeSemanticsProperties, mzApplySemanticsProperties,
  // MzLazySemanticsMixin, MzSemanticsAnnotation).
  // +8: Wave H1 declarative MzTableController.columnPlan &
  // MzTableViewClient.activeColumnPlan.
  // +59: QA audit 2026-12-22: reconcileRowDrag (TIN-19), reconcileColumnOrder
  // (TIN-12), dropPendingFilterDrafts (TIN-18), fontsChange fit-width
  // invalidation (OLD-h), keyboard column resizing without navigation (OLD-u).
  // -9: the keys' resize column is an id, no place among the columns.
  // +29: P0/P1 audit: safe _guideGlow stop/reset until dispose, memoized
  // MzSectionDecoration/MzSectionSpacing builders, treeGuides cache invalidation.
  'table': (['table'], 3151),
  // +25: MzTableRowShape long-press pickup excluding detail panels/editors/
  // fill handles & group/footer-aware keyboard row reorder; -1: Dart 3.13
  // private named initializing formals.
  // +5: MzRowDetails Escape DismissIntent & _MzRowSwipe Directionality/null close.
  // +7: clean press-drag cancellation on row unmount/disable.
  // +10: contrast-safe destructive swipe action foreground color.
  // +77: MzTreeNode isLastSibling/ancestorLines, MzTableTree.guides,
  // MzTreeGuideHoverState, and guide hover/cursor routing.
  // +30: 0.2.1 canonical mzResolvedTreeIndent, precomputed hover span, and
  // MzTreeNode connectsToPrevious/connectsToNext thread topology.
  // +4: 0.3.0 interactive tooltip exit grace & timer cleanup in
  // MzRowGestureBuilder.
  // +21: QA hardening: MzRowSwiping disable cleanup & narrow-viewport clamp,
  // overlay scrollbar hit guard on row drag pickup.
  // +14: API hardening: sentinel nullable-clearing copyWith on
  // MzRowDecoration, MzRowStyle, MzSwipeActionThemeData, MzTreeNode.
  // +52: MzTableSemantics wiring for editors, drag handles, details &
  // row depth.
  // +73: QA audit 2026-12-22: unpinned header/footer/pinned-row slot extents
  // (TEN-5/6/7), row-drag cancel callback (TIN-19), row-checkbox clipboard
  // priority (TIN-14), resize-column tap without navigation (OLD-u).
  // +4: needsCellUpdate checks editor toggle on cellBuilder columns.
  'rows': (['rows'], 4787),
  // +51: RTL glyph mirroring, multiline centered sticky band paint, active-edit
  // fill-handle suppression, spanRows autoHeight skip, disabled hitsDataRow,
  // MzTipSlot strip state; -18: Dart 3.13 private named initializing formals;
  // +19: Flutter 3.47 paint-only scroll child semantics transform delta.
  // +516: unified O(visible) row-span overlay (_paintRowSpans), column reorder
  // sourceMode & O(1) drop indicator, fill-handle live dashed preview,
  // directional leadingWhenScrolledPast/trailingWhenScrolledPast clipping,
  // table-scoped MouseTrackerAnnotation pointer presence.
  // +46: pinned row-span clip, highlight slot indicator, newline maxLines:1
  // ellipsis/cut, footer cellStyle & lower-half fill-handle hit-testing.
  // +106: _previewChanged binding, autoHeight pinned-row span clip, active
  // edit span dedup, stuck scrolled-past header/row tints, trailing row border.
  // +5: trailing pinned/footer row-span clip & opaque stuck backdrop cover.
  // +11: leading pinned row detail span clip & stuck pinTheme.fill parity.
  // +89: RenderMzTableNode.bodyViewport, trailing padding clip & pinTheme.fill
  // paint order.
  // +6: rowDx span offset & detach semantics cache clear.
  // +408: zero-widget RenderMzTableRow tree guide painting, O(1) rail
  // hit-testing/tapping, continuous content-space resting gradient, and
  // selective branch-only glow invalidation; +48: mirrored gradient bands,
  // custom gradientRect, lazy bit buffers & alwaysGlowWhen row glow.
  // +209: 0.2.1 dedicated guide Paint, ephemeral shader disposal, cell-local
  // resting gradient cache, disclosure-first hits, depth-0 thread hits,
  // variable-height span bounds, widget-cell toggle z-order, recolor path.
  // +178: 0.3.0 zero-widget cell saving painters (line/shimmer/spinner/dot +
  // custom savingPainter), RTL & reduced-motion fallback, repaint-only diff,
  // and saving semantics hint.
  // +58: 0.3.0 editableCellStyle canvas paint, hover repaint, cursorOver &
  // MzTableNodeBuilder tooltip dismissal hooks.
  // +36: QA hardening: non-uniform borderRadius guard, tooltip bodyViewport
  // clip & deferred popover hover hook, span repaint/rowDx/joinsUp, widget
  // note marker, single-line clip.
  // +26: Wave 3 QA: editor cells skip cellStyle.padding double-deflation &
  // narrow-cell 2.0x text-scale blank-ellipsis fallback.
  // +212: lazy MzTableSemantics overlays on RenderMzTableNode &
  // RenderMzTableRow.
  // +17: editingColumn semantics dirty flag (+1), Flutter 3.47 identifier-only
  // semantics dirty workaround & web SizedSpanRepresentation cell recreate
  // (+16).
  // +6: skip silent empty band-row filler cells above ungrouped columns.
  // -4: reuse MzLazySemanticsMixin.markDirtyIfIdentifierChanged in row
  // semantics.
  // +2: Wave E Defect #1 Flutter 3.47 scroll-semantics child transform
  // invalidation on RenderMzTableNode.
  // -12: Wave F1 wire RenderMzTableNode & MzRowSemantics to
  // MzSemanticsResolver.applyTo zero-allocation fast path.
  // +72: QA audit 2026-12-22: bandTheme/filterRowTheme wiring (TEN-4),
  // WidgetSpan guard & exactWidth alignment (TEN-9/10), narrow-cell leading
  // ellipsis (TEN-11), cached mergesUp starts (TEN-3), header moveActions
  // merge (TIN-21), shared MzTextCache.pinEdges (PERF-7).
  // +12: Round-6 fixes: R6-3 refresh _rowStates/recolor/widget restyle on
  // paint-only theme, row selection, and row focus changes (+9); R6-4 paint
  // validation borders on closed widget cells & repaint on errors changes (+3).
  // +15: Round-7 fixes: R7-4 unify _refreshSignature across _updateCursorMarks,
  // _fSig, and _cursorMarksChanged (-19); R7-5 refresh _rowText/_rowStates/
  // recolor/widget restyle on _hoverChanged with zero relayout when font
  // metrics match (+34).
  // +8: Round-9 blockers: alwaysGlows branch/activeShader guards &
  // disabled-cell cursorOver.
  // +10: Round-11 blockers: _MzGuideTap reject/non-allowed cleanup & button
  // guard; _hoverChanged repaint for MzTableStyle.painter horizontal moves.
  'rendering': (['rendering'], 8146),
  // +104: RTL menu placement, collapsed-group-safe reorder, resolved PinBudget
  // reorder region, Escape cancel, PointerCancel hold guard, live resize width;
  // -7: Dart 3.13 private named initializing formals.
  // +213: MzColumnReordering sourceMode/displaceColumns/dropIndicator/
  // feedbackBuilder/animationStyle + MzColumnDragDetails, nested collapsible
  // group collapse, resize yielding to scrollbar hit regions, directional
  // scrolled-past column hit/clip alignment.
  // +79: column reorder Escape drag cancel & visible group anchor, number
  // format editValue guard, menu localization context & slot gating, chain
  // minimized strip tap restore.
  // +18: dispose/collapse/removal cancellation for active reorder & resize.
  // +15: MzColumnPreview.hasNoLayoutChange / sameLayout cache preservation.
  // +71: QA hardening: reorder mid-drag removal & mutual exclusion, resize
  // rejectGesture reset, chain minimized-strip & settle reconciliation,
  // non-finite guards, menu capability/immutability, textCacheSize==0 discard,
  // mzHeaderMetricsOf collapsed parity.
  // +11: API hardening: sentinel nullable-clearing copyWith on
  // MzColumnResizeThemeData, MzPinShadow, MzTablePinThemeData, MzTablePinning.
  // +24: MzTableSemantics slots for resize handles and column panel.
  // +1: Wave H1 MzColumnPlanning.activeColumnPlan getter.
  // +59: QA audit 2026-12-22: rawEditValue preservation for boolean/choice
  // (TIN-2/3), iterative _sharePinnedFlex (TEN-2), initialScrollOffset fit
  // anchor & fontsChange invalidation (TEN-8/OLD-h), table-scoped
  // MzPinEdgePainter (PERF-7), column-menu close guard.
  // +9: P0/P1 audit: dispose overwritten/cleared shaders in MzPinEdgePainter,
  // zero-alloc columnAt pin lookup, memoized stuckWidths.
  // +3: Blocker #4: MzColumnPlan.hasAnyMinimized for live chain drag previews.
  // +37: Round-9 blocker: MzColumnPanelDetails.visibleCount & filtered.
  // +9: Round-10 blocker: MzColumnPanelDetails.filtered move index remapping.
  'columns + pinning': (['columns', 'pinning'], 8033),
  // +1: header horizontal reveal & commitOpenEdit on header taps; +6: Dart 3.13
  // formatter line wrapping after MzTableTokens rename.
  // +16: elevated rounded MzHeaderDragFeedback styling.
  // +38: header vertical alignment projection, active drag handle cancel,
  // Ctrl/Shift column header multi-selection.
  // +12: QA hardening: MzHeaderDraggable.canStart, split-group headerMove,
  // strip onExit, fold endEdit.
  // +3: API hardening: sentinel nullable-clearing copyWith on
  // MzHeaderLabelStyle, MzHeaderCellParts.
  // -6: the header cell node always says the table's own label beside its
  // sort tap (labeledTapTargetGuideline with resize/reorder on).
  // +8: single full-cell fold toggle button avoiding duplicate label & 24x16
  // tap target failure.
  // +14: QA audit 2026-12-22: header tap focus & resize-column selection
  // (TIN-13/OLD-u), merged header reorder semantics actions (TIN-21).
  // -6: the header row reads no cell of the cursor.
  'header + footer': (['header', 'footer'], 1808),
  // +15: expandedDetails breaking spanRows vertical merges.
  // +4: MzRowSpanAlignment enum; MzCellTooltips instant default waitDuration.
  // +13: break row spans at leading/trailing pinned row boundaries.
  // +124: 0.3.0 MzCellMarks.isSavingAt & zero-cost shared saving ticker
  // controller lifecycle in MzCellMarksFlash (incl. deactivate/activate guard).
  // +316: 0.3.0 interactive MzCellTooltips/MzCellTooltipDetails popover hover
  // bridge + auto saving status & MzCellStyle.inputField factory.
  // +16: 0.3.0 MzCellStyle.inputField underlined/disabled/padding/textStyle.
  // +56: QA hardening: interactive tooltip _popoverHovered/dispose/deferred
  // exit-timer & forTip guards, cell saving rescan/pinned/activate sync,
  // mergesUp spanCols parity.
  // +3: API hardening: sentinel nullable-clearing MzCellStyle.copyWith.
  // +9: QA audit 2026-12-22: per-row starts caching in mergesUp (TEN-3).
  'cells': (['cells'], 1380),
  // +41: _groupMove & leaveDetail merged-cell navigation, focusAfterRows &
  // group pastEnd, pressRow/pressCell row-mode commits, ancestry _cellControls.
  // +10: single-click checkbox toggle in row edit + MzRowEditors.all.
  // +11: 0.3.0 MzEditTrigger routing & tooltip dismissal on edit tap.
  // +4: QA hardening: mzMoveCell disabled-row guard & draftPicked propagation.
  // +1: API hardening: sentinel nullable-clearing MzCellPosition.copyWith.
  // +78: QA audit 2026-12-22: 0-row filter-row ArrowUp reachability (TIN-20),
  // bounded row scan & _target lookup cache (TIN-24), columnResizing keys
  // without navigation (OLD-u).
  // -19: one walk over the rows, without a cap or a remembered answer.
  // -1: a pressed row is found again as all screen state finds its row.
  'navigation': (['navigation'], 2159),
  // +78: merged-cell/pending-aware copy/paste, rangesSelectable Ctrl+A/paste,
  // fill-drag cancel, rows()-mode editing clicks; +2: formatter wrap.
  // +36: live fillPreview ValueNotifier & Escape-cancel drag guard.
  // +84: Ctrl/Shift column range selection, paged loaded-scope select-all
  // intersection, lower-half fill-handle hit-testing.
  // +21: fill-drag silent cancel & loaded-scope disabled/clamped select-all.
  // +16: clampFillDragTo on partial rowCount shrink.
  // +1: 0.3.0 forward consecutiveTapCount to pressCell for MzEditTrigger.
  // +9: QA hardening: overlay scrollbar hit guard on rowPress, clipboard
  // disabled-only guard & merged paste bounds/rawWidth.
  // +3: API hardening: sentinel nullable-clearing MzCheckboxStyle.copyWith.
  // +13: MzTableSemantics slot for MzSelectAllCheckbox.
  // +56: Wave H1 MzCellRangeController.hasSelection & O(columns) cellCount.
  // +291: QA audit 2026-12-22: column/range mutual exclusion & reorder
  // reconciliation (TIN-7/12), multi-range/2D-grid/lazy-100k/targetRows
  // clipboard (TIN-8/9/10/11/14), O(1) sampled selectAllState & Shift-click
  // anchor fallback (TIN-16/17).
  // +18: P1 audit: reusable scratch Paint objects via mzPaintCheckbox.
  'selection + clipboard': (['selection', 'clipboard'], 2895),
  // +165: non-text editor validation error frame & outside-tap/focus-loss
  // commits, row-mode Enter+Tab commit, date sideways nav, disabled-fill guard;
  // +36: detachable _MzTextInputClient proxy & non-GlobalKey _requestKeyboard.
  // +97: non-text editor validation popover stability, row-mode Enter commit
  // on choice/date/checkbox, pointer-router deferred tap-outside commit,
  // MzDeferredEditor unmount callback & Escape exit.
  // +24: deferred MzDeferredEditor dispose callback, checkbox error clear,
  // outside-table tap focus preservation.
  // +187: MzCellChoiceEditor scroll dismiss & _MzErrorFrame viewport clipping.
  // +12: _MzCellTextEditorState deactivate/activate focus guard.
  // +6: Web KeepAliveNotification absorption in MzCellTextEditor.
  // +6: _MzErrorFrameState.didUpdateWidget portal sync on controller swap.
  // +81: 0.3.0 MzCellSavingStyle/MzCellSavingPainter/MzEnterMove, saving
  // propagation in MzRowEdits, and tabToEditable/enterMove keyboard entry.
  // +312: 0.3.0 headless MzCellEditorHost/MzCellEditorController, MzEditTrigger,
  // selectAllOnEdit, and MzEditDraft custom-value tracking.
  // +9: 0.3.0 native TextSelectionGestureDetectorBuilder pointer selection on
  // MzCellTextEditor.
  // +21: QA hardening: MzCellEditorHost custom-value & caret-only filter,
  // text-editor click clears entering, deactivate cleanup, enterMove guard,
  // IME composing replacement & range bounds guard.
  // +131: Wave 3 QA: MzEditorContentPadding yielding vertical padding &
  // vertical centering for tall/CJK text in outlined & plain text editors.
  // +195: QA audit 2026-12-22: unchanged-edit preservation & NaN/Infinity exit
  // (TIN-1/2/3/5), once-per-open focus & latched typed date editor (TIN-4/6),
  // full-row validateRow values (TIN-22), virtualized choice list (TIN-25).
  // -7: a fill lists the rows it reads and writes in one report.
  'editing': (['editing'], 4079),
  // +6: filter-row ArrowDown focusCell reveal & ArrowLeft/Right showOnScreen;
  // +2: formatter wrap.
  // +16: date range filter text formatting & min/max clearing.
  // +603: pure-widgets MzPlainBooleanFilterBox & MzPlainSetFilterBox.
  // +80: popup keyboard traversal/arrows, scroll dismissal & layout clamp.
  // +7: outside pointer-down dismissal for plain filter popups.
  // +35: single-line vertical caret guard in MzTypedFilterBox (RTL safety).
  // +18: QA hardening: filter silent-follow IME sync & NaN-safe set filters.
  // +37: MzTableSemantics slots for filter row & typed filter box fields.
  // +5: QA audit 2026-12-22: drop unapplied debounced filter draft on hide
  // (TIN-18).
  'sorting + filtering': (['sorting', 'filtering'], 1755),
  // +14: MzGroupDecoration.followsPin forwarding to MzSectionDecoration;
  // -26: removed data-layer loadMoreBuilder / MzTableGroup.loadMore;
  // +9: MzGroupDecoration.clipBehavior forwarding; +9: formatter wrap.
  // -2: tighten to exact code-line count.
  // +3: forward groupKey, rowDepth & rowKey for MzTableRowTarget semantics.
  'grouping': (['grouping'], 1025),
  // +59: RTL keyboard menu fallback, live autoHeight header topInset &
  // PinBudget trailing-pin scrollbar gutter detection; +3: formatter wrap;
  // -3: drop obsolete MediaQuery.fromView fallback (View provides MediaQuery).
  // +64: MzTableHorizontalScroll physics-aware wheel signal routing &
  // scrollbar hit-testing hooks (hitsScrollbarAt) for resize handle yield.
  // +210: horizontal scrollbar track-tap paging (body & scroll areas),
  // vInsideBody horizontal-strip clearance & opaque hit absorption,
  // MzTableHorizontalScroll gutterDecoration BoxPainter.
  // +22: stable MzTableHorizontalScroll scrollbar toggle & web menu presence.
  // +28: MzTableScrollbarHost narrow/short constraint overflow guards.
  // +64: CustomMultiChildLayout scrollbar host & cached scroll axisDirection.
  // +158: shrinkWrap edge/outside strip render boxes, safe drag dispose,
  // mounted notificationContext guard.
  // +2: QA hardening: context menu null-transition refcount cleanup.
  // +5: API hardening: sentinel nullable-clearing copyWith on
  // MzTableScrollbars & MzScrollbarStyle.
  // +33: MzTableSemantics propagation & targets for column/context menus.
  // +4: QA audit 2026-12-22: close column menu when columnMenu disables.
  // +12: P0/P1 audit: clear _pinEdges shaders on hide/detach/dispose, cancel
  // in-flight scroll activity in MzEdgeAutoScroller.stopAutoScroll.
  // +5: Blocker #2: MzEdgeAutoScroller.stopAutoScroll cancelAnimation and
  // notificationContext/schedulerPhase guards.
  'context_menu + scrolling': (['context_menu', 'scrolling'], 3291),
  // +42: MzTableState WidgetStatesConstraint operators (&, |, ~) for
  // Flutter 3.41/3.47 cross-SDK compatibility.
  // +12: MzTableSlots.filterInputBuilder slot.
  // +591: moved mz_table_tokens.dart into lib/src/theme/ & added
  // MzTableThemeData.tokens + clean @override on MzTableState/_MzStateOp.
  // +11: MzTableCellThemeData.rowSpanAlignment.
  // +2: Cupertino high-contrast error & warning tokens.
  // +150: MzAnimatedTableTheme, MzTableThemeDataTween, and
  // MzTableToggleThemeData guide + guideHighlight theming & lerp (+15).
  // +98: 0.2.1 pure-widgets MzTableTokens (zero Material/Cupertino imports),
  // null-safe MzTableThemeDataTween, smooth decoration/text lerp, layout-only
  // equalsLayoutForRows + equalsPaintTextForRows.
  // +8: clamp MzTableTokens/Radii/Motion.lerp against negative overshoot.
  // +89: 0.3.0 MzTableCellThemeData saving theme properties (copyWith/merge/
  // lerp/equality/diagnostics) & MzTableLocalizations.savingCell.
  // +40: 0.3.0 MzTableCellThemeData editableCellStyle & editableCellInset.
  // +7: QA hardening: overshoot t clamp in theme/style lerp & MzTableState
  // rowTextStyle layout-equality check.
  // +16: API hardening: sentinel nullable-clearing copyWith across theme,
  // border, token & localization value types.
  'theme + localizations': (['theme', 'localizations'], 3192),
  // +20: Material filterInput slot wiring, RTL hint alignment, active
  // column-panel primary icon highlight, dimmed disabled pager icons.
  // +33: narrow-column clipping on set/boolean filter inputs & vertical
  // centering on inline Material editor boxes; -2: onReorderItem migration.
  // +86: Material scrollbar trackVisibility guard, date range filter text &
  // cancel rollback, empty-search checklist feedback, column panel pin/focus/
  // last-column guards, disabled context menu dimming on macOS/Web.
  // +87: _MzScrollDismissMenuMixin on Material filter set & boolean menus;
  // direction-keyed InputDecorator for RTL hint alignment & layout safety;
  // +8: narrow-phone textScaler clamp on showDateRangePicker.
  // +41: 0.2.1 standard flutter/material.dart token adapters
  // (mzTableTokensFromMaterial / mzTableColorsFromColorScheme /
  // mzTableTypographyFromTextTheme) wired in MzMaterialTableTheme.
  // +75: 0.3.0 mzCellStyleFromInputDecoration adapter.
  // +8: QA hardening: NaN-safe Material set-filter checkboxes & mounted guard.
  // +17: Wave 3 QA: strip vertical contentPadding in centered Material
  // InputDecorator editor boxes so tall/CJK text is never crushed.
  // +87: MzTableSemantics route propagation for filter dialogs & MzTablePager.
  // +98: QA audit 2026-12-22: virtualized Material choicePicker ListView for
  // large option lists (TIN-25).
  'material': (['material'], 2204),
  // Opt-in timeline & Gantt column subsystem (package:mz_table/timeline.dart
  // and package:mz_table/timeline_material.dart), strictly isolated under
  // lib/src/timeline/.
  // +28: QA audit 2026-12-22: negative-bucket sentinel collision fix (TEN-12)
  // and clean deactivate/activate header attachment (TEN-13).
  // -59: the system's text settings moved to rendering/mz_text_cache.
  'timeline': (['timeline'], 9594),
};

/// Groups over their gate today, each with the decision it waits on and
/// the lines it had when listed: it may not grow past them. Delete an
/// entry when its group is back under the gate.
const _knownOver = <String, (String, int)>{};

/// The code lines of all of lib, barrels included: its code at audit 9
/// (767beb15f, 37,354) plus the 7 lines its cap then had spare (56,915 in
/// all lines, lowered from 63,581 when the timeline moved to
/// mz_timeline), lowered by the 24 lines ix3 deleted (withLines, the menu
/// host's abstract resize actions), and to the groups' sum when their
/// gates came down to their sizes (audit 10 L10-4), and by the 6 lines
/// jx5 freed in rendering and rows, and by the 502 lines the glyph
/// atlas and the held strip labels took (final audit 2 fix wave), and by
/// the 97 lines of the speed devices that wave deleted, and by the 474
/// lines of the body chunks, the 16 of the window memo and the 3 the
/// lazy row canvas freed (fix wave 2,
/// by the A/B).
// 2026-12-01: consolidation + QA Rounds 1-13 fixes (112 bugs fixed).
// 2026-12-02: MzSectionInfo call-site updates (+4) + Flutter 3.47
// WidgetStatesConstraint compatibility on MzTableState (+42) + Chrome
// 88-page visual audit bug fixes (+166) + MzGroupDecoration.followsPin (+13)
// + MzRowPin / MzTablePinning.rowPin net of removing loadMore (+32)
// + rounded decoration row/line clipping (+15)
// + MzScrollbarPlacement / verticalSpan / MzTableScrollbarHost (+757)
// + MzTableScrollbars.gutterSpacing / gutterDecoration (+60)
// + column group header width preservation & single-line ellipsis (+25)
// + merged-cell & levels-band resize hit/line skipping (+105)
// + interactive cross-feature QA fixes across resizing, reordering, selection,
//   editing, filtering, tooltips, highlights, and pinned/span fills (+393).
// + extreme interactive QA fixes (RTL mirroring/bands/menus, editing/focus/
//   validation/row-mode commits, keyboard/clipboard/selection, fill-handle/
//   reorder Escape & edge cases, spanRows/autoHeight/details, scrollbars) (+622).
// 2026-12-03: Phase 2 hardening, API/SDK-idiom audit fixes, perf/memory fixes,
// deduplication & dead code cleanup (-226 net code lines across all buckets).
// 2026-12-04: Bare web tree-shaking restoration (-9 net code lines; -235 vs
// 38,948 baseline).
// 2026-12-04: 9.5+ Milestone hot-path perf + bare/wasm tree-shaking +
// open-bottom group card clip fix (-33 net code lines).
// 2026-12-04: 9.6+ Stage 2A BrowserContextMenu refcount + stable _marks
// listenable + dead-code trim + Flutter 3.47 clean (-47 net code lines).
// 2026-12-04: pub.dev 0.1.0 first-class MzTableTokens + unified MzTableTheme
// + Dart 3.13 private named formals & formatter (+589 net vs 38,633)
// + Flutter 3.47 paint-only scroll semantics transform, detachable
// TextInputClient proxy & non-GlobalKey _requestKeyboard (+52).
// 2026-12-04: Pre-release manual QA 9-point enterprise polish (+881).
// 2026-12-04: 87-page interactive QA swarm round 2 fixes (+703).
// 2026-12-04: Back-to-back QA loop Pass 1 fixes (+222).
// 2026-12-04: Back-to-back QA loop Pass 2 fixes (+646).
// 2026-12-04: Back-to-back QA loop Pass 3 fixes (+91).
// 2026-12-04: Back-to-back QA loop Pass 4 fixes (+378).
// 2026-12-05: Back-to-back QA loop Pass 7 fixes (+46).
// 2026-12-05: Back-to-back QA loop Pass 8 fixes (+64).
// 2026-12-05: Back-to-back QA loop Pass 9 fixes (+157).
// 2026-12-05: Back-to-back QA loop Pass 11 Web editor scroll-back fix (+6).
// 2026-12-05: Back-to-back QA loop Pass 12 fixes (-1).
// 2026-12-05: Back-to-back QA loop Pass 13 RTL filter-box fixes (+39).
// 2026-12-05: Pre-release P2 fixes: controller-swap error popover sync (+6)
// & narrow-phone date range picker textScaler clamp (+8).
// 2026-12-06: Native zero-widget tree & thread guides + MzAnimatedTableTheme
// (+765 net code lines), interaction glow sweep, alwaysGlowWhen, lazy row
// bit buffers & toggleTheme.guideHighlight theming (+120).
// 2026-12-07: 0.2.1 tree-guide shader/lifecycle/hit-test hardening, zero-relayout
// MzAnimatedTableTheme, pure-widgets core & standard flutter/material.dart (+496).
// 2026-12-07: real-world scenario P1 fixes (clamp token/radii/motion lerp +
// table-owned zombie-editor clear) (+11).
// 2026-12-08: 0.3.0 non-blocking customizable cell saving visual system &
// fast 10-key spreadsheet keyboard entry (tabToEditable/enterMove) (+493).
// 2026-12-08: 0.3.0 PR #40 headless MzCellEditorHost/Controller, MzEditTrigger
// & selectAllOnEdit, interactive MzCellTooltips + saving status, and
// canvas-painted editableCellStyle/MzCellStyle.inputField (+752).
// 2026-12-08: 0.3.0 PR #41 MzCellTextEditor native pointer selection,
// MzCellStyle.inputField underlined/disabled/padding/textStyle, and
// mzCellStyleFromInputDecoration (+99).
// 2026-12-19: Enterprise QA hardening across 21 P0/P1 subsystems (+296).
// 2026-12-19: API hardening: MzTableController.isDisposed (+1) & sentinel
// nullable-clearing copyWith across 25 immutable theme/config classes (+56).
// 2026-12-19: header label on the sort-tap node with resize/reorder (-6).
// 2026-12-19: Wave 3 QA: outlined/Material editor vertical centering & no
// cellStyle.padding double-deflation, plus narrow-cell 2.0x blank-ellipsis
// fallback (+174).
// 2026-12-19: Root-level zero-overhead inheritable MzTableSemantics &
// MzTableSemanticsResolver with 18 target types and overlay propagation
// (+1524).
// 2026-12-19: Live Chrome QA semantics fixes: inline-edit semantics dirty &
// web SizedSpanRepresentation cell recreate, Flutter 3.47 identifier-only
// semantics dirty workaround, and web flushSemantics re-entrant _markChanged
// deferral (+40).
// 2026-12-19: Wave D a11y fixes: full-cell collapsible band fold toggle (+8)
// and skipping silent empty band-row filler columnHeader nodes (+6) (+14).
// 2026-12-20: Wave E1 semantics unification: reuse mz_slivers single-owner
// semantics engine (MzSemanticsResolver, mzMergeSemanticsProperties,
// mzApplySemanticsProperties, MzLazySemanticsMixin, MzSemanticsAnnotation)
// (-579 code lines).
// 2026-12-20: Wave E Defect #1 Flutter 3.47 scroll-semantics child transform
// invalidation on RenderMzTableNode (+2 code lines).
// 2026-12-20: Wave F1 wire RenderMzTableNode & MzRowSemantics to
// MzSemanticsResolver.applyTo zero-allocation fast path (-12 code lines).
// 2026-12-20: Wave H1 declarative MzCellRangeController.hasSelection/cellCount
// and MzTableController.columnPlan (+65 code lines).
// 2026-12-21: Opt-in timeline & Gantt barrels (package:mz_table/timeline.dart,
// package:mz_table/timeline_material.dart) strictly isolated under
// lib/src/timeline/ (+9625 code lines).
// 2026-12-22: QA audit fixes across 40 engine/interaction findings & PERF-7
// (+1024 code lines).
// 2026-12-23: one walk of the keys over the rows, one report of a drag (-16).
const _libCap = 57443;

/// The code lines of [file]: lines that are not blank, not a comment (doc
/// comments included) and not part of an import, export, or library directive.
int codeLinesOf(File file) {
  var lines = 0;
  var directive = false;
  for (final line in file.readAsLinesSync()) {
    final text = line.trim();
    if (directive ||
        text.startsWith('import ') ||
        text.startsWith('export ') ||
        text == 'library;' ||
        text.startsWith('library ')) {
      directive = !text.endsWith(';');
    } else if (text.isNotEmpty && !text.startsWith('//')) {
      lines++;
    }
  }
  return lines;
}

int _linesOf(String folder) {
  var lines = 0;
  for (final file in Directory('lib/$folder').listSync(recursive: true)) {
    if (file is File && file.path.endsWith('.dart')) {
      lines += codeLinesOf(file);
    }
  }
  return lines;
}

void main() {
  test('every lib/src folder is in a size group', () {
    final grouped = {for (final (folders, _) in _gates.values) ...folders};
    final folders = [
      for (final entry in Directory('lib/src').listSync())
        if (entry is Directory) entry.uri.pathSegments.reversed.skip(1).first,
    ];
    expect(folders.where((f) => !grouped.contains(f)), isEmpty);
  });

  test('code lines leave out blanks, comments, docs and directives', () {
    final file = File('${Directory.systemTemp.createTempSync().path}/a.dart')
      ..writeAsStringSync('''
/// A doc.
library;

import 'a.dart'
    show A, B;
export 'b.dart';

// A comment.
final a = 1; // trailing
''');
    expect(codeLinesOf(file), 1);
    file.parent.deleteSync(recursive: true);
  });

  for (final MapEntry(key: name, value: (folders, gate)) in _gates.entries) {
    test('$name stays within its gate of $gate code lines', () {
      final lines = folders
          .map((f) => _linesOf('src/$f'))
          .fold(0, (a, b) => a + b);
      // ignore: avoid_print, the numbers are the result
      print('SIZE $name: $lines of $gate');
      if (_knownOver[name] case (final why, final listed)) {
        expect(
          lines,
          greaterThan(gate),
          reason:
              '$name is under: delete it '
              'from _knownOver',
        );
        expect(lines, lessThanOrEqualTo(listed), reason: 'over, pending: $why');
        return;
      }
      expect(lines, lessThanOrEqualTo(gate), reason: '$name: $lines lines');
    });
  }

  test('all of lib stays within its cap of $_libCap code lines', () {
    final lines = _linesOf('');
    // ignore: avoid_print, the numbers are the result
    print('SIZE lib: $lines of $_libCap');
    expect(lines, lessThanOrEqualTo(_libCap), reason: 'lib: $lines lines');
  });
}
