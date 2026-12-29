// lib/ keeps the hygiene rules of test/support/hygiene_rules.dart with
// nothing allowed: no post-frame callback, microtask, frame callback,
// scheduler phase check, Expando, mutable static (a final static of a
// mutable kind too), delayed future, and no Timer but the listed ones (a
// hovered cell's tooltip wait, the filter box's typing delay). A layout
// callback, if one is ever needed, is listed in [_allowed] with its
// reason. Contract A6: no value worked out from the app's rows is kept on
// the rows stamp, `dataVersion` or the identity of the app's data; every
// read of the stamp or the version (and every identity compare of the
// delegate or an app map) is listed with the pass it chooses, which is
// the off-screen pass (re-index by key, kinds, heights, the fit sample)
// or no part of what the screen shows.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/hygiene_rules.dart';
import 'support/mirror_rules.dart' show dartFiles;

/// What lib/ has of each pattern, per file, with the reason it
/// stays.
const _allowed = <String, Map<String, Allowed>>{
  'lib/src/cells/mz_cell_tooltips.dart': {
    'Timer': (
      1,
      "a hovered cell's tooltip wait (MzCellTooltips.waitDuration): the "
          'wait a Tooltip under a resting mouse keeps in its own State '
          "(RawTooltipState's timer), kept by the table's one tip so a "
          'hover across cells builds nothing (legacy budget 0); for ruling',
    ),
  },
  'lib/src/columns/mz_column_reordering.dart': {
    'addPostFrameCallback': (
      1,
      'defers Drag.cancel() out of persistentCallbacks (dispose / '
          'didUpdateWidget) so sibling DragTarget.didLeave() never calls '
          'setState while the widget tree is locked or building',
    ),
    'schedulerPhase': (
      1,
      'detects persistentCallbacks before deferring Drag.cancel() in '
          '_dropMove to a post-frame callback',
    ),
  },
  'lib/src/rendering/render_mz_header_bands.dart': {
    'invokeLayoutCallback': (
      1,
      'band tops (FL-37): the header stack gives each row the tops of the '
          'rows above, measured as they just laid out, before laying it '
          'out, as LayoutBuilder changes its subtree from its layout',
    ),
  },
  'lib/src/rendering/render_mz_table_row.dart': {
    'runLayoutCallback': (
      1,
      'child adoption: a row builds the widget cells of its column window '
          'as it lays out, as RenderSliverMultiBoxAdaptor builds its '
          'children through its child manager (§2.5 of the design), with '
          "LayoutBuilder's RenderObjectWithLayoutCallbackMixin so a new row "
          'widget builds them again in its next layout',
    ),
    'invokeLayoutCallback': (
      1,
      'the tipped row marks the tip slot as it lays out, so the slot lays '
          "out after it (OverlayPortal's deferred layout, FA-18)",
    ),
  },
  'lib/src/scrolling/mz_edge_auto_scroller.dart': {
    'schedulerPhase': (
      1,
      'skips ScrollPosition.jumpTo during persistentCallbacks so stopping an '
          'auto-scroll never dispatches ScrollEndNotification during build or '
          'layout',
    ),
  },
  'lib/src/scrolling/mz_table_scrollbars.dart': {
    'runLayoutCallback': (
      1,
      "the scrollbar strip: LayoutBuilder's own box (its builder runs as it "
          'lays out), which also answers the intrinsics and dry layout from '
          "the strip's measures, so no proxy box sits over it",
    ),
  },
  // The keys' role parts (conformance-38b5 M5): the platform's text input,
  // clipboard and menu anchor are each one mixin's, not the keys' State's.
  'lib/src/clipboard/mz_table_clipboard_actions.dart': {
    'keys role parts': (
      2,
      'the clipboard role: copy and cut write it, paste reads it',
    ),
  },
  'lib/src/context_menu/mz_table_context_menu.dart': {
    'keys role parts': (1, "the table's one menu anchor"),
  },
  'lib/src/editing/mz_table_text_input.dart': {
    'keys role parts': (1, "the table's text input client"),
  },
  'lib/src/editing/mz_cell_editors.dart': {
    'keys role parts': (1, "a picker cell's list, the editor's own anchor"),
  },
  'lib/src/editing/mz_deferred_editor.dart': {
    'addPostFrameCallback': (
      1,
      'unmounting while editing notifies onEditingChanged(false) after '
          'finalizeTree unlocks the widget tree so parents calling setState '
          'do not throw',
    ),
  },
  'lib/src/rows/mz_drag_report.dart': {
    'addPostFrameCallback': (
      1,
      'a running drag whose row, column, feature or table goes while a frame '
          'builds: its cancelled end is reported after that frame, when the '
          'app may call setState (Draggable calls onDraggableCanceled when '
          'its widget is gone too)',
    ),
  },
  'lib/src/filtering/mz_typed_filter_box.dart': {
    'Timer': (
      1,
      "the filter box's typing delay (legacy's kMzFilterTypingDelay): a "
          "wait on the user's keys in real time, not on a frame, as "
          "Flutter's Autocomplete debounce example waits on a Timer "
          '(examples/api autocomplete.3.dart); a ruling may move it to the app',
    ),
  },
  'lib/src/rendering/mz_table_node.dart': {
    'invokeLayoutCallback': (
      2,
      'the tip slot reads its laid-out cell row (size and paint transform) '
          'in a layout callback, as OverlayPortal.overlayChildLayoutBuilder '
          'reads its child; the node marks the slot again as its sliver '
          'moves the rows (§2.19; FA-18, owner-approved 2026-11-30)',
    ),
    'runLayoutCallback': (
      1,
      "the tip slot (an AbstractLayoutBuilder) builds the cell's tooltip "
          "as it lays out after its row, OverlayPortal's deferred layout "
          "(_RenderDeferredLayoutBox), so the overflow cut is this frame's "
          '(FA-18, owner-approved 2026-11-30)',
    ),
  },
  'lib/src/rows/mz_table_delegate.dart': {
    'rows stamp': (3, 'the dataVersion parameter of the delegates'),
  },
  'lib/src/table/mz_table.dart': {
    'rows stamp': (3, "MzTable.builder's dataVersion, given to its delegate"),
  },
  'lib/src/rows/mz_table_rows.dart': {
    'rows stamp': (
      4,
      "the stamp's one rule (mzTableRowsChanged), and the version of the "
          'slots mz_slivers reads: the off-screen pass (places, kinds, '
          'heights); every row on screen builds on every build anyway',
    ),
  },
  'lib/src/columns/mz_column_plan.dart': {
    'rows stamp': (
      3,
      "the fit columns' off-screen sample, measured again with the "
          'off-screen pass (A6); the rows on screen are measured every build',
    ),
  },
  'lib/src/navigation/mz_table_keys.dart': {
    'rows stamp': (
      4,
      "the cursor's announcement and reveal as the rows may have moved: "
          'screen state, nothing a row shows',
    ),
  },
  'lib/src/table/mz_sliver_table.dart': {
    'rows stamp': (
      11,
      'the dataVersion parameter and the stamp made once per build (rule '
          '8): it starts the off-screen pass, the screen state follows rows '
          'that may have gone (drafts of gone keys), and it is handed to '
          'the keys and the slots (both above)',
    ),
    'app data identity': (
      1,
      "a Listenable delegate is listened to while it is the widget's, as "
          'AnimatedBuilder listens to its listenable',
    ),
    'mutable static': (
      1,
      "web BrowserContextMenu refcount: Flutter's BrowserContextMenu is a "
          'page-global boolean toggle with no refcount; tracks mounted tables '
          'that disable it across sibling and nested subtrees',
    ),
    'addPostFrameCallback': (
      2,
      '1) Flutter Web SemanticTextField calls DomElement.focusWithoutScroll '
          'during PipelineOwner.flushSemantics(), synchronously notifying '
          'FocusManager highlight-mode listeners; deferring _marks.value++ '
          'out of persistentCallbacks avoids re-entrant '
          'markNeedsSemanticsUpdate(); '
          '2) shrinking rowCount below _guideHover.index in didUpdateWidget / '
          '_rowsChanged defers onGuideHover(null, null) post-frame (guarded by '
          'mounted && _guideHover?.index == null) so parents calling setState '
          'inside onGuideHover do not throw setState-during-build',
    ),
    'schedulerPhase': (
      1,
      'detects persistentCallbacks before deferring _markChanged() out of '
          'Flutter Web flushSemantics() re-entrancy',
    ),
  },
  'lib/src/footer/mz_table_footer.dart': {
    'app data identity': (
      1,
      "the totals row's cell text, equal for the same map: no part of what "
          'shows, as the row reads its cells again on every build (A6)',
    ),
  },
  'lib/src/material/mz_material_table_slots.dart': {
    'Expando': (
      1,
      'caches mzTableTokensFromMaterial per ThemeData instance without '
          'retaining disposed themes',
    ),
  },
  'lib/src/timeline/mz_timeline_cell.dart': {
    'Timer': (
      1,
      "the hover card's wait (MzTimelineEditing.hoverCardWaitDuration): "
          'a hover delay, as RawTooltip waits for its own with a Timer '
          '(widgets/raw_tooltip.dart); the card follows a painted bar drag '
          'preview, which no RawTooltip anchors to',
    ),
    'addPostFrameCallback': (
      1,
      'coalesces OverlayPortalController.show()/hide() triggered during '
          'persistentCallbacks (didUpdateWidget / didChangeDependencies) so '
          'toggling the hover/focus card never throws setState during build',
    ),
    'schedulerPhase': (
      1,
      'detects persistentCallbacks before deferring OverlayPortalController '
          'visibility toggles to a coalesced post-frame callback',
    ),
  },
  'lib/src/timeline/mz_timeline.dart': {
    'addPostFrameCallback': (
      1,
      'defers disposing a replaced owned MzTimelineController in '
          'didUpdateWidget until descendant headers and cells finish '
          'detaching in the current frame',
    ),
  },
  'lib/src/timeline/mz_timeline_controller.dart': {
    'addPostFrameCallback': (
      1,
      'coalesces scroll listener notifications triggered during build-phase '
          'attachColumn/detachColumn and layout-phase openAttached so '
          'ListenableBuilders on controller.scroll never throw setState during '
          'build or layout',
    ),
  },
  'lib/src/timeline/mz_timeline_links.dart': {
    'rows stamp': (
      6,
      'forwards MzTableDelegate.dataVersion into _RenderMzTimelineLinks to '
          'invalidate off-screen row-geometry and link-bucket caches when row '
          'order or bar dates change without changing rowCount',
    ),
  },
};

// Reasons shared by several fields.
const _columnPlan =
    "the column plan: the app's columns as the table built them, made again "
    "from the widget's inputs in every update (A6): what the screen "
    'shows, not state that outlives an event';
const _solved =
    "a plan's solution of one width (a cache of the plan, dropped with it)";
const _resizeSession =
    "the resize drag's own session, from its start to its end: column ids "
    "(pointers, the app's columns read through the plan's columnById at "
    'each step) and the pixels it started from, as the 1.x table resized '
    'from its start';
const _escape =
    'whether the Escape key is listened for and held, and the call that ends '
    'the drag or closes the card of this State: no app value';
const _dragReport =
    'the one end of the drag that started last, which it sends once (then it '
    "is silent until the next drag's takes its place): the app's callback is "
    'read from the widget at each frame, and kept only for the end of a drag '
    'whose feature the app took away';
const _editStart =
    "the draft's start (what the edit began from), as EditableText's value "
    'starts from its controller: compared only to know whether the user '
    'changed it';
const _filterFocus =
    "column ids (pointers): the box that holds the focus, and each box's "
    'focus node by column';
const _filterBox =
    "the box's field and the inputs it was made with, made again when they "
    'change (a build cache, as a const child)';
const _dialogDraft =
    "a dialog's own draft of the values it offers and checks, read when it "
    'opens, as a Material dialog keeps its choices';
const _rowTheme =
    "the inherited theme, read again in didChangeDependencies as Flutter's "
    'widgets read Theme.of: no row data';
const _themeResolved =
    "the inherited theme, resolved in didChangeDependencies as Flutter's "
    'widgets read Theme.of: no row data';

/// The screen-state fields that keep a value read from the app or one of
/// its own (A7: [screenStateValues]), with the reason each stays.
const _stored = <String, String>{
  'lib/src/columns/mz_column_hiding.dart MzColumnStripSession._budgetOpened':
      'column ids (pointers) the user opened from their strips, read through '
      "the plan's columnById",
  'lib/src/columns/mz_column_menu_host.dart _MzHeaderLookState._look':
      "the header look's own key, compared only to know whether the header "
      'builds again; read again from the widget in every update',
  'lib/src/columns/mz_column_plan.dart MzColumnPlanning._plan': _columnPlan,
  'lib/src/columns/mz_column_plan.dart MzColumnPlanning._planNodes':
      _columnPlan,
  'lib/src/columns/mz_column_plan.dart MzColumnPlanning._planCheckbox':
      _columnPlan,
  'lib/src/columns/mz_column_plan.dart MzColumnPlanning._planWidths':
      _columnPlan,
  'lib/src/columns/mz_column_plan.dart MzColumnPlanning._planLook': _columnPlan,
  'lib/src/columns/mz_column_plan.dart _MzSolved.plan': _solved,
  'lib/src/columns/mz_column_plan.dart _MzSolved.solution': _solved,
  'lib/src/columns/mz_column_plan.dart _MzSolved.leaves': _solved,
  'lib/src/columns/mz_column_plan.dart _MzSolved.display': _solved,
  'lib/src/columns/mz_column_reordering.dart MzColumnMoveSession._moveReport':
      _dragReport,
  'lib/src/columns/mz_column_resizing.dart MzColumnResizeSession._resizeReport':
      _dragReport,
  'lib/src/columns/mz_column_resizing.dart MzColumnResizeSession._settling':
      _resizeSession,
  'lib/src/columns/mz_column_resizing.dart MzColumnResizeSession._resizing':
      _resizeSession,
  'lib/src/columns/mz_column_resizing.dart MzColumnResizeSession._resizeFrom':
      _resizeSession,
  'lib/src/columns/mz_column_resizing.dart MzColumnResizeSession._resizeChain':
      _resizeSession,
  'lib/src/columns/mz_column_resizing.dart MzColumnResizeSession._chain':
      _resizeSession,
  'lib/src/columns/mz_column_resizing.dart MzColumnResizeSession._cascaded':
      _resizeSession,
  'lib/src/context_menu/mz_table_context_menu.dart MzTableMenuAnchor._hideMenu':
      "the overlay's own hide callback (Flutter's, no app data), set while "
      "the menu's close animation runs",
  'lib/src/editing/mz_table_editing.dart MzEditDraft._chosen':
      "the draft's chosen value (EditableText's value): screen state of the "
      "edit, not a row's",
  'lib/src/editing/mz_table_editing.dart MzEditDraft._start': _editStart,
  'lib/src/editing/mz_table_editing.dart MzEditDraft._told':
      'what the cell held as the app last heard of an edit that goes on in it, '
      'which tells whether the user changed it since: gone with the edit',
  'lib/src/editing/mz_table_editing.dart MzEditDraft.reported':
      'what the user made of the cells of the row that edits, told to the app: '
      'each goes as the app stages or stores it, all with the edit',
  'lib/src/editing/mz_table_editing.dart MzEditDraft._typed':
      'the keys typed on the cell that opened the editor: a choice list '
      'filters its options by them',
  'lib/src/editing/mz_table_editing.dart MzEditDraft._error':
      "the check's message for the typed value it refused, as FormFieldState "
      "keeps its validator's errorText: about the draft, gone as the user "
      'types or cancels',
  'lib/src/filtering/mz_filter_row.dart MzFilterRowState._focused':
      _filterFocus,
  'lib/src/filtering/mz_filter_row.dart MzFilterRowState._cells': _filterFocus,
  'lib/src/filtering/mz_typed_filter_box.dart MzFilterDraft.report':
      "the box's report hook, set by the mounted box (as "
      "TextEditingController's listeners)",
  'lib/src/filtering/mz_typed_filter_box.dart MzFilterDraft._seen':
      "the filter box's draft: the app's text it last showed, so a new one "
      'wins over keys not reported yet (TextEditingController.text)',
  'lib/src/filtering/mz_typed_filter_box.dart MzFilterDraft.reported':
      "the filter box's draft: the text it last reported, so the app giving "
      'it back does not reset the keys typed since',
  'lib/src/filtering/mz_typed_filter_box.dart _MzTypedFilterBoxState._editable':
      _filterBox,
  'lib/src/filtering/mz_typed_filter_box.dart _MzTypedFilterBoxState._kept':
      _filterBox,
  'lib/src/grouping/mz_group_rows.dart MzGroupRowBuilder._foldAsked':
      'a group key (a pointer): the group the user last asked to fold, until '
      'its row says the fold',
  'lib/src/material/mz_material_filter_dialog.dart '
          '_MzValueFilterDialogState._entries':
      _dialogDraft,
  'lib/src/material/mz_material_filter_dialog.dart '
          '_MzValueFilterDialogState._shown':
      _dialogDraft,
  'lib/src/material/mz_material_filter_dialog.dart '
          '_MzValueFilterDialogState._checked':
      _dialogDraft,
  'lib/src/material/mz_material_filter_dialog.dart '
          '_MzFilterDialogState._checked':
      _dialogDraft,
  'lib/src/material/mz_material_filter_dialog.dart '
          '_MzFilterSetInputState._values':
      "the menu's offered values, read when it opens (a dialog's draft)",
  'lib/src/navigation/mz_cell_cursor.dart MzCellCursor._handed':
      'a row key (a pointer): the gone row whose place the cursor took, read '
      'only while the cursor is still there',
  'lib/src/rows/mz_row_reordering.dart MzRowReorderSession._dragReport':
      _dragReport,
  'lib/src/rows/mz_row_reordering.dart MzRowReorderSession._takenRows':
      'row keys (pointers), or row indexes where the app gives no keys: how '
      'many rows the running drag took, the first and the last, compared with '
      'those there at its end',
  'lib/src/rows/mz_table_app_row.dart _MzTableRowState._themeCache': _rowTheme,
  'lib/src/rows/mz_table_rows.dart MzTableRowSlots._open':
      'row keys (pointers): the open detail areas and where their rows are, '
      'read again as the rows or the set of keys change, also one the app '
      'changes in place',
  'lib/src/rows/mz_table_rows.dart MzTableRowSlots._slots':
      'the kinds and extents the list was handed, one object while '
      'their version is the same: nothing a row shows',
  'lib/src/scrolling/mz_table_scroll_context.dart '
          'MzTableScrollContext.scrollbarStrip':
      'the scrollbar strip widget, made with the positions and kept while '
      'they are (a const child)',
  'lib/src/scrolling/mz_table_scrollbars.dart '
          '_MzTableScrollbarHostState._stripWidget':
      'the shared horizontal scrollbar strip widget (GlobalKey-reparented '
      'across overlay/inside/outside so its RawScrollbar state stays synced)',
  'lib/src/scrolling/mz_table_scrollbars.dart '
          '_MzTableScrollbarHostState._hostedStrip':
      'the hosted horizontal scrollbar strip widget, kept identical across '
      'table rebuilds so unrelated updates rebuild nothing in the strip',
  'lib/src/rows/mz_table_rows.dart MzTableRowSlots.rowNames':
      'row keys (pointers): those the widgets of a row were made with, for a '
      'row that goes on under another one',
  'lib/src/selection/mz_cell_range.dart MzCellRangeController._rows':
      'row keys (pointers): the rows each range was made over, compared with '
      'those between its ends as the rows change',
  'lib/src/table/mz_sliver_table.dart _MzSliverTableState._escape': _escape,
  'lib/src/table/mz_sliver_table.dart _MzSliverTableState._resizeColumn':
      'a column id (a pointer): the column whose header was pressed last, read '
      "through the plan's leavesById, which the resize keys go to",
  'lib/src/table/mz_sliver_table.dart _MzSliverTableState._rowOf':
      "the one key search's cache (rule 6): the pointer it searched for, the "
      'table it searched and the row it found, checked against the widget '
      'on every read',
  'lib/src/table/mz_sliver_table.dart _MzSliverTableState._sectionDecorationMemo':
      'memoized MzSectionDecoration.builder keyed on (grouping.decoration, '
      'textDirection) so unrelated table rebuilds keep identity on MzSliver',
  'lib/src/table/mz_sliver_table.dart _MzSliverTableState._sectionSpacingMemo':
      'memoized MzSectionSpacing.builder keyed on grouping.spacing so '
      'unrelated table rebuilds avoid spurious full sliver relayouts',
  'lib/src/table/mz_table_controller.dart MzTableController._filterDrafts':
      "the controller's filter drafts by column id (the app's controller "
      'holds its value)',
  'lib/src/theme/mz_animated_table_theme.dart _MzAnimatedTableThemeState._data':
      'ImplicitlyAnimatedWidget tween state managed across rebuilds by '
      'AnimatedWidgetBaseState.forEachTween',
  'lib/src/theme/mz_table_theme.dart MzTableThemeResolution._themeCache':
      _themeResolved,
  'lib/src/timeline/mz_timeline_cell.dart _MzTimelineCellState._escape':
      _escape,
  'lib/src/timeline/mz_timeline_controller.dart MzTimelineController.ambientLabels':
      'ambient MzTimelineLocalizations propagated from MzTimeline / '
      'MzTimelineHeader so MzTimeline.column formats title and dates in the '
      'active locale without a BuildContext',
  'lib/src/timeline/mz_timeline_controller.dart MzTimelineController._painter':
      "the controller's own painter of the bars (a CustomPainter it "
      'repaints): no app value of its own',
  'lib/src/timeline/mz_timeline_controller.dart MzTimelineController._start':
      "the app's controller value: the time range it shows, as a "
      "ScrollController's offset",
  'lib/src/timeline/mz_timeline_controller.dart MzTimelineController._end':
      "the app's controller value: the time range it shows",
  'lib/src/timeline/mz_timeline_controller.dart MzTimelineController._scale':
      "the app's controller value: the zoom it shows",
  'lib/src/timeline/mz_timeline_controller.dart MzTimelineController._attached':
      'the timeline the controller is attached to now (as a '
      "ScrollController's positions)",
  'lib/src/timeline/mz_timeline_controller.dart MzTimelineController.linkDraft':
      "a link drag's own draft, from its start to its end",
  'lib/src/timeline/mz_timeline_controller.dart MzTimelineController.barDraft':
      "a bar drag's own draft by row key (a pointer), with the times it shows",
  'lib/src/timeline/mz_timeline_controller.dart MzTimelineController.linkFrom':
      "the link drag's start cell (a vicinity: row key and column id) and its "
      'label, shown while the drag runs',
};

void main() {
  hygieneTests(
    files: [
      'lib/extension.dart',
      'lib/material.dart',
      'lib/mz_table.dart',
      'lib/timeline.dart',
      'lib/timeline_material.dart',
      for (final p in dartFiles('lib/src')) 'lib/src/$p',
    ],
    allowed: _allowed,
    stored: _stored,
    material: const {
      'lib/material.dart',
      'lib/src/material/',
      'lib/timeline_material.dart',
      'lib/src/timeline/material/',
    },
    patterns: const {
      // The row that shows a gone cursor row's focus is the keys' one rule,
      // asked as the rows paint (MzCursorRangeMarks.standInRow) and kept by
      // the State for the cursor position and the rows stamp, its one cache
      // key (audit 7, C7-9): no search in a cursor listener, no second rule
      // (conformance-38b5 H2).
      // The cell under the mouse has one holder, the table's hover; the
      // header's cell is its row -1 (conformance-38b5 M2).
      // The row gestures and the column menu read the table's settings and
      // screen state from the row's scope or the widget as the user acts;
      // the State is no host of getters for them (conformance-38b5 H1).
      'host getters':
          r'\bmenuPlan\b|\bmenuController\b|\bdelegate\s*\.\s*(widget|'
          'context|theme|horizontalOffsets|horizontalPosition|hover|tip|'
          'swipeOpen|rowSelection|cellRect|tableViewport|rowsViewport|rowsBox|'
          r'shownLeaves)\b',
      'second hover': r'\bmenuHover\b|\bhoverColumnMenu\b',
      'stand-in latch': r'\b_standInOf\b|\b_rowShows\b|\b_cursorMoved\b',
      'draft focus nodes': r'\bfocusBox\b|\.cellNode\b',
      'keys role parts':
          r'\bTextInput\.attach\b|\bClipboard\.(setData|getData)\b|'
          r'\bRawMenuAnchor\(',
      // A final static of a mutable kind is state shared by every table
      // (a Paint set on each paint, a growing map): a mutable static in a
      // final's clothes (M13 of the conformance review). Paints are made
      // where they paint, or are fields of the object that paints.
      // Contract A6: the rows stamp, the app's dataVersion and the identity
      // of the app's data choose only the off-screen pass, never what shows
      // (merged cells, paste targets, fit widths, link routes): each read is
      // listed above with the pass it chooses.
      'rows stamp': r'\b(generation|dataVersion|rowsStampOf)\b',
      'app data identity': r'identical\([^;)\n]*\b(delegate|totals|pending|mergedCells|merged)\b',
      'mutable static final':
          r'^\s+static\s+final\s+(Paint|List|Map|Set)\b|'
          r'^\s+static\s+final\s+\w+\s*=\s*(Paint\s*\(|<|\[|\{)',
    },
  );
  // Contract A7, by structure: each breach below has a shape lib/ uses
  // (audit fa2-H4), and the rule sees it by its field's type.
  const breaches = <String, String>{
    // The menu field typed Object?, a details object put in it in setState.
    'details in an Object? field, set in setState': '''
mixin MzTableMenuAnchor on State<MzTableKeys> {
  Object? _menuDetails;
  void open(MzTableContextMenuDetails d) {
    setState(() => _menuDetails = d);
  }
}
''',
    // A State that extends a Raw*State, as the cell tooltip's does.
    'a State extending RawTooltipState': '''
class _MzCellTooltipState extends RawTooltipState {
  String? _message;
}
''',
    // A private class a State keeps, beside it.
    'a private holder class': '''
class _MzRowState extends State<MzRow> {
  _OpenSwipe? _open;
}
class _OpenSwipe {
  _OpenSwipe(this.label);
  final String label;
}
''',
    // The app's column, a value, an app callback, a row style.
    'the app column, a value, a callback, a style': '''
mixin MzThingHost on State<MzSliverTable> {
  MzColumn? _column;
  Object? _value;
  VoidCallback? _onPressed;
  TextStyle? _rowStyle;
}
''',
  };
  for (final MapEntry(key: name, value: source) in breaches.entries) {
    test('the A7 rule sees: $name', () {
      expect(screenStateValues(source), isNotEmpty);
    });
  }
  test('the A7 rule lets the pointer and screen values be', () {
    const source = '''
class _MzMenuState extends State<MzMenu> {
  MzScreenPointer? _at;
  Offset? _position;
  bool _dialog = false;
  final FocusNode _node = FocusNode();
}
''';
    expect(screenStateValues(source), isEmpty);
  });

  test(
    'core table barrels and non-timeline lib/src never import timeline code',
    () {
      final coreFiles = <String>[
        'lib/mz_table.dart',
        'lib/material.dart',
        'lib/extension.dart',
        for (final p in dartFiles('lib/src', skip: const {'timeline'}))
          'lib/src/$p',
      ];
      final forbidden = RegExp(
        r'''^\s*(?:import|export)\s+['"](?:package:mz_table/)?(?:timeline(?:_material)?\.dart|src/timeline/|(?:\.\./)*timeline/)''',
        multiLine: true,
      );
      final breaches = <String>[];
      for (final path in coreFiles) {
        final content = File(path).readAsStringSync();
        for (final m in forbidden.allMatches(content)) {
          breaches.add('$path: ${m[0]!.trim()}');
        }
      }
      expect(
        breaches,
        isEmpty,
        reason:
            'Timeline code must remain strictly isolated under '
            'lib/timeline*.dart and lib/src/timeline/**',
      );
    },
  );
}
